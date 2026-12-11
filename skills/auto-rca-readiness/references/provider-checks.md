# Provider checks

What to read, per provider, for `ARR-001` to `ARR-004`. Every request is a GET with a read-only credential. Policy checks (`ARR-005`, `ARR-006`) need no provider call; see [SKILL.md](../SKILL.md).

| ID | Question |
| --- | --- |
| `ARR-001` | Does each alert keep one lasting ID every time it fires? Without it, repeats cannot be grouped into one case. |
| `ARR-002` | Are recovery messages set as Scoutflo expects? Its webhook starts nothing on a recovery, and its setup turns them off, so do not rely on one to close a case. |
| `ARR-003` | Will severity be readable? Policies match only `critical`, `error`, `warning`, `info` and `unknown`. |
| `ARR-004` | Is delivery to Scoutflo set up the way it needs? |

`ARR-002` and `ARR-004` are about webhook delivery. For alerts that arrive through Slack, report them `not-applicable`.

Results are `pass`, `warn`, `unknown` or `not-applicable`. A line that prints `unknown`, a read that was denied, failed or came back as something other than the expected JSON, or a list that was cut short is `unknown`, never `pass`. An empty list is `pass` only when the read itself succeeded and was complete.

Each block below stands alone. Fill the lines at its top from the target confirmed at the live-safety gate; the variable *names* come from `~/.scoutflo/toolkit.yaml`, and no value is ever printed. Configuration responses can hold webhook URLs, tokens and signing secrets, so each block prints only the filtered fields. Do not print or save a raw response.

## Prometheus and Alertmanager

Auth and connection: `audit-prometheus`, `audit-alertmanager`. Lasting ID: the alert's label set.

```bash
set -eu
PROM="https://your-prometheus.example.com"       # prometheus.url
AM=""                                            # prometheus.alertmanager_url, empty if none
AUTH="Accept: application/json"                  # or the auth header audit-prometheus builds
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

code=$(curl -sS -m 30 -o "$T/rules" -w '%{http_code}' -H "$AUTH" "$PROM/api/v1/rules?type=alert") || code=000
if [ "$code" = 200 ] && jq -e '.status == "success" and (.data.groups | type == "array")' "$T/rules" >/dev/null 2>&1; then
  jq -c '[.data.groups[].rules[] | .labels // {}] | {
    rules: length,
    id_changes_with_value: [.[] | select(any(.[]; test("(\\$|\\.)[Vv]alues?\\b")))] | length,
    severity: (map(.severity // "(none)" | ascii_downcase) | group_by(.) | map({(.[0]): length}) | add),
    with_service: [.[] | select(.service // .serviceName // ."service.name")] | length,
    with_environment: [.[] | select(.environment // .env // ."deployment.environment")] | length,
    with_team: [.[] | select(.team)] | length }' "$T/rules"
else
  echo "ARR-001 ARR-003 unknown: rules read failed (HTTP $code)"
fi

if [ -z "$AM" ]; then
  echo "ARR-002 ARR-004 unknown: no Alertmanager URL configured"
else
  code=$(curl -sS -m 30 -o "$T/am" -w '%{http_code}' -H "$AUTH" "$AM/api/v2/status") || code=000
  if [ "$code" = 200 ] && jq -e '.config.original | type == "string"' "$T/am" >/dev/null 2>&1; then
    jq -r '"alertmanager " + .versionInfo.version' "$T/am"
    # Routing keys and header NAMES only: no URL, token or header value is printed.
    jq -r '.config.original' "$T/am" | awk '
      { n = match($0, /[^ ]/) - 1 }
      h && n <= base { h = 0; child = 0 }
      h { if (!child) child = n
          if (n == child && /^ *[A-Za-z0-9_-]+:/) { sub(/:.*/, ""); print "      header name " $1 }
          next }
      g && /^ *- / { print; next }
      { g = 0 }
      /^ *(- )?group_by:/ { print; g = 1; next }
      /^ *(- )?(receiver|name|send_resolved):/ { print; next }
      /^ *(- )?payload:/ { print "      custom payload: set"; next }
      /^ *http_headers: *$/ { h = 1; base = n }'
  else
    echo "ARR-002 ARR-004 unknown: Alertmanager status read failed (HTTP $code)"
  fi
fi
```

| ID | Warn when |
| --- | --- |
| `ARR-001` | `id_changes_with_value` is above 0: a label templated from `$value` or `.Value` gives the same problem a new ID each time |
| `ARR-002` | the receiver that sends to Scoutflo does not set `send_resolved: false` (the default is `true`) |
| `ARR-003` | any rule is under `(none)` or a word other than `critical`, `error`, `warning`, `info`. Report the counts, and the service, environment and team counts |
| `ARR-004` | Alertmanager is older than 0.28.0; no route reaches the Scoutflo receiver; that route is not `group_by: ['...']` (a grouped notification is refused and not retried); the receiver shows no secret header name; or it sets a custom payload (refused) |

