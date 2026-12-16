# Cross-skill contracts & linkages

**Read this before adding or changing any skill.** This is the map of every
data/behavior contract that ties the plugin's skills together — what each
contract is, who produces it, who consumes it, the invariant that must hold, and
the **guard** that enforces it (a `ci/` gate that runs on every push, a
`tests/*.sh` suite run by `ci/run-tests.sh`, and/or a local `selftest/run.sh`
case). When you touch a producer, every consumer and its guard is your
responsibility; the guard is what stops the drift this document exists to
prevent.

Two enforcement layers:

- **CI gates + test suites** (in this repo) run on **every push/PR** and block
  the merge — this is the "checked by default" layer. `ci/structure-check.sh`
  composes the structural/behavioral gates; `ci/run-tests.sh` runs every
  `tests/*.sh` and `skills/*/tests/*.sh` (which exercise the *real* libs).
- **`selftest/run.sh`** (local-only, a sibling of this repo — not shipped) is the
  richer behavioral net: it builds fixtures, runs the real libs and scripts
  end-to-end, and locks every bug a past review found. Run it before shipping a
  behavior change: `sh ../selftest/run.sh`.

If you add a new contract, add a row here **and** its guard. If a guard here
names a gate/case that no longer exists, that is itself a defect.

Two more pre-ship steps apply to **every new or substantially changed skill, in
every lane (harness included)**, because the gates below check structure and
consistency, not judgment or semantics: (1) the **maintainer rubric review**
(kept outside this repo, per the governance principles) with its outcome
recorded in the maintainers' review ledger, and (2) **executing every SKILL.md
bash block in a fresh shell, in flow order, over a realistic sandbox** (both
audit-artifact layouts; the fail-closed paths of any doctor gate) — `sh -n` and
the cross-block gate cannot catch a semantically wrong command that parses
cleanly. One release shipped with every gate green while defects of exactly
these two classes existed; these steps are what caught them.

### On-Call depth: producer and consumer change map

This map names the contract owners for the expanded On-Call assessment. It is an
impact map, not a claim that a customer passed the checks or every live shape was
verified. Existing skill names, config keys, findings envelopes and source-audit
ownership remain compatible. The only fatigue addition is the separate native
history lane described in C17; historical fire-only artifacts remain readable.

| Contracts | Owner and consumer obligation |
| --- | --- |
| C1, C8, C16, C20 | The [On-Call catalog](../skills/audit-splunk-oncall/references/oncall-checks.md) owns eighteen scored checks and a separate non-scored SOC-008 observation. Reports, score history, audit-all and executive views retain scope, evidence gaps and end-to-end limits; the expanded check set is not score-comparable with the older seven-check set. |
| C2, C3, C9, C12, C13, C15 | The selected target, read-only credential, bounded collection and fresh environment rules apply to both [effective quality](../skills/audit-splunk-oncall/references/effective-quality.md) and [history quality](../skills/audit-splunk-oncall/references/history-quality.md). Optional denied reads block their lane; they do not require new config keys or permit setup-key fallback. |
| C4, C5, C7, C14, C21, C22 | Existing source-verified `correlation_affected` identity remains an additional On-Call service-join filter; C24 also requires qualified identity/generation bindings. Policy, team and opaque history references support local investigation; they are not application monitors, repository matches, duplicate-page proof or current root cause. Source audits continue to own source rule evaluation and destination selection. |
| C6 | The check catalog owns application of declared response, noise, staffing, future-horizon and timezone requirements. Missing objectives remain blocked; illustrative provider/SRE guidance never supplies an undeclared customer threshold. |
| C10, C11 | `audit-all`, scheduled runs and standalone invocation preserve the selected collection scope and partial history. Start, README, connection guidance and customer FAQ describe the same shipped capabilities and limitations. |
| C17 | Native history adds its own status, window, incident units, completeness and response denominators. The fatigue renderer preserves old fire fields and never synthesizes an AF-003 ratio or outcome label from incident history. |
| C18, C19 | Incident duration, assignments and policy counts establish neither billing savings nor a supported migration pair. These consumers retain their existing provider boundaries. |
| C23 | Failed, denied, unsupported and incomplete reads are evidence gaps. Only an evidenced scope or design decision can exclude a check; neither a fixture count nor an empty list completes the customer outcome. |

---

## C1 — Per-audit output: findings.json / report.md / report.html / inventory.json

- **Readiness display:** rollups respect an explicit `score.end_to_end: false`
  even when score and assessment coverage are both 100. Missing v2 readiness
  proof fails closed; an absent legacy v1 flag preserves historical rendering.
  A management-only On-Call score cannot certify device delivery.
  Score comparisons also require matching scope, not only matching scoring
  model/check-set. Missing historical scope and explicit `account` mean `full`;
  triage is incomparable with full. On-Call history retains scope, and both
  shared visual trends and audit-all's fresh-shell trend recipe enforce it.
  Human report and inventory views must preserve explicit subset scope as well;
  a complete collection within one selected path is not an account-wide catalog.
- **Producer:** every `audit-*` (except `audit-all`, `audit-cost` for inventory).
- **Consumers:** `audit-all`, `correlation-engine`, `cost-analysis`,
  `render-report-viz` (incl. the `exec-summary` mode — the top-of-report executive
  one-pager: worst findings across the estate, ranked severity-first → recoverable
  points → $ as an in-band tiebreaker, never a blended cross-domain score; see
  `report-standard/triage-mode.md` for the fast-pass doctrine + the `SCOUTFLO_TRIAGE`
  contract), `rca`, the history ledger.
- **Invariants:** evidence-aware audit emitters use `scoutflo-findings/v2`;
  `v1` remains readable for historical input and audit skills still in the
  staged migration. In both versions, `overall` reconciles
  with the scorecard (weight-normalized sum over included categories); weights
  sum 100; `severity_counts` = histogram of **non-suppressed** findings; every
  non-`info` finding carries a concrete `affected` resource; one **registered**
  ID prefix per audit; each run also writes `report.md`, `report.html`,
  `inventory.json` (`scoutflo-inventory/v1`), and appends exactly one line to the
  per-target `history.jsonl` ledger (append-only; trend/delta comparisons are
  valid ONLY across runs whose `scoring_model` + `check_set` match — an
  incompatible score must never leak into a trend; guarded by
  `tests/test-report-viz.sh` Test 7a).
- **On-Call history/lifecycle refinement:** `audit-splunk-oncall` replaces the
  same UTC date’s history row after validation and preserves other valid rows;
  malformed rows are quarantined. Score trends/deltas still require matching
  fingerprints. Finding lifecycle instead compares stable check IDs across
  earlier complete artifacts, even if their score models differ; absence is
  resolved only by a same-ID passing check. SSOT and executable recipe:
  `skills/audit-splunk-oncall/references/lifecycle.md`; regression guard:
  `skills/audit-splunk-oncall/tests/test-lifecycle.sh`.
- **Catalog integrity:** for artifacts emitted by this plugin version, every
  `checks[]` and `findings[]` ID must occur in the owning audit's explicit ID
  catalog. A `TOPO-*` observation is allowed only with zero recoverable points
  and `scoring_scope: "non-scored"`. Historical versions retain structural
  validation with a catalog-skip diagnostic; future versions require their own
  validator. The owner must name a shipped scored audit, never a filesystem path.
- **SSOT:** `report-standard/findings-schema.md`, `inventory-schema.md`,
  `report-template.md`, `severity-and-scoring.md`, `README.md`.
- **Guards:** `report-standard/check-findings.sh` (reconciliation, histogram,
  affected, enums — run by every audit + `tests/`), `check-report.sh` plus
  `tests/test-check-report.sh`
  (report.md/report.html/inventory reconcile), `ci/skill-completeness-check.sh`,
  the finding-ID prefix-registry check (see C9). Selftest: `layer_validators`,
  `report-real:*`.

Inventory activation is observed data: an absent activation field displays as
`unknown`, not `yes`; `tests/test-inventory-unknown-state.sh` guards the renderer
while preserving explicit true/false values. On-Call inventory also distinguishes
forward routing from upstream policy references.

## C2 — Output directory layout (single vs multi-target, and always-nested audits)

- **Producer:** an audit writes `<integration>/<date>/` for a single block, or
  `<integration>/<label>/<date>/` for a labeled list. **`signoz` and
  `kubernetes` ALWAYS nest two levels** (`signoz/<host>/`, `kubernetes/<context>/`)
  even as a single block.
- **Consumers (must glob BOTH one- and two-level):** `audit-all` roll-ups,
  `correlation-engine.sh` (`correlation_collect_findings`),
  `render-report-viz.sh` (`rollup` + `inventory-rollup`),
  `cost-analysis.sh` (`cost_analysis_aggregate_findings`). All skip
  `all/`, `cost-analysis/`, `cost/`, `doctor/`.
- **Invariant:** a one-level glob silently drops signoz/kubernetes/multi-target
  stacks — never regress a consumer to a single `*/` glob.
- **Run-folder readers:** every setup skill's findings loader and every
  audit's previous-run lookup pick only date-named folders
  (`-name '[0-9]*-[0-9]*-[0-9]*'`) under the resolved `<integration>[/<label>]`
  segment. Setup skills write their own `<integration>/setup-<date>/` work
  folder and large-path audits write `runs/`; neither is a run, and picking
  "the newest folder" without the filter breaks every run after the first
  setup (fixed in v0.1.217). No mechanical guard yet: the setup skills'
  pressure scenarios cover it.
- **Guards:** `ci/multi-target-parity-check.sh` (producers nest by `_SEG`),
  `ci/multi-target-consumer-check.sh` (the three aggregators dual-glob).
  Tests: `skills/correlation-engine/tests/`, `skills/cost-analysis/tests/`,
  `tests/test-report-viz.sh` (all carry a two-level fixture). Selftest:
  `layer_capstone` three-level dual-glob assertions.

## C3 — Target resolution (multi-target enumerator)

- **Azure fresh-shell reads and resume:**
  `skills/audit-azure/scripts/read-context.sh` resolves the same configured label,
  subscription and output segment for inventory, checks, cost and reports.
  Identity reads resolve subscription names only when unambiguous and verify
  the selected tenant before resource reads. `scripts/worklist.sh` in that skill
  preserves the selected run and date, claims resource rows by worker, and
  requires content-checked safe receipts before completion. These internal run
  files do not change the public date-based report layout. Guard:
  `tests/test-audit-azure-read-contract.sh`.
- **Scalar values:** the shared getter preserves explicit `false`, zero and
  quoted strings in both single mappings and selected list entries. YAML null
  and missing values are omitted by the mikefarah yq path. Unsupported yq
  implementations use the existing flat fallback; this does not promise full
  YAML typing in that fallback. Guard: `tests/test-config-scalar-values.sh`.
