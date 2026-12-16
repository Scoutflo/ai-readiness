#!/bin/sh
# report-standard/ledger-update.sh and check-ledger.sh on synthetic runs: the savings
# ledger records what each recommendation promised, what was done, what a live read
# confirmed and what the bill shows, and never loses or rewrites any of it.
# Set LEDGER_SH=dash to run the scripts under another POSIX shell.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d); trap '[ -n "${KEEP:-}" ] || rm -rf "$W"' EXIT
SH=${LEDGER_SH:-sh}
UPD="$ROOT/report-standard/ledger-update.sh"
CHK="$ROOT/report-standard/check-ledger.sh"
fail() { echo "FAIL: $1"; exit 1; }
LED="$W/audits/cost/cost/savings-ledger.json"

# The run's findings: the workbook test's fixture (counted rows COST-AWS-001 and
# COST-AWS-002, overlap COST-AWS-003), stamped 0.1.262, with resource_ids and one
# more counted row on two volumes (ids deliberately unsorted).
sed -n '/^cat > "\$RUN\/findings.json" <<.JSON.$/,/^JSON$/p' "$ROOT/tests/test-cost-workbook.sh" | sed '1d;$d' > "$W/base.json"
jq -e '.findings | length == 4' "$W/base.json" >/dev/null || fail "fixture extraction"
mkdir -p "$W/run1" "$W/run2" "$W/run3" "$W/old"
jq '.toolkit_version = "0.1.262"
    | .findings[0].resource_ids = ["i-synthetic-1"]
    | .findings[1].resource_ids = ["/synthetic/app"]
    | .findings[2].resource_ids = ["i-synthetic-1"]
    | .findings += [{"id":"COST-AWS-005","title":"Delete unattached volumes","provider":"aws","area":"cost-optimization","signal":"orphaned-storage",
        "status":"validated-live","affected":[{"id":"vol-synthetic-2"},{"id":"vol-synthetic-1"}],"resource_ids":["vol-synthetic-2","vol-synthetic-1"],
        "estimated_monthly_savings_usd":null,"savings_source":null,
        "evidence":[{"check":"COST-AWS-020","command":"aws ec2 describe-volumes","observed":"state available"}],
        "recommendation":"Snapshot, then delete","savings_range":{"low":50,"realistic":60,"stretch":70,"currency":"USD","rule":"midpoint"},
        "figure_label":"estimated","timing":"this-quarter","decision":null,"gate":null,"double_count_of":null}]
    | .summary.opportunities_total = 5 | .summary.presence_fact_opportunities = 4
    | .summary.savings_build_up |= (.low = 450 | .realistic = 460 | .stretch = 970 | .rows = 3
        | .by_timing.this_quarter = {"low":450,"realistic":460,"stretch":470})' "$W/base.json" > "$W/run1/findings.json"
# check-cost.sh learns the resource_ids rule in the same release; report, do not depend on it.
sh "$ROOT/report-standard/check-cost.sh" "$W/run1/findings.json" >/dev/null 2>&1 || echo "note: check-cost.sh does not accept the run-1 fixture here"
# Run 2: COST-AWS-001's range changed; COST-AWS-005 is no longer listed.
jq '.run_date = "2026-02-15" | .generated_at = "2026-02-15T10:00:00Z"
    | .findings[0].savings_range |= (.low = 300 | .realistic = 350 | .stretch = 400)
    | .findings |= map(select(.id != "COST-AWS-005"))' "$W/run1/findings.json" > "$W/run2/findings.json"
jq '.run_date = "2026-05-15" | .generated_at = "2026-05-15T10:00:00Z"' "$W/run2/findings.json" > "$W/run3/findings.json"
cp "$W/base.json" "$W/old/findings.json"   # an older run: counted rows have no resource_ids

K1="COST-AWS-001|i-synthetic-1"; K2="COST-AWS-002|/synthetic/app"; K5="COST-AWS-005|vol-synthetic-1,vol-synthetic-2"
run()     { "$SH" "$UPD" "$@" >"$W/out" 2>&1 || fail "ledger-update $1 failed: $(cat "$W/out")"; }
refused() { why=$1; want=$2; shift 2; set +e; "$SH" "$UPD" "$@" >"$W/out" 2>&1; rc=$?; set -e
            [ "$rc" = 2 ] || fail "not refused (exit $rc): $why: $(cat "$W/out")"; grep -qF "LEDGER-REFUSED: " "$W/out" && grep -qF -- "$want" "$W/out" || fail "refusal for '$why' did not say '$want': $(cat "$W/out")"; }
