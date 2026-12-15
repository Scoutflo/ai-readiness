#!/bin/sh
# COST-AWS-036 on a stub AWS: the CloudWatch agent publishes memory with extra dimensions
# (InstanceId + ImageId + InstanceType). A query by InstanceId alone finds no data, so the
# check must list the series first. Without that it reports measured memory as unmeasured
# and cannot stop an advisor pick that would starve the host.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
fail() { echo "FAIL: $1"; exit 1; }
mkdir -p "$W/bin" "$W/home"
awk '/^## 3\. Memory-aware rightsizing/{s=1} s && /^```bash$/{b=1; next} b && /^```$/{exit} b{print}' \
  "$ROOT/skills/audit-cost/references/aws-cost-compute.md" > "$W/block.sh"
grep -q "list-metrics" "$W/block.sh" || fail "block does not list the memory series"
cat > "$W/bin/aws" <<'STUB'
#!/bin/sh
printf 'aws %s\n' "$*" >> "$LOG"
case " $* " in
  *' sts get-caller-identity '*) echo '{"Account":"SENTINEL-ACCOUNT","Arn":"test-principal"}' ;;
  *' get-ec2-instance-recommendations '*)
    [ "${NOT_ENROLLED:-0}" = 0 ] || { echo "An error occurred (OptInRequiredException) when calling the GetEC2InstanceRecommendations operation" >&2; exit 254; }
    [ "${NO_RECS:-0}" = 0 ] || { echo '{"instanceRecommendations":[]}'; exit 0; }
    echo '{"instanceRecommendations":[{"instanceArn":"arn:aws:ec2:r:a:instance/i-synthetic-1","currentInstanceType":"big.type","finding":"OVER_PROVISIONED","utilizationMetrics":[{"name":"CPU"}],"recommendationOptions":[{"instanceType":"small.type"}]}]}' ;;
  *' describe-instance-types '*)
    echo '{"InstanceTypes":[{"InstanceType":"big.type","MemoryInfo":{"SizeInMiB":65536}},{"InstanceType":"small.type","MemoryInfo":{"SizeInMiB":16384}}]}' ;;
  *' list-metrics '*)
    [ "${DENY_LIST:-0}" = 0 ] || { echo "An error occurred (AccessDenied) when calling the ListMetrics operation" >&2; exit 254; }
    echo '{"Metrics":[{"Dimensions":[{"Name":"InstanceId","Value":"i-synthetic-1"},{"Name":"ImageId","Value":"ami-synthetic"},{"Name":"InstanceType","Value":"big.type"}]},{"Dimensions":[{"Name":"InstanceId","Value":"i-synthetic-1"},{"Name":"AutoScalingGroupName","Value":"web,blue"}]}]}' ;;
  *' get-metric-statistics '*)
    # Data only for the full dimension set, as the agent publishes it.
    # Data for each published set, passed as JSON; the comma-named group must stay one value.
    case " $* " in
      *'"ImageId","Value":"ami-synthetic"'*'"InstanceType","Value":"big.type"'*) echo '{"Datapoints":[{"Maximum":40},{"Maximum":50}]}' ;;
      *'"AutoScalingGroupName","Value":"web,blue"'*) echo '{"Datapoints":[{"Maximum":45}]}' ;;
      *) echo '{"Datapoints":[]}' ;; esac ;;
  *) echo '{}' ;;
esac
STUB
chmod +x "$W/bin/aws"
printf 'aws:\n  profile: SENTINEL-PROFILE\n  region: REGION-ONE\n' > "$W/cfg.yaml"
run() { (cd "$W" && LOG="$W/log" HOME="$W/home" PATH="$W/bin:$PATH" CLAUDE_PLUGIN_ROOT="$ROOT" SCOUTFLO_CONFIG="$W/cfg.yaml" sh "$W/block.sh" 2>&1); }
OUT=$(run) || fail "block failed: $OUT"
# Peak 50% of 64 GiB = 32 GiB; the 16 GiB target must be refused.
printf '%s\n' "$OUT" | grep -q "i-synthetic-1 big.type -> small.type: DO NOT APPLY; peak memory 32 GiB, target has 16 GiB" \
  || fail "measured memory not found or not applied: $OUT"
printf '%s\n' "$OUT" | grep -q "memory not measured" && fail "reported unmeasured although the agent publishes it"
grep 'get-metric-statistics' "$W/log" | grep -q -- '--profile SENTINEL-PROFILE --region REGION-ONE' || fail "memory read without explicit profile and region"
grep -q '"Value":"web,blue"' "$W/log" || fail "a dimension value with a comma was split or dropped"
# A denied series listing is unknown, never "not measured".
OUT=$(DENY_LIST=1 run) || fail "block failed on a denied listing: $OUT"
printf '%s\n' "$OUT" | grep -q "memory unknown (cloudwatch list-metrics failed)" || fail "denied listing not reported unknown: $OUT"
# A read with nothing over-provisioned says so; a failed read says unknown, on stdout.
OUT=$(NO_RECS=1 run 2>/dev/null) || fail "block failed with no recommendations"
printf '%s\n' "$OUT" | grep -q "COST-AWS-036: 0 recommendation(s) read, 0 over-provisioned" || fail "empty read printed no verdict: $OUT"
OUT=$( (cd "$W" && NOT_ENROLLED=1 LOG="$W/log" HOME="$W/home" PATH="$W/bin:$PATH" CLAUDE_PLUGIN_ROOT="$ROOT" SCOUTFLO_CONFIG="$W/cfg.yaml" sh "$W/block.sh" 2>/dev/null) ) || fail "block failed when not enrolled"
printf '%s\n' "$OUT" | grep -q "COST-AWS-036 unknown: compute-optimizer" || fail "not-enrolled read gave no unknown on stdout: $OUT"
# With no series at all, the check says what it cannot see rather than passing.
sed -i.bak 's/"Metrics":\[{.*}\]}/"Metrics":[]}/' "$W/bin/aws"
OUT=$(run) || fail "block failed with no series: $OUT"
printf '%s\n' "$OUT" | grep -q "memory not measured" || fail "no series did not report unmeasured: $OUT"
echo "PASS: COST-AWS-036 reads memory under every dimension set the agent publishes"
