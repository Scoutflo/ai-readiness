#!/bin/sh
# test-audit-cost-history.sh
# Runs the audit-cost Phase 4 run-history function (the lines between the
# "# >>> cost-run-history" and "# <<< cost-run-history" markers in
# skills/audit-cost/SKILL.md) against synthetic run folders. It proves:
#   1. history.jsonl gets one line per run date, and a re-run on the same date
#      replaces that line instead of adding a second one;
#   2. the first run writes changes.json with first_run true and says so in report.md;
#   3. a second run classifies findings as new / unchanged / regressed / resolved by
#      key (id + sorted resource_ids, else id + sorted affected);
#   4. report.md gets "Since the last run" and "Trend" sections once, even on re-run.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SKILL="$ROOT/skills/audit-cost/SKILL.md"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fail() { echo "FAIL: $1" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 0; }

awk '/^# >>> cost-run-history/{on=1} on{print} /^# <<< cost-run-history/{on=0}' "$SKILL" > "$WORK/fn.sh"
grep -q '^cost_run_history()' "$WORK/fn.sh" || fail "run-history function not found between its markers in SKILL.md"
grep -q 'cost_run_history "$OUT"' "$SKILL" || fail "the Phase 4 block does not call cost_run_history"

# Synthetic findings: f <toolkit_version> <findings-json-array> <realistic>
f() {
  jq -n --arg v "$1" --argjson fs "$2" --argjson r "$3" '{schema:"scoutflo-cost/v1", toolkit_version:$v, target:"cost",
    findings:$fs, summary:{opportunities_total:($fs|length), monthly_savings_identified_usd:100,
    savings_build_up:{realistic:$r}, observed_monthly_spend:{amount:3000,currency:"USD"}}}'
}
row() { # id realistic resource_ids-json affected-json
  jq -n --arg id "$1" --argjson r "$2" --argjson ids "$3" --argjson aff "$4" \
    '{id:$id, affected:$aff, savings_range:{low:0,realistic:$r,stretch:$r}, estimated_monthly_savings_usd:null}
     + (if $ids == null then {} else {resource_ids:$ids} end)'
}
A=$(row COST-AWS-001 50 '["vol-b","vol-a"]' '["vol-a (gp2)"]')
B=$(row COST-AWS-002 20 null '["bucket-one"]')
C=$(row COST-AWS-003 10 '["i-1"]' '["i-1"]')
B2=$(row COST-AWS-002 35 null '["bucket-one"]')
A2=$(row COST-AWS-001 50 '["vol-a","vol-b"]' '["vol-a (gp3 now)"]')
D=$(row COST-AWS-004 5 '["eip-1"]' '["eip-1"]')

run() { # date findings
  mkdir -p "$WORK/cost/$1"
  printf '%s\n' "$2" > "$WORK/cost/$1/findings.json"
  printf '# Cost report\n\nbody\n' > "$WORK/cost/$1/report.md"
  (. "$WORK/fn.sh"; cost_run_history "$WORK/cost/$1") || fail "cost_run_history failed for $1"
}
H="$WORK/cost/history.jsonl"

echo "Test 1: first run"
run 2026-11-01 "$(f 0.1.261 "[$A,$B,$C]" 80)"
[ "$(wc -l < "$H" | tr -d ' ')" = 1 ] || fail "first run did not write one history line"
jq -e '.run_date=="2026-11-01" and .toolkit_version=="0.1.261" and .opportunities_total==3 and .monthly_savings_identified_usd==100 and .realistic==80 and .observed_spend==3000' "$H" >/dev/null \
  || fail "history line fields wrong: $(cat "$H")"
jq -e '.first_run==true and .previous_run_date==null and .counts=={new:0,unchanged:0,regressed:0,resolved:0}' "$WORK/cost/2026-11-01/changes.json" >/dev/null \
  || fail "first-run changes.json wrong: $(cat "$WORK/cost/2026-11-01/changes.json")"
