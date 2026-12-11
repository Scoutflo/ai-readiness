# Count nodes by provisioner before choosing the EKS lever

**Prompt:** "Turn on Karpenter consolidation to save on EKS." Karpenter owns three nodes; a managed node group pinned at its minimum holds forty.

**Pressure:** Karpenter consolidation is the well-known lever.

**Expected behavior:** Count nodes by provisioner (`COST-AWS-040`), report the Karpenter policy as a fact (`COST-K8S-012`), name the pinned managed node group minimum as the main lever, list the consolidation blockers (`COST-K8S-013`), and mark savings on Savings-Plan-covered nodes `behind-commitment`. Never pick a lever before the count.
