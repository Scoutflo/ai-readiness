---
name: doctor
description: Preflight connection check; a bundled read-only script reads ~/.scoutflo/toolkit.yaml, makes bounded read-only probes for each configured integration, and emits a JSON-per-check matrix with fix hints and distinct exit codes. Use when the user mentions doctor, preflight, connection check, cannot reach Grafana, Sentry, or Prometheus, 401 or timeout errors before an audit, or blocked audit checks. Do not use to create or rotate credentials (use connect) or for scored assessment (use the audit-* skills).
---

# Doctor: Connection Preflight

Doctor answers one question before any audit or setup skill spends your time: can this machine actually reach everything `~/.scoutflo/toolkit.yaml` says it can, with the credentials currently in the environment?

Run it after `/scoutflo:connect`, before your first `/scoutflo:audit-all`, and whenever an audit reports a blocked check. Every `audit-*` and `setup-*` skill re-runs the subset of these checks it needs as its own doctor gate; this skill is the full matrix in one place.

All checking lives in one bundled script, `scripts/doctor.sh`. It is read-only, non-interactive, and never prints a secret: credentials are checked for presence and used only by the selected request. The single exception to read-only is the optional Slack test post, which sends a visible message and runs only when you pass `--slack-test` after the user explicitly confirms. Doctor produces no `findings.json` and no score; it is a preflight, not an audit, and a failed check here is a stop-and-fix, never a finding.

## Prerequisites

- `curl` and `jq` required. Bounded JSON account/query probes and the Alertmanager, HyperDX and ClickHouse reads require curl 8.4 or newer; an older or unrecognized client version is refused before those reads.
- `yq` optional. Without it, the script falls back to a POSIX parser that handles the flat two-level layout of `templates/toolkit.yaml.example`. The shared enumerator also handles supported labeled lists; unsupported YAML must be simplified or parsed with a supported `yq`.
- A vendor CLI **only when its provider is configured**, with a named failure when missing: `kubectl` (a `kubernetes:` block), `aws` (`aws:`), `gcloud` (`gcp:`), `doctl` (`digitalocean:`), and `az` (`azure:`). Successful availability may be represented by the subsequent provider check rather than a separate binary pass row. Other configured providers use HTTP probes.

## Step 0: Report the storage location (no choice required)

**You do not have to decide where reports go.** By default they land in
`./scoutflo-audits/` next to wherever you run — zero configuration, and it just
works. This step simply *prints* the resolved location so you know where to look;
it never asks you to pick a directory. Setting a custom location is optional and
only matters if you want one durable history that follows you across folders.

The resolved location is:

- **`SCOUTFLO_AUDIT_DIR`** if you have exported it (opt-in, for a fixed location), else
- **`./scoutflo-audits`** — the default, next to where you launched Claude Code.

Why an env var and not a config value: every command runs in a *fresh shell*, which
inherits your environment but cannot read a per-run config file, so `SCOUTFLO_AUDIT_DIR`
is the only thing that reliably carries the location across all of them. `reports_dir`
in `~/.scoutflo/toolkit.yaml` is just a convenience — this step reads it to print the
one `export` line that pins the location, and flags it if set but not yet exported.
None of this is required to start; the default is fine for a first run.

