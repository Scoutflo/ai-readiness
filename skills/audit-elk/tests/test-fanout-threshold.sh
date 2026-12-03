#!/bin/sh
# ELK-023 must compare alerts_count.active, not the alerts_count object.
set -eu
doc="$(dirname "$0")/../references/elk-checks.md"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
sed -n '/^# ELK-023:/,/^# A rule producing/p' "$doc" > "$tmp/snip.sh"
cat > "$tmp/rules.json" <<'J'
{"rules":[
 {"id":"quiet","name":"q","alerts_count":{"active":0},"actions":[]},
 {"id":"none","name":"n","alerts_count":null,"actions":[]},
 {"id":"noisy","name":"y","alerts_count":{"active":11},"actions":[]},
 {"id":"summarised","name":"s","alerts_count":{"active":50},"actions":[{"summary":true}]}]}
J
got="$(sdir="$tmp" sh -eu "$tmp/snip.sh" | jq -c '[.[].id]')"
[ "$got" = '["noisy"]' ] || { echo "FAIL: ELK-023 flagged $got"; exit 1; }
echo "PASS: ELK-023 flags only high fan-out without a summary"
