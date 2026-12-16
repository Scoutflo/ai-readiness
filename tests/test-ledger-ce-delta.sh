#!/bin/sh
# The savings-ledger measurement blocks in skills/audit-cost/references/ledger.md, on a stub
# AWS and synthetic CSVs. Block 2 (Cost Explorer usage-type delta) must call AWS with explicit
# --profile and --region on every call, print before/after per target usage type plus every
# other usage type that moved, and print "unknown" (never a zero delta) when a read is denied
# or paged. Block 1 (resource-line from imported CUR files) must treat a month no file covers
# as unknown, and a read month with no row for the resource as zero cost.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
fail() { echo "FAIL: $1"; exit 1; }
REF="$ROOT/skills/audit-cost/references/ledger.md"
mkdir -p "$W/bin" "$W/home"
awk '/^## Block 2: Cost Explorer/{s=1} s && /^```bash$/{b=1; next} b && /^```$/{exit} b{print}' "$REF" > "$W/ce.sh"
awk '/^## Block 1: resource-line/{s=1} s && /^```bash$/{b=1; next} b && /^```$/{exit} b{print}' "$REF" > "$W/cur.sh"
grep -q 'get-cost-and-usage' "$W/ce.sh" || fail "Cost Explorer block not found"
grep -q 'billing_period' "$W/cur.sh" || fail "resource-line block not found"

# Months relative to today: after = 3 and 2 months ago, before = 5 and 4 months ago.
mi() { _y=${1%-*}; _m=${1#*-}; echo $(( _y * 12 + ${_m#0} - 1 )); }
mn() { printf '%04d-%02d' $(( $1 / 12 )) $(( $1 % 12 + 1 )); }
NOW=$(mi "$(date -u +%Y-%m)")
FROM=$(mn $(( NOW - 3 ))); TO=$(mn $(( NOW - 2 ))); B1=$(mn $(( NOW - 5 ))); B2=$(mn $(( NOW - 4 )))

cat > "$W/bin/aws" <<'STUB'
#!/bin/sh
printf 'aws %s\n' "$*" >> "$LOG"
case " $* " in
  *' sts get-caller-identity '*) echo '{"Account":"SENTINEL-ACCOUNT","Arn":"test-principal"}' ;;
  *' get-cost-and-usage '*)
    [ "${DENY_CE:-0}" = 0 ] || { echo "An error occurred (AccessDeniedException) when calling the GetCostAndUsage operation" >&2; exit 254; }
    case " $* " in
      *"Start=${BSTART}-01,"*)
        echo '{"ResultsByTime":[
          {"Estimated":false,"Groups":[{"Keys":["SVC","BoxUsage:big.type"],"Metrics":{"UnblendedCost":{"Amount":"300","Unit":"USD"}}},{"Keys":["SVC","EBS:VolumeUsage.gp2"],"Metrics":{"UnblendedCost":{"Amount":"50","Unit":"USD"}}}]},
          {"Estimated":false,"Groups":[{"Keys":["SVC","BoxUsage:big.type"],"Metrics":{"UnblendedCost":{"Amount":"300","Unit":"USD"}}},{"Keys":["SVC","EBS:VolumeUsage.gp2"],"Metrics":{"UnblendedCost":{"Amount":"50","Unit":"USD"}}}]}]}' ;;
      *)
        if [ "${PAGED:-0}" = 1 ]; then tok=',"NextPageToken":"more"'; else tok=''; fi
        echo '{"ResultsByTime":[
          {"Estimated":false,"Groups":[{"Keys":["SVC","BoxUsage:big.type"],"Metrics":{"UnblendedCost":{"Amount":"100","Unit":"USD"}}},{"Keys":["SVC","BoxUsage:small.type"],"Metrics":{"UnblendedCost":{"Amount":"80","Unit":"USD"}}},{"Keys":["SVC","EBS:VolumeUsage.gp2"],"Metrics":{"UnblendedCost":{"Amount":"50","Unit":"USD"}}},{"Keys":["SVC","NatGateway-Hours"],"Metrics":{"UnblendedCost":{"Amount":"40","Unit":"USD"}}}]},
          {"Estimated":false,"Groups":[{"Keys":["SVC","BoxUsage:big.type"],"Metrics":{"UnblendedCost":{"Amount":"100","Unit":"USD"}}},{"Keys":["SVC","BoxUsage:small.type"],"Metrics":{"UnblendedCost":{"Amount":"80","Unit":"USD"}}},{"Keys":["SVC","EBS:VolumeUsage.gp2"],"Metrics":{"UnblendedCost":{"Amount":"50","Unit":"USD"}}},{"Keys":["SVC","NatGateway-Hours"],"Metrics":{"UnblendedCost":{"Amount":"40","Unit":"USD"}}}]}]'"$tok"'}' ;;
    esac ;;
  *) echo '{}' ;;
esac
STUB
chmod +x "$W/bin/aws"
printf 'aws:\n  profile: SENTINEL-PROFILE\n  region: REGION-ONE\n' > "$W/cfg.yaml"
run() {
  (cd "$W" && LOG="$W/log" BSTART="$B1" HOME="$W/home" PATH="$W/bin:$PATH" CLAUDE_PLUGIN_ROOT="$ROOT" \
    SCOUTFLO_CONFIG="$W/cfg.yaml" LEDGER_SERVICE="SVC" LEDGER_USAGE_TYPES="BoxUsage:big.type BoxUsage:small.type" \
    LEDGER_FROM="$FROM" LEDGER_TO="$TO" sh "$W/ce.sh" 2>&1)
}