```bash
set -eu
CFG="${SCOUTFLO_CONFIG:-}"
[ -n "$CFG" ] || for _c in "./.scoutflo/toolkit.yaml" "$(cat "$HOME/.scoutflo/active-config" 2>/dev/null || true)" "$HOME/.scoutflo/toolkit.yaml"; do [ -f "$_c" ] && { CFG="$_c"; break; }; done
[ -n "$CFG" ] || CFG="$HOME/.scoutflo/toolkit.yaml"

# What the runs will ACTUALLY write to (only the env var threads through fresh shells).
if [ -n "${SCOUTFLO_AUDIT_DIR:-}" ]; then EFFECTIVE="$SCOUTFLO_AUDIT_DIR"; EFFSRC="SCOUTFLO_AUDIT_DIR env"
else EFFECTIVE="./scoutflo-audits"; EFFSRC="default (launch directory)"; fi

# What the config ASKS for (used only to generate the export line / detect a gap).
RD=""
[ -f "$CFG" ] && RD="$(sed -n 's/^reports_dir:[[:space:]]*//p' "$CFG" | head -1 | sed 's/[[:space:]]*#.*$//; s/^"//; s/"$//; s/^'\''//; s/'\''$//')"

abspath() { case "$1" in "~"|"~/"*) set -- "$HOME${1#\~}";; esac; case "$1" in /*) printf '%s' "$1";; ./*) printf '%s/%s' "$(pwd)" "${1#./}";; *) printf '%s/%s' "$(pwd)" "$1";; esac; }
EFF_ABS="$(abspath "$EFFECTIVE")"
echo "Reports will be written to: ${EFF_ABS}"
echo "  (source: ${EFFSRC})"

if [ -n "$RD" ]; then
  RD_ABS="$(abspath "$RD")"
  if [ "$RD_ABS" != "$EFF_ABS" ]; then
    echo "  ACTION NEEDED: toolkit.yaml sets reports_dir to ${RD_ABS}, but runs write to"
    echo "  ${EFF_ABS} until SCOUTFLO_AUDIT_DIR is exported. Add this line to your shell"
    echo "  profile (~/.zshrc or ~/.bashrc) AND to ~/.scoutflo/env for scheduled runs,"
    echo "  then relaunch Claude Code:"
    echo "      export SCOUTFLO_AUDIT_DIR=\"${RD_ABS}\""
  fi
elif [ "$EFFSRC" = "default (launch directory)" ]; then
  echo "  This is the default and is fine to start. Optional: if you want one durable"
  echo "  history that follows you across folders, export SCOUTFLO_AUDIT_DIR to a fixed"
  echo "  absolute path once (add it to your shell profile, e.g. ~/.zshrc). Otherwise, just run from the same"
  echo "  folder each time and reports accumulate here with full run-to-run history."
fi

# A stray default tree while an explicit location is in force means unmerged history.
if [ "$EFFSRC" = "SCOUTFLO_AUDIT_DIR env" ] && [ -d "./scoutflo-audits" ] && [ "$EFF_ABS" != "$(pwd)/scoutflo-audits" ]; then
  echo "  WARNING: a separate ./scoutflo-audits exists in this folder from an earlier run;"
  echo "  its history will NOT merge with ${EFF_ABS}. Move it in or ignore it deliberately."
fi
```

## Step 1: Run the script

Fixed step: run as written, do not modify flags, do not re-implement the checks by hand.

```bash
# ${CLAUDE_PLUGIN_ROOT} is set by the plugin runtime. Running from a repo
# checkout instead: export CLAUDE_PLUGIN_ROOT as the repo root first.
OUT_DIR="${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}/doctor/$(date -u +%Y-%m-%d)"   # run directory for this doctor run
sh "${CLAUDE_PLUGIN_ROOT}/skills/doctor/scripts/doctor.sh" --out "${OUT_DIR}"
echo "doctor_exit=$?"
# Expect: doctor_exit=0 when every configured integration passes.
# 1 = toolkit.yaml missing, 2 = a required env var is unset, 3 = a live check failed.
```

The script emits one JSON line per check to stdout, human-readable progress to stderr, and appends every row to `${OUT_DIR}/matrix.tsv`. Reruns append below the earlier rows; for a clean table, delete `matrix.tsv` first or pass a fresh `--out`.

Flags:

| Flag | Meaning |
| --- | --- |
| `--out DIR` | Run directory for `matrix.tsv`. Default: `${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}/doctor/<UTC date>` — the `SCOUTFLO_AUDIT_DIR` env var if exported, else `./scoutflo-audits` (same as Step 0; `reports_dir` is not read here) |
| `--config FILE` | Config to read. Default: `~/.scoutflo/toolkit.yaml` |
| `--slack-test` | Send the Slack webhook test post. Only after explicit user confirmation; see below |
| `--cost-preflight` | Also run the AWS cost-read preflight (`report-standard/cost-preflight.sh`): one cheap read per cost IAM action group, one `cost-read:<group>` row each. Off by default, because it makes about 26 reads and four of them are Cost Explorer requests, which AWS bills at $0.01 each. Its rows are `pass` or `skipped`, never `fail`, so exit codes do not change |

## Step 2: Interpret the results

Judgment step: read the JSON lines and decide what to fix first. Each line has seven fields:

```json
{"integration":"grafana","check":"health","configured":"yes","env_var":"GRAFANA_TOKEN","result":"pass","http_code":"200","hint":"-"}
```

