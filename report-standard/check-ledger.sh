#!/bin/sh
# check-ledger.sh — validate an audit-cost savings ledger (schema scoutflo-cost-ledger/v1,
# see report-standard/savings-ledger.md). The ledger is the customer's record of
# promised against realised savings, so this gate keeps it honest:
#   - every entry's key is its finding id plus its sorted resource ids, once;
#   - status is the last status event, events never go back in time, and a
#     verified event says what the live read showed;
#   - no live read, no realised saving: a realised figure needs a verified event
#     before it, and its confidence follows from its method;
#   - totals are arithmetic on the entries, never typed;
#   - with --previous: nothing was removed or rewritten (append-only events,
#     frozen promised figure);
#   - with --findings: every counted row of that run with resource_ids is in the
#     ledger and was seen in that run.
#
# Usage: report-standard/check-ledger.sh <ledger_file> [--previous <older ledger>] [--findings <findings.json>]
# Exit 0 = valid (LEDGER-OK). Exit 1 = violation (LEDGER-FAIL lines, then LEDGER-DRIFT).
set -eu

L="${1:?usage: check-ledger.sh <ledger_file> [--previous <older ledger>] [--findings <findings.json>]}"; shift
P=""; FN=""
while [ $# -gt 0 ]; do
  [ $# -ge 2 ] || { echo "LEDGER-FAIL: $1 needs a file"; exit 1; }
  case "$1" in
    --previous) P=$2 ;;
    --findings) FN=$2 ;;
    *) echo "LEDGER-FAIL: unknown option $1"; exit 1 ;;
  esac
  shift 2
done
command -v jq >/dev/null || { echo "LEDGER-FAIL: jq not installed"; exit 1; }
for f in "$L" ${P:+"$P"} ${FN:+"$FN"}; do
  [ -f "$f" ] || { echo "LEDGER-FAIL: no such file: $f"; exit 1; }
  jq empty "$f" 2>/dev/null || { echo "LEDGER-FAIL: $f is not valid JSON"; exit 1; }
done
NULLF=$(mktemp); trap 'rm -f "$NULLF"' EXIT
echo null > "$NULLF"

