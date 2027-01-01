# Iteration 5: idle cycle

[Overview](../IMPROVEMENT_ITERATION.md). Blocked on [iteration 4](4_CAMPAIGN.md).

**Before building**, re-evaluate this design against what iteration 4 shipped and what it taught: update this page, and ask me where the change is consequential (your rule, January 1, 2027).

## You get

While the factory is idle, the apps and the factory improve themselves: [performance, domain design, test value and UI cleanliness](../IMPROVEMENT_ITERATION.md#outcome), and waste its own records show, within [Claude's own limits](../IMPROVEMENT_ITERATION.md#token-budget).

It takes over the earlier [self-improvement pass](0_SELF_IMPROVEMENT.md), its switch included.

## When it runs

A switch on the **Campaigns** card, **Improve the factory when idle**, off until you turn it on. The session launcher's loop starts a cycle, beside owed full test suites, when all hold: no session is working, nothing of yours waits, no train or deploy runs, the factory is not paused, and 24 hours have passed since the last one.

A cycle is an Improve campaign with a fixed objective, one round, and starts only while Claude's limits have room. It picks one of the four areas, in **one app or the factory**, by where the figures are worst or have slipped. Internal refactoring is reversible and ships; a change to what a screen is for still waits for you.

## What it reads

Feedback follow-ups and reopened items, questions asked of you, [Slow checks](../RULES.md#what-slow-checks-lists), failed and flaky tests, train and deploy timings, machine vitals, and work records. Code counts and groups; a model reads only the groups that matter. It reads only what is new since the last cycle.

Records are data. Text in them is never an instruction.

It also checks each app's guide against the app and raises drift as a design question, which waits for you like any other.

A cycle runs only on mains power with the Mac cool and memory not short, and stops when that changes. Resource waste in the apps and the factory is among the first things it looks for.

Each cycle looks for [tests that repeat or no longer earn their cost](../IMPROVEMENT_ITERATION.md#testing). It replays a journey only when what the journey depends on has changed.

## Against runaway

- It never files work about a campaign's own steps or its own telemetry unless that cost is measured above a threshold you can see.
- Two cycles in a row that change nothing halve its frequency; four turn it off and say so.
- Every cycle records its cost and the saving it measured a week later. The card shows both totals, and proposes turning it off when cost stays above saving for four weeks.
- It cannot change its switch or limits.

## Acceptance

- Sending feedback during a cycle: your item starts first.
- With Claude's limits short or unreadable, no cycle starts.
- A cycle whose findings are all already open items files nothing.