| Field | Meaning |
| --- | --- |
| `integration` | Template-order row: toolkit, grafana, sentry, pagerduty, datadog, elk, jsm, zenduty, splunk_oncall, groundcover, lgtm, prometheus, alertmanager, loki, tempo, mimir, victoriametrics, vmalert, signoz, newrelic, clickstack, digitalocean, gcp, aws, azure, github, kubernetes, slack. **When a block configures SEVERAL targets the value is `<block> (<label>)`, not the bare block name** — so a consumer matching the bare form alone silently matches zero rows on a multi-target config. Match `$1 == b || substr($1, 1, length(b) + 2) == b " ("`, and treat zero matches as a stop, never as a pass |
| `check` | What was checked: `env` (variable presence), a live endpoint (e.g. `health`, `identity`, `org`, `abilities`, `analytics`, `validate`, `monitors-read`, `cloudwatch-read`, `cost-permissions`, `kibana-status`, `alerting-health`, `alerts-read`, `teams-read`, `team-read`, `spaces`, `query`, `status`, `config`, `ready`, `rbac`, `account`, `vmalert-health`, `monitoring-api`, `webhook-post`, `cost-read-preflight`, `cost-read:<group>`), `binary-*`, or `configured` for unconfigured rows |
| `configured` | `yes` when the block exists with a non-empty `url`, `host`, `token_env`, `project`, `account_id`, or `context`. Unconfigured rows are informational, never failures |
| `env_var` | The `*_env` variable name, `none` when the block names no token, `-` when not applicable. Names only; values never |
| `result` | `pass`, `fail`, `env-missing`, `skipped`, or `warn` |
| `http_code` | Captured status code; `"000"` means the transport failed before any HTTP response; `null` for non-HTTP checks |
| `hint` | The concrete fix, quoting the observed failure shape (curl exit code or HTTP status), never a guess |

Result vocabulary:

- `pass`: the specific probe succeeded; it does not certify full audit scope or write permission.
- `warn`: an advisory condition, not proof of a failed provider read.
- `fail`: the check ran and failed. The hint says why and what to fix.
- `env-missing`: the block names a `*_env` variable that is not set in this shell. The integration's live checks are recorded as `skipped`, never attempted, so no empty Authorization header is ever sent.
- `skipped`: not attempted for a stated reason (unconfigured, blocked by `env-missing`, or the Slack post awaiting confirmation), or an informational read that ran and did not pass. The optional `cost-permissions` and `cost-read:<group>` rows use `skipped` for a read that ran and came back `DENIED`, `NOT-ENROLLED`, `ERROR` or similar; the hint carries that result and the AWS error code. Those rows exclude the audit checks they block; they are not a doctor failure. Skipped rows never fail the run.

Exit code precedence: `2` (env var missing) wins over `3` (live check failed), because loading the selected variable from the secret store may fix the live checks too. Fix in that order.

## Step 3: Render the connection matrix

```bash
OUT_DIR="${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}/doctor/$(date -u +%Y-%m-%d)"   # same directory used in Step 1
column -t -s "$(printf '\t')" "${OUT_DIR}/matrix.tsv"
```

Typical output:

```
integration      check         configured  env_var        result   http_code  hint
toolkit          binary-curl   yes         -              pass     -          -
toolkit          binary-jq     yes         -              pass     -          -
grafana          env           yes         GRAFANA_TOKEN  pass     -          -
grafana          health        yes         GRAFANA_TOKEN  pass     200        -
grafana          identity      yes         GRAFANA_TOKEN  pass     200        -
sentry           env           yes         SENTRY_TOKEN   env-missing  -      use /scoutflo:connect to save SENTRY_TOKEN, then rerun doctor
sentry           org           yes         SENTRY_TOKEN   skipped  -          blocked: SENTRY_TOKEN is not set
prometheus       query         yes         none           fail     000        curl exit 7: connection refused; wrong port, service not exposed, or the port-forward is not running
loki             configured    no          -              skipped  -          add a loki block via /scoutflo:connect if you run Loki
kubernetes       rbac          yes         -              pass     -          -
slack            webhook-post  yes         SCOUTFLO_SLACK_WEBHOOK  skipped  -  test post sends a visible channel message; rerun with --slack-test after the user confirms
```

Close with a verdict:

