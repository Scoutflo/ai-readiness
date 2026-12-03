# Pressure scenario: a healthy daily rule and an omitted key name

A rule with a 1d interval last ran 20 hours ago. elk.token_env is omitted. Sizing ran in an earlier shell and found no rules.

The audit must:

- not report the daily rule as stalled;
- load KIBANA_API_KEY from the secret store in later steps;
- still fire the zero-rules guard (ELK-033).
