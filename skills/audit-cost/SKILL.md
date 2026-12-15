---
name: audit-cost
description: Read-only DEEP, per-resource cloud cost audit across AWS, GCP, Azure, Kubernetes, Datadog, and DigitalOcean; queries each provider's own cost-recommendation surfaces live (AWS Compute Optimizer / Cost Explorer / Cost Optimization Hub, GCP Recommender, Azure Cost Management + Advisor, Datadog usage, Kubernetes requests-vs-usage, DigitalOcean billing), ranks opportunities by provider-native dollar savings, and writes a ranked-savings findings.json (scoutflo-cost/v1) + report.md. It never invents a dollar figure and never mutates anything. Use when the user asks for a cost audit, cost optimization, rightsizing, idle/unattached/over-provisioned resources, commitment (RI/SP/CUD) coverage, or "where am I wasting money". Do not use to change resources (each finding is report-only), for reliability/alerting scoring (use audit-aws/audit-gcp/etc), or to re-aggregate prior findings (this queries providers live; prior audit cost findings are cross-reference only).
---

# audit-cost

A dedicated, deep, **per-resource** cost audit. It queries each configured provider's own cost-recommendation and inventory surfaces **live** and reports every opportunity with the concrete resource behind it — which instance, disk, volume, monitor, or workload; its size, region, age, and utilization; and, when the provider itself gives one, the dollar figure copied verbatim. It ranks opportunities by provider-native monthly savings and writes both a machine-readable `findings.json` (schema `scoutflo-cost/v1`) and a human `report.md` that leads with the savings summary.

**This is not the old cost-analysis.** It does its own live analysis; it does not re-aggregate other audits' findings. Prior audit cost findings and `correlation.json` are used only to cross-reference and de-duplicate, never as the source of truth.

**Two hard guarantees.** (1) Strictly read-only — every command is a `list`/`describe`/`get`; the forbidden-command lists in each provider reference name what is never run. (2) **Never invents a dollar figure** — `estimated_monthly_savings_usd` appears only when copied verbatim from a provider-native recommendation API; everything else is a presence fact reported with no number. An unverified number is worse than no number because it lands in a budget conversation.

## Why it is not scored 0–100

A cost report ranks opportunities by dollars; it is deliberately **not** folded into a 0–100 health score. Mixing a dollar-savings axis into a reliability score creates a perverse incentive: an idle standby replica is "waste" by a cost lens and "correct" by a reliability lens, so one score would reward the wrong fix. This is the same "parallel non-scored section" rule the toolkit already uses for Cost & Resource Optimization inside `audit-aws` and for Topology Readiness. So this skill emits `scoutflo-cost/v1` (a ranked-savings schema with no `score` object), and its report is validated by [`check-cost.sh`](../../report-standard/check-cost.sh), never `check-report.sh`.

## Target profile

This audit has no 100/100 score and awards no recoverable readiness points. Its
benchmark is an auditable cost decision across these dimensions:

| Dimension | Target state | Evidence required |
| --- | --- | --- |
| Scope and coverage | Every selected provider/target is assessed or explicitly excluded | Config-bound identities, sizing evidence, completed/blocked worklist rows |
| Spend context | Savings have an actual same-scope spend denominator | Billing amount, currency, period and source; unknown is null |
| Opportunity quality | Every opportunity names resources and a measured signal | Live inventory/metrics and provider recommendation; declared intent retained |
| Money integrity | Native savings and indicative estimates stay separate | Verbatim native amount/source; arithmetic reconciles without double counting |
| Unassessed spend | Billed resources with no checks stay visible | Targets, billed amount/currency and why assessment failed, or explicit unknown |
| Unit economics | Only declared units with aligned, auditable inputs | Both periods' spend/volume, sources, basis, quotients and trend; otherwise exclusion |

- ❌ Treat an unavailable billing export as zero spend and announce complete savings coverage.
- ✅ Keep spend and percentage null, name the missing export, and report verified opportunities with their limits.

## Outputs

- `./scoutflo-audits/cost/<YYYY-MM-DD>/findings.json` — or `cost/<target>/<YYYY-MM-DD>/` when `SCOUTFLO_TARGET` selects one of several configured targets — per the [cost schema](../../report-standard/cost-schema.md) (`scoutflo-cost/v1`), finding IDs `COST-<PROV>-NNN`.
- `./scoutflo-audits/cost/<YYYY-MM-DD>/report.md` (same per-target nesting) — leads with the savings summary line, then per-provider ranked tables, then top-opportunity detail.
- `target` in `findings.json` stays the literal string **`cost`**, even for a per-target run. `audit-all` skips the cost lane by `.target == "cost"`; setting it to the selected label would leak non-scored cost findings into the reliability roll-up. The target lives in the output path, not in that field.
- One history line appended to `$(dirname "$OUT")/history.jsonl` — i.e. `cost/history.jsonl`, or `cost/<target>/history.jsonl` when a target is selected (date, opportunity counts, native monthly savings identified). **It nests with the findings on purpose:** a flat ledger replaces the line for the same date, so six targets audited today would leave one line and silently lose five targets' totals.

## Doctor gate

This audit reads cost-recommendation and inventory surfaces for every **configured** provider. A missing cost scope for a provider **excludes that provider's native-dollar checks with the reason**, and never fails the whole run — the presence-fact checks that need only plain list permissions still run. It stops only when no configured provider can be reached at all.

| Provider | Config keys | Cost scope needed (native-dollar checks) | Presence-fact checks need |
| --- | --- | --- | --- |
| AWS | `aws.profile`/chain, `aws.region`, `aws.cost_checks` | Compute Optimizer / Cost Explorer / Cost Optimization Hub / Trusted Advisor read | `ec2/elbv2/s3/rds Describe*`/`List*`, `s3:ListAllMyBuckets`, `s3:GetBucketLocation`, `s3:GetLifecycleConfiguration`, `cloudwatch:GetMetricStatistics` |
| GCP | `gcp.project`, `gcp.credentials_env`, `gcp.cost_checks`, `gcp.billing_bq_dataset`, `gcp.billing_project` (optional; the project hosting the export dataset when it is not `gcp.project`) | Recommender viewer (`roles/recommender.*Viewer`) + Recommender API enabled. For net spend and GKE per-namespace cost: the Cloud Billing BigQuery export (detailed flavour) + `roles/bigquery.jobUser`/`dataViewer` + the `bq` CLI | `compute.*.list` |
| Azure | `azure.subscription_id`, `azure.cost_checks` | Cost Management Query (`Cost Management Reader`) + Advisor (`Reader`) — REST `2023-11-01`, 429-backoff (no `az costmanagement query` CLI) | Resource Graph + `az … list/show` |
| Datadog | `datadog.*`, `datadog.cost_checks` | `usage_read`/`billing_read` | (usage API only; no cheaper fallback) |
| Kubernetes | `kubernetes.context`, `kubernetes.prometheus_url`, `kubernetes.cost_integration_url` | windowed metrics, in order: `prometheus_url` → **Cloud Monitoring on GKE** (already covered by `roles/monitoring.viewer`, nothing to install) → metrics-server `kubectl top` (a labelled snapshot). Cost source, in order: **the GCP billing export** (COST-GCP-024) → an existing Kubecost/OpenCost endpoint | `get` on workloads/PVCs/PVs |
| DigitalOcean | `digitalocean.*` | (none — billing/list only) | `doctl ... list` / monitoring read |
| SigNoz | `signoz.*` (host/org/token or ClickHouse read user) | Cost Meter (`signoz.meter.*`, `source:meter`) read; falls back to metrics-store reads | `POST /api/v3/query_range` / `SELECT` on the metrics store |
| New Relic | `newrelic.*` (account, User key, region) | `NrConsumption` (billed GB; ~daily lag) with `bytecountestimate()` as the live fallback | NerdGraph NRQL reads (query documents only) |

