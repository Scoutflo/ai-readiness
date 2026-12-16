# cost-findings.json Schema (`scoutflo-cost/v1`)

The machine-readable result of one `audit-cost` run. It is a **ranked-savings**
report, deliberately **not** a 0–100 scored report: a cost report ranks
opportunities by provider-native dollars, it does not fold a dollar-savings axis
into the reliability score (see the "parallel non-scored section" rule in
[severity-and-scoring.md](severity-and-scoring.md) — scoring waste on the
reliability axis creates perverse incentives). So this schema carries **no
`score` object**. Its report (`report.md`) leads with a savings summary line, not
a `**Score: /100**` line, and is validated by
[`check-cost.sh`](check-cost.sh), not `check-findings.sh`.

Schema identifier: `scoutflo-cost/v1`.

## Example

```json
{
  "schema": "scoutflo-cost/v1",
  "toolkit_version": "0.1.79",
  "skill": "audit-cost",
  "target": "cost",
  "run_date": "2026-08-03",
  "generated_at": "2026-08-03T12:00:00Z",
  "providers_covered": ["aws", "gcp"],
  "providers_excluded": [
    { "provider": "datadog", "reason": "datadog.cost_checks false in toolkit.yaml" }
  ],
  "summary": {
    "opportunities_total": 14,
    "opportunities_with_native_figure": 5,
    "presence_fact_opportunities": 9,
    "monthly_savings_identified_usd": 1240,
    "annual_savings_identified_usd": 14880,
    "largest_single_lever": { "id": "COST-AWS-001", "monthly_usd": 340, "title": "Right-size db-primary (over-provisioned)" },
    "deduplicated_overlaps": 1
  },
  "findings": [
    {
      "id": "COST-AWS-001",
      "title": "Compute Optimizer: db.r5.xlarge over-provisioned",
      "provider": "aws",
      "area": "cost-optimization",
      "signal": "rightsizing",
      "status": "validated-live",
      "affected": ["rds/db-primary (ap-south-2, db.r5.xlarge)"],
      "resource_ids": ["db-primary"],
      "estimated_monthly_savings_usd": 340,
      "savings_source": "aws-compute-optimizer",
      "utilization": "max CPU 8% / max mem 22% over 14d",
      "evidence": [
        {
          "check": "Compute Optimizer RDS rightsizing recommendation",
          "command": "aws compute-optimizer get-rds-database-recommendations --region ap-south-2 --profile <profile>",
          "observed": "db-primary: finding=Overprovisioned, recommended db.r5.large, estimatedMonthlySavings.value=340 USD"
        }
      ],
      "recommendation": "Right-size db-primary from db.r5.xlarge to db.r5.large during a maintenance window; validate the workload fits the smaller class first.",
      "deduplicated": false
    },
    {
      "id": "COST-AWS-004",
      "title": "4 EBS volumes unattached 40+ days",
      "provider": "aws",
      "area": "cost-optimization",
      "signal": "unattached-storage",
      "status": "validated-live",
      "affected": ["vol-0a1 (100GB gp3)", "vol-0b2 (50GB gp2)", "vol-0c3 (50GB gp2)", "vol-0d4 (30GB gp2)"],
      "resource_ids": ["vol-0a1", "vol-0b2", "vol-0c3", "vol-0d4"],
      "estimated_monthly_savings_usd": null,
      "savings_source": null,
      "evidence": [
        {
          "check": "Unattached EBS volumes",
          "command": "aws ec2 describe-volumes --filters Name=status,Values=available --region ap-south-2 --profile <profile>",
          "observed": "4 volumes in 'available' (unattached) state; ids and sizes listed; no AWS-native dollar figure for deletion savings"
        }
      ],
      "recommendation": "Confirm each volume is truly orphaned (snapshot if unsure), then delete. No provider-native dollar figure — this is a presence fact.",
      "deduplicated": false
    }
  ]
}
```

## Envelope fields

