#!/bin/sh
# The offline Auto-RCA policy checker: validity (ARR-005) and whether each
# field a policy uses is sent by its providers (ARR-006).
set -eu
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
CHECK="$ROOT/skills/auto-rca-readiness/lib/check-policies.sh"
CONTRACT="$ROOT/skills/auto-rca-readiness/references/contract.json"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FAIL=0

# expect <label> <jq filter that must be true> <policy json> [checker args...]
expect() {
  label=$1; filter=$2; printf '%s' "$3" > "$TMP/p.json"; shift 3
  if out="$(sh "$CHECK" "$TMP/p.json" "$@" 2>&1)" && printf '%s' "$out" | jq -e "$filter" >/dev/null; then
    echo "ok - $label"
  else
    echo "not ok - $label"; printf '%s\n' "$out"; FAIL=1
  fi
}

# refuse <label> <file content> [checker args...] — must exit 2, never report clean
refuse() {
  label=$1; printf '%s' "$2" > "$TMP/p.json"; shift 2
  rc=0; sh "$CHECK" "$TMP/p.json" "$@" >/dev/null 2>&1 || rc=$?
  if [ "$rc" -eq 2 ]; then echo "ok - $label"; else echo "not ok - $label (exit $rc)"; FAIL=1; fi
}

policy() { printf '{"name":"p","integrationId":null,"actions":["skip"],"enabled":true,"match":%s}' "$1"; }

expect "a field the provider lacks fails" \
  '.policies[0].providers[0].result == "fail"' \
  "$(policy '{"priority":["P1"]}')" --providers grafana

expect "service is read from labels on Grafana" \
  '.policies[0].providers[0].result == "pass"' \
  "$(policy '{"service":["checkout"]}')" --providers grafana

expect "Splunk On-Call has no severity" \
  '.policies[0].providers[0].result == "fail"' \
  "$(policy '{"severity":["critical"]}')" --providers victorops

expect "a provider with no severity still matches unknown" \
  '.policies[0].providers[0].result == "pass"' \
  "$(policy '{"severity":["unknown"]}')" --providers victorops

expect "Datadog priority is a webhook field" \
  '.policies[0].providers[0].result == "pass"' \
  "$(policy '{"priority":["P1"]}')" --providers datadog --path webhook

expect "Datadog priority is missing on Slack" \
  '.policies[0].providers[0].result == "fail"' \
  "$(policy '{"priority":["P1"]}')" --providers datadog --path slack

expect "a status a webhook rarely gets warns" \
  '.policies[0].providers[0].result == "warn"' \
  "$(policy '{"status":["no_data"]}')" --providers grafana

expect "a kind the provider never sends fails" \
  '.policies[0].providers[0].result == "fail"' \
  "$(policy '{"kind":["incident"]}')" --providers prometheus

expect "match.provider limits which providers are checked" \
  '[.policies[0].providers[].provider] == ["sentry"]' \
  "$(policy '{"provider":["sentry"],"kind":["issue"]}')" --providers prometheus,grafana

expect "an uncovered provider is unknown, not pass" \
  '.policies[0].providers[0].result == "unknown"' \
  "$(policy '{"severity":["info"]}')" --providers pagerduty

expect "a skip of everything from one integration is called out" \
  '.policies[0].valid and (.policies[0].warnings | length == 1)' \
  '{"name":"p","integrationId":"int-1","actions":["skip"],"enabled":true,"match":{}}' --providers grafana

expect "an account-wide policy with no conditions is invalid" \
  '.policies[0].valid == false' "$(policy '{}')" --providers grafana

expect "a policy on resolved alerts never applies" \
  '.policies[0].providers[0].result == "fail"' \
  "$(policy '{"status":["resolved","waiting"]}')" --providers grafana

expect "a status the provider never sends fails" \
  '.policies[0].providers[0].result == "fail"' \
  "$(policy '{"status":["acknowledged"]}')" --providers prometheus

expect "a status the provider sends passes" \
  '.policies[0].providers[0].result == "pass"' \
  "$(policy '{"status":["acknowledged"]}')" --providers victorops --path slack

expect "Sentry webhook is not available yet" \
  '.policies[0].providers[0].result == "unknown"' \
  "$(policy '{"title":["Boom"]}')" --providers sentry --path webhook

expect "a missing integrationId is invalid" \
  '.policies[0].valid == false' \
  '{"name":"p","actions":["skip"],"enabled":true,"match":{}}' --providers grafana

expect "run and skip together are invalid" \
  '.policies[0].valid == false' \
  '{"name":"p","integrationId":null,"actions":["run","skip"],"enabled":true,"match":{}}' --providers grafana

