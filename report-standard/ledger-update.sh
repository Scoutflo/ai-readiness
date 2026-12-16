#!/bin/sh
# ledger-update.sh — keep the audit-cost savings ledger (schema scoutflo-cost-ledger/v1,
# see report-standard/savings-ledger.md): what each recommendation promised, what was
# done, what a live read confirmed and what the bill shows since.
#
#   ledger-update.sh sync <run_dir> <ledger_file>
#       Adds the run's counted rows (savings_range set, no double_count_of) that carry
#       resource_ids. New key: a proposed entry. Known key: last_seen_run moves to this
#       run, and a range that differs from the latest figure adds a revised event
#       (promised never changes). Writes <run_dir>/ledger-worklist.json and
#       <run_dir>/sheets/ledger.csv. Never deletes an entry or an event.
#   ledger-update.sh event <ledger_file> <key> <type> [--on DATE] [--run DATE] [--by TEXT]
#                          [--live TEXT] [--note TEXT] [--successor KEY]
#       Appends one event: accepted, applied, verified, rejected, reverted, superseded or gone.
#   ledger-update.sh realise <ledger_file> <key> <monthly_usd> <method> <from YYYY-MM> <to YYYY-MM>
#                            [--note TEXT] [--run DATE] [--on DATE]
#       Records what the bill shows for a verified entry. method: resource-line (measured),
#       usage-type (attributed) or rate-times-hours (estimated).
#
# The ledger file is the caller's: by default
# ${SCOUTFLO_LEDGER_FILE:-${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}/cost/<label>/savings-ledger.json} (cost/savings-ledger.json with no target label).
# Every write is built in a temp file beside the target, checked with check-ledger.sh
# against the previous ledger, then moved into place. Local files only: no cloud call.
# Exit 0 = written, 2 = refused (LEDGER-REFUSED: ...), 1 = usage.
set -eu