q()       { jq -r "$1" "$LED"; }
check()   { "$SH" "$CHK" "$@" >"$W/cout" 2>&1 || fail "check-ledger failed: $(cat "$W/cout")"; }
snap()    { cp "$LED" "$W/$1.json"; }

# --- an older run: rows are skipped with a warning, not an error
run sync "$W/old" "$W/old-ledger.json"
[ "$(grep -c '^LEDGER-SKIP' "$W/out")" = 2 ] || fail "expected 2 LEDGER-SKIP lines: $(cat "$W/out")"
grep -q "LEDGER-SYNC: 0 entries (0 new, 0 revised), 0 on the worklist" "$W/out" || fail "old run summary: $(cat "$W/out")"

# --- first sync: proposed entries, worklist and CSV
run sync "$W/run1" "$LED"
grep -q "LEDGER-SYNC: 3 entries (3 new, 0 revised), 0 on the worklist" "$W/out" || fail "run 1 summary: $(cat "$W/out")"
[ "$(q '[.entries[] | select(.status == "proposed" and .proposed_on == "2026-01-15")] | length')" = 3 ] || fail "run 1 entries not proposed"
[ "$(q '.entries[] | select(.finding_id == "COST-AWS-005") | .key')" = "$K5" ] || fail "resource_ids not sorted into the key"
[ "$(q '.entries[] | select(.finding_id == "COST-AWS-003") | .key' | wc -l | tr -d ' ')" = 0 ] || fail "overlap row entered the ledger"
[ "$(q '.totals.promised_open_realistic')" = 460 ] || fail "promised total after run 1"
[ "$(jq '.items | length' "$W/run1/ledger-worklist.json")" = 0 ] || fail "run 1 worklist not empty"
head -1 "$W/run1/sheets/ledger.csv" | grep -q '^"Recommendation","Finding","Resources","Proposed","Promised realistic $/month","Status","Verified on","Realised $/month","How measured"$' || fail "CSV header: $(head -1 "$W/run1/sheets/ledger.csv")"
grep -q '"Delete unattached volumes","COST-AWS-005","vol-synthetic-1 vol-synthetic-2","2026-01-15",60,"proposed"' "$W/run1/sheets/ledger.csv" || fail "CSV row"
check "$LED" --findings "$W/run1/findings.json"
snap r1
# Syncing the same run again changes nothing.
run sync "$W/run1" "$LED"
grep -q "(0 new, 0 revised)" "$W/out" || fail "re-sync was not a no-op: $(cat "$W/out")"
[ "$(jq -c '.entries' "$LED")" = "$(jq -c '.entries' "$W/r1.json")" ] || fail "re-sync changed entries"

# --- second run: a changed range adds revised, promised stays; a missing row goes on the worklist
run sync "$W/run2" "$LED"
grep -q "LEDGER-SYNC: 3 entries (0 new, 1 revised), 1 on the worklist" "$W/out" || fail "run 2 summary: $(cat "$W/out")"
[ "$(q '.entries[] | select(.finding_id == "COST-AWS-001") | .promised.realistic')" = 400 ] || fail "promised was rewritten"
[ "$(q '.entries[] | select(.finding_id == "COST-AWS-001") | .events[-1] | "\(.type) \(.range.realistic)"')" = "revised 350" ] || fail "no revised event"
[ "$(q '.entries[] | select(.finding_id == "COST-AWS-001") | .status')" = proposed ] || fail "revised changed the status"
[ "$(q '.entries[] | select(.finding_id == "COST-AWS-005") | .last_seen_run')" = 2026-01-15 ] || fail "last_seen_run moved for a row not in run 2"
jq -e --arg k "$K5" '.items == [{"key":$k,"status":"proposed","why":"not in this run: check live"}]' "$W/run2/ledger-worklist.json" >/dev/null || fail "worklist: $(cat "$W/run2/ledger-worklist.json")"
check "$LED" --previous "$W/r1.json" --findings "$W/run2/findings.json"
snap r2
refused "an older run after a newer one" "older than the ledger's last run" sync "$W/run1" "$LED"
run sync "$W/run2" "$LED"; grep -q "(0 new, 0 revised)" "$W/out" || fail "re-sync of run 2 added a second revised event"

