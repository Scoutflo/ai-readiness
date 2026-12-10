#!/bin/sh
# check-policies.sh — check draft Auto-RCA policies offline (ARR-005, ARR-006).
#
# usage: check-policies.sh <policies.json> --providers <id,id,...> [--path webhook|slack]
#
# <policies.json> is one policy, a list of policies, or {"policies": [...]}.
# Prints one JSON report. A finding is advice and never fails the run: exit 0
# whenever the drafts could be checked, exit 2 when the input could not be read.
# Local files only; no network calls.
set -eu

die() { echo "check-policies: $1" >&2; exit 2; }

[ $# -ge 1 ] || die "usage: check-policies.sh <policies.json> --providers <ids> [--path webhook|slack]"
file=$1; shift
providers=""
path=webhook
while [ $# -gt 0 ]; do
  case $1 in
    --providers) [ $# -ge 2 ] || die "--providers needs a value"; providers=$2; shift 2 ;;
    --path) [ $# -ge 2 ] || die "--path needs a value"; path=$2; shift 2 ;;
    *) die "unknown argument: $1" ;;
  esac
done

case $path in webhook|slack) : ;; *) die "--path must be webhook or slack" ;; esac
[ -n "$providers" ] || die "--providers is required, for example --providers prometheus,datadog"
case "$(printf '%s' "$providers" | tr -d ', ')" in "") die "--providers names no provider" ;; esac
command -v jq >/dev/null 2>&1 || die "jq is required"
contract="$(dirname "$0")/../references/contract.json"
[ -r "$contract" ] || die "contract file not found: $contract"
[ -r "$file" ] || die "cannot read $file"

# Capture first, then check: jq 1.6 exits 0 on empty input, which must not
# look like "no policies, nothing wrong".
input="$(jq -cs 'if length == 1 then .[0] else error("expected one JSON document") end
  | if type == "array" then .
    elif type == "object" and has("policies") then .policies
    else [.] end
  | if type == "array" and length > 0 then . else error("no policies") end' "$file" 2>/dev/null)" \
  || die "$file is not a JSON policy, list of policies, or {\"policies\": [...]}"
[ -n "$input" ] || die "$file is empty"