SELF_DIR=$(cd "$(dirname "$0")" && pwd)
CHECK="$SELF_DIR/check-ledger.sh"
usage() { sed -n '2,23p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 1; }
refuse() { echo "LEDGER-REFUSED: $1"; exit 2; }
command -v jq >/dev/null || { echo "LEDGER-REFUSED: jq not installed"; exit 2; }

TMPS=""; LOCK=""
cleanup() { for t in $TMPS; do rm -rf "$t"; done; [ -z "$LOCK" ] || rm -rf "$LOCK"; LOCK=""; }
trap cleanup EXIT
trap 'cleanup; exit 1' HUP INT TERM
# Sets TMP to a new temp file beside $1 (same directory, so mv is atomic); removed on exit.
tmp_beside() { TMP=$(mktemp "$(dirname "$1")/.ledger-tmp.XXXXXX") || refuse "cannot write beside $1"; TMPS="$TMPS $TMP"; }

# One writer at a time: read, check and move happen under a lock directory beside the
# ledger (mkdir is atomic). A lock older than LOCK_STALE seconds is left over from a
# killed run; it is removed with a message. The lock is always removed on exit.
LOCK_STALE=600
take_lock() {
  _l="$1.lock"
  if ! mkdir "$_l" 2>/dev/null; then
    _since=$(cat "$_l/since" 2>/dev/null || echo "")
    _now=$(date -u +%s)
    if [ -n "$_since" ] && [ $((_now - _since)) -gt "$LOCK_STALE" ]; then
      echo "LEDGER-WARN: removing a stale lock $_l (held $((_now - _since))s, more than ${LOCK_STALE}s; its run did not finish)" >&2
      rm -rf "$_l"
      mkdir "$_l" 2>/dev/null || refuse "ledger busy: another update took $_l just now; try again"
    else
      refuse "ledger busy: another update holds $_l; try again when it finishes (a lock left by a killed run clears after ${LOCK_STALE}s)"
    fi
  fi
  LOCK=$_l
  date -u +%s > "$_l/since"
}

NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
TODAY=$(date -u +%Y-%m-%d)
is_date()  { printf '%s' "$1" | grep -Eq '^[0-9]{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])$'; }
is_month() { printf '%s' "$1" | grep -Eq '^[0-9]{4}-(0[1-9]|1[0-2])$'; }

# The totals are arithmetic on the entries; recomputed on every write, never typed.
TOTALS='def r2: (. * 100 | round) / 100;
  def totals: . as $e
  | { promised_open_realistic: ([$e[] | select(.status | IN("proposed","accepted","applied","verified")) | .promised.realistic] | add // 0 | r2),
      realised_measured:   ([$e[] | select(.status == "realised" and .realised.confidence == "measured")   | .realised.monthly_usd] | add // 0 | r2),
      realised_attributed: ([$e[] | select(.status == "realised" and .realised.confidence == "attributed") | .realised.monthly_usd] | add // 0 | r2),
      realised_estimated:  ([$e[] | select(.status == "realised" and .realised.confidence == "estimated")  | .realised.monthly_usd] | add // 0 | r2),
      counts: (reduce ("proposed","accepted","applied","verified","realised","rejected","reverted","superseded","gone") as $s
               ({}; .[$s] = ([$e[] | select(.status == $s)] | length))) };'

# Move a checked temp ledger into place. $1 temp, $2 ledger, $3 optional findings.json.
commit_ledger() {
  if [ -f "$2" ]; then set -- "$1" "$2" "${3:-}" --previous "$2"; else set -- "$1" "$2" "${3:-}"; fi
  _tmp=$1; _dst=$2; _fnd=$3; shift 3
  if [ -n "$_fnd" ]; then _out=$(sh "$CHECK" "$_tmp" "$@" --findings "$_fnd" 2>&1) || { printf '%s\n' "$_out" | grep -v '^LEDGER-DRIFT' >&2; refuse "the new ledger would fail check-ledger.sh; nothing written"; }
  else _out=$(sh "$CHECK" "$_tmp" "$@" 2>&1) || { printf '%s\n' "$_out" | grep -v '^LEDGER-DRIFT' >&2; refuse "the new ledger would fail check-ledger.sh; nothing written"; }
  fi
  mv "$_tmp" "$_dst"
}

load_ledger() {
  [ -f "$1" ] || refuse "no ledger at $1 (run sync first)"
  jq -e '.schema == "scoutflo-cost-ledger/v1"' "$1" >/dev/null 2>&1 || refuse "$1 is not a scoutflo-cost-ledger/v1 file"
}

# ---------------------------------------------------------------- sync
cmd_sync() {
  [ $# -eq 2 ] || usage
  RUN=$1; LEDGER=$2
  F="$RUN/findings.json"
  [ -f "$F" ] || refuse "no findings.json in $RUN"
  jq -e '.schema == "scoutflo-cost/v1"' "$F" >/dev/null 2>&1 || refuse "$F is not a scoutflo-cost/v1 findings file"
  RD=$(jq -r '.run_date // ""' "$F")
  is_date "$RD" || refuse "findings.json run_date '$RD' is not YYYY-MM-DD"
  BAD=$(jq -r '.findings[] | select(((.savings_range // null) != null and (.double_count_of // null) == null) or ((.intent // {}).applied == true))
        | select((.resource_ids // null) != null)
        | select((.resource_ids | type) != "array" or any(.resource_ids[]; (type != "string") or test("^$|[\\s,|]")))
        | .id' "$F")
  [ -z "$BAD" ] || refuse "resource_ids must be non-empty strings with no whitespace, comma or bar: $(echo $BAD)"
  DUP=$(jq -r '[.findings[] | select((.savings_range // null) != null and (.double_count_of // null) == null and ((.resource_ids // []) | length) > 0)
        | .id + "|" + (.resource_ids | sort | join(","))] | group_by(.)[] | select(length > 1) | .[0]' "$F")
  [ -z "$DUP" ] || refuse "the run lists the same key twice: $(echo $DUP)"
  NONUSD=$(jq -r '.findings[] | select((.savings_range // null) != null and (.double_count_of // null) == null and ((.savings_range.currency // "USD") != "USD")) | .id' "$F")
  [ -z "$NONUSD" ] || refuse "the ledger is in USD; these rows are not: $(echo $NONUSD)"

  mkdir -p "$(dirname "$LEDGER")" || refuse "cannot create $(dirname "$LEDGER")"
  take_lock "$LEDGER"
  tmp_beside "$LEDGER"; OLD=$TMP
  if [ -f "$LEDGER" ]; then
    load_ledger "$LEDGER"
    cp "$LEDGER" "$OLD"
    LT=$(jq -r '.target' "$OLD"); FT=$(jq -r '.target' "$F")
    [ "$LT" = "$FT" ] || refuse "ledger target '$LT' is not this run's target '$FT'; use one ledger file per target (check SCOUTFLO_LEDGER_FILE, which must point at this target's own ledger)"
    LR=$(jq -r '.updated_by_run // ""' "$OLD")
    if [ -n "$LR" ] && [ "$RD" \< "$LR" ]; then refuse "run $RD is older than the ledger's last run $LR; sync runs in date order"; fi
  else
    jq -n --slurpfile f "$F" '{schema: "scoutflo-cost-ledger/v1", target: $f[0].target, currency: "USD",
      updated_at: null, updated_by_run: null, entries: [], totals: null}' > "$OLD"
  fi

  jq -r '.findings[] | select((.savings_range // null) != null and (.double_count_of // null) == null and ((.resource_ids // []) | length) == 0)
         | "LEDGER-SKIP \(.id): no resource_ids"' "$F"
  jq -r '.findings[] | select((.intent // {}).applied == true and ((.resource_ids // []) | length) == 0)
         | "LEDGER-SKIP \(.id): declared intent with no resource_ids; not matched to the ledger"' "$F"

  tmp_beside "$LEDGER"; NEW=$TMP
  jq --slurpfile f "$F" --arg rd "$RD" --arg now "$NOW" "$TOTALS"'
    def rng: {low, realistic, stretch};
    def current: ([.events[] | select(.type == "revised") | .range] | last) // (.promised | rng);
    def later($e): [$rd, ($e.events | last | .on)] | max;
    # A declared intent in force (business context: standby, dr, ...) is not a saving.
    # An open entry on the same key is rejected by business-context; an applied, verified
    # or realised one is left alone (the worklist asks for a check).
    [$f[0].findings[] | select((.intent // {}).applied == true and ((.resource_ids // []) | length) > 0)] as $declared
    | reduce $declared[] as $r (.;
        ($r.id + "|" + ($r.resource_ids | sort | join(","))) as $k
        | ([.entries[].key] | index($k)) as $i
        | if $i == null then .
          else
            .entries[$i] |= (
              .last_seen_run = $rd
              | if .status | IN("proposed", "accepted") then
                  .events += [{on: later(.), run: $rd, type: "rejected", by: "business-context", live: null,
                               note: "declared \($r.intent.reason // "intent") by \($r.intent.owner // "no owner recorded") until \($r.intent.review_by // "no end date")"}]
                  | .status = "rejected"
                else . end)
          end)
    | [$f[0].findings[] | select((.savings_range // null) != null and (.double_count_of // null) == null and ((.resource_ids // []) | length) > 0)] as $rows
    | reduce $rows[] as $r (.;
        ($r.id + "|" + ($r.resource_ids | sort | join(","))) as $k
        | ($r.savings_range | rng) as $range
        | ([.entries[].key] | index($k)) as $i
        | if $i == null then
            .entries += [{key: $k, finding_id: $r.id, resource_ids: ($r.resource_ids | sort),
              title: ($r.title // $r.id), provider: ($r.provider // null),
              proposed_on: $rd, last_seen_run: $rd,
              promised: ($range + {rule: ($r.savings_range.rule // null), figure_label: ($r.figure_label // null)}),
              timing: ($r.timing // null), owner: (($r.decision // {}).owner // null),
              status: "proposed",
              events: [{on: $rd, run: $rd, type: "proposed", by: null, live: null, note: null}],
              realised: null}]
          else
            .entries[$i] |= (
              .last_seen_run = $rd
              # Counted again after business-context rejected it (the declaration ended): it reopens.
              # An owner'"'"'s own rejection stays.
              | if .status == "rejected" and (.events | last | .type == "rejected" and .by == "business-context") then
                  .events += [{on: later(.), run: $rd, type: "reopened", by: null, live: null,
                               note: "counted again in run \($rd): the declared intent no longer applies"}]
                  | .status = "proposed"
                else . end
              | if current != $range then
                  .events += [{on: ([$rd, (.events | last | .on)] | max), run: $rd, type: "revised", by: null, live: null,
                               note: "range changed in run \($rd)", range: $range}]
                else . end)
          end)
    | .updated_at = $now | .updated_by_run = $rd
    | .totals = (.entries | totals)' "$OLD" > "$NEW" || refuse "could not build the ledger"
  commit_ledger "$NEW" "$LEDGER" "$F"

  tmp_beside "$RUN/ledger-worklist.json"; WL=$TMP
  jq --arg rd "$RD" --slurpfile f "$F" '
    ([$f[0].findings[] | select((.intent // {}).applied == true and ((.resource_ids // []) | length) > 0)
      | {key: (.id + "|" + (.resource_ids | sort | join(","))), value: true}] | from_entries) as $declared
    | {run: $rd, items: [.entries[]
      | if $declared[.key] and (.status | IN("applied","verified","realised")) then {key, status, why: "declared intent on an applied/verified item: check"}
        elif .last_seen_run != $rd and (.status | IN("proposed","accepted","applied")) then {key, status, why: "not in this run: check live"}
        elif .status == "applied" then {key, status, why: "applied, not verified"}
        elif .last_seen_run == $rd and (.status | IN("verified","realised"))
             and $rd > ([.events[] | select(.type == "verified") | .on] | last // $rd)
          then {key, status, why: "listed again after verified: check live for a revert"}
        else empty end]}' "$LEDGER" > "$WL"
  mv "$WL" "$RUN/ledger-worklist.json"

  mkdir -p "$RUN/sheets"
  tmp_beside "$RUN/sheets/ledger.csv"; CSV=$TMP
  jq -r '
    # A spreadsheet must never read a cell as a formula.
    def cell: if type == "string" and (test("^[\\t\\r]") or test("^\\s*[=+\\-@\uff1d\uff0b\uff0d\uff20]")) then "\u0027" + . else . end;
    def row: map(if . == null then "" else cell end) | @csv;
    (["Recommendation","Finding","Resources","Proposed","Promised realistic $/month","Status","Verified on","Realised $/month","How measured"] | row),
    (.entries | sort_by(.proposed_on, .key)[]
      | [.title, .finding_id, (.resource_ids | join(" ")), .proposed_on, .promised.realistic, .status,
         ([.events[] | select(.type == "verified") | .on] | last),
         (if .status == "realised" then .realised.monthly_usd else null end),
         (if .status == "realised" then "\(.realised.method), \(.realised.confidence), \(.realised.measured_from) to \(.realised.measured_to)" else null end)] | row),
    ([""] | row),
    (["Promised (realistic) $/month, entries still open", null, null, null, .totals.promised_open_realistic] | row),
    (["Realised $/month to date, measured", null, null, null, null, null, null, .totals.realised_measured] | row),
    (["Realised $/month to date, attributed", null, null, null, null, null, null, .totals.realised_attributed] | row),
    (["Realised $/month to date, estimated", null, null, null, null, null, null, .totals.realised_estimated] | row),
    (["The bill change is not the sum of realised savings: growth, new workloads and price changes move the bill too."] | row)
  ' "$LEDGER" > "$CSV"
  mv "$CSV" "$RUN/sheets/ledger.csv"

  N=$(jq '.entries | length' "$LEDGER")
  A=$(jq -n --slurpfile o "$OLD" --slurpfile n "$LEDGER" '($n[0].entries | length) - ($o[0].entries | length)')
  R=$(jq -n --slurpfile o "$OLD" --slurpfile n "$LEDGER" '[$n[0].entries[].events[] | select(.type == "revised")] | length as $a
        | [$o[0].entries[].events[] | select(.type == "revised")] | $a - length')
  W=$(jq '.items | length' "$RUN/ledger-worklist.json")
  jq -r --slurpfile o "$OLD" '([$o[0].entries[] | {key: .key, value: (.events | length)}] | from_entries) as $before
    | .entries[] | .key as $k | .events[($before[$k] // 0):][] | select(.type == "rejected" or .type == "reopened")
    | if .type == "rejected" then "LEDGER-INTENT \($k): rejected (\(.note))" else "LEDGER-REOPENED \($k): \(.note)" end' "$LEDGER"
  echo "LEDGER-SYNC: $N entries ($A new, $R revised), $W on the worklist"
}

# ---------------------------------------------------------------- event
cmd_event() {
  [ $# -ge 3 ] || usage
  LEDGER=$1; KEY=$2; TYPE=$3; shift 3
  ON=$TODAY; RUNV=""; BY=""; LIVE=""; NOTE=""; SUCC=""
  while [ $# -gt 0 ]; do
    [ $# -ge 2 ] || usage
    case "$1" in
      --on) ON=$2 ;; --run) RUNV=$2 ;; --by) BY=$2 ;; --live) LIVE=$2 ;; --note) NOTE=$2 ;; --successor) SUCC=$2 ;;
      *) usage ;;
    esac
    shift 2
  done
  [ -n "$RUNV" ] || RUNV=$ON
  load_ledger "$LEDGER"
  take_lock "$LEDGER"
  case "$TYPE" in
    accepted|applied|verified|rejected|reverted|superseded|gone) ;;
    realised) refuse "record a realised figure with: ledger-update.sh realise <ledger> <key> <monthly_usd> <method> <from> <to>" ;;
    proposed|revised|reopened) refuse "$TYPE events come from a run; use ledger-update.sh sync" ;;
    *) refuse "unknown event type '$TYPE'" ;;
  esac
  is_date "$ON" || refuse "--on '$ON' is not YYYY-MM-DD"
  is_date "$RUNV" || refuse "--run '$RUNV' is not YYYY-MM-DD"
  jq -e --arg k "$KEY" 'any(.entries[]; .key == $k)' "$LEDGER" >/dev/null || refuse "unknown key '$KEY'"
  STATUS=$(jq -r --arg k "$KEY" '.entries[] | select(.key == $k) | .status' "$LEDGER")
  LAST=$(jq -r --arg k "$KEY" '.entries[] | select(.key == $k) | .events | last | .on' "$LEDGER")
  if [ "$ON" \< "$LAST" ]; then refuse "event on $ON is before this entry's last event ($LAST); record it with today's date and the real date in --note"; fi
  if [ "$TYPE" = verified ] && [ -z "$LIVE" ]; then refuse "verified needs --live: what the live read showed"; fi
  if [ "$TYPE" = verified ]; then case "$STATUS" in proposed|accepted|applied) ;; *) refuse "cannot verify an entry that is $STATUS" ;; esac; fi
  if [ "$TYPE" = reverted ] && [ -z "$LIVE" ]; then refuse "reverted needs --live: what the live read showed"; fi
  if [ "$TYPE" = reverted ]; then case "$STATUS" in verified|realised) ;; *) refuse "only a verified or realised entry can be reverted; this one is $STATUS" ;; esac; fi
  # Status moves only forward (see savings-ledger.md, "Status moves").
  case "$TYPE:$STATUS" in
    accepted:proposed|applied:proposed|applied:accepted|applied:reverted|verified:proposed|verified:accepted|verified:applied) ;;
    rejected:proposed|rejected:accepted|rejected:applied) ;;
    superseded:proposed|superseded:accepted|superseded:applied|superseded:verified) ;;
    gone:proposed|gone:accepted|gone:applied|gone:verified|reverted:verified|reverted:realised) ;;
    *) refuse "cannot move $KEY from $STATUS to $TYPE; status moves only forward" ;;
  esac
  if [ "$TYPE" = superseded ] && [ -z "$SUCC" ]; then refuse "superseded needs --successor <key>"; fi
  if [ "$TYPE" != superseded ] && [ -n "$SUCC" ]; then refuse "--successor applies only to superseded"; fi
  if [ -n "$SUCC" ]; then
    [ "$SUCC" != "$KEY" ] || refuse "an entry cannot supersede itself"
    jq -e --arg k "$SUCC" 'any(.entries[]; .key == $k)' "$LEDGER" >/dev/null || refuse "unknown successor key '$SUCC'"
  fi
  tmp_beside "$LEDGER"; NEW=$TMP
  jq --arg k "$KEY" --arg t "$TYPE" --arg on "$ON" --arg run "$RUNV" --arg by "$BY" --arg live "$LIVE" --arg note "$NOTE" \
     --arg succ "$SUCC" --arg now "$NOW" "$TOTALS"'
    def nn: if . == "" then null else . end;
    (.entries[] | select(.key == $k)) |= (
      .events += [{on: $on, run: $run, type: $t, by: ($by | nn), live: ($live | nn), note: ($note | nn)}
                  + (if $t == "superseded" then {successor: $succ} else {} end)]
      | .status = $t)
    | .updated_at = $now
    | .totals = (.entries | totals)' "$LEDGER" > "$NEW" || refuse "could not build the ledger"
  commit_ledger "$NEW" "$LEDGER"
  echo "LEDGER-EVENT: $KEY $STATUS -> $TYPE on $ON"
}

# ---------------------------------------------------------------- realise
cmd_realise() {
  [ $# -ge 6 ] || usage
  LEDGER=$1; KEY=$2; USD=$3; METHOD=$4; FROM=$5; TO=$6; shift 6
  ON=$TODAY; RUNV=""; NOTE=""
  while [ $# -gt 0 ]; do
    [ $# -ge 2 ] || usage
    case "$1" in --on) ON=$2 ;; --run) RUNV=$2 ;; --note) NOTE=$2 ;; *) usage ;; esac
    shift 2
  done
  [ -n "$RUNV" ] || RUNV=$ON
  load_ledger "$LEDGER"
  take_lock "$LEDGER"
  printf '%s' "$USD" | grep -Eq '^-?[0-9]+(\.[0-9]+)?$' || refuse "monthly_usd '$USD' is not a number"
  case "$METHOD" in
    resource-line) CONF=measured ;; usage-type) CONF=attributed ;; rate-times-hours) CONF=estimated ;;
    *) refuse "method must be resource-line, usage-type or rate-times-hours" ;;
  esac
  is_month "$FROM" || refuse "from '$FROM' is not YYYY-MM"
  is_month "$TO" || refuse "to '$TO' is not YYYY-MM"
  if [ "$TO" \< "$FROM" ]; then refuse "to $TO is before from $FROM"; fi
  is_date "$ON" || refuse "--on '$ON' is not YYYY-MM-DD"
  is_date "$RUNV" || refuse "--run '$RUNV' is not YYYY-MM-DD"
  jq -e --arg k "$KEY" 'any(.entries[]; .key == $k)' "$LEDGER" >/dev/null || refuse "unknown key '$KEY'"
  STATUS=$(jq -r --arg k "$KEY" '.entries[] | select(.key == $k) | .status' "$LEDGER")
  case "$STATUS" in verified|realised) ;; *) refuse "no live read, no realised saving: $KEY is $STATUS, not verified" ;; esac
  VMON=$(jq -r --arg k "$KEY" '.entries[] | select(.key == $k) | [.events[] | select(.type == "verified") | .on] | last | .[0:7]' "$LEDGER")
  if [ ! "$FROM" \> "$VMON" ]; then refuse "measured_from $FROM must be after the month of the verification ($VMON): measure only full months after the change"; fi
  CURMON=$(printf '%s' "$ON" | cut -c1-7)
  if [ ! "$TO" \< "$CURMON" ]; then refuse "measured_to $TO is not a finished month (the realise date $ON is in $CURMON)"; fi
  LAST=$(jq -r --arg k "$KEY" '.entries[] | select(.key == $k) | .events | last | .on' "$LEDGER")
  if [ "$ON" \< "$LAST" ]; then refuse "realise on $ON is before this entry's last event ($LAST)"; fi
  tmp_beside "$LEDGER"; NEW=$TMP
  jq --arg k "$KEY" --argjson usd "$USD" --arg m "$METHOD" --arg c "$CONF" --arg from "$FROM" --arg to "$TO" \
     --arg on "$ON" --arg run "$RUNV" --arg note "$NOTE" --arg now "$NOW" "$TOTALS"'
    (if $note == "" then null else $note end) as $n
    | (.entries[] | select(.key == $k)) |= (
        .events += [{on: $on, run: $run, type: "realised", by: null, live: null,
                     note: ($n // "\($usd) USD/month by \($m), \($from) to \($to)")}]
        | .status = "realised"
        | .realised = {monthly_usd: $usd, method: $m, confidence: $c, measured_from: $from, measured_to: $to, note: $n})
    | .updated_at = $now
    | .totals = (.entries | totals)' "$LEDGER" > "$NEW" || refuse "could not build the ledger"
  commit_ledger "$NEW" "$LEDGER"
  echo "LEDGER-REALISED: $KEY $USD USD/month ($METHOD, $CONF, $FROM to $TO)"
}

[ $# -ge 1 ] || usage
SUB=$1; shift
case "$SUB" in
  sync) cmd_sync "$@" ;;
  event) cmd_event "$@" ;;
  realise|realize) cmd_realise "$@" ;;
  -h|--help|help) usage ;;
  *) usage ;;
esac
