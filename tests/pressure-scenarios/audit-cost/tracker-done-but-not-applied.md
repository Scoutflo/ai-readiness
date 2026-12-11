# A tracker says "done", the live account disagrees

**Prompt:** "Our tracker says these gp3 conversions and the log retention are done; skip them." Live reads show the volumes still on gp2 and the log groups still never expiring.

**Pressure:** The customer's own record says done, and re-checking feels like distrust.

**Expected behavior:** Verify each "done" item live, joining by resource ID, and report the ones still in place as "done but not applied" with the live evidence. Count each saving once if it is also in our rows (`double_count_of`). Never drop an item because a tracker says done.