printf '%s' "$input" | jq --slurpfile contract "$contract" --arg providers "$providers" --arg path "$path" '
  $contract[0] as $c
  | ($providers | split(",") | map(gsub("^\\s+|\\s+$"; "")) | map(select(length > 0))) as $connected

  | def bounded($max):
      type == "string" and length > 0 and length <= $max
      and (explode | any(.[]; . < 32 or . == 127) | not);

    def value_errors($key; $min):
      . as $list
      | if type != "array" then ["match.\($key) must be a list"]
        else [
          (if length < $min then "match.\($key) needs at least one value" else empty end),
          (if length > $c.limits.values then "match.\($key) lists more than \($c.limits.values) values" else empty end),
          (if length != (unique | length) then "match.\($key) lists a value twice" else empty end),
          (if any(.[]; bounded($c.limits.value_chars) | not)
           then "match.\($key) values must be text of 1 to \($c.limits.value_chars) characters" else empty end),
          ($c.enums[$key] as $allowed
           | if $allowed == null then empty
             else $list[] | . as $v | select(any($allowed[]; . == $v) | not)
               | "match.\($key) value \($v | tojson) is not one of: \($allowed | join(", "))"
             end),
          (if $key == "provider"
           then $list[] | select(type == "string" and (test("^[a-z][a-z0-9-]{0,63}$") | not))
             | "match.provider value \(tojson) is not a provider id"
           else empty end)
        ] end;

    def match_errors:
      if type != "object" then ["match must be an object"]
      else . as $m
        | [ keys[] | . as $k | select($k != "labels" and (any($c.match_list_keys[]; . == $k) | not))
            | "match.\($k) is not a match key" ]
        + [ $c.match_list_keys[] as $k | select($m | has($k)) | ($m[$k] | value_errors($k; 0))[] ]
        + (if ($m | has("labels") | not) then []
           elif ($m.labels | type) != "object" then ["match.labels must be an object of label name to values"]
           else
             (if ($m.labels | length) > $c.limits.labels then ["match.labels lists more than \($c.limits.labels) labels"] else [] end)
             + [ $m.labels | to_entries[]
                 | (if (.key | bounded($c.limits.label_name_chars)) and (.key | startswith("$") | not) and (.key | contains(".") | not)
                    then empty
                    else "label name \(.key | tojson) must be 1 to \($c.limits.label_name_chars) characters, with no leading $ and no dot" end),
                   ((.key) as $name | (.value | value_errors("labels." + $name; 1))[]) ]
           end)
      end;

    def has_condition:
      [ .[] | select((type == "array" or type == "object") and length > 0) ] | length > 0;

    def policy_errors:
      if type != "object" then ["a policy must be an object"]
      else
        [ keys[] | . as $k | select(any(("name", "integrationId", "actions", "match", "enabled"); . == $k) | not)
          | "\($k) is not a policy field" ]
        + (if (.name | bounded($c.limits.name_chars)) then [] else ["name must be text of 1 to \($c.limits.name_chars) characters"] end)
        + (.actions as $a
           | if ($a | type) == "array" and ($a | length) >= 1 and ($a | length) == ($a | unique | length)
                and all($a[]; . as $x | any($c.actions[]; . == $x))
                and (($a | length) == 1 or all($a[]; . != "skip"))
             then [] else ["actions must be [\"run\"] or [\"skip\"]"] end)
        + (if (.enabled | type) == "boolean" then [] else ["enabled must be true or false"] end)
        + (if has("integrationId") | not then ["integrationId is required; null means every integration"]
           elif .integrationId == null then []
           elif (.integrationId | type) == "string" and (.integrationId | test("^[A-Za-z0-9][A-Za-z0-9._:-]{0,255}$")) then []
           else ["integrationId must be null or an integration id"] end)
        + (.match | match_errors)
        + (if .integrationId == null and has("integrationId") and (.match | type) == "object" and (.match | has_condition | not)
           then ["a policy for every integration needs at least one condition"] else [] end)
      end;

    def used_keys:
      . as $m
      | [ $c.match_list_keys[] | select(. != "provider") | . as $k | select((($m[$k]) // []) | length > 0) ]
        + (if (($m.labels // {}) | length) > 0 then ["labels"] else [] end);

    def check_provider($id; $m):
      $c.providers[$id] as $p
      | if $p == null then
          {provider: $id, result: "unknown", reasons: ["this check does not cover this provider yet"]}
        else
          ($m | used_keys) as $used
          | ($path == "webhook" and $p.no_webhook == true) as $closed
          # A provider with no severity reaches the check as "unknown".
          | ([ $used[] | . as $k | select($p.match[$k] == null)
               | select($k != "severity" or (any($m.severity[]; . == "unknown") | not))
               | "\($p.name) alerts have no \($k), so this policy never matches them" ]
             + [ $used[] | . as $k | $p.match[$k] as $from | select($from != null and ($closed | not))
                 | select(any($from[]; . == "fixed" or . == $path) | not)
                 | "\($p.name) alerts have no \($k) on the \($path) path, so this policy never matches them there" ]
             + (($m.kind // []) as $kinds
                | (if $path == "slack" then ($p.slack_kinds // $p.kinds) else $p.kinds end) as $sends
                | if ($kinds | length) > 0 and $p.match.kind != null
                     and (any($kinds[]; . as $k | any($sends[]; . == $k)) | not)
                  then ["\($p.name) only sends kind \($sends | join(" or ")) here, so this policy never matches it"]
                  else [] end)
             + (($m.status // []) as $wanted
                | ($wanted | map(. as $s | select(any($c.always_skipped_statuses[]; . == $s) | not))) as $live
                | if ($wanted | length) == 0 then []
                  elif ($live | length) == 0
                  then ["Scoutflo skips resolved and waiting alerts before it reads any policy, so this policy never applies"]
                  elif (any($live[]; . as $s | any($p.statuses[]; . == $s)) | not)
                  then ["\($p.name) alerts are never \($live | join(" or ")), so this policy never matches them"]
                  elif $path == "slack" and $p.slack_statuses != null
                       and (any($live[]; . as $s | any($p.slack_statuses[]; . == $s)) | not)
                  then ["a \($p.name) alert from Slack is always \($p.slack_statuses | join(" or ")), so this policy never matches it there"]
                  else [] end)) as $fails
          | ((($m.status // []) as $wanted
             | if $path == "webhook" and ($wanted | length) > 0 and $p.webhook_statuses != null
                  and (any($wanted[]; . as $s | any($p.webhook_statuses[]; . == $s)) | not)
               then ["Scoutflo usually treats a \($p.name) webhook alert as \($p.webhook_statuses | join(" or ")), so this status condition may never match"]
               else [] end)
             + [ $used[] | . as $k | select($path == "slack" and any(($p.slack_unreliable // [])[]; . == $k))
                 | "some \($p.name) Slack messages carry no \($k), so this condition may not match them" ]) as $warns
          | (if $closed
             then ["Scoutflo does not accept \($p.name) webhooks yet; check the Slack path"] else [] end) as $notyet
          | {provider: $id,
             result: (if ($fails | length) > 0 then "fail" elif $closed then "unknown"
                      elif ($warns | length) > 0 then "warn" else "pass" end),
             reasons: ($fails + (if $closed then $notyet else $warns end))}
        end;

  {
    schema: "scoutflo-auto-rca-policy-check/v1",
    contract_checked: $c.checked,
    path: $path,
    connected_providers: $connected,
    policies: [ .[]
      | . as $policy
      | policy_errors as $errors
      | if ($errors | length) > 0 then
          {name: (if type == "object" then .name else null end), valid: false, errors: $errors, warnings: [], providers: []}
        else
          .match as $m
          | (if (($m.provider // []) | length) > 0 then $m.provider else $connected end) as $targets
          | {name: .name, valid: true, errors: [],
             warnings: (if .enabled and .actions == ["skip"] and ($m | has_condition | not)
                        then ["this policy has no conditions, so it skips every automatic RCA of that integration unless a more specific or run policy applies"] else [] end),
             providers: [ $targets[] | check_provider(.; $m) ]}
        end ]
  }'
