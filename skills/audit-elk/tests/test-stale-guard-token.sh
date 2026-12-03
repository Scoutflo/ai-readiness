#!/bin/sh
# A healthy slow rule is not stalled, the zero-rules guard works in a fresh shell,
# and later blocks load the default key variable when token_env is omitted.
set -eu
dir="$(cd "$(dirname "$0")/.." && pwd)"; doc="$dir/references/elk-checks.md"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
awk '/^jq -r --argjson now .*--argjson stale/{p=1} p{print} p&&/rules\.json"$/{exit}' "$doc" > "$tmp/stale.sh"
ago() { jq -rn --argjson s "$1" '(now - $s) | strftime("%Y-%m-%dT%H:%M:%S.000Z")'; }
jq -n --arg d "$(ago 72000)" --arg m "$(ago 14400)" '{rules: [
  {id:"daily",enabled:true,last_execution_date:$d,schedule_interval:"1d"},
  {id:"minute",enabled:true,last_execution_date:$m,schedule_interval:"1m"}]}' > "$tmp/rules.json"
got="$(sdir="$tmp" STALE_SECONDS=3600 sh -eu "$tmp/stale.sh" | jq -c '[.[].id]')"
[ "$got" = '["minute"]' ] || { echo "FAIL: stale rules $got"; exit 1; }

grep -q 'zero-rules.txt"   # the guardrail' "$dir/SKILL.md" || { echo "FAIL: zero-rules state not saved"; exit 1; }
sed -n '/^UNAUDITED_TRIM=/,/^```$/p' "$dir/SKILL.md" | sed '$d' > "$tmp/guard.sh"
echo 1 > "$tmp/zero-rules.txt"
case "$(RAW_DIR="$tmp" UNAUDITED='' sh -eu "$tmp/guard.sh")" in *ELK-033*) ;; *) echo "FAIL: guard did not fire"; exit 1 ;; esac

all="$(grep -c '^_sf_tv=.*elk get 0 token_env' "$doc")"
ok="$(grep -c '^_sf_tv=.*elk get 0 token_env.*|| _sf_tv=KIBANA_API_KEY;' "$doc")"
[ "$all" -gt 0 ] && [ "$all" = "$ok" ] || { echo "FAIL: $ok of $all blocks default the key name"; exit 1; }
line="$(grep -m1 '^_sf_tv=.*elk get 0 token_env' "$doc")"
printf 'export KIBANA_API_KEY=from-store\n' > "$tmp/env"; printf 'elk:\n  kibana_url: x\n' > "$tmp/cfg.yaml"
got="$(env -u KIBANA_API_KEY SCOUTFLO_ENV="$tmp/env" _SF_CFG="$tmp/cfg.yaml" _SF_TT="$dir/../../report-standard/toolkit-targets.sh" sh -eu -c "$line"'; echo "$KIBANA_API_KEY"')"
[ "$got" = from-store ] || { echo "FAIL: key not loaded from store"; exit 1; }
echo "PASS: ELK stale, zero-rules guard and default key"
