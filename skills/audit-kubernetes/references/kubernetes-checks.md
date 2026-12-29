# audit-kubernetes: Check Catalog and Commands

Runnable, read-only checks for every surface the [audit-kubernetes](../SKILL.md) workflow covers. Each section lists the catalog IDs it serves, the commands, the expected healthy output, and — per the [depth doctrine](../../../report-standard/depth-doctrine.md) — the **blast radius** each failure carries and the **correlation chains** it belongs to. A finding here never stops at "X is missing": it names the exact object and value, what an attacker or a node drain actually reaches through it, and the specific fix. Evidence for a finding is the command plus its observed output, trimmed with truncation marked. Every command passes `--context "$KUBE_CONTEXT"` explicitly.

## Target profile: what full credit means

These are the five scorecard categories, with the same weights and check sets
as Phase 10. Full credit means every applicable check in the category passed on
the selected scope; it never means that unreadable or excluded objects passed.
Assessment coverage is reported separately. The live-runtime snapshot has no
weight and cannot raise or lower readiness.

| Category | Weight | Full-credit target |
| --- | --- | --- |
| Workload hardening | 25 | Application namespaces enforce the appropriate Pod Security Admission baseline; application workloads have no unjustified privileged, host-namespace, hostPath or dangerous-capability escape; containers meet the restricted baseline (K8S-001/007/008). Required system DaemonSet host access is handled by the catalog's scope rule, never silently scored as an application defect. |
| Identity & access | 20 | Workload ServiceAccounts have no unnecessary wildcard/cluster-admin or cluster-wide secret-reader power; token mounting is disabled for workloads that do not use the Kubernetes API, with permissions verified by the read-only authorization checks (K8S-002/006/009). |
| Network segmentation | 20 | Application pods are selected by network policies, their namespaces enforce default-deny ingress, and each internet-facing service has a bounded, evidenced path through workload privilege, identity and network controls (K8S-003/011/010). A public endpoint alone is not a failed check. |
| Reliability & resilience | 20 | Critical workloads have the catalog-required disruption protection, readiness/liveness probes, and replica spreading where multiple replicas are expected (K8S-005/012/013). A PDB is protection for voluntary disruption; it does not make a single replica highly available, and one that allows no eviction blocks node drains. |
| Resource governance | 15 | Workloads set resource requests and limits; application namespaces have ResourceQuota and LimitRange controls appropriate to their shared capacity (K8S-004/014). |

For example, an unreadable RoleBinding list is **blocked** with its evidence
unlock, not a pass for Identity & access. A verified least-privilege binding is
a pass; a verified workload secret-reader grant is a finding with its actual
scope and affected workloads.

## 1. Conventions

- `KUBE_CONTEXT` is the `context` of the kubernetes target the SKILL resolved this run — the single block's `context`, or the `SCOUTFLO_TARGET`-selected item's `context` when `kubernetes` is a labeled list — and is passed on **every** call. The active/current context is never used for targeting.
- Every command is read-only: `kubectl get`, `kubectl auth can-i`, `kubectl api-resources`, `kubectl version`, `kubectl config view`. The live-runtime snapshot (section 10) additionally uses the read-only `top` verb and `get events`, only through the guarded `le_kubectl` wrapper from the shared live-evidence library. No mutating verb appears anywhere (forbidden list, section 9).
- Secret **values** are never read. `kubectl get secret` (names/types) is allowed; `kubectl get secret -o yaml`/`-o json` with `.data` is forbidden.
- `-o json | jq` is the parsing path. A `Forbidden` from the API server on a specific `get`/`list` means the audit credential lacks that `view` grant → record `blocked` for the check naming the exact resource.
- Thresholds/namespace classifications are examples; tune to your cluster. Named defaults live in section 8.
- **`auth can-i --as=` is the reachability tool.** Several checks confirm what a ServiceAccount's token can actually do rather than inferring it from role text. `auth can-i` is a read-only subjectaccessreview; it never mutates. This is how a finding earns a real blast radius instead of an assertion.

## 2. Check catalog

One permanent ID per check. IDs never change or get reused; retired checks keep their number. Five scored categories; the parallel non-scored live-runtime snapshot IDs (`K8SRT-NNN`) are in section 10.

