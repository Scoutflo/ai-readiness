#!/bin/sh
# ZD-030 must follow every page, and never report a partial total as complete.
set -eu
doc="$(dirname "$0")/../references/zenduty-checks.md"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
sed -n '/^# ZD-030: unacknowledged/,/^# complete:false means/p' "$doc" > "$tmp/snip.sh"
cat > "$tmp/stub.sh" <<'S'
ZD_API="https://www.zenduty.com/api"; AUTH="x"
sleep() { :; }
curl() {
  url=""; for a in "$@"; do case "$a" in http*) url="$a" ;; esac; done
  case "$url" in
    *page=2) [ -z "${FAIL_PAGE2:-}" ] || return 22
             printf '{"next":%s,"results":[{"incident_number":3,"creation_date":"2026-01-01"}]}' "${NEXT2:-null}" ;;
    *) echo '{"next":"http://www.zenduty.com/api/incidents/filter/?page=2","results":[{"incident_number":1,"creation_date":"2026-02-01"},{"incident_number":2,"creation_date":"2026-03-01"}]}' ;;
  esac
}
S
run() { sh -eu -c '. "$1"; . "$2"' _ "$tmp/stub.sh" "$tmp/snip.sh"; }
got="$(run | jq -c '[.unacked,.complete,.oldest]')"
[ "$got" = '[3,true,"2026-01-01"]' ] || { echo "FAIL: paging result $got"; exit 1; }
# A blocked ZD-030 prints no count and lets the rest of the block run.
printf 'echo AFTER\n' > "$tmp/after.sh"
for case in FAIL_PAGE2=1 'NEXT2="https://example.invalid/x"'; do
  out="$(env "$case" sh -eu -c '. "$1"; . "$2"; . "$3"' _ "$tmp/stub.sh" "$tmp/snip.sh" "$tmp/after.sh")" || { echo "FAIL: $case aborted the block"; exit 1; }
  case "$out" in *unacked*) echo "FAIL: $case reported a count"; exit 1 ;; "ZD-030 blocked:"*AFTER) ;; *) echo "FAIL: $case gave $out"; exit 1 ;; esac
done
got="$(NEXT2='"https://www.zenduty.com/api/incidents/filter/?page=2"' run | jq -c '[.complete]')"
[ "$got" = '[false]' ] || { echo "FAIL: page cap not reported: $got"; exit 1; }
echo "PASS: ZD-030 reads all pages and fails closed"
