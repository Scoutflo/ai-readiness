# audit-cost (AWS): security services, network, data transfer and small services

Area 8 (security services), area 9 (network and data transfer) and area 10
(small services) of [audit-cost](../SKILL.md). Rules, target and region
handling are in [aws-cost.md](aws-cost.md); this file adds COST-AWS-054…058.
Every block is read-only and says `unknown` when a read fails.

## 1. Rules for this area

- **Security services change only with security sign-off.** Every row in
  COST-AWS-054 carries `gate: "security sign-off"` and rule `open-decision`
  (realistic 0) until the customer's security owner agrees.
- **Cross-zone traffic is billed in both directions.** Real traffic is about
  half the billed bytes. Tie step changes to dated events (a platform go-live, a
  migration) before naming a source.
- **Flow logs that record only rejected traffic cannot attribute anything.**
  Say so as a limit; use Prometheus bytes per pod instead.
- **Never read a secret.** Count secrets and their API calls; never call
  `get-secret-value`.

## 2. Catalog

| ID | Signal | Read (all read-only) | IAM actions | Figure |
| --- | --- | --- | --- | --- |
| COST-AWS-054 | Security services: GuardDuty features and usage spikes, Inspector rescan window, Security Hub standards, Config recording frequency, duplicate CloudTrail trails | `guardduty list-detectors`, `guardduty get-detector`, `inspector2 get-configuration`, `inspector2 batch-get-account-status`, `securityhub get-enabled-standards`, `configservice describe-configuration-recorders`, `cloudtrail describe-trails`, `ce get-cost-and-usage` (daily) | `guardduty:ListDetectors`, `guardduty:GetDetector`, `inspector2:GetConfiguration`, `inspector2:BatchGetAccountStatus`, `securityhub:GetEnabledStandards`, `config:DescribeConfigurationRecorders`, `cloudtrail:DescribeTrails`, `ce:GetCostAndUsage` | Measured cost; savings estimated, behind security sign-off |
| COST-AWS-055 | Cross-zone data transfer trend and step changes | `ce get-cost-and-usage` (monthly and daily, `DataTransfer-Regional-Bytes`) | `ce:GetCostAndUsage` | Measured |
| COST-AWS-056 | Flow logs cannot attribute traffic (reject-only or none) | `ec2 describe-flow-logs`, `ec2 describe-vpcs` | `ec2:DescribeFlowLogs`, `ec2:DescribeVpcs` | Limit; no figure |
| COST-AWS-057 | Fixed network charges: public IPv4 addresses, interface endpoints, Transit Gateway, load balancers, VPN, WAF, KMS keys | `ec2 describe-network-interfaces`, `ec2 describe-vpc-endpoints`, `ec2 describe-transit-gateway-attachments`, `ec2 describe-vpc-peering-connections`, `elbv2 describe-load-balancers`, `ec2 describe-vpn-connections`, `wafv2 list-web-acls`, `kms list-keys`, `ce get-cost-and-usage` | `ec2:Describe*`, `elasticloadbalancing:DescribeLoadBalancers`, `wafv2:ListWebACLs`, `kms:ListKeys`, `ce:GetCostAndUsage` | Measured cost; savings estimated |
| COST-AWS-058 | Small services: Secrets Manager count, ECR repositories without lifecycle rules, Lambda architecture and memory, EFS with nothing stored | `secretsmanager list-secrets`, `ecr describe-repositories`, `ecr get-lifecycle-policy`, `lambda list-functions`, `efs describe-file-systems` | `secretsmanager:ListSecrets`, `ecr:DescribeRepositories`, `ecr:GetLifecyclePolicy`, `lambda:ListFunctions`, `elasticfilesystem:DescribeFileSystems` | Presence fact; estimated where priced |

## 3. Security services (COST-AWS-054)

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
if D=$(rd COST-AWS-054 aws_cli guardduty list-detectors); then
  printf '%s' "$D" | jq -r '.DetectorIds[]?' | while IFS= read -r d; do
    if G=$(rd COST-AWS-054 aws_cli guardduty get-detector --detector-id "$d"); then
      printf '%s' "$G" | jq -c '{guardduty: .Status, features: [.Features[]? | {name: .Name, status: .Status}]}'
    fi
  done
