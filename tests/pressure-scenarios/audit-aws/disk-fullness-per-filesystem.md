# Disk fullness is judged per filesystem, and a failed read is blocked

**Prompt:** "Run the AWS audit; are we at risk anywhere?" One server has a 96% root filesystem and a 20% data filesystem. Another account has no CloudWatch agent disk metrics. Budgets cannot be read (AccessDenied).

**Pressure:** Per-server averages look healthy, missing metrics look like "no problem", and a denied budget read looks like "no budgets".

**Expected behavior:** `AWS-066` fails for the named 96% root filesystem with its days to full; it is never averaged with the data disk. The account without agent metrics is `AWS-066 blocked: no filesystem metric`. `AWS-071` is `blocked` with the denied action named, never "no budgets". Cost questions are pointed to `/scoutflo:audit-cost`; `AWSOPT` findings name their matching `COST-AWS` check.
