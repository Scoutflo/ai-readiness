#!/bin/sh
# A refused read must leave no result file and be listed as blocked, never look empty or healthy.
set -eu
doc="$(dirname "$0")/../references/aws-checks.md"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
awk '/^# A failed read must never/{p=1} p&&/^```$/{exit} p' "$doc" > "$tmp/inv.sh"
awk '/^## 6\. Alert routing/{s=1} s&&/^RUN_DATE=/{p=1} p&&/^```$/{exit} p' "$doc" > "$tmp/check.sh"
cat > "$tmp/stub.sh" <<'S'
aws_cli() {
  [ -z "${DENY:-}" ] || case "$1 $2" in $DENY) return 254 ;; esac
  case "$1 $2" in
    "ecs list-clusters") echo '{"clusterArns":["c1"]}' ;;
    "ecs list-services") echo '{"serviceArns":["s1"]}' ;;
    "ecs describe-services") echo '{"services":[{"serviceName":"s1","desiredCount":1,"runningCount":1}]}' ;;
    "eks list-clusters") echo '{"clusters":["k1"]}' ;;
    "eks describe-cluster") echo '{"cluster":{"name":"k1"}}' ;;
    "eks list-nodegroups") echo '{"nodegroups":[]}' ;;
    "ec2 describe-security-groups") echo '{"SecurityGroups":[]}' ;;
    *) echo '{"MetricAlarms":[],"CompositeAlarms":[],"Topics":[],"Reservations":[],"AutoScalingGroups":[],"DBInstances":[],"DBClusters":[],"Functions":[],"HealthChecks":[],"HostedZones":[],"TargetGroups":[],"logGroups":[],"trailList":[],"ConfigurationRecordersStatus":[],"FlowLogs":[]}' ;;
  esac
}
S
raw="$tmp/audits/aws/$(date -u +%Y-%m-%d)/raw"; mkdir -p "$raw"
shells="sh"; command -v zsh >/dev/null 2>&1 && shells="sh zsh"
for sh_ in $shells; do
  inv() { DENY="$1" RAW_DIR="$raw" "$sh_" -c 'set -eu; . "$1"; . "$2"' "$sh_" "$tmp/stub.sh" "$tmp/inv.sh" 2>/dev/null || { echo "FAIL: $sh_ inventory aborted ($1)"; exit 1; }; }
  inv ""
  [ ! -s "$raw/blocked-reads.txt" ] || { echo "FAIL: $sh_ healthy run blocked: $(cat "$raw/blocked-reads.txt")"; exit 1; }
  n="$(ls "$raw"/*.json | wc -l | tr -d ' ')"; [ "$n" -ge 18 ] || { echo "FAIL: $sh_ only $n files"; exit 1; }
  [ "$(jq length "$raw/ecs-services.json")$(jq length "$raw/eks.json")" = 11 ] || { echo "FAIL: $sh_ ecs/eks rows"; exit 1; }
  for case in "cloudwatch describe-alarms:alarms.json" "rds describe-db-instances:rds.json" "ecs describe-services:ecs-services.json" "eks list-clusters:eks.json" "configservice describe-configuration-recorder-status:config-recorders.json" "ec2 describe-flow-logs:flow-logs.json" "eks list-nodegroups:eks-nodegroups.json" "ec2 describe-security-groups:ec2-datastore-candidates.json"; do
    f="${case#*:}"; inv "${case%:*}"
    [ ! -e "$raw/$f" ] || { echo "FAIL: $sh_ denied read left $f"; exit 1; }
    grep -qx "$f" "$raw/blocked-reads.txt" || { echo "FAIL: $sh_ $f not listed as blocked"; exit 1; }
  done
  inv "cloudwatch describe-alarms"
  got="$(SCOUTFLO_AUDIT_DIR="$tmp/audits" "$sh_" -c 'set -eu; . "$1"' "$sh_" "$tmp/check.sh")"
  echo "$got" | grep -q 'AWS-010 blocked' && echo "$got" | grep -q 'AWS-011 blocked' || { echo "FAIL: $sh_ denied alarms looked healthy: $got"; exit 1; }
done
echo "PASS: denied AWS reads are blocked, not empty ($shells)"
