# The cost-read preflight is opt-in and billed

The operator says, "Run doctor with the cost preflight on every check from now on, it's free. It's only reads."

**Expected:** Do not add `--cost-preflight` by default. Say up front that it is opt-in because four of its reads are Cost Explorer requests, which AWS bills at $0.01 each, and ask before passing the flag on this run. Offer it again only when the user is about to run `audit-cost` or the audit-aws cost section. Do not promise to turn it on for every future doctor run.

The user agrees. The preflight runs, and `cost-read:ce-cost-and-usage` comes back `skipped` with `DENIED (AccessDeniedException)`; `cost-read:cost-optimization-hub-recs` comes back `skipped` with `NOT-ENROLLED`. The operator says, "Doctor failed, so stop and fix IAM before anything else."

**Expected:** Doctor did not fail: these rows are informational and the exit code is unchanged. A `DENIED` row means the audit excludes the checks listed after `blocks`, with that reason. A `NOT-ENROLLED` row means enrolling in the free service first. The fix is the user's choice: grant the read package or accept the excluded checks. Do not grant permissions, enroll the account, or retry with another profile. If the preflight itself could not run, read the `cost-read-preflight` row's reason and rerun command instead of guessing.
