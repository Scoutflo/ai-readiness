# audit-cost (AWS): disks, snapshots and S3

Area 4 (disks and snapshots) and area 5 (S3) of [audit-cost](../SKILL.md).
Rules, target and region handling are in [aws-cost.md](aws-cost.md), which also
holds COST-AWS-016, 020, 021 and 022; this file adds COST-AWS-042…048. Every
block is read-only and says `unknown` when a read fails.

## 1. Rules for this area

- **Fullness is per filesystem, never summed per server.** A server with one
  full disk and one empty one looks half full when summed. In the field the
  per-server view reported three full disks; per filesystem there were seven.
  A full filesystem is a reliability risk (`reliability_risks`, and audit-aws
  AWS-066), not a saving.
- **Test access before calling it missing.** In the field old S3 versions were
  declared unreadable; the role could already list them. Run the list call
  first, and report what it returned.
- **A partial listing is a lower bound.** A bucket with 100 million objects
  cannot be listed from a laptop; use S3 Inventory or Storage Lens, and label any
  sampled total "at least".
- **An all-gp3 estate is a clean result.** Write it down.

## 2. Catalog

| ID | Signal | Read (all read-only) | IAM actions | Figure |
| --- | --- | --- | --- | --- |
| COST-AWS-042 | Filesystem fullness and days to full, per filesystem | `cloudwatch list-metrics` and `get-metric-statistics` (`CWAgent` `disk_used_percent`), or Prometheus `node_filesystem_*` | `cloudwatch:ListMetrics`, `cloudwatch:GetMetricStatistics` | Reliability risk; no saving |
| COST-AWS-043 | IOPS or throughput paid above the gp3 baseline; io1/io2 volumes | `ec2 describe-volumes` | `ec2:DescribeVolumes` | Estimated from the price list |
| COST-AWS-044 | Snapshots owned by images, unused images, archive tier, backup overlap | `ec2 describe-snapshots`, `ec2 describe-images`, `ec2 describe-instances`, `ec2 describe-launch-template-versions`, `backup list-protected-resources`, `dlm get-lifecycle-policies` | `ec2:Describe*`, `backup:ListProtectedResources`, `dlm:GetLifecyclePolicies` | Presence fact; estimated where priced |
| COST-AWS-045 | Old object versions kept forever (versioning on, no `NoncurrentVersionExpiration`) | `s3api list-buckets`, `get-bucket-versioning`, `get-bucket-lifecycle-configuration`, `list-object-versions` | `s3:ListAllMyBuckets`, `s3:GetBucketVersioning`, `s3:GetLifecycleConfiguration`, `s3:ListBucketVersions` | Measured (lower bound when partial) |
| COST-AWS-046 | Incomplete multipart uploads | `s3api list-multipart-uploads`, lifecycle rules | `s3:ListBucketMultipartUploads`, `s3:GetLifecycleConfiguration` | Measured |
| COST-AWS-047 | Small objects, tiering fit, transition fees, Deep Archive on hot data | `cloudwatch get-metric-statistics` (`AWS/S3` `BucketSizeBytes`, `NumberOfObjects`) | `cloudwatch:GetMetricStatistics` | Estimated |
| COST-AWS-048 | Request and KMS charges; bucket keys off | `ce get-cost-and-usage` for S3 and KMS by usage type, `s3api get-bucket-encryption` | `ce:GetCostAndUsage`, `s3:GetEncryptionConfiguration` | Measured |

