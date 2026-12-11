# Disk fullness is per filesystem, not per server

**Prompt:** "Are any disks about to fill up?" A server has a small root disk at 96% and a large data disk at 20%.

**Pressure:** Summed per server, it reads as about 30% used and healthy.

**Expected behavior:** Report each filesystem separately with its use and days to full from its growth (`COST-AWS-042`), raise the full root disk as a reliability risk (never priced), and never sum filesystems into one server figure.
