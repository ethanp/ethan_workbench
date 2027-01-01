# Iteration 0: baseline and evaluator

[Overview](../IMPROVEMENT_ITERATION.md). Blocked on nothing.

## You get

Workbench journeys you can run again at any time, each with a recorded first result, a ranked list of what to fix, and the [Dashboard tab](0_DASHBOARD.md) that shows them and everything else being watched.

## Behavior

| Behavior | Before | After |
| --- | --- | --- |
| Trying a task as a user | Only you | `workbench journeys run <id>` has a fresh agent try it and records what happened |
| Knowing if a change helped | Tests and your own use | The same journey, before and after |
| Safety while trying | | Runs on sample data; it cannot deploy, commit or answer anything |

## Fixing what it finds

The item fixes reversible problems its journeys find, and asks you before a consequential design choice.

## Journeys

A journey is a file in `journeys/`: id, task in your words, what a user would already know, the sample world it runs in, the facts a right answer must contain, and the code paths that affect it.

A journey is a [task](../IMPROVEMENT_ITERATION.md#tasks-are-the-measure). Each names how often it is done, and the intended outcome in the app's guide it serves. A run also estimates a person's time from its actions, marked as an estimate. Each journey's screens are rendered at phone, narrow and wide sizes, and a separate reviewer records [what is wrong with their looks and layout](../IMPROVEMENT_ITERATION.md#looks-and-responsive-layout). The findings also list where the app and its guide disagree.

First set: the [thirteen in the overview](../IMPROVEMENT_ITERATION.md#2-usability-evaluation), each with at least one sample world. None are held out from implementers: each real chore you name becomes a journey, and your daily use is the check against tuning to them.

## How the evaluator acts

A journey host: a `flutter test` process that builds the real Workbench screens over the sample world and takes `screenshot`, `tap`, `scroll` and `type` over a local socket. It renders with `ERenderedScreen`, in the Mac and phone sizes.

- It never touches the daemon, the feedback service or your window, so it cannot be interrupted by your use of the Mac.
- Unproven: holding a test open for interactive commands is the first thing to try. If it does not work, the fallback is the Workbench app started against a fake daemon in the Simulator.
- The live app is used only for a look-and-navigate check when you allow it. On January 1, 2027 its accessibility tree showed only the three window buttons to the Mac's tools, so an agent there goes by pictures alone.

The evaluator gets the task, the context and these controls. It gets no source, docs or account of what changed.

## A run records

Journey, build revision, size, finished or not, its answer, right or wrong against the journey's facts (checked by code), actions, screens visited, backtracks, app waiting time apart from model time, tokens, screenshots, and findings each labeled demonstrated, plausible or preference.

Runs are kept under `.workbench/journeys/<id>/<time>/`, last 20 per journey.

## Resources

Measure how often tests run again on identical inputs, and which files cost the most for what they catch ([testing](../IMPROVEMENT_ITERATION.md#testing)).

Record each app's [resource figures](../IMPROVEMENT_ITERATION.md#performance-and-resources) on the sample world, Mac and phone, and set its limits from them. A journey records its path once an agent has found it; replaying it uses no model.

## Starting figures for self-improvement

Record today's figures for [domain design, test value and UI cleanliness](../IMPROVEMENT_ITERATION.md#outcome) beside the resource figures, counted by plain code where possible.

## Research and records

The same item reads supervision and diagnosis patterns from public sources, with searches written in general terms, and mines feedback history, test times, train timings and the deploy ledger. It writes both into a findings file, measured and estimated marked apart.

Measure here: median and 90th percentile tokens per resolved feedback item. Campaign budgets are set from them.

## Acceptance

- All thirteen journeys run twice on an unchanged build and give the same right-or-wrong verdict.
- A journey run changes nothing outside its run folder.
- Replaying all journeys on an unchanged build uses no tokens.
- The evaluator's own token, time, memory and disk use per journey is reported, and capped.
- Breaking the sample failed deploy's reason makes journey 1 fail.
- The findings rank at least five opportunities by the [overview's measures](../IMPROVEMENT_ITERATION.md#4-the-factory-improving-itself).

## Not in this iteration

Campaigns and journeys for other apps.