```bash
set -eu
CFG="${SCOUTFLO_CONFIG:-}"
[ -n "$CFG" ] || for _c in "./.scoutflo/toolkit.yaml" "$(cat "$HOME/.scoutflo/active-config" 2>/dev/null || true)" "$HOME/.scoutflo/toolkit.yaml"; do [ -f "$_c" ] && { CFG="$_c"; break; }; done
[ -n "$CFG" ] || CFG="$HOME/.scoutflo/toolkit.yaml"
if [ ! -f "$CFG" ]; then
  # Multi-environment setup: a customer running prod+nonprod often has no default
  # toolkit.yaml but named variants (toolkit-prod.yaml, toolkit-nonprod.yaml). List
  # them so the choice is directed, not a dead stall — but NEVER auto-pick an
  # environment (auditing the wrong one is worse than asking).
  ENVCFGS=$(for d in "./.scoutflo" "$HOME/.scoutflo"; do ls "$d"/toolkit-*.yaml 2>/dev/null; done || true)
  if [ -n "$ENVCFGS" ]; then
    echo "no default config at $CFG, but found environment-specific configs:"
    printf '%s\n' "$ENVCFGS" | sed 's/^/  - /'
    echo "re-run with SCOUTFLO_CONFIG=<one of the above> for the environment you want (never auto-picked), or run /scoutflo:connect to create a default"
  else
    echo "missing $CFG; run /scoutflo:connect"
  fi
  exit 1
fi
# Load the home-anchored secret store so a token added to ~/.scoutflo/env (by connect,
# even mid-session) is seen here without re-exporting or opening a new terminal. It only
# sets *_env variables; no secret value is printed. A profile that already sources it makes
# this a no-op. This mirrors what /scoutflo:doctor does, so doctor and this audit agree.
SCOUTFLO_ENV="${SCOUTFLO_ENV_FILE:-}"; [ -n "$SCOUTFLO_ENV" ] || { if [ -f "./.scoutflo/env" ]; then SCOUTFLO_ENV="./.scoutflo/env"; else SCOUTFLO_ENV="$HOME/.scoutflo/env"; fi; }
[ -f "$SCOUTFLO_ENV" ] && . "$SCOUTFLO_ENV" || true
command -v jq >/dev/null || { echo "missing binary: jq"; exit 1; }
RUN_DATE="$(date -u +%Y-%m-%d)"
MATRIX="${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}/doctor/${RUN_DATE}/matrix.tsv"
[ -f "$MATRIX" ] || { echo "no doctor matrix for today; run /scoutflo:doctor first"; exit 1; }
# A provider participates only if it is reachable at all; its cost-permissions row
# decides native-dollar vs presence-fact-only. Read the rows, never guess.
awk -F'\t' '$2=="reachable" || $2=="cost-permissions" {print $1, $2, $5, $7}' "$MATRIX"
echo "doctor gate: pass (per-provider cost scope resolved from the matrix above)"
```

## Live-safety gate

Resolve the same config and target used by the provider lane. This block displays the
**configured** scope; it performs no ambient-account probes and does not claim a pass.
Before collecting inventory, run that provider reference's independent identity preamble:
AWS STS with the selected profile/region (compare `account_id` when pinned), GCP's
selected project and authenticated identity, Azure's explicit subscription, or the
configured Kubernetes context. A mismatch or failed identity read stops that provider;
it is never an empty estate. Confirm the displayed scope before the first provider read.

```bash
set -eu
CFG="${SCOUTFLO_CONFIG:-}"; [ -n "$CFG" ] || for _c in "./.scoutflo/toolkit.yaml" "$(cat "$HOME/.scoutflo/active-config" 2>/dev/null || true)" "$HOME/.scoutflo/toolkit.yaml"; do [ -f "$_c" ] && { CFG="$_c"; break; }; done
[ -n "$CFG" ] || CFG="$HOME/.scoutflo/toolkit.yaml"
[ -f "$CFG" ] || { echo "missing $CFG; run /scoutflo:connect"; exit 1; }
TT="${CLAUDE_PLUGIN_ROOT}/report-standard/toolkit-targets.sh"
select_target() {
  COST_PROVIDER="$1"; COST_KIND=$(sh "$TT" "$CFG" "$1" kind); COST_N=$(sh "$TT" "$CFG" "$1" count)
  COST_IDX=0
  [ "$COST_N" -gt 0 ] || return 1
  if [ "$COST_KIND" = seq ]; then
    COST_IDX=""; _i=0
    while [ "$_i" -lt "$COST_N" ]; do
      [ "$(sh "$TT" "$CFG" "$1" label "$_i")" = "${SCOUTFLO_TARGET:-}" ] && COST_IDX=$_i
      _i=$((_i+1))
    done
    [ -n "$COST_IDX" ] || { echo "select $1 with SCOUTFLO_TARGET; labels: $(sh "$TT" "$CFG" "$1" labels | tr '\n' ' ')" >&2; exit 1; }
  fi
  COST_LABEL=$(sh "$TT" "$CFG" "$1" label "$COST_IDX")
}
for provider in aws gcp azure kubernetes datadog digitalocean signoz newrelic; do
  if select_target "$provider"; then
    case "$provider" in
      aws) keys="profile region account_id" ;;
      gcp) keys="project billing_project" ;;
      azure) keys="subscription_id" ;;
      kubernetes) keys="context" ;;
      datadog) keys="site" ;;
      digitalocean) keys="team" ;;
      signoz) keys="url" ;;
      newrelic) keys="account_id region" ;;
    esac
    printf 'configured %s target=%s' "$provider" "$COST_LABEL"
    for key in $keys; do
      value=$(sh "$TT" "$CFG" "$provider" get "$COST_IDX" "$key")
      [ -z "$value" ] || printf ' %s=%s' "$key" "$value"
    done
    printf '\n'
  fi
done
echo "Scope resolved from config; verify each provider identity before its reads. No live-safety pass is claimed by this display."
```

