# audit-cost (AWS): servers and EKS node capacity

Area 2 (servers) and the AWS side of area 3 (EKS) of [audit-cost](../SKILL.md).
The workload side of EKS (Karpenter policy, consolidation blockers, requests
against usage) is in [kubernetes-cost.md](kubernetes-cost.md). Rules, target and
region handling are in [aws-cost.md](aws-cost.md); this file adds
COST-AWS-036…041. Every block is read-only and says `unknown` when a read fails.

## 1. Rules for this area

- **An advisor that cannot see memory cannot size memory.** Compute Optimizer
  and Cost Optimization Hub keep memory unchanged and size on CPU unless the
  CloudWatch agent reports memory. In the field the advisor proposed a 32 GiB
  type for a host using 71 GiB. Cross-check every advisor pick against measured
  memory and mark an unsafe one "do not apply" with the measured need.
- **Ask for the advisors on day one.** Enrolling Compute Optimizer and Cost
  Optimization Hub is a customer write and takes about a day to produce results
  (COST-AWS-025). Trusted Advisor's cost checks need a Business or Enterprise
  support plan; say "needs a paid support plan", not "excluded".
- **Count nodes by provisioner before naming an EKS lever.** In the field the
  first lever named (Karpenter's consolidation setting) governed a third of the
  nodes; the rest sat in managed node groups pinned at their minimums.
- **Price every move in the customer's region with a read date.** Newer is not
  always cheaper.

## 2. Catalog

| ID | Signal | Read (all read-only) | IAM actions | Figure |
| --- | --- | --- | --- | --- |
| COST-AWS-036 | Advisor rightsizing checked against measured memory; unsafe picks marked "do not apply" | `compute-optimizer get-ec2-instance-recommendations`, `cloudwatch list-metrics` and `get-metric-statistics` (`CWAgent` `mem_used_percent`, every dimension set), `ec2 describe-instance-types` | `compute-optimizer:GetEC2InstanceRecommendations`, `cloudwatch:ListMetrics`, `cloudwatch:GetMetricStatistics`, `ec2:DescribeInstanceTypes` | The advisor figure stays provider-quoted on safe picks; an unsafe pick carries no saving |
| COST-AWS-037 | Non-production servers running all day and night, infrastructure hosts excluded | `ec2 describe-instances`, `cloudwatch get-metric-statistics` (`CPUUtilization`) | `ec2:DescribeInstances`, `cloudwatch:GetMetricStatistics` | Estimated (scheduled hours × price list) |
| COST-AWS-038 | Burstable servers paying for surplus CPU credits | `cloudwatch get-metric-statistics` (`CPUSurplusCreditsCharged`), `ec2 describe-instance-credit-specifications` | `cloudwatch:GetMetricStatistics`, `ec2:DescribeInstanceCreditSpecifications` | Measured (charged credits) |
| COST-AWS-039 | Family moves priced in the customer's region (extends COST-AWS-023) | `pricing get-products` | `pricing:GetProducts` | Estimated, with the read date |
| COST-AWS-040 | EKS nodes by provisioner; managed node groups pinned at their minimum; fragmented groups; private endpoints | `eks list-clusters`, `eks describe-cluster`, `eks list-nodegroups`, `eks describe-nodegroup`, `ec2 describe-instances` | `eks:ListClusters`, `eks:DescribeCluster`, `eks:ListNodegroups`, `eks:DescribeNodegroup`, `ec2:DescribeInstances` | Presence fact; a node-count change is estimated |
| COST-AWS-041 | Graviton readiness per image (multi-arch manifests in ECR) | `ecr describe-repositories`, `ecr batch-get-image` | `ecr:DescribeRepositories`, `ecr:BatchGetImage` | Presence fact; the price gain is COST-AWS-039 |

## 3. Memory-aware rightsizing (COST-AWS-036)

```bash
set -eu
CFG="${SCOUTFLO_CONFIG:-}"; [ -n "$CFG" ] || for _c in "./.scoutflo/toolkit.yaml" "$(cat "$HOME/.scoutflo/active-config" 2>/dev/null || true)" "$HOME/.scoutflo/toolkit.yaml"; do [ -f "$_c" ] && { CFG="$_c"; break; }; done
[ -n "$CFG" ] || CFG="$HOME/.scoutflo/toolkit.yaml"
[ -f "$CFG" ] || { echo "missing $CFG; run /scoutflo:connect"; exit 1; }
TT="${CLAUDE_PLUGIN_ROOT}/report-standard/toolkit-targets.sh"
AWS_KIND=$(sh "$TT" "$CFG" aws kind); AWS_N=$(sh "$TT" "$CFG" aws count)
[ "${AWS_N:-0}" -ge 1 ] || { echo "no aws target configured"; exit 1; }
AWS_IDX=0
if [ "$AWS_KIND" = seq ]; then
  AWS_IDX=""; _i=0
  while [ "$_i" -lt "$AWS_N" ]; do
    [ "$(sh "$TT" "$CFG" aws label "$_i")" = "${SCOUTFLO_TARGET:-}" ] && AWS_IDX=$_i
    _i=$((_i+1))
  done
  [ -n "$AWS_IDX" ] || { echo "select a aws target with SCOUTFLO_TARGET; labels: $(sh "$TT" "$CFG" aws labels | tr '\n' ' ')"; exit 1; }
fi
AWS_LABEL=$(sh "$TT" "$CFG" aws label "$AWS_IDX")
AWS_PROFILE_CFG=$(sh "$TT" "$CFG" aws get "$AWS_IDX" profile)
AWS_REGION_CFG=$(sh "$TT" "$CFG" aws get "$AWS_IDX" region)
AWS_ACCOUNT_CFG=$(sh "$TT" "$CFG" aws get "$AWS_IDX" account_id)
[ -n "$AWS_REGION_CFG" ] || { echo "aws.region is required; no ambient region is selected"; exit 1; }
aws_cli() {
  if [ -n "$AWS_PROFILE_CFG" ]; then aws --profile "$AWS_PROFILE_CFG" --region "$AWS_REGION_CFG" "$@"
  else aws --region "$AWS_REGION_CFG" "$@"; fi
}
# Cost Explorer, Budgets, Organizations, Savings Plans, Pricing and Trusted Advisor answer only in us-east-1.
aws_global() {
  if [ -n "$AWS_PROFILE_CFG" ]; then aws --profile "$AWS_PROFILE_CFG" --region us-east-1 "$@"
  else aws --region us-east-1 "$@"; fi
}
# rd ID CLI SERVICE OPERATION [ARGS]: print the JSON object a read returned, or say the
# check is unknown and return 1. Capture first, then parse: a failed read never looks empty.
rd() {
  _id="$1"; shift
  if _o=$("$@" --output json 2>/dev/null) && printf '%s' "$_o" | jq -e 'type == "object"' >/dev/null 2>&1; then
    printf '%s' "$_o" | jq -e '(.NextPageToken // .nextToken // .NextToken // null) == null' >/dev/null 2>&1 || echo "$_id partial: $2 $3 returned more pages than this read; figures are a lower bound" >&2
    printf '%s' "$_o"
  else echo "$_id unknown: $2 $3 failed or returned no result" >&2; return 1; fi
}
AWS_ID=$(aws_cli sts get-caller-identity --output json) || { echo "AWS identity read failed; stop"; exit 1; }
printf '%s' "$AWS_ID" | jq -e --arg expected "$AWS_ACCOUNT_CFG" '.Account and .Arn and ($expected == "" or .Account == $expected)' >/dev/null || { echo "AWS identity differs from aws.account_id or is incomplete; stop"; exit 1; }
printf '%s' "$AWS_ID" | jq -r --arg label "$AWS_LABEL" --arg region "$AWS_REGION_CFG" '"aws target=\($label) region=\($region) account=\(.Account) principal=\(.Arn)"'
ACCOUNT=$(printf '%s' "$AWS_ID" | jq -r .Account)
FIRST="$(date -u +%Y-%m-01)"
PREV="$(date -u -v-1m +%Y-%m-01 2>/dev/null || date -u -d "$FIRST -1 month" +%Y-%m-01)"
SAFETY="1.15"   # keep 15% above the measured memory peak; example, tune per workload
START="$(date -u -v-14d +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d '14 days ago' +%Y-%m-%dT%H:%M:%SZ)"
END="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
if R=$(rd COST-AWS-036 aws_cli compute-optimizer get-ec2-instance-recommendations); then
  # Say what the read found even when nothing is over-provisioned: silence must never look like "did not run".
  printf '%s' "$R" | jq -r '"COST-AWS-036: \([.instanceRecommendations[]?] | length) recommendation(s) read, \([.instanceRecommendations[]? | select(.finding == "OVER_PROVISIONED" or .finding == "Overprovisioned")] | length) over-provisioned"'
  printf '%s' "$R" | jq -r '.instanceRecommendations[]? | select(.finding == "OVER_PROVISIONED" or .finding == "Overprovisioned")
    | [(.instanceArn | split("/") | last), .currentInstanceType, (.recommendationOptions[0].instanceType // ""),
       ([.utilizationMetrics[]?.name] | index("MEMORY") != null)] | @tsv' |
  while IFS="$(printf '\t')" read -r id cur rec seen; do
    [ -n "$rec" ] || continue
    if T=$(rd COST-AWS-036 aws_cli ec2 describe-instance-types --instance-types "$cur" "$rec"); then
      cur_mib=$(printf '%s' "$T" | jq --arg t "$cur" '[.InstanceTypes[]? | select(.InstanceType == $t) | .MemoryInfo.SizeInMiB][0] // 0')
      rec_mib=$(printf '%s' "$T" | jq --arg t "$rec" '[.InstanceTypes[]? | select(.InstanceType == $t) | .MemoryInfo.SizeInMiB][0] // 0')
    else continue; fi
    # The agent publishes memory with whatever dimensions its config appends (InstanceId plus
    # ImageId, InstanceType, AutoScalingGroupName ...). A query must name the exact set, so list
    # the series that carry this instance first and take the peak over all of them. Each set is
    # passed as JSON, so a value with a comma or backslash stays one value.
    peak=""; listed=yes
    if L=$(rd COST-AWS-036 aws_cli cloudwatch list-metrics --namespace CWAgent --metric-name mem_used_percent \
         --dimensions "Name=InstanceId,Value=$id"); then
      SETS=$(printf '%s' "$L" | jq -c '.Metrics[]? | .Dimensions')
      while IFS= read -r dims; do
        [ -n "$dims" ] || continue
        if M=$(rd COST-AWS-036 aws_cli cloudwatch get-metric-statistics --namespace CWAgent --metric-name mem_used_percent \
             --dimensions "$dims" --start-time "$START" --end-time "$END" --period 3600 --statistics Maximum); then
          p=$(printf '%s' "$M" | jq '[.Datapoints[]?.Maximum] | max // empty')
          if [ -n "$p" ] && { [ -z "$peak" ] || [ "$(jq -n --argjson a "$p" --argjson b "$peak" '$a > $b')" = true ]; }; then peak=$p; fi
        fi
      done <<SETS_END
$SETS
SETS_END
    else listed=no; fi
    if [ -z "$peak" ] && [ "$listed" = no ]; then
      echo "COST-AWS-036 $id $cur -> $rec: memory unknown (cloudwatch list-metrics failed); do not apply until memory is read"
      continue
    fi
    if [ -z "$peak" ]; then
      echo "COST-AWS-036 $id $cur -> $rec: memory not measured (advisor saw memory: $seen); do not apply until memory is measured"
    else
      jq -rn --arg id "$id" --arg cur "$cur" --arg rec "$rec" --argjson p "$peak" --argjson c "$cur_mib" --argjson r "$rec_mib" --argjson s "$SAFETY" '
        ($p / 100 * $c) as $used
        | if $r < $used * $s then "COST-AWS-036 \($id) \($cur) -> \($rec): DO NOT APPLY; peak memory \($used / 1024 | floor) GiB, target has \($r / 1024 | floor) GiB"
          else "COST-AWS-036 \($id) \($cur) -> \($rec): safe on memory (peak \($used / 1024 | floor) GiB of \($r / 1024 | floor) GiB)" end'
    fi
  done
else
  echo "COST-AWS-036 unknown: compute-optimizer get-ec2-instance-recommendations failed (not enrolled, denied or unreachable); rightsizing was not assessed"
fi
```

The agent appends dimensions from its own config (`append_dimensions`,
`aggregation_dimensions`), so a query by `InstanceId` alone finds nothing when the
series also carries `ImageId` or `InstanceType`. The block lists the series for the
instance with `list-metrics` and reads each one, so memory that is measured is
never reported as unmeasured. Windows hosts publish `Memory % Committed Bytes In Use`
instead; this block reads only the Linux metric, so a Windows host shows "memory
not measured" here. Read its peak by hand with that metric name, or record the
limit.

Where Prometheus scrapes `node_exporter` instead of the CloudWatch agent, the
same peak is
`max_over_time((node_memory_MemTotal_bytes - node_memory_MemAvailable_bytes)[14d:1h])`
per instance. **Expected and what it means:** a safe pick keeps its
provider-quoted figure. A "do not apply" pick is a finding with no saving and
the measured need in `observed`. "Memory not measured" is a limit: say what
would measure it (the CloudWatch agent or node_exporter), never a pass.

## 4. Non-production schedules (COST-AWS-037)

```bash
set -eu
CFG="${SCOUTFLO_CONFIG:-}"; [ -n "$CFG" ] || for _c in "./.scoutflo/toolkit.yaml" "$(cat "$HOME/.scoutflo/active-config" 2>/dev/null || true)" "$HOME/.scoutflo/toolkit.yaml"; do [ -f "$_c" ] && { CFG="$_c"; break; }; done
[ -n "$CFG" ] || CFG="$HOME/.scoutflo/toolkit.yaml"
[ -f "$CFG" ] || { echo "missing $CFG; run /scoutflo:connect"; exit 1; }
TT="${CLAUDE_PLUGIN_ROOT}/report-standard/toolkit-targets.sh"
AWS_KIND=$(sh "$TT" "$CFG" aws kind); AWS_N=$(sh "$TT" "$CFG" aws count)
[ "${AWS_N:-0}" -ge 1 ] || { echo "no aws target configured"; exit 1; }
AWS_IDX=0
if [ "$AWS_KIND" = seq ]; then
  AWS_IDX=""; _i=0
  while [ "$_i" -lt "$AWS_N" ]; do
    [ "$(sh "$TT" "$CFG" aws label "$_i")" = "${SCOUTFLO_TARGET:-}" ] && AWS_IDX=$_i
    _i=$((_i+1))
  done
  [ -n "$AWS_IDX" ] || { echo "select a aws target with SCOUTFLO_TARGET; labels: $(sh "$TT" "$CFG" aws labels | tr '\n' ' ')"; exit 1; }
fi
AWS_LABEL=$(sh "$TT" "$CFG" aws label "$AWS_IDX")
AWS_PROFILE_CFG=$(sh "$TT" "$CFG" aws get "$AWS_IDX" profile)
AWS_REGION_CFG=$(sh "$TT" "$CFG" aws get "$AWS_IDX" region)
AWS_ACCOUNT_CFG=$(sh "$TT" "$CFG" aws get "$AWS_IDX" account_id)
[ -n "$AWS_REGION_CFG" ] || { echo "aws.region is required; no ambient region is selected"; exit 1; }
aws_cli() {
  if [ -n "$AWS_PROFILE_CFG" ]; then aws --profile "$AWS_PROFILE_CFG" --region "$AWS_REGION_CFG" "$@"
  else aws --region "$AWS_REGION_CFG" "$@"; fi
}
# Cost Explorer, Budgets, Organizations, Savings Plans, Pricing and Trusted Advisor answer only in us-east-1.
aws_global() {
  if [ -n "$AWS_PROFILE_CFG" ]; then aws --profile "$AWS_PROFILE_CFG" --region us-east-1 "$@"
  else aws --region us-east-1 "$@"; fi
}
# rd ID CLI SERVICE OPERATION [ARGS]: print the JSON object a read returned, or say the
# check is unknown and return 1. Capture first, then parse: a failed read never looks empty.
rd() {
  _id="$1"; shift
  if _o=$("$@" --output json 2>/dev/null) && printf '%s' "$_o" | jq -e 'type == "object"' >/dev/null 2>&1; then
    printf '%s' "$_o" | jq -e '(.NextPageToken // .nextToken // .NextToken // null) == null' >/dev/null 2>&1 || echo "$_id partial: $2 $3 returned more pages than this read; figures are a lower bound" >&2
    printf '%s' "$_o"
  else echo "$_id unknown: $2 $3 failed or returned no result" >&2; return 1; fi
}
AWS_ID=$(aws_cli sts get-caller-identity --output json) || { echo "AWS identity read failed; stop"; exit 1; }
printf '%s' "$AWS_ID" | jq -e --arg expected "$AWS_ACCOUNT_CFG" '.Account and .Arn and ($expected == "" or .Account == $expected)' >/dev/null || { echo "AWS identity differs from aws.account_id or is incomplete; stop"; exit 1; }
printf '%s' "$AWS_ID" | jq -r --arg label "$AWS_LABEL" --arg region "$AWS_REGION_CFG" '"aws target=\($label) region=\($region) account=\(.Account) principal=\(.Arn)"'
ACCOUNT=$(printf '%s' "$AWS_ID" | jq -r .Account)
FIRST="$(date -u +%Y-%m-01)"
PREV="$(date -u -v-1m +%Y-%m-01 2>/dev/null || date -u -d "$FIRST -1 month" +%Y-%m-01)"
NONPROD='^(dev|develop|development|test|testing|qa|uat|stage|staging|sandbox|nonprod|non-prod)$'   # example tag values
INFRA='(vpn|nat|bastion|jump|key|vault|kms|automation|jenkins|runner|dns|domain|ldap|proxy|gateway)'  # never scheduled
START="$(date -u -v-7d +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d '7 days ago' +%Y-%m-%dT%H:%M:%SZ)"
END="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
if R=$(rd COST-AWS-037 aws_cli ec2 describe-instances --filters Name=instance-state-name,Values=running); then
  printf '%s' "$R" | jq -r --arg np "$NONPROD" '.Reservations[]?.Instances[]?
    | ([.Tags[]? | {(.Key | ascii_downcase): .Value}] | add // {}) as $t
    | select((($t.environment // $t.env // $t.stage // "") | ascii_downcase | test($np)))
    | [.InstanceId, .InstanceType, ($t.name // ""), (.LaunchTime // "")] | @tsv' |
  while IFS="$(printf '\t')" read -r id type name launched; do
    if printf '%s' "$name" | grep -Eiq "$INFRA"; then echo "COST-AWS-037 $id $name: infrastructure host, not a schedule candidate"; continue; fi
    if C=$(rd COST-AWS-037 aws_cli cloudwatch get-metric-statistics --namespace AWS/EC2 --metric-name CPUUtilization \
         --dimensions "Name=InstanceId,Value=$id" --start-time "$START" --end-time "$END" --period 3600 --statistics Average); then
      printf '%s' "$C" | jq -r --arg id "$id" --arg type "$type" --arg name "$name" '[.Datapoints[]?.Average] as $a
        | if ($a | length) < 100 then "COST-AWS-037 \($id) \($name): fewer than 100 hourly points; cannot tell a schedule"
          else "COST-AWS-037 \($id) \($type) \($name): non-prod, running 24x7, hourly CPU min \($a | min | floor)% max \($a | max | floor)%" end'
    fi
  done
fi
```

**Expected and what it means.** A non-production server that runs every hour is
a candidate for a work-hours schedule (12 hours on 5 days is about 36% of the
week). Price it as `estimated` from the price list. Flat CPU day and night means
nothing uses it at night; a load that follows office hours confirms the
schedule. Infrastructure hosts (VPN, key storage, NAT, automation) are never
candidates: in the field the first round wrongly listed five. Confirm each
candidate with its owner; a tag is a claim.

## 5. Surplus CPU credits (COST-AWS-038)

```bash
set -eu
CFG="${SCOUTFLO_CONFIG:-}"; [ -n "$CFG" ] || for _c in "./.scoutflo/toolkit.yaml" "$(cat "$HOME/.scoutflo/active-config" 2>/dev/null || true)" "$HOME/.scoutflo/toolkit.yaml"; do [ -f "$_c" ] && { CFG="$_c"; break; }; done
[ -n "$CFG" ] || CFG="$HOME/.scoutflo/toolkit.yaml"
[ -f "$CFG" ] || { echo "missing $CFG; run /scoutflo:connect"; exit 1; }
TT="${CLAUDE_PLUGIN_ROOT}/report-standard/toolkit-targets.sh"
AWS_KIND=$(sh "$TT" "$CFG" aws kind); AWS_N=$(sh "$TT" "$CFG" aws count)
[ "${AWS_N:-0}" -ge 1 ] || { echo "no aws target configured"; exit 1; }
AWS_IDX=0
if [ "$AWS_KIND" = seq ]; then
  AWS_IDX=""; _i=0
  while [ "$_i" -lt "$AWS_N" ]; do
    [ "$(sh "$TT" "$CFG" aws label "$_i")" = "${SCOUTFLO_TARGET:-}" ] && AWS_IDX=$_i
    _i=$((_i+1))
  done
  [ -n "$AWS_IDX" ] || { echo "select a aws target with SCOUTFLO_TARGET; labels: $(sh "$TT" "$CFG" aws labels | tr '\n' ' ')"; exit 1; }
fi
AWS_LABEL=$(sh "$TT" "$CFG" aws label "$AWS_IDX")
AWS_PROFILE_CFG=$(sh "$TT" "$CFG" aws get "$AWS_IDX" profile)
AWS_REGION_CFG=$(sh "$TT" "$CFG" aws get "$AWS_IDX" region)
AWS_ACCOUNT_CFG=$(sh "$TT" "$CFG" aws get "$AWS_IDX" account_id)
[ -n "$AWS_REGION_CFG" ] || { echo "aws.region is required; no ambient region is selected"; exit 1; }
aws_cli() {
  if [ -n "$AWS_PROFILE_CFG" ]; then aws --profile "$AWS_PROFILE_CFG" --region "$AWS_REGION_CFG" "$@"
  else aws --region "$AWS_REGION_CFG" "$@"; fi
}
# Cost Explorer, Budgets, Organizations, Savings Plans, Pricing and Trusted Advisor answer only in us-east-1.
aws_global() {
  if [ -n "$AWS_PROFILE_CFG" ]; then aws --profile "$AWS_PROFILE_CFG" --region us-east-1 "$@"
  else aws --region us-east-1 "$@"; fi
}
# rd ID CLI SERVICE OPERATION [ARGS]: print the JSON object a read returned, or say the
# check is unknown and return 1. Capture first, then parse: a failed read never looks empty.
rd() {
  _id="$1"; shift
  if _o=$("$@" --output json 2>/dev/null) && printf '%s' "$_o" | jq -e 'type == "object"' >/dev/null 2>&1; then
    printf '%s' "$_o" | jq -e '(.NextPageToken // .nextToken // .NextToken // null) == null' >/dev/null 2>&1 || echo "$_id partial: $2 $3 returned more pages than this read; figures are a lower bound" >&2
    printf '%s' "$_o"
  else echo "$_id unknown: $2 $3 failed or returned no result" >&2; return 1; fi
}
AWS_ID=$(aws_cli sts get-caller-identity --output json) || { echo "AWS identity read failed; stop"; exit 1; }
printf '%s' "$AWS_ID" | jq -e --arg expected "$AWS_ACCOUNT_CFG" '.Account and .Arn and ($expected == "" or .Account == $expected)' >/dev/null || { echo "AWS identity differs from aws.account_id or is incomplete; stop"; exit 1; }
printf '%s' "$AWS_ID" | jq -r --arg label "$AWS_LABEL" --arg region "$AWS_REGION_CFG" '"aws target=\($label) region=\($region) account=\(.Account) principal=\(.Arn)"'
ACCOUNT=$(printf '%s' "$AWS_ID" | jq -r .Account)
FIRST="$(date -u +%Y-%m-01)"
PREV="$(date -u -v-1m +%Y-%m-01 2>/dev/null || date -u -d "$FIRST -1 month" +%Y-%m-01)"
START="$(date -u -v-30d +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d '30 days ago' +%Y-%m-%dT%H:%M:%SZ)"
END="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
if R=$(rd COST-AWS-038 aws_cli ec2 describe-instances --filters Name=instance-state-name,Values=running Name=instance-type,Values='t2.*','t3.*','t3a.*','t4g.*'); then
  printf '%s' "$R" | jq -r '.Reservations[]?.Instances[]? | [.InstanceId, .InstanceType] | @tsv' |
  while IFS="$(printf '\t')" read -r id type; do
    if C=$(rd COST-AWS-038 aws_cli cloudwatch get-metric-statistics --namespace AWS/EC2 --metric-name CPUSurplusCreditsCharged \
         --dimensions "Name=InstanceId,Value=$id" --start-time "$START" --end-time "$END" --period 86400 --statistics Sum); then
      printf '%s' "$C" | jq -r --arg id "$id" --arg type "$type" '([.Datapoints[]?.Sum] | add // 0) as $c
        | select($c > 0) | "COST-AWS-038 \($id) \($type): \($c) surplus credits charged in 30 days"'
    fi
  done
fi
```

**Expected and what it means.** Charged surplus credits mean the server runs
above its baseline most of the time. The billed amount is on the bill under a
`CPUCredits` usage type (measured). Compare base plus credits with a
non-burstable type of the same size before recommending a change.

## 6. Price-checked family moves (COST-AWS-039)

```bash
set -eu
CFG="${SCOUTFLO_CONFIG:-}"; [ -n "$CFG" ] || for _c in "./.scoutflo/toolkit.yaml" "$(cat "$HOME/.scoutflo/active-config" 2>/dev/null || true)" "$HOME/.scoutflo/toolkit.yaml"; do [ -f "$_c" ] && { CFG="$_c"; break; }; done
[ -n "$CFG" ] || CFG="$HOME/.scoutflo/toolkit.yaml"
[ -f "$CFG" ] || { echo "missing $CFG; run /scoutflo:connect"; exit 1; }
TT="${CLAUDE_PLUGIN_ROOT}/report-standard/toolkit-targets.sh"
AWS_KIND=$(sh "$TT" "$CFG" aws kind); AWS_N=$(sh "$TT" "$CFG" aws count)
[ "${AWS_N:-0}" -ge 1 ] || { echo "no aws target configured"; exit 1; }
AWS_IDX=0
if [ "$AWS_KIND" = seq ]; then
  AWS_IDX=""; _i=0
  while [ "$_i" -lt "$AWS_N" ]; do
    [ "$(sh "$TT" "$CFG" aws label "$_i")" = "${SCOUTFLO_TARGET:-}" ] && AWS_IDX=$_i
    _i=$((_i+1))
  done
  [ -n "$AWS_IDX" ] || { echo "select a aws target with SCOUTFLO_TARGET; labels: $(sh "$TT" "$CFG" aws labels | tr '\n' ' ')"; exit 1; }
fi
AWS_LABEL=$(sh "$TT" "$CFG" aws label "$AWS_IDX")
AWS_PROFILE_CFG=$(sh "$TT" "$CFG" aws get "$AWS_IDX" profile)
AWS_REGION_CFG=$(sh "$TT" "$CFG" aws get "$AWS_IDX" region)
AWS_ACCOUNT_CFG=$(sh "$TT" "$CFG" aws get "$AWS_IDX" account_id)
[ -n "$AWS_REGION_CFG" ] || { echo "aws.region is required; no ambient region is selected"; exit 1; }
aws_cli() {
  if [ -n "$AWS_PROFILE_CFG" ]; then aws --profile "$AWS_PROFILE_CFG" --region "$AWS_REGION_CFG" "$@"
  else aws --region "$AWS_REGION_CFG" "$@"; fi
}
# Cost Explorer, Budgets, Organizations, Savings Plans, Pricing and Trusted Advisor answer only in us-east-1.
aws_global() {
  if [ -n "$AWS_PROFILE_CFG" ]; then aws --profile "$AWS_PROFILE_CFG" --region us-east-1 "$@"
  else aws --region us-east-1 "$@"; fi
}
# rd ID CLI SERVICE OPERATION [ARGS]: print the JSON object a read returned, or say the
# check is unknown and return 1. Capture first, then parse: a failed read never looks empty.
rd() {
  _id="$1"; shift
  if _o=$("$@" --output json 2>/dev/null) && printf '%s' "$_o" | jq -e 'type == "object"' >/dev/null 2>&1; then
    printf '%s' "$_o" | jq -e '(.NextPageToken // .nextToken // .NextToken // null) == null' >/dev/null 2>&1 || echo "$_id partial: $2 $3 returned more pages than this read; figures are a lower bound" >&2
    printf '%s' "$_o"
  else echo "$_id unknown: $2 $3 failed or returned no result" >&2; return 1; fi
}
AWS_ID=$(aws_cli sts get-caller-identity --output json) || { echo "AWS identity read failed; stop"; exit 1; }
printf '%s' "$AWS_ID" | jq -e --arg expected "$AWS_ACCOUNT_CFG" '.Account and .Arn and ($expected == "" or .Account == $expected)' >/dev/null || { echo "AWS identity differs from aws.account_id or is incomplete; stop"; exit 1; }
printf '%s' "$AWS_ID" | jq -r --arg label "$AWS_LABEL" --arg region "$AWS_REGION_CFG" '"aws target=\($label) region=\($region) account=\(.Account) principal=\(.Arn)"'
ACCOUNT=$(printf '%s' "$AWS_ID" | jq -r .Account)
FIRST="$(date -u +%Y-%m-01)"
PREV="$(date -u -v-1m +%Y-%m-01 2>/dev/null || date -u -d "$FIRST -1 month" +%Y-%m-01)"
CURRENT_TYPE="m6a.xlarge"     # example: the type on the bill
CANDIDATE_TYPE="m8a.xlarge"   # example: the type you would propose
REGION_CODE="$AWS_REGION_CFG"
for t in "$CURRENT_TYPE" "$CANDIDATE_TYPE"; do
  if P=$(rd COST-AWS-039 aws_global pricing get-products --service-code AmazonEC2 --filters \
       "Type=TERM_MATCH,Field=instanceType,Value=$t" "Type=TERM_MATCH,Field=regionCode,Value=$REGION_CODE" \
       "Type=TERM_MATCH,Field=operatingSystem,Value=Linux" "Type=TERM_MATCH,Field=tenancy,Value=Shared" \
       "Type=TERM_MATCH,Field=preInstalledSw,Value=NA" "Type=TERM_MATCH,Field=capacitystatus,Value=Used"); then
    printf '%s' "$P" | jq -r --arg t "$t" --arg d "$(date -u +%Y-%m-%d)" '[.PriceList[]? | fromjson | .terms.OnDemand[]?.priceDimensions[]?.pricePerUnit.USD | tonumber] | min // null
      | if . == null then "COST-AWS-039 \($t): no on-demand price returned" else "COST-AWS-039 \($t): \(.) USD per hour on demand (price list read \($d))" end'
  fi
done
```

**Expected and what it means.** Recommend a move only when the candidate is
cheaper in this region and fits the workload. In the field an m8a cost 2.3 times
the m6a it would replace, and Graviton gave no gain over m6a. A newer family
that costs more is a clean result, written down.

## 7. EKS node capacity by provisioner (COST-AWS-040)

```bash
set -eu
CFG="${SCOUTFLO_CONFIG:-}"; [ -n "$CFG" ] || for _c in "./.scoutflo/toolkit.yaml" "$(cat "$HOME/.scoutflo/active-config" 2>/dev/null || true)" "$HOME/.scoutflo/toolkit.yaml"; do [ -f "$_c" ] && { CFG="$_c"; break; }; done
[ -n "$CFG" ] || CFG="$HOME/.scoutflo/toolkit.yaml"
[ -f "$CFG" ] || { echo "missing $CFG; run /scoutflo:connect"; exit 1; }
TT="${CLAUDE_PLUGIN_ROOT}/report-standard/toolkit-targets.sh"
AWS_KIND=$(sh "$TT" "$CFG" aws kind); AWS_N=$(sh "$TT" "$CFG" aws count)
[ "${AWS_N:-0}" -ge 1 ] || { echo "no aws target configured"; exit 1; }
AWS_IDX=0
if [ "$AWS_KIND" = seq ]; then
  AWS_IDX=""; _i=0
  while [ "$_i" -lt "$AWS_N" ]; do
    [ "$(sh "$TT" "$CFG" aws label "$_i")" = "${SCOUTFLO_TARGET:-}" ] && AWS_IDX=$_i
    _i=$((_i+1))
  done
  [ -n "$AWS_IDX" ] || { echo "select a aws target with SCOUTFLO_TARGET; labels: $(sh "$TT" "$CFG" aws labels | tr '\n' ' ')"; exit 1; }
fi
AWS_LABEL=$(sh "$TT" "$CFG" aws label "$AWS_IDX")
AWS_PROFILE_CFG=$(sh "$TT" "$CFG" aws get "$AWS_IDX" profile)
AWS_REGION_CFG=$(sh "$TT" "$CFG" aws get "$AWS_IDX" region)
AWS_ACCOUNT_CFG=$(sh "$TT" "$CFG" aws get "$AWS_IDX" account_id)
[ -n "$AWS_REGION_CFG" ] || { echo "aws.region is required; no ambient region is selected"; exit 1; }
aws_cli() {
  if [ -n "$AWS_PROFILE_CFG" ]; then aws --profile "$AWS_PROFILE_CFG" --region "$AWS_REGION_CFG" "$@"
  else aws --region "$AWS_REGION_CFG" "$@"; fi
}
# Cost Explorer, Budgets, Organizations, Savings Plans, Pricing and Trusted Advisor answer only in us-east-1.
aws_global() {
  if [ -n "$AWS_PROFILE_CFG" ]; then aws --profile "$AWS_PROFILE_CFG" --region us-east-1 "$@"
  else aws --region us-east-1 "$@"; fi
}
# rd ID CLI SERVICE OPERATION [ARGS]: print the JSON object a read returned, or say the
# check is unknown and return 1. Capture first, then parse: a failed read never looks empty.
rd() {
  _id="$1"; shift
  if _o=$("$@" --output json 2>/dev/null) && printf '%s' "$_o" | jq -e 'type == "object"' >/dev/null 2>&1; then
    printf '%s' "$_o" | jq -e '(.NextPageToken // .nextToken // .NextToken // null) == null' >/dev/null 2>&1 || echo "$_id partial: $2 $3 returned more pages than this read; figures are a lower bound" >&2
    printf '%s' "$_o"
  else echo "$_id unknown: $2 $3 failed or returned no result" >&2; return 1; fi
}
AWS_ID=$(aws_cli sts get-caller-identity --output json) || { echo "AWS identity read failed; stop"; exit 1; }
printf '%s' "$AWS_ID" | jq -e --arg expected "$AWS_ACCOUNT_CFG" '.Account and .Arn and ($expected == "" or .Account == $expected)' >/dev/null || { echo "AWS identity differs from aws.account_id or is incomplete; stop"; exit 1; }
printf '%s' "$AWS_ID" | jq -r --arg label "$AWS_LABEL" --arg region "$AWS_REGION_CFG" '"aws target=\($label) region=\($region) account=\(.Account) principal=\(.Arn)"'
ACCOUNT=$(printf '%s' "$AWS_ID" | jq -r .Account)
FIRST="$(date -u +%Y-%m-01)"
PREV="$(date -u -v-1m +%Y-%m-01 2>/dev/null || date -u -d "$FIRST -1 month" +%Y-%m-01)"
if L=$(rd COST-AWS-040 aws_cli eks list-clusters); then
  printf '%s' "$L" | jq -r '.clusters[]?' | while IFS= read -r c; do
    if D=$(rd COST-AWS-040 aws_cli eks describe-cluster --name "$c"); then
      printf '%s' "$D" | jq -r --arg c "$c" '.cluster | "\($c): version \(.version), public endpoint \(.resourcesVpcConfig.endpointPublicAccess)"
        + (if .resourcesVpcConfig.endpointPublicAccess == false then "; private endpoint: kubectl reads need an in-VPC runner or SSM (a limit, not \"no data\")" else "" end)'
    fi
    if N=$(rd COST-AWS-040 aws_cli eks list-nodegroups --cluster-name "$c"); then
      printf '%s' "$N" | jq -r '.nodegroups[]?' | while IFS= read -r g; do
        if G=$(rd COST-AWS-040 aws_cli eks describe-nodegroup --cluster-name "$c" --nodegroup-name "$g"); then
          printf '%s' "$G" | jq -r --arg c "$c" '.nodegroup | "COST-AWS-040 \($c)/\(.nodegroupName): mng min \(.scalingConfig.minSize) desired \(.scalingConfig.desiredSize) max \(.scalingConfig.maxSize) types \((.instanceTypes // []) | join(",")) \(.capacityType)"
            + (if .scalingConfig.desiredSize == .scalingConfig.minSize and .scalingConfig.minSize > 0 then " PINNED AT MINIMUM" else "" end)'
        fi
      done
    fi
    if I=$(rd COST-AWS-040 aws_cli ec2 describe-instances --filters Name=instance-state-name,Values=running "Name=tag-key,Values=kubernetes.io/cluster/$c"); then
      printf '%s' "$I" | jq -r --arg c "$c" '[.Reservations[]?.Instances[]? | ([.Tags[]? | {(.Key): .Value}] | add // {}) as $t
        | if $t["karpenter.sh/nodepool"] then "karpenter" elif $t["eks:nodegroup-name"] then "mng" else "other" end]
        | "COST-AWS-040 \($c): nodes by provisioner mng=\(map(select(. == "mng")) | length) karpenter=\(map(select(. == "karpenter")) | length) other=\(map(select(. == "other")) | length)"'
    fi
  done
fi
```

**Expected and what it means.**

- Name the lever that governs most nodes. When most nodes sit in managed node
  groups pinned at their minimum, the minimum is the lever; a Karpenter setting
  changes nothing for them.
- Many small node groups of the same family (fragmented groups) each keep their
  own floor and spare room. List them with their node counts.
- A private endpoint is a stated limit: the workload-side checks in
  kubernetes-cost.md need an in-VPC runner or SSM session.
- Lowering a minimum is estimated (nodes × price list). Check the blockers in
  kubernetes-cost.md (COST-K8S-013) and the failure capacity first.

## 8. Graviton readiness per image (COST-AWS-041)

List the images running in the cluster with kubernetes-cost.md COST-K8S-016,
then check each ECR image's manifest:

```bash
set -eu
CFG="${SCOUTFLO_CONFIG:-}"; [ -n "$CFG" ] || for _c in "./.scoutflo/toolkit.yaml" "$(cat "$HOME/.scoutflo/active-config" 2>/dev/null || true)" "$HOME/.scoutflo/toolkit.yaml"; do [ -f "$_c" ] && { CFG="$_c"; break; }; done
[ -n "$CFG" ] || CFG="$HOME/.scoutflo/toolkit.yaml"
[ -f "$CFG" ] || { echo "missing $CFG; run /scoutflo:connect"; exit 1; }
TT="${CLAUDE_PLUGIN_ROOT}/report-standard/toolkit-targets.sh"
AWS_KIND=$(sh "$TT" "$CFG" aws kind); AWS_N=$(sh "$TT" "$CFG" aws count)
[ "${AWS_N:-0}" -ge 1 ] || { echo "no aws target configured"; exit 1; }
AWS_IDX=0
if [ "$AWS_KIND" = seq ]; then
  AWS_IDX=""; _i=0
  while [ "$_i" -lt "$AWS_N" ]; do
    [ "$(sh "$TT" "$CFG" aws label "$_i")" = "${SCOUTFLO_TARGET:-}" ] && AWS_IDX=$_i
    _i=$((_i+1))
  done
  [ -n "$AWS_IDX" ] || { echo "select a aws target with SCOUTFLO_TARGET; labels: $(sh "$TT" "$CFG" aws labels | tr '\n' ' ')"; exit 1; }
fi
AWS_LABEL=$(sh "$TT" "$CFG" aws label "$AWS_IDX")
AWS_PROFILE_CFG=$(sh "$TT" "$CFG" aws get "$AWS_IDX" profile)
AWS_REGION_CFG=$(sh "$TT" "$CFG" aws get "$AWS_IDX" region)
AWS_ACCOUNT_CFG=$(sh "$TT" "$CFG" aws get "$AWS_IDX" account_id)
[ -n "$AWS_REGION_CFG" ] || { echo "aws.region is required; no ambient region is selected"; exit 1; }
aws_cli() {
  if [ -n "$AWS_PROFILE_CFG" ]; then aws --profile "$AWS_PROFILE_CFG" --region "$AWS_REGION_CFG" "$@"
  else aws --region "$AWS_REGION_CFG" "$@"; fi
}
# Cost Explorer, Budgets, Organizations, Savings Plans, Pricing and Trusted Advisor answer only in us-east-1.
aws_global() {
  if [ -n "$AWS_PROFILE_CFG" ]; then aws --profile "$AWS_PROFILE_CFG" --region us-east-1 "$@"
  else aws --region us-east-1 "$@"; fi
}
# rd ID CLI SERVICE OPERATION [ARGS]: print the JSON object a read returned, or say the
# check is unknown and return 1. Capture first, then parse: a failed read never looks empty.
rd() {
  _id="$1"; shift
  if _o=$("$@" --output json 2>/dev/null) && printf '%s' "$_o" | jq -e 'type == "object"' >/dev/null 2>&1; then
    printf '%s' "$_o" | jq -e '(.NextPageToken // .nextToken // .NextToken // null) == null' >/dev/null 2>&1 || echo "$_id partial: $2 $3 returned more pages than this read; figures are a lower bound" >&2
    printf '%s' "$_o"
  else echo "$_id unknown: $2 $3 failed or returned no result" >&2; return 1; fi
}
AWS_ID=$(aws_cli sts get-caller-identity --output json) || { echo "AWS identity read failed; stop"; exit 1; }
printf '%s' "$AWS_ID" | jq -e --arg expected "$AWS_ACCOUNT_CFG" '.Account and .Arn and ($expected == "" or .Account == $expected)' >/dev/null || { echo "AWS identity differs from aws.account_id or is incomplete; stop"; exit 1; }
printf '%s' "$AWS_ID" | jq -r --arg label "$AWS_LABEL" --arg region "$AWS_REGION_CFG" '"aws target=\($label) region=\($region) account=\(.Account) principal=\(.Arn)"'
ACCOUNT=$(printf '%s' "$AWS_ID" | jq -r .Account)
FIRST="$(date -u +%Y-%m-01)"
PREV="$(date -u -v-1m +%Y-%m-01 2>/dev/null || date -u -d "$FIRST -1 month" +%Y-%m-01)"
REPO="example/app"   # example: one repository from the image list
TAG="latest"         # example: the tag actually deployed
if B=$(rd COST-AWS-041 aws_cli ecr batch-get-image --repository-name "$REPO" --image-ids "imageTag=$TAG" \
     --accepted-media-types application/vnd.docker.distribution.manifest.list.v2+json application/vnd.oci.image.index.v1+json application/vnd.docker.distribution.manifest.v2+json application/vnd.oci.image.manifest.v1+json); then
  printf '%s' "$B" | jq -r --arg r "$REPO" --arg t "$TAG" '.images[0]? // empty | (.imageManifest | fromjson) as $m
    | if $m.manifests then "COST-AWS-041 \($r):\($t) platforms: \([$m.manifests[].platform | "\(.os)/\(.architecture)"] | join(", "))"
      else "COST-AWS-041 \($r):\($t) single-architecture image; build arm64 before moving to Graviton" end'
fi
```

**Expected and what it means.** An image with an `arm64` entry can move; a
single-architecture image needs a build change first. Price the move with
COST-AWS-039; in some regions Graviton saves nothing over AMD families.

## 9. Forbidden commands

Never run: `ec2 stop-instances`, `ec2 start-instances`, `ec2 terminate-instances`,
`ec2 modify-instance-attribute`, `ec2 modify-instance-credit-specification`,
`eks update-nodegroup-config`, `eks update-nodegroup-version`,
`eks update-cluster-config`, `eks delete-nodegroup`,
`autoscaling update-auto-scaling-group`, `autoscaling set-desired-capacity`,
`scheduler create-schedule`, `ecr put-image`, `ecr batch-delete-image`,
`compute-optimizer update-enrollment-status`.
