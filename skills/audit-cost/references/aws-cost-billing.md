# audit-cost (AWS): billing, commitments, governance and the business view

Area 1 (billing and commitments), area 11 (governance), area 12 (our own
platform's footprint) and area 13 (the business view) of
[audit-cost](../SKILL.md). The hard rules, the target and region rule and the
existing checks COST-AWS-001…027 are in [aws-cost.md](aws-cost.md); this file
adds COST-AWS-028…035. Every block here is read-only, checks the target and the
identity before its first read, and says `unknown` when a read fails.

## 1. Rules for this area

- **Find out who owns the bill before pricing any server saving.** When a
  reseller or another account holds the commitment, a server saving below the
  plan does not lower the customer's bill until the plan is rebalanced or ends.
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
| COST-AWS-035 | Our own platform's footprint and its return | `resourcegroupstaggingapi get-resources` and `ce get-cost-and-usage` for the platform tag | `tag:GetResources`, `ce:GetCostAndUsage` | Measured cost; the return figure is estimated |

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
  2. Shared pool or dedicated to this customer; whether the charge falls when
     usage falls.
  3. The reseller's rate against AWS's rate.
  4. Whether the customer may buy its own plans (it can breach the contract).
  5. Migration credits (`map-migrated` tags), support plan, Marketplace charges.
- `COST-AWS-029`: savings on plan-eligible compute up to `above_plan_usd` are
  cash this quarter. Anything beyond it waits until the plan is rebalanced or
  ends: timing `behind-commitment`, with the end date from the customer. In the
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
its realistic value is 0 until the customer decides. An ineligible class is a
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
  echo "COST-AWS-031 payer view not available: other accounts unknown; ask the customer for every billed account"
fi
```

**Expected and what it means.** Only a successful read from the payer makes
COST-AWS-026 complete. Any other result means "other accounts unknown, asked
customer"; never "single account". Put the question in the ask list on day one.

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
customer write and about a day before results; ask on day one (COST-AWS-025).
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
TAG_KEY="Environment"   # example; use each active key the customer names (owner, product, client, environment)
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

## 8. Our own platform's footprint (COST-AWS-035)

When Scoutflo or another vendor installed agents, clusters, Argo CD,
Prometheus or Kafka for the customer, the report says what that footprint costs
and what it returns. Ask the customer which tag marks it, then read:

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
PLATFORM_TAG_KEY="managed-by"     # example; the key the customer names
PLATFORM_TAG_VALUE="scoutflo"     # example; the value the customer names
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

## 9. Forbidden commands

Never run, in this file or any audit: `savingsplans create-savings-plan`,
`savingsplans delete-queued-savings-plan`, `ce create-anomaly-monitor`,
`ce update-anomaly-monitor`, `ce create-anomaly-subscription`,
`ce update-cost-allocation-tags-status`, `ce create-cost-category-definition`,
`budgets create-budget`, `budgets update-budget`,
`compute-optimizer update-enrollment-status`,
`cost-optimization-hub update-enrollment-status`,
`organizations` anything but `describe-*`/`list-*`,
`resourcegroupstaggingapi tag-resources`, `resourcegroupstaggingapi untag-resources`.
Enrolling an advisor or creating a budget is the customer's write; the report
asks for it.
