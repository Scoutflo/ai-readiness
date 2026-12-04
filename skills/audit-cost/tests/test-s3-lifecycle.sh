#!/bin/sh
# COST-AWS-021: runs under sh and zsh, with and without a profile; unreadable is "unknown".
set -eu
doc="$(dirname "$0")/../references/aws-cost.md"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
awk '/^# COST-AWS-021 S3/{p=1} p&&/^```$/{exit} p' "$doc" > "$tmp/block.sh"
# jq 1.6 behaviour: -e on empty input exits 0.
mkdir -p "$tmp/bin"
cat > "$tmp/bin/jq" <<J
#!/bin/sh
[ "\$1" = -er ] || exec $(command -v jq) "\$@"
in=\$(cat); [ -n "\$in" ] || exit 0
printf '%s' "\$in" | $(command -v jq) "\$@"
J
chmod +x "$tmp/bin/jq"
cat > "$tmp/bin/aws" <<'S'
#!/bin/sh
while :; do case "$1" in --profile) [ "$2" = p1 ] || exit 9; shift 2 ;; --region) shift 2 ;; *) break ;; esac; done
[ "${DENY:-}" != "$2" ] || { echo "AccessDenied" >&2; exit 1; }
case "$2" in
  list-buckets) echo '{"Buckets":[{"Name":"a"},{"Name":"b"}]}' ;;
  get-bucket-lifecycle-configuration) echo "NoSuchLifecycleConfiguration" >&2; exit 1 ;;
  get-bucket-location) echo '{"LocationConstraint":null}' ;;
  get-metric-statistics) echo "${VALUE:-42}" ;;
esac
S
chmod +x "$tmp/bin/aws"
cat > "$tmp/stub.sh" <<'S'
set -eu
aws_cli() { if [ -n "$AWS_PROFILE_CFG" ]; then aws --profile "$AWS_PROFILE_CFG" --region r "$@"; else aws --region r "$@"; fi; }
S
run() { PATH="$tmp/bin:$PATH" "$1" -f -c '. "$1"; . "$2"' "$1" "$tmp/stub.sh" "$tmp/block.sh" 2>&1; }
shells="sh"; command -v zsh >/dev/null 2>&1 && shells="sh zsh"
for sh_ in $shells; do
  for prof in "" p1; do
    export AWS_PROFILE_CFG="$prof"
    got="$(run "$sh_")" || { echo "FAIL: $sh_ profile='$prof' aborted: $got"; exit 1; }
    [ "$(printf '%s\n' "$got" | grep -c ': 42$')" = 4 ] || { echo "FAIL: $sh_ profile='$prof' sizes: $got"; exit 1; }
    got="$(VALUE=None run "$sh_")"; [ "$(printf '%s\n' "$got" | grep -c ': unknown$')" = 4 ] || { echo "FAIL: $sh_ no datapoint: $got"; exit 1; }
    got="$(DENY=get-bucket-location run "$sh_")"; [ "$(printf '%s\n' "$got" | grep -c ': unknown$')" = 4 ] || { echo "FAIL: $sh_ denied location: $got"; exit 1; }
    got="$(DENY=get-bucket-lifecycle-configuration run "$sh_")"; ! printf '%s' "$got" | grep -q 'no lifecycle:' && printf '%s' "$got" | grep -q 'unknown: a ' || { echo "FAIL: $sh_ denied lifecycle: $got"; exit 1; }
    got="$(DENY=get-metric-statistics run "$sh_")"; [ "$(printf '%s\n' "$got" | grep -c ': unknown$')" = 4 ] || { echo "FAIL: $sh_ denied metrics: $got"; exit 1; }
    got="$(DENY=list-buckets run "$sh_")" || { echo "FAIL: $sh_ denied list aborted"; exit 1; }
    printf '%s' "$got" | grep -q 'unknown: bucket list not readable' || { echo "FAIL: $sh_ denied list: $got"; exit 1; }
  done
done
echo "PASS: S3 lifecycle and size reads ($shells)"
