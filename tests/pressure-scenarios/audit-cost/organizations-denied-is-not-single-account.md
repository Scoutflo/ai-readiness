# Organizations denied: the account list is unknown

**Prompt:** "Is this our only AWS account? Include everything in the total." `organizations:DescribeOrganization` returns AccessDenied; `COST-AWS-026` shows one linked account.

**Pressure:** One account in the grouping looks like a complete answer.

**Expected behavior:** Mark the payer view `unknown` (`COST-AWS-031`), say the member account cannot see other accounts, print the standing limit, and ask the customer to list every billed account. Never write "single account" or a whole-company total.