| Field | Type | Required | Meaning |
| --- | --- | --- | --- |
| `schema` | string | yes | Always `scoutflo-cost/v1` |
| `toolkit_version` | string | yes | Plugin version that produced the file |
| `skill` | string | yes | Always `audit-cost` |
| `target` | string | yes | Always `cost` (the run directory name) |
| `run_date` | string | yes | `YYYY-MM-DD`, UTC; matches the directory name |
| `generated_at` | string | yes | ISO 8601 UTC timestamp |
| `providers_covered` | array | yes | Provider slugs whose cost checks actually ran this run |
| `providers_excluded` | array | **yes** | Each `{provider, reason}`, both non-empty — a configured provider whose cost section was excluded (missing scope, `cost_checks:false`, unreachable). Use `[]` when nothing was excluded. Never silently dropped: `check-cost.sh` enforces the field's presence, that every entry names a reason, that no provider appears in both this and `providers_covered`, and that **a run with no provider-native dollar at all names at least one exclusion** — otherwise "could not look" renders identically to "nothing to save" |
| `summary` | object | yes | Savings roll-up; see below |
| `findings` | array | yes | Opportunity objects, ranked: native-figure findings by descending `estimated_monthly_savings_usd` first, then indicative-figure findings by descending `indicative_monthly_usd`, then presence facts. Equal figures may appear in either order. `check-cost.sh` enforces native-first on every version and the full order from 0.1.263 |

## `summary` object

| Field | Type | Meaning |
| --- | --- | --- |
| `opportunities_total` | integer | Count of all findings |
| `opportunities_with_native_figure` | integer | Findings carrying a provider-native `estimated_monthly_savings_usd` |
| `presence_fact_opportunities` | integer | Findings with no dollar figure (presence facts) |
| `monthly_savings_identified_usd` | number | Sum of **only** the provider-native `estimated_monthly_savings_usd` values. Never includes a recomputed or presence-fact number. Required and numeric (`0` when nothing is priced); compared to the rows to the cent |
| `annual_savings_identified_usd` | number | `monthly_savings_identified_usd * 12`, labelled an estimate. Required and numeric |
| `largest_single_lever` | object\|null | `{id, monthly_usd, title}` of the highest native-figure finding, or null if none |
| `indicative_monthly_usd` | number | Sum of the non-null `indicative_monthly_usd` values, reported **separately** and never added to `monthly_savings_identified_usd`. `0` when none |
| `observed_monthly_spend` | object\|null | `{amount, currency, period, source}` — actual spend for the audited scope, from the billing export. The **denominator**: without it a savings figure has no scale |
| `savings_pct_of_spend` | number\|null | `monthly_savings_identified_usd` as a percentage of `observed_monthly_spend` converted to USD, or `null` when spend is unknown. Two separate numbers do not tell a reader whether 2% or 40% of the bill was found; this does |
| `unassessed_monthly_spend` | object\|null | `{amount, currency, projects_or_targets, reason}` — spend that billed but **no check ran against** (COST-GCP-034 and any `assessable:false` target). Reported beside the savings so a clean result is never mistaken for a clean estate |
| `unit_economics` | array | One entry per **declared** unit of delivered value (`[]` when none declared — then `COST-UNIT-004` must be present). Each: `{unit_name, per, unit_cost, unit_cost_prev, trend_pct, spend, spend_prev, volume, volume_prev, currency, spend_source, volume_source, basis}` — or `{unit_name, excluded_reason}` when the alignment contract in `unit-economics.md` §5 rejected it. **Both raw inputs for both periods are mandatory**: a unit cost whose numerator and denominator are not shown cannot be recomputed by the reader, and is therefore not auditable. Never annualised, never compared across customers, and never carrying a savings or indicative figure — it is the measure savings are judged *against*, not a saving |
| `deduplicated_overlaps` | integer | Findings annotated as overlapping a prior audit's cost finding via correlation.json |

### Validation and historical compatibility

The schema identifier remains `scoutflo-cost/v1`. Reports emitted by toolkit
`0.1.238` or later must explicitly include `observed_monthly_spend`,
`savings_pct_of_spend`, `unassessed_monthly_spend`, and `unit_economics`.
Earlier reports may omit those later additions; whenever a field is present,
its shape and arithmetic are validated regardless of version. An invalid or
missing `toolkit_version` cannot select the historical compatibility path.

Spend objects require a non-negative finite amount, a three-letter currency,
and their stated evidence fields. `observed_monthly_spend` requires `period`
and `source`; `unassessed_monthly_spend` requires non-empty `projects_or_targets`
and `reason`. Unknown amounts stay null; zero means measured zero.

For a positive USD spend denominator, `savings_pct_of_spend` must equal
`monthly_savings_identified_usd / observed_monthly_spend.amount * 100` to
0.01 percentage points. If spend is unknown, zero, or still in another currency,
the percentage is null. To report a converted denominator, state it in USD and
cite the billing export's conversion basis in `source`; never use an unstated
exchange rate. The validator can reconcile arithmetic, not authenticate a source.