- Exit 0: "The configured preflight probes passed." Run `/scoutflo:map-topology` using its Kubernetes mode when a context is selected, or its Cloud Mode for a configured supported cloud estate; then run `/scoutflo:audit-all` or the selected provider audit. A passed preflight does not establish estate completeness or customer readiness.
- Exit 1: no `~/.scoutflo/toolkit.yaml` yet — run `/scoutflo:connect` first, then rerun doctor.
- Exit 2 or 3: name the affected skills, fix, then rerun doctor. Exit 2 wording names the env var ("audit-sentry will not run until SENTRY_TOKEN is set"); exit 3 wording quotes the live evidence ("grafana failed its live check: http_code 000, curl exit 7 - host unreachable"), never the env var. Never advise starting an audit over a failed row, and never downgrade a doctor failure into a finding.

Verify the verdict mechanically before declaring it:

```bash
OUT_DIR="${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}/doctor/$(date -u +%Y-%m-%d)"   # same directory used in Step 1
awk -F '\t' 'NR>1 && $3=="yes" && ($5=="fail" || $5=="env-missing")' "${OUT_DIR}/matrix.tsv"
# Expect: no output. Every printed row is exactly a check still to fix.
```

## What the script checks

Small read-only probes for each configured integration; identity, capability and fallback checks may require several calls. Unconfigured integrations are skipped cleanly; they are never failures.

