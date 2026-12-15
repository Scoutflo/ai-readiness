# audit-cost (AWS): databases, caches and CloudWatch

Area 6 (databases and caches) and area 7 (logging and metrics) of
[audit-cost](../SKILL.md). Rules, target and region handling are in
[aws-cost.md](aws-cost.md); this file adds COST-AWS-049…053. Every block is
read-only and says `unknown` when a read fails.

## 1. Rules for this area

- **Dates and eligibility change; read them at run time.** Support-end dates,
  extended-support surcharges and storage-mode prices come from the current AWS
  page for each engine, recorded with its URL and read date. Never reuse a date
  from an earlier run.
- **Self-managed is not automatically worse.** In the field, the managed
  equivalent of a self-run database cost about 1.8 times as much; the advice was
  to keep it and shrink it. Price both before recommending a move.
- **Log retention is a gate.** A log group or an old search cluster may have to
  stay readable for a recorded window. Name the window in `gate`.

## 2. Catalog

| ID | Signal | Read (all read-only) | IAM actions | Figure |
| --- | --- | --- | --- | --- |
| COST-AWS-049 | Storage I/O above about a quarter of a DocumentDB or Aurora cluster's cost on standard storage | `ce get-cost-and-usage` by USAGE_TYPE, `docdb describe-db-clusters`, `rds describe-db-clusters` | `ce:GetCostAndUsage`, `rds:DescribeDBClusters` | Measured share; the saving is estimated |
| COST-AWS-050 | Database and cache shape: serverless minimums, Multi-AZ outside production, Redis OSS where Valkey costs less, self-managed databases | `rds describe-db-instances`, `rds describe-db-clusters`, `elasticache describe-replication-groups`, `elasticache describe-cache-clusters`, `ec2 describe-instances` | `rds:Describe*`, `elasticache:Describe*`, `ec2:DescribeInstances` | Estimated from the price list |
| COST-AWS-051 | Support-end calendar and extended-support surcharges (RDS, Aurora, ElastiCache, EKS, OpenSearch) | `rds describe-db-instances`, `elasticache describe-cache-clusters`, `eks describe-cluster`, `opensearch list-domain-names`, `opensearch describe-domain` | `rds:DescribeDBInstances`, `elasticache:DescribeCacheClusters`, `eks:DescribeCluster`, `es:ListDomainNames`, `es:DescribeDomain` | Cost increase (a negative row) with its date |
| COST-AWS-052 | Log groups: never expire, top ingestion, class | `logs describe-log-groups`, `cloudwatch get-metric-data` (`AWS/Logs` `IncomingBytes`) | `logs:DescribeLogGroups`, `cloudwatch:GetMetricData` | Measured bytes; the saving is estimated |
| COST-AWS-053 | Custom metrics, alarms and CloudWatch charges by usage type | `cloudwatch list-metrics`, `cloudwatch describe-alarms`, `ce get-cost-and-usage` | `cloudwatch:ListMetrics`, `cloudwatch:DescribeAlarms`, `ce:GetCostAndUsage` | Measured |

