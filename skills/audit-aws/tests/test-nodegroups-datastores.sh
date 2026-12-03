#!/bin/sh
# A denied node group or EC2 read must read as unknown, never as "none".
set -eu
doc="$(dirname "$0")/../references/aws-checks.md"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
awk '/^# EKS managed node groups/{p=1} p&&/^aws_keep .*lambda\.json/{exit} p' "$doc" > "$tmp/block.sh"
# jq 1.6 behaviour: -e on empty input exits 0.
mkdir -p "$tmp/bin"
cat > "$tmp/bin/jq" <<J
#!/bin/sh
[ "\$1" = -er ] || exec $(command -v jq) "\$@"
in=\$(cat); [ -n "\$in" ] || exit 0
printf '%s' "\$in" | $(command -v jq) "\$@"
J
chmod +x "$tmp/bin/jq"
PATH="$tmp/bin:$PATH"; export PATH
cat > "$tmp/stub.sh" <<'S'
aws_blocked() { echo "blocked: ${1##*/}" >&2; }
aws_cli() {
  [ "${DENY:-}" != "$2" ] || return 1
  case "$2" in
    list-clusters) echo '{"clusters":["c1"]}' ;;
    list-nodegroups) echo '{"nodegroups":["ng1","ng2"]}' ;;
    describe-nodegroup) echo '{"nodegroup":{"clusterName":"c1","nodegroupName":"ng","scalingConfig":{}}}' ;;
    describe-security-groups) echo '{"SecurityGroups":[{"GroupId":"sg-db","IpPermissions":[{"FromPort":27000,"ToPort":27020}]}]}' ;;
    describe-instances) echo '{"Reservations":[{"Instances":[{"InstanceId":"i-1","State":{"Name":"running"},"Tags":[{"Key":"Name","Value":"app01"}],"SecurityGroups":[{"GroupId":"sg-db"}]}]}]}' ;;
  esac
}
S
printf 'echo AFTER\n' > "$tmp/after.sh"
shells="sh"; command -v zsh >/dev/null 2>&1 && shells="sh zsh"
for sh_ in $shells; do
  for deny in "" list-clusters list-nodegroups describe-nodegroup describe-security-groups describe-instances; do
    raw="$tmp/raw-$sh_-$deny"; mkdir -p "$raw"
    echo '[]' > "$raw/eks-nodegroups.json"; echo '[]' > "$raw/ec2-datastore-candidates.json"
    out="$(DENY="$deny" RAW_DIR="$raw" "$sh_" -c 'set -eu; . "$1"; . "$2"; . "$3"' "$sh_" "$tmp/stub.sh" "$tmp/block.sh" "$tmp/after.sh" 2>/dev/null)" || { echo "FAIL: $sh_ '$deny' aborted"; exit 1; }
    [ "$out" = AFTER ] || { echo "FAIL: $sh_ '$deny' inventory did not continue: $out"; exit 1; }
    state="$(cat "$raw/ec2-datastore-status.txt")"
    case "$deny" in
      list-clusters|list-nodegroups|describe-nodegroup) [ ! -e "$raw/eks-nodegroups.json" ] || { echo "FAIL: $sh_ '$deny' left a node group result"; exit 1; } ;;
      *) [ "$(jq length "$raw/eks-nodegroups.json")" = 2 ] || { echo "FAIL: $sh_ '$deny' node groups"; exit 1; } ;;
    esac
    case "$deny" in
      describe-security-groups|describe-instances) [ "$state" = unknown ] && [ ! -e "$raw/ec2-datastore-candidates.json" ] || { echo "FAIL: $sh_ '$deny' datastore state: $state"; exit 1; } ;;
      *) [ "$state" = present ] || { echo "FAIL: $sh_ '$deny' port range not matched: $state"; exit 1; } ;;
    esac
  done
done
echo "PASS: denied node group and datastore reads are unknown ($shells)"
