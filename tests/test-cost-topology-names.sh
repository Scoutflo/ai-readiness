#!/bin/sh
# test-cost-topology-names.sh
# Runs report-standard/cost-topology-names.sh on synthetic findings and topology exports.
# It proves:
#   1. an exact resource ID or ARN match names the owning service (service_source "topology");
#   2. an ID the export does not list, a near-miss ID, a finding with only part of its IDs
#      owned and a finding with no resource_ids stay service null (no prefix, case or name-pattern guess);
#   3. a resource owned by two services gives service null, "topology-ambiguous", the
#      sorted candidates, and a line on stdout;
#   4. ownership comes only from service->resource ownership edges (never SENDS_*), a
#      monitoring or VCS backend never owns,
#      and a legacy edges[] export works;
#   5. a missing export, an unreadable export and a wrong-version export leave findings.json
#      byte-for-byte unchanged, exit 0 and say why;
#   6. an export from another account names nothing; a plain name never matches a resource
#      whose ARN is in another account or ends in a different id; an ARN only matches an ARN;
#   7. a 20,000-resource export finishes in about 10 seconds;
#   8. the SKILL.md Phase 4 block calls the helper fail-soft.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
H="$ROOT/report-standard/cost-topology-names.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fail() { echo "FAIL: $1" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not installed"; exit 0; }
[ -f "$H" ] || fail "helper missing: $H"

cat > "$WORK/findings.json" <<'EOF'
{"schema":"scoutflo-cost/v1","findings":[
 {"id":"COST-AWS-001","affected":["orders-db"],"resource_ids":["orders-db"]},
 {"id":"COST-AWS-002","affected":["vol-a","vol-b"],"resource_ids":["vol-a","vol-b"]},
 {"id":"COST-AWS-003","affected":["shared-cache"],"resource_ids":["shared-cache"]},
 {"id":"COST-AWS-004","affected":["unknown-bucket"],"resource_ids":["unknown-bucket"]},
 {"id":"COST-AWS-005","affected":["orders"],"resource_ids":["Orders-DB"]},
 {"id":"COST-AWS-006","affected":["a presence fact"]},
 {"id":"COST-AWS-007","affected":["fn"],"resource_ids":["arn:aws:lambda:region-x:SENTINEL-ACCOUNT:function:resize"]},
 {"id":"COST-AWS-008","affected":["vol-a","vol-z"],"resource_ids":["vol-a","vol-z"]},
 {"id":"COST-AWS-009","affected":["team-metrics"],"resource_ids":["team-metrics"]},
 {"id":"COST-AWS-010","affected":["orders-db","unknown-bucket"],"resource_ids":["orders-db","unknown-bucket"]},
 {"id":"COST-AWS-011","affected":["repo-x"],"resource_ids":["repo-x"]},
 {"id":"COST-AWS-012","affected":["log-bucket"],"resource_ids":["log-bucket"]}
]}
EOF
cat > "$WORK/topo.json" <<'EOF'
{"version":"scoutflo-topology-export/v1",
 "services":[{"name":"checkout"},{"name":"billing"},{"name":"media"}],
 "resources":[
  {"name":"orders-db","resource_type":"database"},
  {"name":"vol-a","resource_type":"compute_instance"},
  {"name":"vol-b","resource_type":"compute_instance"},
  {"name":"vol-z","resource_type":"compute_instance"},
  {"name":"shared-cache","resource_type":"cache"},
  {"name":"resize-fn","resource_type":"serverless_function","attributes":{"arn":"arn:aws:lambda:region-x:SENTINEL-ACCOUNT:function:resize"}},
  {"name":"team-metrics","resource_type":"monitoring","identity":{"provider":"prometheus","external_id":"team-metrics"}},
  {"name":"repo-x","resource_type":"vcs"},
  {"name":"log-bucket","resource_type":"object_storage"}],
 "relationships":[
  {"from":{"entity_type":"service","name":"checkout"},"to":{"entity_type":"resource","name":"orders-db"},"relation":"STORES_DATA_IN"},
  {"from":{"entity_type":"service","name":"checkout"},"to":{"entity_type":"resource","name":"vol-a"},"relation":"USES"},
  {"from":{"entity_type":"service","name":"checkout"},"to":{"entity_type":"resource","name":"vol-b"},"relation":"USES"},
  {"from":{"entity_type":"service","name":"billing"},"to":{"entity_type":"resource","name":"vol-z"},"relation":"USES"},
  {"from":{"entity_type":"service","name":"checkout"},"to":{"entity_type":"resource","name":"shared-cache"},"relation":"CACHES_IN"},
  {"from":{"entity_type":"service","name":"billing"},"to":{"entity_type":"resource","name":"shared-cache"},"relation":"CACHES_IN"},
  {"from":{"entity_type":"service","name":"media"},"to":{"entity_type":"resource","name":"resize-fn"},"relation":"USES"},
  {"from":{"entity_type":"service","name":"checkout"},"to":{"entity_type":"resource","name":"team-metrics"},"relation":"SENDS_METRICS_TO"},
  {"from":{"entity_type":"service","name":"checkout"},"to":{"entity_type":"resource","name":"repo-x"},"relation":"USES"},
  {"from":{"entity_type":"service","name":"media"},"to":{"entity_type":"resource","name":"log-bucket"},"relation":"SENDS_LOGS_TO"}]}