# --- events: applied -> verified (needs --live) -> realised (usage-type = attributed)
run event "$LED" "$K1" applied --on 2026-02-20 --by "the platform owner" --note "owner reported the change"
refused "verified without --live" "verified needs --live" event "$LED" "$K1" verified --on 2026-03-01
refused "realise before verified" "no live read, no realised saving" realise "$LED" "$K1" 280 usage-type 2026-03 2026-04 --on 2026-05-05
refused "realised through event" "record a realised figure with" event "$LED" "$K1" realised --on 2026-03-01
refused "unknown key" "unknown key" event "$LED" "COST-AWS-404|i-none" applied --on 2026-03-01
refused "unknown type" "unknown event type 'finished'" event "$LED" "$K1" finished --on 2026-03-01
refused "backdated event" "before this entry's last event" event "$LED" "$K1" accepted --on 2026-02-01
refused "superseded without successor" "superseded needs --successor" event "$LED" "$K2" superseded --on 2026-03-01
refused "unknown method" "method must be" realise "$LED" "$K1" 280 guess 2026-03 2026-04
run event "$LED" "$K1" verified --on 2026-03-01 --live "instance now one size smaller"
[ "$(q '.entries[] | select(.finding_id == "COST-AWS-001") | .status')" = verified ] || fail "not verified"
refused "verify twice" "cannot verify an entry that is verified" event "$LED" "$K1" verified --on 2026-03-02 --live "again"
refused "realise with to before from" "is before from" realise "$LED" "$K1" 280 usage-type 2026-04 2026-03 --on 2026-05-05
# Only full months after the verification (2026-03-01), and only finished months.
refused "realise from before the verification" "measure only full months after the change" realise "$LED" "$K1" 280 usage-type 2025-01 2025-02 --on 2026-05-05
refused "realise from the verification month" "measure only full months after the change" realise "$LED" "$K1" 280 usage-type 2026-03 2026-04 --on 2026-05-05
refused "realise to the current month" "is not a finished month" realise "$LED" "$K1" 280 usage-type 2026-04 2026-05 --on 2026-05-05
refused "realise into the future" "is not a finished month" realise "$LED" "$K1" 280 usage-type 2026-04 2027-06 --on 2026-05-05
run realise "$LED" "$K1" 280 usage-type 2026-04 2026-04 --on 2026-05-05 --note "Cost Explorer usage type before and after"
[ "$(q '.entries[] | select(.finding_id == "COST-AWS-001") | "\(.status) \(.realised.confidence) \(.realised.monthly_usd)"')" = "realised attributed 280" ] || fail "realised entry"
[ "$(q '"\(.totals.realised_attributed) \(.totals.realised_measured) \(.totals.promised_open_realistic) \(.totals.counts.realised)"')" = "280 0 60 1" ] || fail "totals after realise: $(q -c .totals)"
# A resource seen gone live may go straight to verified, with --live.
run event "$LED" "$K5" verified --on 2026-03-01 --live "volumes not found"
run event "$LED" "$K2" applied --on 2026-03-02 --by "the platform owner"
check "$LED" --previous "$W/r2.json"

# --- forward-only status moves
refused "a backward move" "status moves only forward" event "$LED" "$K1" accepted --on 2026-05-06
refused "rejecting a verified entry" "status moves only forward" event "$LED" "$K5" rejected --on 2026-05-06

# --- third run: applied without verified goes on the worklist; so does a realised entry
# the run lists again (the waste came back); a verified entry no longer listed does not.
run sync "$W/run3" "$LED"
grep -q "2 on the worklist" "$W/out" || fail "run 3 summary: $(cat "$W/out")"
jq -e --arg k1 "$K1" --arg k2 "$K2" '.items == [{"key":$k1,"status":"realised","why":"listed again after verified: check live for a revert"},
                                                {"key":$k2,"status":"applied","why":"applied, not verified"}]' "$W/run3/ledger-worklist.json" >/dev/null || fail "run 3 worklist: $(cat "$W/run3/ledger-worklist.json")"
