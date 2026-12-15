#!/bin/sh
# COST-AWS-059/060 on a stub AWS: the export block finds CUR 2.0 and FOCUS exports, reads
# only partition names from the bucket, prefers the export over Cost Explorer, reads split
# cost allocation data from the table configuration, and says `unknown` when a list is
# denied instead of "no export". It never queries or downloads the data.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
fail() { echo "FAIL: $1"; exit 1; }
mkdir -p "$W/bin" "$W/home"
awk '/^## 9\. Cost and usage exports/{s=1} s && /^```bash$/{b=1; next} b && /^```$/{exit} b{print}' \
  "$ROOT/skills/audit-cost/references/aws-cost-billing.md" > "$W/block.sh"
grep -q "bcm-data-exports list-exports" "$W/block.sh" || fail "block does not list exports"
NOW=$(date -u +%Y-%m)
cat > "$W/bin/aws" <<'STUB'
#!/bin/sh
printf 'aws %s\n' "$*" >> "$LOG"
case " $* " in
  *' sts get-caller-identity '*) echo '{"Account":"SENTINEL-ACCOUNT","Arn":"test-principal"}' ;;
  *' list-exports '*)
    [ "${MODE}" = denied ] && exit 254
    [ "${MODE}" = none ] && { echo '{"Exports":[]}'; exit 0; }
    [ "${MODE}" = gebad ] && { echo '{"Exports":[{"ExportArn":"arn:stub:export/cur","ExportName":"cur-two"}]}'; exit 0; }
    [ "${MODE}" = twocur ] && { echo '{"Exports":[{"ExportArn":"arn:stub:export/curold","ExportName":"cur-old"},{"ExportArn":"arn:stub:export/cur","ExportName":"cur-two"}]}'; exit 0; }
    echo '{"Exports":[{"ExportArn":"arn:stub:export/cur","ExportName":"cur-two"},{"ExportArn":"arn:stub:export/focus","ExportName":"focus-one"}]}' ;;
  *' get-export '*'arn:stub:export/cur'*)
    [ "${MODE}" = gefail ] && exit 254
    # An object the read accepts, but whose definition the block cannot parse.
    [ "${MODE}" = gebad ] && { echo '{"Export":{"Name":"cur-two","DataQuery":{"QueryStatement":5}}}'; exit 0; }
    split=TRUE; case "${MODE}" in nosplit|noeks) split=FALSE ;; esac
    name=cur-two; pfx=cur/; case " $* " in *'export/curold '*) name=cur-old; pfx=old/ ;; esac
    jq -cn --arg s "$split" --arg n "$name" --arg p "$pfx" '{Export:{Name:$n,DataQuery:{QueryStatement:"SELECT line_item_resource_id, split_line_item_split_cost FROM COST_AND_USAGE_REPORT",
      TableConfigurations:{COST_AND_USAGE_REPORT:{TIME_GRANULARITY:"DAILY",INCLUDE_RESOURCES:"TRUE",INCLUDE_SPLIT_COST_ALLOCATION_DATA:$s}}},
      DestinationConfigurations:{S3Destination:{S3Bucket:"stub-bucket",S3Prefix:$p,S3Region:"REGION-S3",S3OutputConfigurations:{Format:"PARQUET",Overwrite:"OVERWRITE_REPORT",OutputType:"CUSTOM",Compression:"PARQUET"}}},
      RefreshCadence:{Frequency:"SYNCHRONOUS"}},ExportStatus:{StatusCode:"HEALTHY",LastRefreshedAt:"stub-time"}}' ;;
  *' get-export '*'arn:stub:export/focus'*)
    echo '{"Export":{"Name":"focus-one","DataQuery":{"QueryStatement":"SELECT BilledCost, EffectiveCost, ResourceId FROM FOCUS_1_0_AWS"},"DestinationConfigurations":{"S3Destination":{"S3Bucket":"stub-bucket","S3Prefix":"","S3Region":"REGION-S3","S3OutputConfigurations":{"Format":"PARQUET","Overwrite":"OVERWRITE_REPORT","OutputType":"CUSTOM","Compression":"PARQUET"}}}},"ExportStatus":{"StatusCode":"UNHEALTHY","StatusReason":"INSUFFICIENT_PERMISSION"}}' ;;
  *' list-objects-v2 '*)
    case " $* " in *'--prefix cur/cur-two/data/ '*)
      printf '{"CommonPrefixes":[{"Prefix":"cur/cur-two/data/BILLING_PERIOD=2001-01/"},{"Prefix":"cur/cur-two/data/BILLING_PERIOD=%s/"}]}\n' "$NOW" ;;
      *'--prefix old/cur-old/data/ '*) echo '{"CommonPrefixes":[{"Prefix":"old/cur-old/data/BILLING_PERIOD=2001-01/"}]}' ;;
      *) [ "${MODE}" = focusnone ] && { echo '{"CommonPrefixes":[{"Prefix":"focus-one/data/metadata/"}]}'; exit 0; }
         echo '{"CommonPrefixes":[{"Prefix":"focus-one/data/BILLING_PERIOD=2001-01/"}]}' ;; esac ;;
  *' describe-report-definitions '*) echo '{"ReportDefinitions":[]}' ;;
  *' list-clusters '*) [ "${MODE}" = noeks ] && { echo '{"clusters":[]}'; exit 0; }; echo '{"clusters":["stub-cluster"]}' ;;
  *) echo '{}' ;;
