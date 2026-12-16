# audit-cost (AWS): billing, commitments, governance and the business view

Area 1 (billing and commitments), area 11 (governance), area 12 (the tooling
footprint) and area 13 (the business view) of
[audit-cost](../SKILL.md). The hard rules, the target and region rule and the
existing checks COST-AWS-001…027 are in [aws-cost.md](aws-cost.md); this file
adds COST-AWS-028…035, 059 and 060. Every block here is read-only, checks the target and the
identity before its first read, and says `unknown` when a read fails.

## 1. Rules for this area

- **Find out who owns the bill before pricing any server saving.** When a
  reseller or another account holds the commitment, a server saving below the
  plan does not lower your bill until the plan is rebalanced or ends.
  Such rows use timing `behind-commitment` until the terms are known.
- **Label every figure.** Cost Explorer amounts are `measured` (they are what
  was billed). A saving built from them, or from the price list, is `estimated`.
  Only an AWS recommendation figure is `provider-quoted`.
- **A denied read is `unknown`, never a clean result.** In particular, never
  write "single account" because only one account was visible.

## 2. Catalog

| ID | Signal | Read (all read-only) | IAM actions | Figure |
| --- | --- | --- | --- | --- |
| COST-AWS-028 | Billed through a reseller, or the commitment is owned elsewhere | `ce get-cost-and-usage` by SERVICE and RECORD_TYPE, `savingsplans describe-savings-plans`, `ec2 describe-instances`, `ce get-tags` (`map-migrated`) | `ce:GetCostAndUsage`, `ce:GetTags`, `savingsplans:DescribeSavingsPlans`, `ec2:DescribeInstances` | Presence fact plus an ask list; no saving |
| COST-AWS-029 | Commitment cash split: usage above versus inside the plan | `ce get-cost-and-usage` for plan-eligible compute by RECORD_TYPE | `ce:GetCostAndUsage` | Measured amounts; they set the `this-quarter` versus `behind-commitment` split |
| COST-AWS-030 | Database Savings Plans eligibility | `ce get-cost-and-usage` for database services by RECORD_TYPE, `rds describe-db-instances`, `rds describe-db-clusters`, `elasticache describe-cache-clusters` | `ce:GetCostAndUsage`, `rds:Describe*`, `elasticache:Describe*` | Estimated, behind a decision (purchases may have to go through the reseller) |
| COST-AWS-031 | Payer view not available: other accounts unknown | `organizations describe-organization` beside COST-AWS-026 | `organizations:DescribeOrganization` | Presence fact |
| COST-AWS-032 | Guardrails off: no budgets, no anomaly monitors, advisors not enrolled | `budgets describe-budgets`, `ce get-anomaly-monitors`, `compute-optimizer get-enrollment-status`, `cost-optimization-hub list-enrollment-statuses` | `budgets:ViewBudget`, `ce:GetAnomalyMonitors`, `compute-optimizer:GetEnrollmentStatus`, `cost-optimization-hub:ListEnrollmentStatuses` | Presence fact |
| COST-AWS-033 | Tag coverage by spend, and stale tags | `ce list-cost-allocation-tags`, `ce get-cost-and-usage` grouped by tag | `ce:ListCostAllocationTags`, `ce:GetCostAndUsage` | Measured share of spend |
| COST-AWS-034 | Cost per product, client or unit, with a shared-cost rule | COST-AWS-033 output plus traffic or usage per client | as COST-AWS-033 | Measured or estimated allocation; never a saving |
| COST-AWS-035 | The tooling footprint (vendor and platform agents) and its return | `resourcegroupstaggingapi get-resources` and `ce get-cost-and-usage` for the platform tag | `tag:GetResources`, `ce:GetCostAndUsage` | Measured cost; the return figure is estimated |
| COST-AWS-059 | Detailed export present (CUR 2.0, FOCUS 1.x, legacy CUR), its settings and whether its data is current; preferred over Cost Explorer for per-resource and amortised cost | `bcm-data-exports list-exports`, `get-export`, `cur describe-report-definitions` (us-east-1), `s3api list-objects-v2` on the export prefix (partition names only) | `bcm-data-exports:ListExports`, `bcm-data-exports:GetExport`, `cur:DescribeReportDefinitions`, `s3:ListBucket` on the export bucket | Presence fact; amounts imported from the query you run outside the audit are `measured` (provider-billed) |
| COST-AWS-060 | EKS split cost allocation data in an export; preferred for cost per cluster and namespace | `get-export` table configuration `INCLUDE_SPLIT_COST_ALLOCATION_DATA`, legacy `AdditionalSchemaElements`, `eks list-clusters` | as COST-AWS-059, plus `eks:ListClusters` | Presence fact; imported split cost is `measured` |

Cost Explorer charges for each API request (USD 0.01 at the time of writing;
check AWS pricing). The blocks below make about ten.

## 3. Reseller and commitment detection (COST-AWS-028) and the cash split (COST-AWS-029)

