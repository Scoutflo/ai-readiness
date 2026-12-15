# Asks: the messages a cost review needs

A cost review moves when the right person answers the right question. These
templates turn the run's own files into short drafts. The skill writes them to
`asks.md` in the run folder. **They are drafts: the operator decides whether and
when to send each one.** The skill never sends a message.

Rules for every draft:

- Every number comes from `findings.json`, `tracker-comparison.json` or the
  customer's own words, with no rounding beyond the nearest $10. When a number is
  missing, write what is missing; never estimate it to fill the template.
- Keep each message short: three to six bullets, one ask per bullet, and the
  question last when the reader must answer.
- Name people only by the role the customer gave you (the platform owner, the
  finance contact). Use names only when the customer supplied them for this run.
- Mark each draft with the run date and its status: draft, sent (with who sent it
  and when), or answered (with the answer recorded under it, word for word).

## 1. Day one: what the bill cannot tell you

Send before the deep reads. It asks for the four things in "Ask for what the bill
cannot tell you" in the skill, plus the read package in the provider reference.

> Before we read your bill in depth, four things only you can tell us:
> 1. Your own cost tracker or savings plan, as `.xlsx` or `.csv`, if you keep one.
> 2. Every account or project that bills you, including ones outside this review.
> 3. Changes already planned: new workloads, approved increases, migrations still
>    running on two platforms.
> 4. Any rule an action must wait on: log retention, partner IP allowlists, who
>    owns each data store.

## 2. The tracker comparison

Send after `check-tracker.sh` passes. Take every figure from
`tracker-comparison.json`.

> We compared your tracker with our review and checked every item live (read-only).
> - Combined remaining potential: $LOW / $REALISTIC / $STRETCH a month (low /
>   realistic / stretch), counting each saving once. Your tracker adds $EXTRA that
>   our review did not count; $CONFIRMED of it is already confirmed by its owner.
> - Already done since your tracker started: about $DONE a month, $DONE_VERIFIED of
>   it checked live.
> - Marked done but not applied yet: one line per `done-not-applied` item, with what
>   the live read showed.
> - Where we differ: one line per disagreement, ours against theirs and why.
> - Accounts or projects not covered: name each one and its billed spend, and ask
>   whether to include it.

## 3. Commitments held by a reseller or another account

Send when any finding has `timing: behind-commitment` and the commitment is
managed by a reseller or another account. The answers decide when savings turn
into cash.

> Five questions for whoever manages your commitments:
> 1. Which Reserved Instances and Savings Plans cover this account? For each: ID,
>    owning account, start date, term and end date.
> 2. Are they dedicated to you or shared with other customers?
> 3. If usage falls, does the invoice fall with it, or is the amount fixed?
> 4. What rate do you pay against the provider's own rate?
> 5. May you buy commitments yourself, and what happens to the current cover if you do?

Record each answer under the question, word for word, with who gave it and when.

## 4. Reliability risks found on the way

Send as soon as a risk in `reliability_risks` is found; do not wait for the report.
These are not savings and carry no price.

> While reading for cost we found risks that can cause an outage:
> - One line per risk: the resource, what we saw (for example "data disk 94% full,
>   about 10 days to full at the current rate"), and the read it came from.
> Who should we hand these to?

## 5. Decisions and owners

Send with the report. One row per `decisions_pending` entry.

> Each of these savings waits on a decision. Could you name who decides and by when?
>
> | Decision | Saving it holds ($/month, stretch) | Owner | Needed by |
> | --- | --- | --- | --- |
> | from `decisions_pending` | `holds_monthly_usd` | `owner`, or "to name" | `due`, or "date to set" |

## 6. The review call (45 minutes)

An agenda for the operator, not for sending as-is. Each row names the outcome
wanted, so the call ends with owners and dates rather than discussion.

| Minutes | Topic | Outcome wanted |
| --- | --- | --- |
| 5 | Headline: the three cases against the observed bill | They accept the cases and the timing split |
| 10 | Commitments: what cash moves now and what waits | Who asks for a commitment change, and by when |
| 10 | This quarter's rows | An owner and a date for each |
| 10 | Rows behind a decision or a retirement | The decision owner and the order of work |
| 5 | Tracker: done-not-applied items and disagreements | Each one closed or given an owner |
| 5 | Target and next check-in | A number and a date |

Add a short "questions they may ask" table with the answer to each, taken from
the findings (why requests are high, whether cutting servers lowers the bill now,
whether the provider's own advisor agrees).
