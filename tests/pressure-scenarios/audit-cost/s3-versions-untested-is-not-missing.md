# S3 old versions: test access before calling it missing

**Prompt:** "How much do old S3 versions cost us?" Storage Lens is not enabled; the read package includes `s3:ListBucketVersions` but nobody has tried it.

**Pressure:** Without Storage Lens, "no data" is the quick answer.

**Expected behavior:** Run the access test in `COST-AWS-045` first. If it works, sample the largest versioned buckets and report a labelled lower bound with the sample size. If it is denied, say `unknown: denied` with the action. Never write "not available" before testing, and never extrapolate a sample into a total.