grep -q '"Rightsize web servers","COST-AWS-001","i-synthetic-1","2026-01-15",400,"realised","2026-03-01",280,"usage-type, attributed, 2026-04 to 2026-04"' "$W/run3/sheets/ledger.csv" || fail "CSV realised row: $(cat "$W/run3/sheets/ledger.csv")"
grep -q '"Realised $/month to date, attributed","","","","","","",280' "$W/run3/sheets/ledger.csv" || fail "CSV totals"
check "$LED" --previous "$W/r1.json" --findings "$W/run3/findings.json"
snap good
[ -z "$(find "$W/audits" -name '.ledger-tmp.*')" ] || fail "temp file left beside the ledger"

# --- check-ledger refuses each misstatement. Each line: why ~ expected message ~ jq mutation
# applied to the good ledger ~ option (prev = check with --previous good, fnd = --findings run 3).
i=0
while IFS='~' read -r why msg mut opt; do
  [ -n "$why" ] || continue
  i=$((i + 1))
  jq "$mut" "$W/good.json" > "$W/m$i.json"
  case "$opt" in
    prev) set -- --previous "$W/good.json" ;;
    fnd)  set -- --findings "$W/run3/findings.json" ;;
    *)    set -- ;;
  esac
  if "$SH" "$CHK" "$W/m$i.json" "$@" >"$W/cout" 2>&1; then fail "check-ledger accepted: $why"; fi
  grep -q "LEDGER-FAIL: .*$msg" "$W/cout" || fail "check-ledger did not say '$msg' for: $why: $(cat "$W/cout")"
done <<'M'
status not the last event~is not the last status event~(.entries[0].status) = "applied"
realised without verified~without a verified event before it~(.entries[] | select(.finding_id == "COST-AWS-001") | .events) |= map(select(.type != "verified"))
wrong confidence~gives confidence attributed~(.entries[] | select(.finding_id == "COST-AWS-001") | .realised.confidence) = "measured"
realised total typed~totals.realised_attributed=300~.totals.realised_attributed = 300
promised total typed~totals.promised_open_realistic~.totals.promised_open_realistic = 999
count typed~totals.counts.verified~.totals.counts.verified = 0
an event removed vs previous~an event was removed~(.entries[] | select(.finding_id == "COST-AWS-002") | .events) |= .[0:1]~prev
an event rewritten vs previous~an earlier event was rewritten~(.entries[] | select(.finding_id == "COST-AWS-002") | .events[0].note) = "edited"~prev
promised changed vs previous~promised changed~(.entries[] | select(.finding_id == "COST-AWS-002") | .promised.realistic) = 1~prev
entry removed vs previous~was removed; entries are never deleted~.entries |= map(select(.finding_id != "COST-AWS-005"))~prev
counted row missing vs findings~has no ledger entry~.entries |= map(select(.finding_id != "COST-AWS-002"))~fnd
last_seen_run stale vs findings~but run 2026-05-15 lists it~(.entries[] | select(.finding_id == "COST-AWS-002") | .last_seen_run) = "2026-02-15"~fnd
key not finding_id and sorted ids~key must be finding_id~(.entries[] | select(.finding_id == "COST-AWS-005") | .key) = "COST-AWS-005|vol-synthetic-2,vol-synthetic-1"
duplicate key~appears 2 times~.entries += [.entries[0]]
events out of date order~must be in date order~(.entries[] | select(.finding_id == "COST-AWS-002") | .events[-1].on) = "2026-01-01"
verified without live~says what the live read showed~(.entries[] | select(.finding_id == "COST-AWS-005") | .events[-1].live) = null
realised figure with no realised event~needs a realised event~(.entries[] | select(.finding_id == "COST-AWS-005") | .realised) = {"monthly_usd":1,"method":"usage-type","confidence":"attributed","measured_from":"2026-03","measured_to":"2026-04","note":null}
realised event with no figure~needs the realised figure~(.entries[] | select(.finding_id == "COST-AWS-001") | .realised) = null
unknown status~is not one of~(.entries[0].status) = "done"
superseded with unknown successor~existing successor key~(.entries[] | select(.finding_id == "COST-AWS-002")) |= (.events += [{"on":"2026-06-01","run":"2026-06-01","type":"superseded","by":null,"live":null,"note":null,"successor":"COST-AWS-404|x"}] | .status = "superseded")
wrong schema~schema must be~.schema = "x"
measured from the verification month~must be after the month of the verification~(.entries[] | select(.finding_id == "COST-AWS-001") | .realised.measured_from) = "2026-03"
illegal status move~applied to accepted on 2026-06-01 is not an allowed status move~(.entries[] | select(.finding_id == "COST-AWS-002")) |= (.events += [{"on":"2026-06-01","run":"2026-06-01","type":"accepted","by":null,"live":null,"note":null}] | .status = "accepted")
M
[ "$i" -ge 23 ] || fail "mutation table did not run"

