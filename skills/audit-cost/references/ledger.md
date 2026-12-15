# The savings ledger in a run: promised against realised

The ledger records each recommendation we counted, what we promised, what the
owner did, what a live read shows and what the bill shows since. Its schema and
rules are in [savings-ledger.md](../../../report-standard/savings-ledger.md)
(`scoutflo-cost-ledger/v1`). This page is how a run uses it.

Three tools do the work, all in `report-standard/`:

- `ledger-update.sh sync <run_dir> <ledger_file>` adds this run's counted rows,
  writes `ledger-worklist.json` and `sheets/ledger.csv` in the run folder.
- `ledger-update.sh event <ledger_file> <key> <type> [--on DATE] [--run DATE] [--by TEXT] [--live TEXT] [--note TEXT] [--successor KEY]`
  records one thing that happened.
- `ledger-update.sh realise <ledger_file> <key> <monthly_usd> <method> <from YYYY-MM> <to YYYY-MM> [--note TEXT] [--run DATE]`
  records what the bill shows, only for a `verified` entry.
- `check-ledger.sh <ledger_file> [--previous <older copy>] [--findings <findings.json>]`
  refuses a ledger that lost an entry or an event, changed a promise, or
  realised a saving with no live read.

None of them reads a cloud. They write only the ledger file and the run folder.

## Where the ledger lives

Beside the dated runs, never inside one:
`$(dirname "$OUT")/savings-ledger.json`, that is `cost/savings-ledger.json`, or
`cost/<target>/savings-ledger.json` when `SCOUTFLO_TARGET` selects a target.
`SCOUTFLO_LEDGER_FILE` (an absolute path) overrides it. Scheduled CI runs need the
override, because the runner's workspace is gone after the run
(see `/scoutflo:schedule-audits`). There is no default persisted location and no
`toolkit.yaml` key: the customer chooses where it is kept. Keep one ledger file per
target: a run refuses a ledger that belongs to another target, so with several
targets either leave `SCOUTFLO_LEDGER_FILE` unset (each target's ledger sits in
its own `cost/<label>/`) or set it per target run, for example
`savings-ledger-<label>.json`.

## Step by step

1. **Sync, after the findings pass `check-cost.sh`.** The Phase 4 block in the
   skill does this. It first keeps a copy of the ledger as it was before this run
   (`$OUT/ledger-previous.json`, kept on a re-run of the same day), then runs
   `sync`. A counted row from a 0.1.262 or later run carries `resource_ids[]`; a
   row from an older run prints `LEDGER-SKIP <id>: no resource_ids` and is not
   added. Sync never deletes anything.

2. **Work the worklist with live reads.** `$OUT/ledger-worklist.json` lists the
   entries this run must look at: open entries no longer in this run's findings
   (`not in this run: check live`), applied entries with no live read yet
   (`applied, not verified`), and verified or realised entries this run lists
   again (`listed again after verified: check live for a revert`; the saving keeps
   counting until a live read records `reverted`). Status only moves forward:
   `applied` is recorded once, and after `reverted` the next move is `applied`. For each one, run the read-only read of that
   area's own reference (the same `describe`/`list`/`get` that found it) on the
   entry's `resource_ids`, and record what you saw:

   | What the live read shows | Record | Example |
   | --- | --- | --- |
   | The resource is gone, resized or moved as recommended | `event <key> verified --live "<what the read printed>"` | `--live "describe-volumes: vol-synthetic-1 not found"` |
   | The owner or tracker says done, the live read shows it unchanged | Nothing new beyond `applied` (`--by "tracker"`); it stays `applied` and comes back next run | "marked done, still present" in the report |
   | The owner or tracker says done, no read possible (denied, out of scope) | `applied` only, with `--note` naming the missing read | it never becomes `verified` by trust |
   | The resource is gone for another reason (a migration, a shutdown) | `event <key> gone --live "..." --note "<reason>"` | never counted as a saving |
   | Verified earlier, now undone | `event <key> reverted --live "..."` | |
   | A newer finding on the same resource replaces it | `event <key> superseded --successor <new key>` | |
   | The owner decided against it | `event <key> rejected --by "<owner>" --note "<reason>"` | |

   The `--live` text is what the read printed, quoted, not a summary of it. Words
   from the customer or their tracker are `applied` with `--by`; only a live read
   makes an entry `verified`. `ledger-update.sh` refuses `verified` without
   `--live`.

