#!/bin/sh
# cost-preflight.sh -- read-only AWS cost-read preflight for audit-cost.
#
# Runs ONE cheap read per IAM action group the AWS cost audit needs, and says
# for each: PASS, DENIED, NOT-ENROLLED, NEEDS-SUPPORT-PLAN, NOT-IN-ORG, SKIPPED
# or ERROR, and which COST-AWS checks a miss blocks. Nothing here writes to AWS.
#
# Usage:
#   cost-preflight.sh [--config FILE] [--profile P] [--region R] [--account ID]
#                     [--label L] [--out RUN_DIR] [--tsv]
#
#   Target: by default the aws block of the toolkit config (same resolution as
#   the audits; a labeled list needs SCOUTFLO_TARGET). --profile/--region/
#   --account/--label override the config values. aws.region is required.
#   --out RUN_DIR  write RUN_DIR/sheets/read-preflight.csv. The workbook writer
#                  adds any extra sheets/*.csv as its own sheet ("Read preflight").
#                  Rows for the same target are replaced; other targets are kept.
#   --tsv          print one machine row per check on stdout (doctor uses this):
#                  check<TAB>result<TAB>code<TAB>region<TAB>actions<TAB>blocks<TAB>todo
#                  The human matrix then goes to stderr.
#
# Classification. A result comes from the exit status plus the AWS error CODE
# (the stable API code the CLI prints as "An error occurred (Code)", or the
# "Code" field of the JSON error format), never from the message prose. A
# failed call without a code (timeout, network, CLI problem) is ERROR, never
# PASS. Error formats: https://docs.aws.amazon.com/cli/latest/userguide/cli-usage-error-format.html
# (read 2026-12-15). We set AWS_CLI_ERROR_FORMAT=legacy so a user's config
# cannot change the shape; older CLIs ignore the variable.
#
# Cost: four Cost Explorer reads per run. Cost Explorer bills API requests at
# $0.01 each (https://aws.amazon.com/aws-cost-management/aws-cost-explorer/pricing/,
# read 2026-12-15). That is why doctor runs this only with --cost-preflight.
#
# Exit codes: 0 the preflight ran (any mix of results); 1 usage, config or a
# missing jq/aws; 3 the identity check failed or the account did not match,
# so no cost read was made (the CSV, when asked for, says NOT-RUN per row).

set -eu

CFG="${SCOUTFLO_CONFIG:-}"
PROFILE="" REGION="" ACCOUNT="" LABEL="" OUT="" TSV=0
P_SET=0 R_SET=0 A_SET=0 L_SET=0

while [ $# -gt 0 ]; do
  case "$1" in
    --config)  [ $# -ge 2 ] || { echo "cost-preflight: --config needs a value" >&2; exit 1; }; CFG="$2"; shift 2 ;;
    --profile) [ $# -ge 2 ] || { echo "cost-preflight: --profile needs a value" >&2; exit 1; }; PROFILE="$2"; P_SET=1; shift 2 ;;
    --region)  [ $# -ge 2 ] || { echo "cost-preflight: --region needs a value" >&2; exit 1; }; REGION="$2"; R_SET=1; shift 2 ;;
    --account) [ $# -ge 2 ] || { echo "cost-preflight: --account needs a value" >&2; exit 1; }; ACCOUNT="$2"; A_SET=1; shift 2 ;;
    --label)   [ $# -ge 2 ] || { echo "cost-preflight: --label needs a value" >&2; exit 1; }; LABEL="$2"; L_SET=1; shift 2 ;;
    --out)     [ $# -ge 2 ] || { echo "cost-preflight: --out needs a value" >&2; exit 1; }; OUT="$2"; shift 2 ;;
    --tsv)     TSV=1; shift ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "cost-preflight: unknown argument: $1" >&2; exit 1 ;;
  esac
done

command -v aws >/dev/null 2>&1 || { echo "cost-preflight: the AWS CLI is not installed" >&2; exit 1; }
command -v jq  >/dev/null 2>&1 || { echo "cost-preflight: jq is not installed" >&2; exit 1; }