# 1. Normal read: target big 300 -> 100, small 0 -> 80, so 120/month lower; NAT is another change.
: > "$W/log"
OUT=$(run) || fail "CE block failed: $OUT"
printf '%s\n' "$OUT" | grep -q 'TARGET BoxUsage:big.type: before 300 after 100 change -200 USD/month' || fail "big.type line: $OUT"
printf '%s\n' "$OUT" | grep -q 'TARGET BoxUsage:small.type: before 0 after 80 change 80 USD/month' || fail "small.type line: $OUT"
printf '%s\n' "$OUT" | grep -q 'TARGET total: 120 USD/month lower' || fail "target total: $OUT"
printf '%s\n' "$OUT" | grep -q 'OTHER NatGateway-Hours: change 40 USD/month' || fail "other usage-type change not printed: $OUT"
printf '%s\n' "$OUT" | grep -q 'OTHER EBS:VolumeUsage.gp2' && fail "unchanged usage type printed as a change"
printf '%s\n' "$OUT" | grep -q 'service total: before 350 after 270 USD/month; this is the bill change, not the saving' || fail "service total: $OUT"
[ "$(grep -c 'get-cost-and-usage' "$W/log")" = 2 ] || fail "expected exactly two Cost Explorer requests"
grep -q -- "Start=${B1}-01,End=${FROM}-01" "$W/log" || fail "before span is not the same length just before the change"
grep -q -- "--group-by Type=DIMENSION,Key=SERVICE Type=DIMENSION,Key=USAGE_TYPE" "$W/log" || fail "not grouped by SERVICE and USAGE_TYPE"
grep -q -- '--granularity MONTHLY' "$W/log" || fail "not MONTHLY"
grep -q '"Key":"SERVICE","Values":\["SVC"\]' "$W/log" || fail "not filtered to the entry's service"
while IFS= read -r line; do
  printf '%s\n' "$line" | grep -q -- '--profile SENTINEL-PROFILE --region ' || fail "aws call without explicit profile and region: $line"
done < "$W/log"
grep 'get-cost-and-usage' "$W/log" | grep -vq -- '--region us-east-1' && fail "Cost Explorer read outside us-east-1"

# 2. A denied read is unknown, never a zero delta.
OUT=$(DENY_CE=1 run) || fail "CE block failed on denial: $OUT"
printf '%s\n' "$OUT" | grep -q 'delta unknown (Cost Explorer read failed)' || fail "denied read not unknown: $OUT"
printf '%s\n' "$OUT" | grep -q 'TARGET' && fail "denied read still printed figures"

# 3. A paged read is unknown too.
OUT=$(PAGED=1 run) || fail "CE block failed on paging: $OUT"
printf '%s\n' "$OUT" | grep -q 'delta unknown (more than one page' || fail "paged read not unknown: $OUT"

# 4. The current month is refused (still moving).
OUT=$(cd "$W" && LOG="$W/log" BSTART="$B1" HOME="$W/home" PATH="$W/bin:$PATH" CLAUDE_PLUGIN_ROOT="$ROOT" \
  SCOUTFLO_CONFIG="$W/cfg.yaml" LEDGER_SERVICE=SVC LEDGER_USAGE_TYPES=x LEDGER_FROM="$FROM" \
  LEDGER_TO="$(date -u +%Y-%m)" sh "$W/ce.sh" 2>&1) && fail "current month accepted"
printf '%s\n' "$OUT" | grep -q 'completed month' || fail "current-month refusal unclear: $OUT"

# 5. Block 1: resource-line from imported CSVs.
H='billing_period,account_id,product_code,resource_id,unblended_usd,amortized_usd'
printf '%s\n%s,SENTINEL-ACCOUNT,AmazonEC2,i-synthetic-1,200,200\n%s,SENTINEL-ACCOUNT,AmazonEC2,i-synthetic-1,200,200\n' "$H" "$B1" "$B2" > "$W/before.csv"
# After: the resource has no row in either month (deleted); other rows prove the months were read.
printf '%s\n%s,SENTINEL-ACCOUNT,AmazonEC2,i-other,5,5\n%s,SENTINEL-ACCOUNT,AmazonEC2,i-other,5,5\n' "$H" "$FROM" "$TO" > "$W/after.csv"
cur() { (cd "$W" && LEDGER_RESOURCE_IDS="i-synthetic-1" LEDGER_FROM="$FROM" LEDGER_TO="$TO" LEDGER_CUR_FILES="$1" sh "$W/cur.sh" 2>&1); }
OUT=$(cur "$W/before.csv $W/after.csv") || fail "resource-line block failed: $OUT"
printf '%s\n' "$OUT" | grep -q 'resource-line delta: 200.00 USD/month lower' || fail "resource-line delta: $OUT"
OUT=$(cur "$W/before.csv") || fail "resource-line block failed with after months missing: $OUT"
printf '%s\n' "$OUT" | grep -q 'resource-line after: unknown' || fail "unread months not unknown: $OUT"
printf '%s\n' "$OUT" | grep -q 'resource-line delta: unknown' || fail "delta printed with unread months: $OUT"
printf 'wrong,header\n' > "$W/bad.csv"
OUT=$(cur "$W/bad.csv") || fail "resource-line block failed on a bad header: $OUT"
printf '%s\n' "$OUT" | grep -q 'has another header; not used' || fail "bad header accepted: $OUT"

echo "PASS: ledger measurement blocks print before/after per usage type and resource, and unknown on any unread month or failed read"
