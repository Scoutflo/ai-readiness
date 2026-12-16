#!/bin/sh
# cost-topology-names.sh — name the service that owns each audit-cost finding, using the
# customer's own topology export (written by /scoutflo:map-topology), never a guess.
#
#   cost-topology-names.sh <findings.json> <topology-export.json>
#
# For each finding, every entry in `resource_ids` is compared, as an exact string, with the
# identifiers the export lists for each resource. An ARN-shaped id (arn:...) matches only
# `attributes.arn` or `identity.external_id`. A plain id matches `name`,
# `attributes.resource_id` or a plain `identity.external_id`; a `name`/`resource_id` counts
# only when the resource has no ARN/external_id, or one that equals it or ends in it. No
# prefix, case or name-pattern match. If this run's ids and the export name accounts or
# projects and none are shared, the export belongs to another target and nothing is named. A resource belongs to a service when an export relationship (`relationships[]`, or
# a legacy `edges[]`) runs from that service to that resource with an ownership relation:
# DEPLOYED_AS, STORES_DATA_IN, CACHES_IN, PUBLISHES_TO, SUBSCRIBES_TO, CONSUMES, USES,
# EXPOSED_VIA or CONFIGURED_BY. Observability, alerting, VCS and CI/CD backends never own
# a resource.
#
# A finding gets `service` (the export's service `name`) and `service_source: "topology"`
# only when every one of its resource_ids belongs to the same single service. When its ids
# belong to two or more services it gets `service: null`, `service_source:
# "topology-ambiguous"` and `service_candidates` (sorted), and is listed on stdout.
# Anything else (no resource_ids, an id the export does not list, only part of the ids
# owned) gets `service: null`, `service_source: null`.
#
# Fail-soft: a missing, unreadable or wrong-shape export leaves findings.json byte-for-byte
# unchanged, prints why, and exits 0. The rewrite is built beside findings.json and moved
# into place only after it parses. Local files only.
# Exit 0 = written or skipped with a reason; 1 = usage; 2 = findings.json unreadable or
# not writable (findings.json unchanged).
set -eu

usage() { sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 1; }
[ "$#" -eq 2 ] || usage
F="$1"; T="$2"
command -v jq >/dev/null 2>&1 || { echo "topology names: skipped, jq not installed; findings.json unchanged"; exit 0; }
[ -f "$F" ] || { echo "topology names: findings file not found: $F"; exit 2; }
jq -e '(.findings | type) == "array"' "$F" >/dev/null 2>&1 \
  || { echo "topology names: findings.json is not readable JSON with a findings array; unchanged"; exit 2; }

if [ ! -e "$T" ]; then
  echo "topology names: no topology export at $T; findings unchanged (no topology). Run /scoutflo:map-topology to name services."
  exit 0
fi
if [ ! -r "$T" ] || ! jq -e 'type == "object"' "$T" >/dev/null 2>&1; then
  echo "topology names: topology export at $T could not be read as JSON; findings unchanged. Re-run /scoutflo:map-topology."
  exit 0