EOF

OUT=$(sh "$H" "$WORK/findings.json" "$WORK/topo.json") || fail "helper exited non-zero on a good export"
svc() { jq -r --arg id "$1" '.findings[] | select(.id == $id) | "\(.service) \(.service_source)"' "$WORK/findings.json"; }
[ "$(svc COST-AWS-001)" = "checkout topology" ] || fail "exact ID match not named: $(svc COST-AWS-001)"
[ "$(svc COST-AWS-002)" = "checkout topology" ] || fail "two IDs of one service not named: $(svc COST-AWS-002)"
[ "$(svc COST-AWS-007)" = "media topology" ] || fail "exact ARN match not named: $(svc COST-AWS-007)"
[ "$(svc COST-AWS-003)" = "null topology-ambiguous" ] || fail "resource owned by two services not ambiguous: $(svc COST-AWS-003)"
[ "$(jq -c '.findings[] | select(.id == "COST-AWS-003") | .service_candidates' "$WORK/findings.json")" = '["billing","checkout"]' ] || fail "ambiguous candidates wrong"
[ "$(svc COST-AWS-008)" = "null topology-ambiguous" ] || fail "IDs split across two services not ambiguous: $(svc COST-AWS-008)"
[ "$(svc COST-AWS-004)" = "null null" ] || fail "unlisted ID was named: $(svc COST-AWS-004)"
[ "$(svc COST-AWS-005)" = "null null" ] || fail "case-different ID was matched (fuzzy): $(svc COST-AWS-005)"
[ "$(svc COST-AWS-006)" = "null null" ] || fail "finding with no resource_ids was named: $(svc COST-AWS-006)"
[ "$(svc COST-AWS-009)" = "null null" ] || fail "monitoring backend treated as an owner: $(svc COST-AWS-009)"
[ "$(svc COST-AWS-011)" = "null null" ] || fail "a VCS backend was treated as an owned resource: $(svc COST-AWS-011)"
[ "$(svc COST-AWS-012)" = "null null" ] || fail "a SENDS_LOGS_TO edge was treated as ownership: $(svc COST-AWS-012)"
[ "$(svc COST-AWS-010)" = "null null" ] || fail "finding with only part of its IDs owned was named: $(svc COST-AWS-010)"
printf '%s\n' "$OUT" | grep -q 'matched 3, unmatched 7, ambiguous 2 of 12 findings' || fail "counts line wrong: $OUT"
printf '%s\n' "$OUT" | grep -q 'ambiguous: COST-AWS-003 \[shared-cache\] belongs to billing, checkout' || fail "ambiguous finding not listed: $OUT"
ls -a "$WORK" | grep -q '\.topo-names\.' && fail "temp file left behind"

# Idempotent: a second run gives the same file.
cp "$WORK/findings.json" "$WORK/first.json"
sh "$H" "$WORK/findings.json" "$WORK/topo.json" >/dev/null
cmp -s "$WORK/first.json" "$WORK/findings.json" || fail "second run changed the result"

# Legacy edges[] shape.
cat > "$WORK/legacy.json" <<'EOF'
{"services":[{"name":"checkout"}],"resources":[{"name":"orders-db","resource_type":"database"}],
 "edges":[{"from":"checkout","to":"orders-db","type":"STORES_DATA_IN"}]}