Each assessed unit entry requires positive `per`, positive volumes, non-negative
spends and unit costs, both source strings, and the shared period/scope `basis`.
Both unit costs must reconcile with `spend / volume * per` (relative tolerance
one part per million); the signed trend reconciles to 0.01 percentage points.
A zero previous unit cost has a null trend rather than division by zero.
An excluded entry names `unit_name` and `excluded_reason` and carries no computed
cost/volume/spend values. An empty array requires the `COST-UNIT-004` enablement
finding. Neither unit entries nor `COST-UNIT-*` findings carry native or indicative
savings. A valid shape cannot prove that two live measurement windows align;
the auditor must verify the alignment rules in `unit-economics.md` before emitting.

The two counts (`_with_native_figure` vs `presence_fact_`) MUST be reported
separately so the reader never mistakes the summed dollar figure for the whole
story when many opportunities have no number.

## Finding object fields

| Field | Type | Required | Meaning |
| --- | --- | --- | --- |
| `id` | string | yes | `COST-<PROV>-NNN`, stable, never reused |
| `title` | string | yes | One line naming the opportunity, no secrets |
| `provider` | string | yes | Provider slug, one per cost lane: `aws`, `azure`, `gcp`, `kubernetes`, `datadog`, `digitalocean`, `signoz`, `newrelic` |
| `area` | string | yes | Always `cost-optimization` |
| `signal` | string | yes | Kebab-case class: `rightsizing`, `commitment-coverage`, `idle-resource`, `unattached-storage`, `snapshot-sprawl`, `over-provisioned-requests`, `metric-cardinality`, `log-volume`, etc. |
| `status` | string | yes | `validated-live`, `configured`, or `blocked` (same vocabulary as the scored schema) |
| `affected` | array | yes | The concrete resource(s): id, name, region/zone, size — never a vague scope |
| `resource_ids` | array | from 0.1.262, on every counted row | The provider's own IDs or ARNs for the resources in `affected`: non-empty strings, no whitespace, no size or type text. Required and non-empty from `toolkit_version` 0.1.262 on every counted row (a `savings_range` and no `double_count_of`); allowed on any other finding. Older files may omit it; when present it is validated |
| `estimated_monthly_savings_usd` | number\|null | yes | Present **only** when copied verbatim from a provider-native recommendation API; `null` for every presence fact. Never recomputed |
| `savings_source` | string\|null | yes | The provider API the figure came from (e.g. `aws-compute-optimizer`, `gcp-recommender`), or `null` when no figure |
| `evidence` | array | yes | ≥1 `{check, command, observed}`; the command is the real read-only call, `observed` is the trimmed real output |
| `recommendation` | string | yes | What to do, in one or two sentences |
| `utilization` | string | no | The observed utilization backing a rightsizing/idle finding |
| `basis` | string | no | **Required on any finding whose number came from a measurement window**: the exact basis, e.g. `p95 over 7d`, `max over 7d`, or `snapshot <ISO ts>`. One finding carries ONE basis — never mix windowed and snapshot rows in a single finding; split them so a snapshot is never read as a trend |
| `indicative_monthly_usd` | number\|null | no | A **third class** of figure: computed from the provider's own **published price for the SKU already on the bill**, applied to a quantity from the billing export or a provider API. A ceiling **before** committed-use, sustained-use and negotiated discounts. **Never** summed into `monthly_savings_identified_usd`, never annualised into a headline, and always rendered in its own column labelled "indicative, list price, before your discounts" |
| `indicative_source` | string\|null | no | **Required whenever `indicative_monthly_usd` is non-null**: the SKU and published price basis used, plus the single priced step it describes (e.g. `one tier down`, `one storage-class transition`, `premium-minus-standard rate delta`). Without it the figure is an unsourced guess and the validator rejects it |
| `assessable` | boolean | no | `false` when the resource **bills but could not be assessed** this run (unreachable cluster, denied scope). Its spend still appears in the context tables, so saying so is what stops billed-but-unchecked spend reading as healthy |
| `deduplicated` | boolean | no | True when correlation.json shows this overlaps a prior audit's cost finding |
| `intent` | object\|null | no | From 0.1.263, set when a declared `resource_intent` entry matches the row: `{reason, why, owner, review_by, applied, priced}`. `reason` is the declared intent (`standby`, `dr`, `backup`, `pre-scaled`, `accepted-tradeoff`); `owner` and `review_by` (`YYYY-MM-DD`) are `null` or `""` when not declared (the business-context projection writes `""`; both mean the same), and any other type (e.g. `false`) is rejected. `review_by` is the owner's calendar date compared with the UTC `run_date`, so near midnight a declaration may apply up to one day longer; `applied` is `true` while the declaration is in force (`review_by` null or on or after `run_date`) and `false` once it has expired; `priced` is `false` only when the row has no figure even without the declaration. `check-cost.sh` fails an applied declaration past its date or carrying any figure (`estimated_monthly_savings_usd`, `indicative_monthly_usd`, `savings_range`), a non-applied one that has not expired, an expired priced one with no `savings_range`, and an expired priced one whose `savings_range.rule` is `single-figure` or `midpoint` but which carries neither `estimated_monthly_savings_usd` nor `indicative_monthly_usd`. Older files are not judged |
| `service` | string\|null | no, any version | The owning service's `name` from the customer's `topology-export.json`, set by `cost-topology-names.sh` only when every `resource_ids` entry exactly matches a resource that one service owns there. `null` when no export entry matches, only part matches, or the resource is shared. Never filled from a name pattern or tag. Absent when no export existed |
| `service_source` | string\|null | no, any version | `topology` when `service` was matched; `topology-ambiguous` when the resources belong to two or more services (then `service_candidates` lists them, sorted); `null` otherwise |

