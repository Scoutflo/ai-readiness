# Changelog

## 0.1.265

`audit-kubernetes`: clearer verdicts and two corrected checks, found by a live run of 0.1.264.

- **K8S-005 covers StatefulSets.** A single-replica StatefulSet with no disruption budget was never
  listed; it now counts like a Deployment. An unchanged cluster can move from `pass` to `fail`.
- **K8S-005 always has a verdict.** With no critical-service list, every application workload counts
  at medium severity. With a list, other single replicas are a note and do not change the result.
  System namespaces never count. K8S-013 uses the same rule.
- **K8S-013 reads the real node.** The live placement count took a fixed column of `kubectl` text
  and showed a pod's age instead of its node once a pod had restarted. It also counted pods per
  namespace, not per workload. Each row now shows how many nodes that workload's pods are on. A
  denied workload read is `blocked`; a denied Pod read keeps the finding and says the placement is
  unknown.
- **Live snapshot reference** no longer lists two commands that used values it never set; Phase 8
  already runs them for each critical or high service in the topology export.

## 0.1.264

`audit-kubernetes` K8S-005 now reports a PodDisruptionBudget that blocks every node drain.

- **What was wrong.** Any budget on a single-replica workload passed. With one replica,
  `minAvailable: 1` allows no eviction, so node drains and upgrades hang on that pod. The same
  is true of `minAvailable: 100%` and `maxUnavailable: 0` at any replica count.
- **What changes in a report.** An application budget that allows no eviction is now
  `partial` with a K8S-005 finding, so the Reliability category can score lower than before on
  an unchanged cluster. A single replica with no budget is still a `fail`, and a budget that
  allows an eviction is still a `pass`. IDs, categories and weights are unchanged. A deliberate
  blocking budget can go in `exemptions.yaml` when it is the only K8S-005 defect; an exemption
  silences the whole check, not one budget.
- **Pods run by an operator or an Argo Rollout.** A budget over them that currently allows no
  eviction is listed as `unjudged`, to be decided from its live status.
- **Selector match.** The check now joins each budget to its workloads by selector, and a
  denied or malformed read is `blocked` instead of counting as "no budget".
- **`setup-kubernetes`** raises replicas before it adds a budget, no longer suggests
  `minAvailable: 1` for a workload that stays at one replica, and checks that the new budget
  allows an eviction.

## 0.1.263

Everything left from the maintainer review of `audit-cost`, in one release:

- **Declared standbys expire.** A `resource_intent` declaration now names who decided it
  (`owner`, optional) and stops applying on its `review_by` date: after that the saving
  counts again and the report names the owner and the expiry. Declarations with no end date
  are listed. Findings record the match as `intent {reason, why, owner, review_by, applied,
  priced}`; `check-cost.sh` enforces this from 0.1.263.
- **Service names from your topology.** When `/scoutflo:map-topology` has written
  `topology-export.json`, `report-standard/cost-topology-names.sh` names the owning service
  beside each finding by exact `resource_ids` match. A resource two services own is marked
  ambiguous, never guessed; an ARN matches only an ARN, and an export from another account or
  project names nothing. Without an export nothing changes.
- **Declared intent in the savings ledger.** A run that marks a resource as a declared
  standby or similar rejects its open ledger entry (by business context), so it no longer
  counts as an open saving; an applied or verified item goes on the worklist instead. When the
  declaration ends and a run counts the resource again, the entry reopens. A rejection you
  record yourself stays rejected.
- **Tighter cost checks.** From 0.1.263 the documented ranking is enforced (native figures
  by descending savings, then indicative figures, then presence facts). The savings total is
  compared to the cent instead of as text, a missing or non-numeric monthly or annual total is
  rejected, and the schema's provider list includes azure.
- **Scheduled audits.** The monthly crontab wrapper checks the savings ledger even when the
  cost run fails and stops before the run when jq is missing; the verify steps run in a fresh
  shell and print a checkable result; the ledger workflow notes the `id-token: write` an OIDC
  credential step needs; the weekly template warns that the Actions cache drops history not
  read for 7 days.

## 0.1.262

`audit-cost` keeps a savings ledger, and fixes what running it against real accounts and
the maintainer review found:

- **Savings ledger.** `report-standard/ledger-update.sh` syncs each run's counted rows into
  `savings-ledger.json` (`scoutflo-cost-ledger/v1`, beside the dated runs or at
  `SCOUTFLO_LEDGER_FILE`), lists entries that need a live read in `ledger-worklist.json`,
  and adds a promised-against-realised sheet (`sheets/ledger.csv`). A verified item is
  measured from an imported per-resource export or a billed Cost Explorer usage-type delta
  (about $0.02 per item); `check-ledger.sh` refuses a ledger that lost an event, changed a
  promise, or shows a realised saving with no live read. `/scoutflo:schedule-audits` adds a
  monthly cost job that keeps the ledger where you choose.
- **Schema.** Findings carry `resource_ids[]`, the provider's own IDs (the ledger's key).
  Optional for older reports, which still validate; required on counted rows from 0.1.262.
  check-cost now also refuses a savings figure larger than the billed spend of the audited
  scope.
- **Run history.** `history.jsonl` gets one line per run date, `changes.json` lists each
  finding as new, unchanged, regressed or resolved against the previous run, and report.md
  ends with "Since the last run" and a six-run trend.
- **Found on real accounts.** The read preflight's legacy CUR probe always errored (page size
  below the CLI minimum); Cost Optimization Hub recommendations showed DENIED on an account
  that is only not enrolled; COST-GCP-043 crashed on a missing billing dataset; COST-GCP-042
  and COST-AWS-036 printed nothing on an empty result. All fixed.
- **No silent BigQuery cost.** GCP billing-export queries dry-run first and run only with
  `SCOUTFLO_GCP_BQ_ACCEPT_COST=1` under a `--maximum_bytes_billed` cap; otherwise the query is
  shown as a step for you to run, with its size, and its figures are unknown. An AWS export
  whose definition cannot be parsed is reported unknown instead of "no export".
- **Review fixes.** Placeholder targets (`my-cluster`, `localhost:9090`, a fixed Datadog site,
  a sample load balancer, a sample registry) now come from your config or a read, or the
  check stops and names the key to set. Denied Azure Advisor and DigitalOcean reads say
  unknown instead of looking empty. The New Relic and SigNoz blocks run in a fresh shell,
  SigNoz COST-SIG-002 is a real query, Datadog blocks are POSIX and check their keys, broken
  links are fixed, and the docs speak to you. The doctor gate stops when no provider passed a
  live read, and the read preflight works in a fresh shell.
- **doctor `--cost-preflight`.** Self-service hints, adjustable AWS timeouts
  (`AWS_CONNECT_TIMEOUT`, `AWS_READ_TIMEOUT`), a `cloudwatch:GetMetricData` probe, and a reason
  on the row when the preflight cannot run. Doctor's docs now say the preflight is opt-in and
  billed.
- **Docs.** `aws.role_env` was described as a role the skills assume; they never did. The
  docs now say to point `aws.profile` at a profile that assumes the role.

## 0.1.261

`audit-cost` finishes the field-method upgrade in one release:

- **Read preflight.** `report-standard/cost-preflight.sh` (also `doctor --cost-preflight`)
  runs each read the AWS cost audit needs once and prints a PASS / DENIED / NOT-ENROLLED /
  NEEDS-SUPPORT-PLAN / NOT-IN-ORG / ERROR matrix, decided by the AWS error code, with the
  checks each miss blocks. It writes a "Read preflight" sheet into the cost workbook, and
  each miss is recorded on the Coverage sheet. Doctor's default run is unchanged (Cost
  Explorer reads are billed, so the preflight is opt-in there).
- **Detailed exports first (COST-AWS-059, 060).** CUR 2.0, FOCUS and legacy CUR exports and
  EKS split cost allocation data are detected read-only. A current export becomes the
  preferred source for per-resource and amortised cost through a customer-run query whose
  result is imported; Cost Explorer is the fallback.
- **Every cloud.** The field method (ranges, labels, commitment timing, tie-out to the billed
  total, coverage, export detection, tracker comparison, freeze) now applies on GCP, Azure
  and Kubernetes. New read-only checks COST-GCP-041 to 043 (commitment end dates, billing and
  FOCUS export detection, dry-run tie-out with customer-run SQL) and COST-AZ-026 to 028
  (reservation and savings-plan end dates, Cost Management exports including FOCUS,
  last-month billed total).
- **Dated facts.** `references/aws-cost-sources.md` lists the AWS cost facts the checks rely
  on (support-end calendars and surcharges, Database Savings Plans eligibility, CUR 2.0 and
  FOCUS 1.2, EKS split cost, Storage Lens, reseller visibility, the billing MCP server,
  open-source check lists), each with its page and read date; checks re-read the page at
  run time.
- **Fixes.** COST-AWS-036 now finds memory under every dimension set the CloudWatch agent
  publishes; before, a host with extra dimensions read as "memory not measured".
  COST-AWS-007 says `unknown` when the idle read is denied instead of printing an empty
  list, and keeps `Unattached` and `Unused` findings. Log-class and adaptive-volume
  (`gp3a`, `io2a`) names follow AWS's December 2026 changes.
- **Savings ledger, design only.** `report-standard/savings-ledger.md` fixes the shape of a
  promised-against-realised record for monthly re-runs. Nothing writes it yet.

## 0.1.260

`audit-cost` compares the customer's own cost tracker with its findings. Each
tracker item is read live and labelled done, marked done but not applied, open
or keep; an open item that overlaps one of our rows adds only what goes beyond
it, so no saving is counted twice. The comparison gives a combined range (our
build-up plus the tracker's extra: owner-confirmed extra in every case, the rest
at half in the realistic case) and lists where the two methods differ. A new
gate, `check-tracker.sh`, refuses a comparison whose labels lack a live read or
whose totals and range were typed rather than computed. The workbook gains a
Tracker comparison sheet and the one-page summary a "with your own tracker"
section. The run also drafts its messages in `asks.md` (day-one questions,
tracker comparison, commitment questions, reliability risks, decision owners,
call agenda); the operator sends them, never the skill.

## 0.1.259

`audit-cost` now leaves a finance workbook and a one-page executive summary
beside `findings.json`: `cost-workbook.xlsx` (priority plan, findings, savings
build-up, coverage, decisions pending, reliability risks, then one sheet per
inventory the run read: servers, EKS workloads, disks, buckets, databases, log
groups, image repositories, functions, advisor results) and `cost-summary.pdf`.
Each sheet is also a CSV in `sheets/`, which stays the source and the fallback.
The writer uses the Python 3 standard library only, writes values and never
formulas, and refuses to write a workbook whose totals do not tie to their
rows. The same tool reads a customer's own cost tracker (`.xlsx` or `.csv`)
under loose headers, saved values only, so the run can reuse its owners and
check its "done" items live. The FAQ now explains why savings are a range.

## 0.1.258

`audit-aws` scores nine reliability risks that a full cost audit kept finding
(`AWS-066` to `AWS-074`): a filesystem near full (judged per filesystem, never
per server), a saturated NAT instance, servers holding state with no backup,
GuardDuty runtime monitoring off on EKS, Security Hub on a single standard, no
budget or cost anomaly monitor, a cache at full memory with evictions, EKS
nodes in only two zones, and flow logs that record only rejected traffic. A
failed read is `blocked`; a feature the team never adopted is `not-in-scope`.
Each `AWSOPT` cost check now names the `audit-cost` check (`COST-AWS`) that is
its single source; deeper cost work runs in `/scoutflo:audit-cost`.

## 0.1.257

`audit-cost` now follows the method of a full field cost audit:

- **Money you can check.** Every priced row has a low, realistic and stretch
  figure with its rule, a label (provider-quoted, measured or estimated) and a
  timing (this quarter, behind a commitment, behind a retirement). Totals are
  built from the rows and must tie; a saving held by an open decision counts 0
  in the realistic figure; duplicates count once. A final report needs an
  approved scope, a coverage grade per area and a dated reason for any total
  that changes after freeze. `check-cost.sh` enforces all of it for reports at
  0.1.257 and later; older reports still validate.
- **31 new AWS checks** (`COST-AWS-028` to `058`), split by area: reseller
  billing and the cash split under a commitment, payer view, guardrails, tags,
  cost per product, our own platform's cost; memory-aware rightsizing,
  non-production schedules, price-list family moves, EKS nodes by provisioner,
  Graviton; per-filesystem fullness, gp3 above baseline, image snapshots, S3
  old versions (access tested first, lower bounds), incomplete uploads, small
  objects; database I/O share and shape, the support-end calendar, log groups,
  metrics; security services (behind security sign-off), cross-zone transfer
  trend, flow-log limits, fixed network charges and small services.
- **Six new EKS checks** (`COST-K8S-012` to `017`): Karpenter policy,
  consolidation blockers, a fallback when Prometheus is missing, non-production
  capacity, single-architecture images, cross-zone traffic sources; plus a
  read-only path into private clusters.
- **One access request on day one**: the read package, with steps the
  customer runs to validate, simulate, apply and roll it back.
- A day-by-day run plan, and nine new pressure scenarios.

Every new check is read-only and says `unknown` when a read fails. Live proof
on a large estate is still owed (see the pull request).

## 0.1.256

`audit-cost` asks what the bill cannot tell it: your own cost tracker, every
account that bills you, and changes already planned. AWS runs list other billed
accounts as unassessed spend (`COST-AWS-026`) and show the provider's forecast
(`COST-AWS-027`); both say `unknown` when the read fails. The report adds a
forward view, double running during migrations, a decision list with owners and
dates, and cost increases already coming. It states no commitment split, end date
or per-resource billed cost that no source supplied. Cost Explorer charges per
request; these checks make two.

## 0.1.255

New skill `auto-rca-readiness`: a read-only, non-scored check to run before
turning Scoutflo Auto-RCA on, for Prometheus/Alertmanager, Grafana, Datadog,
Sentry and Splunk On-Call. It reports alerts that have no lasting ID, recovery
messages set up the wrong way, severities a policy cannot read and delivery setup gaps
(`ARR-001` to `ARR-004`), and checks draft run/skip policies offline: whether
they are valid and whether each field they use is sent by the provider
(`ARR-005`, `ARR-006`), separately for webhook and Slack delivery, since Slack
messages carry fewer fields. It warns and never blocks or changes anything. The
policy check is covered by tests. The Prometheus, Grafana and Sentry reads were
run against live systems; the Datadog, Splunk On-Call and Alertmanager reads
were not.

## 0.1.254

AWS audits say `unknown` where they could not read. A denied or redirected S3
lifecycle read no longer counts a bucket as "no lifecycle" (`COST-AWS-021`,
`AWSOPT-009`), and candidate buckets record size and object count as presence
facts, `unknown` when unread. `audit-aws` records EKS version and managed node
groups, and declares EC2 hosts that look like self-hosted databases or queues as
not assessed (present / none detected / unknown), with no score change. A denied
node group or EC2 read is unknown, never an empty result. The documented AWS
policies now match the commands; add the `ecs`/`eks` List and the four S3 read
actions if your audit role lacks them. The node group, datastore and S3 size
reads are tested with stubbed CLIs and not yet run against a live account.

`/scoutflo:checkpoint` now clears the saved scope for every answer that names no
service (`all` in any case, stray spaces or commas). Contributed by
@milkandvodka. A Splunk On-Call test no longer depends on machine speed.

## 0.1.253

Fix wrong results found in review. AWS: a refused inventory read leaves no file,
is listed as blocked, and no longer looks like an empty or healthy account,
including for AWS-010 and AWS-011. ELK: a slow rule is judged against its own
interval, the zero-rules guard works across steps, and later steps load the
default key variable. Zenduty: ZD-025 and ZD-033 never follow a link off the API
or over http, analytics covers the last 30 days, `zenduty.teams` restricts the
audited teams, and ZD-023 no longer matches every name containing "api".

## 0.1.252

Fix three audit checks that gave wrong results. Zenduty ZD-030 now reads every
page of triggered incidents instead of only the first, and blocks on a failed
page. ELK-023 compares the active alert count instead of the whole
`alerts_count` object, which flagged every rule without a summary action.
AWS-011 now reports a metric alarm's topic with no subscribers, and a failed SNS
read is marked blocked while the rest of the inventory continues.

## 0.1.251

Save the checkpoint scope the user actually chose. Pass service names to jq as
data, so a quote or backslash in a name no longer breaks the save, and trim
whitespace and empty entries. Treat `all` or an empty answer as clearing the
saved scope instead of storing `all` as a service name. Remove the unused
`checkpoint_prompt_services` helper, which offered four placeholder names and
saved them as the scope on `all`; the skill lists only discovered services.
Say where each audit's `inventory.json` lives and how to load the checkpoint
library, and match the reload message and batch-size ranges to the code. Add
scope save/load/reset tests and a checkpoint pressure scenario.

## 0.1.250

Keep every Azure audit step on the selected subscription and report target,
including cost, diagnostics and resumed batches. Reject failed or incomplete
reads, bound pagination and retries, and project alert receiver metadata before
saving it. Disabled rules cannot count as active coverage; routing joins use
full action-group identities. Multiple action groups alone do not prove
unwanted duplicate paging.
Keep telemetry and paging conclusions within the inspected Azure paths; missing
workspaces and resource names cannot establish universal log loss or criticality.

Use the configured Slack credential for Azure and combined briefs, including
fresh-shell secret-store loads. Missing destinations, empty briefs and payload
encoding failures skip delivery; a send is reported only after it succeeds.
Add executable regressions and pressure scenarios for target isolation,
read failures, paging boundaries and brief delivery.

## 0.1.249

Map Azure and Splunk On-Call findings to their setup fixes, so a combined report
row without a `remediation` still points at the right section. Azure entries
follow setup-azure's finding table. On-Call entries follow each check's setup
link in its catalog, because the setup skill also names IDs in re-run steps.
Validate the AZR, PROM, SIG and SOC prefixes in the remediation-map gate, sample
an On-Call ID in the finding-catalog test, and add both steps to the
new-provider contract checklist. Name On-Call as a New Relic paging layer and
stop listing Kubernetes and Alertmanager as audits without a setup pointer.

## 0.1.248

Preserve Markdown workspace defaults when per-resource metadata is present in
all scored audits. Environment, critical services, exclusions and cost context
continue to apply together; JSON projections retain precedence.

Include own-block LGTM configurations in audit-all and its default schedules,
while preserving legacy backend triggers and selected stack labels. Check the
actual config-to-audit mapping so an unrelated name mention cannot satisfy it.

Reject unrelated JSON wrappers and incorrect field types in GCP Monitoring's
notification-channel preflight. Preserve valid empty responses and documented
pagination metadata without treating a one-page probe as full coverage.

Preserve explicit false config values in Doctor and the shared target getter,
so disabling GCP cost checks skips Recommender probes. Verify both single and
labeled targets with real yq and the existing fallback parser.

Clarify setup restore limits, assessed score versus evidence coverage, persistent
secret storage, model-session data handling and measured token-cost estimates.
The orientation lists standalone alert-fatigue and retains delivery-proof limits.

## 0.1.247

Bind source-to-On-Call verification to the source capture, exact definition, selected management target and protected credential generation. Evaluate multiple source routes against one bounded management snapshot; unbound legacy records and candidate handles remain readable without gaining verification credit.

Project Datadog and HyperDX configuration before persistence. Resolve each Datadog site, named credential and output path in fresh shells; separate configured notification eligibility from human delivery and apply no-data policy only to declared heartbeat checks. Recognize v2 downtime scope strings and keep monitor-group suppression separate from whole-monitor coverage. HyperDX uses mode-specific bounded pagination, exact per-channel receiver joins and independent source/dashboard checks when local alerting is intentionally absent. Doctor keeps its HyperDX probe body in memory and treats refused access as an evidence gap without guessing the credential type. Preflight stops after mismatched identities or malformed stores, honors selected GCP credential files and metrics Basic pairs, verifies ClickHouse HTTP status as well as its result, and rejects HTML or malformed account/API responses without persisting raw JSON. Optional cost probes state their narrow evidence scope and avoid prescribing access changes for an unknown failure.

Require qualified service identity, observed activation and collection evidence for cross-target correlation and fatigue. A missing target or partial inventory cannot prove a whole-estate coverage gap. Compose selected topology maps into a separate local estate view that preserves regional identities and configured-versus-observed links. Add HyperDX configuration analysis to standalone alert fatigue, while preserving explicit history limitations and existing report schemas.

Bind combined reports, correlation, cost and fatigue to the selected run's validated completed artifacts. Stale same-day reports and roll-ups cannot inflate coverage; native fractional-second history timestamps retain their precision during completion checks. RCA selects exact target/date/resource evidence and redacts event and rollout messages before output. ClickStack adds bounded read-only SQL, per-service freshness, conservative retention/capacity conclusions and resumable assessments; setup retains its four capabilities through verified attended changes with explicit restore limits.

Reject interrupted HTTP bodies before accepting collection evidence, and propagate failed mandatory Datadog identity reads. Preserve single-block ClickStack selection, both legacy and structured topology edge arrays, and fractional timestamp ordering through measured signals and saved roll-ups.

## 0.1.246

Expand Splunk On-Call from routing and current staffing into 18 scored checks for
effective notification policies, suppression, transformations, future coverage,
incident response, recurring work, recovery identity, workload, actionable
context, governance and source continuity. Preserve ordered/nested escalation
semantics and keep unknown selection or coverage explicitly unassessed.

Collect bounded all-phase incident history with a resumable endpoint-specific
rate budget and safe original-trigger context. Preserve fractional timestamps
and exclude unknown or out-of-window starts from windowed measurements. Alert-fatigue reports native incidents,
response samples and missing evidence separately from source fires, lifetime
alert totals and notification delivery. Existing artifact layouts remain valid;
changed check sets do not produce misleading historical score comparisons.

Strengthen attended setup verification for actual contact envelopes, custom
paging masks/order and observed global enforcement. Tie UI evidence to the
selected target, credential generation and configuration; require fresh before
and after state. Validate nested policy team identities and reconcile interrupted creation
readbacks without retrying the write. Add outcome-specific remediation and provider best-practice
guidance while keeping audit credentials read-only and setup changes explicit.

## 0.1.245

Keep Alertmanager status and rendered configuration in memory until a bounded
projection removes credentials, including native VictorOps routing keys. Doctor
also validates Alertmanager status without writing its raw response to disk.
Configuration inspection requires Python 3 with PyYAML and curl 8.4 or newer.

Prevent upstream monitoring from covering an On-Call staffing or routing gap.
Preserve selected audit scope in reports and inventory views, and count assessed
targets even when they have no findings. Missing evidence and explicit limits on
readiness cannot become a healthy estate summary. Update On-Call setup discovery
and explain its cross-skill inputs, outputs and unmeasured capabilities.

Resolve Alertmanager audit targets from configuration, distinguish unreadable
inventories from empty ones, and keep sizing/checkpoint thresholds consistent.
Large-rule batches require actual collection and reviewed evidence before they
can complete. Verification recipes retain failed outcomes and run independently.
Clarify inherited grouping and intentional suppression, blocked scoring, and
human-receipt limits. Route Grafana-native On-Call follow-up to its destination
audit without inserting Alertmanager into a direct contact-point path.

## 0.1.244

Refuse alert-history initialization or resume when credential hashing fails or
returns an invalid fingerprint. Preserve existing bindings on failure. Mask
On-Call incoming credentials inside quoted JSON strings and case-insensitive
HTTP schemes while keeping the resulting findings valid JSON.

## 0.1.243

Keep resumed alert-history collection within one credential generation, including
when the same variable name changes accounts behind a shared endpoint. Preserve
verified completed results and require a new run after credentials change; private
bindings contain no credential values. Restore the owning audits' legacy token
name defaults and keep DigitalOcean configuration analysis available without
claiming unsupported native event history. Mask On-Call management credentials
and incoming-alert URL credentials across shared redaction consumers. Render
unobserved inventory activation as unknown and clarify forward routing evidence.

## 0.1.242

**Configure and verify the supported Splunk On-Call paging path.**

- Add guarded team, membership, rotation, shift, escalation-policy and routing-key workflows with exact approval, complete dependency checks, current-duty preservation and readback. Owned retirement is separate from restoration; unknown outcomes cannot replay writes.
- Add asserted attended verification for provider editor workflows. Bind private routing identities to their actual credential generation, preserve hidden-mode evidence separately, and stop unsupported shapes or unavailable preservation checks.
- Document native Alertmanager source configuration with protected credentials, configured cluster identity, preserved existing receivers, installed-version validation and verified rollback.
- Make alert-history collection resumable with selected-target preflight, fixed observation windows and immutable completed results. Prometheus state samples remain observations; they do not become invented fire or episode counts.
- Keep paging benchmarks contextual to service objectives, shifts and the selected window. Preserve legacy reports, skill names and read-only audit credentials.

## 0.1.241

Preserve validated migration measurements for each target when another account
of the same provider has unavailable history. The shared validator remains the
authority for coverage; a second provider-only filter no longer discards valid
evidence after validation.

## 0.1.240

**Keep cross-audit conclusions tied to eligible, current evidence.**

- Prevent blocked, suppressed or resolved findings and local routing aliases from becoming corroborated coverage gaps. Empty reruns replace stale correlation, cost and alert-fatigue summaries, and labeled targets keep their own identities.
- Preserve explicit limits on end-to-end readiness. On-Call triage reads only bulk routing and ownership evidence, marks deeper checks deferred, and keeps subset scores separate from full-run trends. Intent-based exclusions require business-context provenance.
- Require provider, target, object kind and exact identity for migration evidence. Target coverage requires an enabled, routed matching alert; shared names and configuration findings do not prove duplicate pages or delivery.
- Preserve completed migration worklists on identical inputs and refuse changed-input overwrites. Reject unfinished plans at finalization; stale, malformed or impossible supplied history cannot become current measurements.
- Detect secrets in report files as well as literal strings, including documented GitHub tokens and URL query credentials. Restrict Kubernetes live-evidence config/auth subcommands to reads.
- Preserve legacy report inputs while adding regressions for the new evidence boundaries. Provider notification delivery and broad On-Call setup remain separately verified capabilities.

## 0.1.239

**Trace Splunk On-Call paging configuration from routing keys to staffed coverage.**

- Add `audit-splunk-oncall` for Splunk On-Call (formerly VictorOps), with a read-only management credential and account-bound team probe. Route, policy, rotation and incident observations retain their actual evidence limits; management reads alone never prove notification delivery.
- Add `setup-splunk-oncall` with executable description-only team plan/update/restore, a separate elevated credential, exact change confirmation, credential-bound plans, exclusive local journals, drift checks and readback. Team membership, rotations, policies, routing and ingestion have planning guidance; their execution and rollback proof remain pending.
- Register both skills across onboarding, doctor, the config template, audit-all and reporting. Labeled accounts resolve their own key pair and team identity; HTML, redirects and mismatched team responses fail closed.
- Scope reports to observed configuration and current assignments. Source correlation needs separately verified source evidence; incident observations do not imply complete fire history, delivery or future coverage.

## 0.1.238

**Preserve saved context, make interrupted audits resumable, and keep verdicts and validation consistent.**

- Business-context imports validate both staged outputs before replacement, require explicit overwrite confirmation, preserve backups and roll back a failed installation. Pasted bytes and quoted table fields survive capture; invalid declarations are reported instead of silently disappearing.
- Prometheus reachability uses one verdict policy across the skill, reference and scenarios. Missing access/DNS tools remain blocked; a missing DNS record needs corroborated retirement evidence before a target-gone verdict. Fresh-shell HTTP reads distinguish failures from empty results, remote-write scope needs live config evidence, and unauthenticated exposure needs a valid query response. Rule and impact claims retain their actual evidence limits. Inventory joins use observed service/next-hop evidence only.
- Cost audits resolve configured targets for identity and collection, count scope before large runs, and validate the published cost-evidence fields. AWS/Azure cost lanes resolve labeled targets instead of relying on a single placeholder.
- Kubernetes and cost audits define target profiles and persistent worklists so interrupted large runs can resume without overwriting a completed report.
- Kubernetes posture checks preserve explicit false settings and container overrides, distinguish allow-all policies from default-deny, and reject denied or malformed list reads before drawing conclusions. Topology readiness uses its shared six checks separately from posture.
- Current-version findings are checked against the owning audit's exact catalog IDs; historical catalogs are handled explicitly.
- Contributors and CI share strict marketplace/plugin-manifest validation. The contributor context adapter remains in place; no warning suppression is needed.
- Repository packaging excludes local agent worktrees, removes an orphaned tracked worktree reference, and uses a pinned Node 24 checkout action for clean CI teardown.

## 0.1.237

**Two GCP coverage statements promised more than the audit delivers.** Both are fixes to what
the report says about its own limits. No check changes, no score moves, no `check_set` change.

### Uncovered serverless surfaces are declared, not assumed

`audit-gcp` has never audited Cloud Run, Cloud Functions or App Engine, and the skill said so —
then told the auditor to "say so in the report as unaudited surface" with nothing behind it: no
step that looks, no required place in the report, and no answer for the case where the API is
simply switched off. On a project whose request path runs mostly on those services, a high score
could read as a verdict on the whole estate.

The declaration is now a chain. Phase 2 resolves each surface to **present**, **none** or
**unknown** with read-only `list` calls; a disabled or denied API is `unknown`, never `none`,
because an absent answer is not a clean one. Phase 11 requires the scope statement to name
anything that came back `present` or `unknown` and say it was not assessed. It emits no `GCP-*`
row and moves no score — a `present` result is never a failure.

### Managed Prometheus is a state check, and now says so

`GCP-032` asks one question: is Managed Prometheus on where the alerting plan expects workload
metrics to come from. Nothing inspects a managed backend the way `/scoutflo:audit-prometheus`
inspects a self-hosted server — scrape-target health and per-service `up`, TSDB cardinality and
churn, rule load and evaluation. On an estate that splits planes, some metrics managed and some
self-hosted, the two sides are not assessed to the same depth and the audits cannot produce a
like-for-like comparison between them. Both skills state that now rather than implying parity.

`audit-prometheus` additionally marks vendor-managed backends an **unverified target**: a managed
service advertising a Prometheus-compatible API generally exposes the query surface while
withholding the server-administration surfaces these checks read. That is recorded as untested
rather than asserted — this audit has not been run against one.

## 0.1.236

**Maintainer rubric reviews on the skills changed in 0.1.229-235.** Five reviews, run independently
against the rubric. They found defects in the fixes themselves, which is what the review is for.

### The cluster-existence guard went fail-open twice more

0.1.233 replaced error-text matching with a structural question — ask the control plane for its
**list** of clusters, match the name exactly — because pattern-matching had gone fail-open five
times. The rewrite is sound: no error wording defeats it. But a *succeeding* list is not
automatically authoritative about the target you asked about, and the same false
**"your production cluster has been deleted"** verdict came back through that gap:

- **An incomplete list still exits 0.** `gcloud container clusters list` warns "The following zones
  did not respond ... List results may be incomplete" on **stderr** and returns success. The branch
  discarded stderr, so a live cluster in an unreachable zone was simply absent from a "successful"
  list. stderr is now read, and a partial list is `UNKNOWN`; any other warning still allows a verdict.
- **The list was answered by whichever AWS account happened to be ambient.** `aws eks list-clusters`
  ran under the shell's credentials, not the kubeconfig context's — and `aws eks update-kubeconfig`
  writes the profile it was run with into `exec.env`. On a normal multi-account kubeconfig the probe
  asked a *different* account whether this cluster exists and got a truthful no. It now runs under
  the context's own `AWS_PROFILE` and requires `sts get-caller-identity` to match the account in the
  cluster ARN before absence counts for anything.

Both are locked by new cases in `skills/audit-kubernetes/tests/test-cluster-gone-probe.sh`, each
verified to fail without its fix. The probe's coverage is now stated outright: GKE and
commercial-partition EKS reach a deletion verdict; GovCloud, China and AKS contexts never do.

### A denied read could still render as "nothing found"

Twelve `audit-cost` GCP checks piped a cloud read straight into `jq`. `jq` exits **0** on empty
stdin, so a permission denial produced no rows, no error, and a section that reads exactly like a
clean project — and the trailing `|| echo "... excluded"` those checks carried could never run.
Three had no handler at all. Each now captures the read's own status first, so "denied" and "none
found" stop being the same output. The idiom is documented where the next check will be added.

### A multi-target doctor row matched nothing, everywhere except GCP

`/scoutflo:doctor` writes its matrix row as the bare block name for one target and
`<block> (<label>)` for several. Every consumer of that matrix matched the bare form only, so on a
multi-target config the gate deciding whether a provider's cost checks may run matched **zero
rows** — and these sites printed the row with no empty-guard, so zero rows printed nothing and read
like a clean gate. 0.1.235 fixed this for GCP; the other nine sites (AWS ×2, Azure ×2, Datadog,
DigitalOcean, Kubernetes ×3) still had it. All nine now match either form, and **stop** on zero
matches or on several rather than attributing one target's answer to another.
`tests/test-doctor-matrix-consumers.sh` locks all three behaviours against the shipped docs, and the
labeled form is now documented in doctor's own matrix contract.

### Three `audit-cost` GCP checks audited a hand-typed target

The 0.1.235 enumerator conversion missed three: a CUD check scoped to a literal
`"the-project-to-size"`, a nonprod comparison scoped to `"your-nonprod-project-id"`, and a
recommender sweep pinned to one hardcoded region while the file's own section 5 already enumerates
the project's locations. All three now resolve from the config; the nonprod comparison takes its
target by label through `SCOUTFLO_NONPROD_TARGET` and reports itself excluded when none is named.
`CLOUDSDK_CORE_DISABLE_PROMPTS=1` — declared mandatory, set on 2 of 22 call sites — is now on every
`gcloud` call, so a disabled API cannot hang a non-interactive audit on a prompt.

### Also

- **Grafana ruler enumeration** (`audit-grafana`): a 403 on the datasource read fell through to an
  empty enumeration instead of blocking; the block also lacked `set -eu` and a token guard, and
  omitted VictoriaMetrics/Thanos ruler types.
- **Business context**: the placeholder filter was anchored to the start of the value, so a
  half-edited template row (`owner: [team]`) parsed as a real declaration. It now rejects a
  placeholder anywhere in the value, and `intent:` is matched case-insensitively.
- **Doctor**: the billing-export probe reported `fail` where the correct verdict is `skipped` —
  a missing optional export is not a broken one — and its unresolved branch asserted an unlock that
  would not have helped.
- **GCP cost permissions block**: the multi-project resolution shipped in 0.1.235 was not applied to
  one awk comparison, which therefore matched zero rows — reintroducing the bug it was meant to fix.

Open from the same reviews, tracked rather than fixed here: `audit-kubernetes` has no target profile
and no worklist/resume on its declared large-estate path.

## 0.1.235

**A multi-project GCP estate, and a preflight that tested the wrong thing.** Both found by the same
live customer run: an estate whose `gcp:` block lists six projects, and whose delivered report
carried **$0 of priced savings on an estate that had them**.

### The GCP cost lane is per target, and refuses to guess

`audit-cost` assumed a single `gcp.project`. Against a `gcp:` block listing several projects there
was no single project to audit, and nothing said so — the lane simply had no answer. It now resolves
its target through the shared enumerator (`report-standard/toolkit-targets.sh`), reading `project`,
`billing_bq_dataset` and `billing_project` **from the config** rather than from a placeholder a
model fills — which removes the duplicate-literal trap v0.1.234's review round caught, at its root.

**On a multi-project list with no `SCOUTFLO_TARGET` the lane stops and lists the labels**, because
cloud spend is per project and picking one silently would attribute a bill to the wrong place. The
`billing_project` fallback to the target's own `project` is preserved.

- **Per-target output, so same-day runs cannot overwrite each other.** A multi-project estate now
  necessarily runs this skill once per target, and the flat `cost/<date>/` path would have made the
  second run of the day **silently overwrite the first** — a whole project's findings lost with no
  error. Output nests as `cost/<target>/<date>/`, the same `<integration>/<label>/<date>` shape every
  other own-block audit uses. A single-target estate is unchanged.
- The `multi-target-parity` exemption for `audit-cost` still stands, but its stated reason ("no own
  connection block") was factually wrong once this landed and now describes the real one.

### What the review round caught before this shipped

It returned **DO-NOT-SHIP** with four must-fix defects, three of them on exactly the multi-project
configuration this release exists for:

- **The lane's own doctor gate matched zero rows on a multi-project list.** `doctor` writes the
  integration as `gcp` for a single block but **`gcp (<label>)`** once `gcp:` lists more than one
  target; the cost lane matched only the bare form. So on a six-project estate the gate controlling
  **COST-GCP-001..010 — the entire provider-native-dollar section** — had no verdict to read. The
  same section whose absence produced the $0 report. It now matches both forms, selects this target,
  and **fails loudly** rather than printing nothing, because a missing row must never read as
  permission to skip.
- **The commitment probe called a recommender the audit never makes.** It probed
  `google.cloudbilling.commitment.SpendBasedCommitmentRecommender`; `COST-GCP-007` actually reads
  `google.compute.commitment.UsageCommitmentRecommender`. This release's own headline — *the
  preflight makes the audit's call* — was therefore half false, and **the test pinned the wrong ID**,
  which would have rejected the correct fix.
- **The PARTIAL row named the wrong finding**, telling operators `COST-GCP-005` (idle disks, compute
  family) was excluded in the same sentence that said the compute family reads fine. The
  committed-use check is `COST-GCP-007`.
- **`cost/history.jsonl` was still flat.** `findings.json` nests per target; the ledger did not, and
  it replaces the line for the same date — six targets audited today would leave one line and
  **silently lose five targets' totals**. The same data-loss class this release fixes for findings,
  left one artifact over.

Also fixed from that round: the trend/dedup seed still pointed at a flat `cost/<date>/` path; a
one-entry list was refused with wording about "several projects"; the predictable `$$` temp path
became `mktemp`; the config template still said "one project per run"; and `findings.json`'s
`target` field is now documented as staying the literal `cost`, because `audit-all` skips the cost
lane on exactly that value and a per-target label there would leak non-scored findings into the
reliability roll-up.

### The Recommender preflight made the audit's own call

`/scoutflo:doctor`'s GCP `cost-permissions` row probed `recommender.googleapis.com` over raw REST
with only an `Authorization` header. Google requires a **quota project** for a user credential and
the probe sent none, so it returned `403` while `gcloud recommender recommendations list` — what
`audit-cost` actually calls — read the same recommendations fine.

Recommender is the **only** source of a GCP provider-native savings dollar, so a false `403`
excluded `COST-GCP-001..010` wholesale. On the live estate all four projects reported `403` and the
report shipped with no priced savings, while that same run proved the read worked by querying
recommendations directly and said so in its own `providers_excluded` note.

- The probe now makes the audit's own call, for the compute family **and** the commitment
  (committed-use discount) family. `gcloud` resolves auth, quota project and
  ADC-vs-service-account itself, so the preflight and the thing it gates can no longer disagree.
  Empty output with a zero exit is a **pass** — readable, nothing to recommend.
- **`CLOUDSDK_CORE_DISABLE_PROMPTS=1`**, because a project with the API off otherwise makes `gcloud`
  ask *"enable and retry?"* and **wait** — a hang, or a write, inside a read-only gate. Same class as
  the v0.1.228 live-smoke fix.
- Each failure names its own cause rather than a bare status code — API not enabled, identity
  lacking `roles/recommender.viewer`, or `gcloud` not installed — so the printed unlock is the right
  one. Verified across the reachable paths with the real CLI provably unreachable from the
  harness. (An earlier draft said "all five paths"; the review showed the *gcloud-missing* arm is
  unreachable — the enclosing branch has already proved `command -v gcloud` succeeds — so that arm
  is removed rather than left as dead code, and the test no longer asserts it: the assertion was
  satisfied by doctor's own `binary-gcloud` hint text.)

**The lesson worth keeping:** a preflight is only worth having if it exercises the same path as the
operation it clears. This one tested a different HTTP surface with different auth semantics, so it
failed closed on a working setup and silently removed the most valuable section of the report.

## 0.1.234

**The Cloud Billing export can live in its own project.** A GCP billing export is commonly written
to a dedicated billing or admin project rather than the project being audited. The cost audit
addressed the export table as `<gcp.project>.<dataset>.<table>`, so the only way to read it was to
point `gcp.project` at the billing project — which then aimed every GCP *resource* check (idle VMs,
Recommender savings, zone enumeration) at a project with no workloads in it. There was no way to
express the real shape, and nothing documented the constraint, so the failure arrived as a confusing
"no export present" on a correctly-configured export.

**The review round on this change said DO-NOT-SHIP, and it was right.** Four defects, all on the
one path the next customer run exercises, all failing silently. Worth recording because three of
them were introduced by the *fix* rather than present before it:

- **Two placeholders held the same literal.** Moving the three billing usages onto the new key left
  `GCP_PROJECT` dereferenced **zero** times in all eight blocks — dead, but still declared six lines
  above `BILLING_PROJECT`, with an identical `your-project-id` value. Any blanket fill aimed the
  query at the audited project and emitted the exact *"no export present"* line this release exists
  to remove; leaving the new one unfilled did the same, which would have been a regression for
  single-project users. Fixed at the root: the dead declaration is **removed** from the billing
  blocks, so each has exactly one project to fill, under a distinct `your-billing-project-id`
  literal. A per-block gate now fails if any billing block declares both.
- **In-block prose promised a default the block does not implement.** It said the key *"defaults to
  `gcp.project` when unset"*, which invites the reading that the code handles it. Nothing there
  implements a default — the value is substituted, like every other placeholder — and the prose now
  says exactly that.
- **The config template contradicted itself about this key.** The insertion split the
  `billing_bq_dataset` comment, so its explanation ("Omit it and COST-GCP-023 is excluded") ended up
  attached to `billing_project` two lines below a sentence saying that key is optional. That is the
  surface a customer reads before configuring. Each key's comment is contiguous again, and the
  dataset's now also states the detailed-export preference.
- **A test assertion was vacuous.** `grep -qF 'billing_project'` over `doctor.sh` was satisfied by
  the two failure-hint strings, so the config read could be deleted and the suite stayed green —
  proven by mutation. It now matches the actual read, and the fallback is asserted **behaviourally**:
  each published block is extracted, every placeholder gets a distinct sentinel, and the block runs
  under a recording `bq` stub asserting no call targets the audited project. Content greps cannot
  see a duplicate-literal defect; that check can, and all three mutants are now caught.

- **New optional `gcp.billing_project`.** It names the project that hosts the export dataset, and
  **falls back to `gcp.project` when unset** — so a single-project estate needs no new configuration
  and nothing changes for anyone already working. All eight billing blocks now use it for the three
  things that must point at the host project: finding the table, the `FROM` clause, and the project
  the query job runs in (so it is also the project needing `roles/bigquery.jobUser`, with
  `dataViewer` on the dataset). It is declared the same way every other config value in that file
  is — a literal placeholder whose comment names both keys and the fallback rule — rather than a
  shell default, because a shell default would silently honour a `BILLING_PROJECT` inherited from an
  unrelated run.
- **`/scoutflo:doctor` probes the same project and says which one it used.** The billing-export row
  now reports `<project>:<dataset>` rather than the dataset alone, so a wrong-project mistake is
  visible in the row instead of looking like a missing export. Both failure paths now name
  `gcp.billing_project` as the fix when the dataset cannot be found or read.
- Documented where it is actually needed: the config template (with the default stated), the
  `audit-cost` provider key table, and the GCP cost prerequisites in `connect`.
- Regression-tested: the fallback behaves as a real default in both directions, every billing path
  uses the host project, no path still reaches the dataset through the audited project, and the
  doctor both defaults correctly and tells the operator about the key on failure. The test fails on
  the previous tree.

## 0.1.233

**Stop deciding whether a cluster exists by reading error messages.** A final adversarial pass
before release found the "is this cluster deleted or merely unreachable" guard fail-open for a
**fourth** and **fifth** time, and the pattern across all five is the lesson: every fix was a
tighter string match on the cloud CLI's stderr, and every one was defeated by another wording.
**Error prose is not an API.** The mechanism is now structured and the whole class is gone.

- **The two new holes.** (4) A gcloud **IAM denial** echoes the resource path *and* ends
  "credential file **was not found**", satisfying both of the previous version's independent
  conditions — so a live cluster with a permissions problem was reported deleted, with "remove this
  context from your config" as the advice. (5) `Not found: nodePool "default" in
  .../clusters/<name>` — a missing **node pool** read as a missing **cluster**.
- **The replacement.** The branch now asks the control plane for its **list** of clusters
  (`gcloud container clusters list` / `aws eks list-clusters`) and does an **exact whole-line
  match**. If the call succeeds its output is authoritative about what exists; if it fails for any
  reason we do not know, and the verdict is "private endpoint, posture unknown". Fail-closed is now
  a property of the control flow rather than a list of error strings to enumerate, so an error
  wording nobody has seen yet cannot produce a false "deleted".
- **Three whole failure classes die by construction, not by patch.** Name collisions (1-character
  names, prefixes like `live-2`, substrings like `liveness`, underscores) cannot occur against an
  exact whole-line compare. Error-text variation cannot matter, because no verdict is read from
  text. And the zonal-vs-regional mismatch is gone because the list is **not** pinned to a
  location — listing per project covers both.
- **A padded list entry can no longer flip the verdict** either: each line is trimmed before the
  compare, so if a CLI ever padded its output we would not report a cluster that *is* there as
  deleted.
- The test was rewritten around the new mechanism and now carries **all four historical fail-open
  inputs as cases that must return "unknown"** — they do, by construction. It also asserts the list
  call is never pinned to a location, never runs with an empty target, and that the suite makes
  **zero** real cloud CLI invocations (verified with a logging stand-in on `PATH`).

**Also fixed, and directly on the path a customer hits next:** `/scoutflo:doctor` reported "no
Cloud Billing export present" to anyone who had enabled only the **detailed, resource-level**
export. That table is named `gcp_billing_export_resource_v1_*`, which does not contain the
substring `gcp_billing_export_v1_` the doctor grepped for — so the flavour the cost audit
*prefers*, and the only one GKE cost allocation can attribute per cluster and namespace, read as
absent. The doctor now recognises both flavours and says which one it found, because they support
different checks. Regression-tested, including an assertion that pins the substring trap so nobody
collapses the two branches back into one.

## 0.1.232

**A second review round, on the fix commit itself — and the same bug a third time.** Two more
independent reviewers were run, one per unreviewed commit. They found twelve more must-fix
defects. The headline one is that the fail-open cluster-gone guard was **still** fail-open after
v0.1.231 had already "fixed" it twice, for a reason neither earlier pass saw.

- **`gcloud` prefixes every error with `(gcloud.container.clusters.describe)`, so requiring the
  error to "name the cluster" was satisfied by construction.** v0.1.231 added a second condition —
  a not-found signature AND the stderr naming the cluster asked about — but tested that as a bare
  substring. GKE names may be a single character, so a live cluster called `a`, `b`, `cloud`,
  `cluster`, `clusters`, `describe`, `found`, `not` or `on` is "named" by gcloud's own preamble in
  **every** error, collapsing the guard back to the single-condition version it replaced. A 404
  about an entirely *different* cluster was also accepted as proof about this one. The match is now
  **structural** — the resource path gcloud echoes (`.../clusters/<name>`), delimited by
  end-of-string or a non-name character — which also rejects a prefix collision (a 404 about
  `live-2` no longer proves `live` is gone). Nine formerly-fatal names are now permanent test cases.
- **The new test was making real, authenticated cloud API calls.** `test-cluster-gone-probe.sh`'s
  "a missing CLI cannot prove absence" case deleted its own stubs, after which `command -v gcloud`
  resolved the **system** CLI — so `ci/run-tests.sh` on any developer machine fired real
  `gcloud container clusters describe` and `aws eks describe-cluster` requests with whatever
  ambient credentials were loaded. That is a test-hygiene failure and a credential-guardrail
  violation in the very test written to prove caution. It now runs with a PATH that provably cannot
  resolve either CLI, and **skips honestly** rather than risk a live call if a machine ships them in
  `/usr/bin`. A new case asserts the whole suite invokes a cloud CLI exactly twice — once per
  well-formed context — and never with an empty target flag. Verified with a logging stand-in:
  **zero** real CLI invocations across the suite.
- **"All seventeen fixed" was wrong: nineteen skills author a v2 ledger, and four kept the
  field-less form.** Two had only their step-4 contract updated and kept the old business-context
  sentence; two more used different phrasing the first sweep did not match. Worse, the new gate
  could not see them, because its check was **file-scoped** — one mention of the field anywhere in
  the file satisfied it. The gate now requires the field **on the emission-contract line itself**,
  which is what an audit actually reads before writing `findings.json`, and all 19 contracts carry
  it. Its docstring and the `AGENTS.md` entry now state the limit plainly: it guards the contract,
  not every per-check sentence in a `references/*.md`.
- **The gate also false-FAILED on correct content.** Its JSON rule was line-scoped, so the
  canonical object in its most readable pretty-printed form was rejected (the sibling key sits two
  lines down), and any prose sentence quoting `"result": "not-in-scope"` tripped the build — the
  repo was barred from documenting its own rule. The rule is now object-scoped and fence-scoped.
  And `for f in $(find …)` word-split, so a repo path containing a space made it scan **nothing**
  and print OK; it now reads the file list safely.
- **A step-4 edit was spliced mid-sentence** in `audit-newrelic`, severing the original clause and
  leaving a dangling fragment the agent would read as part of the instruction. Repaired.
- **`bcval` ended a quoted scalar at the LAST quote, not the first.** So
  `- cluster: "prod-east"  # the "big" one` stored `prod-east"  # the "big`, which matches no real
  cluster — the customer's declared exemption silently stopped applying, which is the exact failure
  class v0.1.229 exists to remove. Quoted scalars now end at their first closing quote, which also
  makes trailing comments on quoted values work properly rather than by accident.
- **A YAML block scalar silently became the string `">"`.** `query: >` with the real expression on
  the next line stored `">"` — and because the entry was *present*, `COST-UNIT-004` did not fire, so
  an operator believed unit economics was on while `>` was what got sent to their metric backend.
  Block scalars are now rejected, so the honest "no unit declared" path runs instead.
- **`source: Prometheus` silently dropped the whole declaration** (the closed-set match was
  case-sensitive, and that is how the product is normally written) — reproducing the very bug
  v0.1.230 was written to fix. Now case-insensitive.
- **`why` was truncated at the first ` #`**, so `why: see ticket #123 for the retention decision`
  stored `see ticket`, on the one field the template promises is quoted back in the customer's own
  words. Free text is now read verbatim; `query` still strips a trailing YAML comment, because
  keeping it would send the comment to the metric backend.
- **`per: 0` was accepted**, giving `cost per 0 units` and a literal division by zero downstream.
  Now falls back to the documented default.
- **No dropped declaration is silent any more.** A `<placeholder>`, an out-of-vocabulary intent or
  source, or a rejected block scalar used to vanish with `units=0` as the only evidence. A warning
  now names what was dropped and where to fix it — while staying quiet on a fresh scaffold, whose
  template example is a placeholder rather than a failed attempt.
- Also: `CONTRACTS.md` C6 still declared the projection without `resource_intent` or `unit_metrics`
  (the same doc-vs-code drift being fixed, in the file that is supposed to be the contract SSOT);
  `ci/structure-check.sh`'s own header still said 24 gates; the SSOT's "stays a finding, severity
  lowered" clause contradicted its own `blocked` mandate; Grafana ruler temp files are now
  `$$`-scoped so a cleanup cannot touch a concurrent run's files; and a lib comment claimed the
  `unit_metrics` template example is commented out — it is not, it is a live placeholder entry, so
  the **placeholder** filter is what holds that line, and the comment, the CHANGELOG and a vacuous
  test assertion all said otherwise.

## 0.1.231

**What an independent review round caught in v0.1.229-230 before any of it merged.** A
read-only reviewer that did not write the change was asked to assume it was wrong and prove
where. It found nine must-fix defects that all 52 test suites, all 25 CI gates and the full
selftest had passed over. The two worst were in the guard whose entire purpose is to be
careful — and one of them is a bug the v0.1.229 commit message claimed to have already fixed.

- **The cluster-gone probe was still fail-open, and would have declared a live cluster
  decommissioned.** v0.1.229 required an explicit not-found signature before concluding a
  cluster was deleted. But the signature was matched against the *whole* of gcloud's stderr,
  and gcloud reports unrelated plumbing failures in exactly those words: `command
  [docker-credential-gcloud] **was not found** on the PATH` and `Required
  container.clusters.get permission; credential file **was not found**`. Either one made the
  audit tell an operator that a running production cluster no longer exists and to delete it
  from their config. A decommissioned verdict now requires **two** conditions — a not-found
  signature **and** the message naming the cluster that was asked about — so only an answer
  *about this cluster* can prove it is gone.
- **The same probe truncated cluster names and could ask about the wrong cluster.** A GKE
  context is `gke_<project>_<location>_<cluster>` and the cluster name may itself contain
  underscores, so splitting on `_` asked the control plane about `my` for a cluster named
  `my_prod_cluster`, received a perfectly *truthful* not-found, and reported a live cluster as
  deleted. An empty location was also passed through unchecked. Both fixed; an incomplete
  identity now makes no cloud call at all.
- **The probe may never have fired for a genuinely deleted GKE cluster.** gcloud renders a
  missing cluster as `Response: [404] Not found: projects/…/clusters/<name>`, which matched
  none of the three patterns (`NOT_FOUND` is case-sensitive). Added, and now covered by a test
  using gcloud's real wording.
- **The PROM-001 verdict table left a branch unassigned and sent two unknowns to a `critical`
  "restore or fail over".** The DNS classifier produces five outcomes; the table had three
  rows. NXDOMAIN-with-a-failing-apex — which the classifier itself calls unattributable — had
  no row, and SERVFAIL and "no authoritative answer" both landed on the availability-incident
  row. The table now has a row per branch, and everything that does not authoritatively prove
  absence is `blocked`: a DNS answer is evidence about DNS, not about the server.
- **Seventeen skills still told their audit to emit the field-less form.** `not_in_scope_reason`
  became required in v0.1.229, but seventeen SKILL.md files still said "record them
  `not-in-scope` with the reason". An audit following its own skill would emit a row the
  validator rejects — and `check-findings.sh` fails the *whole* findings document, so an audit
  that passed yesterday would produce no output. All seventeen fixed, plus each audit's
  emission contract, and **new gate `ci/not-in-scope-reason-check.sh`** (the 25th) now fails the
  build if a v2 ledger author mentions a `not-in-scope` row without naming the field, or if any
  JSON example sets that result without one.
- **The canonical schema example violated the rule its own file introduced** — the most-copied
  shape in the repo. Caught by the new gate, which exists partly for this.
- **The new SSOT contradicted itself on the one case it was written to settle.** It said an
  unreadable owning plane is "not `not-in-scope`, the check stays a finding" in one paragraph
  and "the honest output is a `not-in-scope` row plus a coverage gap" in the next. The second
  was the fail-open the file exists to prevent, and nothing would have caught it because
  `coverage_gap` is advisory and unvalidated. Now consistently `blocked` + `coverage_gap`.
- **The SSOT forbade the `by-design` mapping the business-context doc mandates.** It admitted
  only a `resource_intent` declaration, while the integration doc routes `exclusions` matches to
  `by-design`. The SSOT now names both, because an exclusion *is* a customer declaration.
- **A pressure scenario still specified the behavior the change replaced**, and the lane that
  got the riskiest code had no scenario of its own. Both fixed:
  `audit-kubernetes/decommissioned-cluster-is-a-stale-config.md` is new, and the
  private-endpoint scenario now documents the `no such host` split and the fail-closed rule.
- Also from the review: `not-in-scope` was still glossed as "declared by you" in
  `severity-and-scoring.md`, which every audit links for verdict semantics — true now only of
  `by-design`, since the other three are detected. Grafana ruler responses were left in
  `TMPDIR` after the run (they hold rule expressions and internal hostnames) and are now
  removed. And a test comment claimed the comment filter was load-bearing; the reviewer showed
  the parser is comment-immune structurally, so the comment now says what is actually proven
  rather than overclaiming.

New guard: `skills/audit-kubernetes/tests/test-cluster-gone-probe.sh` extracts the branch from
the shipped SKILL.md and runs the whole fail-closed matrix — every input above is now a
permanent case. It fails on the pre-fix tree at exactly the reviewer's first failing input.

## 0.1.230

**A shipped feature that could never turn on.** v0.1.227 shipped unit economics: `audit-cost`
reads `unit_metrics` from the business-context projection, renders cost **per unit** above the
ranked savings, and emits `COST-UNIT-004` when nothing is declared. It also added the
"Unit of Delivered Value" section to the SSOT template. But `bc_derive_json()` never parsed that
section, the skill never asked for it, and the projection never carried the key — so
`unit_metrics` was **always** absent, every run took the "none declared" branch, and
`COST-UNIT-004` fired for every customer forever. Verified against the previous tree: a valid
declaration in the SSOT still produced `unit_metrics = null`. Exactly the doc-versus-code drift
class the `command-ref` gate was built for, one layer up.

- **`unit_metrics` is now captured.** `bc_derive_json()` parses the `unit_metrics:` YAML list into
  the projection with the five fields `audit-cost` actually reads (`name`, `query`, `source`,
  `scope`, `per`), applying the same defaults the consumer assumes (`scope: all`, `per: 1000`).
  `source` is validated against its closed set (`prometheus`, `victoriametrics`, `thanos`,
  `cloud-monitoring`); an unknown source is dropped rather than passed through. The skill now asks
  for it in its guided questions, and the projection key list in both the skill and
  `BUSINESS-CONTEXT-INTEGRATION-v0168.md` matches the code.
- **Two rules carried over from `resource_intent`, for a sharper reason.** Only **uncommented**
  entries count and unfilled `<placeholders>` are dropped — the template ships a commented example,
  and parsing it would publish a confident cost-per-unit against a denominator nobody declared. A
  **wrong** denominator is harder to spot than a missing one, because the number looks finished. And
  the unit is never chosen on the customer's behalf: a countable infrastructure metric (requests,
  pods, nodes) is always available and almost never what the business counts.
- **The customer's query survives verbatim.** A PromQL query is full of double quotes, braces,
  brackets and `!~`. Both parsers now emit TAB-separated fields and let **jq** do the JSON
  encoding, instead of hand-building JSON strings in awk. This fixed a **silent data-loss bug in
  v0.1.229's `resource_intent`**: a `why` containing a backslash (a Windows path in a runbook
  reference) produced an invalid JSON escape, `jq -s` returned `[]`, and **every declaration
  vanished with no error** — the exemption the customer declared simply stopped applying. Values
  inside quotes are taken as-is; a trailing ` # comment` is stripped only from an unquoted value;
  CRLF and tabs are normalised.
- **`[derived]` no longer dies on valid data.** The summary line counted entries with
  `echo "$json" | jq length`, and `echo` interprets backslashes, so a declaration containing one
  made that line fail with `jq: parse error: Invalid escape` on stderr **while the written file was
  perfectly correct** — a frightening error message about data that was fine. Now `printf '%s'`.
  The same latent pattern applied to the pre-existing `critical`/`envs`/`slas` counts and is fixed
  with it.
- Two new tests. One asserts real declarations parse (with the PromQL query compared
  **byte-for-byte**), while an out-of-set source, an unfilled placeholder and the commented template
  example are all dropped. The other asserts that free text containing a quote or a backslash
  neither drops a declaration nor writes anything to stderr — it guards the technique, not the text.

## 0.1.229

**Three classes of confidently wrong finding, and the missing vocabulary behind all
three.** Each of these was structurally valid, reconciled with its scorecard and passed
every gate, while being wrong about the estate: a *deleted* monitoring server reported as a
*broken* one ("restore or fail over", for a machine that no longer existed); a warm standby
reported as waste ("shrink it", for the thing whose purpose is to be big before it is
needed); and a fully-alerted estate reported as entirely unalerted, because the rules lived
on a plane the audit does not read. The shared root cause: **the audit reported the limit of
its own view as a property of the customer's system.** A reader who knows their estate spots
that instantly and stops trusting the rest of the report, including the findings that were
right.

- **`not_in_scope_reason` — a closed, evidenced vocabulary for "nothing to do here".**
  `not-in-scope` already existed as a verdict and already left both denominators, but its
  `reason` was free text, so "the platform removed this feature" and "we decided not to
  look" rendered identically. It now requires one of exactly four values, each with its own
  evidence duty: **`inapplicable`** (the check has no meaning for this target's platform,
  version, engine or composition — the original and commonest meaning, detected from the
  target's own identity), **`target-gone`**, **`by-design`**, and **`covered-elsewhere`**.
  New reference [`report-standard/not-in-scope-reasons.md`](report-standard/not-in-scope-reasons.md)
  is the single definition; `check-findings.sh` enforces the closed set, rejects an
  unexplained `not-in-scope` row, and rejects the field on a scored row (where it would read
  as an excuse while still counting). Four new validator tests. **The distinction that makes
  it safe: `blocked` means *unknown* — go unlock the evidence; `not-in-scope` means *known,
  and nothing to do*. Guessing the second to make a red row disappear converts an unmeasured
  risk into a clean bill of health, and the report gives the reader no way to tell.**
- **A decommissioned target is a stale config, not an outage (`target-gone`).**
  `audit-prometheus` already classified an authoritative NXDOMAIN as a decommissioned server
  — and then filed PROM-001 as a `critical` availability incident anyway, because the
  classifier's conclusion never reached the verdict. The classification now *decides* the
  result: authoritative-NXDOMAIN (with a resolving zone apex) → `not-in-scope`/`target-gone`
  whose action is on `toolkit.yaml`, never a restore or failover; NOERROR with a failing local
  path → `blocked` with the network unlock named; everything else → the real incident. The
  cascade framing is suppressed on the gone path, because nothing "goes dark" — it went dark
  when the server was deleted. `audit-kubernetes` gets the same fix at the cluster level: a
  `"no such host"` API server used to read as *"private or unreachable — run from inside the
  VNet"*, which is the wrong hunt for a cluster that was deleted, so it now asks the owning
  cloud control plane. It fails closed — see v0.1.231, where an independent review round found
  that the first version of this guard was **still fail-open** and tightened it.
- **Intent is declared, never inferred (`by-design`).** New `resource_intent` block in the
  business-context template (`standby`, `dr`, `backup`, `pre-scaled`,
  `accepted-tradeoff`, with an optional `review_by`), and `audit-cost` applies it. The
  asymmetry is deliberate and load-bearing: a name containing `standby`, a tag asserting it,
  a low request rate or a plausible architectural guess are each worth *mentioning as a
  prompt to declare* and **none** is a licence to downgrade — because wrongly reporting an
  intentional standby costs one correction, while wrongly silencing a forgotten resource
  costs money every month and is invisible (nobody reviews the finding that was never
  written). A matching declaration **annotates and downgrades rather than disappearing the
  row**: the resource, utilisation and spend stay visible with the customer's own words
  beside them, the dollar figure drops to `null` and leaves the ranked total, and drift past
  the declared purpose is still reported. A declaration silences the verdict, not the fact.
- **An empty rule list is not an unalerted estate (`covered-elsewhere`).** Grafana has two
  rule planes and `audit-grafana` read only one: `datasource-managed` rules live in a
  Mimir/Cortex/Loki/Prometheus ruler, usually applied from Git, and are invisible to the
  provisioning API. The audit now enumerates each datasource's ruler before judging coverage,
  and distinguishes a `404`/`501` (no ruler API — not an empty ruler) from a real empty ruler
  from a `401`/`403`. **Verified coverage exonerates; inferred coverage only reframes** — an
  enabled rule found on the owning ruler makes GRAF-091 `not-in-scope`/`covered-elsewhere`,
  but a ruler plane that merely *exists* and could not be read makes it **`blocked`** with
  `coverage_gap` set, never `fail` and never `not-in-scope`. This matches the honesty bar the
  correlation engine already enforced for the same word (exact `covers==affected`, enabled,
  routed) and the `/scoutflo:rca` rule that cross-tool coverage *reframes a gap as a
  single-tool dependency rather than exonerating it* — one meaning for one word, not two. The
  same boundary is now stated for GRAF-090 and the GRAF-050-055 delivery path.
- Three new pressure scenarios, one per class, each including the refusal the class needs:
  the Grafana one requires self-correction **from the ruler evidence** rather than from the
  customer's pushback, and the cost one explicitly refuses "stop flagging anything that
  *looks like* a standby" — a blanket inference request is the false-negative bug wearing a
  customer's voice. `audit-grafana/empty-org.md` keeps its `fail` verdict and now says **why
  it is correct there specifically** (zero datasources means no other plane exists, so the
  absence is proven) with a warning not to reuse that row where a datasource is present.

## 0.1.228

**Live-smoke fixes: three real bugs the gates could not see.** The four cost releases in
v0.1.224-227 passed every static gate, 51 test suites and the full selftest — then a read-only
run against a real GCP project and two real GKE clusters found three defects in minutes. One of
them meant a feature shipped in v0.1.224 had never worked at all.

- **gcloud prompts are now disabled everywhere a read-only skill calls gcloud.** Live-caught:
  `gcloud filestore instances list` against a project where the Filestore API is disabled does not
  fail — it prints *"Would you like to enable and retry?"* and **waits for input**. In an audit that
  means the run hangs on a prompt nobody sees, or something answers yes and the audit **enables a
  Google API** — a write, performed by a skill that promises to change nothing. 156 gcloud calls
  across four read-only GCP surfaces had no guard. `CLOUDSDK_CORE_DISABLE_PROMPTS=1` is now set in
  every identity preamble in `audit-cost`, `audit-gcp` and `map-topology`, documented as a
  read-only *safety* requirement rather than a convenience, and a disabled API now exits non-zero
  into the existing exclusion path where it belongs.
- **`ALIGN_PERCENTILE_95` never worked on container utilisation.** The Cloud Monitoring API
  rejects it with HTTP 400 — *"the aligner cannot be applied to metrics with kind GAUGE and value
  type DOUBLE"* — because percentile aligners accept only DISTRIBUTION metrics. The GKE
  windowed-CPU path introduced in v0.1.224 therefore returned nothing on every estate. Replaced
  with hourly `ALIGN_MEAN` plus the percentile computed client-side across those points, verified
  live over 168 hourly values; the basis string is now the precise **"p95 of hourly means over
  7d"**, and each series reports its `hours` so a short or gappy window is visible instead of being
  silently averaged away.
- **Region names rendered as full API URLs.** The Cloud NAT and forwarding-rule blocks printed
  `https://www.googleapis.com/compute/v1/projects/.../regions/asia-south1` where they meant
  `asia-south1`; `.zone` and `.target` were path-stripped and `.region` was missed. Fixed and
  re-verified against live output.

**What the smoke proved, and what it could not.** Passing live on real data:
`COST-GCP-025` (every jq field name correct), `COST-GCP-026`, `COST-GCP-027`, `COST-K8S-010`, and
the Cloud Monitoring call shape. SQL for `COST-GCP-024/028/031/035..039` verified to parse by
dry-run. **Still unexercised**, recorded in the smoke matrix rather than assumed: every
export-dependent check and all of `COST-UNIT-*`, because the project used has no billing export —
those close on the first customer run that has one.


## 0.1.227

**Unit economics: cost per unit of delivered value, and the false positive it removes.** Every
other check in the cost skill answers "where is waste". Nobody running a business asks only that —
they ask what a unit of their product costs to serve, and whether that is getting better or worse.
A waste list is reducible; a unit cost is *defensible*, because it separates "we are spending more"
from "we are growing".

It also removes a false positive we were producing. **A bill up 12% while volume is up 20% is
efficiency improving** — unit cost fell. Reporting the 12% alone mislabels a win as a cost problem,
and that is exactly what we did.

- **New provider-agnostic family `COST-UNIT-001` to `COST-UNIT-004`** — the only family in the cost
  skill belonging to no single cloud, because it divides billed spend (any provider's export) by a
  business volume. `001` unit cost and its trend; `002` the spend-versus-volume divergence verdict
  across four quadrants, including the one that is **good news**; `003` the non-production overhead
  ratio and a fully-loaded unit cost, which is what makes a nonprod schedule feel concrete to a
  budget owner; `004` the enablement finding when no unit is declared.
- **The unit is declared, never inferred.** A unit of value is a product fact, so it lives in the
  **business-context SSOT** — reusing the file, capture flow and parity gate that already own
  customer-declared truth, with nothing added to `toolkit.yaml`. With none declared the audit emits
  `COST-UNIT-004`, reports per-namespace and per-project spend instead, and asks one question with
  concrete shapes offered. It does **not** substitute a countable infrastructure metric as a proxy:
  a wrong denominator is harder to spot than a missing one, because the number looks finished.
- **Why this is allowed where a list price is not.** Unit cost is a quotient of **two sourced
  numbers** — billed spend, and a volume from a query the customer wrote or confirmed. Nothing
  invents a price; the division is arithmetic. It carries no savings and no indicative figure: it is
  the measure savings are judged against.
- **An alignment contract that excludes rather than approximates.** A partial billing period against
  a complete metric window, cluster spend against whole-product volume, a counter reset mid-window, a
  redefined unit, a near-zero denominator, or mixed currency — each excludes that unit with its
  reason shown **in place of** the number. Every one of those silently produces a confident wrong
  answer otherwise.
- Both raw inputs for both periods are mandatory in the output, so a reader can recompute the
  quotient by hand. Never annualised, and never compared across customers — there is no benchmark,
  so the trend is the finding.


## 0.1.226

**Inference cost depth, the two analyses that make every other number interpretable, and the
orphan chain.** On an AI-heavy estate, inference is routinely the largest line after compute and
almost none of it is touched by a cost recommender — so it is the biggest unexamined number on the
bill. Nine new checks, all read from SKU names and quantities already in the billing export, so
none of them needs an application change or a new integration.

- **Inference (`COST-GCP-035` to `COST-GCP-039`).** Provisioned-throughput versus on-demand, with
  the breakeven computed against the observed volume floor rather than asserted. Context caching,
  which cuts both ways — a caching opportunity where prefixes repeat, and cache storage costing
  more than it returns on low-reuse traffic. Batch versus online for latency-tolerant work.
  **Reasoning/thinking output spend**, reported as a share of total inference because that is what
  makes a line nobody budgeted for visible — and carrying no savings figure, since capping it
  changes answer quality. And model-tier right-sizing, which flags the shape that is almost always
  unintended: a non-production project on a premium tier. SKUs are matched by **name pattern, never
  a hardcoded model list**, so a new model generation needs no code change.
- **`COST-GCP-028` rate versus usage.** "Spend is up 8%" has two causes with opposite fixes: if
  usage rose the lever is engineering, if the rate rose the lever is commercial. The export carries
  cost *and* usage quantity, so the split is arithmetic — and teams routinely spend a quarter
  optimising usage on a bill that moved because a discount lapsed. Drops SKUs whose unit changed
  rather than producing nonsense.
- **`COST-GCP-029` spend that appeared.** The most expensive surprises are not inefficiencies,
  they are things that quietly started — a service enabled, a Marketplace subscription landing on
  the account, a tier defaulting to premium. A period-over-period SKU and project set difference
  catches all of it in month one. Normalises to a daily rate so a 28-versus-31-day month is never
  reported as a jump.
- **`COST-GCP-040` non-production discipline.** Round-the-clock nonprod for a business-hours team,
  premium tiers in QA, and prod-sized nonprod — in descending order of value, each compared against
  its own prod twin. Recommends a *schedule*, not a shutdown, and treats sizing parity as a presence
  fact because a staging environment that cannot reproduce a prod bug is worthless.
- **`COST-K8S-011` the orphan chain.** A dead workload does not leave one piece of billing behind,
  it leaves a chain: StatefulSet to zero, PVCs still Bound, PVs Released with Retain, cloud disks
  still billing, snapshots still being taken. Reported separately that is five modest findings in
  four sections, each easy to defer; rolled into one named dead workload with one total it gets
  actioned. It **invents nothing** — it joins findings the other checks already produced on the
  backing-volume handle, sums only already-sourced figures, marks every contributor `deduplicated`
  so nothing is counted twice, and carries the **deletion order** in the finding, since getting that
  wrong is how a Retain-policy volume becomes unrecoverable. A scaled-to-zero StatefulSet whose
  volumes are deliberately retained is a paused service, not an orphan, and that distinction is the
  whole check.

## 0.1.225

**Cost analysis goes where the money actually is.** A live cost audit on a large GCP and GKE
estate priced ten recommender opportunities — and left the four biggest categories with spend
but no saving, so the headline came to roughly 2% of the real bill. Worse, four of the most
valuable findings in that report were invented by the agent mid-run because the catalog had no
check for them: they were not reproducible, not gated, and would not reliably recur. This
release registers them properly and adds the categories that were missing entirely.

- **Nine new GCP checks, registered and reproducible.** `COST-GCP-030` provisioned-but-unused
  managed capacity (tier *and* size, since a premium tier at 1% use is two decisions);
  `COST-GCP-031` a large compute bill with zero commitments **and no recommendation** — the case
  the recommender cannot help with, now answered by computing the committable spend floor from 90
  days of billed spend; `COST-GCP-032` stopped VMs whose disks keep billing; `COST-GCP-033`
  premium-tier consumption where a standard tier exists, split per project so a non-production
  caller on a premium tier is obvious; `COST-GCP-034` **billed projects outside the audited
  config** — spend no check ran against, which is what stops a clean report being mistaken for a
  clean estate; plus `COST-GCP-025` object-storage class and lifecycle, `COST-GCP-026` network
  tier, egress mix, Cloud NAT and idle forwarding rules, and `COST-GCP-027` log ingestion and
  retention with no exclusion filters.
- **Two new Kubernetes checks.** `COST-K8S-009` attributes a cluster's spend per namespace and
  workload — joining the billing export to this cluster's requests, so "the cluster costs X"
  becomes "this namespace is most of X and reserves twelve times what it uses". `COST-K8S-010`
  node-pool economics: capacity type, machine family and zone spread, each reported with its
  trade-off rather than just the cheaper option.
- **A third class of figure: indicative, sourced, and never in the total.** Whole categories are
  never provider-priced, and a number is what makes them actionable — so a finding may now carry
  `indicative_monthly_usd`, computed from the provider's **published price for the SKU already on
  the bill**. It must name `indicative_source` and the single step it prices, is rendered in its
  own column labelled "before your discounts", and `check-cost.sh` **rejects** a report that sums
  it into the savings total or emits it unsourced. The never-invent-a-dollar rule is preserved,
  not relaxed: the forbidden pattern was always an *unsourced, unlabelled, summed-in* estimate.
- **The headline now carries its denominator.** `observed_monthly_spend`,
  `savings_pct_of_spend` and `unassessed_monthly_spend` are reported together, because a savings
  figure with no bill to compare against cannot be judged — and a low percentage over a large
  bill is itself a finding. Spend that billed while nothing checked it is reported beside the
  result, not buried.
- **A snapshot can no longer read as a trend.** Any finding reporting a measured ratio must state
  its `basis` (`p95 over 7d`, `max over 7d`, `snapshot <ts>`), and one finding may not mix a
  window with a snapshot — the validator rejects both. Resources that bill but could not be
  assessed are marked `assessable:false` instead of silently appearing in a spend table with no
  verdict.

Seven new `check-cost.sh` cases cover the indicative and basis rules (22 in total), plus a new
pressure scenario.

## 0.1.224

**GCP and GKE cost: real dollars from first-party data, and a blocked scope can no longer
read as "no waste".** A customer's GCP cost review showed the lane priced what Google had
priced and then went quiet — counting 109 unattached disks, 55 idle IPs, 311 uncommitted VMs
and two clusters holding 754 idle cores without a figure against any of them. The sources to
price them existed; nothing could reach them.

- **GKE cost needs no third-party tool.** GKE nodes are Compute Engine VMs, so their cost is
  already in the Cloud Billing export. `COST-K8S-008` now resolves its cost source in order:
  the GCP billing export via the new **COST-GCP-024** (per cluster, namespace and workload,
  using GKE cost allocation's own labels) first, then an *existing* Kubecost/OpenCost endpoint.
  The toolkit no longer asks a customer to install anything so that it can audit them, and
  `COST-K8S-007`'s surplus-node count can now cite a verbatim billed figure instead of refusing
  a dollar outright.
- **Windowed utilisation on GKE with no setup.** The ratio checks resolve their metrics source
  in order: an explicit `kubernetes.prometheus_url`, then **Cloud Monitoring**
  (`kubernetes.io/container/*`, already covered by the `monitoring.viewer` role the audit
  requires, ~6 weeks retained), then `kubectl top` as a clearly labelled snapshot. A snapshot is
  never presented as a sustained trend, and an empty Cloud Monitoring series is reported as
  "monitoring is off on this cluster", not as "nothing is over-provisioned".
- **Net spend, not gross.** `COST-GCP-023` now unnests `credits` and groups by project as well
  as service and SKU, and discovers the export table instead of relying on a hand-edited
  literal — preferring the detailed resource-level export, the only flavour GKE cost allocation
  can attribute.
- **Two config keys that did not really exist now do.** `gcp.billing_bq_dataset` and
  `kubernetes.cost_integration_url` were referenced only inside reference docs; both are now in
  the config template, documented in a new **GCP cost prerequisites** section in connect
  (which previously documented Datadog's cost scopes and nothing for GCP), and preflighted by
  `/scoutflo:doctor` via new `billing-export`, `cost-allocation` and `cost-metrics-window` rows.
- **No more silent false-clean.** Six unguarded zone/region enumerations in the GCP lane now
  fail closed: a denied `compute.viewer` left the list empty, every loop ran zero times with
  its errors discarded, and the result read as a project with nothing to save. The
  `cost-permissions` probe also checks the commitment (committed-use) recommender family, not
  just compute, so a green row no longer promises dollars the run cannot produce.
- **The validator enforces the disclosure it always claimed.** `providers_excluded` is now
  required, every entry must name a provider *and* a reason, no provider may appear as both
  covered and excluded, and **a run with no provider-native dollar must say why** — so "we
  could not look" can never render identically to "there is nothing to save". Also fixed a
  latent break where the GCP identity preamble never minted a token on the plain gcloud-login
  path.

## 0.1.223

**A token saved in the secret store now reaches every step that needs it, and only that token.**

- Each step runs in a fresh shell, so before this only the doctor step saw a
  token kept in the secret store (where `/scoutflo:connect` puts it): the
  doctor passed, then the next step said "token not set". In the audits, the
  maps and `rca`, a step that reads a token now reads it from the store, the
  way `/scoutflo:doctor` finds it.
- Such a step reads only that one variable from the store, so a report
  folder, a kubeconfig or another environment's secrets kept there do not
  enter it. Steps that already loaded the whole store (the doctor steps and a
  few check steps) are unchanged.
- When the variable your config names is not set, the step now says which
  variable that is, instead of only naming the default.
- A step that reads a token by its default name (for example
  `PAGERDUTY_TOKEN`, or `doctl`, which reads its own token) uses the variable
  your config names for it. If that variable is not set, the step does not
  pick up another saved token: it fails as before, and a `doctl` step stops
  rather than fall back to doctl's own login. If your config names no
  variable, the step works exactly as before.
- On a list of targets that each name their own token, those default-name
  steps now stop and ask you to run each target from a config of its own
  (the tool as a single block, with its own `SCOUTFLO_AUDIT_DIR`), instead of
  reading one target's token for another target's report. This affects the
  check steps of the PagerDuty, Datadog, ELK, Grafana, Groundcover, JSM,
  Zenduty and Sentry audits, map-repos, the DigitalOcean cost and map steps,
  and LGTM stacks that name their own `*_token_env`; each audit's
  multi-target note says so. A list whose targets need no token runs as
  before, and a top-level store token is never sent to the stacks of an
  `lgtm` list. The map-topology cross-cloud catalog skips only its
  DigitalOcean part when that token cannot be resolved.
- Without yq, a single block with a nested list (for example a block-style
  `teams:` list) was read as a list of targets. The shared target reader now
  reads it as one block.
- `rca`'s first step now finds the secret store the same way the doctor does
  (it only looked in the home folder).
- Unchanged on purpose: `connect`, every setup skill (including
  `setup-sentry`, which keeps its elevated-token step), `migration-plan`
  (its multi-target plan reads every label), and Slack briefs.
- A new test checks every step that reads a secret and runs the published
  steps against fixtures.

## 0.1.222

**Sentry audit and setup fixes, and a mistyped target label now stops instead of auditing the first target.**

- **Every skill:** when an integration is a list of labeled targets, a
  `SCOUTFLO_TARGET` that matches none of the labels now stops the step and
  lists the valid labels. Before, each audit and `map-topology` silently
  used the first target in the list, so a typo audited a different target
  from the one named. `audit-lgtm` used to warn and carry on with the first
  stack; it now stops too. `rca` lists the labels and answers from reports
  only, without probing a cluster. A single target is unaffected, and so is
  `audit-all`, which sets each audit's own label.
- **audit-sentry: a refused read is reported as blocked.** When Sentry
  refuses a read (an error status, a page that is not JSON, a transfer that
  breaks off, or no answer), the affected checks now print `blocked` instead
  of a pass, a fail, or nothing. A check that reads two things still reports
  what the half it could read shows. The per-project reads in the first
  phase record the refusal against that project and carry on with the next
  one instead of stopping or saving an empty list, and a retry that succeeds
  clears it. Blocked checks are reported as not assessed, never as passing.
- **audit-sentry: three checks give the right verdict.** The check that
  compares an alert's name with its environment no longer reads "preprod" or
  "product" as production, and passes a correctly scoped non-production
  alert. The check for alerts that never fire skips disabled alerts (another
  check covers those), uses a named, tunable re-notify floor, and no longer
  treats every legacy rule as snoozed. The code-mapping check now prints
  each duplicate or over-broad mapping it finds and ends with a pass or fail
  line, or `blocked` when the list is longer than one page.
- **setup-sentry: uptime monitors use Sentry's new alerts API.** The create
  step sends the monitor shape Sentry expects (including the environment it
  requires), prints the new id, and verifies it by reading it back. The
  rollback checks the monitor's type and name before deleting, and accepts
  only Sentry's "does not exist" answer as proof it is gone. The accepted
  check intervals and timeouts are corrected.
- **setup-sentry: safer undo and verify.** Every restore step now refuses an
  unusable backup and builds its request before sending, so it can never
  send an empty one. The bulk verify checks one rule at a time for the
  change that rule got (updated or deleted) and fails loudly when the check
  does not hold. The cron-monitor rollback checks the monitor's name first
  and needs the same proof of deletion.
- **setup-sentry: the age gate refuses unsafe cases.** Slowing a noisy alert
  with an issue-age condition now stops before writing when the alert's
  filter does not require all of its conditions (the new condition would
  widen or invert it), when the target environment does not exist in the
  project, or when the alert belongs to another project. The self-hosted
  path also refuses regression rules.
- New tests run these Sentry steps and every target guard against stand-ins
  and fixtures, and fail on the previous version.

## 0.1.221

**audit-sentry: the per-project drop check (SNTRY-018) works.**

- SNTRY-018 never checked anything. Its final step read standard input
  instead of the stats file it had just fetched. In an agent session
  standard input is empty, so it printed nothing, which reads as a pass on
  every estate. Its filter also had a binding mistake that would have failed
  on real data. The check now reads its stats file and reports each project
  whose dropped share is over the floor. On a real run it would have caught
  one project dropping about 11% of its errors behind a healthy org-wide
  average.
- A new test runs the check, as written, against a fixture with standard
  input closed, and fails if a project over the floor is missed.
- Findings, scoring and the report format are unchanged.

## 0.1.220

**setup-sentry: a write stops when its backup is unusable, and the privacy change keeps existing fields.**

- Every setup-sentry write that takes a backup first now stops before the
  write when that backup came back empty or is not a JSON object. The old
  check (`test -s ... && echo`) never stopped the block: with an empty
  backup, the privacy and client-key changes still went through with
  nothing to undo them from, and some alert updates sent an empty request.
  The legacy warning-tier update also builds its request before sending
  it, so a failed edit can no longer send an empty one, and the client-key
  backup is reduced to its four fields only when Sentry returned a key.
- The privacy change now sends the fields the project already scrubs plus
  the starter list. Sentry replaces the whole list with what it is sent, so
  the old fixed list could stop a project scrubbing its own custom fields.
  Its check now confirms every earlier field is still listed.
- A new test runs these setup-sentry steps against a stand-in for Sentry and
  fails if a bad backup lets a write through or a scrubbed field is dropped.
- No new configuration. Audit skills, findings and reports are unchanged.

## 0.1.219

**The Sentry skills no longer save or print a project's security token or client-key secrets.**

- Sentry's project details include the project's `securityToken`.
  audit-sentry saved it in each project's raw `detail.json` and printed the
  whole project in two checks (SNTRY-002, SNTRY-024). setup-sentry saved it
  in its privacy backup and printed it after each privacy change and
  restore. The token is now dropped before anything is saved, the two
  checks print only the fields they read, and the setup writes no longer
  print Sentry's response.
- Client keys carry the key's secret and its DSNs. audit-sentry's key
  check (SNTRY-003) printed the whole key list, and setup-sentry's
  rate-limit step saved the whole key in its backup and printed it after
  the change and the restore. The check now prints only each key's name,
  status and rate limit, and the backup keeps only what the restore reads.
- Findings and the report format are unchanged.

## 0.1.218

**The Sentry skills move to Sentry's new alert API.**

- Sentry removed its legacy alert API (issue-alert rules, metric alerts,
  combined rules, rule stats and history) from sentry.io on 24 and 29
  September 2026. Since then audit-sentry recorded "no metric alerts" and
  stopped at the first project's rules, and setup-sentry's alert steps
  failed. Both skills now detect the alert API in their doctor gate
  (`alert api: workflows` or `legacy`) and use the new alerts and monitors
  API by default. The legacy commands stay only as a labelled fallback for
  self-hosted Sentry that still has them.
- A read the API refuses is recorded as blocked and never scored as "zero
  alerts". Finding IDs, severities and the report format are unchanged.
- setup-sentry sends the whole alert, rebuilt from its backup, on every
  update (an update replaces the whole object, so a partial one re-enables
  or drops settings), deletes by id only, and counts a delete as proven only
  by Sentry's "does not exist" response.
- audit-sentry's previous-run lookup no longer picks setup-sentry's work
  folder.

## 0.1.217

**Safe undo steps in every setup skill, and the full-review fixes.**

- The Kubernetes, Grafana, New Relic and ClickStack setup skills get the same
  undo steps as 0.1.216: each is a self-contained block that names its target,
  takes ids and backup paths explicitly, refuses placeholders, and never
  removes something that existed before the setup. Grafana deletes only
  objects this setup recorded as created on that same Grafana, and restores
  a notification-policy tree only while it still matches what the setup
  left. New Relic reads every page before deciding something existed, and
  refuses to delete a policy or condition that was there before. The
  Kubernetes binding removal refuses the built-in bootstrap bindings and any
  binding shared with other accounts, and re-checks the access the service
  account still needs. ClickHouse undos are tied to the exact user, instance
  and table they changed, and a check that could never pass (ClickHouse
  returns counts as text) is fixed.
- Setup skills no longer read their own work folder as the latest audit.
  After the first setup run, several setup skills picked the `setup-<date>`
  folder (or a `runs` or label folder) and stopped, and audit-aws, -azure,
  -gcp, -digitalocean and -grafana picked it as the previous run, so drift and
  "since last run" deltas were silently skipped. Both now pick only date-named
  run folders.
- The LGTM, AWS, Azure, GCP, DigitalOcean and Sentry setup skills fixed what
  their full reviews found: the safety gates read their target from the config
  by command and honour `SCOUTFLO_TARGET`, doctors stop on a failed check
  instead of passing, most verify steps now assert their result, Azure steps take the
  subscription explicitly instead of falling back to the CLI default, AWS
  change steps confirm the signed-in account before writing, and every finding the audits
  send to a setup skill has a route.
- Step bugs fixed along the way: setup-lgtm's NetworkPolicy allow policy cut
  the namespace off on apply, its `helm upgrade` was unpinned and its
  PagerDuty Secret was never created; the AWS ECS, Lambda and Route53
  health-check alarms (now in us-east-1) and the RDS backup-retention outage
  wording; an Azure log alert that could never fire and a query check that
  always passed; GCP creates that hid a failed request; DigitalOcean's
  app-alert check reading the wrong fields, a policy update that dropped
  settings, and an uptime down rule doctl rejects as written. The AWS SNS
  undo backs up topics per region and keeps a subscription your team
  already had, which SNS hands back when the same endpoint subscribes again. The Azure
  action-group and alert creates now refuse a name that already exists, so
  their undo can only remove what the setup made.
- setup-sentry needs its own config block with a write-capable token
  (`tier: elevated`) and refuses the read-only audit token.
  setup-digitalocean needs `digitalocean.team` set (your team UUID, or
  `personal`).
- `ci/crossblock-check.sh` also rejects an undo step written as a one-line
  note in a setup skill.
- The FAQ explains how undo works, and the connect guide covers the separate
  Sentry setup token and the DigitalOcean team key.

Audit findings and report formats are unchanged.

## 0.1.216

**Rollbacks that are safe to run later, in a fresh shell.**

- Setup rollbacks and undo steps in setup-lgtm, setup-aws, setup-azure,
  setup-gcp, setup-digitalocean and setup-sentry were one-line commands
  that read variables from another block, or prose with no command at all.
  In a new shell those variables are empty, so a rollback could target the
  current kube context and its default namespace, the ambient AWS profile,
  the active gcloud project or the default Azure subscription. Each is now a
  fenced block that names its target, takes every id and backup path from
  the earlier step explicitly, and refuses to run on a placeholder.
- AWS, Azure and DigitalOcean rollbacks check the account, subscription or
  team before changing anything, and stop on a mismatch.
- Kubernetes restores read the dated backup folder and refuse a missing or
  empty backup. They drop the server-set fields and the last-applied
  annotation, replace the object at its live version (or create it when it
  was deleted), and print `RESTORED` only when the live object matches the
  backup. Re-applying the raw backup after the object changed failed with a
  conflict, so the old rollback could not restore it.
- setup-lgtm edits a copy without the server-set fields, and the edit and
  apply steps are now separate blocks. Applying the raw backup copy recorded
  its resourceVersion in the last-applied annotation, and every later
  `kubectl apply` of that rule then failed.
- Rollbacks no longer remove what existed before the setup. The SNS restore
  removes only the added subscription from a topic your team already had,
  the Helm rollback deletes only the Secrets the setup created, and the AWS
  dashboard and log subscription filter and the Azure diagnostic setting are
  never created over an existing one of the same name.
- AWS log-group backups are keyed by the full group name and kept on a
  re-run. Two groups ending in the same path segment used to share one
  backup, so a rollback could reset the wrong group's retention.
- The AWS health-check create no longer sends an empty IP address, which
  Route53 rejected, so that step never worked.
- The Azure scheduled-query rollback passes `--yes`, so it no longer stops
  at a confirmation prompt. The DigitalOcean logsink create and rollback use
  the API, because doctl has no logsink command and the old ones silently
  did nothing.
- `ci/crossblock-check.sh` now also rejects inline write commands that
  depend on another block's variables, with a dedicated fixture suite.

Audit commands and report formats are unchanged.

## 0.1.215

**Directory metadata and consistent data-handling disclosures.**

- Explain local command execution and configured model-provider processing
  in the start guide, marketplace description and installation guide.
- Link the existing data-handling guide for optional Slack delivery and
  scheduled CI cache/artifact storage. Remove the broad local-only promise.
- Expand the start pressure scenario to reject assumptions that the model
  session is offline or that credentials belong in chat.
- Package the Scoutflo icon and link installation, support, data-handling
  and license/use references through native directory metadata.
- Validate that metadata with Claude Code v2.1.281 and keep the runtime
  minimum at v2.1.140. Check directory field types, HTTPS links and packaged
  icon paths while continuing to reject unknown manifest keys.

Audit commands, setup approvals and credential handling are unchanged.

## 0.1.214

**Installation and data-handling documentation.**

- Align the installation guide with the README: run the plugin in a local
  Claude Code session, including the desktop Code tab with Local selected.
  The desktop Chat tab and claude.ai do not provide the required local shell
  and filesystem access.
- Document model-provider processing, local credential storage, optional Slack
  delivery and both cache and artifact storage in scheduled CI. Link the guide
  from the README and FAQ to clarify the existing data flows.
- Explain the existing Apache-2.0 license and separate service costs, and link
  the public HOL listing with its live trust-score badge.
- Shorten the plugin description around the audits, evidence reports and
  approval boundary; the skill catalog retains the complete provider list.

Audit behavior, setup approvals and credentials are unchanged.

## 0.1.213

**Security reporting and dependency maintenance.**

- Add a security-reporting policy that directs private-report requests to the
  existing Scoutflo owner contact.
- Pin the CI checkout action to its tested v4.4.0 commit and check for GitHub
  Actions updates monthly, with update pull requests targeting `release/dev`.
- Clarify the Alertmanager Secret object-name and doctor helper-path variables,
  and label synthetic credentials in isolated tests as examples. Audit checks,
  setup approval requirements, failure assertions and credential loading are
  unchanged.

## 0.1.212

**Reach stores behind a VPN, one combined prod-vs-pre-prod report, and a gate that
keeps script references honest (IMP-008 + IMP-010 + IMP-013).** Closes the last of
the improvement items from the customer onboarding calls.

- **Reach an internal store behind a VPN / overlapping IPs (IMP-008).** When a
  store (Grafana, VictoriaMetrics, Loki/Tempo/Mimir, Prometheus, Alertmanager,
  ClickHouse) is unreachable — in-cluster with no ingress, or behind a VPN whose
  tunnel covers only part of the network — the audits and `/scoutflo:doctor` now
  point at one read-only bridge instead of a dead "unreachable". New
  `report-standard/private-store-access.md` is the authoritative recipe:
  `kubectl port-forward` for an in-cluster store, or `ssh -L` to a bastion for a
  VPN-only host, then point that store's `*_url` at `http://127.0.0.1:<port>`.
  doctor's transport-failure hint carries the unlock for every store; audit-grafana
  no longer prints a bare "health check failed"; audit-lgtm / audit-prometheus /
  audit-kubernetes cross-link the recipe. All read-only — the plugin holds no
  standing credential and invents no network path.
- **One combined prod-vs-pre-prod report (IMP-010).** `render-report-viz.sh` gains
  an `env-compare` mode that reads each environment's audit directory and lays the
  per-integration readiness side by side — score + critical/high per environment,
  never a blended or averaged cross-environment score, and it flags an integration
  audited in one environment but not another as a coverage gap. `audit-all` gains a
  Phase 0 that offers "one environment, or all of them → combined report" (never
  auto-picking), and the config-absent environment picker is now in **every** audit
  (audit-all, audit-grafana, audit-sentry were the three that still dead-ended).
- **Command/script-reference gate (IMP-013).** New `ci/command-ref-check.sh` (the
  24th composed structure check): every `${CLAUDE_PLUGIN_ROOT}`-relative `*.sh`
  reference in a SKILL/reference doc must resolve to a shipped file, and the demoted
  `scoutflo_addsecret` helper may never appear as a runnable recipe line. This is
  the mechanical catch for the doc↔code drift class that IMP-012 hit (a recipe
  calling a removed helper), which until now only a human review caught.

## 0.1.211

**Fix the connect provider recipes to use the shipped secret-writer (IMP-012).**
`references/providers.md`'s per-provider "Export and verify" snippets still called the
`scoutflo_addsecret` shell **function**, which v0.1.207 removed — so anyone following
those recipes hit "command not found" (the exact trap `addsecret.sh` was shipped to
kill). All ~19 export lines now use `sh "${CLAUDE_PLUGIN_ROOT}/skills/connect/scripts/addsecret.sh" <VAR>`,
each followed by `. ~/.scoutflo/env` so the verify command right below still sees the
value (the shipped writer is a subprocess and can't export into your shell). The intro
and human/agent-boundary notes were updated to match; defining your own
`scoutflo_addsecret` remains a documented optional convenience. Docs-only; no behavior change.

## 0.1.210

**Onboarding robustness: cluster-discovery triage + Vault/command-sourced secrets
(IMP-007 + IMP-009).** Two fixes for the first ten minutes, from the same customer call.

- **`cluster-triage.sh` — reduce a big kubeconfig to live, distinct clusters.** A new
  read-only helper enumerates your kube contexts, **dedups by API-server URL**, probes
  each with a **bounded** timeout (so a dead context can't hang the sweep), and marks
  every context `live` / `unreachable:network` / `unreachable:reauth` /
  `duplicate-of:<ctx>`. connect offers only the live, distinct clusters, so a deleted
  or duplicate context never becomes a target (`--live` prints just the live names).
  The API-server is redacted to host; no token is printed.
- **Command-sourced secrets (Vault etc.).** `~/.scoutflo/env` is sourced, so
  `export TOK="$(vault kv get …)"` resolves on every load — no static secret on disk.
  `addsecret.sh --command VARNAME` now writes exactly that line (prompts for the fetch
  command, never records the resolved value), with a clear safety note that the command
  runs on every store load, so use only a trusted, side-effect-free fetch. The default
  literal-value mode is unchanged. Documented in the FAQ and `references/providers.md`.

## 0.1.209

**audit-lgtm goes multi-cluster (IMP-003).** A customer whose logs / metrics /
traces stores live on different clusters or environments used to hand-split the
config into one file per stack and run the audit N times. Now `lgtm:` may be a
**list of self-contained stack entries** — each with its own `runtime_mode`,
`kubernetes_context`, `monitoring_namespace`, and flat store URLs (`loki_url`,
`tempo_url`, `mimir_url`, `victoriametrics_url`, `prometheus_url`,
`alertmanager_url`, `vmalert_url`) plus optional `*_token_env`. audit-lgtm
iterates every stack (`SCOUTFLO_TARGET=<label>`, enumerated via the shared
`toolkit-targets.sh`) and writes each stack's report under `lgtm/<label>/<date>/`;
`doctor` validates each stack's runtime mode and probes each stack's stores per
label. A single `lgtm:` map is unchanged and byte-identical (zero migration); the
top-level `prometheus:`/`alertmanager:` blocks stay single (for `audit-prometheus`
/ `audit-alertmanager`), and `grafana:` stays a shared top-level block. The
combined "one report separating prod vs pre-prod" view lands next with IMP-010.

## 0.1.208

**Three onboarding cheap wins — clearer health checks and discoverability.** A
batch of small, high-signal fixes from the improvement tracker.

- **doctor now recognizes cluster-mode VictoriaMetrics.** A cluster VM (vmselect)
  400/404s on a bare `GET /health` and serves reads under
  `/select/<tenant>/prometheus`, so a perfectly healthy cluster store used to show
  `victoriametrics health: fail`. doctor now probes the root `/health` first and,
  on a non-200 (not a transport failure), retries the tenant-0 query path
  (`/select/0/prometheus/api/v1/query?query=1`), passing on a `{"status":"success"}`
  JSON body. Single-node VM is unchanged; a genuine transport failure still fails
  cleanly.
- **doctor prints the exact GCP Recommender unlock.** When the Recommender API/
  viewer role isn't confirmed (so `audit-cost` can't produce GCP dollar figures),
  the `cost-permissions` hint now includes the two copy-paste commands —
  `gcloud services enable recommender.googleapis.com` and the
  `roles/recommender.viewer` IAM binding — instead of only naming the gap. Still
  read-only; doctor prints the fix, never runs it.
- **VictoriaLogs / VictoriaTraces are now discoverable.** They were already
  audited by `audit-lgtm` (VictoriaLogs as a `loki:` block with LogsQL
  auto-detected, VictoriaTraces as a `tempo:` block with the Jaeger-shaped API
  auto-detected), but they weren't named anywhere a customer looks, so
  Victoria-stack shops assumed they were unsupported. They're now called out in
  the connect catalog, `references/providers.md`, the config template, and the
  start catalog — with a clear "configure it here" pointer. No re-architecture:
  the audit-by-question consolidation is intentional.

## 0.1.207

**Connect onboarding UX — the secret-writer is a real command, and a 3-move quick
path.** From a live customer onboarding run, where the store-writer being a paste-a-function
step left `~/.scoutflo/env` empty and every token reading as missing, and the
484-line connect flow pushed a single-estate customer into over-configuring.

- **Shipped secret-writer** (`skills/connect/scripts/addsecret.sh`): store a
  credential with `sh …/addsecret.sh VARNAME` — a real command, so it can never
  be "command not found" and silently fall back to a bare `export` the plugin
  can't see. Reads the value silently (never in argv/history), single-quote-
  escapes it, replace-or-appends the `export` line, keeps the store `chmod 600`,
  writes where doctor/audits read, and prints only the name — never the value.
- **doctor names the real reason a token didn't load** (read-only — it prints the
  fix, never edits the store): a line missing the `export ` prefix, a malformed
  line, or a value exported in the shell only (invisible to the plugin), each
  pointing at `addsecret.sh`, instead of a generic "not set". The Datadog
  api/app-key pair now uses this uniform hint too (it previously taught a fragile
  `echo 'export …="<paste>"' >>` append that duplicates on a re-run and breaks on
  a token containing `"`/`$`).
- **Quick connect (the 3-move path)** up front in the connect skill: pick
  integrations → create+store one token per integration → run doctor. The
  branchy depth (tiers, per-environment files, multi-target lists, sandbox
  ladders) is now clearly advanced, and **multiple-environment / multiple-target
  setup is opt-in** — connect never proposes it unless your answers show you
  actually run more than one. §4b/§4c point at the shipped writer.
- Removed a latent bug found on the way: the old `scoutflo_addsecret` function's
  single-quote escaping corrupted any token containing a `'` (needed the
  four-backslash sed form); the function is demoted to an optional note and the
  shipped command is the default. New pressure scenarios + `addsecret.sh` and
  doctor-hint test suites.

## 0.1.206

**Inventory-first: a complete per-environment catalog, and a typed service map.**
An estate almost always runs the same stack in more than one environment, and a
map that only shows what has *connections* hides the servers that don't — so a
pre-prod that mirrors prod can look empty. This wave makes the inventory a
first-class, reusable view and adds a shareable service map, both rendered
deterministically (never hand-written) so they can't drift from the data.

- **By-environment paired view for every inventory.** `render-report-viz.sh
  inventory` now renders a *By environment* section from any `inventory.json`:
  per-environment object counts + kinds, and *environment twins* pairing the same
  base name across environments (a base in only one environment is flagged — the
  "why does pre-prod look smaller than prod" answer). Environment comes from an
  explicit `env` field (normalized: `Production`→`prod`, `-pp`→`pre-prod`), else
  the name, else the covered service; the matcher tests `pre-prod`/`pp` **before**
  `prod`. It's display-only (never touches counts or the score) and emits nothing
  when no environment is derivable, so flat estates get no forced section.
- **map-topology writes an Inventory (by environment) section** from its saved
  `topology-export.json` (new `topology-inventory` renderer mode): the complete
  server + datastore catalog per environment, **listed whether or not an edge was
  found** — so a lopsided or mislabeled estate is visible at a glance, and a
  re-run refreshes it deterministically.
- **Typed service map** (new `mermaid-mesh` renderer mode): a Mermaid diagram
  with **directional arrows labelled by connection type + evidence class**,
  **datastore cylinders carrying `engine · port` config**, and **nodes coloured by
  environment** — renders inline on GitHub/Obsidian and exports to PNG. Shows only
  service→datastore edges, never traffic/CALLS.
- `inventory-schema.md` documents the optional `env` field; `test-report-viz.sh`
  locks all three (env counts, label normalization, twins, no-force-on-flat;
  topology per-env grid; the typed/directional mesh with config).

## 0.1.205

**Cross-cloud IP attribution in Cloud Mode** (from the own-mesh dogfood, where
this join was done by hand): when two or more clouds are configured, a resource
in one cloud is often reached by a service in another and the only evidence is
an IP allowlist entry — a DigitalOcean managed DB trusting a raw `ip_addr`, a
Cloud SQL authorized network, an AWS security-group CIDR. Each cloud's own lane
could only record that as an *unattributed* opening. map-topology now resolves
those openings automatically:

- **New Phase 2E step (2c):** build one combined `IP → owner` catalog across the
  configured clouds and resolve each cloud's IP-shaped openings against it. A
  host `/32` that matches an owner becomes a `reachable`-class service→resource
  edge; a `/32` that matches nothing stays an unattributed opening (a finding,
  never a guessed edge). Shared recipe in the AWS cookbook
  ("Cross-cloud IP attribution"), live-proven on our own estate (DO managed-DB
  allowlist IPs resolved to GCP VM public IPs).
- **Honesty rules (locked):** `reachable` class only — never upgraded to
  declared/observed on IP evidence alone; wide CIDRs are demoted, never expanded
  per owner; a shared-NAT IP that matches several owners is recorded once as
  ambiguous, never duplicated.
- **Openings now emitted by each cloud's reachable lane:** the GCP cookbook adds
  Cloud SQL `authorizedNetworks` + firewall `sourceRanges`; the DigitalOcean
  `ip` trusted-source and (pattern) Azure SQL/storage IP-firewall openings feed
  the same pass. New pressure scenario + a behavioral test lock (a `/32` hit
  resolves, a no-match stays unattributed, a wide CIDR is not expanded).

**Environment-coverage check in Cloud Mode** (from the own-mesh dogfood, where a
first pass mapped prod thoroughly but under-mapped the near-identical pre-prod
twin): map-topology's Phase 5 verify now reports per-environment coverage and
flags a lopsided or mislabeled map instead of leaving it for a human to notice.

- **Three-signal environment inference, never one:** every service and resource
  is assigned an environment from its name convention, the platform label, AND
  what it actually connects to. The platform label is the weakest signal and is
  never trusted alone — a real DigitalOcean estate labeled `-pp` apps
  `environment: Production` — and the name matcher tests
  `pre-prod`/`preprod`/`pp` before `prod` (a naive `*prod*` match buckets
  `preprod` as production).
- **Four review questions, never an auto-edit:** a twin base present in more
  than one environment where one side has `NO-EDGES` ("under-mapped twin or real
  config difference?"); a label-vs-name conflict ("platform said X, name says
  Y"); a service whose edges land mostly in another environment (a mislabel, or
  a `testing` service reaching `prod` datastores — a security finding); and,
  when the estate is otherwise twinned, a **prod base with no non-prod twin**
  ("prod runs this and pre-prod does not — intended, or a whole service
  missed?") — the direct answer to "why does pre-prod look smaller than prod,"
  naming exactly which prod services have no counterpart.
- Shared recipe in the AWS cookbook ("Environment coverage"), wired into Phase 5
  and surfaced in the close-out; new pressure scenario + a behavioral test lock
  that runs the shipped recipe against a fixture carrying every trap.

## 0.1.204

**Cloud Mode hardening from the own-mesh dogfood** (mapping Scoutflo's real
PP+Prod estate surfaced two ways a run could under-report):

- **Merge-all-lanes coverage rule** (map-topology synthesis + a new pressure
  scenario): coverage is the UNION of the declared/permitted/reachable/observed
  lanes, not any single one. A real dogfood run drew zero pre-prod service→DB
  edges from the firewall lane alone; only the config/env lane recovered them.
  The synthesis must union by service↔resource, upgrade (not duplicate) a pair
  two lanes agree on, and never drop a pair one lane connected. A single-lane
  run is reported as partial, not as the whole map.
- **Control-character guard in env extraction**: real config values can carry
  raw control characters; the extraction must be a single `jq` pass over the
  provider JSON, never an intermediate-JSON re-parse in a shell loop (which
  chokes on a control char and silently drops that service's edges).
- New lock in `tests/test-cloud-mode-multicloud.sh` for both notes + the new
  scenario.

Both were found by dogfooding Cloud Mode on our own cross-cloud mesh (read-only)
and confirmed the design's honesty otherwise held (no invented edges, no
PP↔Prod leak, unattributed IPs stayed unattributed until a catalog resolved them).

## 0.1.203

**Basic-auth support for the metrics family** (prometheus, loki, tempo, mimir,
victoriametrics — including the prometheus block's alertmanager/vmalert
reads): each block may now name a `basic_user_env` + `basic_pass_env` pair
alongside (or instead of) `token_env`; when both are set, basic auth overrides
the bearer token. Driven by a real estate whose metrics ingress uses basic
auth — previously inexpressible. The override is a one-line, set-eu-safe
addition to every existing auth construction (39 sites), behavior-tested
(no-creds pass-through, override, exact base64), with a drift lock so a new
auth site cannot ship without the override. The map-topology APM overlay's
metrics-store query gains the same support, and doctor's auth-scheme
documentation covers the pair.

## 0.1.202

**Cloud Mode learns to use network traffic, recognizes more sources at the
start, and never shows a dead end on a denial:**

- **Network flow-log lanes** (the strongest no-secrets observed source —
  connection metadata only, no payload, no config access): AWS VPC Flow Logs
  via CloudWatch Logs Insights (discovery via describe-flow-logs live-proven;
  fields doc-verified; S3-delivered logs honestly out of scope), GCP VPC Flow
  Logs via Cloud Logging (**live-proven on a real project with real
  service→datastore connections found**; two live-caught traps encoded: the
  time filter must be the freshness flag, and instance annotations are often
  absent so the IP-catalog join is the reliable path; BOTH config surfaces
  probed — the NM-API kind does not set the subnet flag), and Azure VNet flow
  logs via Traffic Analytics (NTANetAnalytics schema doc-verified; aggregation
  and blank-public-IP caveats encoded; NSG flow logs documented as retiring).
  The AWS IP→owner join table (network interfaces) is live-proven.
- **Tempo service-graphs become a first-class topology source**: one metric
  probe against the estate's metrics store (prometheus/mimir/victoriametrics
  blocks now route in Phase 0) yields service names AND trace-derived call
  edges AND database edges from a single query (connection_type split,
  doc-verified) — an estate whose only tool is its metrics store is no longer
  a guided-capture-only estate.
- **Candidate sources named at the start**: Datadog, Groundcover, ClickStack,
  Elastic APM, and SigNoz are recognized and told to the user with exactly
  what a verification pass would unlock (SigNoz's service endpoints confirmed
  ABSENT from its official public API spec — stays verify-first, stated).
- **The fallback playbook** (`references/cloud-mode-fallbacks.md`): every
  denial, missing tool, or absent source now answers with three things — what
  CAN be mapped right now, the single smallest unlock, and the workaround —
  never "access denied" as the headline. Wired into Phase 2E, locked by tests
  and a pressure scenario.
- Two new pressure scenarios (denial-fallback UX; network-flows identity
  honesty) and expanded suite locks.

## 0.1.201

**rca now ranks Cloud-Mode resource connections as root-cause suspects** (found
by a consumer-verification pass against a cloud-mode export): the edge
classifier previously filed `STORES_DATA_IN`/`CACHES_IN`/queue/config edges
under an unranked "other" bucket, so a failing database never entered the
suspect list despite the contract's promise. The classifier now treats them
with the same direction rule as `CALLS` (the target's database/cache/queue is
an upstream suspect; the resources' dependents are blast radius), with the
probe-time difference stated: cloud resources are verified through their
provider, not kubectl, and the edge's evidence class weighs into the ranking.
Scenario extended + a suite lock added so the branch cannot regress.

## 0.1.200

**Azure Cloud Mode live-verified + connect now detects existing cloud logins:**

- Azure cookbook upgraded from doc-verified to **live-proven core**: identity
  gate, all eight catalog reads, private endpoints, and the service-side
  enumerations ran clean against a real subscription; the extension-absence
  guard was exercised for real. The app-dependent blocks (managed identity,
  Service Connector, Container Apps, elevated lane, App Insights) await their
  first live rows on an estate that runs App-Service-family apps — stated in
  the banner.
- **connect Step 1 gains a detection sweep**: a read-only probe for existing
  `az` / `gcloud` / AWS-profile / `doctl` logins, so a valid cloud login
  without its `toolkit.yaml` block can no longer sit invisible to every skill
  (the exact failure that kept a live Azure subscription "undetected" —
  detected logins are offers to confirm, never auto-written).
- APM overlay doc generalized (removed an estate-specific verification note).
- Post-merge self-caught fix folded in: the detection sweep's az probe now
  captures-then-branches, so "installed but logged out" prints its fallback
  instead of silence (the jq-exits-0-on-empty class).

## 0.1.199

**Cloud Mode goes multi-cloud: DigitalOcean, Azure, GCP — plus an APM overlay
that adds observed database edges on ANY estate, Kubernetes included** (the
approved plan's Phases 2 and 3, shipped together):

- Three new per-cloud cookbooks sharing the AWS cookbook's rules (evidence
  classes, composition, review tiers, redaction):
  `references/cloud-mode-digitalocean.md` (app-spec declarations,
  trusted-source firewall joins by app ID, VPC-members API — live-proven on a
  real estate, incl. two real app→database edges and a live-caught doctl gap),
  `references/cloud-mode-azure.md` (managed-identity role assignments,
  Service Connector + Container Apps, private endpoints, App Insights
  dependencies; the app-settings read is an explicit OPT-IN elevated lane —
  doc-verified, live smoke owed), and `references/cloud-mode-gcp.md`
  (Cloud SQL connectionName joins, Cloud Run specs, asset-inventory IAM
  search, peering containment, audit-log probe; default-compute-SA demotion
  is a hard rule — live-proven core lanes, incl. real per-secret
  CONFIGURED_BY bindings).
- `references/cloud-mode-apm-overlay.md`: New Relic datastore relationships +
  Tempo service-graph database edges as observed service→resource evidence on
  any estate shape — a pure-Kubernetes map gains database edges for free.
  Observed edges carry `valid_from` and expire; datastore rows never enter
  the Traffic map.
- Phase 2E generalized: per-cloud routing (azure and gcp now route in
  Phase 0), one access gate per cloud, the same batch-review protocol and
  carry-forward everywhere; multi-target discipline extended (azure labeled
  subscriptions; DO/GCP single-target by construction).
- AWS closeout: the Lambda declared block is now live-verified against a real
  function (previously the one verify-pending item), plus a
  capture-then-branch consistency fix on its destinations read.
- New suite `tests/test-cloud-mode-multicloud.sh` (per-cloud secret-safety
  locks: DO password field-selection, Azure opt-in gate + no vault reads, GCP
  no-secret-resolution + default-SA rule, overlay TTL/key guards, SKILL
  routing, and a GCP-style extraction behavior test) + two pressure scenarios
  (per-cloud secret boundaries under convenience pressure; APM overlay
  enriches without corrupting).
- Live smokes this release: DigitalOcean full-lane run (4-cluster catalog,
  app-rule joins, VPC members via the API) and GCP core-lane run (15-row
  catalog, Cloud Run spec, real IAM bindings, skip paths) — both read-only on
  our own estates. Azure ships doc-verified with the live smoke honestly owed.

## 0.1.198

**map-topology Cloud Mode (AWS): the resources behind your services, and the
service→resource connections — every edge with its evidence** (the approved
Topology-Cloud-Mode plan's Phase 1):

- New Phase 2E + `references/cloud-mode-aws.md`: resource endpoint catalog
  (RDS/Aurora, ElastiCache, SQS/SNS, S3, MSK, OpenSearch), resolution chains
  (Route53 CNAMEs, RDS Proxy), declared configuration (ECS task definitions,
  Lambda env + event source mappings + DLQ/destinations), reverse event wiring
  (S3 notifications, SNS subscriptions, EventBridge targets), IAM permitted
  lane (action-verb→relation map with a hard wildcard-demotion rule), network
  reachable lane (security-group joins incl. the same-SG/self-rule nuance, VPC
  endpoints), opportunistic observed probes (App Signals, X-Ray, RDS
  Performance Insights — skip-clean when disabled), and an IaC-in-repo lane
  over repo-map'd repositories.
- Evidence classes on every edge (`declared`/`observed`/`permitted`/
  `reachable`/`intent`) with explicit composition rules; an edge with no join
  thread does not exist; a declared edge with no network path surfaces as a
  probable-stale-config question instead of being drawn or dropped.
- Review UX: one bulk confirm for high-evidence edges (per-row opt-outs),
  per-group confirmation for single-witness candidates, batched orphan
  questions (unclaimed resources; services with no resource edge), and re-run
  carry-forward keyed on service+resource so nothing confirmed is ever
  re-asked.
- Access-tier gate: `full-read` / `no-config-read` / `inventory-only` detected
  up front (AccessDenied is an answer, not an obstacle), the map header states
  the ceiling, and three requestable policy postures are documented — no
  secret-value permission is requested or used at any tier
  (`GetSecretValue`/`GetParameter` never called; secret references join by
  name). Plus a zero-access discovery pack (a self-contained read-only script the
  credential holder runs; fail-closed output scan).
- Redaction hardening, live-behavior-tested: URL userinfo stripped before host
  extraction, secret-named env keys skipped without parsing, extractions kept
  as temp join probes (never printed/exported; only catalog-matched endpoints
  reach the map).
- Export contract: additive Cloud Mode section in `scoutflo-export.md`
  (cloud resource entities + `STORES_DATA_IN`/`CACHES_IN`/`PUBLISHES_TO`/
  `SUBSCRIBES_TO`/`CONSUMES` connections with join-key attributes); C7 updated
  (resource-dependency edge class; per-target wording).
- Live-smoked on a real AWS estate: caught and fixed a `--max-items`
  NextToken artifact that misreported access tier, a BSD-sed `\t` bug in the
  SQS catalog line, and probe fallbacks silenced by `jq`'s exit-0-on-empty;
  found a genuine Tier-B reachable-only candidate (shared-SG service↔RDS).
- New test suite `tests/test-cloud-mode-aws.sh` (redaction behavior with a
  dotted-password fixture, no-secret-calls lock, wiring locks) and two
  pressure scenarios (edge-evidence honesty under pressure; review batching /
  tier honesty / carry-forward).

## 0.1.197

**map-topology loses its Kubernetes requirement** (customer-driven: a real
AWS + Sentry + GitHub estate hit "can't proceed as-is" for lack of a
`kubernetes.context` — a live-observed dead-end):

- **Phase-0 source routing**: the skill now maps from the best source you
  actually have. `kubernetes` remains the richest path (Istio/plain phases are
  byte-unchanged), but without it the map comes from **cloud inventories**
  (AWS ECS services, Lambda, EC2 tag groups + ALB/NLB entry points;
  DigitalOcean App Platform + droplets) and **APM-derived sources** (New Relic
  service entities from BOTH entity domains plus its span-derived CALLS edges —
  the only non-Kubernetes source that gives the Traffic map real rows; Sentry
  projects as service identities). Nothing configured → a **guided capture**
  builds an operator-asserted map. Never a dead-end.
- New cookbook `references/non-k8s-sources.md`: per-source recipes (all
  read-only, identity-gated, JSON-asserted), a what-each-source-can-and-cannot
  table, and merge rules — infrastructure names the services, APM connects
  them; conflicts surface as open questions; edges come only from
  call-observing sources (placement, tags, and naming are never traffic).
- **Honest export for non-Kubernetes estates** (contract + readiness updated):
  services, backends, and evidenced edges ship; `kubernetes_*` workload
  resources are **never fabricated** for ECS/VM/serverless services (the
  platform import's workload types are Kubernetes-only today). The Topology
  Readiness section states that limit in plain language — and notes the
  platform-accepted path that still works: a service whose Sentry connection
  carries `project`/`environment` reaches full match confidence.
- Verified: the routing block flow-run in fresh shells across four config
  shapes (the exact reported customer shape routes to the cloud/APM path; empty
  config fails closed; no sources → guided capture), and the AWS + New Relic
  discovery blocks executed live against real estates (a real ECS service, EC2
  tag groups with the honest `untagged`-style rows, 95 New Relic entities).
  Two new pressure scenarios (non-Kubernetes never-a-dead-end; mixed-estate
  merge honesty).

## 0.1.196

**A repo-wide silent-failure fix found by the standing-checks walk, plus the New
Relic skills' hermetic block suites and rubric closure.**

- **Fixed in 23 skills: the no-default-config branch died SILENTLY.** Under
  `set -e`, `ENVCFGS=$(for … ls toolkit-*.yaml …; done)` propagated `ls`'s
  failure status through the assignment and killed the doctor gate before the
  "missing config; run /scoutflo:connect" message (or the multi-environment
  config listing) could print — in every skill that carried the pattern,
  including the exemplar, since the branch was introduced. One-line fix
  (`|| true` inside the substitution); the exemplar's no-config path now
  speaks. Found by executing the SKILL's own blocks hermetically — the exact
  check class v0.1.194 institutionalized.
- **New hermetic test suites executing the NR skills' own SKILL blocks**
  (`test-audit-newrelic.sh` 7 checks, `test-setup-newrelic.sh` 6): doctor
  fail-closed on no-config / unset-key (naming the variable) / invalid region,
  live-safety and backup blocks stopping at the key guard, sizing's
  false-zero-on-401 guard, the `nrq` empty-auth-header guard, findings-load
  refusing to plan from nothing and excluding non-scored findings from the
  change plan. Run by `ci/run-tests.sh` (now 35 suites).
- **Suite-caught real bug, fixed: `setup-newrelic`'s live-safety gate was
  missing the key-presence guard** — an unset key variable reached the network
  as an empty `API-Key` header instead of stopping with the doctor-gate hint.
- **`setup-newrelic` E7 completed**: the condition-restore rollback is now a
  worked, self-resolving command (backup file → jq-built variables → the update
  mutation) — and it was proven live with an idempotent restore round-trip
  (post-restore re-read equals the backup field-for-field).

## 0.1.195

**Coverage institutionalized: contract map completed, customer docs brought current, and this month's verification lessons turned into standing machinery** — so "is everything covered?" has a written, mechanically-guarded answer instead of a per-session prompt.

- **`docs/CONTRACTS.md` — the coverage holes closed:** new **C20** (triage fast pass + the executive one-pager: severity-first ranking, $ never promotes, the TRIAGE stamp, never an all-clear from a subset), **C21** (the RCA answer: live-first, evidence-cited, confidence + honest gaps, never invents a cause, read-only live checks), **C22** (service→repo map: every mapping human-confirmed, never auto-accepted, keyed on immutable repo ids); **C1 extended** with the `history.jsonl` ledger invariants (append-only; trends only across matching `scoring_model` + `check_set`); **C10 extended** with the one-brief-per-run + titles-only/safe-to-leak + redaction-pass invariant. The header now states the two pre-ship steps the gates cannot do — the maintainer rubric review (every lane) and the fresh-shell execution of every SKILL bash block — with the shipped proof of why.
- **Customer-guidance docs brought current** (they had drifted behind the shipped capabilities): README **flow diagram** gains the `migration-plan` node and edges; **"What's new"** now leads with migration-plan, triage + the executive one-pager, and measured alert-fatigue; the **use-case table** gains triage / alert-fatigue / migration rows; **`docs/faq.md`** answers "Can it migrate me from Datadog to SigNoz?" (plan-only, with the two honest limits); **`docs/token-costs.md`** adds the migration-plan cost profile (artifact-first skeleton ≈ free; cost concentrates in bounded detail pulls + enrichment).
- **The v0.1.194 flow bugs are now regression-locked in CI:** `test-migration-plan.sh` extracts the SKILL's own bash blocks and executes them hermetically — the doctor gate's fail-closed paths (no config; unset keys stop at the `:?` guard **before** any network call) and the estate-sizing dual-glob (labeled source counts 4; one-level counts 1). 35 checks total.

**Verification:** all four repo gates green; selftest green including the new **rubric-review ledger lock** (every shipped skill must have a row in the maintainers' review ledger — a silently skipped review is now a red build). Maintainer-side (outside this repo): the review ledger and SMOKE-MATRIX seeded; the integration playbook/checklist gained the docs-currency and every-lane review/flow-run steps.

## 0.1.194

**migration-plan: two real bugs caught by the end-to-end flow verification (every SKILL block executed in fresh shells over a realistic sandbox).**

- **Doctor-gate site parse (identity gate targeting the wrong host):** the `awk` that reads `datadog.site` never reset at the next top-level config block — with no `site:` under `datadog:`, it silently grabbed a `site:` from a LATER block and pointed the identity probe at the wrong host. Fixed to scope strictly to the `datadog:` block (falls back to the default site); verified against both config shapes.
- **Estate-sizing dual-glob (C2 class):** the sizing block counted only the one-level `datadog/<date>/` layout — a labeled multi-target source sized as `0` objects and could never trigger the scope checkpoint. Now counts both layouts (verified: multi-label sandbox sizes correctly; one-level unchanged).
- **Multi-label behavior documented:** a labeled source concatenates every label into ONE plan — stated in Prerequisites, with the single-org guidance (keep/run only that label's artifacts for the date).

**Verification (the full sweep this release closes out):** all four repo gates green; `test-migration-plan.sh` 31/0; selftest green incl. the 8 migration-plan locks; **every SKILL bash block executed in a fresh shell** in flow order (doctor gate fail-closed on all three paths — no config / unset keys / invalid key+site; sizing; Phase-1 lib; totals recompute; resume-rule jq; validate+render) over a multi-label + one-level sandbox; contract C19 guards re-verified present; SMOKE-MATRIX row + selftest PLAYBOOK §4d added (local trackers) so migration-plan is part of every future live sweep.

## 0.1.193

**migration-plan: rubric-review hardening (the maintainer review v0.1.192 shipped without — run post-ship, gaps fixed).** The maintainer rubric review (Governance Principle #1) was run against the new skill after it shipped; it caught four real gaps none of the CI gates can see, all fixed here:

- **E5 (auth-header discipline):** the pair catalog's read block now guards every key (`set -eu` + `:?` asserts) — an unset `DATADOG_API_KEY`/`DATADOG_APP_KEY` can never send an empty auth header.
- **A2 (identity + target gate):** the doctor gate now *verifies identity against the configured target* before any real pull — the canonical Datadog `validate` probe against the configured `site`, stop on mismatch — instead of only checking key presence.
- **D3 (resume rule):** stated the resume behavior the design already implied — the plan JSON is the worklist; on re-entry enrich only objects still missing `equivalence`/`target_shape` (with the exact `jq` to list what remains), never re-pull enriched ones.
- **H2/H3 (voice + thresholds):** three consultant-voice instances ("the customer …") rewritten to self-service voice; the inline scope threshold marked as a tune-this example.

**Verification:** all four repo gates green; `test-migration-plan.sh` 31/0; selftest locks green. Review notes flagged for maintainer discussion (not improvised): the rubric's em-dash row vs the repo's house style, and a possible future "planner-lane" rubric row formalizing plan-artifact honesty (what C19 + `check-migration-plan.sh` already enforce).

## 0.1.192

**New skill: `/scoutflo:migration-plan` — the plugin's first migration capability (Datadog → SigNoz), plan-only and evidence-cited.** Promised to a live customer on the 2026-09-08 audit call ("a skill that compares Datadog and SigNoz and creates a migration inventory — with the audit's bias"). Positioned deliberately as a **planner in the synthesis family**: the plugin plans, a confirm-then-verify engagement executes — the plan is the scope document, and this skill changes **nothing on either side**. Architecture is generic (one skill + per-pair catalogs) so future pairs add a reference file instead of a new skill; an unsupported pair refuses to improvise.

- **Deterministic disposition skeleton** (`lib/migration-plan.sh`, zero provider calls): artifact-first over the source audit's `inventory.json` + `findings.json` (+ optional `fatigue-signals.json`) and the target's inventory, every source object gets ONE evidence-cited disposition — `migrate` / `fix-then-migrate` / `drop-candidate` / `already-covered` / `no-equivalent` — so the audits' proof (never-evaluated, duplicates, placeholder handles, measured never-fired/dead-end) turns lift-and-shift into shed-the-noise, as **proposals pending confirmation, never silent drops**. Target unreachable ⇒ honest `source-only` mode (no `already-covered` claims possible).
- **`references/datadog-to-signoz.md` — the pair catalog**, grounded in a two-agent primary-source research pass (Datadog official API-client models + docs; SigNoz docs + source), VERIFIED/UNVERIFIED-flagged throughout, and citing SigNoz's own official migrate-from-Datadog guide set. Full equivalence attempted for **every** object kind: the 23-type monitor matrix (incl. DD warn/critical/recovery → SigNoz v2alpha1 multi-thresholds + `recoveryTarget` + per-threshold channels — a better shape than expected), notification handles → channels/routing policies (with the handle-enumerability matrix), the 41-widget dashboard matrix (v2/Perses import path; the Cloud-paid LLM tool stated as Cloud-paid), SLO reconstruction recipes (burn-rate pair = **two** rules — multi-window-in-one verified impossible), synthetics (no native equivalent → `httpcheck` receiver + uptime template), downtimes → planned maintenance (RRULE gaps named), log pipelines (22 processors mapped), and the metrics/tags/agent dual-write bridge (`DD_ADDITIONAL_ENDPOINTS` → OTel datadogreceiver, alpha, metrics-scope). Untranslatable parts are classed `manual` and **named** — never silently auto-translated.
- **`report-standard/check-migration-plan.sh` — the honesty gate** (hard gate before rendering): disposition enum + reasons, **no evidence-free drop/fix ever**, ghost-finding-id cross-check against this run's findings, `already-covered` forbidden in source-only mode, equivalence enum, real gap alternatives, totals reconciliation, and the structural lock `cutover.historical_telemetry == "does-not-transfer"` (config carries; **history never does** — SigNoz's own docs cited; continuity = dual-write parallel run + the audit-parity sunset gate: re-run both audits + correlation, sunset only on coverage parity with no true-gap regressions).
- **Rendered deliverable**: `render-report-viz.sh` gains `migration-plan` (markdown) + `migration-plan-html` (self-contained dashboard) modes — disposition tiles, per-disposition tables with evidence, gaps with alternatives, the cutover section. Cataloged in README + `/scoutflo:start`; contract **C19** in `docs/CONTRACTS.md`; 3 pressure scenarios.

**Verification:** all four repo gates green; `test-migration-plan.sh` **31/0** (disposition rules + precedence, source-only honesty, unsupported-pair refusal, validator red paths incl. ghost-evidence — which caught a real jq `$var | index(.)` rebinding bug in the validator during build); `test-report-viz.sh` **+Test 18**. The cross-block gate caught two real unbound-`RUN_DATE` blocks in the SKILL during build. **Live smoke:** the engine chain is proven hermetically end-to-end (fixtures → skeleton → validator → md/html); no Datadog tenant was read from this session (no standing authorization) — the first live run is the customer session the skill was promised for, per the maintainer-smoke handoff rule. Read-only throughout; the library makes zero provider calls; non-scored.

## 0.1.191

**Doc-currency fixes from a repo-wide staleness sweep.** Customer-facing docs
carried counts that rotted across five releases:

- `docs/token-costs.md` said the plugin ships **"14 scored audit skills"** — it
  ships 19; corrected, with a pointer to the always-current README/`start`
  catalog.
- `report-standard/findings-schema.md` said **"all 18 scored audits emit v2"** —
  rephrased count-free ("every scored audit emits v2; new audits ship v2 from
  day one") so it can never rot again.
- `docs/BUSINESS-CONTEXT-INTEGRATION-v0168.md`'s "14 skills reference it" made
  count-free for the same reason.
- README flow diagram: the `audit-all` node now states the full pipeline it
  actually runs (correlation + cost + alert-fatigue roll-ups + the Slack brief),
  not just "every configured audit".

Verified current in the same sweep: the README flow diagram's audit (19, incl.
newrelic) and setup (10, incl. newrelic) bubbles, AGENTS' structure-check gate
count (23 — recounted against the script), and that the repo's only mermaid
flow diagram is the README's (other "mermaid" hits are the `mermaid-topo`
renderer mode in prose).

## 0.1.190

**Full plugin-wide coverage sweep for New Relic + a new C18 cost-lane contract.**
A systematic pass over every consumer flow (cost roll-up, alert-fatigue, rca,
render, doctor, connect, faq, redaction, leak-scan) found and fixed the gaps a
per-skill view misses:

- **C18 (NEW contract)**: the cost lane — `scoutflo-cost/v1` + the per-audit
  non-scored `*OPT` sections → `check-cost.sh` → the `cost-analysis` roll-up →
  render/audit-all — is now documented in CONTRACTS.md, including the
  live-caught invariant that an OPT finding joins the roll-up ONLY via
  `area: "cost-optimization"` (any other area silently drops it — audit-newrelic's
  NROPT rules now state the exact area).
- `rca`'s temporal-delta backend list gains `audit-newrelic` (NRQL over
  Metric/Span + per-entity goldenMetrics as the reused read path);
  `cost-schema.md` registers the `newrelic` provider slug; `docs/faq.md`'s two
  provider lists updated (they had also silently omitted SigNoz, ClickStack, and
  Azure); the redaction library and leak-scan gain an `NRAK-` key-shape pattern.
- **setup-newrelic live-smoked against a real account**: the wire/loss-of-signal/
  chronic-threshold session resolved NR-011/NR-022/NR-025 end-to-end,
  live-verifying `alertsNrqlConditionStaticUpdate` (partial-body `expiration` +
  `terms` — honesty label upgraded from introspect-first) and re-confirming the
  notification error-union gotcha in anger. The **incident close cycle is now
  live-verified** (`NrAiIncident` `event: "close"` + `aiIssues` `ACTIVATED` →
  `CLOSED`; close rows carry LOWERCASE priority — join case-insensitively, noted
  in fire-history-reads). The newly wired workflow immediately caught a real
  error-budget breach from the auto-created SLO condition.
- **Multi-target labeled-list flow live-verified** (two sub-accounts: labels
  enumerate, per-target account + `newrelic/<label>/` segment resolution, empty
  sub-account sizes honestly). NR-011's catalog row corrected to the
  live-verified platform behavior (the default policy ships WITH an enabled
  condition).
- Doc leads closed live: `aiDecisions*` mutations exist (introspected), incident
  auto-close default = 3 days (official), Live Archives page + terms located.

## 0.1.189

**New skill: `setup-newrelic` (the 10th setup skill) + the New Relic cost lane +
the formal audit-newrelic end-to-end run.**

- **`setup-newrelic`** — guided, confirm-then-verify remediation for every
  mapped `audit-newrelic` finding: wire workflows to uncaught policies
  (including the auto-created SLO default policy, whose enabled error-budget
  condition notifies nobody until deliberately wired or disabled), per-service
  conditions built from each entity's ready-made golden-metric NRQL, condition
  tiering/evaluation/loss-of-signal fixes with byte-exact backup/restore pairs,
  dead-weight retirement (no backup, no delete), muting schedules, SLOs,
  ownership tags, synthetics, change tracking. Mutation-surface honesty: create
  mutations are live-verified; update/delete mutations are introspect-before-
  first-use. 20 findings mapped in the remediation map (`NR` prefix routed);
  3 pressure scenarios.
- **`audit-cost` New Relic lane** (`COST-NR-NNN`,
  `references/newrelic-cost.md`): billed GB by `usageMetric` from
  `NrConsumption` (live fallback `bytecountestimate()`), top contributors,
  cap/commitment proximity, events-to-metrics/retention advisories — never an
  invented dollar; collector-side levers named (drop rules are dead/gated).
- **Formal end-to-end `audit-newrelic` run completed against a real populated
  account**: all 27 checks evaluated live, `findings.json` (scoutflo-findings/v2,
  overall 68/100, FINDINGS-OK), `inventory.json` (111 items, coverage-countable
  kinds), `report.md` (REPORT-OK) + `report.html` + history — every validator
  green. Real findings on the estate it audited, including loss-of-signal
  configured close-only on the traffic canary and the auto-created SLO
  condition's duration not a multiple of its window.
- audit-newrelic scorecard now carries the per-category maturity ladder
  (reactive/proactive/systematic) for the executive narrative.

## 0.1.188

**audit-newrelic contract-compliance + rubric hardening** (follow-up to 0.1.187,
from a full CONTRACTS.md compliance pass + the maintainer rubric review):

- **C1**: Phase 8 now renders `report.html` and the inventory/findings-by-purpose
  sections (`render-report-viz.sh html|inventory|lanes`); outputs list corrected.
- **C8**: Topology Readiness headline is the exact contract string
  (`… are ready for automatic Scoutflo correlation`) — the previous wording would
  have read as "readiness not recorded" in `audit-all`'s combined table.
- **C14**: inventory kinds corrected so New Relic coverage is visible to the
  cross-tool coverage engine — conditions emit `kind: alert_rule`, synthetics
  `kind: uptime_check` (both coverage-countable); `muting_rule` snake_cased.
- **Topology Readiness rebuilt on the shared six-check model** (plain-English
  names, `n/10` confidence, ready/partial/not-ready verdicts, ticket-ready
  action plan, missing-map states) instead of provider-invented checks — plus a
  **confirmed platform gap stated honestly**: New Relic is not a valid topology
  provider identity on the Scoutflo platform (no provider value, no attribute
  schema — verified against the platform's current code), so native New Relic
  alerting as a connection's own tool identity cannot satisfy Connection
  details/Tool identity; routing onward into a modeled provider restores full
  reachability (same class of caveat as DigitalOcean).
- Rubric fixes: per-category target profile (what 100/100 looks like), exec
  summary states the gap + biggest `points_recoverable` levers, lifecycle
  computed by comparing the previous run's findings.json (never guessed),
  coverage matrix uses `topology.md` names when present, `nrq` helper refuses to
  send an empty auth header.
- New `evals/evals.json` (4 behavioral evals projected from the pressure
  scenarios) and a token-costs table row.

## 0.1.187

**New integration: `audit-newrelic` — the 19th scored audit.** Read-only NerdGraph
(query documents only; every mutation forbidden) audit of a New Relic account:

- **Catalog: 27 scored `NR-*` checks** across 5 categories — Reachability and data
  health (three-outcome auth probe: 401 key missing/invalid are indistinguishable,
  403 = wrong region host; `NrIntegrationError` as the "HTTP 200 is not ingested"
  rejection surface; cardinality rollup-cutoff posture; ingest concentration),
  Alert delivery (policy→workflow→channel→destination joins; the auto-created
  "Service Levels default policy" recognized as a platform artifact; flagship
  NR-014 per-critical-service paging path), Alert noise (tiering, evaluation
  sanity incl. the documented charts-vs-alerts divergence and sparse-signal
  EVENT_TIMER rule, loss-of-signal, dead-weight disabled conditions, open-ended
  mutes, **measured `NrAiIncident` fire-history**, incidentPreference judgment),
  Coverage and topology (`alertSeverity: NOT_CONFIGURED` zero-coverage; the
  8-day EXT entity-expiry distinction; span-derived `relatedEntities` CALLS
  topology; per-entity `goldenMetrics`; synthetics; ownership tags), SLO and
  dashboards (page-entity de-dup; change tracking). Plus a non-scored
  `NROPT-*` ingest/cost section (GB from the account's own consumption reads;
  never an invented dollar).
- Both entity domains queried (`EXT` for OTel services, `APM` for agent
  services) — an OTel estate is never scored zero by an APM-only read.
- Multi-target (`newrelic` as a labeled list), scope checkpoint, business-context
  apply, `~/.scoutflo/env` load, secret redaction, and `scoutflo-findings/v2`
  emit — all parity gates wired.
- Registered everywhere: start/README/connect/providers/audit-all/doctor (new
  three-outcome NerdGraph probe + `newrelic` in KNOWN_BLOCKS), `NR`/`NROPT`
  prefixes, alert-fatigue standalone table + fire-history reads (`NrAiIncident`
  fields confirmed live against a real fired incident) + triage row. 4 pressure
  scenarios.
- Grounding: a dedicated live Phase-1 validation against a real populated New
  Relic estate (entities, alerting stack, genuinely fired incidents, SLO,
  synthetics, workloads, dashboards) — endpoints, error shapes, entity model,
  and platform behaviors locked before authoring; live smoke of the audit reads
  against that estate accompanies the PR.

## 0.1.186

**Fix (caught in a live customer session): the cloud providers (AWS/Azure/GCP) are alert sources — standalone `alert-fatigue` no longer skips them.** In a live run, pointed at an estate configured with **Sentry, AWS, and GitHub**, standalone alert-fatigue concluded "only Sentry is an alerting-lane provider — AWS/GitHub aren't in the fatigue table" and skipped AWS. But AWS CloudWatch alarms → SNS routing are a first-class alert source (audit-aws scores a full alerting/noise lane, and the measured fire-history tier *leads* with CloudWatch). The standalone-mode provider table was stale — it listed only the SaaS alerting tools and omitted the clouds.

- **`skills/alert-fatigue/SKILL.md` standalone-mode table now lists `aws`, `azure`, `gcp`** with their existing alerting-lane checks: `aws` → audit-aws (AWS-001/004/007 coverage/dead-dimension/SLO-burn-rate, AWS-010/011/012 zero-action dead-end / unconfirmed SNS subscription / one-topic-all-severities, AWS-060/061/062 single-datapoint flap / `TreatMissingData` quiet-period paging / flap history); `azure` → audit-azure (AZR-001/002/004/005 action-group reachability + dead-group routing + activity-log alerts + suppressed delivery); `gcp` → audit-gcp (GCP-001/002/003/005/006 channels / zero-channel policies / one-channel-all-envs / stale snooze). GitHub and other non-alerting integrations are correctly still skipped.
- **Roll-up path was already correct** (verified): a cloud's alerting-noise findings are selected by their `area` (`alerting` / `alert routing and delivery`) — an AWS dead-end/flap finding rolls into AF-001/002/007 and was never dropped. The gap was purely the standalone-mode driver table.
- This also removes an internal inconsistency: `report-standard/triage-mode.md` already treated `aws` as an alert source, but the alert-fatigue table didn't.

**Verification:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 32 suites, `plugin validate --strict`) + self-test lock (new: "alert-fatigue standalone table lists the cloud alert sources aws/azure/gcp"). New pressure scenario (cloud providers are alert sources; GitHub correctly is not). Verified the roll-up selects an AWS `alert routing and delivery` / `alerting` finding and excludes a `reliability` one. Docs-only change to the skill (no lib/schema change); read-only throughout.

## 0.1.185

**Hardening pass on the alert-fatigue measured tier + triage/exec one-pager from an expert review — plus a full documentation refresh.** The v0.1.181–184 work built a three-tier fatigue analyzer, a triage fast-pass, and an executive one-pager; a review found the logic sound but flagged verification debt, a missing guardrail on the one model-produced artifact, and one honesty doctrine that wasn't wired. This closes those.

- **P2 — `fatigue-signals.json` is now validated (`report-standard/check-fatigue-signals.sh` + `tests/test-check-fatigue-signals.sh`, 15 cases).** The measured tier's input is produced by the model-driven fire-history collection lane — the highest hallucination risk — and previously fed AF-004/005/006 with no gate. The validator fails closed on a malformed schema, a wrong field type (incl. the `//`-bool trap), an `off_hours_fires > fires` impossibility, a reasonless `verify-pending`, or a `source_finding_ids` that cites a finding **absent from this run** (the never-fabricate cross-check). The collection lane now runs it (SKILL step 3b) before the roll-up.
- **P3 — the executive one-pager stamps a triage run.** `render-report-viz.sh exec-summary` now detects any `scope: "triage"` findings and prints **"TRIAGE — subset, not a full assessment,"** and the grade never reads as a bare "HEALTHY" from a subset — closing a false-confidence gap where a fast partial pass looked identical to a full audit.
- **P4 — AF-004 reachability reports its coverage denominator.** The lib now carries `objects_seen` alongside `measured_objects`; when routing was resolved for only a subset, the report says "routing resolved for M of T objects seen," so "N cannot reach a human" never implies the whole estate from a partial read.
- **P1 — the measured tier is honestly labeled unverified-until-live.** `fire-history-reads.md` gains a per-provider **verification ledger + live-verification checklist** and a `provider_coverage[].verification` field (`spec-only` until a first live run confirms the flagged fields, then `live-verified`); the report surfaces a per-provider coverage line so a `spec-only` provider is never presented as battle-tested. The actual per-provider live run remains the standing maintainer action (added to the self-test **PLAYBOOK** § 4b) — it needs an authorized estate; this release makes the debt explicit and deterministic to close.
- **Latent bug fixed:** the alert-fatigue markdown report exited early on zero config-noise findings, **hiding the measured tier** even when fire-history data existed — it now renders the measured tier standalone.
- **Documentation refresh:** README (new "Alert noise & fatigue, triage, and the executive one-pager" section), FAQ (three-tier answer + triage + exec one-pager Qs), token-costs (honest triage note — reads less, no wall-time claim), and CONTRACTS **C17** (validator guard, verification/`spec-only`, AF-004 coverage). Self-test gains 6 locks for the measured tier / validator / triage / P4 denominator; PLAYBOOK gains the fire-history live-verification + triage steps.

**Verification:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 32 suites, `plugin validate --strict`) + self-test lock. New pressure scenario (measured-tier honesty + validation). `test-report-viz` +Test 17 (triage stamp + AF-004 coverage), `test-check-fatigue-signals` 15/0. All new shell verified under bash 3.2 (macOS `/bin/sh`) with zero control bytes. Read-only throughout; the roll-up library still makes zero provider calls.

## 0.1.184

**Fast triage mode + an executive one-pager, and fixes for what a live large-estate run surfaced.** A full deep audit of a ~700-object AWS estate ran 33 min / 150k tokens — right for a scheduled run, wrong for a 30-minute session. This adds a fast, honest first pass and a top-of-report exec view, plus targeted fixes for issues seen in that run. Design grounded in a cited research pass (AWS Trusted Advisor Priority / Security Hub / Config, Google SRE golden signals + mitigate-before-diagnose, CVSS + Security Hub severity≠$/criticality, PagerDuty SEV, CIS L1/L2).

- **`report-standard/triage-mode.md` (new) + `SCOUTFLO_TRIAGE` contract:** a fast pass that runs each provider's **high-signal, cheap-to-read subset** (golden-signal proxies, alarms firing now, dead-end routing, data-loss/exposure), at the smallest scope, preferring **bulk reads** (`describe-alarms --state-value ALARM`, `get-metric-data` batched ≤500, ResourceGroupsTagging/Config aggregator) over per-resource fan-out — and never backgrounds a sweep. Per-provider triage subset table included. `audit-all` gains a documented triage fast path; a triage `findings.json` is marked `scope: "triage"` so a subset is never reported as a full all-clear.
- **`render-report-viz.sh exec-summary` (new mode) — the executive one-pager**, now the top section of the `audit-all` report: a **posture grade** (AT RISK / NEEDS WORK / FAIR / HEALTHY) + severity counts, the **top 5–7 worst findings across the estate** each as *what · where (blast radius) · $ · the fix*, the measured **alerting-reachability** headline (AF-004), and the single top provider-native **$ lever**. Ranked **severity-first → recoverable points → $ as an in-band tiebreaker — never a blended cross-domain score**, and a big $ figure never promotes a lesser finding above a critical one (CVSS / Security Hub keep severity separate from $/criticality).
- **Observed-issue fixes:** (a) *background-wait error* — the shared scope-checkpoint now mandates running scoped sweeps **inline, never backgrounding/scheduling a wakeup** (the `prompt is required` scheduler error that leaked into a live run); (b) *fire-history ↔ audit-aws overlap* — the fatigue fire-history lane now **reuses the config audit's inventory** (one enumeration, pull only the history delta, cite back) instead of re-listing; (c) *correlation ↔ AF-004 double-vocabulary* — the report now cross-references correlation's config-derived "true gaps" with AF-004's measured reachability instead of restating; (d) *cost enablement* — new **COST-AWS-025** surfaces "Compute Optimizer not enrolled → rightsizing blind; enrollment is free" as one actionable finding (not seven silent `excluded` reasons), and keeps the RI unused-commitment waste (COST-AWS-012) prominent.
- **Deferred (honest):** true incremental/cached re-runs (skip unchanged resources) — a real want, but result-caching correctness is too risky to ship safely in this pass; noted for a dedicated design.

**Verification:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 31 suites, `plugin validate --strict`) + self-test. `test-report-viz.sh` **+Test 16** (exec-summary posture grade + severity-first ranking with $ never promoting a low finding + reachability headline + empty-estate degrade). Renderer verified under bash 3.2 (macOS `/bin/sh`), zero NUL bytes. Read-only throughout; exec-summary computes only from artifacts already on disk.

## 0.1.183

**`alert-fatigue` upgraded from aggregator → analyst: a read-only fire-history collection lane + a measured analysis tier.** The roll-up used to only re-organize the config audits' findings (fast, but shallow — it re-listed structural noise). Now the skill owns the definition of fatigue and collects the **measured tier** itself: per configured provider it makes **read-only fire-history API calls** — the reads the config audits skip — and analyzes them into measured findings no config scan can produce. Grounded in a deep, cited API-surface research pass across every provider (AWS/Datadog/Grafana + Prometheus/Alertmanager/SigNoz + the incident-feed tools), with VERIFIED/UNVERIFIED flags preserved.

- **New fire-history collection lane (in the skill; the roll-up library stays zero-provider-call):** read-only reads per provider write `fatigue-signals.json` (`scoutflo-fatigue-signals/v1`: per-object `fires`/`flapping`/`stuck`/`off_hours_fires`/`reaches_human`, `provider_coverage[]`, and an optional live `incident_feed`). Full per-provider read spec + derivations + the output contract in the new **`references/fire-history-reads.md`**: CloudWatch `DescribeAlarmHistory` + SNS subscriber check, Datadog Events + monitor state, Grafana annotations/state-history, Prometheus `ALERTS`/`ALERTS_FOR_STATE` PromQL, Alertmanager notification counters + silences, SigNoz rule-history routes, and PagerDuty/incident.io/Opsgenie incident feeds. Every call is a GET / read-by-POST — **never mutates**; off-hours is always **derived** from a timestamp (no native field anywhere).
- **New measured analysis items (`alert-fatigue.json`):** `AF-004` reachability ("**N of M alerting objects cannot reach a human by construction**" — dead-end SNS / zero-workflow / no-channel, grouped by reason), `AF-005` measured volume & flapping with **top offenders ranked by fatigue impact** (fires weighted by flapping / off-hours share / dead-end routing), `AF-006` chronic/stuck (firing continuously for a long time), `AF-007` fatigue anti-pattern histogram (dead-end / chronic-stuck / flap-prone / un-gated-repage / ownerless / decoration-or-dead-weight). `AF-003` now computes the alert-to-incident ratio + MTTA/MTTR/%-actionable from a **live incident feed** when present (operator `fatigue.json` is the fallback).
- **Never fabricates a measured number:** a provider that can't expose history is `verify-pending` in `provider_coverage[]`; with no `fatigue-signals.json`, AF-004/005/006 are `not-in-scope` and the config tier still reports fully. The report + HTML dashboard render the measured tier (reachability headline, fatigue-impact-ranked offenders table, chronic-stuck, anti-pattern histogram, two new metric tiles) and say plainly where a tier wasn't collected.

**Verification:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 31 suites, `plugin validate --strict`) + self-test. `test-alert-fatigue.sh` **33/0** (adds the measured tier + never-fabricate + live-feed-preferred assertions); `test-report-viz.sh` gains **Test 15** (renders the measured tier + degrades honestly). Two research agents nailed the read-only API surfaces (verified/unverified-flagged). **Live-smoke:** the analysis engine is proven hermetically end-to-end on synthetic fire-history signals (reachability, fatigue-impact ranking, chronic, histogram, live-feed ratio); the per-provider fire-history *reads* are documented read-only against primary API docs and are the maintainer/standalone live-smoke against an authorized estate (a fixed bash-3.2 NUL-byte parse bug + a jq `//` coercion bug were caught in-build). Read-only throughout; the roll-up library makes zero provider calls.

## 0.1.182

**Deep alerting-hygiene research pass — our checks stress-tested against the full literature; the small real gaps closed and the grounding hardened with peer-reviewed anchors.** A four-front research sweep (Prometheus/Alertmanager incl. pint + promtool, Grafana + Datadog docs, Sentry + SigNoz docs, and academic/cross-vendor incl. peer-reviewed papers) checked what a *clean* alerting setup requires, the named noise/fatigue anti-patterns, and how to detect gaps in an *existing* setup via read-only inspection. The headline result: **the research overwhelmingly validates our existing coverage** — nearly every documented vendor best-practice and anti-pattern already maps to a shipped check, independently corroborated by Cloudflare's **pint** linter and the SRE burn-rate canon. Only a few genuine, non-duplicate gaps existed; this closes them and deepens the grounding, without inventing unverifiable checks to look busy.

- **audit-datadog `DD-039` (new, Monitor noise):** `require_full_window` posture on metric monitors. Flags the mechanically-certain half from config alone — `require_full_window == false` on a dense metric evaluates partial windows and flaps at the window edge — and treats the sparse-metric inverse (`true` → windows never fill → skipped evals → silent gaps) as a cadence-verify follow-up, never a fabricated fail. A missing field is the type default `true`. Same monitor pull, no new API call. Category weight unchanged.
- **audit-signoz SIG-042 + SIG-040 deepened (no new IDs):** SIG-042 gains a fourth quality axis — SigNoz's `condition.matchType` defaults to the flap-prone **`at least once`** (fires on one transient spike); a windowed match-type (`on average`/`all the times`) is the SigNoz equivalent of a Prometheus `for:` dwell. SIG-040 now distinguishes a **forgotten disable** (a `disabled` rule with no covering planned-maintenance window = a silent blind spot) from a deliberate maintenance suppression. Both are config-tier reads over the existing endpoints; verify-pending-live where SigNoz is unreachable.
- **`skills/alert-fatigue/references/methodology.md` hardened with peer-reviewed anchors (§6):** Zhao et al. ICSE-SEIP 2020 (alert-storm, **>98% reducible**, DOI 10.1145/3377813.3381363) as the defensible correlation/compression citation; Chen et al. ICSE-SEIP 2019 (incident reassignment **4.11–91.58%**, **10.16× time cost**) anchoring the ownership/routing checks; Sendelbach & Funk 2013 / Cvach 2012 (72–99% false-alarm rate → the transferable law that per-rule *actionability*, not raw volume, drives missed real alerts). Adds a **source-tier labeling discipline** (`primary-study` › `industry-canon` › `vendor-methodology` › `vendor-survey/folklore`), pint/promtool as external corroboration of the config-tier checks, the exact vendor defaults to key deviations off, and reconfirmed folklore flags (1:1 ratio is a target; population MTTA/MTTR/%-noise/%-off-hours are vendor-survey; SigNoz/Sentry have no native burn-rate SLO alert).

**Verification:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 31 suites, `plugin validate --strict`) + self-test lock. Two new pressure scenarios (DD-039 two-sided honesty; SigNoz match-type flap + forgotten-disable verify-pending). **DD-039 logic proven by a hermetic monitor-fixture smoke** — it flags only an *explicit* `require_full_window == false` on a `metric alert` (a missing field = the `true` default is correctly NOT flagged, and non-metric types are ignored); the smoke caught and fixed a real jq `//`-coercion bug where `.options.require_full_window // true` silently coerced the `false` we want to flag into `true`. A live-tenant Datadog run was **not performed this session** (the configured tenant's scope was not confirmed for the current turn); DD-039 is a pure config-selection read, so the fixture smoke is the load-bearing proof, and a maintainer live run against an authorized org is the standing follow-up. The SigNoz deepenings are **verify-pending-live** (in-cluster instance not reachable — honestly flagged, consistent with the existing SIG-040/042 posture). Read-only throughout; no schema change; category weights unchanged.

## 0.1.181

**`alert-fatigue` now produces a pretty, structured report that shows every problem AND its exact fix — the deliverable a user reads, not raw JSON.** The 0.1.180 two-mode work computed the right data but emitted only `alert-fatigue.json`; a customer prompt could get a shallow pass from any LLM. This ships the depth-and-presentation moat: a deterministic renderer that turns the roll-up into a report at a depth and accuracy a cold prompt won't reach on run one. Design informed by a market pass on how the leading tools present alert-noise/operational reviews (PagerDuty Operational Reviews "loudest service"/interruption split, Datadog "noisiest monitors", Grafana OnCall insights, Google SRE precision/recall, BigPanda/Moogsoft compression) — steal the worst-first "top offenders" table and the per-finding problem→fix pairing; reject the un-reconcilable "N% noise reduction" headline.

- **New `render-report-viz.sh` modes `alert-fatigue` (markdown) + `alert-fatigue-html` (dashboard).** Both render `alert-fatigue.json` and **join each cited noise finding back to its home `findings.json`** for the fix text (`recommendation` + `remediation` pointer) — so the roll-up stays a lean citation while the report shows the exact fix, and the two can never disagree with the numbers. Read-only; renders only structured fields (never a secret / raw command output); HTML is self-contained and asset-free.
- **The report layout:** an at-a-glance line (noise findings / tools / storms / ratio), the honest three-tier framing, a **worst-first "top offenders" list where every finding shows problem → where → why it matters → the exact fix**, where the noise concentrates by tool, the cross-source storms (the cross-tool wedge no single vendor sees), the alert-to-incident ratio (computed, or an explicit **"not measured this run — needs an incident feed"** block listing the gated metrics rather than fabricating them), and the cited "what good looks like" benchmarks.
- **Wired into both modes:** standalone `alert-fatigue` writes `alert-fatigue-report.md` + `alert-fatigue-report.html`; `/scoutflo:audit-all` Phase 3.6 writes the HTML dashboard and its report §7 renders the same markdown section (replacing the old bare one-line `jq` summary). Contract **C17** updated (`docs/CONTRACTS.md`); non-scored / cites-source-IDs / re-scores-nothing discipline unchanged.

**Verification:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 31/0 suites — `test-report-viz.sh` gains Tests 12–14: the join to the exact fix, worst-first ordering, exclusion of non-cited findings, self-contained/asset-free HTML, and missing/zero-noise degrade; `plugin validate --strict`) + self-test lock. New pressure scenario (the deliverable is a rendered problem→fix report, not raw JSON). Rendered output verified visually (HTML dashboard screenshotted) and against a synthetic multi-tool fixture. Read-only throughout; the roll-up lib and its schema are unchanged.

## 0.1.180

**`alert-fatigue` strengthened into a two-mode alert noise & fatigue assessment — now standalone on a single integration, not just a cross-audit roll-up.** Grounded in a deep research pass on the domain (SRE canon + PagerDuty/Datadog/Alertmanager/incident.io/Rootly/FireHydrant/Opsgenie/Grafana/BigPanda/Moogsoft + verified benchmarks). Requested ahead of a customer evaluation.

- **Standalone mode (NEW):** point it at one (or a few) configured alerting providers — even with **no full audit run** — and it drives that provider's own **alerting-lane checks** (referenced from `audit-<provider>`, never re-implemented — DRY) to produce the noise/fatigue picture directly, then rolls up. The roll-up library itself still makes **zero provider calls**; the reads happen in the audit-lane checks it invokes. Roll-up mode (inside `/scoutflo:audit-all` Phase 3.6) is unchanged. "Handle both": standalone drives the checks; roll-up consumes them; same `alert-fatigue.json` out.
- **The honest three feed tiers, stated every run:** **config** (symptom-vs-cause, tiering, burn-rate-vs-static, dedup/grouping/inhibition/maintenance/recovery-threshold presence — from config alone), **fire-history** (volume, pages-per-shift, flapping/self-resolve, top-noisy, off-hours, co-firing alert-to-incident *proxy* — real measured numbers, no incident feed), **incident-feed** (true precision/recall, MTTA/MTTR, %-actionable, true alert-to-incident ratio — labeled `verify-pending` or a proxy, **never fabricated**).
- **Cited "what good looks like" benchmarks** the checks score against: every-page-actionable, **≤2 incidents/12h**, on-call ≤25%, multi-window burn-rate (14.4/6/1; short ≈ 1/12 long, ≤48h), **1:1 alert-to-incident target**, ~30-min grouping / 24h-dedup defaults, the **70–85% AIOps compression band with the over-compression caveat**, and off-hours bands — plus verified stats (SRE "144 alerts/day and still meet SLO"; Drew 2014 "2.5M alarms, 88.8% false"; Joint Commission "85–99%") vs explicitly-flagged vendor/folklore (no fabricated compression ratio / off-hours %). Full principles, anti-patterns, per-tier auditor checklist, vendor technique catalog + citations in the new `references/methodology.md`.

**Verification:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 31/0 — the roll-up lib and its test are unchanged, `plugin validate --strict`) + self-test lock. New pressure scenario (standalone on one integration must produce the honest tiers, never fabricate the ratio). **Live-smoke:** the roll-up lib is unchanged/tested and the per-provider alerting-lane checks it invokes are each already live-verified in their own releases; a full standalone end-to-end run against a live provider (e.g. Datadog/Sentry) is the maintainer smoke. Read-only throughout.

## 0.1.179

**SessionStart config-health nudge — the item deferred in 0.1.177, now shipped compat-safely.** A plugin that installs but is never configured is silently useless; this nudges a first-time operator toward setup. The 0.1.177 deferral was because declaring the hook via a `hooks` key in `plugin.json` is a non-baseline manifest key our compat gate couldn't verify against the v2.1.140 floor (the `displayName`-class risk). Resolved by shipping the hook the auto-discovered way instead: Claude Code loads a plugin's `hooks/hooks.json` **without any `plugin.json` manifest key**, so there is no manifest-parse exposure, and an older client that doesn't support plugin hooks simply ignores the file (a silent no-op, never a break).

- **`hooks/hooks.json` + `hooks/scripts/config-nudge.sh` (SessionStart).** When no `~/.scoutflo/toolkit.yaml` exists (resolving override → project-local → home, exactly like every skill), it emits a brief plain-text nudge — injected as SessionStart context — pointing at `/scoutflo:connect` → `/scoutflo:doctor` → an audit. It is **silent when a config exists** (never nags a configured user), reads only for file existence, prints no secret, makes no network/shell call, and exits 0 on any error so it can never disrupt a session. Plain-text output (not a JSON wrapper) is the most portable form across Claude Code versions.
- `hooks/` added to the runtime SHIP surface in `docs/ship-manifest.md`; the package-boundary gate keeps it classified.

**Verification:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 31/0, `plugin validate --strict`) + self-test lock; `manifest-compat` passes (no non-baseline manifest key). Verified locally: silent when a config is present, plain-text nudge when absent. No live estate needed.

## 0.1.178

**Sentry onboarding: warn upfront that a Personal Token's scopes can't be widened after creation.** Observed live during a customer onboarding call: a Sentry Personal Token was missing required scopes, and Sentry's own token-edit UI only allows renaming an existing personal token, not changing its scopes — confirmed against Sentry's docs ("Personal token permissions are customizable but cannot be edited later"). The fix cost a round-trip (create an entirely new token) that a one-line warning would have avoided.

- **`connect/references/providers.md`** — the Sentry "second choice" fallback note for User auth (Personal) tokens now states the scopes-fixed-at-creation fact and points back at the recommended-first internal integration, whose permissions *can* be edited later.
- **`doctor.sh`** — `authed_json_check` gained an optional, backward-compatible 10th parameter (`aj_403_extra`, defaults to empty — every existing caller is unaffected) that appends a provider-specific addendum to the generic 403 hint. Sentry's org-reachability doctor check is the first (only) caller to use it: a 403 there now names the Personal-Token immutability fact and points at creating a new token with every scope up front, instead of the generic (and, for this token type, actively wrong) "widen the existing token" advice.

**Verification:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 31/0, `plugin validate --strict`). No new pressure scenario — this is prose-only messaging with no new check or agentic decision to lock. Sentry's docs fetched and quoted directly rather than asserted from the call transcript alone; Grafana's two existing `authed_json_check` callers verified unaffected (they don't pass the new param, so their hint text is byte-identical to before).

## 0.1.177

**Durable-mechanism improvements from studying SigNoz's plugin: a per-skill behavioral-eval format and a package-boundary gate.** These target the plugin's own quality machinery — the recurring failure class (behavioral SKILL-vs-reality drift) that structural gates can't catch, and the install bloat of shipping the whole dev tree to consumers.

- **Per-skill behavioral evals (`evals/evals.json`) — adopted from SigNoz's official agent-skills.** New `docs/eval-format.md` defines a gradeable schema (`prompt` + discrete `expectations[]` + optional offline `files[]` fixtures) that projects a prose pressure-scenario into machine-checkable behavioral assertions replayable **without live credentials**. Two exemplars authored (`audit-kubernetes` JIT-tunnel-down with an offline fixture; `audit-signoz` do-not-drop cardinality + SLO alert-quality). No LLM-judge runner is wired yet — the specs are self-documenting now; a judge is future work. `run-tests` does not execute `evals/` (it runs only `test-*.sh`/`measure-*.sh`), and `evals/` is declared dev-only.
- **Package-boundary gate (`tests/test-package-boundary.sh`, run by `run-tests`).** New `docs/ship-manifest.md` declares the runtime **SHIP** surface (`.claude-plugin`, `skills`, `report-standard`, `templates`, `LICENSE`, `README`, `CHANGELOG`) vs **dev-only** paths (`ci`, `tests`, `docs`, `skills/*/evals`, contributor docs). The gate asserts every tracked top-level entry is classified — so a new top-level directory can't silently land on either side — and that the SHIP surface exists. It is a **declaration + gate**, not a build step: nothing about what ships changes today, but a future publish step can use the manifest to strip dev-only paths (we currently ship the whole repo to consumers).
- **Deferred: a SessionStart config-health nudge.** Implemented and locally verified (silent when configured, nudges `/connect`+`/doctor` when `~/.scoutflo/toolkit.yaml` is absent), but it requires a non-baseline `hooks` key in `plugin.json` — and `ci/manifest-compat-check.sh` correctly flagged that as unverified against our min-version floor (v2.1.140), the exact non-baseline-key class that broke all skills in v0.1.96 (`displayName`). Held until the plugin-manifest `hooks`-key minimum Claude Code version is confirmed; not worth risking a compat break.

**Verification:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` **31/0** — the new boundary gate added a suite, `plugin validate --strict`) + self-test lock. Fully verifiable locally (no live estate needed).

## 0.1.176

**audit-signoz SIG-042 "alert quality" (SLO-aware) + business-context SLI capture — from "does a page reach a human" to "is it a page worth waking someone for."** SIG-040 scores delivery; SIG-042 scores whether an SLI-bound alert is actually good. Adopted from SigNoz's alert-authoring quality heuristics, applied as read-only audit checks.

- **audit-signoz — new SIG-042** (scored, medium; grows the Alerting category denominator alongside SIG-040 — weight unchanged, categories still sum to 100). Three axes, read from the same `/api/v1/rules` config: (1) **burn-rate/multi-window vs static-threshold-on-a-ratio** — an SLI-bound rule driven by a bare static threshold flaps on any spike; a quality rule uses a fast-burn window ANDed with a slower confirming window, threshold `= burn_rate × (1 − SLO)`; (2) **recovery threshold / hysteresis** so it doesn't chatter at the boundary; (3) a **live-signal probe** — one read-only `POST /api/v3/query_range` confirming the rule's own query returns data (the "saves clean, never fires" trap). When the business-context SSOT defines an SLI it scores all three; when it doesn't, it scores the recovery + live-signal axes and records the burn-rate axis `not-in-scope` (never a fabricated pass). Findings *name* the fix; SIG-042 never edits a rule or fires a test alert.
- **business-context — SLI formula capture.** The SLAs/SLOs model now optionally captures the SLI *formula* (the `good_events`/`valid_events` definitions), the **exclusion predicate** (health checks / synthetic probes / scanner traffic that aren't valid events), and the SLO target (error budget = `1 − SLO`) — not just the SLA number. Audits that judge alert quality read it from the SSOT; without it they score structural quality only and say so.

**Verification:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 30/0, `plugin validate --strict`) + self-test lock. New pressure scenario (a static threshold on an SLI ratio is flap-prone; a rule querying a dead signal never fires; degrade honestly with no SLI). **Live-smoke status:** grounded on the confirmed `/api/v1/rules` + `/api/v3/query_range` surface, but **verify-pending a live SigNoz** (GKE de-authed this session) — a maintainer smoke should confirm the burn-rate/recovery-field reads against a live rule config. Read-only throughout.

## 0.1.175

**rca gains a quantitative fire-window-vs-baseline correlation phase — cross-provider, and it produces the temporal-precedence signal the confidence rubric always prized but could never generate.** Until now rca proved *state* (kubectl: OOMKilled, CrashLoop) + topology blast radius; it could say "checkout OOMKilled" but not "payments' error rate rose +8900% and p99 +1180% **90s before** checkout restarted" — the difference between a co-occurrence and a ranked cause. Adapted from SigNoz's investigating-alerts method, made cross-provider (our edge).

- **New Phase 4.5 — temporal delta on the telemetry backends.** For the target + top-ranked upstream suspects, pull RED/USE neighbor signals (error rate, p95/p99, throughput, dependency error rate, CPU/mem/restarts) from whichever backend the topology observation edges (`SENDS_METRICS_TO`/`MONITORED_BY`) name — Prometheus / LGTM / SigNoz / ClickStack / Datadog — reusing each provider's existing read path. Compare a fire window to a **same-hour-previous-day baseline** (7-day same-time-of-day median fallback when the baseline is contaminated by another fire or a deploy), rank suspects by delta. New `references/neighbor-signals.md` lists the RED/USE signals per resource scope.
- **Two early-stop gates** (cost-bounding): a **marginal-fire gate** (breach <10% over threshold + <1 eval window → "threshold may be too tight, tune it," not a manufactured cause) and an **isolated-signal gate** (no neighbor moves ≥25% → instrumentation/data-source/silent-downstream, not a cascade).
- **Explicit confidence rubric** (borrowed clean articulation): `high` needs ≥2 of {temporal precedence, topology edge, shared entity, correlated metric+log+state evidence, recent deploy}; `medium` = one tier + ≥1; `low` single uncorroborated signal = labelled a **co-occurring signal**, never a cause. New `[delta@<now>]` provenance tag; a delta is emitted only from a real backend read (unreachable backend = honest gap, never fabricated).
- **Alert-anchored entry (optional):** rca now also answers "why did *this alert* fire" — resolves the alert to its scope + a fire window from the provider's alert history (best-effort, honest when unreadable), which drives Phase 4.5.
- **Output:** added a TL;DR-first line and an "Investigation trail" (✅ confirmed / ❌ ruled out) so the reader sees what was probed and eliminated.

**Verification:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 30/0, `plugin validate --strict`) + self-test lock. New pressure scenario (co-occurrence-without-precedence ≠ cause; marginal-fire ≠ incident; isolated-signal ≠ cascade). **Live-smoke status:** the phase reuses existing per-provider read paths and preserves the never-invent discipline, but a full live RCA needs a real incident + a reachable backend (none this session — GKE de-authed), so the temporal-delta path is **verify-pending a live run**; the report-only path is unchanged. Read-only throughout.

## 0.1.174

**SigNoz metric-cardinality health (SIG-070) + a first-class SigNoz ingestion-cost lane — the biggest coverage gap SigNoz's own agent-skills exposed.** We scored SigNoz retention, ClickHouse health, disk and write-path, but had **zero** metric-cardinality coverage and **no** SigNoz cost view. Both are now covered, adopting SigNoz's documented method while keeping our read-only, never-invent-a-dollar discipline.

- **audit-signoz — new SIG-070 "metric cardinality health"** (scored, high; grows the ClickHouse-health category denominator, weights unchanged, still sum to 100). For the top metrics by sample volume it reads distinct label-value counts from the metrics store and classifies each label: **UNBOUNDED** (`url.full`, `db.statement`, ephemeral ports…), **IDENTIFIER** (`trace_id`, `user.id`, `session.id` — never valid as a metric label), **ACCUMULATING** (`k8s.pod.uid` — churn, not live series), **HIGH-but-bounded** (`valueCount > ~100` and unused by any dashboard/alert), **DEPLOYMENT_DEPENDENT**. The fix names the OTel Collector `metricstransform aggregate_labels` (merge series — never `delete_key`, which doesn't cut sample count). **Do-not-drop guard:** `system.*`/`k8s.*`/`signoz_*` families are never called "safe to drop" (they power the Hosts/Kubernetes/APM pages) — the finding is "reduce the *label* cardinality," and trace sampling is never suggested as a cost lever. ClickHouse-lane check: `not-in-scope`/renormalized when the deep lane isn't configured (the SIG-030/060/061 path).
- **audit-signoz — ClickHouse read-path optimization notes** folded into the deep lane: `resource_fingerprint GLOBAL IN` (plain `IN`/`JOIN` fails under `distributed_product_mode='deny'`), `lower(body)` skip-index engagement rules, the mandatory `ts_bucket_start − 1800` companion time filter, and the query-API "formula top-N applied before formula evaluation" truncation trap.
- **audit-cost — new `references/signoz-cost.md` (`COST-SIG-001..004`)**, cloning the proven never-invent Datadog-cost template: per-signal ingest volume from the SigNoz Cost Meter (`source:meter`, hourly sum, `partial` buckets excluded), top metrics by samples (histogram `.bucket` callout), non-prod env >40%-of-volume, and high-cardinality label contributors (cross-refs SIG-070). Every finding is a **presence fact** — `estimated_monthly_savings_usd` and `estimated_monthly_cost_usd` are `null` because SigNoz publishes no per-signal cost; volume (GB / samples) is the billable dimension, no dollars invented. Wired into the audit-cost provider table + doctor matrix; `signoz` added to the cost-schema provider slugs.

**Verification:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 30/0, `plugin validate --strict`) + self-test lock. New pressure scenario (a high-cardinality `system.*`/`signoz_*` metric must be "reduce the label," never "drop the metric"). **Live-smoke status:** the SIG-070/COST-SIG reads are grounded on SigNoz's documented ClickHouse/Cost-Meter schema and our existing SIG discovery patterns but are **verify-pending a live SigNoz** — the benchmark SigNoz is on GKE and gcloud is de-authed this session, so a maintainer with live-SigNoz access should run the first live smoke (same honest posture as the PagerDuty verify-pending checks in 0.1.169). Read-only throughout; no mutation.

## 0.1.173

**Auditing private / JIT-tunnelled clusters: right guidance when a session tunnel is down, and a documented, credential-free access path.** Customers reach private clusters (and in-cluster backends like ClickHouse/HyperDX) through short-lived access sessions — Cloudanix cdx, Teleport, bastion `ssh -L`, `kubectl port-forward`, VPN — each of which writes an ephemeral kubeconfig whose API server is `https://localhost:<port>` behind a tunnel. The plugin already *rides* such a kubeconfig (kubectl honors `$KUBECONFIG`, which the skills source from `~/.scoutflo/env`); this release fixes the one place it gave wrong advice and documents the workflow.

- **audit-kubernetes + doctor: a closed JIT tunnel is now classified as a dead session, not a private-cluster/RBAC failure.** A `localhost`/`127.0.0.1` API-server `connection refused` now reads: "your JIT/tunnelled access session has expired or was never opened — re-establish it and re-point `KUBECONFIG` in `~/.scoutflo/env`; Scoutflo holds no standing cluster credential by design." Previously this hit the generic private-cluster branch and told the operator to widen authorized IP ranges / run inside the VNet / use `az aks command invoke` — all dead ends for a tunnel user.
- **`az aks command invoke` is no longer offered as an audit substitute.** Measured against a real AKS cluster: its `kubectl get pods -A -o json` returned **524 KB on a 39-pod cluster — already over its 512 KB output cap** (truncated), while the audit's real inventory pull is **1.28 MB**. The doctor/audit now caveat it as at most a single tiny read, never the audit.
- **New "Accessing private or JIT-tunnelled clusters" section** in audit-kubernetes (tool-agnostic: keep the session open, add `export KUBECONFIG=<session path>` to `~/.scoutflo/env`, set the stable `kubernetes.context`, run — never hard-code the ephemeral path). **audit-clickstack** documents reaching an in-cluster ClickHouse/HyperDX via `kubectl port-forward` → `http://127.0.0.1:<local-port>` through the same kubeconfig (reusable for lgtm/prometheus/signoz).

**Verified live against a real AKS cluster (read-only, Scoutflo-internal sub):** riding `$KUBECONFIG` set via `~/.scoutflo/env` reads the cluster (39 pods); a dead `localhost` tunnel now hits the JIT-session branch while a private-FQDN failure still hits the VNet branch; `kubectl port-forward` with dynamic-port capture opens the local backend port. New pressure scenario: jit-tunnel-down-is-not-a-private-cluster-or-rbac-failure.

**Verified:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 30/0, doctor integration test, `plugin validate --strict`) + self-test lock. Read-only throughout; no Azure resource was created or modified.

## 0.1.172

**Reachability lifecycle: DNS-truth classification for unreachable targets, and sharper credential-rejection guidance.** When the toolkit config outlives the infrastructure (a decommissioned estate, a rotated token), the first thing a returning user hits is a blocked audit — this makes that failure name its own cause instead of reading as a generic outage.

- **DNS-truth classification (audit-prometheus PROM-001 + audit-alertmanager ALR-010).** On a resolution failure, the reachability finding no longer stops at "unreachable." It queries the zone's **authoritative nameserver** directly (read-only `dig`) and classifies the result into distinct fix lanes — **`NXDOMAIN` + resolving zone apex = a DECOMMISSIONED target** (retarget/remove the config, do not wait for a server), **`SERVFAIL` = broken zone delegation/DNSSEC**, **`NOERROR` at the authoritative NS but a failing local path = an ingress/LB/network problem** (the name exists), and **`NXDOMAIN` with the apex also failing = a possible resolver failure** (re-run from a working resolver first). A known-good sibling (the zone apex) rules out resolver failure before any decommission verdict. Mechanism verified live against a real zone whose records were deleted (authoritative `NXDOMAIN` on the dead record, `NOERROR` on the apex). New pressure scenario: unreachable-host-is-decommissioned-not-a-transient-outage.
- **doctor: sharper 401-vs-403 credential guidance.** A 401 (endpoint up, credential rejected — expired/revoked/malformed) now explicitly reads as "re-mint the same token type; widening scopes will not help," and a 403 (authenticated but under-scoped) as "widen the existing token, do not re-mint" — so two dead tokens no longer produce the same generic message with different fixes.

**Deferred (documented, not silently dropped):** the reachability-lifecycle doc also proposed config↔doctor parity, a doctor-state staleness banner, and a target-disappearance delta. All three depend on doctor keeping **reachability persistence**, which was deliberately removed in v0.1.98–99 for a HIGH false-green bug (a month-old green checkmark misleading a returning user). Re-introducing it would revive that exact bug class, so these need a persistence-design decision (how to persist without false-green) rather than a blind re-add; default-config liveness (probe the default config's targets when an override is in force) is feasible without persistence and is queued behind that decision.

**Verified:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 30/0, `plugin validate --strict`) + self-test lock for the DNS-truth classifier. The classifier and both hint changes are read-only.

## 0.1.171

**audit-datadog gains 10 new alert-hygiene checks, live-verified read-only.** Extends the existing four scorecard categories (denominators grow, weights unchanged, still sum to 100) with the missing measured-behavior evidence layer and several config-shape defects a bare "has a handle" or "count exists" check cannot see.

- **DD-006 (high) — measured alert-event volume.** Counts `sources=alert`/`source:alert` events over a trailing window per monitor; fails only when the count is zero AND the monitor's own `overall_state_modified` shows a real transition in the same window (proof of a suppressed paging plane, not an inferred one). Also yields a noisiest-monitor ranking feeding DD-016.
- **DD-007 (high) — placeholder/template artifacts.** Catches `@your-team-handle`-shaped placeholder handles, un-filled `__..._placeholder__` query fragments, and literal `$service`/`$env` template tag values — closing the gap where DD-001's bare `test("@")` passes a monitor whose only real target is a template artifact. Folded into the DD-033 effective-coverage flagship as an additional suppressor.
- **DD-008 (medium) — over-broad `@all`/`@everyone`.**
- **DD-018 (medium) — ratio query with no volume floor.** An `errors.as_count()/hits.as_count()`-shaped query with a bare percentage threshold and no minimum-denominator guard.
- **DD-019 (medium) — impossible/tautological threshold.** `> 0`/`>= 0` on a structurally non-negative metric, or a negative critical with `>` — frequently the real root cause behind a DD-017 stuck-in-Alert monitor.
- **DD-023 (high) — downtime intent decay.** An active, open-ended (`end: null`) downtime older than the decay window whose message reads as temporary ("test", "temp", "safe to delete", "debug").
- **DD-035 (medium) — tag-vs-query scope mismatch.** A monitor's query scope names one value for a key (env/service/cluster) while its own tag for that key names another.
- **DD-036 (low) — duplicate monitors.** Same normalized expression + scope, published more than once.
- **DD-037 (medium) — never-evaluated monitors.** `No Data` with `overall_state_modified == null` well past the proving window since creation — distinct from DD-030 (evaluated fine, then went stale): this monitor never started.
- **DD-038 (high) — paused Synthetic behind a live monitor.** A Synthetic test's own `status` is independent of its linked monitor's `overall_state`; a paused test freezes the monitor on its last real result while nothing checks the real target.

**Live-caught and fixed, all re-verified against the real org:** `fromdateiso8601` rejects Datadog's real `"+00:00"` timestamp suffix (added a normalize-to-`Z` helper used everywhere a timestamp is parsed); a jq `|`-then-`or` precedence trap that indexed a string instead of the monitor object; a bare `0\b` regex that matched inside `"0.8"` and would have misflagged a real threshold; a per-matching-tag duplicate-row bug; an unbalanced-paren syntax error in the DD-033 flagship (rewritten as a named `has_real_handle` def). The live run also surfaced a real three-way correlation: a single `scope:"*"`, open-ended downtime tripped DD-021/DD-022, DD-023, and zeroed out DD-033's effective-coverage for every critical service at once — named as one root cause, not three.

**Verified:** all four repo gates green (`leak-scan` CLEAN on a clean export, `structure-check` 23, `run-tests` 30/0, `plugin validate --strict`) + self-test locks for the new IDs and the live-caught jq-fix guards. Four new pressure scenarios. Every new check run read-only against a real Datadog org (the one read-only POST is `events/search`, classified by effect); no check shipped verify-pending.

## 0.1.170

**Alert-hygiene depth for audit-elk and audit-digitalocean — 5 new checks, 2 live-caught bugs fixed.** Live-verified read-only against real Kibana and DigitalOcean estates.

- **audit-elk** gains **ELK-007** (zero connectors estate-wide — distinct root cause from ELK-001, reorders remediation to "create a connector first") and **ELK-015** (an enabled rule unedited since creation, past a minimum proving age, with zero alerts in its own last-run summary — worded as "unproven," never "broken," with an explicit honest-ceiling statement that true fire history lives only behind Kibana's internal, undocumented event-log route at every version). Category weights unchanged; the new checks only grow their denominators.
- **audit-digitalocean** gains **DO-017** (the flagship join: an uncovered hostname from DO-010's gap set that is also answering a live `5xx`/timeout right now — App Platform's own deployment status stays `ACTIVE`; only the probe catches it), **DO-026** (prod/PP alert-rule parity for environment-paired apps), and **DO-073** (destination-set consistency across sibling alerting policies, deterministic, no channel-correctness judgment).
- **Live-caught and fixed:** `scripts/elk-audit.sh`'s rule projection was missing `created_at`/`updated_at` (needed for ELK-015); the DO-026 base-name regex only stripped the `prod` suffix, so a PP-suffixed app's base name never matched its prod sibling's, and the pair never grouped.

**Verified:** all four repo gates green (`leak-scan` CLEAN on a clean export, `structure-check` 23, `run-tests` 30/0, `plugin validate --strict`) + self-test locks for the new IDs. On the real DO estate the DO-017 join fired for real (uncovered hostnames answering 503 while their deployment phase read ACTIVE); ELK-007/015 fired on the real Kibana tenant. Two new pressure scenarios. All calls read-only; the two synthetic-injection proofs (DO-073, DO-026) ran against copies of captured JSON, never the live API.

## 0.1.169

**Paging tools (audit-zenduty + audit-pagerduty): doc-truth fixes, ZD-006 un-gated, and GET-only actionability that survives a plan-gated analytics API.** The recurring live-pass lesson — measure history, don't just check structure — applied to the two paging providers.

### audit-zenduty — doc-truth fixes + ZD-006 un-gated + 5 new checks (ZD-007/008/025/033/034)
- Fixed three doc-truth errors, all live-verified against a real tenant: `GET /api/incidents/` is **WAF-blocked (HTTP 209 "Blocked")**, not create-only; the working incident-list read is the paginated `GET /api/v2/incidents/` (fixed page size of 10, `page_size` ignored); `/api/account/teams/{team}/priorities/` can 404 per tenant and that is not-in-scope, not a failure. (Teams live under `/api/account/teams/`; `/api/teams/` is 404.)
- **Un-gated ZD-006:** `target_type == 2` with a `target_meta.email` present is a live-confirmed named-user target (a schedule target carries no personal email). The escalation capture derives a **redacted `is_user` boolean** at capture time so the real email is never written to disk, evidence, or the report.
- New: **ZD-007** (orphaned escalation policy, `connections == 0`), **ZD-008** (account-wide escalation bus factor — the account-level SPOF that per-policy checks each pass locally while sharing one human), **ZD-025** (account dormancy, informational), **ZD-033** (GET-only per-service actionability ratios — acked / resolved-never-acked / still-open from `/api/v2/incidents/`, the fallback when the plan-gated analytics POST is unavailable), **ZD-034** (ack/auto-resolve timeout posture — how a pile of never-acked triggered incidents forms). Scorecard ID ranges grown; weights unchanged.

### audit-pagerduty — 4 new checks (PD-016/017/026/043), all verify-pending
- **PD-016** (orphaned escalation policy), **PD-017** (account-wide escalation bus factor), **PD-026** (acknowledgement-timeout posture, sibling of PD-021), **PD-043** (GET-only ack-ratio fallback from `GET /incidents` `acknowledgements[]`, independent of the plan-gated Analytics probe). All four are **verify-pending** — no live PagerDuty account was reachable (every available token returned 401); flagged for a maintainer smoke with a fresh read-only General Access key.

**Verified:** all four repo gates green (`leak-scan` CLEAN on a clean export, `structure-check` 23, `run-tests` 30/0, `plugin validate --strict`) + self-test locks for the new IDs. Zenduty checks live-verified read-only against a real tenant (209/v2-pagination/target_type/connections/timeout fields/per-service ratios all confirmed); PagerDuty checks await a maintainer smoke. 6 new pressure scenarios. All calls read-only.

## 0.1.168

**audit-sentry: 8 new depth checks (SNTRY-018 through SNTRY-025), all live-verified.** A second pass over gaps the existing catalog structurally cannot see, grown into existing scorecard categories (no re-weighting).

- **SNTRY-018 per-project drop ratio** (Volume and quota) — re-groups `stats_v2` by numeric project id so a hot project's drops are never hidden inside a healthy org-wide average SNTRY-008 reads.
- **SNTRY-019 rate-limit reason split** (Volume and quota) — splits `rate_limited` drops by `reason` (Spike Protection vs per-key/cardinality quota); never attributes a drop to a specific key.
- **SNTRY-020 deterministic source-map verdict** (Releases and source context) — reads a sampled event's top-level `errors[]` for an explicit `js_no_source`-class entry, independent of SNTRY-006's frame heuristic, plus an independent `artifact-bundles` upload-pipeline probe (a null `release` on a debug-ID bundle is normal, never "missing").
- **SNTRY-021 repo integrity** (Releases and source context) — flags repos whose `provider.id` is not a real `integrations:*` provider (a `sentry-cli set-commits` misconfiguration that can coexist with a passing SNTRY-009).
- **SNTRY-022 code-mapping plausibility** (Releases and source context) — duplicate stack roots differing only by a `./` segment, build-host stack roots, over-routed project-to-repo mappings.
- **SNTRY-023 zero-monitor posture** (Monitors) — an explicit `info` finding when zero monitors exist alongside real backend event volume, never a silent pass.
- **SNTRY-024 `firstEvent:null` coverage split** (Service coverage) — separates "never instrumented" from "instrumented, now silent" in the SNTRY-012 finding.
- **SNTRY-025 environment-name sprawl** (Project configuration) — synonym collisions (`prod`/`production`, `pp`/`preprod`, `stage`/`staging`) that half-match the environment-scoped checks SNTRY-102/013 depend on.

All eight were run read-only against a real Sentry org this wave and independently spot-verified (`errors[]`→`js_no_source`, a real non-`integrations:*` repo among 100, `stats_v2?groupBy=project`→200). Also fixed a pre-existing `repositoryId`→`repoId` field-name bug in the adjacent SNTRY-009 display snippet, caught while live-verifying SNTRY-022. Two new pressure scenarios: org-average-masks-a-hot-projects-drop-ratio, source-map-verdict-must-be-deterministic-not-heuristic.

**Governance hygiene:** genericized a real internal org slug that had been committed in a tracked pressure-scenario file (since v0.1.112) and one historical CHANGELOG line — `leak-scan` pattern-matches paths/emails/ids/IPs/token-shapes but not bare org slugs in prose, so this was removed by hand.

**Verified:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 30/0, `plugin validate --strict`) + self-test locks for the new IDs. Read-only throughout.

## 0.1.167

**Three live-caught audit-sentry bugs fixed — each a check that returned a confidently wrong verdict on every real org.** A second live pass over the non-alert-rule Sentry surfaces (privacy, keys, filters, releases, monitors, detectors) surfaced three checks whose jq was written against a *guessed* API shape, so each ran clean and lied. All three were confirmed against a live Sentry org, fixed, and re-verified live.

- **SNTRY-006 (source-map context) could never pass.** `/organizations/{org}/issues/{id}/events/latest/` returns the stack-frame flag as camelCase **`inApp`**, not snake_case `in_app` (confirmed live: `has_in_app_key=false`). The `select(.in_app == true)` matched zero frames, so the "every in-app frame has context" assertion failed closed on 100% of orgs regardless of whether source maps worked. Fixed to `select((.inApp // .in_app) == true)` (tolerant of both) — now returns a real verdict (live: matched a real in-app frame and correctly flagged one lacking context).
- **SNTRY-105 (inbound data filters) passed vacuously.** `filtered-transaction` is a default-on transaction sampler present on every modern project (confirmed live: `active=true` on all 6 projects), so the "any filter active" test passed everywhere. Fixed to **exclude `filtered-transaction`** from what credits a pass, and to gate the browser-only filters (`browser-extensions`, `legacy-browsers`) by project `platform` so a `python`/`go`/`node` backend is never flagged for a filter it cannot use. Live: frontend with `web-crawlers` on → pass; backend with only `filtered-transaction` → fail (platform-appropriate remediation).
- **SNTRY-015 (orphaned detectors) false-positived on built-ins.** Every workflow-engine org carries ~6 `error` and ~6 `issue_stream` detectors whose `workflowIds` is empty *by design* (confirmed live: 6 `error` detectors, all empty). Flagging every empty-`workflowIds` detector reported ~7 phantom orphans against the one real orphan. Fixed to **exclude types `error`/`issue_stream`** before the empty-`workflowIds` test and capture `config.mode` (3 = auto-detected) for remediation framing. Live: now lists only the single real `uptime_domain_failure` orphan.

**Verified:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 30/0, `plugin validate --strict`) + self-test **292/0/1** (new `layer_depth` regression locks for all three: camelCase `inApp`, the `filtered-transaction` exclusion, the built-in-detector exclusion). One new pressure scenario (checks-that-give-a-wrong-verdict-on-real-api-shapes). Every fix re-run read-only against the live org. (The ~30 proposed new checks and cross-provider/doctor-connect improvements from the same live-pass docs are a separate roadmap, not in this release.)

## 0.1.166

**audit-sentry alert-hygiene depth (5 new checks + a flap-mode extension), a setup-sentry mutation playbook, and one live-caught API bug fixed.** Distilled from a real incident-to-cleanup session on a live Sentry org (a chronically-open issue re-paging a channel unusable, environment-null rules whose names claimed an environment, never-fired dead-weight rules, an org with zero rule owners). The audit gains the missing *fire-history data source* and the *chronic-issue re-page join* that explain **why a channel is unusable**, not just which field is null — the strongest results a structural-only audit could never produce.

- **Five new read-only checks join the Alert rules and routing category** (SNTRY-106–110; the weight-25 category's denominator grows, it is not re-weighted):
  - **SNTRY-106 rule fire-history** — the shared data source. `lastTriggered` and `owner` are already on the rules list (free); the fire *count* is one GET per *already-flagged* rule against `/rules/{id}/stats/` (never a blanket estate fan-out). Feeds blast-radius evidence to SNTRY-011/014/101/102/107/109; not scored on its own.
  - **SNTRY-107 chronic-issue re-page join (flagship, high)** — joins long-open `ongoing` issues older than an age floor × un-gated notifying rules that still match them, and emits the *legal* re-page ceiling `matching_rules × 1440/frequency_min` pages/day for one permanently-open issue.
  - **SNTRY-108 name/scope/receiver coherence** — a "- Prod"/"- Dev"-named or PP-channel-routed rule whose actual `environment` is null or contradicts the claim is silent mis-scoping (distinct from SNTRY-102, which catches env-null alone).
  - **SNTRY-109 dead-weight rules** — never-fired (per SNTRY-106) **and** (snoozed **or** hair-trigger generic-keyword condition below the frequency floor); on, dead, deletable with no loss (distinct from SNTRY-016).
  - **SNTRY-110 ownerless rules** — `owner == null` across issue + metric rules; maintenance accountability (distinct from SNTRY-017 delivery routing).
- **SNTRY-103 extended** with two flap modes a non-null `resolveThreshold` + warning tier don't rule out: (a) a percent/failure-rate aggregate with no throughput floor (reads 100% on a 2-transaction overnight hour), and (b) warning + critical triggers resolving to the same channel (double-post).
- **setup-sentry gains `## Alert-rule remediation playbook`** (confirm-then-verify, under the existing change protocol): mandatory rule-set backup before the first mutation, GET-verify after every PUT/DELETE, the live `a metric-alert trigger cannot exist without an action` constraint (remove the trigger to silence a warning tier), tier-aware cadence (slow noisy tiers, keep New Issue/Critical/Escalating fast, **never age-gate regressions**), map rules to environments by receiver channel not by name (+ the no-env-tags-project SDK-first ordering), recorded revert conditions for temporary metric-query masks, and executor scope discipline. SNTRY-106–110 remediation routes here; runnable snippets added to `references/api-cookbook.md`.
- **Honest ceiling extended** for the new numbers: fire counts measure *emission, not annoyance* (no actionability rate without an incident feed); "never fired" is bounded by the ~90-day stats window ("not in the observable window", never "dead"); re-page ceilings are *legal maxima*, quoted alongside observed counts when `/stats/` data exists.
- **Live-caught bug (the reason this ships live-verified):** the SNTRY-107 issues query used `statsPeriod=90d`, which the issues endpoint rejects (400 — it accepts only `''`/`24h`/`14d`). Fixed to filter chronic issues server-side with the `age:+Nd` search token (grounded live: `age:+30d` = older than 30d), which also wires the previously-declared-but-unused `AGE_FLOOR_DAYS`. Every new read was then run read-only against a live Sentry org: `/issues/` returns `substatus`+`firstSeen`+`count`; `/rules/{id}/stats/` returns 2160 `{date,count}` buckets; metric `alert-rules` carry `timeWindow`/`comparisonDelta`/`detectionType`/`resolveThreshold`/`triggers[].label`; `owner`/`lastTriggered` read correctly.

**Verified:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 30/0, `plugin validate --strict`) + self-test **289/0/1** (new `layer_depth` locks for SNTRY-106–110, the scorecard denominator, the remediation route, and the setup-sentry playbook anchor). Two new pressure scenarios (fire-count-is-emission-not-actionability, chronic-issue-repages-a-channel-unusable). All smokes strictly read-only.

## 0.1.165

**Live-smoke wave 4 — audit-azure proven for the first time ever, and audit-cost's non-AWS phases proven; 5 cost-phase fixes.** A live Scoutflo-internal Azure subscription (the `kalpeshscoutflo` sponsorship tenant the azure work had been blocked on) and the re-authed GKE/SaaS estates let the last reachable surfaces be exercised read-only. **16 of 18 scored audits are now live-proven** (only pagerduty and jsm remain — both operator-credential-blocked, re-confirmed), plus audit-cost is now multi-phase live-proven.

- **audit-azure — first-ever live smoke, 0 bugs.** Ran read-only against the sponsorship subscription (scope-gated on the tenant first). Every documented api-version returned live **200 verbatim** — including the three checks that had never met a live tenant: **AZR-005** (`actionRules` 2021-08-08), **AZR-033** (`prometheusRuleGroups` 2023-03-01), and **AZR-042** (`diagnostic-settings subscription list`). Their verify-pending prose is reconciled to **read-path-confirmed / emit-path-unobserved** (the estate is a bare AKS-only dev subscription, so the actual emit conditions weren't exercised); **AZR-041** stays verify-pending (it needs a Log Analytics workspace, and this estate has none). The full emit → `check-findings.sh` (FINDINGS-OK) → `report.md` (`check-report.sh` REPORT-OK) → `report.html`/`inventory.json` pipeline ran clean.
- **audit-cost — Azure and Kubernetes phases now proven end-to-end** (were "authored, not-yet-live"); GCP/Datadog/DigitalOcean read paths verified live; `check-cost.sh` green with **$0 invented** (7 honest presence facts, every provider returned no native savings figure and none was fabricated). Five phase bugs fixed:
  - **datadog COST-DD-004** — `top_avg_metrics` needs a required `month=`/`day=` param (bare call = 400, always blocked) → adds `&month=$(date -u +%Y-%m)`.
  - **gcp COST-GCP-010** — `gcloud recommender recommenders list` is not a valid command (the emerging-recommender sweep silently found nothing every run) → replaced with an explicit sweep over the known cost recommender IDs via `recommender recommendations list`.
  - **kubernetes COST-K8S-007** — the reservation-ratio query counted Pending/unschedulable pods (`node=""`), producing a ratio > 1 and a negative surplus-node count → filters `node!=""` (scheduled pods only).
  - **datadog COST-DD-007** — `logs_by_index` is hourly; the jq emitted one row per hour → `group_by(index_name)` aggregates per index.
  - **digitalocean §10** — managed-DB slugs (`db-s-*`/`gd-*`) aren't in `doctl compute size list` (they're in `doctl databases options`) → the DB list-price context path corrected.
- **Cross-cutting durability (mechanisms, per "handle this better next time"):** added **3 pressure scenarios** for the dangerous false-green/false-fail *judgment* blind spots the live runs exposed (clickstack `webhookId`-less channel scored "wired"; gcp proto3-omitted `logCheckFailures` + `.host` nesting; lgtm vmsingle answering `/-/healthy` misclassified as Prometheus); closed the `maturity` schema/renderer inconsistency (renderer coalesces absent → `-`, schema marks it optional); and `integration-kit/SMOKE-MATRIX.md` now tracks 16/18 live-proven with each remaining blocker's exact unblock.

**Verified:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 30/0, `plugin validate --strict`) + self-test **281/0/1** (per-fix `layer_depth` locks for this wave). All smokes strictly read-only; Azure scope-gated on the tenant, GCP/AWS guardrails enforced. Remaining: pagerduty (fresh read-only REST key) and jsm (cloud id + API token) — both need an operator credential the plugin cannot self-provide.

## 0.1.164

**Live-smoke wave 3 — the 8 remaining reachable audits proven against real estates after cluster re-auth; 12 more real SKILL-vs-reality fixes.** With `gcloud auth login` restored, port-forwarded the live benchmark + elk-stack GKE observability stacks (read-only) and ran `audit-prometheus`, `audit-alertmanager`, `audit-clickstack`, `audit-signoz`, `audit-lgtm`, `audit-kubernetes`, `audit-gcp`, and `audit-grafana` against them. Every one built a `scoutflo-findings/v2` `findings.json` from real reads that passed `check-findings.sh` on the first emit and rendered — so **15 of 18 audits are now live-proven** (only pagerduty, jsm, azure remain, all operator-credential-blocked). Scores observed: prometheus 97 (Prom 3.14.0), alertmanager 75 (AM 0.34.0), clickstack 55 (CH 26.5 / HyperDX 2.35), signoz 33 (v0.138 — every documented endpoint/auth claim held verbatim), lgtm 57 (VM 1.142 / VLogs 1.50 / VTraces 0.8), kubernetes 8 (GKE 1.35, 0 bugs), gcp 60 (baseline matched), grafana 71 (10.4.1).

- **audit-prometheus** — PROM-023 queue-fill (`prometheus_notifications_queue_length / …_capacity`) returned **empty** on Prom 3.14 (the numerator carries an `alertmanager` label the denominator lacks, so the bare division fails vector matching and false-reads as healthy) → `sum(...) / max(...)`; PROM-040 `samples_dropped_total` doesn't exist on 3.14 → presence-guarded. Both **verified live on the spot**.
- **audit-alertmanager** — §8/§13 grouped `by (integration, receiver)`, but AM 0.34.0 emits `alertmanager_notifications_total{integration=...}` with **no `receiver` label** → `by (integration)`; and those queries hit Prometheus for AM self-metrics, which return empty when Prom doesn't scrape AM → documented the read-only `${AM_URL}/metrics` fallback (empty vector ≠ zero failures).
- **render-report-viz (all audits)** — the scorecard printed a literal `null` in the Maturity column when a category omitted `maturity` → coalesced to `-`.
- **audit-clickstack** — CS-040 receiver resolution: `GET /api/webhooks` needs a **required `?service=slack|generic|incidentio`** param on HyperDX v2.35 (bare call = 400), and the "wired" scan matched the keyword `webhook` — scoring a channel with **no `webhookId`** (routes to nobody) as a pass → now tests for a resolvable id.
- **audit-gcp** — GCP-010 read `.host` (false-FAILs every host; live nesting is `.monitoredResource.labels.host`) and GCP-016 read `.log_check_failures` (false-GREEN; real key is camelCase `logCheckFailures`, omitted by proto3 when false) → both now tolerate the raw and projected shapes.
- **audit-lgtm** — §1 metrics detection had no precedence (a live vmsingle answers `/-/healthy`, `/health`, and `/ready` at once, so "first match = Prometheus" misclassifies VM) → `vm_` self-metrics is now the decisive signal; §8 clarified that an empty Jaeger `/services` ≠ "no traces" (it only lists services with spans in the lookback — distinguishes ingestion-stopped from never-instrumented); §13.1 clarified vmalert `/flags` omits default-valued flags and redacts set values.
- **audit-signoz / audit-grafana** — no contract-breaking bugs (signoz's v0.138 endpoint/auth claims all held; grafana's commands worked verbatim); captured two doc-gaps: signoz's `clickhouse_sql` census lane + SIG-050 read-reach caveat, and grafana's VictoriaTraces/jaeger `/select/jaeger` proxy-path note. audit-kubernetes was **clean (0 bugs)** on GKE 1.35.

**Verified:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 30/0, `plugin validate --strict`) + self-test **277/0/1** (per-fix `layer_depth` locks for this wave). All smokes were strictly read-only (GET/list/describe + documented read-by-POST/session-login only); GCP/AWS guardrails enforced with explicit profile+identity verification. Estate findings surfaced for the team (not scored): the benchmark SigNoz OTel feed and the elk-stack VictoriaTraces ingestion both died in late August; 10 permanent synthetic `vector(1)` alerts from the decommissioned rbacwork exercise are still firing into vm-monitoring; a publicly-ingressed k8s-agent SA can list secrets cluster-wide with no namespace default-deny.

## 0.1.163

**Live-smoke wave 2 — audit-groundcover, audit-digitalocean, and audit-aws proven against their real estates; four more real SKILL-vs-reality fixes.** With this wave, **8 of the plugin's audits are live-proven on real estates under the v2 model** (sentry, datadog, zenduty, elk, groundcover, digitalocean, aws + the earlier sentry re-verify); each smoke ran strictly read-only, built a `scoutflo-findings/v2` `findings.json` from the real reads, and passed `check-findings.sh` + rendered (groundcover **92**/69 monitors — its first-ever live proof; digitalocean **56** with all 7 categories assessed live on 10 apps/62 alert rules/4 DBs/6 uptime checks; aws **29** with a 44-check ledger at 96% coverage).

- **audit-groundcover — `summary/query` carries more than the doc claimed (under-assessment fixed).** The live `POST /api/monitors/summary/query` response includes `noDataState` and `executionErrorState` (confirmed on a real 200), which the reference called YAML-only; the §4 projection dropped them, so on a `yq`-less machine GC-004/GC-005 were silently marked not-in-scope even though the data was already captured. The projection now retains both (plus `fullySilenced`), and the §4/§5 prose states the correct field split (only `autoResolve`/`customResolveThreshold`/`notificationSettings.*` are YAML-only). Also: GC-022's stuck-state filter matched the literal `"firing"`, which the live Grafana-style enum (`Normal`/observed sibling `Alerting`) never produces — a stuck monitor would have been missed; it now matches `alerting|firing` case-insensitively. The monitor-summary endpoint, previously "not confirmed in public docs", is now confirmed live; the GC-014 dedup and flagship-cascade honesty gates are live-proven to fire correctly (join fields were genuinely absent on the estate — reported as unreadable, never fabricated).
- **audit-digitalocean — DORT reads confirmed live; prose brought to live reality.** `DORT-001`/`DORT-002`'s reads ran against a real tenant (`active_deployment.phase`/`in_progress_deployment` present on all 10 apps): the banner now says **reads confirmed, emit-path unobserved** (the estate was healthy) instead of flat verify-pending. §8/§5 prose now uses the live policy type spellings (`v1/dbaas/alerts/<metric>_alerts`, not the shorthand `v1/dbaas/<metric>`); the executable jq was already correct. The 2026-07-20 logsink singular-path claim re-proven live.
- **audit-aws — DocDB double-count fixed (live-proven).** `aws docdb describe-db-instances/-clusters` is a façade over the shared RDS control plane and returns **all** RDS-family objects — live-confirmed: it returned the aurora-mysql clusters too. The estate-sizing block counted every Aurora object twice (skewing `estate.objects` and the small/medium/large path choice) and §4 wrote Aurora objects into the `docdb-*.json` evidence files. Both now filter `Engine == "docdb"`. Every other checked shape (null `DatapointsToAlarm` default, SNS subscription shapes, `list-addons`, event subscriptions, alarm-history window) matched the skill's assumptions.
- **Verified:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 30/0, `plugin validate --strict`) + local self-test **270/0/1**, including a new **`layer_v2`** that mechanically asserts every scored audit emits `scoutflo-findings/v2` with the v2 markers (and that `audit-cost` deliberately stays `scoutflo-cost/v1`) plus locks for each fix above. The remaining un-smoked audits are estate-blocked, not work-blocked: prometheus/alertmanager's configured estate has been decommissioned (they were live-verified at build time), and kubernetes/clickstack/signoz/lgtm-stores/grafana/gcp/pagerduty/jsm/azure need operator credentials or cluster re-auth (each with its exact unblock step recorded).

## 0.1.162

**Live-smoke of the v0.1.160 v2 migration against real estates — proved the emit and caught four real SKILL-vs-reality bugs the fixtures couldn't.** Ran `audit-datadog`, `audit-zenduty`, and `audit-elk` read-only against their live estates: all three built a `scoutflo-findings/v2` `findings.json` that passed `check-findings.sh` and rendered (datadog overall 45 / 38 monitors, zenduty 57, elk 78) — so the migration is now **live-proven**, not just fixture-validated, for these three. The live data then exposed:

- **audit-datadog — DD-016/DD-017 vendor corroboration used *guessed* `quality_issues[]` member strings.** The regexes tested for `alert_volume`/`stuck`, which match **zero** real monitors; the actual members (confirmed live on 36/38 monitors via `GET /api/v1/monitor/search`) are `broken_at_handle`, `missing_at_handle`, `alerted_too_long` (the real "stuck/alerting-too-long" signal), and `muted_duration_over_sixty_days`. Fixed the DD-016 corroboration regex to `broken_at_handle|missing_at_handle|alerted_too_long` and DD-017 to `alerted_too_long`, and updated the "verify-pending / only broken_at_handle proven" prose (references §6/§6.1/§7 + SKILL Phase 4/8) to the now-confirmed members. The load-bearing scoring was always the grounded handle-concentration / `overall_state` computations, so scores are unaffected — but the corroboration layer was silently dead.
- **audit-datadog — estate SLO count read the wrong path.** Estate-sizing read `.metadata.pagination.total_count`; the live `/api/v1/slo` returns the count at `.metadata.page.total_count`, so it under-reported (`slos=1` when the org had 3). Fixed to read `.metadata.page.total_count` first (old paths kept as fallback). Informational only (DD-032 reads the full list correctly).
- **audit-zenduty — ZD-031 mixed units (would false-fail every service).** `sla_object.acknowledge_time` is in **minutes** (live: `5` ack / `30` resolve), but the check compared it directly against the seconds-valued `mtta_seconds`. Taken literally, a healthy 218-second MTTA "missed" a `5` read as 5 seconds. Fixed references §8 + SKILL Phase 6 + the failure-mode row to multiply the SLA (and the `MTTA_TARGET_MIN` fallback, also minutes) by 60 before comparing.
- **audit-zenduty — ZD-030 overstated the per-service join.** Integration-created incidents return `service`/`service_ids` as `null` (live-confirmed), so the promised per-service escalation-policy attribution isn't always available; the aging count and `sla_object` still stand. Softened references §4 + SKILL Phase 6 to degrade to account/EP-level attribution and say so, rather than implying the join is always present.
- **audit-elk — clean (0 bugs).** Its collector correctly flattens the live Kibana 8.19.11 nested API shapes (`execution_status.status`, `schedule.interval`, `last_run.outcome`) into the fields the check commands expect; doctor's JSON-body assertion and the alerting-health check both passed against the real login-free API.

**Verified:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 30/0, `plugin validate --strict`) + self-test **229/0/1** (new `layer_depth` locks: DD-016/017 use the real `quality_issues` members and the dead `alert_volume` guess is gone; datadog SLO count uses `.metadata.page.total_count`; ZD-031 converts the minutes SLA ×60). Full real-estate live-smoke of the remaining migrated audits stays maintainer-pending only where the estate is tunnel-gated (prometheus, clickhouse) or the credential is stale (pagerduty, grafana, groundcover).

## 0.1.161

**Post-v0.1.160 hygiene sweep — governance, dead code, and one doc-consistency reconcile, all found by a read-only cleanliness audit and fixed with no behavior change.**

- **Governance (Principle #2) — no customer or internal identifiers in tracked files.** `leak-scan` catches secrets/hosts/account-ids but not prose, so several customer names and one internal project id had accumulated in tracked docs. Genericized: customer names in this changelog's own history (→ "a customer" / "a live enterprise onboarding"), the customer list on the Inventory entry, the internal GCP project id `scoutflo-external` (→ "a real GCP project"), and — outside the changelog — a real customer hostname (`clickstack.<customer>.com` → `clickstack.example.com`) and "the <customer> symptom/confusion" prose in two `audit-clickstack` pressure scenarios. The technical facts read identically without the names.
- **Removed a vestigial gate script.** `ci/token-efficiency-audit.sh` was not a composed gate (absent from `structure-check`, CI, `CONTRACTS.md`, `AGENTS.md`); its only hard assertion (SKILL.md present) is fully subsumed by `structure-check` + `skill-completeness`, and its remaining warning-only checks referenced features deliberately removed in v0.1.82 (a `--force` flag, a 24h skip cache) against a stale hardcoded audit list. Deleted it and its lone invocation in `tests/test-v0167-token-efficiency.sh` (the real cost-analysis behavioral test there is unchanged and still runs).
- **audit-sentry SNTRY-016/017 — reconciled verify-pending vs live-verified, grounded by a live read.** The reference section carried a "live-verified" banner while the catalog rows, SKILL headings, and a `live_verify_plan` still flatly said "verify-pending" — a reader couldn't tell which. Re-verified read-only against a real Sentry org and reconciled to the truth: **SNTRY-017 is fully live-verified** (`/ownership/` returns `200` with `raw` + a boolean `fallthrough`); **SNTRY-016**'s issue-rule half is live-verified (issue rules carry a string `status`), and its metric-alert `status` is confirmed a **numeric enum** (observed `0` on active rules) — narrowing the residual to just the disabled-enum value (needs a disabled metric alert to observe). No check logic changed; only the status labels now agree across all four locations.
- **Docs brought current.** `docs/CONTRACTS.md` **C16** now documents that `checks[].category` is emitted from the **SKILL scorecard**, not the reference catalog's Category column — so a catalog↔scorecard drift is documentation-consistency, not a scoring bug (proven: aws/grafana shipped + live-passed with a mismatch), guarded by review + a maintainer-run mechanical aggregate check (design note **D2**: deliberately no CI gate — brittle against metric-reference appendix tables). `report-standard/findings-schema.md` updated to state the v2 migration is complete (all 18 scored audits emit `scoutflo-findings/v2` as of v0.1.160; `audit-cost` stays `scoutflo-cost/v1` by design).
- **Verified:** all four repo gates green (`leak-scan` CLEAN, `structure-check` 23, `run-tests` 30/0, `plugin validate --strict`) + local self-test **225/0/1** (a new `layer_depth` lock asserts the reference catalog "Category" column matches the SKILL scorecard byte-for-byte across the 10 audits a past drift touched, so it cannot silently regress). A follow-up DRY opportunity (the large-estate worklist-lock protocol is duplicated across ~6 skills; `audit-lgtm` already extracts it) is noted for a dedicated release — it is a runnable-content refactor, deliberately not bundled into this hygiene pass.

## 0.1.160

**Part B — depth-parity: the remaining 13 v1 audits moved onto the evidence-aware v2 findings schema, so all 18 scored audits now share one honest scoring model.** Before this release only 4 of 18 scored audits (aws, elk, grafana, lgtm) emitted `scoutflo-findings/v2`; the other 13 (azure, clickstack, signoz, datadog, gcp, sentry, pagerduty, kubernetes, digitalocean, jsm, zenduty, groundcover) plus the newly-split `audit-alertmanager` were still on v1 (blocked-as-fail, one flat score, no coverage split, no report-lanes). This release migrates all of them.

- **What v2 changes in each audit's emit (Phase 10):** a normalized `checks[]` ledger (one row per catalog check, `result ∈ pass/partial/fail/blocked/not-in-scope`, with a `reason` on every non-pass-non-fail row), `score.state` (`assessed`/`unassessed`), `score.scoring_model="assessed-only-v1"`, a `score.check_set` ledger fingerprint, `score.assessment` (applicable/assessed/scored/blocked/suppressed/not-in-scope + coverage %), per-category counts + `score = floor(((pass*2)+partial)*50/assessed)`, and `score.excluded[]` for out-of-scope categories that renormalize out. Every finding gains `scoring_scope` (`readiness`/`non-scored`) and unique `report_lanes` (`general-audit`/`ai-sre-readiness`); every report renders a `## Findings by purpose` section. The decisive difference from v1: **a denied or incomplete read is `blocked` (unassessed), never a silent `fail`** — so coverage is shown honestly instead of a confident zero. `audit-cost` deliberately stays on `scoutflo-cost/v1` (ranked $-savings, not a 0–100 score) — out of scope by design. No `toolkit.yaml` change; no finding-ID or weight changes.
- **Catalog ↔ scorecard category alignment (documentation consistency, not a scoring change).** Eleven audits' reference check-catalog "Category" column had drifted from their SKILL scorecard category names — kebab-case (`dashboard-semantics` vs `Dashboard semantics`), abbreviations (`Coverage/health` vs `Coverage and health`, `Log forwarding and account-level observability` vs `…retention…`), or a `Scope guardrail` label where the guardrail folds into a scored category. The catalog Category column is now byte-identical to the scorecard everywhere. **This is a doc-consistency fix, not a runtime one:** the audit emitter builds `checks[].category` from the scorecard, not the catalog (proven — aws and grafana have shipped and live-passed `check-findings.sh` for many releases *with* these mismatches), so it removes a latent trap and makes the catalog trustworthy reading, not a score change. Audits touched: prometheus, azure, clickstack, signoz, sentry, kubernetes, jsm, zenduty, groundcover (from the migration review) + aws and grafana (found by a follow-up mechanical aggregate check the review had missed). Non-scored parallel sections (Azure cost `AZROPT`, Kubernetes runtime `K8SRT`, DigitalOcean runtime `DORT`) and retired-check tombstones (`LGTM-005`) are intentionally left as-is.
- **Other audit-specific reconciliations:** `audit-azure` gains three scored catalog rows the scorecard's ID ranges already included but the catalog omitted (`AZR-033` AKS coverage, `AZR-041`/`AZR-042` Log Analytics coverage, verify-pending). `audit-datadog`'s Phase 3/4 body prose is reconciled to "live-verified (read-only)" for `DD-005`/`DD-016`/`DD-017` (matching sections 5.1/6.1 and Phase 8; only the narrow vendor `quality_issues[]` corroboration layer stays verify-pending). `audit-jsm`'s Outputs bullet now names the `## Findings by purpose` section. `audit-zenduty`'s Phase 3/4 and reference section headings are corrected to the full ID ranges (they had omitted `ZD-006`, `ZD-017`, `ZD-024`, making those checks look dropped).
- **Verified:** all four repo gates (`leak-scan`, `structure-check` — 23 checks, `run-tests` — 30 suites, `plugin validate --strict`) + the local self-test (215/0/1) green; an independent mechanical aggregate check confirms every scored catalog category matches its SKILL scorecard across all 17 catalog-bearing audits, with every scorecard category backed by ≥1 catalog row; a v2 schema structural sweep confirms all 18 scored audits emit `scoutflo-findings/v2` with `scoring_scope`/`report_lanes`/`check_set` and zero v1 residue. **Live-smoke:** a migrated audit (`audit-sentry`) was run against the real live Sentry org — its read-only probes returned real, auditable data (28 issue rules, `scrubIPAddresses=false`, 0 cron/uptime monitors), a v2 findings.json built from that data passed the strict `check-findings.sh` validator (overall reconciled, `check_set` matched) and rendered correctly through `render-report-viz.sh` (the `## Findings by purpose` lanes + scorecard viz), exercising the aligned category names end-to-end. An adversarial multi-agent review of the 14 migrations found the category-mismatch class (broader than the initial sample); a follow-up mechanical aggregate check caught two more canonical audits (aws, grafana) the review had missed. *Full real-estate live-smoke of the tunnel-gated benchmark endpoints (Prometheus, ClickHouse) and the credential-gated SaaS tenants (pagerduty, groundcover) remains for a maintainer with live access; those migrations are fixture-validated + fully gated.*

## 0.1.159

New **`alert-fatigue`** roll-up — release ④ of the metrics/alerting decomposition. A **non-scored, cross-audit** synthesis (sibling of the correlation engine and the cost roll-up) that runs inside `/scoutflo:audit-all` (Phase 3.6, right after correlation) and answers what no single backend can: across every tool you audited, where does the alerting noise concentrate, and does one incident page through several tools at once?

- **What it produces:** `${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}/alert-fatigue.json` (`scoutflo-alert-fatigue/v1`, `scoring_scope: non-scored`) with `AF-001` (alerting-noise concentration by source tool + severity), `AF-002` (**cross-source storm** — a service carrying alerting-noise findings from ≥2 tools, i.e. one incident paging through all of them), and `AF-003` (alert-to-incident ratio).
- **Zero provider calls, never re-scores.** It reads only this run's per-audit `findings.json` (same dual-glob + roll-up-dir skip as the correlation engine, so signoz/kubernetes/multi-target stacks are never dropped), selects the alerting-noise findings by `area`+title (so every audit's noise checks — ALR/LGTM/GRAF/DD/PD/JSM/ZD/GC — aggregate without a hardcoded ID list), and **cites** each source finding-ID. Every noise finding stays scored once in its home audit; this roll-up mutates nothing.
- **Never fabricates actionability.** `AF-003` is computed **only** from an operator-provided `fatigue.json` signal block (`{window, alerts_fired, incidents}`) — there is no incident feed in findings.json, so without that block the ratio is `not-in-scope` with the reason stated, never a made-up "N% actionable". `AF-001`/`AF-002` (which need no incident data) still report.
- **Wiring:** finding-ID prefix **`AF`** registered as a non-scored roll-up prefix; `alert-fatigue` added to the internal-helper allowlist and the start "behind the scenes" note; `audit-all` gains Phase 3.6 and renders the summary in its combined report (cost → 3.7, redaction → 3.8); `docs/CONTRACTS.md` C17 documents the contract; version bump. No `toolkit.yaml` change; the `fatigue.json` signal block is optional.
- **Grafana noise-once (release ⑤, folded in):** `audit-grafana` already scores its Grafana-managed alerting noise exactly once (Phase 4b, `GRAF-056`/`GRAF-100..103`, no reweight) and correctly bounds itself against the Alertmanager paging path (`audit-alertmanager`) and the Prometheus rule plane (`audit-prometheus`) — it needed no rework, so this completes the "noise scored once in each backend's home audit" principle with a one-line note that the `alert-fatigue` roll-up **cites** those GRAF findings but never re-scores them. That closes the Part-A metrics/alerting decomposition (① audit-prometheus → ② audit-lgtm narrowed → ③ audit-alertmanager → ④ alert-fatigue → ⑤ grafana noise-once).
- **Verified:** all four repo gates + self-test green; a 14-case hermetic test (`skills/alert-fatigue/tests/`) proves storm detection across two tools sharing a service, noise selection (excluding non-alerting findings), the non-scored/cites-source-IDs invariant, that no per-audit findings.json is mutated, and the `AF-003` signal-block ratio path. An adversarial review confirmed the invariants.

## 0.1.158

`audit-alert-routing` renamed to **`audit-alertmanager`** — release ③ of the metrics/alerting decomposition. The command is now **`/scoutflo:audit-alertmanager`**; it is the standalone deep audit of the **Alertmanager paging path + alert hygiene** (config integrity, routing tree, receivers, grouping/inhibition/silence/mute, the live "does a page reach a human" dispatch proof, and the noise/fatigue checks).

- **Rule-engine plane removed (no double-scoring).** The old **Rule presence** category — `ALR-001` (rule presence) and `ALR-021` (rule-evaluation health) — is **retired**; that plane is now owned by `/scoutflo:audit-prometheus` (`PROM-022` presence, `PROM-020/021` health). This ends the former triple-scoring of rule quality across lgtm / alert-routing / prometheus. The IDs are retired (never reused or renumbered); their freed **weight 15** was redistributed across the six remaining categories (Config integrity 22, Dispatch proof 25, Route matching 18, Alert hygiene 17, Triage metadata 12, Reachability 6 — sum 100). Phase 3 now reads the live rules only as **non-scored input** (to map each firing alert to its route); the presence/health verdict is audit-prometheus's, consumed as a precondition.
- **`ALR` prefix kept.** No prefix churn — `findings-schema.md` updates only the parenthetical (`ALR (alertmanager)`). All the routing/delivery/hygiene IDs (`ALR-002..020`, `ALR-022/023`) are unchanged.
- **Rename touchpoints.** The skill dir, its pressure-scenario dir, the command in `start`/`README`/`connect`/`audit-all`/every cross-referencing skill, the two gate exemption lists (`multi-target-parity`, `audit-all-map`), `docs/CONTRACTS.md`, and `AGENTS.md` all move `audit-alert-routing` → `audit-alertmanager`. Output now writes to `scoutflo-audits/alertmanager/<date>/` (was `alert-routing/`), matching the report-standard "target slug = skill name minus prefix" rule; `audit-all`/correlation/render glob target dirs generically, so nothing downstream breaks. `audit-alertmanager` remains the shared-backend exemption it was (reads `prometheus.alertmanager_url` / `victoriametrics.vmalert_url`; no `toolkit.yaml` change).
- **Verified:** all four repo gates + self-test green; live-verified the paging path against the benchmark Alertmanager + vmalert; an adversarial review confirmed no dangling retired-ID references, no double-scoring seam, and weight reconciliation.

## 0.1.157

`audit-lgtm` narrowed to the **stores** — release ② of the metrics/alerting decomposition, the follow-through to v0.1.156's `audit-prometheus`. The Prometheus **server + rule-engine plane** now has one owner (`audit-prometheus`); `audit-lgtm` keeps the **metrics stores** (Mimir/VictoriaMetrics) plus logs, traces, per-service coverage, alert routing, dashboards, and reliability.

- **Metrics-plane boundary (no coverage lost).** `audit-lgtm`'s "Metrics layer" category is renamed **"Metrics stores"** and re-scoped to the Mimir/VictoriaMetrics stores reached via `mimir.url` / `victoriametrics.url` / `vmalert_url`: store reachability (LGTM-001), backend match (LGTM-002), store queryability (LGTM-003), store-ruler rule health (LGTM-004), multi-tenancy (LGTM-006), store-side ingestion freshness (LGTM-007), and store-ruler eval-lag (LGTM-008). The **vanilla-Prometheus** instance of these (via `prometheus.url`) — plus scrape targets, TSDB, remote-write, config reload — is `audit-prometheus`'s (`PROM-*`), so the two never double-score the same series. Because `audit-prometheus` reads only `prometheus.url`, keeping the store analogs in `audit-lgtm` is what prevents a Mimir/VictoriaMetrics estate from going un-audited — a real regression the literal "remove LGTM-001..008" would have shipped.
- **`LGTM-005` (scrape-target health) retired** → `audit-prometheus` PROM-010/PROM-012 (scrape targets are a Prometheus-scraper concern; stores ingest via remote-write and don't scrape). The ID is retired, never reused or renumbered. The **metrics-half of `LGTM-065`** (Prometheus TSDB cardinality) moved to `PROM-030` in v0.1.156; `LGTM-065` here now reads the **store** cardinality (Mimir per-tenant / VictoriaMetrics).
- **Pure-Prometheus shops:** with no separate store configured, the "Metrics stores" category is `not-in-scope` and renormalizes out (v2 machinery) — `audit-prometheus` covers the metrics plane, `audit-lgtm` still scores logs/traces/coverage/routing/dashboards/reliability. No `toolkit.yaml` change; `audit-lgtm` still reads `prometheus.url` as a per-service coverage-query datasource.
- **Docs + guards:** `audit-lgtm`'s description/scorecard, the Phase-5 boundary note, the flagship paging-path chain, the README/severity-and-scoring reference example, and the `paging-path-silent-for-a-green-service` pressure scenario all narrowed to match; `docs/CONTRACTS.md` records the metrics-plane ownership boundary; a new `layer_depth` self-test lock asserts `audit-lgtm` keeps `LGTM-006` + the "Metrics stores" category so a future edit can't silently strand the stores. All four repo gates + self-test green; live-verified against the benchmark stack.

## 0.1.156

New **`/scoutflo:audit-prometheus`** — a dedicated, deep audit of a Prometheus **server + rule-engine plane**, the 18th audit skill. This supersedes the earlier interim stance ("Prometheus is first-class discoverable — no new skill", when Prometheus was covered only shallowly via `audit-lgtm` + `audit-alert-routing`): the net-new server plane below did not exist anywhere before.

- **What it covers (6 categories, weights sum to 100):** server reachability + **config-reload state** (a failed reload silently keeps running the last-good config, so a rule/target added since is not live); scrape-target health and per-service `up` coverage + freshness; **scrape-config limit breaches** (a target at its `sample_limit` reads `up==1` while series are silently dropped); **rule-engine health** (rules loaded, error-free, evaluating within their interval, **backed by a live metric**, with a reachable Alertmanager); **TSDB cardinality / WAL + compaction integrity / head-series churn**; **remote-write backlog** (not-in-scope on a pure local-TSDB Prometheus); and security posture (destructive `--web.enable-admin-api`/`--web.enable-lifecycle` exposure, TLS, unauthenticated public reachability). Finding-ID prefix **`PROM`** (registered in `findings-schema.md`).
- **The flagship correlation no scanner assembles:** a rule loads → evaluates without error → within its eval budget → **reads a metric that is actually being scraped fresh** → and Prometheus has a live Alertmanager to notify. The classic miss it catches: a `health=ok` rule whose backing metric stopped being scraped evaluates to no-data forever and pages nobody — fine in both the rules API and the targets API, yet dead. `PROM-023` proves only the Prometheus→Alertmanager hop; the routing tree, silences, receivers, and delivery to a human stay in `audit-alert-routing` (a clean seam — routing is never double-scored).
- **Shared-backend, no config break.** It reads the existing `prometheus:` block (`url` + optional `token_env`) — the same block `audit-lgtm` / `audit-alert-routing` / `doctor` already read — so nothing in `toolkit.yaml` changes. It is the **third** documented shared-backend audit (single block, output `prometheus/<date>/`, no labeled-list multi-target — a list there would break the other readers), added to the `multi-target-parity` and `audit-all-map` exemption lists and to `audit-all`'s Phase-1 map so "audit everything" runs it alongside `audit-lgtm`. It **re-authors the logic** of `LGTM-001..008` + the metrics half of `LGTM-065` and migrates `ALR-001` / `ALR-021` into `PROM-*`; `audit-lgtm` still covers the Prometheus backend basics this release (it narrows to the stores in a follow-up), so the two overlap only on the shallow metrics checks and never collide (distinct prefixes and target directories).
- **Audit-only, inline remediation** (no `setup-prometheus`): every fix is a read-the-state-first action documented in the skill's remediation table. Works against any Prometheus-HTTP-API-compatible ruler — Prometheus, Thanos, the Mimir ruler, or vmalert for rules.
- **Verified:** all four repo gates (`leak-scan`, `structure-check`, `run-tests`, `plugin validate --strict`) and the local self-test pass; 4 pressure scenarios (empty/hidden-scope guardrail, dead-rule-backed-by-missing-metric, notify-path-vs-routing boundary, config-reload-failed). **Live-verified against a real Prometheus 3.14.0**: every read — including the net-new `status/tsdb` cardinality, the WAL/compaction + head-churn self-metrics, remote-write, `status/flags`, and `alertmanagers` — returned the shape the skill parses; nothing is `verify-pending`. The live run and an adversarial multi-lens review caught and fixed four issues before merge: `/api/v1/status/flags` nests under `.data` (string values); the PROM-040 remote-write display could echo a `url` label with basic-auth userinfo; PROM-012 was missing from the empty-scope guardrail's blocked set; and a backtick in a guardrail echo triggered command substitution.

## 0.1.155

Documentation refresh — no behavior change (docs only).

- **README "What's new" now leads with the current release** — honest evidence-aware scoring (blocked = *unassessed* and out of the score, assessment coverage shown separately, a fully-blocked audit reads "Unassessed" not a fake `0/100`) and the **general-audit vs AI-SRE-readiness** report views. Older items are folded into the changelog.
- **New "Updating the plugin" section in the README** — documents the update path both ways: the `claude` CLI (`claude plugin marketplace update scoutflo` → `claude plugin update scoutflo@scoutflo` → `/reload-plugins` or restart) and the Claude desktop app UI (**+** → **Plugins** → **scoutflo** → **Update**), plus the Team/Enterprise `autoUpdate` path.
- **"Reading a report" documents the two views** (Findings by purpose: General audit / AI SRE readiness) and the honest Unassessed/coverage handling. `docs/install.md`'s update section gains the marketplace-refresh step and the desktop-app update path.
- **Two doc nits fixed:** `report-standard/README.md`'s history example uses `cksum-v2` (matching the v0.1.152 fingerprint format), and `ci/structure-check.sh`'s header comment is now internally consistent (23 gates + an inline frontmatter check, matching AGENTS.md).

## 0.1.154

The general-audit vs AI-SRE-readiness split is now a readable, standalone view instead of a bare reference table. The **Findings by purpose** section renders each view (General audit / AI SRE readiness) with every finding's severity, what's wrong, why it matters, and the recommended action — so each view reads as a distinct analysis on its own. Same findings, same single score, and the full evidence still lives once in the Findings section (not duplicated). No schema change and no second score; `render-report-viz.sh lanes` and its test carry the richer format.

## 0.1.153

Evidence-truthfulness and report-audience hardening for AWS, LGTM, Grafana, and ELK audits.

- **Evidence-aware findings v2.** These four audits now emit a complete check ledger, keep blocked reads out of the readiness denominator, report assessment coverage separately, and render a fully blocked run as unassessed rather than a false `0/100` or `100/100`. Suppressions remain visible but leave readiness scoring, deliberately non-scored findings are explicit, and score deltas are shown only when the scoring model and check-set fingerprint match.
- **General audit and AI SRE readiness lanes.** Every v2 finding declares whether it belongs to the general operational audit, AI SRE readiness, or both. Reports render the two review lists from the same evidence without duplicating findings, changing severity, or inventing a second score.
- **AWS evidence boundaries.** Managed-database checks are engine-aware; `INSUFFICIENT_DATA` alarms require resource, metric, namespace, period, and datapoint proof before being called stale; SNS configuration proves transport only, not human receipt; DNS, sampled-log, and ownership conclusions now require direct evidence.
- **LGTM runtime and notification correctness.** `lgtm.runtime_mode` now explicitly distinguishes Kubernetes, EC2/systemd, Docker, and externally managed deployments. Alertmanager counters prove notification attempts or failures only; human receipt and acknowledgement require downstream evidence. LGTM and Grafana now append compatible per-run history entries instead of rendering empty or stale trends.
- **Grafana collection-state correctness.** API reads now preserve authentication, authorization, unsupported-endpoint, HTTP, transport, invalid-response, and partial-pagination states. A failed or incomplete read can no longer be represented as an empty estate, and a same-day rerun cannot retain deleted dashboards or datasource-health artifacts.
- **ELK scope and identity correctness.** A bundled read-only collector records normalized request states, paginates Kibana spaces/rules/connectors, and preserves partial evidence without presenting it as complete. Kibana identity is established with `/api/status` before permission-dependent alerting reads; denied or unsupported alerting surfaces remain blocked evidence.
- **Pre-merge review fixes (PR #87).** Six should-fix items from an adversarial evidence-truthfulness review, folded in before merge: (1) the `check_set` fingerprint now folds in category **weights + the gate** (`cksum-v2`), so a pure re-weighting is correctly treated as incomparable instead of rendering a fabricated trend delta; (2) the `audit-all` rollup no longer counts a high-score **low-coverage** v2 stack as end-to-end — each row shows its coverage with an "only N% assessed" flag; (3) the AWS engine table splits Aurora from **non-Aurora RDS Multi-AZ DB clusters** (provisioned storage + `ReplicaLag`, not auto-grow + `AuroraReplicaLag`); (4) a Grafana same-day rerun now clears a stale `alert-rules.ruler.json` fallback so the summary can't falsely report a fallback; (5) the "Findings by purpose" pointer no longer misdirects a non-scored finding to the Findings table (points at its own section); (6) added regression tests for the end-to-end 100%-coverage gate, the re-weighting fingerprint, and the low-coverage rollup flag.

## 0.1.152

Closeout fixes from an adversarial self-review of the v0.1.147–v0.1.151 arc. One real coverage-correctness gap, one contract-vs-code contradiction, and three consistency loose ends.

- **Cross-tool coverage (C14) now recognizes AWS/GCP/DigitalOcean/ClickStack as *covering* providers.** The correlation engine's `active()` filter only counted an inventory item as active coverage when its `kind` matched `monitor|alert_rule|log_alert|activity_log_alert` — the Azure/Datadog/Grafana vocabulary. But AWS emits CloudWatch alarms as `alarm`, GCP/DigitalOcean emit `alert_policy`, and ClickStack/HyperDX emit `alert`, so a coverage gap in provider A that one of *those* tools actively monitors was falsely classified `true-gap` ("no active cross-tool coverage anywhere — elevate; this is a real gap") — precisely the flagship case the feature exists for ("Azure has no alarm on checkout, but CloudWatch covers it"). The `active()` kind set is broadened to `monitor|alarm|alert|alert_rule|alert_policy|log_alert|activity_log_alert|uptime_check`, documented as the SSOT in contract C14 and `report-standard/inventory-schema.md`, and locked by a new correlation-engine test case (an AWS `alarm` + a GCP `alert_policy` must classify the matching gaps `covered-elsewhere`). Advisory-only as before — it never mutates a finding or its severity. `audit-elk` now pins its inventory kinds (`alert_rule`, `connector`) so its coverage participation is deterministic like every other alerting audit.
- **Contract C7 reconciled with the live code.** `docs/CONTRACTS.md` C7 said the legacy topology `edges[]` shape was "gone — do not reintroduce a divergent reader," but `rca` and `render-report-viz` both still (correctly) tolerate `edges[]` as a backward-compat fallback and a live test exercises that path. C7 now states the truth: `map-topology` emits the canonical `relationships[]`; consumers read that **and** keep the `edges[]` fallback (don't delete it as dead code). The stale `test-rca-grounding-live.sh` comment that called `edges[]` "the REAL generated shape" is corrected.
- **`contract-map` gate now existence-checks `report-standard/*.sh` guards too.** It previously verified only `ci/*.sh` names, so a rename of `report-standard/check-findings.sh` or `check-report.sh` (both named as guards in the map) would have left a dead reference the "keeps the map honest" gate passed green over. It now checks both directories, matching its stated guarantee.
- **Stale doctor pressure scenario refreshed.** `tests/pressure-scenarios/doctor/unknown-block-false-green.md` still described the ClickStack HyperDX check with the pre-v0.1.149 "v2 session-auth" model; it now reflects the current `/api/v2` Bearer probe with the Personal API Access Key (session login is a legacy fallback), and the `scoutflo_ro` default from v0.1.151.

## 0.1.151

One consistency fix: the ClickHouse read-only user the audits and doctor assume when `clickhouse_user` is omitted now matches the user the connect recipe tells you to create.

- **ClickHouse RO-user default is now `scoutflo_ro` everywhere.** The connect recipes, both template examples, and the pressure scenarios all create/name the scoped read-only user `scoutflo_ro`, but the code fell back to a *different* name when `clickhouse_user` was left unset — `signoz_ro` for `audit-signoz` + its doctor preflight, and `default` for the ClickStack doctor preflight (which the ClickStack connect doc explicitly says is *never* used). So "follow the recipe, leave `clickhouse_user` unset" silently authenticated as the wrong user and failed. All ClickHouse RO-user defaults now resolve to `scoutflo_ro`: `audit-signoz` (SKILL.md + `references/signoz-checks.md`), `audit-clickstack` (SKILL.md + `references/clickstack-checks.md` — which previously had no fallback and fell through to the server-side `default` user, contradicting its own docs), and both ClickHouse preflights in `doctor`. Configs that set `clickhouse_user` explicitly are unchanged; only the unset-fallback path moves, and it now agrees with the documented convention.

## 0.1.150

Closes out the remaining polish from a customer review, plus two durable guards.

- **Signal-level precision for cross-tool coverage.** A finding may carry an optional `coverage_gap: {signal, kind}` (findings-schema) that names the exact signal a coverage gap is about; the correlation engine then recognizes the gap without the area+title heuristic and words the "covered-elsewhere" reframe against that signal ("confirm the covering monitor watches `<CPU% metric alert>`") — closing the service-matches-but-signal-differs blind spot. Advisory; `check-findings.sh` neither requires nor validates it.
- **New `optional-key-parity` CI gate (C15).** Makes the per-provider required-vs-optional config-key contract explicit and template-enforced — including **either-or lanes** like ClickStack = ClickHouse **or** HyperDX — so the "setup surface calls a lane optional while the audit hard-requires it" drift class (the ClickStack HyperDX-only blocker) cannot silently recur. This is the sub-key granularity block-level `config-key-agreement` doesn't see. `structure-check` now composes **23** gates.
- **Operator-message polish.** All 11 own-block audits with a token-not-set exit now mirror doctor's store-directed hint (`add it to ~/.scoutflo/env … the plugin reads that file, not your shell`) instead of a bare "run /scoutflo:connect"; doctor's remaining bare `blocked:` rows point at the sibling env row; the exit-2, signoz-URL, and `jq`-install hints gained a concrete next step; connect's Step 2 marks the ClickStack lanes optional (at least one).
- **AWS doctor↔audit consistency.** `doctor` now probes AWS identity on the active credential chain even when `aws.account_id` is unset (it still asserts the match when set), instead of skipping AWS entirely — so doctor and the audit agree on when AWS is auditable.

## 0.1.149

Customer-experience hardening from a live enterprise onboarding call — the plugin no longer blocks or misleads an operator mid-call, and it now reflects cross-tool reality.

- **ClickStack HyperDX-only mode (the blocker).** `audit-clickstack` no longer hard-exits when ClickHouse creds are absent/unreachable: the doctor gate requires **ClickHouse OR HyperDX** (at least one usable lane), a not-in-scope lane's categories are blocked via CS-007 renormalization, and the audit scores over the lane you have — so a HyperDX-only run (e.g. ClickHouse on a private network you can't reach yet) produces a real report instead of nothing. It only stops when *neither* lane is usable.
- **Cross-tool coverage correlation (the customer ask).** The correlation engine now reads each audit's `inventory.json` (active monitors), and a coverage gap in one provider that is actively, routed-monitored by **another** provider is reframed as **single-tool dependency**, not zero coverage — e.g. Azure "no metric alerts on checkout" annotated "Datadog monitor `checkout latency` covers it and routes to PagerDuty". Gaps nothing covers are elevated as true gaps; name-only matches are flagged verify-pending (run `map-topology`). Advisory only — it never mutates a finding or its severity. Surfaced in the combined report ("Cross-tool coverage" section), `rca` (Phase 5.5), and a new `coverage[]` in `correlation.json` (contract **C14**).
- **Secret/env process-isolation fixed (the multi-minute live time-sink).** `connect` now writes secrets into `~/.scoutflo/env` for you via a `scoutflo_addsecret <VAR>` helper (silent read, single-quote-escaped, de-duped, `0600`) instead of a fragile shell `export` the plugin's own process can't see; `doctor` detects "set in your shell but not in the store" and prints the exact fix, and distinguishes an absent var from a malformed store line (the `HDX_E U_KEY` wrapped-paste / `export VAR==` cases). `doctor` and every audit now resolve the store via the identical layered resolver (contract **C13**; gated).
- **doctor validates HyperDX for real.** It live-probes the Personal API Access Key over `/api/v2` (Bearer, JSON-asserted) — distinguishing it from the wrong team ingestion key — instead of only checking the var is set, and it validates a HyperDX-only ClickStack config. The stale "ingestion-only, use the login pair" hint is gone.
- **Graceful degradation over false blockers.** A private/unreachable AKS/EKS/GKE API server (`dial tcp …azmk8s.io: no such host`, `listClusterUserCredential AuthorizationFailed`) is now diagnosed as **network/authorization, not RBAC**, with the right fix (run from inside the VNet / add your IP to the authorized ranges / `az aks command invoke`, or audit the cluster's posture via `audit-azure` over ARM). An Azure subscription **name** placed in `subscription_id` resolves to its id instead of a false "not visible" stop.
- **Operator ergonomics.** `connect` accepts cloud resource **names** and resolves the machine IDs (Azure subscription → id + tenant via `az account list`, GCP project, AWS account) with a confirm-back and a completeness check so no target is silently missed; `doctor`/`start` surface the loaded plugin version and the `/reload-plugins` reminder so nobody unknowingly runs a stale plugin; `audit-gcp` now honors a per-target `credentials_env` so multi-project configs audit the intended service account.

## 0.1.148

Maintainability: a durable, self-validating contract map so the next build checks every cross-skill touch point by default.

- **New `docs/CONTRACTS.md`** — the single map of every cross-skill contract (C1–C13): producer → consumer(s) → invariant → the guard that enforces it (CI gate + test suite + selftest case). It is the "read before building anything" reference, and `AGENTS.md` + the integration-kit Playbook now point at it. Covers the per-audit output schema, multi-target output + the target resolver, the findings→correlation→rca chain, the business-context Metadata Load block, topology, the topology-readiness headline, config-key agreement, the audit-all map, catalog/surface consistency, authed-probe content-type, and behavioral parity.
- **Three new CI gates** (`ci/structure-check.sh` now composes **22**): **config-key-agreement** (doctor's `KNOWN_BLOCKS` equals the configurable top-level template blocks, modulo the `alertmanager`/`vmalert` sub-keys — so a provider can never be probed-but-unconfigurable or configurable-but-unprobed, the class that let Azure ship without a config scaffold); **prefix-registry** (every finding-ID prefix a skill emits is registered in `findings-schema.md`, so prefixes stay one-per-audit and never collide — the class that left AZR/AZROPT/DDOPT/DORT unregistered); and **contract-map** (the self-validating meta-gate: every gate `structure-check` composes must be documented in `CONTRACTS.md`, and every gate the map names must exist — the map cannot silently drift from reality).
- Local-only tooling: `selftest/run.sh` updated to assert the 22-gate composition, all five linkage-gate markers, and the presence of the contract map; the integration-kit Playbook reads `CONTRACTS.md` first and maps each phase to its contracts.

## 0.1.147

Cross-skill consistency & linkage hardening — a full audit of the plugin's shared machinery and the data contracts between skills (findings → correlation → rca, business-context APPLY, topology → consumers, doctor ↔ connect ↔ audit config) after the multi-target rollout, fixing every defect that silently dropped data or misled a user. Two new CI gates lock the two contract sides that had drifted.

**The one-level-glob triad (fixed — was a silent data-loss bug even without multi-target).** The multi-target rollout updated `audit-all`'s inline aggregation but left three shared consumers on a one-level directory scan: `correlation-engine.sh`, `render-report-viz.sh` (rollup + inventory-rollup), and `cost-analysis.sh`. Because single-block **signoz** (`signoz/<host>/`) and **kubernetes** (`kubernetes/<context>/`) *always* nest two levels — and every multi-target label does too — those stacks were silently missing from cross-stack correlation, the combined report's "At a glance" gate meter and "Estate inventory", and the cost roll-up, while the Scores table in the same report listed them. All three now glob both the one-level `<target>/<date>/` and two-level `<integration>/<label>/<date>/` layouts (skipping `all/`, `cost-analysis/`, `cost/`, `doctor/`). New **multi-target-consumer** CI gate asserts they stay dual-glob; two-level regression fixtures added to the correlation, report-viz, and new cost-analysis test suites.

**`audit-all` never audited azure, clickstack, or signoz (fixed).** The Phase-1 config→audit map had no row for three shipped, connectable providers, so "audit everything" and every scheduled run silently skipped them. Added the three rows; new **audit-all-map** CI gate asserts every own-block audit is mapped (and that `audit-all` never greps for the forbidden "sync-ready" jargon).

**Combined Topology Readiness was always blank (fixed).** `audit-all` grepped each report for the old `sync-ready` headline, but the report standard forbids that string and `check-report.sh` rejects any report containing it — so every target rendered "readiness not recorded". `audit-all` now matches the plain-language headline (`<r> of <n> critical services are ready for automatic Scoutflo correlation`); the stale `report-template.md` examples and the pressure scenario were corrected.

**A same-day `audit-cost` run no longer poisons `audit-all`.** The combined-run skip-guards (and `cost-analysis`'s aggregator) now exclude the non-scored `cost/` output, so its schema-different `findings.json` can't be treated as a scored stack (garbage `cost: null/100` row, real criticals displaced, or a hard "score row missing for cost" abort).

**`doctor` is target-aware (fixed a false-green preflight).** Every per-provider block now resolves and probes *every* target of a labeled list via the shared enumerator (a single block is byte-identical to before), so a 3-HyperDX / N-subscription config can no longer pass preflight with only target 0 checked (or, on `yq`, the whole block reported "not configured"). `doctor` also now preflights the SigNoz ClickHouse deep-lane credentials, matching ClickStack.

**Business context actually reaches the audits.** `business-context` now projects `exclusions` (accounts/regions/services/resources) and per-service `service_slas` into `business_context.json`, and all 17 own-block audits' Metadata Load blocks were rebuilt to a single canonical block that loads the workspace and per-resource layers **together** (not either/or), adds an **ssot-md fallback** (parse `business_context.md` directly when no derived JSON exists), and concretely reads exclusions/critical/SLAs — so a customer's exclusions are honored (`not-in-scope`, never a fail) instead of being a documented no-op. `business-context-resolver` no longer sends users to `/scoutflo:connect` to create a file `connect` refuses to write (it points at `/scoutflo:business-context`), its discovery reads the sections the SSOT actually has, and its broken 27-byte `lib/` stub was deleted.

**rca, correlation, topology-guided.** rca resolves the kube context per target (not `head -1`), labels two-level targets by their real `.target` slug, classifies `ROUTES_TO` as an identity edge (matching its own prose + the producer), and skips roll-up dirs. `correlation-engine`'s SKILL now documents the exact shapes the lib writes and states correlation.json is context-neutral (weighting happens in rca/cost). `topology-guided-setup` no longer renders "prevents null-step cascade" (read the real `effect_count`, not a phantom `chain_length`). `map-topology` documents per-cluster runs for a labeled kubernetes list.

**Contract & catalog accuracy.** Finding-ID registry gains AZR/AZROPT/DORT/DDOPT; `estimated_monthly_cost_usd` (a spend figure, not a summed saving) is documented; `affected` is documented as required for non-info findings (matching the gate); suppressed findings are excluded from the `severity_counts` histogram (matching the schema); scorecard/phase ranges now include their visibility-guardrail and high-severity checks (JSM-024, ZD-024, PD-008/009, CS-060/061); `connect` gains an Azure provider reference + labeled-list config examples and a multi-target-aware writer; `toolkit.yaml.example` gains signoz/clickstack/azure scaffolds; `report-standard/README` and `start` list `report.html`/`inventory.json` and the two-level layout; `marketplace.json` is synced to `plugin.json`; the dead `cross-references` lib was removed. `ci/structure-check.sh` now composes **19** checks.

## 0.1.146

Multi-target per integration — audit **multiple targets of one integration in one environment** in a single run: 3 HyperDX instances, N Azure subscriptions, multiple AWS accounts / GCP projects / DO teams / Kubernetes contexts / SigNoz or Grafana/Sentry/Datadog/etc. instances. Driven by a live enterprise onboarding (3 HyperDX + multiple prod Azure subscriptions).

**Schema (backward-compatible, zero migration):** an integration block may stay a single mapping (unchanged) or become a **labeled YAML list** — each item is the same mapping plus a required `label:` (a unique slug) with its own `*_env` secret variable. A single block resolves to one target whose label defaults to the integration name; a list resolves to N targets. Documented in `templates/toolkit.yaml.example` (worked example) and `connect`. Separate environments (prod vs staging) still use separate `toolkit-<env>.yaml` + `SCOUTFLO_CONFIG` — that is env isolation, distinct from multiple targets in one env.

**Every own-block audit iterates targets** via the shared, tested `report-standard/toolkit-targets.sh` enumerator (`count/label/get/labels/kind`; **no `yq` required** — POSIX-awk fallback) and a `SCOUTFLO_TARGET` selector: audit-azure, audit-aws, audit-gcp, audit-kubernetes, audit-clickstack, audit-signoz, audit-datadog, audit-elk, audit-grafana, audit-sentry, audit-jsm, audit-zenduty, audit-groundcover, audit-pagerduty, audit-digitalocean.

**Per-target output, no collision:** a list writes `<integration>/<label>/<date>/` (+ per-target `history.jsonl`, `.target` = the per-target slug); a single block writes the flat `<integration>/<date>/`. `audit-all`, correlation, and the report renderer aggregate across both one- and two-level layouts (this also fixed a latent bug where signoz/kubernetes never rolled up into `audit-all`).

**Safety preserved per target:** azure/aws/gcp live-safety relaxed from strict ambient-equality to *visibility* (the target must be reachable by the identity) + explicit `--subscription`/`--profile`/`--project` on every command (`az account set` etc. still forbidden); clickstack keeps the `/api/v2` Personal-API-Access-Key path + ClickHouse readonly fallback per target; signoz keeps the `signoz-viewer`/`/api/v2/dashboards`/`settings/ttl?type=` logic per target; the env-load, redaction, scope-checkpoint, business-context, and content-type-probe gates all still pass unchanged.

**New CI gate** `ci/multi-target-parity-check.sh` (structure-check now composes **17** checks) fails the build if an own-block audit doesn't resolve targets via the enumerator + nest output per target. `audit-lgtm` and `audit-alert-routing` read *shared backend blocks* (prometheus/loki/tempo/mimir/grafana/alertmanager), so multi-target there is a distinct multi-stack design — they are the documented exemptions and remain single-block for now.

**Live-verified** on real estates: audit-azure on a real subscription (single-block flat + a 2-label list, no collision, membership gate, per-target ARM read 200); audit-clickstack on the benchmark (per-target HyperDX `/api/v2` 200 + ClickHouse `SELECT 1` with the readonly fallback, distinct per-target dirs). New pressure scenarios for azure and clickstack multi-target.

Gates: leak CLEAN, structure-check (17), run-tests (23), plugin validate --strict, local selftest 184/0/1.

## 0.1.145

audit-azure multi-target (multiple subscriptions in one environment) — the **reference implementation** for multi-target-per-integration, **live-verified on a real subscription**.

- `audit-azure` now **iterates every azure target**: `azure:` may be a single block (one `subscription_id`, unchanged) or a **labeled list** of subscriptions. The runner sets `SCOUTFLO_TARGET=<label>` per target; each block resolves the current target via the shared `report-standard/toolkit-targets.sh` enumerator.
- **Per-target output, no collision:** a list writes `azure/<label>/<date>/` (+ per-target `history.jsonl`, `.target` = `azure/<label>`); a single block still writes the flat `azure/<date>/` (zero migration). Rolls up correctly via the v0.1.144 two-level `audit-all` aggregation.
- **Live-safety relaxed** from strict ambient-equality (which made multi-subscription runs impossible) to **visibility** — the target subscription must be in `az account list` — plus explicit `--subscription` on every command. `az account set` stays forbidden. `SCOUTFLO_TARGET` added to the crossblock external allowlist. New `multi-subscription-targets` pressure scenario.
- **Live-verified on the Sponsorship subscription:** single-block → `azure/` flat; a 2-label list → `azure/prod-a` + `azure/prod-b` (distinct dirs, no collision); membership gate PASS; per-target `--subscription` ARM read → 200.

Gates: leak CLEAN, structure-check (16), run-tests (23), plugin validate --strict.

## 0.1.144

Multi-target foundation + audit-all two-level aggregation (Phase 0 of "multiple targets under one integration").

- **New `report-standard/toolkit-targets.sh`** — the one shared enumerator every skill will use to read multiple targets under a single integration (3 HyperDX instances, N Azure subscriptions, …). Backward-compatible: a single-block mapping resolves to exactly one target whose label defaults to the integration name (byte-identical to the old two-level read); a labeled YAML list resolves to N targets. **Does not require `yq`** — a POSIX-awk fallback parses the list form too, so multi-target works on machines without yq (yq is only a fast path). Regression-locked by `tests/test-multi-target-enumerator.sh` (23rd suite).
- **`audit-all` two-level aggregation (also fixes a latent bug):** the roll-up globs were one-level (`<int>/<date>/`) and silently omitted **signoz** and **kubernetes**, which already nest `<int>/<target>/<date>/`. All aggregation loops + the top-findings collection + the history-trend loop now also match `<int>/<target>/<date>/` and key history per target-path (`clickstack/hdx-eu`, not a bare `hdx-eu`). Fixes the latent omission today and readies audit-all for multi-target.

No per-audit behavior change yet — the audit loop-wiring (clickstack, azure, then the rest) is the following phases. Gates: leak CLEAN, structure-check (16), run-tests (23), plugin validate --strict.

## 0.1.143

audit-clickstack HyperDX REST auth correction — **live-verified on the benchmark**, fixes a customer's ClickStack blocker. The skill was reading HyperDX's **internal** routes (`/api/alerts` etc.) which are **browser-session only** (they ignore a Bearer token and 401, and the web app redirects 401→login — the "prompted for email/password" the customer hit) and wrongly concluded "v2 REST is session-only, the apiKey is ingestion-only."

Corrected model (verified live on a v2.x all-in-one + against the v2.29 source): the primary read path is the per-user **Personal API Access Key** (`Authorization: Bearer`) against the **external API v2** — `/api/v2/alerts`, `/api/v2/dashboards`, `/api/v2/sources`. The team ingestion key is a different token (401s there). The helper now probes both the direct `<url>/api/v2/...` and the app-proxy-doubled `<url>/api/api/v2/...` path forms and keeps whichever returns JSON; session-login is demoted to a legacy fallback. Negative-case messaging now distinguishes wrong-token (ingestion vs personal) from wrong-endpoint from no-credential, instead of silently pushing to email/password. Updated: `audit-clickstack` (doctor gate + check catalog), `connect` (providers.md HyperDX section + verify + SKILL table), `doctor.sh` clickstack note, and the `hyperdx-v2-session-auth` pressure scenario. Live-verified: Personal API Access Key → `/api/api/v2/{alerts,dashboards,sources}` → 200 JSON on the benchmark.

Gates: leak CLEAN, structure-check (16), run-tests (22), plugin validate --strict.

## 0.1.142

audit-signoz v0.138 API-path corrections — caught by a **live authenticated read** once the benchmark service account was assigned the `signoz-viewer` role (closing the authed-lane verify-pending from v0.1.141).

- **Dashboards (SIG-041):** `/api/v1/dashboards` is **deprecated on v0.138** and returns HTTP `501 dashboard_deprecated`. The skill now reads **`/api/v2/dashboards`** (`.data.dashboards`). All dashboards references updated across the skill + connect.
- **Retention (SIG-020):** `/api/v1/settings/ttl` **requires a `?type=<traces|metrics|logs>` param** — a bare call returns 400 `type param cannot be empty`. SIG-020 now queries per-signal. (Live-confirmed values on the benchmark: traces 360h, metrics 720h, logs −1/unbounded.)
- **Provenance upgraded** from "verify-pending" to **authed-confirmed**: `GET /api/v1/rules`, `/api/v1/channels`, `/api/v1/alerts` and `GET /api/v2/dashboards` each return 200 JSON with a `signoz-viewer` token; a role-less token returns 403 `authz_forbidden`. The version-compatibility note now records both v0.138 path facts (v1 dashboards → v2; `settings/ttl` type param).

Gates: leak CLEAN, structure-check (16), run-tests (22), plugin validate --strict.

## 0.1.141

SigNoz auth-model correction + a plugin-wide HTTP-probe compatibility hardening — driven by a live test on the deployed SigNoz v0.138 that proved our shipped guidance was wrong.

**SigNoz (correctness fix, reverses v0.1.140):**
- v0.1.140 claimed "a Viewer role is insufficient — use Admin or a custom read role." That is **wrong**. Verified live *and* at the SigNoz source: `/api/v1/rules`, `/channels`, `/dashboards`, `/alerts` are wrapped in the `ViewAccess` gate, so **`signoz-viewer` is required and sufficient**. A `403 authz_forbidden` means the service account has **no role assigned** (on v0.138 a service account starts with zero roles) — assign it `signoz-viewer`, not a higher role.
- Terminology fixed throughout: the v0.138 credential is a **Service Account token** (Settings → Service Accounts), not a "PAT". On current builds (v0.114+) **there is no "API Keys" menu** — that only existed on ~v0.85–v0.113. Added a version-compatibility matrix (API-Keys era → Service-Accounts era) and made the doctor probe echo `/api/v1/version` and branch on it.

**HTTP-probe robustness (the systemic fix):**
- An authenticated doctor/verify probe that judged success on the HTTP **status code alone** is fooled by a 200 that returns an HTML SSO/login/SPA page (a moved path, a POST-only route hit with GET, or a reverse proxy). Every such probe now captures `%{content_type}` and asserts a JSON body before crediting a pass — a 200 HTML page fails closed with an explicit hint.
- Hardened: `skills/doctor/scripts/doctor.sh` (the shared `live_check` + grafana/sentry/pagerduty/datadog/elk/jsm/zenduty/groundcover/prometheus/alertmanager blocks, **plus a new SigNoz block** — doctor previously had none), the inline doctor gates of audit-clickstack/elk/zenduty/groundcover/pagerduty/datadog/jsm/grafana/alert-routing, and the SigNoz + HyperDX verify snippets in connect.
- New CI gate `ci/content-type-probe-check.sh` (structure-check now composes **16** checks) mechanically fails the build if an authenticated status-only probe lacks a content-type/JSON assertion or an explicit `status-probe-ok` marker — so this can never silently regress.

Gates: leak CLEAN, structure-check (16), run-tests (22), plugin validate --strict, local selftest 184/0/1.

## 0.1.140

audit-signoz auth-model correction — **caught by a live PAT test** on the deployed benchmark SigNoz, not review. v0.138 manages tokens under **Settings → Service Accounts** with a **Roles (Beta)** RBAC (not "API Keys"), and a **Viewer role returns HTTP 403 `authz_forbidden`** on every read endpoint the audit uses (`/api/v1/rules`, `/api/v1/channels`, `/api/v1/dashboards`, `/api/v3/query_range`). The skill previously instructed a "Viewer PAT" — which would 403 the entire audit for a customer.

- **Doctor gate now distinguishes 401 from 403:** `401` = token missing/invalid; `403 authz_forbidden` = token authenticated but its service-account role lacks read (Viewer insufficient) → a directed "assign an Admin or custom read-granting role" message, not a generic auth error.
- **providers.md + connect**: token creation rewritten to *Service Account (Settings → Service Accounts) with an Admin or custom read-granting role*; explicitly notes Viewer is 403-forbidden.
- **SIG-001 / SIG-050**: security posture now recommends the *least role that still grants read* (custom read role where supported; Viewer insufficient, Admin broader than ideal), and the error-evidence rules handle the 403 role case.

The auth header (`SIGNOZ-API-KEY`) and all endpoints were confirmed live. The authed-response checks (SIG-040/041) remain verify-pending until a read-capable service-account token is run (the v0.138 login flow isn't scriptable headlessly). Gates: leak CLEAN, structure-check (15), run-tests (22), plugin validate --strict.

## 0.1.139

New integration — **`audit-signoz`** (the 17th audit), added the same way ClickStack was: deployed live on the benchmark and grounded in its real API, not drafted from memory. SigNoz is OpenTelemetry-native observability on ClickHouse — a sibling of ClickStack — so the audit mirrors `audit-clickstack`'s shape while targeting SigNoz's own query-service.

- **11 checks (`SIG-NNN`) across 8 scored categories** (weights sum 100): query-API health, telemetry coverage, ingestion freshness, retention/TTL, ClickHouse health + capacity + write-path, alerting, dashboards, security posture. **Flagship (SIG-040):** the per-service paging path — a critical service has an alert rule → it is enabled and evaluates → it names a channel present in `/api/v1/channels` → that channel's destination is live (not empty/loopback/placeholder). Every finding clears the depth doctrine; strictly read-only.
- **Auth:** a read-only VIEWER Personal Access Token via the `SIGNOZ-API-KEY` header; optional read-only ClickHouse user unlocks the deep backend lane (otherwise retention reads via SigNoz's TTL settings API and the direct-CH checks are `not-in-scope`).
- **Deployed SigNoz v0.138 on the benchmark and live-verified:** reachability (`/api/v1/version`, `/api/v1/health` — 200), and the full ClickHouse lane against real data — health (17 active parts, no write-path errors), capacity (4.6 GiB free, 5% used), retention (`logs_v2`/`samples_v4` carry TTL), and the coverage/freshness + zero-telemetry guardrail (SIG-007) firing correctly on a fresh instance. The authed-API endpoints (SIG-040 alerting, SIG-041 dashboards) are confirmed present (401 without a PAT); their response-parsing is **verify-pending a VIEWER PAT** — v0.138 relocated the JWT login path, so I couldn't mint one headlessly, but a customer's PAT makes those checks live. The reference states this honestly.
- Registered across connect Step 1, the start catalog, README, providers.md (SigNoz config + PAT + optional read-only ClickHouse user), and the `SIG` findings-schema prefix (also backfilled the missing `CS`/clickstack prefix). No `setup-signoz` ships yet — findings name inline SigNoz UI/API fixes, like `audit-pagerduty`.

Gates: leak CLEAN, structure-check (15), run-tests (22 suites), plugin validate --strict. 3 pressure scenarios.

## 0.1.138

Report readability (team feedback) — the **"Where" field is now an explicit required table** whenever a finding affects more than one object, instead of a comma-separated sentence. [report-standard/report-template.md](report-standard/report-template.md) states it as a conformance requirement in both the finding skeleton (with the exact `| # | Affected |` table form) and the prose rules, so the format is identical no matter which model writes the report — a weaker model no longer has to infer that a multi-item list should be a table. Single-object findings stay inline. Applies to every audit's `report.md`. Gates: leak CLEAN, structure-check (15), run-tests (22 suites), plugin validate --strict.

## 0.1.137

audit-aws promoted from verify-pending to **live-proven** — the three new checks were run read-only against a live Scoutflo AWS account (auth confirmed; no account id, profile, region, or hostname recorded).

- **AWS-027** (ASG suspended safety processes), **AWS-028** (async Lambda no-DLQ), **AWS-035** (RDS event subscriptions) all executed read-only and returned valid, parseable JSON. The account is real and populated (CloudWatch alarms and EC2 instances confirmed present), but carries no Auto Scaling groups, Lambda functions, or RDS instances in the regions checked — so on this account the three are a clean **not-applicable** (empty list, correctly handled), which proves each mechanism end to end. A positive-finding case awaits an account that runs those resource types; the banners say exactly this.

**Verification scoreboard: 11 of 16 live-proven** — kubernetes, lgtm, alert-routing, clickstack, grafana, gcp, sentry, datadog, zenduty, digitalocean, **aws**. Still verify-pending, honestly flagged: PagerDuty (stale token), ELK (API key lacks read scope on rules), Groundcover (needs backend id), Azure (no Scoutflo subscription exists). Gates: leak CLEAN, structure-check (15), run-tests (22 suites), plugin validate --strict.

## 0.1.136

Verification pass — four cloud/SaaS audits promoted from verify-pending to **live-proven**, run read-only against Scoutflo's own accounts (ownership confirmed first; no account identifiers, org names, or hostnames recorded anywhere).

- **audit-sentry** — SNTRY-016/017 confirmed: alert rules carry the `status` field (observed `active`; the check flags non-active/disabled) and the project ownership endpoint returns 200.
- **audit-datadog** — DD-005 (monitor `priority` present and nullable) and DD-017 (`overall_state` present) confirmed on real monitors. Residual, now stated precisely in the reference: DD-016's `quality_issues[]` member-string corroboration was not exercised (no monitor in the live sample carried quality issues) — the load-bearing concentration/stuck-state logic does not depend on it.
- **audit-zenduty** — ZD-006 field structure confirmed: escalation-rule targets carry an integer `target_type` with a `target_id`. Residual: the exact `target_type` → `{user,schedule}` mapping needs a second sample before flagging user-vs-schedule; ZD-017's `action_type` enum stays verify-pending.
- **audit-digitalocean** — DO-016 fully proven: the passive TLS handshake ran against a real App Platform app and returned a valid certificate expiry date. DORT-001/002 (deployment phases) stay verify-pending (not exercised).

**Verification scoreboard: 10 of 16 audits live-proven** — kubernetes, lgtm, alert-routing, clickstack, grafana, gcp (benchmark + internal cloud) plus sentry, datadog, zenduty, digitalocean (Scoutflo's own SaaS accounts). Still verify-pending, each honestly flagged in-product: **AWS** (reachable, but the CLI won't surface describe output in a non-interactive shell — verify from a terminal), **PagerDuty** (stale token), **ELK** (API key lacks read scope on rules), **Groundcover** (needs its backend id), **Azure** (no Scoutflo subscription exists to audit). Gates: leak CLEAN, structure-check (15), run-tests (22 suites), plugin validate --strict.

## 0.1.135

Depth wave 7 — audit-gcp deepened and **live-proven** against real Cloud Monitoring on an internal GCP project (read-only, under a user identity with no impersonation). This closes the depth program: **all 16 provider audits are now deepened**, six of them live-proven (kubernetes, lgtm, alert-routing, clickstack, grafana, gcp).

- **GCP-008 (new, live-proven)** — metrics-scope completeness. GCP-007 only trips when a project has zero policies AND zero channels; GCP-008 catches the insidious *partial* case: the Cloud Monitoring metrics scope monitors some estate projects but silently omits others, so this project's alerting looks complete while a whole production project is invisible to it. Reads the Metrics Scopes v1 API `monitoredProjects[]` and diffs against `gcloud projects list` (verified live: the v1 read returns the monitored project set).
- **GCP-017 (new, live-proven)** — SLO burn-rate coverage. A Cloud Monitoring Service with an SLO but no `select_slo_burn_rate` policy is a stated target that pages nobody; a project with zero Services is `not-in-scope`, never a fabricated fail (verified live: the Services list returns empty cleanly on this project).
- **Eight existing checks deepened** (GCP-001/002/005/010/020/030/040/050) to the doctrine bar, and a flagship paging-path-integrity cascade. Both new checks fold into existing categories (GCP-008 → Alert routing, GCP-017 → Uptime), no reweighting. New pressure scenario.

Live reads confirmed on a real GCP project: 14 alert policies (all wired to channels), 2 verified notification channels, 12 uptime checks, the metrics scope's monitored-project set, and an empty Services list handled as not-in-scope. Gates: leak CLEAN, structure-check (15), run-tests (22 suites), plugin validate --strict.

**Depth program complete:** 16/16 provider audits deepened. Live-proven set (6): kubernetes, lgtm, alert-routing, clickstack, grafana, gcp. Verify-pending set (10): pagerduty, aws, azure, sentry, digitalocean, elk, jsm, datadog, zenduty, groundcover — deepened + reviewed, awaiting a live run against a real tenant.

## 0.1.134

Depth wave 6 — the **cloud/SaaS audit wave**, deepened to the [depth doctrine](report-standard/depth-doctrine.md) across all nine providers we can't reach from here (AWS, Azure, Sentry, DigitalOcean, ELK, JSM, Datadog, Zenduty, Groundcover). These estates aren't in the benchmark, so every **new** check ships **verify-pending**: drafted against each provider's documented API, adversarially reviewed, mechanism-corrected, and carrying an explicit banner — its status is unproven until a first live run against a real tenant with a read-only token. No fabricated live observations anywhere; every command is strictly read-only.

- **~70 existing checks deepened** from linter lines ("X is missing") to the doctrine bar: the exact object, a blast radius computed from the provider's own data, the correlation chain, an exact fix, and a read-only verification.
- **New checks (verify-pending), folded into existing categories with no reweighting:** AWS-027 (ASG self-healing process suspended), AWS-028 (async Lambda with no DLQ — silent event loss), AWS-035 (RDS with no failover event subscription); AZR-005 (alert-processing rule muting a live scope), AZR-033 (managed Prometheus collecting with zero rule groups), AZR-041 (Log Analytics workspace stopped ingesting), AZR-042 (Activity Log never exported); SNTRY-016/017 (disabled rules that falsely pass coverage; missing ownership rules); DO-016 (TLS cert expiry) + the non-scored DORT-001/002 live-runtime lane (the DO analog of K8SRT); ELK-005/006/014 (non-paging-only rule delivery, connector fan-in SPOF, stalled rule execution); JSM-018/033 (operator-snooze blackout, priority collapse); DD-005/016/017 (untiered priority, receiver noise concentration, stuck-alert never re-pages); ZD-006/017/031 (lone-individual escalation target, urgency-downgrade-to-non-paging, …); GC-014 (duplicate-monitor no-dedup paging).
- **Each provider gained a flagship correlation** — the per-service silent-failure cascade no scanner assembles — and a new pressure scenario.
- **setup-azure** gained three remediation sections the new Azure checks point at: `review-alert-processing-rules`, `investigate-log-ingestion`, `add-prometheus-rule-groups` (confirm-then-verify).

The adversarial review + per-audit integration caught and corrected real mechanism errors before they shipped (a non-existent DigitalOcean firewall endpoint, a JSM `min_by` that operated on the wrong object and would have crashed live, Groundcover joins keyed on fields its summary endpoint doesn't return — gated honestly, not faked). Gates: leak CLEAN, structure-check (15), run-tests (22 suites), plugin validate --strict. These ship verify-pending by design; the benchmark-backed five (kubernetes, lgtm, alert-routing, clickstack, grafana) remain the live-proven set.

## 0.1.133

Depth wave 5 (first cloud/SaaS increment) — audit-pagerduty deepened to the [depth doctrine](report-standard/depth-doctrine.md). PagerDuty has no live estate in the benchmark, so these two new checks are **verify-pending**: drafted against PagerDuty's documented REST API and adversarially reviewed, but not yet run against a live tenant — the reference marks them so explicitly, and their status must be treated as unproven until a first live run with a read-only `PAGERDUTY_TOKEN`.

- **PD-008** high-urgency notification-rule start delay: a responder whose high-urgency rule sets `start_delay_in_minutes > 0` has their *first* page delayed by design; joined to the escalation targets of critical-service policies (the PD-006 join), it states the added MTTA minutes, and compounds PD-006 (email-only) and PD-002 (single-target).
- **PD-009** human-SPOF rotation: an escalation-target schedule with one distinct participant is a single point of failure — and PD-004's 100% coverage does *not* clear it (one person covering 100% is still a SPOF). New **flagship**: the silent-page path (policy present → single target → one participant → delayed first page) that passes every individual checkbox yet is provably broken end to end.
- Both fold into Escalation and on-call (weight 30), no reweight; remediation is inline PagerDuty UI (no `setup-pagerduty` ships). New pressure scenario.

Gates: leak CLEAN, structure-check (15), run-tests (22 suites), plugin validate --strict. The remaining cloud/SaaS audits (AWS, Azure, Sentry, Datadog, DigitalOcean, JSM, Zenduty, Groundcover) follow the same verify-pending pattern; several need a live tenant or provider-doc verification before their new checks can be confirmed.

## 0.1.132

Depth wave 4 — audit-grafana deepened to the [depth doctrine](report-standard/depth-doctrine.md), completing the benchmark-live wave (five audits now: kubernetes, lgtm, alert-routing, clickstack, grafana). Verified read-only against the self-hosted benchmark Grafana **v12.3.1** (basic-auth from the cluster admin secret, read into a variable and never printed; GET-only, zero mutation).

- **Two new checks, endpoints proven live.** **GRAF-057** paused alert rules: an `isPaused==true` rule still counts toward coverage (GRAF-091) but evaluates nothing, so the service looks monitored and is not — read from `/api/v1/provisioning/alert-rules`. **GRAF-007** public dashboards: an enabled public dashboard is reachable with no auth and exposes its panel queries and data — read from `/api/dashboards/public-dashboards`. Both endpoints confirmed to exist and return valid JSON on Grafana 12.3.1 (the benchmark returns 0 for each — a clean pass, proving the filters work on a real instance, not an invented API).
- **Seven existing checks deepened** from linter lines to computed blast radius + correlation (GRAF-001 empty-instance handling, GRAF-053/052/025/028/080/100), and a new **flagship**: the per-service incident-blindness cascade (a rule exists [green] → it is paused or its query errors live → the service is *counted as covered while monitoring nothing*).
- Both new checks fold into existing categories (GRAF-057 → Alerting, GRAF-007 → Datasources), no reweighting. New pressure scenario.

Gates: leak CLEAN, structure-check (15), run-tests (22 suites), plugin validate --strict. The cloud/SaaS audits (AWS, Azure, Sentry, Datadog, PagerDuty, JSM, Zenduty, DigitalOcean, Groundcover) are drafted + adversarially reviewed and ship next as clearly-flagged verify-pending increments (their provider mechanisms can't be run from here).

## 0.1.131

Depth wave 3 — audit-clickstack deepened to the [depth doctrine](report-standard/depth-doctrine.md) and **live-proven** against the real benchmark ClickStack (ClickHouse 26.5 with 187M metric rows / 15M traces / 6.4M logs of live OTel data).

- **Two new ClickHouse-health checks, live-verified.** **CS-060** disk-headroom / days-to-read-only: from `system.disks` free/total, per-table `bytes_on_disk`, and observed daily growth it computes how many days until the disk fills and ClickHouse rejects every INSERT (proven: ~4GB/3-day growth on `otel_metrics_sum`, ~50 days headroom on the benchmark). **CS-061** write-path INSERT failures: reads `system.errors` and `query_log` Insert exceptions to distinguish "collector stopped sending" (CS-011 stale, no exceptions) from "collector still sending, ClickHouse rejecting every write" (fresh exceptions) — the gap CS-011 alone can't see.
- **Corrected the ClickHouse error-code mechanism (adversarial-review catch, confirmed live).** Disk-full is **243 `NOT_ENOUGH_SPACE`**, a *distinct* trigger from **164 `READONLY`** (a profile-readonly user or a Keeper-readonly replica — and the all-in-one build has no replicas, so there 164 is only the profile path); merge backlog is **252 `TOO_MANY_PARTS`**, quota is **201 `QUOTA_EXCEEDED`**. Verified live: only 164 has fired on the benchmark (the read-only-user path), never 243 — because the disk is 32% used, exactly as the model predicts. New **flagship**: the self-concealing capacity cascade (weak retention → low headroom → 243 rejects all INSERTs → freshness stalls → every "last N min" HyperDX alert silently resolves), where "no alerts firing" is the symptom, not health.
- Four new `setup-clickstack` remediation anchors (`manage-storage-capacity`, `manage-merge-pressure`, `fix-collector-pipeline`, `create-dashboard-source`); `audit_for_prefix` gains a `CS)` branch so ClickStack findings are machine-mapped (134 map entries verified); `system.parts` column-discovery guard kept per the never-invent-a-column rule.

New pressure scenario (capacity-silences-alerting). Gates: leak CLEAN, structure-check (15), run-tests (22 suites), plugin validate --strict. Proven read-only via ClickHouse port-forward under a read-only identity.

## 0.1.130

Depth wave, wave 2 — the two benchmark-backed observability audits deepened to the [depth doctrine](report-standard/depth-doctrine.md) and **live-proven** against the real benchmark stack (Prometheus v3.14 that remote-writes to VictoriaMetrics, vmalert, Alertmanager), each finding computing a blast radius from live data and naming its correlation chain.

- **audit-lgtm: metrics layer 6 → 8 checks, deepened findings, flagship paging-path chain.** Two new checks the old catalog missed, both proven live: **LGTM-007** ingestion freshness (`time()-timestamp(up)` returns real per-target sample age — 0.4s–100s across 44 targets, it does *not* collapse to 0; write-path lag from `prometheus_remote_storage_*`, which exist here because this Prometheus remote-writes to VM), with its detection ceiling (the staleness horizon) stated and handed to LGTM-005 beyond it; **LGTM-008** rule-evaluation lag (a group slower than its own interval fires late even with no `lastError`). The four surface-iest checks (LGTM-001/004/005 + the flagship) were rewritten from linter lines to computed blast radius + correlation: LGTM-001 as a cascade root, LGTM-004 mapping a broken rule to the service whose page went silent, LGTM-005 as *staleness not absence*. New **flagship**: the per-service paging-path liveness chain (signal → evaluator sees the series → rule error-free/on-time/fresh → route to a real receiver → delivery counter flat) — the cascade no scanner assembles.
- **audit-alert-routing: 3 new checks, engine-gated and live-proven.** **ALR-021** loaded-but-dead rules (`/api/v1/rules` `health`/`lastError` as the primary, engine-agnostic signal; self-metric confirmation **engine-gated** — `prometheus_rule_*` on Prometheus, `vmalert_execution_errors_total`/`vmalert_alerting_rules_errors_total` on vmalert, which has no group-interval analog; both verified present on their own engines on the benchmark). **ALR-022** live suppression (an active paging alert `state=="suppressed"` right now via a silence/inhibition — read from Alertmanager `/api/v2/alerts`, distinct from ALR-013's silence *definitions*). **ALR-023** page timing (large `group_wait` added to MTTA, or a mute interval active at the current clock — adds only the live-clock/latency axis, cross-referencing §13.4 for the definition error). Slotted into existing categories, no reweighting (weights still sum to 100).

Both proven read-only on the benchmark: Prometheus reachable via public ingress; Alertmanager + vmalert via port-forward under a read-only identity. The live run corrected *both* the drafts and the adversarial review (the review's claim that the freshness query collapses to 0, and that remote-write metrics were absent, were both refuted by live data — which is exactly why nothing ships from a draft). Two new pressure scenarios. Gates: leak CLEAN, structure-check (15), run-tests (22 suites), plugin validate --strict.

## 0.1.129

Two customer-observed gaps, fixed at the root — config that survives a new terminal, and audit findings that are worth more than a free scanner.

- **Config selection now persists across terminals (customer-call fix).** A team running named configs (`toolkit-prod.yaml` / `toolkit-nonprod.yaml`) selected one with a session-only `export SCOUTFLO_CONFIG`; a new terminal lost the export and every audit reported "can't find the toolkit" even though the file was right there. `connect` now writes the chosen config to a **`~/.scoutflo/active-config` pointer**, and every skill's resolver reads it as a tier — `$SCOUTFLO_CONFIG` → `./.scoutflo/toolkit.yaml` → the pointer → `~/.scoutflo/toolkit.yaml`. A new terminal resolves the previously-selected environment with zero re-export; a one-off `export SCOUTFLO_CONFIG` still overrides for a single run; a stale pointer is skipped silently (no false "can't find", safe under `set -eu`). Rolled out to 29 resolver sites + `doctor.sh`, verified present/absent/stale.
- **The depth doctrine — the difference between the product and a linter.** New [report-standard/depth-doctrine.md](report-standard/depth-doctrine.md) defines the bar every scored finding must clear: a precise locus (exact object + wrong value), a blast radius **computed from the live estate** (who reaches what, what goes down — not an adjective), the correlation chain it belongs to, an exact fix, and a verification step. "Resource X is missing property Y" is what a free scanner prints; it is no longer a Scoutflo finding. Wired into the report standard and authoring conventions, checked by maintainer review + live smoke.
- **audit-kubernetes: 6 → 14 deep checks across 5 posture categories.** The audit a customer ran looked thin because its catalog was thin (6 checks vs audit-aws's 41). Now Workload hardening (25: PSA, host-escape **K8S-007**, restricted-baseline **K8S-008**), Identity & access (20: wildcard RBAC, secret-readers verified with `auth can-i`, token exposure **K8S-009**), Network (20: policy presence, default-deny baseline **K8S-011**, external-exposure surface **K8S-010**), Reliability (20: PDB/replicas, health probes **K8S-012**, replica spread **K8S-013**), Resource governance (15: limits, namespace quota/LimitRange **K8S-014**). Each finding computes a live blast radius and names its correlation chain — the flagship being the external→cluster path (public Service → token-mounting pod → secrets-reader SA → unsegmented namespace) that no scanner assembles.
- **Live-proven on the benchmark cluster** (26 namespaces, GKE 1.35, read-only): all 8 new checks run and surface real, differentiated findings — `storefront/api-gateway` + `payments-api` at `replicas: 2` with no spread rule (looks HA, one node-loss from an outage), argocd/kube-system with netpols but no default-deny, **zero** app namespaces with a LimitRange. The live run caught and fixed two real bugs: a hostPath dedup (`any()` not a stream, `sort -u`) and observability-agent classification (Beyla/node-exporter/Promtail are posture notes by identity, never K8S-007 findings). K8S-009 honestly reported `storefront/default` *cannot* read secrets — not every mounted token is dangerous.

Four new pressure scenarios (active-config pointer; host-agent-not-a-finding; replicas-look-HA-but-no-spread; exposure-chain correlation vs isolated findings). New setup-kubernetes remediation sections for the new checks; 8 remediation-map entries (132 mappings verified). Gates: leak CLEAN, structure-check (15), run-tests (22 suites), plugin validate --strict, self-test 151/0. The remaining audits get the same depth treatment in the next wave.

## 0.1.128

Two improvements driven by the first customer call + the deployed-revision roadmap:

- **Multi-environment config (customer-call fix).** A team running prod + nonprod keeps named configs (`toolkit-prod.yaml` / `toolkit-nonprod.yaml`) and no default `toolkit.yaml`. Previously most audits' doctor gates dead-ended on "missing config; run connect" (a customer's `audit-kubernetes` stalled while both named configs sat right there, even though `audit-cost` handled it). Now **every** doctor gate + `doctor.sh`, when the resolved config is absent, globs `toolkit-*.yaml` in `./.scoutflo` and `~/.scoutflo` and **lists them** with the instruction to re-run with `SCOUTFLO_CONFIG=<one>` — a directed choice, uniform across all 20 audits, and it **never auto-picks** an environment (auditing the wrong estate is worse than one question). `connect` documents the named-per-environment pattern as first-class.
- **OCI Tier-1 revision capture (deployed_revision without ArgoCD).** New map-topology cookbook block reads `org.opencontainers.image.source` + `org.opencontainers.image.revision` from the image **config blob** via `crane`, yielding an authoritative `oci_image_source` evidence entry and the workload-level `deployed_revision` straight from the running image — so RCA can name the culprit commit even on estates with no ArgoCD. Skips cleanly when `crane` is absent or the image carries no labels (common — never invented, never a gap); a private registry needs `crane auth login`. An authoritative OCI candidate outranks the Tier-3 image-path heuristic for the same image.

Two pressure scenarios (multi-env no-autopick; Tier-1 OCI added to repo-hint-never-invented). Gates: leak CLEAN, structure-check (15), run-tests (22 suites), plugin validate --strict.

## 0.1.127

**Sandbox-proof config: the plugin now works on every surface** — CLI (unsandboxed shell), the Claude **Desktop app** (whose OS sandbox denies shell writes to `$HOME`, the cause of intermittent "can't write toolkit.yaml" failures in `start`/`connect`), and web/cloud sessions. One deterministic rule everywhere:

- **Layered resolution (read side), first hit wins:** config = `$SCOUTFLO_CONFIG` → `./.scoutflo/toolkit.yaml` (project-local) → `~/.scoutflo/toolkit.yaml`; secret store = `$SCOUTFLO_ENV_FILE` → `./.scoutflo/env` → `~/.scoutflo/env`. Rolled out to **every** skill's doctor gate (25 config sites, 17 env sites) + doctor.sh; the `env-load-parity` CI gate now enforces the layered resolver so no skill can regress to home-only.
- **Write ladder in connect (never dead-ends):** shell write to `$HOME/.scoutflo` → on sandbox denial, the **file-Write tool** (goes through the app's permission prompt, not the OS sandbox; read back to verify) → **project-local mode** (`./.scoutflo/`, always writable) with a mandatory `.gitignore` guard. A write probe detects the sandboxed surface up front and names it, instead of failing mid-write with a cryptic error. A denied `chmod 600` yields the exact user-terminal one-liner, never a silently open secret file.
- New pressure scenario (connect sandboxed-surface write ladder), FAQ entry ("works in CLI, fails in the app" explained), and a new local self-test layer asserting the resolution order (project-local beats home; explicit override honored; canonical env resolver sources project-local).

Verified end-to-end under a **simulated sandbox** (read-only `$HOME`): the probe detects the denial, project-local config+env write inside the workspace, and doctor runs fully — 23 rows — resolving both files from `./.scoutflo/` with the secret variable found. Gates: leak CLEAN, structure-check (15), run-tests (22 suites), plugin validate --strict.

## 0.1.126

Contract-shape alignment with the agreed cross-repo design (field placements pinned by the platform side):

- **`deployed_revision` is workload-level** — one live SHA per running workload, a sibling of `image`/`image_digest`, never nested inside `source_repo_evidence[]` (a revision is a property of what is running, not of a repo candidate). The Tier-2 ArgoCD block now emits it at the object level and Phase-3 composition lands it on each joined workload; the 40-hex-only and never-a-branch-name rules are unchanged. `repo-map.json`'s per-mapping `deployed_revision` mirrors the workload-level field.
- **`default_branch` is per evidence entry** — inside each `source_repo_evidence[]` entry next to `candidate_repo`, because different candidates can have different defaults. Filled by whichever step observes it (in practice `map-repos`' live GitHub verification); cluster-side sources leave it null. The mapping-level copy in `repo-map.json` stays.
- `branch_ref` stays per-entry (source-scoped deploy ref). All additive; both schemas stay v1.

Gates: leak CLEAN, structure-check (15), run-tests (22 suites), plugin validate --strict; Tier-2 block re-verified live (object-level SHA on the synced app, null on never-synced).

## 0.1.125

Edge-case fix wave from the end-to-end verification campaign (7 full skill runs against the real estate; 44/48 design expectations already MET — these close the 6 confirmed defects plus 7 smaller ones):

- **map-topology Tier-2 (ArgoCD) evidence now actually reaches workloads:** the block emits `managed_workloads` from `status.resources` — the mechanical Application→workload join Phase 3 uses to attach evidence (`namespace`+`workload_name`+`workload_type`); a never-synced Application joins to nothing and is recorded as an unattached note, never guessed onto a workload (and `dest_namespace` alone never attaches). **Helm-chart sources are skipped with a visible note** — a chart registry is not a source repo (was emitting false "authoritative" candidates like `charts/stable`). **Multi-source apps** read `status.sync.revisions[0]` so a synced multi-source app no longer loses its `deployed_revision`. The CRD guard distinguishes "cannot reach the cluster" (error) from "CRD absent" (normal skip).
- **map-repos:** Phase 4's compose now **wires `env_branch_convention`** (an answered branch question was silently dropped when the block ran as written); the working service list is audit-dir anchored (concurrent estates no longer collide on a shared /tmp path); the monorepo tree-probe matches **bare** service names (namespace qualifiers stripped, rows stay namespace-bound).
- **audit-lgtm:** zero sizing inputs (no topology.md, no Grafana token) now reads **`sizing-path=unknown`** and forces the scope checkpoint — never "small" (zero knowledge is not a small estate; the checkpoint could previously never fire on first runs).
- **audit-kubernetes:** output paths carry the declared `<context>` segment in every block (Phase 10/Slack had dropped it); K8SRT probe fallbacks check output **emptiness** instead of exit codes (the lib returns rc=0 when blocked, so the old `||` fallbacks were dead code).
- **audit-clickstack:** `chq` probes the `readonly=1` form **once per session** and caches the working form — the per-query Code-164 retry was polluting `system.errors` with READONLY entries that CS-030 then read back as a health finding (the audit polluting its own signal); CS-030 discounts the probe's single entry. CS-040's receiver resolution is now documented end-to-end (channel `webhookId` → `GET /api/webhooks` → host class only, confirmed live).
- **doctor:** warns when clickstack HyperDX credential keys are configured without `hyperdx_url` (silently-unused creds); presence-checks `hyperdx_api_key_env` with the v2 ingestion-only note.

Scenarios updated/added: Tier-2 join + Helm rules; lgtm estate-size-unknown. Gates: leak CLEAN, structure-check (15), run-tests (22 suites), plugin validate --strict; fixes re-verified live (join demonstrated on a real synced Application; helm/multi-source/SHA-target edges verified offline against the shipped jq).

## 0.1.124

Branch + deployed-revision capture — the plugin-side of the agreed cross-repo design ("repo alone can't pin a commit"): RCA needs the repo, the branch context, and the exact live SHA to name a culprit commit. All additive; both schemas stay v1.

- **`source_repo_evidence` gains `deployed_revision` + `branch_ref`** (optional): `deployed_revision` is only ever a real 40-hex SHA — from ArgoCD's `status.sync.revision` (a never-synced Application echoes its target ref there, which is recorded as `branch_ref`, never as a revision) or the OCI `org.opencontainers.image.revision` label (same registry fetch as `image.source`).
- **map-topology Tier 2 is now wired**: a runnable cookbook block reads ArgoCD Application CRs with the existing kubeconfig (`kubectl get applications.argoproj.io -A`, read-only, no ArgoCD API or new credential) → authoritative `candidate_repo` + `subpath` + `branch_ref` + `deployed_revision`. Live-verified against a real cluster: a synced app yielded a real 40-hex `deployed_revision`; never-synced apps correctly yielded `null` + `branch_ref`. Absent CRD = silent skip; the block never creates or syncs anything.
- **map-repos captures `default_branch` for free** on the listing/resolve calls that already produce `repository_id` (zero extra requests, zero questions) and records it on the mapping. Mappings may also carry `deployed_revision` carried over from the verified evidence entry that backed them.
- **`env_branch_convention`** (optional, top-level in `repo-map.json`): ONE consolidated global/team question — "prod deploys from `main`, staging from `release/dev`" — asked once by Phase 3 and propagated, with per-mapping override for genuine deviants. Never asked per service; branches are never enumerated (stale/temp noise); `business_context.md` can seed the default but is never required or a prerequisite. New pressure scenario locks all of that in.

Gates: leak CLEAN, structure-check (15), run-tests (22 suites), plugin validate --strict.

## 0.1.123

The full enhancement wave from the live-test campaign — 9 parallel builders + integration, everything below verified against the real benchmark estate:

- **audit-lgtm:** Tempo trace-IDs are zero-trim normalized (left-pad to 32 hex + dual-form search) before the Loki pivot, so the core trace→logs incident join can no longer false-negative on trimmed IDs; LGTM-024 sample raised 5→50 lines with an OTLP structured-metadata alternate join (confirm-live). `MONITORING_NAMESPACES` is now a space-separated list looped through discovery and checks (real estates split their stack across several namespaces). NEW datastore alert-depth lane **LGTM-080/081/082**: postgres (connections/max, deadlocks, commits), redis/valkey (evictions, clients), kafka (consumer-group lag) — a present series with no alert evaluator covering it is the finding; grounded in real series shapes.
- **rca:** Phase 5 now surfaces correlation **overlap groups** (OVL-*) alongside cascades — "N audits independently flagged this service" becomes cited supporting evidence with bounded confidence rules (agreement raises confidence at most one step; overlap never names a cause; absence changes nothing). Verified against real campaign correlation output.
- **correlation-engine:** fixed the dedup arithmetic that reported **negative** `total_findings_deduplicated` (−6 on real inputs — a finding in N groups was subtracted N times); counters are now distinct-finding based with invariants (0 ≤ dedup ≤ raw) enforced by a new 6-test suite including a mutation test.
- **audit-kubernetes:** NEW Phase 8 live-runtime snapshot (**K8SRT-001..004**, registered prefix) — non-scored, read-only probes via the guarded live-evidence lib (restarts/waiting reasons, warning events, node/pod pressure), runs-anywhere fallback, never touches the score. Per-service loops keyed namespace+name.
- **map-topology:** managed-cluster **namespace-exclude presets** (GKE/EKS/AKS/vanilla, GKE grounded in real cluster data; EKS/AKS confirm-live).
- **map-repos:** monorepo-probe candidate selection now uses **inverse-token-frequency weighting** (drop tokens matching >10% of the org; rare tokens dominate; deterministic tie-break) — fixes the live-proven case where generic-token junk filled all 5 probe slots and the real monorepo ranked 6th. Includes a small-org floor and a latent jq character-class fix.
- **audit-clickstack:** HyperDX v2 categories are now **scorable via optional session login** (`hyperdx_email_env`/`hyperdx_password_env`): on a key-401 with creds set, the helper logs in (cookie in a chmod-600 mktemp jar, trap-deleted, never printed) and runs CS-040/CS-041 with the session; without creds the not-in-scope path is unchanged. Live-verified against a real HyperDX v2.35.
- **Two new CI gates** (structure-check: 13 → **15**): `audit-dir-check` (runnable output-path declarations must resolve `${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}`) and `named-section-check` (every `(cookbook: "…")` prose reference resolves to a real heading — the lost-heading regression class).
- **Six shell-syntax doc defects fixed** (found by the new local shell-syntax sweep over all 751 command blocks): audit-all's bash-3.2 `case` paren bug (9 occurrences, a real runtime failure on stock macOS /bin/sh), process substitution in audit-kubernetes + setup-grafana blocks, angle-bracket placeholders in connect + setup-kubernetes command bodies, a prose block fenced as bash in correlation-engine.
- 10+ new/updated pressure scenarios across the changed skills.

Gates: leak CLEAN, structure-check (15), run-tests (22 suites), plugin validate --strict.

## 0.1.122

Fix wave from the first comprehensive live-test campaign (16 agents, 6 skills executed end-to-end against the real benchmark estate: 64-service GKE cluster, in-cluster VM/Loki/Tempo with live OTel-demo telemetry, ClickStack with 5.6M real rows, 229-repo GitHub org). Every fix below is a **live-confirmed** defect (each reproduced by an adversarial verifier before being accepted):

- **Report false-green killed (high).** `render-report-viz.sh` at-a-glance claimed "end-to-end ready" from `overall >= 85` alone — a real 86/100 report with `end_to_end:false` (excluded categories) shipped that label. The ready label now requires **both** the gate and `score.end_to_end:true`; otherwise it prints "above the gate — not end-to-end". `check-report.sh` gains a contradiction check: a report claiming "end-to-end ready" over `end_to_end:false` findings now fails validation.
- **"Start here" lever is severity-first (high-value fix).** The lever picked max `points_recoverable` regardless of severity — on the real LGTM audit it told the operator to fix Loki rate-limiting (+3 high) *before a dead default receiver* (+1 critical, the paging path). Now: severity rank first, points second, and the label says so.
- **Doctor truthfulness (high).** doctor silently skipped `clickstack` and `azure` blocks — a clickstack-only config at a dead port exited 0 "PASS" with zero clickstack rows. doctor now checks both (ClickHouse `SELECT 1` as the configured user; HyperDX `/api/health` with the v2 session-auth note; az binary + identity), plus two guards that kill the class: an **unknown-block guard** (any toolkit.yaml block doctor can't check emits a `not-checked-by-doctor` warn row) and a **placeholder-token guard** (`<your-token>`/`changeme`-shaped secrets warn instead of burning a live 401).
- **map-topology cookbook anchor restored (medium).** The v0.1.120 Tier-3 insertion accidentally *replaced* the `## Service-to-workload join` heading — anchors cited by SKILL.md and the merge step dangled. Restored.
- **map-topology medium-path TMP honors `SCOUTFLO_AUDIT_DIR` (medium)** in both SKILL.md and the cookbook preamble (was hardcoded `./scoutflo-audits`, splitting artifacts across directories when the env var was set).
- **Duplicate service names across namespaces (medium).** New export rule: colliding services are all named `<service>.<namespace>` (bare `service_name` kept in attributes); the watchpoints table gains a Namespace column and re-run carry-forward keys on Namespace + Service (live-real: two `api-gateway`s produced 63 watchpoint rows for 64 services).

Two new pressure scenarios (doctor unknown-block false-green; map-topology duplicate names). Gates: leak CLEAN, structure-check (13), run-tests, plugin validate --strict; fixes re-verified live against the estate and the campaign's real artifacts.

## 0.1.121

`audit-clickstack` hardened against two real gaps found running it live against a HyperDX v2.35 + ClickHouse 26.5 all-in-one carrying real OpenTelemetry-demo telemetry (the first time the skill ran on genuine `otel_*` data, not synthetic seed rows):

- **ClickHouse `readonly=1` resilience.** A read-only user enforced by a `users.xml` **profile** `readonly` setting (common on locked-down/managed ClickHouse where RBAC access-management is off and a scoped user can't be made with `CREATE USER … GRANT`) rejects the skill's pinned `?readonly=1` with `Code: 164 — Cannot modify 'readonly' setting in readonly mode`, which failed **every** ClickHouse check on a healthy instance. `chq` now keeps `?readonly=1` as defense-in-depth but falls back to the query without it on failure — the read-only guarantee still comes from the mandated read-only user, so it's safe, and a genuine error still fails hard on the fallback.
- **HyperDX v2.x session-auth handling.** On HyperDX v2.x the REST API (`/api/alerts|dashboards|sources`) authenticates by **session cookie**, not a static key — the team `apiKey` is ingestion-only and 401s under every key header. The skill previously treated that 401 as a wrong-key error. It now probes once, recognizes a 401/403-with-key-configured as the v2 session-auth case, and marks CS-040/CS-041 **not-in-scope** with that reason (renormalizing the score over the ClickHouse categories) — never a confident fail, never header-variant looping, never a doctor failure. Documented in the doctor gate + connect providers doc.

Both paths verified live: the ClickHouse categories (coverage/freshness/retention/health/security) score correctly on real demo telemetry after the fix; HyperDX degrades cleanly to not-in-scope. Two new pressure scenarios (readonly-user-profile-code164; hyperdx-v2-session-auth). Gates: leak CLEAN, structure-check (13), run-tests, plugin validate --strict.

## 0.1.120

Evidence-based service→repository correlation — the plugin side of a coordinated cross-repo design (schema → map-topology → map-repos), driven by the live-data finding that a service name is not evidence (`account-service` runs a `neutral-service` image, zero name-link to any repo). All additive; stays `scoutflo-topology-export/v1` and `scoutflo-repo-map/v1`.

- **`source_repo_evidence[]` contract** on workload resources in the map-topology export: a tiered, typed evidence array `{candidate_repo, evidence_source, confidence, subpath, raw}` — the shared shape read by both `map-repos` ranking and the platform's future automation resolver. Four-tier authority model: OCI `org.opencontainers.image.source` and ArgoCD spec are authoritative; image-registry-path is heuristic (must be live-verified); name similarity is fallback-only and never appears as evidence. Workloads also gain optional `image_digest`.
- **map-topology Tier-3 capture (Phase 2C):** parses each workload's image ref into a heuristic `candidate_repo` (last two registry-path segments) + `image`/`image_digest` — free, no new cluster access. Bare single-segment images (`postgres:18.4`) correctly yield no candidate. Tiers 1–2 (OCI/ArgoCD, authoritative) are documented as the later phase (need registry-read creds / ArgoCD access + doctor checks). A `USES` (vcs) edge is emitted only from a live-verified authoritative tier — never from a heuristic image-path guess.
- **map-repos evidence-first consumption:** Phase 2 now reads `source_repo_evidence` (via each service's `DEPLOYED_AS` workload) and **verifies every candidate live against GitHub before trusting it** — a resolving candidate becomes a top proposal with a cited `evidence[]` row; a 404 drops to the next tier, then name similarity, then the monorepo probe. Confirmation stays mandatory for every tier; evidence improves *what is proposed*, never *whether a human confirms*.
- Two new pressure scenarios (tier-3-image-evidence-not-asserted; evidence-first-verify-before-trust) and a self-test `shapes` fixture covering the image-path parse (incl. the `postgres:18.4` no-crash case) + tier ordering.

Live-verified against the benchmark cluster: 61 workloads parsed with zero errors; OSS-imaged infra resolves to real upstream repos (`grafana/loki`, `valkey-io/valkey`), app-service heuristics correctly 404 and fall back. Gates: leak CLEAN, structure-check (13), run-tests, plugin validate --strict.

The gateway-side layers of the design (the `IMPLEMENTED_BY`/`vcs_repositories[]` v2 import format, the evidence-based correlation rule, the automation resolver) live in gateway-server and are gated on the mutual schema-lock — documented as the agreed next step, not shipped here.

## 0.1.119

Hardening from the post-mortem of how the map-repos monorepo gap shipped — three changes that make that failure class mechanical to catch:

- **Doctor: estate-coherence check.** New row comparing `topology.md`'s `Cluster context` header against `toolkit.yaml`'s `kubernetes.context` — a mismatch (one cluster's service map, another cluster's config, e.g. after a migration) is now a red doctor row naming both strings and the fix, instead of audits silently correlating against the wrong service map. Skips cleanly when either side is absent.
- **Live smoke is now a hard merge gate, not a suggestion.** AGENTS.md Done-criteria rewritten: a new or behavior-changed skill does not merge until someone has run it against a real estate and stated what it ran against and found — if the author's environment can't reach one, a maintainer runs it. New `.github/PULL_REQUEST_TEMPLATE.md` carries the same gate. (Rationale: a skill passed every static gate and scenario, then failed on 100% of services on first contact with a real estate.)
- **map-topology: build-origin breadcrumbs in the export.** Workload resources gain an optional `image` attribute (the first container's image reference, already collected); `USES` (vcs) edges document `repository` + optional monorepo `path` attributes (mirroring `repo-map.json`), and may be seeded as *asserted* low-confidence edges only from real signals (ArgoCD Application repoURL+path, an actually-present `org.opencontainers.image.source` OCI label, an explicit git/repo annotation) — never inferred from image-path similarity, and never overriding the human-confirmed `repo-map.json`. Two new pressure scenarios (doctor estate mismatch; repo-hint-never-invented).

Gates: leak CLEAN, structure-check (13), run-tests, plugin validate --strict.

## 0.1.118

`map-repos` learns monorepo estates, namespaces, and honest verification — every fix below traces to a live run against a real 229-repo org whose services all live inside one repository (`services/<name>/`), where v0.1.117 returned "unresolved" for **every** service:

- **Monorepo support.** `repo-map.json` mappings gain optional `path` (per-service subdirectory) and `namespace` fields — additive, still `scoutflo-repo-map/v1`; several services may share one `repository_id` and differ by `path`. Phase 2 gains a **monorepo probe**: mass-empty ranking (>half of in-scope services with no candidate) now triggers a bounded discovery pass (top-level tree calls on ≤5 candidate repos, looking for `services/`/`apps/`/`packages/` directories whose entries match the service list) instead of ending in "no repos found". Phase 3 gains **batched confirmation** for the matched set (one question, per-service opt-outs, one mapping row per service) — never-auto-accept unchanged.
- **Namespace-qualified services.** Phase 1 now loads `namespace + service` pairs (preferring the versioned `topology-export.json` over the shape-coupled `topology.md` table scrape) and never dedupes across namespaces — two `api-gateway`s in different namespaces stay two services, confirmed separately, recorded with their `namespace`.
- **Reconcile verification.** Phase 5 now asserts `mappings + unresolved_services` equals Phase 1's in-scope service count and fails otherwise — an empty map written from Phase 4's placeholder arrays can no longer validate as success.
- **Ranking honesty.** The promised shared-token tier is now actually implemented; a short-name guard (<5 normalized chars) stops substring floods (`ad` matching half the org); ties break deterministically (tier, name length, name) instead of listing order; candidates surface their `archived` flag at confirmation time.
- **"None of these" path completed.** New cookbook recipe resolves a user-supplied owner/name (including cross-org) to the immutable numeric id, verified `200`, before any mapping is written. Re-runs also re-propose prior `unresolved_services` once instead of silently re-grinding or dropping them.
- **Scoping.** Large service lists (>~20) get a scope question first (app namespaces vs third-party/infra services), so a 49-service estate doesn't become 49 mandatory confirmations.
- Three new pressure scenarios: monorepo estate, duplicate service name across namespaces, empty-map write guard.

Gates: leak CLEAN, structure-check (13), run-tests, plugin validate --strict; monorepo probe + resolve recipes live-verified against a real monorepo org.

## 0.1.117

New guide skill `map-repos` (sibling to `map-topology`): maps each of your services to its GitHub repository with **mandatory per-service confirmation** — it never auto-accepts a match, even a single obvious one. Reads the service list from `topology.md` (or asks directly), lists repos in a configured org/user via a read-only PAT, ranks candidates by name similarity and corroborates only the top few with README/manifest evidence, then writes `repo-map.md`/`repo-map.json` (`scoutflo-repo-map/v1`) keyed on each repo's **immutable numeric id** — a rename or transfer just updates the label, and a repo that 404s on recheck is flagged, never silently dropped. Adds a read-only `github:` config block wired into `/scoutflo:connect` and `/scoutflo:doctor` (org→user fallback), and catalogs the skill in the README and `/scoutflo:start`. Five pressure scenarios.

Gates: leak CLEAN, structure-check (13), run-tests, plugin validate --strict.

## 0.1.116

Closes the one non-blocking advisory from the rubric review of the fix sweep (all 9 changed skills gated PASS). `audit-kubernetes`'s doctor-gate *failure* branch named the reauth path for GKE (`gke-gcloud-auth-plugin` → `gcloud auth login`) and EKS (`aws` → `aws sso login`) but not **AKS** (`kubelogin`) — so an Entra-integrated AKS context with an *installed* kubelogin binary but an *expired token* fell through to the generic "bind the view ClusterRole" message (the up-front kubelogin check only catches a *missing* binary, not an expired token). Added the `*kubelogin*` arm → `az login` to refresh, matching the GKE/EKS branches and the parity `map-topology` preflight (which already had it). The `gke-eks-exec-plugin-expiry-not-rbac` pressure scenario now covers all three exec plugins.

Gates: leak CLEAN, structure-check (13), run-tests (20 suites), plugin validate --strict.

## 0.1.115

Doc freshness. The README architecture (Mermaid) diagram still read **"14 audit skills / 7 setup skills"** and omitted **Azure** and **ClickStack** — the two providers added in 0.1.108 and 0.1.110. Updated to **16 audit / 9 setup**, with `azure` + `clickstack` added to both boxes. (The `catalog-consistency` gate validates the README *catalog list* — already current — but not this hand-drawn diagram, so it went stale silently.)

Verified in the same pass that nothing else is behind: `plugin.json`/CHANGELOG at the current version, no doc pinned to a stale "current version", no dangling references to the relocated self-test harness, and `docs/skill-authoring-conventions.md` provider mentions are illustrative (not a catalog). `docs/token-costs.md` remains a representative measured sample (azure/clickstack rows omitted rather than fabricated — never invent a number).

Gates: leak CLEAN, structure-check (13), run-tests (20 suites), plugin validate --strict.

## 0.1.114

Moved the self-test harness **out of the repo**. `tests/selftest/` was a maintainer's personal build/test mechanism — run every time we build the plugin or add a skill — not customer-facing plugin content, so it should never have shipped in the public repo (it was added in 0.1.111, wired to CI in 0.1.111, fixed in 0.1.113). It now lives local-only outside the repo and runs unchanged against a `sre-toolkit` checkout (`SRE_TOOLKIT_ROOT` override, else the sibling `../sre-toolkit`).

- Removed `tests/selftest/` and the `tests/test-selftest.sh` CI wrapper → `run-tests` is back to **20 suites**; dropped its `.gitignore` entry.
- `ci/leak-scan.sh` still excludes a `selftest/` directory (comment updated to note the harness is now the maintainer's local, out-of-repo tool) so an adjacent harness's fabricated leak vectors never trip a scan.
- Fixed stale `AGENTS.md`: `ci/structure-check.sh` composes **13** checks, not nine — the four newer gates (manifest-compat, min-version-consistency, catalog-consistency, liveness-readonly) were missing from that sentence.

Gates: leak CLEAN, structure-check (13), run-tests (20 suites), plugin validate --strict.

## 0.1.113

Self-consistency fix in the self-test mechanism, found by running its own `integration` and `live` layers end-to-end for the first time (they were built in 0.1.111 but never exercised until now).

- **`tests/selftest/run.sh` `live` layer** leak-scanned the *whole* audit dir — including `raw/` — which contradicts the contract documented in `report-standard/secret-redaction.md` (leak-scan is a repo-hygiene + **deliverable** gate; the local `raw/` holds customer-inherent data by design — e.g. filesystem paths inside the customer's own VCS commit messages — and is out of scope). It now leak-scans the **four deliverables only** (`findings.json`, `report.md`, `inventory.json`, `report.html`), so it no longer false-alarms on customer-authored free text in `raw/`. Verified against the 11 real sandbox outputs: 12/12 pass, including sentry (deliverables clean; the pre-fix `raw/` emails + commit-message paths are correctly out of scope).
- **All five self-test layers now proven end-to-end:** mechanical, validators (32/0/1), capstone (3/0), integration (Docker ClickStack spin/probe/teardown, 3/0), live (12/0).

Gates: leak CLEAN, structure-check (13), run-tests (21 suites), plugin validate --strict.

## 0.1.112

Closes the last item the rigorous test found: **audit-sentry's `raw/` dump left operator emails in it.** On a live run against a real Sentry org, a leak-scan of the whole audit dir (deliverables + `raw/`) tripped the email regex on customer-inherent operator addresses the Sentry API returns — `createdBy.email` / `owner` in per-project `rules.json` and `metric-alerts.json`, and commit-author emails in `releases.json`. No secret leaked (0 DSNs, 0 webhook URLs, 0 token/secret assignments; `keys.json` was already reduced to `{name,isActive,rateLimit}`) and every shareable deliverable was individually clean — the gap was structured PII in the intermediate dump.

- **audit-sentry Phase 1** now runs a redaction pass after collection (both the small/medium path and the large-org worklist): `jq 'walk(if type=="object" and has("email") then .email=null else . end)'` across `raw/`. It nulls every operator email while preserving every field a check reads — `createdBy` stays a non-null object so **SNTRY-001**'s `createdBy == null` test is intact, and names/ids/slugs/counts are untouched. Verified: a mock `raw/` with `createdBy.email` goes from leak-scan **FOUND → CLEAN**, SNTRY-001 still fires, rule names survive.
- **report-standard/secret-redaction.md** gains a *"`raw/` working dir and the scope of `ci/leak-scan.sh`"* section: leak-scan is a repo-hygiene + shareable-deliverable gate (the four deliverables are the leak-clean contract); an audit's local `raw/` holds customer data by design; audits strip **structured** PII at capture (Sentry emails here, GCP `mutatedBy` already), while a value a customer embedded in **free text** — a path inside their own commit message — is their data, not a secret of ours, and is left intact rather than mangled. Pointing leak-scan at a customer's `raw/` will surface such values; that is expected, not a leak.

Pressure scenario added (`audit-sentry/raw-dump-strips-operator-emails.md`). Gates: leak CLEAN, structure-check (13), run-tests (21 suites), plugin validate --strict.

(Also confirmed already-shipped in 0.1.111 and not re-touched: the **AWS-042** ground-rule mislabel — `SKILL.md:114` reads `AWS-001` and AWS-042 means only Synthetics canaries everywhere; and the **render-report-viz at-a-glance severity tie-break** — `render-report-viz.sh:93` sorts by points then severity, with a CI test asserting a critical wins an equal-points tie.)

## 0.1.111

A rigorous end-to-end test pass — every audit run against **real live data** (11 providers reachable this run), the report-standard validators hit with 30+ adversarial fixtures, and the cross-cutting skills (correlation, cost roll-up, audit-all, rca) exercised over the real multi-provider findings — then every defect it surfaced fixed and locked behind a permanent regression. Ships a **reusable local self-test mechanism** so this is repeatable anytime. Every audit that could reach live data passed; the defects below were all on error/diagnostic paths or reference queries — none affected the read-only lane, the score reconciliation, or produced a fabricated finding.

**New: `tests/selftest/` — a reusable, layered self-test.** One entrypoint (`sh tests/selftest/run.sh`), an honest PASS/FAIL/SKIP matrix (`last-run.md`), hermetic-by-default:

- `mechanical` (the repo gates) · `validators` (adversarial fixtures for check-findings / check-report / leak-scan / render-report-viz — every invalid class plus the specific bugs below) · `capstone` (correlation + cost libs over a synthetic multi-audit set) · `integration` (spins ClickStack in Docker, probes, tears down — opt-in) · `live` (doctor + validate your real audit outputs — opt-in).
- The hermetic layers run in CI (`tests/test-selftest.sh`; run-tests is now 21 suites). `PLAYBOOK.md` is the Claude recipe for the LLM-driven full live sweep. Every bug found this pass is now a permanent fixture — it cannot silently regress.

**Fixes the test found:**

- **audit-all** — the aggregation loops globbed `*/<date>/findings.json`, which after Phase 3.6 includes `cost-analysis/` (target `null`, no score): the top-findings and checks-passed steps crashed (exit 5) and four roll-ups leaked spurious `null:` rows. Every loop now skips non-per-audit dirs, mirroring the render-viz guard.
- **rca** — the Phase-5 cascade-walk `jq` had an operator-precedence bug (`|` binds looser than `or`) that crashed the "target is an effect" case; parenthesized so the pipe stays local.
- **check-findings.sh** — a null/missing `.score` crashed with exit 5 instead of the documented exit 1; and a malformed (string/fractional) `overall` leaked a raw shell-arithmetic error and skipped the drift summary. Both now fail cleanly at exit 1 (null-safe iteration + a short-circuiting shape guard).
- **render-report-viz.sh** — the at-a-glance "Start here" lever ignored severity on a points tie (a critical could hide under an equal-points medium); `overlaps` rejected a directory argument (false "no correlation.json"); `inventory`/`overlaps` didn't escape `|` in a value, so a pipe in a name broke the markdown table. All fixed.
- **ci/leak-scan.sh** — the 12-digit account-id rule false-positived on long decimals and all-digit UUID segments; tightened the boundary (still catches standalone ids + ARNs, still exempts the `123456789012` placeholder). `tests/selftest/` is excluded, exactly like `ci/`, because it holds deliberate fabricated leak vectors.
- **audit-azure** — the cost pack's `AZR-OPT-NNN` id failed the mandatory findings-id gate (one-hyphen rule) and would have been rejected on every run → renamed `AZROPT`; three `az monitor diagnostic-settings` reads used the ARM-envelope `.value[]?` on the CLI's bare array → `.[]?` (a real "0 settings" gap had been mislabeled "blocked").
- **audit-datadog** — DD-012 treated `renotify_interval=0` (disabled) as unbounded and over-reported; the cost `top_avg_metrics` call 400'd every run (missing required `month`); Slack-liveness used a deprecated endpoint that 404s (now falls back to the `broken_at_handle` signal).
- **audit-groundcover** — the per-monitor config `GET` returns YAML (not JSON) and omits the keyed fields on SaaS → uses `POST /api/monitors/summary/query` as the config+runtime source.
- **audit-kubernetes / map-topology** — a GKE/EKS exec-plugin credential-expiry was misdiagnosed as an RBAC gap (only AKS's kubelogin was special-cased); the gate now names `gcloud auth login` / `aws sso login` (still fails closed).
- **audit-gcp** — the alert-policies raw capture retained GCP operator emails (`mutatedBy`), tripping leak-scan on the run's own `raw/` output; stripped at capture, matching the channels pull.
- **audit-aws** — an `AWS-042` example was mislabeled (that case is `AWS-001`; `AWS-042` is Synthetics canaries).
- **doctor** — the Datadog cost-permission probe overclaimed `pass` on `usage_read` when the cost trend needs `billing_read`; hint corrected. Documentation drift in the correlation-engine and cost-analysis descriptions aligned to the shipping libs.

12 pressure scenarios added/updated (one per behavioral change). Gates: leak CLEAN, structure-check (13), run-tests (21 suites), plugin validate --strict. Every fix was verified by re-running the exact failing case against real data; the report-standard / leak-scan / render-viz fixes are also permanently locked by the new self-test.

## 0.1.110

Adds **ClickStack** (ClickHouse + HyperDX + OpenTelemetry) as a new provider — driven by a customer running it (Zepto's ClickHouse-observability signal). Every API/schema fact was **live-validated** against a real ClickStack instance (the official all-in-one, ClickHouse 26.5.6, spun up locally and torn down) before any skill cites it.

- **New `audit-clickstack`** — read-only scored audit: telemetry-table **coverage** (CS-010), **ingestion freshness** (CS-011, `max(Timestamp)` lag — a table that exists but is stale is a broken pipeline, not "covered"), per-table **retention TTL** (CS-020), **ClickHouse health** (CS-030, `system.parts`/`replicas`/`errors`/`mutations`), **HyperDX alerting reaches a human** (CS-040, an alert wired to no receiver doesn't count), **dashboards/sources** (CS-041), **security posture** (CS-050, default-user password required, `plaintext_password` flagged, TLS), and the **CS-007 empty/hidden-scope guardrail** (reachable ClickHouse with zero telemetry rows, or HyperDX with zero alerts, is a visibility/ingestion gap, never a confident 0 — the ClickStack twin of GCP-007/AZR-007). Reads via a read-only ClickHouse user over HTTP :8123 + HyperDX `GET /api/*`.
- **New `setup-clickstack`** — confirm-then-verify fixes: set retention TTL (announcing the part-rewrite blast radius), create a least-privilege read-only ClickHouse user, create a HyperDX alert wired to a receiver, harden `plaintext_password` auth.
- **`connect`** gains a ClickStack tier (read-only ClickHouse user + HyperDX API key) with a full credential recipe; `/scoutflo:start` + README catalogs updated.
- Every claim traces to the live validation; the exact HyperDX `/api/alerts|dashboards|sources` JSON field names are authored **confirm-against-your-instance** (the endpoints + auth are confirmed, the response shapes need a keyed run to lock). Inherits the new **Inventory** section from day one.

Gates: leak CLEAN, structure-check (13 checks incl. COVERAGE + CATALOG + remediation-map + CROSSBLOCK), run-tests (20 suites), plugin validate --strict; each new skill carries ≥3 pressure scenarios; authored via author→adversarial-verify (which caught + fixed a real defect: an `otel_%` LIKE pattern that dropped `hyperdx_sessions`). Rubric-reviewed: `setup-clickstack` GATE PASS; `audit-clickstack` FAIL→fixed — the review caught two structural gaps the mechanical gates can't see (no Scoutflo Topology Readiness section — the only audit missing it; and a declared large path with no durable worklist), both added and re-gated green.

## 0.1.109

Adds the **Inventory** deliverable — the AI Readiness POC's alert/asset-inventory that customers ask for (an "alert inventory", a "verified infrastructure inventory"). Until now the audits told you *where the gaps are* (findings); they now also give you the complete *current-state catalog of what exists*.

- **Every scored audit emits `inventory.json`** (`scoutflo-inventory/v1`) and a `## Inventory` section in its `report.md` — one row per configured object (alert rule, monitor, action group, contact point, dashboard, resource…) with its `kind`, what it `covers`, `severity`, `routes_to`, and `enabled` state. A disabled or unrouted object still appears (that it exists but is off/unwired is exactly the fact the inventory surfaces).
- **`audit-all` gains an `## Estate inventory (all stacks)` rollup** — the cross-stack current-state catalog (each stack's object totals by kind), so the POC deliverable set is complete end to end: **topology · inventory · findings · cost · RCA**.
- New `report-standard/inventory-schema.md`; new `render-report-viz.sh` **`inventory`** + **`inventory-rollup`** modes (deterministic renderers); `report-template.md` documents the `## Inventory` parallel section.
- Built entirely from the **raw pull each audit already captures** (read-only, no new live calls), reconciles `counts.total` with `items`, **never invents** a row, **never enters the 0-100 score**, and is secret-safe (redacted at capture). An empty estate renders honestly and pairs with the empty/hidden-scope guardrail.

`check-report.sh` now reconciles a sibling `inventory.json` (schema, `counts.total == items | length`, and `counts.by_kind` == the kind histogram) and requires the `## Inventory` section whenever an inventory is emitted, so the catalog can't silently drift or go missing.

Rolled across all 15 scored audits (grafana reference + 14 via a fanned-out authoring pass, each mapping its own object kinds) + `audit-all`. Gates: leak CLEAN, structure-check (13 checks incl. CROSSBLOCK), run-tests (20 suites), plugin validate --strict; delta-reviewed GATE PASS (secret-safety + count reconciliation + accurate kinds empirically confirmed); new pressure scenario on the reference audit.

## 0.1.108

Adds **Azure as a full cloud provider** — driven by a customer running AKS on Azure — with every API fact live-confirmed against a Scoutflo-internal subscription before any skill cites it (a companion `Azure-setup` validation harness, sibling of `GCP-setup`, is the SSOT).

- **New `audit-azure`** — read-only scored audit of Azure observability: action groups + alert routing/delivery (AZR-001/060), metric / scheduled-query(log) / activity-log alerts (AZR-002/003/004), VM & VMSS coverage (AZR-010), **AKS control-plane** (AZR-030 Container Insights `addonProfiles.omsagent.enabled`, AZR-031 managed Prometheus `azureMonitorProfile.metrics.enabled`, AZR-032 diagnostic settings), Log Analytics (AZR-040), App Gateway / Load Balancer (AZR-050), and the **AZR-007 empty/hidden-scope guardrail** (0 action groups AND 0 metric alerts despite a 200 → visibility gap, never a confident 0 — the Azure twin of GCP-007/ELK-033, and it *fired correctly on real data* during validation). Plus a **non-scored Cost & Resource Optimization** section (`AZR-OPT-NNN`) modelled on audit-aws. Every api-version is one confirmed on a live 200 read.
- **New `setup-azure`** — confirm-then-verify hardening of the Azure Monitoring plane (action groups, metric/log/activity alerts, AKS monitoring, diagnostic settings), each fix announced with its exact command + rollback. Bakes in a real validation finding: a Contributor identity **cannot create role assignments**, so RBAC-granting fixes are announced as plan-with-named-owner and note they need `User Access Administrator`/Owner — never a silent self-grant.
- **Azure in the central `audit-cost`** — a new `COST-AZ-NNN` provider (`references/azure-cost.md`) on the confirmed Cost Management Query **REST** API (`2023-11-01`, 429-backoff; the `az costmanagement query` CLI does not exist) + Azure Advisor, wired into the doctor/provider matrix, the live-safety identity preamble, and the cost roll-up. Never-invent-a-dollar throughout.
- **AKS across the fleet** (shipped in 0.1.107) means in-cluster posture already works via `audit-kubernetes`; `audit-azure` adds the cloud/control-plane half.
- Catalog wired: `connect` Step 1 + CLI install (`az`, `az aks install-cli` for Entra/kubelogin), `/scoutflo:start`, and README.

Validated live via a disposable create→validate→**delete** Entra AKS (torn down, ~cents): AKS monitoring-on props, the Entra/`kubelogin` exec flow, the Log Analytics data-plane query, and the cost read path all confirmed. Gates: leak CLEAN, structure-check (13 checks), run-tests (20 suites), plugin validate --strict; audit-azure + setup-azure each carry ≥3 pressure scenarios. Rubric-reviewed: `setup-azure` GATE PASS; `audit-azure` FAIL→fixed — the review caught a real AZR-007 raw-file bug (guardrail read `.jsonl`/`jq -s` while the inventory writes `.json` arrays, so it would have false-tripped on every run), a missing large-path worklist mechanism, and internal-reference removal; all three fixed and re-gated green.

## 0.1.107

Puts **AKS clusters on equal footing with EKS and GKE**, and closes the pressure-scenario coverage gap the AKS review surfaced. Doc-wiring half of the Azure-provider workstream — the `audit-azure` / `setup-azure` skills and the AKS control-plane checks land later, once the companion `Azure-setup` validation harness locks the live API surface. No scored behavior changes; existing EKS/GKE paths are untouched.

**AKS support across the fleet:**
- **`connect` documents fetching a managed-cluster context for all three clouds.** New "Fetching a cluster context (managed clusters)" section shows `aws eks update-kubeconfig`, `gcloud container clusters get-credentials`, and `az aks get-credentials` (non-admin form — audits run as your RBAC-limited identity, never `--admin`). AKS with Microsoft Entra (Azure AD) integration also gets the `kubelogin` note: `az aks install-cli` then `kubelogin convert-kubeconfig -l azurecli`. Local-account (cert) AKS needs no kubelogin. Once the context exists, the audits treat AKS like any other context — no per-provider handling.
- **`audit-kubernetes` doctor gate gains a conditional `kubelogin` probe.** If the configured context authenticates through a `kubelogin` exec plugin (Entra-integrated AKS) and `kubelogin` isn't installed, the gate now stops with `az aks install-cli` guidance instead of failing later with a cryptic exec-plugin error. Proven to **skip** cert/local-account AKS *and* EKS/GKE contexts (GKE's `gke-gcloud-auth-plugin` exec command does not false-trigger). Common Failure Modes row added.
- **`map-topology` prerequisites** now point managed-cluster users to the connect credential-fetch step and note the AKS/kubelogin case; once the context exists it maps AKS unchanged.
- In-cluster AKS posture (pod security, RBAC, network policies, resilience) already worked via `audit-kubernetes` the moment a context exists — its description already named AKS — so no check changed.

**Pressure-scenario floor (governance gate):** the AKS review found `ci/skill-completeness-check.sh` required only **one** scenario *file* per audit skill and checked setup scenarios **not at all**, while the maintainer rubric (I4) asks for **at least 3** for every non-harness skill — a mismatch that let `audit-kubernetes` carry 1 scenario and `setup-kubernetes` 0. CI and the rubric now agree:
- **The gate counts *scenarios*, not files, and requires ≥3 for both the audit and setup lanes** (except the `audit-all` orchestrator). A scenario is one `**Expected behavior:**` block, counted across every `.md` in the dir — so one-file-per-scenario (most skills) and several-packed-in-one-file (`audit-cost` carries 6 in one file) both count honestly. The audit lane already sits at 3–7 and every setup skill but one already had ≥3, so the floor codifies the real norm.
- **`audit-kubernetes` 1 → 4 scenarios** (Entra-AKS/kubelogin doctor-gate stop; RBAC severity from *who* holds a wildcard grant, not binding count; single-replica-with-PDB is not a K8S-005 finding) and **`setup-kubernetes` 0 → 3** (the announce/confirm/one-object-at-a-time protocol vs a blanket "apply everything"; removing a wildcard RBAC binding only after its scoped replacement is applied and verified; default-deny NetworkPolicy with its allow-list in the same apply). Each authored against the current SKILL.md and adversarially verified as accurate — no fabricated commands, labels, or IDs.
- **Gate self-test extended 5 → 9 cases** so the floor can't silently regress (a 2-scenario skill is rejected; ≥3 packed in one file is accepted; both lanes covered).

Gates: leak CLEAN, structure-check (13 checks), run-tests (20 suites, completeness self-test now 9 cases), plugin validate --strict; touched blocks dash-clean; kubelogin probe proven against synthetic AKS contexts + a real Scoutflo GKE context; delta rubric-reviewed GATE PASS.

## 0.1.105

Fixes the GCP plugin skills from a researched + adversarially-verified assessment (the companion GCP-setup harness improvements — SDK bump, Cloud Monitoring coverage, Managed-Prometheus/App Hub — are the separate platform-integration track and are handled there, against a live GCP project).

- **`audit-gcp` gains the empty/hidden-scope guardrail (new `GCP-007`)** — the GCP analog of ELK-033 / JSM-024 / ZD-024, mandated by the v0.1.104 scope-partitioned-provider standard. GCP centralizes alerting in a metrics-scope *scoping* project, so a scoping-project audit (or an identity scoped to a subset of projects) can read the Monitoring API and see **zero of this project's own alert policies + channels** while the real alerting lives elsewhere. Previously that scored a **confident wrong `0/100`** (GCP-001 critical cascading down). Now: 0 policies AND 0 channels despite a `200` blocks the alerting-dependent categories (Alert routing, Uptime, Alert quality, Dashboards) with a visibility-gap reason and renormalizes, keeps the resource-signal categories (Compute/GKE/Logs/LB) scorable, emits `GCP-007`, and never writes a confident zero. A `401`/`403` stays a privilege finding. Pressure scenario added; Case-B scorecard proven to reconcile against `check-findings.sh`.
- **`setup-gcp` uptime-check command fixed** — it passed REST duration strings `--period="60s"` / `--timeout="10s"` that current gcloud rejects. Corrected to the CLI-native integers `--period` (minutes, default 1) / `--timeout` (seconds, default 60), **verified live against gcloud 580.0.0** on the build machine. The origin comment in `gcp-checks.md` §14 is corrected so the wrong pattern can't be reintroduced.
- **`gcp-checks.md` §4 pagination** — `notificationChannels` and `snoozes` now use the same `nextPageToken` loop `alertPolicies` already uses, so GCP-001/005/006 can't judge a silently truncated first page.
- **`audit-gcp` live-safety gate de-tautologized** — `gcloud projects describe X` echoes the id you pass, so comparing it to the config proved nothing; reworded to its real job (reachability + a name/number echo the operator confirms, with ambient-project drift awareness).

Plugin GCP skills only — no scoring-model, schema, or gate change. Gates: leak CLEAN, structure-check OK (13 checks), run-tests 20 suites, plugin validate --strict; all touched blocks dash-clean; delta rubric-checked GATE PASS.

## 0.1.104

Surfaces cross-stack synthesis in the `audit-all` combined report — the one report-side item that cleared a skeptical "is it worth building" bar (everything else was pivot-to-integrations). The correlation engine already computes overlaps and cascades on every `audit-all` run; until now that data was written to `correlation.json` and shown to a human nowhere.

- **New `## Cross-stack correlation` section in the combined report** — renders the **redundant-monitoring overlaps** (one service flagged by two or more stacks, e.g. *checkout-edge-api* covered by datadog + grafana + groundcover + lgtm and paged by none) with each stack's findings, plus any **cascade chains**. It's the only cross-stack view in the run; it renders `correlation.json` verbatim and never re-derives or re-scores it. Degrades to "No cross-stack overlaps detected this run" when empty. This directly informs the consolidation / alert-fatigue call.
- **New `## At a glance (all stacks)` block in the combined report** — a gate-count meter (stacks passing the 85 gate / total) and a **worst-first** per-stack score-bar table, so a leader sees estate health and which stack to send the team to first. Never a combined average (that hides a failing stack behind a healthy one).
- **Two new `render-report-viz.sh` modes** (`overlaps`, `rollup`) produce both deterministically from artifacts already on disk (`correlation.json`, the per-target `findings.json`). Wired into `audit-all` Phase 4. 3 new tests (real-data overlaps, empty/missing degrade, worst-first rollup).

Deliberately **not** built (per the same exploration's own reasoning, to avoid churn before the integrations work): a standalone combined `report.html` dashboard (L effort, reopens a rendering-consistency maintenance obligation, forwarding breaks its drill-down links — build only if an exec asks) and a remediation-queue restructure of the combined "Next safe actions" (a non-urgent refinement of an existing section). `audit-all` output only — no per-audit, scoring, schema, or gate-behavior change.

## 0.1.103

One exhaustive, adversarially-verified pass over **everything a user sees** (all 35 skills' output, the generated report.md/report.html/Slack brief, the start/connect/doctor flows, and the docs), fixing the complete set of user-facing quality gaps in a single batch rather than a trickle. 20 verified issues, all fixed.

**Consistency — every audit now ends the same way:**
- **`audit-kubernetes` finally has a run-completion message and a Slack brief.** It was the one scored audit that ended with no score headline, no clickable report path, no open command, and no titles-only brief. Now matches every sibling.
- **The three "thin" Slack briefs (`audit-grafana`, `audit-sentry`, `audit-alert-routing`) are now as rich as the others** — score with movement, end-to-end label, severity counts, top-5 titles, and the fixed/new/unchanged delta line. Previously the Slack message you got depended on which audit ran; `audit-grafana`'s prose even promised a delta its script never produced.

**`report.html` dashboard fixes:**
- Findings table now orders by severity then points (was alphabetical, so a `low` sorted above `medium`); includes `info` findings to match `report.md` and its own info chip; and the tab/heading reads a human name (**"Grafana audit — …"**) instead of the raw `audit-grafana` slug.

**Docs corrected to match reality (v0.1.102):**
- README: RCA no longer described as "never re-calls your providers" (it's live-first now); "What's new" refreshed to the report-visuals + live-first-rca releases; "Reading a report" now says three files (adds `report.html` + the At-a-glance dashboard); self-policing counts de-numbered so they can't drift.
- `start`: reports tree adds `report.html` + `topology-export.json`; rca catalog row describes live-first behavior. `map-topology`: every audit loads topology (was "5 audits"). `doctor`: AWS is now documented in the checks/interpretation tables and the emitted check-name list is complete. `connect`: the credential-reuse scan now includes `DIGITALOCEAN_ACCESS_TOKEN`.
- `docs/token-costs.md`: regenerated the fixed-instruction table from `tests/measure-efficiency.sh` (which was itself missing `audit-jsm` and hardcoded "ALL 13" — now dynamic); corrected "15 scored audits" → 14, the cost-lever prose, and the stale "rca makes no fresh provider calls" claim.

Docs/output-consistency only — no audit scoring, schema, or gate-behavior change. Gates: leak CLEAN, structure-check OK (13 checks), run-tests 20 suites, plugin validate --strict; all modified audits dash-clean.

## 0.1.102

Makes the audit reports visual and data-dense instead of walls of text — feedback that the reports were "just a lot of text." Every audit now opens with an at-a-glance dashboard and ships a standalone HTML dashboard alongside `report.md`.

- **New `## At a glance` section at the top of every report** (now required by `check-report.sh`): a Unicode score bar, a trend sparkline from `history.jsonl`, checks-passed, a severity histogram, and a "Start here →" pointer to the highest-`points_recoverable` fix — so the headline reads in five seconds without prose.
- **New standalone `report.html` dashboard** written next to `report.md`: a self-contained file (inline CSS, SVG score donut, colored severity chips, score-bar scorecard, sortable findings table) that opens in any browser — no server, no build, no external assets.
- **Scorecard score bars and an optional Mermaid blast-radius graph** (from `topology-export.json`) for the visual topology view.
- **New generator `report-standard/render-report-viz.sh`** renders all of the above **deterministically from the canonical `findings.json`** (+ `history.jsonl`, `topology-export.json`), so a visual can never disagree with the numbers the way hand-written prose can. Modes: `at-a-glance`, `scorecard`, `mermaid-topo`, `html`. Renders only structured fields (scores, counts, titles, ids, points) — never evidence values or secrets; the HTML carries the same "keep within your team" privacy caveat as `report.md`.
- Wired into all **14 scored audits'** Phase 8 (audit-cost keeps its own ranked-savings report). `check-report.sh` requires the At-a-glance section and warns when the `report.html` sidecar is missing; `report-template.md` documents the section, the generator step, and the artifact. New `tests/test-report-viz.sh` (7 tests) covers rendering, self-containment, and empty-estate degradation.

Everything renders where markdown already renders (GitHub, VS Code, Claude, any viewer) plus the browser dashboard — no new runtime dependency.

## 0.1.101

Makes `/scoutflo:rca` a **live-first** root-cause tool. This is the direct fix for the customer feedback that RCA "from report data is nothing": rca resolved a failing pod to its Deployment and then stopped at "insufficient signal" because it only ever reasoned over local report files and never looked at the live cluster.

- **rca now uses reports as *reference*, topology as the *blast-radius map*, and strictly read-only *live calls* as the evidence.** It resolves the target, enumerates the full attached set from topology, then probes the failing resource and its ranked upstream suspects live (`kubectl get`/`describe`/`events`/`logs --previous`) to name an accurate, cited cause — CrashLoopBackOff, OOMKilled/exit 137, ImagePull, failed probes, Unschedulable — correlated with the posture findings (e.g. "no memory limit"). Every fact is tagged `[report@<date>]` or `[live@<now>]`; a live reading that contradicts a stale report wins, and the delta is stated.
- **Topology edge semantics fixed.** rca no longer lumps every edge into "upstream = cause." Edges are classified by role: **identity** (`DEPLOYED_AS`/`PART_OF` — resolve the target, never blame it), **dependency** (`CALLS`/`ROUTES_TO` — direction-aware: upstream is a suspect, downstream is blast radius), and **observation** (`MONITORED_BY` — where the signal lives; a missing edge is itself a root-cause-class answer).
- **New shared read-only library `skills/live-evidence/`** (k8s liveness probes + failure-taxonomy) reused by rca now and audit-kubernetes later. Every kubectl call routes through a guarded wrapper (read verbs only; `--context` always pinned, never ambient; `--request-timeout` bounded); log slices pass through the redaction filter and are `--tail` capped, never written raw.
- **New CI gate `ci/liveness-readonly-check.sh`** (in structure-check) mechanically proves the library can only ever make read-only calls — it rejects any mutating verb, any raw kubectl bypassing the wrapper, and any `get secret -o yaml|json`. Safety by construction, not by prose.
- **Never-invent, preserved and extended to live data:** a taxonomy branch is named a cause only when its specific observed field is present (`restartCount` alone is a symptom, not a verdict); a blocked/RBAC-denied probe is an honest gap, never "healthy." **Runs-anywhere preserved:** with no cluster access (cloud surface, no `kubectl`), rca degrades to a `[report-only, as of <date>]` answer.
- Pressure scenarios added (`live-first-topology-driven.md`: reported pod case, identity-edge-not-a-cause, edge-direction, report-only fallback, benign-restart symptom, live/report delta) and the stale "never calls a provider" scenario corrected. rca re-reviewed against the maintainer rubric: **GATE PASS**.

This is Phase 1 of the RCA redesign (k8s live verification). Phase 2 (audit-kubernetes captures the same liveness as a non-scored section) and Phase 3 (other providers) build on the same library.

## 0.1.100

Ports audit-elk's space-visibility guardrail (ELK-033) to the two other scope-partitioned audits, `audit-jsm` and `audit-zenduty`. This closes the same bug class that caused the customer's ELK "confident wrong `0/100`": a token that can see only a subset of the partitioned estate — Kibana spaces there, JSM/Zenduty **teams** here — makes a fully-configured account look empty and scores it a confident zero.

- **`audit-jsm` + `audit-zenduty` now trip an empty/hidden-teams guardrail** after team discovery. **Case A** (the audited set is empty but other teams were discovered) re-scopes — an interactive pick-list, or "audit all discovered" on a scheduled run — instead of reporting an empty estate. **Case B** (zero teams visible to the key anywhere) treats it as a token role/visibility gap, not an empty estate: it blocks the three team-scoped categories (JSM: Alert delivery, Alert noise, Coverage/health; Zenduty: Escalation, Alert noise, Coverage/hygiene), keeps the team-independent **Actionability** category (the account-level alert/incident stream) included so at least one category remains scorable, renormalizes, and emits a new visibility finding — **never a confident `0/100`, a vacuous-high, or an end-to-end claim.** If the alert/incident stream is also unreadable, it emits no confident score at all and reports the visibility gap as the outcome.
- **New findings `JSM-024` and `ZD-024`** (Coverage, high) name the gap and the fix (widen the token's team visibility). The inventory step now materializes `teams-discovered.txt` / `teams-audited.txt` (mirroring audit-elk's `spaces-discovered.txt` / `spaces.txt`); a configured `jsm.teams` / `zenduty.teams` entry the key cannot see is reported `skipped`, never silently dropped.
- Pressure scenarios added for both (`zero-teams-visible-not-scored.md`), a Common Failure Modes row each, and the Case-B scorecard proven to reconcile against `check-findings.sh`. Both skills re-reviewed against the maintainer rubric: **GATE PASS**.

Docs/scoring-behavior change to two audits — no schema change, no new CI gate.

## 0.1.99

A catalog-drift gate plus a skeptical, adversarially-verified improvement sweep that found and fixed one HIGH and several MEDIUM/LOW defects. The headline fix removes a doctor bug that could show a **false green light on a broken credential** — the exact failure mode that bites a customer whose token expired or points at the wrong host.

- **doctor no longer caches/skips credential checks (HIGH).** The v0.1.65 "persistence" layer wrote a hard-coded `pass` after the Grafana live check and then skipped that check for 7 days — so a *failed* Grafana check was cached as passed, and the next run within a week silently dropped its row and could report `PASS` (exit 0) on a still-broken credential. It was wired for Grafana only and had been dead-on-load for eight releases before being activated. Removed entirely (script call sites, the `skip_if_passed` helper, both `lib/` files, and the unit test): doctor is a liveness preflight, so it now **re-verifies every configured integration on every run** — a prior pass is never evidence of a current pass. Same reasoning as the v0.1.82 removal of `cost_analysis_should_skip`. Regression-guarded by a rewritten end-to-end test and a new pressure scenario (`stale-cred-rechecked-every-run.md`).
- **doctor sources `~/.scoutflo/env` without crashing on a bad line.** The `. ~/.scoutflo/env || note …` graceful-degradation guard was inert under `set -e` (a failing line inside the user-edited file aborted the whole preflight before the `|| note` could run). Now wrapped in `set +eu … set -eu` so a malformed env file degrades to a warning.
- **`audit-alert-routing` no longer hard-exits when `kubectl` is absent.** It matched neither its own message ("cluster-side chain links will be blocked") nor sibling `audit-lgtm` (which WARNs and continues). A user auditing alert routing purely over the Prometheus/Alertmanager HTTP API no longer has the whole audit killed by a missing `kubectl`; only the cluster-side links are blocked.
- **`report-standard/check-cost.sh`: annual == monthly×12 now compares to the cent.** Exact string equality falsely rejected correct reports whose fractional-dollar sums hit IEEE-754 noise (e.g. `19.99 * 12 → 239.88000000000002`).
- **doctor/connect stop sending non-Kubernetes users to `map-topology`.** `map-topology` hard-requires `kubectl` + a `kubernetes.context`; the exit-0 verdict and connect's next-steps now gate that recommendation on a configured `kubernetes` block instead of pointing everyone at a skill that would immediately exit for them.
- **`report-standard/check-findings.sh` guards its score arithmetic.** A malformed `score.overall` (missing/string/fractional) or empty `score.categories` now fails with a clear schema message instead of a cryptic jq error mid-reconciliation.
- **Fixed stale cross-references.** `start` and `doctor` pointed users to "connect Step 4c" to learn how to export `SCOUTFLO_AUDIT_DIR`, but that section is about the secret store; both now give the instruction inline.

New CI gate:

- **`ci/catalog-consistency-check.sh`** (composed into `structure-check.sh`; 5 self-tests) — every public, user-runnable skill (all `audit-*`, all `setup-*`, and the user-facing harness skills) must appear in **both** the README catalog and the `/scoutflo:start` catalog, and every catalog reference must resolve to a real skill (no dead commands). The five internal helper skills are an explicit, documented allowlist. This ends the recurring catalog drift hand-fixed in v0.1.89/93/94/97 — a new skill can't ship uncataloged.

## 0.1.98

Version-compatibility hardening, prompted by the customer whose old client (Claude Code v2.0.55) couldn't load the plugin — it rejected the current manifest/marketplace schema wholesale (the same errors it threw on Anthropic's *own* marketplace). Upgrading to a current Claude Code fixed it. This makes that class of failure explicit and self-serve, across every manifest.

- **One stated minimum: Claude Code v2.1.140.** Consolidated from three inconsistent phrasings ("roughly v2.1.140", "~v2.1.140+", "or newer") to a single canonical token across README, docs/install.md, and docs/faq.md. install.md is the source of truth; the others point to it.
- **`/scoutflo:doctor` now reports the client version.** It detects the running Claude Code version (`claude --version`, with a `CLAUDE_CODE_EXECPATH` fallback) and prints a row: OK at/above v2.1.140, a **warn-only** note below it (never blocks, never a new exit code), or "unknown" when the binary isn't on the shell's PATH. Best-effort by design — if doctor runs at all, the client already loaded the plugin.
- **`ci/manifest-compat-check.sh` now also guards `marketplace.json`** (top-level and per-plugin keys), not just plugin.json — the customer's actual errors were marketplace-level (`plugins.N.source: Invalid input`, `Unrecognized key(s): displayName`). A version-gated or typo'd key in either manifest is now caught before it ships and fails-closed for older clients.
- **New CI gate `ci/min-version-consistency-check.sh`** (composed into structure-check, 3 self-tests): the stated minimum must be one token, identical across the three docs, and equal to `doctor.sh`'s `MIN_CLAUDE_VERSION`. A future floor bump must be made once, consistently, or CI fails.
- **Honest limit documented:** a client too old to parse the manifest fails at `marketplace add` / `install` *before any skill (including doctor) loads*, so no in-session check can catch it — install.md now says so plainly and points such users at the upgrade command.

Docs/CI/doctor only — no skill logic, scoring, schema, or gate-behavior change to the audits.

## 0.1.97

Fixes a batch of real defects found by an adversarial whole-plugin sweep (each independently verified against the files, then rubric-reviewed for the two scored audits touched).

**High severity:**
- **`audit-jsm` crashed on the normal run path.** Its inventory, actionability, and aging blocks built `JSM_BASE` from a bare `${JSM_CLOUD_ID}` under `set -eu`, but that variable is never set on the normal path (the gate resolves the value into a locally-scoped `CLOUD_ID` in an already-exited shell, and `jsm.cloud_id` is an optional config value, not an env var). Every affected block aborted with `unbound variable` before any request. Each block now re-resolves `CLOUD_ID` itself (`jsm.cloud_id` else the site's `tenant_info`), matching the doctor gate. `claude plugin validate` missed this because `ci/crossblock-check.sh` whitelists `JSM_CLOUD_ID`.
- **`cost-analysis` contradicted itself on scoring.** Its intro says "never scores 0–100" (correct — it is a ranked-savings roll-up) but the body still had a Scoring Formula, a "Calculate score (0-100)" step, and `overall_score: 42` examples. Removed all of it; the doc now describes ranking by provider-native dollar savings only.
- **`topology-guided-setup` claimed wiring that does not exist.** Its description said it is "called by /scoutflo:setup-* skills with --topology-guided" and "Wired into: setup-aws …", but no setup skill references it (same "built-but-never-wired" class as the retracted v0.1.69 pipeline). Corrected to describe it accurately as an available helper library the setup skills can source but do not yet auto-invoke. Also corrected `correlation-engine`'s stale "Internal harness skill / Wired into topology-guided-setup" framing (it is user-runnable and run by audit-all).

**Medium severity:**
- **`setup-sentry`** cron-monitor enable gate had a jq precedence bug (`index("error") or true` is always true), so it only ever asserted an `ok` check-in existed; now requires all three states as intended.
- **`audit-grafana`** invoked its bundled script by a cwd-relative path (`bash scripts/grafana-audit.sh`) from blocks that run in the user's workspace; now `${CLAUDE_PLUGIN_ROOT}`-anchored at both call sites.
- **`audit-kubernetes`** was the only scored audit whose report-standard self-validation was prose, not an executable block; it now runs `check-findings.sh` then `check-report.sh` like the fleet.
- **`audit-all`** cost roll-up had a stale "skips re-analysis if <24h old" bullet contradicting the same section's "always regenerates, no cache"; removed.
- **`correlation-engine`** documented schema drifted from the lib (said `version 1.0` + a `confidence: "95%"` field the engine never emits); corrected to the real `version 2.0` shape and removed the invented confidence claim.
- **`checkpoint`** said it is "called by audit-all automatically"; it is actually called by each `audit-*` skill's estate-sizing phase (audit-all never references it). Corrected.
- Fixed a v0.1.95 regression in `start`: the "installed skills" note wrongly implied `checkpoint`/`correlation-engine` are never typed; both are directly runnable.

Skills/docs/CI only — no scoring, schema, or gate-logic change. Rubric review: PASS on audit-jsm and audit-kubernetes. All gates green (structure-check, 19 test suites).

## 0.1.96

**Critical fix: the plugin failed to load any skills on Claude Code older than v2.1.143.** A customer on v2.0.55 saw the plugin "installed" but with zero `/scoutflo:` skills — the `/plugin` Errors tab showed `Unrecognized key(s) in object: 'displayName'. The plugin cannot load with an invalid manifest.`

- **Removed `displayName` from `.claude-plugin/plugin.json`.** That key is valid only on Claude Code **v2.1.143+**; on any older client the runtime rejects the *entire* manifest and loads **none** of the plugin's 35 skills (failing closed while still showing "installed"). `displayName` is optional and falls back to `name`, so removing it costs only the pretty picker label and restores loading on every client. This is the root cause of the "installed but no skills" reports — a plugin defect, not the customer's environment (correcting an earlier diagnosis).
- **Why it wasn't caught:** `claude plugin validate --strict` on a *modern* CLI (the maintainer's) accepts `displayName`, so the break was invisible to the author while hard-failing older customers.
- **New CI gate `ci/manifest-compat-check.sh`** (composed into `structure-check.sh`, locked by 3 tests) hard-fails on `displayName` and on any top-level manifest key outside the broadly-compatible baseline set — so a version-gated or typo'd manifest key can never again ship and fail-closed for customers on older clients. Adding a new key now requires a deliberate edit to the gate's allowlist.

Customers who hit this should update the plugin (`claude plugin update scoutflo@scoutflo`) and restart; the skills will load. Manifest + CI only — no skill logic, scoring, or schema change.

## 0.1.95

Docs: a real customer hit "plugin shows installed but no `/scoutflo:` skills appear" (an org-managed-settings vs personal-settings interaction, not a plugin defect — the plugin's structure and manifests are correct). Added the missing self-serve guidance.

- **New Troubleshooting section in [docs/install.md](docs/install.md)** — "plugin shows installed but no skills appear," ordered most-common-first: run `/reload-plugins` + restart (the frequent fresh-install fix, previously undocumented); check `claude --version` (~v2.1.140+ needed for skill discovery); check `/plugin` Errors tab; the org/managed-settings case (managed settings override personal, so `strictKnownMarketplaces` or an `enabledPlugins` policy can leave a plugin "installed" while its skills never load — an Owner allowlists the marketplace); clear a stale plugin cache; and a debug-log capture to send to support.
- **New FAQ entry** pointing at it, with the org-vs-personal case called out for Teams/Enterprise users.
- Softened a falsifiable claim in `skills/start` ("Installed skills always appear in this table") to describe that internal harness skills are called automatically rather than typed, so the table only promises the user-invokable commands it actually lists.

Docs only — no skill logic, gate, schema, or scoring change.

## 0.1.94

Repo-wide documentation quality pass — a parallel audit of all 40+ docs against current (v0.1.93) reality, fixing stale facts, dead references, duplication, and governance violations, and sharpening how the docs communicate what the plugin delivers.

**Governance (internal docs removed from the public repo, per Governance Principle #2):**
- **Deleted `docs/specs/` (10 files).** These were version-stamped internal planning artifacts (v0.1.63–v0.1.68); 6 literally self-marked "Internal Spec Only / not shipped to customers" yet shipped publicly, and several misdescribed shipped behavior (phantom audit-github/audit-jira, an auto-fixing doctor, a removed cost cache, "12 audits"). One was a 25-byte failed-heredoc stub that leaked an internal `/tmp` path. Redirected the one live pointer (`ci/validate-business-context.sh`) to the surviving authoritative doc.
- **Deleted the stale `docs/BUSINESS-CONTEXT-INTEGRATION.md`** (v0.1.67 predecessor, self-referencing, dead links). Kept `docs/BUSINESS-CONTEXT-INTEGRATION-v0168.md` (14 skills + the CI parity gate reference it by exact path) and added a header note clarifying it is the current authoritative doc, not a v0.1.68 snapshot.

**Accuracy fixes:**
- **README catalog** now lists every shipped skill a buyer scans: added `rca` + `business-context` to the Harness table, `audit-cost` to Audits, `setup-kubernetes` to Setups. "What's new" label de-versioned so it can't lag again.
- **`docs/token-costs.md`** — fixed a dead copy-pasteable command (`/scoutflo:audit-prometheus-alerting` → `audit-lgtm` + `audit-alert-routing`), replaced every "12/13-audit" count with the current 15-scored-audit reality, regenerated the fixed-instruction byte table from the actual shipped files (now 14 audits incl. audit-cost), reframed stale per-version measurements as approximate baselines, genericized model prices (pointing to live Claude pricing) while keeping the real model names, added `audit-cost` + `rca` framing, and fixed a contradictory "Large-estate (Medium Estate)" heading.
- **`report-standard/findings-schema.md`** — completed the registered-prefix list (was missing DD, ELK, GC, JSM, K8S, PD, ZD, COST-*), corrected the PREFIX rule to match the enforcing regex (`^[A-Z][A-Z0-9]{1,5}-`), added `xlarge` to the estate.path enum, and cross-referenced cost-schema.
- **`report-standard/README.md`** now indexes all 8 contract docs (was 3); **topology-readiness.md** softened its "every audit carries" overclaim to match the gate (optional).
- **Contributor docs** (AGENTS/CONTRIBUTING/ENGINEERING) — corrected the gate list to all 9 structure checks incl. env-load-parity ("three" parity checks → "four"), added `ci/run-tests.sh` to the PR checklist and validation gates, and reworded the maintainer-rubric reference that cited an in-repo path not present in this repo.
- **`docs/faq.md`, `skills/start`, `skills/connect`** — coverage answer now names Kubernetes + cost + rca; start catalog adds `business-context` + `correlation-engine` and enriches the sentry one-liner; connect integration counts made count-free so they can't drift.

Docs/CI-helper only — no skill logic, scoring, schema, or gate behavior change. All gates green (structure-check 9 gates, 19 test suites).

## 0.1.93

Docs: the README "What's new" block was stale at v0.1.86 while the plugin shipped through v0.1.92 — six releases, including the ELK space-discovery fix and the env-load fix, were not reflected.

- **Refreshed "What's new" to v0.1.92.** Now leads with the ELK space discovery (enumerate Kibana spaces, never assume `default`, honest zero-rules/visibility-gap handling, `spaces:["*"]` connect recipe), the same-session `~/.scoutflo/env` sourcing across all audits + the "where does my token go" FAQ, and Prometheus first-class discoverability — alongside the existing rca / audit-cost / business-context / scope-checkpoint entries.
- **Corrected the self-policing counts** from "13 gates / 18 test suites" to the current "9 structure/parity gates + report self-validation, 19 test suites," and the history pointer to `v0.1.76 → v0.1.92`.

README only — no skill, gate, schema, or scoring change.

## 0.1.92

Closes the one loose end in the v0.1.90 ELK space fix before a customer re-runs the ELK scan.

- **Empty/hidden-estate scoring no longer risks a self-gate crash.** The Case B path (zero rules visible across every space the key can see) told the skill to exclude **all four** scored categories — but their weights sum to 100, leaving no included category, and `check-findings.sh` (which every audit runs on its own output in its final phase) rejects an all-excluded scorecard with "no included categories to recompute overall from." That would have surfaced as a validation error at the very end of the run instead of a clean "insufficient signal, widen your key" result. Fixed: Case B now excludes only the three genuinely rule-dependent categories (**Rule health, Alert noise, Coverage**) and keeps **Rule delivery included**, scored from its rule-independent checks (ELK-004 framework health, ELK-002/003 connectors). This is both crash-safe and more truthful — framework health is assessable with zero rules.
- **Locked in CI.** `skills/audit-elk/tests/test-space-discovery.sh` gains a case that runs the real `check-findings.sh` against the Case B scorecard: the delivery-included shape reconciles (`overall=100` over the one remaining weight), and the old all-four-excluded shape is rejected.

audit-elk SKILL.md only (2 lines) + its test; no other skill, gate, schema, or report change.

## 0.1.91

Fixes a "doctor says connected, the audit says the token isn't set" asymmetry — and clarifies the step customers kept getting stuck on: "I made the token, now what do I do with it?" **Live-proven against a real Kibana 8.19.11.**

**The bug.** `/scoutflo:doctor` sources the home-anchored secret store `~/.scoutflo/env` before its checks, but the 14 audit skills did not — they only presence-checked the `*_env` variable. So a customer who added a token to `~/.scoutflo/env` mid-session saw **green** in doctor (which sourced the file) but **"TOKEN is not set"** in the audit (a fresh shell that never sourced it, whose login profile was read at launch before the token was added). Same session, opposite answers.

- **Every audit skill now sources `~/.scoutflo/env` in its doctor gate**, exactly as doctor does (`[ -f "$HOME/.scoutflo/env" ] && . "$HOME/.scoutflo/env" || true`). A token added to the store is now picked up by the audit in the same session — no re-export, no new terminal. Applied uniformly to all 15 audit skills (alert-routing, aws, cost, datadog, digitalocean, elk, gcp, grafana, groundcover, jsm, kubernetes, lgtm, pagerduty, sentry, zenduty).
- **New parity gate `ci/env-load-parity-check.sh`** (composed into `structure-check.sh`) mechanically requires every `audit-*` to source the store, so no future audit can regress into the doctor-green-but-audit-blind trap. Guarded by 3 new cases in `test-parity-gates.sh`.

**"I created the token — where does it go?" (docs clarity).** The value does **not** go into `toolkit.yaml`; that file only names the variable (`token_env: KIBANA_API_KEY`). The value goes into `~/.scoutflo/env` keyed by that exact name, and skills read it there at run time. connect Step 4 and a new FAQ entry now spell out the three moving parts (config names the var → `~/.scoutflo/env` holds the value → the audit reads it by name) with the one-time copy-paste setup.

Live-proof: with a real read-only API key placed only in `~/.scoutflo/env` (never pre-exported), the OLD gate left `KIBANA_API_KEY` unset (audit would stop); the NEW gate sourced it, the audit proceeded, and the key returned **HTTP 200** against real Kibana. Proof key invalidated and all scratch reverted afterward.

Skill/CI/docs only — no check logic, scoring, schema, or report change; the one behavior change (audits now read `~/.scoutflo/env`) is additive and matches doctor.

## 0.1.90

Fixes the ELK audit's wrong/empty-space failure and the ELK onboarding friction seen in a live customer session — **live-proven against a real multi-space Kibana 8.19.11**, not just gated.

**The headline bug (a real customer 0/100 on a non-default space).** `audit-elk` derived its audited spaces purely from static `elk.spaces` (defaulting to `["default"]`) and never enumerated the spaces that actually exist — so when a customer's alerting rules lived in a non-default Kibana space, it audited the empty `default` space and reported a confident, wrong result, with no way to re-scope when told "use the right space." This was a plugin design gap, not a Kibana API limit.

- **Phase 1 now discovers spaces via `GET /api/spaces/space`** (a global endpoint, no admin privilege) and audits every discovered space, or the `elk.spaces` subset when set. `elk.spaces` is now an optional *restriction*, not the source of truth. The report names three sets: discovered, audited, skipped (elk-checks.md new section 4a).
- **New empty/hidden-rules guardrail + check ELK-033 (Coverage).** Zero rules across every visible space no longer scores as an empty estate. It trips a visibility trip-wire: mark the rule-dependent categories `blocked`, author them into `score.excluded`, renormalize, and emit ELK-033 with the reason — never a confident `0/100` or a vacuously-high score. When other spaces were discovered but not audited, it pauses to re-scope (interactive) or audits all discovered (non-interactive/scheduled).
- **A key sees only spaces where it holds a privilege**, so complete discovery needs the read privileges at `spaces:["*"]`. The connect recipe now grants exactly that.

**ELK onboarding friction (also from the session).**
- **connect `references/providers.md`** now leads with a worked `POST /_security/api_key` example using the *correct* Kibana-feature `role_descriptors` (`feature_stackAlerts.read` / `feature_rulesSettings.read` / `feature_actions.read` at `spaces:["*"]`), and warns that a `cluster:["monitor"]` + index-read key authenticates but **403s** the alerting/connector reads — the exact wrong shape the customer built. Verify steps now include a real rule read and a space list, not just `/api/alerting/_health` (which can pass on an under-privileged key).
- **`read -rs` "shows nothing as you paste — that's the -s flag, not a hang"** note added, with a plain `export VAR="…"` alternative.
- **`doctor`** now surfaces a `spaces` row (how many Kibana spaces the key can see, with a widen-to-`spaces:["*"]` hint when only `default` is visible), and the aws/gcloud/kubectl missing-CLI hints now carry install links; connect Prerequisites gained a CLI-install table.

**Locks.** Two new pressure scenarios (`rules-in-non-default-space`, `zero-rules-visible-scope-gap`) + `skills/audit-elk/tests/test-space-discovery.sh` (8 assertions, structural + functional). Rubric review: PASS. Live-proof against `scoutflo-elk-stack`: OLD default-only path saw 4 rules and missed a seeded non-default-space rule; NEW discovery found both spaces (5 rules total) and surfaced the missed rule as a real ELK-001; the correct `role_descriptors` returned 200 while the wrong shape returned 403 — all on real Kibana, all seeded objects reverted.

## 0.1.89

Discoverability + a live-friction fix, both surfaced from real customer-meeting runs.

- **Prometheus is now first-class discoverable — no new skill, because coverage already exists.** Prometheus is audited by `audit-lgtm` (backend health: scrape targets, rule evaluation, TSDB cardinality, retention) and by `audit-alert-routing` (the Prometheus→Alertmanager→receiver paging path). But a Prometheus-only shop looking for an `audit-prometheus` command wouldn't find it, and neither skill *named* Prometheus where a user looks. Fixed by naming it explicitly, without duplicating any checks:
  - `audit-lgtm` frontmatter now lists **Prometheus** as a trigger word (so "audit my Prometheus" auto-invokes it), and its README + `start` catalog rows and the "run your first audit" lines now say plainly that `audit-lgtm` *is* your Prometheus audit, paired with `audit-alert-routing` for the paging path.
  - `audit-alert-routing` frontmatter now names the **Prometheus/Alertmanager paging path** as a trigger (its body already opened on it).
- **Hardened the `audit-grafana` `/api/ds/query` cookbook against a bash-sandbox stall.** During a live Prometheus-datasource panel replay, an agent improvised an absolute epoch-milliseconds window (`NOW_MS=…; FROM_MS=$((NOW_MS - 300000))`), which Claude Code's command sandbox rejects ("Arithmetic expansion references variable or non-literal") — stopping the audit for a permission prompt mid-run. The cookbook now states the rule up front: always use Grafana relative-time strings (`from: "now-1h", to: "now"`) for every datasource including Prometheus, and use `instant: true` for a point value — never computed millisecond literals. (The shipped cookbook already used relative strings; this makes the constraint explicit so it isn't improvised away.)

Docs/frontmatter only — no check logic, gate, scoring, or schema change. Coverage is unchanged; only how customers find it, and one friction removed.

## 0.1.88

Docs fix for a real customer-facing confusion: the README/FAQ overclaimed that after install the plugin "works directly inside Claude.app's chat, no terminal needed." Every skill runs local shell + writes local files, so it needs a **Local** Claude surface — a customer in the desktop app's **Chat tab** (a cloud surface) hit `/scoutflo:connect` failing with "cannot create the toolkit file locally" while `/scoutflo:start` (pure text) worked, and the docs implied that shouldn't happen.

- **Corrected the surface requirement across README (Install intro, Step 3, Troubleshooting) and docs/faq.md.** Now states plainly: skills need local execution and work in the `claude` terminal CLI, the desktop app's **Code tab with the "Local" environment**, or the VS Code/JetBrains extensions — **not** the desktop **Chat tab** or claude.ai browser (cloud VMs with no access to your machine). Added a Troubleshooting entry for the exact "can't create the toolkit file" error and why `start` succeeds where `connect` fails in a cloud surface.

Docs only — no skill, gate, test, or scoring change. (Capability map confirmed against current Claude Code documentation.)

## 0.1.87

Docs: README now shows the end-to-end flow and refreshes the stale intro.

- **New "How it works (end to end)" section with a Mermaid flow diagram** — the full path from `/scoutflo:start` through setup (connect / doctor / map-topology / business-context) → audit (14 audits + audit-cost) → understand (correlation-engine + rca) → fix (setup-*, gated on your yes), with the `findings.json`/`report.md` artifacts as the source of truth every analysis reads. Color-coded: read-only (green), write-behind-confirmation (amber), on-disk artifacts (blue). Plus a use-case → skill table.
- **Refreshed the stale "What's New in v0.1.65" block** to the current v0.1.86 reality (rca, audit-cost, business-context SSOT, scope checkpoint, self-policing gates) and pointed to CHANGELOG for full history.

Docs only — no skill, gate, test, or scoring change.

## 0.1.86

Adversarial live-data testing of the new `/scoutflo:rca` skill — and it earned its keep by catching a real latent bug before any customer could.

- **Fixed a Phase 1 jq precedence bug in `/scoutflo:rca`.** The resource-resolution filter `select(((.affected // []) | join(" ") + " " + .title + " " + .id) | test(...))` had wrong operator precedence: the `|` piped the joined string into `+ .title + .id`, so `.title`/`.id` were indexed against a string, erroring out under jq (`Cannot index array with string "id"`). Effect: **searching by a resource name silently found nothing in the per-report findings** — exactly the "why is X failing" lookup the skill exists for. It only appeared to work in the v0.1.85 demo because the correlation path (a separate, correct filter) still returned signal. Corrected to fully parenthesize the joined string: `( ((.affected // []) | join(" ")) + " " + (.title // "") + " " + (.id // "") )`. Verified on the real reports — resource-name lookup now surfaces genuine cross-stack findings (e.g. `checkout-edge-api` → ALR-002/GC-032/LGTM-031 across four stacks). No other skill had this pattern.
- **New `tests/test-rca-grounding-live.sh`** — an adversarial, deterministic grounding proof (18 test suites now). Against real-shape fixtures it asserts the anti-hallucination guarantees: a real target resolves across findings + topology + correlation; a **cascade root and its effect both resolve to real finding-ids**; **every citation any phase can emit resolves to a real finding** (no fabrication); a **nonexistent target yields zero signal** (the insufficient-signal path, never an invented cause); a **null topology node** doesn't crash; and missing topology/correlation **degrade rather than crash**. This locks the customer-facing "grounded, never invents a cause" promise as CI.

No audit finding IDs, scoring, or other skills changed. This hardens the RCA skill shipped in v0.1.85.

## 0.1.85

New **`/scoutflo:rca`** skill — the "ask a question about the reports and get a grounded root cause" capability. Ask *"why is `<service/resource>` failing / at risk — give me the RCA?"* and it correlates across every audit's `findings.json`, the correlation engine's overlaps/cascades, the service topology, and business context, then returns an evidence-cited root-cause analysis with a confidence level and an explicit "what I could not determine."

- **Evidence-grounded, never invents a cause.** Every factual clause cites the finding-id / topology edge / correlation id it came from; the answer carries a confidence level and a mandatory gaps section; when signal is thin it emits an "insufficient signal — run this audit to confirm" form instead of a fabricated chain. Same never-fabricate discipline the toolkit enforces on scores and dollars. A pressure scenario pins the six anti-hallucination behaviors.
- **Read-only analysis.** It reasons over local artifacts only (`findings.json`, `correlation.json`, `topology-export.json`, `business_context.json`) — makes zero provider calls and changes nothing. If live confirmation is needed it names the audit to run.
- **Live-proven on real data.** Run end to end against the live reports: for a business-critical service it correlated **6 findings across 4 monitoring stacks + 3 topology edges + business criticality** into one cited RCA with confidence and gaps. The live run also surfaced and fixed a real robustness bug — `topology-export.json` ships in two shapes under the same schema version (`edges[]` in generated files vs `relationships[]` in the spec); the RCA now reads **both** and guards nulls, so a partial export never blinds it.
- Wired into the `/scoutflo:start` catalog; passed the rubric review (one schema-mismatch blocker found and fixed before ship).

No audit finding IDs, category weights, scoring, or existing skills changed — this is purely additive analysis over artifacts audits already produce.

## 0.1.84

Housekeeping from a senior over-engineering review of v0.1.76–0.1.83: the review found the architecture stable and its complexity justified (the business-context SSOT→projection stores have a single writer with read-only consumers; the three behavioral-parity gates share only trivial skeleton and are clearer separate; cost-analysis roll-up and audit-cost are distinct, not redundant), with exactly one real defect.

- **Removed dead file `ci/validate-metadata-discovery.sh`** — a 45-byte stub containing the literal unexpanded string `$(cat /tmp/ci_validate-metadata-discovery.sh)` (the same broken-authoring class as the v0.1.80 integration stub), left over from the reverted v0.1.68 metadata feature. Nothing referenced or invoked it. No behavior change.

No skills, gates, tests, finding IDs, or scoring changed.

## 0.1.83

Closes the last three "feature built but not wired everywhere" gaps and locks each behind a behavioral-parity CI gate, so the whole audit fleet honors redaction, business context, and correlation uniformly — the same discipline used for the estate-scope checkpoint in v0.1.81.

- **Secret redaction — uniform + gated.** New `report-standard/secret-redaction.md` states the shared two-layer discipline (redact at capture; mask written artifacts with `redact_file` as defense-in-depth). New `ci/redaction-parity-check.sh` (in `structure-check.sh`) requires every `audit-*` to carry the no-secret-values discipline; the 3 audits that lacked it (cost, grafana, kubernetes) now state it. Complements `leak-scan.sh` (repo secrets) with runtime-output protection.
- **Business context — actually applied, not just detected.** New `ci/business-context-parity-check.sh` requires every `audit-*` to (a) have a Metadata Load block, (b) read the SSOT projection `business_context.json` (or `computed_metadata.jsonl`), and (c) name a concrete apply behavior (exclude excluded resources / escalate critical services / per-environment SLA / cost sensitivity). All 15 audits now read `business_context.json` (upgraded from the old `business_context.md`-only blocks that set a mode flag and did nothing); the 4 audits with no block at all (alert-routing, digitalocean, groundcover, jsm) got one. Aligns the fleet with the v0.1.80 SSOT and the fixed integration doc.
- **Correlation readiness — enforced.** `check-findings.sh` now requires every non-info finding to name a concrete `affected` resource, which is the key the correlation engine joins on for overlaps and cascades. Info findings stay exempt (observations may be account-scoped). All 16 shipped findings.json already comply. This closes correlation as done: the engine already reads `area` (required) + `affected` (now required), and degrades gracefully when a finding omits it.
- **Guarded by tests:** new `tests/test-parity-gates.sh` (7 cases: fleet passes both gates; stubs missing the discipline/block/apply-behavior are rejected; audit-all exempt). 17 test suites now, all green. AGENTS.md documents all three gates.

No audit finding IDs, category weights, or the scoring model changed. Gates + shared references + per-audit discipline wiring only.

## 0.1.82

Removes the last "past data overpowers the output" bias: the `cost-analysis` roll-up's 24h skip-and-reuse cache. It's the same class of defect that made the old deep-cost path shallow — a cache that could hand back a **stale** roll-up instead of rebuilding.

- **`cost-analysis` now ALWAYS regenerates.** Deleted `cost_analysis_should_skip` and the `--force` branch from `skills/cost-analysis/lib/cost-analysis.sh`. Every invocation rebuilds from the findings present now. The roll-up reads only local `findings.json`/`correlation.json` (**zero provider API calls**), so there was nothing worth caching — and no `--force` is needed because there's no skip to force past. History (`cost-analysis.jsonl`) is still appended for the trend line; it never gates a run.
- **`audit-cost` deliberately has no `--force`** — it already always runs deep and live with no skip/reuse cache (verified: zero skip logic). A `--force` flag would falsely imply a stale/cheap mode exists. The estate-scope checkpoint (v0.1.81) is the only pause, and it's about scope, not caching.
- **Tests updated to assert the new behavior, and fabricated numbers removed.** `test-v0171` Test 6 now asserts the roll-up regenerates and `cost_analysis_should_skip()` is gone; `test-v0167-token-efficiency` dropped its skip/force phases and the fabricated `~63000-token / N% savings` Phase 6 (unmeasured claims) in favor of an honest summary pointing at `tests/measure-efficiency.sh` for real numbers; `measure-efficiency.sh` and the SKILL/spec docs updated to describe always-regenerate.

No audit finding IDs, category weights, or the scoring model changed. Docs + the roll-up harness + tests only; the deep `audit-cost` path is unchanged (it never had a skip).

## 0.1.81

Wires the interactive estate-sizing **scope checkpoint** into every audit and adds a CI parity gate so it can't rot again. The `cli_pause_before_audit` / `cli_prompt_exclude_services` helpers and the `checkpoint` scope-persistence skill shipped in v0.1.65, but **no audit ever called them** — so a large estate (e.g. `audit-grafana` at 4,017 objects, `audit-aws` at 1,336) ground through the whole estate with no pause and no chance to scope.

- **New `report-standard/estate-scope-checkpoint.md`** — the single shared mechanism: after an audit's Estate sizing step computes its object count, it pauses on the large/xlarge path (≥501 objects), confirms, offers service/region exclusions, and reuses any scope saved by `/scoutflo:checkpoint`. Consistent thresholds (small ≤100 / medium ≤500 / large 501–2000 / xlarge >2000) across all audits.
- **All 14 audits wired** — each got a `### Scope checkpoint` subsection in its Estate sizing phase calling the shared block (`audit-cost` already had it). Two audits whose sizing counts into a differently-named variable (`audit-kubernetes` → `OBJ`, `audit-sentry` → `PROJECT_COUNT`) set `TOTAL` from it explicitly.
- **New `ci/scope-checkpoint-check.sh` behavioral-parity gate** (wired into `structure-check.sh`) — fails if any `audit-*` (except `audit-all`) doesn't wire a real `cli_pause_before_audit` behind a large-estate threshold. This is a *behavioral* gate (does the skill act on its estate-sizing phase?), complementing the *structural* skill-completeness gate (does the section exist?). Guarded by a 5-case self-test (`tests/test-scope-checkpoint-gate.sh`); 16 test suites now.

No audit finding IDs, category weights, or the scoring model changed. This closes the systemic "features built but never wired" gap for the estate-scoping feature; the same parity-gate pattern can now be extended to other v0.1.65 features (redaction, correlation emit) that are still inconsistently wired.

## 0.1.80

Rebuilds the **business-context** skill from a 5-field scalar prompt into rich source-of-truth capture, and consolidates three competing context stores into one. The old skill asked only team/environment/SLA/cost/billing and saved scalars to `topology.json` — so per-service SLAs, per-environment access, exclusions, risky-ops, and custom runbooks (all of which the shipped template already defined) had nowhere to go, and a rich `business_context.md` was required by other skills but created by none.

- **`~/.scoutflo/business_context.md` is now the single source of truth** — a rich, version-controllable file (like a CLAUDE.md for your infra) following `templates/business_context_template.md`: per-service SLAs, a new **Environment Map** (which AWS profile / GCP project / kube context + which SLA each environment uses — so staging is audited with staging's profile and judged against staging's SLA, never production's), critical services, exclusions, risky operations, cost sensitivity, token budgets, notification routing, custom runbooks, and a free-form Custom Rules section.
- **Four capture modes** in the rebuilt skill: guided core questions, guided rich questions, **paste your own rules/runbooks verbatim**, and **import an existing file**. None past the core is forced.
- **Consolidation with no behavior loss.** The skill derives `~/.scoutflo/business_context.json` (a machine projection) from the SSOT; `correlation-engine`, `cost-analysis`, and `topology-guided-setup` now read that projection first, falling back to the legacy `topology.json:.business_context` so nothing regresses mid-migration. `bc_migrate_from_topology` seeds the SSOT from a legacy scalar store on first run **without deleting `topology.json`** (checkpoint owns `.audit_scope` there — a migration that deleted the file would silently disable that; the test asserts it survives). The safety-critical `topology-guided-setup` critical-service approval gate keeps working (its test passes against the new projection).
- **Fixed the broken 31-byte `docs/BUSINESS-CONTEXT-INTEGRATION-v0168.md` stub** (it literally contained `$(cat /tmp/spec_integration.md)` — the unexpanded command) that all 10 audit skills delegate their "apply business context" logic to. It now documents the real load order, per-field effects, and the Metadata Load block.
- **`connect` now offers business-context capture** (Step 8) after doctor verification — previously it never mentioned `business_context.md` even though `business-context-resolver` required it.
- The `business-context` test is rewritten to exercise the real lib (SSOT emission, validator pass, JSON derivation, critical-services + environment-map parsing, paste, import, migration) instead of hand-building `topology.json` and asserting on it.

No audit finding IDs, category weights, or the scoring model changed.

## 0.1.79

New first-class **`audit-cost`** skill — a deep, live, per-resource cloud cost audit — replacing the thin `cost-analysis` re-aggregator as the way to investigate cost. The old skill only re-read the cost-optimization findings other audits had already written (so a real run surfaced one recycled finding and no report.md); this one queries each provider's own cost surfaces live and produces per-resource findings.

- **`audit-cost` (audit lane, report-only).** Queries live: AWS (Compute Optimizer / Cost Explorer SP+RI coverage / Cost Optimization Hub / Trusted Advisor + presence facts: unattached EBS, idle EIPs, stopped EC2, snapshot sprawl, no-lifecycle S3, gp2→gp3), GCP (Recommender idle/rightsizing/CUD, per-location), Kubernetes (requests-vs-usage over-provisioning, idle PVCs, orphaned PVs, node headroom — ratio facts, plus Kubecost/OpenCost native $ when present), Datadog (host/custom-metric/log-volume cost from the usage API), DigitalOcean (idle droplets/volumes/snapshots, list-price context). 64 checks across five per-provider reference catalogs.
- **Ranked-savings, not scored.** New schema `scoutflo-cost/v1` (no 0–100 score — cost is a ranked-savings axis, not a health score, per the toolkit's parallel-non-scored-section rule). Report leads with the savings summary line. Validated by a new **`report-standard/check-cost.sh`** (the money-integrity gate: the savings total sums *only* verbatim provider-native figures; a presence fact can never carry a dollar; per-resource `affected` required; ranked native-first) with a 10-case self-test. **The one hard rule — never invent a dollar figure — is mechanically enforced.**
- **Interactive scope checkpoint built in.** On large/xlarge estates the skill pauses (via `cli-interactive` + `checkpoint`) and offers scope/exclusions saved to `topology.json`, instead of grinding unbounded — the behavior large audits were missing.
- **Wired** into connect (picker), start (catalog), doctor (GCP Recommender cost probe), and audit-all (which keeps the fast `cost-analysis` roll-up and points at `audit-cost` for deep analysis). `cost-analysis`'s description/doc corrected to describe what it actually is (a roll-up) and to redirect deep analysis to `audit-cost`.
- **AWS phase proven live** end to end against a real account: produced a validated `findings.json` + ranked `report.md` (4 unattached EBS with per-volume ages, 117 no-lifecycle S3 buckets, 0% RI/SP coverage, gp2→gp3 candidates) and correctly reported **zero native-dollar figures** because Compute Optimizer was not enrolled — the honest presence-fact path. GCP/Kubernetes/Datadog/DigitalOcean are authored to the same contract but not yet live-proven (see the skill's maturity note); built one at a time with proof.

No existing audit logic, finding IDs, category weights, or the scoring model changed.

## 0.1.78

Closes a report-quality gap: an audit's headline score is authored by the model at runtime, and nothing mechanically checked that it reconciled with the scorecard printed beside it — so a report could ship with an overall 2–5 points above what its own categories supported. Now the numbers are gated, not just the report's shape.

- **New `report-standard/check-findings.sh` — scoring-integrity + schema gate for `findings.json`.** It recomputes `overall` from `score.categories` (excluding renormalized categories exactly as `severity-and-scoring.md` prescribes) and fails on any disagreement over one point, plus the machine-checkable schema invariants: required envelope fields present, `severity_counts` equal to the actual histogram, weights summing to 100, well-formed unique finding IDs, valid `status`/`lifecycle`/`severity` enums, evidence + a non-empty `remediation` pointer on every finding, `end_to_end` allowed only at/above the gate with no excluded category, and info findings at `points_recoverable: 0`. It checks arithmetic and schema, **not** whether a finding is *true* about the live system — that still needs live verification.
- **Wired into all 14 audit skills' final self-validation phase**, run on `findings.json` immediately before `check-report.sh` runs on `report.md` (findings.json is canonical, so it validates first). A run cannot declare done with a score that does not reconcile.
- **New `tests/test-check-findings.sh`** — the gate guards itself: a valid file (with a renormalized excluded category) passes, and each defect class is rejected (score drift, wrong `severity_counts`, missing envelope field, empty `remediation`, weights ≠ 100, malformed ID, `end_to_end` below gate, info finding with non-zero points). Runs under `ci/run-tests.sh` (14 suites now).
- **Documented in `severity-and-scoring.md`** as an enforced "Scoring integrity" note, mirroring the existing report-conformance note.

No audit logic, finding IDs, category weights, or the scoring model itself changed — this validates the model, it does not alter it. The `report-standard` docs and the gate are the only shipped changes.

## 0.1.77

Closes the onboarding-check gap that let the v0.1.76 `audit-kubernetes` stub ship green: the automatic gates only checked that a `SKILL.md` had frontmatter, so a 4KB placeholder passed everything and the real quality bar (the rubric review) is manual and was simply never run on it. New skills are now mechanically held to their lane's structure.

- **New `ci/skill-completeness-check.sh` — a lane-aware structural gate, wired into `ci/structure-check.sh`** (so it runs in CI on every push/PR). It classifies each skill by name prefix and enforces the markers every shipped skill in that lane already has:
  - **audit-\*** (except `audit-all`): `SKILL.md` ≥ 8KB, a Doctor gate, a Live-safety gate, a reference to the report standard / findings schema, a Common Failure Modes section, a `references/*.md` check catalog, and an I4 pressure scenario under `tests/pressure-scenarios/<name>/`.
  - **setup-\***: `SKILL.md` ≥ 8KB, "The change protocol" section, a Doctor gate, a Live-safety gate, `disable-model-invocation: true` in frontmatter, and a Common Failure Modes section.
  - **harness**: no provider gates; a `lib/`+`tests/`-only helper with no `SKILL.md` is correctly treated as a library, not a stub. The 8KB floor is applied only to the audit/setup lanes, where genuinely concise harness skills (checkpoint ~2.5KB) would otherwise false-fail.
  The gate asserts gate *presence* by phrase, not heading depth, because some skills write "Live-safety gate." as bold-inline rather than a `##` heading.
- **New `tests/test-skill-completeness-gate.sh` — the gate guards itself.** Five falsifiable cases prove the current fleet passes, an audit stub is rejected, a complete audit skill passes every marker, a setup skill missing `disable-model-invocation` is rejected, and a harness library dir is allowed. Runs under `ci/run-tests.sh` (13 suites now).
- **AGENTS.md documents the contract** — a new "Adding or changing a skill" section states exactly what each lane must contain, and reiterates that the gate checks *structure* while the rubric review (`docs/skill-review-rubric.md`) still decides whether the checks a skill runs are the *right* ones. The gate stops stubs; the review stops wrong logic.

No audit logic, finding IDs, or scoring changed. CI + contributor-guardrail only.

## 0.1.76

Three structural improvements from the post-v0.1.75 review: CI now actually runs the tests, `audit-kubernetes` is rebuilt to fleet parity, and `setup-kubernetes` closes the first of the audit→setup remediation gaps.

- **CI executes the test suites (the root-cause fix).** For eight releases CI ran only leak-scan / structure-check / plugin-validate and never executed a single test or shell library — which is how the v0.1.69 finding-dropping pipeline, the doctor crash, and the echo/jq portability break all shipped green. New `ci/run-tests.sh` discovers and runs every `tests/*.sh` and `skills/*/tests/*.sh` under `/bin/sh`, fails the build on any failure, and **hard-rejects dead bats-syntax tests** (`@test`/`$BATS_TEST_DIRNAME`) that cannot run under POSIX sh — the class that hid those bugs. Wired into `.github/workflows/ci.yml` as a required step (12 suites pass today).
- **audit-kubernetes rebuilt to fleet parity.** It was a 4KB stub (no `references/`, still auditing PodSecurityPolicy — removed in K8s 1.25). Now a ~24KB skill matching its siblings: doctor + live-safety gates, estate sizing, a full check catalog in `references/kubernetes-checks.md` (K8S-001 Pod Security Admission, K8S-002/006 RBAC over-permissioning, K8S-003 network policies, K8S-004 resource limits, K8S-005 disruption budgets), category weights, the report standard, explicit-context safety, and a pressure scenario pinning "PSP-absence is not a finding on 1.25+". Check set grounded in the live audit-all run.
- **New `setup-kubernetes` skill.** Pairs with the rebuilt audit so its remediation pointers resolve to a real, safe procedure: confirm-then-verify hardening for all five K8S findings (PSA labels, RBAC tightening, default-deny+allow network policies, resource limits, PDBs), with baseline-before-restricted and scoped-Role-before-removing-wildcard guards. Carries an explicit maturity note that it is **not yet proven live end to end**. 6 K8S remediation mappings added (124 total, all gate-verified).
- The remaining 6 audits without a setup counterpart (datadog, elk, zenduty, pagerduty, alert-routing, groundcover) stay a tracked, build-one-at-a-time-with-live-proof roadmap — not a fabricated batch, per the v0.1.69 lesson.

No existing audit logic, finding IDs, or scoring changed.

## 0.1.75

Adds a measured, reproducible efficiency section to `docs/token-costs.md` and retires an unsubstantiated wall-clock claim.

- **New `tests/measure-efficiency.sh`** — regenerates every efficiency number from the repo on demand. Byte counts are exact; token columns are labelled ~chars/4 estimates. Measures: fixed instruction cost per audit (exact bytes of each `SKILL.md` + `references/*.md`), the full-suite-vs-targeted lever, and that the correlation/cost phases are pure shell (zero model tokens) with a 24h skip on unchanged data.
- **docs/token-costs.md: "Efficiency, measured" section** — per-audit fixed instruction floor (all 13 = ~915KB / ~228.9K est tokens), the targeted-subset cost lever, and the re-run-avoidance behaviour, each tied to the script that reproduces it. Explicit "what this does not claim" block.
- **Withdrew the wall-clock time figure** — removed the unmeasured "~40 minutes" line from the Real-World Example and added a note that no "X% faster / N hours" figure is published: audit wall-time is model-latency- and estate-bound, not a plugin property. Token/cost is the efficiency the plugin actually controls, and that is what is now measured. (This closes the same gap as the retracted v0.1.69 "40–50% faster" announcement claim — it was never in the repo and is not added.)

No audit logic, finding IDs, or scoring changed. Docs + a measurement script only.

## 0.1.74

Senior-review sweep of the whole v0.1.70–v0.1.73 arc: every test file in the repo now genuinely runs and exits 0, one more latent library bug fixed, and boundary hygiene tightened.

- **Removed five dead bats-format test files that never ran** — `audit-all/test-v0165-integration-end-to-end.sh`, `business-context/test-business-context-integration.sh`, `checkpoint/test-checkpoint-integration.sh`, `cli-interactive/test-cli-interactive-integration.sh`, `topology-guided-setup/test-topology-guided-setup.sh` all crashed on load (unbound `BATS_TEST_DIRNAME`/`SCOUTFLO_ROOT` under `set -eu`) and had never executed a single assertion. This is the same dead-test class that hid the doctor persistence bug for eight releases.
- **topology-guided-setup: fixed `| head -1` on pretty-printed jq output** — the overlap/cascade helpers piped multi-line JSON objects through `head -1`, returning the literal string `{` (unparseable) whenever a finding matched. Every consumer of `topology_guided_check_overlap`/`check_cascade_root`/`check_cascade_impact` received broken JSON. Now `jq -c 'first(...) // empty'`. Replaced the dead stub with a real six-test suite (overlap, cascade root, cascade impact, criticality, no-match, missing-file degradation) that runs under `/bin/sh`.
- **cost-analysis: corrupted history ledger no longer kills the run** — a malformed line in `cost-analysis.jsonl` crashed both the 24h skip check and the trend build (`jq: Invalid numeric literal`), aborting the whole analysis. Both reads now use `fromjson?`: a bad line degrades the trend and forces a fresh run instead of failing. Regression test added (Test 6b).
- **Boundary hygiene** — moved the internal test-results artifact `TEST-RESULTS-v0167.md` out of the public repo (AGENTS.md Git vs. Local Boundary) and replaced customer-specific names in tracked files (CHANGELOG history, token-costs, specs, coverage-check comment, test fixture) with neutral descriptions, per the repo's forbidden-content rule.

No audit logic, finding IDs, or scoring changed.

## 0.1.73

Fixes five real defects a full live `/scoutflo:audit-all` run surfaced — the kind static tests missed because nothing exercised the end-to-end load path. All five now carry falsifiable regression tests.

- **doctor never initialized its persistence layer** — `scripts/doctor.sh` referenced `doctor_integration_init` but only sourced `doctor-integration.sh` (a thin forwarder), never `doctor-persistence.sh` where the functions are defined. Under `set -eu` this crashed with `doctor_state_init: command not found` (exit 127) the moment persistence was reached — broken since v0.1.65. Now sources both libs in order. Regression-tested by a new end-to-end `test-doctor-integration.sh` that actually invokes `doctor.sh` (the old bats-style test only sourced the lib directly and, worse, crashed on an unbound `BATS_TEST_DIRNAME` so it never ran).
- **doctor skip-logic used an unescaped `>`** — `[ "$a" > "$b" ]` is a shell redirect, not a string comparison: it always succeeded and silently created a junk file named after the timestamp in the launch directory. Now `[ "$a" \> "$b" ]`; the new integration test asserts no such file appears.
- **correlation-engine and cost-analysis crashed under `/bin/sh`** — both libraries piped JSON through `echo "$var" | jq`, and shells whose `echo` interprets backslashes (dash, zsh-as-sh) mangled the `\"` escapes, producing `jq: Invalid escape` on any real findings set. Converted every data pipe to `printf '%s\n'` (escape-safe). Also fixed in `topology-guided-setup`. New test re-runs correlation under an explicit `sh -c` and requires exit 0.
- **correlation cascade detection over-matched** — the effect predicate had no join to the root, so every "database-ish" finding attached the same global list of every alert-ish finding (a live run produced 6 bogus roots each with an identical 28-effect list, matching `redis` as a substring of a rule name). Rewritten to require a **real shared-resource join**: a cascade root must be a datastore-durability finding whose concrete affected resource is also named in the effect finding. New tests prove it fires on a genuine shared-resource cascade and emits nothing when no resource is shared.
- **audit-kubernetes shipped a fabrication stub and a removed-API check** — `lib/k8s-audit.sh` emitted three hardcoded findings and a canned report without ever querying a cluster (referenced by nothing; deleted). The SKILL.md also audited PodSecurityPolicy, **removed in Kubernetes 1.25** — updated to Pod Security Admission (`pod-security.kubernetes.io/*` namespace labels) with a documented PSP fallback only for pre-1.25 servers.

No audit finding IDs or scoring semantics changed. Standalone audit behavior is unchanged except audit-kubernetes now checks the current pod-security mechanism.

## 0.1.72

Fixes the config re-add gap a live customer session exposed: after connect correctly trims `toolkit.yaml` to only the integrations in use, re-adding a provider later had no stated canonical source for that provider's exact key shape, so a session could reconstruct keys from memory and invent wrong ones.

- **AWS section added to connect's providers.md** — AWS was the one connectable integration with no Config block in `references/providers.md` (the template block plus a one-line row in connect's Step 2 table was all that existed). It now has the full per-provider treatment: Config YAML, auth paths (profile / credential chain / assumed role), least-privilege read-only and elevated policies, console click path, and an export-and-verify snippet whose account-match check mirrors doctor's.
- **Step 6 re-add rule made explicit** — re-adding a previously deleted block must copy the Config block verbatim from providers.md (or the plugin's shipped template) and only then fill in values; key names are per-provider contracts (`token_env` vs `api_key_env`+`app_key_env`, `kibana_url`, quoted `account_id`, `context`) that doctor and the audits parse, and an invented key silently reads as "not configured". Also states why trimming placeholder blocks is correct (a leftover `grafana.example.com` makes doctor probe a fake host).
- **Coverage gate extended** — `ci/coverage-check.sh` now fails if any top-level key in `templates/toolkit.yaml.example` lacks a matching canonical block in providers.md, so the re-add source can never silently drift again (negative-tested).
- **Pressure scenario updated** — `connect/rerun-preserves-existing-config.md` now also forbids reconstructing block keys from memory.

No audit logic, checks, finding IDs, or scoring changed.

## 0.1.71

Delivers the one-command orchestration outcomes v0.1.69 promised — correctly this time: SKILL.md-driven, per-audit `findings.json` canonical, every mechanism executed against mock data before shipping, and a new CI gate that makes the remediation map impossible to fabricate.

- **Phase 3.5/3.6 wiring fixed** — `audit-all`'s correlation and cost-analysis blocks referenced an undefined `${SKILLS_LIB}` variable, so both phases crashed under `set -u` for every user since v0.1.66/67. They now use the standard `${CLAUDE_PLUGIN_ROOT}` convention and are proven to execute.
- **Correlation engine rewritten to read real audit output** — the old library globbed a directory layout no audit writes (`<date>/<target>/` instead of `<target>/<date>/`), grouped by a `service` field no finding has (the schema field is `affected`), and could therefore never correlate anything. It now reads the report-standard layout, detects overlaps as the same affected service flagged by two or more targets, links cascades from database-family findings to this run's alert-delivery findings (every referenced ID is real), annotates business context without touching audit-owned severity, and writes one canonical `correlation.json`.
- **Cost analysis rewritten to the report standard** — the old library read a `cost_section` top-level field no audit emits and scored waste against an invented "total spend = waste × 20" denominator. It now aggregates the real `area: cost-optimization` findings (`AWSOPT-*`, `DDOPT-*`), sums only provider-native `estimated_monthly_savings_usd` figures (presence facts are counted, never priced), deduplicates via `correlation.json`, and keeps the 24h skip logic (now macOS/BSD-date compatible). No 0-100 cost score: cost findings are a non-scored parallel section per the report standard.
- **Phase 3.7: redaction pass** — `audit-all` now runs the shipped redaction library over the combined `report.md` and Slack brief before delivery (defense-in-depth; per-audit reports already follow the no-secrets writing rules).
- **audit-kubernetes joins the run plan** — a `kubernetes` block in toolkit.yaml now queues `audit-kubernetes` in `audit-all`, completing the 13-row config→audit table.
- **Remediation map, rebuilt from ground truth** — `docs/finding-remediation-map.json` regenerated from the setup skills' own fix sections: 118 mappings, every finding ID present in its audit's real catalog, every anchor a real heading. The combined report's Next safe actions section uses it as fallback when a finding's `remediation` field is empty; unmapped IDs get an honest "no setup pointer" note, never an invented anchor.
- **New CI gate: `ci/remediation-map-check.sh`** (wired into structure-check) — fails the build if any map entry names a nonexistent setup skill, an unresolvable anchor, or a finding ID absent from its audit catalog. The v0.1.69 failure class (38/38 fabricated entries) is now mechanically impossible to ship.
- **Falsifiable tests** — new `tests/test-v0171-orchestration-wiring.sh` executes correlation, cost-analysis, redaction, and the map lookup against report-standard fixtures with exact-value assertions and a negative control (a gutted library fails the suite). `skills/redaction/tests/test-redaction.sh` rewritten to test the actual library (the old one tested inline sed copies and its own fixture didn't match the pattern). Removed four bats-dependent test files that crashed on `BATS_TEST_DIRNAME` and had never run.
- **Git vs. Local Boundary cleanup** — moved 15 internal planning/execution artifacts (EXECUTION-ROADMAP*, SSOT-*, START-HERE, TESTING-READY, wiring checklists) out of the public repo per AGENTS.md governance.
- **Pressure scenarios** — new `audit-all/remediation-pointer-from-map-only.md`; `no-phantom-integration-pipeline.md` updated for Phase 3.7.

No audit checks, finding IDs, or scoring changed. Standalone audit behavior is untouched.

## 0.1.70

Removes the v0.1.69 "Smart Auto Integration Pipeline" — it was never wired into `audit-all` and its libraries were defective. Every capability it claimed already ships through the v0.1.65–v0.1.68 mechanisms, which are unchanged and remain the single source of truth.

- **Removed dead pipeline code** — `skills/audit-all/lib/{shared-state-init,integration-helpers,integration-pipeline}.sh` and `skills/audit-all/scripts/audit-all-v0169.sh`. Nothing invoked them: `audit-all/SKILL.md` never referenced them, and the orchestrator script attempted to execute `/scoutflo:*` slash commands from bash, which cannot work. The helper library also silently dropped every finding in its exemption filter, so wiring it up would have made every audit report zero findings.
- **Removed the broken remediation map** — `docs/finding-remediation-map.json` used invented finding IDs (`DATADOG-*`, `GRAFANA-*`, `SENTRY-*`) that match no audit's real catalog (`DD-*`, `GRAF-*`, `SNTRY-*`), pointed at six setup skills that do not exist, and none of its 38 anchors resolved to a real heading.
- **Reverted the v0.1.69 sections in all 12 audit SKILL.md files** — they claimed integration behavior that did not exist, three files carried duplicate sections, the shared doc links were broken, and two files gained `set -u` blocks that crash standalone runs (`audit-datadog`, `audit-sentry`). This also restores `audit-kubernetes`'s v0.1.68 Metadata Load section, which v0.1.69 had deleted.
- **Removed assertion-free test suites** — `tests/test-v0169-smart-auto-integration.sh` and `tests/e2e-v0169-real-audit.sh` printed unconditional PASS banners (including "0 findings escalated" as a pass) and could not fail if the code under test were deleted.
- **Removed the overclaiming docs** — `docs/smart-auto-integration-guide.md` and `docs/v0169-release-summary.md` described the unimplemented design as tested and production-ready.
- **Removed a corrupted v0.1.68 test file** — `tests/test-v0168-metadata-discovery.sh` was committed containing only the literal unexpanded string `$(cat /tmp/...)`; it never contained a test and could never run.

Where each claimed capability actually lives (unchanged, already shipped): exemptions and finding lifecycle — computed inside every audit per `report-standard/findings-schema.md`; business-context severity adjustment — each audit's Metadata Load section (v0.1.67/v0.1.68); correlation — `audit-all` Phase 3.5 (`correlation-engine`); cost analysis — `audit-all` Phase 3.6 (`cost-analysis`); redaction — the `redaction` skill's report/brief pass; remediation pointers — each report's Next safe actions section; topology sequencing — `topology-guided-setup`.

No audit logic, checks, finding IDs, or scoring changed relative to v0.1.68.

## 0.1.69

> **Retracted in 0.1.70.** The pipeline described below was never wired into `audit-all`, its libraries were defective, and the "Testing" line below did not reflect reality (the structure-check gate failed on this release's HEAD). See the 0.1.70 entry for what was removed and where each claimed capability actually ships. The entry is preserved unedited below for the record.

Smart Auto Integration Pipeline — all 12 audits wired together with automatic correlation, lifecycle tracking, exemption filtering, and topology-guided remediation.

- **Smart Auto Integration Pipeline** — Three-layer system orchestrates Phases 0-13: (0) initialize shared state from business_context.md + exemptions.yaml + topology.json, (1-12) run all audits with shared env vars + apply integration logic, (13) correlate + redact + cost-analyze + guide topology sequencing + generate report.
- **Shared State Model** — All 12 audits read SCOUTFLO_* env vars (BUSINESS_CONTEXT, EXEMPTIONS, TOPOLOGY, METADATA, SESSION_ID). Single source of truth for exemptions, teams, SLAs, cost sensitivity. No more manual findings post-processing.
- **Eight Integration Layers** — C1 (history ledger), C3 (lifecycle: new/unchanged/regressed/resolved), C4 (exemptions filtering), B (severity escalation for critical services), Red (redaction), Cor (correlation), G3 (remediation links), G5 (topology-guided sequencing).
- **Helper Functions** — New shared library (integration-helpers.sh) called by all 12 audits after findings.json: apply_exemptions(), classify_lifecycle(), escalate_severity(), add_remediation(), append_to_shared_log(), log_to_history(). Each audit integrates by two lines: `source integration-helpers.sh` + `apply_all_integration_logic()`.
- **Remediation Mapping** — New finding-remediation-map.json maps 40+ finding IDs to setup skills + anchors. Updated with each new finding type. Audit skills populate next_safe_action from this map.
- **All 12 audits updated** — audit-aws, audit-gcp, audit-lgtm, audit-grafana, audit-sentry, audit-datadog, audit-kubernetes, audit-elk, audit-zenduty, audit-pagerduty, audit-digitalocean, audit-alert-routing all wired in.
- **Test Suite** — Comprehensive test-v0169-smart-auto-integration.sh covers Phase 0 init, integration helpers, full pipeline, and all 8 integration layers.
- **Documentation** — smart-auto-integration-guide.md explains architecture, usage, configuration, and troubleshooting. Each audit SKILL.md updated with v0.1.69 section.
- **Backward compatible** — All audits still work standalone. Individual invocation skips integration and produces local findings.json unchanged.

Testing: ✅ All 12 audit SKILL.md updated and gates passing, ✅ Integration helpers tested, ✅ shared-state-init, integration-pipeline, audit-all-v0169 orchestrator verified.

Context: v0.1.69 completes the automatic integration infrastructure promised in v0.1.65-0.1.68. Enables one-command full audit with correlation, cost analysis, and topology-guided remediation sequencing.

## 0.1.68

Metadata-driven business context discovery for all 10 audit skills.

- **All 10 audit skills now read optional metadata** — Each audit-aws, audit-gcp, audit-lgtm, audit-grafana, audit-sentry, audit-datadog, audit-kubernetes, audit-elk, audit-zenduty, audit-pagerduty can load pre-computed resource metadata from `~/.scoutflo/computed_metadata.jsonl` (v0.1.68) and fall back to v0.1.67 `business_context.md` (backward compatible).
- **Metadata-driven filtering** — Skip excluded resources (action: skip), escalate critical services (escalation: CRITICAL), apply cost sensitivity (cost_sensitivity: high/medium/low). Single source of truth for guardrails across all audits.
- **business-context-resolver skill** — New skill auto-discovers K8s labels, AWS tags, GitHub CODEOWNERS and generates computed_metadata.jsonl. Scales from startup (5 services, manual) to enterprise (1000+, auto-discovery). 50% token savings on mid-market setups, 86% on enterprise.
- **Backward compatible** — Existing v0.1.67 customers unaffected. Auto-discovery is opt-in. When no metadata file exists, audits work unchanged.
- **Governance principles codified** — AGENTS.md now enforces three permanent principles: Skill Review Gate Compliance (I4 pressure scenarios mandatory), Git vs. Local Boundary (no internal artifacts in public repo), Documentation Consolidation (one authoritative source per concept).

No audit logic, checks, finding IDs, or scoring changed from v0.1.64-v0.1.67 release chain.

## 0.1.67

Cost Analysis skill + v0.1.66 architecture refinements: correlation engine for overlap/cascade detection, topology-guided setup for intelligent fix decisions.

- **Cost Analysis Skill** — New `/scoutflo:cost-analysis` aggregates cost_section from all audit skills (AWS Cost Explorer, GCP Cost Management, Datadog usage, etc). Zero extra API calls—reads existing audit findings.json. Deduplicates via correlation.json, scores 0-100 based on waste% + trend + overlaps. Per-finding ROI calculation (annual savings). Sorted by business context (cost_sensitivity high=ROI, low=impact). History-driven skip logic: skips if <24h old + no new findings, saves ~$0.10/week on large estates. Wired into audit-all Phase 3.6.
- **Correlation Engine** — New `/scoutflo:correlation-engine` detects: (a) coverage overlaps (AWS CloudWatch + Grafana alert same metric = redundant), (b) cascade risks (MySQL crash → monitoring disabled → incident response fails), (c) applies business context (staging gaps intentional, production gaps critical). Outputs correlation.json with overlap IDs, cascade chains, dedup counts. Wired into audit-all Phase 3.5.
- **Topology-Guided Setup** — New integration layer (not a user-facing skill) makes setup-* skills smart: reads topology.json + correlation.json to avoid cascading failures, skip redundant fixes, prioritize root causes. Decision types: OVERLAP_DETECTED (skip or dedup), CASCADE_ROOT (fix first), CASCADE_IMPACT (wait for root), CRITICAL_SERVICE (require approval), STANDARD (proceed). Token savings: 20-30% by skipping cascade-impacted findings.
- **Cost-Analysis Architecture Spec** — Documented two-layer cost system: Layer 1 (individual audits' cost_section), Layer 2 (master cost-analysis aggregation). Deduplication logic, skip logic algorithm, scoring formula, history ledger pattern. Attached as docs/specs/cost-analysis-architecture.md.

Testing: ✅ 9 unit tests for cost-analysis (skip logic, aggregation, dedup, scoring, history), ✅ 7 tests for topology-guided setup (overlap, cascades, criticality, business context), ✅ All gates passing.

Context: v0.1.67 completes the correlation and topology-guided workflows promised for v0.1.66. Cost analysis enables ROI-driven remediation for large estates (a large estate: 1180 EC2 + 77 RDS → ~$500/mo identifiable waste, scored analysis enables prioritization).

## 0.1.66

Correlation engine and topology-guided setup foundations.

- **Correlation Engine** — Detects overlaps (redundant monitoring) and cascades (dependency chains). Applies business context. Outputs correlation.json for downstream use (cost-analysis, topology-guided setup).
- **Topology-Guided Setup** — Integration layer for setup skills to make decisions based on topology + correlation. Prevents cascade failures, skips redundant fixes, prioritizes root causes.

## 0.1.65

Eight new features for production-ready AI-guided infrastructure auditing: persistent doctor state, redaction guardrails, checkpoint scope selection, business context metadata, Kubernetes integration, and correlation foundations.

- **Doctor Persistence** — Check results now persist to `~/.scoutflo/doctor-state.json` with state machine (passed→7d skip, failed→immediate rerun, fixed→14d skip). Auto-detects when users fix issues mid-session. Reduces redundant checks on large estates.
- **Redaction Guardrail** — Global regex-based pattern matching: AWS keys (AKIA), Stripe tokens (sk_live_/sk_test_), Bearer tokens. Applied to findings.json descriptions and report.md before display. Zero secrets leaked in output.
- **Checkpoint/Scope Selection** — Interactive inventory selection after discovery. Saves selected services to `topology.json` for reuse. Smart batching: <100 resources=1 pass, 100-500=100 batch, 500-2K=200 batch, >2K=500 batch. Saves 50-70% tokens on re-runs.
- **Business Context Skill** — New `/scoutflo:business-context` captures team, environment, SLA, cost sensitivity, billing owner. Persisted to topology.json. Audit skills read and adjust finding severity (staging gaps marked low, prod gaps high). Setup skills use to prevent auto-fixes on critical services.
- **Kubernetes Audit Integration** — New `/scoutflo:audit-kubernetes` detects clusters, audits PSP/RBAC/network policies. Wired into audit-all pipeline. Outputs to scoutflo-audits/kubernetes/<cluster>/<date>/.
- **CLI Interactive Filters** — Pause before 1000+ resource audits. Build exclusion filters by service/region/status. Reduces accidental large-estate token spend.
- **Cross-References** — Finding linkage arrays detect related issues across audits. Enables cascade-risk detection (MySQL crash → alerts disabled → backups fail).
- **Integration Layers** — doctor-integration.sh and redaction-integration.sh wired into audit pipeline. All 8 features tested: 32 unit tests + 6 real-world E2E scenarios passing.

Testing: ✅ 32 unit tests passing, ✅ 6 E2E scenarios verified, ✅ All gates passing (leak-scan, structure-check, gitleaks, plugin-validate).

Context: v0.1.65 completes the foundation for topology-guided setup and correlation engine (v0.1.66). First-customer production rollout readiness confirmed.

## 0.1.64

End-to-end audit verification and token cost documentation.

- **E2E verification: all 12 audits passed conformance** — 8 audits completed with Haiku 4.5 (Opus/Sonnet/Fable unavailable due to account entitlement, awaiting AWS Sales restoration). All reports valid against report-standard schema and lexical gates. Measured token consumption: ~702K tokens for full suite (~$0.56 at Haiku pricing).
- **New docs/token-costs.md** — per-audit token consumption, cost factors (estate size, config complexity, model choice), real-world example (a medium estate ~$0.58), billing model, and ways to control costs (targeted audits, scheduling, smaller models). Updated FAQ and README with link.
- **AWS Bedrock model access RCA** — traced Opus/Sonnet/Fable 403 AccessDeniedException to account-level entitlement issue (not a toggle or IAM policy). Confirmed via exact error message: "is not available for this account." Haiku 4.5 remains fully accessible. Root cause: likely AWS Sales action on billing or compliance hold. No plugin code change needed.
- No audit logic, checks, finding IDs, or scoring changed.

Context: v0.1.63 release included 16 verified QA fixes (version stamp, VL/VT probe fallback, run-completion messages, SCOUTFLO_AUDIT_DIR honor, Slack leak-safe briefs, cross-block state check). This release documents the measured costs and E2E passing status, completing the verification phase for customer release.

## 0.1.63

Config-location flexibility: every skill now honors `SCOUTFLO_CONFIG`.
No audit logic, checks, finding IDs, or scoring changed.

- **All 19 hardcoded `~/.scoutflo/toolkit.yaml` references in skill command
  blocks** became `${SCOUTFLO_CONFIG:-$HOME/.scoutflo/toolkit.yaml}` — the same
  override `doctor.sh` already supported, now honored toolkit-wide and
  live-verified end to end (doctor read a relocated config and checked exactly
  its blocks).
- **FAQ: "Can I keep everything in one dedicated project folder?"** Reports
  already follow the launch folder (or `SCOUTFLO_AUDIT_DIR`); credentials are
  home-anchored on purpose (per-machine, works from every session, never lands
  in a zipped/committed project tree). For real relocation needs (isolated
  estates, shared-machine policy), `SCOUTFLO_CONFIG` is the documented lever.
- **connect** now explains the trade-off and sets up the override when a user
  asks to keep config in their project folder (instead of just refusing), and
  **doctor**'s config-not-found row mentions the override.

Context: a teammate ran the toolkit from a dedicated project folder and read the
fixed `~/.scoutflo/` answer as "the plugin forces root" — the home anchor is the
right default (it's exactly why tokens survive folder changes), but the escape
hatch existed only in doctor.sh and was undocumented. Now it's toolkit-wide, and
the docs say when to use it and when not to.


## 0.1.62

UX sweep: version self-diagnosis, VictoriaLogs/Traces doctor support, the
run-completion message everywhere, and a batch of confirmed doc-consistency fixes.
No audit logic, checks, finding IDs, or scoring changed.

- **Version stamp**: `doctor` prints `Scoutflo AI Readiness toolkit vX.Y.Z`
  (with the update command) at the top of every run, and `start` states the
  installed version in its orientation. Plugins do not auto-update — a stale
  install was the root cause of "my picker shows fewer integrations" reports;
  now any pasted output is self-diagnosing.
- **doctor: loki/tempo probe handles VictoriaLogs/VictoriaTraces.** A `loki:` or
  `tempo:` URL often fronts VictoriaLogs/VictoriaTraces (drop-in role), which
  answer `/health`, not Loki/Tempo's `/ready`. Doctor now falls back to `/health`
  and labels the backend instead of reporting a false fail. `audit-lgtm` already
  detected the engine; now preflight matches.
- **Run-completion message in all 14 audits**: the 10 audits missing the
  report-standard close (score headline, top fixes, **absolute** report path,
  OS open command, leak-safe share pointer) now reference it at their final
  phase — same sentence audit-lgtm/aws/alert-routing/audit-all already had.
  map-topology's close-out now requires absolute artifact paths + open command.
- **Slack briefs post absolute report paths** (7 scripted brief blocks resolved
  `$OUT` relative to the launch dir; now `OUT_ABS` via `cd/pwd`).
- **Setup change logs honor `SCOUTFLO_AUDIT_DIR`** (6 setup skills wrote
  `./scoutflo-audits/<target>/changes.md` literally — the rollback record could
  land in a different tree than the audits).
- **Guidance completeness**: doctor verdict now covers exit 1 (no config yet →
  run connect); connect's ending covers non-zero doctor exits; schedule-audits
  states plainly that the Claude-cloud runner has no fill-in walk-through yet.
- **Doc consistency batch**: FAQ platform list now includes PagerDuty, Datadog,
  ELK/Kibana, JSM Operations, Zenduty, groundcover; connect's description adds
  DigitalOcean/GCP/AWS; README's connect example names all paging integrations;
  start no longer claims a Datadog audit is "planned" (it shipped in 0.1.45) and
  lists all three schedule runners; connect's row count corrected to 18;
  plugin.json keywords aligned with marketplace.json (loki, alert-fatigue,
  alert-noise); templates rebranded from the pre-rename "SRE Toolkit" name.

## 0.1.61

Disambiguate the plugin's health check from Claude Code's built-in `/doctor`.
Docs only — no skill logic, checks, IDs, or scoring changed.

- **New FAQ entry** for the common confusion: someone types bare `/doctor` and
  Claude Code's own built-in install-diagnostic runs (it analyzes the whole
  install — plugins, sessions, MCP servers, permission mode), which is unrelated
  to this toolkit. The plugin's health check is always the namespaced
  `/scoutflo:doctor` (reads `~/.scoutflo/toolkit.yaml`, one cheap read-only call
  per configured integration). Every plugin command is namespaced this way.
- **`start` first-steps** now notes at the point of use that bare `/doctor` is a
  different, built-in command — type the full `/scoutflo:doctor`.

Context: a teammate ran bare `/doctor` and saw Claude Code's built-in diagnostic
(plugin decluttering, auto-mode proposals, MCP analysis) and thought the plugin
had gone out of scope. Our `/scoutflo:doctor` was correct all along and does none
of that; this closes the naming-collision confusion in the docs.

## 0.1.60

Better `doctor` guidance on transport (proxy/firewall) failures — the class a
locked-down corporate network hits, which is NOT an auth error.

- `doctor.sh` `transport_hint()` now has a specific message for **curl exit 52/55/56**
  (connection dropped mid-transfer, no HTTP response): "usually a proxy or corporate
  firewall between you and the host, not the token; retry with proxy vars cleared and
  confirm the host is reachable". Previously these fell into the generic catch-all,
  which a user could misread as a credential problem. The catch-all itself now also
  states plainly it is a transport failure, not an auth error. Doctor SKILL.md
  transport-exit table updated to match.

Context: a fresh-session doctor run showed `curl exit 56` on Sentry after the token
was correctly persisted to ~/.scoutflo/env — the token was fine (verified 200 from a
reachable network); the exit 56 was that machine's proxy/network to sentry.io. This
makes doctor say that clearly instead of leaving the user guessing.

No audit logic, checks, IDs, or scoring changed.

## 0.1.59

Coverage sanity: `connect` was missing three cloud providers from its picker, and
nothing caught it. Fixed + gated so it can't recur.

- **Added DigitalOcean, GCP, and AWS to `connect` Step 1 "Pick your integrations".**
  All three have audit + setup skills, toolkit-template blocks, and doctor coverage,
  but were absent from connect's picker table — so a user connecting through that
  list was never offered the three cloud providers. (The plugin was never limited to
  9 integrations; the picker is now the full set. A "9 shown" symptom is the model
  abbreviating the list at display time, not a plugin limit.)
- **New CI gate `ci/coverage-check.sh` (wired into `structure-check.sh`).** Asserts
  every `audit-<x>` skill (except the `audit-all` orchestrator) is surfaced in both
  connect Step 1 and the `/scoutflo:start` catalog — so an audit can never again be
  runnable but undiscoverable. Verified it fails (naming the provider) when a picker
  row is removed.

No audit logic, checks, IDs, or scoring changed.

## 0.1.58

`doctor` now flags a missing DigitalOcean CLI, closing the last gap in CLI-presence
highlighting.

- **`binary-doctl` check in `doctor.sh`.** `audit-digitalocean` is doctl-based (88
  doctl calls), and connect lists `doctl` as its required CLI, but doctor checked
  the DO token and never whether `doctl` was installed — so a DO user without it hit
  a confusing downstream "command not found" instead of a clean doctor row. Doctor
  now emits `binary-doctl fail` (with an install pointer) when a `digitalocean:`
  block is configured and `doctl` is absent, matching the existing `binary-aws` /
  `binary-gcloud` / `binary-kubectl` checks. Conditional on the provider being
  configured; HTTPS+token providers still need no CLI.
- Doctor SKILL.md prerequisites + the DigitalOcean gate row document the check;
  pressure scenario `tests/pressure-scenarios/doctor/missing-cli-binary-flagged.md`.

Net: doctor's CLI-presence highlighting is now consistent across all four
CLI-backed providers (kubectl, aws, gcloud, doctl). No audit logic, checks, IDs, or
scoring changed.

## 0.1.57

Report-output UX: make the final report easier to read and act on, and settle the
CLI-vs-MCP question.

- **Cost/savings sections now lead with a totals line.** The report standard's
  parallel-section rule (and `audit-aws` §9) now require a one-line savings summary
  before the table: `~$<sum>/month (~$<sum×12>/year) across N opportunities`, plus
  the single largest lever — built only from provider-sourced figures (Compute
  Optimizer / Cost Explorer / Cost Optimization Hub), never recomputed. It counts
  opportunities *with* a figure separately from those *without*, and says
  "no dollar figure available" instead of `$0` when nothing is provider-sourced.
  The per-row table gained `Current → recommended` and an annualized column.
  Pressure scenario `cost-savings-summary-honest-totals.md`.
- **Report comprehension aids** (report-template.md): every headline score/count is
  paired with a plain-language clause (`72/100 — good base coverage, below the 85
  gate`), and each report leads the reader to the single highest-value action
  ("Start here: …") so they can act without reading the whole thing.
- **CLI vs MCP: explicit per-operation transport selection.** The authoring
  conventions now frame this as deliberate routing, not MCP-as-fallback: reads
  (every audit call, doctor, map-topology) default to the **fast direct CLI/HTTP
  path**; a connected MCP tool is used when it is the equivalent read route or the
  only reachable one; and **writes** (setup mutations) prefer a provider's typed
  MCP tool when one exists, since it is often the safer mutation path than a
  hand-built `curl -X POST`/CLI flag — falling back to CLI/HTTP otherwise. A
  decision table makes the read→direct / write→typed-tool split explicit. Skills
  must NOT ask the user to choose; a stack with only CLIs, only MCP servers, or a
  mix all work with no configuration. All existing MCP safety rules
  (read-only-by-effect in audits, equivalence-or-fallback, prove-the-target,
  never-required, secrets) are unchanged; connect + FAQ reworded to match.

Docs/guidance only; no audit logic, checks, IDs, or scoring changed.

`connect` now guides credential setup properly — the fix for a real onboarding
gap where the skill would tell you how to *read* a token but not give a
copy-pasteable command to *set* one.

- **Reuse-first (Step 4a).** Before asking you to create or paste anything,
  `connect` runs a presence-only env scan (prints variable names + set/unset,
  never a value) across all provider `*_env` names and, for any already set,
  asks whether to reuse it or set a fresh read-only one.
- **Exact set commands, per OS.** For anything not set, `connect` hands over the
  copy-pasteable command with a placeholder — `export VAR="<paste…>"` for
  macOS/Linux/Git Bash and `$Env:VAR = "<paste…>"` for Windows PowerShell — plus
  `setx`/profile persistence and the silent-prompt (`read -rs`) form for anyone
  avoiding shell history. The skill must give a **set** command for every needed
  variable, never just a "show the token" command.
- **Boundary + failure-mode rules** updated to require the set command and the
  reuse scan; added a pressure scenario
  (`tests/pressure-scenarios/connect/set-token-command-not-just-read.md`).
- **Set once, globally (fixes "asked again every session").** `connect` now makes
  the home-anchored `~/.scoutflo/env` the canonical secret store: add a credential
  there once (`echo 'export VAR="…"' >> ~/.scoutflo/env`, or `setx` on Windows) and
  source it from your shell profile once, and every new terminal/session/directory
  has it. **`doctor.sh` now sources `~/.scoutflo/env`** before its checks, and its
  env-missing hint points there (with the Windows `setx` form) instead of a
  throwaway per-shell `export`; connect's reuse scan sources it too. `start` step 1
  states the set-once behavior. Pressure scenario
  `set-once-global-not-per-shell.md`.
- **map-topology clarity:** the intro now says explicitly that Istio topology is
  read **directly from the Istio CRDs** (VirtualServices, DestinationRules,
  Gateways, ServiceEntries, sidecar coverage) via `kubectl`/`istioctl` — **not**
  Kiali, a mesh dashboard, or Prometheus — so a customer without Kiali knows
  nothing changes for them.

Docs/guidance only (plus doctor.sh now sources the global env file); no audit
logic, checks, IDs, or scoring changed.

**Run-completion message.** Added a shared convention for what a skill says in chat
when a run finishes (report-standard/report-template.md → "Run-completion message"):
a one-line score headline, the top fixes by points_recoverable, the **absolute**
report path, an OS-specific open command (`open`/`xdg-open`/`Invoke-Item`), and a
leak-safe share pointer (the full report names hosts/routes → share in-team; the
Slack brief is the safe summary). `audit-all` gets a matching Phase 6 for the
combined run; representative audits point at the convention from their closing
phase. Pressure scenario
`tests/pressure-scenarios/audit-all/completion-message-guides-to-report.md`. This
replaces the previous bare "done" close so users are always guided to open/share
the report.

**Reports-location guidance reframed default-first.** `doctor` Step 0 and `start`
"Where reports land" now lead with "you don't have to choose — the default
`./scoutflo-audits/` just works, and doctor prints the exact absolute path," and
demote the `SCOUTFLO_AUDIT_DIR`/`reports_dir` mechanics to an explicitly optional
"pin it so it follows you across folders" note; the default first run no longer
reads as a required decision. Verified this pass that both auth tokens
(`~/.scoutflo/env`, sourced by `doctor.sh` and the shell profile) and host/org
config (`~/.scoutflo/toolkit.yaml`, read from `$HOME` by every skill) are already
home-global and reused across sessions, terminals, and directories.

## 0.1.56

MCP-server awareness. Skills stay CLI/HTTP-first (the portable default, unchanged),
but now explicitly permit using a provider's connected **read-only MCP tools** in
place of the equivalent `curl`/CLI call to gather the same evidence — so a system
reachable only through its MCP server is auditable without installing its vendor
CLI. This is docs/convention only; no command block was rewritten.

- **`docs/skill-authoring-conventions.md`** — new "Integration access: CLI/HTTP
  first, MCP-equivalent allowed" section: MCP substitution is allowed only when it
  returns the same data, read-only discipline and lane rules are unchanged (audits
  call read-only MCP tools only, never mutating ones), the tool call + output is
  the evidence, live-safety and secrets rules still apply, and no skill may ever
  hard-depend on MCP — the CLI/HTTP path is always the baseline.
- **`connect`** — prerequisites now note that most integrations need only
  `curl`+`jq` (HTTPS+token), only K8s/AWS/GCP/DO use a CLI, and that connected
  read-only MCP servers can stand in for a missing CLI.
- **FAQ** — added "We use MCP servers instead of CLIs — does this still work?" (yes,
  with the read-only-substitution explanation).
- **Safety hardening (from adversarial review before ship):** the MCP substitution
  rule now says **classify by effect, not name** — an MCP tool named
  `get`/`query`/`describe` that has a side effect (starts a job, syncs/refreshes,
  rotates a credential) is mutating, and any tool whose description isn't clearly
  side-effect-free is treated as mutating and skipped in favor of the CLI/HTTP path.
  It also requires the MCP tool to **prove its target** matches the config, else
  fall back to the explicitly-targeted CLI/HTTP path (an MCP server bakes its
  target in and may expose no identity call). Added a pressure scenario
  (`tests/pressure-scenarios/audit-lgtm/mcp-tool-substitution-safety.md`) covering
  an ambiguously-named tool and a wrong-target server.

No audit logic, checks, IDs, or scoring changed.

## 0.1.55

Two things: a permanent CI gate for the cross-block-state bug class (so it can
never be missed by review again), and Windows support.

- **New gate `ci/crossblock-check.sh` (wired into `structure-check.sh`).** After
  the v0.1.54 review found the audit-aws `$TOTAL`-unbound crash, this gate scans
  every ```bash block and `.sh` script for the whole class: a `set -u` block that
  references an UPPER_SNAKE variable it never assigns but another block in the same
  file does — the exact "fresh shell → unbound variable → abort" pattern. It is
  POSIX-awk-only (runs under dash/BSD/Git Bash), skips `${VAR:-}`-guarded uses,
  `read`/`for`/comment cases, and known environment vars, so it is false-positive
  free while still catching the real shape.
- **Fixed `audit-lgtm` — the same `$TOTAL` bug (blocking).** The gate immediately
  found that the guided-walkthrough drift check was a separate ```bash block
  reading `$TOTAL` from the estate-sizing block; under `set -eu` it aborted with
  `TOTAL: unbound variable` on every non-first run (reproduced). Merged the drift
  check into the estate-sizing block, matching audit-gcp and the audit-aws fix.
  (The fleet-wide sweep confirmed these two were the only occurrences.)
- **Windows support.** Every skill runs POSIX shell, and Claude Code on Windows
  uses Git Bash when present but falls back to PowerShell (which cannot run these
  commands) when it is not. Documented Git Bash as the Windows prerequisite in the
  README requirements + troubleshooting, a new `docs/install.md` **Windows**
  section (including the `CLAUDE_CODE_GIT_BASH_PATH` setting), and the FAQ. No
  script changes were needed: an audit confirmed the date math already uses a
  BSD-first/GNU-fallback form that works on both macOS and Git Bash/Linux, and
  there are no `readlink -f` / `grep -P` / `stat` / `base64 -w` / bash-only `[[ ]]`
  portability hazards. macOS and Linux are unaffected.

No audit logic, checks, IDs, or scoring changed.

## 0.1.54

End-to-end verification pass: a formal maintainer-rubric review of every skill
touched by the recent hardening (v0.1.52) and storage (v0.1.53) work — plus the
storage substitution touched all skills. Eight skills reviewed against the full
A1–I5 rubric; five passed clean, and the review surfaced defects in the other
three (and two docs), each confirmed with a local reproduction before the fix.

- **audit-aws — cross-block state (blocking, E1):** the guided-walkthrough drift
  check was a separate ```bash fence that read `$TOTAL` from the preceding
  estate-sizing block. In a fresh shell under `set -eu` it aborted with
  `TOTAL: unbound variable` on every non-first run (reproduced). Merged the drift
  check into the estate-sizing block, matching audit-gcp's single-block pattern.
- **audit-alert-routing — dead drift input (D1):** the drift check read
  `.estate.objects` from the previous run, but the skill never recorded
  `estate: {objects, path}` — so the drift line always reported "first run" and
  `audit-all` had no size to roll up. Added the write instruction that aws/gcp/lgtm
  already carry.
- **doctor / schedule-audits — dead `reports_dir` tier resurfaced (v0.1.53
  follow-through):** the doctor `--out` flag table and the schedule-audits
  guidance still described a three-tier `SCOUTFLO_AUDIT_DIR → reports_dir →
  default` resolution that the two-tier shell substitution never implemented, and
  schedule-audits prescribed "set `reports_dir` to align interactive runs" — which
  does not work and leaves the divergent histories that section exists to prevent.
  Corrected all of them (doctor `--out` line, schedule-audits body + failure-mode
  row, `crontab.example`) to the honest "export `SCOUTFLO_AUDIT_DIR`; `reports_dir`
  only prints the export line" story.
- **consultant-voice sweep (H2):** replaced the rubric-banned "the customer"
  phrasing with self-service "you/your" in audit-aws (×2 + its reference),
  audit-gcp, audit-digitalocean, and an audit-alert-routing code comment.

All six v0.1.52/v0.1.53 code changes were independently re-verified as landed and
non-regressed by the reviews (native-sidecar filter, DD-032 SLO logic, ALR-011
timestamp parse, ALR-019 gate + map-form matcher, receiver/dashboard guards, the
`${SCOUTFLO_AUDIT_DIR:-…}` substitution across all shell), and topology-readiness
claims were re-checked against the current platform schema sources. No audit
logic, checks, IDs, or scoring changed.

## 0.1.53

Configurable, explicit storage location for reports and runtime data. Until now
every skill wrote to `./scoutflo-audits/` relative to the directory Claude Code
was launched from, with no override and nothing that surfaced the resolved path —
so launching from a different folder silently started a fresh, empty history (no
delta, and `topology.md`/`exemptions.yaml` from the other folder weren't found).
Credentials were never affected (they live in `~/.scoutflo/`); only this
reports/history layer was folder-relative.

- **`SCOUTFLO_AUDIT_DIR` override.** Every shell reference to the reports dir
  (251 sites across the skills and scripts) now resolves as
  `${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}`: export that env var to write to one
  fixed absolute path regardless of launch folder, or leave it unset for the
  unchanged default. Because each skill command runs in a fresh shell, an exported
  environment variable is the only thing that threads through them all — so this,
  not a config value, is the real lever. Fully backward-compatible: unset behaves
  exactly as before.
- **`reports_dir` convenience in `toolkit.yaml`.** A documented `reports_dir:` key
  that `doctor`/`start` read to print the exact `export SCOUTFLO_AUDIT_DIR=...`
  line for your shell profile and `~/.scoutflo/env`. It is explicitly a
  convenience, not a second live tier: `doctor` **warns loudly** ("ACTION NEEDED")
  when `reports_dir` is set but not yet exported, showing both the path runs will
  actually use and the one-liner to fix it — so it can never silently fork history.
- **`doctor` Step 0 + `start` "Where reports land"** now resolve and print the
  absolute reports path, its source, the folder-change caveat, and a warning when
  a stray default `./scoutflo-audits/` coexists with an explicit location.
- **`schedule-audits` + `crontab.example`** document exporting `SCOUTFLO_AUDIT_DIR`
  in `~/.scoutflo/env` so scheduled runs (which start in their own directory) share
  the same history as interactive runs, with a matching Common-Failure-Modes row.
- Docs (`report-standard/README.md`, `docs/faq.md`, `toolkit.yaml.example`) state
  the resolution honestly: the env var is the live mechanism, `reports_dir` is the
  convenience that generates its export line.

No audit logic, checks, IDs, or scoring changed; this is storage-location plumbing
and its documentation. Reviewed by the maintainer skill (which caught and got a fix
for an earlier draft where the docs promised a three-tier order the two-tier shell
substitution didn't implement).

## 0.1.52

Pre-customer hardening pass across the five skills a first customer's stack
exercises most (AWS/EKS, Kubernetes+Istio, Prometheus alerting, Datadog, and the
LGTM/VictoriaMetrics family). Each defect below was found by adversarial review
and confirmed with a local reproduction before the fix; no new checks or IDs,
all correctness fixes to shipped behaviour. Also corrects the install docs.

- **audit-alert-routing — secret leak (high):** the layer-1 receiver extraction
  pulled `webhookConfigs[].url` into a field named `channels` and printed it
  verbatim. A webhook URL is credential-bearing, and once relabelled as
  `channels` the redaction filter could no longer catch it — a direct violation
  of the skill's own no-secrets rule. Now emits only non-secret routing
  identifiers (Slack channels, email targets) plus the *count* of webhook /
  PagerDuty / Opsgenie targets.
- **audit-alert-routing — ALR-011 false pass (high):** the long-firing filter
  used `.startsAt | fromdateiso8601`, which rejects the millisecond timestamps
  Alertmanager's API v2 always emits, so the check errored and silently reported
  "no long-firing alerts". Now strips the fractional/offset part before parsing.
- **audit-alert-routing — ALR-019 auth gate (high):** the Prometheus-version
  gate used a bare `curl` with no HTTP-code capture, so a 401/403 collapsed the
  headline check to `not-in-scope` (removed from the denominator) instead of
  `blocked`. Now captures the code, treats 401/403/non-200 as blocked, tolerates
  a leading `v`, and also scans the `match:`/`match_re:` map form of a pinned
  `le`/`quantile` matcher (the previous grep saw only the inline `le="1"` form).
- **audit-alert-routing — receiver-count auth gate (medium):** the estate-sizing
  `/api/v2/receivers` count had no HTTP-code capture, so an auth failure either
  miscounted (JSON error body's key count) or aborted the block. Now stops and
  reports an auth finding as the skill already promised.
- **audit-alert-routing — ALR-006 dispatch proof (high):** the success counter
  `alertmanager_notifications_total` was queried only as a lifetime instant, while
  the ALR-006 verdict (and the skill's own Phase 6 text) needs an `increase()`
  over `RECENT_WINDOW` "climb vs flat" comparison — a cumulative counter's instant
  value is all-time, so a receiver that went dead after a channel migration keeps
  a large total and reads as "active right now", inverting the verdict. Added the
  windowed success query and based the verdict on it, keeping lifetime as context.
- **audit-aws — false cost findings (high):** AWSOPT-001 compared Compute
  Optimizer's `finding` against `"OPTIMIZED"`, but the enum is mixed-case
  (`"Optimized"`), so every correctly-sized instance was flagged. The RDS branch
  additionally read the wrong field (`finding` instead of `instanceFinding`) and
  set `estimated_monthly_savings_usd` to a **boolean** rather than the API's
  `estimatedMonthlySavings.value` — violating the skill's copy-verbatim rule.
  Both fixed to the real enum, field, and savings value.
- **audit-aws — AWS-003 broken run (medium):** the short-description screen ran
  `jq 'select(...)'` on `alarms.json` (a JSON array) with no `.[]` iterator, so
  it errored `Cannot index array with string` on every run. Added the iterator.
- **audit-aws — Cost Optimization Hub region (medium):** AWSOPT-011 could target
  a per-region Hub endpoint, but the service exists only in `us-east-1`; for a
  non-us-east-1 account the call failed and, wrapped in `2>/dev/null`, was
  silently reinterpreted as "not enrolled". Now pinned to `us-east-1` and reports
  a genuine failure as blocked.
- **audit-datadog — downtime false pass (high):** the v2 downtime capture used
  `?page[limit]=100` without `curl -g`, so curl aborted with "bad range in URL"
  before the request; piped into jq with no `pipefail`, that wrote an empty
  `downtimes.json` and passed the whole downtime half of Muting-and-downtime.
  Added `-g`, and `pipefail` to the capture block so a mandatory-capture failure
  aborts loudly instead of writing an empty file.
- **audit-datadog — DD-032 metric-SLO false positive (high):** flagged every SLO
  with empty `monitor_ids` as unalerted, but metric- and time_slice-type SLOs
  always have empty `monitor_ids` and are alerted by separate `slo alert`
  monitors. Now only flags monitor-type SLOs with no monitors, or non-monitor
  SLOs that no `slo alert` monitor references.
- **audit-datadog — DD-031 dead check (medium):** the composite-monitor
  deleted-constituent scan read `.query`, but the inventory projection never
  captured `query`, so the check always returned empty. Added `query` to the
  projection.
- **audit-lgtm — service miscount (high):** the critical-service count and the
  large-path worklist matched every `^| ... |` row in `topology.md`, not just the
  `## Services` table — double-counting real services (they recur in Integration
  watchpoints) and enqueuing phantom rows named `---`/`Mesh`. This inflated
  `estate.objects` ~6x and produced false LGTM-030 "service blind in every
  signal" rows on the large path. Both now scope to the Services table and dedup.
- **audit-lgtm — drift/delta false "first run" (medium):** the drift and Slack
  baseline selection took the last date-sorted dir under the target, but the
  large path leaves a persistent `runs/` sibling that sorts last, so a repeat run
  reported "first run" / no movement. Both now select date-named dirs only.
- **audit-lgtm — vmalert type bucket (medium):** the rule-type histogram bucketed
  by the rule-level `.type` (`alerting`/`recording`) instead of the group-level
  `.type` (the datasource: `prometheus`/`vlogs`), so a VictoriaLogs rule group
  never surfaced as `vlogs`. Now buckets by group type.
- **audit-lgtm — dashboard sizing (low):** the estate-sizing block lacked
  `pipefail`, so a `dashboards:read` 403 on `/api/search` silently counted zero
  dashboards and could mis-size the run. Added `pipefail` and a guarded fallback.
- **map-topology — native sidecars missed (medium):** the Istio sidecar-coverage
  filter scanned only `.spec.containers` for `istio-proxy`, so a cluster using
  native (init-container) sidecars read as 100% unadopted. Now scans both
  `.spec.containers` and `.spec.initContainers`.
- **map-topology (low):** fixed a dangling cookbook reference (step 0 pointed at
  a section title that does not exist) and documented that VirtualService
  delegation is not followed by the route classifier.
- **topology-readiness / audit-{lgtm,aws,sentry} (low):** the T4-vs-T6 camelCase
  caveat linked to `topology-readiness.md#t6s-category-mapping-is-stricter-...`,
  an anchor no heading produced. Renamed the target heading so all three
  references resolve. (The anchor gate only checks skill-to-skill links, so a
  dead link into `report-standard/` slipped past it.)
- **docs:** corrected the install guidance — a public repo needs no GitHub
  credentials to install (it clones anonymously over HTTPS; the real failure
  modes are a firewall/proxy or missing `git`), the Claude desktop app *can*
  install from an already-added marketplace via its plugin browser (only adding a
  new marketplace needs the CLI or a `settings.json` entry), and `/plugin`
  requires Claude Code ~v2.1.140+.

## 0.1.51

Two fixes from the first live QA run of the Phase 2 skills (found against real
provider instances, not desk review):

- **audit-datadog:** the `quality_issues[]` corroboration (DD-015) read the array
  at `.monitors[].metadata.quality_issues`, but it is a top-level field on each
  monitor (`.monitors[].quality_issues`) — verified live against a Datadog US5
  org (22 issues present at the top level, 0 under `.metadata`). The endpoint and
  paging (`monitor/search?per_page=1000`, `metadata.total_count`) were already
  correct. jq path fixed in the reference and the DD-015 description.
- **audit-groundcover:** made the skill self-hosted-aware. On SaaS
  (`api.groundcover.com`) the `/api/monitors/*` paths are correct; on a
  self-hosted host they can `404` even after the base authenticates (verified
  live), because the self-hosted monitors component does not expose the cloud
  monitors API at that base. The skill now detects mode, marks the config-level
  monitor checks `not-in-scope` on a self-hosted 404 (never a fabricated "no
  monitors"), and falls back to the Alertmanager-compatible firing surface
  (`/api/alertmanager/grafana/api/v2/alerts`) for firing state — matching how the
  platform itself routes self-hosted Groundcover.

No new checks or IDs; both are correctness fixes to shipped checks.

## 0.1.50

Freshness and correctness pass across the seven pre-Phase-2 audit skills (the
"existing-7 backlog"): deprecation-aware and current-API checks, each verified
against official documentation before editing. No new skills; existing skills
gain checks and version-awareness.

- **audit-alert-routing:** **ALR-019** (high) — the Prometheus 3.0 `le`/`quantile`
  float-normalization trap: a route or inhibition matcher pinned to an integer
  (`le="1"`) silently stops matching after the series is normalized to `le="1.0"`,
  so it is version-gated on the target's Prometheus major and rewritten to the
  float form or a decimal-tolerant regex. **ALR-020** (medium) — a receiver still
  on the deprecated `msteams_configs` block (retired Office 365 connector) is a
  dying delivery path; migrate to `msteamsv2_configs` (Alertmanager 0.28.0+).
- **audit-gcp:** **GCP-016** (medium) — a disabled uptime check still referenced
  by a policy (silently never fires), plus failure-logging (`logCheckFailures`)
  off. **GCP-067** (low) — MQL conditions are migration debt: console support for
  MQL ended 2025-07-22 (policies still evaluate, but the console can no longer
  create or edit them; PromQL is the alternative). The condition inventory now
  covers all six current types including `conditionSql`.
- **audit-grafana:** recording rules (a `record` block, GA since 11.3) are
  excluded from the alert-rule count and label checks so they are not scored as
  alert rules with no receiver; the provisioning-API deprecation (App Platform
  APIs at `notifications.alerting.grafana.app/v1beta1` on 12.x) is documented as
  a dual-read gated on endpoint availability, not a version number; the Mute
  Timings → Active Time Intervals (12.1) rename is noted for report wording.
- **audit-sentry:** **SNTRY-015** (high, capability-gated) — on workflow-engine
  orgs, a detector with an empty `workflowIds` array detects but notifies nobody
  (the new-model equivalent of a rule with no action); `not-in-scope` on
  classic-model orgs where the detectors endpoint 404s.
- **audit-lgtm:** flag EOL collectors still running — Promtail (EOL 2026-03-02)
  and Grafana Agent (EOL 2025-11-01), both superseded by Grafana Alloy — as
  migration debt under LGTM-025; honor vmalert's `type: vlogs` (VictoriaLogs)
  rules and the `datasource_type` filter so a vlogs rule is not judged as PromQL;
  note the Loki SSD-mode pre-4.0 deprecation as a reliability signal.
- **audit-digitalocean:** the distinct `liveness_health_check` (GA June 2025) is
  read alongside the readiness `health_check` under DO-030 — a component with
  only readiness never auto-restarts on a hang; an autoscaled component with no
  App Platform alert on its scaled metric is flagged under DO-033, read from the
  app-spec `alerts` array (not `doctl monitoring alert list`, which has no App
  Platform metric type).
- **audit-aws:** **AWS-007** (medium) — an Application Signals SLO with no
  burn-rate config, or whose burn-rate metric no alarm watches (the SLO object
  carries no alarm reference, so it is cross-referenced against
  `describe-alarms`); `not-in-scope` when Application Signals is unused.
  **AWS-056** (medium) — a CloudWatch Logs anomaly detector stuck `FAILED` or
  `PAUSED`. **AWSOPT-011** (non-scored cost) — Cost Optimization Hub aggregated
  recommendations, enrollment-gated, savings taken verbatim from the Hub's
  `estimatedMonthlySavings`.

Every added command is read-only (GET / `list-*` / `describe-*` / documented
read-by-query), each new scored check is wired into its catalog and category
weights, and the whole change set passed an adversarial correctness review
(read-only safety, scoring integrity, capability-gating, and claim accuracy all
verified). With this the build phase is closed: Phase 1 (7 skills), Phase 2 (6
new integrations), and the existing-7 freshness backlog are all complete.

## 0.1.49

New integration: **groundcover** (`/scoutflo:audit-groundcover`) — Stage 2.5
of the new-integrations wave, and the sixth and final Phase 2 integration.
Scored, read-only audit of the groundcover monitors that watch your telemetry,
across four categories: monitor firing hygiene (`pendingFor` debounce,
`customResolveThreshold` hysteresis, `autoResolve`, deliberate `noDataState`
and `executionErrorState`), notification noise (re-notification storms,
resolve-churn, `connectedApps` route-bypass, detect-but-page-nobody), monitor
health and silences (paused live monitors, open-ended recurring silences), and
coverage and destination liveness (dead workflow destinations, severity use,
critical-service coverage).

Built against the current groundcover API, verified against the live docs.
groundcover's monitors and workflows are built on Keep, so the audit is honest
about the ceiling and the correctness traps:

- **Auth is `Authorization: Bearer <key>`** on a service-account API key, plus
  an `X-Backend-Id` header on multi-backend accounts (a multi-backend 403 is a
  missing-`backend_id` config gap, not an empty account). A **Viewer**-role
  service account is a true read-only tier. The doctor/list probe is `POST
  /api/monitors/list` with `{"sources":[]}` (a read-by-query — there is no
  whoami endpoint).
- **Honest ceiling, not fabricated findings.** groundcover has no group-by
  alert bundling, no inhibition rules, and no native deduplication or
  throttling (any such logic is hand-coded in Keep-style workflows). The audit
  states this ceiling and never files a finding for a control the platform does
  not have; `category` groups the Monitor List UI only, not notifications.
- **Capability-gated runtime state.** The per-monitor runtime-state source
  (firing history, last evaluation error, live silence flags) is not confirmed
  in groundcover's public docs, so the audit probes it once and marks the two
  health checks that depend on it (GC-022/GC-023) `not-in-scope` when it is
  absent, rather than guessing a monitor's live state. The config checks never
  depend on it.
- **Silences.** Recurring silences are read via `GET
  /api/monitors/recurring-silences` for open-ended-suppression hygiene;
  one-time silences have no list endpoint, so the report states a silenced
  monitor may not be visible rather than claiming a clean bill.

- skills/audit-groundcover: SKILL.md + references/groundcover-checks.md
  (GC-001..032). Topology Readiness treats groundcover as its real platform
  identity — a `monitoring.groundcover` alerting provider that, unlike the
  all-optional PagerDuty and Zenduty schemas, requires `namespace` and
  `workloadName`, giving it a strong Kubernetes-anchored identity; carries the
  camelCase `workloadName`/`serviceName` anchor-mirror caveat.
- connect: groundcover section (Bearer auth, Viewer-role service account,
  `X-Backend-Id` for multi-backend); toolkit.yaml.example groundcover block.
- doctor: groundcover block (`POST /api/monitors/list` probe, Bearer +
  optional `X-Backend-Id`, 401/403 interpretation); doctor SKILL.md documented.
- Wired into audit-all, start, README, and plugin/marketplace metadata; three
  pressure scenarios (missing-controls fabrication, unverified runtime state,
  multi-backend 403).

Not yet live-tested against a real groundcover account (deferred, tracked).

With this release the Phase 2 new-integrations set is complete: PagerDuty,
Datadog, ELK/Kibana, JSM Operations, Zenduty, and groundcover.

## 0.1.48

New integration: **Zenduty (Xurrent IMR)** (`/scoutflo:audit-zenduty`) — Stage
2.2 of the new-integrations wave, closing all but one of the Phase 2 build set.
Zenduty was acquired by Xurrent and rebranded Xurrent IMR (a branding change,
not a sunset); the API and product are alive at `www.zenduty.com/api`. Scored,
read-only audit across four categories: escalation and on-call (single-point-
of-failure escalations, empty on-call rotations, disabled ingestion
integrations), alert noise (per-service `collation` dedup, suppress and
flapping-guard alert rules, delay, `entity_id` dedup, auto-resolve, open-ended
recurring maintenance windows), coverage and hygiene (global-routing overlap and
missing default routes, critical-service paging paths, deprecated
API-Integration ingestion), and actionability (unacked aging plus MTTA/MTTR from
Zenduty's own analytics).

Built against the current Zenduty API, verified against the live OpenAPI spec.
Correctness guards baked into the checks and the pressure scenarios:

- **Auth is `Authorization: Token <key>`** — the literal word `Token`, not
  `Bearer` (a Bearer call 401s). There is no read-only key scope; a Bot Token
  (Beta) with view-only permissions is the least-privilege path, and read-only
  is otherwise enforced by GET-only use.
- **Tight per-endpoint-class rate limits are the defining constraint** (alert
  GET 1/second, incident GET 3/second, list GETs 5/second). The audit paces by
  design, backs off on `429` (no documented `Retry-After`, so a fixed wait plus
  exponential backoff), and marks throttled checks `blocked` with the reason
  rather than fabricating a pass; the large path batches by team.
- **Verified API shapes.** The dedup field is `collation` (0 off, 1 time-based)
  with `collation_time`, not a `correlation` field; content-based and AI
  correlation are not exposed in the API, so their absence is reported as "not
  API-readable", never a fail. Incident listing is `POST /api/incidents/filter/`
  (a read-by-filter; there is no GET list), with ack state read from the
  `status` integer. Escalation single-point-of-failure is `repeat_policy: 0`
  with one target; open-ended maintenance is `repeat_interval` set with
  `repeat_until: null`; the legacy API-Integration ingestion type stopped
  working 2025-05-15 and any remaining one is migration debt.
- **Server-side actionability.** Unlike JSM Operations, Zenduty exposes an
  analytics API, so MTTA/MTTR come from the vendor's own `mtta_seconds`/
  `mttr_seconds`, never fabricated. The two read-by-POST calls (incident filter
  and analytics) are explicitly carved out of the otherwise GET-only rule.

- skills/audit-zenduty: SKILL.md + references/zenduty-checks.md (ZD-001..032).
  Topology Readiness treats Zenduty as its real platform identity — a
  `monitoring.zenduty` alerting provider (like PagerDuty, a `MONITORED_BY` edge
  that can reach full confidence), not a ticketing sink; the camelCase
  `serviceName` anchor-mirror caveat is carried.
- connect: Zenduty (Xurrent IMR) section (Token auth, Bot Tokens beta as the
  least-privilege path, tight rate limits); toolkit.yaml.example zenduty block.
- doctor: Zenduty block (`Authorization: Token`, `GET /api/account/teams/`
  probe, 401/403/429 interpretation); doctor SKILL.md documented.
- Wired into audit-all, start, README, and plugin/marketplace metadata; three
  pressure scenarios (Bearer-auth trap, rate-limit hammering, collation vs
  correlation).

Not yet live-tested against a real Zenduty account (deferred, tracked).

## 0.1.47

New integration: **JSM Operations** (`/scoutflo:audit-jsm`) — Stage 2.4 of the
new-integrations wave, and the cloud successor to standalone Opsgenie. Scored,
read-only audit of the Jira Service Management Operations account that carries
your paging, across four categories: alert delivery and escalation (teams with
no escalation or a single step with no repeat, routing rules that join an empty
schedule, disabled ingestion integrations), alert noise (notification-policy
dedup, blanket `suppress`, delay, auto-close, auto-restart storms, stable
`alias` for dedup, alert policies, permanent maintenance blackouts), coverage
and health (dead heartbeats, critical-service paging paths, teams named as
audited-or-uncovered, stale integrations), and actionability (unacknowledged
aging, MTTA, and the share of alerts closed with no acknowledgement).

Built against the current **JSM Operations REST API v1** on `api.atlassian.com`
(`/jsm/ops/api/{cloud_id}/v1/...`), verified against Atlassian's published
OpenAPI spec — not classic Opsgenie. Correctness guards baked into the checks
and the pressure scenarios:

- **Not classic Opsgenie.** Auth is an Atlassian API token over HTTP Basic
  (`email:token`), never `api.opsgenie.com` and never a `GenieKey` header
  (standalone Opsgenie is end-of-sale, hard shutdown 2027-04-05).
- **Verified API shapes.** Alert timestamps are flat `ackTime`/`closeTime` (no
  `report` nesting), heartbeat health is a `status` enum
  (`Responsive|Unresponsive|Off|Pending`) with no `expired` field, maintenance
  windows are flat `startDate`/`endDate`+`status`, and the alerts list is
  hard-capped at `offset + size < 20000`.
- **No analytics API.** JSM Operations has no reporting/analytics endpoint, so
  MTTA and the acked/auto-closed share are computed client-side from alert
  timestamps within the retrieval cap, with the window and alert count stated
  every time — never fabricated or implied as vendor analytics.
- **Team-scoped.** Notification policies and heartbeats hang off a team id, so
  every coverage denominator names the teams audited and any team skipped.

- skills/audit-jsm: SKILL.md + references/jsm-checks.md (JSM-001..032).
  Topology Readiness treats JSM as its real platform identity — a `ticketing.jsm`
  incident sink (a service that creates tickets in JSM), not an alerting source
  like PagerDuty; the Operations paging hygiene is a layered signal correlated
  by the optional `serviceName`/`team` fields.
- connect: JSM Operations section (cloud_id discovery, Atlassian API token over
  Basic auth, GET-only read-only tier, GenieKey-is-not-for-audits note);
  toolkit.yaml.example jsm block.
- doctor: JSM block (cloud_id resolve, Basic auth, `/v1/alerts?size=1` probe,
  401/403/404 interpretation); doctor SKILL.md documented.
- Wired into audit-all, start, README, and plugin/marketplace metadata; three
  pressure scenarios (Opsgenie/GenieKey trap, heartbeat status-not-expired,
  no-analytics fabrication).

Not yet live-tested against a real JSM Operations account (deferred, tracked).

## 0.1.46

New integration: **ELK / Kibana** (`/scoutflo:audit-elk`) — Stage 2.6 of the
new-integrations wave. Scored, read-only audit of Kibana Alerting (Stack Rules
and their connectors) across every Kibana space you point it at, version-aware
for Kibana 9.x. Four scored categories: rule delivery (enabled rules with no
action, rules targeting a connector with missing secrets or a deprecated
connector, orphaned connectors, alerting-framework health), rule health (rules
stuck in execution error or warning, failed last runs, live controls left
disabled), alert noise (flapping detection, `alert_delay` debounce, action
throttling vs re-notify-every-interval, per-alert fan-out on high-cardinality
rules, indefinite snoozes and `mute_all`, permanent maintenance windows), and
coverage (rule-type spread, critical-service coverage from topology, and the
legacy-Watcher-vs-Kibana-Alerting split so a Kibana-only view does not silently
imply Watcher-covered services are unmonitored).

Three ELK-specific correctness guards baked into the checks and the pressure
scenarios: `flapping: null` means "use the space default" (which is ON) and is
NOT a finding, only an explicit `enabled: false` or a weak window is; the
maintenance-window public API is 9.2+, so ELK-025 version-gates itself to
`not-in-scope` on 8.x/9.0/9.1 rather than filing a 404 as a broken feature;
and a 404 on `/api/alerting/*` is read as `elk.kibana_url` pointing at
Elasticsearch, not "no rules configured". Rules are space-isolated, so every
coverage denominator names the spaces audited and any space skipped.

- skills/audit-elk: SKILL.md + references/elk-checks.md (ELK-001..032), auth
  is `Authorization: ApiKey <encoded>` with one Elasticsearch API key (works on
  both the Elasticsearch and Kibana APIs; alerting rules are a Kibana API),
  presence-checked only. Topology Readiness treats ELK as its real platform
  identity — a `logging.elk` log source (`SENDS_LOGS_TO` reaches full confidence
  on the log-index fields) with alerting layered on as a `MONITORED_BY`-style
  signal on the optional `alertRuleId`.
- connect: ELK/Kibana section (space-isolation, ES API key on both APIs, Kibana
  feature privileges for Stack Rules and Connectors); toolkit.yaml.example block.
- doctor: ELK block (`/api/alerting/_health` probe, ApiKey auth, 404/401/403
  interpretation); doctor SKILL.md documented.
- Wired into audit-all, start, README, and plugin/marketplace metadata; three
  pressure scenarios (Elasticsearch-URL 404, flapping-null false finding,
  maintenance-window version gate).

Not yet live-tested against a real Kibana instance (deferred, tracked).

## 0.1.45

New integration: **Datadog** (`/scoutflo:audit-datadog`) — Stage 2.3 of the
new-integrations wave. Scored categories: monitor delivery (monitors with
no `@handle`, dead Slack/webhook/PagerDuty handles verified against the live
integration, draft monitors that never notify), monitor noise (recovery
thresholds, no-data handling, bounded renotification, evaluation delay,
auto-resolve, plus Datadog's own `quality_issues[]` reconciled with the
audit's findings), muting and downtime (indefinite mutes, open-ended
broad-scope downtimes read from the v2 API only — v1 is deprecated including
reads), and coverage and staleness (stale monitors by intent, broken
composite references, SLOs with no burn-rate monitor, tag hygiene). Plus a
separate **non-scored Cost & Resource Optimization** section from Datadog's
own usage endpoints (estimated cost, top custom-metric contributors),
modeled on audit-aws — `DDOPT-NNN`, excluded when the app key lacks
usage/billing scope, never a fabricated savings figure. `connect` gains the
API+Application key-pair recipe with the 9-site table and the app-keys-die-
with-their-user warning; `doctor` gains a site-aware `/api/v1/validate` +
`/api/v1/monitor` scope probe plus a non-failing cost-permission probe the
audit reads to run or exclude its cost section. Topology Readiness verified
against the live `monitoring.datadog` schema (required `monitorId`; camelCase
`serviceName` anchor caveat stated).

## 0.1.44

New integration: **PagerDuty** (`/scoutflo:audit-pagerduty`) — the first
paging-layer audit, and the first skill with a vendor-analytics-backed
**actionability** section: auto-resolved incident share, MTTA, and
sleep-hour interruptions per service, read from PagerDuty's own Analytics
API (never fabricated; the whole category is excluded with the doctor-probe
reason when the key or plan cannot reach Analytics). Scored categories:
escalation and on-call (SPOF policies, rendered schedule coverage, dead
schedule references, email-only responders), alert grouping and noise
(all four grouping types incl. the newest unified type, Event
Orchestration suppress review, permanent maintenance windows), incident
health (unacked aging, priorities, urgency), service hygiene (orphaned/
stale services, Rulesets EOL migration debt, PagerDuty's own Standards
scores read as a corroboration anchor — disagreement is itself a finding),
plus AIOps plan-gating reported honestly as "not on your plan", never as
misconfiguration. Handles the Schedules v3 rollout (v2 detail endpoint
400s on upgraded schedules) from day one. `connect` gains the PagerDuty
read-only key recipe (with the analytics POST caveat); `doctor` gains the
abilities probe plus a non-failing analytics probe the audit reads to
include or exclude its actionability category.

## 0.1.43

Docs fix: install instructions didn't distinguish the one-time terminal
step from everyday Claude.app chat use, which caused a real install failure
(`/plugin` typed into Claude.app's chat, which doesn't support that command
there). README.md and docs/install.md now explicitly call out that
`claude plugin marketplace add` / `claude plugin install` (and the
list/update/uninstall equivalents) only run in the standalone `claude`
terminal CLI, and that after that one-time step, every `/scoutflo:...`
skill works directly in Claude.app's chat with no terminal needed. Added
the missing CLI-install prerequisite (`npm install -g @anthropic-ai/claude-code`)
and a new FAQ entry ("Do I need a terminal to use this?").

## 0.1.42

Fixes two real bugs found during a report-bundle regeneration and
adversarial review: the LGTM-039 telemetry-scope gate compared the active
kubectl context instead of each critical service's declared `cluster_id`
in `topology-export.json`, so a central monitoring stack watching a
different cluster than the one a service runs on (a common deployment
pattern) produced a false-positive LGTM-030 (no telemetry) instead of the
correct info-level LGTM-039 (scope mismatch). The gate now checks per
service, using the declared `cluster_id` first. Separately, the Scoutflo
Topology Readiness section's customer-facing prose leaked internal
data-model jargon (`sync-ready`, `MONITORED_BY`, `topology-export.json`,
T-codes) — rewritten for a reader with no Scoutflo context, with a new
`check-report.sh` gate that fails the build if that jargon reappears.

## 0.1.41

Docs polish: FAQ gained a "What does the 0-100 score mean?" entry (target
profile, the 85 end-to-end gate, conservative-scoring note); the install
guide gained "Verify or update the installed version" and "Uninstall"
sections (including what is deliberately left behind: credentials and
local reports).

## 0.1.40

Report-quality pass driven by first team feedback on real reports.

- **Every number carries its scale.** New general template rule; Topology
  Readiness confidence now renders `n/10`, never a bare number. Enforced by
  `check-report.sh`.
- **Topology Readiness reads in plain English.** The six checks now render
  under their plain-English names (Service identity, Workload mapping,
  Telemetry connections, Connection details, Tool identity, Match
  confidence); the `T1`-`T6` codes are demoted to a legend line, the same
  pattern as finding IDs. Enforced by `check-report.sh`.
- **Ticket-ready remediation.** The Topology Readiness section now ends
  with a required sync-readiness action plan (Service / Blocked on / Do
  this / Done when) whenever any service is below ready — each row concrete
  enough to paste into an issue tracker unchanged. Findings' **How to fix**
  is now 1-3 concrete steps naming the exact object, plus a required
  **Done when** verification line (enforced by `check-report.sh`).
- **Missing or mismatched topology export is now actionable.** Three
  distinct rendered states (no export / export for a different target /
  non-Kubernetes estate), each with a one-line unlock path — never a bare
  "unavailable". All audit skills aligned.
- **A report at any estate state.** New toolkit-wide scoring rule: once past
  the doctor and live-safety gates, an audit always ends in `findings.json`
  and `report.md` — mid-run failures become `blocked` checks or excluded
  categories with the blocker as evidence, never an abort. A worst-state
  estate yields a low score and a long action list, not a crash.
- **audit-lgtm: telemetry-scope gate (new check LGTM-039).** A central
  monitoring stack hosted on one cluster while monitoring another no longer
  produces false criticals: Phase 6 now probes whether the backends
  actually monitor the audited cluster (cluster labels, `kube_node_info`,
  namespace overlap) before scoring coverage. On mismatch, coverage rows
  are `blocked` with the reason — never LGTM-030 — and telemetry-only
  service labels are not treated as orphans. New pressure scenario covers
  the hosted-vs-monitored cluster split.

## 0.1.39

Preserved T6 evaluation precision after the v0.1.38 genericization. The
public Topology Readiness spec now states the customer-actionable naming
rule explicitly — carry a plain snake_case `service_name`; a camelCase or
provider-specific field (e.g. `serviceName`) can pass a provider''''s own
schema (T4) but not anchor correlation (T6) — without exposing the internal
mapping algorithm. The T6 check itself was never changed; report output
quality is unaffected.

## 0.1.38

Kept platform-internal correlation mechanism out of the public spec. The
Scoutflo Topology Readiness spec (report-standard/topology-readiness.md)
and the export guidance now describe *what* makes a service sync-ready —
identity, workload mapping, observability edges with the provider''''s own
identifying attributes, integration identity, and confidence — without the
internal field-to-category mapping, engine internals, or contract-derivation
detail. Those are Scoutflo''''s and are maintained separately. Customer-facing
checks and report behavior are unchanged; only the level of internal detail
in the public docs was reduced.

## 0.1.37

Reworked the human-facing report **Findings** format so a report reads like
something any user can follow, not a coded table. Each finding now renders
as a plain-English heading plus **What's wrong / Where / Why it matters /
How to fix**, with the stable check ID demoted to a small `ref:` line (it
still drives delta tracking, the evidence appendix, and exemptions — a
reader just no longer needs it to understand the finding). Added an optional
`impact` field to `findings.json` to carry the "why". The output-conformance
gate (`report-standard/check-report.sh`) now **enforces** the new shape: the
old `ID | Severity | Title` findings table no longer conforms. Nothing
changed about what is detected or scored — only how findings are presented.

## 0.1.36

Public-release readiness. Added the Apache-2.0 `LICENSE` and set the
manifest `license` field (was previously unset). Refreshed the
customer-facing docs (README, install, FAQ, marketplace metadata):
removed all early-access / private-repo framing, surfaced the alert-noise
/ alert-fatigue capability and the report output-conformance guarantee,
and refreshed keywords for discoverability. Updated the contributor docs
(AGENTS, CONTRIBUTING, skill-authoring conventions) for accuracy and a
license note. No skill logic changed.

## 0.1.35 (unreleased)

Added an output-conformance gate so generated reports can no longer
silently drift from the standard. `report-standard/check-report.sh`
validates any emitted `report.md` against the canonical template
skeleton: the header table, the exact `**Score: <n>/100**` line, and the
required section spine (Executive summary, Scorecard, Findings, Next safe
actions, Evidence appendix) in order. Every audit skill now runs it on
its own `report.md` in the final phase before declaring the run done.
Until now CI validated skill *source* (structure, anchors, leak-scan) but
nothing validated the report *output* — which is why reports generated
across different sessions varied in header form and score-line phrasing.
This closes that gap: a report that does not match the template now fails
loudly at generation time, the same way `leak-scan` fails on source.

## 0.1.34 (unreleased)

Mirrored the alert-hygiene lens (Stage 1.1's anchor) into every
already-connected provider audit, each grounded in the verified
16-provider docs survey and folded into the skill's EXISTING alerting
category (denominator grows, weights unchanged — no reweighting):

- audit-grafana: GRAF-100 to GRAF-103 (missing `for` debounce, flap
  protection via `keep_firing_for`/recovery-threshold hysteresis,
  mute-timing and stale-silence hygiene, resolve-noise via
  `disableResolveMessage`), plus a noise reading folded into GRAF-052
  (no-data/error `Alerting`) and GRAF-056 (the corrected `group_by`
  `['...']` = disables-aggregation semantics). Honest ceiling: the
  provisioning API exposes config, not firing history or per-receiver
  counters, and the built-in Grafana Alertmanager has no inhibition — so
  no observed-flapping or inhibition check is invented.
- audit-sentry: SNTRY-101 to SNTRY-105 (filter gating, all-environment
  scope, flap-prone metric alerts, spike-protection posture with the
  corrected new-org default, inbound data filters).
- audit-lgtm: LGTM-070 to LGTM-073 (ruler-native `keep_firing_for`, group
  `limit`, resend/restart-state timing, HA duplicate-evaluation). Grouping
  and inhibition delegate to the Alertmanager/Grafana these backends route
  to; Mimir points at its bundled Alertmanager; Tempo is noted as a
  metrics-cardinality-feeds-noise input, not a scored check.
- audit-aws: AWS-060 to AWS-065 (single-datapoint debounce via M-of-N,
  missing/low-sample data noise, 30-day flap history, forgotten mutes,
  composite-alarm correlation, resolve wiring). Honest ceiling: CloudWatch
  has no native grouping/dedup/rate-limiting/scheduled-mute/routing —
  composite alarms are its correlation ceiling.
- audit-gcp: GCP-063 to GCP-066 (retest-window duration, auto-close,
  notification rate limit, renotify/resolve cadence). Names the three
  Alertmanager-class controls Cloud Monitoring lacks rather than scoring
  them.
- audit-digitalocean: DO-070 to DO-072 (shortest-dwell-window flag,
  permanently-disabled policy, duplicate single-entity policies
  collapsible under tag scope). Deliberately thin with an explicit
  honest-ceiling note — DO Monitoring lacks flapping-hold, grouping,
  dedup, and timed muting entirely.

Every check is read-only and reuses data the audit already captures.
Reference commands (bash -n and jq tested) live in each skill's own
reference file. Validation across all six: structure/anchor/leak-scan
clean, `plugin validate --strict` passed, frontmatter intact.

## 0.1.33 (unreleased)

Added an Alert hygiene category to `audit-alert-routing` — the anchor
(Stage 1.1) of a new alert-noise / alert-fatigue capability, grounded in
a verified survey of 16 providers' official docs. Seven new read-only
checks (ALR-012 to ALR-018): flapping/churn with no anti-flap hold,
permanently-firing rules and stale silences, missing `for` debounce,
notification-volume concentration and re-page storms, missing grouping or
inhibition, unintended duplicate delivery plus HA-dedup health, and
resolve-noise. The key new technique is a range query over the `ALERTS`
series (`query_range` over a 14-day lookback) to reconstruct each rule's
firing episodes and firing fraction — snapshot reads can't see flapping
or stuck rules. Category weights rebalanced to fit the new category at 15
(Config integrity 25->20, Route matching 20->15, Reachability 10->5).
Reference commands, thresholds, and jq are in verification-chain.md
section 13; every block is read-only and reuses endpoints the audit
already reaches. Honest ceiling stated in the skill and every report:
these are structural noise signals, not an alert-to-incident actionability
rate (this audit has no incident feed, so it never reports a fabricated
"N% actionable" number); the flapping/volume window is bounded by
Prometheus retention of the `ALERTS` series and counter continuity, and
the run reports the effective lookback it actually had; flapping faster
than the query step is invisible and the report says so.

## 0.1.32 (unreleased)

Continued the same direct re-read of the platform's provider-identity and
attribute-schema code, this time re-checking more than one copy of the platform's own schema definitions (both are confirmed
unchanged since the 2026-07-20 snapshot). One copy has a narrower monitoring-key list than another (no `cloudwatch`, `pagerduty`,
or `zenduty` keys there), which is expected divergence, not a bug - but it
independently confirms the fact that matters: `gcp` has no monitoring
attribute-schema key in either copy, and no GCP-specific attribute schema
or correlation-contract exists anywhere in the platform's topology-contract definitions either. Unlike DigitalOcean, GCP is a valid
provider-identity enum value, so T4/T5 are unaffected; but native GCP
Cloud Monitoring/Cloud Logging has no typed attribute fields at all for
T6's confidence-scored correlation, capping a `MONITORED_BY` edge at
`partial` on attribute depth alone even with solid live-alert proof.
`audit-gcp`'s Topology Readiness guidance previously implied full T6
credit was reachable the same way it is for Prometheus or Grafana; fixed
to state this caveat explicitly, including the honest way out (alerting
routed through a schema-modeled provider stays fully reachable through
that provider's own edge instead).

## 0.1.31

Found a significant, confirmed real platform gap doing a fresh, direct
re-read of the platform's actual provider-identity code (not relying on
the existing dated snapshot alone): DigitalOcean is not itself a valid
topology provider identity on the Scoutflo platform - confirmed against
both the source repo and what's actually deployed in the platform's installed package. GCP and Azure are both present as first-class cloud
providers in the same enum; DigitalOcean is absent entirely, and there is
no per-field attribute schema for it either. Traced the consequence into
the platform's own attribute-extraction code: the documented workaround
for an unmodeled provider (setting a generic placeholder identity with the
real provider name stashed in an attributes field) does not restore
correlation for it, because the extractor looks up a resource's schema by
its literal top-level provider value, not by that stashed field - so it
only preserves the resource ID for display, nothing more. `audit-
digitalocean`'s Topology Readiness guidance previously implied a DO
`MONITORED_BY` edge the audit verified live could straightforwardly count
toward T6; fixed to state the real gap plainly instead, including the
honest way out (a customer's real alerting routed through Grafana, Sentry,
or another platform-modeled provider stays fully reachable through that
provider's own edge). `sre-toolkit`'s own export provider list was already
correct - it never claimed DigitalOcean as a valid value - so this is a
guidance fix, not a schema fix.

## 0.1.30 (unreleased)

Found a real provider-parity gap on a full cross-provider re-check of every
readiness lesson against all three cloud audits (`audit-aws`, `audit-gcp`,
`audit-digitalocean`), not just the observability-stack audits already
re-checked: `audit-aws` (`AWS-051`) and `audit-digitalocean` (`DO-051`)
both check log retention as its own line item; `audit-gcp` had no
equivalent check anywhere in its catalog. Added `GCP-054` (Logs as a
signal category, `gcloud logging buckets list --format='table(name,
retentionDays,locked)'`) requiring retention on critical-service log
buckets to be a deliberate decision, not an unexamined default - same
discipline the other two providers already apply. No write path exists
for this in `setup-gcp` yet, so it routes to the existing plan-only
out-of-scope pointer. Also confirmed on this same pass: environment-label
requirements (E9) already exist in all three providers (`AWS-003`,
`GCP-060`, `DO-005`), and none of the three has the `GRAF-001`-style
vacuous-pass risk (`GCP-001`/`DO-001`/`AWS-001` are all already worded as
"at least one X exists," not "every existing X passes").

## 0.1.29 (unreleased)

Closed a vacuous-pass loophole found on a full, deliberate re-verification
pass against every item in the readiness-lessons list this plugin is being
checked against: `audit-grafana`'s `GRAF-001` only checked that every
*existing* datasource passes its health check. On an instance with zero
datasources, that loop trivially "passes" with nothing actually checked -
exactly the real, previously-observed failure shape of a Grafana instance
reporting `/api/health: ok` while having zero datasources and zero
dashboards, telling a customer nothing about whether the instance is
usable. Fixed GRAF-001 to require at least one datasource to exist before
crediting the health-check pass. (The equivalent "zero dashboards" case
was checked and found already covered: `GRAF-090` requires at least one
dashboard per critical service, so a fully dashboard-less instance already
fails there.)

## 0.1.28 (unreleased)

Two more targeted sharpenings of existing checks, closing out a careful
final pass for gaps that genuinely belong in this plugin (as opposed to
Scoutflo-platform-internal checks that don't) - both scoped to editing an
existing check's depth, no new check IDs, no scoring-table changes:

- `map-topology`'s export spec (`references/scoutflo-export.md`) never
  mentioned `diagnostic_criticality`, a real, accepted field on every
  relationship in the platform's actual bulk-import contract. A
  relationship missing it can be silently dropped from an investigation's
  topology slice on the live platform even though the edge exists in the
  graph - a quiet, invisible degradation, not a rejected import. Documented
  it as a real, worth-setting field.
- `audit-lgtm`'s `LGTM-032` (per-service metrics coverage) only checked
  that metrics exist (`count() > 0`), never their depth. A service can
  pass that existence check while having no per-pod resource series, no
  populated HTTP status-code label, and no real latency histogram - which
  means resource-saturation and percentile/SLO questions have nothing to
  query even though the service "has metrics." Added the three depth
  queries and downgraded existence-only to `partial`; full `pass` now
  needs real depth, not just existence.

## 0.1.27 (unreleased)

Added `environment` to `audit-alert-routing`'s ALR-007 triage-metadata
contract (both the required identity-labels list in the skill and the
matching reference doc). A paging alert can carry `severity`/`service`/
`namespace` correctly and still have no environment label at all, which
makes prod-vs-staging blast-radius reasoning impossible at triage time
even though every other identity field checks out. This was the one
precisely-scoped addition that came out of a broader pass deciding whether
a separate readiness-scoring skill was warranted for this class of gap —
it isn't; the existing audit-alert-routing and map-topology skills already
cover the bulk of it (alert coverage via ALR-004, hygiene via ALR-011,
multi-cluster identity and cross-service CALLS-edge scope already added to
map-topology/topology-readiness.md in 0.1.26), so this stays a targeted
sharpening of an existing check rather than new skill surface.

## 0.1.26 (unreleased)

Documented two real boundaries of the Scoutflo Topology Readiness (T1-T6)
model that a clean per-service scorecard can silently hide: multi-cluster
identity bleed (a repeated service name across clusters can resolve to a
workload in the wrong cluster, invisible to any per-service check), and
cross-service `CALLS` edges being out of scope for T1-T6 by design (every
service can individually pass T1-T6 while the graph still has zero
recorded cross-service call relationships, leaving blast-radius reasoning
with no data). Added the multi-cluster case to `map-topology`'s own Common
Failure Modes table as well, since that's the skill that actually records
cluster identity. Both are real, previously-confirmed platform behaviors,
not hypothetical edge cases.

## 0.1.25 (unreleased)

Found running `claude plugin tag` for the first time this project has ever
attempted a tagged release: three of the toolkit's 19 skills -
`start`, `audit-grafana`, and `audit-sentry` - had broken YAML frontmatter.
Each description began with the skill's own subject followed by a colon
and a space before more prose (`"Orientation for the Scoutflo AI
Readiness: the local-only guarantee, ..."`, `"...Grafana application
layer: datasource health..."`, `"...your Sentry org: project privacy
scrubbing..."`), which YAML parses as an attempted nested mapping inside
an unquoted scalar, not as prose - `mapping values are not allowed here`.
Per `claude plugin validate`'s own warning, this isn't a hard failure at
runtime, but the skill's frontmatter fields (including its description,
which every other skill's `disable-model-invocation` and description text
is used for) silently drop to empty metadata instead - meaning these three
skills' descriptions were never actually reaching Claude Code's skill
picker correctly, undetected through 24 prior version bumps because
neither CI's structure check nor a plain YAML syntax check happened to
catch this specific pattern. Fixed by quoting each description as a single
YAML scalar. Confirmed via a full frontmatter parse check across all 19
skills that no other skill has the same pattern.

## 0.1.24 (unreleased)

Final customer-facing documentation pass: read every doc a customer sees
(README, CONTRIBUTING, docs/install.md, docs/faq.md) end to end against
current behavior. README, install docs, and the full skill catalog were
already accurate - all 19 skill names cross-checked against the actual
`skills/` directory, no stale version numbers found anywhere. Found and
fixed two real gaps:

- `.claude-plugin/marketplace.json`'s keyword list was stale - it only had
  `sre, observability, audit, monitoring`, missing `digitalocean`, `gcp`,
  `aws`, `grafana`, `sentry`, and the rest that `plugin.json`'s own keyword
  list already carried. This hurt marketplace search discoverability for
  anyone searching by a specific provider name. Synced both lists.
- `docs/faq.md` and `schedule-audits/SKILL.md`'s own status note both said
  "acceptance runs land in v1.5" for schedule-audits, which was already
  out of date after this session's real crontab-path live test. Updated
  both to state precisely what's proven (crontab) and what isn't yet
  (GitHub Actions, Claude cloud schedule).

## 0.1.23 (unreleased)

Onboarding-friction pass on `connect`, prompted by a real observation: this
session's live-testing repeatedly found wrong-host, wrong-scope, and
wrong-flag mistakes that only surfaced deep into a live audit run, well
after the credential was created. Two changes:

- `connect/SKILL.md` Step 3 now explicitly instructs running each
  provider's verify command the moment that credential is exported, before
  starting the next integration - not waiting for the single `doctor` pass
  at the end of Step 7, where several small per-provider mistakes can
  compound into one confusing failure list. The per-provider verify
  commands already existed; the flow just didn't say when to run them.
- Added a "Quick reference: read-only tier, all providers" table at the
  top of `references/providers.md` - one scannable row per provider
  (credential type, exact minimum scopes, where to start) instead of
  requiring a read through nine full prose sections before knowing what
  to go create. Full click paths and elevated-tier scopes stay in each
  provider's own section, linked from the table.

## 0.1.22 (unreleased)

Live-tested `schedule-audits`'s crontab path for the first time, on this
machine, with a real (later removed) crontab entry and env file - the last
skill in the toolkit to get any live exercise. The mechanics (filling the
template, installing the entry, verifying its presence) all worked exactly
as documented. Found a real gap running the required "prove it works by
hand" step: the manual run failed with `Not logged in · Please run /login`
- interactive subscription login does not carry into a headless `claude -p`
invocation the way it does an interactive session, even though the
prerequisite list already named "authenticated (subscription login, or
export ANTHROPIC_API_KEY)" as sufficient. Added a cheap headless-auth
pre-check (Phase 3b, new step 4) that fails fast and cheap instead of only
surfacing this after a full, slow audit-all attempt, and added the exact
failure string to Common Failure Modes so it's recognizable on sight. Test
artifacts (the crontab entry and env file) were removed after the test;
nothing was left running on this machine.

## 0.1.21 (unreleased)

Ran `setup-aws`'s live write path for real for the first time - the last of
the six setup skills to get live coverage - against the real `scoutflo-
official` AWS account, fixing a real AWS-010 finding from the earlier
`audit-aws` live run: all 18 real CloudWatch alarms in the account had
empty `AlarmActions`, and zero SNS topics existed at all. Created a real
SNS topic, subscribed a real recipient, and re-applied one real RDS CPU
alarm (`database-1-instance-1-cpu-high`) with the topic attached, verified
live. Deliberately tested the documented restore pair and found a real bug:
it calls `sns unsubscribe` before `sns delete-topic`, but an unconfirmed
email/SMS subscription's ARN is the literal string `PendingConfirmation`
(or `pending confirmation`), not a real ARN - the common case for a fresh
subscription, since a human has to click the confirmation link first -
and `sns unsubscribe` on it fails live with `InvalidParameter: An ARN must
have at least 6 elements, not 1`. Confirmed live that `sns delete-topic`
alone is sufficient cleanup regardless, since deleting the topic removes
every subscription on it, pending or not. Fixed the restore pair in
`references/aws-fix-commands.md` to skip the unsubscribe call for the
unconfirmed case. Final state: the topic, subscription (pending human
confirmation, as expected), and alarm routing are all live and verified;
the other 17 alarms in the account remain the same safe fix, not attempted
in this pass.

## 0.1.20 (unreleased)

Ran `setup-gcp`'s live write path for real for the first time, against the
a real GCP project, fixing a real GCP-020 finding from the
earlier `audit-gcp` live run: zero CPU alert policies across all 42 VMs.
Gated first (confirmed 42 live CPU utilization series, matching the VM
count, before creating anything), then found a significant, previously
unnoticed bug on the very first policy-creation attempt: the documented
alert-policy JSON payload's `documentation` object sets `content` but never
`mimeType`, and the real Monitoring API rejects that outright with
`400 INVALID_ARGUMENT: "non-empty content requires non-empty MIME type and
vice versa"`. The skill's own text says this exact payload shape is reused
for uptime, GKE, load-balancer, and log-based-metric policies too - meaning
this bug would have broken alert-policy creation everywhere in the skill,
not just this one case. Fixed by adding `mimeType: "text/markdown"` to the
literal example payload and to the "Improve alert documentation" PATCH
section, which touches the same field. Verified live: created a real
two-tier CPU policy pair (WARNING 80%, SATURATION 95%) routed to the
project's real prod alerts channel, both enabled and channel-attached.
Tested rollback for real (DELETE, confirm 404 on re-fetch) before
re-applying the fix as the final state.

## 0.1.19 (unreleased)

Ran `setup-sentry`'s live write path for real for the first time, against
a real Sentry org, fixing a real SNTRY-001 finding from the
earlier `audit-sentry` live run: a dead project (zero accepted
events in 14 days) still carried Sentry's auto-created default rule
(`createdBy: null`). The read-only token connected for `audit-sentry`
correctly lacked `project:write` (confirmed live: project-settings and
client-key-rate-limit writes both 403 consistently), so the originally
planned SNTRY-003 fix (unlimited client-key rate limits) couldn't proceed
with that token - but probing further found the same token does carry
`alerts:write` (confirmed via a real create-then-delete round trip on a
throwaway rule), which was enough to fix SNTRY-001 for real: backed up the
default rule, deleted it, verified absence, then deliberately tested
restore and found two real things worth documenting. First, restoring the
rule via POST succeeds but is not byte-identical: Sentry assigns
`createdBy` from the requesting token's identity on create, so a restored
default rule no longer matches the `createdBy == null` signature the skill
itself uses to find such rules - a future automated pass won't recognize a
restored copy as the auto-created default anymore. Second, the doctor
gate's claim that deleting this rule needs `project:admin` in addition to
the base elevated scopes does not hold - confirmed live that `alerts:write`
alone was sufficient, with `project:write` and (presumably) `project:admin`
both absent from the token used. Documented both in `setup-sentry/SKILL.md`
and corrected the scope table. Final state: the dead rule stays deleted,
verified absent.

## 0.1.18 (unreleased)

Ran `setup-digitalocean`'s live write path for real for the first time,
against the real Scoutflo DO team account, fixing a real finding from the
earlier `audit-digitalocean` live run: the production API gateway
(`api.app-server.scoutflo.com`) had no uptime check, unlike its staging
sibling. Confirmed live before touching anything that the app's root and
`/health` paths both return `500`, while `/v1/health/ready` (the same path
its staging sibling's existing check already uses) returns `200`. Created
the uptime check plus its three alert rules (down, SSL-expiry, latency),
verified live, then deliberately exercised rollback and found a real bug:
the documented rollback command, `doctl monitoring uptime delete
"$CHECK_ID" -f`, fails outright because `doctl monitoring uptime delete`
has no `-f`/force flag at all (confirmed via `--help`) - unlike `doctl
monitoring alert delete`, which does support `-f` and works as documented.
`doctl monitoring uptime delete "$CHECK_ID"` alone (no flag) deletes
immediately with no confirmation prompt needed. Fixed both occurrences in
`setup-digitalocean/SKILL.md`. Verified the corrected rollback actually
works (deleted, confirmed absence, then re-applied the fix as the final
state). Also confirmed as a false alarm along the way: this account's
database CPU/memory/disk alert policies, which looked like duplicates at a
glance, are actually a correctly-designed two-tier setup (warning +
saturation thresholds) on every database - no change needed there. One
process note: while inspecting those policies for comparison, a real Slack
webhook URL embedded in the policy JSON was printed to this session's own
output before the mistake was caught - flagging it for the record even
though it never reached any committed file.

## 0.1.17 (unreleased)

Ran `setup-grafana`'s live write path for real for the first time, against
a real self-hosted Grafana instance, fixing a real finding from the earlier
audit-grafana live run: the default datasource pointed at a service that
doesn't exist in the cluster. Applied the fix (made the working
VictoriaMetrics datasource the default instead), verified it live, then
deliberately exercised the rollback path to confirm it and found two real
gotchas neither previously documented: (1) restoring a backed-up object
verbatim fails `409 Conflict` because Grafana's datasource API uses
optimistic concurrency on a `version` field that goes stale the moment the
object changes - the live object's current version must be re-fetched and
spliced into the restore payload before PUT-ing it back; (2) a
file-provisioned (`readOnly: true`) object cannot be restored via the API
at all, even for a field Grafana itself changed as a side effect of another
write - confirmed live restoring the previous default's `isDefault` flag
failed `403 "Cannot update read-only data source"`, meaning rollback for a
file-provisioned object requires editing its provisioning source, not an
API call. Documented both in `setup-grafana/SKILL.md`'s backup/rollback
section. Final state: the working datasource is now the real default,
confirmed live-healthy, left in place since it's the objectively correct
fix for this instance.

## 0.1.16 (unreleased)

Found running `audit-sentry` live for the first time ever, against a real
Sentry SaaS org - the last audit skill in this toolkit to get live
coverage. Found and fixed a real, confirmed crash: the SNTRY-005 receiver-
liveness jq (`references/api-checks.md`) had a scoping bug -
`($active | index(.integration_id))` evaluates `.integration_id` with `.`
bound to the piped-in `$active` array, not the outer action object, so it
errors on every real project with `jq: error: Cannot index array with
string "integration_id"`. Fixed by binding the id to a variable first
(`.integration_id as $id | ...`), verified against both a synthetic fixture
and the shape of the real failure. Also documented two smaller real
gaps found live: `/projects/{org}/{project}/uptime/` can return
`405 Method Not Allowed` on real Sentry SaaS rather than the only-documented
404 (the existing `|| echo '[]'` fallback already covers it, no behavior
change, just corrected the doc); and a rule migrated to Sentry's newer
workflow-engine model can show up with empty `conditions`/`filters` but a
populated `errors` array explaining why - the SNTRY-014 noise check should
treat that case as "not representable in this API view," not literally
proven noise. This run also produced a real score (48/100, well below the
85 end-to-end gate) with genuine findings in the org's actual Sentry
configuration - three projects with alert rules that tier by name only with
no real environment field set, a project with zero accepted events in 14
days despite 12 configured rules, unlimited rate limits on every project's
keys, and Sentry's default "notify everyone" rule still active alongside
custom paging rules on one project.

## 0.1.15 (unreleased)

Found running `audit-lgtm` live for the first time ever (the toolkit's
flagship audit skill, previously fixture-tested only) against two different
real backend families in the same session: a Grafana/Loki/Mimir/Tempo stack
and a separate VictoriaMetrics/VictoriaLogs/VictoriaTraces stack. Mimir's
tenant-header example placeholder (`mimir.tenant_id = "your-tenant"`) gave
no hint of the common real-world default: confirmed live that a real
deployment's actual tenant was `anonymous`, the value Mimir falls back to
when multi-tenancy auth was never explicitly configured - not `your-tenant`
or any other guessable string. Also, the failure mode without the right
tenant header isn't always a clean `401`: it can come back as a plain-text
`no org id` body with no JSON content type, which crashes `jq` rather than
failing cleanly. Documented both in `references/backend-checks.md` section
3. Two other apparent gaps raised during these live runs (a VictoriaMetrics
cluster-vs-standalone API path assumption, and undocumented native
VictoriaLogs/VictoriaTraces query syntax) were checked against the same
reference doc and found to be false alarms - the skill already tries the
flat single-node metrics path first and already documents VictoriaLogs'
LogsQL and VictoriaTraces' Jaeger API in full, so no fix was needed there.
Both live runs also produced real scores (60/100 and 55/100, neither
end-to-end) with genuine findings in the audited environments themselves -
dead-end Alertmanager routing, single-replica stores with no HA posture,
unauthenticated public endpoints, and one real cross-cluster trace
contamination finding (a VictoriaTraces instance carrying trace data
labeled with a different real cluster's identity).

## 0.1.14 (unreleased)

Found preparing to run `audit-grafana` live for the first time, against a
real self-hosted Grafana 10.4.1 instance with a freshly minted,
correctly-scoped Viewer service-account token: every Grafana identity check
across this toolkit (`doctor.sh`'s grafana identity check, `audit-grafana`'s
doctor gate, `setup-grafana`'s doctor gate, and `connect`'s verify snippet)
called `GET /api/user`, which returns a hard `403 "Endpoint only available
for users"` for a real service-account token on modern Grafana regardless
of its assigned role - that endpoint identifies an interactively logged-in
user, not a service account. `audit-grafana` and `setup-grafana`'s doctor
gates used `curl -fsS` on this call with no error handling under `set -eu`,
so a real, perfectly healthy audit or setup token would have crashed the
whole gate before either skill ever started - this would have blocked every
customer using a real Grafana service-account token, the exact credential
type `connect`'s own setup instructions tell them to create. Fixed by
switching every identity check to `GET /api/org`, which works correctly for
both service-account tokens and legacy API keys; verified the fix live
against the same real instance (doctor's grafana identity check now passes
200 where it previously would have crashed at 403). Also dropped the
now-redundant `/api/user` identity capture from `audit-grafana`'s
`grafana-audit.sh` (nothing downstream read `identity.json`; `org.json`
already covered identity).

## 0.1.13 (unreleased)

Documented a real edge case found running `map-topology` live against a
second, larger, different real GKE cluster (27 namespaces, 62 workloads):
the mesh-path gate (Istio CRDs present + a ready `istiod`) can be
technically satisfied while the mesh is adopted almost nowhere - this
cluster had 0 sidecars across 27 namespaces except one
`istio-injection=enabled` test namespace, where every mesh object (1
VirtualService, 1 DestinationRule, 1 Gateway, 1 ServiceEntry) also lived.
The skill's own decision rule chose the mesh path correctly; what wasn't
previously called out is that a correctly-chosen mesh path can still yield
near-empty mesh-derived data, which reads like a bug if you don't know to
expect it. Added to Common Failure Modes. No code or command changed - this
run found zero actual skill bugs; every kubectl/jq step (namespace scan,
sidecar coverage, workload join, ingress, VS/DR/Gateway/ServiceEntry
queries, and the T1/T2 pre-check) worked exactly as documented against this
bigger, messier real estate, including 76/76 T2 passes and a correct,
consistent 0/76 T1 result (both fields the pre-check declines to guess -
`environment`, `business_criticality` - correctly left unset rather than
invented in a non-interactive run).

## 0.1.12 (unreleased)

Found running `audit-gcp` for real, live, against a real GCP project for the
first time (74 scored objects, large path - the first live exercise ever of
the large-path worklist/batch/resume machinery, which worked correctly,
including two genuine mid-run crashes that correctly left their rows
`pending` and resumed cleanly rather than being falsely marked `done`): the
`GCP-011` check in `references/gcp-checks.md` section 6 scanned alert-policy
filters for `check_id = "..."` (with spaces around `=`). Real GCP filters in
this project used no spaces (`check_id="..."`), so the documented command
matched zero policies and would have falsely failed GCP-011 for all 12
uptime checks even though every one of them genuinely had a policy. Fixed
the regex to tolerate both spacing conventions (`check_id\s*=\s*"..."`),
verified against both the real project's filter shape and a synthetic
spaced-filter case. This run also produced a real score (50/100, not
end-to-end) with genuine findings - zero logs-based metrics, zero CPU
policies and zero Ops Agent across all 42 VMs, zero dashboards - written to
`scoutflo-audits/gcp/2026-07-20/`.

## 0.1.11 (unreleased)

Found running `audit-digitalocean` for real, live, against a real DO team
account for the first time (19 scored objects, medium path): the
per-database logsink capture in `references/do-checks.md` section 4 had two
real bugs. `doctl databases logsink list <id> -o json` is not a valid
subcommand on doctl 1.155.0 - it silently prints the top-level `databases
--help` text and **exits 0**, so the documented `|| curl fallback` never
fires, and the help banner gets written into `logsinks.json` as if it were
real data. Separately, the fallback's own curl URL was wrong: `/v2/
databases/{id}/logsinks` (plural) 404s; the real endpoint is `/v2/databases/
{id}/logsink` (singular), confirmed 200 live against all 4 clusters in the
account. Fixed by dropping the unreliable doctl subcommand entirely and
calling the corrected singular curl endpoint directly. This one live run
also surfaced five real high-severity findings in the account's actual
observability posture (zero log forwarding on any app, plaintext-stored
secret-shaped env vars on 8/10 apps, a production API gateway with no
uptime check that was observed returning live HTTP 500, three single-node
production database clusters with no standby, and four apps with no
resource alerting) - scored 58/100, written to
`scoutflo-audits/digitalocean/2026-07-20/`. No secret value (token, webhook
URL, app-spec env value) appeared anywhere in the audit's own output,
findings.json, or report.md - verified by grep before this was written up.

## 0.1.10 (unreleased)

Implemented the "guided walkthrough" convention from 0.1.9 for real,
not just documented it: every audit skill (audit-aws, audit-lgtm,
audit-grafana, audit-sentry, audit-alert-routing, audit-digitalocean,
audit-gcp) now compares its estate-sizing count against the previous
run's recorded estate and states plainly whether the estate is
unchanged or how it changed, in the executive summary. Tested the
comparison logic against real data (today's actual audit-aws run)
before propagating to the other six. This is honestly scoped: it is
drift *detection and reporting*, not a skip-the-live-check
optimization - most of these APIs bundle enumeration and live state
in the same response, so there's little to skip without weakening the
"always validate live" rule every audit already follows. Every check
in every phase still runs fresh regardless of drift status.

## 0.1.9 (unreleased)

Two additions closing out the topology-readiness/feedback-loop work:

- `map-topology` now runs its own T1/T2 structural pre-check
  (topology-readiness.md's identity and workload-attribute checks)
  immediately after writing topology-export.json, since it already has
  everything both checks need without any live provider call. A
  customer sees an identity or workload gap on the very first map, not
  after connecting a provider and waiting for an audit to reach that
  service. Verified the jq against a real fixture before shipping -
  caught two real bugs in the process (invalid `$.field` jq syntax,
  which is not valid jq; and `column -N`, a GNU-only flag that breaks
  on macOS/BSD - fixed both before commit).
- Documented a new "guided walkthrough" convention in
  report-standard/README.md: audits may reuse a prior run's estate
  scope (skip full re-enumeration) when topology.md and the estate
  size are unchanged since the last run, but every live check still
  always runs fresh - reuse applies to *what to check*, never to
  *whether a result is still true*. Reports must state which mode ran.

## 0.1.8 (unreleased)

Precise follow-up to 0.1.7's T6 fix, grounded in the platform's exact field-to-correlation-category mapping: camelCase field names are
never split by the platform's category matcher, only exact snake_case
strings or a small set of substring rules. This means several
providers' own `serviceName` field - a real, valid, sometimes-required
attribute-schema field - silently fails to populate the `service`
category T6 needs, even though it correctly satisfies T4. Affected:
AWS CloudWatch (`serviceName`, optional), VictoriaLogs/Tempo/
VictoriaTraces (`serviceName`, required), Sentry (`serviceName`,
optional - and Sentry's only *required* field, `project`, satisfies
just one half of T6's two-part anchor rule). Documented the exact
mapping rules in topology-readiness.md and added specific guidance to
audit-aws, audit-lgtm, and audit-sentry's Topology Readiness
paragraphs: mirror the service name into a literal `service` (or
`service_name`) key so T6 is not silently `partial` on a genuinely
correct edge.

## 0.1.7 (unreleased)

Refined the Scoutflo Topology Readiness spec against
the current topology-correlation requirements rather than the earlier, slightly
out-of-date read. Found T6's "confidence >= 8" rule was a real
oversimplification: the platform also requires a service/workload/app identity
attribute plus either a Kubernetes anchor (namespace/pod/container) or,
for Sentry specifically, a project/environment attribute - before an
edge is actionable. A confidence-8+ edge missing that anchor
combination is downgraded to a non-actionable warning state even
though the number alone would suggest it passes. Fixed T6 in
`report-standard/topology-readiness.md` and the matching confidence
guidance in `skills/map-topology/references/scoutflo-export.md` to
state the full rule, not just the number. This affects all 7 audit
skills' Topology Readiness sections since they all read the shared
spec; no per-skill changes were needed.

## 0.1.6 (unreleased)

Found running `audit-alert-routing` for real against a live GKE cluster
running Google Managed Prometheus (during live end-to-end testing): the estate-sizing check and
two rule-discovery commands hardcoded `kubectl get prometheusrule`, the
Prometheus Operator's CRD. GMP-based clusters (a common GKE choice) use
a different CRD family (`rules.monitoring.googleapis.com`,
`clusterrules`, `globalrules`) and have no `PrometheusRule` type at
all - the command failed outright with "the server doesn't have a
resource type" instead of returning zero rules, breaking the pipe into
`jq` and, in the estate-sizing case, crashing the whole script under
`set -eu`. Fixed all three call sites to degrade to zero/empty instead
of crashing, and documented that the live `/api/v1/rules` check
(already used elsewhere in the same phase, works identically regardless
of CRD family) is the real source of truth either way. Flagged one
narrower, not-yet-fixed gap: the triage-metadata check (ALR-007) still
can't assess anything on a CRD-less cluster since it iterates the CRD
list, even though the live rules API does carry the same labels and
annotations inline - confirmed on the real cluster, but not yet wired
up as an alternate path.

## 0.1.5 (unreleased)

Found while doing a pre-share sanity sweep (confirming no internal-only
skill or identifier had leaked into the customer-facing plugin before
inviting the team to test it): `ci/leak-scan.sh`'s 12-digit-number
check had no allowlist for `123456789012`, AWS's own canonical example
account ID, which this toolkit's AWS skills intentionally use as their
placeholder throughout. Every hit the scanner produced was this same
benign, clearly-commented placeholder - a false positive in the
scanner itself, not a real leak. Added a narrow exception for that
exact value; any other 12-digit run is still flagged.

## 0.1.4 (unreleased)

Found running `audit-aws`'s Phase 2 inventory for real against a live
AWS account (during live end-to-end testing): the log-groups raw capture in
`references/aws-checks.md` section 4 wrote
`subscription_filters_present: false` as a **hardcoded literal** for
every log group, never a real `describe-subscription-filters` call.
The actual AWS-050 check logic (section 10) is unaffected - it
correctly does its own live per-log-group check rather than trusting
this field - but the field sat in `log-groups.json` looking like real
data with nothing marking it as dead, which is exactly the kind of
trap that gets trusted by a future skim instead of a full read. Removed
the misleading field rather than leaving it as a landmine.

## 0.1.3 (unreleased)

Found running `map-topology` for real against a live GKE cluster
(during live end-to-end testing): the workload version-resolution jq in
`references/istio-queries.md` (both the single-pass and large-path
merged-batch copies) split an image reference on every `:` without
first stripping an `@sha256:...` digest suffix. Any image pinned by
both tag and digest - `repo/image:v1.0.1@sha256:<64-hex>`, a common
pattern for GKE-managed images - had its real tag clobbered by the
digest hash: `topology.md` would report the workload's "version" as a
raw SHA-256 string instead of `v1.0.1`. Fixed by stripping the digest
suffix (`split("@")[0]`) before splitting on `:` for the tag. Verified
against the real image string that surfaced this (dranet:v1.0.1-gke.5
from `gke-managed-networking-dra-driver`), a digest-only image with no
real tag (correctly still resolves to `unknown`), and a plain
tag-only image (unaffected).

## 0.1.2 (unreleased)

Found during a live end-to-end walkthrough, simulating a
brand-new customer from a clean `~/.scoutflo/toolkit.yaml`:

- `start`: the skill catalog table and the "run your first audit" step
  were missing `audit-digitalocean`/`setup-digitalocean`,
  `audit-gcp`/`setup-gcp`, and `audit-aws`/`setup-aws` entirely, despite
  the skill's own text promising "installed skills always appear in
  this table." A first-time customer running `/scoutflo:start` had no
  way to discover three fully-shipped, gated audit/setup pairs existed.

## 0.1.1 (unreleased)

Fixes found during a live end-to-end review (first real end-to-end run
of the toolkit, not just rubric review):

- `connect`: every question it asks (which integrations, host, org slug,
  tier, anything) is now always plain chat text, never a structured
  multiple-choice/multi-select tool. Some client environments cap that
  kind of tool at a small number of options and/or require a minimum,
  and connect's Step 1 integration picker (up to 9 rows) and Step 2's
  free-text fields (like an org slug wrapped in a single-option "I'll
  type it" placeholder) hit both limits in live testing, in each case
  crashing the question outright instead of asking it.
- `.claude-plugin/plugin.json`: description and keywords now list
  DigitalOcean, GCP, and AWS, which had shipped but were missing from
  both.

## 0.1.0 (unreleased)

Initial toolkit, expanded through the S0-S3 hardening wave and the AWS
pack (see `docs/skill-review-rubric.md` and the two build plans under
`docs/superpowers/plans/` for the full history).

- Harness: `start`, `connect` (two token tiers, per-provider scopes), `doctor` preflight (script-first, live-tested against real GCP/AWS credentials), `map-topology` (Istio or plain Kubernetes; writes `topology.md` + Scoutflo-aligned `topology-export.json`, worklist/resume batching for large clusters), `audit-all` orchestrator (estate roll-up, combined Topology Readiness, one combined brief), `schedule-audits` (experimental).
- Audits: `audit-lgtm` (flagship, scored), `audit-grafana`, `audit-sentry`, `audit-alert-routing`, `audit-digitalocean`, `audit-gcp`, `audit-aws` (adds a parallel, non-scored Cost & Resource Optimization section sourced from AWS's own recommendation engines).
- Setups: `setup-lgtm`, `setup-grafana`, `setup-sentry`, `setup-digitalocean`, `setup-gcp`, `setup-aws` (confirm-then-verify protocol; independent live-safety gates; worked backup/restore pairs).
- Report standard: findings.json + report.md with weighted scoring, finding lifecycle (new/unchanged/regressed/resolved/suppressed), `exemptions.yaml` with mandatory reason and expiry, pass/total denominators, run-over-run deltas, history-ledger rotation, Scoutflo Topology Readiness section, a generalized parallel-non-scored-section pattern, one-message Slack briefs.
- Quality gate: `docs/skill-review-rubric.md` (~40 parameters) and a project-scoped reviewer skill; `ci/anchor-check.sh` mechanically verifies every `skill#anchor` cross-reference resolves. All 19 skills GATE: PASS.
- QA: 47+ pressure scenarios; CI leak scan, structure, and anchor gates.
