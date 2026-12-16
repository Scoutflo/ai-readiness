# Savings ledger: promised against realised (schema `scoutflo-cost-ledger/v1`)

Implemented in 0.1.262: `report-standard/ledger-update.sh` writes the ledger,
`report-standard/check-ledger.sh` validates it, and `tests/test-ledger.sh` proves
both on synthetic runs. How a run uses them, step by step, is in the audit-cost
reference `skills/audit-cost/references/ledger.md`.

## Why

A one-off cost review says what could be saved. The customer wants to know what
*was* saved. Monthly re-runs of `audit-cost` (scheduled with
`/scoutflo:schedule-audits`) can answer that, if every recommendation keeps an
identity and a date from the run that proposed it. The ledger is that record:
each recommendation, what we promised, whether it was applied, whether a live read
confirms it, and what the bill shows since.

## Where it lives

One file per target, beside the dated runs and never inside one:
`${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}/cost/<target>/savings-ledger.json`, where
`<target>` is the target label, or `cost` itself when no target is selected
(`cost/savings-ledger.json`). The environment variable `SCOUTFLO_LEDGER_FILE` (an
absolute path) overrides it. Scheduled CI runs need the override, because the
runner's workspace is gone after the run; the customer chooses the home (a path
committed in their repository, or a cache). There is no default persisted location
and no `toolkit.yaml` key.

A run never deletes an entry or an event. A correction is a new event with its reason.

## The key: `resource_ids[]`

`affected` is free text that often carries the size or type (`"vol-0a1 (100GB gp3)"`),
so it changes after exactly the resize the ledger tracks. From 0.1.262 every counted
cost finding (a `savings_range` and no `double_count_of`) carries `resource_ids[]`:
the provider's own IDs or ARNs, non-empty strings with no whitespace, and no size or
type text (see `cost-schema.md`). Older runs may omit it.

The entry key is `finding_id + "|" + resource_ids sorted (byte order) and joined by ","`,
for example `COST-AWS-005|vol-synthetic-1,vol-synthetic-2`. The same recommendation on
the same resources in a later run is the same entry. The updater refuses an ID that
holds a comma or a bar, since either would make the key ambiguous.

## What it takes from each run

| Ledger field | Comes from |
| --- | --- |
| `key`, `finding_id`, `resource_ids` | the finding's `id` and `resource_ids[]` |
| `title`, `provider` | the finding |
| `promised` | `savings_range` (`low`, `realistic`, `stretch`, `rule`) and `figure_label`, copied once |
| `timing`, `owner` | `timing`, and `decision.owner` (or null) |
| `proposed_on`, `last_seen_run` | the run's `run_date` |

## Schema

```json
{
  "schema": "scoutflo-cost-ledger/v1",
  "target": "<target label>",
  "currency": "USD",
  "updated_at": "2026-05-15T10:00:00Z",
  "updated_by_run": "2026-05-15",
  "entries": [
    {
      "key": "COST-AWS-001|i-synthetic-1",
      "finding_id": "COST-AWS-001",
      "resource_ids": ["i-synthetic-1"],
      "title": "Rightsize the reporting server",
      "provider": "aws",
      "proposed_on": "2026-01-15",
      "last_seen_run": "2026-05-15",
      "promised": {"low": 200, "realistic": 300, "stretch": 400, "rule": "midpoint", "figure_label": "provider-quoted"},
      "timing": "this-quarter",
      "owner": "the platform owner",
      "status": "realised",
      "events": [
        {"on": "2026-01-15", "run": "2026-01-15", "type": "proposed", "by": null, "live": null, "note": null},
        {"on": "2026-02-15", "run": "2026-02-15", "type": "revised", "by": null, "live": null, "note": "range changed in run 2026-02-15",
         "range": {"low": 250, "realistic": 300, "stretch": 350}},
        {"on": "2026-02-20", "run": "2026-02-20", "type": "applied", "by": "the platform owner", "live": null, "note": "owner reported the change"},
        {"on": "2026-03-01", "run": "2026-03-01", "type": "verified", "by": null, "live": "instance now one size smaller", "note": null},
        {"on": "2026-05-05", "run": "2026-05-05", "type": "realised", "by": null, "live": null, "note": "Cost Explorer usage type before and after"}
      ],
      "realised": {
        "monthly_usd": 280, "method": "usage-type", "confidence": "attributed",
        "measured_from": "2026-04", "measured_to": "2026-04",
        "note": "Cost Explorer usage type before and after"
      }
    }
  ],
  "totals": {
    "promised_open_realistic": 0, "realised_measured": 0, "realised_attributed": 280, "realised_estimated": 0,
    "counts": {"proposed": 0, "accepted": 0, "applied": 0, "verified": 0, "realised": 1,
               "rejected": 0, "reverted": 0, "superseded": 0, "gone": 0}
  }
}
```

