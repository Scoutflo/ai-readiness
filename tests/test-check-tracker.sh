#!/bin/sh
# report-standard/check-tracker.sh on synthetic data: a valid customer-tracker comparison
# passes, and each way of misstating it (a done claim with no live read, the same saving
# counted twice, a combined range that is typed rather than computed) is refused.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
CHK="$ROOT/report-standard/check-tracker.sh"
fail() { echo "FAIL: $1"; exit 1; }
# The run's findings: the workbook test's fixture (counted rows COST-AWS-001 stretch 400,
# COST-AWS-002 stretch 500; build-up 400 / 400 / 900).
sed -n '/^cat > "\$RUN\/findings.json" <<.JSON.$/,/^JSON$/p' "$ROOT/tests/test-cost-workbook.sh" | sed '1d;$d' > "$W/findings.json"
sh "$ROOT/report-standard/check-cost.sh" "$W/findings.json" >/dev/null || fail "findings fixture invalid"
cat > "$W/good.json" <<'JSON'
{"schema":"scoutflo-cost-tracker/v1","source":"synthetic-tracker.xlsx","read_at":"2026-01-15T11:00:00Z","findings_run_date":"2026-01-15",
 "items":[
  {"tracker_row":4,"sheet":"Tracker","resource":"i-synthetic-1","action":"Rightsize","tracker_monthly_usd":600,"tracker_status":"Open","tracker_date":null,
   "label":"open","verified":false,"live":"m5.large running","our_finding":"COST-AWS-001","confirmed":true,"extra_monthly_usd":200,"note":"owner agreed the larger step"},
  {"tracker_row":5,"sheet":"Tracker","resource":"vol-synthetic-9","action":"Delete","tracker_monthly_usd":50,"tracker_status":"Open","tracker_date":null,
   "label":"open","verified":false,"live":null,"our_finding":null,"confirmed":false,"extra_monthly_usd":50,"note":null},
  {"tracker_row":6,"sheet":"Tracker","resource":"i-synthetic-old","action":"Terminate","tracker_monthly_usd":300,"tracker_status":"Done","tracker_date":"2025-12-01",
   "label":"done","verified":true,"live":"instance not found","our_finding":null,"confirmed":false,"extra_monthly_usd":0,"note":null},
  {"tracker_row":7,"sheet":"Tracker","resource":"eni-synthetic-1","action":"Delete","tracker_monthly_usd":20,"tracker_status":"Done","tracker_date":"2025-12-02",
   "label":"done-not-applied","verified":true,"live":"interface still present, unattached","our_finding":null,"confirmed":false,"extra_monthly_usd":0,"note":null},
  {"tracker_row":8,"sheet":"Tracker","resource":"web-keep","action":"Keep","tracker_monthly_usd":null,"tracker_status":"Keep","tracker_date":null,
   "label":"keep","verified":false,"live":null,"our_finding":null,"confirmed":false,"extra_monthly_usd":0,"note":null}],
 "totals":{"tracker":970,"done":300,"done_verified":300,"done_not_applied":20,"open":650,"keep":0,
           "counts":{"done":1,"done_not_applied":1,"open":2,"keep":1}},
 "extra":{"confirmed":200,"pending":50},
 "combined_range":{"low":600,"realistic":625,"stretch":1150,"rule":"ours-plus-tracker-extra"},
 "disagreements":[{"resource":"/synthetic/app","ours":"keep 30 days of logs","theirs":"delete the log group","why":"the group still receives writes"}]}
JSON
ok()  { cp "$W/t.json" "$W/tracker-comparison.json"; sh "$CHK" "$W" >"$W/out" 2>&1 || fail "$1: $(cat "$W/out")"; }
bad() { cp "$W/t.json" "$W/tracker-comparison.json"; if sh "$CHK" "$W" >"$W/out" 2>&1; then fail "accepted: $1"; fi; grep -q "TRACKER-FAIL" "$W/out" || fail "no reason given: $1"; }
cp "$W/good.json" "$W/t.json"; ok "valid comparison rejected"
while IFS='|' read -r why mut; do
  [ -n "$why" ] || continue
  jq "$mut" "$W/good.json" > "$W/t.json"; bad "$why"
done <<'M'
done with no live read|.items[2].live=null
done-not-applied not verified|.items[3].verified=false
unknown label|.items[0].label="partly"
extra on a done item|.items[2].extra_monthly_usd=10
counted twice (whole tracker figure on a matched row)|.items[0].extra_monthly_usd=600 | .extra.confirmed=600 | .combined_range.low=1000 | .combined_range.realistic=1025 | .combined_range.stretch=1550
open unmatched item adds less than its figure|.items[1].extra_monthly_usd=0 | .extra.pending=0 | .combined_range.realistic=600 | .combined_range.stretch=1100
our_finding is an overlap row|.items[0].our_finding="COST-AWS-003"
our_finding does not exist|.items[0].our_finding="COST-AWS-999"
confirmed on a done item|.items[2].confirmed=true
label total typed|.totals.open=700
label count typed|.totals.counts.open=3
tracker total typed|.totals.tracker=1000
verified total typed|.totals.done_verified=320
extra split typed|.extra.confirmed=150 | .extra.pending=100
combined range typed|.combined_range.realistic=650
combined rule missing|.combined_range.rule="sum"
negative tracker figure|.items[1].tracker_monthly_usd=-50
wrong run|.findings_run_date="2026-01-14"
disagreement without a reason|.disagreements[0].why=""
no disagreements array|del(.disagreements)
wrong schema|.schema="x"
M
# Two tracker items on the same row of ours: together they add only what exceeds its stretch.
jq '.items[0].tracker_monthly_usd=300 | .items[0].extra_monthly_usd=100 | .items += [.items[0] | .tracker_row=9 | .resource="i-synthetic-1b"]
    | .totals.tracker=970 | .totals.open=650 | .totals.counts.open=3' "$W/good.json" > "$W/t.json"
