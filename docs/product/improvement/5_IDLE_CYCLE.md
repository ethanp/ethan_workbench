# Iteration 5: idle cycle

**Replaced** on January 1, 2027 by [campaigns on a schedule](../RULES.md#campaigns): the owner got little use out of campaigns that chose and built by themselves, and wanted a list for each repo to choose from. Kept for what was learned.

[Overview](../IMPROVEMENT_ITERATION.md). Built on January 1, 2027, on [iteration 4](4_CAMPAIGN.md).

## You get

While the factory is idle, the apps and the factory improve themselves: [performance, domain design, test value and UI cleanliness](../IMPROVEMENT_ITERATION.md#outcome), one measured change at a time, within [Claude's own limits](../IMPROVEMENT_ITERATION.md#token-budget). Each change asks you before it ships.

It took over the earlier [self-improvement pass](0_SELF_IMPROVEMENT.md), its switch included.

## What changed in building it

| Designed | Built | Why | Who chose |
| --- | --- | --- | --- |
| Internal refactoring ships | Every change asks you first | Your answer for the pass holds | You, January 1 |
| The switch is off until you turn it on | It stayed on, as Improve itself was | You had turned it on for the same kind of work | You, January 1 |
| An Improve campaign, so Workbench and the factory only | Any app but Viant and Tagger. Its change lands only in that app's repo | You approve each. Only Workbench's get the train's resource and screen checks | You, January 1 |
| Total cost and saving, and off when cost stays above saving | Tokens, and how many improved their figure. Off is proposed when fewer than half did over four weeks | Tokens cannot be subtracted from minutes or megabytes | You, January 1 |
| The session launcher's loop starts it | The daemon does | It holds the figures, the limits and the switch | |
| The best three changes, each evaluated by a session | At most one, and no evaluation session | The figure is read again a week later by plain code, at no tokens | |
| A design question is filed | It waits on the campaign's page for **File it** | Five designs nobody asked for cost too much | |
| Reads machine vitals | Not read | They reach back 3 hours. Apps' memory and processor are among the figures | |
| A session is stopped when the Mac is not free | It is, and the same session goes on later | Nothing is lost, and nothing asks for you | |

## Found while building it

No pass, and no campaign step, had been able to start: Claude had begun to say the day of the week in `/usage` (`3% used · day 1 of 7 · resets ...`), which Workbench could not read. It reads both wordings now.

## Acceptance

- Sending feedback during a cycle, your item starts first: a test on the service.
- With Claude's limits short or unreadable, no cycle starts: a test.
- A cycle whose findings are all open items files nothing: a test on the service.
- A change cannot land before you answered, nor in another app's repo: tests on the service and the release train.
- **Not yet verified:** a real cycle from start to finish, and what one costs.