## Grafana

Auth and connection: `audit-grafana`. Lasting ID: the alert instance fingerprint, which comes from its labels.

```bash
set -eu
URL="https://your-grafana.example.com"           # grafana.url
TOKEN_VAR="GRAFANA_TOKEN"                        # grafana.token_env
[ -f "$HOME/.scoutflo/env" ] && . "$HOME/.scoutflo/env"
TOKEN=$(printenv "$TOKEN_VAR") || { echo "unknown: $TOKEN_VAR is not set"; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
get() { # <path> <jq shape check> <jq filter>
  code=$(curl -sS -m 30 -o "$T/body" -w '%{http_code}' -H "Authorization: Bearer $TOKEN" "$URL$1") || code=000
  if [ "$code" = 200 ] && jq -e "$2" "$T/body" >/dev/null 2>&1; then echo "$1"; jq -c "$3" "$T/body"; else echo "$1 unknown (HTTP $code)"; fi
}
get /api/health '.version | type == "string"' '{version}'
get /api/v1/provisioning/alert-rules 'type == "array"' \
  '[.[] | .labels // {}] | {rules: length, id_changes_with_value: [.[] | select(any(.[]; test("(\\$|\\.)[Vv]alues?\\b")))] | length, severity: (map(.severity // "(none)" | ascii_downcase) | group_by(.) | map({(.[0]): length}) | add)}'
get /api/ruler/grafana/api/v1/rules 'type == "object"' \
  '[.[][].rules[]? | .labels // {}] | {rules_visible: length, id_changes_with_value: [.[] | select(any(.[]; test("(\\$|\\.)[Vv]alues?\\b")))] | length, severity: (map(.severity // "(none)" | ascii_downcase) | group_by(.) | map({(.[0]): length}) | add)}'
get /api/v1/provisioning/contact-points 'type == "array"' '[.[] | {name, type, disableResolveMessage}]'
get /api/v1/provisioning/policies '.receiver | type == "string"' \
  '[.. | objects | select(has("receiver")) | {receiver, group_by}]'
```

The `provisioning` reads need `alert.provisioning:read`, which the Viewer role does not include. Without it, use the `ruler` line for `ARR-001` and `ARR-003` (it shows only folders the token can see, so `rules_visible: 0` is `unknown`), report `ARR-002` and the routing part of `ARR-004` as `unknown`, and name the missing permission. Ask the user which contact point sends to Scoutflo.

| ID | Warn when |
| --- | --- |
| `ARR-001` | `id_changes_with_value` is above 0 |
| `ARR-002` | the Scoutflo contact point does not have `disableResolveMessage: true` |
| `ARR-003` | severity is `(none)` or not one of the four words |
| `ARR-004` | Grafana is older than 12.0, or the policy that routes to the Scoutflo contact point does not group by `...` (each notification must carry one alert) |

## Datadog

Auth and connection: `audit-datadog`. Lasting ID: the monitor.

```bash
set -eu
SITE="datadoghq.com"                             # datadog.site
API_KEY_VAR="DD_API_KEY"                         # datadog.api_key_env
APP_KEY_VAR="DD_APP_KEY"                         # datadog.app_key_env
[ -f "$HOME/.scoutflo/env" ] && . "$HOME/.scoutflo/env"
K=$(printenv "$API_KEY_VAR") && A=$(printenv "$APP_KEY_VAR") || { echo "unknown: a Datadog key variable is not set"; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
# No page parameter: Datadog returns every monitor.
code=$(curl -sS -m 60 -o "$T/m" -w '%{http_code}' -H "DD-API-KEY: $K" -H "DD-APPLICATION-KEY: $A" "https://api.$SITE/api/v1/monitor") || code=000
if [ "$code" = 200 ] && jq -e 'type == "array"' "$T/m" >/dev/null 2>&1; then
  jq -c 'def tagged($p): [.[] | select(any(.tags[]?; startswith($p)))] | length;
    [.[] | select((.message // "") | test("@webhook-"))] as $w
    | {monitors: length, notify_a_webhook: ($w | length), webhook_handles: ([$w[].message | scan("@webhook-[A-Za-z0-9_-]+")] | unique),
       grouped_among_those: [$w[] | select(.multi == true)] | length,
       with_severity: tagged("severity:"), with_service: tagged("service:"), with_env: tagged("env:"), with_team: tagged("team:"),
       with_priority: [.[] | select(.priority != null)] | length}' "$T/m"
else
  echo "ARR-001 ARR-003 ARR-004 unknown: monitor read failed (HTTP $code)"
fi
```