## 3. Storage I/O share (COST-AWS-049)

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
FILTER='{"Dimensions":{"Key":"SERVICE","Values":["Amazon DocumentDB (with MongoDB compatibility)","Amazon Relational Database Service"]}}'
if C=$(rd COST-AWS-049 aws_global ce get-cost-and-usage --time-period "Start=$PREV,End=$FIRST" --granularity MONTHLY \
     --metrics UnblendedCost --filter "$FILTER" --group-by Type=DIMENSION,Key=SERVICE Type=DIMENSION,Key=USAGE_TYPE); then
  printf '%s' "$C" | jq -c '[.ResultsByTime[]?.Groups[]? | {service: .Keys[0], usage: .Keys[1], usd: (.Metrics.UnblendedCost.Amount | tonumber)}]
    | group_by(.service) | map({service: .[0].service, total_usd: (map(.usd) | add),
        io_usd: (map(select(.usage | test("IOUsage|StorageIOUsage|Aurora:StorageIOUsage"; "i")) | .usd) | add // 0)})
    | map(. + {io_share_pct: (if .total_usd > 0 then (.io_usd / .total_usd * 100 | round) else null end)})'
fi
if D=$(rd COST-AWS-049 aws_cli docdb describe-db-clusters); then
  printf '%s' "$D" | jq -c '[.DBClusters[]? | {id: .DBClusterIdentifier, engine: .Engine, storage: (.StorageType // "standard")}]'
fi
if R=$(rd COST-AWS-049 aws_cli rds describe-db-clusters); then
  printf '%s' "$R" | jq -c '[.DBClusters[]? | select(.Engine | test("aurora")) | {id: .DBClusterIdentifier, engine: .Engine, storage: (.StorageType // "aurora")}]'
fi
```

**Expected and what it means.** On standard storage, I/O billed above about 25%
of the cluster's cost makes the I/O-Optimized mode worth pricing (it raises the
instance and storage rate and removes I/O charges; read the current rates). In
the field DocumentDB I/O was 34% of its cost. The saving is `estimated` from
the price list; switching mode is the customer's change.

## 4. Database and cache shape (COST-AWS-050)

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
NONPROD='(dev|test|qa|uat|stag|sandbox|nonprod)'   # example name or tag pattern
SELF_RUN='(mongo|postgres|mysql|maria|redis|valkey|kafka|elastic|opensearch|clickhouse|cassandra)'   # example
if R=$(rd COST-AWS-050 aws_cli rds describe-db-instances); then
  printf '%s' "$R" | jq -c --arg np "$NONPROD" '{multi_az_outside_prod: [.DBInstances[]? | select(.MultiAZ == true and (.DBInstanceIdentifier | test($np; "i"))) | {id: .DBInstanceIdentifier, class: .DBInstanceClass}]}'
fi
if C=$(rd COST-AWS-050 aws_cli rds describe-db-clusters); then
  printf '%s' "$C" | jq -c '{serverless_minimums: [.DBClusters[]? | select(.ServerlessV2ScalingConfiguration) | {id: .DBClusterIdentifier, min_acu: .ServerlessV2ScalingConfiguration.MinCapacity, max_acu: .ServerlessV2ScalingConfiguration.MaxCapacity}]}'
fi
if E=$(rd COST-AWS-050 aws_cli elasticache describe-cache-clusters); then
  printf '%s' "$E" | jq -c '{caches: [.CacheClusters[]? | {id: .CacheClusterId, engine: .Engine, version: .EngineVersion, node: .CacheNodeType}]}'
fi
if I=$(rd COST-AWS-050 aws_cli ec2 describe-instances --filters Name=instance-state-name,Values=running); then
  printf '%s' "$I" | jq -c --arg s "$SELF_RUN" '{self_managed_candidates: [.Reservations[]?.Instances[]? | ([.Tags[]? | select(.Key == "Name") | .Value][0] // "") as $n
    | select($n | test($s; "i")) | {id: .InstanceId, name: $n, type: .InstanceType}]}'
fi
```

**Expected and what it means.** Multi-AZ outside production doubles the
instance for no recorded need; confirm the environment with its owner first.
A serverless minimum above what the quiet hours use is paid every hour. Redis
OSS caches can move to Valkey at a lower node price (read the current rates);
it is an engine change with a test window. A self-managed database found by
name is a candidate for comparison, not for a move: price the managed
equivalent and the current servers, and recommend the cheaper safe option.

## 5. Support-end calendar (COST-AWS-051)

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
if R=$(rd COST-AWS-051 aws_cli rds describe-db-instances); then
  printf '%s' "$R" | jq -c '[.DBInstances[]? | {kind: "rds", id: .DBInstanceIdentifier, engine: .Engine, version: .EngineVersion, lifecycle: (.EngineLifecycleSupport // "not reported")}]'
fi
if E=$(rd COST-AWS-051 aws_cli elasticache describe-cache-clusters); then
  printf '%s' "$E" | jq -c '[.CacheClusters[]? | {kind: "cache", id: .CacheClusterId, engine: .Engine, version: .EngineVersion}]'
fi
if L=$(rd COST-AWS-051 aws_cli eks list-clusters); then
  printf '%s' "$L" | jq -r '.clusters[]?' | while IFS= read -r c; do
    if D=$(rd COST-AWS-051 aws_cli eks describe-cluster --name "$c"); then
      printf '%s' "$D" | jq -c '{kind: "eks", id: .cluster.name, version: .cluster.version, support: (.cluster.upgradePolicy.supportType // "not reported")}'
    fi
  done
fi
if O=$(rd COST-AWS-051 aws_cli opensearch list-domain-names); then
  printf '%s' "$O" | jq -r '.DomainNames[]?.DomainName' | while IFS= read -r d; do
    if S=$(rd COST-AWS-051 aws_cli opensearch describe-domain --domain-name "$d"); then
      printf '%s' "$S" | jq -c '{kind: "opensearch", id: .DomainStatus.DomainName, version: .DomainStatus.EngineVersion}'
    fi
  done
fi
```

**Expected and what it means.** For every engine version, read the current
end of standard support and the extended-support charge from AWS's pages,
record the URL and read date, and list each one with its date. A version that
enters extended support within the next two quarters is a coming cost increase:
a negative row with its date, and an upgrade decision in Decisions Pending (for
example, ElastiCache for Redis OSS 6 was due to leave standard support on
31 January 2027; verify the date at run time). No engine near its date is a
clean result, written down. The calendars and surcharges as read on the last
research date, each with its URL, are in section 8 of
[aws-cost-sources.md](aws-cost-sources.md); re-read each page at run time.

## 6. Log groups (COST-AWS-052)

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
NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
START="$(date -u -v-30d +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d '30 days ago' +%Y-%m-%dT%H:%M:%SZ)"
if G=$(rd COST-AWS-052 aws_cli logs describe-log-groups); then
  printf '%s' "$G" | jq -c '[.logGroups[]?] | {groups: length,
    never_expire: [.[] | select(.retentionInDays == null) | .logGroupName] | length,
    by_class: (group_by(.logGroupClass // "STANDARD") | map({(.[0].logGroupClass // "STANDARD"): length}) | add // {}),
    largest_stored: (sort_by(-(.storedBytes // 0)) | .[:10] | map({name: .logGroupName, stored_gib: ((.storedBytes // 0) / 1073741824 | floor), retention_days: .retentionInDays}))}'
  # Ingestion for up to 500 groups in one call.
  Q=$(printf '%s' "$G" | jq -c '[.logGroups[:500][]? | .logGroupName] | to_entries | map({Id: "q\(.key)", Label: .value,
      MetricStat: {Metric: {Namespace: "AWS/Logs", MetricName: "IncomingBytes", Dimensions: [{Name: "LogGroupName", Value: .value}]}, Period: 2592000, Stat: "Sum"}})')
  if [ "$Q" != "[]" ] && M=$(rd COST-AWS-052 aws_cli cloudwatch get-metric-data --metric-data-queries "$Q" --start-time "$START" --end-time "$NOW"); then
    printf '%s' "$M" | jq -c '[.MetricDataResults[]? | {name: .Label, ingested_gib_30d: (((.Values // []) | add // 0) / 1073741824 | . * 100 | round / 100)}] | sort_by(-.ingested_gib_30d) | .[:15]'
  fi
fi
```

**Expected and what it means.** Groups that never expire keep growing storage;
propose a retention that honours the recorded rule (the `gate`). The top
ingesters are where filtering at source or sending bulk logs to S3 saves most.
The Infrequent Access class (renamed Essentials; from December 2026 the read
APIs return `ESSENTIALS` instead of `INFREQUENT_ACCESS` in `logGroupClass`, so
match both) costs less to ingest but supports fewer features, and a group's class
cannot change after creation: the move is a new group. Check AWS's current list of
what it lacks (row S1.22 of [aws-cost-sources.md](aws-cost-sources.md)) before
proposing it. Account-level intelligent tiering of stored logs (S1.21) is the
other lever. In the
field 235 groups never expired.

## 7. Metrics and alarms (COST-AWS-053)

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
if L=$(rd COST-AWS-053 aws_cli cloudwatch list-metrics); then
  printf '%s' "$L" | jq -c '[.Metrics[]? | select(.Namespace | startswith("AWS/") | not) | .Namespace] | group_by(.) | map({(.[0]): length}) | add // {} | {custom_metrics_by_namespace: .}'
fi
if A=$(rd COST-AWS-053 aws_cli cloudwatch describe-alarms); then
  printf '%s' "$A" | jq -c '{metric_alarms: ([.MetricAlarms[]?] | length), insufficient_data: ([.MetricAlarms[]? | select(.StateValue == "INSUFFICIENT_DATA")] | length)}'
fi
FILTER='{"Dimensions":{"Key":"SERVICE","Values":["AmazonCloudWatch"]}}'
if C=$(rd COST-AWS-053 aws_global ce get-cost-and-usage --time-period "Start=$PREV,End=$FIRST" --granularity MONTHLY \
     --metrics UnblendedCost --filter "$FILTER" --group-by Type=DIMENSION,Key=USAGE_TYPE); then
  printf '%s' "$C" | jq -c '[.ResultsByTime[]?.Groups[]? | {usage: .Keys[0], usd: (.Metrics.UnblendedCost.Amount | tonumber)} | select(.usd >= 1)] | sort_by(-.usd)'
fi
```

**Expected and what it means.** CloudWatch charges split by usage type show
whether ingestion, storage, custom metrics, alarms or API calls drive the cost.
`list-metrics` lists metrics seen in the last two weeks, so a count is a
snapshot. Alarms stuck in insufficient data cost money and page nobody.

## 8. Forbidden commands

Never run: `rds modify-db-instance`, `rds modify-db-cluster`,
`docdb modify-db-cluster`, `elasticache modify-cache-cluster`,
`elasticache modify-replication-group`, `eks update-cluster-version`,
`opensearch update-domain-config`, `logs put-retention-policy`,
`logs delete-log-group`, `logs put-log-group-class`,
`cloudwatch delete-alarms`, `cloudwatch put-metric-alarm`.
Never read log events (`logs get-log-events`, `logs filter-log-events`,
`logs start-query`): sizes and counts only.