expect "enum values are case-sensitive" \
  '.policies[0].valid == false' "$(policy '{"severity":["Info"]}')" --providers grafana

expect "a dotted label name is invalid" \
  '.policies[0].valid == false' "$(policy '{"labels":{"a.b":["x"]}}')" --providers grafana

expect "an empty label value list is invalid" \
  '.policies[0].valid == false' "$(policy '{"labels":{"env":[]}}')" --providers grafana

expect "an unknown match key is invalid" \
  '.policies[0].valid == false' "$(policy '{"host":["a"]}')" --providers grafana

expect "a non-object policy is invalid, not a crash" \
  '.policies[0].valid == false' '["nope"]' --providers grafana

expect "a wrapped list is read in order" \
  '[.policies[].valid] == [true,false]' \
  "{\"policies\":[$(policy '{"title":["x"]}'),{}]}" --providers grafana

refuse "an empty file is refused" "" --providers grafana
refuse "broken JSON is refused" "{" --providers grafana
refuse "an empty policy list is refused" "[]" --providers grafana
refuse "providers are required" "$(policy '{}')"
refuse "a provider list with no names is refused" "$(policy '{}')" --providers ,
refuse "an unknown path is refused" "$(policy '{}')" --providers grafana --path email

expect "a Slack alert is never no_data" \
  '[.policies[0].providers[].result] == ["fail","fail"]' \
  "$(policy '{"status":["no_data"]}')" --providers grafana,datadog --path slack

expect "Datadog no_data matches on webhook" \
  '.policies[0].providers[0].result == "pass"' \
  "$(policy '{"status":["no_data"]}')" --providers datadog

expect "Sentry kind issue never arrives from Slack" \
  '.policies[0].providers[0].result == "fail"' \
  "$(policy '{"kind":["issue"]}')" --providers sentry --path slack

for key in '"severity":["critical"]' '"service":["a"]' '"environment":["prod"]' '"team":["a"]' '"labels":{"a":["b"]}'; do
  expect "Sentry on Slack has no $key" \
    '.policies[0].providers[0].result == "fail"' \
    "$(policy "{$key}")" --providers sentry --path slack
done

for key in '"service":["a"]' '"environment":["prod"]' '"team":["a"]' '"labels":{"a":["b"]}'; do
  expect "Splunk On-Call on Slack has no $key" \
    '.policies[0].providers[0].result == "fail"' \
    "$(policy "{$key}")" --providers victorops --path slack
  expect "Splunk On-Call on webhook has $key" \
    '.policies[0].providers[0].result == "pass"' \
    "$(policy "{$key}")" --providers victorops --path webhook
done

expect "Datadog Slack labels may be missing" \
  '.policies[0].providers[0].result == "warn"' \
  "$(policy '{"labels":{"a":["b"]}}')" --providers datadog --path slack

expect "Prometheus carries a team" \
  '.policies[0].providers[0].result == "pass"' \
  "$(policy '{"team":["a"]}')" --providers prometheus

expect "a repeated value is invalid" \
  '.policies[0].valid == false' "$(policy '{"title":["a","a"]}')" --providers grafana

expect "a label name starting with a dollar is invalid" \
  '.policies[0].valid == false' "$(policy '{"labels":{"$a":["x"]}}')" --providers grafana

expect "a provider that is not an id is invalid" \
  '.policies[0].valid == false' "$(policy '{"provider":["Grafana Cloud"]}')" --providers grafana

expect "a missing name is invalid" \
  '.policies[0].valid == false' '{"integrationId":null,"actions":["skip"],"enabled":true,"match":{"title":["a"]}}' --providers grafana

expect "enabled must be a boolean" \
  '.policies[0].valid == false' '{"name":"p","integrationId":null,"actions":["skip"],"enabled":"yes","match":{"title":["a"]}}' --providers grafana

expect "an unknown policy field is invalid" \
  '.policies[0].valid == false' '{"name":"p","integrationId":null,"actions":["skip"],"enabled":true,"match":{"title":["a"]},"priority":1}' --providers grafana

expect "a disabled skip-all is not warned about" \
  '.policies[0].warnings == []' '{"name":"p","integrationId":"int-1","actions":["skip"],"enabled":false,"match":{}}' --providers grafana

# The contract only names match keys the policy format has.
if jq -e '(.match_list_keys + ["labels"]) as $keys
  | [.providers[].match | keys[]] | all(. as $k | $keys | index($k) != null)' "$CONTRACT" >/dev/null; then
  echo "ok - provider fields are all real match keys"
else
  echo "not ok - contract names an unknown match key"; FAIL=1
fi

exit "$FAIL"