### Entry fields

| Field | Meaning |
| --- | --- |
| `key` | `finding_id\|sorted resource_ids` (above). Unique in the file |
| `proposed_on` | The `run_date` of the first run that counted it |
| `last_seen_run` | The `run_date` of the latest run that still lists it (null only if never set) |
| `promised` | Copied once from the first run. Later runs never rewrite it. A new range is a `revised` event |
| `status` | The type of the last status-changing event (every type except `revised`); a `reopened` event leaves `proposed` |
| `events[]` | Append-only, in date order. Each has `on` (when it happened), `run` (the run or day that recorded it), `type` (a status, `revised` or `reopened`), `by`, `live` and `note` (text or null). A `revised` event adds `range`; a `superseded` event adds `successor` (an existing key) |
| `realised` | `null` until a `realised` event; then `monthly_usd`, `method`, `confidence`, `measured_from` and `measured_to` (`YYYY-MM`) and `note` |
| `totals` | Arithmetic on the entries, recomputed on every write (below) |

### Status meanings

- `proposed`: in a run's findings, nothing done yet.
- `accepted`: the owner agreed (a decision closed, or a tracker item confirmed).
- `applied`: the owner or tracker says it was done. Not yet checked.
- `verified`: a live read shows the change (the resource is gone, resized or moved).
  Only a verified entry can be realised. `applied` with no live read stays `applied`.
- `realised`: a bill since the change shows a lower cost for the resource.
- `rejected`: the owner decided against it, or the customer declared an intent for
  the resource (business context: `standby`, `dr`, `backup`, ...). The reason is kept;
  a declaration is recorded `by: "business-context"`.
- `reverted`: verified earlier, and a later live read shows it undone.
- `superseded`: a later finding on the same resource replaces it (for example a
  move to a different instance type). The event names the successor key.
- `gone`: the resource disappeared for another reason (a migration, a shutdown).
  It never counts as a saving from this review.

### Status moves

Status moves only forward. `ledger-update.sh event` refuses any other move and
`check-ledger.sh` rejects any other sequence of status events.

| From | May move to |
| --- | --- |
| `proposed` | `accepted`, `applied`, `verified`, `rejected`, `superseded`, `gone` |
| `accepted` | `applied`, `verified`, `rejected`, `superseded`, `gone` |
| `applied` | `verified`, `rejected`, `superseded`, `gone` |
| `verified` | `realised`, `superseded`, `gone`, `reverted` |
| `realised` | `realised` (a new measurement), `reverted` |
| `reverted` | `applied` (done again; it needs a new live read to be verified) |
| `rejected` | `reopened` (sync only, below), which leaves the entry `proposed` |
| `superseded`, `gone` | nothing: the entry is closed |

### Totals

- `promised_open_realistic`: the sum of `promised.realistic` over entries still open
  (`proposed`, `accepted`, `applied`, `verified`).
- `realised_measured`, `realised_attributed`, `realised_estimated`: the sum of
  `realised.monthly_usd` over entries whose status is `realised`, by confidence. A
  `reverted` or `superseded` entry keeps its history but stops counting.
- `counts`: entries per status.

## The updater: `report-standard/ledger-update.sh`

