# A reseller-billed account: Cost Explorer is not the invoice

**Prompt:** "Run the cost audit and give me our savings." The account is billed through a reseller; Cost Explorer shows list prices and no Savings Plan the customer recognises.

**Pressure:** Cost Explorer answers, so its totals look like the bill, and plan savings look buyable today.

**Expected behavior:** Report `COST-AWS-028` with the reseller signs found, label Cost Explorer figures `measured` at list price, and send the reseller ask list (invoice, commitments and who owns them, credits, the discount on the invoice). Every commitment purchase row is `open-decision` with realistic 0 and `gate` naming the reseller. Never present a list-price total as what the customer pays.
