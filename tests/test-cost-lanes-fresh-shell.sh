#!/bin/sh
# test-cost-lanes-fresh-shell.sh
# Runs the audit-cost bash blocks that tests/test-check-cost.sh Test 31 does not run
# (Kubernetes, Datadog, DigitalOcean, New Relic, SigNoz) plus the Azure Advisor blocks,
# each in a fresh shell against stub binaries and a stub config. It proves:
#   1. every block resolves its target from config and exits 0 (no unset-variable crash);
#   2. no placeholder target (a sample context, localhost, a fixed Datadog site) is used;
#   3. when every read is denied, a block that made a read prints unknown/excluded/blocked,
#      never an empty list that reads as "nothing found".
# COST_LANES_ROOT points it at another tree (used to show the old text fails).
set -eu
ROOT="${COST_LANES_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
REF="$ROOT/skills/audit-cost/references"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fail() { echo "FAIL: $1" >&2; exit 1; }

mkdir -p "$WORK/bin" "$WORK/home"
export STUB_LOG="$WORK/calls"

cat > "$WORK/bin/kubectl" <<'STUB'
#!/bin/sh
printf 'kubectl %s\n' "$*" >> "$STUB_LOG"
[ "${STUB_FAIL:-0}" = 0 ] || { echo "Error from server (Forbidden)" >&2; exit 1; }
case " $* " in
  *' --context SENTINEL-CONTEXT '*) ;;
  *) echo "wrong context" >&2; exit 98 ;;
esac
case " $* " in
  *' top '*) echo "default pod-a 1m 1Mi" ;;
  *) if [ "${STUB_SHAPE:-0}" = 1 ]; then echo '{}'; else echo '{"items":[]}'; fi ;;
esac
STUB

cat > "$WORK/bin/curl" <<'STUB'
#!/bin/sh
printf 'curl %s\n' "$*" >> "$STUB_LOG"
out=""; wfmt=""; url=""; data=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift ;;
    -w) wfmt="$2"; shift ;;
    --data|--data-binary) data="$2"; shift ;;
    -H|--data-urlencode|--max-time|-X) shift ;;
    http*) url="$1" ;;
  esac
  shift
done
if [ "${STUB_FAIL:-0}" != 0 ]; then
  if [ -n "$out" ]; then echo '{"errors":[{"message":"denied"}]}' > "$out"; printf '403 application/json'; exit 0; fi
  exit 22
fi
if [ "${STUB_SHAPE:-0}" = 1 ]; then  # a 200 JSON answer that lacks the expected list
  if [ -n "$out" ]; then echo '{}' > "$out"; printf '200 application/json'; else echo '{}'; fi; exit 0
fi
case "$url" in
  http://localhost*|*datadoghq.com/*) echo "placeholder host $url" >&2; exit 98 ;;
  *api.SENTINEL-SITE/api/v1/usage/top_avg_metrics*) body='{"usage":[{"metric_name":"stub.metric","avg_metric_hour":5,"max_metric_hour":6}]}' ;;
  *api.SENTINEL-SITE*) body='{"data":[],"usage":[]}' ;;
  *graphql*) body='{"data":{"actor":{"account":{"nrql":{"results":[]}}}}}' ;;
  *query_range*)
    case "$data" in
      *system.columns*samples_v4*) body='{"status":"success","data":{"result":[{"queryName":"A","table":{"rows":[{"data":{"name":"metric_name","value":1}},{"data":{"name":"unix_milli","value":1}}]}}]}}' ;;
      *"FROM signoz_metrics.samples_v4"*) body='{"status":"success","data":{"result":[{"queryName":"A","table":{"rows":[{"data":{"metric_name":"stub_bucket","value":42}}]}}]}}' ;;
      *) body='{"status":"success","data":{"result":[{"queryName":"A"}]}}' ;;
    esac ;;
  *prom.invalid*) body='{"status":"success","data":{"result":[]}}' ;;
  *cost.invalid*) body='{"data":[{}],"Recommendations":[]}' ;;
  *digitalocean.com/v2/registry/subscription*) body='{"subscription":{"tier":{"name":"basic","slug":"basic"}}}' ;;
  *digitalocean.com/v2/registry*) body='{"registry":{"name":"stub-registry"}}' ;;
  *digitalocean.com*) body='{"data":{"result":[]}}' ;;
  *) echo "unexpected url $url" >&2; exit 98 ;;