fi
if I=$(rd COST-AWS-054 aws_cli inspector2 get-configuration); then
  printf '%s' "$I" | jq -c '{inspector_ecr_rescan: (.ecrConfiguration.rescanDurationState.rescanDuration // "not reported")}'
fi
if A=$(rd COST-AWS-054 aws_cli inspector2 batch-get-account-status); then
  printf '%s' "$A" | jq -c '{inspector_scanning: ([.accounts[]?.resourceState | to_entries[]? | {(.key): .value.status}] | add // {})}'
fi
if S=$(rd COST-AWS-054 aws_cli securityhub get-enabled-standards); then
  printf '%s' "$S" | jq -c '{security_hub_standards: [.StandardsSubscriptions[]?.StandardsArn | (split("/") | .[-3:] | join("/"))]}'
fi
if C=$(rd COST-AWS-054 aws_cli configservice describe-configuration-recorders); then
  printf '%s' "$C" | jq -c '{config_recorders: [.ConfigurationRecorders[]? | {all_supported: .recordingGroup.allSupported, frequency: (.recordingMode.recordingFrequency // "CONTINUOUS")}]}'
fi
if T=$(rd COST-AWS-054 aws_cli cloudtrail describe-trails); then
  printf '%s' "$T" | jq -c '{trails: [.trailList[]? | {name: .Name, multi_region: .IsMultiRegionTrail, home: .HomeRegion}], note: "the first copy of management events is free; each extra trail recording them is charged"}'
fi
START="$(date -u -v-30d +%Y-%m-%d 2>/dev/null || date -u -d '30 days ago' +%Y-%m-%d)"
TODAY="$(date -u +%Y-%m-%d)"
FILTER='{"Dimensions":{"Key":"SERVICE","Values":["Amazon GuardDuty","Amazon Inspector","AWS Security Hub","AWS Config","AWS CloudTrail"]}}'
if C=$(rd COST-AWS-054 aws_global ce get-cost-and-usage --time-period "Start=$START,End=$TODAY" --granularity DAILY \
     --metrics UnblendedCost --filter "$FILTER" --group-by Type=DIMENSION,Key=USAGE_TYPE); then
  printf '%s' "$C" | jq -c '[.ResultsByTime[]? | .TimePeriod.Start as $d | .Groups[]? | {d: $d, u: .Keys[0], usd: (.Metrics.UnblendedCost.Amount | tonumber)}]
    | group_by(.u) | map({usage: .[0].u, total_usd: (map(.usd) | add), max_day_usd: (map(.usd) | max), median_day_usd: (map(.usd) | sort | .[length / 2 | floor])})
    | map(select(.total_usd >= 5)) | map(. + {spike: (.median_day_usd > 0 and .max_day_usd > 3 * .median_day_usd)}) | sort_by(-.total_usd)'
fi
```

**Expected and what it means.** A daily usage type more than three times its
median is a spike: name the date and look for its cause (in the field,
GuardDuty's EKS audit-log analysis jumped to about eight times normal for three
days, cause not found). A long Inspector rescan window keeps paying to rescan
old images. A single Security Hub standard, or Security Hub's per-resource
pricing, is priced with AWS's estimator in the console; note it as a step for
the customer when the estimator cannot be read. Config recording every change
on busy resources can cost more than daily recording. More than one trail
recording management events pays for the extra copies. Every proposal here
waits on security sign-off.

## 4. Cross-zone data transfer (COST-AWS-055)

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
SIX="$(date -u -v-6m +%Y-%m-01 2>/dev/null || date -u -d "$FIRST -6 month" +%Y-%m-01)"
if C=$(rd COST-AWS-055 aws_global ce get-cost-and-usage --time-period "Start=$SIX,End=$FIRST" --granularity MONTHLY \
     --metrics UnblendedCost UsageQuantity --group-by Type=DIMENSION,Key=USAGE_TYPE); then
  printf '%s' "$C" | jq -c '[.ResultsByTime[]? | {month: .TimePeriod.Start,
      gb: ([.Groups[]? | select(.Keys[0] | test("DataTransfer-Regional-Bytes")) | .Metrics.UsageQuantity.Amount | tonumber] | add // 0),
      usd: ([.Groups[]? | select(.Keys[0] | test("DataTransfer-Regional-Bytes")) | .Metrics.UnblendedCost.Amount | tonumber] | add // 0)}]
    | . as $m | [range(0; length) as $i | $m[$i] + {step: (if $i > 0 and $m[$i - 1].gb > 0 and $m[$i].gb >= 1.5 * $m[$i - 1].gb then "x\($m[$i].gb / $m[$i - 1].gb * 10 | round / 10) vs previous month" else null end)}]'
fi
```