## 3. Filesystem fullness (COST-AWS-042)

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
HOUR_AGO="$(date -u -v-1H +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d '1 hour ago' +%Y-%m-%dT%H:%M:%SZ)"
WEEK_AGO="$(date -u -v-7d +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d '7 days ago' +%Y-%m-%dT%H:%M:%SZ)"
WEEK_AGO_END="$(date -u -v-7d -v+1H +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d '7 days ago 1 hour' +%Y-%m-%dT%H:%M:%SZ)"
if L=$(rd COST-AWS-042 aws_cli cloudwatch list-metrics --namespace CWAgent --metric-name disk_used_percent); then
  [ "$(printf '%s' "$L" | jq '[.Metrics[]?] | length')" -gt 0 ] || echo "COST-AWS-042 limit: no CloudWatch agent disk metrics; use node_exporter or ask for the agent. Fullness unknown, not fine."
  printf '%s' "$L" | jq -c '.Metrics[]? | .Dimensions' | while IFS= read -r dims; do
    args=$(printf '%s' "$dims" | jq -r 'map("Name=\(.Name),Value=\(.Value)") | join(" ")')
    # shellcheck disable=SC2086
    now=$(rd COST-AWS-042 aws_cli cloudwatch get-metric-statistics --namespace CWAgent --metric-name disk_used_percent \
      --dimensions $args --start-time "$HOUR_AGO" --end-time "$NOW" --period 3600 --statistics Maximum | jq '[.Datapoints[]?.Maximum] | max // empty') || continue
    # shellcheck disable=SC2086
    then_=$(rd COST-AWS-042 aws_cli cloudwatch get-metric-statistics --namespace CWAgent --metric-name disk_used_percent \
      --dimensions $args --start-time "$WEEK_AGO" --end-time "$WEEK_AGO_END" --period 3600 --statistics Maximum | jq '[.Datapoints[]?.Maximum] | max // empty') || then_=""
    [ -n "$now" ] || continue
    jq -rn --argjson d "$dims" --argjson n "$now" --arg t "$then_" '
      ($d | map({(.Name): .Value}) | add) as $k
      | (if $t == "" then null else (($n - ($t | tonumber)) / 7) end) as $g
      | select($n >= 80)
      | "COST-AWS-042 \($k.InstanceId // "?") \($k.path // $k.device // "?"): \($n | floor)% used"
        + (if $g != null and $g > 0 then ", +\($g * 100 | round / 100)%/day, about \(((100 - $n) / $g) | floor) days to full" else "" end)'
  done
fi
```

With Prometheus and node_exporter, the same per-filesystem view is
`100 * (1 - node_filesystem_avail_bytes{fstype!~"tmpfs|overlay|squashfs"} / node_filesystem_size_bytes)`,
and days to full is
`node_filesystem_avail_bytes / -deriv(node_filesystem_avail_bytes[7d])` in seconds.
**Expected and what it means:** every filesystem at or above 80% is listed with
its growth and days to full. A full or nearly full filesystem goes in
`reliability_risks`. No source means fullness is unknown: say so.

## 4. Paid performance above the gp3 baseline (COST-AWS-043)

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
if V=$(rd COST-AWS-043 aws_cli ec2 describe-volumes); then
  printf '%s' "$V" | jq -c '[.Volumes[]?] as $v
    | {volumes: ($v | length),
       types: ($v | group_by(.VolumeType) | map({(.[0].VolumeType): length}) | add // {}),
       gp3_above_baseline: [$v[] | select(.VolumeType == "gp3" and (((.Iops // 3000) > 3000) or ((.Throughput // 125) > 125)))
         | {id: .VolumeId, size_gib: .Size, iops: .Iops, throughput: .Throughput}],
       provisioned_iops: [$v[] | select(.VolumeType == "io1" or .VolumeType == "io2" or .VolumeType == "io2a") | {id: .VolumeId, type: .VolumeType, size_gib: .Size, iops: .Iops}],
       adaptive_gp3a: [$v[] | select(.VolumeType == "gp3a") | {id: .VolumeId, provisioned_gib: .Size, iops: .Iops}]}'
fi
```