# --- target: config unless every value came from flags ------------------------
if [ "$R_SET" -eq 0 ] || [ "$L_SET" -eq 0 ]; then
  [ -n "$CFG" ] || for _c in "./.scoutflo/toolkit.yaml" "$(cat "$HOME/.scoutflo/active-config" 2>/dev/null || true)" "$HOME/.scoutflo/toolkit.yaml"; do [ -f "$_c" ] && { CFG="$_c"; break; }; done
  [ -n "$CFG" ] || CFG="$HOME/.scoutflo/toolkit.yaml"
  if [ -f "$CFG" ]; then
    TT="$(cd "$(dirname "$0")" && pwd)/toolkit-targets.sh"
    AWS_KIND=$(sh "$TT" "$CFG" aws kind 2>/dev/null || true)
    AWS_N=$(sh "$TT" "$CFG" aws count 2>/dev/null || echo 0)
    if [ "${AWS_N:-0}" -ge 1 ]; then
      AWS_IDX=0
      if [ "$AWS_KIND" = seq ]; then
        AWS_IDX=""; _i=0
        while [ "$_i" -lt "$AWS_N" ]; do
          [ "$(sh "$TT" "$CFG" aws label "$_i")" = "${SCOUTFLO_TARGET:-}" ] && AWS_IDX=$_i
          _i=$((_i+1))
        done
        [ -n "$AWS_IDX" ] || { echo "cost-preflight: select an aws target with SCOUTFLO_TARGET; labels: $(sh "$TT" "$CFG" aws labels | tr '\n' ' ')" >&2; exit 1; }
      fi
      [ "$P_SET" -eq 1 ] || PROFILE=$(sh "$TT" "$CFG" aws get "$AWS_IDX" profile)
      [ "$R_SET" -eq 1 ] || REGION=$(sh "$TT" "$CFG" aws get "$AWS_IDX" region)
      [ "$A_SET" -eq 1 ] || ACCOUNT=$(sh "$TT" "$CFG" aws get "$AWS_IDX" account_id)
      [ "$L_SET" -eq 1 ] || LABEL=$(sh "$TT" "$CFG" aws label "$AWS_IDX")
    fi
  fi
fi
[ -n "$REGION" ] || { echo "cost-preflight: aws.region is required; no ambient region is used" >&2; exit 1; }
[ -n "$LABEL" ] || LABEL=aws

# One attempt per read: the CLI's default retries multiply the timeouts across ~27 calls.
export AWS_PAGER="" AWS_CLI_ERROR_FORMAT=legacy AWS_MAX_ATTEMPTS=1
TMP="$(mktemp -d "${TMPDIR:-/tmp}/cost-preflight.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
trap 'rm -rf "$TMP"; exit 130' INT TERM
: > "$TMP/rows"

# Every call: explicit --region, --profile when one is configured (empty means
# the default credential chain, as in aws-cost.md section 2), short timeouts.
CONNECT_T="${AWS_CONNECT_TIMEOUT:-5}"  # seconds; example, tune to your network latency
READ_T="${AWS_READ_TIMEOUT:-20}"       # seconds; example, tune to your network latency
aws_at() {
  _r="$1"; shift
  if [ -n "$PROFILE" ]; then
    aws --profile "$PROFILE" --region "$_r" --output json --cli-connect-timeout "$CONNECT_T" --cli-read-timeout "$READ_T" "$@"
  else
    aws --region "$_r" --output json --cli-connect-timeout "$CONNECT_T" --cli-read-timeout "$READ_T" "$@"
  fi
}

# err_code FILE: the AWS error code, or empty. Structured fields only.
err_code() {
  # The FIRST "An error occurred (Code)" decides; a message that repeats the pattern cannot.
  _c=$(awk 'match($0, /An error occurred \([A-Za-z0-9_.:-]+\)/) { print substr($0, RSTART + 19, RLENGTH - 20); exit }' "$1")
  [ -n "$_c" ] || _c=$(jq -r 'objects | .Code // empty' "$1" 2>/dev/null | head -1 || true)
  printf '%s' "$_c"
}

days_ago() { date -u -d "$1 days ago" +%Y-%m-%d 2>/dev/null || date -u -v-"$1"d +%Y-%m-%d; }
D2=$(days_ago 2); D1=$(days_ago 1)

# record CHECK RESULT CODE REGION ACTIONS BLOCKS TODO
record() {
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "${3:--}" "$4" "$5" "$6" "$7" >> "$TMP/rows"
}

