# audit-cost (SigNoz): Deep Per-Signal Cost Check Catalog

Runnable, read-only checks for the SigNoz provider phase of [audit-cost](../SKILL.md). This is the deep, per-signal/per-metric cost audit — it queries SigNoz's **own ingestion Cost Meter and metrics store live** (which signal, which metric, which environment is driving spend), not a re-aggregation of the reliability audit. It complements the cardinality *health* check `SIG-070` in [audit-signoz](../../audit-signoz/references/signoz-checks.md#6c-metric-cardinality-health-sig-070) by turning the same reads into a ranked cost view. Every finding carries `area: cost-optimization`; nothing here enters a 0–100 score. Money is **ranked**, never scored (the standard's perverse-incentive rule).

## 1. The one hard rule

`estimated_monthly_savings_usd` appears on a finding only when the number is copied **verbatim** from a provider-native recommendation API. **SigNoz has no savings-recommendation API** — its Cost Meter (`signoz.meter.*` metrics, `source: "meter"`) and metrics store return what you are *currently ingesting* (bytes for logs/traces, samples for metrics), not what you would *save* by trimming. So for SigNoz:

- No SigNoz finding ever carries `estimated_monthly_savings_usd`. The savings from merging high-cardinality series, trimming histogram buckets, or capping a non-prod environment is **not** a number SigNoz computes; recomputing it from an ingest volume against a price list is exactly the fabrication this rule forbids.
- SigNoz does **not** publish a per-signal dollar cost either (billing is plan/tier dependent and, for self-hosted, is your own infra). So `estimated_monthly_cost_usd` is also `null` here. What is real and reportable is the **ingest volume** (the billable dimension: GB for logs/traces, samples for metrics) as a **presence fact**, plus which signal/metric/env drives it.
- Orientation only, never emitted as a finding number: SigNoz Cloud lists traces/logs at roughly **$0.30/GB** and metrics at roughly **$0.10 per million samples**. Use these solely to decide *which signal to name as the driver* (weight the volumes); never multiply them into a savings or cost figure on a finding.

### Wrong vs right

- ❌ `COST-SIG-001: logs ingest 812 GB/7d ⇒ ~$243/mo, save ~$120/mo by dropping debug logs.` (fabricated dollars + fabricated savings)
- ✅ `COST-SIG-001: logs are the top ingest driver at 812 GB over 7d (Cost Meter signoz.meter.* source=meter, hourly sum, partial buckets excluded); metrics 41M samples, traces 96 GB. Reported as ingest volume (the billable dimension); no SigNoz-native dollar figure, so estimated_monthly_savings_usd and estimated_monthly_cost_usd are null.`

## 2. Check catalog

| ID | Driver | What it names | Native $? |
| --- | --- | --- | --- |
| COST-SIG-001 | Per-signal ingest volume | The signal (logs / traces / metrics) driving ingest, by billable dimension over a trailing 7d window | no (volume presence fact) |
| COST-SIG-002 | Top metrics by samples | The individual metrics burning the most samples; histogram `*.bucket` families called out (one sample per boundary per scrape) | no (sample count) |
| COST-SIG-003 | Non-prod ingest share | A non-production environment (`staging`/`dev`/`test`/`qa`/`sandbox`/`preview`/`uat`) exceeding a share threshold of total ingest — cap it before touching prod signals | no (share %) |
| COST-SIG-004 | High-cardinality label contributors | Labels inflating series count (cross-reference to `SIG-070`); the fix that cuts cost is `metricstransform aggregate_labels` (merge series), never `delete_key` | no (series count) |

## 3. Doctor-gate dependency

