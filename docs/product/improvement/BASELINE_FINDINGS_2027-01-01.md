# Baseline findings, January 1, 2027

The [iteration 0](0_BASELINE.md) baseline: thirteen [journeys](../../../journeys/README.md) on the sample world. **Measured** figures come from a run or a record. **Estimated** figures are marked so.

## Journeys

The build before this change was run twice and gave the same verdict on all thirteen. Nine were right. Three changes (a retried count, a **Failed** cell, an app's deploys from its name) answer the three real failures. The fourth, sending feedback, was wrong only because the sample world did not record the send.

"After" is the build that ships this file, which also has the Dashboard tab that arrived while it was built. Twelve are right. **time_sink is now wrong**, three runs of three: test timings are behind **Slow checks** on the Agents tab, and the evaluator now looks on the Dashboard and Factory first.

| Journey | Times a week (estimated) | Before → after | Actions, before → after | Tokens after, thousands | Model s | Host memory MB | Disk KB |
| --- | --- | --- | --- | --- | --- | --- | --- |
| needs_me | 20 | Wrong → right | 5 → 5 | 55 | 15 | 354 | 3,955 |
| send_feedback | 14 | Wrong → right | 5 → 4 | 66 | 12 | 466 | 4,058 |
| not_on_phone | 7 | Right → right | 1 → 2 | 27 | 15 | 467 | 1,395 |
| what_improved | 7 | Right → right | 3 → 3 | 33 | 11 | 494 | 2,720 |
| stuck_agent | 5 | Right → right | 2 → 2 | 24 | 8 | 429 | 1,794 |
| more_work | 5 | Right → right | 2 → 6 | 84 | 16 | 520 | 6,529 |
| failed_deploy | 3 | Wrong → right | 5 → 4 | 44 | 12 | 428 | 3,526 |
| unresolved_item | 3 | Right → right | 3 → 3 | 33 | 9 | 472 | 2,591 |
| what_changed | 3 | Wrong → right | 10 → 2 | 24 | 9 | 476 | 1,804 |
| uncommitted | 3 | Right → right | 11 → 8 | 81 | 17 | 493 | 4,263 |
| backups | 2 | Right → right | 3 → 3 | 33 | 10 | 473 | 2,621 |
| recover_deploy | 1 | Right → right | 10 → 5 | 82 | 15 | 480 | 4,591 |
| time_sink | 1 | Right → wrong | 12 → 13 | 198 | 18 | 465 | 14,892 |

Tokens include cache reads. Actions vary between runs of one build, so a difference of one or two means nothing. A replay uses no tokens. A journey is capped at 40 actions, 6 minutes and 60 cents.

The evaluator reads a screen's text and places, so a task it does right can still be slow for a person. A person's time in each run record is an estimate.

## Resources

Measured on the sample world in a debug test process, so they show change, not what the installed app costs.

| Size | First screen ms | Slowest action ms | Peak memory MB | Idle frames |
| --- | --- | --- | --- | --- |
| Phone | 29 | 493 | 430 | 0 |
| Narrow | 33 | 630 | 441 | 0 |
| Wide | 34 | 719 | 522 | 0 |

Limits are in [limits.json](../../../journeys/resources/limits.json).

## Testing and machine time

Measured from the Mac's timed test records, 1.8 days, 1,054 runs.

| Fact | Figure |
| --- | --- |
| Test file time | 2,275 min, of which Workbench 2,003 |
| For release trains | 808 min |
| A file run again by the same session after it had passed | 766 of 16,824 file runs (5%), 246 min (11%) |

The repeat figure is an upper bound on waste: the records do not say whether the code changed between the two runs. Which files catch the most for their cost is not settled here, because a failure record does not say whether the test or the change was at fault.

## Records

Measured.

| From | Figure |
| --- | --- |
| Last 100 deploys, 18 hours | 77 succeeded, 11 no change, 11 not on iPhone, 1 failed |
| A successful deploy | iPhone median 141 s, 90th percentile 184 s. Mac 115 s and 171 s |
| Workbench feedback | 159 of 162 resolved, median 1.2 hours, 90th percentile 2.9 |
| Words in its text (a rough sort; one item can count twice) | Seeing status 73, stuck or failed 65, layout and looks 26, slowness and resources 26 |
| Tokens per feedback item, 77 items in 115 sessions that ran tests | Median 3.5 million, 90th percentile 14.7 million |
| The same, without cache reads | Median 188,000, 90th percentile 401,000 |
| The same, output only | Median 27,000, 90th percentile 71,000 |

A session with several items has its tokens split evenly. Sessions that ran no test are left out.

## Starting figures for self-improvement

Counted by plain code on the build before this change.

| Area | Figure |
| --- | --- |
| Domain design | 77,451 lines in `lib`, 14 files over 600 lines. Rules broken and copies of one policy are not counted yet: they need a reviewer |
| Test value | 35,937 lines of tests, 776 `test` and 59 direct `testWidgets` calls. See the machine time above |
| UI cleanliness | 388 uses of `EColors`, 148 lines with a literal size, color or padding. The looks review made 78 findings over 57 pictures |

## Looks

From a separate reviewer over every tab and recorded path at three sizes. Demonstrated ones still open:

- The Actions table stops at about two thirds of a narrow or wide window while its rows stack and the last app falls below.
- The Factory's session bay chart fills a third of a phone with empty tracks when there was no session, and its app colors are nearly alike.
- An opened Heat chart with no readings shows an empty grid and no words.
- A phone row with a backup warning is twice as tall and breaks its column.
- In the Source column, counts beside **Diff** and beside **Commit** do not line up.
- A feedback item's timestamp wraps so that the day and the time separate.

Plausible: a **Failed** cell is also the deploy button, so reading and acting look the same. Three fills are used for running apps with no meaning a reader can tell.

## Where app and guide disagree

- [Features](../FEATURES.md) named a Deploys tab badge. The tab is Factory. Fixed.
- The overview expects one to see [what needs them](0_BASELINE.md); the answer is spread over Actions, Agents, Feedback and Factory, and the badges count different things.

## Opportunities

Ranked by frequency times what it saves, against cost and risk. Savings are estimated.

| # | Opportunity | Seen in | Saves | Cost | Risk | Confidence |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | Put test timings where they are looked for: a **Slow checks** link on the Dashboard | time_sink, wrong three times | Finding it at all | Small | Low | High |
| 2 | One view of what needs you, what failed and whether there is room | needs_me takes 5 screens, 20 times a week | Attention, several times a day | Medium to large | Takes a tab or a first screen, so it is your design choice | Medium |
| 3 | Make the costliest test files cheaper | 2,003 Workbench test minutes in 1.8 days | Machine time and session waiting, hours a day | Medium | Losing coverage | High that the cost is real, low on the fix |
| 4 | Cut the tokens of a feedback item's session | Median 3.5 million, p90 14.7 million | Plan limit, so more work per day | Unknown until traced | Worse fixes | Medium |
| 5 | Say what an app's deploys are waiting on after **Install again**, and whether it rebuilds | recover_deploy could not tell | Repeat presses | Small | Low | Medium: the sample world does not move its queue |
| 6 | Use the width of narrow and wide windows in the Actions table | Looks review | Scrolling | Small | Low | High |
| 7 | An answer to "what improved" in your words, not commit subjects | what_improved reads deploy change lists | Attention | Medium | Invented summaries | Low |

## Research

Two public pages were read. Both are advice, not studies.

- [Agents need supervision surfaces](https://blakecrosley.com/blog/agents-need-supervision-surfaces): show what needs attention rather than activity, give each run one phase with what it needs next, interrupt only for what cannot be undone or lacks context, and put recovery controls on the failed event.
- [Operate reliably at scale](https://learn.microsoft.com/en-gb/training/modules/multi-agent-systems-orchestration/7-scale-failure-recovery): bounded retries, and a person after the same check fails twice.

## Not covered

- Replay works at the size a path was recorded at. At another size it stops at the first control that is not there.
- The Server tab is only a stand-in in the sample world, and no journey touches it.
- The sample world's Dashboard has one alert and no figures, and the looks review ran before the Dashboard arrived.