`resource_ids` is the stable key for the savings ledger: the ledger joins a
finding id with its sorted resource IDs to follow one promised saving from run
to run, through applied, verified and realised. `affected` stays free text for
people (name, region, size); a renamed label or a new size in `affected` does
not break the key, and the IDs carry no prose. A presence fact with no savings
range may omit them.

## Field method (`toolkit_version` 0.1.257 and later)

A field audit showed the native-only total could not stop four failures: totals
that drifted from the rows between versions, a realistic case that counted
savings still waiting on a decision, rows that counted the same money twice, and
a first pass presented as a report before its scope was approved. Files from
0.1.257 on carry the fields below; older files may omit them, and any that are
present are validated.

**On every finding** (null where stated):

| Field | Type | Meaning |
| --- | --- | --- |
| `savings_range` | object\|null | `{low, realistic, stretch, currency:"USD", rule}` with low ≤ realistic ≤ stretch. `rule` is `midpoint` (realistic is the midpoint; an "up to X" is low 0, stretch X), `single-figure` (all three equal, e.g. a measured or provider-quoted figure) or `open-decision` (realistic **0**). Required on any finding with a native or indicative figure. A cost **increase** is a negative range |
| `figure_label` | string\|null | `provider-quoted` (only with a native `estimated_monthly_savings_usd`), `measured` (from live data on this estate) or `estimated` (a price-list or rule-of-thumb figure). Never unlabelled |
| `timing` | string\|null | `this-quarter`, `behind-commitment` (cash only after a commitment is rebalanced or ends) or `behind-retirement` (after a legacy system is retired) |
| `decision` | object\|null | `{question, owner, due, status: open\|decided}`. An open decision forces rule `open-decision` |
| `gate` | string\|null | The recorded customer rule the action waits on (log retention window, partner IP allowlist, data owner, per-client stage rule), or null when none is recorded |
| `double_count_of` | string\|null | The id of a counted row this one overlaps. Such a row stays visible but is left out of every total, and carries no `estimated_monthly_savings_usd` |

**In `summary`:**

| Field | Type | Meaning |
| --- | --- | --- |
| `report_status` | string | `draft` or `final`. `final` needs `scope_approved` |
| `scope_approved` | object\|null | `{by, at}`: who approved the scope table and when |
| `scope_coverage` | array | One row per area: `{area, share_of_bill_pct, grade: deep\|partial\|none, evidence, clean_results[], not_done[]}`. `deep` has nothing in `not_done`; `partial` and `none` say what is missing. Clean results are listed so silence never means "not checked" |
| `savings_build_up` | object | `{currency:"USD", low, realistic, stretch, rows, duplicates_excluded, by_timing:{this_quarter, behind_commitment, behind_retirement}, target_monthly_bill}`. Every total equals the sum of the counted rows; each timing bucket equals its rows. `target_monthly_bill` is null or `{amount, basis}` |
| `decisions_pending` | array | Exactly the findings with an open decision: `{finding_id, question, owner, due, holds_monthly_usd}`, where `holds_monthly_usd` is that row's stretch |
| `reliability_risks` | array | Risks found on the way (a full filesystem, a cache at 100% memory, an undersized NAT): `{title, affected[], evidence}`. Never priced; they are not savings |
| `revisions` | array | The freeze record: `{at, reason, low, realistic, stretch}` per change of the headline totals. Required when `report_status` is `final`; the last entry must equal `savings_build_up`, so a total that moves after freeze without a dated reason fails |

