#!/bin/sh
# schedule-audits: the monthly cost/savings-ledger job, checked without installs,
# containers or GitHub Actions.
#   - the crontab wrapper runs against stub `claude` binaries in a fresh HOME:
#     a run that fails after damaging the ledger is still checked against the copy;
#     a missing jq stops the wrapper before the headless run; a clean run passes;
#   - the post-run verify block runs in a fresh shell and finds the ledger through
#     ~/.scoutflo/env, asserting this month's run;
#   - the GitHub Actions job references secrets by name only, its run bodies parse
#     under sh -n, and it states the OIDC permission a credential step needs;
#   - the skill speaks to "you", not about "the customer".
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SKILL="${SCHEDULE_SKILL:-$ROOT/skills/schedule-audits/SKILL.md}"  # override to test another copy
W=$(mktemp -d); trap '[ -n "${KEEP:-}" ] || rm -rf "$W"' EXIT
fail() { echo "FAIL: $1"; exit 1; }
pass() { echo "ok: $1"; }

# First fenced block of <lang> after the first line matching <pattern>.
block_after() {
  awk -v pat="$1" -v lang="$2" '
    !found && index($0, pat) { found = 1; next }
    found && !inb && $0 == "```" lang { inb = 1; next }
    inb && $0 == "```" { exit }
    inb { print }' "$SKILL"
}

block_after '### Crontab: a monthly ledger entry' bash > "$W/wrapper.sh"
head -1 "$W/wrapper.sh" | grep -q '^#!/bin/sh' || fail "wrapper block not found"
sh -n "$W/wrapper.sh" || fail "wrapper does not parse"
grep -q '^PROJECT_DIR=' "$W/wrapper.sh" && grep -q '^CLAUDE_BIN=' "$W/wrapper.sh" || fail "wrapper placeholders moved"

# A valid ledger: the schema example from the report standard.
sed -n '/^## Schema$/,/^### /p' "$ROOT/report-standard/savings-ledger.md" \
  | awk '/^```json$/{f=1;next} /^```$/{if(f)exit} f' > "$W/ledger.json"
sh "$ROOT/report-standard/check-ledger.sh" "$W/ledger.json" >/dev/null || fail "fixture ledger is not valid"

# Fresh HOME with the env file and an installed plugin's check-ledger.sh.
setup_home() {
  H="$W/$1"; rm -rf "$H"
  mkdir -p "$H/.scoutflo" "$H/proj" "$H/audits/cost/label-one" \
           "$H/.claude/plugins/cache/scoutflo/1/report-standard"
  cp "$ROOT/report-standard/check-ledger.sh" "$H/.claude/plugins/cache/scoutflo/1/report-standard/"
  printf 'export SCOUTFLO_AUDIT_DIR="%s"\n' "$H/audits" > "$H/.scoutflo/env"
  cp "$W/ledger.json" "$H/audits/cost/label-one/savings-ledger.json"
  sed -e "s|^PROJECT_DIR=.*|PROJECT_DIR=\"$H/proj\"|" -e "s|^CLAUDE_BIN=.*|CLAUDE_BIN=\"$H/claude\"|" \
    "$W/wrapper.sh" > "$H/.scoutflo/cost-ledger-run.sh"
}
stub_claude() { # $1 = body run by the stub
  printf '#!/bin/sh\necho "target=$SCOUTFLO_TARGET" > "$HOME/claude-ran"\n%s\n' "$1" > "$H/claude"
  chmod 755 "$H/claude"
}
LED_REL=audits/cost/label-one/savings-ledger.json

# 1. A run that damages the ledger and then fails is still checked.
setup_home damaged
stub_claude 'L="$SCOUTFLO_AUDIT_DIR/cost/label-one/savings-ledger.json"; jq ".entries = []" "$L" > "$L.tmp" && mv "$L.tmp" "$L"; exit 3'
RC=0; OUT=$(HOME="$H" sh "$H/.scoutflo/cost-ledger-run.sh" label-one 2>&1) || RC=$?
[ "$RC" -ne 0 ] || fail "damaged run exited 0"
echo "$OUT" | grep -q 'LEDGER CHECK FAILED' || { echo "$OUT"; fail "a failed run that damaged the ledger skipped the ledger check"; }
grep -q 'target=label-one' "$H/claude-ran" || fail "target label not passed to the run"
ls "$H/audits/cost/label-one/" | grep -q 'savings-ledger.json.before-' || fail "no before copy kept"
pass "failed run that damaged the ledger is still checked and stops"

# 2. A failed run that left the ledger intact: check passes, wrapper still fails.
setup_home failed-clean
stub_claude 'exit 4'
RC=0; OUT=$(HOME="$H" sh "$H/.scoutflo/cost-ledger-run.sh" label-one 2>&1) || RC=$?
[ "$RC" -ne 0 ] || fail "failed run reported success"
echo "$OUT" | grep -q 'LEDGER-OK' || { echo "$OUT"; fail "ledger not checked after a failed run"; }
pass "failed run with an intact ledger: checked, still reported as failed"

