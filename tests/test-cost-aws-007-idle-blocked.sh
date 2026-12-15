#!/bin/sh
# COST-AWS-007 on a stub AWS: a denied idle read must say unknown, never print an empty
# list that reads as "no idle resources"; a working read keeps Idle, Unattached and Unused.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
fail() { echo "FAIL: $1"; exit 1; }
mkdir -p "$W/bin" "$W/home"
awk '/^## 7\. Idle resources/{s=1} s && /^```bash$/{b=1; next} b && /^```$/{exit} b{print}' \
  "$ROOT/skills/audit-cost/references/aws-cost.md" > "$W/block.sh"
cat > "$W/bin/aws" <<'STUB'
#!/bin/sh
case " $* " in
  *' sts get-caller-identity '*) echo '{"Account":"SENTINEL-ACCOUNT","Arn":"test-principal"}' ;;
  *' get-idle-recommendations '*)
    [ "${DENY:-0}" = 0 ] || { echo "An error occurred (AccessDeniedException) when calling the GetIdleRecommendations operation" >&2; exit 254; }
    echo '{"idleRecommendations":[{"resourceArn":"arn:x","resourceId":"vol-synthetic","resourceType":"EBSVolume","finding":"Unattached","savingsOpportunity":{"estimatedMonthlySavings":{"value":12.5}}},{"resourceId":"nat-synthetic","resourceType":"NatGateway","finding":"Idle","savingsOpportunity":{"estimatedMonthlySavings":{"value":33}}}]}' ;;
  *) exit 97 ;;
esac
STUB
chmod +x "$W/bin/aws"
printf 'aws:\n  profile: SENTINEL-PROFILE\n  region: REGION-ONE\n' > "$W/cfg.yaml"
run() { (cd "$W" && HOME="$W/home" PATH="$W/bin:$PATH" CLAUDE_PLUGIN_ROOT="$ROOT" SCOUTFLO_CONFIG="$W/cfg.yaml" sh "$W/block.sh" 2>&1); }
OUT=$(DENY=1 run) || fail "block failed on a denied read: $OUT"
printf '%s\n' "$OUT" | grep -q "COST-AWS-007 unknown" || fail "denied read did not say unknown: $OUT"
printf '%s\n' "$OUT" | grep -q '^\[\]$' && fail "denied read printed an empty list"
OUT=$(run) || fail "block failed: $OUT"
printf '%s\n' "$OUT" | grep -q '"vol-synthetic"' || fail "Unattached volume dropped: $OUT"
printf '%s\n' "$OUT" | grep -q '"nat-synthetic"' || fail "idle NAT gateway dropped: $OUT"
echo "PASS: COST-AWS-007 says unknown on a denied read and keeps every idle finding"
