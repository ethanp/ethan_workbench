# Iteration 2: Observe

[Overview](../IMPROVEMENT_ITERATION.md). Builds on [iteration 1](1_FIRST_IMPROVEMENTS.md), the [journeys](../../../journeys/README.md) and the [baseline findings](BASELINE_FINDINGS_2027-01-01.md).

**Before building**, re-evaluate this design against what iteration 1 shipped and what it taught: update this page, and ask me where the change is consequential (your rule, January 1, 2027).

## You get

You type an objective on the Mac or phone and later read ranked opportunities with their evidence. Nothing in any app changes.

## Screens

**Factory** gains a **Campaigns** card under the step line. It renders even while the Mac does not answer, since the record is on the home server.

```text
Campaigns                                       New
Deploy recovery      Observe   investigating    38k tokens
Understand factory   Observe   5 opportunities    <- new
```

**New** asks for the objective, an app or **the factory**, and the level. There is no budget to set. Only Observe is offered until iteration 3.

A campaign's page (its own screen on the phone):

```text
Make diagnosing a failed deploy effortless
Workbench · Observe · 1 of 1 round · 112k tokens
Done: 4 opportunities                    [Pause] [Stop]

Design questions
1  Should Factory be where you look first?
     serves "one verdict when you return" · strains the project list as home   [Dismiss]
Smaller
2  Link a failed deploy to its retry     attention 2-5 min/week · medium
Not worth doing: retry button on the row   saves seconds, twice a month
```

A note field at the bottom redirects: the next step reads it.

A design question or a stopped step that waits for me is a **Needs you** line on the [Dashboard](0_DASHBOARD.md), which opens the campaign. Nothing else about campaigns is added to the Dashboard's first screen.

## Record

Kept by the feedback service beside feedback.

| Field | Holds |
| --- | --- |
| campaign | id, objective, app, level, scope (repos), limits (rounds, hours), tokens used, notes, state |
| opportunity | kind (design question or fix), what it serves and strains in the guide, title, what is wrong, evidence links, benefit (attention, waiting, machine: each a range), cost, confidence, status, why, item id |
| round | number, step item ids, what was learned |

States: `running`, `paused`, `stopped`, `done`. A stopped campaign is never restarted; commission another.

Routes: `PUT` and `GET /campaigns`, `POST /campaigns/<id>/{pause,resume,stop,note}`. MCP tools for a step session: `get_campaign`, `report_opportunities`.

## The guide comes first

The investigation reads the app's guide before the app, and judges it against **What this app is for** ([how](../IMPROVEMENT_ITERATION.md#design-choices-and-the-gestalt)). This iteration gathers that section in the guides of Workbench, Finances and Workouts from what they already say, adds each app's main [tasks](../IMPROVEMENT_ITERATION.md#tasks-are-the-measure) and how often you do them, for you to approve. For an app with no guide, the step drafts one and asks you to confirm its purpose before it raises any design question.

## Tasks come from journeys

The investigation replays the app's journeys first, which costs no tokens, and runs an agent only on a task that has no path or whose path broke. A task named by the objective that has no journey gets one. It reads the baseline findings and does not re-report what has since shipped.

An app with no journeys yet is investigated from its guide and screens, and the campaign says its efforts are estimated.

## A step is a feedback item

An investigation is an item carrying `campaignId` and `step: investigate`, with its own session, never joined to or given other work. So it uses the bays, shows in Factory and Agents, reports tokens and survives restarts as any item does. It resolves with no change to code.

- It is ranked behind your items and ahead of a [self-improvement pass](0_SELF_IMPROVEMENT.md), and starts only when none of yours waits. One campaign session at a time.
- The filter is inside `FeedbackQueue`, so a held campaign never stalls the queue behind it.
- Campaign items are left out of the stage cards' counts; the campaign shows them.

## Rules

- Each step has its own token limit and the campaign page shows what each used.
- The Campaigns card adds no polling of its own beyond what Factory already reads, and animates nothing.

- A step starts only while [Claude's own limits](../IMPROVEMENT_ITERATION.md#token-budget) have room, read as a self-improvement pass reads them. Held or unreadable, the campaign says why. A step under way finishes.
- **Stop** stops its session as stopping feedback does.
- A step that stops three times pauses the campaign, with the reason.
- Factory pause and intake hold campaign steps as they hold everything.

## Acceptance

- With your own item waiting, or Claude's limits short or unreadable, a campaign step does not start.
- Restarting the daemon and the service midway leaves the same campaign, which finishes once.
- An Observe step that commits anything cannot ship it: the release train refuses an item whose step is not `change`.
- The card and page work on the phone with the Mac asleep.
- Every opportunity names a task, its effort now and the expected effort after.
- Every design question names what it serves and strains in the guide.
- Given an app with a planted contradiction between its guide and a screen, the investigation reports it.