EOF
jq '{schema, findings: [.findings[0] | del(.service, .service_source)]}' "$WORK/first.json" > "$WORK/legacy-findings.json"
sh "$H" "$WORK/legacy-findings.json" "$WORK/legacy.json" >/dev/null
[ "$(jq -r '.findings[0].service' "$WORK/legacy-findings.json")" = "checkout" ] || fail "legacy edges[] export not read"

# Fail-soft cases: findings.json byte-for-byte unchanged, exit 0, a reason printed.
jq '{schema, findings: [.findings[] | del(.service, .service_source, .service_candidates)]}' "$WORK/first.json" > "$WORK/clean.json"
softcase() { # name topology-path expected-text
  cp "$WORK/clean.json" "$WORK/f.json"
  msg=$(sh "$H" "$WORK/f.json" "$2") || fail "$1: helper exited non-zero"
  cmp -s "$WORK/clean.json" "$WORK/f.json" || fail "$1: findings.json changed"
  printf '%s\n' "$msg" | grep -q "$3" || fail "$1: message missing '$3': $msg"
}
softcase "missing export" "$WORK/nope.json" "no topology export"
printf '{"services": [' > "$WORK/broken.json"
softcase "unreadable export" "$WORK/broken.json" "could not be read"
if [ "$(id -u)" != 0 ]; then
  cp "$WORK/topo.json" "$WORK/noperm.json"; chmod 000 "$WORK/noperm.json"
  softcase "permission denied export" "$WORK/noperm.json" "could not be read"
  chmod 600 "$WORK/noperm.json"
fi
jq '.version = "scoutflo-topology-export/v9"' "$WORK/topo.json" > "$WORK/v9.json"
softcase "wrong version" "$WORK/v9.json" "not scoutflo-topology-export/v1"
jq '.resources = {}' "$WORK/topo.json" > "$WORK/shape.json"
softcase "wrong shape" "$WORK/shape.json" "not scoutflo-topology-export/v1"

# Bad findings file: exit 2, nothing written.
printf 'not json' > "$WORK/bad.json"
rc=0; sh "$H" "$WORK/bad.json" "$WORK/topo.json" >/dev/null || rc=$?
[ "$rc" = 2 ] || fail "unreadable findings.json should exit 2, got $rc"
[ "$(cat "$WORK/bad.json")" = "not json" ] || fail "unreadable findings.json was rewritten"

# Cross-target: a plain name never borrows another account's resource.
cat > "$WORK/xt-topo.json" <<'EOF'
{"services":[{"name":"A"},{"name":"B"}],
 "resources":[
  {"name":"orders-db","resource_type":"database","attributes":{"arn":"arn:aws:rds:region-x:ACCOUNT-OTHER:db:orders-db"}}],
 "relationships":[{"from":{"entity_type":"service","name":"A"},"to":{"entity_type":"resource","name":"orders-db"},"relation":"STORES_DATA_IN"}]}
EOF
cat > "$WORK/xt.json" <<'EOF'
{"schema":"scoutflo-cost/v1","findings":[
 {"id":"COST-AWS-001","affected":["orders-db"],"resource_ids":["orders-db"]},
 {"id":"COST-AWS-002","affected":["fn"],"resource_ids":["arn:aws:lambda:region-x:ACCOUNT-THIS:function:resize"]}]}
EOF
cp "$WORK/xt.json" "$WORK/xt-before.json"
msg=$(sh "$H" "$WORK/xt.json" "$WORK/xt-topo.json") || fail "other-target export: non-zero exit"
cmp -s "$WORK/xt.json" "$WORK/xt-before.json" || fail "other-target export changed findings.json"
printf '%s\n' "$msg" | grep -q "belongs to another target" || fail "other-target export not reported: $msg"

