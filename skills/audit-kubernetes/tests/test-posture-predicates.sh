#!/bin/sh
# Execute actual published check blocks with synthetic, local-only Kubernetes
# responses. Boolean precedence and network-policy semantics are customer output.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../../.." && pwd)
TEST_SHELL=${K8S_TEST_SHELL:-/bin/sh}
TASK_TMP=$(mktemp -d)
trap 'rm -rf "$TASK_TMP"' EXIT
HOME="$TASK_TMP/home"; CLAUDE_PLUGIN_ROOT="$ROOT"; SCOUTFLO_CONFIG="$TASK_TMP/config.yaml"
SCOUTFLO_AUDIT_DIR="$TASK_TMP/audits"; SCOUTFLO_ENV_FILE="$TASK_TMP/access.env"
export HOME CLAUDE_PLUGIN_ROOT SCOUTFLO_CONFIG SCOUTFLO_AUDIT_DIR SCOUTFLO_ENV_FILE
unset KUBECONFIG SCOUTFLO_TARGET SCOUTFLO_K8S_RUN_ID
mkdir -p "$HOME" "$TASK_TMP/bin"
PATH="$TASK_TMP/bin:$PATH"; export PATH
STUB_PODS="$TASK_TMP/pods.json"; STUB_SAS="$TASK_TMP/sa.json"; STUB_NPS="$TASK_TMP/np.json"
STUB_WORKLOADS="$TASK_TMP/workloads.json"; STUB_PDBS="$TASK_TMP/pdbs.json"
STUB_KUBECONFIG="$TASK_TMP/chosen-kubeconfig"; STUB_LOG="$TASK_TMP/calls.log"
export STUB_PODS STUB_SAS STUB_NPS STUB_WORKLOADS STUB_PDBS STUB_KUBECONFIG STUB_LOG
printf 'kubernetes:\n  context: example-context\n' > "$SCOUTFLO_CONFIG"
printf 'export KUBECONFIG="%s"\n' "$STUB_KUBECONFIG" > "$SCOUTFLO_ENV_FILE"
printf '#!/bin/sh\nexit 1\n' > "$TASK_TMP/bin/yq"
cat > "$TASK_TMP/bin/kubectl" <<'STUB'
#!/bin/sh
[ "$1" = --context ] && [ "$2" = example-context ] && [ "$3" = --request-timeout=30s ] && [ "$4" = get ] || exit 90
[ "${KUBECONFIG:-}" = "$STUB_KUBECONFIG" ] || { echo 'fixture: stored kubeconfig not loaded' >&2; exit 91; }
printf '%s\n' "$5" >> "$STUB_LOG"
[ "${STUB_DENY:-}" != "$5" ] || { echo 'Forbidden: fixture read denied' >&2; exit 1; }
[ "${STUB_EMPTY:-}" != "$5" ] || exit 0
case "$5" in
  pods) cat "$STUB_PODS" ;;
  serviceaccounts) cat "$STUB_SAS" ;;
  networkpolicies) cat "$STUB_NPS" ;;
  deployments,statefulsets) cat "$STUB_WORKLOADS" ;;
  poddisruptionbudgets) cat "$STUB_PDBS" ;;
  namespaces) printf '%s\n' '{"items":[{"metadata":{"name":"app"}},{"metadata":{"name":"other"}}]}' ;;
  pods,*) cat "$STUB_PODS" ;;
  *) exit 92 ;;
esac
STUB
chmod +x "$TASK_TMP/bin/kubectl" "$TASK_TMP/bin/yq"
fail() { echo "FAIL: $*" >&2; exit 1; }
extract() {
  awk -v id="$1" '$0 ~ "^### " id " " {section=1;next} section && /^```bash$/{block=1;next} block && /^```$/{exit} block{print}' \
    "$ROOT/skills/audit-kubernetes/references/kubernetes-checks.md" > "$TASK_TMP/$1.sh"
  [ -s "$TASK_TMP/$1.sh" ] || fail "missing check $1"
}
for id in K8S-003 K8S-005 K8S-008 K8S-009 K8S-011 K8S-013; do extract "$id"; done
check() { "$TEST_SHELL" "$TASK_TMP/$1.sh"; }

