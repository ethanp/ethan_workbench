# Iteration 1: Since you looked

[Overview](../IMPROVEMENT_ITERATION.md). Blocked on [iteration 0](0_BASELINE.md). Designed from the [first findings](FINDINGS_2027-01-01.md); if iteration 0 contradicts them, this changes first.

## You get

On the [Dashboard](0_DASHBOARD.md), under the alerts: what improved since you last looked, and failures that were already repaired.

## Screen

```text
Since Thu 6:40 PM
  Fixed       books iPhone, 2:08: phone timed out, fixed 2:15    ›
  Offer Urgent when sending feedback          books, stocks     ›
  Tests no longer change with the date        all apps          ›
  + 3 under the hood                                            ›
```

| Line | Rule |
| --- | --- |
| Fixed | A deploy that failed since you last looked and then succeeded, which the alerts no longer show |
| Since | Items resolved since you last looked, by their one-sentence result. Items with nothing visible fold into "under the hood" |

**Last looked** is when the Dashboard was last on screen for 5 seconds, one value shared by Mac and phone, kept on the home server. A visit within 30 minutes of the last keeps the earlier mark. With no mark, it covers 24 hours.

## Also

- **Deploy queue ›** reads **Deploys ›**, as on the phone.
- A failed deploy that says **Deployed again since** opens that deploy when pressed.

## Acceptance

- With a sample books install failure retried successfully, journey 1 names it, its cause and that it is fixed.
- Journeys 5, 6 and 11 are answered right from the Dashboard with no action, on Mac and phone sizes.
- With nothing new, the section says so.
- All of the Dashboard is rendered and inspected at phone, narrow and wide sizes before shipping.

## Not in this iteration

Opportunities from the [findings](FINDINGS_2027-01-01.md) ranked 2 to 4. The slow test files are the best candidate for its own item.
