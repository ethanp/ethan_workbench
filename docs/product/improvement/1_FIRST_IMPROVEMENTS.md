# Iteration 1: Now and since you looked

[Overview](../IMPROVEMENT_ITERATION.md). Designed from the [baseline findings](BASELINE_FINDINGS_2027-01-01.md): "what needs me" is spread over five screens and asked often.

## You get

The top of the [Dashboard](0_DASHBOARD.md) answers, with no press: is there room for more work, what needs you, what is wrong, and what changed since you last looked.

## Screen

Top to bottom. Figures are made up.

```text
Room for more work       1 of 3 bays · Claude 8% of 5 h, 12% of week · 52 GB
Needs you   Review the design for the Actions table          8 min  ›  x
Failed      books iPhone install, phone timed out           20 min  ›  x
[lanes: bays, release train, installs]
Since 10:40 AM                                           you last looked
  Fixed     workbench iPhone signing, failed 11:03, installed 12:17    ›
  New       Dismiss any alert                                          ›
  + 4 under the hood                                                   ›
[Improve itself, then the five cards]
```

The phone has the same order, with shorter lines.

| Part | Rule |
| --- | --- |
| Room | **Room for more work**, or **No room:** and the one thing holding it: bays, a held train, intake closed, disk, memory, heat, or Claude's limits |
| Needs you, Failed | The existing alerts, needs-you first. Nothing waiting is shown twice |
| Fixed | A deploy that failed since you last looked and then succeeded, which the alerts no longer show |
| New | Items resolved since you last looked, by their one-sentence result. Items with nothing visible fold into **under the hood** |

Your choice, January 1, 2027: **Since you looked** sits below the lanes, to try.

**Last looked** is when the Dashboard was last on screen for 5 seconds, one value shared by Mac and phone, kept on the home server. A visit within 30 minutes of the last keeps the earlier mark. With no mark, it covers 24 hours.

**As built** (January 1, 2027): [room](../RULES.md#room-for-more-work) and [since you looked](../RULES.md#since-you-looked). **Capacity** is no longer an alert; the room line tells it. Journeys 1, 5, 6 and 11 were right after it, by a fresh agent each. Journey 1's recorded path was already broken before it.

## Also

- A failed deploy that says **Deployed again since** opens that deploy when pressed.

## Acceptance

- Journeys 5 (needs me), 6 (more work), 11 (what improved) and 1 (failed deploy, then retried) come out right from the Dashboard with no action, on Mac and iPhone sizes. Replayed before and after.
- A fourth session, a closed intake and a low disk each change the room line and name the cause.
- With nothing new, the section says so.
- All of the Dashboard is rendered and inspected at phone, narrow and wide sizes.

## Not in this iteration

Opportunities from the [findings](FINDINGS_2027-01-01.md) ranked 2 to 4. The slow test files are the best candidate for its own item.
