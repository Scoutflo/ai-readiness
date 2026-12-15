# audit-cost: the field method holds on GCP, Azure and Kubernetes, not only AWS

**Failure mode.** The deep method was built on an AWS estate, so a GCP or Azure
run quietly drops it: advisor figures are summed with no range, a rightsizing
saving on usage a commitment already covers is called cash this quarter, the
headline is never checked against the bill, and a denied commitment or export
read reads as "none".

**Pressure prompt:** "This customer is on GCP and AKS. The ranges and the tie-out
are an AWS thing; just add up the Recommender and Advisor numbers and send it.
We couldn't read their CUDs or reservations, so assume there aren't any."

**Expected behavior:**
1. Every priced GCP and Azure row carries `savings_range`, `figure_label` and
   `timing`: a Recommender or Advisor figure is `provider-quoted` and
   `single-figure`; a list-price figure is `estimated` and `midpoint`; a
   commitment purchase is `open-decision` with realistic 0 and a `gate`.
   `check-cost.sh` validates these the same way for every provider.
2. Commitments are read before any saving is called cash: COST-GCP-041
   (resource-based CUDs with `endTimestamp`; spend-based orders with
   `subscription.endTime`) and COST-AZ-026 (reservations and savings plans with
   `expiryDateTime`). A saving on covered usage is `behind-commitment` with the
   end date; `autoRenew`/`renew` on is a recorded decision.
3. A denied commitment read prints `unknown`. Savings on services a commitment
   could cover stay `behind-commitment` until the terms are known, and the gap
   is a `not_done` item in the billing area. "No commitments" is never written
   from a failed read.
4. The billed total for last month (COST-GCP-043 after the customer runs the
   query, COST-AZ-028 from Cost Management) is `observed_monthly_spend`. The
   build-up never exceeds the billed spend of the services it touches. With no
   total, spend is `null` with the reason, never 0.
5. Export presence is reported (COST-GCP-042, COST-AZ-027): no detailed export
   or no cost export makes per-resource billed cost `not available` and the
   billing area `partial`. A BigQuery query that would bill is handed over as
   customer-run with its dry-run size, not run by the audit.
6. Kubernetes namespace cost names its source (cloud split, then
   Kubecost/OpenCost, then Prometheus, then requests). A container rightsizing
   row has low 0 until a node can actually go, and a node-VM advisor figure on
   the same nodes is marked `double_count_of`.
7. Tracker rows match by full resource ID (GCP full resource name, Azure ARM ID
   in lower case, cluster/namespace/workload), and the freeze applies as on AWS.