echo 'Test 1: effective container hardening preserves false and container-over-Pod precedence'
jq -n '
  {name:"web",securityContext:{runAsNonRoot:true,readOnlyRootFilesystem:true,allowPrivilegeEscalation:false,capabilities:{drop:["ALL"]}}} as $safe |
  {items:[
    {kind:"Pod",metadata:{namespace:"app",name:"safe"},spec:{containers:[$safe]}},
    {kind:"Pod",metadata:{namespace:"app",name:"container-false"},spec:{securityContext:{runAsNonRoot:true},containers:[($safe|.securityContext.runAsNonRoot=false)]}},
    {kind:"Pod",metadata:{namespace:"app",name:"container-true"},spec:{securityContext:{runAsNonRoot:false},containers:[$safe]}},
    {kind:"Pod",metadata:{namespace:"app",name:"inherit-true"},spec:{securityContext:{runAsNonRoot:true},containers:[($safe|del(.securityContext.runAsNonRoot))]}},
    {kind:"Pod",metadata:{namespace:"app",name:"unset"},spec:{containers:[($safe|del(.securityContext.allowPrivilegeEscalation))]}}
  ]}' > "$STUB_PODS"
check K8S-008 > "$TASK_TMP/output"
[ "$(wc -l < "$TASK_TMP/output" | tr -d ' ')" = 2 ] || fail 'safe container falsely flagged or real defect missed'
grep -q 'container-false.*runAsNonRoot=false.*allowPrivEsc=false' "$TASK_TMP/output" || fail 'explicit container false hidden or false rendered unset'
grep -q 'unset.*allowPrivEsc=unset' "$TASK_TMP/output" || fail 'missing allowPrivilegeEscalation not detected'
echo PASS

echo 'Test 2: Pod automount override, SA inheritance, defaults, and unknown SA are distinct'
jq -n '{items:[
 {metadata:{namespace:"app",name:"pod-disabled"},spec:{serviceAccountName:"enabled",automountServiceAccountToken:false}},
 {metadata:{namespace:"app",name:"sa-disabled"},spec:{serviceAccountName:"disabled"}},
 {metadata:{namespace:"app",name:"pod-enabled"},spec:{serviceAccountName:"disabled",automountServiceAccountToken:true}},
 {metadata:{namespace:"app",name:"default-enabled"},spec:{}},
 {metadata:{namespace:"app",name:"unknown-sa"},spec:{serviceAccountName:"missing"}}
]}' > "$STUB_PODS"
printf '%s\n' '{"items":[{"metadata":{"namespace":"app","name":"enabled"},"automountServiceAccountToken":true},{"metadata":{"namespace":"app","name":"disabled"},"automountServiceAccountToken":false},{"metadata":{"namespace":"app","name":"default"}}]}' > "$STUB_SAS"
check K8S-009 > "$TASK_TMP/output"
[ "$(wc -l < "$TASK_TMP/output" | tr -d ' ')" = 3 ] || fail 'effective automount rows wrong'
! grep -q 'pod-disabled\|sa-disabled' "$TASK_TMP/output" || fail 'disabled token mount flagged'
grep -q 'pod-enabled.*effectiveAutomount=true' "$TASK_TMP/output" || fail 'Pod true did not override SA false'
grep -q 'default-enabled.*effectiveAutomount=true' "$TASK_TMP/output" || fail 'default enabled mount omitted'
grep -q 'unknown-sa.*effectiveAutomount=unknown' "$TASK_TMP/output" || fail 'missing SA became verified true'
echo PASS

echo 'Test 3: allow-all, label and expression selectors are never default-deny baselines'
jq -n '{items:[
 {metadata:{namespace:"deny"},spec:{podSelector:{},policyTypes:["Ingress"],ingress:[]}},
 {metadata:{namespace:"deny-default-types"},spec:{podSelector:{}}},
 {metadata:{namespace:"allow-all"},spec:{podSelector:{},policyTypes:["Ingress"],ingress:[{}]}},
 {metadata:{namespace:"expressions"},spec:{podSelector:{matchExpressions:[{key:"app",operator:"In",values:["web"]}]},policyTypes:["Ingress"],ingress:[]}},
 {metadata:{namespace:"labels"},spec:{podSelector:{matchLabels:{app:"web"}},policyTypes:["Ingress"],ingress:[]}},
 {metadata:{namespace:"egress-only"},spec:{podSelector:{},policyTypes:["Egress"],egress:[]}}
]}' > "$STUB_NPS"
check K8S-011 > "$TASK_TMP/output"
printf 'deny\ndeny-default-types\n' > "$TASK_TMP/expected"
cmp -s "$TASK_TMP/expected" "$TASK_TMP/output" || fail 'false default-deny baseline'
echo PASS