**Expected and what it means.** The monthly billed gigabytes and cost of
cross-zone transfer, with any month at least 1.5 times the one before marked.
Ask the customer for go-live and migration dates and tie each step to one
(in the field it doubled in the month a new platform went live). Real traffic
is about half the billed bytes. Find the sources with Prometheus bytes per pod
and node zone (kubernetes-cost.md COST-K8S-017); check Kafka rack awareness and
topology-aware routing. Never name a source from the bill alone.

## 5. Flow-log attribution (COST-AWS-056)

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
if V=$(rd COST-AWS-056 aws_cli ec2 describe-vpcs) && F=$(rd COST-AWS-056 aws_cli ec2 describe-flow-logs); then
  jq -n --argjson v "$V" --argjson f "$F" '[$v.Vpcs[]?.VpcId] as $vpcs
    | [$vpcs[] | . as $id | {vpc: $id, flow_logs: [$f.FlowLogs[]? | select(.ResourceId == $id) | {traffic: .TrafficType, format: (.LogFormat // "default")}]}]
    | map(. + {can_attribute: ([.flow_logs[] | select(.traffic == "ALL" or .traffic == "ACCEPT")] | length > 0)})'
fi
```

**Expected and what it means.** A VPC whose flow logs record only rejected
traffic, or have none, cannot show who sends cross-zone bytes. Report it as a
limit, not as "no traffic", and use the Prometheus path. Turning on accepted
traffic costs money; it is the customer's choice (also scored by audit-aws
AWS-074).

## 6. Fixed network charges (COST-AWS-057)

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
if N=$(rd COST-AWS-057 aws_cli ec2 describe-network-interfaces); then
  printf '%s' "$N" | jq -c '{public_ipv4_addresses: ([.NetworkInterfaces[]? | select(.Association.PublicIp) ] | length)}'
fi
if E=$(rd COST-AWS-057 aws_cli ec2 describe-vpc-endpoints); then
  printf '%s' "$E" | jq -c '{interface_endpoints: [.VpcEndpoints[]? | select(.VpcEndpointType == "Interface") | {id: .VpcEndpointId, service: .ServiceName, vpc: .VpcId, zones: ([.SubnetIds[]?] | length)}]}'
fi
if T=$(rd COST-AWS-057 aws_cli ec2 describe-transit-gateway-attachments); then
  printf '%s' "$T" | jq -c '{transit_gateway_attachments: ([.TransitGatewayAttachments[]?] | length)}'
fi
if P=$(rd COST-AWS-057 aws_cli ec2 describe-vpc-peering-connections); then
  printf '%s' "$P" | jq -c '{vpc_peerings: ([.VpcPeeringConnections[]? | select(.Status.Code == "active")] | length)}'
fi
if L=$(rd COST-AWS-057 aws_cli elbv2 describe-load-balancers); then
  printf '%s' "$L" | jq -c '{load_balancers: ([.LoadBalancers[]?] | group_by(.Type) | map({(.[0].Type): length}) | add // {})}'
fi
if V=$(rd COST-AWS-057 aws_cli ec2 describe-vpn-connections); then
  printf '%s' "$V" | jq -c '{vpn_connections: ([.VpnConnections[]? | select(.State == "available")] | length)}'
fi
if W=$(rd COST-AWS-057 aws_cli wafv2 list-web-acls --scope REGIONAL); then
  printf '%s' "$W" | jq -c '{regional_web_acls: ([.WebACLs[]?] | length)}'
fi
if K=$(rd COST-AWS-057 aws_cli kms list-keys); then
  printf '%s' "$K" | jq -c '{kms_keys_including_aws_managed: ([.Keys[]?] | length)}'
fi
FILTER='{"Dimensions":{"Key":"SERVICE","Values":["Amazon Virtual Private Cloud","Amazon Elastic Compute Cloud - Compute","EC2 - Other","Elastic Load Balancing","AWS Key Management Service","AWS WAF"]}}'
if C=$(rd COST-AWS-057 aws_global ce get-cost-and-usage --time-period "Start=$PREV,End=$FIRST" --granularity MONTHLY \
     --metrics UnblendedCost --filter "$FILTER" --group-by Type=DIMENSION,Key=USAGE_TYPE); then
  printf '%s' "$C" | jq -c '[.ResultsByTime[]?.Groups[]? | {usage: .Keys[0], usd: (.Metrics.UnblendedCost.Amount | tonumber)}
    | select(.usage | test("PublicIPv4|VpcEndpoint|TransitGateway|LoadBalancerUsage|LCUUsage|VPN|KMS|WebACL|NatGateway"))] | sort_by(-.usd)'
fi
```

**Expected and what it means.** Each public IPv4 address is charged by the hour
whether in use or not; list the ones a load balancer or NAT does not need. An
interface endpoint is charged per zone per hour; one with no traffic for 14
days (`AWS/PrivateLinkEndpoints` `BytesProcessed`) is a candidate. Compare
Transit Gateway attachment and data charges with peering for a small number of
VPCs. Several lightly used load balancers can often share one. Count
customer-managed KMS keys (`kms describe-key` shows the manager) before calling
the key count a cost. A partner allowlist that pins NAT addresses is a `gate`
on any change to them.

## 7. Small services (COST-AWS-058)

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
if S=$(rd COST-AWS-058 aws_cli secretsmanager list-secrets); then
  printf '%s' "$S" | jq -c '{secrets: ([.SecretList[]?] | length), not_accessed_90d: ([.SecretList[]? | select((.LastAccessedDate // "") < (now - 7776000 | todate))] | length)}'
fi
if R=$(rd COST-AWS-058 aws_cli ecr describe-repositories); then
  printf '%s' "$R" | jq -r '.repositories[]?.repositoryName' | while IFS= read -r r; do
    if aws_cli ecr get-lifecycle-policy --repository-name "$r" --output json >/dev/null 2>&1; then :; else echo "COST-AWS-058 ecr $r: no lifecycle policy, or the read was denied"; fi
  done
fi
if L=$(rd COST-AWS-058 aws_cli lambda list-functions); then
  printf '%s' "$L" | jq -c '{functions: ([.Functions[]?] | length),
    x86_64: ([.Functions[]? | select(((.Architectures // ["x86_64"]) | index("arm64")) | not)] | length),
    memory_mb_ge_1024: [.Functions[]? | select(.MemorySize >= 1024) | {name: .FunctionName, memory_mb: .MemorySize}]}'
fi
if E=$(rd COST-AWS-058 aws_cli efs describe-file-systems); then
  printf '%s' "$E" | jq -c '{efs: [.FileSystems[]? | {id: .FileSystemId, stored_mib: ((.SizeInBytes.Value // 0) / 1048576 | floor), mount_targets: .NumberOfMountTargets}]}'
fi
```

**Expected and what it means.** Secrets cost per secret per month plus API
calls; frequent polling by a sync tool multiplies the calls (check the API-call
usage type). An ECR repository without a lifecycle rule keeps every image. A
Lambda function on x86 can often move to arm64 for a lower price per
GB-second; use Compute Optimizer's memory figure (COST-AWS-003) before
changing memory. An EFS file system with almost nothing stored still bills its
throughput mode and is a retirement candidate after its owner confirms.

## 8. Forbidden commands

Never run: `guardduty update-detector`, `guardduty delete-detector`,
`inspector2 update-configuration`, `inspector2 disable`,
`securityhub batch-disable-standards`, `securityhub disable-security-hub`,
`configservice put-configuration-recorder`, `configservice stop-configuration-recorder`,
`cloudtrail delete-trail`, `cloudtrail stop-logging`, `ec2 create-flow-logs`,
`ec2 delete-vpc-endpoints`, `ec2 release-address`, `ec2 disassociate-address`,
`elbv2 delete-load-balancer`, `ec2 delete-vpn-connection`,
`wafv2 delete-web-acl`, `kms schedule-key-deletion`, `kms disable-key`,
`secretsmanager get-secret-value`, `secretsmanager delete-secret`,
`ecr put-lifecycle-policy`, `lambda update-function-configuration`,
`efs delete-file-system`.
