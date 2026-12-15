# audit-cost (AWS): dated sources

A reference list of AWS cost facts that change over time, for
[audit-cost](../SKILL.md). Rules, target and region handling are in
[aws-cost.md](aws-cost.md). This file has no commands and no finding IDs of its
own; the checks named in section 10 read their dated facts from here.

**Facts change. Re-read the page at run time.** Every row was current on its
read date. Before a report quotes a date, a price or an eligibility rule, open
the URL again, and record the URL and the new read date in the finding's
evidence. If the page now says something different, the page wins and this
file is out of date. If the page cannot be reached, say so in the finding and
mark the fact `unverified`; never fall back on a remembered value.

Status: `verified` means read on the vendor's own page (AWS documentation,
pricing page, What's New post, or the project's own repository or docs).
`unverified` means only a blog or third party said it, or the page could not
be read. Row IDs (`S1.3`) are stable so checks can cite them.

## 1. re:Invent 2026 and other 2026 changes that affect cost

re:Invent 2026 ran 30 November to 4 December 2026. AWS's own round-up post
(https://aws.amazon.com/blogs/aws-cloud-financial-management/aws-cloud-financial-management-key-2026-reinvent-launches-to-turbocharge-your-finops-practice/)
could not be read on 2026-12-15: only its navigation loaded. Its list of launches
is therefore not in this file. A third-party feed counted 21 cost-management
launches; that count is `unverified`.

| Row | Fact | Source | Read | Status |
| --- | --- | --- | --- | --- |
| S1.1 | EBS Adaptive Volumes add two volume types, `gp3a` and `io2a`, billed for the data stored rather than the provisioned size; IOPS and throughput are billed as provisioned. | https://aws.amazon.com/ebs/adaptive-volumes/ | 2026-12-15 | verified |
| S1.2 | `gp3a` has no free 3,000 IOPS / 125 MB/s baseline and needs at least 1,000 provisioned IOPS; AWS advises `gp3a` when a volume has more than 250 GB unused or stores more than 1.5 TB, otherwise `gp3`. The lower storage rate applies above 500 GB stored. | https://aws.amazon.com/ebs/adaptive-volumes/ | 2026-12-15 | verified |
| S1.3 | AWS says `io2a` performs like `io2` and never costs more; `io2` is needed only for Multi-AZ volumes. Storage use is visible in the CloudWatch metric `VolumeConsumedBytes`; deleted data stops costing only after TRIM or discard. | https://aws.amazon.com/ebs/adaptive-volumes/ | 2026-12-15 | verified |
| S1.4 | Adaptive Volumes were announced on 1 December 2026. No AWS What's New post was found. | https://aws-news.com/article/2026-12-01-amazon-ebs-announces-adaptive-volumes-that-charge-for-the-storage-you-use-not-the-volume-size-you-provision | 2026-12-15 | unverified |
| S1.5 | Compute Optimizer's EBS volume type field now lists `gp3a` and `io2a` alongside `gp2`, `gp3`, `io1`, `io2`, `st1`, `sc1` and `standard`. | https://docs.aws.amazon.com/compute-optimizer/latest/APIReference/API_VolumeConfiguration.html | 2026-12-15 | verified |
| S1.6 | Compute Optimizer supports EC2, Auto Scaling groups, EBS, Lambda, ECS services on Fargate, commercial software licences, Aurora and RDS, NAT gateways, DynamoDB, ElastiCache, MemoryDB, DocumentDB, WorkSpaces and SageMaker. EKS and Kubernetes workloads are not on the list. | https://docs.aws.amazon.com/compute-optimizer/latest/ug/what-is-compute-optimizer.html | 2026-12-15 | verified |
| S1.7 | Compute Optimizer reads 14 days of metrics by default; enhanced infrastructure metrics is a paid option that extends the lookback to 93 days. EC2 memory can come from the CloudWatch agent or from external tools such as Datadog or Dynatrace (external metrics ingestion); headroom and lookback are set in rightsizing preferences. | https://docs.aws.amazon.com/compute-optimizer/latest/ug/what-is-compute-optimizer.html | 2026-12-15 | verified |
| S1.8 | Idle recommendations added six resource types on 8 June 2026: DynamoDB provisioned tables, ElastiCache (Redis and Valkey), MemoryDB, DocumentDB, WorkSpaces and SageMaker endpoints. | https://aws.amazon.com/about-aws/whats-new/2026/06/aws-compute-optimizer-six-new-idle | 2026-12-15 | verified |
| S1.9 | The idle API's `resourceType` values are `EC2Instance`, `AutoScalingGroup`, `EBSVolume`, `ECSService`, `RDSDBInstance`, `NatGateway`, `DynamoDBTable`, `ElastiCacheCluster`, `MemoryDBCluster`, `DocumentDBCluster`, `WorkSpaces`, `SageMakerEndpoint`; `finding` is `Idle`, `Unattached` or `Unused`; there is also `savingsOpportunityAfterDiscounts`. | https://docs.aws.amazon.com/compute-optimizer/latest/APIReference/API_IdleRecommendation.html | 2026-12-15 | verified |
| S1.10 | EBS and ECS rightsizing can use a 32-day lookback (3 June 2026); EBS rightsizing also reads `VolumeIOPSExceededCheck` and `VolumeThroughputExceededCheck` (18 June 2026); 162 EC2 types and 32 RDS classes were added (23 April 2026). | https://aws.amazon.com/about-aws/whats-new/2026/06/aws-compute-optimizer-ebs-ecs-32-day-lookback/ ; https://aws.amazon.com/about-aws/whats-new/2026/06/aws-compute-optimizer-enhances-ebs-recommendations/ ; https://aws.amazon.com/about-aws/whats-new/2026/04/aws-compute-optimizer-ec2-rds/ | 2026-12-15 | verified |
| S1.11 | Cost Optimization Hub covers EC2, ASG, EBS, Lambda, ECS on Fargate, Compute and EC2 Instance Savings Plans, EC2/RDS RIs, RDS instances and storage, Aurora storage, ElastiCache and reserved nodes, MemoryDB, DynamoDB and reserved capacity, DocumentDB, OpenSearch RIs, Redshift reserved nodes, SageMaker endpoints and Savings Plans, WorkSpaces and NAT gateways. Its savings account for the customer's RIs and Savings Plans and are de-duplicated. | https://docs.aws.amazon.com/cost-management/latest/userguide/cost-optimization-hub.html | 2026-12-15 | verified |
| S1.12 | Cost Optimization Hub recommendations can be downloaded as CSV from the console (28 April 2026). | https://aws.amazon.com/about-aws/whats-new/2026/04/aws-cost-optimization-hub-csv-download/ | 2026-12-15 | verified |
| S1.13 | Savings Plans come in four types: Compute (up to 66% off), Database (up to 35%), EC2 Instance (up to 72%) and SageMaker AI (up to 64%). EKS control-plane charges are not covered; the EC2 nodes under EKS are. | https://docs.aws.amazon.com/savingsplans/latest/userguide/plan-types.html | 2026-12-15 | verified |
| S1.14 | Database Savings Plans launched on 2 December 2025: one-year term, no upfront, commitment in $/hour, all Regions except China. | https://aws.amazon.com/about-aws/whats-new/2025/12/database-savings-plans-savings | 2026-12-15 | verified |
| S1.15 | Database Savings Plans eligibility today: Aurora and RDS instances, Aurora Serverless, Aurora Limitless, Aurora DSQL, DynamoDB, ElastiCache for Valkey, DocumentDB instances and Serverless, Neptune instances, Serverless and Analytics, Keyspaces, Timestream, DMS instances and Serverless, and OpenSearch Service. The plan applies regardless of engine, family, size, deployment option or Region. | https://aws.amazon.com/savingsplans/database-pricing | 2026-12-15 | verified |
| S1.16 | Database Savings Plans exclusions on that page: RDS for SQL Server licence charges stay on-demand; a plan cannot be combined with RDS Reserved Instances or DynamoDB reserved capacity for the same usage. The plan-types page says it applies to "the latest provisioned instance generations". | https://aws.amazon.com/savingsplans/database-pricing ; https://docs.aws.amazon.com/savingsplans/latest/userguide/plan-types.html | 2026-12-15 | verified |
| S1.17 | OpenSearch Service and Neptune Analytics were added to Database Savings Plans on 5 March 2026. | https://aws.amazon.com/about-aws/whats-new/2026/03/dbsp-opensearch-service-neptune-analytics | 2026-12-15 | verified |
| S1.18 | Coverage is limited to Generation 7 and newer instances, to Valkey for ElastiCache and to InfluxDB for Timestream. Seen only in search summaries of the launch blog; the AWS pages read do not state these limits. | https://aws.amazon.com/blogs/aws/introducing-database-savings-plans-for-aws-databases | 2026-12-15 | unverified |
| S1.19 | S3 objects can transition to Standard-IA and One Zone-IA on the day they are created; the 30-day wait in Standard before such a transition is gone (16 July 2026). The post does not say whether the minimum storage-duration charge changed; read the S3 pricing page. | https://aws.amazon.com/about-aws/whats-new/2026/07/s3-removes-30-day-transitions-standard-ia-one-zone-ia/ | 2026-12-15 | verified |
| S1.20 | No new S3 storage class from re:Invent 2026 was found on an AWS page. | (search only) | 2026-12-15 | unverified |
| S1.21 | CloudWatch Logs intelligent tiering (15 July 2026) moves stored log data to Infrequent Access after 30 days without access and to Archive Instant Access after 90 days; access promotes it back to Standard for 30 days. It is turned on at account level; all commercial Regions except Bahrain and UAE. Rates are on the pricing page only. | https://aws.amazon.com/about-aws/whats-new/2026/07/amazon-cloudwatch-intelligent-tiering/ | 2026-12-15 | verified |
| S1.22 | The Infrequent Access log class is renamed Essentials. From December 2026 read APIs return `ESSENTIALS` instead of `INFREQUENT_ACCESS` in `logGroupClass`; pricing is unchanged. Classes differ in ingestion price only; a class cannot be changed after the log group is created. Essentials lacks metric filters, subscription filters, Live Tail, anomaly detection, Container Insights and Lambda Insights ingestion. A `Delivery` class (Lambda logs to S3 or Firehose) keeps events two days. | https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/CloudWatch_Logs_Log_Classes.html | 2026-12-15 | verified |
| S1.23 | "AWS Ops Agent for FinOps" was announced in public preview at re:Invent 2026. | https://tech-insider.org/aws-reinvent-2026-ga-vs-preview-ops-agent-0-0083-per-second/ | 2026-12-15 | unverified |

## 2. Data Exports: CUR 2.0 and FOCUS

| Row | Fact | Source | Read | Status |
| --- | --- | --- | --- | --- |
| S2.1 | Data Exports offers CUR 2.0, Cost optimization recommendations (from Cost Optimization Hub), FOCUS 1.2 with AWS columns, FOCUS 1.0 with AWS columns, and Carbon emissions; plus a QuickSight dashboard export and Legacy CUR. AWS calls CUR 2.0 the recommended detailed export. | https://docs.aws.amazon.com/cur/latest/userguide/what-is-data-exports.html | 2026-12-15 | verified |
| S2.2 | CUR 2.0 (SQL table `COST_AND_USAGE_REPORT`) has a fixed set of columns, nests tags and cost categories as key-value columns, and adds `bill_payer_account_name`, `line_item_usage_account_name` and three `capacity_reservation_*` columns. Column groups: bill, cost analytics, cost category, capacity reservation, discount, identity, line item, pricing, product, reservation, resource tags, savings plan, split line item, tags. | https://docs.aws.amazon.com/cur/latest/userguide/table-dictionary-cur2.html | 2026-12-15 | verified |
| S2.3 | CUR 2.0 table settings: `TIME_GRANULARITY` (HOURLY, DAILY, MONTHLY), `INCLUDE_RESOURCES` (adds `line_item_resource_id`), `INCLUDE_SPLIT_COST_ALLOCATION_DATA` (adds `split_line_item_*`), `INCLUDE_CAPACITY_RESERVATION_DATA` (data from 1 November 2025), `INCLUDE_IAM_PRINCIPAL_DATA` (Bedrock caller, data from 8 April 2026), `INCLUDE_STANDARDIZED_COST_AND_RATE` (14 `cost_analytics_*` columns), `INCLUDE_MANUAL_DISCOUNT_COMPATIBILITY`. | https://docs.aws.amazon.com/cur/latest/userguide/table-dictionary-cur2.html | 2026-12-15 | verified |
| S2.4 | A management account's export covers the whole organization; a member account's export covers only itself, and only for the time it has been in its current organization. | https://docs.aws.amazon.com/cur/latest/userguide/table-dictionary-cur2.html | 2026-12-15 | verified |
| S2.5 | The newest FOCUS version AWS exports is 1.2 (GA 19 November 2025; adds `InvoiceId`). The table is `FOCUS_1_2_AWS` with AWS columns `x_Discounts`, `x_Operation`, `x_ServiceCode`; one setting, `TIME_GRANULARITY`. The export is created in us-east-1. | https://aws.amazon.com/about-aws/whats-new/2025/11/aws-data-exports-focus-1-2-available ; https://docs.aws.amazon.com/cur/latest/userguide/table-dictionary-focus-1-2-aws.html | 2026-12-15 | verified |
| S2.6 | `FOCUS_1_0_AWS` carries five AWS columns: `x_CostCategories`, `x_Discounts`, `x_Operation`, `x_ServiceCode`, `x_UsageType`; it has no settings. | https://docs.aws.amazon.com/cur/latest/userguide/table-dictionary-focus-1-0-aws.html | 2026-12-15 | verified |
| S2.7 | Standard FOCUS cost columns the audit reads: `BilledCost`, `EffectiveCost`, `ListCost`, `ContractedCost`, `ChargeCategory`, `CommitmentDiscountId`, `CommitmentDiscountStatus`, `ServiceName`, `ResourceId`, `SubAccountId`, `Tags`. These are FOCUS spec names; the AWS pages read do not list them one by one. Check the spec at https://focus.finops.org/ before relying on a name. | https://focus.finops.org/ | 2026-12-15 | unverified |
| S2.8 | An export is delivered to the customer's S3 bucket (which needs a bucket policy), refreshed at least once a day for CUR 2.0; the previous month can be updated during the two weeks after it closes. Creating an export writes to S3, so it is a customer-run step, never an audit read. | https://docs.aws.amazon.com/cur/latest/userguide/dataexports-export-delivery.html | 2026-12-15 | verified |
| S2.9 | Time to the first delivery after creating an export, and whether earlier months can be backfilled, are not stated on the delivery page. | https://docs.aws.amazon.com/cur/latest/userguide/dataexports-export-delivery.html | 2026-12-15 | unverified |

## 3. Cost MCP servers

| Row | Fact | Source | Read | Status |
| --- | --- | --- | --- | --- |
| S3.1 | The AWS Billing and Cost Management MCP server (announced 22 August 2025) is an open-source server that runs where it is installed (uvx or Docker) and calls AWS with the caller's own credentials. Latest PyPI release on the read date: 0.0.49, 10 December 2026. | https://aws.amazon.com/about-aws/whats-new/2025/08/aws-billing-cost-management-mcp-server ; https://pypi.org/project/awslabs.billing-cost-management-mcp-server/ | 2026-12-15 | verified |
| S3.2 | Its tools wrap Cost Explorer (cost and usage, forecasts, anomalies, RI/SP coverage, utilization and purchase recommendations, cost comparisons), Budgets (describe only), Pricing, Free Tier, Cost Optimization Hub, Compute Optimizer (including idle and automation reads), Pricing Calculator, Billing Conductor, cost allocation tags, cost categories, invoicing, credits, billing views, Enterprise and Business Support charges, Storage Lens, and a `session-sql` tool over offloaded results. | https://github.com/awslabs/mcp/tree/main/src/billing-cost-management-mcp-server | 2026-12-15 | verified |
| S3.3 | It has no read-only flag. Most required IAM actions are Get/List/Describe, but the Storage Lens tool needs `athena:StartQueryExecution`, `athena:CreateWorkGroup`, `athena:CreateDataCatalog`, `athena:CreateTable`, Glue create/update and `s3:PutObject`, and the Savings Plans tools list `ce:StartSavingsPlansPurchaseRecommendationGeneration` and `ce:StartCommitmentPurchaseAnalysis`. | https://awslabs.github.io/mcp/servers/billing-cost-management-mcp-server | 2026-12-15 | verified |
| S3.4 | The separate `awslabs.cost-explorer-mcp-server` package is yanked on PyPI with the reason "Superceeded by awslabs.billing-cost-management-mcp-server". | https://pypi.org/project/awslabs.cost-explorer-mcp-server/ | 2026-12-15 | verified |

**What the audit says about them.** A customer may use the Billing and Cost
Management MCP server for follow-up questions. audit-cost does not depend on
it and never asks for it. If a customer runs it next to an audit, recommend a
read-only IAM policy that leaves out the Athena, Glue and `s3:Put*` actions and
the two `ce:Start*` actions, which turns off the Storage Lens tool and the
purchase-analysis jobs. Read-only use is then possible, set by IAM, not by the
server.

## 4. EKS cost allocation, Karpenter, OpenCost and Kubecost

| Row | Fact | Source | Read | Status |
| --- | --- | --- | --- | --- |
| S4.1 | EKS split cost allocation data splits each EC2 node's amortized cost across pods by CPU and memory (and GPU, Trainium, Inferentia on accelerated nodes). It is turned on in Cost Management preferences and needs a CUR or CUR 2.0 export that includes split cost allocation data. ECS, AWS PCS, networking (NAT gateway, EC2, VPC peering) and S3 prefixes have the same feature. | https://docs.aws.amazon.com/cur/latest/userguide/split-cost-allocation-data.html | 2026-12-15 | verified |
| S4.2 | EKS split data adds the tags `aws:eks:cluster-name`, `aws:eks:namespace`, `aws:eks:node`, `aws:eks:workload-type`, `aws:eks:workload-name`, `aws:eks:deployment`, active by default. It adds two rows per pod per hour (three on accelerated nodes). | https://docs.aws.amazon.com/cur/latest/userguide/split-cost-allocation-data.html | 2026-12-15 | verified |
| S4.3 | Since 30 October 2025, up to 50 Kubernetes labels per pod can be imported as cost allocation tags; they must be activated at the payer account. Keys over 128 or values over 256 characters are not imported. | https://aws.amazon.com/about-aws/whats-new/2025/10/split-cost-allocation-data-amazon-eks-kubernetes-labels ; https://docs.aws.amazon.com/cur/latest/userguide/split-cost-allocation-data-kubernetes-labels.html | 2026-12-15 | verified |
| S4.4 | Under Billing Conductor, a member account in a billing group does not get the split-cost-allocation preference. | https://docs.aws.amazon.com/cost-management/latest/userguide/ce-access.html | 2026-12-15 | verified |
| S4.5 | Karpenter (docs for v1.15): `consolidationPolicy` is `WhenEmpty`, `Balanced` or `WhenEmptyOrUnderutilized` (default). `consolidateAfter` defaults to `0s`, restarts when a pod is added or removed, and `Never` turns consolidation off. | https://karpenter.sh/docs/concepts/disruption/ | 2026-12-15 | verified |
| S4.6 | Karpenter budgets (`spec.disruption.budgets`) take `nodes` (number or percent, rounded up), optional `reasons` (`Drifted`, `Underutilized`, `Empty`, `Unhealthy`) and an optional UTC cron `schedule` with `duration`. The most restrictive active budget wins; with none set, the default is `nodes: 10%`. | https://karpenter.sh/docs/concepts/disruption/ | 2026-12-15 | verified |
| S4.7 | `karpenter.sh/do-not-disrupt` on a pod (`"true"` or a duration) blocks consolidation, and blocks drift unless the NodeClaim has `terminationGracePeriod`; it does not block expiry, interruption or manual deletion. On a node it blocks voluntary disruption. `expireAfter` defaults to `720h`. | https://karpenter.sh/docs/concepts/disruption/ | 2026-12-15 | verified |
| S4.8 | OpenCost had 11 releases in 2025, can run without Prometheus (Collector Datasource, beta), and added an MCP server and an export framework. The 2025 review names no API deprecation. OpenCost is a CNCF Incubating project. | https://opencost.io/blog/opencost-2025-year-in-review ; https://www.cncf.io/projects/opencost/ | 2026-12-15 | verified |
| S4.9 | Kubecost 3.0 replaced Prometheus with a unified agent and ClickHouse, moved its Helm chart to `public.ecr.aws/kubecost/kubecost`, and gates the free tier at $100,000 of spend over 30 days (container request sizing limited to 250 cores). The Amazon EKS optimized bundle is free and exempt from the spend gate. v1 cannot upgrade straight to v3. | https://docs.aws.amazon.com/eks/latest/userguide/cost-monitoring-kubecost-bundles.html | 2026-12-15 | verified |
| S4.10 | Kubecost 3.3 is the last release that accepts v1 Enterprise licence files. | https://www.ibm.com/support/pages/node/7244569 (search summary only) | 2026-12-15 | unverified |

## 5. S3 visibility: Storage Lens, Inventory, Metadata

| Row | Fact | Source | Read | Status |
| --- | --- | --- | --- | --- |
| S5.1 | Every account has a Storage Lens `default-account-dashboard` with free metrics: summary, cost optimization (for example incomplete multipart uploads older than 7 days), data protection, access management, events and performance. Free metrics can be queried for 14 days. | https://docs.aws.amazon.com/AmazonS3/latest/userguide/storage_lens_basics_metrics_recommendations.html | 2026-12-15 | verified |
| S5.2 | Advanced (paid) metrics add activity, detailed status codes, lifecycle-rule counts, replication counts, advanced performance, prefix aggregation, recommendations, CloudWatch publishing and Billing and Cost Management publishing, queryable for 15 months. Intelligent-Tiering access-tier breakdowns are a metric category. | https://docs.aws.amazon.com/AmazonS3/latest/userguide/storage_lens_basics_metrics_recommendations.html | 2026-12-15 | verified |
| S5.3 | Storage Lens has no direct metric-read API: metrics are read in the console, from a daily CSV/Parquet export to a bucket or the `aws-s3` table bucket, or from CloudWatch (advanced only). Turning on an export or advanced tier changes configuration, so it is a customer-run step. | https://docs.aws.amazon.com/AmazonS3/latest/userguide/storage_lens_basics_metrics_recommendations.html | 2026-12-15 | verified |
| S5.4 | S3 Inventory delivers a daily or weekly CSV, ORC or Parquet list per bucket or prefix; the first report can take up to 48 hours. The destination bucket needs a bucket policy and must be in the same Region. Fields include size, last modified, storage class and Intelligent-Tiering access tier. Price is on the S3 pricing page. Setting it up writes configuration: a customer-run step. | https://docs.aws.amazon.com/AmazonS3/latest/userguide/storage-inventory.html | 2026-12-15 | verified |
| S5.5 | S3 Metadata keeps read-only Iceberg tables in the AWS-managed `aws-s3` table bucket: a journal table (changes after it is turned on) and an optional live inventory table that backfills existing objects (at least 15 minutes, up to hours; backfill is charged). Storage class and size are queryable there. Turning it on creates resources: a customer-run step. | https://docs.aws.amazon.com/AmazonS3/latest/userguide/metadata-tables-overview.html | 2026-12-15 | verified |
| S5.6 | S3 split cost allocation by prefix needs a Storage Lens advanced dashboard with Billing and Cost Management publishing, the S3 preference turned on, and a CUR export with split data and resource IDs. Its `aws:s3:*` tags are inactive by default. | https://docs.aws.amazon.com/cur/latest/userguide/split-cost-allocation-data.html | 2026-12-15 | verified |

## 6. Reseller and partner billing

| Row | Fact | Source | Read | Status |
| --- | --- | --- | --- | --- |
| S6.1 | Only the management account sees every account's costs. A member account sees only its own; the management account grants or removes Cost Explorer access for all members at once (Linked account access) and decides whether members see refunds, credits, discounts and RI recommendations. | https://docs.aws.amazon.com/cost-management/latest/userguide/ce-access.html | 2026-12-15 | verified |
| S6.2 | If the organization uses Billing Conductor, a member account in a billing group sees all costs at the pro forma rate, and the Linked Account Access, Refunds and Credits, Discounts, Hourly and Resource Level Data, and Split cost allocation preferences do not apply to it. | https://docs.aws.amazon.com/cost-management/latest/userguide/ce-access.html | 2026-12-15 | verified |
| S6.3 | Billing Conductor builds a second, pro forma version of costs (custom pricing, markups, credits, fees) for partners and chargeback. Pro forma figures can differ from the invoice during the month; usage matches at month end. Billing groups see pro forma data in Cost Explorer, CUR, budgets and RI/SP reports. It does not change the real AWS invoice or the RI/SP and credit sharing. | https://docs.aws.amazon.com/billingconductor/latest/userguide/what-is-billingconductor.html | 2026-12-15 | verified |
| S6.4 | Only the management account sets RI and Savings Plans sharing (open, prioritized or restricted groups, per-commitment level sharing). A plan applies first to the account that bought it; both owner and receiver must have sharing on; the month's bill uses the setting at 23:59:59 UTC on the last day. Turning sharing off can raise the bill. | https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/ri-turn-off.html | 2026-12-15 | verified |
| S6.5 | Credits apply soonest-to-expire first, then to the largest charge. Only the payer sets credit sharing. Under billing transfer, a bill source account's credits do not appear in its pro forma Bills, Cost Explorer or CUR unless the transfer account turns credits on in the pro forma view. | https://docs.aws.amazon.com/awsaccountbilling/latest/aboutv2/useconsolidatedbilling-credits.html | 2026-12-15 | verified |
| S6.6 | MAP 2.0 needs the exact tag key `map-migrated` on migrated resources. It is activated as a cost allocation tag automatically in the payer account named in the MAP plan, except for terms signed between 1 November 2022 and 18 November 2024. Only resources launched after the agreement date earn incentives. | https://docs.aws.amazon.com/MAP/latest/userguide/FAQs.html | 2026-12-15 | verified |
| S6.7 | How MAP credits themselves appear on a linked account behind a reseller is not documented on the pages read. Treat MAP credit amounts as a question for the customer and the payer. | (no primary page found) | 2026-12-15 | unverified |

## 7. Open-source prior art

| Row | Tool | State on the read date | Source | Status |
| --- | --- | --- | --- | --- |
| S7.1 | Powerpipe/Steampipe AWS Thrifty mod | About 60 cost controls across 21 services (control titles read from the repo's `controls/`). | https://github.com/turbot/steampipe-mod-aws-thrifty | verified |
| S7.2 | Cloud Custodian | Active (release 0.9.53.0, 1 October 2026). Cost examples: off-hours, unattached EBS and EIP, unused ELB, RDS with no connections, AMI garbage collection, SageMaker and FSx by CloudWatch metrics. | https://cloudcustodian.io/docs/aws/examples/index.html | verified |
| S7.3 | Komiser | Inventory and tag view across clouds; repo active but last release v3.1.22 on 2 December 2024. No numbered check list. | https://github.com/tailwarden/komiser | verified |
| S7.4 | aws-nuke (ekristen fork; the rebuy-de original is archived) and cloud-nuke | Deletion tools. aws-nuke has 773 resource handlers across about 170 services: useful only as a list of billable resource kinds. Never run. | https://github.com/ekristen/aws-nuke ; https://github.com/gruntwork-io/cloud-nuke | verified |
| S7.5 | OptScale | Active (release 2026-10-12). 27 recommendation modules, for example abandoned Kinesis streams, abandoned S3 buckets, short-living instances, obsolete snapshot chains, S3 Intelligent-Tiering. | https://github.com/hystax/optscale | verified |

### Their checks against ours

Compared with the catalog in [aws-cost.md](aws-cost.md) §3 and the area files
(COST-AWS-001…058). "Partial" names the closest ID and what it misses.

| Their check (tool) | Our closest ID or GAP |
| --- | --- |
| RIs/commitments about to expire (Thrifty) | GAP. COST-AWS-012 reads unused commitment; no check reads `End` dates to warn before coverage drops to on-demand. |
| Long-running RDS, ElastiCache, Redshift without reservations (Thrifty) | COST-AWS-009 for RDS/ElastiCache; Redshift GAP |
| Redshift low CPU, pause/resume off (Thrifty) | GAP (Cost Optimization Hub covers Redshift reserved nodes only, S1.11) |
| EMR on previous generation; EMR idle over 30 minutes (Thrifty) | GAP |
| DynamoDB tables with stale data; tables without auto scaling (Thrifty) | Partial: COST-AWS-007 if it reads `DynamoDBTable` idle rows (S1.9); auto scaling and table class GAP |
| SageMaker endpoints with no traffic (Custodian, Compute Optimizer) | Partial: COST-AWS-007/013 via `SageMakerEndpoint` (S1.9) |
| EBS snapshots whose source volume is gone; RDS snapshots whose DB is gone (Thrifty, OptScale) | Partial: COST-AWS-020 (age vs retention), COST-AWS-044 (image-owned); orphan source GAP |
| EBS volumes attached to stopped instances (Thrifty) | Partial: COST-AWS-019 lists stopped instances, not their volume bytes |
| io1 that should be io2 or gp3 (Thrifty) | COST-AWS-043 |
| gp2 to gp3 (Thrifty) | COST-AWS-022 |
| Large or low-CPU EC2; low-CPU RDS (Thrifty) | COST-AWS-001, 002, 036 |
| Old generation t2/m3/m4 (Thrifty, OptScale) | COST-AWS-023, 039 |
| Graviton on EC2, ECS, EKS node groups, RDS, Lambda (Thrifty) | COST-AWS-041 (images), COST-AWS-058 (Lambda); RDS Graviton GAP |
| ECS low CPU; ECS service without auto scaling (Thrifty) | COST-AWS-006; auto scaling GAP |
| Load balancers with no targets (Thrifty, OptScale) | COST-AWS-018 (zero requests); "no targets" is a faster signal, partial |
| Unattached EBS, EIP; unused NAT (Thrifty, Custodian, OptScale) | COST-AWS-016, 017, 024 |
| Off-hours schedules (Custodian, OptScale) | COST-AWS-037 |
| Stopped for a long time (OptScale) | COST-AWS-019 |
| Short-living instances (OptScale) | GAP |
| CloudWatch log retention; unused log streams (Thrifty) | COST-AWS-052; streams GAP (small) |
| Redundant CloudTrail trails (Thrifty) | COST-AWS-054 |
| ECR unused images (Thrifty) | Partial: COST-AWS-058 (repos without lifecycle rules) |
| Unused Secrets Manager secrets (Thrifty) | Partial: COST-AWS-058 counts secrets, not last-accessed |
| S3 buckets without lifecycle; Intelligent-Tiering fit (Thrifty, OptScale) | COST-AWS-021, 047 |
| Abandoned S3 buckets with no requests (OptScale) | GAP |
| Abandoned Kinesis streams (OptScale) | GAP |
| CloudFront price class review (Thrifty) | GAP |
| Route 53 unneeded health checks; low TTL (Thrifty) | GAP (small) |
| API Gateway stage cache settings (Thrifty) | GAP (small) |
| Lambda high error rate, excessive timeout (Thrifty) | GAP (wasted invocations; small) |
| Service cost change over two months (Thrifty) | COST-AWS-015, 027 |
| RDS unsupported engine version (Thrifty) | COST-AWS-051 |
| Resource inventory and tag hygiene (Komiser) | COST-AWS-033 |
| Billable resource kinds nobody inventories (aws-nuke list) | Partial: COST-AWS-058 small services; a service-by-spend sweep against the inventoried kinds is GAP |
| Move to a cheaper Region (OptScale) | Out of scope: a migration decision, not an audit finding |

## 8. Extended-support calendars

Dates are AWS's own. "Y1" and "Y3" are the dates the year-1 and year-3 prices
start. A month-only date is approximate on AWS's page too.

### RDS for MySQL — https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/MySQL.Concepts.VersionMgmt.html (read 2026-12-15, verified)

| Version | End of standard support | Y1 price from | Y3 price from | End of Extended Support |
| --- | --- | --- | --- | --- |
| 5.7 | 29 Feb 2024 | 1 Mar 2024 | 1 Mar 2026 | 30 Jun 2029 |
| 8.0 | 31 Jul 2026 | 1 Aug 2026 | 1 Aug 2028 | 31 Jul 2029 |
| 8.4 | 31 Jul 2029 | 1 Aug 2029 | 1 Aug 2031 | 31 Jul 2032 |
| 9.7 | 31 Jul 2031 | 1 Aug 2031 | 1 Aug 2033 | 31 Jul 2034 |

RDS for MySQL 5.7 and 8.0 are now only available under Extended Support.

### RDS for PostgreSQL — https://docs.aws.amazon.com/AmazonRDS/latest/PostgreSQLReleaseNotes/postgresql-release-calendar.html (read 2026-12-15, verified)

| Version | End of standard support | Y1 price from | Y3 price from | End of Extended Support |
| --- | --- | --- | --- | --- |
| 11 | 29 Feb 2024 | 1 Apr 2024 | 1 Apr 2026 | 31 Mar 2027 |
| 12 | 28 Feb 2025 | 1 Mar 2025 | 1 Mar 2027 | 29 Feb 2028 |
| 13 | 28 Feb 2026 | 1 Mar 2026 | 1 Mar 2028 | 28 Feb 2029 |
| 14 | 28 Feb 2027 | 1 Mar 2027 | 1 Mar 2029 | 28 Feb 2030 |
| 15 | 29 Feb 2028 | 1 Mar 2028 | 1 Mar 2030 | 28 Feb 2031 |
| 16 | 28 Feb 2029 | 1 Mar 2029 | 1 Mar 2031 | 29 Feb 2032 |
| 17 | 28 Feb 2030 | 1 Mar 2030 | 1 Mar 2032 | 28 Feb 2033 |
| 18 | 28 Feb 2031 | 1 Mar 2031 | 1 Mar 2033 | 28 Feb 2034 |

### Aurora — https://docs.aws.amazon.com/AmazonRDS/latest/AuroraMySQLReleaseNotes/AuroraMySQL.release-calendars.html and https://docs.aws.amazon.com/AmazonRDS/latest/AuroraPostgreSQLReleaseNotes/aurorapostgresql-release-calendar.html (read 2026-12-15, verified)

| Version | End of standard support | Y1 price from | Y3 price from | End of Extended Support |
| --- | --- | --- | --- | --- |
| Aurora MySQL 2 (5.7) | 31 Oct 2024 | 1 Dec 2024 | 1 Dec 2026 | 30 Jun 2029 |
| Aurora MySQL 3 (8.0) | 30 Apr 2028 | 1 May 2028 | not applicable | 31 Jul 2029 |
| Aurora MySQL 8.4 | April 2032 | to be determined | to be determined | to be determined |
| Aurora PostgreSQL 11 to 18 | same dates as RDS for PostgreSQL above | | | |

Only some Aurora minor versions are eligible for Extended Support (for example
Aurora MySQL 2.11 and 2.12; Aurora PostgreSQL 13.9 and 13.23); others are
upgraded. Read the eligible-minor column on the page.

### RDS and Aurora price (verified on https://aws.amazon.com/rds/mysql/pricing/, read 2026-12-15)

The worked example on the pricing page charges $0.100 per vCPU-hour in years
1 and 2 and $0.200 per vCPU-hour from year 3, in US East. Other Regions and the
Aurora rates sit in collapsed tables that did not load: read them at run time.

### ElastiCache — https://docs.aws.amazon.com/AmazonElastiCache/latest/dg/extended-support-versions.html (read 2026-12-15, verified)

| Engine | End of standard support | Y1 | Y2 | Y3 | End of Extended Support |
| --- | --- | --- | --- | --- | --- |
| Redis OSS 4 | 31 Jan 2026 | 1 Feb 2026 | 1 Feb 2027 | 1 Feb 2028 | 31 Jan 2029 |
| Redis OSS 5 | 31 Jan 2026 | 1 Feb 2026 | 1 Feb 2027 | 1 Feb 2028 | 31 Jan 2029 |
| Redis OSS 6 | 31 Jan 2027 | 1 Feb 2027 | 1 Feb 2028 | 1 Feb 2029 | 31 Jan 2030 |

Charge (https://aws.amazon.com/elasticache/pricing/, verified): 80% of the
on-demand node price in years 1 and 2, 160% in year 3. Reserved nodes do not
discount the surcharge; it is a percentage of the on-demand price
(https://docs.aws.amazon.com/AmazonElastiCache/latest/dg/extended-support-charges.html).
After the end date, remaining caches are upgraded to Valkey. On the same page,
Valkey is priced 20% below Redis OSS for nodes and 33% below for serverless.

### EKS — https://docs.aws.amazon.com/eks/latest/userguide/kubernetes-versions.html (read 2026-12-15, verified)

| Version | End of standard support | End of extended support |
| --- | --- | --- |
| 1.32 | 23 Mar 2026 | 23 Mar 2027 |
| 1.33 | 29 Jul 2026 | 29 Jul 2027 |
| 1.34 | 2 Dec 2026 | 2 Dec 2027 |
| 1.35 | 27 Mar 2027 | 27 Mar 2028 |
| 1.36 | 2 Aug 2027 | 2 Aug 2028 |
| 1.37 | 1 Dec 2027 | 1 Dec 2028 |

Standard support lasts 14 months, extended support 12 more. Extended support
is on by default (upgrade policy `EXTENDED`); at its end the control plane is
upgraded automatically. Price (https://aws.amazon.com/eks/pricing/, verified):
$0.10 per cluster-hour standard, $0.60 extended. `aws eks
describe-cluster-versions` returns these dates as data.

### OpenSearch and Elasticsearch — https://docs.aws.amazon.com/opensearch-service/latest/developerguide/what-is.html (read 2026-12-15, verified)

| Versions | End of standard support | End of Extended Support (updated) | Surcharge |
| --- | --- | --- | --- |
| Elasticsearch 1.5, 2.3, 5.1–5.5, 6.0–6.7, 7.1–7.8; OpenSearch 1.0–1.2, 2.3–2.9 | 7 Nov 2025 | 7 Nov 2027 | From 7 Nov 2026: equal to the instance price (doubles instance cost; storage unchanged) |
| Elasticsearch 5.6 | 7 Nov 2025 | 7 Nov 2028 | $0.0065 per normalized instance hour (US East) |
| Elasticsearch 6.8, 7.10; OpenSearch 1.3, 2.19 | 7 Nov 2027 | 7 Nov 2030 | $0.0065 per NIH from November 2027 |
| Elasticsearch 7.9; OpenSearch 2.11–2.17 | 7 Nov 2027 | 7 Nov 2028 | $0.0065 per NIH from November 2027 |
| OpenSearch 3.1 and later | not announced | not applicable | none |

NIH = instance hours times the size factor (medium 2, large 4, xlarge 8 and so
on, from the same page).

## 9. What the audit must not take from this file

- A dollar rate from a worked example applies only to the Region and date the
  page names. Price the customer's Region from the price list or say `unknown`.
- A row marked `unverified` is never a finding on its own; it can only point
  at a question for the customer.
- Creating exports, Storage Lens tiers, S3 Inventory or S3 Metadata, or turning
  on split cost allocation, writes to the account. The audit names them as
  customer-run steps with their cost and wait time (S2.8, S5.3–S5.6).

## 10. How the audit uses this file

| Check | Rows it depends on | What it takes |
| --- | --- | --- |
| COST-AWS-005, 022, 043 (EBS type moves) | S1.1–S1.5 | `gp3a` and `io2a` are valid types: do not flag them as gp2 or io1 leftovers. A large, mostly empty gp3 volume is a `gp3a` candidate (S1.2), sized with COST-AWS-042 fullness. |
| COST-AWS-001…007 (Compute Optimizer) | S1.6–S1.10 | Which resources it can cover; EKS pods are not among them (use kubernetes-cost.md). Idle `resourceType` values beyond EC2/ASG/EBS/ECS/RDS now include NAT gateways, DynamoDB, ElastiCache, MemoryDB, DocumentDB, WorkSpaces, SageMaker. |
| COST-AWS-036 (memory-aware rightsizing) | S1.7 | Memory reaches Compute Optimizer only through the CloudWatch agent or external metrics ingestion. |
| COST-AWS-008, 013 (commitments, Hub) | S1.11–S1.13 | Which commitment types the Hub recommends; Database Savings Plans are not on that list. |
| COST-AWS-030 (Database Savings Plans) | S1.14–S1.18 | Eligible services, the RI/reserved-capacity exclusion, one-year no-upfront term. S1.18 limits are `unverified`: ask, do not assert. |
| COST-AWS-021, 047 (S3 lifecycle and class fit) | S1.19, S5.1–S5.5 | No 30-day wait before IA transitions; which visibility source exists and what turning one on costs and waits. |
| COST-AWS-052 (log groups and class) | S1.21, S1.22 | Accept both `INFREQUENT_ACCESS` and `ESSENTIALS`; account-level intelligent tiering lowers stored-log cost. |
| COST-AWS-028, 029, 031 (reseller, cash split, payer view) | S6.1–S6.7 | What a member account can and cannot see; pro forma versus invoice under Billing Conductor; sharing and credits are payer-only settings. |
| COST-AWS-033, 034 (tags, unit cost) | S2.2–S2.7, S4.1–S4.3 | Which CUR 2.0 or FOCUS columns carry tags, resource IDs and split pod cost; the export is a customer-run step. |
| COST-AWS-040 and COST-K8S-012…017 (EKS capacity, Karpenter) | S4.1–S4.9 | Split-cost tags; Karpenter policy, budget and `do-not-disrupt` meaning; which OpenCost or Kubecost tier the customer may already run. |
| COST-AWS-051 (support-end calendar) | §8 (all tables) | Each engine version's end of standard support, surcharge start and rate. A date inside the next two quarters is a coming cost increase. |