| ID | Category | Check | Typical fail severity |
| --- | --- | --- | --- |
| K8S-001 | Workload hardening | Application namespaces enforce a Pod Security Admission standard (`pod-security.kubernetes.io/enforce`) | high |
| K8S-007 | Workload hardening | No workload runs with a host-namespace or node-escape surface (`privileged`, `hostNetwork`/`hostPID`/`hostIPC`, `hostPath`, `SYS_ADMIN`/`NET_ADMIN`) | high (critical if internet-exposed) |
| K8S-008 | Workload hardening | Containers meet the restricted baseline (`runAsNonRoot`, `readOnlyRootFilesystem`, `allowPrivilegeEscalation: false`, drop `ALL` caps) | medium |
| K8S-002 | Identity & access | No workload ServiceAccount holds cluster-wide wildcard (`*/*/*`) or cluster-admin RBAC | high (critical if publicly exposed) |
| K8S-006 | Identity & access | No ServiceAccount has cluster-wide `secrets get/list` beyond what it needs | high |
| K8S-009 | Identity & access | Workloads that never call the API server disable `automountServiceAccountToken` (a mounted token is only as safe as its SA's RBAC) | medium (high when the SA can read secrets or the pod is exposed) |
| K8S-003 | Network segmentation | Application namespaces have at least one NetworkPolicy selecting their pods (not a flat open network) | high |
| K8S-011 | Network segmentation | Application namespaces have a **default-deny** ingress baseline, not just some policies (a pod no policy selects is still open) | medium |
| K8S-010 | Network segmentation | Internet-facing Services/Ingress are inventoried and their reachable blast radius is bounded (exposure + RBAC + no netpol is an external→cluster path) | high (critical when the exposed pod's SA is privileged) |
| K8S-004 | Resource governance | Deployments/StatefulSets/DaemonSets set container resource requests and limits | medium |
| K8S-014 | Resource governance | Application namespaces have a ResourceQuota and a LimitRange (no namespace can starve the cluster) | medium |
| K8S-005 | Reliability & resilience | Critical single-replica workloads (every application one without a critical list) have a PodDisruptionBudget, and no application budget blocks every node drain | medium (high for critical services) |
| K8S-012 | Reliability & resilience | Workloads define readiness and liveness probes (rollout sends traffic only to ready pods; wedged pods self-heal) | medium |
| K8S-013 | Reliability & resilience | Multi-replica critical workloads (every application one without a critical list) spread across nodes (`topologySpreadConstraints` or pod anti-affinity) — replicas that co-locate are not actually HA | medium (high for critical services) |

## 3. Workload hardening (K8S-001, K8S-007, K8S-008)

### K8S-001 — Pod Security Admission

```bash
# Server version FIRST — decides PSA (1.25+) vs PSP (<1.25).
kubectl --context "$KUBE_CONTEXT" version -o json | jq -r '.serverVersion.gitVersion'

# PSA: enforce label per namespace (1.25+). Empty enforce = unconstrained.
kubectl --context "$KUBE_CONTEXT" get ns -o json \
  | jq -r '.items[] | "\(.metadata.name)\tenforce=\(.metadata.labels["pod-security.kubernetes.io/enforce"] // "none")\twarn=\(.metadata.labels["pod-security.kubernetes.io/warn"] // "none")"'
```

Healthy: every application namespace has `enforce=baseline` or `restricted`. Fail (K8S-001): application namespaces show `enforce=none`. On a `<1.25` server, instead check `kubectl get psp` and note the cluster is on an unsupported version; on 1.25+ `psp` returns `the server doesn't have a resource type "podsecuritypolicies"` — that is expected, not a finding. **Blast radius:** a namespace with no enforced standard admits privileged, host-mounting, root pods with no gate — so K8S-001 is the upstream cause that lets K8S-007/K8S-008 exist; cite the specific violating workloads that section 3's next two checks find as the proof that "enforce=none" is not theoretical here.

### K8S-007 — Host-namespace and node-escape surface

```bash
# Pod-level escapes: host namespaces and hostPath mounts (the container sees the node).
# NOTE: `any(has("hostPath"))`, NOT `(.spec.volumes[]? | has("hostPath"))` — the streaming
# form re-emits the pod once per matching volume (a 3-hostPath pod printed 3 identical lines
# in live testing). `any` evaluates the select exactly once per pod.
kubectl --context "$KUBE_CONTEXT" get pods -A -o json | jq -r '
  .items[] | select(.spec.hostNetwork==true or .spec.hostPID==true or .spec.hostIPC==true
      or ((.spec.volumes // []) | any(has("hostPath"))))
  | "\(.metadata.namespace)/\(.metadata.name)\thostNet=\(.spec.hostNetwork // false)\thostPID=\(.spec.hostPID // false)\thostIPC=\(.spec.hostIPC // false)\thostPaths=\([.spec.volumes[]? | select(has("hostPath")) | .hostPath.path] | join(","))"' \
  | sort -u

# Container-level escapes: privileged, or adding dangerous Linux capabilities.
kubectl --context "$KUBE_CONTEXT" get pods -A -o json | jq -r '
  .items[] | . as $p | (.spec.containers[], (.spec.initContainers // [])[])
  | select(.securityContext.privileged==true
      or ((.securityContext.capabilities.add // []) | any(. == "SYS_ADMIN" or . == "NET_ADMIN" or . == "ALL")))
  | "\($p.metadata.namespace)/\($p.metadata.name)\t\(.name)\tprivileged=\(.securityContext.privileged // false)\tcapsAdded=\((.securityContext.capabilities.add // []) | join(","))"'
```

Healthy: no application workload sets `privileged`, a host namespace, a `hostPath` mount, or `SYS_ADMIN`/`NET_ADMIN`. Fail (K8S-007): any does. **Blast radius — this is the check a linter's "privileged: true" row never computes:** a `privileged` or `hostPath: /` container is a root shell on the node one RCE away — it reads every other pod's secrets off the kubelet, the node's cloud-instance credentials (IMDS), and can schedule itself cluster-wide. State which node-class the workload runs on and what shares it. **Correlate:** if the same workload is internet-exposed (K8S-010) or its SA is privileged (K8S-002), raise to critical and name the full external→node→cluster path.

**Classify by workload identity, not just namespace (this is the judgment the check lives or dies on).** A whole class of workloads *legitimately* needs host access and must be recorded as a **posture note, never a K8S-007 finding**, even when they run outside `kube-system`: node agents and observability collectors — CNI/CSI drivers, `kube-proxy`, `node-exporter`, Promtail/Fluent Bit/Vector (they tail `/var/log/pods` and `/var/lib/docker/containers`), eBPF agents like Beyla/Pixie/Cilium/Falco (they need `hostPID` + `privileged` + `/sys/fs/cgroup` to instrument the kernel), and the metrics/OTel node collectors. Recognize them by name/image and DaemonSet shape, not by namespace — in live estates they sit in `monitoring`, `lgtm`, `observability`, etc. A K8S-007 *finding* is an **application** workload (a service that serves business traffic) that took host access it doesn't need — that is the lazy `privileged: true` a scanner can't tell apart from a legitimate agent, and telling them apart is the value. When unsure, record it as a note and say why, never as a high finding.

### K8S-008 — Container restricted-baseline hardening

```bash
set -eu
STATE="${CLAUDE_PLUGIN_ROOT}/skills/audit-kubernetes/scripts/run-state.sh"
PODS="$(sh "$STATE" read-list pods)" || { echo 'K8S-008 blocked: pod read failed; hardening unknown' >&2; exit 1; }
printf '%s' "$PODS" | jq -r '
  def shown: if .==null then "unset" else tostring end;
  if (.items|type)!="array" then error("expected Pod list") else .items[] end
  | . as $p | (.spec.containers[], (.spec.initContainers // [])[]) | . as $c
  | (if $c.securityContext.runAsNonRoot!=null then $c.securityContext.runAsNonRoot
     else $p.spec.securityContext.runAsNonRoot end) as $nonroot
  | select(($nonroot != true)
      or ($c.securityContext.readOnlyRootFilesystem != true)
      or ($c.securityContext.allowPrivilegeEscalation != false)
      or (((($c.securityContext.capabilities.drop // []) | map(ascii_upcase)) | any(. == "ALL")) | not))
  | "\($p.metadata.namespace)/\($p.metadata.name)\t\($c.name)\trunAsNonRoot=\($nonroot|shown)\treadOnlyRootFS=\($c.securityContext.readOnlyRootFilesystem|shown)\tallowPrivEsc=\($c.securityContext.allowPrivilegeEscalation|shown)\tdropsALL=\((($c.securityContext.capabilities.drop // []) | map(ascii_upcase) | any(. == "ALL")))"'
```

Healthy: application containers run as non-root, with a read-only root filesystem, `allowPrivilegeEscalation: false`, and drop `ALL` capabilities. Fail (K8S-008): one or more of those is unset/false. **Blast radius:** a container running as UID 0 with a writable root filesystem is the substrate for a cryptominer or ransomware payload after any code-exec bug — the attacker writes and executes freely and can `setuid`-escalate. A writable rootfs also means a compromised process persists across probes. Enumerate the highest-value cases first (internet-facing and shared-path workloads). This is `medium` on its own, but a container that is *both* root and privileged (K8S-007) is the same workload failing two gates — cite both in one attack narrative.

## 4. Identity & access (K8S-002, K8S-006, K8S-009)

### K8S-002 / K8S-006 — Cluster-wide RBAC power

```bash
# ClusterRoles granting wildcard verbs on wildcard resources.
kubectl --context "$KUBE_CONTEXT" get clusterroles -o json \
  | jq -r '.items[] | select(.rules[]? | (.verbs[]?=="*") and (.resources[]?=="*") and (.apiGroups[]?=="*")) | .metadata.name' | sort -u

# Who is each wildcard/cluster-admin ClusterRole bound to? Flag ServiceAccount subjects.
kubectl --context "$KUBE_CONTEXT" get clusterrolebindings -o json \
  | jq -r '.items[] | . as $b | .subjects[]? | select(.kind=="ServiceAccount") | "\($b.roleRef.name) -> sa:\(.namespace)/\(.name)"'

# K8S-006: ClusterRoles granting cluster-wide secrets get/list, and their SA subjects.
kubectl --context "$KUBE_CONTEXT" get clusterroles -o json \
  | jq -r '.items[] | select(.rules[]? | (.resources[]?=="secrets") and ((.verbs[]?=="get") or (.verbs[]?=="list") or (.verbs[]?=="*"))) | .metadata.name'

# CONFIRM the reachability rather than infer it (read-only subjectaccessreview):
kubectl --context "$KUBE_CONTEXT" auth can-i list secrets --all-namespaces \
  --as="system:serviceaccount:${NS}:${SA}"
```

Healthy: no `*/*/*` ClusterRole bound to a workload ServiceAccount; no workload SA can list secrets cluster-wide. Fail (K8S-002): a binding like `platform-cr -> sa:app-ns/app-sa` where `platform-cr` is `*/*/*`. Fail (K8S-006): `auth can-i list secrets --all-namespaces` returns `yes` for a workload SA. **Blast radius — verified, not inferred:** the `auth can-i` result *is* the blast radius — "the token in pod `app-ns/app-sa` can list secrets in all N namespaces" means any RCE in that pod exfiltrates every credential in the cluster. Raise K8S-002 to critical when that SA's workload sits behind a public ingress (cross-check K8S-010): that is a straight external-to-cluster-admin path. A wildcard bound only to a human group (`system:masters`, an SSO admin group) is a posture note, not a workload finding.

### K8S-009 — ServiceAccount token exposure

```bash
set -eu
STATE="${CLAUDE_PLUGIN_ROOT}/skills/audit-kubernetes/scripts/run-state.sh"
umask 077
TOKEN_TMP=$(mktemp -d)
trap 'rm -rf "$TOKEN_TMP"' EXIT
trap 'exit 1' HUP INT TERM
PODS="$(sh "$STATE" read-list pods)" || { echo 'K8S-009 blocked: pod read failed; token exposure unknown' >&2; exit 1; }
# Persist only the join fields; never the full spec (which can contain env values).
printf '%s' "$PODS" | jq '[if (.items|type)!="array" then error("expected Pod list") else .items[] end
  | {namespace:.metadata.namespace,name:.metadata.name,sa:(.spec.serviceAccountName // "default"),automount:.spec.automountServiceAccountToken}]' > "$TOKEN_TMP/pods.json"
SAS="$(sh "$STATE" read-list serviceaccounts)" || { echo 'K8S-009 blocked: ServiceAccount read failed; inherited token exposure unknown' >&2; exit 1; }
printf '%s' "$SAS" | jq '[if (.items|type)!="array" then error("expected ServiceAccount list") else .items[] end
  | {namespace:.metadata.namespace,name:.metadata.name,automount:.automountServiceAccountToken}]' > "$TOKEN_TMP/sa.json"
TOKEN_ROWS="$(jq -nr --slurpfile pods "$TOKEN_TMP/pods.json" --slurpfile sas "$TOKEN_TMP/sa.json" '
  ($sas[0] | map({key:(.namespace+"/"+.name),value:.}) | from_entries) as $accounts
  | $pods[0][] | . as $pod | ($accounts[.namespace+"/"+.sa]) as $sa
  | (if .automount!=null then .automount
     elif $sa==null then "unknown (ServiceAccount absent from read)"
     elif $sa.automount!=null then $sa.automount else true end) as $mount
  | select($mount!=false)
  | "\($pod.namespace)\t\($pod.sa)\t\($pod.name)\teffectiveAutomount=\($mount)"')"
[ -z "$TOKEN_ROWS" ] || printf '%s\n' "$TOKEN_ROWS" | sort -u
```

Healthy: workloads that never call the Kubernetes API have effective `automountServiceAccountToken: false`. An explicit Pod value overrides the ServiceAccount value, including explicit `true` over an SA's `false`; only an absent Pod value inherits from the SA. A missing SA is unknown, never a verified token mount. Fail (K8S-009): a workload mounts a token it does not use. **Blast radius — the correlation is the whole point:** an unused mounted token is harmless *only if* its SA is powerless. Join every mounting workload to its SA's `auth can-i` result from K8S-002/006: a mounted token whose SA can `list secrets` (or is `cluster-admin`) turns any RCE in that pod into cluster-secret theft with zero extra steps. Rank findings by the SA's actual power, not by count — a `default` SA with no bindings that mounts a token is `low`; the payments pod mounting a secrets-reader token is `high`. The fix is `automountServiceAccountToken: false` **and** narrowing the SA's RBAC — name both.

## 5. Network segmentation (K8S-003, K8S-011, K8S-010)

### K8S-003 — NetworkPolicy presence

```bash
set -eu
STATE="${CLAUDE_PLUGIN_ROOT}/skills/audit-kubernetes/scripts/run-state.sh"
umask 077
NP_TMP=$(mktemp -d)
trap 'rm -rf "$NP_TMP"' EXIT
trap 'exit 1' HUP INT TERM
NAMESPACES="$(sh "$STATE" read-list namespaces)" || { echo 'K8S-003 blocked: namespace read failed; coverage unknown' >&2; exit 1; }
POLICIES="$(sh "$STATE" read-list networkpolicies)" || { echo 'K8S-003 blocked: NetworkPolicy read failed; absence is unproven' >&2; exit 1; }
printf '%s' "$NAMESPACES" | jq -r 'if (.items|type)!="array" then error("expected Namespace list") else .items[].metadata.name end' > "$NP_TMP/namespaces"
printf '%s' "$POLICIES" | jq -r 'if (.items|type)!="array" then error("expected NetworkPolicy list") else .items[].metadata.namespace end' > "$NP_TMP/policies"
LC_ALL=C sort -u "$NP_TMP/namespaces" > "$NP_TMP/all"
LC_ALL=C sort -u "$NP_TMP/policies" > "$NP_TMP/with"
LC_ALL=C comm -23 "$NP_TMP/all" "$NP_TMP/with"
```

Healthy: each application namespace appears with ≥1 NetworkPolicy. Fail (K8S-003): application namespaces (e.g. the one running checkout/orders/payments) appear in the zero-policy list — any pod can reach any other. System namespaces (`kube-system`, `kube-node-lease`) are excluded. **Blast radius — name the reachable datastore, not "flat network":** in a zero-policy namespace, list the workloads a compromised pod can open a TCP connection to, and call out the datastores by pod/port (`payments-db-0:5432`, `redis-0:6379`). "Any pod can reach `payments-db` on 5432" is a blast radius; "no network policy" is a linter line.

### K8S-011 — Default-deny baseline

```bash
set -eu
STATE="${CLAUDE_PLUGIN_ROOT}/skills/audit-kubernetes/scripts/run-state.sh"
POLICIES="$(sh "$STATE" read-list networkpolicies)" || { echo 'K8S-011 blocked: NetworkPolicy read failed; default-deny coverage unknown' >&2; exit 1; }
# Select every Pod AND allow zero ingress rules. ingress:[{}] allows all traffic;
# a matchExpressions selector applies only to a subset and is not a baseline.
BASELINE_NAMESPACES="$(printf '%s' "$POLICIES" | jq -r '
  if (.items|type)!="array" then error("expected NetworkPolicy list") else .items[] end
  | select((.spec.podSelector|type)=="object"
      and ((.spec.podSelector.matchLabels // {}) | length)==0
      and ((.spec.podSelector.matchExpressions // []) | length)==0
      and ((.spec.ingress // []) | length)==0
      and ((if (.spec.policyTypes // [] | length)==0 then ["Ingress"] else .spec.policyTypes end) | any(.=="Ingress")))
  | .metadata.namespace')"
[ -z "$BASELINE_NAMESPACES" ] || printf '%s\n' "$BASELINE_NAMESPACES" | sort -u
```

Healthy: every application namespace with any policy also carries a default-deny (the list above includes it). Policies are additive: a separate allow-all policy can neutralize that baseline, so join all matching policies before calling the namespace segmented; cite both policies when that happens. Fail (K8S-011): a namespace has NetworkPolicies but no default-deny — every pod that no policy explicitly selects is still wide open (allow-by-omission). **Blast radius:** name the pods in the namespace that no `podSelector` covers; those are the silent holes a reader would never spot from "we have network policies." This is the difference between "has policies" (K8S-003 passes) and "is actually segmented" — a namespace can pass K8S-003 and fail K8S-011.

### K8S-010 — External exposure surface

```bash
# Internet-facing Services (LoadBalancer / NodePort) with their selector and external address.
kubectl --context "$KUBE_CONTEXT" get svc -A -o json | jq -r '
  .items[] | select(.spec.type=="LoadBalancer" or .spec.type=="NodePort")
  | "\(.metadata.namespace)/\(.metadata.name)\ttype=\(.spec.type)\tports=\([.spec.ports[]? | "\(.port)/\(.protocol)"] | join(","))\tselector=\((.spec.selector // {}) | to_entries | map("\(.key)=\(.value)") | join(","))\textIP=\([.status.loadBalancer.ingress[]? | (.ip // .hostname)] | join(","))"'

# Ingress objects: which hosts route to which backend services.
kubectl --context "$KUBE_CONTEXT" get ingress -A -o json | jq -r '
  .items[] | "\(.metadata.namespace)/\(.metadata.name)\thosts=\([.spec.rules[]?.host] | join(","))\tbackends=\([.spec.rules[]?.http.paths[]?.backend.service.name] | join(","))"'
```

Healthy: exposure is deliberate and minimal — the ingress controller and intended public services only. Fail (K8S-010): an application workload is directly internet-reachable in a way its owner did not intend, **or** an exposed workload is also privileged/over-permissioned. **Blast radius — the flagship correlation:** for each exposed Service, resolve its selector to the backing workload, then join K8S-007 (is it privileged/host?), K8S-002/006/009 (what can its SA do?), and K8S-003 (is its namespace segmented?). State the whole path in one sentence: *"`store-front` is a LoadBalancer on 0.0.0.0:80 → its pod mounts an SA token → that SA can list secrets cluster-wide → its namespace has no NetworkPolicy: an RCE in this one public pod reaches every credential and every datastore in the cluster."* No scanner assembles that chain; it is the single most valuable line the audit can produce.

## 6. Resource governance (K8S-004, K8S-014)

### K8S-004 — Requests and limits

```bash
kubectl --context "$KUBE_CONTEXT" get deploy,sts,ds -A -o json \
  | jq -r '.items[] | . as $w | $w.spec.template.spec.containers[] | select((.resources.limits==null)) | "\($w.kind)/\($w.metadata.namespace)/\($w.metadata.name): container \(.name) has no limits (requests=\(.resources.requests != null))"'
```

Healthy: shared-path and application workloads set both requests and limits. Fail (K8S-004): the ingress controller or an application Deployment has `limits==null`. Requests-set-but-no-limits is a partial. **Blast radius:** an unbounded container is a per-node noisy-neighbor — name the node-shared workloads it can starve, and cross-reference K8SRT-002 (if it has already been OOMKilled, this is `validated-live`, not hypothetical). The ingress controller and any shared-path workload are the highest-value cases because a memory spike there degrades every request.

### K8S-014 — Namespace quotas and LimitRanges

```bash
# Namespaces that HAVE a ResourceQuota and/or a LimitRange.
kubectl --context "$KUBE_CONTEXT" get resourcequota -A -o jsonpath='{.items[*].metadata.namespace}' | tr ' ' '\n' | sort -u
kubectl --context "$KUBE_CONTEXT" get limitrange   -A -o jsonpath='{.items[*].metadata.namespace}' | tr ' ' '\n' | sort -u
# Compare against the application-namespace list (comm), report those with neither.
```

Healthy: each application namespace has a ResourceQuota (a ceiling) and a LimitRange (per-container defaults). Fail (K8S-014): an application namespace has neither. **Blast radius — the correlation with K8S-004:** a namespace with no LimitRange *and* workloads with no limits (K8S-004) is truly unbounded — a single runaway pod can consume the whole node pool and there is no admission-time backstop. A LimitRange also retro-fits sane defaults onto the K8S-004 offenders without editing every workload, so name it as the cheap first move. Scope to application namespaces; a quota on `kube-system` is often intentionally absent.

## 7. Reliability & resilience (K8S-005, K8S-012, K8S-013)

**Which rows count, for K8S-005 and K8S-013.** Rows in system namespaces (section 8) are context, never a finding. With a critical-service list from Phase 1, judge the critical workloads against it. Without one, no workload can be called non-critical: judge every application workload, use the medium default, and say in the finding that no critical list was available.

### K8S-005 — Disruption budgets on critical workloads

```bash
set -eu
STATE="${CLAUDE_PLUGIN_ROOT}/skills/audit-kubernetes/scripts/run-state.sh"
WORKLOADS="$(sh "$STATE" read-list deployments,statefulsets)" || { echo 'K8S-005 blocked: workload read failed; replicas unknown' >&2; exit 1; }
BUDGETS="$(sh "$STATE" read-list poddisruptionbudgets)" || { echo 'K8S-005 blocked: PodDisruptionBudget read failed; absence is unproven' >&2; exit 1; }
{ printf '%s\n' "$WORKLOADS"; printf '%s\n' "$BUDGETS"; } | jq -rs '
  def replicas: if .spec.replicas==null then 1 else .spec.replicas end;
  def key: "\(.metadata.namespace)/\(.metadata.name)";
  # A null selector matches no pods; an empty one matches every pod in the namespace.
  def selects($labels): .spec.selector as $s
    | $s != null
      and all(($s.matchLabels // {}) | to_entries[]; $labels[.key] == .value)
      and all(($s.matchExpressions // [])[]; . as $e | ($labels | has($e.key)) as $has
        | if $e.operator=="In" then $has and any($e.values[]; . == $labels[$e.key])
          elif $e.operator=="NotIn" then ($has|not) or all($e.values[]; . != $labels[$e.key])
          elif $e.operator=="Exists" then $has
          elif $e.operator=="DoesNotExist" then ($has|not)
          else error("unknown selector operator") end);
  # Percentages round up, as the disruption controller does.
  def pods($n): if type=="number" then . else ((rtrimstr("%")|tonumber) * $n / 100 | ceil) end;
  # Evictions the budget allows when every one of $n pods is healthy.
  def allowed($n): if .spec.maxUnavailable != null then (.spec.maxUnavailable | pods($n))
    elif .spec.minAvailable != null then $n - (.spec.minAvailable | pods($n))
    else (.status.disruptionsAllowed // 1) end;   # no limit set: only the live status can say
  def limit: if .spec.maxUnavailable != null then "maxUnavailable=\(.spec.maxUnavailable)"
    elif .spec.minAvailable != null then "minAvailable=\(.spec.minAvailable)" else "no limit set" end;
  .[0].items as $w | .[1].items as $p
  | ($w[] | select(replicas==1) | . as $d
      | select(any($p[]; .metadata.namespace==$d.metadata.namespace and selects($d.spec.template.metadata.labels // {})) | not)
      | "no-budget\t\(.kind)/\(key)\treplicas=1"),
    ($p[] | . as $b
      | [$w[] | select(.metadata.namespace==$b.metadata.namespace) | . as $d | select($b | selects($d.spec.template.metadata.labels // {}))] as $m
      | ($m | map(replicas) | add // 0) as $n
      | if $n == 0 then
          # Pods owned by something else (an Argo Rollout, an operator): only the live status can say.
          select(($b.status.expectedPods // 0) > 0 and ($b.status.disruptionsAllowed // 0) == 0)
          | "unjudged\t\($b|key)\t\($b|limit)\texpectedPods=\($b.status.expectedPods)\tcurrentHealthy=\($b.status.currentHealthy // "unknown")\tdisruptionsAllowed=\($b.status.disruptionsAllowed // "unknown")"
        else select(($b | allowed($n)) <= 0)
          | "blocks-drain\t\($b|key)\t\($b|limit)\treplicas=\($n)\tdisruptionsAllowed=\($b.status.disruptionsAllowed // "unknown")\tcovers=\($m | map("\(.kind)/\(.metadata.name)") | join(","))" end)'
```

`no-budget` and `blocks-drain` are opposite defects; `unjudged` needs one more look. A `blocks-drain` row counts for any application workload, critical or not, because it holds the whole node.

- **`no-budget`** — a single-replica Deployment or StatefulSet that no PodDisruptionBudget selects. For a StatefulSet, advise more replicas only if the software replicates its own data; a second replica of a plain database is a second, empty database. Otherwise the fix is a budget with `maxUnavailable: 1`, which accepts a short interruption. **Blast radius:** a routine node drain (cluster upgrade, autoscaler scale-down) takes it fully offline with no warning. State that it is not a failure scenario but a *scheduled maintenance* scenario, which is why it bites.
- **`blocks-drain`** — a budget that allows no eviction even when every pod is healthy: `minAvailable` at or above the replica count (`minAvailable: 1`, or any percentage above 0, with one replica; `100%` with any count) or `maxUnavailable: 0`. **Blast radius:** the eviction API refuses every request, so `kubectl drain` waits on this pod, node upgrades stall or fail, and the autoscaler cannot remove the node. Some platforms delete the pod anyway after their own timeout, so the budget is not an uptime guarantee either. The result comes from the budget and the replica count, not from `disruptionsAllowed`: a `0` there on a budget that is not listed usually means a pod is unhealthy right now, which is a different problem. If a listed budget shows `disruptionsAllowed` above 0, it also covers pods outside these workloads or a rollout is in progress; re-read before reporting it.
- **`unjudged`** — a budget with `disruptionsAllowed=0` whose pods belong to neither a Deployment nor a StatefulSet (an Argo Rollout, or pods an operator creates), so the block has no replica count to work from. If `currentHealthy` is at or above `expectedPods`, every pod is healthy and the budget still allows nothing: report it as `blocks-drain`. If it is lower, a pod is unhealthy right now: re-read once it recovers, and until then name the budget in the report as not determined, never as healthy.

Healthy: each workload that counts has replicas>1, is scaled to zero, or has a budget that selects it, and no application budget is listed as `blocks-drain` or left `unjudged`. A single replica whose budget allows an eviction (for example `maxUnavailable: 1`) passes: the owner has declared that a short interruption is acceptable. Say that a drain still restarts it; the budget does not make it highly available.

Result, first match wins:

1. `fail` — a workload that counts is `no-budget`: a critical one, or any application workload when there is no critical list.
2. `partial` — an application budget is `blocks-drain` (the protection exists but stops maintenance).
3. `blocked` — the block printed `K8S-005 blocked` because a read failed, or the only open question is an `unjudged` budget whose pods are unhealthy right now; name it in the reason.
4. `pass` — none of the above. With a critical list, single replicas that are not on it do not change the result: note how many have no budget.

Report one K8S-005 finding that names every affected workload and budget and says which defect each one has. Severity: medium, high when a critical service is affected. An owner who blocks drains on purpose (a singleton that must be moved by hand) can record it in `exemptions.yaml`, but only when that budget is the sole K8S-005 defect: an exemption matches the check ID, so it silences every other K8S-005 row too, including a critical `no-budget`. Otherwise keep the finding open and write the owner's reason in it. Never drop the row silently.

### K8S-012 — Health probes

```bash
kubectl --context "$KUBE_CONTEXT" get deploy,sts,ds -A -o json | jq -r '
  .items[] | . as $w | $w.spec.template.spec.containers[]
  | select((.readinessProbe==null) or (.livenessProbe==null))
  | "\($w.kind)/\($w.metadata.namespace)/\($w.metadata.name)\t\(.name)\treadiness=\(.readinessProbe!=null)\tliveness=\(.livenessProbe!=null)"'
```

Healthy: application workloads define readiness and liveness probes. Fail (K8S-012): a workload is missing one or both. **Blast radius — two distinct failure modes, name the one that applies:** no *readiness* probe means every rolling update sends live traffic to pods that are still starting → user-visible 502s on every deploy (the most common silent cause of "errors during deploys"). No *liveness* probe means a deadlocked or wedged process is never restarted → a slow, invisible brownout until someone notices. For a critical service, missing readiness is the higher-severity of the two. Requests-only-no-limits is not this check; this is purely the probe stanzas.

### K8S-013 — Replica spread (HA that is actually HA)

```bash
set -eu
STATE="${CLAUDE_PLUGIN_ROOT}/skills/audit-kubernetes/scripts/run-state.sh"
WORKLOADS="$(sh "$STATE" read-list deployments,statefulsets)" || { echo 'K8S-013 blocked: workload read failed; spread rules unknown' >&2; exit 1; }
PODS="$(sh "$STATE" read-list pods)" || { echo 'K8S-013: Pod read failed; current placement unknown, the missing spread rules below still stand' >&2; PODS='{"items":null}'; }
{ printf '%s\n' "$WORKLOADS"; printf '%s\n' "$PODS"; } | jq -rs '
  # The workload that owns a Pod; a Deployment owns it through a ReplicaSet named <deployment>-<hash>.
  def workload: . as $p | first(.metadata.ownerReferences[]? | select(.controller==true)) as $o
    | $p.metadata.labels["pod-template-hash"] as $hash
    | if $o.kind=="ReplicaSet" and $hash != null then "Deployment/\($p.metadata.namespace)/\($o.name | rtrimstr("-" + $hash))"
      else "\($o.kind)/\($p.metadata.namespace)/\($o.name)" end;
  (.[1].items != null) as $read
  | (reduce (.[1].items[]? | select(.spec.nodeName != null and .metadata.deletionTimestamp==null
        and .status.phase != "Succeeded" and .status.phase != "Failed")) as $p
      ({}; .[$p | workload] += [$p.spec.nodeName])) as $placed
  | .[0].items[] | select((.spec.replicas // 1) > 1)
  | select((.spec.template.spec.topologySpreadConstraints==null)
      and (.spec.template.spec.affinity.podAntiAffinity==null))
  | "\(.kind)/\(.metadata.namespace)/\(.metadata.name)" as $key | ($placed[$key] // []) as $nodes
  | "\($key)\treplicas=\(.spec.replicas)\tno-spread-rule\tpods=\(if $read then $nodes|length else "unknown" end)\tnodes=\(if $read then $nodes|unique|length else "unknown" end)"'
```

Healthy: multi-replica critical workloads set `topologySpreadConstraints` or pod anti-affinity so replicas land on different nodes. Fail (K8S-013): `replicas: 3` with no spread rule — the scheduler may (and often does) place all three on one node. **Blast radius — the "HA that isn't HA" trap a replica count hides:** `replicas: 3` reads as highly available, but with no spread rule a single node failure or drain takes all three down at once, exactly like a single replica. `nodes=` is where the pods run *right now*: two or more pods with `nodes=1` are all on one node. `unknown` means the Pod read failed: keep the finding, and say the placement was not checked. When they share one node, mark the finding `validated-live`: this is not a hypothetical, the outage is one node-loss away today. This is why K8S-005 passing (replicas>1) is not the end of the resilience story.

## 8. Named defaults

| Knob | Default | Why |
| --- | --- | --- |
| Enforced PSA standard | `baseline` (target `restricted`) | baseline blocks the worst pod escapes without breaking most workloads |
| Application namespace | any ns not `kube-system`/`kube-node-lease`/`kube-public`/`gke-*`/`gmp-*`/provider-system | scopes network/PSA/quota/exposure findings to workloads you own |
| Critical single-replica severity | medium (high if named critical in business context) | node drains are routine; a single replica is a real availability gap |
| Host agent exemption | node agents + observability collectors by **identity**: CNI/CSI, kube-proxy, node-exporter, Promtail/Fluent Bit/Vector, eBPF agents (Beyla/Pixie/Cilium/Falco), OTel/metrics node collectors — in ANY namespace (`monitoring`, `lgtm`, …), not just system ones | legitimately need host access; a posture note, never a K8S-007 finding. A finding is an *application* workload that took host access it doesn't need |
| SA power ranking for K8S-009 | rank by the SA's `auth can-i` result, not by count | a mounted token matters only as much as its RBAC allows |

## 9. Forbidden commands (read-only guarantee)

Never run any of these — they mutate the cluster:

`kubectl apply`, `create`, `edit`, `patch`, `replace`, `delete`, `label`, `annotate`, `scale`, `rollout`, `set`, `cordon`, `drain`, `uncordon`, `taint`, `exec`, `cp`, `port-forward` (as a mutation path), `auth reconcile`, and `kubectl get secret -o yaml`/`-o json` (reads Secret values). This audit only ever `get`/`list`/`auth can-i`/`version`/`api-resources`/`config view`, plus — in the live-runtime snapshot (section 10) only, through the guarded `le_kubectl` wrapper — the read-only `top` verb. `auth can-i --as=` is a read-only subjectaccessreview and is explicitly allowed; it changes nothing. The wrapper's allowlist contains no mutating verb, and `ci/liveness-readonly-check.sh` enforces that mechanically.

## 10. Live-runtime snapshot (K8SRT — evidence, not scored)

Serves the SKILL's Phase 8. Every probe routes through `le_kubectl` from the shared live-evidence library ([skills/live-evidence/lib/live-evidence.sh](../../live-evidence/lib/live-evidence.sh)): allowlisted read verbs only, explicit `--context`, every call bounded by `--request-timeout`; the read-only guarantee is enforced by `ci/liveness-readonly-check.sh`. The IDs below form a parallel non-scored section per the findings schema: `area: live-runtime`, always severity `info` and `points_recoverable: 0`, never present in `score.categories` or `score.excluded`. Snapshot facts are tagged `[live@<ISO8601>]`. The failure taxonomy that decides when an observation may be *named* (a cause-class field vs a bare symptom) is shared with rca: [live-evidence/references/k8s-liveness-probes.md](../../live-evidence/references/k8s-liveness-probes.md).

| ID | Signal | Emit only when this exact field is observed |
| --- | --- | --- |
| K8SRT-001 | Container in a crash/backoff waiting state now | `state.waiting.reason` is `CrashLoopBackOff`/`ImagePullBackOff`/`ErrImagePull`/`CreateContainerConfigError`; cite it together with `lastState.terminated.reason` + `exitCode` when present |
| K8SRT-002 | Container OOMKilled in its last termination | `lastState.terminated.reason = OOMKilled` (typically `exitCode = 137`); when K8S-004 flagged the same workload, also cite this observation in K8S-004's evidence and mark that finding `validated-live` |
| K8SRT-003 | Warning-event burst in an application namespace | observed events with `type=Warning` (`FailedScheduling`/`Unhealthy`/`BackOff`/`Failed`); cite reason, involved object, count |
| K8SRT-004 | Node or pod resource pressure | metrics-server answered `top` and a node or pod shows saturation; cite the observed lines. Never emitted when metrics-server is absent |

```bash
# Stateless: source the guarded probe lib first (redaction first so probe output is filtered).
. "${CLAUDE_PLUGIN_ROOT}/skills/redaction/lib/redaction.sh" 2>/dev/null || true
. "${CLAUDE_PLUGIN_ROOT}/skills/live-evidence/lib/live-evidence.sh"

# Gate: no probe runs when live access is unavailable (skip with the exact reason).
le_can_probe "$KUBE_CONTEXT"

# Containers restarting or stuck in a waiting state right now (K8SRT-001/002).
le_kubectl "$KUBE_CONTEXT" get pods -A -o json | jq -r '
  .items[] | . as $p | .status.containerStatuses[]?
  | select((.restartCount // 0) > 0 or ((.state.waiting.reason // "") != ""))
  | "\($p.metadata.namespace)/\($p.metadata.name)\t\(.name)\trestarts=\(.restartCount // 0)\twaiting=\(.state.waiting.reason // "-")\tlast=\(.lastState.terminated.reason // "-")/exit=\(.lastState.terminated.exitCode // "-")"'

# Recent Warning events, newest last (K8SRT-003).
le_kubectl "$KUBE_CONTEXT" get events -A --field-selector type=Warning --sort-by=.lastTimestamp -o json \
  | jq -r '.items[-20:] | .[] | "\(.lastTimestamp)\t\(.involvedObject.namespace // "-")/\(.involvedObject.name)\t\(.reason)\tcount=\(.count // 1)"'

# Node/pod usage (K8SRT-004) — only when metrics-server answers; skip with the reason otherwise.
le_kubectl "$KUBE_CONTEXT" top nodes
le_kubectl "$KUBE_CONTEXT" top pods -A --sort-by=memory | head -15
```

Per-critical-service rollout state and events come from the loop in the SKILL's Phase 8 block. It reads each namespace and name from `topology-export.json`, so two services that share a name in different namespaces stay two probe targets.

This section has no pass/fail. A probe that returns nothing, times out, or is RBAC-denied is recorded `skipped, reason: <exact error>` — verdict unknown, never healthy. `top` on a cluster without metrics-server (no `metrics.k8s.io` API) is the expected shape on many clusters: skip with that reason; it is not an error and not a finding. Where metrics-server exists, its default RBAC aggregates `system:aggregated-metrics-reader` into the `view` ClusterRole, so the audit credential from the doctor gate usually covers `top`; a denial is still just a skip. A bare `restartCount` with no terminated reason or Warning event is a symptom row in the snapshot table, never a K8SRT finding. This section never calls `logs`; previous-container log depth belongs to `/scoutflo:rca`.