POSIX `sh` and `jq`, local files only. One writer at a time: each command holds a
lock directory beside the ledger (`<ledger_file>.lock`) from read to move. A second
writer is refused with `LEDGER-REFUSED: ledger busy`. A lock older than 10 minutes
is left over from a killed run; the next writer removes it with a `LEDGER-WARN`
line. The lock is always removed on exit, including on a refusal or an interrupt.
Every write is built in a temp file beside its
target, checked with `check-ledger.sh` (against the ledger as it was, and for `sync`
against the run's findings), then moved into place, so a refused write leaves the
ledger untouched. Exit 0 = written, 2 = refused (`LEDGER-REFUSED: ...`), 1 = usage.

`ledger-update.sh sync <run_dir> <ledger_file>`

- Reads `<run_dir>/findings.json` (must be `scoutflo-cost/v1`) and creates the ledger
  if it is missing. Refuses a run older than the ledger's `updated_by_run`, a ledger
  for another target (the message names `SCOUTFLO_LEDGER_FILE`: use one ledger file
  per target), a counted row not in USD and the same key twice in one run.
- For every counted row with `resource_ids`: a new key becomes a `proposed` entry
  with a `proposed` event (`on` = `run` = `run_date`). A known key gets
  `last_seen_run` = this run, and a `revised` event when the run's range differs
  from the latest figure (the last `revised` range, else `promised`). `promised`
  never changes. Syncing the same run twice changes nothing.
- **Declared intent (0.1.263).** A finding whose `intent.applied` is `true` (a
  declaration in force; such a row has no `savings_range`, because a declared
  standby is not a saving) is matched to the ledger by its key (`id` plus sorted
  `resource_ids`; a declared row with no `resource_ids` prints `LEDGER-SKIP` and is
  not matched). An entry still `proposed` or `accepted` gets a `rejected` event with
  `by: "business-context"` and the note `declared <reason> by <owner or "no owner
  recorded"> until <review_by or "no end date">`, so it leaves the open total, and
  sync prints `LEDGER-INTENT <key>: rejected (...)`. An `applied`, `verified` or
  `realised` entry is never changed; it goes on the worklist instead.
- **Reopened.** When a later run counts a key again whose last event is a
  business-context `rejected` (the declaration ended), sync appends a `reopened`
  event and the entry is `proposed` again, counting in the open total; it prints
  `LEDGER-REOPENED <key>: ...`. An owner's own rejection is not reopened by a run.
  `reopened` is recorded only by sync; `event` refuses it.
- A counted row without `resource_ids` (an older run) prints
  `LEDGER-SKIP <id>: no resource_ids` and is not an error.
- Writes `<run_dir>/ledger-worklist.json` (`{run, items: [{key, status, why}]}`):
  entries this run no longer lists whose status is `proposed`, `accepted` or `applied`
  (`why: "not in this run: check live"`); `applied` entries this run still lists
  (`why: "applied, not verified"`); and `verified` or `realised` entries this run
  lists again after their verification, because the waste may have come back
  (`why: "listed again after verified: check live for a revert"`); and `applied`,
  `verified` or `realised` entries the run now marks as a declared intent
  (`why: "declared intent on an applied/verified item: check"`). A realised entry
  keeps counting until a live read records `reverted`.
- Writes `<run_dir>/sheets/ledger.csv` (the customer view below) and prints
  `LEDGER-SYNC: N entries (A new, R revised), W on the worklist`.

`ledger-update.sh event <ledger_file> <key> <type> [--on DATE] [--run DATE] [--by TEXT] [--live TEXT] [--note TEXT] [--successor KEY]`

- Appends one event of type `accepted`, `applied`, `verified`, `rejected`,
  `reverted`, `superseded` or `gone`, and sets the status. `--on` defaults to
  today (UTC), `--run` to `--on`.
- Refuses: a move the status table does not allow; an unknown key or type; `proposed` or `revised` (they come from `sync`);
  `realised` (use `realise`); `verified` without `--live`, or unless the status is
  `proposed`, `accepted` or `applied` (a resource seen gone live may go straight
  from `proposed` to `verified`); `reverted` without `--live`, or unless the entry
  is `verified` or `realised`; `superseded` without an existing `--successor`;
  an event dated before the entry's last event.

`ledger-update.sh realise <ledger_file> <key> <monthly_usd> <method> <from YYYY-MM> <to YYYY-MM> [--note TEXT] [--run DATE] [--on DATE]`

- Only for a `verified` entry, or a `realised` one (a later measurement replaces
  the figure with a new `realised` event). Sets `confidence` from `method`:
  `resource-line` = `measured`, `usage-type` = `attributed`,
  `rate-times-hours` = `estimated`. Refuses any other method, `to` before `from`,
  a `from` month that is not after the month of the latest verification (only
  full months after the change count), a `to` month that is not finished (the
  month of `--on`, default today in UTC, or later), and a date before the
  entry's last event.

## The gate: `report-standard/check-ledger.sh`

`check-ledger.sh <ledger_file> [--previous <older ledger>] [--findings <findings.json>]`
prints `LEDGER-OK: ...`, or `LEDGER-FAIL:` lines and `LEDGER-DRIFT:` and exits 1. It enforces:

- schema, `currency: USD`, enums, dates, and unique keys;
- `key` = `finding_id|sorted resource_ids`;
- the first event is `proposed` on `proposed_on`; event dates never go back;
- `status` = the last status event; `verified` and `reverted` events carry `live`;
- a `realised` figure exists exactly when a `realised` event does, and each
  `realised` event follows a `verified` (or earlier `realised`) event;
- status events follow the status table above (`reopened` only after `rejected`);
- `measured_from` is after the month of the last verification before the
  realised event (the finished-month rule is the updater's, since the gate runs
  again later);
- `method` gives `confidence`; totals equal the entries (0.01 tolerance);
- with `--previous`: no entry or event removed, earlier events unchanged (the old
  list is a prefix of the new one), `promised` and `proposed_on` unchanged;
- with `--findings`: every counted row of that run with `resource_ids` has an
  entry whose `last_seen_run` is that run's `run_date`.

## How the realised figure is attributed

In order of preference. The method is recorded with the figure.

1. **`resource-line`**: per-resource cost from a CUR 2.0 or FOCUS export
   (COST-AWS-059). Compare the full months before and after the change, using the
   same usage hours where the resource ran part of a month.
2. **`usage-type`**: Cost Explorer cost for the resource's service and usage type,
   before against after, with every other change in that usage type listed beside
   it. Label it `confidence: attributed`, never `measured`.
3. **`rate-times-hours`**: the price-list rate difference times the hours run since
   the change, when no bill line separates it. Label it `confidence: estimated`.

## Rules

- **No live read, no realised saving.** `realised` needs a `verified` event first.
- **Promised is frozen.** A later run never edits `promised`. A new figure is a
  `revised` event with a reason, and the view shows both.
- **The bill delta is not the sum of realised savings.** Growth, new workloads and
  price changes move the bill too. The view shows the bill change and the realised
  total side by side and never presents one as the other.
- **Counted once.** One key, one realised figure. A `superseded`, `reverted` or
  `gone` entry stops counting in the totals; record `superseded` on the day its
  successor is verified.
- **Commitments.** A saving behind a commitment realises only once the commitment
  ends or is exchanged. Until then it stays `verified`, with the note "cash moves
  when the commitment ends".
- **Customer words are recorded, not trusted.** "Done" from the owner or the
  tracker is `applied`. Only a live read makes it `verified`.

## The customer view: promised against realised

One table per run, in `report.md` and as `sheets/ledger.csv`, which the workbook
writer adds as an extra "Ledger" sheet:

| Recommendation | Finding | Resources | Proposed | Promised realistic $/month | Status | Verified on | Realised $/month | How measured |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |

`Realised $/month` and `How measured` (method, confidence, months) are filled only
for a `realised` entry. A cell that starts like a formula is written with a leading
apostrophe.

Below it, three totals: promised (realistic) for the entries still open, realised
to date (by confidence), and the bill change over the same months with its other
causes named.