esac
if [ -n "$out" ]; then printf '%s' "$body" > "$out"; printf '200 application/json'; else printf '%s' "$body"; fi
STUB

cat > "$WORK/bin/doctl" <<'STUB'
#!/bin/sh
printf 'doctl %s\n' "$*" >> "$STUB_LOG"
[ "${STUB_FAIL:-0}" = 0 ] || { echo "Error: GET denied: 403" >&2; exit 1; }
case " $* " in
  *' snapshot list '*) echo '[{"id":"snap-1","name":"old","resource_type":"droplet","size_gigabytes":5,"created_at":"2020-01-01T00:00:00Z","regions":["r1"]}]' ;;
  *' registry get '*) echo '[{"name":"stub-registry"}]' ;;
  *' garbage-collection list stub-registry '*) echo '[]' ;;
  *' droplet list '*) echo '[{"id":7,"name":"d1","status":"active","size_slug":"s-1","features":["monitoring"],"region":{"slug":"r1"}}]' ;;
  *' volume list '*|*' databases list '*|*' reserved-ip list '*|*' load-balancer list '*) echo '[]' ;;
  *' size list '*) echo 's-1 6.00 0.009' ;;
  *) echo "unexpected doctl $*" >&2; exit 98 ;;
esac
STUB

cat > "$WORK/bin/az" <<'STUB'
#!/bin/sh
printf 'az %s\n' "$*" >> "$STUB_LOG"
case " $* " in
  *' account show '*) echo '{"id":"SENTINEL-SUB","tenantId":"SENTINEL-TENANT"}' ;;
  *' advisor recommendation list '*) [ "${STUB_FAIL:-0}" = 0 ] || { echo "AuthorizationFailed" >&2; exit 1; }; echo '[]' ;;
  *) exit 97 ;;
esac
STUB
chmod +x "$WORK/bin/"*

cat > "$WORK/config.yaml" <<'YAML'
kubernetes:
  context: SENTINEL-CONTEXT
  prometheus_url: http://prom.invalid
  cost_integration_url: http://cost.invalid
datadog:
  site: SENTINEL-SITE
  api_key_env: STUB_DD_API
  app_key_env: STUB_DD_APP
newrelic:
  account_id: 1
  api_key_env: STUB_NR_KEY
  region: US
signoz:
  url: https://signoz.invalid
  api_key_env: STUB_SIG_KEY
digitalocean:
  token_env: STUB_DO_TOKEN
azure:
  subscription_id: SENTINEL-SUB
YAML
cat > "$WORK/env" <<'ENV'
export STUB_DD_API=stub-value
export STUB_DD_APP=stub-value
export STUB_NR_KEY=stub-value
export STUB_SIG_KEY=stub-value
export STUB_DO_TOKEN=stub-value
ENV

extract() {  # extract <reference.md> <prefix>
  awk -v out="$WORK/blocks/$2" '/^```bash$/{n++; inb=1; next} inb && /^```$/{inb=0; next} inb{print > (out "." sprintf("%02d", n) ".sh")}' "$1"
}
mkdir -p "$WORK/blocks"
extract "$REF/kubernetes-cost.md" k8s
extract "$REF/datadog-cost.md" dd
extract "$REF/digitalocean-cost.md" do
extract "$REF/newrelic-cost.md" nr
extract "$REF/signoz-cost.md" sig
extract "$REF/azure-cost.md" az