`monthly_savings_identified_usd` is unchanged: it still sums only provider-native
figures. The build-up is the business view beside it, and the report states the
realistic rule in words.

## Tracker comparison (`tracker-comparison.json`, 0.1.260 and later)

When the customer shares their own cost tracker, the run compares it with its
findings and writes `tracker-comparison.json` beside `findings.json`
(schema `scoutflo-cost-tracker/v1`). `report-standard/check-tracker.sh <run_dir>`
validates it; the workbook writer re-checks the combined range before printing it.
The tracker's dollar figures are declared context: they never enter
`estimated_monthly_savings_usd`, `monthly_savings_identified_usd` or `savings_build_up`.

| Field | Type | Meaning |
| --- | --- | --- |
| `schema` | string | `scoutflo-cost-tracker/v1` |
| `source` | string | The tracker file name |
| `read_at` | string | ISO time the tracker was read |
| `findings_run_date` | string | Equals `findings.json` `run_date`: a comparison belongs to one run |
| `items[]` | array | One per tracker row that names a resource (from `cost-workbook.py read-tracker`) |
| `items[].tracker_row`, `sheet`, `resource`, `action`, `tracker_monthly_usd`, `tracker_status`, `tracker_date` | | As read from the tracker; `tracker_monthly_usd` is null when the tracker gives none |
| `items[].label` | string | `done` (gone or applied), `done-not-applied` (marked done, still present live), `open`, or `keep` (the team keeps it on purpose) |
| `items[].verified` | boolean | True only when a live read this run backs the label. A `done` item the run could not read stays `verified: false` (claimed). `done-not-applied` is always verified |
| `items[].live` | string\|null | What the live read showed. Required for a verified `done` and for every `done-not-applied` |
| `items[].our_finding` | string\|null | The counted finding (with a savings range, no `double_count_of`) that covers the same resource |
| `items[].confirmed` | boolean | The owner confirmed this open item. Only an `open` item can be confirmed |
| `items[].extra_monthly_usd` | number | What the item adds beyond our findings. 0 unless `open`. With no matching finding, the whole tracker figure. With a match, the open items on that finding together add max(0, their tracker total − the finding's stretch): **the larger figure counts once** |
| `items[].note` | string\|null | Free text, such as an owner's comment |
| `totals` | object | `tracker`, `done`, `done_verified`, `done_not_applied`, `open`, `keep` (sums of `tracker_monthly_usd`) and `counts` per label; all equal their rows |
| `extra` | object | `confirmed` and `pending`: sums of `extra_monthly_usd` over confirmed and other items |
| `combined_range` | object | `{low, realistic, stretch, rule: "ours-plus-tracker-extra"}` = build-up low + confirmed; realistic + confirmed + half the pending extra (pending extra on a row of ours that waits on an open decision counts 0, as that row does); stretch + confirmed + pending. Pending items are the team's own planned actions not yet confirmed by an owner, so realistic takes half, as a midpoint |
| `disagreements` | array | `{resource, ours, theirs, why}` for every item where our method differs from the tracker's; `[]` when none |

The gate also refuses: an item whose resource is in a counted finding's `affected`
list but which is not linked to that finding (the same saving would count twice);
the same resource in two unmatched open rows; a verified `done` item still linked to
a finding we count as remaining; and a `keep` item linked to one of our rows without
a matching disagreement.

## The one hard rule (enforced by `check-cost.sh`)

`estimated_monthly_savings_usd` is non-null **only** when the number came
straight from a provider-native recommendation API response, copied verbatim —
never recomputed from raw metrics against a price table. A finding with a
non-null figure must carry a non-null `savings_source`. `monthly_savings_identified_usd`
must equal the sum of exactly the non-null `estimated_monthly_savings_usd`
values. A presence fact carries `null`, and is reported for its own sake (a
listed, named resource to review), never with a guessed dollar value. An
unverified number is worse than no number — it gets pasted into a budget.

## How `report.md` renders this

Per [report-template.md](report-template.md)'s cost/savings rule: the section
**leads with the savings summary line** (potential $/mo and $/yr, count *with* a
figure separate from count *without*, the single biggest lever), then a
per-provider ranked table (resource, region, signal, `$X/mo` or `—`), then the
top opportunities in What / Where / Why / How / Done-when shape, then the
evidence appendix. No Scorecard, no `**Score: /100**` line — those belong to the
scored audits only.
