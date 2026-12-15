#!/bin/sh
# check-tracker.sh — validate an audit-cost tracker-comparison.json against the
# run's findings.json (schema scoutflo-cost-tracker/v1, see cost-schema.md,
# "Tracker comparison"). The customer's own tracker is declared context: its
# dollar figures never become provider-quoted savings. This gate keeps the
# comparison honest:
#   - every item carries one label (done, done-not-applied, open, keep) and a
#     "done" or "done-not-applied" claim says what the live read showed;
#   - the larger figure counts once: open tracker items that overlap one of our
#     rows add only what exceeds that row's stretch;
#   - the per-label totals, the confirmed/pending extra and the combined range
#     are arithmetic on the rows, never typed.
#
# Usage: report-standard/check-tracker.sh <run_dir>   (holds findings.json and
#        tracker-comparison.json). Exit 0 = valid (TRACKER-OK). Exit 1 = violation.
set -eu

D="${1:?usage: check-tracker.sh <run_dir>}"
F="$D/findings.json"; T="$D/tracker-comparison.json"
command -v jq >/dev/null || { echo "TRACKER-FAIL: jq not installed"; exit 1; }
[ -f "$F" ] || { echo "TRACKER-FAIL: no findings.json in $D"; exit 1; }
[ -f "$T" ] || { echo "TRACKER-FAIL: no tracker-comparison.json in $D"; exit 1; }
jq empty "$F" 2>/dev/null || { echo "TRACKER-FAIL: findings.json is not valid JSON"; exit 1; }
jq empty "$T" 2>/dev/null || { echo "TRACKER-FAIL: tracker-comparison.json is not valid JSON"; exit 1; }