# 3. A clean run passes.
setup_home clean
stub_claude 'exit 0'
OUT=$(HOME="$H" sh "$H/.scoutflo/cost-ledger-run.sh" label-one 2>&1) || { echo "$OUT"; fail "clean run failed"; }
echo "$OUT" | grep -q 'LEDGER-OK' || fail "clean run did not check the ledger"
pass "clean run checked and passes"

# 4. No jq on cron's PATH: stop before the headless run, not after it.
setup_home nojq
stub_claude 'exit 0'
mkdir -p "$W/bin"
for t in sh find ls head date cp cat mkdir rm mv mktemp; do
  p=$(command -v "$t") && ln -sf "$p" "$W/bin/$t"
done
RC=0; OUT=$(HOME="$H" PATH="$W/bin" sh "$H/.scoutflo/cost-ledger-run.sh" label-one 2>&1) || RC=$?
[ "$RC" -ne 0 ] || fail "wrapper ran without jq"
[ ! -f "$H/claude-ran" ] || fail "wrapper started the headless run without jq on PATH"
pass "missing jq stops the wrapper before the run"

# 5. The verify block runs in a fresh shell from another directory and asserts this month.
block_after 'Verify after the first run' bash > "$W/verify.sh"
[ -s "$W/verify.sh" ] || fail "verify block not found"
setup_home verify
M=$(date -u +%Y-%m)
jq --arg d "$M-03" '.updated_by_run = $d' "$W/ledger.json" > "$H/audits/cost/label-one/savings-ledger.json"
mkdir -p "$W/elsewhere"
sed 's|^TARGET_LABEL=.*|TARGET_LABEL="label-one"|' "$W/verify.sh" > "$W/verify-one.sh"
OUT=$(cd "$W/elsewhere" && env -i HOME="$H" PATH="$PATH" sh "$W/verify-one.sh" 2>&1) || { echo "$OUT"; fail "verify block failed in a fresh shell"; }
echo "$OUT" | grep -q '^ledger_check=current$' || { echo "$OUT"; fail "verify block did not assert this month's run"; }
jq '.updated_by_run = "2000-01-03"' "$W/ledger.json" > "$H/$LED_REL"
OUT=$(cd "$W/elsewhere" && env -i HOME="$H" PATH="$PATH" sh "$W/verify-one.sh" 2>&1) || true
echo "$OUT" | grep -q '^ledger_check=stale$' || { echo "$OUT"; fail "verify block passed a stale ledger"; }
pass "verify block: fresh shell, env file, asserted month"

# 6. GitHub Actions job: secrets by name only, run bodies parse, OIDC permission stated.
block_after '### GitHub Actions: a monthly ledger job' yaml > "$W/job.yml"
[ -s "$W/job.yml" ] || fail "workflow block not found"
if grep -nE 'sk-ant|xox[abp]-|hooks\.slack\.com|AKIA[0-9A-Z]{8}|ghp_' "$W/job.yml"; then fail "literal secret-like value in workflow"; fi
grep -o 'secrets\.[A-Za-z0-9_]*' "$W/job.yml" | while read -r s; do
  grep -q "\${{ $s }}" "$W/job.yml" || fail "secret $s not referenced as \${{ $s }}"
done
grep -q 'id-token: write' "$W/job.yml" || fail "workflow does not state the id-token permission an OIDC credential step needs"
awk '
  /^ *run: \|$/ { ind = index($0, "run:"); n++; f = sprintf("%s/run-%d.sh", dir, n); inrun = 1; next }
  inrun { match($0, /^ */); if ($0 !~ /^ *$/ && RLENGTH < ind + 1) inrun = 0; else { print substr($0, ind + 2) > f; next } }
' dir="$W" "$W/job.yml"
N=0
for f in "$W"/run-*.sh; do
  [ -f "$f" ] || continue
  sed 's/\${{[^}]*}}/X/g' "$f" > "$f.sh"; sh -n "$f.sh" || fail "run body $f does not parse"; N=$((N + 1))
done
[ "$N" -ge 5 ] || fail "expected at least 5 run bodies, found $N"
pass "workflow: secrets by name, $N run bodies parse, OIDC permission stated"

# 7. The weekly cron proof (Phase 3b step 5) counts fresh reports through the env file.
block_after 'count the reports it wrote' bash > "$W/fresh.sh"
[ -s "$W/fresh.sh" ] || fail "fresh-report block not found"
setup_home fresh
mkdir -p "$H/audits/grafana/2026-01-05" && touch "$H/audits/grafana/2026-01-05/report.md"
OUT=$(cd "$W/elsewhere" && env -i HOME="$H" PATH="$PATH" sh "$W/fresh.sh" 2>&1) || { echo "$OUT"; fail "fresh-report block failed"; }
[ "$OUT" = "fresh_reports=1" ] || { echo "$OUT"; fail "fresh-report block did not find the report through the env file"; }
pass "weekly cron proof counts fresh reports"

# 8. Voice: the skill addresses the reader.
if grep -nE "[Tt]he customer|customer's" "$SKILL"; then fail "skill talks about the customer instead of you"; fi
pass "voice"
echo "test-schedule-audits-ledger: all passed"