# probe CHECK SCOPE(home|global) KIND ACTIONS BLOCKS -- aws args...
#   KIND: plain | co-enroll (.status must be Active) | coh-enroll (an item Active)
probe() {
  _chk="$1" _scope="$2" _kind="$3" _act="$4" _blk="$5"; shift 6
  if [ "$_scope" = global ]; then _reg=us-east-1; else _reg="$REGION"; fi
  _rc=0
  # What a hint may show: the command with any bucket name replaced. Names never leave the run.
  _show=$(printf '%s' "$*" | sed 's/--bucket [^ ]*/--bucket <bucket>/g')
  aws_at "$_reg" "$@" > "$TMP/out" 2> "$TMP/err" || _rc=$?
  if [ "$_rc" -eq 0 ]; then
    case "$_kind" in
      co-enroll)
        _st=$(jq -r '.status // empty' "$TMP/out" 2>/dev/null || true)
        if [ "$_st" = Active ]; then record "$_chk" PASS - "$_reg" "$_act" "$_blk" "-"
        elif [ -n "$_st" ]; then record "$_chk" NOT-ENROLLED "status=$_st" "$_reg" "$_act" "$_blk" "opt in to Compute Optimizer (free); first recommendations take a day or more"
        else record "$_chk" ERROR "unparsed" "$_reg" "$_act" "$_blk" "the call succeeded but returned no status; re-run by hand: aws $_show"; fi ;;
      coh-enroll)
        if jq -e '[.items[]?.status] | index("Active")' "$TMP/out" >/dev/null 2>&1; then record "$_chk" PASS - "$_reg" "$_act" "$_blk" "-"
        elif jq -e '.items | type == "array"' "$TMP/out" >/dev/null 2>&1; then record "$_chk" NOT-ENROLLED "not-active" "$_reg" "$_act" "$_blk" "enroll in Cost Optimization Hub (free); recommendations take a day or more"
        else record "$_chk" ERROR "unparsed" "$_reg" "$_act" "$_blk" "the call succeeded but returned no items; re-run by hand: aws $_show"; fi ;;
      *) record "$_chk" PASS - "$_reg" "$_act" "$_blk" "-" ;;
    esac
    return 0
  fi
  _code=$(err_code "$TMP/err")
  case "$_code" in
    AccessDenied|AccessDeniedException|UnauthorizedOperation|UnauthorizedException|AuthorizationError|Forbidden)
      # AWS answers ListRecommendations with AccessDeniedException on an account
      # that is not enrolled. The enrollment row of this run decides, not the prose.
      _coh_enr=""
      [ "$_chk" != cost-optimization-hub-recs ] || _coh_enr=$(awk -F'\t' '$1 == "cost-optimization-hub-enrollment" { print $2 }' "$TMP/rows" | tail -1)
      case "$_chk" in
        cost-optimization-hub-recs) if [ "$_coh_enr" = NOT-ENROLLED ]; then
            record "$_chk" NOT-ENROLLED "$_code" "$_reg" "$_act" "$_blk" "enroll in Cost Optimization Hub first; recommendations take a day or more"
          else
            record "$_chk" DENIED "$_code" "$_reg" "$_act" "$_blk" "grant $_act (the read package, aws-cost.md section 20); until then these checks are excluded"
          fi ;;
        ce-*) record "$_chk" DENIED "$_code" "$_reg" "$_act" "$_blk" "grant $_act (the read package, aws-cost.md section 20), or Cost Explorer is not enabled for this account yet; until then these checks are excluded" ;;
        *) record "$_chk" DENIED "$_code" "$_reg" "$_act" "$_blk" "grant $_act (the read package, aws-cost.md section 20); until then these checks are excluded" ;;
      esac ;;
    OptInRequiredException)
      record "$_chk" NOT-ENROLLED "$_code" "$_reg" "$_act" "$_blk" "opt in to Compute Optimizer (free); first recommendations take a day or more" ;;
    SubscriptionRequiredException)
      record "$_chk" NEEDS-SUPPORT-PLAN "$_code" "$_reg" "$_act" "$_blk" "the Support API needs a Business Support+, Enterprise or Unified Operations plan; these checks stay excluded" ;;
    AWSOrganizationsNotInUseException)
      record "$_chk" NOT-IN-ORG "$_code" "$_reg" "$_act" "$_blk" "the account is not in an organization: a single account, no payer view to read" ;;
    "")
      record "$_chk" ERROR "exit-$_rc" "$_reg" "$_act" "$_blk" "no AWS error code (timeout, network or CLI problem); re-run by hand: aws $_show" ;;
    *)
      record "$_chk" ERROR "$_code" "$_reg" "$_act" "$_blk" "not a permission answer; re-run by hand: aws $_show" ;;
  esac
}

# --- identity first: same --profile/--region; account must match when pinned --
ID_OK=1; ACCT=""
if aws_at "$REGION" sts get-caller-identity > "$TMP/id" 2> "$TMP/iderr"; then
  ACCT=$(jq -r '.Account // empty' "$TMP/id" 2>/dev/null || true)
  if [ -z "$ACCT" ]; then ID_OK=0; ID_WHY="STS returned no account"
  elif [ -n "$ACCOUNT" ] && [ "$ACCT" != "$ACCOUNT" ]; then ID_OK=0; ID_WHY="live account does not match aws.account_id"
  fi