esac
STUB
chmod +x "$W/bin/aws"
printf 'aws:\n  profile: SENTINEL-PROFILE\n  region: REGION-ONE\n' > "$W/cfg.yaml"
run() { (cd "$W" && MODE="$1" NOW="$NOW" LOG="$W/log" HOME="$W/home" PATH="$W/bin:$PATH" CLAUDE_PLUGIN_ROOT="$ROOT" SCOUTFLO_CONFIG="$W/cfg.yaml" sh "$W/block.sh" 2>&1); }

: > "$W/log"; OUT=$(run both) || fail "block failed: $OUT"
printf '%s\n' "$OUT" | grep -q "COST-AWS-059 preferred source: CUR 2.0 export cur-two with resource IDs, DAILY rows, latest partition $NOW, current: yes" \
  || fail "CUR 2.0 export not preferred: $OUT"
printf '%s\n' "$OUT" | grep -q "COST-AWS-059 export focus-one is UNHEALTHY (INSUFFICIENT_PERMISSION)" || fail "unhealthy export not named: $OUT"
printf '%s\n' "$OUT" | grep -q "COST-AWS-059 export focus-one is behind" || fail "stale FOCUS partition not named: $OUT"
printf '%s\n' "$OUT" | grep -q "COST-AWS-059 limit: Cost Explorer" && fail "limit line printed although an export is preferred"
printf '%s\n' "$OUT" | grep -q "COST-AWS-060 split cost allocation data is configured in export cur-two; confirm" || fail "split data not read from table configuration: $OUT"
grep -q -- '--prefix cur/cur-two/data/ --delimiter /' "$W/log" || fail "partition listing used the wrong prefix"
grep 'list-objects-v2' "$W/log" | grep -q -- '--region REGION-S3' || fail "bucket listing not sent to the bucket region"
grep 'list-exports\|get-export\|describe-report-definitions' "$W/log" | grep -v -q -- '--region us-east-1' && fail "export API called outside us-east-1"
awk '/^aws / && $0 !~ /--profile SENTINEL-PROFILE/ {bad=1} END{exit bad}' "$W/log" || fail "AWS call without the configured profile"
grep -Eq 'get-object|athena|create-export|update-export|delete-export|put-report-definition| s3 cp' "$W/log" && fail "block wrote or downloaded data"

: > "$W/log"; OUT=$(run nosplit) || fail "block failed: $OUT"
printf '%s\n' "$OUT" | grep -q "COST-AWS-060 split cost allocation data is not in any visible export (EKS clusters in REGION-ONE: 1)" \
  || fail "missing split data not reported as a recommendation: $OUT"

