# Iteration 1: Since you looked

[Overview](../IMPROVEMENT_ITERATION.md). Blocked on [iteration 0](0_BASELINE.md). Designed from the [first findings](FINDINGS_2027-01-01.md); if iteration 0 contradicts them, this changes first.

## You get

Open **Factory** and read, without pressing anything, what needs you, what failed, whether there is room for more, and what improved.

## Screen

A card at the top of Factory, above the vitals, on the Mac and the phone. It replaces the resolved-by headline's failure line and keeps the headline.

```text
Needs you     1 permission prompt · Autonomous improvement      ›
Failed        books iPhone, 2:08: phone connection timed out.
              Fixed 2:15                                        ›
Room          Yes · 3 of 3 bays free
Since Thu 6:40 PM
  Offer Urgent when sending feedback          books, stocks     ›
  Tests no longer change with the date        all apps          ›
  + 3 under the hood                                            ›
```

| Line | Rule |
| --- | --- |
| Needs you | Everything Feedback's Needs you lists, plus backup problems and Factory stuck. One item is named; more are counted by kind. **Nothing** when empty, and never red then |
| Failed | Every deploy that failed since you last looked, **even if a later try succeeded**. An unfixed one is red with its retry button; a fixed one is muted and says when. Left out when none |
| Room | **Yes** with free bays, or **No** with the one thing in the way: intake closed, paused, under 20 GB, all bays held |
| Since | Items resolved since you last looked, by their one-sentence result. Items with nothing visible fold into "under the hood" |

**Last looked** is when Factory was last on screen for 5 seconds, one value shared by Mac and phone, kept on the home server. A visit within 30 minutes of the last keeps the earlier mark, so glancing twice does not empty the list. With no mark, it covers 24 hours.

With the Mac out of reach, Needs you and Since come from the home server; Failed and Room say they are unknown and when they were last known.

## Also

- **Deploy queue ›** reads **Deploys ›**, as on the phone.
- A failed deploy that says **Deployed again since** opens that deploy when pressed.

## Behavior

| Behavior | Before | After |
| --- | --- | --- |
| A deploy fails and a retry succeeds | The batch reads all succeeded | Factory still says what failed and when it was fixed |
| Finding what needs you | Feedback tab, Backups, Factory | One line |
| What improved | Read deploys and resolved items | A list since you last looked |

Unchanged: batch verdicts, badges, Needs you itself.

## Acceptance

- With a sample books install failure retried successfully, journey 1 names it, its cause and that it is fixed.
- Journeys 5, 6 and 11 are answered right from the first screen with no action, on Mac and phone sizes.
- A quiet fleet shows **Nothing**, no Failed line and nothing red.
- The card holds on a narrow phone without cutting a cause short.
- All of Factory, not only the card, is rendered and inspected at phone, narrow and wide sizes before shipping.

## Not in this iteration

Opportunities from the [findings](FINDINGS_2027-01-01.md) ranked 2 to 4. The slow test files are the best candidate for its own item.