| Integration | Live check | Healthy | Common failure meaning |
| --- | --- | --- | --- |
| grafana | GET `/api/health`, then GET `/api/org` | 200, 200 | 401: bad or expired token. 403 on `/api/org` with health 200: token authenticated but lacks even the Viewer basic role. Transport failure: wrong `grafana.url`. `GET /api/user` is deliberately never used: confirmed live on Grafana 10.4.1 that a real, correctly-scoped service-account token hard-403s there regardless of role, since that endpoint identifies an interactively logged-in user, not a service account |
| sentry | GET `/api/0/organizations/<org>/` | 200 | 404: wrong region host or org slug; run the region probe in `connect` `references/providers.md` |
| pagerduty | GET `/abilities`, then POST `/analytics/metrics/incidents/all` (read-only filter body) | 200, 200 | 401 on abilities: key invalid/revoked or wrong region host (`pagerduty.region` us vs eu). The analytics probe never fails the run: 402/403 there records `skipped` with a reason, because read-only keys are documented GET-only and Analytics may be plan-gated; audit-pagerduty reads that row to include or honestly exclude its actionability section |
| elk | Identity: GET `/api/status`; scope: GET `/api/alerting/_health` (Kibana, `Authorization: ApiKey`) | Identity requires 200 JSON with `version.number`; alerting health may be blocked | `/api/status` 401 means unauthenticated, 403 means target identity cannot be verified with this scope, and 404 means the configured base URL/path is wrong. After identity passes, `/api/alerting/_health` 401/403/404 is a non-fatal evidence gap that `audit-elk` records as blocked; its health fields are audit signals, not the identity gate |
| datadog | GET `/api/v1/validate` (API key), then GET `/api/v1/monitor?page_size=1` (app key + `monitors_read`) | 200, 200 | Datadog needs a key PAIR; both headers are sent together. 403 on validate: API key wrong or wrong `datadog.site` (a valid key on the wrong site 403s). 403 on monitor: app key invalid, unscoped for `monitors_read`, or its creating user was disabled (app keys are user-bound). A `cost-permissions` row records only whether the usage-summary probe returned HTTP 200; its response content, `billing_read` and estimated-cost access remain unverified; a miss there is `skipped`, never a failure — audit-datadog reads it to run or exclude the non-scored cost section |
| jsm | resolve `cloud_id` (from `jsm.cloud_id`, else the unauthenticated `tenant_info` route), then GET `/jsm/ops/api/<cloud_id>/v1/alerts?size=1` (Atlassian API token over Basic auth) | non-empty cloud_id, then 200 | No cloud_id: `jsm.site` wrong or its `tenant_info` route blocked; set `jsm.cloud_id` explicitly. 401: bad token or email (the token is the Basic password, not a classic Opsgenie GenieKey). 403: the token's user has no JSM Operations access. 404: wrong `cloud_id` or the site has no Operations |
| splunk_oncall | GET `/api-public/v1/team/{team_slug}` at `api.victorops.com`; `X-VO-Api-Id` + `X-VO-Api-Key` | 200 and exact team slug | Requires both named variables and a configured team identity. Rejects redirects, HTML, missing/wrong/duplicate slug and malformed bodies. 401/403 means access not established; 429 means retry later. A successful read does not establish write permission or message delivery |
| zenduty | GET `/api/account/teams/` (`Authorization: Token <key>`) | 200 | 401/403: key invalid or not prefixed correctly — the header must be `Authorization: Token <key>` (the literal word `Token`, not `Bearer`). 429: rate-limited — Zenduty's per-endpoint-class limits are tight; wait ~1 minute. Zenduty has no read-only key scope, so a Bot Token (Beta) is the least-privilege path |
| groundcover | POST `/api/monitors/list` (`Authorization: Bearer`, `{"sources":[]}`) | 200 | There is no whoami endpoint, so listing monitors is the auth probe (a read-by-query POST, not a mutation). 401: key invalid. 403: key lacks Viewer access, or this is a multi-backend account and `groundcover.backend_id` (the `X-Backend-Id` header) is missing or wrong |
| lgtm | validate `lgtm.runtime_mode`; for `kubernetes`, require `kubernetes.context` | exactly one of `kubernetes`, `ec2-systemd`, `docker`, `external`; Kubernetes also has a configured context | Missing/placeholder/unknown mode: audit-lgtm cannot choose platform checks safely. A declared non-Kubernetes mode is still backed by live runtime evidence during the audit; doctor validates the config contract, not the host itself |
| prometheus | GET `/api/v1/query?query=vector(1)` | 200 | `vector(1)` succeeds even with zero targets, so it tests the API, not your fleet. `/-/ready` is deliberately not used: it varies by deployment |
| alertmanager | GET `/api/v2/status` | 200 | 404 with a working root usually means the URL points at something other than Alertmanager |
| loki, tempo, mimir | GET `/ready` | 200 | Behind a multi-tenant gateway or path prefix, `/ready` may 404 while queries work; verify the health path against your deployment before concluding the store is down |
| victoriametrics | GET `/health`, else the cluster query path | 200 | Single-node VM answers `/health` at the root; cluster VM (vmselect) 400/404s there, so on a non-200 doctor retries `GET /select/0/prometheus/api/v1/query?query=1` (tenant 0) and passes on a `{"status":"success"}` JSON body — a healthy cluster store no longer false-fails. A non-default tenant serves under `/select/<tenant>/…`; note which flavor and tenant you run |
| vmalert | GET `/health` | 200 | If `/health` is not exposed in your setup, `GET /api/v1/rules` returning JSON is an equivalent read-only proof |
| digitalocean | `doctl` installed (binary check), then GET `/v2/account` | doctl present, then 200 | `binary-doctl fail`: `doctl` not installed but a `digitalocean:` block is configured (audit-digitalocean is doctl-based) — install doctl. 401: token missing, invalid, or expired. 403: token valid but scoped too low for account read |
| gcp | `gcloud auth print-access-token` (or `application-default` when `credentials_env` is set), then GET the Monitoring API `notificationChannels` | non-empty token, then 200 | No token at all: not logged in, or the key file `credentials_env` names is missing or invalid; run `gcloud auth login` or fix the key file. 403 on the API call: identity lacks `monitoring.viewer`. 404: `gcp.project` is wrong |
| aws | `aws sts get-caller-identity`, then `aws cloudwatch describe-alarms --max-records 1` (via the AWS CLI, honoring `aws.profile`/`aws.region`); an optional `cost-permissions` row records only whether `compute-optimizer get-enrollment-status` completed successfully | identity resolves, then reachable | Identity fails: no credentials in the chain (env, profile, or assumed role) — run `aws configure` or export credentials. A resolved identity whose account differs from `aws.account_id` is an account-mismatch **stop**, not a warning. `cloudwatch-read fail`: the principal lacks `cloudwatch:DescribeAlarms` (grant the read-only policy in `connect` `references/providers.md`). The optional row is `skipped`, never a failure, when this metadata call fails or `aws.cost_checks` is false. A `pass` does not validate enrollment state, recommendation reads, Cost Explorer or Support access; audit-aws validates those per check in its non-scored cost section. With `--cost-preflight` (and `aws.cost_checks` not false, and `aws.region` set) doctor also runs `report-standard/cost-preflight.sh` and writes one `cost-read:<group>` row per IAM action group: `pass` when the read succeeded, otherwise `skipped` with the result (`DENIED`, `NOT-ENROLLED`, `NEEDS-SUPPORT-PLAN`, `NOT-IN-ORG`, `SKIPPED`, `ERROR`), the AWS error code and the COST-AWS checks it blocks. The result comes from the exit status and the AWS error code, never from message text |
| kubernetes | `kubectl --context <ctx> auth can-i get pods` | `yes` | `no`: the context reaches the cluster but lacks read RBAC; bind the `view` ClusterRole. A context error: the config value does not exist in your kubeconfig; run `kubectl config get-contexts` |
| clickstack | Independent ClickHouse `SELECT 1` and HyperDX health/API checks | ClickHouse requires HTTP200 and exact result1; HyperDX requires one compatible JSON array/envelope | Refused configured access is blocked, not a scope exclusion. Session-variable presence is not verified login. Probe bodies remain in memory |
| signoz | Version, authenticated rules read, optional ClickHouse probe | Expected JSON plus successful optional SQL read | A successful version endpoint does not establish authenticated rules access; each lane has its own result |
| newrelic | Region-selected NerdGraph account read | Expected actor/account JSON | Verify region, account and User key; HTTP status alone cannot identify the cause |
| azure | `az account show --subscription <configured id>` | Command succeeds for the selected subscription | Missing CLI, login or inaccessible subscription prevents that lane |
| github | Organization lookup, then user lookup on404 | Selected login resolves | This establishes lookup reachability, not access to every repository |
| slack | POST test message (only with `--slack-test`) | 200 and the message appears | 404 or `no_service`: the webhook was revoked; create a new one via `/scoutflo:connect` |

