#!/bin/sh
# cost-preflight.sh review regressions on a stub AWS: a bucket name never reaches the CSV or
# the --tsv output, even when an S3 read errors and the hint shows the command to re-run;
# and re-running one target whose label has a backslash replaces its rows instead of adding.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
fail() { echo "FAIL: $1"; exit 1; }
mkdir -p "$W/bin" "$W/home" "$W/run"
cat > "$W/bin/aws" <<'STUB'
#!/bin/sh
case " $* " in
  *' get-caller-identity '*) echo '{"Account":"SENTINEL-ACCOUNT","Arn":"arn:fixture"}' ;;
  *' list-buckets '*) echo '{"Buckets":[{"Name":"secret-bucket-name"}]}' ;;
  *' get-bucket-location '*) echo "An error occurred (AccessDenied) when calling the GetBucketLocation operation" >&2; exit 254 ;;
  *' list-object-versions '*|*' list-multipart-uploads '*)
    echo "An error occurred (PermanentRedirect) when calling the operation: the bucket secret-bucket-name is elsewhere" >&2; exit 254 ;;
  *' get-enrollment-status '*) echo '{"status":"Active"}' ;;
  *' list-enrollment-statuses '*) echo '{"items":[{"status":"Active"}]}' ;;
  *) echo '{}' ;;
esac
STUB
chmod +x "$W/bin/aws"
printf 'aws:\n  - label: a\\tb\n    profile: SENTINEL-PROFILE\n    region: REGION-ONE\n' > "$W/cfg.yaml"
run() { (cd "$W" && HOME="$W/home" PATH="$W/bin:$PATH" CLAUDE_PLUGIN_ROOT="$ROOT" SCOUTFLO_CONFIG="$W/cfg.yaml" SCOUTFLO_TARGET='a\tb' sh "$ROOT/report-standard/cost-preflight.sh" "$@" 2>&1); }
OUT=$(run --out "$W/run") || true
grep -q "s3-versions" "$W/run/sheets/read-preflight.csv" || fail "no s3 row written: $OUT"
grep -q "secret-bucket-name" "$W/run/sheets/read-preflight.csv" && fail "bucket name leaked into the CSV"
printf '%s' "$OUT" | grep -q "secret-bucket-name" && fail "bucket name leaked into the matrix"
TSV=$(run --tsv) || true
printf '%s' "$TSV" | grep -q "secret-bucket-name" && fail "bucket name leaked into --tsv output"
grep -q -- "--bucket <bucket>" "$W/run/sheets/read-preflight.csv" || fail "hint lost the redacted command"
N1=$(wc -l < "$W/run/sheets/read-preflight.csv")
run --out "$W/run" >/dev/null || true
N2=$(wc -l < "$W/run/sheets/read-preflight.csv")
[ "$N1" -eq "$N2" ] || fail "re-running the same target added rows ($N1 -> $N2)"
echo "PASS: preflight never shows a bucket name, and a re-run replaces its own rows"
