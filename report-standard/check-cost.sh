#!/bin/sh
# check-cost.sh — validate an audit-cost findings.json against cost-schema.md
# (schema scoutflo-cost/v1). This is the money-integrity gate: it enforces that
# every summed dollar came verbatim from a provider-native recommendation source
# and that no dollar figure was invented, plus per-finding schema completeness.
#
# Why separate from check-findings.sh: a cost report is a ranked-savings report
# with NO 0-100 score, so the scored-schema checks (score reconciles with
# scorecard) do not apply; instead this enforces the savings-summary arithmetic
# and the "never invent a number" rule.
#
# Usage: report-standard/check-cost.sh path/to/cost-findings.json
# Exit 0 = valid (prints COST-OK). Exit 1 = violation (lists each).
set -eu

F="${1:?usage: check-cost.sh path/to/findings.json}"
[ -f "$F" ] || { echo "COST-FAIL: no such file: $F"; exit 1; }
command -v jq >/dev/null || { echo "COST-FAIL: jq not installed"; exit 1; }
jq empty "$F" 2>/dev/null || { echo "COST-FAIL: $F is not valid JSON"; exit 1; }

FAIL=0
fail() { echo "COST-FAIL: $1"; FAIL=1; }

# 1. Envelope.
for k in schema toolkit_version skill target run_date generated_at providers_covered providers_excluded summary findings; do
  jq -e --arg k "$k" 'has($k)' "$F" >/dev/null 2>&1 || fail "missing required envelope field: $k"
done
sch="$(jq -r '.schema // ""' "$F")"
[ "$sch" = "scoutflo-cost/v1" ] || fail "schema is '$sch', expected 'scoutflo-cost/v1'"
skill="$(jq -r '.skill // ""' "$F")"
[ "$skill" = "audit-cost" ] || fail "skill is '$skill', expected 'audit-cost'"

# The v1 schema is unchanged. Historical files may omit the later summary fields;
# new runs must carry them explicitly, including null/[] for unavailable evidence.
version_ok=$(jq -r '.toolkit_version | if type == "string" then test("^[0-9]+\\.[0-9]+\\.[0-9]+(-[0-9A-Za-z.-]+)?(\\+[0-9A-Za-z.-]+)?$") else false end' "$F")
[ "$version_ok" = true ] || fail "toolkit_version must be a semantic version; an invalid version cannot select legacy validation"
if [ "$version_ok" = true ]; then
  modern=$(jq -r '.toolkit_version | split("-")[0] | split("+")[0] | split(".") | map(tonumber) | . >= [0,1,238]' "$F")
  if [ "$modern" = true ]; then
    for k in observed_monthly_spend savings_pct_of_spend unassessed_monthly_spend unit_economics; do
      jq -e --arg k "$k" '.summary | has($k)' "$F" >/dev/null 2>&1 || fail "missing required current summary field: $k (use null or [] when unavailable)"
    done
  fi
fi

# Validate later fields whenever present, including on a historical file. Unknown
# spend is null, never zero; a foreign-currency denominator cannot justify a USD %.
jq -e '
  def text: type == "string" and test("\\S");
  def nonnegative: type == "number" and isfinite and . >= 0;
  def close($a; $b): (($a - $b) | fabs) <= (0.000001 * ([1, ($a|fabs), ($b|fabs)] | max));
  . as $r | .summary as $s
  | (if ($s | has("observed_monthly_spend")) and $s.observed_monthly_spend != null then
       $s.observed_monthly_spend | type == "object" and (.amount | nonnegative)
       and (.currency | type == "string" and test("^[A-Z]{3}$"))
       and (.period | text) and (.source | text)
     else true end)
  and (if ($s | has("savings_pct_of_spend")) then
       if $s.observed_monthly_spend == null or $s.observed_monthly_spend.amount == 0
          or $s.observed_monthly_spend.currency != "USD" then $s.savings_pct_of_spend == null
       else ($s.savings_pct_of_spend | nonnegative)
          and (($s.savings_pct_of_spend - ($s.monthly_savings_identified_usd / $s.observed_monthly_spend.amount * 100)) | fabs) <= 0.01
       end
     else true end)
  and (if ($s | has("unassessed_monthly_spend")) and $s.unassessed_monthly_spend != null then
       $s.unassessed_monthly_spend | type == "object" and (.amount | nonnegative)
       and (.currency | type == "string" and test("^[A-Z]{3}$")) and (.reason | text)
       and (.projects_or_targets | type == "array" and length > 0 and all(.[]; text))
     else true end)
  and (if ($s | has("unit_economics")) then
       ($s.unit_economics | type == "array") and
       (if ($s.unit_economics | length) == 0 then any($r.findings[]; .id == "COST-UNIT-004") else true end)
       and all($s.unit_economics[];
         (.unit_name | text)
         and (.estimated_monthly_savings_usd == null) and (.indicative_monthly_usd == null)
         and (if has("excluded_reason") then
           (.excluded_reason | text)
           and all([.unit_cost, .unit_cost_prev, .trend_pct, .spend, .spend_prev, .volume, .volume_prev][]; . == null)
         else
           (.per | type == "number" and isfinite and . > 0)
           and (.spend | nonnegative) and (.spend_prev | nonnegative)
           and (.volume | type == "number" and isfinite and . > 0)
           and (.volume_prev | type == "number" and isfinite and . > 0)
           and (.unit_cost | nonnegative) and (.unit_cost_prev | nonnegative)
           and (.currency | type == "string" and test("^[A-Z]{3}$"))
           and (.spend_source | text) and (.volume_source | text) and (.basis | text)
           and close(.unit_cost; (.spend / .volume * .per))
           and close(.unit_cost_prev; (.spend_prev / .volume_prev * .per))
           and (if .unit_cost_prev == 0 then .trend_pct == null
                else (.trend_pct | type == "number" and isfinite)
                  and ((.trend_pct - ((.unit_cost - .unit_cost_prev) / .unit_cost_prev * 100)) | fabs) <= 0.01 end)
         end))
     else true end)
  and all($r.findings[] | select(.id | startswith("COST-UNIT-"));
      .estimated_monthly_savings_usd == null and .indicative_monthly_usd == null)