3. **Measure what the bill shows, for each verified entry** with at least one full
   month since the change. `measured_from` is the first full month after the
   change; `measured_to` the last full month read. In this order:

   - **`resource-line`** (`confidence: measured`): when the run imported a CUR 2.0
     or FOCUS per-resource file (`sheets/cur-resource-cost.csv`, COST-AWS-059)
     for the months before and after. Block 1 below.
   - **`usage-type`** (`confidence: attributed`): Cost Explorer for the entry's
     service and usage types, before against after, with every other change in
     that service printed beside it. Block 2 below.
   - **`rate-times-hours`** (`confidence: estimated`): the price-list rate
     difference times the hours run since the change, when no bill line separates
     it. Write the rate, its read date and the hours in `--note`.

   Then `ledger-update.sh realise <ledger> <key> <monthly_usd> <method> <from> <to> --note "..."`.
   `<from>` must be a month after the month of the verification and `<to>` a month
   before the current one: only full months after the change are measured.
   A figure that a read could not produce is not recorded: an entry stays
   `verified` until a month can be measured. A saving behind a commitment stays
   `verified` with the note "cash moves when the commitment ends".

4. **Check the ledger.** The Phase 4 block runs
   `check-ledger.sh <ledger> --previous "$OUT/ledger-previous.json" --findings "$OUT/findings.json"`.
   After working the worklist, run the Phase 4 block again so the sheet and the
   check see the new events. A `LEDGER-FAIL` line means the ledger view is not
   shown: the block removes `sheets/ledger.csv` and prints why.

5. **Report promised against realised.** The table from `sheets/ledger.csv` and
   three totals: promised (realistic) for the entries still open, realised to date
   by confidence, and the bill change over the same months with its other causes
   named. The bill change is never presented as the sum of realised savings, and
   `applied` is never shown as saved.

## Block 1: resource-line from an imported CUR or FOCUS file (local, no cloud read)

Reads only local CSV files the operator imported in earlier runs with the header
`billing_period,account_id,product_code,resource_id,unblended_usd,amortized_usd`
(FOCUS adds `invoice_issuer`). A month counts as read only if some file has rows
for that `billing_period`; in a read month, a resource with no row cost nothing
(it was deleted or stopped). A month no file covers is `unknown`, never zero. An
empty cost cell is `unknown` for that month.

```bash
set -eu
LEDGER_RESOURCE_IDS="${LEDGER_RESOURCE_IDS:-}"   # the entry's resource_ids, space-separated
LEDGER_FROM="${LEDGER_FROM:-}"                   # first full month after the change, YYYY-MM
LEDGER_TO="${LEDGER_TO:-}"                       # last full month to measure, YYYY-MM
LEDGER_CUR_FILES="${LEDGER_CUR_FILES:-}"         # imported cur-resource-cost.csv files, space-separated
[ -n "$LEDGER_RESOURCE_IDS" ] && [ -n "$LEDGER_CUR_FILES" ] || { echo "set LEDGER_RESOURCE_IDS and LEDGER_CUR_FILES"; exit 1; }
for m in "$LEDGER_FROM" "$LEDGER_TO"; do
  case "$m" in [0-9][0-9][0-9][0-9]-[0-1][0-9]) ;; *) echo "LEDGER_FROM and LEDGER_TO must be YYYY-MM"; exit 1;; esac
done
mi() { _y=${1%-*}; _m=${1#*-}; echo $(( _y * 12 + ${_m#0} - 1 )); }
mn() { printf '%04d-%02d' $(( $1 / 12 )) $(( $1 % 12 + 1 )); }
F=$(mi "$LEDGER_FROM"); T=$(mi "$LEDGER_TO")
[ "$T" -ge "$F" ] || { echo "LEDGER_TO is before LEDGER_FROM"; exit 1; }
N=$(( T - F + 1 ))
AFTER=""; BEFORE=""; i=0
while [ "$i" -lt "$N" ]; do AFTER="$AFTER $(mn $(( F + i )))"; BEFORE="$BEFORE $(mn $(( F - N + i )))"; i=$(( i + 1 )); done
for f in $LEDGER_CUR_FILES; do
  head -1 "$f" | grep -Eq '^billing_period,account_id,product_code,resource_id,unblended_usd,amortized_usd(,invoice_issuer)?$' \
    || { echo "resource-line unknown: $f is missing or has another header; not used"; exit 0; }
done
# shellcheck disable=SC2086
awk -F, -v ids="$LEDGER_RESOURCE_IDS" -v before="$BEFORE" -v after="$AFTER" '
  BEGIN { n = split(ids, I, " "); for (k = 1; k <= n; k++) want[I[k]] = 1 }
  FNR == 1 { next }
  { seen[$1] = 1 }
  ($4 in want) { if ($6 == "") bad[$1] = 1; else cost[$1] += $6 }
  function span(list, label,   m, k, M, s, miss) {
    s = 0; miss = ""; k = split(list, M, " ")
    for (m = 1; m <= k; m++) {
      if (!(M[m] in seen) || (M[m] in bad)) miss = miss " " M[m]
      else s += cost[M[m]]
    }
    if (miss != "") { printf "resource-line %s: unknown (months not read:%s)\n", label, miss; unk = 1; return 0 }
    printf "resource-line %s: %.2f USD/month amortised (average of %d months)\n", label, s / k, k
    return s / k
  }
  END {
    b = span(before, "before"); a = span(after, "after")
    if (unk) { print "resource-line delta: unknown; do not realise from this block"; exit 0 }
    printf "resource-line delta: %.2f USD/month lower (before minus after)\n", b - a
    if (b - a <= 0) print "no reduction on these resources; nothing to realise"
  }' $LEDGER_CUR_FILES
```