- **Contract:** every own-block `audit-*` **and** `doctor` resolve targets
  through `report-standard/toolkit-targets.sh` (`count`/`label`/`get`/`labels`/
  `kind`; no `yq` required — POSIX-awk fallback), select the current target via
  the `SCOUTFLO_TARGET` env var, and nest output by a resolved `<PREFIX>_SEG`. A
  single block resolves to exactly one target whose label defaults to the
  integration name (byte-identical to the pre-multi-target read).
- **Exemptions:** `audit-alertmanager`, `audit-prometheus` (they read the shared
  top-level `prometheus`/`alertmanager` blocks as a single mapping; a labeled list
  there would break `doctor` and the other readers). **`audit-lgtm` is NOT exempt
  (IMP-003, v0.1.209):** its own `lgtm:` block may be a LIST of self-contained
  stack entries (each with its own `runtime_mode`/`kubernetes_context` + flat store
  URLs `loki_url`/`tempo_url`/`mimir_url`/`victoriametrics_url`/`prometheus_url`/
  `alertmanager_url`/`vmalert_url`); it resolves the current stack via the enumerator
  (`SCOUTFLO_TARGET`) and nests output `lgtm/<label>/<date>/` (`LG_SEG`). The
  top-level `prometheus`/`loki`/… blocks stay single (for the two audits above); the
  multi-stack list lives under `lgtm:`. `doctor` also resolves the `lgtm` list
  per-stack (per-stack runtime-mode + store reachability rows).
