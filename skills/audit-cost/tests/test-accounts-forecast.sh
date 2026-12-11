#!/bin/sh
# COST-AWS-026/027: a failed or empty read says "unknown", and the forecast starts no later than today.
set -eu
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
doc="$ROOT/skills/audit-cost/references/aws-cost.md"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
awk '/^## 14b\./{s=1} s&&/^```bash$/{p=1; next} p&&/^```$/{exit} p' "$doc" > "$tmp/block.sh"
[ -s "$tmp/block.sh" ] || { echo "FAIL: block not found"; exit 1; }
printf 'aws:\n  profile: p1\n' > "$tmp/toolkit.yaml"
mkdir -p "$tmp/bin"
cat > "$tmp/bin/aws" <<'S'
#!/bin/sh
while :; do case "$1" in --profile|--region) shift 2 ;; *) break ;; esac; done
[ "$1" != sts ] || { echo '{"Account":"stub"}'; exit 0; }
[ "${DENY:-}" != "$2" ] || { echo "AccessDenied" >&2; exit 254; }
[ "${ODD:-}" != 1 ] || { echo '{}'; exit 0; }
case "$2" in
  get-cost-and-usage)
    if [ "${EMPTY:-}" = 1 ]; then echo '{"ResultsByTime":[{"Groups":[]}]}'
    else echo '{"ResultsByTime":[{"Groups":[{"Keys":["acct-a"],"Metrics":{"UnblendedCost":{"Amount":"12.5"}}}]}]'"${PAGE:-}"'}'; fi ;;
  get-cost-forecast)
    start=$(printf '%s' "$4" | sed 's/Start=\([0-9-]*\),.*/\1/' | tr -d -)
    [ "$start" -le "$(date -u +%Y%m%d)" ] || { echo "ValidationException: start date" >&2; exit 254; }
    echo '{"ForecastResultsByTime":[{"TimePeriod":{"Start":"s","End":"e"},"MeanValue":"7"}]}' ;;
esac
S
chmod +x "$tmp/bin/aws"
run() { PATH="$tmp/bin:$PATH" CLAUDE_PLUGIN_ROOT="$ROOT" SCOUTFLO_CONFIG="$tmp/toolkit.yaml" sh "$tmp/block.sh" 2>/dev/null; }
has() { printf '%s' "$1" | grep -q "$2" || { echo "FAIL: $3: $1"; exit 1; }; }

got="$(run)"; has "$got" '"billed_usd":12.5' "accounts"; has "$got" '"forecast_usd":7' "forecast"
got="$(DENY=get-cost-and-usage run)"; has "$got" 'COST-AWS-026 unknown' "denied accounts"; has "$got" '"forecast_usd":7' "forecast still runs"
got="$(DENY=get-cost-forecast run)"; has "$got" 'COST-AWS-027 unknown' "denied forecast"
got="$(EMPTY=1 run)"; has "$got" 'COST-AWS-026 unknown' "empty account list"
got="$(PAGE=',"NextPageToken":"x"' run)"; has "$got" 'COST-AWS-026 partial' "second page"
got="$(ODD=1 run)" || { echo "FAIL: unexpected response aborted"; exit 1; }; has "$got" 'COST-AWS-026 unknown' "odd accounts"; has "$got" 'COST-AWS-027 unknown' "odd forecast"
echo "PASS: billed accounts and forecast reads"