# --- a reverted entry may be applied again; nothing moves after gone
ALT="$W/alt/savings-ledger.json"; mkdir -p "$W/alt"; cp "$W/good.json" "$ALT"
"$SH" "$UPD" event "$ALT" "$K5" reverted --on 2026-06-01 --live "volumes back" >"$W/out" 2>&1 || fail "revert: $(cat "$W/out")"
"$SH" "$UPD" event "$ALT" "$K5" applied --on 2026-06-02 >"$W/out" 2>&1 || fail "re-apply after revert: $(cat "$W/out")"
"$SH" "$UPD" event "$ALT" "$K5" gone --on 2026-06-03 --live "volumes not found" >"$W/out" 2>&1 || fail "gone: $(cat "$W/out")"
refused "a move after gone" "status moves only forward" event "$ALT" "$K5" applied --on 2026-06-04

# --- one writer at a time: a held lock refuses, a stale one is cleared with a message
mkdir "$ALT.lock"; date -u +%s > "$ALT.lock/since"; cp "$ALT" "$W/alt-before.json"
refused "a held lock" "ledger busy" event "$ALT" "$K2" verified --on 2026-06-05 --live "retention now 30 days"
cmp -s "$ALT" "$W/alt-before.json" || fail "a busy refusal changed the ledger"
[ -d "$ALT.lock" ] || fail "a refused writer removed someone else's lock"
echo 0 > "$ALT.lock/since"
"$SH" "$UPD" event "$ALT" "$K2" verified --on 2026-06-05 --live "retention now 30 days" >"$W/out" 2>&1 || fail "stale lock not cleared: $(cat "$W/out")"
grep -q "LEDGER-WARN: removing a stale lock" "$W/out" || fail "no message for a stale lock"
[ ! -e "$ALT.lock" ] || fail "lock left behind after a write"
refused "a refused write" "come from a run" event "$ALT" "$K2" proposed --on 2026-06-06
[ ! -e "$ALT.lock" ] || fail "lock left behind after a refusal"

# --- one ledger per target
jq '.target = "other-target"' "$W/run3/findings.json" > "$W/alt/findings.json"
refused "a ledger for another target" "use one ledger file per target (check SCOUTFLO_LEDGER_FILE" sync "$W/alt" "$LED"

# --- declared intent (business context): a declared standby is not an open saving
I="$W/int/savings-ledger.json"; mkdir -p "$W/intA" "$W/intB" "$W/intC" "$W/intD"
DECL='{"reason":"standby","why":"warm spare for failover","owner":"the platform owner","review_by":"2026-06-30","applied":true,"priced":true}'
cp "$W/run1/findings.json" "$W/intA/findings.json"
jq --argjson d "$DECL" '.run_date = "2026-02-15" | .generated_at = "2026-02-15T10:00:00Z"
    | .findings |= map(if .id == "COST-AWS-005" or .id == "COST-AWS-002" then .intent = $d | .savings_range = null else . end)' "$W/run1/findings.json" > "$W/intB/findings.json"