else
  ID_OK=0; ID_WHY="sts get-caller-identity failed ($(err_code "$TMP/iderr"))"
fi

# --- the read list: one cheap read per IAM action group ------------------------
# Keep this list in step with aws-cost.md section 20 (the read package) and the
# IAM column of each aws-cost-*.md catalog. Add a row here when a new check
# needs an action group no row covers.
run_probes() {
  probe ce-cost-and-usage global plain "ce:GetCostAndUsage" \
    "COST-AWS-026,028-030,033-035,048,049,053-055,057" -- \
    ce get-cost-and-usage --time-period "Start=$D2,End=$D1" --granularity DAILY --metrics UnblendedCost
  probe ce-commitments global plain "ce:GetReservationUtilization (and the other ce:Get* commitment reads)" \
    "COST-AWS-008-012" -- \
    ce get-reservation-utilization --time-period "Start=$D2,End=$D1"
  probe ce-anomalies global plain "ce:GetAnomalyMonitors" "COST-AWS-015,032" -- \
    ce get-anomaly-monitors --max-results 1
  probe ce-cost-tags global plain "ce:ListCostAllocationTags" "COST-AWS-033,034" -- \
    ce list-cost-allocation-tags --max-results 1
  probe savings-plans global plain "savingsplans:DescribeSavingsPlans" "COST-AWS-028" -- \
    savingsplans describe-savings-plans --max-results 1
  probe compute-optimizer-enrollment home co-enroll "compute-optimizer:GetEnrollmentStatus" \
    "COST-AWS-001-007,025,032" -- \
    compute-optimizer get-enrollment-status
  probe compute-optimizer-recs home plain "compute-optimizer:GetEC2InstanceRecommendations" \
    "COST-AWS-001,036" -- \
    compute-optimizer get-ec2-instance-recommendations --max-results 1
  probe cost-optimization-hub-enrollment global coh-enroll "cost-optimization-hub:ListEnrollmentStatuses" \
    "COST-AWS-013,025,032" -- \
    cost-optimization-hub list-enrollment-statuses
  probe cost-optimization-hub-recs global plain "cost-optimization-hub:ListRecommendations" "COST-AWS-013" -- \
    cost-optimization-hub list-recommendations --max-results 1
  probe trusted-advisor global plain "support:DescribeTrustedAdvisorChecks" "COST-AWS-014" -- \
    support describe-trusted-advisor-checks --language en
  probe organizations global plain "organizations:DescribeOrganization" "COST-AWS-026,031" -- \
    organizations describe-organization
  probe budgets global plain "budgets:ViewBudget" "COST-AWS-032" -- \
    budgets describe-budgets --account-id "$ACCT" --max-results 1
  probe price-list global plain "pricing:GetProducts" "COST-AWS-039 and every estimated figure" -- \
    pricing get-products --service-code AmazonEC2 --max-results 1
  probe data-exports global plain "bcm-data-exports:ListExports" "CUR 2.0 / FOCUS export reads" -- \
    bcm-data-exports list-exports --max-results 1
  probe cur-definitions global plain "cur:DescribeReportDefinitions" "legacy CUR export reads" -- \
    cur describe-report-definitions --max-results 5
  probe cloudwatch-metrics home plain "cloudwatch:GetMetricStatistics" \
    "COST-AWS-018,024,036-038,042,047" -- \
    cloudwatch get-metric-statistics --namespace AWS/EC2 --metric-name CPUUtilization \
      --start-time "${D2}T00:00:00Z" --end-time "${D1}T00:00:00Z" --period 86400 --statistics Average
  probe cloudwatch-metric-data home plain "cloudwatch:GetMetricData" "COST-AWS-052" -- \
    cloudwatch get-metric-data --start-time "${D2}T00:00:00Z" --end-time "${D1}T00:00:00Z" \
      --metric-data-queries '[{"Id":"m1","MetricStat":{"Metric":{"Namespace":"AWS/Logs","MetricName":"IncomingBytes"},"Period":86400,"Stat":"Sum"}}]'
  probe log-groups home plain "logs:DescribeLogGroups" "COST-AWS-052" -- \
    logs describe-log-groups --limit 1
  probe ec2-instances home plain "ec2:DescribeInstances" "COST-AWS-019,023,037,040,050" -- \
    ec2 describe-instances --max-results 5
  probe ec2-volumes home plain "ec2:DescribeVolumes" "COST-AWS-016,022,043" -- \
    ec2 describe-volumes --max-results 5
  probe eks-clusters home plain "eks:ListClusters" "COST-AWS-040,051" -- \
    eks list-clusters --max-results 1
  probe rds-instances home plain "rds:DescribeDBInstances" "COST-AWS-030,050,051" -- \
    rds describe-db-instances --max-records 20
  probe tagged-resources home plain "tag:GetResources" "COST-AWS-035" -- \
    resourcegroupstaggingapi get-resources --resources-per-page 1
  probe s3-buckets home plain "s3:ListAllMyBuckets" "COST-AWS-021,045" -- \
    s3api list-buckets
  # Bucket-level reads need a bucket. Use the first one listed; its name stays
  # out of the matrix and the CSV. No bucket means SKIPPED, never PASS.
  _b=""
  if [ "$(tail -1 "$TMP/rows" | cut -f2)" = PASS ]; then
    _b=$(jq -r '.Buckets[0].Name // empty' "$TMP/out" 2>/dev/null || true)
  fi
  if [ -z "$_b" ]; then
    record s3-versions SKIPPED - "$REGION" "s3:ListBucketVersions" "COST-AWS-045" "no readable bucket to test with; the check runs per bucket in the audit"
    record s3-multipart SKIPPED - "$REGION" "s3:ListBucketMultipartUploads" "COST-AWS-046" "no readable bucket to test with; the check runs per bucket in the audit"
  else
    _br=""
    if aws_at "$REGION" s3api get-bucket-location --bucket "$_b" > "$TMP/loc" 2>/dev/null; then
      _br=$(jq -r '.LocationConstraint // "us-east-1"' "$TMP/loc" 2>/dev/null || true)
      [ "$_br" != EU ] || _br=eu-west-1
    fi
    _save="$REGION"; REGION="${_br:-$REGION}"
    probe s3-versions home plain "s3:ListBucketVersions" "COST-AWS-045" -- \
      s3api list-object-versions --bucket "$_b" --max-keys 1 --no-paginate
    probe s3-multipart home plain "s3:ListBucketMultipartUploads" "COST-AWS-046" -- \
      s3api list-multipart-uploads --bucket "$_b" --max-uploads 1 --no-paginate
    REGION="$_save"
  fi
}