Expected output: `before` and `after` monthly averages and one delta line; pass a
positive delta to `realise ... resource-line <from> <to>`. Any month not read
prints `unknown` and no delta.

## Block 2: Cost Explorer usage-type delta (billed read)

Cost Explorer bills USD 0.01 for each API request on the primary billing view
(https://aws.amazon.com/aws-cost-management/aws-cost-explorer/pricing/, read
2026-12-15). This block makes two requests per entry. It reads
`ce get-cost-and-usage` with `MONTHLY` granularity for the measured months and
the same number of months just before the change, filtered to the entry's
service and grouped by `SERVICE` and `USAGE_TYPE` (up to two groups per request;
`USAGE_TYPE` is a valid grouping dimension, and the end date is exclusive:
https://docs.aws.amazon.com/aws-cost-management/latest/APIReference/API_GetCostAndUsage.html,
read 2026-12-15). It prints before and after for the target usage types, then
every other usage type in that service that moved, so the reader sees growth and
new workloads beside the change. A failed or paged read prints `unknown` and
never a zero delta. The figure is `usage-type`, `confidence: attributed`: the
usage type carries every resource of that kind, not only this one.

Inputs: `LEDGER_SERVICE` (the Cost Explorer service name, for example
`Amazon Elastic Compute Cloud - Compute`), `LEDGER_USAGE_TYPES` (the usage
types the change moved, space-separated), `LEDGER_FROM`, `LEDGER_TO` (completed
months, `YYYY-MM`), and optionally `LEDGER_METRIC` (default `UnblendedCost`; use
`NetAmortizedCost` where commitments cover the usage).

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
# Cost Explorer answers only in us-east-1.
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
LEDGER_SERVICE="${LEDGER_SERVICE:-}"; LEDGER_USAGE_TYPES="${LEDGER_USAGE_TYPES:-}"
LEDGER_FROM="${LEDGER_FROM:-}"; LEDGER_TO="${LEDGER_TO:-}"; LEDGER_METRIC="${LEDGER_METRIC:-UnblendedCost}"
[ -n "$LEDGER_SERVICE" ] && [ -n "$LEDGER_USAGE_TYPES" ] || { echo "set LEDGER_SERVICE and LEDGER_USAGE_TYPES"; exit 1; }
for m in "$LEDGER_FROM" "$LEDGER_TO"; do
  case "$m" in [0-9][0-9][0-9][0-9]-[0-1][0-9]) ;; *) echo "LEDGER_FROM and LEDGER_TO must be YYYY-MM"; exit 1;; esac