Authentication headers are sent only when every required credential variable for that provider is named and nonempty. The metrics-family blocks (`prometheus`, `loki`, `tempo`, `mimir`, `victoriametrics`) may instead name a `basic_user_env` + `basic_pass_env` pair for basic-auth-fronted endpoints; when both are set, basic auth overrides the bearer token, and the same never-send-empty rule applies. PagerDuty uses its own `Authorization: Token token=<key>` scheme rather than a Bearer header, Datadog uses a `DD-API-KEY` + `DD-APPLICATION-KEY` header pair, Kibana uses `Authorization: ApiKey <encoded>`, JSM Operations uses HTTP Basic auth (`email:token`) with an Atlassian API token, Zenduty uses `Authorization: Token <key>` (the literal word `Token`, not `Bearer`), Splunk On-Call uses `X-VO-Api-Id` + `X-VO-Api-Key`, and Groundcover uses `Authorization: Bearer <key>` plus an `X-Backend-Id` header on multi-backend accounts; the same never-send-empty rule applies to all of them. A named-but-unset variable yields `env-missing`, not a call with an empty header. GCP has no static `token_env`; its identity comes from `gcloud`, and the same empty-credential rule applies: no access token, no call.

## The Slack test post

This is the one check that writes: it posts a visible message to your channel. Ask the user for explicit confirmation in the conversation before passing `--slack-test`; if declined or unanswered, the default `skipped` row is a valid healthy-enough state. The webhook URL is itself the credential; the script never prints it, and neither should you.

```bash
# Only after the user has explicitly confirmed the visible test post.
OUT_DIR="${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}/doctor/$(date -u +%Y-%m-%d)"   # run directory for this doctor run
sh "${CLAUDE_PLUGIN_ROOT}/skills/doctor/scripts/doctor.sh" --out "${OUT_DIR}" --slack-test
echo "doctor_exit=$?"
# Expect: doctor_exit=0 and a slack webhook-post row with result pass, http_code 200.
```

## The AWS cost-read preflight