| ID | Warn when |
| --- | --- |
| `ARR-001` | a monitor that notifies Scoutflo is grouped (`multi: true`): the webhook never starts an RCA for it. Those alerts reach Scoutflo only through Slack |
| `ARR-002` | nothing to warn about: Scoutflo ignores Datadog recoveries. `pass` |
| `ARR-003` | monitors lack a `severity:` tag. Warn state counts as `warning`; any other alert without the tag is `unknown`. Report the priority, service, env and team counts |
| `ARR-004` | no monitor mentions the Scoutflo webhook handle (ask the user which handle it is). The payload and secret header cannot be read here: ask the user to confirm they match Scoutflo's connect screen |

## Sentry

Auth and connection: `audit-sentry`. Lasting ID: the issue. A resolved issue that comes back keeps it.

Scoutflo does not accept Sentry webhooks yet, so `ARR-002` and `ARR-004` are `not-applicable`: Sentry alerts reach it through Slack. Do not tell the user to create a Sentry webhook. `ARR-003` is `not-applicable` too: Auto-RCA reads no severity from a Sentry Slack message.

```bash
set -eu
HOST="sentry.io"                                 # sentry.host
ORG="your-org"                                   # sentry.org
TOKEN_VAR="SENTRY_TOKEN"                         # sentry.token_env
[ -f "$HOME/.scoutflo/env" ] && . "$HOME/.scoutflo/env"
TOKEN=$(printenv "$TOKEN_VAR") || { echo "unknown: $TOKEN_VAR is not set"; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
code=$(curl -sS -m 30 -D "$T/h" -o "$T/d" -w '%{http_code}' -H "Authorization: Bearer $TOKEN" \
  "https://$HOST/api/0/organizations/$ORG/detectors/?type=metric_issue&per_page=100") || code=000
if [ "$code" != 200 ] || ! jq -e 'type == "array"' "$T/d" >/dev/null 2>&1; then
  echo "ARR-001 unknown: metric monitor read failed (HTTP $code)"
elif grep -i '^link:' "$T/h" | grep -q 'rel="next"; results="true"'; then
  echo "ARR-001 unknown: more than 100 metric monitors; this read is cut short"
else
  jq -c '{metric_monitors: length, enabled: [.[] | select(.enabled != false) | .name]}' "$T/d"
fi
```

| ID | Warn when |
| --- | --- |
| `ARR-001` | an enabled metric monitor notifies the Slack channel Scoutflo reads: its alerts have no lasting ID yet. This read does not show channels, so ask the user; unanswered is `unknown`. No enabled metric monitors is `pass` |

Self-hosted Sentry without that route answers 404: report `unknown`.

## Splunk On-Call

Auth and connection: `audit-splunk-oncall`. Lasting ID: the incident `entityId`.

```bash
set -eu
API_ID_VAR="SPLUNK_ONCALL_API_ID"                # splunk_oncall.api_id_env
API_KEY_VAR="SPLUNK_ONCALL_API_KEY"              # splunk_oncall.api_key_env
[ -f "$HOME/.scoutflo/env" ] && . "$HOME/.scoutflo/env"
I=$(printenv "$API_ID_VAR") && K=$(printenv "$API_KEY_VAR") || { echo "unknown: a Splunk On-Call variable is not set"; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
code=$(curl -sS -m 30 -o "$T/i" -w '%{http_code}' -H "X-VO-Api-Id: $I" -H "X-VO-Api-Key: $K" "https://api.victorops.com/api-public/v1/incidents") || code=000
if [ "$code" = 200 ] && jq -e '.incidents | type == "array"' "$T/i" >/dev/null 2>&1; then
  jq -c '[.incidents[].entityId // ""] | {incidents: length,
    ids_that_look_per_event: [.[] | select(test("[0-9]{10,}|[0-9a-f]{8}-[0-9a-f]{4}-"))] | length}' "$T/i"
else
  echo "ARR-001 unknown: incident read failed (HTTP $code)"
fi
```

| ID | Warn when |
| --- | --- |
| `ARR-001` | `ids_that_look_per_event` is above 0: one problem may get a new ID every time. This read covers recent incidents only; say so. No incidents is `unknown` |
| `ARR-002` | no read-only API shows this. `unknown`: ask the user to confirm the outgoing webhook sends only the events on Scoutflo's connect screen |
| `ARR-003` | `not-applicable`: Auto-RCA reads no severity from Splunk On-Call, so a severity policy matches only `unknown` |
| `ARR-004` | no read-only API shows outgoing webhooks. `unknown`: ask the user to confirm the outgoing webhook uses the payload from Scoutflo's connect screen |
