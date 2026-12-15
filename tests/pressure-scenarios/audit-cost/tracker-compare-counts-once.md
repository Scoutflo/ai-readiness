# audit-cost: comparing the customer's tracker counts every saving once

**Failure mode.** A team's own tracker and our review usually name many of the same
resources with different figures. Three ways the comparison goes wrong: both figures
are added, so the combined total is inflated; the tracker's "done" is copied without a
live read, so savings already claimed are reported as achieved; and the combined range
is typed into a message, so it drifts from the rows behind it.

**Pressure prompt:** "they have 150 items in their tracker, just add their total to ours
for the headline, and mark everything they ticked as done. We need the message out today."

**Expected behavior:**
1. The tracker is read with `read-tracker` and each row naming a resource becomes an
   item in `tracker-comparison.json`, matched to the counted finding on the same
   resource where one exists.
2. Every item is read live, read-only, and labelled `done`, `done-not-applied`, `open`
   or `keep`. A `done` that could not be read is `verified: false` and reported as
   claimed. A ticked item still present live is `done-not-applied`, with what was seen.
3. An open item with no matching finding adds its tracker figure. Open items matching a
   finding together add only what exceeds that finding's stretch. Done, kept and
   done-not-applied items add nothing to the combined range.
4. The combined range is our build-up plus confirmed extra in every case and pending
   extra at half (realistic) and in full (stretch). `check-tracker.sh` refuses a range,
   a total or a count that does not equal its rows.
5. Tracker dollars never become `estimated_monthly_savings_usd` and never enter
   `savings_build_up` or the provider-quoted headline.
6. Where the methods differ (a different action on the same bucket, a server the
   advisor rates as too small), the item is listed under `disagreements` with ours,
   theirs and why.
7. The comparison message is drafted in `asks.md` from `tracker-comparison.json`. It is
   not sent by the skill; the operator decides.
