#!/bin/sh
# AWS-011 must report a referenced topic with no subscribers, and a failed SNS read must stop.
set -eu
doc="$(dirname "$0")/../references/aws-checks.md"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
awk '/^# A failed SNS read/{p=1} p&&/^aws_keep .*ec2\.json/{exit} p' "$doc" > "$tmp/read.sh"
awk '/^## 6\. Alert routing/{s=1} s&&/^RUN_DATE=/{p=1} p&&/^```$/{exit} p' "$doc" > "$tmp/check.sh"
cat > "$tmp/stub.sh" <<'S'
aws_cli() {
  case "$2" in
    list-topics) [ -z "${FAIL_LIST:-}" ] || return 1
      echo '{"Topics":[{"TopicArn":"arn:aws:sns:r:1:empty"},{"TopicArn":"arn:aws:sns:r:1:ok"},{"TopicArn":"arn:aws:sns:r:1:denied"}]}' ;;
    *) case "$4" in
         *:denied) return 1 ;;
         *:ok) echo '{"Subscriptions":[{"Protocol":"email","SubscriptionArn":"arn:x"}]}' ;;
         *) echo '{"Subscriptions":[]}' ;;
       esac ;;
  esac
}
S
printf 'echo AFTER\n' > "$tmp/after.sh"
raw="$tmp/audits/aws/$(date -u +%Y-%m-%d)/raw"; mkdir -p "$raw"
cat > "$raw/alarms.json" <<'J'
[{"name":"a","actions":["arn:aws:sns:r:1:empty"]},{"name":"b","actions":["arn:aws:sns:r:1:ok","arn:aws:autoscaling:r:1:p"]},{"name":"c","actions":["arn:aws:sns:other:2:far"]},{"name":"d","actions":["arn:aws:sns:r:1:denied"]}]
J
shells="sh"; command -v zsh >/dev/null 2>&1 && shells="sh zsh"
for sh_ in $shells; do
  out="$(RAW_DIR="$raw" "$sh_" -c 'set -eu; . "$1"; . "$2"; . "$3"' "$sh_" "$tmp/stub.sh" "$tmp/read.sh" "$tmp/after.sh" 2>/dev/null)" || { echo "FAIL: $sh_ read step aborted"; exit 1; }
  [ "$out" = AFTER ] || { echo "FAIL: $sh_ inventory did not continue: $out"; exit 1; }
  got="$(SCOUTFLO_AUDIT_DIR="$tmp/audits" "$sh_" -c 'set -eu; . "$1"' "$sh_" "$tmp/check.sh")"
  echo "$got" | grep -qx 'arn:aws:sns:r:1:empty: no subscriptions' || { echo "FAIL: $sh_ empty topic not reported: $got"; exit 1; }
  echo "$got" | grep -q 'far: not in this account/region' || { echo "FAIL: $sh_ unlisted topic not marked: $got"; exit 1; }
  echo "$got" | grep -qx 'arn:aws:sns:r:1:denied: subscription read failed; subscriptions not read' || { echo "FAIL: $sh_ denied topic: $got"; exit 1; }
  ! echo "$got" | grep -q ':ok' || { echo "FAIL: $sh_ subscribed topic reported"; exit 1; }
  # A denied topic list: stale results removed, later inventory still runs, AWS-011 says blocked.
  out="$(FAIL_LIST=1 RAW_DIR="$raw" "$sh_" -c 'set -eu; . "$1"; . "$2"; . "$3"' "$sh_" "$tmp/stub.sh" "$tmp/read.sh" "$tmp/after.sh" 2>/dev/null)" || { echo "FAIL: $sh_ list failure aborted"; exit 1; }
  [ "$out" = AFTER ] && [ ! -e "$raw/sns-subscriptions.json" ] || { echo "FAIL: $sh_ list failure left results or stopped"; exit 1; }
  got="$(SCOUTFLO_AUDIT_DIR="$tmp/audits" "$sh_" -c 'set -eu; . "$1"' "$sh_" "$tmp/check.sh")"
  echo "$got" | grep -qx 'AWS-011 blocked: alarm or SNS reads unavailable' || { echo "FAIL: $sh_ blocked not stated: $got"; exit 1; }
done
echo "PASS: AWS-011 reports empty topics, marks failed reads, and keeps inventory running ($shells)"
