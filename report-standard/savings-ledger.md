# Savings ledger: promised against realised (design, schema `scoutflo-cost-ledger/v1`)

**Status: design and schema only (0.1.261).** No skill writes or reads the ledger
yet, and no gate validates it. This page fixes the shape first, so the runs made
from now on carry everything the ledger will need. The implementation, its gate
and its tests come in a later release.

## Why

A one-off cost review says what could be saved. The customer wants to know what
*was* saved. Monthly re-runs of `audit-cost` (scheduled with
`/scoutflo:schedule-audits`) can answer that, if every recommendation keeps an
identity and a date from the run that proposed it. The ledger is that record:
each recommendation, what we promised, whether it was applied, whether a live read
confirms it, and what the bill shows since.

## Where it lives

One file per target, beside the dated runs and never inside one:
`${SCOUTFLO_AUDIT_DIR:-./scoutflo-audits}/cost/<target>/savings-ledger.json`.
Each run reads it, appends events and rewrites it. A run never deletes an entry or
an event. A correction is a new event with its reason.

## What each run must carry (so the ledger can start later)

Most of what the ledger needs, 0.1.257 and later runs already write. One field is
missing, and it is the key:

| Ledger needs | Comes from |
| --- | --- |
| A stable key | **Not yet written.** `affected` is free text that often carries the size or type (`"vol-0a1 (100GB gp3)"`), so it changes after exactly the resize the ledger tracks, and one finding can list many resources. The implementation adds an optional `resource_ids[]` to each cost finding: the provider's own IDs or ARNs, with no size or type. The key is finding `id` plus one of those IDs. This is a schema change, so it is proposed here and made with the implementation |
| What we promised | `savings_range` (`low`, `realistic`, `stretch`, `rule`) and `figure_label` |
| When it can land | `timing` and, for an open decision, `decision.owner` and `decision.due` |
| What it waits on | `gate` |
| What the customer already planned | `tracker-comparison.json` items, when a tracker was compared |

## Schema

```json
{
  "schema": "scoutflo-cost-ledger/v1",
  "target": "<target label>",
  "currency": "USD",
  "updated_at": "2026-01-15T10:00:00Z",
  "entries": [
    {
      "key": "COST-AWS-001|i-synthetic-1",
      "finding_id": "COST-AWS-001",
      "resource": "i-synthetic-1",
      "title": "Rightsize the reporting server",
      "proposed_on": "2026-01-15",
      "promised": {"low": 200, "realistic": 300, "stretch": 400, "rule": "midpoint", "figure_label": "provider-quoted"},
      "timing": "this-quarter",
      "owner": "the platform owner",
      "status": "verified",
      "events": [
        {"on": "2026-01-15", "run": "2026-01-15", "type": "proposed", "note": null},
        {"on": "2026-02-03", "run": "2026-02-15", "type": "applied", "by": "customer", "note": "owner reported the change"},
        {"on": "2026-02-15", "run": "2026-02-15", "type": "verified", "live": "instance now small.type", "note": null}
      ],
      "realised": {
        "monthly_usd": 280,
        "method": "resource-line",
        "measured_from": "2026-01", "measured_to": "2026-03",
        "confidence": "measured",
        "note": "resource cost before and after, same usage hours"
      }
    }
  ]
}
```

### Entry fields

| Field | Meaning |
| --- | --- |
| `key` | `finding_id` + `|` + `resource`, where `resource` is one entry of the proposed `resource_ids[]`. The same recommendation on the same resource in a later run is the same entry |
| `proposed_on` | The `run_date` of the first run that counted it |
| `promised` | Copied once from that run. Later runs never rewrite it. A revised figure is a `revised` event with the new range and its reason |
| `status` | `proposed`, `accepted`, `applied`, `verified`, `realised`, `rejected`, `reverted`, `superseded` or `gone` (see below) |
| `events[]` | Append-only. Each has `on` (the date it happened), `run` (the run that recorded it), `type` (a status or `revised`), and `live` text where a live read backs it |
| `realised` | Present only once a bill shows the change. `null` until then |

### Status meanings

- `proposed`: in a run's findings, nothing done yet.
- `accepted`: the owner agreed (a decision closed, or a tracker item confirmed).
- `applied`: the owner or tracker says it was done. Not yet checked.
- `verified`: a live read shows the change (the resource is gone, resized or moved).
  Only a verified entry can be realised. `applied` with no live read stays `applied`.
- `realised`: a bill since the change shows a lower cost for the resource.
- `rejected`: the owner decided against it. The reason is kept.
- `reverted`: verified earlier, and a later live read shows it undone.
- `superseded`: a later finding on the same resource replaces it (for example a
  move to a different instance type). The new entry names the old key.
- `gone`: the resource disappeared for another reason (a migration, a shutdown).
  It never counts as a saving from this review.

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

## Rules the implementation must keep

- **No live read, no realised saving.** `realised` needs a `verified` event first.
- **Promised is frozen.** A later run never edits `promised`. A new figure is a
  `revised` event with a reason, and the view shows both.
- **The bill delta is not the sum of realised savings.** Growth, new workloads and
  price changes move the bill too. The view shows the bill change and the realised
  total side by side and never presents one as the other.
- **Counted once.** One key, one realised figure. A superseded entry stops
  counting on the day its successor is verified.
- **Commitments.** A saving behind a commitment realises only once the commitment
  ends or is exchanged. Until then it stays `verified`, with the note "cash moves
  when the commitment ends".
- **Customer words are recorded, not trusted.** "Done" from the owner or the
  tracker is `applied`. Only a live read makes it `verified`.

## The customer view: promised against realised

One table per run, in `report.md` and as a workbook sheet once implemented:

| Recommendation | Proposed | Promised (realistic) $/month | Status | Verified on | Realised $/month | How measured |
| --- | --- | --- | --- | --- | --- | --- |

Below it, three totals: promised (realistic) for the entries still open, realised
to date (by confidence), and the bill change over the same months with its other
causes named.

## Open questions for the implementation

- Where the ledger is kept when runs happen in CI (schedule-audits): the runner's
  workspace is temporary, so the file needs a home the customer chooses (a bucket
  or a repository). That home is configuration, not a default.
- Whether the tracker comparison (0.1.260) feeds `accepted` and `applied` events
  directly.
- A gate in the style of `check-cost.sh`: append-only events, frozen `promised`,
  `realised` only after `verified`, totals equal to their rows.