' "$F" >/dev/null 2>&1 || fail "spend/unit-economics contract: show sourced inputs, reconcile USD percentage and unit quotients, disclose unassessed targets, and never price COST-UNIT findings"

# 1b. FIELD METHOD (0.1.257+). A field audit showed four failure classes the
#     native-only total could not catch: totals that drifted from the rows across
#     five versions, a realistic case that counted savings still waiting on a
#     decision, rows that double-counted each other, and a first pass sold as a
#     report before anyone approved its scope. Required on new files; validated
#     whenever present on older ones.
if [ "$version_ok" = true ]; then
  method=$(jq -r '.toolkit_version | split("-")[0] | split("+")[0] | split(".") | map(tonumber) | . >= [0,1,257]' "$F")
  if [ "$method" = true ]; then
    for k in report_status scope_approved scope_coverage savings_build_up decisions_pending reliability_risks; do
      jq -e --arg k "$k" '.summary | has($k)' "$F" >/dev/null 2>&1 || fail "missing required field-method summary field: $k (0.1.257+; use null or [] where the schema allows)"
    done
    miss="$(jq -r '.findings[] | select((has("savings_range") and has("figure_label") and has("timing") and has("decision") and has("gate") and has("double_count_of")) | not) | .id // "?"' "$F")"
    [ -z "$miss" ] || fail "findings missing field-method keys (savings_range, figure_label, timing, decision, gate, double_count_of; null allowed): $(echo "$miss" | tr '\n' ' ')"
  fi
fi
# 1c. RESOURCE IDS (0.1.262+). The savings ledger keys a promise on the finding id
#     plus the provider's own resource IDs, so it can follow one action across runs.
#     `affected` stays free text for people. Validated whenever present; required
#     and non-empty on every counted row (savings_range set, no double_count_of)
#     from 0.1.262 on.
badrid="$(jq -r '.findings[] | select(has("resource_ids") and ((.resource_ids | type == "array" and all(.[]; type == "string" and length > 0 and (test("\\s") | not))) | not)) | .id // "?"' "$F" 2>/dev/null)" \
  || badrid="(resource_ids could not be evaluated)"
[ -z "$badrid" ] || fail "resource_ids must be an array of non-empty strings with no whitespace (provider IDs or ARNs only; size and type text belong in affected): $(echo "$badrid" | tr '\n' ' ')"
if [ "$version_ok" = true ]; then
  ledger=$(jq -r '.toolkit_version | split("-")[0] | split("+")[0] | split(".") | map(tonumber) | . >= [0,1,262]' "$F")
  if [ "$ledger" = true ]; then
    norid="$(jq -r '.findings[] | select((.savings_range // null) != null and (.double_count_of // null) == null) | select((.resource_ids | type == "array" and length > 0) | not) | .id // "?"' "$F")"
    [ -z "$norid" ] || fail "counted rows missing resource_ids (0.1.262+; the savings ledger keys each promise on them): $(echo "$norid" | tr '\n' ' ')"
    sep="$(jq -r '.findings[] | select(any(.resource_ids[]?; test("[,|]"))) | .id // "?"' "$F")"
    [ -z "$sep" ] || fail "resource_ids containing ',' or '|' (0.1.262+; the ledger key joins IDs with ',' and the finding with '|'; record such an ID's unique suffix): $(echo "$sep" | tr '\n' ' ')"
  fi