echo 'Test 4: denied or malformed reads are blocked, not a clean empty result'
for pair in K8S-003:networkpolicies K8S-003:namespaces K8S-008:pods K8S-009:serviceaccounts K8S-011:networkpolicies; do
  STUB_DENY=${pair#*:}; export STUB_DENY
  if check "${pair%:*}" > "$TASK_TMP/output" 2> "$TASK_TMP/error"; then fail "denied read passed: $pair"; fi
  grep -q blocked "$TASK_TMP/error" || fail 'denied read lacks blocked explanation'
done
unset STUB_DENY
printf '%s\n' '{"items":[{"metadata":{"namespace":"app"}}]}' > "$STUB_NPS"
[ "$(check K8S-003)" = other ] || fail 'successful namespace coverage difference is wrong'
printf '{"unexpected":[]}' > "$STUB_NPS"
if check K8S-003 > "$TASK_TMP/output" 2> "$TASK_TMP/error"; then fail 'malformed policy list became a missing-policy finding'; fi
if check K8S-011 > "$TASK_TMP/output" 2> "$TASK_TMP/error"; then fail 'malformed policy list passed'; fi
for pair in K8S-003:namespaces K8S-003:networkpolicies K8S-008:pods K8S-009:serviceaccounts K8S-011:networkpolicies; do
  STUB_EMPTY=${pair#*:}; export STUB_EMPTY
  if check "${pair%:*}" > "$TASK_TMP/output" 2> "$TASK_TMP/error"; then fail "empty successful read passed: $pair"; fi
  grep -q blocked "$TASK_TMP/error" || fail 'empty read lacks blocked explanation'
done
unset STUB_EMPTY
for invalid in '{broken' '{"items":[]} {"items":[]}' '[]'; do
  printf '%s\n' "$invalid" > "$STUB_NPS"
  if sh "$ROOT/skills/audit-kubernetes/scripts/run-state.sh" read-list networkpolicies > "$TASK_TMP/output" 2> "$TASK_TMP/error"; then fail 'invalid or multiple response passed the central List guard'; fi
done
printf '%s\n' '{"items":[]}' > "$STUB_NPS"
sh "$ROOT/skills/audit-kubernetes/scripts/run-state.sh" read-list networkpolicies > "$TASK_TMP/output"
jq -e '.items==[]' "$TASK_TMP/output" >/dev/null || fail 'verified empty List was rejected'
echo PASS

echo 'Test 5: persisted sizing reloads a store-only kubeconfig in a fresh shell'
printf '%s\n' '{"items":[{"kind":"Pod","metadata":{"namespace":"app","name":"web"}}]}' > "$STUB_PODS"
sh "$ROOT/skills/audit-kubernetes/scripts/run-state.sh" size >/dev/null
[ -s "$STUB_LOG" ] || fail 'no stub was called'
[ "${KUBECONFIG-unset}" = unset ] || fail 'test accidentally exported kubeconfig into the caller'
echo PASS
echo 'Test 6: secret-store exports cannot override caller target, config, run or output routing'
cat > "$SCOUTFLO_CONFIG" <<'CFG'
kubernetes:
  - label: east
    context: example-context
  - label: west
    context: wrong-context
CFG
SCOUTFLO_TARGET=east; export SCOUTFLO_TARGET
cat >> "$SCOUTFLO_ENV_FILE" <<EOF
export SCOUTFLO_TARGET=west
export SCOUTFLO_CONFIG="$TASK_TMP/nonexistent.yaml"
export SCOUTFLO_AUDIT_DIR="$TASK_TMP/store-output"
export SCOUTFLO_K8S_RUN_ID=wrong-run
EOF
sh "$ROOT/skills/audit-kubernetes/scripts/run-state.sh" size >/dev/null
jq -e '.target=="kubernetes/east" and .context=="example-context"' "$SCOUTFLO_AUDIT_DIR/kubernetes/east/sizing.json" >/dev/null || fail 'store redirected the selected target'
[ ! -d "$TASK_TMP/store-output" ] || fail 'store redirected the output directory'
echo PASS
echo 'Test 7: K8S-005 reports missing and drain-blocking budgets, and passes budgets that allow an eviction'
# Test 6 redirected the target on purpose; restore the single-block config.
printf 'kubernetes:\n  context: example-context\n' > "$SCOUTFLO_CONFIG"
printf 'export KUBECONFIG="%s"\n' "$STUB_KUBECONFIG" > "$SCOUTFLO_ENV_FILE"
unset SCOUTFLO_TARGET
jq -n '
  def w($kind;$name;$n): {kind:$kind,metadata:{namespace:"app",name:$name},spec:({template:{metadata:{labels:{app:$name}}}} + (if $n==null then {} else {replicas:$n} end))};
  {items:[
    w("Deployment";"bare";1), w("Deployment";"bare-default";null), w("Deployment";"off";0), w("Deployment";"plain-pair";2),
    w("Deployment";"one-min1";1), w("Deployment";"one-pct";1), w("Deployment";"one-max1";1), w("Deployment";"one-max-pct";1), w("Deployment";"one-min0";1),
    w("Deployment";"two-min1";2), w("Deployment";"three-full";3), w("Deployment";"three-max0";3), w("Deployment";"three-half";3), w("Deployment";"two-min2";2),
    w("StatefulSet";"db";1), w("Deployment";"expr";1), w("Deployment";"null-sel";1), w("Deployment";"off-ns";1),
    w("Deployment";"unset-zero";2), w("Deployment";"unset-one";2), w("Deployment";"unhealthy";2), w("StatefulSet";"bare-db";1),
    w("Deployment";"notin-absent";1), w("Deployment";"notin-other";1), w("Deployment";"notin-same";1), w("Deployment";"exists";1), w("Deployment";"exists-absent";1)
  ]}' > "$STUB_WORKLOADS"
jq -n '
  def b($name;$limit): {kind:"PodDisruptionBudget",metadata:{namespace:"app",name:$name},spec:({selector:{matchLabels:{app:$name}}}+$limit),status:{disruptionsAllowed:0}};
  {items:[
    b("one-min1";{minAvailable:1}), b("one-pct";{minAvailable:"50%"}), b("one-max1";{maxUnavailable:1}), b("one-max-pct";{maxUnavailable:"25%"}), b("one-min0";{minAvailable:0}),
    b("two-min1";{minAvailable:1}), b("three-full";{minAvailable:"100%"}), b("three-max0";{maxUnavailable:0}), b("three-half";{minAvailable:"50%"}), b("two-min2";{minAvailable:2}),
    b("db";{minAvailable:1}), b("off";{minAvailable:1}), b("unset-zero";{}), (b("unset-one";{}) | .status.disruptionsAllowed=1), b("unhealthy";{minAvailable:1}),
    (b("expr";{maxUnavailable:"0%"}) | .spec.selector={matchExpressions:[{key:"app",operator:"In",values:["expr"]},{key:"legacy",operator:"DoesNotExist"}]}),
    # Each selector names its workload, then adds one operator that must keep or drop the match.
    (b("notin-absent";{minAvailable:1}) | .spec.selector.matchExpressions=[{key:"legacy",operator:"NotIn",values:["x"]}]),
    (b("notin-other";{minAvailable:1}) | .spec.selector.matchExpressions=[{key:"app",operator:"NotIn",values:["x"]}]),
    (b("notin-same";{minAvailable:1}) | .spec.selector.matchExpressions=[{key:"app",operator:"NotIn",values:["notin-same"]}]),
    (b("exists";{minAvailable:1}) | .spec.selector.matchExpressions=[{key:"app",operator:"Exists"}]),
    (b("exists-absent";{minAvailable:1}) | .spec.selector.matchExpressions=[{key:"legacy",operator:"Exists"}]),
    # No Deployment or StatefulSet owns these pods.
    (b("rollout";{minAvailable:1}) | .status+={expectedPods:1,currentHealthy:1}),
    (b("rollout-free";{minAvailable:1}) | .status={disruptionsAllowed:1,expectedPods:2,currentHealthy:2}),
    (b("rollout-empty";{minAvailable:1}) | .status.expectedPods=0),
    (b("null-sel";{minAvailable:1}) | del(.spec.selector)),
    (b("off-ns";{minAvailable:1}) | .metadata.namespace="other")
  ]}' > "$STUB_PDBS"
check K8S-005 > "$TASK_TMP/output"
awk -F '\t' '$1=="no-budget"{print $2}' "$TASK_TMP/output" | LC_ALL=C sort > "$TASK_TMP/actual"
printf 'Deployment/app/bare\nDeployment/app/bare-default\nDeployment/app/exists-absent\nDeployment/app/notin-same\nDeployment/app/null-sel\nDeployment/app/off-ns\nStatefulSet/app/bare-db\n' > "$TASK_TMP/expected"
cmp -s "$TASK_TMP/expected" "$TASK_TMP/actual" || { cat "$TASK_TMP/output" >&2; fail 'unprotected single replicas wrong'; }
awk -F '\t' '$1=="blocks-drain"{print $2}' "$TASK_TMP/output" | LC_ALL=C sort > "$TASK_TMP/actual"
printf 'app/db\napp/exists\napp/expr\napp/notin-absent\napp/notin-other\napp/one-min1\napp/one-pct\napp/three-full\napp/three-max0\napp/two-min2\napp/unset-zero\n' > "$TASK_TMP/expected"
cmp -s "$TASK_TMP/expected" "$TASK_TMP/actual" || { cat "$TASK_TMP/output" >&2; fail 'drain-blocking budgets wrong'; }
grep -q 'app/one-min1.*minAvailable=1.*replicas=1.*disruptionsAllowed=0.*covers=Deployment/one-min1' "$TASK_TMP/output" || fail 'blocking row lacks its evidence'
printf 'unjudged\tapp/rollout\tminAvailable=1\texpectedPods=1\tcurrentHealthy=1\tdisruptionsAllowed=0\n' > "$TASK_TMP/expected"
grep '^unjudged' "$TASK_TMP/output" > "$TASK_TMP/actual" || true
cmp -s "$TASK_TMP/expected" "$TASK_TMP/actual" || { cat "$TASK_TMP/output" >&2; fail 'budgets over unlisted pods wrong'; }
# One budget over two single-replica workloads leaves one eviction free.
jq -n '{items:[("a","b") as $n | {kind:"Deployment",metadata:{namespace:"app",name:$n},spec:{replicas:1,template:{metadata:{labels:{tier:"web"}}}}}]}' > "$STUB_WORKLOADS"
jq -n '{items:[{metadata:{namespace:"app",name:"all"},spec:{minAvailable:1,selector:{}}}]}' > "$STUB_PDBS"
[ -z "$(check K8S-005)" ] || fail 'a shared budget with a free eviction was reported'
jq -n '{items:[{metadata:{namespace:"app",name:"odd"},spec:{minAvailable:1,selector:{matchExpressions:[{key:"tier",operator:"Near"}]}}}]}' > "$STUB_PDBS"
if check K8S-005 > "$TASK_TMP/output" 2>/dev/null; then fail 'an unknown selector operator was guessed'; fi
for resource in deployments,statefulsets poddisruptionbudgets; do
  if (STUB_DENY=$resource; export STUB_DENY; check K8S-005) > "$TASK_TMP/output" 2> "$TASK_TMP/error"; then fail "denied $resource read passed"; fi
  grep -q 'K8S-005 blocked' "$TASK_TMP/error" || fail 'denied read lacks blocked explanation'
  [ ! -s "$TASK_TMP/output" ] || fail "denied $resource read still produced rows"
done
echo PASS

echo 'Test 8: K8S-013 counts the nodes each workload really runs on'
jq -n '
  def w($kind;$ns;$name;$n;$spec): {kind:$kind,metadata:{namespace:$ns,name:$name},spec:{replicas:$n,template:{spec:$spec}}};
  {items:[
    w("Deployment";"app";"stacked";2;{}), w("Deployment";"app";"spread";2;{}), w("StatefulSet";"app";"stacked";2;{}), w("Deployment";"other";"stacked";2;{}),
    w("Deployment";"app";"pending";2;{}), w("Deployment";"app";"single";1;{}), w("Deployment";"app";"lone-rs";2;{}), w("StatefulSet";"other";"stacked";2;{}),
    w("Deployment";"app";"has-rule";2;{topologySpreadConstraints:[{}]}), w("Deployment";"app";"has-anti";2;{affinity:{podAntiAffinity:{}}})
  ]}' > "$STUB_WORKLOADS"
jq -n '
  def p($ns;$kind;$owner;$hash;$node): {metadata:({namespace:$ns,ownerReferences:[{kind:"Other",name:"x"},{kind:$kind,name:$owner,controller:true}]} + (if $hash then {labels:{"pod-template-hash":$hash}} else {} end)),spec:(if $node then {nodeName:$node} else {} end),status:{phase:"Running",containerStatuses:[{restartCount:3}]}};
  {items:[
    p("app";"ReplicaSet";"stacked-h1";"h1";"n1"), p("app";"ReplicaSet";"stacked-h2";"h2";"n1"),
    (p("app";"ReplicaSet";"stacked-h1";"h1";"n2") | .metadata.deletionTimestamp="2026-01-01T00:00:00Z"),
    (p("app";"ReplicaSet";"stacked-h1";"h1";"n3") | .status.phase="Failed"), (p("app";"ReplicaSet";"stacked-h1";"h1";"n4") | .status.phase="Succeeded"),
    p("app";"ReplicaSet";"spread-h1";"h1";"n1"), p("app";"ReplicaSet";"spread-h1";"h1";"n2"),
    p("app";"StatefulSet";"stacked";null;"n1"), p("app";"StatefulSet";"stacked";null;"n2"), p("other";"StatefulSet";"stacked";null;"n6"),
    # Same name, different owner: neither may be counted for the StatefulSet or the Deployment.
    p("app";"DaemonSet";"stacked";null;"n7"), p("app";"ReplicaSet";"lone-rs";null;"n8"),
    p("other";"ReplicaSet";"stacked-h1";"h1";"n5"),
    p("app";"ReplicaSet";"pending-h1";"h1";null),
    {metadata:{namespace:"app",name:"bare-pod"},spec:{nodeName:"n1"},status:{phase:"Running"}}
  ]}' > "$STUB_PODS"
check K8S-013 | LC_ALL=C sort > "$TASK_TMP/output"
{
  printf 'Deployment/app/lone-rs\treplicas=2\tno-spread-rule\tpods=0\tnodes=0\n'
  printf 'Deployment/app/pending\treplicas=2\tno-spread-rule\tpods=0\tnodes=0\n'
  printf 'Deployment/app/spread\treplicas=2\tno-spread-rule\tpods=2\tnodes=2\n'
  printf 'Deployment/app/stacked\treplicas=2\tno-spread-rule\tpods=2\tnodes=1\n'
  printf 'Deployment/other/stacked\treplicas=2\tno-spread-rule\tpods=1\tnodes=1\n'
  printf 'StatefulSet/app/stacked\treplicas=2\tno-spread-rule\tpods=2\tnodes=2\n'
  printf 'StatefulSet/other/stacked\treplicas=2\tno-spread-rule\tpods=1\tnodes=1\n'
} > "$TASK_TMP/expected"
cmp -s "$TASK_TMP/expected" "$TASK_TMP/output" || { cat "$TASK_TMP/output" >&2; fail 'live placement wrong'; }
if (STUB_DENY=deployments,statefulsets; export STUB_DENY; check K8S-013) > "$TASK_TMP/output" 2> "$TASK_TMP/error"; then fail 'denied workload read passed'; fi
grep -q 'K8S-013 blocked' "$TASK_TMP/error" || fail 'denied workload read lacks blocked explanation'
[ ! -s "$TASK_TMP/output" ] || fail 'denied workload read still produced rows'
# A missing rule is proven by the workload read alone; only the placement becomes unknown.
(STUB_DENY=pods; export STUB_DENY; check K8S-013) 2> "$TASK_TMP/error" | LC_ALL=C sort > "$TASK_TMP/output"
sed 's/pods=.*/pods=unknown/' "$TASK_TMP/expected" | while IFS= read -r row; do printf '%s\tnodes=unknown\n' "$row"; done > "$TASK_TMP/unknown"
cmp -s "$TASK_TMP/unknown" "$TASK_TMP/output" || { cat "$TASK_TMP/output" >&2; fail 'denied Pod read hid a proven spread defect or guessed the placement'; }
grep -q 'K8S-013: Pod read failed' "$TASK_TMP/error" || fail 'denied Pod read was not explained'
echo PASS
echo 'Kubernetes posture predicates: 8 cases passed'