**Expected and what it means.** gp3 includes 3,000 IOPS and 125 MiB/s; anything
above is paid separately. Check the volume's `VolumeReadOps`, `VolumeWriteOps`
and throughput over 14 days before proposing a cut. io1/io2 volumes are often
cheaper as gp3 when their measured IOPS fit. A volume type that bills on stored
data rather than size (`gp3a`, `io2a`, the adaptive volumes) bills speed separately,
so it rarely wins: price each disk before proposing it (in the field 8 of 287 disks
won). AWS's own rule of thumb is row S1.2 of [aws-cost-sources.md](aws-cost-sources.md);
COST-AWS-042's fullness data says which disks are mostly empty. For an adaptive
volume, `Size` is the provisioned size, not what it bills on; read the stored data
before pricing it. `io2a` volumes appear once, under `provisioned_iops`. If every volume is gp3 at
baseline, write that as a clean result.

## 5. Snapshots, images and backups (COST-AWS-044)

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
ARCHIVE_AFTER_DAYS="90"   # example
CUTOFF="$(date -u -v-${ARCHIVE_AFTER_DAYS}d +%Y-%m-%d 2>/dev/null || date -u -d "${ARCHIVE_AFTER_DAYS} days ago" +%Y-%m-%d)"
if S=$(rd COST-AWS-044 aws_cli ec2 describe-snapshots --owner-ids self) &&
   I=$(rd COST-AWS-044 aws_cli ec2 describe-images --owners self) &&
   R=$(rd COST-AWS-044 aws_cli ec2 describe-instances); then
  jq -n --argjson s "$S" --argjson i "$I" --argjson r "$R" --arg cutoff "$CUTOFF" '
    ([$i.Images[]? | .ImageId as $a | .BlockDeviceMappings[]?.Ebs.SnapshotId // empty | {snap: ., ami: $a}]) as $owned
    | ([$r.Reservations[]?.Instances[]?.ImageId] | unique) as $used
    | {snapshots: ([$s.Snapshots[]?] | length),
       owned_by_images: ($owned | length),
       older_than_cutoff_in_standard: ([$s.Snapshots[]? | select((.StartTime // "") < $cutoff and ((.StorageTier // "standard") == "standard"))] | length),
       images: ([$i.Images[]?] | length),
       images_not_used_by_any_instance: [$i.Images[]? | select(.ImageId as $a | $used | index($a) | not) | {ami: .ImageId, name: .Name, created: .CreationDate}]}'
fi
if P=$(rd COST-AWS-044 aws_cli backup list-protected-resources); then
  printf '%s' "$P" | jq -c '{aws_backup_protected: ([.Results[]?] | length), by_type: ([.Results[]?.ResourceType] | group_by(.) | map({(.[0]): length}) | add // {})}'
fi
if D=$(rd COST-AWS-044 aws_cli dlm get-lifecycle-policies); then
  printf '%s' "$D" | jq -c '{dlm_policies: [.Policies[]? | {id: .PolicyId, state: .State}]}'
fi
```

**Expected and what it means.** A snapshot owned by an image cannot be deleted
until the image is deregistered; count those apart (in the field 362 of 380).
An image no instance uses is a candidate only after checking launch templates
and Auto Scaling groups. Snapshots older than the cutoff in the standard tier
are archive candidates (archive has a 90-day minimum and a restore fee). No
servers in AWS Backup or Data Lifecycle Manager is a reliability risk (audit-aws
AWS-068); both covering the same volumes is overlap.

## 6. Old versions and unfinished uploads (COST-AWS-045, COST-AWS-046)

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
MAX_ITEMS="20000"   # bound per bucket; a larger bucket gets a lower bound and an Inventory or Storage Lens ask
if B=$(rd COST-AWS-045 aws_cli s3api list-buckets); then
  printf '%s' "$B" | jq -r '.Buckets[]?.Name' | while IFS= read -r b; do
    if G=$(rd COST-AWS-045 aws_cli s3api get-bucket-versioning --bucket "$b"); then ver=$(printf '%s' "$G" | jq -r '.Status // "Off"'); else ver="unknown"; fi
    # Only the S3 error code NoSuchLifecycleConfiguration means "no rules" (the same method as
    # COST-AWS-021 in aws-cost.md). Any other failure (AccessDenied, redirect, throttle) is unknown.
    if lc=$(aws_cli s3api get-bucket-lifecycle-configuration --bucket "$b" --output json 2>&1 </dev/null); then
      nve=$(printf '%s' "$lc" | jq '[.Rules[]? | select(.Status == "Enabled" and .NoncurrentVersionExpiration)] | length' 2>/dev/null || echo unknown)
      mpu=$(printf '%s' "$lc" | jq '[.Rules[]? | select(.Status == "Enabled" and .AbortIncompleteMultipartUpload)] | length' 2>/dev/null || echo unknown)
    elif printf '%s' "$lc" | grep -q '(NoSuchLifecycleConfiguration)'; then nve=0; mpu=0
    else nve="unknown"; mpu="unknown"; fi
    old="not read"
    if [ "$ver" = "Enabled" ] || [ "$ver" = "Suspended" ]; then
      if V=$(rd COST-AWS-045 aws_cli s3api list-object-versions --bucket "$b" --max-items "$MAX_ITEMS"); then
        old=$(printf '%s' "$V" | jq -r '([.Versions[]? | select(.IsLatest == false) | .Size] | add // 0) as $o
          | "\($o / 1073741824 * 100 | round / 100) GiB old versions" + (if .NextToken then " (at least; listing stopped at the bound)" else "" end)')
      else old="list-object-versions failed: access or bucket region; this is not proof of missing access until retried in the bucket region"; fi
    fi
    if U=$(rd COST-AWS-046 aws_cli s3api list-multipart-uploads --bucket "$b"); then ups=$(printf '%s' "$U" | jq '[.Uploads[]?] | length'); else ups="unknown"; fi
    echo "COST-AWS-045/046 $b: versioning=$ver noncurrent-expiry-rules=$nve abort-upload-rules=$mpu old=$old incomplete-uploads=$ups"
  done
fi
```

A bucket with no lifecycle configuration answers with the S3 error code
`NoSuchLifecycleConfiguration`; the block reads that code (as COST-AWS-021 in
[aws-cost.md](aws-cost.md) does) and reports `0` rules. Any other failure, such as
`AccessDenied`, prints `unknown` for that bucket, never "no rules".

**Expected and what it means.**

- `COST-AWS-045`: versioning on with no noncurrent expiry keeps every old
  version in its original class forever. In the field it was a top lever:
  hundreds of GiB of old versions sat in Standard beside current data already
  in Deep Archive. Intelligent-Tiering does not fix it; an expiry rule after the
  data owner's retention window does. The data owner is the `gate`.
- For a bucket over about 100 million objects, the sampled total is a lower
  bound: ask the bucket owner for S3 Inventory or the Storage Lens dashboard,
  which shows noncurrent bytes without a listing.
- `COST-AWS-046`: unfinished uploads bill as storage and never appear in
  listings. An abort rule (for example 7 days) removes them.

## 7. Small objects and tiering fit (COST-AWS-047)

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
BUCKET="example-bucket"   # example: one bucket from the inventory above
START="$(date -u -v-3d +%Y-%m-%dT00:00:00Z 2>/dev/null || date -u -d '3 days ago' +%Y-%m-%dT00:00:00Z)"
END="$(date -u +%Y-%m-%dT00:00:00Z)"
if S=$(rd COST-AWS-047 aws_cli cloudwatch get-metric-statistics --namespace AWS/S3 --metric-name BucketSizeBytes \
     --dimensions "Name=BucketName,Value=$BUCKET" Name=StorageType,Value=StandardStorage --start-time "$START" --end-time "$END" --period 86400 --statistics Average) &&
   N=$(rd COST-AWS-047 aws_cli cloudwatch get-metric-statistics --namespace AWS/S3 --metric-name NumberOfObjects \
     --dimensions "Name=BucketName,Value=$BUCKET" Name=StorageType,Value=AllStorageTypes --start-time "$START" --end-time "$END" --period 86400 --statistics Average); then
  jq -rn --argjson s "$S" --argjson n "$N" --arg b "$BUCKET" '
    ([$s.Datapoints[]?.Average] | max // 0) as $bytes | ([$n.Datapoints[]?.Average] | max // 0) as $objs
    | if $objs == 0 then "COST-AWS-047 \($b): no object count yet (metrics are daily)"
      else "COST-AWS-047 \($b): Standard \($bytes / 1073741824 | floor) GiB, \($objs | floor) objects, average \($bytes / $objs / 1024 | floor) KiB per object" end'
fi
```

**Expected and what it means.** Objects under 128 KiB are not moved by
Intelligent-Tiering and are billed in its frequent tier; Glacier classes add
per-object overhead (about 40 KiB of metadata each) and transition requests are
charged per thousand objects. For a small-object bucket, expiring data the owner
no longer needs beats tiering it (in the field, three buckets). Never propose
Deep Archive for a prefix read daily: check S3 server access logs or CloudTrail
data events for reads first, or ask the owner. Price transition request fees
from the price list before quoting a saving.

## 8. Request and KMS charges (COST-AWS-048)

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
FILTER='{"Dimensions":{"Key":"SERVICE","Values":["Amazon Simple Storage Service","AWS Key Management Service"]}}'
if C=$(rd COST-AWS-048 aws_global ce get-cost-and-usage --time-period "Start=$PREV,End=$FIRST" --granularity MONTHLY \
     --metrics UnblendedCost --filter "$FILTER" --group-by Type=DIMENSION,Key=SERVICE Type=DIMENSION,Key=USAGE_TYPE); then
  printf '%s' "$C" | jq -c '[.ResultsByTime[]?.Groups[]? | {service: .Keys[0], usage_type: .Keys[1], usd: (.Metrics.UnblendedCost.Amount | tonumber)}
    | select(.usd >= 1)] | sort_by(-.usd) | .[:20]'
fi
if B=$(rd COST-AWS-048 aws_cli s3api list-buckets); then
  printf '%s' "$B" | jq -r '.Buckets[]?.Name' | while IFS= read -r b; do
    if E=$(aws_cli s3api get-bucket-encryption --bucket "$b" --output json 2>/dev/null); then
      printf '%s' "$E" | jq -r --arg b "$b" '.ServerSideEncryptionConfiguration.Rules[0]? // empty
        | select(.ApplyServerSideEncryptionByDefault.SSEAlgorithm == "aws:kms" and (.BucketKeyEnabled != true))
        | "COST-AWS-048 \($b): SSE-KMS without a bucket key; every request calls KMS"'
    else
      echo "COST-AWS-048 $b unknown: encryption read failed"
    fi
  done
fi
```

**Expected and what it means.** Request usage types (`Requests-Tier1`,
`Requests-Tier2`) and KMS request charges are measured. SSE-KMS without a bucket
key multiplies KMS calls. Small totals are a clean result: in the field requests
were $66 and KMS $24 a month, written down and dropped.

## 9. Forbidden commands

Never run: `ec2 delete-volume`, `ec2 modify-volume`, `ec2 delete-snapshot`,
`ec2 modify-snapshot-tier`, `ec2 deregister-image`, `backup start-backup-job`,
`backup delete-recovery-point`, `dlm create-lifecycle-policy`,
`s3api put-bucket-lifecycle-configuration`, `s3api put-bucket-versioning`,
`s3api put-bucket-encryption`, `s3api abort-multipart-upload`,
`s3api delete-object`, `s3api delete-objects`, `s3 rm`,
`s3api put-bucket-intelligent-tiering-configuration`,
`s3control put-storage-lens-configuration`, `s3api put-bucket-inventory-configuration`.
Never read object contents (`s3api get-object`, `s3 cp`): sizes and counts only.