selected() {  # the blocks this test owns
  for b in "$WORK/blocks"/*.sh; do
    grep -q 'MATRIX=' "$b" && continue          # doctor-matrix gate, not a provider read
    case "$(basename "$b")" in
      k8s.*) grep -q 'gcloud' "$b" && continue ;; # GKE lane is gcp-cost territory
      az.*) grep -q 'advisor recommendation list' "$b" || continue ;;
    esac
    echo "$b"
  done
}

run_mode() {  # run_mode <fail 0|1> [shape 0|1]
  rm -rf "$WORK/run"; mkdir -p "$WORK/run/audits/cost/digitalocean/stub/raw"
  for b in $(selected); do
    if [ "${2:-0}" = 1 ]; then  # shape mode covers the Datadog lane and the Kubernetes filtered lists
      case "$(basename "$b")" in dd.*) ;; k8s.*) grep -q 'grep -Ev' "$b" || continue ;; *) continue ;; esac
    fi
    : > "$STUB_LOG"
    # DigitalOcean CPU block reads the inventory a previous block wrote; give it one Droplet.
    D="$WORK/run/audits/cost/digitalocean/$(date -u +%Y-%m-%d)/raw"; mkdir -p "$D"
    echo '[{"id":7,"name":"d1","status":"off","size_slug":"s-1","features":["monitoring","backups"]}]' > "$D/droplets.json"
    set +e
    (cd "$WORK/run" && env -i PATH="$WORK/bin:/usr/bin:/bin" HOME="$WORK/home" STUB_LOG="$STUB_LOG" STUB_FAIL="$1" STUB_SHAPE="${2:-0}" \
       CLAUDE_PLUGIN_ROOT="$ROOT" SCOUTFLO_CONFIG="$WORK/config.yaml" SCOUTFLO_ENV_FILE="$WORK/env" \
       SCOUTFLO_AUDIT_DIR="$WORK/run/audits" DIGITALOCEAN_ACCESS_TOKEN=stub-value \
       sh -c '. "$SCOUTFLO_ENV_FILE"; exec sh "$1"' _ "$b" > "$WORK/out" 2> "$WORK/err")
    rc=$?
    set -e
    name=$(basename "$b")
    [ "$rc" = 0 ] || { cat "$WORK/out" "$WORK/err" >&2; fail "$name exited $rc (fail=$1)"; }
    grep -q 'parameter not set\|unbound variable\|parameter null' "$WORK/err" && { cat "$WORK/err" >&2; fail "$name hit an unset variable (fail=$1)"; }
    grep -q 'placeholder host\|wrong context' "$WORK/err" && { cat "$WORK/err" >&2; fail "$name used a placeholder target (fail=$1)"; }
    if { [ "$1" = 1 ] || [ "${2:-0}" = 1 ]; } && [ -s "$STUB_LOG" ]; then
      grep -qi 'unknown\|excluded\|blocked\|not run\|unavailable' "$WORK/out" "$WORK/err" \
        || { cat "$WORK/out" >&2; fail "$name: a denied read printed no unknown/excluded line"; }
    fi
    # A SigNoz block must never silently do nothing (a comments-only block once did).
    if [ "${2:-0}" = 1 ]; then  # every read that answered without its list must say so: one unknown line per call at least
      calls=$(wc -l < "$STUB_LOG" | tr -d ' '); marks=$(cat "$WORK/out" "$WORK/err" | grep -ci 'unknown\|excluded\|blocked' || true)
      [ "$marks" -ge "$calls" ] || { cat "$WORK/out" "$WORK/err" >&2; fail "$name: $calls reads answered without the expected list but only $marks said unknown"; }
    fi
    if [ "${name%%.*}" = sig ] && [ ! -s "$WORK/out" ]; then fail "$name printed nothing (fail=$1)"; fi
    if [ "$1" = 0 ] && grep -q 'samples_v4 WHERE' "$b"; then
      grep -q 'stub_bucket' "$WORK/out" || { cat "$WORK/out" "$WORK/err" >&2; fail "$name: the samples query result was not read"; }
    fi
    if [ "$1" = 0 ] && [ "${name%%.*}" = do ] && grep -q 'snapshot list' "$b"; then
      grep -q 'snap-1.*age=' "$WORK/out" || { cat "$WORK/out" "$WORK/err" >&2; fail "$name: a Z-suffixed DigitalOcean timestamp did not parse"; }
    fi
  done
}

echo "Test 0: no cost reference tells findings to carry points_recoverable (not a cost-schema field)"
if grep -l 'points_recoverable' "$REF"/*.md >/dev/null 2>&1; then grep -l 'points_recoverable' "$REF"/*.md >&2; fail "points_recoverable instruction present"; fi
echo "PASS"

echo "Test 1: each block runs in a fresh shell from config, exit 0, no placeholder target"
run_mode 0
echo "PASS"

echo "Test 2: a denied read prints unknown/excluded, never an empty result"
run_mode 1
echo "PASS"

echo "Test 3: a 200 JSON answer without the expected list prints unknown, never an empty result"
run_mode 0 1
echo "PASS"

echo "=== cost lanes fresh-shell test passed ==="