: > "$W/log"; OUT=$(run none) || fail "block failed: $OUT"
printf '%s\n' "$OUT" | grep -q "COST-AWS-059 no CUR 2.0, FOCUS or legacy CUR export visible from this account: Cost Explorer stays the source" \
  || fail "no-export fallback missing: $OUT"
printf '%s\n' "$OUT" | grep -q "COST-AWS-059 limit: Cost Explorer gives resource-level cost for the last 14 days only" || fail "Cost Explorer limit line missing: $OUT"

: > "$W/log"; OUT=$(run denied) || fail "block failed: $OUT"
printf '%s\n' "$OUT" | grep -q "COST-AWS-059 unknown: Data Exports could not be read" || fail "denied list not unknown: $OUT"
printf '%s\n' "$OUT" | grep -q "COST-AWS-059 no CUR 2.0" && fail "denied list read as no export"
# A listed export that get-export cannot read is unknown, never "no export, create one".
: > "$W/log"; OUT=$(run gefail) || fail "block failed: $OUT"
printf '%s\n' "$OUT" | grep -q "COST-AWS-059 unknown: 1 export(s) listed (cur-two) but not readable (grant bcm-data-exports:GetExport)" \
  || fail "unreadable export not reported unknown: $OUT"
printf '%s\n' "$OUT" | grep -q "COST-AWS-060 unknown: 1 listed export(s) could not be read" || fail "060 not unknown on unreadable export: $OUT"
printf '%s\n' "$OUT" | grep -qi "recommend a CUR 2.0 export\|recommend the opt-in" && fail "recommended an export although one exists but is unreadable: $OUT"

# A definition get-export returns but the block cannot parse is counted, never "no export, create one".
: > "$W/log"; OUT=$(run gebad) || fail "block failed: $OUT"
printf '%s\n' "$OUT" | grep -q "COST-AWS-059 unknown: 1 export(s) returned an unreadable definition (cur-two)" \
  || fail "unparseable export definition not reported unknown: $OUT"
printf '%s\n' "$OUT" | grep -q "COST-AWS-060 unknown: 1 listed export(s) could not be read" || fail "060 not unknown on unparseable export: $OUT"
printf '%s\n' "$OUT" | grep -qi "no CUR 2.0, FOCUS or legacy CUR export\|recommend a CUR 2.0 export\|recommend the opt-in" \
  && fail "an unparseable export led to 'no export, create one': $OUT"

# A current export is preferred over a stale one listed first.
: > "$W/log"; OUT=$(run twocur) || fail "block failed: $OUT"
printf '%s\n' "$OUT" | grep -q "COST-AWS-059 preferred source: CUR 2.0 export cur-two .*current: yes" || fail "stale export preferred over current: $OUT"
printf '%s\n' "$OUT" | grep -q "COST-AWS-059 export cur-old is behind" || fail "stale export not named: $OUT"

# No dated partition is unknown, not behind.
: > "$W/log"; OUT=$(run focusnone) || fail "block failed: $OUT"
printf '%s\n' "$OUT" | grep -q "COST-AWS-059 export focus-one is behind" && fail "undated FOCUS partition called behind: $OUT"
printf '%s\n' "$OUT" | grep -q "COST-AWS-059 export focus-one: no BILLING_PERIOD=YYYY-MM partition found under focus-one/data/; the partition layout could not be read" \
  || fail "undated partition not reported unknown: $OUT"

# No cluster in the configured region is not "not applicable": the opt-in is account-level.
: > "$W/log"; OUT=$(run noeks) || fail "block failed: $OUT"
printf '%s\n' "$OUT" | grep -q "not applicable" && fail "060 says not applicable for a region with no cluster: $OUT"
printf '%s\n' "$OUT" | grep -q "COST-AWS-060 no EKS cluster seen in REGION-ONE; clusters in other regions are not checked.*if the account runs EKS in another region" \
  || fail "060 region scope not stated: $OUT"
echo "PASS: COST-AWS-059/060 detect exports read-only, prefer them, and keep a denied read unknown"