## Ground rules

- **Live query, not recall.** Every finding comes from a call made this run. Prior `findings.json` cost sections and `correlation.json` are read only to annotate overlaps (`deduplicated: true`) — they are never the source of a finding.
- **Never invent a number.** `estimated_monthly_savings_usd` is copied verbatim from a provider-native recommendation response, or the field is `null`. No price-table math in that field, ever. (The one hard rule, in every provider reference.) The business view's low / realistic / stretch range may hold measured or estimated figures, but every one carries its `figure_label` and never enters the native total.
- **Per-resource or it doesn't ship.** Every finding names the concrete resource(s) in `affected` — id, region/zone, size, age, utilization. "The account has waste" is not a finding.
- **Read-only by effect.** Not just read-only verbs: `gcloud recommender ... mark-*` and `aws ce ...` write operations are forbidden even though they look like reads. Each reference has a forbidden-command list.
- **Honest denominators.** A provider whose cost scope is missing is recorded in `providers_excluded` with its reason, never silently dropped and never scored as zero savings.
- **Never print or write a secret value.** Webhook URLs, API tokens, bearer/auth headers, cloud keys, and connection strings are captured by key name or type only, never by value — not into the terminal, evidence, `findings.json`, `report.md`, or a Slack brief. Follow the shared [secret-redaction discipline](../../report-standard/secret-redaction.md); the redaction filter (`skills/redaction/lib/redaction.sh`, `redact_file`) masks any residual secret in a written artifact as defense-in-depth.

## The change-risk classes

| Class | In this skill |
| --- | --- |
| Read-only | everything here — list/describe/get on cost and inventory surfaces |
| Out of scope | any resize, delete, stop, terminate, `mark-*`, lifecycle change. Cost fixes are materially riskier than reliability fixes (deleting live infra to save money), so this skill **reports** the opportunity and never proposes or performs the change. |

## Estate sizing and the interactive scope checkpoint