Three signs that the bill is not what the account shows: EC2 compute costs
almost nothing while many servers run; usage is covered by a Savings Plan that
this account does not own; and a payer or Marketplace line appears that the
team does not recognise. In the field all three were true, and the first
headline mixed list prices with a commitment nobody had read.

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
# Plan-eligible compute and every record type, last full month.
if SVC=$(rd COST-AWS-028 aws_global ce get-cost-and-usage --time-period "Start=$PREV,End=$FIRST" \
     --granularity MONTHLY --metrics UnblendedCost --group-by Type=DIMENSION,Key=SERVICE) &&
   RT=$(rd COST-AWS-028 aws_global ce get-cost-and-usage --time-period "Start=$PREV,End=$FIRST" \
     --granularity MONTHLY --metrics UnblendedCost --group-by Type=DIMENSION,Key=RECORD_TYPE) &&
   SP=$(rd COST-AWS-028 aws_global savingsplans describe-savings-plans --states active) &&
   EC2=$(rd COST-AWS-028 aws_cli ec2 describe-instances --filters Name=instance-state-name,Values=running); then
  jq -n --argjson svc "$SVC" --argjson rt "$RT" --argjson sp "$SP" --argjson ec2 "$EC2" '
    def amt($x): [$x.ResultsByTime[]?.Groups[]? | {k: .Keys[0], v: (.Metrics.UnblendedCost.Amount | tonumber)}];
    (amt($svc)) as $s | (amt($rt)) as $r
    | ([$s[] | select(.k == "Amazon Elastic Compute Cloud - Compute") | .v] | add // 0) as $compute
    | ([$ec2.Reservations[]?.Instances[]?] | length) as $running
    | ([$r[] | select(.k == "SavingsPlanCoveredUsage") | .v] | add // 0) as $covered
    | ([$sp.savingsPlans[]?] | length) as $own
    | ([$s[] | select(.k | test("Marketplace"; "i")) | .v] | add // 0) as $market
    | {running_servers: $running, ec2_compute_usd: $compute, covered_usage_usd: $covered,
       plans_owned_here: $own, marketplace_usd: $market,
       signals: ([ (if $running >= 10 and $compute < ($running * 5) then "EC2 compute near zero while \($running) servers run" else empty end),
                   (if $covered > 0 and $own == 0 then "usage covered by a Savings Plan this account does not own" else empty end),
                   (if $market > 0 then "Marketplace charges on the bill" else empty end) ])}
    | ., (if (.signals | length) > 0 then "COST-AWS-028 billed through a reseller or another account: commitment not owned here" else "COST-AWS-028 no reseller signal" end)'
fi
# Migration credits are claimed with this tag; no value means none are being claimed here.
if MAP=$(rd COST-AWS-028 aws_global ce get-tags --time-period "Start=$PREV,End=$FIRST" --tag-key map-migrated); then
  printf '%s' "$MAP" | jq -c '{map_migrated_values: [.Tags[]? | select(. != "")]}'
fi
# COST-AWS-029 cash split for plan-eligible compute: covered usage is the on-demand value
# the plan absorbed; Usage is on-demand spend above the plan.
FILTER='{"Dimensions":{"Key":"SERVICE","Values":["Amazon Elastic Compute Cloud - Compute","AWS Lambda","Amazon Elastic Container Service"]}}'
if CS=$(rd COST-AWS-029 aws_global ce get-cost-and-usage --time-period "Start=$PREV,End=$FIRST" \
     --granularity MONTHLY --metrics UnblendedCost --filter "$FILTER" --group-by Type=DIMENSION,Key=RECORD_TYPE); then
  printf '%s' "$CS" | jq -c '[.ResultsByTime[]?.Groups[]? | {(.Keys[0]): (.Metrics.UnblendedCost.Amount | tonumber)}] | add // {}
    | {inside_plan_on_demand_value_usd: (.SavingsPlanCoveredUsage // 0), above_plan_usd: (.Usage // 0),
       recurring_fee_usd: (.SavingsPlanRecurringFee // 0)}'
fi
```

**Expected and what it means.**

- `COST-AWS-028`: any signal means the commitment is held elsewhere. Write
  "billed through a reseller; commitment not owned here", refuse to call server
  savings cash, and put this ask list in the report and the Decisions Pending
  list:
  1. Commitment ID, the account that owns it, term and end date.
  2. Shared pool or dedicated to your accounts; whether the charge falls when
     usage falls.
  3. The reseller's rate against AWS's rate.
  4. Whether you may buy your own plans (it can breach the contract).
  5. Migration credits (`map-migrated` tags), support plan, Marketplace charges.
- `COST-AWS-029`: savings on plan-eligible compute up to `above_plan_usd` are
  cash this quarter. Anything beyond it waits until the plan is rebalanced or
  ends: timing `behind-commitment`, with the end date from your team or the reseller. In the
  field, October showed about $13,100 inside a $13-an-hour plan and about $1,550
  above it; only the $1,550 could fall at once.
- A failed read prints `unknown` and the row stays out of the totals.

## 4. Database Savings Plans eligibility (COST-AWS-030)

Database Savings Plans cover managed database and cache usage, but only on newer
instance generations and serverless. Read AWS's eligibility list when you open
this area and record its URL and read date; do not rely on a list remembered
from an earlier run.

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
FILTER='{"Dimensions":{"Key":"SERVICE","Values":["Amazon Relational Database Service","Amazon DocumentDB (with MongoDB compatibility)","Amazon ElastiCache","Amazon Neptune"]}}'
if DB=$(rd COST-AWS-030 aws_global ce get-cost-and-usage --time-period "Start=$PREV,End=$FIRST" \
     --granularity MONTHLY --metrics UnblendedCost --filter "$FILTER" \
     --group-by Type=DIMENSION,Key=SERVICE Type=DIMENSION,Key=RECORD_TYPE); then
  printf '%s' "$DB" | jq -c '[.ResultsByTime[]?.Groups[]? | {service: .Keys[0], record: .Keys[1], usd: (.Metrics.UnblendedCost.Amount | tonumber)}]'
fi
if R=$(rd COST-AWS-030 aws_cli rds describe-db-instances); then
  printf '%s' "$R" | jq -c '[.DBInstances[]? | {id: .DBInstanceIdentifier, engine: .Engine, class: .DBInstanceClass}]'
fi
if C=$(rd COST-AWS-030 aws_cli elasticache describe-cache-clusters); then
  printf '%s' "$C" | jq -c '[.CacheClusters[]? | {id: .CacheClusterId, engine: .Engine, node: .CacheNodeType}]'
fi
```

**Expected and what it means.** Database usage already shown as covered needs
no new plan. Usage billed as `Usage` on an eligible class is a candidate: an
`estimated` row with rule `open-decision` (who may buy, and through whom), so
its realistic value is 0 until you decide. An ineligible class is a
presence fact: a newer class would make it eligible.

## 5. Payer view and other accounts (COST-AWS-031)

COST-AWS-026 lists every account that billed, but only from the payer. From a
member account it returns one row. In the field it returned one row while a
second account billed several thousand dollars a month.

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
if O=$(rd COST-AWS-031 aws_global organizations describe-organization); then
  printf '%s' "$O" | jq -r --arg me "$ACCOUNT" '.Organization as $o
    | if $o.MasterAccountId == $me then "COST-AWS-031 this is the payer account: COST-AWS-026 lists every billed account"
      else "COST-AWS-031 member account of an organization: other accounts exist; COST-AWS-026 cannot list them from here" end'
else
  echo "COST-AWS-031 payer view not available: other accounts unknown; list every billed account in the scope"
fi
```

**Expected and what it means.** Only a successful read from the payer makes
COST-AWS-026 complete. Any other result means "other accounts unknown, asked
the bill owner"; never "single account". Put the question in the ask list on day one.

## 6. Guardrails (COST-AWS-032)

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
if B=$(rd COST-AWS-032 aws_global budgets describe-budgets --account-id "$ACCOUNT"); then
  printf '%s' "$B" | jq -c '{budgets: ([.Budgets[]?] | length)}'
fi
if M=$(rd COST-AWS-032 aws_global ce get-anomaly-monitors); then
  printf '%s' "$M" | jq -c '{anomaly_monitors: ([.AnomalyMonitors[]?] | length)}'
fi
if E=$(rd COST-AWS-032 aws_cli compute-optimizer get-enrollment-status); then
  printf '%s' "$E" | jq -c '{compute_optimizer: .status}'
fi
if H=$(rd COST-AWS-032 aws_global cost-optimization-hub list-enrollment-statuses); then
  printf '%s' "$H" | jq -c '{cost_optimization_hub: ([.items[]?.status] | unique)}'
fi
```

**Expected and what it means.** Zero budgets or zero anomaly monitors is a
finding: nobody is told when the bill jumps. Advisors not enrolled need a
write by your team and about a day before results; ask on day one (COST-AWS-025).
These are free to fix and are also scored by audit-aws (AWS-071).

## 7. Tag coverage and the business view (COST-AWS-033, COST-AWS-034)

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
if T=$(rd COST-AWS-033 aws_global ce list-cost-allocation-tags --status Active); then
  printf '%s' "$T" | jq -r '[.CostAllocationTags[]?.TagKey] | "active cost-allocation tags: \(join(", "))"'
fi
TAG_KEY="Environment"   # example; use each active key you name (owner, product, client, environment)
if S=$(rd COST-AWS-033 aws_global ce get-cost-and-usage --time-period "Start=$PREV,End=$FIRST" \
     --granularity MONTHLY --metrics UnblendedCost --group-by "Type=TAG,Key=$TAG_KEY"); then
  printf '%s' "$S" | jq -c --arg k "$TAG_KEY" '[.ResultsByTime[]?.Groups[]? | {value: (.Keys[0] | sub("^[^$]*\\$"; "")), usd: (.Metrics.UnblendedCost.Amount | tonumber)}]
    | (map(.usd) | add // 0) as $all
    | {tag: $k, total_usd: $all, untagged_usd: ([.[] | select(.value == "") | .usd] | add // 0),
       untagged_pct: (if $all > 0 then (([.[] | select(.value == "") | .usd] | add // 0) / $all * 100 | round) else null end),
       by_value: (sort_by(-.usd) | .[:15])}'
fi
```

**Expected and what it means.**

- `COST-AWS-033`: the untagged share of spend, per key. Compare tags with live
  evidence before trusting them: a "POC" purpose tag on a live production
  database, or `backup_configured=no` beside fresh image copies, is a stale tag.
  Report it as untrustworthy and never act on it.
- `COST-AWS-034`: cost per product, client or unit. State the shared-cost rule
  in words (for example: shared cluster cost split by CPU requested per client
  namespace, shared network by traffic). In the field 86% of spend carried no
  client name, so the rule decided most of the answer. Show month-on-month drift
  of spend outside the commitment beside it. This is a business view; it is
  never a saving and never enters the build-up.

## 8. The tooling footprint (COST-AWS-035)

When a vendor or your platform team installed agents, clusters, Argo CD,
Prometheus or Kafka, the report says what that footprint costs and what it
returns. Name the tag that marks it, then read:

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
PLATFORM_TAG_KEY="managed-by"     # example; the key that marks the footprint
PLATFORM_TAG_VALUE="scoutflo"     # example; the value that marks the footprint
if G=$(rd COST-AWS-035 aws_cli resourcegroupstaggingapi get-resources --tag-filters "Key=$PLATFORM_TAG_KEY,Values=$PLATFORM_TAG_VALUE"); then
  printf '%s' "$G" | jq -c '{platform_resources: ([.ResourceTagMappingList[]?] | length),
    by_service: ([.ResourceTagMappingList[]?.ResourceARN | split(":")[2]] | group_by(.) | map({(.[0]): length}) | add // {})}'
fi
FILTER=$(jq -cn --arg k "$PLATFORM_TAG_KEY" --arg v "$PLATFORM_TAG_VALUE" '{Tags: {Key: $k, Values: [$v]}}')
if C=$(rd COST-AWS-035 aws_global ce get-cost-and-usage --time-period "Start=$PREV,End=$FIRST" \
     --granularity MONTHLY --metrics UnblendedCost --filter "$FILTER" --group-by Type=DIMENSION,Key=SERVICE); then
  printf '%s' "$C" | jq -c '[.ResultsByTime[]?.Groups[]? | {service: .Keys[0], usd: (.Metrics.UnblendedCost.Amount | tonumber)}] | {platform_usd: (map(.usd) | add // 0), by_service: .}'
fi
```

**Expected and what it means.** The measured platform cost goes in its own
report section beside an honest return figure: what the platform's own rows in
the plan save, and what retiring the legacy systems it replaces saves. Untagged
platform cost (cross-zone traffic it causes, a standby NAT) is named and
estimated. In the field, cross-zone traffic doubled the month the platform went
live; the report said so, with the fix.

## 9. Cost and usage exports: CUR 2.0, FOCUS and EKS split cost (COST-AWS-059, COST-AWS-060)

Cost Explorer is a summary. Per-resource cost past 14 days, commitment cost
amortised onto the resources that used it, and pod or namespace cost all live
in the detailed exports. In the field the export answered questions that
Cost Explorer could not, so the run looks for one first and prefers it.

**What the run may and may not do.** Listing exports and listing the partition
folders in the export bucket are reads. Querying the data is not: Athena writes
every result to S3, and downloading the Parquet files copies the whole bill.
So the run never runs Athena and never calls `s3api get-object`. It records the
export, checks the data is current, and prints a query for you to run outside the
audit. You import the result.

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
THIS_PERIOD="$(date -u +%Y-%m)"
PREV_PERIOD="$(printf '%s' "$PREV" | cut -c1-7)"
DAY="$(date -u +%d)"
# S3 reads go to the export bucket's own region, still with the configured profile.
S3R="$AWS_REGION_CFG"
aws_s3() {
  if [ -n "$AWS_PROFILE_CFG" ]; then aws --profile "$AWS_PROFILE_CFG" --region "$S3R" "$@"
  else aws --region "$S3R" "$@"; fi
}
ROWS=""; DE_OK=0; CUR_OK=0; GE_FAIL=0; GE_NAMES=""; GE_BAD=0; GB_NAMES=""
# COST-AWS-059: Data Exports (CUR 2.0, FOCUS). The API answers only in us-east-1.
if L=$(rd COST-AWS-059 aws_global bcm-data-exports list-exports); then
  DE_OK=1
  for ARN in $(printf '%s' "$L" | jq -r '.Exports[]?.ExportArn // empty'); do
    EN=$(printf '%s' "$L" | jq -r --arg a "$ARN" '[.Exports[]? | select(.ExportArn == $a) | (.ExportName // $a)][0] // $a')
    # A listed export that get-export cannot read is counted: the verdicts then say unknown, never "no export".
    G=$(rd COST-AWS-059 aws_global bcm-data-exports get-export --export-arn "$ARN") || { GE_FAIL=$((GE_FAIL+1)); GE_NAMES="${GE_NAMES:+$GE_NAMES, }$EN"; echo "COST-AWS-059 unknown: export $EN could not be read; the verdict below counts it as unreadable"; continue; }
    ROW=$(printf '%s' "$G" | jq -c '.Export as $e | ($e.DataQuery.TableConfigurations // {}) as $tc
      | ($e.DataQuery.QueryStatement // "") as $q
      | (($tc | keys | .[0]) // ($q | (capture("(?i)from\\s+(?<t>[A-Za-z0-9_]+)")? | .t)) // "unknown") as $table
      | ($tc[$table] // {}) as $cfg
      | ($e.DestinationConfigurations.S3Destination // {}) as $d
      | {name: $e.Name, table: $table,
         kind: (if $table == "COST_AND_USAGE_REPORT" then "cur2" elif ($table | test("^FOCUS_")) then "focus" else "other" end),
         status: (.ExportStatus.StatusCode // "unknown"), status_reason: (.ExportStatus.StatusReason // null),
         last_refreshed: (.ExportStatus.LastRefreshedAt // null),
         bucket: $d.S3Bucket, bucket_owner: ($d.S3BucketOwner // null), prefix: ($d.S3Prefix // ""),
         s3_region: $d.S3Region, format: ($d.S3OutputConfigurations.Format // null),
         overwrite: ($d.S3OutputConfigurations.Overwrite // null),
         granularity: ($cfg.TIME_GRANULARITY // "unset"),
         include_resources: ($cfg.INCLUDE_RESOURCES // "unset"),
         include_split: ($cfg.INCLUDE_SPLIT_COST_ALLOCATION_DATA // "unset"),
         selects_resource_id: ($q | test("line_item_resource_id|ResourceId")),
         selects_split: ($q | test("split_line_item_split_cost")),
         table_configurations: $tc}') || { GE_BAD=$((GE_BAD+1)); GB_NAMES="${GB_NAMES:+$GB_NAMES, }$EN"; echo "COST-AWS-059 unknown: export $EN returned a definition this block cannot read; the verdict below counts it"; continue; }
    KIND=$(printf '%s' "$ROW" | jq -r .kind)
    if [ "$KIND" = cur2 ] || [ "$KIND" = focus ]; then
      S3R=$(printf '%s' "$ROW" | jq -r '.s3_region // empty'); [ -n "$S3R" ] || S3R="$AWS_REGION_CFG"
      B=$(printf '%s' "$ROW" | jq -r '.bucket // empty')
      BASE=$(printf '%s' "$ROW" | jq -r '(.prefix | sub("/+$"; "")) as $p | if $p == "" then .name else "\($p)/\(.name)" end')
      LATEST=unknown
      # Partition names only (BILLING_PERIOD=YYYY-MM/). Never get-object: the data stays in the bucket.
      if [ -n "$B" ] && P=$(rd COST-AWS-059 aws_s3 s3api list-objects-v2 --bucket "$B" --prefix "$BASE/data/" --delimiter /); then
        LATEST=$(printf '%s' "$P" | jq -r '[.CommonPrefixes[]?.Prefix | (capture("=(?<p>[0-9]{4}-[0-9]{2})/?$")? | .p)] | max // "none"')
      fi
      # No dated partition ("none") is not "behind": the FOCUS layout is not verified, so it stays unknown.
      ROW=$(printf '%s' "$ROW" | jq -c --arg l "$LATEST" --arg now "$THIS_PERIOD" --arg prev "$PREV_PERIOD" --arg day "$DAY" --arg dp "$BASE/data/" \
        '. + {latest_partition: $l, data_prefix: $dp, current: (if $l == "unknown" or $l == "none" then "unknown"
              elif $l == $now or ($l == $prev and ($day | tonumber) <= 2) then "yes" else "no" end)}')
    fi
    ROWS="$ROWS$ROW
"
  done
fi
# COST-AWS-059: legacy CUR. Its delivery status stands in for the partition listing.
if C=$(rd COST-AWS-059 aws_global cur describe-report-definitions); then
  CUR_OK=1
  LEG=$(printf '%s' "$C" | jq -c '.ReportDefinitions[]? | (.AdditionalSchemaElements // []) as $x
    | {name: .ReportName, table: "legacy CUR", kind: "legacy-cur",
       status: (.ReportStatus.lastStatus // "unknown"), last_refreshed: (.ReportStatus.lastDelivery // null),
       bucket: .S3Bucket, prefix: (.S3Prefix // ""), s3_region: .S3Region, format: .Format, granularity: .TimeUnit,
       include_resources: (if any($x[]; . == "RESOURCES") then "TRUE" else "FALSE" end),
       include_split: (if any($x[]; . == "SPLIT_COST_ALLOCATION_DATA") then "TRUE" else "FALSE" end),
       selects_split: any($x[]; . == "SPLIT_COST_ALLOCATION_DATA"),
       billing_view: (.BillingViewArn // null), latest_partition: "not read",
       current: (if .ReportStatus.lastStatus == "SUCCESS" then "unknown" elif .ReportStatus.lastStatus == null then "unknown" else "no" end)}')
  [ -z "$LEG" ] || ROWS="$ROWS$LEG
"
fi
[ "$DE_OK" = 1 ] || echo "COST-AWS-059 unknown: Data Exports could not be read; CUR 2.0 and FOCUS exports are unknown"
[ "$CUR_OK" = 1 ] || echo "COST-AWS-059 unknown: the CUR API could not be read; legacy reports are unknown"
printf '%s' "$ROWS" | jq -sc '{exports: .}'
if [ "$DE_OK" = 1 ] || [ "$CUR_OK" = 1 ]; then
  printf '%s' "$ROWS" | jq -rs --arg now "$THIS_PERIOD" --arg me "$ACCOUNT" --arg de "$DE_OK" --arg cur "$CUR_OK" \
    --arg gefail "$GE_FAIL" --arg genames "$GE_NAMES" --arg gebad "$GE_BAD" --arg gbnames "$GB_NAMES" '
    # Current first, then the latest dated partition; an undated partition sorts last.
    def pref: sort_by([(if .current == "yes" then 0 elif .current == "unknown" then 1 else 2 end),
      ((.latest_partition // "") | if test("^[0-9]{4}-[0-9]{2}$") then -(sub("-"; "") | tonumber) else 0 end)]);
    (map(select(.kind == "cur2" and .include_resources == "TRUE" and .status != "UNHEALTHY")) | pref) as $c
    | (map(select(.kind == "focus" and .status != "UNHEALTHY")) | pref) as $f
    | (map(select(.kind == "legacy-cur" and .include_resources == "TRUE" and .status != "ERROR_PERMISSIONS" and .status != "ERROR_NO_BUCKET")) | pref) as $l
    | (map(select(.kind == "cur2" or .kind == "focus" or .kind == "legacy-cur"))) as $any
    | (if ($c | length) > 0 then "COST-AWS-059 preferred source: CUR 2.0 export \($c[0].name) with resource IDs, \($c[0].granularity) rows, latest partition \($c[0].latest_partition), current: \($c[0].current); run the CUR 2.0 query outside the audit and import its CSV"
       elif ($f | length) > 0 then "COST-AWS-059 preferred source: FOCUS export \($f[0].name) (\($f[0].table)), latest partition \($f[0].latest_partition), current: \($f[0].current); run the FOCUS query outside the audit and import its CSV"
       elif ($l | length) > 0 then "COST-AWS-059 preferred source: legacy CUR \($l[0].name) with resource IDs, last delivery \($l[0].last_refreshed // "unknown"); run the query adapted to its Athena table outside the audit; recommend moving to CUR 2.0"
       elif ($gefail | tonumber) > 0 or ($gebad | tonumber) > 0 then
         ([(if ($gefail | tonumber) > 0 then "COST-AWS-059 unknown: \($gefail) export(s) listed (\($genames)) but not readable (grant bcm-data-exports:GetExport); do not recommend a new export until they are read" else empty end),
           (if ($gebad | tonumber) > 0 then "COST-AWS-059 unknown: \($gebad) export(s) returned an unreadable definition (\($gbnames)); do not recommend a new export until they are read" else empty end)] | join("\n"))
       elif ($any | length) > 0 then "COST-AWS-059 an export exists (\([$any[].name] | join(", "))) but none gives per-resource cost: recommend a CUR 2.0 export with resource IDs"
       elif $de == "1" and $cur == "1" then "COST-AWS-059 no CUR 2.0, FOCUS or legacy CUR export visible from this account: Cost Explorer stays the source; recommend a CUR 2.0 export (a write you make, not the audit)"
       else "COST-AWS-059 no export found in the reads that worked; the rest are unknown: Cost Explorer stays the source until you confirm" end),
      (if ($c | length) == 0 and ($f | length) == 0 and ($l | length) == 0
       then "COST-AWS-059 limit: Cost Explorer gives resource-level cost for the last 14 days only and only for opted-in services, no amortised commitment cost per resource beyond that, no container split, and under a reseller may not match the invoice"
       else empty end),
      (.[] | select(.status == "UNHEALTHY") | "COST-AWS-059 export \(.name) is UNHEALTHY (\(.status_reason // "no reason given")): treat its data as stale"),
      (.[] | select(.current == "no") | "COST-AWS-059 export \(.name) is behind: latest partition \(.latest_partition // "none"), this month is \($now)"),
      (.[] | select(.latest_partition == "none") | "COST-AWS-059 export \(.name): no BILLING_PERIOD=YYYY-MM partition found under \(.data_prefix // "its prefix"); the partition layout could not be read, so whether it is current is unknown"),
      (.[] | select(.bucket_owner != null and .bucket_owner != "" and .bucket_owner != $me) | "COST-AWS-059 export \(.name) delivers to a bucket owned by another account: the listing may be denied there")'
fi
# COST-AWS-060: EKS split cost allocation data. No API reads the opt-in itself;
# an export that carries the split columns is the readable sign.
EKS_N=unknown
if E=$(rd COST-AWS-060 aws_cli eks list-clusters); then EKS_N=$(printf '%s' "$E" | jq '[.clusters[]?] | length'); fi
# Split cost allocation is an account-level setting: a region with no cluster does not make it "not applicable".
printf '%s' "$ROWS" | jq -rs --arg eks "$EKS_N" --arg region "$AWS_REGION_CFG" --arg de "$DE_OK" --arg cur "$CUR_OK" --arg gefail "$GE_FAIL" --arg gebad "$GE_BAD" '
  (map(select((.kind == "cur2" or .kind == "legacy-cur") and .include_split == "TRUE"))) as $s
  | if ($s | length) > 0 then "COST-AWS-060 split cost allocation data is configured in export \($s[0].name)\(if ($s[0].selects_split | not) then ", but its query does not select the split_line_item_* columns" else "" end); confirm rows with the cluster query, then prefer it to Kubecost, OpenCost or Prometheus for per-namespace cost"
    elif ($gefail | tonumber) + ($gebad | tonumber) > 0 then "COST-AWS-060 unknown: \(($gefail | tonumber) + ($gebad | tonumber)) listed export(s) could not be read; split cost allocation data may be configured in them"
    elif $de == "0" and $cur == "0" then "COST-AWS-060 unknown: exports could not be read"
    elif $eks == "0" then "COST-AWS-060 no EKS cluster seen in \($region); clusters in other regions are not checked. Split cost allocation data is not in any visible export: if the account runs EKS in another region, recommend the opt-in and a CUR 2.0 export with split data"
    else "COST-AWS-060 split cost allocation data is not in any visible export (EKS clusters in \($region): \($eks)): recommend the opt-in and a CUR 2.0 export with split data; per-namespace cost continues with COST-K8S-008 and COST-K8S-014" end'
```

**What the block prints.**

- One `{exports: [...]}` line: per export, its table (`COST_AND_USAGE_REPORT`,
  `FOCUS_1_0_AWS`, `FOCUS_1_2_AWS`, another table, or `legacy CUR`), status,
  last refresh, bucket, prefix and region, format, time granularity, whether
  resource IDs and split cost allocation data are configured, and for CUR 2.0
  and FOCUS the latest `BILLING_PERIOD=YYYY-MM` partition found in the bucket.
- One `COST-AWS-059` verdict: the preferred source, or the fallback to Cost
  Explorer with the limit line, plus a line for each unhealthy or stale export.
- One `COST-AWS-060` verdict.
- A failed read prints `unknown` for that read only. A denied list of exports
  is never "no export". An export that `list-exports` names but `get-export`
  cannot read is counted: when nothing else is preferred, COST-AWS-059 says
  `unknown: N export(s) listed (names) but not readable (grant
  bcm-data-exports:GetExport)`, COST-AWS-060 is `unknown` too, and the run
  recommends no new export. An export whose definition `get-export` returns
  but the block cannot parse is counted the same way: `COST-AWS-059 unknown:
  N export(s) returned an unreadable definition (names)`.
- When several exports qualify, the preferred one is current first, then the
  one with the latest partition, so a stale export never wins over a current one.
- A CUR 2.0 or FOCUS export with no dated `BILLING_PERIOD=YYYY-MM` folder is
  `current: unknown`, not behind: the run says the partition layout could not be
  read. (AWS documents this folder naming for exports in general; it is not
  confirmed for FOCUS.) "Behind" is said only when a dated partition exists
  and is old.

**Expected and what it means (COST-AWS-059).**

- **An export with resource IDs exists.** Record it in the coverage section as
  the preferred source for per-resource and amortised cost. Cost Explorer stays
  the source for the checks that read it, and for the forecast. Then run the
  matching query below outside the audit. If the latest partition is not this month
  (a new month gets a day or two of grace), or the status is `UNHEALTHY`, say
  the export is behind and name the date of the data you use.
- **No export, or none with resource IDs.** Cost Explorer stays the source. Put
  the limit line in the report's limits section, and add a recommendation: you
  create a CUR 2.0 export with resource IDs (Billing and Cost
  Management console, Data Exports, Create, Standard data export, CUR 2.0,
  Include resource IDs). That is your write, never the audit's. AWS states
  that Cost and Usage Reports are free of charge and standard S3 rates apply;
  no separate price page for Data Exports was found, so treat CUR 2.0 the same
  until AWS says otherwise. Running Athena on it is charged by Athena.
- **From a member account.** A member account's export covers that account
  only, and the payer's exports are not visible from it. "None visible" from a
  member account is not "none in the organization": ask (COST-AWS-031).
- **Figure rule.** COST-AWS-059 itself is a presence fact; it carries no
  dollar. Amounts from the imported CSV are spend read from the bill:
  `figure_label: measured`, source written as provider-billed export and
  the export name. They replace Cost Explorer estimates of a resource's current
  cost; they are never a saving on their own.

**The query you run: CUR 2.0** (per resource, one month, billed and
amortised). Run it in Athena, outside the audit, against the table the export's
`create-table.sql` or CloudFormation template created, with `billing_period`
set to the last full month. Unused commitment has no resource; it comes out as
rows with an empty `resource_id`, kept as their own line.

```sql
SELECT billing_period,
       line_item_usage_account_id AS account_id,
       line_item_product_code     AS product_code,
       line_item_resource_id      AS resource_id,
       SUM(line_item_unblended_cost) AS unblended_usd,
       SUM(CASE line_item_line_item_type
             WHEN 'SavingsPlanCoveredUsage' THEN savings_plan_savings_plan_effective_cost
             WHEN 'SavingsPlanRecurringFee' THEN savings_plan_total_commitment_to_date - savings_plan_used_commitment
             WHEN 'SavingsPlanNegation'     THEN 0
             WHEN 'SavingsPlanUpfrontFee'   THEN 0
             WHEN 'DiscountedUsage'         THEN reservation_effective_cost
             WHEN 'RIFee'                   THEN reservation_unused_amortized_upfront_fee_for_billing_period + reservation_unused_recurring_fee
             WHEN 'Fee' THEN CASE WHEN reservation_reservation_a_r_n <> '' THEN 0 ELSE line_item_unblended_cost END
             ELSE line_item_unblended_cost
           END) AS amortized_usd
FROM   <database>.<cur2_table>
WHERE  billing_period = 'YYYY-MM'
GROUP  BY 1, 2, 3, 4
ORDER  BY amortized_usd DESC
```

**The query you run: FOCUS** (1.0 or 1.2 with AWS columns). FOCUS
already carries the amortised figure as `EffectiveCost`.

```sql
SELECT date_format(BillingPeriodStart, '%Y-%m') AS billing_period,
       SubAccountId AS account_id,
       ServiceName  AS product_code,
       ResourceId   AS resource_id,
       SUM(BilledCost)    AS unblended_usd,
       SUM(EffectiveCost) AS amortized_usd,
       MIN(InvoiceIssuerName) AS invoice_issuer
FROM   <database>.<focus_table>
WHERE  BillingPeriodStart >= TIMESTAMP 'YYYY-MM-01 00:00:00'
  AND  BillingPeriodStart <  TIMESTAMP 'YYYY-MM-01 00:00:00' + INTERVAL '1' MONTH
GROUP  BY 1, 2, 3, 4
ORDER  BY amortized_usd DESC
```

For a legacy CUR, the same CUR 2.0 query works where its Athena table uses the
same snake_case column names; check the table schema first (not verified for
every legacy table), and recommend the move to CUR 2.0.

**Importing the result.** The operator saves the result as
`$OUT/sheets/cur-resource-cost.csv` with the header
`billing_period,account_id,product_code,resource_id,unblended_usd,amortized_usd`
(FOCUS adds `invoice_issuer`), and notes the export name and the month in the
coverage section. The workbook picks it up as its own sheet. Read it with the
inventory rule: an empty cell is "not read", never zero. A file that is missing
or has another header is not used, and the report says the export exists but
its figures were not imported.

**Reseller and linked accounts.** What AWS documents: a member account's
export holds only its own cost and usage; under AWS Billing Conductor the
payer can produce a pro forma CUR 2.0 per billing group, which carries the
group's pricing rather than AWS's invoice and has an empty invoice column; and
split cost allocation data is turned off for a pro forma export. What a
reseller's client sees in a linked account depends on how the reseller set
this up, and it is not verified beyond those pages. So under a reseller
(COST-AWS-028), label figures from your own export as "pro forma or
account-level; may differ from the invoice" until the reseller confirms, and
use the FOCUS `InvoiceIssuerName` column, when present, to show who invoices.

**Expected and what it means (COST-AWS-060).** Split cost allocation data for
EKS puts the cost of each node onto the pods that ran on it, by CPU and memory
requested (or by the higher of requests and use, with Amazon Managed Service
for Prometheus or CloudWatch Container Insights). It is not in Cost Explorer.

- **No read of the opt-in.** The opt-in lives in Cost Management preferences,
  and AWS documents no API or CLI read for it (the Billing
  `GetBillingPreferences` features were checked; split data is not among them). The readable
  sign is an export configured with it: CUR 2.0
  `INCLUDE_SPLIT_COST_ALLOCATION_DATA = TRUE` in `get-export`, or a legacy CUR
  with `SPLIT_COST_ALLOCATION_DATA` in `AdditionalSchemaElements`. Rows in the
  query below prove the opt-in is on.
- **Configured.** Prefer it to Kubecost, OpenCost or Prometheus for cost per
  cluster and namespace: it is the provider's own split of the billed node
  cost. Run the query, import as `$OUT/sheets/cur-eks-split-cost.csv`, label
  `measured`. Unused node capacity comes out separately (`unused_usd`): it is
  the cost of capacity no pod asked for, a pointer to COST-K8S-012 bin-packing,
  never a saving by itself.
- **No EKS cluster in the configured region.** The opt-in is an account-level
  setting and the run lists clusters in the configured region only. So it says
  no cluster was seen there, that other regions are not checked, and keeps the
  recommendation conditional: if the account runs EKS in another region, opt in
  as below. It never says "not applicable".
- **Not configured.** A recommendation, your write: the management
  account (or a standalone account) opts in under Cost Management preferences,
  Split cost allocation data, Amazon EKS, then adds split cost allocation data
  and resource IDs to a CUR 2.0 export. It applies from the current month on,
  not to earlier months, and data can take up to 24 hours to appear. Pods with
  no CPU or memory requests get no split cost under the "resource requests"
  method. Meanwhile the Kubernetes lane continues with Kubecost, OpenCost or
  Prometheus (COST-K8S-008, COST-K8S-014).

**The query you run: EKS split cost per cluster and namespace** (CUR 2.0
with split data and resource IDs). The EKS tags `aws:eks:cluster-name` and
`aws:eks:namespace` are cost allocation tags on the split rows. The spelling of
their keys inside the `resource_tags` map is not documented for EKS (the S3
example turns `aws:s3:PrefixLevel1` into `aws_s3_prefix_level1`), so run
the key query first and use the keys it returns.

```sql
SELECT DISTINCT k
FROM   <database>.<cur2_table> CROSS JOIN UNNEST(map_keys(resource_tags)) AS t(k)
WHERE  billing_period = 'YYYY-MM' AND k LIKE '%eks%';

SELECT billing_period,
       resource_tags['aws_eks_cluster_name'] AS cluster,
       resource_tags['aws_eks_namespace']    AS namespace,
       SUM(split_line_item_split_cost)  AS split_usd,
       SUM(split_line_item_unused_cost) AS unused_usd
FROM   <database>.<cur2_table>
WHERE  billing_period = 'YYYY-MM'
  AND  split_line_item_parent_resource_id <> ''
  AND  resource_tags['aws_eks_cluster_name'] <> ''
GROUP  BY 1, 2, 3
ORDER  BY split_usd DESC
```

Expected columns: `billing_period,cluster,namespace,split_usd,unused_usd`.
When the account has a discount, AWS adds `split_line_item_net_split_cost` and
`split_line_item_net_unused_cost`; use those for the after-discount view and
say which one the table shows.

**Sources, read 2026-12-15.**
[get-export](https://docs.aws.amazon.com/cli/latest/reference/bcm-data-exports/get-export.html),
[list-exports](https://docs.aws.amazon.com/cli/latest/reference/bcm-data-exports/list-exports.html),
[Data Exports endpoint (us-east-1)](https://docs.aws.amazon.com/general/latest/gr/billing.html),
[Data Exports IAM actions](https://docs.aws.amazon.com/service-authorization/latest/reference/list_awsbillingandcostmanagementdataexports.html),
[export delivery and partitions](https://docs.aws.amazon.com/cur/latest/userguide/dataexports-export-delivery.html),
[CUR 2.0 table and configurations](https://docs.aws.amazon.com/cur/latest/userguide/table-dictionary-cur2.html),
[CUR 2.0 line item](https://docs.aws.amazon.com/cur/latest/userguide/table-dictionary-cur2-line-item.html),
[savings plan](https://docs.aws.amazon.com/cur/latest/userguide/table-dictionary-cur2-savings-plan.html) and
[reservation](https://docs.aws.amazon.com/cur/latest/userguide/table-dictionary-cur2-reservation.html) columns,
[Savings Plans in CUR](https://docs.aws.amazon.com/cur/latest/userguide/cur-sp.html),
[FOCUS 1.0 columns](https://docs.aws.amazon.com/cur/latest/userguide/table-dictionary-focus-1-0-aws-columns.html),
[FOCUS 1.2 table](https://docs.aws.amazon.com/cur/latest/userguide/table-dictionary-focus-1-2-aws.html),
[legacy describe-report-definitions](https://docs.aws.amazon.com/cli/latest/reference/cur/describe-report-definitions.html),
[CUR quotas and charges](https://docs.aws.amazon.com/cur/latest/userguide/billing-cur-limits.html),
[Cost Explorer resource-level data](https://docs.aws.amazon.com/cost-management/latest/userguide/ce-resource-daily.html),
[split cost allocation data](https://docs.aws.amazon.com/cur/latest/userguide/split-cost-allocation-data.html),
[enabling it](https://docs.aws.amazon.com/cur/latest/userguide/enabling-split-cost-allocation-data.html),
[split line item columns](https://docs.aws.amazon.com/cur/latest/userguide/table-dictionary-cur2-split-line-item.html),
[resource tags column](https://docs.aws.amazon.com/cur/latest/userguide/table-dictionary-cur2-resource-tags.html),
[GetBillingPreferences](https://docs.aws.amazon.com/aws-cost-management/latest/APIReference/API_billing_GetBillingPreferences.html),
[pro forma CUR 2.0](https://docs.aws.amazon.com/cur/latest/userguide/dataexports-create-abc.html).
The amortisation formula in the CUR 2.0 query combines the documented columns
in the usual way; AWS documents each column, not this exact query.

## 10. Forbidden commands

Never run, in this file or any audit: `savingsplans create-savings-plan`,
`savingsplans delete-queued-savings-plan`, `ce create-anomaly-monitor`,
`ce update-anomaly-monitor`, `ce create-anomaly-subscription`,
`ce update-cost-allocation-tags-status`, `ce create-cost-category-definition`,
`budgets create-budget`, `budgets update-budget`,
`compute-optimizer update-enrollment-status`,
`cost-optimization-hub update-enrollment-status`,
`bcm-data-exports create-export`, `bcm-data-exports update-export`,
`bcm-data-exports delete-export`, `cur put-report-definition`,
`cur modify-report-definition`, `cur delete-report-definition`,
`athena start-query-execution` (it writes results to S3), `s3api get-object`
or `s3 cp` on export data,
`organizations` anything but `describe-*`/`list-*`,
`resourcegroupstaggingapi tag-resources`, `resourcegroupstaggingapi untag-resources`.
Enrolling an advisor, creating a budget, creating an export, opting in to split
cost allocation data and running the export queries are your writes, outside the audit;
the report lists them.