- **Metrics-plane ownership boundary (v0.1.156/157, fixed):** within the shared
  metrics blocks, the **Prometheus server + rule-engine plane** (`prometheus.url`
  — scrape targets, `up`, TSDB, WAL/compaction, remote-write, config reload, rule
  health) is `audit-prometheus` (`PROM-*`); the **Mimir/VictoriaMetrics stores**
  (`mimir.url` / `victoriametrics.url` / `vmalert_url` — store reachability,
  queryability, multi-tenancy, ingestion freshness, ruler health, store
  cardinality) are `audit-lgtm` (`LGTM-001..004/006..008`, category "Metrics
  stores"). `LGTM-005` (scrape targets) is retired → `PROM-010/012`; the
  metrics-half of `LGTM-065` (Prometheus TSDB cardinality) → `PROM-030`. The two
  audits never double-score the same series. Guard: the maintainer review + the
  `layer_depth` selftest lock asserting `audit-lgtm` keeps `LGTM-006` and the
  "Metrics stores" category.
- **Splunk On-Call:** the public skills are `audit-splunk-oncall` and
  `setup-splunk-oncall`; their config key is `splunk_oncall`. Each target requires
  `api_id_env`, `api_key_env` and a known `team_slug`. Doctor verifies that exact
  team's identity at the fixed management origin. The setup-only
  `setup_api_key_env` is optional for audits and must never be their fallback.
  A successful team read does not establish complete visibility or alert delivery.
  Setup stores credential-bound plans, exact safe before/after state, attempt
  markers and readback receipts in private per-target `setup-<run-id>/` folders.
  Action/checksum confirmation, complete dependency reads, fresh drift checks and
  exclusive journals gate writes. Roster changes preserve the approved scheduled
  responder; retirement requires creation ownership and complete consumer checks.
  Routing values remain protected and are privately bound by value, not merely
  by variable name. Attended verification separates actual management reads from
  fresh UI-observed fields; neither substitutes for unobservable preservation.
  Native Alertmanager setup additionally binds the configured Kubernetes target
  and preserves the complete original receiver/configuration state. SSOTs:
  `skills/setup-splunk-oncall/references/team-description.md`,
  `team-rotation-workflows.md`, `policy-routing-workflows.md`,
  `attended-verification.md` and `alertmanager-source.md` in that same directory;
  matching suites under `skills/setup-splunk-oncall/tests/` exercise the literal
  recipes. These local setup artifacts never change the audit's finding schema.

- **Setup skills (v0.1.217):** `setup-lgtm`, `-aws`, `-azure`, `-gcp`,
  `-digitalocean` and `-sentry` resolve their live-safety-gate target (and, except
  setup-azure, their doctor target) through the same enumerator and `SCOUTFLO_TARGET`. On a labeled list they stop
  when `SCOUTFLO_TARGET` is unset or matches no label: a writing skill never
  falls back to the first entry.
- **Cost provider lanes (v0.1.238):** `audit-cost` remains an aggregator with no
  own connection block. Its AWS, Azure and GCP reference steps resolve their
  provider block through the enumerator and stop on an unselected or unmatched
  list label; each command uses the selected identity explicitly.
- **Unmatched label (v0.1.222):** every other label loop (each audit and
  `map-topology`) is followed by a stop: on a labeled list, a `SCOUTFLO_TARGET` that
  matches no label stops the block with the label list instead of using the first
  target. `rca` lists the labels and leaves its live probe off instead, because its
  doctor gate degrades to report-only (C21). A single block ignores
  `SCOUTFLO_TARGET` (it has one target), so `audit-all` can set one audit's label
  without stopping another.
- **Default-name token steps on a list (v0.1.223):** some check steps read one token
  per tool by its default name (PagerDuty, Datadog, ELK, Grafana, Groundcover, JSM, Zenduty, Sentry, GitHub, the DigitalOcean cost and map steps, and LGTM stacks that name their own `*_token_env`). On a list whose targets each name their own
  token variable, those steps stop and ask for one config per target, because they
  cannot tell whose token the default name holds; a list whose targets name no token
  variable runs as before (C13).
- **Enumerator, awk path (v0.1.223):** without yq, the first content line under a key
  decides list versus single block, and a `- ` line nested deeper (a block-style
  `teams:` list inside a target) is a value, never a new target. Before this, a single
  block with a nested list read as a list of targets on machines without yq.
- **Reference implementation:** `audit-azure` (`AZ_KIND`/`AZ_N`/`AZ_IDX`/
  `AZ_LABEL`/`AZ_SEG`).
- **Guards:** `ci/multi-target-parity-check.sh`; `tests/test-target-guard.sh` (every
  label loop in every skill is followed by a stop for its own integration; every
  distinct published guard run against two-target and single-block fixtures).
  Selftest: `layer_targets`
  (enumerator over single + labeled-list fixtures, both yq and awk paths), the
  doctor row-coverage case (a labeled list is iterated, not read as target 0).
- **Gotcha:** a script invoked standalone must locate `toolkit-targets.sh`
  **relative to its own `$0`**, never via `CLAUDE_PLUGIN_ROOT`/CWD alone (that
  broke `doctor` once — a missing enumerator silently made every block "absent").

## C4 — affected → correlation → rca

- **Producer:** `findings[].affected` names concrete resources (required for
  non-`info`).
- **Consumers:** `correlation-engine` joins overlaps (compatible current qualified service identity
  across targets) and cascades (shared-resource datastore→alerting chains);
  `rca` recomputes candidates from the exact selected target/resource/run date
  through the shared library (Phase 5), never a stale cached correlation.
  `cost-analysis` also recomputes overlap annotations for a current selected run;
  historical standalone reads retain the dated `correlation.json` path. Neither
  overlap annotation changes provider-native savings.
- **Invariant:** a non-`info` finding with no `affected` is unjoinable — rejected
  at the gate.
  On-Call `route-N` aliases are run-local display values, never persistent
  affected identities. Its lifecycle recipe rejects them in current artifacts
  and ignores historical aliases in resource deltas; correlation excludes them
  defensively without rewriting source files. On-Call additionally requires an
  explicit `correlation_affected` subset containing only source-verified canonical
  service identities. Absent/invalid declarations yield no join tokens, including
  for historical On-Call artifacts; bare policy/team slugs cannot corroborate
  another account. All integrations retain affected remediation identities; C24 adds qualified proof for cross-target joins.
- **Guards:** `check-findings.sh` (affected required). Tests:
  `skills/correlation-engine/tests/`. Selftest: `layer_capstone` (a shared
  qualified resource identity is detected as an overlap across a one- and two-level target).

## C5 — correlation.json shape (producer ↔ consumer field agreement)

- **Evidence state:** overlap/cascade/coverage claims use only observed open
  findings (`configured`/`validated-live`, with new/unchanged/regressed lifecycle).
  Missing status/lifecycle fields remain readable for legacy v1. Blocked,
  suppressed and resolved rows never support active claims. Raw counters retain
  all input rows. A zero-finding rerun writes an empty current result instead of
  leaving an earlier root-level `correlation.json` for consumers.
- **Producer:** `correlation-engine.sh` writes `overlaps[]`
  `{overlap_id:"OVL-<encoded-qualified-identity>", type, service, targets[], findings[{target,finding_id,title,severity}], recommendation}`
  and `cascades[]` (cascade IDs encode the source target and root finding ID)
  `{cascade_id, root_cause{finding_id,title,target,shared_resources}, effects[{finding_id,title,target,condition}]}`.
- **Consumers:** `render-report-viz overlaps` reads the saved artifact with the
  current selected-run snapshot check. `rca` Phase 5 and selected-run
  `cost-analysis` use the same shared candidate shapes after recomputing from
  validated current inputs; standalone historical cost analysis may read a
  date-matched saved artifact. The older `topology-guided-setup` helper also
  reads this shape but is not wired into setup execution and does not enforce
  current run/target bindings. It is not an approved automatic skip/dedup path:
  send candidates to the owning setup skill for explicit scope/evidence review
  and confirmed changes; never prune monitoring from these candidates alone.
- **Invariants:** consumers read **only** fields the lib writes — there is no
  `chain_length`/`services[]`/`skill`/`redundancy_level`/`root_cause.impact`/
  `effects[].step` (a phantom `chain_length` read once rendered "prevents
  null-step cascade"). `correlation.json` is **context-neutral**: business-context
  weighting happens in the consumers (`rca`, `cost-analysis`), not in the engine.
  `correlation.json` also carries `coverage[]` (see C14) and its counters; that
  section is likewise advisory — it never mutates a finding or its severity.
- **SSOT:** `skills/correlation-engine/SKILL.md` "What correlation.json contains"
  (must match the lib exactly).
- **Guards:** `skills/correlation-engine/tests/`,
  `skills/topology-guided-setup/tests/` (rationale uses `effect_count`, not
  `chain_length`). Selftest: `layer_capstone`.

## C6 — business-context APPLY chain

- **Producers:** `business-context` `bc_derive_json` →
  `~/.scoutflo/business_context.json` = `{environment, cost_sensitivity,
  critical_dependencies, environment_map[], service_slas[], resource_intent[],
  unit_metrics[], exclusions{accounts,regions,services,resources}, derived_at}`; `business-context-resolver` →
  `~/.scoutflo/computed_metadata.jsonl` (per-resource); the `.md` is the SSOT and
  a valid fallback source.
- **Import invariant:** `bc_import_file FILE [--confirm-replace]` validates and derives staged data before replacing either context file. Existing context requires explicit replacement consent, is backed up, and is restored if installation fails. Direct derivation preserves prior JSON on failure; dropped resource/unit declarations emit diagnostics. `skills/business-context/tests/test-business-context-import.sh` exercises these guarantees and the published fresh-shell recipes.
- **Consumers:** every scored audit's **Metadata Load** block (currently 20)
  loads the selected workspace layer
  (`business_context.json`, else the `.md` via the ssot-md fallback) **and** the
  per-resource layer (`computed_metadata.jsonl`) **together**. Markdown plus a
  resource cache reports `per-resource+ssot-md`; workspace parsing depends on
  the selected `BC_SRC`, not a mode label that could hide that source. It applies:
  exclude (`.exclusions` → `not-in-scope` with `not_in_scope_reason: "by-design"`, never a fail), escalate
  `critical_dependencies`, per-env `uptime_sla` from `environment_map` with
  per-service `service_slas` winning, `cost_sensitivity` ordering.
- **Design limit (D1):** one integration block is judged against ONE environment;
  do not mix environments across a block's labels (use a separate env/config file).
- **SSOT:** `docs/BUSINESS-CONTEXT-INTEGRATION-v0168.md` (the canonical block).
- **Guards:** `ci/business-context-parity-check.sh` (every audit reads the SSOT +
  names an apply behavior). Tests: `skills/business-context/tests/` and
  `tests/test-business-context-metadata.sh` (every published metadata fence,
  both workspace sources with/without resource caches, invalid-cache fallback,
  precedence and fresh-shell state). Selftest:
  business-context exclusions/SLA round-trip.
- **Ownership:** `/scoutflo:business-context` owns `business_context.md`;
  `/scoutflo:connect` proposes but never writes it (a resolver→connect dead-end
  loop was a real bug).

## C7 — topology-export.json → consumers

- **Producers:** `map-topology` → `topology-export.json`
  (`scoutflo-topology-export/v1`, `relationships[]` with `{from{name},to{name},relation}`);
  `map-repos` → `repo-map.json`.
- **Consumers:** `rca` (Phase 3 edge classification), `correlation-engine`,
  every audit's **Topology Readiness** section, and `render-report-viz`
  (`mermaid-topo` blast-radius graph, `topology-inventory` per-environment
  server/datastore inventory, `mermaid-mesh` typed/directional service map) — the
  render modes are read-only over the export and never write back to it.
  `audit-cost` (`report-standard/cost-topology-names.sh`, v0.1.263): exact
  `resource_ids` → service-owned resource match sets the optional finding fields
  `service`/`service_source`; a resource two services own is `topology-ambiguous`,
  never guessed; fail-soft. Guard: `tests/test-cost-topology-names.sh`.
- **Invariants:** edge semantics are fixed — `DEPLOYED_AS`/`PART_OF`/`ROUTES_TO`
  are **identity** edges (never a candidate cause); `CALLS`/`ServiceEntry` are
  **dependency** edges; the Cloud-Mode connections (`STORES_DATA_IN`/`CACHES_IN`/
  `PUBLISHES_TO`/`SUBSCRIBES_TO`/`CONSUMES`/`USES`-to-infra) are
  **resource-dependency** edges — legitimate candidate causes (a service's DB is
  a cause candidate) but never Traffic-map/`CALLS` rows, additive to the schema
  so pre-Cloud-Mode consumers ignore them safely; only reviewed edges export
  (Tier-C questions and unconfirmed low-tier candidates never do). `map-topology`
  emits the canonical `relationships[]`; consumers read `relationships[]` **and**
  tolerate a legacy `edges[]` shape as a fallback (older or hand-authored
  exports). The estate composer accepts both source shapes, so RCA preserves
  this compatibility through composition into its explicitly selected local
  `estate-topology.json`; it does not join unqualified names from a global export.
  `render-report-viz` retains its direct legacy fallback. The composed artifact
  preserves qualified endpoints and configuration/traffic tiers; it is separate
  from the unchanged server-import export, not a new server schema.
  `map-topology` is **per-target** (re-run per labeled kubernetes context or
  cloud target; one shared `topology.md` describes the wrong estate for the
  others).
  `resource_intent[]` and `unit_metrics[]` are **declared, never inferred**: both are
  parsed only from UNCOMMENTED, non-placeholder entries, both validate against a closed
  vocabulary (intent, and `source`) and drop anything outside it rather than passing it
  through, and a dropped entry is reported on stderr rather than left silent. A `query` is
  stored verbatim (jq does the JSON encoding) so a PromQL expression survives byte-identical;
  a YAML block scalar is rejected rather than stored as `">"`. With `unit_metrics` absent,
  `audit-cost` emits `COST-UNIT-004` and never infers a unit.
- **SSOT:** `skills/map-topology/references/scoutflo-export.md`.
- **Guards:** the G6 topology-readiness maintainer review; `rca`/`render-report-viz`
  edge handling; `tests/test-cloud-mode-aws.sh` (export-section + redaction +
  no-secret-calls locks).

## C8 — Topology Readiness headline string

- **Producer:** each audit's `report.md` headline
  `<r> of <n> critical services are ready for automatic Scoutflo correlation`
  (`report-standard/topology-readiness.md`); `check-report.sh` **rejects** any
  report whose topology prose contains the old `sync-ready` jargon.
- **Consumer:** `audit-all` greps that exact plain-language headline for the
  combined Topology Readiness table.
- **Invariant:** a consumer must never grep for `sync-ready` (a conformant report
  can't contain it → every target would read "readiness not recorded").
- **Guards:** `ci/audit-all-map-check.sh` (fails on `sync-ready` in audit-all),
  `check-report.sh`. Selftest: sync-ready contract case; pressure scenario
  `tests/pressure-scenarios/audit-all/stale-topology-readiness-line.md`.

## C9 — Config-key agreement (connect ↔ doctor ↔ audit) + prefix registry

- **Value agreement:** Doctor and the shared target getter preserve an explicit
  `false` setting rather than replacing it with a default. Doctor checks YAML
  tag support before choosing yq. `tests/test-config-scalar-values.sh` exercises
  real mikefarah yq, the flat fallback and a jq-backed yq implementation.
- **Contract:** for each provider, the `toolkit.yaml` keys the user is told to
  write (`connect/references/providers.md`), the keys `doctor.sh` reads, and the
  keys the audit reads must **agree** — a key one side reads but another never
  documents is drift (a provider that connects but doctor/audit can't read, or
  vice versa). Every audit's finding-ID prefix is registered exactly once in
  `findings-schema.md`.
- **Guards:** `ci/config-key-agreement-check.sh` compares top-level provider
  blocks in doctor and the config template; it does not compare their subkeys.
  `ci/optional-key-parity-check.sh` checks declared required/either-or keys in
  the template, while maintainer review and provider behavior tests check what
  connect, doctor and audits actually read. `ci/prefix-registry-check.sh` checks
  emitted prefix membership; registry uniqueness and ownership remain review
  obligations. `ci/coverage-check.sh` links template blocks to providers.md and
  audit discovery in connect/start. Catalog and audit-all map gates cover the
  remaining discovery surfaces. Selftest: config-key agreement + prefix-registry
  cases.

## C10 — audit-all coverage & scheduled runs

- **Contract:** every own-block `audit-*` (except the shared-backend exemptions)
  has a row in `audit-all`'s Phase-1 config→audit map; `schedule-audits`
  defaults to `audit-all`, so an unmapped provider is silently skipped by
  "audit everything" and scheduled runs using that default. An explicitly
  selected single-audit schedule invokes that skill directly. The own-block
  `lgtm` map or list queues `audit-lgtm` for each selected stack label. Legacy
  backend triggers remain supported; queue each selected target once.
- **Brief invariant:** `audit-all` emits exactly **one** combined Slack brief per
  run — titles-only and safe to leak (no evidence values, hostnames, endpoints) —
  and the redaction pass runs over the roll-up report and brief before any send.
  Its fresh-shell send resolves the selected environment's `slack.webhook_env`
  and imports only that value from the layered store or shell. An unavailable
  selected variable never falls back to an old default destination. Configured
  delivery is not a successful send receipt. Guard: `tests/test-audit-all-slack-selection.sh`.
- **Guards:** `ci/audit-all-map-check.sh` matches the actual config-key and audit
  columns; `tests/test-audit-all-plan-linkage.sh` exercises published discovery and
  selected stack labels with single/list and legacy triggers. The redaction lib tests
  (`skills/redaction/tests/`).

## C11 — Surface/catalog consistency

- **Contract:** every public user-runnable skill appears in the `start` catalog
  and `README`, with the catalog gate's documented internal-helper exceptions.
  Every audit except the `audit-all` orchestrator also appears in `connect`
  Step 1; setup and harness skills do not require provider-picker rows.
  `marketplace.json` description/keywords track `plugin.json`;
  the stated min CLI version is consistent across docs + `doctor.sh`.
- **Guards:** `ci/coverage-check.sh`, `ci/catalog-consistency-check.sh`,
  `ci/manifest-compat-check.sh`, `ci/min-version-consistency-check.sh`.
- **Directory metadata:** `icon`, `documentationUrl`, `supportUrl`,
  `privacyPolicyUrl`, and `termsOfServiceUrl` belong only in `plugin.json`.
  They are ignored by the supported v2.1.140 runtime; installation and the full
  component inventory were verified at that floor. Their validator support
  starts at v2.1.281, which is a contributor-tool version, not a new runtime
  minimum. The manifest gate checks the exact field allowlist, HTTPS references,
  and a packaged icon that cannot escape the plugin directory. Regression cases
  in `tests/test-manifest-compat-gate.sh` retain unknown-field, `displayName`, and
  marketplace-entry rejection. CI validates the actual metadata in an isolated
  `.claude-plugin/` fixture as well as the root marketplace; the metadata fixture
  does not validate skill content.

## C12 — Authenticated probes assert JSON (no HTML false-green)

- **Contract:** every *authenticated* HTTP doctor/verify probe captures
  `%{content_type}` and/or asserts a JSON body, so a 200 HTML SSO/login/SPA page
  fails closed. A deliberately status-only probe carries a `status-probe-ok`
  comment. (HyperDX: Personal API Access Key → Bearer → `/api/v2` (probe the
  app-proxy-doubled `/api/api/v2` too), never the ingestion key; SigNoz:
  `signoz-viewer` role. A 401/403 alone cannot identify credential type or prove
  that wider permissions are required.) Doctor's generic JSON account/query probes retain their
  bounded responses only in memory, require one expected JSON document and
  reject HTML, malformed responses, redirects and incomplete transfers. The GCP
  notification-channel list accepts omitted defaults (`{}`), or its documented
  `notificationChannels`, `nextPageToken` and `totalSize` fields with their
  expected types. An unrelated JSON wrapper or unexpected field fails; response
  validity does not establish that the whole notification catalog was read.
- **Guards:** `ci/content-type-probe-check.sh`,
  `skills/doctor/tests/test-json-status-memory.sh` (bounded transport, version
  refusal, one-document shape and transient-write canary),
  `skills/doctor/tests/test-doctor-safety-boundaries.sh` (GCP/DigitalOcean/GitHub
  JSON checks, GCP empty/list/page controls and invalid-wrapper/type refusals,
  plus GitHub user fallback). Selftest: HyperDX + SigNoz auth
  locks in `layer_depth`.

## C13 — Behavioral parity (scope / redaction / env-load)

- **Contract:** every `audit-*` wires the estate-sizing scope checkpoint, the
  secret-redaction discipline (secrets by key/name only, never printed/written),
  and sources the home-anchored secret store in its doctor gate. **`doctor` and
  every audit must resolve that store identically** via the layered resolver
  (`SCOUTFLO_ENV_FILE` → `./.scoutflo/env` → `$HOME/.scoutflo/env`) — a hardcoded
  `$HOME`-only path in one and the layered path in the other is a real
  doctor↔audit asymmetry on sandboxed/project-local surfaces. The store is the
  recommended source: a plugin process need not inherit exports from another
  terminal. A selected variable already exported to the plugin process is also
  supported; the store wins when both are present. `connect` writes the store for the operator
  with the shipped writer `skills/connect/scripts/addsecret.sh`, which resolves
  the store by the **same** layered ladder as the readers and stores each value
  single-quote-escaped as `export VAR='…'` — a re-run **replaces** that line
  (never appends a duplicate), the value survives a `$`/quote/backtick, the store
  stays `chmod 600`, and the value is never echoed. `doctor`'s env-missing hints
  point the operator at that same writer and name the precise cause when a token
  is present but not loading (missing `export ` prefix / malformed line /
  shell-only).
- **Every step that needs a secret (v0.1.223):** each block runs in a fresh shell, so the
  doctor gate's load of the store does not carry over. In the audits, `map-topology`,
  `map-repos` and `rca`, a step that did not already load the store reads from it only
  the secret it needs, never the whole file: a read of `printenv "$<name variable>"`
  reads that variable from the store or the shell (the store wins, as in the doctor); a
  read by the default name (or `doctl`, which reads `DIGITALOCEAN_ACCESS_TOKEN` itself)
  takes the value of the variable the single config block's `*_env` key names, is left
  unset when that variable is unset (`doctl` steps stop instead, so doctl never falls
  back to its own login), and is left exactly as before when the config names no
  variable (a note names the configured variable when it is unset). Those reads bring
  nothing else from the store (`SCOUTFLO_AUDIT_DIR`, `KUBECONFIG`, another environment's
  secrets); steps that already loaded the whole store (the doctor gates, a few check
  steps) are unchanged. In `audit-lgtm` a top-level store block is bound only when
  `lgtm` is not a list, since list stacks carry their own stores. Left out on purpose:
  `connect`, every setup skill (`setup-digitalocean` and `setup-gcp` compare the shell
  environment against the store; `setup-sentry` keeps its elevated-token bind),
  `migration-plan` (its multi-target plan reads every label), the Slack webhook in
  that original wave, and identity selectors such as key-file paths. The Azure
  and combined-brief steps now resolve their selected `slack.webhook_env` value
  in a fresh shell; they skip delivery if it is unavailable and cannot substitute
  an ambient default webhook. Guards: `tests/test-audit-all-slack-selection.sh`
  and `tests/test-audit-azure-read-contract.sh`.
- **Azure read and capture boundary:** inventory pagination remains on the fixed
  ARM origin and original collection path within the selected subscription.
  Responses stay in memory until a field projection omits receiver credentials.
  Failed, malformed, truncated or exhausted reads stop the dependent conclusion;
  they never become a healthy empty inventory or a zero-cost result. Explicit
  disabled state and full action-group resource IDs survive capture. Resource
  Graph continuation must reconcile with its declared total. Guard:
  `tests/test-audit-azure-read-contract.sh`.
- **Alertmanager capture boundary:** status embeds rendered YAML and may expose
  native VictorOps routing keys. Doctor validates this response in memory;
  the audit uses `skills/audit-alertmanager/scripts/project-config.sh` to project
  route structure and receiver metadata before output. The projection omits
  credential/URL values and rejects URI-bearing identity or matcher text.
  It cannot establish credential equality or complete omitted-field parity.
  Status reads disable curl configuration files and redirects, enforce response
  limits and require curl 8.4 or newer. Configuration projection additionally
  requires Python 3 with PyYAML before any provider read.
- **HyperDX preflight capture:** doctor retains its bounded alert probe only in memory,
  requires one JSON array/envelope with array data, and refuses old curl versions that
  cannot bound unknown-length responses. Authentication status alone does not identify
  a key type or justify wider access. An unreadable configured target remains blocked.
- **Preflight identity/auth boundaries:** a failed pinned AWS account check prevents
  downstream service reads; the configured GCP credential file is bound to its token
  subprocess. Missing authenticated credential names cannot send empty headers.
  A malformed secret store stops before provider reads without exposing shell
  diagnostics. Explicit metrics Basic pairs override bearer only on their own calls;
  incomplete pairs cannot fall back to another credential. ClickHouse probes require
  both a successful HTTP status and the exact read result.
- **Guards:** `skills/doctor/tests/test-doctor-safety-boundaries.sh` (full-script
  identity, credential-file, missing-name, malformed-store, Basic isolation and
  ClickHouse status regressions);
  `skills/doctor/tests/test-cost-probe-claims.sh` (metadata-only AWS cost proof,
  optional GCP failure semantics and evidence-bound access advice);
  `skills/doctor/tests/test-hyperdx-status-memory.sh` (no transient raw
  alert file, strict JSON shape, old-curl refusal and accurate auth limits);
  `skills/doctor/tests/test-alertmanager-status-memory.sh` (no raw
  status temporary file, malformed/refused responses and unsupported curl);
  `skills/audit-alertmanager/tests/test-config-projection.sh` (native and
  Operator shapes, credential-bearing text, nine literal fresh-shell status
  blocks, dependency failures and safe refusal);
  `skills/audit-alertmanager/tests/test-scope-contract.sh` (config-bound identity,
  loaded-rule sizing, isolated credential import and all SKILL command blocks);
  `skills/audit-alertmanager/tests/test-verification-workflow.sh` (fresh-shell
  reference reads, safe failures and evidence-before-completion rule batches);
  `skills/redaction/tests/test-oncall-redaction.sh` (known On-Call
  credential headers, incoming URL credentials and the canonical findings adapter),
  `ci/scope-checkpoint-check.sh`, `ci/redaction-parity-check.sh`,
  `ci/env-load-parity-check.sh` (asserts the layered resolver in every `audit-*`
  **and** in `doctor.sh`), `ci/leak-scan.sh`,
  `tests/test-connect-addsecret.sh` (writer round-trip incl. special chars,
  replace-not-append, no value leak, `chmod 600`, bad-name/empty rejection),
  `tests/test-doctor-env-hints.sh` (the three env-missing hint branches),
  `tests/test-store-token-import.sh` (every secret read in an in-scope step takes its
  value from the configured variable; published preludes run against the store ladder,
  custom names, unset names, lists, a malformed store, doctl and LGTM stacks).
  Selftest: `layer_parity`.
- **Durable scope (v0.1.238):** cost sizing records measured lower bounds and
  uncensused catalogs; an unknown count must trigger a scope decision, never
  become zero. Cost and Kubernetes persist a fixed-run worklist, bind resume to
  the selected targets, retain successful evidence before marking work done,
  and refuse final publication while required work remains pending. Kubernetes
  sizes the selected context and persists that count for fresh-shell steps.
  Alertmanager counts successful loaded alert-rule and receiver responses at its
  checkpoint. Its large-rule worklist requires a fresh matching scope receipt and
  refuses unresolved exclusions; it binds endpoints and selected rule identities.
  Collection and attended, hash-bound review precede completion. Saved observations
  remain dated evidence: resume does not revalidate completed rules or bind a
  credential generation. Missing or changed saved evidence prevents completion.

## C14 — Cross-tool coverage correlation (a gap in one tool covered by another)

- **Source eligibility:** C5's observed/open filter runs before the coverage
  heuristic, so an unknown responder requirement cannot become a real monitor
  gap. Non-scored observations require an explicit `coverage_gap` object with a
  nonempty `signal`; their prose alone is not a coverage-gap declaration.
- **Producers:** every audit's `inventory.json` records its **active** monitors/
  alerts (`kind` + `covers` + `enabled` + `routes_to`); an audit's coverage-gap
  findings carry the affected resource in `affected[]`, and MAY carry an optional
  `coverage_gap: {signal, kind}` (findings-schema) that names the exact signal so
  the engine identifies the gap without the area+title heuristic and words the
  reframe against that signal.
- **Consumer:** `correlation-engine.sh` (`correlation_collect_coverage` +
  `correlation_find_coverage`) joins each coverage-gap finding against **other**
  providers' active, routed monitors and writes a `coverage[]` array +
  `total_coverage_*` counters to `correlation.json`; `render-report-viz overlaps`
  renders the "Cross-tool coverage" subsection, `rca` Phase 5.5 reframes, and
  `audit-all` §7 surfaces it.
- **Invariants:** advisory only — **never** mutates `findings.json` or an
  audit-owned severity. An item counts as active coverage only when its `kind` is
  an alerting/monitor type that watches its `covers` resource — one of `monitor`,
  `alarm`, `alert`, `alert_rule`, `alert_policy`, `log_alert`, `activity_log_alert`,
  `uptime_check` (routing/muting/delivery kinds like `receiver`/`silence`/`route`/
  `escalation_policy`/`notification_channel` never count) — literal `enabled == true`, and
  `routes_to` names a real receiver. This kind list is the SSOT the `active()` filter
  in `correlation-engine.sh` must match; adding a provider that emits a new alerting
  kind means updating both.
  A `covered-elsewhere` verdict requires exact qualified identity and current
  generation evidence under C24, and is worded **single-tool-dependency**, with
  actual signal/query equivalence still requiring verification. Bare names and
  fuzzy matches remain `unmappable`. `true-gap` is permitted only within the
  nonempty declared expected set when all target inventories are complete;
  missing, blocked, partial or subset reads cannot establish absence.
  Every `covered_by` entry names an inventory item present in this run.
  Prometheus `covers` values come from observed service labels or a verified
  job-to-service mapping. Unknown mappings stay unknown. Its `routes_to` may
  name only a successfully observed Alertmanager next hop; this does not prove
  eventual notification delivery.
  On-Call routing, escalation and responder findings are not missing-monitor
  findings. Exclude them from this monitor-coverage reframe even when they name
  a verified service or supply `coverage_gap`; a monitor routed to an unstaffed
  policy does not repair that policy. They still participate in evidence-bound
  overlaps and cascades under C4/C5.
- **SSOT:** `skills/correlation-engine/SKILL.md` (`coverage[]` schema, must match
  the lib) and `report-standard/inventory-schema.md` (`covers` = canonical service
  name when known).
- **Guards:** `ci/multi-target-consumer-check.sh` (locks the coverage collector to
  the two-level `inventory.json` glob), `skills/correlation-engine/tests/`
  (covered-elsewhere / true-gap / disabled-excluded + `coverage_gap.signal` cases).

## C15 — Required vs optional config keys (per provider)

- **Optional probes:** `gcp.cost_checks: false` skips both Recommender families
  while retaining the Monitoring preflight, for single and labeled targets.
  `tests/test-config-scalar-values.sh` verifies the actual Doctor call list and
  keeps the missing-setting default distinct from an explicit false value.
- **Contract:** each provider's config keys have a required/optional shape the
  operator-facing surfaces must reflect: a genuinely **required** key is present
  and uncommented in `templates/toolkit.yaml.example`; an **either-or lane** (e.g.
  ClickStack = ClickHouse **or** HyperDX; at least one) keeps ≥1 member uncommented;
  a genuinely optional key is commented or absent. This is the sub-key granularity
  that block-level C9 (`config-key-agreement`) does not see — it is the class behind
  the ClickStack HyperDX-only blocker (the setup surface called a lane optional while
  the audit hard-required it).
- **SSOT:** the declaration embedded in `ci/optional-key-parity-check.sh` (kept in
  lockstep with each audit's doctor gate).
- **Guard:** `ci/optional-key-parity-check.sh` asserts the template matches the
  declaration (required keys uncommented; each `oneof` lane has a member). Its scope
  is the operator-facing declaration + template; the audit-side enforcement of the
  same optionality is the skill's own doctor-gate behavior + the maintainer review.
- **Setup-only requirements (v0.1.217):** `setup-digitalocean` needs
  `digitalocean.team` (a team UUID, or `personal`), and `setup-sentry` needs its own
  config block with a write-capable token and `tier: elevated`. Both stay commented
  or absent in the audit-facing template; the connect guide documents them.

## C16 — Evidence-aware check ledger, readiness, and assessment coverage

- **Producer:** each v2 audit writes one `checks[]` row per stable catalog check,
  including pass and not-in-scope rows that do not become findings.
- **Consumers:** `check-findings.sh`, `render-report-viz.sh`, the scorecard,
  Slack brief, and `history.jsonl`.
- **Invariants:** `blocked` means unassessed and never counts as a verified
  failure; readiness is calculated only over unsuppressed pass/partial/fail
  checks; assessment coverage is assessed/applicable; every partial/fail/blocked
  row has a same-ID finding, every readiness finding points back to one such
  row, and pass/not-in-scope rows cannot carry open findings; deliberately
  non-scored findings explicitly declare `scoring_scope:non-scored`, have no
  check row, and recover zero points; an active exemption is represented by
  `suppressed:true` plus `suppression_reason` on the original partial/fail row
  and a same-ID lifecycle=suppressed finding; blocked and suppressed findings
  recover zero readiness points; a run with no scored checks is `unassessed`
  with `overall:null`; end-to-end requires 100% assessment coverage.
  Raw score deltas and trend points are comparable only when `scoring_model` and
  `check_set` match. Customer reports render `report_lanes` through the
  deterministic `Findings by purpose` view; the two lanes never create a second
  score or duplicate the detailed finding evidence. Each `checks[].category` is
  emitted from the **SKILL scorecard** category names, **not** the reference
  check-catalog's Category column — so the catalog's Category column is kept
  byte-identical to the scorecard purely as trustworthy documentation, and a
  catalog↔scorecard drift is a documentation-consistency issue, **not** a scoring
  one (proven: aws/grafana shipped and live-passed `check-findings.sh` for many
  releases *with* a mismatch). Fold each scope-guardrail catalog row into the
  scored category the scorecard lists its ID under.
- **Design limit (D2):** the catalog↔scorecard category-name match is guarded by
  the maintainer review + a maintainer-run mechanical aggregate check (extract
  each audit's distinct scored-row categories, confirm each ∈ its scorecard),
  **deliberately not a CI gate** — a robust POSIX-sh check is brittle against
  metric-reference appendix tables that share the `| PREFIX-NNN |` row shape
  (e.g. `audit-lgtm`'s PostgreSQL/Kafka/Redis datastore table) and against
  column-order variance across skills, so a gate would risk false-positive CI
  blocks for a non-scoring concern. Selftest `layer_depth` locks the specific
  categories a past drift touched.
- **SSOT:** `report-standard/findings-schema.md` and
  `report-standard/severity-and-scoring.md`.
- **Guards:** `report-standard/check-findings.sh` and
  `tests/test-check-findings.sh`; renderer and report-lane parity are covered by
  `tests/test-report-viz.sh` and `tests/test-check-report.sh`; prompt-level
  roll-up and Slack consumers are covered by `tests/test-v2-consumer-safety.sh`.

## C17 — Alert-fatigue analysis (non-scored: configuration, fire history and native incident history)

- **Producer:** `skills/alert-fatigue/lib/alert-fatigue.sh` (`alert_fatigue_run`)
  writes `${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}/alert-fatigue.json`
  (`scoutflo-alert-fatigue/v1`, `scoring_scope: non-scored`). Empty reruns replace
  stale output with empty config evidence and explicit measured gaps. **Config tier** (from
  the audits' `findings.json`): `AF-001` (noise concentration), `AF-002` (cross-source
  overlap candidate: a service with alerting-noise findings from ≥2 target dirs, not evidence of duplicate pages or delivery), `AF-007`
  (fatigue anti-pattern histogram). Blocked/unknown/deferred and resolved/suppressed
  findings cannot establish current noise; absent legacy fields remain accepted.
  On-Call overlap joins require the explicit source-verified `correlation_affected`
  subset; local object names and route aliases remain remediation details only.
  Artifact-directory identities retain distinct labeled and legacy structured
  targets, consistently in the collector and report enrichment.
  **Measured fire-history tier** (from an optional
  `fatigue-signals.json`, else `not-in-scope`): `AF-004` (reachability — objects that
  reach nobody), `AF-005` (measured volume/flapping/top-offenders by fatigue impact),
  `AF-006` (chronic/stuck). **Incident-feed tier:** `AF-003` (alert-to-incident ratio),
  computed from compatible populations in `fatigue-signals.json` `.incident_feed`
  or an operator `fatigue.json`, else `not-in-scope`. A supplied ratio does not
  establish response latency, actionability or recall. Those require verified
  transitions and sample denominators, reviewed outcome labels or independent
  missed-event evidence respectively.
- **Native On-Call history producer:** the bounded read-only recipe and semantic
  contract live in
  [history-quality.md](../skills/audit-splunk-oncall/references/history-quality.md).
  It writes `oncall-history.json` beside the exact target/date `findings.json`.
  The roll-up validates target/date, schema, window, provenance and completeness
  locally before summarizing; it never fetches provider data. An invalid present
  artifact becomes an explicit blocked native summary. Optional absence remains
  not in scope and does not erase valid fire history.
  **Additive AF-005 fields:** `incident_history_status`
  (`measured|blocked|not-in-scope`) and `incident_history[]`. Existing AF-005
  `status`, `total_fires`, `objects_with_history` and fire rankings retain their
  original meaning. Each valid native summary carries `target`, `generated_at`,
  `window` (start/end and query phases), `status`, `complete_window`,
  `collected_incidents`, `observed_incidents`, `population_incidents`,
  `expected_incidents` and `count_unit: incidents-started-in-window`. Observed
  incident measurements include only verified starts strictly inside the window.
  Collected counts and missing/outside-start diagnostics expose excluded rows;
  selected duty and context observations retain their independent scope. Accepted
  timestamp precision is preserved through query, resume binding and measurement.
  An incomplete or rejected cohort has no population total. `provider_alert_count` uses the separate unit
  `alerts-received-over-incident-lifetime`; it is not a source-window event count,
  notification attempt or human receipt. `response` carries observed counts,
  `ack_samples`, `resolution_samples`, missing/unverified transitions and means
  named `mean_*_seconds_observed_subset`. Zero samples cannot produce a measured
  mean. Recurrence and assignment projections are review candidates, not proof
  of false positives, off-hours interruptions or unfairness.
  The renderers show this lane even when fire-history `status` is `not-in-scope`;
  both formats preserve window, units, completeness, sample counts and explicit
  limitations. Markdown and HTML also surface supplied recurrence, incident
  assignments, duty windows and selected original-context observations with
  their units, scope and unknowns. Neither adds native incident counts to fire totals or generates
  AF-003 populations from the provider's lifetime alert count.
- **Second producer — the fire-history collection lane (in the SKILL, not the lib):**
  the `alert-fatigue` skill makes **read-only** per-provider fire-history + incident-feed
  reads and writes `${SCOUTFLO_AUDIT_DIR}/fatigue-signals.json`
  (`scoutflo-fatigue-signals/v1`: `signals[]` + `provider_coverage[]` + optional
  `incident_feed`). The provider calls happen in this audit-lane, per
  [skills/alert-fatigue/references/fire-history-reads.md](../skills/alert-fatigue/references/fire-history-reads.md);
  the roll-up **library** still makes zero provider calls (it only reads local files).
  The collection workflow harness `skills/alert-fatigue/lib/collection-workflow.sh`
  selects one configured target, invokes fresh doctor/identity checks per batch,
  and binds an immutable plan, target, observation window, object list and selected
  credential generation. Private salted credential fingerprints are checked before
  preflight, result reuse and assembly; changed credentials require a new run.
  Legacy single-target credential defaults follow their owning audits; explicit
  missing custom names cannot fall back. DigitalOcean retains its owning config
  audit lane outside the native history harness.
  Private job claims and verified-result hashes allow unchanged completed work
  to resume; changed input or ambiguous claims stop reuse. Fixed provider queries
  remain in the reference recipes. Prometheus sampled active-since values are
  observations, not exact fire counts, episode counts or continuous stuck duration.
  Publication still obeys the shared calendar-date validator; an interrupted run
  cannot relabel older measurements as today's evidence.
  Each provider carries `provider_coverage[].verification` (`spec-only` until a first
  live run confirms its flagged fields, then `live-verified`; ledger + per-provider
  checklist in fire-history-reads.md § Live-verification). **Before the roll-up
  analyzes it**, both the lane and the runtime entry point validate `fatigue-signals.json` with
  [report-standard/check-fatigue-signals.sh](../report-standard/check-fatigue-signals.sh)
  (schema, field types, existing UTC `generated_at` bound to the requested run date,
  stated window, nonnegative counts, the `off_hours_fires ≤ fires` bound, reason-on-`verify-pending`,
  and the never-fabricate cross-check that every supplied `source_finding_ids` exists
  even when this run has no findings). Standalone observations may omit IDs;
  historical missing measurement provenance is blocked, not silently upgraded.
  Missing optional input stays unmeasured. Invalid present input produces a fresh
  blocked canonical result and nonzero exit, clears prior generated Markdown/HTML,
  and preserves the input for correction. Selected operator counts are validated
  too. Unknown/blocked metrics render as such; true measured zero stays zero.
  Date binding and v1 ID existence do not establish same-instant observations or
  a cross-account service mapping.
- **Consumers:** `audit-all` Phase 3.6 runs it after correlation; the report
  renderer `render-report-viz.sh` (`alert-fatigue` + `alert-fatigue-html` modes)
  turns `alert-fatigue.json` into the report §7 markdown section and a standalone
  `alert-fatigue-report.html` dashboard — a worst-first "top offenders" view where
  each noise finding shows problem → exact fix, joined from the home `findings.json`
  for the `recommendation`/`remediation` (never re-derived or re-scored). The
  standalone `alert-fatigue` skill renders the same into `alert-fatigue-report.md`.
  The file is otherwise terminal (nothing scores it).
- **Invariants:** **the roll-up library makes zero provider calls** — it reads only
  local files (per-audit `findings.json`, same dual-glob + roll-up-dir skip as
  `correlation-engine`, plus the optional `fatigue-signals.json`); the fire-history
  collection lane's reads are **read-only** (GET / read-by-POST, never mutate).
  **Never mutates a finding or its severity and never re-scores** — every
  `source_findings[].finding_id` exists in this run and its noise is scored once in its
  home audit. **Never fabricates a measured number:** a tier with no data is
  `not-in-scope`/`verify-pending`, never guessed (AF-003 without comparable populations;
  AF-004/005/006 fire metrics without `fatigue-signals.json`; a provider marked
  `verify-pending` in `provider_coverage[]`). Native AF-005 history status is
  independent. Off-hours requires event time, declared timezone/business hours
  and the relevant event unit, or a verified native measure whose definition
  matches that policy. Assignment counts alone do not establish interruptions.
  **AF-004 reports its
  coverage denominator** (`objects_seen` vs `measured_objects`): when routing was resolved for
  only a subset, the report says so, so "N cannot reach a human" never implies the whole estate
  from a partial read. A `spec-only` provider is surfaced in the report's fire-history coverage
  line so the measured tier is never presented as live-battle-tested when it is not. `AF` is a
  registered **non-scored** prefix (findings-schema), like `COST`.
- **SSOT:** `skills/alert-fatigue/SKILL.md`; the fire-history read spec +
  `fatigue-signals.json` contract in `skills/alert-fatigue/references/fire-history-reads.md`;
  native history fields and interpretations in
  `skills/audit-splunk-oncall/references/history-quality.md` and its literal
  `scripts/history.sh` summary recipe.
- **Guards:** `skills/alert-fatigue/tests/test-collection-auth.sh` (credential swaps,
  exclusive binding, missing legacy bindings, token defaults and DigitalOcean lane);
  `skills/alert-fatigue/tests/test-collection-hash.sh` (failed or malformed hashes
  and failed credential streams refuse publication and preserve prior evidence);
  `skills/alert-fatigue/tests/test-collection-workflow.sh` (selected-target
  preflight, immutable resume, owned claims, integrity checks and exact outgoing
  Prometheus selectors, including quoted identities);
  `skills/alert-fatigue/tests/test-alert-fatigue.sh` (run by
  `ci/run-tests.sh`: storm detection, noise selection incl. exclusion of non-alerting
  findings, non-scored + cites-source-IDs, the `fatigue.json` ratio path, **and the
  measured tier — AF-004 reachability, AF-005 fatigue-impact ranking, AF-006 chronic,
  AF-007 histogram, live-feed AF-003, verify-pending coverage, and never-fabricate when
  signals are absent**); `skills/alert-fatigue/tests/test-current-inputs.sh`
  (runtime validation, stale/phantom/malformed/impossible inputs, current blocked
  reruns, operator counts, On-Call identity subsets, legacy targets, reserved labels,
  and status-aware HTML); `report-standard/check-fatigue-signals.sh` + `tests/test-check-fatigue-signals.sh`
  (validate the model-produced `fatigue-signals.json`: schema, field types incl. the `//`-bool
  trap, off-hours≤fires, reason-on-verify-pending, and the never-fabricate source-id cross-check);
  `tests/test-report-viz.sh` Tests 12–17 (the renderer joins each cited noise finding to its exact
  fix, orders worst-first, renders the measured tier + coverage line + spec-only caveat, stamps a
  triage run so a subset is never read as a full assessment, and the exec-summary ranks
  severity-first with `$` as an in-band tiebreaker — never promoting a lesser finding);
  `skills/audit-splunk-oncall/tests/test-history-quality.sh` (bounded native
  collection and safe summaries), `skills/alert-fatigue/tests/test-oncall-history.sh`
  (current target/date consumption and separation from fire history),
  `tests/test-oncall-history-rendering.sh` (complete, partial, zero, malformed,
  escaped, legacy fire-only and mixed native/fire reports);
  `ci/prefix-registry-check.sh` (`AF` registered);
  `ci/catalog-consistency-check.sh` (alert-fatigue is a documented internal
  helper). Selftest: `layer_depth` alert-fatigue lock.

---

## Gate & test index (kept honest by `ci/contract-map-check.sh`)

Every gate `ci/structure-check.sh` composes is listed here; `ci/contract-map-check.sh`
fails the build if a composed gate is missing from this file or if this file names
a gate that does not exist — so the map cannot silently drift from reality.

Manifest validation runs outside the composed structure gate: `ci/plugin-validate.sh` strictly validates the explicit marketplace manifest and the actual plugin manifest/assets with its README in an isolated fixture. It rejects OS metadata and all validator failures; contributor context is not runtime plugin content. Tests: `tests/test-plugin-validate.sh`.

Structural / linkage:
`ci/anchor-check.sh` (every `skill#anchor` resolves) ·
`ci/crossblock-check.sh` (no fenced block reads an undeclared cross-block var, no inline write command reads another block's variables, and no setup-skill undo step is a one-line note) ·
`ci/coverage-check.sh` (every audit in connect + start; every template block has a providers.md source) ·
`ci/remediation-map-check.sh` (every remediation pointer resolves to a real skill#anchor + catalog ID) ·
`ci/skill-completeness-check.sh` (per-lane structural markers) ·
`ci/manifest-compat-check.sh` · `ci/min-version-consistency-check.sh` ·
`ci/catalog-consistency-check.sh` (README + start; marketplace/plugin) ·
`ci/liveness-readonly-check.sh` · `ci/audit-dir-check.sh` (output paths via `SCOUTFLO_AUDIT_DIR`) ·
`ci/named-section-check.sh` (every `(cookbook: "...")` resolves) ·
`ci/config-key-agreement-check.sh` (**C9** — doctor KNOWN_BLOCKS == configurable template blocks) ·
`ci/optional-key-parity-check.sh` (**C15** — per-provider required keys + either-or lane contracts reflected in the template) ·
`ci/prefix-registry-check.sh` (**C1/C9** — every emitted finding-ID prefix is registered) ·
`ci/audit-all-map-check.sh` (**C8/C10** — every own-block audit mapped in audit-all; no `sync-ready` jargon) ·
`ci/command-ref-check.sh` (every `${CLAUDE_PLUGIN_ROOT}`-relative `*.sh` reference in a SKILL/reference doc resolves to a shipped file; the demoted `scoutflo_addsecret` helper never appears as a runnable recipe line) ·
`ci/contract-map-check.sh` (**this file** — the map stays honest).

Behavioral parity:
`ci/scope-checkpoint-check.sh` · `ci/redaction-parity-check.sh` ·
`ci/business-context-parity-check.sh` (**C6**) · `ci/env-load-parity-check.sh` (**C13**) ·
`ci/content-type-probe-check.sh` (**C12**) ·
`ci/multi-target-parity-check.sh` (**C2/C3** — producers) ·
`ci/multi-target-consumer-check.sh` (**C2** — the three aggregators dual-glob).

Output correctness (run by every audit + `ci/run-tests.sh`):
`report-standard/check-findings.sh` (**C1/C4/C16**) · `report-standard/check-report.sh` (**C1/C8/C_M**) ·
`ci/leak-scan.sh` (**C13**).

Behavioral test suites (real libs, run by `ci/run-tests.sh`):
`skills/correlation-engine/tests/` (**C2/C4/C5**) · `skills/cost-analysis/tests/` (**C2**) · `skills/alert-fatigue/tests/` (**C17**) ·
`tests/test-report-viz.sh` (**C2/C16**) · `tests/test-check-findings.sh` (**C16**) · `skills/business-context/tests/` (**C6**) ·
`skills/topology-guided-setup/tests/` (**C5**) · `tests/test-multi-target-enumerator.sh` (**C3**).

Local behavioral net (not shipped): `../selftest/run.sh` — one case per contract above,
each tagged with its `Cn` id; run before shipping a behavior change.

## When you build a NEW provider integration

Follow `../integration-kit/PLAYBOOK.md`. Every contract above applies; the ones a
new provider most often breaks: C1 (schema + registered prefix), C2/C3
(multi-target output + resolver), C6 (Metadata Load block — copy the canonical
one verbatim), C9 (providers.md ↔ doctor ↔ audit keys), C10 (audit-all map row),
C11 (connect/start/README/template). A provider with a setup skill also needs its
finding IDs in `docs/finding-remediation-map.json` and its prefix in
`ci/remediation-map-check.sh`; every audit needs one catalog sample in
`tests/test-finding-catalog.sh`. Run all four gates + the selftest before the
PR; the live smoke against a real estate is a hard merge gate (`AGENTS.md`).

## C18 — Cost lane (scoutflo-cost/v1 + the non-scored *OPT sections → the cost roll-up)

- **Producers:** `audit-cost` emits `cost-findings.json`
  (**`scoutflo-cost/v1`**, per [report-standard/cost-schema.md](../report-standard/cost-schema.md):
  ranked savings, `COST-<PROVIDER>-NNN` ids, NO 0-100 score); each scored audit's
  non-scored cost/ingest section (`AWSOPT`/`AZROPT`/`DDOPT`/`NROPT`/…) emits
  `scoring_scope: "non-scored"` findings inside its own findings.json.
- **Consumers:** the `cost-analysis` roll-up (runs inside `audit-all`, and
  standalone) aggregates across every audit directory — it ALWAYS regenerates,
  including an empty run (`data_status: no-cost-findings`, not proof of zero spend)
  (the 24h skip cache was removed for staleness), globs the two-level
  `<integration>/<label>/<date>/` layout as well as one-level, and skips the
  roll-up dirs' own outputs (`all`/`cost`/`cost-analysis`/`doctor` targets) so
  aggregates never re-aggregate; `render-report-viz` and `audit-all` §7 render
  the combined view.
- **Invariants:** a per-audit non-scored cost finding joins the roll-up ONLY
  from open observed findings (legacy absent status/lifecycle accepted) and
  via **`area: "cost-optimization"`** (the aggregator's exact selector — any
  other area silently drops it from the combined report; live-caught on
  audit-newrelic's first emit). **Never invent a dollar** — `estimated_monthly_savings_usd`
  (and any `estimated_monthly_cost_usd`) appears only when the provider's own
  API computed it, with `savings_source` naming that API; presence facts carry
  `null`. The savings summary must equal the sum of its findings. A cost file
  never carries a 0-100 score and never enters `score.categories` anywhere.
  Provider slugs come from cost-schema.md's registered list.
- **Current summary contract:** v0.1.238 and later also require
  `observed_monthly_spend`, `savings_pct_of_spend`, `unassessed_monthly_spend` and
  `unit_economics` with the types and arithmetic in `cost-schema.md`. Historical
  v1 artifacts may omit these fields; when present they are still validated.
- **Field method (v0.1.257 and later):** every priced row carries
  `savings_range` (low/realistic/stretch with a rule; an open decision counts
  realistic 0), `figure_label`, `timing`, `decision`, `gate` and
  `double_count_of`; `summary.savings_build_up` must tie to the counted rows,
  `decisions_pending` must list exactly the open decisions, a `final` report
  needs `scope_approved`, graded `scope_coverage` and a `revisions` freeze
  record. The native headline total is unchanged; a duplicate row never
  carries a native figure. Each `AWSOPT` check names its `COST-AWS` source
  (audit-aws `aws-cost-checks.md` section 0).
- **Workbook and one-page summary (v0.1.259 and later):** after `check-cost.sh`
  passes, `report-standard/cost-workbook.py write` reads `findings.json` and the
  run's inventory CSVs in `sheets/`, writes the derived sheets as CSVs beside them,
  and renders `cost-workbook.xlsx` (values only, never a formula) and
  `cost-summary.pdf` (one page). It refuses when `savings_build_up` does not
  equal its counted rows. The CSVs stay the source and the fallback: no `python3`
  means no workbook, never an incomplete run. `read-tracker` reads a customer's
  own `.xlsx`/`.csv` tracker as declared context (saved values only). Sheet
  columns: `skills/audit-cost/references/workbook.md`.
- **Tracker comparison and asks (v0.1.260 and later):** with a customer tracker,
  the run writes `tracker-comparison.json` (`scoutflo-cost-tracker/v1`, cost-schema
  "Tracker comparison"): each item labelled done / done-not-applied / open / keep
  against a live read, open items adding only what exceeds the matched row's stretch,
  and a combined range computed from the build-up. `report-standard/check-tracker.sh`
  gates it in Phase 4 before the writer, which adds a "Tracker comparison" sheet and
  re-checks the range it prints. Tracker dollars never enter the native totals or the
  build-up. `asks.md` is drafted from `skills/audit-cost/references/asks.md`; the skill
  never sends it.
- **Read preflight and detailed exports (v0.1.261 and later):** `report-standard/cost-preflight.sh`
  (run by audit-cost before the AWS cost phase, and by `doctor --cost-preflight`) makes one
  read per cost IAM action group and decides PASS / DENIED / NOT-ENROLLED / NEEDS-SUPPORT-PLAN /
  NOT-IN-ORG / SKIPPED / ERROR from the exit status and the AWS error code, never prose; it
  writes `sheets/read-preflight.csv`, which the workbook adds as an extra sheet, and every
  non-PASS row becomes `scope_coverage[].not_done`. COST-AWS-059/060 detect CUR 2.0, FOCUS
  and legacy CUR exports and EKS split cost data read-only; an export, when current, is the
  preferred source through a customer-run query imported into `sheets/` (the audit never
  runs Athena or reads export objects), with Cost Explorer as the fallback.
- **Savings ledger (v0.1.262):** `report-standard/ledger-update.sh` (`sync`, `event`,
  `realise`; POSIX sh + jq, atomic writes, each write checked before it lands) keeps
  `savings-ledger.json` (`scoutflo-cost-ledger/v1`) beside the dated runs or at
  `SCOUTFLO_LEDGER_FILE`, keyed `finding_id|sorted resource_ids`, and writes
  `ledger-worklist.json` and `sheets/ledger.csv` per run. audit-cost Phase 4 runs the sync;
  schedule-audits' monthly cost job keeps the ledger where the customer chooses;
  `skills/audit-cost/references/ledger.md` measures verified items from an imported
  per-resource export or a billed Cost Explorer usage-type delta. Findings carry
  `resource_ids[]` (optional before 0.1.262, required on counted rows from 0.1.262).
  **Guards:** `report-standard/check-ledger.sh` (status = last status event, realised only
  after verified, method gives confidence, totals computed, `--previous` append-only and
  frozen promised, `--findings` every counted row present), `tests/test-ledger.sh`,
  `tests/test-ledger-ce-delta.sh`, check-cost Test 37 (resource_ids) and Test 38 (no saving
  above the billed spend).
- **Run history (v0.1.262):** `history.jsonl` (`$(dirname "$OUT")/history.jsonl`, per
  target) has one line per run date, `{run_date, toolkit_version, opportunities_total,
  monthly_savings_identified_usd, realistic, observed_spend}`; a same-date line is replaced.
  `changes.json` (`scoutflo-cost-changes/v1`, run folder) compares with the latest earlier
  dated run: key is id plus sorted `resource_ids`, else sorted `affected`; classes new /
  unchanged / regressed / resolved, `first_run: true` when none. **Guard:**
  `tests/test-audit-cost-history.sh`.
- **SSOT:** [report-standard/cost-schema.md](../report-standard/cost-schema.md);
  each provider's deep lane in `skills/audit-cost/references/<provider>-cost.md`.
- **Guards:** `report-standard/check-cost.sh` (the money-integrity gate:
  schema, savings arithmetic, the never-invent rule) plus
  `tests/test-check-cost.sh`; `skills/doctor/tests/test-cost-read-preflight.sh` (read
  preflight classification) and `tests/test-cost-preflight-redaction.sh` (no bucket name
  in any output; a re-run replaces its own rows); `tests/test-audit-cost-cur-detect.sh` (exports, split cost,
  denied read stays unknown); `tests/test-cost-aws-036-memory.sh` and
  `tests/test-cost-aws-007-idle-blocked.sh`; `tests/test-check-tracker.sh` (tracker comparison:
  labels, live reads, counts once, computed range); `tests/test-cost-workbook.sh` (workbook, PDF,
  refusal, CSV formula neutralising, tracker reader); `ci/multi-target-consumer-check.sh` (the
  cost-analysis glob shape); selftest: the audit-cost stays-`scoutflo-cost/v1`
  case and the cost-analysis suite (`skills/cost-analysis/tests/`).

## C19 — Migration plan (plan-only cross-provider synthesis: scoutflo-migration-plan/v1)

- **Worklist/finalization:** migration-plan keeps `input-basis.json` beside the plan. Identical inputs preserve all enrichment; changed inputs or a legacy unbound plan refuse overwrite. Optional malformed history fails explicitly. Final validation requires equivalence and target shapes on migrating/covered rows plus concrete parallel-run and parity steps; incomplete plans remain local work and cannot retain a stale final Markdown/HTML report. Historical completed v1 plans need no new fields to validate.

- **Producer (deterministic skeleton):** `skills/migration-plan/lib/migration-plan.sh`
  (`migration_plan_run <source> <target> [date]`) writes
  `${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}/migration-plans/<source>-to-<target>/<date>/migration-plan.json`
  (`scoutflo-migration-plan/v1`) — one evidence-cited disposition per source object
  (`migrate` / `fix-then-migrate` / `drop-candidate` / `already-covered` /
  `no-equivalent`, precedence in that reverse order), built **artifact-first** from
  the source audit's `inventory.json` + `findings.json` (dual-glob, both layout
  levels), the optional `fatigue-signals.json` (measured never-fired / dead-end
  evidence), and the target's `inventory.json` (absent → `mode: "source-only"`).
  **Zero provider calls in the library.**
- **Producer (enrichment, in the skill lane):** `skills/migration-plan/SKILL.md`
  makes bounded **read-only** detail pulls per the pair catalog
  (`skills/migration-plan/references/<source>-to-<target>.md` — the only source of
  truth for equivalences), appends the kinds the audit inventory does not carry
  (dashboards, synthetics, log pipelines), recomputes totals, and sets per-object
  `equivalence` ∈ `direct|approximate|manual|none` + `target_shape` + gaps'
  alternatives + the cutover playbook.
- **Consumers:** `report-standard/render-report-viz.sh` (`migration-plan` +
  `migration-plan-html` modes) renders the human plan next to the JSON; the plan
  is the scope document for a (human/service) execution engagement — no skill
  executes it; the file is otherwise terminal (nothing scores it).
- **Invariants:** **plan-only and read-only on both providers** (never creates,
  edits, mutes, deletes, or test-fires anything); a `drop-candidate` /
  `fix-then-migrate` **never ships without evidence**, and every cited finding-id
  must exist in this run's source findings; `already-covered` is **forbidden in
  source-only mode** (no fabricated target coverage) and must name its
  `matched_target`. Its configuration match is unique, monitor-to-alert-rule,
  exact name plus `covers`, explicitly enabled and routed; detailed query parity
  still needs verification before cutover. Signals join the exact source provider,
  audit target, object kind and exact case-sensitive name; findings retain
  source-target identity and must be open/observed (legacy absent fields accepted). Final
  rows/evidence preserve `source_target`, and target matches carry additive
  `matched_target_identity`; renderers keep legacy records readable without them.
  Equivalence classes come only from the pair catalog and an
  unsupported pair **refuses to run** (no improvised mappings);
  `cutover.historical_telemetry` must equal `"does-not-transfer"` (config carries
  over; history never does — continuity is the dual-write/parallel-run window and
  the audit-parity sunset gate: re-run source + target audits + correlation, sunset
  only on coverage parity with no true-gap regressions); totals reconcile with the
  inventory; non-scored (no 0-100, no finding-ID prefix — objects keep their
  provider-native names).
- **SSOT:** `skills/migration-plan/SKILL.md` (protocol) +
  `skills/migration-plan/references/datadog-to-signoz.md` (the datadog→signoz
  pair catalog, research-grounded with VERIFIED/UNVERIFIED flags).
- **Guards:** `report-standard/check-migration-plan.sh` (the honesty gate: schema,
  disposition enum + reasons, evidence-presence AND ghost-finding-id cross-check,
  source-only vs already-covered, equivalence enum, real gap alternatives, the
  history lock, totals reconciliation) — a hard gate before rendering;
  `skills/migration-plan/tests/test-migration-plan.sh` (run by `ci/run-tests.sh`:
  disposition rules + precedence, source-only honesty, unsupported-pair refusal,
  validator red paths); `tests/test-report-viz.sh` Test 18 (rendered dispositions
  with evidence, source-only banner, gap alternatives, history honesty,
  self-contained HTML); pressure scenarios under
  `tests/pressure-scenarios/migration-plan/`.

## C20 — Triage fast pass + the executive one-pager

- **Producer:** `report-standard/triage-mode.md` defines the `SCOUTFLO_TRIAGE`
  contract (smallest scope, each provider's high-signal cheap-to-read subset,
  bulk reads over per-resource fan-out, never background a sweep); a triage run
  emits its normal `findings.json` marked `scope: "triage"`.
  `render-report-viz.sh exec-summary` renders the one-pager from the per-target
  findings (+ `alert-fatigue.json` for the AF-004 reachability headline).
- **Consumers:** the top of the `audit-all` combined report; a standalone fast
  pass before a deep run.
- **Invariants:** ranking is **severity-first → recoverable points → $ as an
  in-band tiebreaker — never a blended cross-domain score**, and a dollar figure
  never promotes a lesser finding above a critical one; a triage subset is
  **stamped TRIAGE and never presented as a full assessment or an all-clear**;
  dollar figures are provider-native only.
  Count assessed targets from their audit envelopes, including zero-finding
  runs, rather than counting targets only in finding rows. Empty findings do
  not override blocked assessment, subset scope or `end_to_end: false`.
- **SSOT:** `report-standard/triage-mode.md`.
- **Guards:** `tests/test-report-viz.sh` Tests 16–17 (severity-first ordering,
  the $-never-promotes case, the TRIAGE stamp, the reachability denominator);
  pressure scenario `tests/pressure-scenarios/audit-all/`; selftest exec-summary
  locks.

## C21 — RCA answer (live-first, never-invented)

- **Producer:** `rca` answers "why is X failing" by correlating the per-audit
  findings for an explicit target/resource/run date, shared recomputed correlation
  candidates, selected local estate topology and business context, then making
  **read-only** live checks (via the `live-evidence` lib) for current-state evidence.
  Saved topology remains dated reference; configuration is not observed traffic.
- **Probe boundary:** `le_kubectl` limits `config` to `view` / `get-contexts` and `auth` to
  `can-i`, rejects target/credential overrides and raw-output flags, and always
  pins the selected context. Each live shell resolves the selected config anew
  and compares the cluster endpoint with an independently reviewed expectation.
  Event/rollout messages and logs pass through shared redaction before output;
  missing redaction or failed reads withhold evidence.
- **Invariants:** every named cause is **evidence-cited** (finding IDs, live
  reads); the answer carries a **confidence level and an honest list of what it
  could not determine**; it never invents a cause, never mutates anything, and
  degrades to report-only when no live access exists; reports are reference,
  topology is the blast-radius map, live reads are the proof.
- **SSOT:** `skills/rca/SKILL.md`.
- **Guards:** `ci/liveness-readonly-check.sh` (live checks stay read-only);
  `tests/pressure-scenarios/rca/`; the C4/C5/C7 producer contracts it consumes.

## C22 — Service→repo map (scoutflo-repo-map/v1)

- **Producer:** `map-repos` writes `repo-map.json` (`scoutflo-repo-map/v1`) +
  `repo-map.md`, mapping services to VCS repositories.
- **Consumers:** downstream platform imports (dry-run → hash-gated apply) and
  any skill that wants service→repo joins.
- **Invariants:** **every mapping is explicitly human-confirmed — the skill
  never auto-accepts a match, even an obvious one**; entries key on the
  immutable repository id, not the name; unresolved services are listed as
  unresolved, never guessed.
- **SSOT:** `skills/map-repos/SKILL.md`.
- **Guards:** `tests/pressure-scenarios/map-repos/` (never-auto-accept); the
  catalog gate (user-facing skill rows).

## C23 — The `not-in-scope` verdict and its four evidenced reasons

- **Contract:** a `checks[]` row whose `result` is `not-in-scope` leaves **both**
  the readiness and assessment-coverage denominators, so it must declare
  `not_in_scope_reason` from a closed four-value set — `inapplicable`,
  `target-gone`, `by-design`, `covered-elsewhere` — plus a `reason` stating the
  *evidence*, not the conclusion.
- **Producer → consumer:** every scored `audit-*` emits the row; the
  business-context SSOT projection (`resource_intent`, entries `{match_kind, match,
  intent, why, review_by, owner}`, `owner` optional, `""` when absent or a placeholder) is the only admissible
  source for `by-design`, and only while `review_by` is empty or on or after the
  run date (v0.1.263); `audit-cost` records the match as a finding's
  `intent {reason, why, owner, review_by, applied, priced}`, guarded by
  check-cost.sh §1e (0.1.263+) and `tests/test-check-cost.sh` Test 40; `check-findings.sh` validates it; the report renderer
  and `correlation-engine` consume the result.
- **Invariants:** `blocked` means **unknown** (go unlock the evidence);
  `not-in-scope` means **known, nothing to do**. When in doubt, choose `blocked`
  — unknown is always safe to say. `target-gone` requires a positive not-found
  from the owning control plane and **fails closed** (a timeout, refused
  connection, missing CLI, expired credential or denied permission is `blocked`,
  never gone) and its action is on the config, never a live-system remediation.
  For Prometheus, authoritative DNS absence establishes only that the record is
  absent. `target-gone` additionally needs corroborated retirement evidence;
  DNS absence alone, non-authoritative answers and unavailable DNS tooling
  remain `blocked`. A reachable unhealthy endpoint is still `fail`.
  `by-design` is **declared, never inferred** — no name, tag, label, utilisation
  level or architectural guess establishes intent, and with no declaration the
  finding stands. `covered-elsewhere` requires the capability to be **verified**
  on the owning plane (an exact, enabled, routed match — the same honesty bar as
  C14); a plane that merely *exists* but could not be read stays a `blocked`
  finding with `coverage_gap` set, because per C21 cross-tool coverage *reframes*
  a gap rather than exonerating it. The field is invalid on any non-`not-in-scope`
  row. There is no `other` value.
- **SSOT:** `report-standard/not-in-scope-reasons.md` (the four reasons);
  `report-standard/findings-schema.md` (the field).
- **Guards:** `report-standard/check-findings.sh` (closed set, required on
  `not-in-scope`, rejected elsewhere), `ci/not-in-scope-reason-check.sh` (every v2
  ledger author names the field; every `not-in-scope` JSON example carries one —
  so the instruction and the validator cannot drift apart),
  `tests/test-check-findings.sh` (tests 31-34),
  `skills/audit-kubernetes/tests/test-cluster-gone-probe.sh` (the fail-closed
  matrix for `target-gone`), and the three per-class pressure scenarios
  (`audit-prometheus/decommissioned-is-not-an-outage.md`,
  `audit-cost/intent-is-declared-never-inferred.md`,
  `audit-grafana/alerting-lives-on-the-ruler-this-audit-cannot-read.md`).

## C24 — Qualified identity, complete scope and safe source handoff

- **Producers:** audits retain optional `collection`, inventory `service_identity`/`identity_evidence`, and finding `correlation_bindings` under [service-evidence.md](../report-standard/service-evidence.md). `audit-all` records the selected queue through `report-standard/write-coverage-assessment.sh` and its completed artifact hashes through `report-standard/run-selection.py`. Datadog and HyperDX fixed read recipes project before persistence and emit the source evidence/capture envelopes owned by [source-evidence.md](../skills/audit-splunk-oncall/references/source-evidence.md).
- **Consumers:** correlation, alert fatigue and RCA require qualified identity and generation evidence for cross-target conclusions; On-Call binds source definitions, source generation, expected management target and protected-route generation before one bounded management collection. `map-topology` composes a separate local estate artifact with qualified source identities and evidence tiers. This does not extend the server import enum or authorize backend work.
- **Invariants:** bare names, handles and matching strings cannot prove cross-account identity. Only literal active state supports coverage. `true-gap` is restricted to the declared complete expected target set; missing/partial/subset data is unmappable. Source capture verification is distinct from exact route verification and neither proves human receipt. Optional legacy fields remain readable without being silently upgraded. Configuration overlap is not measured fatigue, money, query equivalence or a root cause. Invalid current inputs cannot reuse stale success. Current planned runs aggregate only validated, completed artifact generations; unselected or unfinished same-day files cannot enter correlation, cost, fatigue or report rendering. Legacy standalone reads remain supported without implying a selected run is complete.
- **Guards:** `report-standard/check-correlation-evidence.sh` (called by findings/report validation), `tests/test-service-evidence.sh`, `tests/test-run-selection.sh`, `tests/test-rca-evidence-scope.sh`, `skills/correlation-engine/tests/test-evidence-boundaries.sh`, `skills/audit-clickstack/tests/test-hyperdx-projection.sh`, and the owning Datadog/On-Call source-binding suites. Existing C1/C2/C4/C5/C7/C14/C17/C21 consumers retain their independent scoring, domain and artifact boundaries.

## C25 — Auto-RCA policy and provider-field contract

- **Producer:** `skills/auto-rca-readiness/references/contract.json`, a dated copy of the Auto-RCA policy words and limits and of the match fields, statuses and kinds the product reads from each provider, separately for webhook and Slack delivery.
- **Consumers:** `skills/auto-rca-readiness/lib/check-policies.sh` and the skill's report.
- **Invariants:** the file is updated, with its `checked` date, whenever the product contract changes; a field a provider does not carry on the delivery path is `fail`, a condition that may never match is `warn`, an uncovered provider or unread input is never `pass`.
- **Guards:** `skills/auto-rca-readiness/tests/test-check-policies.sh`.