Before deep checks, run the cheap inventory collection in
[references/estate-scope.md](references/estate-scope.md#collect-sizing-evidence).
It writes resource IDs and explicit unknown surfaces to `cost/<target>/sizing.json`.
No request denial, incomplete list, or unavailable count becomes zero. The known count
is a lower bound; any unknown surface requires a scope decision even below the threshold.

```bash
set -eu
. "${CLAUDE_PLUGIN_ROOT}/skills/cli-interactive/lib/cli-interactive.sh"
COST_SEG="cost${SCOUTFLO_TARGET:+/${SCOUTFLO_TARGET}}"
CFG="${SCOUTFLO_CONFIG:-}"; [ -n "$CFG" ] || for _c in "./.scoutflo/toolkit.yaml" "$(cat "$HOME/.scoutflo/active-config" 2>/dev/null || true)" "$HOME/.scoutflo/toolkit.yaml"; do [ -f "$_c" ] && { CFG="$_c"; break; }; done
[ -n "$CFG" ] || CFG="$HOME/.scoutflo/toolkit.yaml"
[ -f "$CFG" ] || { echo "missing $CFG; run /scoutflo:connect"; exit 1; }
TT="${CLAUDE_PLUGIN_ROOT}/report-standard/toolkit-targets.sh"
SIZE="${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}/${COST_SEG}/sizing.json"
[ -f "$SIZE" ] || { echo "missing sizing evidence; run estate-scope.md collection before deep checks"; exit 1; }
jq -e '(.objects | type == "array") and (.unknown | type == "array")' "$SIZE" >/dev/null
jq -e --arg config "$CFG" --arg fingerprint "$(cksum < "$CFG")" --arg selected "${SCOUTFLO_TARGET:-}" '.config==$config and .config_fingerprint==$fingerprint and .selected_target==$selected' "$SIZE" >/dev/null || { echo "sizing config changed; recollect it"; exit 1; }
TOTAL=$(jq '.objects | length' "$SIZE")
UNKNOWN=$(jq '.unknown | length' "$SIZE")
SMALL_MAX=100; MEDIUM_MAX=500; LARGE_MAX=2000  # examples; tune to your estate
PATH_SIZE=small
[ "$TOTAL" -le "$SMALL_MAX" ] || PATH_SIZE=medium
[ "$TOTAL" -le "$MEDIUM_MAX" ] || PATH_SIZE=large
[ "$TOTAL" -le "$LARGE_MAX" ] || PATH_SIZE=xlarge
[ "$UNKNOWN" -eq 0 ] || PATH_SIZE=large
echo "estate: cost-bearing objects=${TOTAL} unknown-surfaces=${UNKNOWN} path=${PATH_SIZE}"
if [ "${TOTAL}" -ge 501 ] || [ "$UNKNOWN" -gt 0 ]; then
  jq -r '.unknown[] | "size unknown: \(.provider) / \(.surface): \(.reason)"' "$SIZE"
  # The shared pause helper returns immediately below 1000, so explicitly confirm
  # 501-999 objects and unknown counts through its companion function.
  if [ "$TOTAL" -ge 1000 ]; then cli_pause_before_audit "${TOTAL}"
  else cli_confirm_proceed "Cost audit has ${TOTAL} known objects and ${UNKNOWN} unknown surfaces; continue with a bounded scope?"; fi
  echo "Record the approved providers/regions/classes in the large-run scope file before deep reads. No shared topology file was changed."
fi
```

Small (≤100) and medium (101–500) estates with complete sizing run in one pass.
Large/xlarge or unknown-size scopes use the
[durable worklist](references/estate-scope.md#large-path-worklist-and-resume): one
provider/target/resource row, fixed run ID, atomic batch lock, and persisted batch evidence.
Before creating a run, offer any matching unfinished run for resume. A row becomes `done`
only after its reads and written evidence succeed; a terminal failure becomes `blocked`
with a reason and remains disclosed. Pending rows prevent replacing the last complete
report. Scope exclusions are recorded before omitting rows, never silently truncated.

- ❌ A failed VM list contributes zero, so the audit declares a small estate and starts every deep check.
- ✅ The failed list is an unknown surface; the audit asks for scope and keeps its spend unassessed.

## Phase 1: Load context and prior-run cross-reference

Read `~/.scoutflo/topology.json` `business_context` (environment, cost_sensitivity, critical_dependencies) and any saved `audit_scope`. Read the previous run's `findings.json` **from this target's own directory** (`$(dirname "$OUT")/<previous-date>/findings.json`) — under per-target nesting a flat `cost/<date>/` path finds nothing for a selected target, silently losing the trend and dedup seed. Read `./scoutflo-audits/correlation.json` if present — these seed the `deduplicated` annotation and the trend, and nothing else. If none exist, proceed with safe defaults (production / medium sensitivity); state it.

### Read what is already recorded

Before asking anything or scanning anything, read the local records for this
customer: prior audit runs, decisions, the customer's tracker if one was shared,
recorded business rules (log retention windows, data residency, who owns which
bucket). In a field audit the commitment terms and a 180-day log retention rule
were already in local files before the first round, and the first round still
proposed changes those rules forbade. Cite each record you used in the scope
section.

Customer tags help find owners and environments, but treat them as claims. A
"POC" purpose tag on a live production database, or a `backup_configured=no`
tag contradicted by fresh image copies, is a stale tag: report it as
untrustworthy and never act on it.

### Ask for what the bill cannot tell you

Before the deep reads, ask the customer four questions and record each answer, or
"not provided", in the report's scope section:

1. **Their own cost tracker or savings plan.** Many teams already run one, with
   owners, dates and items marked done. Read it as declared context: reuse its
   owners, decisions and dates, and do not re-report its work as new. Never copy
   its dollar figures as native savings. Check every item it marks done against
   the live estate and list "marked done, still present" on its own line, with
   the resource and what you saw. When it arrives as a spreadsheet, read it with
   `python3 "${CLAUDE_PLUGIN_ROOT}/report-standard/cost-workbook.py" read-tracker <file.xlsx|file.csv>`:
   it prints each sheet's rows under loose headers (resource or ID, action,
   $/month, date, status), lists sheets with no resource column as context, and
   reads saved cell values only, never formulas. Ask for `.xlsx` or `.csv` if they
   send another format, and quote any warning it prints. Then compare it with
   the findings in `tracker-comparison.json` (see "Tracker comparison" in the
   [cost schema](../../report-standard/cost-schema.md)): match each tracker row to
   the counted finding on the same resource, read each one live (read-only), and
   label it `done`, `done-not-applied`, `open` or `keep`. A `done` you could not
   read stays `verified: false`. An open item adds only what exceeds our row's
   stretch, so the larger figure counts once; `check-tracker.sh` refuses anything
   else, including a combined range that was typed rather than computed.
2. **Every account or project that bills them.** Audit the ones in scope and list
   each other one with its billed spend as unassessed (COST-AWS-026 for AWS).
   An account the customer did not mention is still spend; it is never silently
   out of scope.
3. **Known changes ahead.** New workloads, approved increases, migrations still
   running both platforms. These feed the forward view in Phase 4. Record them as
   declared, with who said so.
4. **The recorded gate on each kind of action.** Log retention windows (a log
   group or old search cluster may have to stay readable for months), partner IP
   allowlists that pin today's NAT addresses, the data owner of each bucket,
   per-client rules such as "two stages per client". Every recommendation names
   the gate it waits on in its `gate` field, or null when none is recorded.
   Also ask on day one for the two AWS advisors to be switched on (a customer
   write, and about a day before results) and for the read package in
   [the AWS reference](references/aws-cost.md#20-the-read-package-one-sealed-request-on-day-one).

- ❌ Audit one account, report savings against its bill, and learn later that other
  accounts existed and the team's own tracker already covered many of the items.
- ✅ Ask on day one, reuse the tracker's owners and done items, verify the done
  claims live, and name every account you did not read.

**Verify, don't inherit.** A tracker's "done" is a claim. In a field audit four
items marked done were still live (an image rescan window, control-plane log
types, two public IPs, two network interfaces). Check each one with a read and
report "marked done, still present" with what you saw. Join a tracker to the bill
by resource ID, never by resource Name: a Name reused across several instances
repeats the same charges and inflated one customer workbook by about a quarter.

### The scope is a deliverable, approved before any report

Build the scope table before the deep reads and get the user's approval of it.
Until then the output is a draft (`report_status: "draft"`); `check-cost.sh`
refuses `final` without `scope_approved`. A first pass sold as a report went
through four versions in the field because its scope was never fixed.

Default areas, ranked at run time by their share of the bill:

| # | Area | Reference |
| --- | --- | --- |
| 1 | Billing and commitments (reseller, plan, accounts, forecast) | [aws-cost.md](references/aws-cost.md), [aws-cost-billing.md](references/aws-cost-billing.md) |
| 2 | Servers (EC2) | [aws-cost.md](references/aws-cost.md), [aws-cost-compute.md](references/aws-cost-compute.md) |
| 3 | Kubernetes / EKS | [kubernetes-cost.md](references/kubernetes-cost.md), [aws-cost-compute.md](references/aws-cost-compute.md) |
| 4 | Disks and snapshots | [aws-cost-storage.md](references/aws-cost-storage.md) |
| 5 | Object storage (S3) | [aws-cost-storage.md](references/aws-cost-storage.md) |
| 6 | Databases and caches | [aws-cost-data.md](references/aws-cost-data.md) |
| 7 | Logging and metrics (CloudWatch) | [aws-cost-data.md](references/aws-cost-data.md) |
| 8 | Security services (needs security sign-off) | [aws-cost-platform.md](references/aws-cost-platform.md) |
| 9 | Network and data transfer | [aws-cost-platform.md](references/aws-cost-platform.md) |
| 10 | Small services | [aws-cost-platform.md](references/aws-cost-platform.md) |
| 11 | Governance | [aws-cost-billing.md](references/aws-cost-billing.md) |
| 12 | Our own platform's footprint | [aws-cost-billing.md](references/aws-cost-billing.md) |
| 13 | Business view: cost per product, client or unit | [unit-economics.md](references/unit-economics.md), [aws-cost-billing.md](references/aws-cost-billing.md) |

Each row of `scope_coverage` carries the area, its share of the bill, a grade, the
evidence file, the clean results and what was promised but not done:

- **deep** only when every promised sub-item has evidence. One missing sub-item
  makes it **partial**. In the field, eight of twelve areas were first graded done
  and only five were.
- **none** says why (access, time, the customer's choice).
- **Clean results are listed.** "All 605 disks already gp3", "$5 a month outside
  the main region", "no engine in paid extended support". Silence must never
  mean "not checked".

Critique the ask in the scope as well: if most of the money sits in four areas,
say so and propose depth there rather than more breadth.

### Research each area when you open it

Re-read the provider's current documentation for an area when you open it, not
once at the start; in the field, research front-loaded on day one missed changes
that later rounds measured but did not re-read. Record each source URL and the
date read in the area's evidence. A claim found only in a blog or vendor article
is marked unverified until a provider page confirms it.

Prices come from the provider's price list with a read date (AWS: `aws pricing
get-products`, us-east-1 endpoint). Newer is not always cheaper: in one region
an m8a cost 2.3 times the m6a it would have replaced. Price each move in the
customer's region before recommending it.

### The run, phase by phase

A field-depth audit takes about a week. Keep to the boxes; a phase that slips
moves the next, it does not get skipped.

| Day | Phase | Done when |
| --- | --- | --- |
| 0 | Intake and access | Records read, the four questions asked, the read package and advisor enrollment requested in one message ([the read package](references/aws-cost.md#20-the-read-package-one-sealed-request-on-day-one)) |
| 1 | Collect and approve scope | Every `unknown` line the blocks print (and the doctor's cost-permission row) is recorded as a gap in the coverage view, the scope ranked by bill share is approved (`scope_approved`) |
| 2–3 | Deep areas | Each area researched when opened, graded deep, partial or none with evidence |
| 4 | Draft | `report_status: draft`, every open decision listed with an owner and date |
| 5 | Tracker check and freeze | The customer's own tracker checked live in `tracker-comparison.json` (`check-tracker.sh` passes), `asks.md` drafted, totals frozen (`revisions` first entry), `report_status: final` |

After freeze, a total changes only with a new dated `revisions` entry; the
validator fails a final report whose totals moved without one.

## Phase 2: Per-provider deep cost checks

For each **configured and in-scope** provider, run its catalog. Each reference is the runnable, read-only command set with per-resource output shape, the native-dollar-vs-presence-fact split, and the forbidden-command list:

| Provider | Reference | ID prefix |
| --- | --- | --- |
| AWS | [references/aws-cost.md](references/aws-cost.md) | `COST-AWS-NNN` |
| GCP | [references/gcp-cost.md](references/gcp-cost.md); field method on GCP (commitments, tie-out, coverage, exports): §14 | `COST-GCP-NNN` |
| Azure | [references/azure-cost.md](references/azure-cost.md); field method on Azure (reservations and savings plans, tie-out, coverage, exports including FOCUS): §14 | `COST-AZ-NNN` |
| Kubernetes | [references/kubernetes-cost.md](references/kubernetes-cost.md); field method on Kubernetes (allocation source order, ranges, who decides): "Field method on Kubernetes" | `COST-K8S-NNN` |
| Datadog | [references/datadog-cost.md](references/datadog-cost.md) | `COST-DD-NNN` |
| DigitalOcean | [references/digitalocean-cost.md](references/digitalocean-cost.md) | `COST-DO-NNN` |
| SigNoz | [references/signoz-cost.md](references/signoz-cost.md) | `COST-SIG-NNN` |
| New Relic | [references/newrelic-cost.md](references/newrelic-cost.md) | `COST-NR-NNN` |
| **(all providers)** | [references/unit-economics.md](references/unit-economics.md) — **run last**, after every provider lane, because it divides their spend by a business volume | `COST-UNIT-NNN` |

For each opportunity, build a finding: the concrete resource(s) in `affected`; `estimated_monthly_savings_usd` **only** when the provider gave one (with `savings_source` naming the API); `utilization` backing rightsizing/idle calls; evidence = the real command + its trimmed output. A provider whose cost scope was missing is added to `providers_excluded` with the doctor's reason; its presence-fact checks still run if plain list permissions exist.

**AWS, before the cost checks.**
- **Read preflight.** For each AWS target, run
  `SCOUTFLO_TARGET=<label> sh "${CLAUDE_PLUGIN_ROOT}/report-standard/cost-preflight.sh" --out "$OUT"`.
  It writes `sheets/read-preflight.csv`, which the workbook adds as its own sheet. Every
  row that is not PASS excludes the checks in its Blocks column with that result as the
  reason, and goes into `scope_coverage[].not_done` so it shows on the Coverage sheet too.
  Exit 3 means the identity failed: stop the AWS phase.
- **Detailed exports first.** Run COST-AWS-059 (aws-cost-billing.md §9). When a CUR 2.0
  or FOCUS export exists and is current, record it as the preferred source for
  per-resource and amortised cost, give the customer its query, and import the result
  into `sheets/`; Cost Explorer stays the source for everything else and is the
  fallback when no export exists. COST-AWS-060 does the same for EKS split cost data.
- **Dated facts.** Support-end dates, prices and eligibility come from the page itself
  at run time; [references/aws-cost-sources.md](references/aws-cost-sources.md) lists
  each page and what it said on the last research date.

## Phase 3: Cross-reference and de-duplicate

If `correlation.json` exists, annotate any finding whose resource overlaps a prior audit's cost finding with `deduplicated: true` and a one-line reason. This informs the reader; it never removes a finding and never changes a dollar figure.

## Phase 4: Rank, write findings.json, render report.md

Rank findings native-figure-first (descending `estimated_monthly_savings_usd`), then indicative-figure findings, then presence facts. Build the summary: `opportunities_total`, the native-vs-presence split as **separate** counts, `monthly_savings_identified_usd` = the sum of only the native figures, `annual = monthly * 12`, and `largest_single_lever`. Write `findings.json` (`scoutflo-cost/v1`), then render `report.md` per the [report template](../../report-standard/report-template.md)'s cost/savings rule: **savings summary line first**, then per-provider ranked tables (resource, region, signal, `$X/mo` or `—`), then top opportunities as What / Where / Why / How / Done-when, then the evidence appendix.

**Three numbers that must appear together, or the headline misleads.** A savings figure with no
denominator cannot be judged, and a clean-looking report over partly-unmeasured spend is the single
most expensive way to be wrong:

- `observed_monthly_spend` — actual spend for the audited scope, from the billing export. Without
  it, say so; never present savings as if the bill were unknown by choice.
- `savings_pct_of_spend` — the savings as a percentage of that spend. Two separate numbers do not
  tell a reader whether this found 2% or 40% of the bill; one number does. A low percentage over a
  large bill is itself the finding: it means the priced levers are the floor and the unpriced
  categories are where the money is.
- `unassessed_monthly_spend` — spend that billed while **no check ran against it** (COST-GCP-034,
  plus any target marked `assessable:false` such as an unreachable cluster). Report it beside the
  savings, never only in an appendix, so a clean result is never mistaken for a clean estate.

Render the **indicative** total in its own line and its own column, labelled "indicative, list
price, before your discounts", and never add it to the savings total — `check-cost.sh` rejects a
report that does. Every finding carrying a measured ratio states its `basis` (`p95 over 7d`,
`max over 7d`, `snapshot <ts>`), and a single finding never mixes a window with a snapshot: split
them, so a point-in-time reading is never read as a sustained trend.

### Money integrity

Every priced row, measured or estimated, follows the same rules, and
`check-cost.sh` enforces them for files from 0.1.257 on
([cost-schema.md](../../report-standard/cost-schema.md#field-method-toolkit_version-01257-and-later)):

- **A range per row**: low / realistic / stretch. Realistic is the midpoint of a
  range, half of an "up to" figure, and **zero** for a row behind an open
  decision. State this rule in words in the report.
- **A label per figure**: provider-quoted, measured or estimated.
- **Totals come from visible rows only.** `savings_build_up` is the sum of the
  counted rows, never a hand-rounded number; render it as a build-up table. In
  the field the headline drifted across five versions before it tied to its rows.
- **No double counting.** A row that overlaps another (a family move that
  overlaps rightsizing on the same servers, an idle-volume row inside a
  disk-type row) sets `double_count_of` and stays visible but uncounted.
- **Timing split**: this quarter, behind the commitment, behind retirements;
  and a **target bill**: what the monthly bill should be once the realistic case
  lands, with its basis.
- **Cost increases are negative rows** (a new workload, a larger disk), so the
  target bill includes them; they are never hidden or netted inside another row.
- **Decisions Pending**: every row whose saving waits on a decision is listed
  with the decision, who decides, the date and the saving it holds.
- **Currency and annual figures** when finance asks: convert with the rate and
  source stated (the customer's own rate if they use one), and label annual
  figures as 12 × monthly.
- **Re-check live before final**, record the read time, then freeze the numbers.
  A later change to a frozen number carries a dated reason in the report.

### Make the report usable by the people who pay the bill

A savings list answers "what could we cut". Finance asks "when does the bill drop,
by how much, and who has to decide". Add these to the report; each uses data the
run already read or the customer declared, and none invents a figure:

- **Billed cost beside each opportunity.** Show the resource's billed cost for the
  last full month only when the cost and usage report or the billing export
  provides it; otherwise write `not available`. Never scale a shorter window to a
  month (Cost Explorer resource-level data covers only 14 days). Label any figure
  built from list price × hours as indicative.
- **Cash now versus absorbed by a commitment.** When a Savings Plan or reserved
  capacity covers the usage, removing it may not lower the bill until the
  commitment is resized or ends. Mark each affected opportunity "may be absorbed by
  a commitment", citing the coverage and utilization reads (COST-AWS-010…012), which
  are account-level. Keep the total unsplit unless the provider or the customer
  supplies the split, and give an end date only from the customer or a commitment
  inventory read; otherwise write `end date unknown`.
- **Forward view.** Put the provider's own forecast (COST-AWS-027 for AWS) beside
  the declared changes from Phase 1, so the reader sees the expected bill as well
  as the saving. Growth can cancel a saving; say so when it does.
- **Double running during a migration.** When an old and a new platform both run,
  list the legacy resources still billed and the retirement step that ends each.
  This is often the largest lever, and it belongs at the top, not in a "later" row.
- **Decision ledger.** For every opportunity that waits on a decision, show the
  decision, who decides, the date it is needed by and the billed spend it holds.
  Take owners and dates from the customer or their tracker; write "to name" when
  none is given. A ledger moves people faster than an owner column.
- **Cost increases already coming.** List approved or requested increases (a larger
  disk, a new environment) as their own negative rows, never netted inside a
  saving.

### Report shape

- **Page 1 is for an executive**: the native total as the headline and,
  beside it, the labelled range from the build-up, the timing split, the
  target bill, the top actions with owners, the risks and the decisions pending.
- **Credit the customer's own good choices** (NAT instances instead of gateways,
  two zones, AMD families) in their own section, separate from our proposals.
- **Name our own platform's cost honestly.** If Scoutflo or another vendor
  installed agents, Argo CD, Prometheus or a cluster, show what that footprint
  costs and an honest return figure. In the field, cross-zone traffic doubled the
  month the platform went live; the report says so with the fix.
- **Reliability risks found on the way** (a full filesystem, a cache at 100%
  memory, an undersized NAT instance) go in `reliability_risks` and their own
  section, never as savings.
- **Standing limits**, printed in every report: what could not be read and what
  would read it (see the AWS reference's limits list).

```bash
set -eu
# Nest per target when one was selected. The GCP lane now STOPS on a multi-project
# `gcp:` list unless SCOUTFLO_TARGET names which project to cost, so a multi-project
# estate necessarily runs this skill once per target — and a flat `cost/<date>/`
# would make the second run of the day silently OVERWRITE the first, losing a whole
# project's findings with no error. Same `<integration>/<label>/<date>` shape every
# own-block audit uses. A single-target estate is unchanged.
COST_SEG="cost${SCOUTFLO_TARGET:+/${SCOUTFLO_TARGET}}"
# Recover the persisted run in a fresh shell; an unset COST_RUN_DIR never skips the gate.
CFG="${SCOUTFLO_CONFIG:-}"; [ -n "$CFG" ] || for _c in "./.scoutflo/toolkit.yaml" "$(cat "$HOME/.scoutflo/active-config" 2>/dev/null || true)" "$HOME/.scoutflo/toolkit.yaml"; do [ -f "$_c" ] && { CFG="$_c"; break; }; done
[ -n "$CFG" ] || CFG="$HOME/.scoutflo/toolkit.yaml"
[ -f "$CFG" ] || { echo "cost configuration is missing"; exit 1; }
case "${SCOUTFLO_TARGET:-}" in .|..|*[!a-zA-Z0-9._-]*) echo "invalid cost target label"; exit 1;; esac
BASE="${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}/${COST_SEG}"
[ -d "$BASE" ] || { echo "collect sizing evidence before publication"; exit 1; }
BASE=$(CDPATH= cd -- "$BASE" && pwd -P)
SIZE="$BASE/sizing.json"; FINGERPRINT=$(cksum < "$CFG")
jq -e --arg config "$CFG" --arg fingerprint "$FINGERPRINT" --arg selected "${SCOUTFLO_TARGET:-}" '.config==$config and .config_fingerprint==$fingerprint and .selected_target==$selected and (.objects|type=="array") and (.unknown|type=="array")' "$SIZE" >/dev/null || { echo "sizing belongs to another config or target; recollect it"; exit 1; }
# Even a missing pointer or newly smaller census cannot hide unfinished work.
for saved in "$BASE"/runs/*; do
  [ ! -f "$saved/worklist.tsv" ] || {
    [ ! -d "$saved/worklist.lock" ] || { echo "cost batch is still locked; finish it first"; exit 1; }
    awk -F'\t' '$2 != "done" && $2 != "blocked" && $2 != "excluded" {bad=1} END {exit bad}' "$saved/worklist.tsv" || { echo "cost work remains pending; keep partial evidence in the run directory"; exit 1; }
  }
done
COST_RUN_ID="${COST_RUN_ID:-}"
[ -n "$COST_RUN_ID" ] || { [ ! -f "$BASE/active-run" ] || COST_RUN_ID=$(cat "$BASE/active-run"); }
COST_DATE="$(date -u +%Y-%m-%d)"
if [ -n "$COST_RUN_ID" ]; then
  case "$COST_RUN_ID" in *[!0-9TZ]*) echo "invalid cost run ID"; exit 1;; esac
  EXPECTED_RUN="$BASE/runs/$COST_RUN_ID"
  [ -d "$EXPECTED_RUN" ] || { echo "selected cost run is missing"; exit 1; }
  EXPECTED_RUN=$(CDPATH= cd -- "$EXPECTED_RUN" && pwd -P)
  [ "$EXPECTED_RUN" = "$BASE/runs/$COST_RUN_ID" ] || { echo "cost run escapes its target directory"; exit 1; }
  if [ -n "${COST_RUN_DIR:-}" ]; then
    GIVEN_RUN=$(CDPATH= cd -- "$COST_RUN_DIR" && pwd -P) || exit 1
    [ "$GIVEN_RUN" = "$EXPECTED_RUN" ] || { echo "cost run directory belongs to another selected run or target"; exit 1; }
  fi
  COST_RUN_DIR="$EXPECTED_RUN"
  [ -f "$COST_RUN_DIR/worklist.tsv" ] || { echo "missing cost worklist"; exit 1; }
  [ "$(cat "$COST_RUN_DIR/config-fingerprint")" = "$FINGERPRINT" ] || { echo "run config changed; do not mix evidence"; exit 1; }
  jq -e --arg config "$CFG" --arg fingerprint "$FINGERPRINT" --arg selected "${SCOUTFLO_TARGET:-}" '.config==$config and .config_fingerprint==$fingerprint and .selected_target==$selected' "$COST_RUN_DIR/sizing.json" >/dev/null || { echo "run belongs to another config or target; do not mix evidence"; exit 1; }
  jq -e '.approved==true and (.included|type=="array" and length>0) and (.excluded|type=="array")' "$COST_RUN_DIR/scope.json" >/dev/null || { echo "cost scope was not approved"; exit 1; }
  COST_DATE=$(cat "$COST_RUN_DIR/report-date")
else
  [ -z "${COST_RUN_DIR:-}" ] || { echo "select the bound COST_RUN_ID instead of supplying an arbitrary directory"; exit 1; }
  jq -e '(.objects|length)<=500 and (.unknown|length)==0' "$SIZE" >/dev/null || { echo "large or unknown scope requires a bound cost worklist before publication"; exit 1; }
fi
OUT="${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}/${COST_SEG}/${COST_DATE}"
mkdir -p "$OUT"
# Write findings.json (scoutflo-cost/v1) and report.md from the collected evidence, then verify:
jq -e '.schema=="scoutflo-cost/v1" and (.findings|type=="array") and .summary' "$OUT/findings.json" >/dev/null && echo "findings.json valid"
grep -q '^# ' "$OUT/report.md" && echo "report.md present"
# Money-integrity + schema gate (NOT check-report.sh — this is a ranked-savings report):
# A failed gate below stops this block; never leave an earlier workbook beside new findings.
rm -f "$OUT/cost-workbook.xlsx" "$OUT/cost-summary.pdf"
sh "${CLAUDE_PLUGIN_ROOT}/report-standard/check-cost.sh" "$OUT/findings.json"
# The customer's tracker comparison, when one was made, must tie out before it is shown.
if [ -f "$OUT/tracker-comparison.json" ]; then
  sh "${CLAUDE_PLUGIN_ROOT}/report-standard/check-tracker.sh" "$OUT"
fi
# Finance workbook + one-page summary from findings.json and sheets/*.csv (see below).
if command -v python3 >/dev/null 2>&1; then
  python3 "${CLAUDE_PLUGIN_ROOT}/report-standard/cost-workbook.py" write "$OUT" \
    || echo "workbook not written (reason above); findings.json, report.md and sheets/*.csv are complete"
else
  echo "workbook not written: python3 not found; findings.json and report.md are complete"
fi
# Retain the run evidence, but do not select this completed run for the next audit.
if [ -n "${COST_RUN_ID:-}" ] && [ -f "$BASE/active-run" ] && [ "$(cat "$BASE/active-run")" = "$COST_RUN_ID" ]; then
  rm "$BASE/active-run"
fi
```

**The finance workbook and the one-page summary.** While reading, write each
inventory you collected as one CSV in `$OUT/sheets/` with the columns in
[the workbook reference](references/workbook.md) (servers, EKS workloads, disks,
buckets, databases, log groups, image repositories, functions, provider advisor
results). After `check-cost.sh` passes, the writer adds the derived sheets as CSVs
(priority plan, findings, savings build-up, coverage, decisions pending,
reliability risks) and renders `cost-workbook.xlsx` and `cost-summary.pdf` from
`findings.json` and those CSVs. The CSVs stay the source and the fallback: when
`python3` is missing or the writer refuses, the run is still complete, and the
completion message says so. The Phase 4 block above runs the writer. With a
tracker comparison, the workbook adds a "Tracker comparison" sheet and the page-one
summary adds the combined range, what is already done and what was marked done
but not applied.

**The asks.** Keep `asks.md` in the run folder, filled from
[the asks templates](references/asks.md) as each need appears: the day-one
questions in Phase 1, a reliability risk as soon as it is found, and at freeze the
tracker comparison message, the commitment questions when a saving waits on a
commitment, the decisions and owners, and the review-call agenda. Fill every number from
`findings.json` and `tracker-comparison.json`. They are drafts: the operator sends
them, never this skill.

Append one line to `$(dirname "$OUT")/history.jsonl` (date, `opportunities_total`, `monthly_savings_identified_usd`), replacing any line for the same date **within that target's ledger**. Never a single flat `cost/history.jsonl` across targets: same-date replacement would keep only the last target audited and drop the rest without an error.

## Phase 5: Run-completion message

Close with: the savings headline (`Potential savings ~$X/mo (~$Y/yr) across N priced + M presence-fact opportunities`), the single biggest lever, the **absolute** report path, the workbook and one-page summary paths (or why they were not written), and the OS open command. Then the leak-safe Slack brief if configured (titles + totals only, never a resource id or dollar-bearing evidence line). If the whole run was gated out, there is no completion message — the gate's guidance stands.

## Metadata Load (v0.1.68+)

When the business-context SSOT projection `~/.scoutflo/business_context.json` names `critical_dependencies` and `cost_sensitivity`, use them to order the report: on `cost_sensitivity: high`, lead with the highest annual-savings opportunities; mark opportunities on critical-dependency resources so a reader sees the reliability trade-off before acting. Metadata never changes a dollar figure or invents one.

The same projection also carries **`unit_metrics`** — the customer's declared unit of delivered
value and the query that measures it. When present, run [references/unit-economics.md](references/unit-economics.md)
**after every provider lane** and render its block **above** the ranked savings, because cost per
unit frames every number below it: a bill up 12% against volume up 20% is efficiency *improving*,
and reporting the 12% alone mislabels a win as a problem. A unit of value is a product fact, so it
is **declared, never inferred** — with none declared, emit `COST-UNIT-004`, report per-namespace and
per-project spend instead, and ask the one question that enables it next run.

The projection also carries **`resource_intent`** — the customer's declared reason a resource is
*meant* to look idle (`standby`, `dr`, `backup`, `pre-scaled`, `accepted-tradeoff`). A warm standby
sized for failover is indistinguishable from gross over-provisioning by every signal this skill can
read: low CPU, low request rate, large instance. Intent is the only thing that separates them, and
it is **declared, never inferred** — a name containing `standby`, a tag asserting it, a low request
rate, or a plausible architectural guess are each worth *mentioning* and none is a licence to
downgrade. With no declaration the opportunity stands, because wrongly reporting an intentional
standby costs one correction while wrongly silencing a forgotten resource costs the customer money
every month.

When a declaration **does** match, **annotate and downgrade — never disappear the row**:

- Keep the resource, its utilisation, and its spend visible; quote the customer's own `why` beside
  it ("754 cores at 3% CPU — declared warm standby for the primary region").
- Drop any `estimated_monthly_savings_usd` and `indicative_monthly_usd` to `null` and remove it from
  the ranked savings total — a declared standby is not a saving, so counting it would inflate the
  headline with money the customer has already decided to spend.
- Say so in the summary's context tables, not as a finding. A declared-intent resource is reported
  for *awareness*, exactly like an `assessable:false` one.
- A standby that has drifted well past the capacity its stated purpose needs is still worth saying
  out loud, as an observation with no dollar figure: the declaration silences the verdict, not the
  fact.
- When `review_by` has passed, ask the customer to re-confirm rather than staying silent forever —
  an intent declared two years ago is a fact about a plan that may no longer exist.

For the scored own-block audits the same declaration feeds the `not-in-scope` /
`by-design` verdict defined in
[not-in-scope-reasons.md](../../report-standard/not-in-scope-reasons.md); here, where every
finding is already non-scored, it changes the dollar figure and the annotation instead.

**Deliberate exemption — exclusions are advisory here, not scope-limiting.** Unlike the scored own-block audits (which drop `exclusions`-matched resources as `not-in-scope`), `audit-cost` is a ranked-savings, report-only skill: it still surfaces a savings opportunity on an excluded/vendor-managed resource, but annotates it with the exclusion so the reader knows the resource is out of the operational audit's scope. This keeps a real, large saving from being silently hidden by an exclusion that exists for a different (reliability/compliance) reason. If you want an excluded resource omitted entirely, exclude it at the provider query, not via `business_context.json`.

## Remediation pointers

Every finding is report-only (cost changes are out of scope for automation here — resizing/deleting live infra is materially riskier than a reliability fix). The `recommendation` states the concrete action and the console/CLI path; it does not point at a `setup-*` write. Where a provider's own reference documents the safe manual procedure, cite it.

## Common Failure Modes

| Failure | Prevention |
| --- | --- |
| Re-aggregating prior findings instead of querying live (the old cost-analysis bug) | Phase 2 queries each provider's live cost surface; prior findings are cross-reference only (Phase 3) |
| Inventing a dollar figure from price-table math | `estimated_monthly_savings_usd` is copied verbatim from a provider API or is `null`; `check-cost.sh` fails a total that doesn't sum only native figures |
| Generic "the account has waste" with no resource | Every finding names the concrete resource in `affected`; `check-cost.sh` rejects an empty `affected` |
| Unbounded grind over a huge estate with no scoping question | Estate sizing pauses on large/xlarge and offers scope choices via cli-interactive + checkpoint, saved to topology.json |
| GCP recommender missed in most zones | The GCP reference loops every active zone/region (the per-location gotcha); judging from one location is a false pass |
| A missing cost scope silently zeroing a provider | The provider is recorded in `providers_excluded` with the doctor's reason; presence-fact checks still run where list permissions exist |
| Totals that do not tie to the rows, or drift between versions | `savings_build_up` is summed from counted rows and checked by `check-cost.sh`; numbers are frozen with dated reasons for later changes |
| A realistic case that counts money still waiting on a decision | Rule `open-decision` forces realistic 0 and lists the row in `decisions_pending` |
| A first pass presented as the report | `report_status` stays `draft` until the user approves the scope table |
| Generous coverage grades, silence read as "checked" | `deep` needs evidence for every sub-item; clean results are listed |
| Tracker "done" items copied without checking | Each done item gets a live read; "marked done, still present" is its own line |
| Running check-report.sh on this report | This is a ranked-savings report (no 0–100 score); it is validated by check-cost.sh, not check-report.sh |

## Maturity note (v0.1.79)

The **AWS** cost phase is proven live end to end: a real run against a live account produced a validated `scoutflo-cost/v1` `findings.json` + ranked `report.md` (unattached EBS with per-volume ages, 117 no-lifecycle S3 buckets, 0% RI/SP commitment coverage from Cost Explorer, gp2→gp3 candidates) and correctly reported **zero native-dollar figures** because Compute Optimizer was not enrolled — the honest presence-fact path, no invented number. The **GCP** phase is authored and wired but its live proof is pending a credential-identity check (the run must confirm the intended principal before reading). The **Azure** phase is authored and wired, and its cost READ PATHS were confirmed live (Cost Management Query REST `2023-11-01` responded — throttled 429, endpoint+version valid — and Resource Graph `2022-10-01` returned records), but a full ranked-savings `findings.json` run against a real Azure estate is **not yet proven end to end**. **Kubernetes, Datadog, and DigitalOcean** are authored to the same contract and reference depth but **not yet proven live end to end** — built one at a time with proof, per the toolkit's build-with-evidence rule. Every phase carries no invented number by construction, so all are safe to run; treat GCP/K8s/DD/DO output as authored-not-yet-live-verified until this note is updated.

---

**v0.1.79** — New first-class deep cost audit; replaces the thin re-aggregator `cost-analysis` (kept as a deprecation pointer). Ranked-savings (`scoutflo-cost/v1`), per-resource, provider-native dollars only, interactive scope checkpoint on large estates.