ok "two items sharing a row, 300 + 300 against stretch 400, extra 100 + 100"
jq '.items[0].tracker_monthly_usd=300 | .items[0].extra_monthly_usd=200 | .items += [.items[0] | .tracker_row=9 | .resource="i-synthetic-1b"]
    | .totals.tracker=970 | .totals.open=650 | .totals.counts.open=3 | .extra.confirmed=400 | .combined_range.low=800 | .combined_range.realistic=825 | .combined_range.stretch=1350' "$W/good.json" > "$W/t.json"
bad "two items sharing a row, each compared to the whole stretch"

# Review-round regressions: each passed the gate before its fix.
jq '.items[0].our_finding=null | .items[0].extra_monthly_usd=600 | .extra.confirmed=600 | .combined_range.low=1000 | .combined_range.realistic=1025 | .combined_range.stretch=1550' "$W/good.json" > "$W/t.json"
bad "a resource our counted row covers, left unlinked so its saving counts again"
jq '.items += [.items[1] | .tracker_row=10] | .totals.tracker=1020 | .totals.open=700 | .totals.counts.open=3 | .extra.pending=100 | .combined_range.realistic=650 | .combined_range.stretch=1200' "$W/good.json" > "$W/t.json"
bad "the same unmatched resource in two open rows"
jq '.items[2].our_finding="COST-AWS-001"' "$W/good.json" > "$W/t.json"
bad "verified done but still linked to a row we count as remaining"
jq '.items[4].our_finding="COST-AWS-002" | .disagreements=[]' "$W/good.json" > "$W/t.json"
bad "keep on one of our rows with no disagreement recorded"
# Pending extra on a row that waits on an open decision counts 0 in realistic.
NEW='{"tracker_row":11,"sheet":"Tracker","resource":"/synthetic/app","action":"Shorten retention","tracker_monthly_usd":700,"tracker_status":"Open","tracker_date":null,"label":"open","verified":false,"live":"retention never expires","our_finding":"COST-AWS-002","confirmed":false,"extra_monthly_usd":200,"note":null}'
jq --argjson n "$NEW" '.items += [$n] | .totals.tracker=1670 | .totals.open=1350 | .totals.counts.open=3 | .extra.pending=250 | .combined_range.stretch=1350' "$W/good.json" > "$W/t.json"
ok "pending extra behind an open decision adds 0 to realistic"
jq --argjson n "$NEW" '.items += [$n] | .totals.tracker=1670 | .totals.open=1350 | .totals.counts.open=3 | .extra.pending=250 | .combined_range.realistic=725 | .combined_range.stretch=1350' "$W/good.json" > "$W/t.json"
bad "pending extra behind an open decision counted at half in realistic"

# The workbook shows the comparison only as computed, and refuses a typed range.
if command -v python3 >/dev/null; then
  R="$W/run"; mkdir -p "$R"; cp "$W/findings.json" "$R/"; cp "$W/good.json" "$R/tracker-comparison.json"
  python3 "$ROOT/report-standard/cost-workbook.py" write "$R" >/dev/null || fail "writer failed with a tracker comparison"
  python3 -c 'import sys,zipfile; sys.exit(0 if b"name=\"Tracker comparison\"" in zipfile.ZipFile(sys.argv[1]).read("xl/workbook.xml") else 1)' "$R/cost-workbook.xlsx" || fail "no Tracker comparison sheet"
  grep -q "low \$600, realistic \$625, stretch \$1,150" "$R/cost-summary.pdf" || fail "PDF lacks the combined range"
  grep -q "Marked done, not applied" "$R/sheets/tracker-comparison.csv" || fail "derived CSV lacks the done-not-applied row"
  jq '.totals.done=99999 | .totals.counts.open=null' "$W/good.json" > "$R/tracker-comparison.json"
  python3 "$ROOT/report-standard/cost-workbook.py" write "$R" >/dev/null || fail "writer failed on typed totals it should recompute"
  grep -q "Already done since your tracker started: \$300 a month" "$R/cost-summary.pdf" || fail "PDF printed a typed total"
  jq '.items[0].label=null' "$W/good.json" > "$R/tracker-comparison.json"
  if python3 "$ROOT/report-standard/cost-workbook.py" write "$R" 2>"$W/err" >/dev/null; then fail "writer accepted an item with no label"; fi
  grep -q "refused: a tracker item has no valid label" "$W/err" || fail "no clean refusal for a missing label: $(cat "$W/err")"
  jq '.combined_range.stretch=2000' "$W/good.json" > "$R/tracker-comparison.json"
  if python3 "$ROOT/report-standard/cost-workbook.py" write "$R" 2>"$W/err" >/dev/null; then fail "writer printed a typed combined range"; fi
  grep -q "combined_range stretch" "$W/err" || fail "refusal did not name the range: $(cat "$W/err")"
  [ ! -e "$R/cost-workbook.xlsx" ] || fail "workbook left behind after a refusal"
fi

echo "PASS: tracker comparison: labels, live reads, counts once, computed totals and range"
