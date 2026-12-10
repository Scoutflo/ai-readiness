---
name: auto-rca-readiness
description: 'Read-only, non-scored check of whether alerts are ready for Scoutflo Auto-RCA, for Prometheus/Alertmanager, Grafana, Datadog, Sentry and Splunk On-Call: will repeats and recoveries group into one case, and will draft run/skip policies actually match. Use when the user asks about Auto-RCA readiness, run or skip policies, why an Auto-RCA policy never matches, or what to fix before turning Auto-RCA on. Warns, never blocks. Do not use for a provider score (use audit-<provider>), alert noise analysis (use alert-fatigue), or investigating an incident (use rca).'
---

# auto-rca-readiness

Two questions, answered before Auto-RCA is turned on:

1. **Will alerts group correctly?** Repeats need the same lasting ID to land in one case.
2. **Will the run/skip policies match?** A policy that names a field the alert does not carry never matches, and nothing tells you.

This check is advice. It never blocks, changes nothing, produces no score, and makes no call to Scoutflo. It does not need Auto-RCA to be enabled.

It reads configuration, so it shows what is set up, not that Scoutflo has received or matched an alert. A passing policy can match only once Auto-RCA policies are enabled for the account.

## What it covers

| ID | Check | Needs |
| --- | --- | --- |
| `ARR-001` | Each alert keeps one lasting ID | provider reads |
| `ARR-002` | Recovery messages are set up as Scoutflo expects | provider reads |
| `ARR-003` | Severity is readable | provider reads |
| `ARR-004` | Delivery to Scoutflo is set up as needed | provider reads |
| `ARR-005` | Draft policies are valid | local file only |
| `ARR-006` | Each field a policy uses is sent by its providers | local file only |

Providers: `prometheus` (with Alertmanager), `grafana`, `datadog`, `sentry`, `victorops` (Splunk On-Call). Others are reported as not covered.

## Step 1: ask what to check

Confirm three things, using what the user already said and `~/.scoutflo/toolkit.yaml` before asking:

- Which providers send alerts to Scoutflo, or will.
- How they arrive: **webhook** or **Slack**.
- Whether they have run/skip policies in mind.

If the user only wants the policy check, skip Step 3. It needs no credentials.

## Step 2: check the policies (offline)

A policy is a name, one action (`run` or `skip`), an on/off flag, the integration it applies to (`null` for all) and the alerts it matches. Resolved and waiting alerts are always skipped, before any policy. All conditions must hold. An empty condition matches anything, and a policy for every integration needs at least one condition.

If the user described policies in words, write them to `${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}/auto-rca-readiness/policies.json`, show the file and let them correct it:

```json
{
  "policies": [
    {
      "name": "Skip info alerts",
      "integrationId": null,
      "actions": ["skip"],
      "enabled": true,
      "match": { "severity": ["info"], "labels": { "env": ["staging"] } }
    }
  ]
}
```

Match fields: `provider`, `kind`, `status`, `severity`, `priority`, `title`, `service`, `environment`, `team`, and `labels`. The allowed words and size limits are in [references/contract.json](references/contract.json).

`service`, `environment` and `team` come from labels or tags: `service`, `serviceName` or `service.name`; `environment`, `env` or `deployment.environment`; and `team`. A pass means the provider can carry the field, not that these alerts do, so confirm the label exists. Environment words match their common short forms (`prod` and `production`, `stage` and `staging`, `dev` and `development`).

Then run the checker once per delivery path in use:

```bash
sh "${CLAUDE_PLUGIN_ROOT}/skills/auto-rca-readiness/lib/check-policies.sh" \
  "${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}/auto-rca-readiness/policies.json" \
  --providers prometheus,datadog --path webhook
```

Read the result as:

- `valid: false`: Scoutflo would refuse or ignore the policy. Show each error and the corrected line.
- `fail`: the policy can never match that provider on that path. Offer the working form, usually a `labels` condition.
- `warn`: the policy is valid but may never match, such as a `no_data` status on a Grafana webhook. Say so plainly and suggest testing it.
- `unknown`: the provider is not covered, or Scoutflo does not accept its webhooks yet (Sentry: use Slack).

Slack messages carry less than webhooks: a Slack alert is `open` (or `acknowledged` on Splunk On-Call), Sentry gives only a title, and Splunk On-Call gives no service, environment, team or labels.

Never report the exit status as the verdict; exit 0 only means the file was checked.

## Step 3: check the providers (read-only)

**Doctor gate.** Run doctor once and read the rows for the selected providers:

```bash
OUT_DIR="${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}/auto-rca-readiness/doctor-$(date -u +%Y%m%dT%H%M%SZ)"
sh "${CLAUDE_PLUGIN_ROOT}/skills/doctor/scripts/doctor.sh" --out "${OUT_DIR}" >/dev/null || true
awk -F'\t' '$1 ~ /^(prometheus|alertmanager|grafana|datadog|sentry|splunk_oncall)( \(|$)/' "${OUT_DIR}/matrix.tsv"
```

Read a provider only when it has rows here and its live checks say `pass`. No row, `fail`, `env-missing` or `skipped` means that provider is `unknown`: give doctor's hint and carry on with the others.

**Live-safety gate.** Before the first read of a provider, run the identity step of its audit and show the user the target it prints: [Prometheus](../audit-prometheus/SKILL.md#live-safety-gate), [Grafana](../audit-grafana/SKILL.md#live-safety-gate), [Datadog](../audit-datadog/SKILL.md#live-safety-gate), [Sentry](../audit-sentry/SKILL.md#live-safety-gate), [Splunk On-Call](../audit-splunk-oncall/SKILL.md#live-safety-gate) (its `collect.sh --plan` prints the target). If the URL, organization or account differs from `~/.scoutflo/toolkit.yaml`, or the user does not confirm it, stop for that provider. With several targets of one provider, ask which one. GET requests only.

Then run `ARR-001` to `ARR-004` from [references/provider-checks.md](references/provider-checks.md).

**Secrets.** Never print or write tokens, webhook URLs or raw configuration responses. Redact as in [secret-redaction.md](../../report-standard/secret-redaction.md).

## Step 4: report

Write `${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}/auto-rca-readiness/<date>/readiness.md`, and give the same summary in chat:

1. One line per provider: configuration looks ready, ready with warnings, or not checked, and why.
2. What to fix, most important first: the check ID, what will go wrong, how many alerts or rules it affects, and the exact change.
3. Policies: which ones can match, which never will, and the corrected version. Say that Auto-RCA policies must be enabled for the account before any of them applies.
4. What could not be checked.

State the date in `contract_checked`: policy rules are Scoutflo's as of that date, and the Scoutflo app's own validation has the final say.

Fixes are the user's to apply. For provider configuration changes, point to the matching `setup-*` skill where one exists.

## Common Failure Modes

| Symptom | Cause | What to do |
| --- | --- | --- |
| A policy passes but never matches | The alerts lack the label, or its value is spelled differently, for example `checkout-api` against `checkout` | Compare with values seen in Step 3. Matching ignores case and surrounding space, not spelling |
| `severity` policy matches nothing | The provider uses its own words, such as `page` or `P1` | Report under `ARR-003`; change the label, or match it under `labels` |
| Everything is `unknown` | Providers not configured or reads denied | Run `/scoutflo:connect`, then rerun. The policy check still works without it |
| The checker exits 2 | The policy file is not valid JSON or is empty | Fix the file; nothing was checked |
| The user expects this to switch Auto-RCA on | It only reports | Auto-RCA is set up in the Scoutflo app |
