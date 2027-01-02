# Iteration 0: the Dashboard tab

Part of the [baseline](0_BASELINE.md). [Overview](../IMPROVEMENT_ITERATION.md).

## You get

A **Dashboard** tab in the bottom bar, on the Mac and the phone, that says whether everything is running smoothly, what is not, and which way things are heading.

## Screen

Alerts first, then one card per grain. Figures here are made up.

```text
                                           Day  [Week]  Month
2 alerts                                          all else normal
  Failed      books iPhone install, phone timed out   12 min ago ›
  Over limit  workouts startup 1.9 s, limit 1.5 s      since Tue ›

Tasks                          ›   Apps                            ›
  Log a set, taps      ╲__    3      workouts startup    __╱   1.9 s
  Find a failure       ‾‾╲_   4      books memory        ───  180 MB
Agents                         ›   Factory and Mac                 ›
  Working, waiting, stuck  2·1·0     Message to installed  ╲  38 min
  Tokens per shipped item  ╲ 1.2M    Test time a day       ╲_  6.1 h
```

The phone shows the alerts, then one line per grain with its headline state; pressing it opens its charts. A wide window puts the cards side by side.

## Grains

Each opens into the next finer one, and every figure opens its evidence.

| Grain | Then | Shows | Source today |
| --- | --- | --- | --- |
| Tasks | App, task, one run | Done right, actions, time, over builds | Journey runs, new here |
| Apps | App, measure, build | Memory, startup, CPU, disk against limits | Not recorded; measured by this baseline |
| Agents | Session, plan step | Working, waiting, stuck; tokens; sent back and reopened | Feedback service, work record, session states |
| Factory | Stage, change, job | Message to installed, queue waits, test and train time, deploy failures, bays | Test, train and deploy records |
| Mac and home server | Tile, process | The machine tiles, backups, server health | Machine vitals, backup report |

**History is recorded from the start.** This item keeps one daily figure per measure, app memory and startup included, for a year, so that Week and Month fill in. A chart says from when it has data. Days before that are backfilled only from records that hold them.

## Alerts

| Alert | Raised when | Level |
| --- | --- | --- |
| Failed | A deploy, train, backup or restore check failed and is not fixed | Red |
| Needs you | A question, permission or plan waits | Red |
| Stuck | A session or step runs far past its usual time | Amber |
| Over limit | An app or the factory passes a [resource limit](../IMPROVEMENT_ITERATION.md#performance-and-resources) | Amber |
| Blind | Something that should be reporting is not | Amber |

- One cause is one alert. It clears itself when the condition ends.
- The tab badge counts red alerts. With none, nothing is red.
- Red alerts also [reach the phone](0_PHONE_ALERTS.md) with the app closed, as an item after this one.

## What moves

Your choice, January 1, 2027: the Dashboard takes health.

| From Factory | To |
| --- | --- |
| Machine vitals strip and its charts | Dashboard, Mac |
| Session bay and train lanes over the past day | Session bays, opened from directly under the Dashboard's alerts |
| Failed-deploy line and warnings in the tab badge | Dashboard alerts |

**Factory** keeps the live line of changes, its headline, Intake, Emergency stop, Release train and Campaigns. Nothing is shown in both places.

## It keeps improving

The baseline builds the first version. After that the Dashboard is part of the ongoing improvement of the product, as both its evidence and its subject.

| Iteration | What the Dashboard gains or gives |
| --- | --- |
| 0 | Alerts and metrics at each grain; the baseline figures |
| 1 | What improved since you last looked |
| 2 | Investigations start from its alerts and trends; campaign progress and cost |
| 3 | Each shipped change marked on the trends it was meant to move, and whether it did |
| 4 | Campaign results against their objective; rounds and stops |
| 5 | Idle cycle cost against saving; drift and resource waste found |

- Every iteration adds what it needs watched in the same change. Nothing ships unobserved.
- A campaign may improve the Dashboard like any screen, judged by [tasks](../IMPROVEMENT_ITERATION.md#tasks-are-the-measure), [looks](../IMPROVEMENT_ITERATION.md#looks-and-responsive-layout) and [resources](../IMPROVEMENT_ITERATION.md#performance-and-resources).
- A metric or alert that has never informed a decision is proposed for removal, so the tab does not grow without end.
- A problem you find that it did not show is a gap in it, and is fixed along with the problem.

## Lanes on the front

Your choice, January 1, 2027: the session bay, release train and install lanes show on the Dashboard itself, directly under the alerts and above the cards. Alerts and cards do not wait for them to load.

The reason: they are the most high-level, comprehensive and good-looking view of the factory's recent throughput and whether it is alive. Keep them that prominent, and do not trade their detail or looks for figures.

Changed by you later that day: the lanes have a screen of their own, **Session bays**, opened from a line in the same place. With time running down they use the phone's height, and the time rail reaches past one day.

## Links that say what is behind them

Your choice, January 1, 2027, from the design "Where it all goes": the cards at the end of the Dashboard are links to deeper pages, and each sums up its page so that you know whether to go deeper. Bars show where the minutes, memory, tokens and disk go. The pages put every app on one chart instead of a chart an app. [How it works now](../RULES.md#what-a-grains-link-says).

## Rules

- Bottom bar: Actions, Agents, Feedback, Factory, Dashboard, and Server on the Mac.
- It reads records that already exist and computes daily figures in plain code. No model runs for it.
- Nothing animates, and it reads only while it is on screen.
- One measure per chart, with all its apps or steps on it; a limit is a dotted line; a state is an icon and a word, never color alone.
- With the Mac asleep, the phone shows what the home server has, and says how old the rest is.

## Acceptance

- A failed deploy, a stuck session, a passed limit and a silent reporter each raise exactly one alert, and clear.
- A quiet fleet shows no alerts and nothing red.
- Each figure matches its source records.
- Machine tiles appear on Dashboard and bay lanes on the Session bays screen it opens, neither on Factory.
- Rendered and inspected at phone, narrow and wide sizes.
- Open and idle, it adds no measurable processor use.