done
case "$LEDGER_METRIC" in UnblendedCost|NetUnblendedCost|AmortizedCost|NetAmortizedCost) ;; *) echo "LEDGER_METRIC must be a cost metric"; exit 1;; esac
mi() { _y=${1%-*}; _m=${1#*-}; echo $(( _y * 12 + ${_m#0} - 1 )); }
ms() { printf '%04d-%02d-01' $(( $1 / 12 )) $(( $1 % 12 + 1 )); }
F=$(mi "$LEDGER_FROM"); T=$(mi "$LEDGER_TO"); NOW=$(mi "$(date -u +%Y-%m)")
[ "$T" -ge "$F" ] || { echo "LEDGER_TO is before LEDGER_FROM"; exit 1; }
[ "$T" -lt "$NOW" ] || { echo "LEDGER_TO must be a completed month; the current month is still moving"; exit 1; }
N=$(( T - F + 1 ))
A_START=$(ms "$F"); A_END=$(ms $(( T + 1 ))); B_START=$(ms $(( F - N ))); B_END="$A_START"
FILTER=$(jq -nc --arg s "$LEDGER_SERVICE" '{Dimensions: {Key: "SERVICE", Values: [$s]}}')
echo "Cost Explorer: 2 requests, about USD 0.02 (billed per request)"
B=""; A=""
B=$(rd LEDGER-CE aws_global ce get-cost-and-usage --time-period "Start=$B_START,End=$B_END" \
     --granularity MONTHLY --metrics "$LEDGER_METRIC" --filter "$FILTER" \
     --group-by Type=DIMENSION,Key=SERVICE Type=DIMENSION,Key=USAGE_TYPE) || B=""
A=$(rd LEDGER-CE aws_global ce get-cost-and-usage --time-period "Start=$A_START,End=$A_END" \
     --granularity MONTHLY --metrics "$LEDGER_METRIC" --filter "$FILTER" \
     --group-by Type=DIMENSION,Key=SERVICE Type=DIMENSION,Key=USAGE_TYPE) || A=""
PAGED=no
for r in "$B" "$A"; do
  [ -z "$r" ] || printf '%s' "$r" | jq -e '(.NextPageToken // "") == ""' >/dev/null || PAGED=yes
done
if [ -z "$B" ] || [ -z "$A" ]; then
  echo "LEDGER-CE $LEDGER_SERVICE $LEDGER_FROM..$LEDGER_TO: delta unknown (Cost Explorer read failed); do not realise from this block"
elif [ "$PAGED" = yes ]; then
  echo "LEDGER-CE $LEDGER_SERVICE $LEDGER_FROM..$LEDGER_TO: delta unknown (more than one page of usage types); do not realise from this block"
else
  jq -rn --argjson b "$B" --argjson a "$A" --argjson n "$N" --arg metric "$LEDGER_METRIC" \
        --arg targets "$LEDGER_USAGE_TYPES" --arg span "$B_START..$B_END vs $A_START..$A_END (end exclusive)" '
    def avg(r): [r.ResultsByTime[]?.Groups[]? | {k: .Keys[1], v: (.Metrics[$metric].Amount | tonumber)}]
                | group_by(.k) | map({key: .[0].k, value: ((map(.v) | add) / $n)}) | from_entries;
    def r2: (. * 100 | round) / 100;
    (avg($b)) as $B | (avg($a)) as $A | ($targets | split(" ") | map(select(. != ""))) as $T
    | ([$B, $A] | map(keys) | add | unique) as $all
    | "span: \($span), metric \($metric), monthly averages over \($n) month(s)",
      (if [$a.ResultsByTime[]?.Estimated] | any then "after span includes estimated figures; re-read once the months close" else empty end),
      ($T[] as $u | if ($B[$u] == null and $A[$u] == null)
         then "TARGET \($u): not billed in either span"
         else "TARGET \($u): before \(($B[$u] // 0) | r2) after \(($A[$u] // 0) | r2) change \((($A[$u] // 0) - ($B[$u] // 0)) | r2) USD/month" end),
      ([$T[] | ($B[.] // 0) - ($A[.] // 0)] | add // 0 | r2) as $d
      | "TARGET total: \($d) USD/month lower (before minus after)\(if $d <= 0 then "; not a reduction, nothing to realise" else "; usage-type, attributed" end)",
      ($all - $T | map({u: ., d: (($A[.] // 0) - ($B[.] // 0))}) | map(select((.d | fabs) >= 0.01))
        | sort_by(-(.d | fabs)) | .[] | "OTHER \(.u): change \(.d | r2) USD/month"),
      "service total: before \([$B[]] | add // 0 | r2) after \([$A[]] | add // 0 | r2) USD/month; this is the bill change, not the saving"'
fi
```

Expected output: one `TARGET` line per usage type, a `TARGET total`, an `OTHER`
line for every other usage type in the service that moved by a cent or more, and
the service total before and after. Pass a positive `TARGET total` to
`realise <ledger> <key> <total> usage-type <from> <to> --note "<the OTHER lines that matter>"`.
`unknown` means nothing is recorded this run.

IAM: `ce:GetCostAndUsage` (already in the read package) and
`sts:GetCallerIdentity`.

## GCP and Azure

**GCP.** The per-resource figure comes from the Cloud Billing detailed
(resource-level) export in BigQuery (COST-GCP-023, COST-GCP-042). A BigQuery
query runs a job in the customer's project, so it is a customer-run step: the
operator gives the customer a query that sums `cost` plus unnested `credits` by
`resource.global_name` and `invoice.month` for the entry's resources, over the
months before and after, and imports the result. With it, record
`resource-line`; with only the standard export, sum by `sku.description` for the
service (`usage-type`, attributed). No new block: the existing billing-export
section names the tables.

**Azure.** The per-resource figure comes from a Cost Management export (actual
or amortised, FOCUS where available; COST-AZ-027). The customer runs or schedules
the export; the operator imports the rows for the entry's resource IDs over the
months before and after and records `resource-line`. Without an export, the
Cost Management Query API grouped by `ResourceId` for the months before and after
is the same read the run already uses; record it as `resource-line` only when it
returns the entry's resource IDs, otherwise by meter (`usage-type`, attributed).
No new block.