# Shared accounts, but this one resource is in another account: it is left out.
cat > "$WORK/mix-topo.json" <<'EOF'
{"services":[{"name":"A"},{"name":"B"},{"name":"C"}],
 "resources":[
  {"name":"orders-db","resource_type":"database","attributes":{"arn":"arn:aws:rds:region-x:ACCOUNT-OTHER:db:orders-db"}},
  {"name":"resize","resource_type":"serverless_function","attributes":{"arn":"arn:aws:lambda:region-x:ACCOUNT-THIS:function:resize"}},
  {"name":"web-db","resource_type":"database","attributes":{"arn":"arn:aws:rds:region-x:ACCOUNT-THIS:db:prod-web"}},
  {"name":"arn:aws:s3:::logs","resource_type":"object_storage"}],
 "relationships":[
  {"from":{"entity_type":"service","name":"A"},"to":{"entity_type":"resource","name":"orders-db"},"relation":"STORES_DATA_IN"},
  {"from":{"entity_type":"service","name":"B"},"to":{"entity_type":"resource","name":"resize"},"relation":"USES"},
  {"from":{"entity_type":"service","name":"C"},"to":{"entity_type":"resource","name":"web-db"},"relation":"STORES_DATA_IN"},
  {"from":{"entity_type":"service","name":"C"},"to":{"entity_type":"resource","name":"arn:aws:s3:::logs"},"relation":"USES"}]}
EOF
cat > "$WORK/mix.json" <<'EOF'
{"schema":"scoutflo-cost/v1","findings":[
 {"id":"COST-AWS-001","affected":["orders-db"],"resource_ids":["orders-db"]},
 {"id":"COST-AWS-002","affected":["fn"],"resource_ids":["arn:aws:lambda:region-x:ACCOUNT-THIS:function:resize"]},
 {"id":"COST-AWS-003","affected":["web-db"],"resource_ids":["web-db"]},
 {"id":"COST-AWS-004","affected":["prod-web"],"resource_ids":["prod-web"]},
 {"id":"COST-AWS-005","affected":["logs"],"resource_ids":["arn:aws:s3:::logs"]},
 {"id":"COST-AWS-006","affected":["resize"],"resource_ids":["resize"]}]}
EOF
sh "$H" "$WORK/mix.json" "$WORK/mix-topo.json" >/dev/null || fail "mixed-account export: non-zero exit"
mx() { jq -r --arg id "$1" '.findings[] | select(.id == $id) | "\(.service) \(.service_source)"' "$WORK/mix.json"; }
[ "$(mx COST-AWS-001)" = "null null" ] || fail "plain name matched a resource in another account: $(mx COST-AWS-001)"
[ "$(mx COST-AWS-002)" = "B topology" ] || fail "same-account ARN not named: $(mx COST-AWS-002)"
[ "$(mx COST-AWS-003)" = "null null" ] || fail "plain name matched despite a conflicting ARN: $(mx COST-AWS-003)"
[ "$(mx COST-AWS-004)" = "null null" ] || fail "an ARN tail was used as a listed identifier: $(mx COST-AWS-004)"
[ "$(mx COST-AWS-006)" = "B topology" ] || fail "plain name whose same-account ARN ends in it not named: $(mx COST-AWS-006)"
[ "$(mx COST-AWS-005)" = "null null" ] || fail "ARN-shaped id matched a plain resource name: $(mx COST-AWS-005)"

# Scale: 20,000 resources and edges, 200 findings, must finish in about 10 seconds.
jq -n '{services: [range(200) | {name: "svc-\(.)"}],
        resources: [range(20000) | {name: "res-\(.)", resource_type: "database"}],
        relationships: [range(20000) | {from: {entity_type: "service", name: "svc-\(. % 200)"},
                                        to: {entity_type: "resource", name: "res-\(.)"}, relation: "USES"}]}' > "$WORK/big-topo.json"
jq -n '{schema: "scoutflo-cost/v1", findings: [range(200) | {id: "COST-AWS-\(.)", affected: ["res-\(. * 97)"], resource_ids: ["res-\(. * 97)"]}]}' > "$WORK/big.json"
t0=$(date +%s)
sh "$H" "$WORK/big.json" "$WORK/big-topo.json" > "$WORK/big.out" || fail "large export: non-zero exit"
t1=$(date +%s)
[ $((t1 - t0)) -le 10 ] || fail "large export took $((t1 - t0))s (limit 10s)"
grep -q 'matched 200, unmatched 0, ambiguous 0 of 200 findings' "$WORK/big.out" || fail "large export counts wrong: $(cat "$WORK/big.out")"

# Wiring: the Phase 4 block calls the helper and never lets it fail the audit.
grep -q 'sh "${CLAUDE_PLUGIN_ROOT}/report-standard/cost-topology-names.sh" "$OUT/findings.json" "$TOPO" ||' "$ROOT/skills/audit-cost/SKILL.md" \
  || fail "SKILL.md Phase 4 does not call cost-topology-names.sh fail-soft"

echo "PASS: test-cost-topology-names.sh"
