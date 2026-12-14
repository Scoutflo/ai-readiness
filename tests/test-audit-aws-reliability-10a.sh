#!/bin/sh
# audit-aws AWS-066..074 (section 10A): each block runs in a fresh shell against stand-in
# CLIs. A failed read must say "blocked" (never print nothing), an empty account must say
# "not-in-scope" or report a count, and every call must carry an explicit --region.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
fail() { echo "FAIL: $1"; exit 1; }
mkdir -p "$W/ok" "$W/bad" "$W/blk"
cat > "$W/ok/aws" <<'S'
#!/bin/sh
echo "aws $*" >> "$LOG"
case "$*" in *get-caller-identity*) echo SENTINEL-ACCOUNT ;; *) echo '{}' ;; esac
S
printf '#!/bin/sh\necho "aws $*" >> "$LOG"\nexit 254\n' > "$W/bad/aws"
chmod +x "$W/ok/aws" "$W/bad/aws"
awk '/^### 10A/{p=1} /^## 11\./{p=0} p' "$ROOT/skills/audit-aws/references/aws-checks.md" \
  | awk -v o="$W/blk/b" '/^```bash$/{n++; inb=1; next} inb && /^```$/{inb=0; next} inb{print > (o "." n ".sh")}'
n=$(ls "$W/blk" | wc -l | tr -d ' ')
[ "$n" -ge 8 ] || fail "expected at least 8 section-10A blocks, found $n"
JQDIR=$(dirname "$(command -v jq)")
for b in "$W/blk"/*.sh; do
  out=$(env -i HOME="$W" PATH="$W/bad:$JQDIR:/usr/bin:/bin" LOG="$W/log" sh "$b" 2>&1) || fail "$(basename "$b") exited non-zero on a denied read"
  printf '%s' "$out" | grep -q 'blocked' || fail "$(basename "$b") denied read did not say blocked: $out"
  out=$(env -i HOME="$W" PATH="$W/ok:$JQDIR:/usr/bin:/bin" LOG="$W/log" sh "$b" 2>&1) || fail "$(basename "$b") failed on an empty account"
  [ -n "$out" ] || fail "$(basename "$b") printed nothing on an empty account"
done
if grep -v -- '--region' "$W/log" | grep -q .; then fail "an AWS call had no explicit --region"; fi
grep -q -- '--region us-east-1 budgets' "$W/log" || fail "budgets read not sent to us-east-1"
echo "PASS: audit-aws section 10A blocks fail closed and bind the region"