fi
# 1d. SAVINGS NEVER EXCEED THE BILL (0.1.262+). When the billed spend for the
#     audited scope is known in USD, no savings figure can be larger than it: a
#     build-up above the bill means double counting or a scope mismatch.
#     Only judged when the run covered exactly one provider (the spend is that
#     provider's bill; a multi-provider run's spend covers part of the savings) and
#     the billed amount is above zero (credits can bring a net bill to 0).
if [ "${ledger:-false}" = true ]; then
  over="$(jq -r '
    .summary as $s
    | if ($s.observed_monthly_spend // null) != null and $s.observed_monthly_spend.currency == "USD"
         and ($s.observed_monthly_spend.amount // 0) > 0 and (.providers_covered | length) == 1 then
        $s.observed_monthly_spend.amount as $a
        | ( [ (if ($s.monthly_savings_identified_usd // 0) > $a + 0.01 then "monthly_savings_identified_usd=\($s.monthly_savings_identified_usd)" else empty end) ]
          + [ ($s.savings_build_up // {}) as $b | ("low","realistic","stretch") as $k
              | select(($b[$k] // 0) > $a + 0.01) | "savings_build_up.\($k)=\($b[$k])" ] )
        | map(. + " > billed spend \($a)") | .[]
      else empty end' "$F" 2>/dev/null)" || over="(savings-vs-spend could not be evaluated)"
  [ -z "$over" ] || fail "savings larger than the billed monthly spend of the audited scope (double counting or a scope mismatch): $(echo "$over" | tr '\n' ' ')"
fi
# 1e. DECLARED INTENT EXPIRES (0.1.263+). A resource_intent declaration (a warm
#     standby, a DR replica) removes a saving only while its review_by is absent or
#     on or after run_date. Once it has passed, the declaration no longer applies
#     and the saving counts again. A finding records the match as
#     intent: {reason, why, owner, review_by, applied, priced}. Older files are
#     not judged.
if [ "$version_ok" = true ]; then
  intent_gate=$(jq -r '.toolkit_version | split("-")[0] | split("+")[0] | split(".") | map(tonumber) | . >= [0,1,263]' "$F")
  if [ "$intent_gate" = true ]; then
    badintent="$(jq -r '
      def day: type == "string" and test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$");
      # The business-context projection writes "" for an undeclared owner or
      # review_by; "" means exactly what null means here.
      def unset: . == null or . == "";
      .run_date as $run
      | .findings[] | select(has("intent") and .intent != null) | . as $x | .intent as $i
      | if ($i | type) != "object" then "\($x.id): intent must be an object"
        elif ($i.reason | type == "string" and test("\\S")) | not then "\($x.id): intent.reason must name the declared intent"
        elif ($i.applied | type) != "boolean" then "\($x.id): intent.applied must be true or false"
        elif ($i.review_by | unset | not) and ($i.review_by | day | not) then "\($x.id): intent.review_by must be null, \"\" or YYYY-MM-DD"
        elif ($i.owner | unset | not) and (($i.owner | type == "string" and test("\\S")) | not) then "\($x.id): intent.owner must be null, \"\" or a name"
        elif ($i | has("priced")) and (($i.priced | type) != "boolean") then "\($x.id): intent.priced must be true or false"
        else
          (if ($i.review_by | unset) then null else $i.review_by end) as $rb
          | if $i.applied then
              if $rb != null and $rb < $run then
                "\($x.id): intent applied after its review_by \($rb) (run_date \($run)); an expired declaration no longer applies"
              elif ($x.estimated_monthly_savings_usd // null) != null or ($x.indicative_monthly_usd // null) != null or ($x.savings_range // null) != null then
                "\($x.id): intent applied but the row still carries a savings figure"
              else empty end
            else
              if $rb == null or $rb >= $run then
                "\($x.id): intent not applied but not expired (review_by \($rb // "none")); only an expired declaration stops applying"
              elif $i.priced == false then empty
              elif ($x.savings_range // null) == null then
                "\($x.id): declaration expired on \($rb) but the row lost its savings_range; the saving counts again"
              elif ($x.savings_range.rule // "") | IN("single-figure","midpoint") | not then empty
              elif ($x.estimated_monthly_savings_usd // null) == null and ($x.indicative_monthly_usd // null) == null then
                "\($x.id): declaration expired on \($rb) but the row has a savings_range and no native or indicative figure; the headline and the build-up must agree"
              else empty end
            end
        end' "$F" 2>/dev/null)" || badintent="(intent could not be evaluated)"
    [ -z "$badintent" ] || fail "declared intent (0.1.263+): $(echo "$badintent" | tr '\n' ' ')"
  fi
fi

FM=$(jq -r '
  def text: type == "string" and test("\\S");
  def num: type == "number" and isfinite;
  def near($a; $b): (($a - $b) | fabs) <= 0.01;
  def range_ok: type == "object" and (.low|num) and (.realistic|num) and (.stretch|num)
     and .low <= .realistic and .realistic <= .stretch and .currency == "USD";
  . as $r
  | [ .findings[] | . as $x
      | (if has("savings_range") and .savings_range != null then
           (if (.savings_range | range_ok) | not then "\(.id): savings_range needs USD low <= realistic <= stretch" else empty end),
           (if (.figure_label | IN("provider-quoted","measured","estimated")) | not then "\(.id): figure_label must be provider-quoted, measured or estimated" else empty end),
           (if (.timing | IN("this-quarter","behind-commitment","behind-retirement")) | not then "\(.id): timing must be this-quarter, behind-commitment or behind-retirement" else empty end),
           (if (.savings_range.rule | IN("midpoint","single-figure","open-decision")) | not then "\(.id): savings_range.rule must be midpoint, single-figure or open-decision" else empty end),
           (if .savings_range.rule == "midpoint" and (near(.savings_range.realistic; (.savings_range.low + .savings_range.stretch) / 2) | not) then "\(.id): realistic must be the midpoint of low and stretch (half of an up-to figure is the midpoint of 0 and it)" else empty end),
           (if .savings_range.rule == "single-figure" and ((.savings_range.low == .savings_range.realistic and .savings_range.realistic == .savings_range.stretch) | not) then "\(.id): a single-figure row has low = realistic = stretch" else empty end),
           (if (.decision != null and .decision.status == "open") != (.savings_range.rule == "open-decision") then "\(.id): a row behind an open decision uses rule open-decision, and only such a row does" else empty end),
           (if .savings_range.rule == "open-decision" and .savings_range.realistic != 0 then "\(.id): realistic must be 0 while the decision is open" else empty end),
           (if .estimated_monthly_savings_usd != null and .figure_label != "provider-quoted" then "\(.id): a provider-native figure is labelled provider-quoted" else empty end),
           (if .figure_label == "provider-quoted" and .estimated_monthly_savings_usd == null then "\(.id): provider-quoted needs the native figure in estimated_monthly_savings_usd" else empty end),
           (if (.gate == null or (.gate | text)) | not then "\(.id): gate names the recorded rule the action waits on, or is null" else empty end)
         elif (has("savings_range") and (.estimated_monthly_savings_usd != null or (.indicative_monthly_usd // null) != null)) then
           "\(.id): a finding with a dollar figure needs a savings_range"
         else empty end),
        (if has("decision") and .decision != null then
           (if ((.decision.question|text) and (.decision.owner|text) and (.decision.due|text) and (.decision.status | IN("open","decided"))) | not then "\(.id): decision needs question, owner, due and status open|decided" else empty end)
         else empty end),
        (if (.double_count_of // null) != null then
           (if .double_count_of == .id or ([$r.findings[] | select(.id == $x.double_count_of and (.savings_range // null) != null and (.double_count_of // null) == null)] | length) != 1
            then "\(.id): double_count_of must name another priced row that is itself counted" else empty end)
         else empty end)
    ]
  + ( if (.summary | has("savings_build_up")) and .summary.savings_build_up != null then
        .summary.savings_build_up as $b
        | [ .findings[] | select((.savings_range // null) != null and (.double_count_of // null) == null) ] as $rows
        | def tot($xs; $k): [$xs[] | .savings_range[$k]] | add // 0;
          [ (if $b.currency != "USD" then "savings_build_up.currency must be USD" else empty end),
            (if $b.rows != ($rows|length) then "savings_build_up.rows=\($b.rows) but \($rows|length) priced rows are counted" else empty end),
            (if $b.duplicates_excluded != ([.findings[] | select((.double_count_of // null) != null)] | length) then "savings_build_up.duplicates_excluded does not match the rows marked double_count_of" else empty end),
            ( ["low","realistic","stretch"][] as $k
              | (if (near($b[$k]; tot($rows; $k)) | not) then "savings_build_up.\($k)=\($b[$k]) does not tie to the rows (\(tot($rows; $k)))" else empty end),
                ( ["this-quarter","behind-commitment","behind-retirement"][] as $t
                  | ($t | gsub("-"; "_")) as $tk
                  | (if (near(($b.by_timing[$tk][$k] // "missing" | if type=="number" then . else -1e18 end); tot([$rows[] | select(.timing == $t)]; $k)) | not)
                     then "savings_build_up.by_timing.\($tk).\($k) does not tie to its rows" else empty end) ) ),
            (if $b.target_monthly_bill != null and ((($b.target_monthly_bill.amount|num) and ($b.target_monthly_bill.basis|text)) | not) then "target_monthly_bill needs an amount and a basis" else empty end)
          ]
      else [] end )
  + ( if ([.findings[] | select(.savings_range != null)] | length) > 0 and ((.summary.savings_build_up | type) != "object")
      then ["savings_build_up must be an object when any finding carries a savings_range"] else [] end )
  + [ .findings[] | select(.double_count_of != null and .estimated_monthly_savings_usd != null)
      | "\(.id): a duplicate row (double_count_of) must not carry estimated_monthly_savings_usd, or the native total counts it twice" ]
  + ( if (.summary | has("decisions_pending")) then
        ([.findings[] | select((.decision // null) != null and .decision.status == "open") | .id] | sort) as $open
        | [ (if (.summary.decisions_pending | type) != "array" then "decisions_pending must be an array" else empty end),
            (if ([.summary.decisions_pending[]?.finding_id] | sort) != $open then "decisions_pending must list exactly the findings with an open decision" else empty end),
            ( .summary.decisions_pending[]? | . as $d
              | ([$r.findings[] | select(.id == $d.finding_id)][0]) as $f
              | (if (($d.question|text) and ($d.owner|text) and ($d.due|text)) | not then "decisions_pending \($d.finding_id): needs question, owner and due" else empty end),
                (if $f != null and $f.savings_range != null and (near($d.holds_monthly_usd; $f.savings_range.stretch) | not) then "decisions_pending \($d.finding_id): holds_monthly_usd must equal the row stretch" else empty end) ) ]
      else [] end )
  + ( if (.summary | has("report_status")) then
        [ (if (.summary.report_status | IN("draft","final")) | not then "report_status must be draft or final" else empty end),
          (if .summary.report_status == "final" and ((.summary.scope_approved | type == "object" and (.by|text) and (.at|text)) | not)
           then "a final report needs scope_approved {by, at}: scope is approved before anything is called a report" else empty end) ]
      else [] end )
  + ( if .summary.report_status == "final" or (.summary.revisions != null) then
        ( .summary.revisions ) as $rv | (.summary.savings_build_up // {}) as $b
        | [ (if ($rv | type) != "array" or ($rv | length) == 0 then "a final report needs revisions[]: the frozen totals and a dated reason for every later change" else empty end),
            ( $rv[]? | select(((.at|text) and (.reason|text) and (.low|num) and (.realistic|num) and (.stretch|num)) | not) | "revisions entries need at, reason, low, realistic and stretch" ),
            (if ($rv | type) == "array" and ($rv | length) > 0 and ($b | has("low"))
                and ((near($rv[-1].low; $b.low) and near($rv[-1].realistic; $b.realistic) and near($rv[-1].stretch; $b.stretch)) | not)
             then "savings_build_up changed since the last revision; add a revisions entry with the date and the reason" else empty end) ]
      else [] end )
  + ( if (.summary | has("scope_coverage")) then
        [ (if (.summary.scope_coverage | type != "array" or length == 0) then "scope_coverage must list every area" else empty end),
          ( .summary.scope_coverage[]? | . as $a
            | (if (($a.area|text) and ($a.grade | IN("deep","partial","none")) and ($a.clean_results|type=="array") and ($a.not_done|type=="array")
                   and ($a.share_of_bill_pct == null or ($a.share_of_bill_pct|num))) | not then "scope_coverage \($a.area // "?"): needs area, grade deep|partial|none, share_of_bill_pct, clean_results[] and not_done[]" else empty end),
              (if $a.grade != "none" and (($a.evidence // "") | text | not) then "scope_coverage \($a.area): a graded area names its evidence file" else empty end),
              (if $a.grade == "deep" and ($a.not_done | length) > 0 then "scope_coverage \($a.area): deep means every promised sub-item has evidence; move it to partial" else empty end),
              (if $a.grade != "deep" and ($a.not_done | length) == 0 then "scope_coverage \($a.area): partial or none must say what was not done" else empty end) ) ]
      else [] end )
  + ( if (.summary | has("reliability_risks")) then
        [ (if (.summary.reliability_risks | type) != "array" then "reliability_risks must be an array" else empty end),
          ( .summary.reliability_risks[]? | select(((.title|text) and (.affected|type=="array" and length>0) and (.evidence|text)) | not) | "reliability_risks entries need title, affected[] and evidence" ),
          ( .summary.reliability_risks[]? | select(has("estimated_monthly_savings_usd") or has("savings_range")) | "reliability risks are not savings: \(.title)" ) ]
      else [] end )
  | .[]' "$F" 2>/dev/null) || FM="field-method check could not evaluate (malformed field-method fields)"
[ -z "$FM" ] || echo "$FM" | while IFS= read -r line; do echo "COST-FAIL: $line"; done
[ -z "$FM" ] || FAIL=1

# 2. THE ONE HARD RULE — money integrity.
# 2a. monthly_savings_identified_usd must equal the sum of exactly the non-null
#     estimated_monthly_savings_usd values (never a presence fact, never invented).
#     Both totals must be present and numeric: a missing total read as 0 would let
#     a report with no headline pass whenever nothing was priced.
for k in monthly_savings_identified_usd annual_savings_identified_usd; do
  jq -e --arg k "$k" '.summary | type == "object" and has($k) and (.[$k] | type == "number" and isfinite)' "$F" >/dev/null 2>&1 \
    || fail "summary.$k must be present and a number (use 0 when nothing is priced)"
done
#     Compared numerically to the cent, never as strings: 0.1 + 0.2 sums to
#     0.30000000000000004 in jq, which a correct "0.3" must still match.
declared_m="$(jq -r '.summary.monthly_savings_identified_usd // 0' "$F")"
actual_m="$(jq -r '[.findings[].estimated_monthly_savings_usd | select(. != null)] | add // 0' "$F")"
jq -e '
  ([.findings[].estimated_monthly_savings_usd | select(. != null)] | add // 0) as $m
  | (.summary.monthly_savings_identified_usd | type == "number")
    and (((.summary.monthly_savings_identified_usd - $m) | fabs) < 0.01)
' "$F" >/dev/null 2>&1 \
  || fail "summary.monthly_savings_identified_usd=$declared_m != sum of native per-finding figures=$actual_m (the total must sum ONLY provider-native figures, nothing recomputed or invented)"
# 2b. annual = monthly * 12, compared to the cent. Exact string equality would
#     falsely reject correct reports whose fractional-dollar sums land on IEEE-754
#     representation noise (e.g. 19.99 * 12 -> 239.88000000000002 != "239.88").
jq -e '
  ([.findings[].estimated_monthly_savings_usd | select(. != null)] | add // 0) as $m
  | ((.summary.annual_savings_identified_usd // 0) - ($m * 12)) as $d
  | (if $d < 0 then -$d else $d end) < 0.01
' "$F" >/dev/null \
  || fail "summary.annual_savings_identified_usd=$(jq -r '.summary.annual_savings_identified_usd // 0' "$F") != monthly*12=$(jq -rn --argjson m "$actual_m" '$m * 12') (must match to the cent)"
# 2c. any finding with a non-null dollar figure MUST name a savings_source (proof
#     it came from a provider API), and vice-versa a source with no figure is odd.
nosrc="$(jq -r '.findings[] | select(.estimated_monthly_savings_usd != null and ((.savings_source // "") == "")) | .id' "$F")"
[ -z "$nosrc" ] || fail "findings with a dollar figure but no savings_source (a figure must cite its provider-native source): $(echo "$nosrc" | tr '\n' ' ')"
# 2d. counts split must be honest.
n_native="$(jq '[.findings[] | select(.estimated_monthly_savings_usd != null)] | length' "$F")"
n_presence="$(jq '[.findings[] | select(.estimated_monthly_savings_usd == null)] | length' "$F")"
d_native="$(jq -r '.summary.opportunities_with_native_figure // -1' "$F")"
d_presence="$(jq -r '.summary.presence_fact_opportunities // -1' "$F")"
[ "$n_native" = "$d_native" ] || fail "summary.opportunities_with_native_figure=$d_native != actual $n_native"
[ "$n_presence" = "$d_presence" ] || fail "summary.presence_fact_opportunities=$d_presence != actual $n_presence"
d_total="$(jq -r '.summary.opportunities_total // -1' "$F")"
n_total="$(jq '.findings | length' "$F")"
[ "$d_total" = "$n_total" ] || fail "summary.opportunities_total=$d_total != actual findings count $n_total"

# 2g. THE INDICATIVE CLASS stays out of the savings total, and stays sourced.
#     An indicative figure is computed from the provider's published price for a SKU already on
#     the bill. It is useful precisely because whole categories of waste are never
#     provider-priced — but the moment it is summed into the headline, or stated without its
#     basis, it becomes the invented dollar this file exists to prevent.
noind="$(jq -r '.findings[] | select((.indicative_monthly_usd // null) != null and ((.indicative_source // "") == "")) | .id' "$F")"
[ -z "$noind" ] || fail "findings with indicative_monthly_usd but no indicative_source (an indicative figure must name the published SKU price and the single step it prices): $(echo "$noind" | tr '\n' ' ')"
bothfig="$(jq -r '.findings[] | select((.indicative_monthly_usd // null) != null and (.estimated_monthly_savings_usd // null) != null) | .id' "$F")"
[ -z "$bothfig" ] || fail "findings carrying BOTH estimated_monthly_savings_usd and indicative_monthly_usd (a figure is provider-native or indicative, never both — pick the native one): $(echo "$bothfig" | tr '\n' ' ')"
ind_sum="$(jq -r '[.findings[].indicative_monthly_usd | select(. != null)] | add // 0' "$F")"
d_ind="$(jq -r '.summary.indicative_monthly_usd // 0' "$F")"
jq -e --argjson a "$ind_sum" --argjson d "$d_ind" '(($d - $a) | if . < 0 then -. else . end) < 0.01' "$F" >/dev/null 2>&1 \
  || fail "summary.indicative_monthly_usd=$d_ind != sum of per-finding indicative figures=$ind_sum"
# The hard one: the savings total must NOT have absorbed any indicative figure.
jq -e --argjson a "$ind_sum" '
  ([.findings[].estimated_monthly_savings_usd | select(. != null)] | add // 0) as $native
  | ((.summary.monthly_savings_identified_usd // 0) - $native) as $d
  | (if $d < 0 then -$d else $d end) < 0.01
' "$F" >/dev/null 2>&1 \
  || fail "summary.monthly_savings_identified_usd includes something other than provider-native figures — an indicative (published-list-price) figure must never be summed into the savings total; report it in summary.indicative_monthly_usd instead"

# 2h. A WINDOWED NUMBER MUST NAME ITS WINDOW, and must not mix bases.
#     "Peaked under 10% all week" and "usage was 6% at 15:30" are different claims. A finding
#     that carries both lets a point-in-time snapshot be read as a sustained trend.
nobasis="$(jq -r '.findings[] | select((.utilization // "") != "" and ((.basis // "") == "")) | .id' "$F")"
[ -z "$nobasis" ] || fail "findings reporting a utilization with no basis (state 'p95 over 7d', 'max over 7d', or 'snapshot <ts>' so a snapshot is never read as a trend): $(echo "$nobasis" | tr '\n' ' ')"
mixed="$(jq -r '.findings[] | select(((.basis // "") | test("snapshot"; "i")) and ((.basis // "") | test("over [0-9]+[dhm]"; "i"))) | .id' "$F")"
[ -z "$mixed" ] || fail "findings whose basis mixes a snapshot with a window (split them into separate findings; one basis per finding): $(echo "$mixed" | tr '\n' ' ')"

# 2e. EXCLUSION DISCLOSURE. "Never silently dropped" was stated in the schema but
#     nothing enforced it, so a run whose cost scope was blocked could emit a clean-looking
#     report with no dollars and no reason — indistinguishable from "we looked and found
#     no waste". Live consequence: a customer read a thin cost section as good news.
#     Every excluded provider must name itself and a reason.
jq -e '(.providers_excluded | type) == "array"' "$F" >/dev/null 2>&1 \
  || fail "providers_excluded must be an array (use [] when nothing was excluded)"
badx="$(jq -r '[.providers_excluded[]? | select(((.provider // "") == "") or ((.reason // "") == "")) | (.provider // "?")] | join(" ")' "$F" 2>/dev/null)"
[ -z "$badx" ] || fail "providers_excluded entries missing a provider or a reason (an exclusion with no reason is a silent drop): $badx"
dupx="$(jq -r '[.providers_excluded[]?.provider] as $x | [.providers_covered[]? | select(. as $c | $x | index($c))] | join(" ")' "$F" 2>/dev/null)"
[ -z "$dupx" ] || fail "provider(s) in BOTH providers_covered and providers_excluded (a provider either ran or it did not): $dupx"

# 2f. A ZERO TOTAL MUST BE EXPLAINED. If not one provider produced a native figure, the
#     report has to say why — otherwise "could not look" renders identically to "nothing
#     to save", which is the exact failure this rule exists to stop.
if [ "$n_native" = "0" ]; then
  nx="$(jq -r '(.providers_excluded | length) // 0' "$F" 2>/dev/null)"
  [ "${nx:-0}" -gt 0 ] || fail "no finding carries a provider-native dollar figure, yet providers_excluded is empty: a \$0 cost report with no stated reason is indistinguishable from a blocked run. Record why each configured provider produced no figure (missing scope, API disabled, cost_checks:false, or 'returned no COST recommendations with full scope confirmed')."
fi

# 3. Ranking (SKILL.md Phase 4, cost-schema.md `findings`): native-figure findings
#    first by descending estimated_monthly_savings_usd, then indicative-figure
#    findings by descending indicative_monthly_usd, then presence facts. Every
#    version must lead with the native block. The full order (descending within
#    each block, indicative before presence) is enforced from 0.1.263: earlier
#    checkers only enforced native-first, so older reports may differ.
#    Equal figures may appear in any order.
rank_strict=false
if [ "$version_ok" = true ]; then
  rank_strict=$(jq -r '.toolkit_version | split("-")[0] | split("+")[0] | split(".") | map(tonumber) | . >= [0,1,263]' "$F")
fi
if [ "$rank_strict" = true ]; then
  misorder="$(jq -r '
    def cls: if .estimated_monthly_savings_usd != null then 0
             elif (.indicative_monthly_usd // null) != null then 1 else 2 end;
    def fig: if cls == 0 then .estimated_monthly_savings_usd
             elif cls == 1 then .indicative_monthly_usd else 0 end;
    [.findings[] | {id: (.id // "?"), c: cls, k: fig}] as $xs
    | range(1; $xs | length) as $i | $xs[$i - 1] as $a | $xs[$i] as $b
    | select($b.c < $a.c or ($b.c == $a.c and $b.c < 2 and $b.k > $a.k + 0.000001))
    | "\($a.id) before \($b.id)"' "$F" 2>/dev/null)" || misorder="(ranking could not be evaluated)"
  [ -z "$misorder" ] || fail "findings are not ranked native figures (descending), then indicative figures (descending), then presence facts (0.1.263+): $(echo "$misorder" | tr '\n' ' ')"
fi
order_ok="$(jq -r '
  ([.findings[].estimated_monthly_savings_usd]) as $s
  | ($s | map(. != null)) as $isnum
  # once a null appears, no non-null may follow (native block first)
  | (reduce range(0; ($isnum|length)) as $i ({seen_null:false, ok:true};
        if $isnum[$i] then (if .seen_null then .ok=false else . end)
        else .seen_null=true end)).ok' "$F")"
[ "$order_ok" = "true" ] || fail "findings are not ordered native-figure-first (report must lead with the priced opportunities, then presence facts)"

# 4. Per-finding required fields + enums.
for k in id title provider area signal status affected estimated_monthly_savings_usd savings_source evidence recommendation; do
  miss="$(jq -r --arg k "$k" '.findings[] | select(has($k) | not) | .id // "?"' "$F")"
  [ -z "$miss" ] || fail "findings missing required field '$k': $(echo "$miss" | tr '\n' ' ')"
done
# 4a. id format COST-<PROV>-NNN.
badids="$(jq -r '.findings[].id | select(test("^COST-[A-Z0-9]{2,10}-[0-9]{2,4}$") | not)' "$F")"
[ -z "$badids" ] || fail "malformed cost finding IDs (want COST-<PROV>-NNN): $(echo "$badids" | tr '\n' ' ')"
dupe="$(jq -r '[.findings[].id] | (length) - (unique | length)' "$F")"
[ "$dupe" = "0" ] || fail "$dupe duplicate finding ID(s)"
# 4b. area must be cost-optimization.
badarea="$(jq -r '.findings[] | select(.area != "cost-optimization") | .id' "$F")"
[ -z "$badarea" ] || fail "findings whose area is not 'cost-optimization': $(echo "$badarea" | tr '\n' ' ')"
# 4c. status enum.
badstatus="$(jq -r '.findings[] | select(.status | IN("validated-live","configured","blocked") | not) | .id' "$F")"
[ -z "$badstatus" ] || fail "findings with invalid status: $(echo "$badstatus" | tr '\n' ' ')"
# 4d. affected must be a non-empty array naming a concrete resource.
noaff="$(jq -r '.findings[] | select((.affected | type != "array") or (.affected | length == 0)) | .id' "$F")"
[ -z "$noaff" ] || fail "findings with no concrete resource in 'affected' (per-resource detail is required, never a vague scope): $(echo "$noaff" | tr '\n' ' ')"
# 4e. evidence with command + observed.
noev="$(jq -r '.findings[] | select((.evidence | type != "array") or (.evidence | length == 0) or ((.evidence[0].command // "") == "") or ((.evidence[0].observed // "") == "")) | .id' "$F")"
[ -z "$noev" ] || fail "findings with empty/incomplete evidence: $(echo "$noev" | tr '\n' ' ')"

# 5. providers_covered non-empty (a run that covered nothing should not emit a file).
[ "$(jq '.providers_covered | length' "$F")" -gt 0 ] || fail "providers_covered is empty (no provider ran; emit no report or record the exclusions)"

# 6. largest_single_lever, when present, must match the top native finding.
has_lever="$(jq -r '.summary | has("largest_single_lever") and (.largest_single_lever != null)' "$F")"
if [ "$has_lever" = "true" ] && [ "$n_native" -gt 0 ]; then
  lev_id="$(jq -r '.summary.largest_single_lever.id' "$F")"
  top_id="$(jq -r '[.findings[] | select(.estimated_monthly_savings_usd != null)] | max_by(.estimated_monthly_savings_usd) | .id' "$F")"
  [ "$lev_id" = "$top_id" ] || fail "summary.largest_single_lever.id=$lev_id is not the highest-savings finding ($top_id)"
fi

if [ "$FAIL" -eq 0 ]; then
  echo "COST-OK: $F conforms to scoutflo-cost/v1 (savings summed only from provider-native figures; \$${actual_m}/mo across ${n_native} priced + ${n_presence} presence-fact opportunities)"
else
  echo "COST-DRIFT: fix the violations above and re-emit; see report-standard/cost-schema.md"
  exit 1
fi