The SigNoz cost phase runs only when the `signoz` block is configured and reachable per [audit-signoz's doctor gate](../../audit-signoz/references/signoz-checks.md#1-conventions) (host/org/token, or the ClickHouse read user). If the Cost Meter is not queryable (older self-hosted builds may not expose `signoz.meter.*`), COST-SIG-001/003 are recorded `excluded` with that reason and the run falls back to the metrics-store reads (COST-SIG-002/004) — never a `$0`/`0 GB` line, which would falsely read as "nothing to trim". A 401/403 on the query API excludes the whole SigNoz cost phase with the status as evidence.

## 4. Conventions (all sections)

- Every command is a read: `POST /api/v3/query_range` (the documented read-by-POST query envelope), `GET /api/v1/*`, or a `SELECT` against the ClickHouse metrics store. The forbidden list in §7 names what is never run.
- All findings: `area: cost-optimization`, `estimated_monthly_savings_usd: null`, `estimated_monthly_cost_usd: null`.
- Volume is the evidence: quote the raw count and its dimension (GB / samples / series / %), the window, and the exact query. Rank by the billable dimension, orientation-weighted, but emit no derived money.
- **Exclude `partial: true` buckets** from every Cost Meter sum — a partial (still-filling) hourly bucket under-reports and would skew the driver ranking.

## 5. Per-signal ingest driver — the Cost Meter (COST-SIG-001, COST-SIG-003)

The Cost Meter is the source of truth for what is actually being ingested. Query it via the builder-query envelope with `source: "meter"` (NOT the regular metrics query path) over a rolling 7-day window, hourly buckets summed.

```bash
set -eu
# Target and token come from toolkit.yaml: signoz.url and signoz.api_key_env (as in audit-signoz).
CFG="${SCOUTFLO_CONFIG:-}"; [ -n "$CFG" ] || for _c in "./.scoutflo/toolkit.yaml" "$(cat "$HOME/.scoutflo/active-config" 2>/dev/null || true)" "$HOME/.scoutflo/toolkit.yaml"; do [ -f "$_c" ] && { CFG="$_c"; break; }; done; [ -n "$CFG" ] || CFG="$HOME/.scoutflo/toolkit.yaml"
SCOUTFLO_ENV="${SCOUTFLO_ENV_FILE:-}"; [ -n "$SCOUTFLO_ENV" ] || { if [ -f "./.scoutflo/env" ]; then SCOUTFLO_ENV="./.scoutflo/env"; else SCOUTFLO_ENV="$HOME/.scoutflo/env"; fi; }
[ -f "$SCOUTFLO_ENV" ] && . "$SCOUTFLO_ENV" || true
TT="${CLAUDE_PLUGIN_ROOT:-.}/report-standard/toolkit-targets.sh"; SIG_IDX=0
if [ "$(sh "$TT" "$CFG" signoz kind)" = seq ]; then
  SIG_IDX=""; _i=0
  while [ "$_i" -lt "$(sh "$TT" "$CFG" signoz count)" ]; do [ "$(sh "$TT" "$CFG" signoz label "$_i")" = "${SCOUTFLO_TARGET:-}" ] && { SIG_IDX=$_i; break; }; _i=$((_i+1)); done
  [ -n "$SIG_IDX" ] || { echo "SCOUTFLO_TARGET=${SCOUTFLO_TARGET:-} matches no signoz target in $CFG; labels: $(sh "$TT" "$CFG" signoz labels | tr '\n' ' ')"; exit 1; }
fi
SIG_URL=$(sh "$TT" "$CFG" signoz get "$SIG_IDX" url); SIG_URL="${SIG_URL%/}"
[ -n "$SIG_URL" ] || { echo "set signoz.url in $CFG"; exit 1; }
SIG_KEY_VAR=$(sh "$TT" "$CFG" signoz get "$SIG_IDX" api_key_env); SIG_KEY_VAR="${SIG_KEY_VAR:-SIGNOZ_API_KEY}"
SIGNOZ_API_KEY=$(printenv "$SIG_KEY_VAR" 2>/dev/null || true)
[ -n "$SIGNOZ_API_KEY" ] || { echo "COST-SIG excluded: ${SIG_KEY_VAR} (signoz.api_key_env) not set"; exit 0; }
# sig_query BODY: the read-only query API (POST is its documented verb; nothing is created).
sig_query() { curl -fsS --max-time 30 -H "SIGNOZ-API-KEY: ${SIGNOZ_API_KEY}" -H 'Content-Type: application/json' --data "$1" "${SIG_URL}/api/v3/query_range"; }
# COST-SIG-001 step 1: is the Cost Meter exposed, and what are its tables and columns? Read through
# the clickhouse_sql query type (confirmed on v0.138 in audit-signoz); the body shape is confirm-live.
END_MS=$(( $(date -u +%s) * 1000 )); START_MS=$(( END_MS - 7 * 86400 * 1000 ))
BODY=$(jq -n --argjson s "$START_MS" --argjson e "$END_MS" \
  --arg q "SELECT table, name, toUInt64(1) AS value FROM system.columns WHERE database = 'signoz_meter'" \
  '{start: $s, end: $e, step: 3600, compositeQuery: {queryType: "clickhouse_sql", panelType: "table", chQueries: {A: {query: $q, disabled: false}}}}')
R=$(sig_query "$BODY") || { echo "COST-SIG-001 unknown: query_range failed (401/403 excludes the SigNoz cost phase; record the status)"; exit 0; }
printf '%s' "$R" | jq -e '.status == "success" and (.data.result | type == "array")' >/dev/null 2>&1 \
  || { echo "COST-SIG-001 unknown: query_range answered but not with {status: success, data.result: [...]}"; exit 0; }
# Rows arrive as series labels or table rows depending on the build; a zero-row result has no series key.
COLS=$(printf '%s' "$R" | jq -r '.data.result[]? | ((.series? // [])[] | .labels), ((.table.rows? // [])[] | .data) | select(. != null) | "\(.table)\t\(.name)"' | sort -u)
if [ -z "$COLS" ]; then
  echo "COST-SIG-001 excluded: the Cost Meter (signoz_meter) is not exposed on this build; COST-SIG-003 excluded too; run COST-SIG-002/004"
else
  echo "COST-SIG-001 meter tables and columns (build the 7-day per-signal sum from these; exclude partial buckets):"
  printf '%s\n' "$COLS"
fi
```

Report the signal with the largest orientation-weighted volume as the driver (COST-SIG-001), quoting all three signals' raw volumes. For COST-SIG-003, group the same meter read by the environment resource attribute; if a non-prod environment (name in `staging|dev|test|qa|sandbox|preview|uat`) exceeds **40%** of total ingest, name it — the cheapest lever is an ingestion limit on that environment key, applied *before* any signal-level or cardinality change to prod.

## 6. Top metrics by samples + cardinality contributors (COST-SIG-002, COST-SIG-004)

Samples are the billable unit for metrics, so the ranking IS the cost driver — but it is a COUNT, never a dollar.

```bash
set -eu
# Target and token come from toolkit.yaml: signoz.url and signoz.api_key_env (as in audit-signoz).
CFG="${SCOUTFLO_CONFIG:-}"; [ -n "$CFG" ] || for _c in "./.scoutflo/toolkit.yaml" "$(cat "$HOME/.scoutflo/active-config" 2>/dev/null || true)" "$HOME/.scoutflo/toolkit.yaml"; do [ -f "$_c" ] && { CFG="$_c"; break; }; done; [ -n "$CFG" ] || CFG="$HOME/.scoutflo/toolkit.yaml"
SCOUTFLO_ENV="${SCOUTFLO_ENV_FILE:-}"; [ -n "$SCOUTFLO_ENV" ] || { if [ -f "./.scoutflo/env" ]; then SCOUTFLO_ENV="./.scoutflo/env"; else SCOUTFLO_ENV="$HOME/.scoutflo/env"; fi; }
[ -f "$SCOUTFLO_ENV" ] && . "$SCOUTFLO_ENV" || true
TT="${CLAUDE_PLUGIN_ROOT:-.}/report-standard/toolkit-targets.sh"; SIG_IDX=0
if [ "$(sh "$TT" "$CFG" signoz kind)" = seq ]; then
  SIG_IDX=""; _i=0
  while [ "$_i" -lt "$(sh "$TT" "$CFG" signoz count)" ]; do [ "$(sh "$TT" "$CFG" signoz label "$_i")" = "${SCOUTFLO_TARGET:-}" ] && { SIG_IDX=$_i; break; }; _i=$((_i+1)); done
  [ -n "$SIG_IDX" ] || { echo "SCOUTFLO_TARGET=${SCOUTFLO_TARGET:-} matches no signoz target in $CFG; labels: $(sh "$TT" "$CFG" signoz labels | tr '\n' ' ')"; exit 1; }
fi
SIG_URL=$(sh "$TT" "$CFG" signoz get "$SIG_IDX" url); SIG_URL="${SIG_URL%/}"
[ -n "$SIG_URL" ] || { echo "set signoz.url in $CFG"; exit 1; }
SIG_KEY_VAR=$(sh "$TT" "$CFG" signoz get "$SIG_IDX" api_key_env); SIG_KEY_VAR="${SIG_KEY_VAR:-SIGNOZ_API_KEY}"
SIGNOZ_API_KEY=$(printenv "$SIG_KEY_VAR" 2>/dev/null || true)
[ -n "$SIGNOZ_API_KEY" ] || { echo "COST-SIG excluded: ${SIG_KEY_VAR} (signoz.api_key_env) not set"; exit 0; }
# sig_query BODY: the read-only query API (POST is its documented verb; nothing is created).
sig_query() { curl -fsS --max-time 30 -H "SIGNOZ-API-KEY: ${SIGNOZ_API_KEY}" -H 'Content-Type: application/json' --data "$1" "${SIG_URL}/api/v3/query_range"; }
# COST-SIG-002: top metrics by ingested samples over 7 days, read from signoz_metrics.samples_v4
# (present on v0.138, see audit-signoz) through the clickhouse_sql query type. Column names are
# confirm-live, so check them first and run the count only when both exist.
END_MS=$(( $(date -u +%s) * 1000 )); START_MS=$(( END_MS - 7 * 86400 * 1000 ))
ch() {  # ch SQL: run one read SELECT; print the response, or return 1 when it is not {status: success, data.result: [...]}
  _b=$(jq -n --argjson s "$START_MS" --argjson e "$END_MS" --arg q "$1" \
    '{start: $s, end: $e, step: 3600, compositeQuery: {queryType: "clickhouse_sql", panelType: "table", chQueries: {A: {query: $q, disabled: false}}}}')
  _r=$(sig_query "$_b") || return 1
  printf '%s' "$_r" | jq -e '.status == "success" and (.data.result | type == "array")' >/dev/null 2>&1 || return 1
  printf '%s' "$_r"
}
# Rows arrive as series labels or table rows depending on the build; a zero-row result has no series key.
rows() { jq -c '.data.result[]? | ((.series? // [])[] | (.labels + {value: (.values[0].value // null)})), ((.table.rows? // [])[] | .data) | select(. != null)'; }
if C=$(ch "SELECT name, toUInt64(1) AS value FROM system.columns WHERE database = 'signoz_metrics' AND table = 'samples_v4' AND name IN ('metric_name', 'unix_milli')"); then
  N=$(printf '%s' "$C" | rows | jq -r '.name' | sort -u | wc -l | tr -d ' ')
  if [ "$N" = 2 ]; then
    if T=$(ch "SELECT metric_name, toUInt64(coalesce(count(), 0)) AS value FROM signoz_metrics.samples_v4 WHERE unix_milli >= ${START_MS} GROUP BY metric_name ORDER BY value DESC LIMIT 20"); then
      echo "COST-SIG-002 top metrics by samples over 7d (histogram *_bucket / *.bucket families are the usual drivers):"
      printf '%s' "$T" | rows | jq -r '"\(.metric_name)\t\(.value)"'
    else echo "COST-SIG-002 unknown: the samples count query failed"; fi
  else echo "COST-SIG-002 unknown: signoz_metrics.samples_v4 lacks metric_name/unix_milli on this build; resolve the columns from system.columns"; fi
else echo "COST-SIG-002 unknown: query_range failed or answered in an unexpected shape (401/403 excludes the SigNoz cost phase)"; fi
# COST-SIG-004 is not automated here: run audit-signoz SIG-070's label-cardinality read for the top
# metrics above, then name the label inflating the series. The cost fix is metricstransform
# aggregate_labels (merge series), never transform/delete_key (same sample count, colliding series).
echo "COST-SIG-004 unknown: not automated in this block; run the SIG-070 label-cardinality read for the metrics listed above"
```

**Do-not-drop guard (shared with SIG-070, load-bearing here).** A metric being a top sample contributor does **not** make it droppable. The following families power SigNoz's own product pages and must be reported as *dependencies*, never as "safe to trim", even though they may carry no user dashboard/alert:
- **Hosts view:** `system.cpu.*` (incl. `system.cpu.load_average.*`), `system.memory.*`, `system.disk.*`, `system.network.*`, `system.filesystem.*`, `system.paging.*`, `system.processes.*`, `host.cpu.usage`.
- **Kubernetes view:** `k8s.*` and `container.*` families (pod/container/node/deployment/replicaset/statefulset/daemonset/job/cronjob/hpa/volume/namespace/cluster), plus the `.uid`+`.name` entity-resolution attributes and `k8s.pod.start_time` (Pod Age).
- **APM / Services page:** the span-derived RED metrics `signoz_calls_total`, `signoz_latency_bucket/count/sum`, `signoz_db_latency_*`, `signoz_external_call_latency_*`. **Never** recommend trace sampling as a cost lever — it makes APM undercount all traffic.

A drop/merge candidate is only ever named when it is neither in the do-not-drop set nor referenced by a dashboard or alert; a metric whose usage cannot be confirmed is reported as "usage unknown — verify manually", never as "unused".

## 7. Forbidden (never run in the cost phase)

No `POST`/`PUT`/`PATCH`/`DELETE` that mutates SigNoz (no rule/dashboard/view/pipeline create or edit), no `ALTER`/`INSERT`/`DROP`/`OPTIMIZE`/`TRUNCATE` against ClickHouse, no `metricstransform`/pipeline application (findings *name* the fix; applying it is a `setup-*` action behind confirmation), and no test event/ingest. Every call is a read.