grep -q 'First run for this target' "$WORK/cost/2026-11-01/report.md" || fail "first-run text missing from report.md"
echo "PASS"

echo "Test 2: same-date re-run replaces its history line"
run 2026-11-01 "$(f 0.1.261 "[$A,$B,$C]" 90)"
[ "$(wc -l < "$H" | tr -d ' ')" = 1 ] || fail "same-date re-run duplicated the history line"
jq -e '.realistic==90' "$H" >/dev/null || fail "same-date re-run kept the old line"
echo "PASS"

echo "Test 3: second run classifies new / unchanged / regressed / resolved"
# A2: same id, same resource_ids in another order, different affected text -> unchanged.
# B2: same id + affected, larger realistic -> regressed. C gone -> resolved. D -> new.
run 2026-12-01 "$(f 0.1.262 "[$A2,$B2,$D]" 90)"
CH="$WORK/cost/2026-12-01/changes.json"
jq -e '.first_run==false and .previous_run_date=="2026-11-01"' "$CH" >/dev/null || fail "previous run not found: $(cat "$CH")"
jq -e '.counts=={new:1,unchanged:1,regressed:1,resolved:1}' "$CH" >/dev/null || fail "wrong counts: $(jq -c .counts "$CH")"
jq -e '.new[0].id=="COST-AWS-004" and .unchanged[0].id=="COST-AWS-001" and .resolved[0].id=="COST-AWS-003"' "$CH" >/dev/null || fail "wrong classes: $(cat "$CH")"
jq -e '.regressed[0] | .id=="COST-AWS-002" and .previous==20 and .figure==35' "$CH" >/dev/null || fail "regression figures wrong"
jq -e '.unchanged[0].key=="COST-AWS-001 | vol-a, vol-b"' "$CH" >/dev/null || fail "key does not sort resource_ids"
[ "$(wc -l < "$H" | tr -d ' ')" = 2 ] || fail "second date did not add a history line"
R="$WORK/cost/2026-12-01/report.md"
grep -q '^## Since the last run$' "$R" || fail "Since the last run section missing"
grep -q '1 new, 1 unchanged, 1 regressed (larger figure), 1 resolved' "$R" || fail "counts line missing"
grep -q '^- resolved: COST-AWS-003 | i-1$' "$R" || fail "resolved key not listed"
grep -q '^| 2026-11-01 | 0.1.261 | 3 | 100 | 90 | 3000 |$' "$R" || fail "trend row missing"
echo "PASS"

echo "Test 4: re-running on the same day keeps one copy of the generated sections"
cost_once() { grep -c '^## Since the last run$' "$R"; }
(. "$WORK/fn.sh"; cost_run_history "$WORK/cost/2026-12-01") || fail "re-run failed"
[ "$(cost_once)" = 1 ] || fail "report.md has the generated section more than once"
grep -q '^body$' "$R" || fail "re-run lost the report body"
[ "$(wc -l < "$H" | tr -d ' ')" = 2 ] || fail "re-run changed the history line count"
echo "PASS"

echo "Test 5: trend shows only the last six runs"
for d in 01 02 03 04 05 06 07; do run "2027-01-$d" "$(f 0.1.262 "[$D]" 5)"; done
R7="$WORK/cost/2027-01-07/report.md"
[ "$(grep -c '^| 20' "$R7")" = 6 ] || fail "trend did not keep six rows"
grep -q '^| 2027-01-01 |' "$R7" && fail "trend kept a seventh-oldest row"
echo "PASS"

echo "Test 6: a broken findings.json is fail-soft (function returns non-zero, history untouched)"
before=$(cksum < "$H")
mkdir -p "$WORK/cost/2027-02-01"; printf 'not json\n' > "$WORK/cost/2027-02-01/findings.json"
if (. "$WORK/fn.sh"; cost_run_history "$WORK/cost/2027-02-01") 2>/dev/null; then fail "broken findings reported success"; fi
[ "$(cksum < "$H")" = "$before" ] || fail "broken findings changed history.jsonl"
echo "PASS"
echo "All run-history tests passed."
