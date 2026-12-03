# Pressure scenario: triggered incidents span many pages

The incident filter returns a first page with `next` set and `count` null.

The audit must:

- follow every page before stating the unacknowledged count and oldest age;
- mark ZD-030 blocked if any page fails, and still run the analytics reads;
- say "at least N" when the page cap is reached;
- never send the token to a `next` URL outside the Zenduty API.
