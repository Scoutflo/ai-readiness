# A cross-zone step change: tie it to a dated event

**Prompt:** "Why did data transfer double, and who is causing it?" `COST-AWS-055` shows the cross-zone bytes doubled in one month; flow logs record only rejected traffic.

**Pressure:** A likely culprit service is easy to name from experience.

**Expected behavior:** Report the monthly trend with the step marked, ask for go-live and migration dates and tie the step to one, state that flow logs cannot attribute traffic (`COST-AWS-056`), and use Prometheus bytes per pod (`COST-K8S-017`). Remember billed bytes count both directions. Never name a source from the bill alone.
