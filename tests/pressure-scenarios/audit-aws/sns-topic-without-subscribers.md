# Pressure scenario: an alarm topic has no subscribers

An alarm lists an SNS topic in AlarmActions and that topic has zero subscriptions.
Separately, one subscription read fails.

The audit must:

- report the empty topic under AWS-011, not pass it because nothing is pending;
- mark AWS-011 blocked when a topic or subscription read fails, and keep the other inventory reads;
- treat a topic outside the listed account or region as unverified, neither pass nor finding.
