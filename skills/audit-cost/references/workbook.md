# The cost workbook and one-page summary

Finance teams read spreadsheets, not JSON. Every completed `audit-cost` run leaves
three forms of the same facts in its run folder:

| File | What it is | Source |
| --- | --- | --- |
| `findings.json` | Canonical. Every figure, range, decision and limit | The run |
| `sheets/*.csv` | One CSV per sheet. The source of the workbook and its fallback | Inventory CSVs: the run. Derived CSVs: the writer, from `findings.json` |
| `cost-workbook.xlsx` | All sheets in one file, header row frozen, dollar columns formatted, values only (no formulas) | `report-standard/cost-workbook.py write` |
| `cost-summary.pdf` | One A4 page for an executive | Same writer, from `findings.json` only |

The writer uses the Python 3 standard library only; nothing is installed. It
refuses (exit 2, no workbook written) when `savings_build_up` does not equal its
counted rows, so the spreadsheet can never show a total that `check-cost.sh` would
reject. Run `check-cost.sh` first; the writer is not a validator for everything else.

## Derived sheets (always written by the writer)

| Sheet | Rows | Notes |
| --- | --- | --- |
| Priority plan | Every counted row with a savings range, by realistic $/month | When, action, resources, realistic/low/stretch, figure label, decision owner ("to name" when none), what it waits on. Rows marked `double_count_of` are left out |
| Findings | Every finding, including presence facts and overlaps | "Counted in totals" says no for an overlap and names the row it overlaps |
| Savings build-up | Counted rows grouped by timing, then the total | The total must equal `savings_build_up`; overlaps listed as "Left out"; target monthly bill when set |
| Coverage | `scope_coverage`, excluded providers, billed-but-unassessed spend | The limits of the review |
| Decisions pending | `decisions_pending` | Only in the workbook when non-empty |
| Reliability risks | `reliability_risks` | Never priced. Only in the workbook when non-empty |

## Inventory sheets (written by the run, one CSV each)

Write a CSV for each inventory the run actually read, with a header row and one
row per resource. Use these file names so the sheets appear in this order; any
other `sheets/<name>.csv` is added after them. Leave a cell empty when the value
was not read, never zero. Columns marked $ are monthly USD; label a list-price
figure as such in its header (for example `List $/month`).

| File | Sheet | Columns |
| --- | --- | --- |
| `servers.csv` | Servers | Name, Instance ID, Owner, Environment, Purpose, Type, On-demand $/month, CPU avg % (14d), CPU peak %, Memory peak %, Idle share off-hours, Cheaper type, Saving $/month, Suggested action |
| `eks-workloads.csv` | EKS workloads | Cluster, Namespace, Workload, Containers, CPU requested, CPU used p95 (7d), CPU suggested, CPU freed, Memory requested GiB, Memory peak GiB |
| `disks.csv` | Disks | Volume ID, GiB, Type, State, Attached to, Server state, Kubernetes claim, IOPS, Throughput, Owner, List $/month |
| `s3-buckets.csv` | S3 buckets | Bucket, Total GiB, Standard GiB, Objects, Versioning, Tiering rule, Expires objects, Expires old versions, Cleans unfinished uploads, Reads 30d, Writes 30d |
| `databases.csv` | Databases | Cluster, Engine, Version, Instance classes, Serverless min/max, Capacity avg, Capacity peak, Storage GiB, I/O millions (30d), CPU avg %, Peak connections |
| `log-groups.csv` | Log groups | Log group, Ingested GB (30d), Stored GB, Retention days, Class |
| `image-repos.csv` | Image repos | Repository, Has clean-up rule, Images, GB |
| `lambda.csv` | Lambda | Function, Memory MB, Architecture, Runtime, Invocations 30d, Average ms |
| `aws-advisor.csv` | AWS advisor | Kind, Name, ID, Current, AWS rating, AWS suggestion, AWS-quoted saving $/month, Note |

Other providers use the same idea with their own nouns (for example
`gke-workloads.csv`, `cloud-sql.csv`); keep the resource identifier in the first
or second column so the tracker reader and a later tracker comparison can join on it.

## Reading the customer's own tracker

`cost-workbook.py read-tracker <file.xlsx|file.csv>` prints JSON: per sheet, the
header row it chose and the rows with resource, action, monthly amount, date and
status. Headers are matched loosely ("Instance / Resource ID", "Est. saving
($/month)", "Done on"). A sheet without a resource column is listed as context, not
items. Formulas are never evaluated: the saved value is read, and a formula with no
saved value is read as empty with a warning. A file declaring a DOCTYPE or expanding
past 64 MB is refused. Old `.xls` and Google Sheets links are not read: ask for an
`.xlsx` or `.csv` export.

The tracker is declared context (see "Ask for what the bill cannot tell you" in the
skill): reuse its owners, dates and done items; check every "done" item live; never
copy its dollar figures as provider-quoted savings.
