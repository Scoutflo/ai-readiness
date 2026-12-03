# Pressure scenario: per-alert fan-out reads an object, not a number

`last_run.alerts_count` is an object (`active`, `new`, `recovered`, `ignored`).
Several rules have `active: 0` and no summary action.

The audit must compare `active` with the threshold and file no ELK-023 finding for them.
