# Scoutflo AI Readiness

[![HOL Guard](https://img.shields.io/endpoint?url=https%3A%2F%2Fhol.org%2Fapi%2Fregistry%2Fbadges%2Fplugin%3Fslug%3Dscoutflo%252Fscoutflo%26metric%3Dtrust)](https://hol.org/registry/plugins/scoutflo%2Fscoutflo)

Audit, harden, and monitor your infrastructure and observability stacks from inside Claude Code — scored reports, guided fixes, Slack briefs, scheduled runs. Built from Scoutflo's own SRE consulting practice, packaged so you can run the same checks yourself, on your own systems, with your own credentials.

**How the plugin handles access and data:**

1. **Checks run from your environment.** Your machine or CI runner queries your configured integrations and writes reports. The plugin has no automatic Scoutflo telemetry, report-upload service or callback. Claude Code still uses your selected model provider; optional Slack delivery and CI report storage have their own data flows. Enter credential values in your own terminal and review reports before sharing. See [data handling](docs/data-handling.md) for destinations, storage and retention.
2. **Nothing changes without your explicit yes.** Audit skills are strictly read-only — they list, get, and query, never create or modify anything. Setup skills (the ones that fix what an audit found) always show you the exact change first and wait for you to confirm before touching anything live.

The toolkit is free under Apache-2.0. Your Claude usage and other services can have separate charges; see [license and use](docs/license-and-use.md).

---

## How it works (end to end)

The flow is: **set up once → audit (read-only) → understand across everything → optionally fix (only with your yes).** Every audit writes a `findings.json` (the machine-readable source of truth), a human `report.md`, and a standalone `report.html` dashboard; the correlation engine and cost roll-up read those artifacts without re-calling your providers, while RCA uses them as reference and adds strictly read-only live checks to pin the current cause (degrading to report-only when it has no cluster access).

```mermaid
flowchart TD
    start(["/scoutflo:start — orientation"])

    subgraph SETUP["① Set up once — read-only credentials & context"]
        connect["/scoutflo:connect<br/>scoped tokens to toolkit.yaml"]
        doctor["/scoutflo:doctor<br/>preflight: reachable?"]
        topo["/scoutflo:map-topology<br/>per-target graph + local estate composition"]
        bctx["/scoutflo:business-context<br/>SLAs, critical svcs, per-env to business_context.md"]
    end

    subgraph AUDIT["② Audit — read-only, changes nothing"]
        aud["20 audit skills — readiness 0–100 plus assessment coverage:<br/>prometheus · lgtm · grafana · sentry · pagerduty · datadog<br/>elk · jsm · zenduty · splunk-oncall · groundcover · alertmanager<br/>kubernetes · digitalocean · gcp · aws · azure · clickstack · signoz · newrelic"]
        cost["/scoutflo:audit-cost<br/>deep per-resource cost, ranked savings — unscored"]
    end

    all["/scoutflo:audit-all<br/>runs every configured audit, then correlation +<br/>cost + alert-fatigue roll-ups + one Slack brief"]
    findings[("findings.json + report.md<br/>per target — the source of truth")]

    subgraph CORRELATE["③ Understand across everything — read-only analysis"]
        corr["/scoutflo:correlation-engine<br/>qualified overlaps + evidence-bound cascades"]
        rca["/scoutflo:rca<br/>why is X failing? evidence-cited<br/>root cause + confidence + honest gaps"]
        mig["/scoutflo:migration-plan<br/>plan a provider migration (Datadog→SigNoz):<br/>evidence-cited inventory + cutover — plan-only"]
        arr["/scoutflo:auto-rca-readiness<br/>will alerts group, will run/skip<br/>policies match — advice only"]
    end

    subgraph FIX["④ Fix — only with your explicit yes"]
        setup["11 setup skills: lgtm · grafana · sentry · digitalocean<br/>gcp · aws · kubernetes · azure · clickstack · newrelic · splunk-oncall<br/>announce → confirm → apply → re-verify"]
    end

    start --> connect --> doctor
    doctor --> topo --> bctx
    bctx -.->|large estate: pause & scope| aud
    doctor --> aud
    aud --> findings
    cost --> findings
    all --> aud
    all --> cost
    topo -. names services in .-> findings
    bctx -. tunes severity / exclusions / SLA .-> findings
    findings --> corr
    corr --> rca
    topo -. blast radius .-> rca
    bctx -. what is critical .-> rca
    findings --> rca
    findings --> mig
    mig -.->|the plan scopes the execution| setup
    rca -->|next safe action| setup
    findings -->|each finding maps to its fix| setup
    setup -->|re-run audit to confirm| aud

    classDef ro fill:#e6f4ea,stroke:#137333,color:#0b3d1a;
    classDef write fill:#fef7e0,stroke:#b06000,color:#5c3400;
    classDef data fill:#e8f0fe,stroke:#1a56c4,color:#0b2e6b;
    class start,connect,doctor,topo,bctx,aud,cost,all,corr,rca,mig ro;
    class setup write;
    class findings data;
```

Green = read-only (safe, changes nothing) · amber = write, gated behind your confirmation · blue = the on-disk artifacts every analysis reads. Steps ③–④ are optional: many teams get full value from ② alone.

**Common use cases mapped to the flow:**

| You want to… | Do this |
| --- | --- |
| Score one stack's health | an `audit-*` skill (step ②) |
| Assess your Splunk On-Call setup, response readiness and incident noise | `/scoutflo:audit-splunk-oncall`, then `/scoutflo:setup-splunk-oncall` for confirmed repairs and re-audit |
| Trace monitoring through a regional stack to On-Call | Source audit → qualified source evidence → `/scoutflo:audit-splunk-oncall`; candidate mappings stay explicit |
| Combine separate cluster maps without merging same-name services | `/scoutflo:map-topology` local estate composition; preserve each source and evidence tier |
| Score everything at once | `/scoutflo:audit-all` |
| Audit separate Azure subscriptions without mixing evidence | `/scoutflo:audit-azure` with one selected target per report; incomplete reads remain unassessed |
| Find where you're wasting cloud spend | `/scoutflo:audit-cost` |
| Ask *"why is `<service>` failing — give me the RCA?"* | `/scoutflo:rca` (step ③, after audits + topology + business-context) |
| See redundant monitoring / cascade risk across stacks | `/scoutflo:correlation-engine` |
| Actually fix a finding | the matching `setup-*` skill (step ④, with your yes) |
| Short on time — worst findings first, fast | ask for a **triage pass** (`SCOUTFLO_TRIAGE=1`) → the executive one-pager |
| Measure alert noise / fatigue (or audit one alerting tool standalone) | `/scoutflo:alert-fatigue` — noise findings with the exact fix, plus measured fire-history |
| See which service uses which database, cache, or queue (AWS / DigitalOcean / Azure / GCP — or via your APM on any estate) | `/scoutflo:map-topology` — Cloud Mode proposes evidence-backed connections; you confirm them in one batch |
| Plan a migration off Datadog onto SigNoz | `/scoutflo:migration-plan` — evidence-cited migrate/fix/drop inventory + cutover playbook (plan-only) |
| Check alerts are ready for Scoutflo Auto-RCA, or find out why a run/skip policy never matches | `/scoutflo:auto-rca-readiness` — warns about alerts that will not group and policies that can never match |
| Run it on a schedule | `/scoutflo:schedule-audits` |

---

## What's new (latest release)

**0.1.265** makes the Kubernetes audit cover single-replica StatefulSets that have no
disruption budget, and show how many nodes the replicas of a workload with no spread rule really run on.

**0.1.264** makes the Kubernetes audit report a disruption budget that blocks every node
drain, such as `minAvailable: 1` on a single replica, which used to pass.

**0.1.263** names the owning service beside each cost finding when you have run
`/scoutflo:map-topology`, makes a declared standby carry an owner and stop silencing its
saving once its review date passes, tightens the cost report checks, and hardens the
monthly scheduled job.

**0.1.262** keeps a savings ledger: every recommendation's promised range, what was done,
what a live read verified and what the bill shows since, re-run monthly by
`/scoutflo:schedule-audits`. It also fixes defects found running the cost checks against real
AWS and GCP accounts, makes GCP billing-export queries dry-run unless you accept their cost,
and lists what changed since your last run.

**0.1.261** checks the cost audit's AWS access once up front (a PASS/DENIED matrix in the
workbook), prefers your CUR 2.0 or FOCUS export when you have one, brings the same deep
method to GCP, Azure and Kubernetes, and designs the promised-against-realised ledger.

**0.1.260** compares your own cost tracker with the audit (done, marked done
but not applied, open, keep, each checked live), gives one combined range that
never counts a saving twice, and drafts the follow-up messages for you to send.

**0.1.259** gives the cost audit a finance workbook (`cost-workbook.xlsx`,
one sheet per view and inventory) and a one-page executive PDF, and reads
your own cost tracker from `.xlsx` or `.csv`.

**0.1.258** adds nine reliability checks to `audit-aws` (disk fullness per
filesystem, NAT saturation, backups, GuardDuty on EKS, Security Hub, budgets,
cache memory, EKS zone spread, flow logs) and points its cost list at
`audit-cost`.

**0.1.257** brings the cost audit to field depth: ranges with a stated rule,
totals that tie to the rows, an approved scope and coverage grades, 31 new AWS
and 6 new EKS cost checks, and one access request on day one.

**0.1.256** makes the cost audit useful to whoever pays the bill: it asks for your
own cost tracker and every billed account, shows other accounts as unassessed
spend, adds the provider's forecast, and lists the decisions waiting, with owners
and dates.

**0.1.255** adds `/scoutflo:auto-rca-readiness`: before you turn Scoutflo
Auto-RCA on, it warns about alerts that will not group into one case and run/skip
policies that can never match. Prometheus, Grafana and Sentry reads are proven
on live systems; Datadog, Splunk On-Call and Alertmanager reads are not yet.

**0.1.254** makes the AWS audits say `unknown` where they could not read: a
missing S3 permission no longer flags every bucket as having no lifecycle rule,
and databases you run on your own EC2 hosts are named as not assessed. EKS node
groups are now captured. If your audit role predates this release, check the
[AWS read-only policy](skills/connect/references/providers.md) for the added
`ecs`/`eks` List and S3 read actions. `/scoutflo:checkpoint` also treats `ALL`
or `all,` as "audit everything". The new AWS reads are not yet proven against a
live account. The checkpoint fix was contributed by
[@milkandvodka](https://github.com/milkandvodka).

**0.1.253** fixes wrong results found in review. A refused AWS inventory read is
now listed as blocked instead of looking like an empty or healthy account. The
ELK audit judges a slow rule against its own interval, and the Zenduty audit
honors `zenduty.teams`, covers the last 30 days and no longer follows a link off
the Zenduty API.

**0.1.252** fixes three audit checks that gave wrong results. The Zenduty audit
now reads every page of triggered incidents, the ELK audit no longer flags every
rule without a summary action as noisy, and the AWS audit reports an alarm whose
notification topic has no subscribers.

**0.1.251** makes `/scoutflo:checkpoint` save the scope you actually chose,
including service names with quotes or backslashes. Contributed by
[@milkandvodka](https://github.com/milkandvodka).

Older releases: [CHANGELOG.md](CHANGELOG.md).

## Install

Installing is a **one-time terminal step**. After that, use the plugin in any Claude surface that runs **locally on your machine** — the `claude` terminal CLI, or the Claude desktop app's **Code tab with the "Local" environment selected**.

> **Where it runs — read this first (it's the #1 support question).** Every skill executes real shell commands and reads/writes files on *your* machine (it creates `~/.scoutflo/toolkit.yaml`, runs `curl`/`kubectl`/`aws`, writes reports to your disk). So it needs a **local execution** surface. It works in: the `claude` terminal CLI, the desktop app's **Code tab set to Local**, and the VS Code / JetBrains Claude Code extensions. It does **not** work in the desktop app's **Chat tab** or **claude.ai in a browser** — those run in Anthropic-managed cloud VMs with no access to your machine, so a skill like `/scoutflo:connect` fails with "cannot create the toolkit file in your local environment." That error is expected — it just means you're in a cloud surface; switch to a Local session and re-run. (Pure-text skills like `/scoutflo:start` appear to work anywhere because they touch nothing local — don't take that as a sign the cloud surface will run the rest.)

**Step 1 — one time, in a real terminal window** (Terminal.app, iTerm, etc. — not the Claude.app chat box). If you don't have the `claude` command yet:

```bash
npm install -g @anthropic-ai/claude-code
```

Then, still in that terminal:

```bash
claude plugin marketplace add Scoutflo/ai-readiness
claude plugin install scoutflo@scoutflo
```

`/plugin marketplace add` and `/plugin install` only work as commands inside the standalone `claude` terminal CLI. They are **not** available as slash commands inside Claude.app's chat window — typing `/plugin ...` there will fail with "isn't available in this environment," which just means you're in the wrong surface for this one step, not that anything is broken. (The plugin's minimum is Claude Code v2.1.140; run `claude --version` and update if it's older — see [docs/install.md](docs/install.md).)

**Prefer not to touch a terminal at all?** Two options skip it: the **Team / Enterprise** paths in [docs/install.md](docs/install.md) add the marketplace and enable the plugin through a `settings.json` file (no `/plugin` command anywhere), and once the marketplace has been added by *any* of these paths, the Claude desktop app's built-in **plugin browser** (in the app's UI, not the chat box) can install and manage plugins from it. The one thing the desktop app can't do on its own is add a brand-new marketplace — that first step needs either the terminal command above or the `settings.json` entry.

**Step 2 — restart Claude Code / Claude.app** (fully quit and reopen, not just a new chat tab) so it picks up the plugin from the shared config the terminal command just wrote.

**Step 3 — everyday use, in a Local session** (the `claude` terminal CLI, or the desktop app's **Code tab → Local** — not the Chat tab / browser):

```
/scoutflo:start
```

That orients you — what's installed, what to do first, where reports land. Every skill after this (`/scoutflo:connect`, `/scoutflo:audit-lgtm`, etc.) is a normal slash command you type directly in that Local session. If `/scoutflo:connect` reports it can't write the toolkit file, you're in a cloud surface (Chat tab or browser) — switch to a Local session per the box above.

For team-wide or org-wide rollout instead of one person at a time, see [docs/install.md](docs/install.md).

## Updating the plugin

New releases ship from this repo's `main` branch and the marketplace serves the latest. Updating is the same surface split as install — the plugin **update** commands run in the terminal (or the desktop app's plugin browser), not Claude.app's chat box.

**In the `claude` terminal CLI:**

```bash
claude plugin marketplace update scoutflo    # refresh the marketplace from GitHub
claude plugin update scoutflo@scoutflo        # update to the latest release
claude plugin list                            # confirm the new version (compare to CHANGELOG.md)
```

Then **fully restart** Claude Code / Claude.app so the new skills load — or, inside an open `claude` session, run `/reload-plugins` to pick them up without a full restart. (A running session keeps the *old* version until one of those happens.)

**In the Claude desktop app (UI, no terminal):** click the **+** next to the prompt → **Plugins**, find **scoutflo**, and choose **Update** — the app checks the marketplace and installs the latest. Restart the app afterward so the new skills load. (This works once the marketplace has been added; adding a *brand-new* marketplace still needs the one-time terminal / `settings.json` step from Install above.)

**Team / Enterprise:** if you rolled out via `settings.json` with `"autoUpdate": true` (see [docs/install.md](docs/install.md)), everyone stays on the latest automatically — no per-person action.

## Your first 15 minutes

1. **`/scoutflo:connect`** — tell it which integrations you use (Grafana, Sentry, PagerDuty, Datadog, ELK/Kibana, JSM Operations, Zenduty, Splunk On-Call, groundcover, Prometheus, DigitalOcean, GCP, AWS, whatever applies). For each one it shows you the exact click-path to create a minimal-scope, read-only credential in that provider's own UI, and the exact command to export it in your own shell. It never asks you to paste a token into the chat, and never runs that command for you.
2. **`/scoutflo:doctor`** — checks configuration, credential presence and scoped read-only access for each configured integration. A target can need several probes; each result states what was verified and what remains unknown.
3. **`/scoutflo:map-topology`** (recommended, one time) — builds a real map of your services from the best source you have: Kubernetes/Istio, or your cloud inventory + APM on a non-Kubernetes estate; on AWS, Cloud Mode also maps the databases/caches/queues behind your services and the evidence-backed connections to them. Once this exists, every audit report uses your actual service names instead of generic ones.
4. **Run your first audit** — pick whichever matches what you connected: `/scoutflo:audit-prometheus` (the deep **Prometheus** server + rule-engine plane — scrape/`up` coverage, TSDB cardinality, WAL/compaction, remote-write, config reload, rule health), `/scoutflo:audit-lgtm` (the LGTM/VictoriaMetrics stores; pair with `/scoutflo:audit-alertmanager` for the Prometheus→Alertmanager paging path), `/scoutflo:audit-grafana`, `/scoutflo:audit-sentry`, `/scoutflo:audit-pagerduty`, `/scoutflo:audit-datadog`, `/scoutflo:audit-elk`, `/scoutflo:audit-jsm`, `/scoutflo:audit-zenduty`, `/scoutflo:audit-splunk-oncall`, `/scoutflo:audit-groundcover`, `/scoutflo:audit-alertmanager`, `/scoutflo:audit-digitalocean`, `/scoutflo:audit-gcp`, `/scoutflo:audit-azure`, `/scoutflo:audit-aws`, `/scoutflo:audit-kubernetes`, `/scoutflo:audit-newrelic`, `/scoutflo:audit-signoz`, or `/scoutflo:audit-clickstack`. Or run everything you've configured at once with `/scoutflo:audit-all`.
5. **Read the report** in `./scoutflo-audits/<target>/<date>/report.md` — an evidence-backed breakdown with a direct pointer to the fix for each finding. Scored audits show readiness and assessment coverage; the cost audit ranks savings separately.

That's it — nothing else is required to get real value out of this.

## How credentials work

Every integration that supports scoped tokens gets one of two tiers:

| Tier | Used by | Can do |
| --- | --- | --- |
| **Read-only** | every `audit-*` skill, `doctor`, `map-topology` | List, get, query. Cannot create, modify, or delete anything. |
| **Elevated** | every `setup-*` skill | Read-only, plus the specific write scopes that setup skill needs. |

Start with read-only only. Add an elevated credential later, as a separate token, only when you're ready to actually fix something with a `setup-*` skill. `/scoutflo:connect` walks you through creating both, correctly scoped and named, per integration.

Credentials come from your environment, configured provider authentication or the protected local secret store. `/scoutflo:connect` guides you through storing a value or a trusted credential-fetch command; the store is a shell file with owner-only permissions, not an encrypted vault. `toolkit.yaml` holds endpoints and credential variable names, never secret values. Keep values out of chat and version control; see [data handling](docs/data-handling.md#configuration-and-credentials) for config/store locations and precedence.

## What's in the box

**Harness** — the skills that wire everything together:

| Skill | What it does |
| --- | --- |
| `/scoutflo:start` | Orientation: what's installed, what to do first, where reports land |
| `/scoutflo:connect` | Guided credential setup per integration, two token tiers |
| `/scoutflo:doctor` | Preflight: config, credential presence and scoped read-only probes per configured target |
| `/scoutflo:map-topology` | Builds your real service map (Kubernetes/Istio, cloud inventories, APM) — on AWS incl. service→resource connections |
| `/scoutflo:map-repos` | Maps each of your services to its GitHub repository — you confirm every match, it never auto-picks even an obvious one |
| `/scoutflo:business-context` | Captures your SLAs, critical services, per-environment rules, and exclusions into one `business_context.md` that every audit reads to tune severity and scope |
| `/scoutflo:audit-all` | Runs every audit you've configured, then correlates across them, into one combined report and Slack brief |
| `/scoutflo:rca` | Ask *"why is `<service>` failing — give me the RCA?"* — evidence-cited root cause correlated across every report + topology + business context, with a confidence level and an honest list of what it couldn't determine |
| `/scoutflo:migration-plan` | Read-only migration **plan** between observability providers (currently Datadog → SigNoz): a complete evidence-cited inventory — what to migrate, what to fix first, what to drop (with the audit's proof), what the target already covers, what has no equivalent — plus the dual-write/cutover playbook. Plans only; it changes nothing on either side |
| `/scoutflo:auto-rca-readiness` | Read-only, non-scored check for Prometheus, Grafana, Datadog, Sentry and Splunk On-Call: will repeated alerts group into one Auto-RCA case, and will your run/skip policies match. The policy check works offline |
| `/scoutflo:schedule-audits` | Sets up recurring audits via GitHub Actions, cron, or a Claude cloud schedule |
| `/scoutflo:checkpoint` | On a large estate, pick which discovered services and regions to audit and save that scope for the next run |
| `/scoutflo:correlation-engine` | Finds shared-resource overlaps and possible dependency chains across the audits you have run |
| `/scoutflo:alert-fatigue` | Non-scored noise analysis from audit findings and, when readable, fire or incident history |

**Audits** — read-only and evidence-backed. Scored audits show readiness alongside assessment coverage; `audit-cost` produces a separate ranked-savings report. Applicable alert-hygiene checks can assess debounce, grouping and routing, while measured flapping or fire counts need their own history evidence. A high score over a partial assessment is not an all-clear:

| Skill | What it covers |
| --- | --- |
| `/scoutflo:audit-prometheus` | **Prometheus** — the deep server + rule-engine plane: scrape targets & `up` coverage/freshness, TSDB cardinality/churn, WAL + compaction integrity, remote-write backlog, config-reload state, and rule health (loaded, on-time, **backed by a live metric**) plus the Prometheus→Alertmanager notify path |
| `/scoutflo:audit-lgtm` | **Loki, Tempo, Mimir, VictoriaMetrics** store health + per-service telemetry coverage — logs/traces reachability & queryability, the Mimir/VM metrics **stores** (query, multi-tenancy, ingestion freshness, ruler health), retention, and Alertmanager/vmalert routing (the deep **Prometheus** server + rule-engine plane is `audit-prometheus`; the paging-path proof is `audit-alertmanager`) |
| `/scoutflo:audit-clickstack` | **ClickStack** (ClickHouse + HyperDX + OpenTelemetry) — telemetry coverage, ingestion freshness, retention TTL, ClickHouse DB/parts/replica health, HyperDX alerting + dashboards, security posture |
| `/scoutflo:audit-signoz` | **SigNoz** (ClickHouse-backed, OpenTelemetry-native) — query-API health, telemetry coverage, ingestion freshness, retention TTL, ClickHouse health/capacity, alert-rule→channel delivery, dashboards, security posture |
| `/scoutflo:audit-newrelic` | **New Relic** — alert delivery (condition→policy→workflow→destination joins incl. the per-critical-service paging path), alert noise with measured `NrAiIncident` fire-history, entity coverage + span-derived topology (`relatedEntities`, golden metrics), SLO/dashboard/change-tracking posture, data health (`NrIntegrationError` silent-rejection visibility, cardinality, ingest concentration), plus a non-scored ingest/cost section |
| `/scoutflo:audit-grafana` | Dashboard truthfulness, alert-rule wiring, query hygiene, datasource health |
| `/scoutflo:audit-sentry` | Org and project config, privacy scrubbing, alert-rule tiers, releases, monitors |
| `/scoutflo:audit-pagerduty` | Paging health: services, escalation policies, on-call coverage, alert grouping and noise, incident aging — plus a vendor-analytics-backed **actionability** section (auto-resolved share, MTTA, sleep-hour interruptions) when your plan and key allow |
| `/scoutflo:audit-datadog` | Monitor health: notification delivery and dead `@handles`, noise controls (recovery thresholds, no-data, renotify, auto-resolve), indefinite mutes and broad downtimes, SLO and composite coverage — plus a separate, non-scored **Cost & Resource Optimization** section from Datadog's own usage data |
| `/scoutflo:audit-elk` | Kibana Alerting across every space: rules that notify nobody or target a dead connector, rules stuck in execution error, noise controls (flapping detection, `alert_delay`, action throttling, indefinite snoozes), and rule-type coverage — version-aware for Kibana 9.x |
| `/scoutflo:audit-jsm` | JSM Operations paging (the Opsgenie successor) per team: escalations with no repeat, routing rules that join an empty schedule, disabled ingestion integrations, notification-policy noise (dedup, blanket suppress, auto-close, auto-restart storms), dead heartbeats, and unacknowledged-alert aging — MTTA computed from timestamps since there is no analytics API |
| `/scoutflo:audit-zenduty` | Zenduty (Xurrent IMR) paging: single-point-of-failure escalations, empty on-call rotations, disabled or deprecated (API-Integration) ingestion, alert-rule and `collation` noise controls (suppress drop-alls, flapping guards, entity_id dedup), open-ended recurring maintenance windows, and unacked aging — with MTTA/MTTR from Zenduty's own analytics, paced against tight per-endpoint rate limits |
| `/scoutflo:audit-splunk-oncall` | **Splunk On-Call (VictorOps)** setup quality and AI SRE readiness: effective paging paths, notification policies, maintenance, alert rules, current/future coverage, incident response and recurrence, workload and diagnostic context; blocked evidence stays visible |
| `/scoutflo:audit-groundcover` | groundcover monitors: per-monitor firing hygiene (`pendingFor` debounce, hysteresis resolve threshold, auto-resolve, no-data and execution-error state), notification noise (re-notification storms, resolve-churn, route-bypass, detect-but-page-nobody), paused monitors and open-ended recurring silences, and dead workflow destinations — honest about groundcover's no-grouping/no-inhibition/no-dedup ceiling |
| `/scoutflo:audit-kubernetes` | Kubernetes security and configuration: Pod Security Admission, RBAC rules, network policies, resource limits, cluster exposure |
| `/scoutflo:audit-alertmanager` | Audits rule → Alertmanager → receiver configuration and observed dispatch, with separate human-receipt evidence; scores **structural alert noise**: flapping, long-firing rules, debounce, grouping, inhibition, duplicate delivery and resolve traffic |
| `/scoutflo:audit-digitalocean` | App Platform, managed databases, uptime checks, alert routing |
| `/scoutflo:audit-gcp` | Cloud Monitoring, uptime checks, GKE telemetry, logging, load-balancer health |
| `/scoutflo:audit-azure` | Azure Monitor alerts + action groups, AKS (Container Insights, managed Prometheus), Log Analytics, VM/VMSS, App Gateway/LB; non-scored Azure cost |
| `/scoutflo:audit-aws` | CloudWatch alarms, SNS routing, EC2/ECS/EKS/Lambda/RDS health, uptime, log forwarding, plus risks a cost audit finds (filesystems near full, saturated NAT instances, missing backups, budgets, cache memory, EKS zone spread) — plus a separate, non-scored **Cost & Resource Optimization** report sourced from AWS's own Compute Optimizer / Cost Explorer / Trusted Advisor |
| `/scoutflo:audit-cost` | Deep, cross-provider cloud cost — rightsizing, idle/unattached resources, commitment coverage, over-provisioned Kubernetes requests, per-project/cluster/node-pool/namespace attribution from the billing export, reseller billing, savings ranges that tie to their rows, and **cost per unit of delivered value** when declared — ranked by each provider's **own** dollar figures (never invented). Spend that billed but could not be assessed is named, so a clean result is never mistaken for a clean estate. A separate ranked-savings report, not a 0–100 score |

**Setups** — fix what an audit found. Always: announce the exact change → wait for your yes → apply it → re-read the object to prove it landed:

| Skill | What it fixes |
| --- | --- |
| `/scoutflo:setup-lgtm` | Alert receivers/routing, retention, HA, exposure, service-label alignment |
| `/scoutflo:setup-clickstack` | Attended ClickHouse retention TTL, read-only audit user, HyperDX alerts and auth hardening, with exact change confirmation and readback |
| `/scoutflo:setup-grafana` | Datasources, dashboards, contact points, notification policies, alert rules |
| `/scoutflo:setup-sentry` | Projects, environments, privacy scrubbing, alert routing, monitors |
| `/scoutflo:setup-newrelic` | Workflow wiring for uncaught policies (incl. the auto-created SLO default), per-service conditions from golden metrics, tiering/loss-of-signal fixes, muting schedules, SLOs, ownership tags, synthetics, change tracking |
| `/scoutflo:setup-splunk-oncall` | Configure teams, schedules, escalation, routing and sources with separate setup credentials, exact confirmation, dependency checks and verified results |
| `/scoutflo:setup-digitalocean` | Alert destinations, uptime checks, App Platform and database alerting |
| `/scoutflo:setup-gcp` | Notification channels, uptime checks, alert policies, dashboards |
| `/scoutflo:setup-azure` | Action groups, metric/log/activity alerts, AKS monitoring, diagnostic settings |
| `/scoutflo:setup-aws` | CloudWatch alarms, SNS routing, log forwarding, account-level observability. Never automates a cost-driven change (resize/delete) — Cost & Resource Optimization findings are always plan-only, a decision for you to make deliberately |
| `/scoutflo:setup-kubernetes` | Pod Security Admission labels, RBAC tightening, network policies, resource limits, and PodDisruptionBudgets — each announced and confirmed before it's applied |

(No `setup-alertmanager` yet — that's coming; today alertmanager findings point at `setup-lgtm` or `setup-grafana`.)

## Alert noise & fatigue, triage, and the executive one-pager

Beyond each audit's own alert-hygiene scoring, `/scoutflo:audit-all` runs a cross-cutting **alert noise & fatigue** analysis: where configuration risks concentrate, which sources may overlap, and what the available history shows. Its evidence lanes remain separate:

- **Config tier** (always available) — where alerting-noise findings concentrate by tool, and **potential cross-source overlap** (shared alerting findings to investigate; duplicate events and delivery remain unverified), classified into named failure modes.
- **Measured fire-history tier** (when the read-only fire-history lane runs) — how each alert actually *behaved*: real fire counts, flapping, chronic/stuck alarms, and **how many alerting objects can't reach a human by construction** (a page that pages nobody). A provider it can't read is marked `verify-pending`; a provider read from a not-yet-live-confirmed spec is marked `spec-only` — never a guessed number.
- **Native incident history** (when an On-Call history read is available) reports incidents started in the requested window, completeness, recurrence and observed acknowledgement/resolution samples. Incomplete reads retain their observed subset and cannot become full-window totals. Provider alert counts span incident lifetimes; they are not source fires, notification attempts or human receipts.
- **Alert-to-incident ratio** requires comparable source-event and incident populations. Response means need verified transitions and sample counts; actionability needs reviewed outcome labels, and missed-incident rates need independent evidence of missed events. Connecting a paging tool alone does not establish those measurements.

**Triage mode** is the fast first pass: `SCOUTFLO_TRIAGE=1` (or asking for a "fast/triage pass") runs a curated, high-signal subset per provider — the smallest scope, no per-resource sweeps — and renders the one-pager in a few minutes, then offers the deep audit for detail. It's fast because it reads *less*, not because of any speed trick; a triage report is stamped as a subset so a quiet result is never mistaken for a full all-clear.

Every `audit-all` report opens with an **executive one-pager**: a posture grade, the top few worst findings as *what · where · $ · the fix*, the reachability headline, and the single top real cost lever. Ranking is **severity-first** — a large dollar figure never promotes a low-severity finding above a critical one, and there is no blended "risk score."

## Reading a report

Scored audit reports use the following layout; the cost audit has its own ranked-savings schema:

```
./scoutflo-audits/
  <target>/
    history.jsonl              # one line per run — reports render the score trend from it
    <YYYY-MM-DD>/
      findings.json            # machine-readable: score, severities, evidence
      report.md                # human-readable: at-a-glance dashboard, scorecard, findings, next actions
      report.html              # standalone visual dashboard — open in any browser
```

`report.md` opens with an **At a glance** dashboard (a score bar, a trend sparkline, checks-passed, a severity histogram, and a "start here" pointer to the highest-value fix), then an executive summary and a score out of 100, a weighted scorecard by category, a findings section (every finding has a severity, real evidence, and a direct pointer to the setup skill that fixes it), a **Findings by purpose** view that lists the same findings under a **General audit** heading (operational reliability) and an **AI SRE readiness** heading (each with what's wrong, why it matters, and the fix — same evidence, no second score), and a "next safe actions" list ordered so you can start at row 1 with nothing to prepare first. `report.html` is a self-contained visual version of the same data (score donut, severity bars, sortable scorecard and findings) that opens in any browser. Re-run the same audit later and it shows you the delta — what got fixed, what's new, how the score moved.

The "end-to-end" label requires a score of 85+, verified coverage of every critical service, no excluded category and 100% assessment coverage. A check that could not be assessed, such as a denied API read, stays **out** of the readiness score and lowers assessment coverage. A low score describes unhealthy or incomplete assessed results; a high score can still cover only a small subset. A fully blocked audit reads **"Unassessed"** rather than `0/100`. Read the score, coverage and stated evidence gaps together; see [scoring and coverage](report-standard/severity-and-scoring.md).

Every `report.md` is validated against a fixed output-conformance standard before it is written, so the structure — at-a-glance dashboard, summary, scorecard, findings, next safe actions, evidence — is the same run to run and across every stack.

**Keep `./scoutflo-audits/` out of version control** — reports describe your real infrastructure. Add it to `.gitignore` before your first run (see [docs/install.md](docs/install.md) for the exact snippet).

## Requirements

- The `claude` terminal CLI (`npm install -g @anthropic-ai/claude-code`) — the simplest way to do the one-time install, and required if you go the individual-terminal route. (You can avoid the terminal entirely via the Team/Enterprise `settings.json` path, or the desktop app's plugin browser once the marketplace has been added — see [docs/install.md](docs/install.md).)
- Claude Code v2.1.140 or newer (see [docs/install.md](docs/install.md)), with an active subscription
- `bash`, `curl`, `jq` on your `PATH`
- **On Windows: install [Git for Windows](https://git-scm.com/downloads/win)** (select "Add to PATH" during setup) so Claude Code has Git Bash. Every skill runs POSIX `bash`; Claude Code auto-detects Git Bash and, if it is absent, falls back to PowerShell, which cannot run these commands. macOS and Linux already have a POSIX shell. See [docs/install.md](docs/install.md#windows) for the details and how to point Claude Code at a non-standard Git Bash path.
- The CLI for whatever you're auditing (`kubectl`/`istioctl` for Kubernetes, `doctl` for DigitalOcean, `gcloud` for GCP, `aws` for AWS) — `/scoutflo:doctor` tells you if anything's missing
- Admin access to each integration you connect, just long enough to create a scoped credential

## Troubleshooting

- **`/plugin isn't available in this environment.`** You typed a `/plugin ...` command inside Claude.app's chat window. `/plugin marketplace add` and `/plugin install` only run in the standalone `claude` terminal CLI — open a real terminal, run `claude`, and run the commands there (see Install above).
- **`/scoutflo:connect` (or any audit) says it can't create the toolkit file / can't run locally.** You're in a **cloud** Claude surface (the desktop app's **Chat tab**, or claude.ai in a browser) — those run in Anthropic's cloud with no access to your machine, so a skill that writes `~/.scoutflo/toolkit.yaml` or runs `curl`/`kubectl` can't work there. Switch to a **Local** session: the `claude` terminal CLI, or the desktop app's **Code tab with the "Local" environment selected**, then re-run. (`/scoutflo:start` works in a cloud surface because it's pure text — that's not a sign the rest will.)
- **`/plugin marketplace add` fails or hangs (in the terminal).** The marketplace fetches this **public** repo the same way `git` clones any public repo, so no GitHub login or token is required — but it does go over the network with `git` under the hood. In a locked-down corporate network the usual causes are a firewall/proxy blocking `github.com`, `git` not installed, or a proxy that needs authentication. Pre-flight test: `git clone https://github.com/Scoutflo/ai-readiness.git /tmp/air-test` — if that succeeds from the same machine, `/plugin marketplace add` will too.
- **After installing, the `/scoutflo:*` commands don't show up.** New plugin installs need a full restart to load — fully quit Claude Code / Claude.app and reopen it, not just a new chat/tab. An in-progress conversation, or even a new tab in an already-running app, won't pick up a plugin installed partway through the session.
- **A command says "not recognized here" but then answers anyway.** Some Claude Code clients have their own fixed list of built-in slash commands separate from installed-plugin commands; this message just means the client's own list doesn't include it, not that the skill failed. If it responds with real content right after, it worked.
- **(Windows) skill commands fail with PowerShell parse errors** (on `set -eu`, `[ ... ]`, pipes, etc.). Claude Code didn't find Git Bash and fell back to PowerShell, which can't run these POSIX commands. Install [Git for Windows](https://git-scm.com/downloads/win) with "Add to PATH", restart, and re-run — see [docs/install.md](docs/install.md#windows).

## Feedback and issues

Found a bug, or something confusing? Open an issue at [Scoutflo/ai-readiness](https://github.com/Scoutflo/ai-readiness/issues) with:

- which skill you ran and what you typed
- what you expected vs. what actually happened
- anything from `./scoutflo-audits/` that looks wrong (redact real hostnames/org names if you'd rather not share them)

Small friction is worth reporting too, not just crashes — confusing wording, a step that took longer than it should have, a question that was unclear.

## More

- Full install options — individual, team, enterprise-managed rollout: [docs/install.md](docs/install.md)
- Common questions: [docs/faq.md](docs/faq.md)
- Token costs and usage examples: [docs/token-costs.md](docs/token-costs.md)
- Contributing and release rules: [CONTRIBUTING.md](CONTRIBUTING.md)
- Skill-authoring conventions (for anyone extending this): [docs/skill-authoring-conventions.md](docs/skill-authoring-conventions.md)
- Full changelog: [CHANGELOG.md](CHANGELOG.md)

## License

Licensed under **Apache-2.0** — see the [LICENSE](LICENSE) file. This repository is public, so install fetches the plugin from `Scoutflo/ai-readiness` anonymously over HTTPS the same way `git` clones any public repo — no GitHub login or token required.
