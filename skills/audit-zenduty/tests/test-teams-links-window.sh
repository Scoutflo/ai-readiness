#!/bin/sh
# Configured teams restrict the audit, next links never leak the token, dates move with today,
# and ZD-023 does not match every name containing "api".
set -eu
root="$(cd "$(dirname "$0")/../../.." && pwd)"
doc="$root/skills/audit-zenduty/references/zenduty-checks.md"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

# teams selection
sed -n '/^ZD_WANT=/,/^cut -f1 "${RAW_DIR}\/teams.tsv"/p' "$doc" > "$tmp/teams.sh"
mkdir "$tmp/raw"
printf 'a-1\tAlpha\nb-2\tBeta\n' > "$tmp/raw/teams-all.tsv"
printf 'a-1\nb-2\n' > "$tmp/raw/teams-discovered.txt"
teams() { printf "$1" > "$tmp/cfg.yaml"; RAW_DIR="$tmp/raw" _SF_CFG="$tmp/cfg.yaml" _SF_TT="$root/report-standard/toolkit-targets.sh" sh -eu "$tmp/teams.sh"; }
out="$(teams 'zenduty:\n  teams: [b-2, "gone-9"] # note\n')"
[ "$(cat "$tmp/raw/teams-audited.txt")" = b-2 ] || { echo "FAIL: configured team ignored"; exit 1; }
case "$out" in *"gone-9: skipped"*) ;; *) echo "FAIL: unseen team not named"; exit 1 ;; esac
teams 'zenduty:\n  token_env: X\n' >/dev/null
[ "$(wc -l < "$tmp/raw/teams-audited.txt" | tr -d ' ')" = 2 ] || { echo "FAIL: default is not all teams"; exit 1; }
if teams 'zenduty:\n  teams:\n' >/dev/null; then echo "FAIL: unreadable list widened the audit"; exit 1; fi

# next links
for id in ZD-025 ZD-033; do
  awk -v id="$id" '/^ *NEXT="\$\(printf/{b=1;s=""} b{s=s $0 "\n"} b&&/^ *esac/{if(index(s,id" blocked"))printf "%s",s; b=0}' "$doc" > "$tmp/next.sh"
  [ -s "$tmp/next.sh" ] || { echo "FAIL: no link guard for $id"; exit 1; }
  next() { ZD_API="https://www.zenduty.com/api" PAGE="{\"next\":\"$1\"}" sh -eu -c '. "$1"; echo "$NEXT"' _ "$tmp/next.sh"; }
  [ "$(next http://www.zenduty.com/api/v2/incidents/?page=2)" = "https://www.zenduty.com/api/v2/incidents/?page=2" ] || { echo "FAIL: $id kept http"; exit 1; }
  if next https://example.invalid/x >/dev/null; then echo "FAIL: $id followed a foreign host"; exit 1; fi
done

# analytics window and ZD-023
! grep -q '"from_date":"20' "$doc" || { echo "FAIL: fixed analytics dates"; exit 1; }
filter="$(grep -o 'test("^api[^;]*; "i")' "$doc")"
[ -n "$filter" ] || { echo "FAIL: ZD-023 filter not anchored"; exit 1; }
got="$(printf '[{"i":"api"},{"i":"API Integration"},{"i":"rapid7"},{"i":"generic-api"}]' | jq -c "[.[] | select(.i | $filter) | .i]")"
[ "$got" = '["api","API Integration"]' ] || { echo "FAIL: ZD-023 match $got"; exit 1; }
echo "PASS: Zenduty teams, links, window and ingestion match"