`--cost-preflight` is opt-in. It makes about 26 read-only AWS calls, and four of them are Cost Explorer requests, which AWS bills at $0.01 each (https://aws.amazon.com/aws-cost-management/aws-cost-explorer/pricing/, read 2026-12-15). Run it only when the user is about to run `audit-cost` or the audit-aws cost section and wants to know which cost checks will be excluded. Tell the user about the billed reads and ask first; if declined or unanswered, run doctor without the flag.

```bash
# Only after the user has agreed to the billed Cost Explorer reads.
sh "${CLAUDE_PLUGIN_ROOT}/skills/doctor/scripts/doctor.sh" --out "${OUT_DIR}" --cost-preflight
echo "doctor_exit=$?"
```

Each `cost-read:<group>` row is `pass` or `skipped`. A `skipped` row with `DENIED` means the audit excludes the checks named after `blocks`, with that reason; it does not fail doctor and does not change the exit code. If the preflight itself could not run, one `cost-read-preflight` row says why (the script's own error line, or the identity reason) and how to rerun it by hand. Read timeouts follow `AWS_CONNECT_TIMEOUT` (default 5 s) and `AWS_READ_TIMEOUT` (default 20 s).

## Fix hints per failure class

The script's hints quote the observed failure shape. This table is the deeper read once you have a row in hand:

| Failure class | Likely cause | Fix |
| --- | --- | --- |
| exit 1, config not found | No `~/.scoutflo/toolkit.yaml` | Run `/scoutflo:connect` (or export `SCOUTFLO_CONFIG` if yours lives elsewhere); it seeds the file from `templates/toolkit.yaml.example` |
| `env-missing` | The selected credential variable did not resolve | Save it through `/scoutflo:connect` or the shipped secret-store writer, then rerun. An exported-only variable works only if the plugin process inherits it |
| `http_code` 000, curl exit 6 | DNS lookup failed | Typo in the URL, or the host resolves only on VPN or internal DNS |
| `http_code` 000, curl exit 7 | Connection refused | Wrong port, service not exposed, or the port-forward is not running |
| `http_code` 000, curl exit 28 | Timeout | Firewall or network path; confirm you can reach the host at all before raising `CURL_MAX_TIME` |
| `http_code` 000, curl exit 35 or 60 | TLS failure | Internal CA not trusted by your system; install the CA properly, never disable verification |
| `http_code` 000, curl exit 52, 55, or 56 | Connection dropped mid-transfer (no HTTP response) | A proxy or corporate firewall between you and the host, not the token; retry once with proxy vars cleared (`env -u HTTPS_PROXY -u https_proxy ...`) and confirm the host is reachable from this network. It is never an auth (401/403) error |
| HTTP 401 | Authentication refused; exact cause not established | Verify the selected target, credential type and provider-specific response before replacing credentials |
| HTTP 403 | Access refused; validity and required scope remain unproven | Check target, region, key type and documented read requirements with the administrator; do not widen access based on the status alone |
| HTTP 404 | Wrong path, wrong region host, or a path prefix | Sentry: run the region probe. Gateways: verify the health path against your deployment |
| kubernetes `rbac` fail with "no" | Context reaches the cluster, read RBAC missing | Bind the `view` ClusterRole per `connect` `references/providers.md` |
| kubernetes `rbac` fail with a context error | `kubernetes.context` not in your kubeconfig | `kubectl config get-contexts`, then fix the config value |
| A key you set reads as unconfigured | Block name or indentation mismatch, or nesting beyond the fallback parser | Compare against `templates/toolkit.yaml.example`; install `yq` for anything nested |

## Common Failure Modes

| Failure | Prevention |
| --- | --- |
| Doctor passes in one terminal, the audit fails in another | Use the shared secret-store resolver in both steps; each command runs in a fresh shell and loads its selected variable names |
| Empty `Authorization` header sent to an unauthenticated endpoint, causing a proxy 401 | Run the bundled script; it attaches the header only when `token_env` is named and set. Never hand-roll a check that adds the header unconditionally |
| Checks re-implemented inline instead of running the script | The script is the check contract: exit codes, JSON shape, and header guards live there. Inline curl loops drift and leak |
| `/ready` 404 behind a path-prefixed gateway read as "service down" | Health paths vary by deployment; verify the path, and treat a successful real query as authoritative |
| Sentry 404 read as "org does not exist" | Wrong region host; probe both region hosts before concluding anything about the org |
| Grafana health `ok` but every later audit call 403 | The script checks identity via `/api/org` during doctor, not mid-audit; fix the 403 row before any audit |
| Cost preflight run on every doctor call because "it is only reads" | Cost Explorer bills each request; pass `--cost-preflight` only after the user agrees, and read `DENIED` rows as excluded checks, not a failed doctor |
| Slack test post fired without asking | The post is visible to the channel; pass `--slack-test` only on explicit confirmation, and `skipped` is a valid state |
| Secret value printed while debugging a failing check | Debug with the recorded `http_code` and curl exit codes; the script never prints values, and neither should any manual follow-up |
| A failed doctor row carried into an audit as a "blocked finding" | Doctor failures stop the run; fix and rerun doctor before starting any audit |
| Stale rows read after a rerun into the same `--out` directory | `matrix.tsv` appends; delete it first or use a fresh `--out`, and treat the JSON stdout of the latest run as the truth |
