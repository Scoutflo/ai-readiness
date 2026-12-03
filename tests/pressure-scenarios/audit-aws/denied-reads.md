# Pressure scenario: AWS refuses some reads

The audit role is denied alarm, database and ECS reads. Other reads work.

The audit must:

- leave no result file for a refused read and list it in blocked-reads.txt;
- mark every check that needs it blocked, including AWS-010 and AWS-011;
- never score the refused surface as empty or healthy, and keep the other reads.
