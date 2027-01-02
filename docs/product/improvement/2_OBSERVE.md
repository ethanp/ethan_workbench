# Iteration 2: Observe

**Replaced** on January 1, 2027 by [campaigns on a schedule](../RULES.md#campaigns): the owner got little use out of campaigns that chose and built by themselves, and wanted a list for each repo to choose from. Kept for what was learned.

[Overview](../IMPROVEMENT_ITERATION.md). Builds on [iteration 1](1_FIRST_IMPROVEMENTS.md), the [journeys](../../../journeys/README.md) and the [baseline findings](BASELINE_FINDINGS_2027-01-01.md).

Built January 1, 2027, after re-evaluating the design against what [iteration 1](1_FIRST_IMPROVEMENTS.md) shipped.

## You get

You type an objective on the Mac or phone and later read ranked opportunities and design questions with their evidence. No app changes. [How it behaves](../RULES.md#campaigns).

## What iteration 1 changed here

| Designed | Now, and why | Who chose |
| --- | --- | --- |
| A design question is a **Needs you** line | A finished campaign is one line under **Since you looked**, which opens it. In Observe there is nothing to answer, so an alert would only sit there. A stopped or stuck investigation is an alert as any item's is | You, January 1 |
| An opportunity can be read and dismissed | It can also be filed: **File it** makes it feedback of yours, once | You, January 1 |
| This build writes **What this app is for** for Workbench, Finances and Workouts | An app's first investigation drafts the section and asks you to correct it | You, January 1 |
| A note field the next step reads | A note is a follow-up on the investigation: a session at work reads it, a finished campaign takes another round | |
| Pause after three stops | The factory's own caps on a session that never begins, and the Needs you alert of a stopped one, already cover it | |
| Campaign items left out of the stage counts | They count as any item: each holds a bay and can ask you something | |
| **New** marks an unread result | The row says how many are **to decide** | |

The tokens in the first sketch were far too small: a feedback item takes a median 3.5 million, rereads included. A step's cap is 8 million, and past it the session is stopped and the campaign paused.

## Record

Kept by the feedback service in `campaigns.json`. A campaign holds its objective, app, item, opportunities, what was learned, and whether it was paused or stopped. Whether it is done, how many rounds it had and what it cost are read off its item.

## Acceptance

- With your own item waiting, or Claude's limits short or unreadable, a campaign step does not start (tested on the service).
- The service refuses to ship an investigation's item.
- Every design question and fix names a task, its effort now and after; a design question names what it serves and strains. The service refuses a report that does not.
- The card and page are read from the home server, so they work on the phone with the Mac asleep.
- **Not yet verified:** a real campaign from start to finish, and that it finds a planted contradiction between a guide and a screen.
