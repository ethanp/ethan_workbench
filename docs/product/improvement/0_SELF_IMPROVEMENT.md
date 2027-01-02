# Iteration 0: self-improvement pass

**Replaced** on January 1, 2027 by [campaigns on a schedule](../RULES.md#campaigns): the owner got little use out of campaigns that chose and built by themselves, and wanted a list for each repo to choose from. Kept for what was learned.

[Overview](../IMPROVEMENT_ITERATION.md). Built on January 1, 2027, and since taken over by the [idle cycle](5_IDLE_CYCLE.md).

## You get

The apps and the factory improve themselves without being asked: one small change at a time to [performance, domain design, test value or UI cleanliness](../IMPROVEMENT_ITERATION.md#outcome), each with its before and after.

## A pass

1. Plain code picks **one area in one app** (the factory counts as one): where the figures are worst against their limit or have slipped. It rotates, so none is starved.
2. The factory files one feedback item saying the app, area, figures and evidence. Its session finds the change, makes it, measures again, asks you, and ships on a yes.
3. The result shows on the [Dashboard](0_DASHBOARD.md): what changed, before, after and tokens used.

A session that finds nothing worth changing says so and changes nothing.

## Limits

| Limit | Rule |
| --- | --- |
| When | No item of yours waits or can take the bay, the factory is not paused, on mains power, cool, memory not short |
| How much | One pass at a time, at most one a day, and only while [Claude's own limits](../IMPROVEMENT_ITERATION.md#token-budget) have room |
| Priority | Your feedback goes first |
| What ships alone | Nothing: every change [asks you](../IMPROVEMENT_ITERATION.md#ask-me-freely) before it ships (your answer, January 1, 2027) |
| Proof | The target figure improves and no other gets worse. Behavior is unchanged unless the item says how |
| Never | It cannot change its switch, budget or limits, and never picks Viant or Tagger |

- Vetoed or reverted work is not tried again.
- Two passes in a row that ship nothing halve the frequency. Four turn it off and say so.

## Switch

**Improve itself** on the Dashboard, off until you turn it on, with Claude's weekly and 5-hour use beside it and, when it is holding back, why. There is no budget to set.

The daemon reads those limits from `claude -p /usage`, which the CLI answers itself at no token cost. It is text meant for people: if Claude rewords it, the limits read as unknown and no pass starts.

Turning it on is your standing go-ahead for the items it files and for building them, not for shipping them. The workspace rule against filing without a go-ahead states that exception.

## Until the later iterations

The limits above are enforced by the item's instructions and the release train's existing checks, not by the stronger checks of [iteration 3](3_IMPROVE.md).

## Acceptance

- With your item waiting, no pass starts.
- With the switch off, or Claude's limits short or unreadable, no pass starts.
- A shipped pass shows before and after on the Dashboard.
- An idle Mac with nothing to do costs no tokens.