ERRS=$(jq -r --slurpfile f "$F" '
  def text: type == "string" and test("\\S");
  def num: type == "number" and isfinite;
  def near($a; $b): (($a - $b) | fabs) <= 0.01;
  def amt: (.tracker_monthly_usd // 0);
  $f[0] as $run
  | ($run.summary.savings_build_up // null) as $bu
  | [$run.findings[] | select((.savings_range // null) != null and (.double_count_of // null) == null)] as $rows
  | ([$rows[] | {key: .id, value: .savings_range.stretch}] | from_entries) as $counted
  | ([$rows[] | select(.decision != null and .decision.status == "open") | {key: .id, value: true}] | from_entries) as $undecided
  # Every resource a counted row already covers, lower-cased, to the ids of those rows.
  | (reduce ($rows[] | .id as $id | (.affected // [])[] | (if type == "object" then (.id // .name // .resource) else . end)
             | select(type == "string") | ascii_downcase | {r: ., id: $id}) as $x ({}; .[$x.r] += [$x.id])) as $covered
  | . as $t
  | [ (if .schema != "scoutflo-cost-tracker/v1" then "schema must be scoutflo-cost-tracker/v1" else empty end),
      (if (.source | text) | not then "source names the tracker file" else empty end),
      (if (.read_at | text) | not then "read_at records when the tracker was read" else empty end),
      (if .findings_run_date != $run.run_date then "findings_run_date \(.findings_run_date) does not match findings.json run_date \($run.run_date)" else empty end),
      (if (.items | type) != "array" then "items must be an array" else empty end),
      ( .items[]? | . as $i | "row \(.tracker_row // "?") (\(.resource // "?"))" as $w
        | (if (.resource | text) | not then "\($w): resource is required" else empty end),
          (if (.tracker_row | type) != "number" then "\($w): tracker_row is the row number in the tracker" else empty end),
          (if (.tracker_monthly_usd == null or (.tracker_monthly_usd | num and . >= 0)) | not then "\($w): tracker_monthly_usd is a non-negative number or null" else empty end),
          (if (.label | IN("done", "done-not-applied", "open", "keep")) | not then "\($w): label must be done, done-not-applied, open or keep" else empty end),
          (if (.verified | type) != "boolean" then "\($w): verified is true or false" else empty end),
          (if (.label == "done" and .verified) or .label == "done-not-applied" then
             (if (.live | text) | not then "\($w): say what the live read showed (live) for a \(.label) item" else empty end) else empty end),
          (if .label != "done" and .label != "done-not-applied" and .verified then "\($w): verified applies only to a done or done-not-applied item" else empty end),
          (if .label == "done-not-applied" and (.verified | not) then "\($w): done-not-applied is a live finding, so verified must be true" else empty end),
          (if .our_finding != null and ($counted | has($i.our_finding) | not) then "\($w): our_finding \(.our_finding) is not a counted row with a savings range in findings.json" else empty end),
          ((($i.resource // "") | ascii_downcase) as $r
           | (if ($covered[$r] // []) != [] and (($covered[$r] | index($i.our_finding)) == null)
              then "\($w): this resource is in our counted row(s) \($covered[$r] | join(", ")); set our_finding to one of them so the saving counts once" else empty end)),
          (if .label == "done" and .verified and .our_finding != null then "\($w): verified done but still linked to \(.our_finding), which we count as remaining; drop that row from the findings or label the item done-not-applied" else empty end),
          (if .label == "keep" and .our_finding != null and ([$t.disagreements[]? | select((.resource // "" | ascii_downcase) == ($i.resource | ascii_downcase))] | length) == 0
           then "\($w): the team keeps a resource we propose to change (\(.our_finding)); record it under disagreements" else empty end),
          (if (.confirmed | type) != "boolean" then "\($w): confirmed is true or false" else empty end),
          (if .confirmed and .label != "open" then "\($w): only an open item can be owner-confirmed extra" else empty end),
          (if (.extra_monthly_usd | num) | not then "\($w): extra_monthly_usd is a number" else empty end),
          (if .label != "open" and (.extra_monthly_usd // 0) != 0 then "\($w): only an open item adds extra; this one is \(.label)" else empty end),
          (if (.extra_monthly_usd // 0) < 0 or (.extra_monthly_usd // 0) > amt + 0.01 then "\($w): extra must be between 0 and the tracker figure" else empty end),
          (if .label == "open" and .our_finding == null and (near(.extra_monthly_usd // 0; amt) | not) then "\($w): an open item with no matching row of ours adds its whole tracker figure" else empty end) ),
      # The same resource twice among unmatched open items would add its figure twice.
      ( [.items[]? | select(.label == "open" and .our_finding == null) | .resource | ascii_downcase] | group_by(.)[] | select(length > 1)
        | "resource \(.[0]) appears in \(length) open tracker rows; merge them into one item so it counts once" ),
      # The larger counts once: per matched row, the open items add only what exceeds its stretch.
      ( [.items[]? | select(.label == "open" and .our_finding != null)] | group_by(.our_finding)[]
        | .[0].our_finding as $id
        | ([.[] | amt] | add) as $theirs
        | ([.[] | .extra_monthly_usd // 0] | add) as $extra
        | ([0, $theirs - ($counted[$id] // 0)] | max) as $want
        | (if near($extra; $want) | not then "items matched to \($id): extra totals \($extra) but must be max(0, tracker \($theirs) - our stretch \($counted[$id])) = \($want)" else empty end) ),
      ( ["done", "done-not-applied", "open", "keep"][] as $l
        | ($l | gsub("-"; "_")) as $k
        | ([$t.items[]? | select(.label == $l) | amt] | add // 0) as $sum
        | (if (near($t.totals[$k] // -1; $sum)) | not then "totals.\($k)=\($t.totals[$k]) does not equal its rows (\($sum))" else empty end),
          (if ($t.totals.counts[$k] // -1) != ([$t.items[]? | select(.label == $l)] | length) then "totals.counts.\($k) does not equal its rows" else empty end) ),
      (if (near($t.totals.tracker // -1; [$t.items[]? | amt] | add // 0)) | not then "totals.tracker does not equal the sum of every item" else empty end),
      (if (near($t.totals.done_verified // -1; [$t.items[]? | select(.label == "done" and .verified) | amt] | add // 0)) | not then "totals.done_verified does not equal its rows" else empty end),
      ([$t.items[]? | select(.confirmed) | .extra_monthly_usd // 0] | add // 0) as $c
      | ([$t.items[]? | select(.confirmed | not) | .extra_monthly_usd // 0] | add // 0) as $p
      # Pending extra counts at half in realistic, except on a row still waiting on an open
      # decision, which counts 0 in realistic (the field-method rule).
      | ([$t.items[]? | select((.confirmed | not) and (.our_finding == null or ($undecided[.our_finding] | not))) | .extra_monthly_usd // 0] | add // 0) as $ph
      | ( (if (near($t.extra.confirmed // -1; $c) and near($t.extra.pending // -1; $p)) | not then "extra.confirmed/pending must be \($c)/\($p), the sums of the items" else empty end),
          (if $bu == null then "findings.json has no savings_build_up to combine with"
           else
             ($t.combined_range // {}) as $r
             | (if $r.rule != "ours-plus-tracker-extra" then "combined_range.rule must be ours-plus-tracker-extra" else empty end),
               (if (near($r.low // -1; $bu.low + $c) and near($r.realistic // -1; $bu.realistic + $c + $ph / 2) and near($r.stretch // -1; $bu.stretch + $c + $p)) | not
                then "combined_range must be low \($bu.low + $c), realistic \($bu.realistic + $c + $ph / 2), stretch \($bu.stretch + $c + $p): our build-up plus confirmed extra in every case, pending extra at half in realistic (0 where our row waits on an open decision) and in full in stretch" else empty end)
           end) ),
      (if (.disagreements | type) != "array" then "disagreements must be an array ([] when none)" else empty end),
      ( .disagreements[]? | select(((.resource|text) and (.ours|text) and (.theirs|text) and (.why|text)) | not) | "each disagreement names resource, ours, theirs and why" )
    ] | .[]' "$T" 2>&1) || { echo "TRACKER-FAIL: could not evaluate ($ERRS)"; exit 1; }

if [ -n "$ERRS" ]; then
  printf '%s\n' "$ERRS" | sed 's/^/TRACKER-FAIL: /'
  echo "TRACKER-DRIFT: fix the violations above; see report-standard/cost-schema.md (Tracker comparison)"
  exit 1
fi
jq -r '"TRACKER-OK: \(.items|length) items; combined $\(.combined_range.low)/\(.combined_range.realistic)/\(.combined_range.stretch) a month; tracker extra $\(.extra.confirmed) confirmed + $\(.extra.pending) pending"' "$T"