ERRS=$(jq -r --slurpfile prev "${P:-$NULLF}" --slurpfile fnd "${FN:-$NULLF}" '
  def text: type == "string" and test("\\S");
  def num: type == "number" and isfinite;
  def day: type == "string" and test("^[0-9]{4}-(0[1-9]|1[0-2])-(0[1-9]|[12][0-9]|3[01])$");
  def month: type == "string" and test("^[0-9]{4}-(0[1-9]|1[0-2])$");
  def textnull: . == null or type == "string";
  def near($a; $b): ($a | num) and (($a - $b) | fabs) <= 0.01;
  def r2: (. * 100 | round) / 100;
  def statuses: ["proposed","accepted","applied","verified","realised","rejected","reverted","superseded","gone"];
  # Status moves only forward; reverted may be re-applied. Superseded and gone end an entry; rejected
  # reopens (as proposed) only through sync, when a run counts it again after a declared intent ended.
  def moves: {proposed: ["accepted","applied","verified","rejected","superseded","gone"],
              accepted: ["applied","verified","rejected","superseded","gone"],
              applied: ["verified","rejected","superseded","gone"],
              verified: ["realised","superseded","gone","reverted"],
              realised: ["realised","reverted"], reverted: ["applied"],
              rejected: ["reopened"], superseded: [], gone: []}
    | .reopened = .proposed;
  # The status a status event leaves: its type, except reopened, which reopens as proposed.
  def st: if . == "reopened" then "proposed" else . end;
  def conf: {"resource-line": "measured", "usage-type": "attributed", "rate-times-hours": "estimated"};
  . as $l
  | ([.entries[]?.key] ) as $keys
  | [ (if .schema != "scoutflo-cost-ledger/v1" then "schema must be scoutflo-cost-ledger/v1" else empty end),
      (if (.target | text) | not then "target names the cost target" else empty end),
      (if .currency != "USD" then "currency must be USD" else empty end),
      (if (.updated_at | text) | not then "updated_at records when the ledger was written" else empty end),
      (if (.updated_by_run | day) | not then "updated_by_run is the run_date of the last sync" else empty end),
      (if (.entries | type) != "array" then "entries must be an array" else empty end),
      ( $keys | group_by(.)[] | select(length > 1) | "key \(.[0]) appears \(length) times; one recommendation on one resource set is one entry" ),
      ( .entries[]? | . as $e | "entry \(.key // "?")" as $w
        | [.events[]? | select(.type != "revised")] as $se
        | (if (.finding_id | text) | not then "\($w): finding_id is required" else empty end),
          (if (.resource_ids | type) != "array" or (.resource_ids | length) == 0 or any(.resource_ids[]; (type != "string") or test("^$|[\\s,|]"))
           then "\($w): resource_ids is a non-empty list of provider ids with no whitespace, comma or bar" else empty end),
          (if (.resource_ids | type) == "array" and .key != (.finding_id + "|" + (.resource_ids | sort | join(","))) then "\($w): key must be finding_id|sorted resource_ids" else empty end),
          (if (.resource_ids | type) == "array" and .resource_ids != (.resource_ids | sort) then "\($w): resource_ids are stored sorted" else empty end),
          (if (.title | text) | not then "\($w): title is required" else empty end),
          (if (.proposed_on | day) | not then "\($w): proposed_on is a YYYY-MM-DD run date" else empty end),
          (if (.last_seen_run == null or (.last_seen_run | day)) | not then "\($w): last_seen_run is a run date or null" else empty end),
          (if ((.promised.low | num) and (.promised.realistic | num) and (.promised.stretch | num)) | not then "\($w): promised needs low, realistic and stretch" else empty end),
          (if ((.timing | textnull) and (.owner | textnull)) | not then "\($w): timing and owner are text or null" else empty end),
          (if (.status | IN(statuses[])) | not then "\($w): status \(.status) is not one of \(statuses | join(", "))" else empty end),
          (if (.events | type) != "array" or (.events | length) == 0 then "\($w): events must hold at least the proposed event" else empty end),
          (if (.events[0].type // "") != "proposed" or .events[0].on != .proposed_on then "\($w): the first event is proposed, on proposed_on" else empty end),
          ( .events[]? | "\($w) event \(.type // "?") on \(.on // "?")" as $v
            | (if ((.on | day) and (.run | day)) | not then "\($v): on and run are YYYY-MM-DD" else empty end),
              (if (.type | IN(statuses[], "revised", "reopened")) | not then "\($v): unknown event type" else empty end),
              (if ((.by | textnull) and (.live | textnull) and (.note | textnull)) | not then "\($v): by, live and note are text or null" else empty end),
              (if .type == "verified" and ((.live | text) | not) then "\($v): a verified event says what the live read showed (live)" else empty end),
              (if .type == "reverted" and ((.live | text) | not) then "\($v): a reverted event says what the live read showed (live)" else empty end),
              (if .type == "revised" and (((.range.low | num) and (.range.realistic | num) and (.range.stretch | num)) | not) then "\($v): a revised event carries the new range" else empty end),
              (if .type != "revised" and has("range") then "\($v): only a revised event carries a range" else empty end),
              (if .type == "superseded" and ((.successor | IN($keys[])) | not) then "\($v): a superseded event names an existing successor key" else empty end),
              (if .type != "superseded" and has("successor") then "\($v): only a superseded event names a successor" else empty end) ),
          (if ([.events[]?.on] | . != sort) then "\($w): events must be in date order (on never goes back)" else empty end),
          (if ($se | length) > 0 and .status != ($se | last | .type | st) then "\($w): status \(.status) is not the last status event (\($se | last | .type))" else empty end),
          ( range(1; $se | length) as $i | select(($se[$i].type | IN(moves[$se[$i - 1].type // "gone"][]?)) | not)
            | "\($w): \($se[$i - 1].type) to \($se[$i].type) on \($se[$i].on) is not an allowed status move" ),
          # No live read, no realised saving: each realised event follows a verified (or an earlier realised) one.
          ( range(1; $se | length) as $i | select($se[$i].type == "realised" and ($se[$i - 1].type | IN("verified", "realised") | not))
            | "\($w): realised on \($se[$i].on) without a verified event before it" ),
          (if ([$se[] | select(.type == "realised")] | length) > 0 and .realised == null then "\($w): a realised event needs the realised figure" else empty end),
          (if ([$se[] | select(.type == "realised")] | length) == 0 and .realised != null then "\($w): a realised figure needs a realised event" else empty end),
          (if .realised != null then
             (.realised as $r
              | (if ($r.monthly_usd | num) | not then "\($w): realised.monthly_usd is a number" else empty end),
                (if (conf | has($r.method // "")) | not then "\($w): realised.method must be resource-line, usage-type or rate-times-hours" else empty end),
                (if (conf | has($r.method // "")) and $r.confidence != conf[$r.method] then "\($w): \($r.method) gives confidence \(conf[$r.method]), not \($r.confidence)" else empty end),
                (if (($r.measured_from | month) and ($r.measured_to | month) and $r.measured_from <= $r.measured_to) | not then "\($w): measured_from and measured_to are YYYY-MM, from before to" else empty end),
                ( ([$e.events | to_entries[] | select(.value.type == "realised") | .key] | last) as $ri
                  | ([$e.events[0:($ri // 0)][] | select(.type == "verified") | .on] | last // "" | .[0:7]) as $vm
                  | select($vm != "" and ($r.measured_from | type) == "string" and $r.measured_from <= $vm)
                  | "\($w): measured_from \($r.measured_from) must be after the month of the verification (\($vm))" ))
           else empty end) ),
      # Totals are arithmetic on the entries.
      ( [.entries[]?] as $e
        | { promised_open_realistic: ([$e[] | select(.status | IN("proposed","accepted","applied","verified")) | .promised.realistic] | add // 0 | r2),
            realised_measured:   ([$e[] | select(.status == "realised" and .realised.confidence == "measured")   | .realised.monthly_usd] | add // 0 | r2),
            realised_attributed: ([$e[] | select(.status == "realised" and .realised.confidence == "attributed") | .realised.monthly_usd] | add // 0 | r2),
            realised_estimated:  ([$e[] | select(.status == "realised" and .realised.confidence == "estimated")  | .realised.monthly_usd] | add // 0 | r2) } as $want
        | ( ($want | keys[]) as $k | select(near($l.totals[$k]; $want[$k]) | not) | "totals.\($k)=\($l.totals[$k]) does not equal its entries (\($want[$k]))" ),
          ( statuses[] as $s | select(($l.totals.counts[$s] // -1) != ([$e[] | select(.status == $s)] | length)) | "totals.counts.\($s) does not equal its entries" ) ),
      # Append-only against the previous ledger.
      ( $prev[0] // null | select(. != null)
        | ([$l.entries[]? | {key: .key, value: .}] | from_entries) as $now
        | (if .target != $l.target then "target changed from the previous ledger" else empty end),
          ( .entries[]? | . as $o | ($now[$o.key] // null) as $n
            | if $n == null then "entry \($o.key) was removed; entries are never deleted (record gone or superseded instead)"
              else
                (if $n.promised != $o.promised then "entry \($o.key): promised changed; it is frozen (a new figure is a revised event)" else empty end),
                (if $n.proposed_on != $o.proposed_on then "entry \($o.key): proposed_on changed" else empty end),
                (if ($n.events | length) < ($o.events | length) then "entry \($o.key): an event was removed; events are append-only"
                 elif $n.events[0:($o.events | length)] != $o.events then "entry \($o.key): an earlier event was rewritten; events are append-only" else empty end)
              end ) ),
      # Every counted row of the run with resource_ids is in the ledger, seen in that run.
      ( $fnd[0] // null | select(. != null)
        | .run_date as $rd
        | ([$l.entries[]? | {key: .key, value: .}] | from_entries) as $now
        | .findings[]? | select((.savings_range // null) != null and (.double_count_of // null) == null and ((.resource_ids // []) | length) > 0)
        | (.id + "|" + (.resource_ids | sort | join(","))) as $k
        | if ($now[$k] // null) == null then "counted row \(.id) of run \($rd) has no ledger entry \($k)"
          elif $now[$k].last_seen_run != $rd then "entry \($k): last_seen_run is \($now[$k].last_seen_run), but run \($rd) lists it"
          else empty end )
    ] | .[]' "$L" 2>&1) || { echo "LEDGER-FAIL: could not evaluate ($ERRS)"; exit 1; }

if [ -n "$ERRS" ]; then
  printf '%s\n' "$ERRS" | sed 's/^/LEDGER-FAIL: /'
  echo "LEDGER-DRIFT: fix the violations above; see report-standard/savings-ledger.md"
  exit 1
fi
jq -r '"LEDGER-OK: \(.entries | length) entries; promised (realistic, open) $\(.totals.promised_open_realistic) a month; realised $\(.totals.realised_measured) measured, $\(.totals.realised_attributed) attributed, $\(.totals.realised_estimated) estimated"' "$L"