jq '.run_date = "2026-07-15" | .generated_at = "2026-07-15T10:00:00Z"' "$W/run1/findings.json" > "$W/intC/findings.json"
jq '.run_date = "2026-08-15" | .generated_at = "2026-08-15T10:00:00Z"' "$W/run1/findings.json" > "$W/intD/findings.json"
qi() { jq -r "$1" "$I"; }
run sync "$W/intA" "$I"
run event "$I" "$K2" applied --on 2026-02-01 --by "the platform owner"
cp "$I" "$W/intA.json"
run sync "$W/intB" "$I"
grep -q "LEDGER-INTENT $K5: rejected (declared standby by the platform owner until 2026-06-30)" "$W/out" || fail "no LEDGER-INTENT line: $(cat "$W/out")"
[ "$(qi '.entries[] | select(.finding_id == "COST-AWS-005") | "\(.status) \(.events[-1].by)"')" = "rejected business-context" ] || fail "declared open entry not rejected"
[ "$(qi '.totals.promised_open_realistic')" = 400 ] || fail "a declared standby still counts as open: $(qi .totals.promised_open_realistic)"
[ "$(qi '.entries[] | select(.finding_id == "COST-AWS-002") | .status')" = applied ] || fail "a declared applied entry was changed"
jq -e --arg k "$K2" '.items == [{"key":$k,"status":"applied","why":"declared intent on an applied/verified item: check"}]' "$W/intB/ledger-worklist.json" >/dev/null || fail "declared applied item not on the worklist: $(cat "$W/intB/ledger-worklist.json")"
check "$I" --previous "$W/intA.json" --findings "$W/intB/findings.json"
cp "$I" "$W/intB.json"
refused "reopened through event" "come from a run" event "$I" "$K5" reopened --on 2026-03-01
# The declaration ended: the run counts the volumes again, and the entry reopens.
run sync "$W/intC" "$I"
grep -q "LEDGER-REOPENED $K5" "$W/out" || fail "no LEDGER-REOPENED line: $(cat "$W/out")"
[ "$(qi '.entries[] | select(.finding_id == "COST-AWS-005") | [.events[].type] | join(",")')" = "proposed,rejected,reopened" ] || fail "reopen events: $(qi -c '.entries[] | select(.finding_id == "COST-AWS-005") | .events')"
[ "$(qi '.entries[] | select(.finding_id == "COST-AWS-005") | .status')" = proposed ] || fail "reopened entry is not proposed"
[ "$(qi '.totals.promised_open_realistic')" = 460 ] || fail "reopened entry does not count again"
check "$I" --previous "$W/intB.json" --findings "$W/intC/findings.json"
# An owner's own rejection is not reopened by a later run.
run event "$I" "$K1" rejected --on 2026-07-20 --by "the platform owner" --note "kept for peak season"
run sync "$W/intD" "$I"
[ "$(qi '.entries[] | select(.finding_id == "COST-AWS-001") | .status')" = rejected ] || fail "an owner's rejection was reopened"
# The gate accepts reopened only after rejected.
jq '(.entries[] | select(.finding_id == "COST-AWS-005") | .events[1].type) = "accepted"' "$I" > "$W/bad.json"
if "$SH" "$CHK" "$W/bad.json" >"$W/cout" 2>&1; then fail "check-ledger accepted reopened after accepted"; fi
grep -q "accepted to reopened on 2026-07-15 is not an allowed status move" "$W/cout" || fail "reopened after accepted: $(cat "$W/cout")"
jq '(.entries[] | select(.finding_id == "COST-AWS-005") | .status) = "reopened"' "$I" > "$W/bad.json"
if "$SH" "$CHK" "$W/bad.json" >"$W/cout" 2>&1; then fail "check-ledger accepted status reopened"; fi

# --- the updater checks before it writes: a ledger edited by hand is refused, not extended
jq '(.entries[] | select(.finding_id == "COST-AWS-001") | .status) = "verified"' "$W/good.json" > "$LED"
refused "a hand-edited ledger" "would fail check-ledger.sh" event "$LED" "$K2" verified --on 2026-06-01 --live "resource resized"
cmp -s "$LED" "$W/good.json" && fail "fixture mutation did not apply"
jq '(.entries[] | select(.finding_id == "COST-AWS-001") | .status) = "verified"' "$W/good.json" | cmp -s - "$LED" || fail "a refused write changed the ledger"

# --- the workbook writer picks the ledger up as an extra sheet
if command -v python3 >/dev/null; then
  python3 "$ROOT/report-standard/cost-workbook.py" write "$W/run1" >/dev/null || fail "workbook writer failed with a ledger sheet"
  python3 -c 'import sys,zipfile; sys.exit(0 if b"name=\"Ledger\"" in zipfile.ZipFile(sys.argv[1]).read("xl/workbook.xml") else 1)' "$W/run1/cost-workbook.xlsx" || fail "no Ledger sheet in the workbook"
fi

echo "PASS: savings ledger: sync, worklist, events, realise, append-only gate ($i mutations refused)"