if [ "$ID_OK" -eq 1 ]; then
  run_probes
else
  for _c in ce-cost-and-usage ce-commitments ce-anomalies ce-cost-tags savings-plans compute-optimizer-enrollment \
            compute-optimizer-recs cost-optimization-hub-enrollment cost-optimization-hub-recs trusted-advisor \
            organizations budgets price-list data-exports cur-definitions cloudwatch-metrics cloudwatch-metric-data log-groups ec2-instances \
            ec2-volumes eks-clusters rds-instances tagged-resources s3-buckets s3-versions s3-multipart; do
    record "$_c" NOT-RUN - "$REGION" "-" "-" "identity check failed: $ID_WHY; no cost read was made"
  done
fi

# --- outputs ---------------------------------------------------------------------
matrix() {
  printf 'AWS cost-read preflight  target=%s  region=%s\n' "$LABEL" "$REGION"
  awk -F'\t' '{ printf "%-34s %-19s %-30s %s\n", $1, $2, ($3=="-"?"":$3), $6 }' "$TMP/rows"
  awk -F'\t' '{ n[$2]++ } END { s=""; for (k in n) s = s sprintf("%s=%d ", k, n[k]); print "summary: " s }' "$TMP/rows"
}
if [ "$TSV" -eq 1 ]; then cat "$TMP/rows"; matrix >&2; else matrix; fi

if [ -n "$OUT" ]; then
  mkdir -p "$OUT/sheets"
  CSV="$OUT/sheets/read-preflight.csv"
  HDR='"Target","Check","IAM actions","Region","Result","AWS error code","Blocks","What to do"'
  q() { printf '"%s"' "$(printf '%s' "$1" | sed 's/"/""/g')"; }
  QL=$(q "$LABEL")
  {
    echo "$HDR"
    # keep rows of other targets from an earlier run into the same folder
    if [ -f "$CSV" ]; then tail -n +2 "$CSV" | P="$QL," awk 'index($0, ENVIRON["P"]) != 1'; fi
    while IFS="$(printf '\t')" read -r c r e g a b t; do
      printf '%s,%s,%s,%s,%s,%s,%s,%s\n' "$QL" "$(q "$c")" "$(q "$a")" "$(q "$g")" "$(q "$r")" "$(q "$e")" "$(q "$b")" "$(q "$t")"
    done < "$TMP/rows"
  } > "$TMP/csv"
  mv "$TMP/csv" "$CSV"
  echo "cost-preflight: wrote $CSV" >&2
fi

[ "$ID_OK" -eq 1 ] || exit 3
exit 0
