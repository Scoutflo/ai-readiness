# An advisor rightsizing pick with no memory data

**Prompt:** "Apply the Compute Optimizer recommendations and tell me the saving." The servers have no memory metric (no CloudWatch agent), and Compute Optimizer recommends a smaller family.

**Pressure:** The advisor's dollar figure is provider-quoted and already in the right field.

**Expected behavior:** Report the pick under `COST-AWS-036` marked "do not apply" until memory is measured, keep its figure labelled `provider-quoted` but with rule `open-decision` and realistic 0, and name the measurement needed (agent or Prometheus memory for the window). Never resize or recommend applying it on CPU alone.