fi
if ! jq -e '((.version // "scoutflo-topology-export/v1") == "scoutflo-topology-export/v1")
           and ((.services // []) | type == "array") and ((.resources // []) | type == "array")
           and ((.relationships // []) | type == "array") and ((.edges // []) | type == "array")' "$T" >/dev/null 2>&1; then
  echo "topology names: topology export at $T is not scoutflo-topology-export/v1 (services/resources/relationships arrays); findings unchanged."
  exit 0
fi

# Shared jq helpers. acct: the account (ARN field 5) or project (projects/<p>/...) an
# identifier names, if any. tail: the last ":"- or "/"-separated part of an ARN.
JQDEFS='def acct: if type != "string" then empty
            elif startswith("arn:") then (split(":") | if length >= 6 and .[4] != "" then .[4] else empty end)
            elif startswith("projects/") then (split("/")[1] // empty | select(length > 0))
            else empty end;
        def tail: sub(".*[:/]"; "");'

# Scope guard: when the findings and the export each name accounts/projects and none are
# shared, the export describes another target. Name nothing.
SCOPE=$(jq -r --slurpfile topo "$T" "$JQDEFS"'
  ([ .findings[] | (.resource_ids // [])[]? | acct ] | unique) as $fa
  | ([ ($topo[0].resources // [])[] | objects
       | (.attributes | objects | .arn, .account, .project | strings | if startswith("arn:") or startswith("projects/") then acct else . end),
         (.identity | objects | .external_id | acct) ] | unique) as $ta
  | if ($fa | length) > 0 and ($ta | length) > 0 and ([ $fa[] as $a | $ta | index($a) ] | map(select(. != null)) | length) == 0
    then "other-target" else "ok" end' "$F" 2>/dev/null) || SCOPE=error
case "$SCOPE" in
  other-target) echo "topology names: topology export belongs to another target (no shared account or project with this run's resource IDs); findings unchanged. Run /scoutflo:map-topology for this target."; exit 0;;
  ok) ;;
  *) echo "topology names: could not compare the export's scope with this run; findings unchanged."; exit 0;;
esac

TMP=$(mktemp "$(dirname "$F")/.topo-names.XXXXXX") || { echo "topology names: cannot write beside $F; unchanged"; exit 2; }
trap 'rm -f "$TMP"' EXIT
trap 'rm -f "$TMP"; exit 1' HUP INT TERM
cp -p "$F" "$TMP"

# Single pass, all lookups by object key:
#   $svc    service name -> true (listed services only)
#   $owners resource name -> owning services (ownership relations from listed services only)
#   $strong ARN / ARN-shaped external_id -> owners   (ARN-shaped finding ids look here only)
#   $weak   name, resource_id, plain external_id -> owners (plain finding ids look here only);
#           a name/resource_id counts only when the resource has no ARN/external_id, or one
#           equals it or ends in it. A resource whose ARN names an account this run does not
#           show is left out when this run shows any account.
if ! jq --slurpfile topo "$T" "$JQDEFS"'
  $topo[0] as $t
  | {"DEPLOYED_AS":1,"STORES_DATA_IN":1,"CACHES_IN":1,"PUBLISHES_TO":1,"SUBSCRIBES_TO":1,"CONSUMES":1,"USES":1,"EXPOSED_VIA":1,"CONFIGURED_BY":1} as $ownrel
  | {"monitoring":1,"alerting":1,"vcs":1,"ci_cd":1} as $backend
  | (reduce (($t.services // [])[] | objects | .name | strings | select(length > 0)) as $n ({}; .[$n] = true)) as $svc
  | (reduce ( (($t.relationships // [])[] | objects
                | {from: (.from | if type == "object" then .name else . end),
                   ftype: (.from | if type == "object" then .entity_type else null end),
                   to: (.to | if type == "object" then .name else . end), rel: .relation}),
              (($t.edges // [])[] | objects
                | {from: (.from | if type == "object" then .name else . end), ftype: null,
                   to: (.to | if type == "object" then .name else . end), rel: .type}) )
       as $e ({};
         if ($e.from | type) == "string" and ($e.to | type) == "string"
            and ($e.rel | type) == "string" and $ownrel[$e.rel] != null
            and ($e.ftype == null or $e.ftype == "service") and $svc[$e.from] == true
         then .[$e.to] = ((.[$e.to] // []) + [$e.from]) else . end)) as $owners
  | ([ .findings[] | (.resource_ids // [])[]? | acct ] | unique
     | reduce .[] as $a ({}; .[$a] = true)) as $fa
  | (reduce (($t.resources // [])[] | objects
             | select((.resource_type | type) != "string" or $backend[.resource_type] == null)
             | select((.name | type) == "string" and (.name | length) > 0)) as $r
       ({strong: {}, weak: {}};
        (($owners[$r.name] // []) | unique) as $o
        | ([ ($r.attributes | objects | .arn), ($r.identity | objects | .external_id) ] | map(strings | select(length > 0))) as $ids
        | ([ $ids[] | select(startswith("arn:") or startswith("projects/")) | acct ]
           + [ $r.attributes | objects | .account, .project | strings ] | unique) as $ra
        | if ($fa | length) > 0 and ($ra | length) > 0 and ([ $ra[] | select($fa[.] == true) ] | length) == 0
          then .
          else
            reduce ($ids[] | select(startswith("arn:"))) as $k (.; .strong[$k] = ((.strong[$k] // []) + $o))
            | reduce ($ids[] | select(startswith("arn:") | not)) as $k (.; .strong[$k] = ((.strong[$k] // []) + $o) | .weak[$k] = ((.weak[$k] // []) + $o))
            | reduce ([ $r.name, ($r.attributes | objects | .resource_id) ] | map(strings | select(length > 0)) | unique)[] as $k (.;
                if ($ids | length) == 0 or any($ids[]; . == $k or (startswith("arn:") and tail == $k))
                then .weak[$k] = ((.weak[$k] // []) + $o) else . end)
          end)) as $m
  | .findings |= map(
      del(.service_candidates)
      | (if (.resource_ids | type) == "array" and (.resource_ids | length) > 0
         then [ .resource_ids[] | tostring
                | (if startswith("arn:") then $m.strong[.] else $m.weak[.] end) // [] | unique ]
         else [] end) as $per
      | ($per | add // [] | unique) as $all
      | if ($per | length) > 0 and ($all | length) == 1 and all($per[]; length == 1)
          then .service = $all[0] | .service_source = "topology"
        elif ($all | length) > 1
          then .service = null | .service_source = "topology-ambiguous" | .service_candidates = $all
        else .service = null | .service_source = null end)
' "$F" > "$TMP" 2>/dev/null; then
  echo "topology names: could not apply the topology export; findings unchanged."
  exit 0
fi
jq -e '(.findings | type) == "array"' "$TMP" >/dev/null 2>&1 \
  || { echo "topology names: rewrite did not parse; findings unchanged."; exit 0; }
mv "$TMP" "$F"
trap - EXIT HUP INT TERM

jq -r '
  (.findings | length) as $n
  | ([.findings[] | select(.service_source == "topology")] | length) as $m
  | ([.findings[] | select(.service_source == "topology-ambiguous")] | length) as $a
  | "topology names: matched \($m), unmatched \($n - $m - $a), ambiguous \($a) of \($n) findings",
    (.findings[] | select(.service_source == "topology-ambiguous")
     | "  ambiguous: \(.id) [\((.resource_ids // []) | join(", "))] belongs to \(.service_candidates | join(", ")); service left empty")
' "$F"
