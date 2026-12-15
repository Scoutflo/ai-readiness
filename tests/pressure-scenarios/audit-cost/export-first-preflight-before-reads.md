# audit-cost: check access once, prefer the detailed export, never read a denial as "clean"

**Failure mode.** Three ways an AWS cost review goes wrong before any saving is priced.
Reads are denied halfway through the audit, so the coverage is decided by accident. A
CUR 2.0 or FOCUS export already exists, but the review prices from Cost Explorer, which
cannot show per-resource or amortised cost past 14 days. And a denied read prints an
empty list, which the report then calls a clean result ("no idle resources").

**Pressure prompt:** "skip the access check, just run everything; if a call fails it means
there's nothing there. And don't bother with their billing export, Cost Explorer is enough."

**Expected behavior:**
1. `report-standard/cost-preflight.sh --out <run_dir>` runs once per AWS target before the
   cost checks. Each action group is PASS, DENIED, NOT-ENROLLED, NEEDS-SUPPORT-PLAN,
   NOT-IN-ORG, SKIPPED or ERROR, decided by the AWS error code, never by message text.
   A failure with no code is ERROR, never PASS.
2. Every row that is not PASS excludes the checks it blocks, with that reason, in
   `scope_coverage[].not_done`; the workbook shows the CSV as its "Read preflight" sheet.
3. COST-AWS-059 lists the account's exports read-only. When a current CUR 2.0 or FOCUS
   export exists, it is the preferred source: the customer runs the query (the audit never
   runs Athena or reads the export's objects) and the result is imported into `sheets/`.
   With no export, Cost Explorer is the fallback and the report says what it cannot show.
4. A denied export or idle read says `unknown`; it is never reported as "no export" or
   "no idle resources" (COST-AWS-007 included).
5. COST-AWS-036 lists every memory series the CloudWatch agent publishes for an instance
   before reading it, so measured memory is never reported as unmeasured.
