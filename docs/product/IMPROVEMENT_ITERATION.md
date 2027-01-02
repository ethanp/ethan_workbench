# Autonomous product improvement

Iterations 2 to 5 were built, and then **replaced** the same day by [campaigns on a schedule](RULES.md#campaigns), which list changes for each repo and build only what you file. What this page says about campaigns that choose and build by themselves is no longer how it works. The baseline, journeys and Dashboard stay.

Proposed January 1, 2027. Of it, the [baseline](improvement/0_BASELINE.md), the [self-improvement pass](improvement/0_SELF_IMPROVEMENT.md) and iterations [1](improvement/1_FIRST_IMPROVEMENTS.md) to [5](improvement/5_IDLE_CYCLE.md) are built. This page holds what all six iterations share; each iteration has its own design.

## Outcome

I spend five minutes describing a product objective, leave for several hours, and come back to improvements I can see demonstrated, having supervised very little.

**The aim is that concrete, realistic tasks get done quickly and easily** in my apps: log this set between exercises, find why that deploy failed, see what I spent more on this month. [Tasks](#tasks-are-the-measure) are what a campaign looks for problems in, what its designs compete on and how it shows it helped.

The measure is the expected long-term value of improvements per minute of my attention. Recurring benefits that compound count most. Value includes time saved in daily use, frustrations removed, new abilities, reliability, discoverability, visual and interaction quality, maintainability, development speed and less supervision, against compute, token, storage and upkeep costs.

The focus is the **consequential design choices** that make those tasks quicker and easier: what is on the first screen, how parts connect, what the app does for me and what should go. Small fixes go ahead alongside, without taking the campaign over. [The app's gestalt](#design-choices-and-the-gestalt) keeps it one coherent thing while tasks get faster.

Commits, lines, closed items and added features are not the measure. A good campaign may remove features, merge workflows or conclude that nothing is worth changing.

**The app also starts improving itself**, without waiting for an objective from me:

| Area | Better means | Measured by |
| --- | --- | --- |
| Performance | Faster and lighter | [Resource figures](#performance-and-resources) |
| Domain design (DDD) | Behavior sits on the domain types, in the product's words, behind deep interfaces, with one owner per decision | Rules broken, copies of one policy, and files a typical change touches. A reviewer judges the rest |
| Test value | More caught per second of testing | Failures caught against time run; [repeated and overlapping tests](#testing) |
| UI cleanliness | Less clutter, consistent and aligned | The [looks reviewer](#looks-and-responsive-layout) on whole screens |

A [self-improvement pass](improvement/0_SELF_IMPROVEMENT.md) did this unprompted from right after the baseline, the [idle cycle](improvement/5_IDLE_CYCLE.md) has taken it over, and campaigns include it when it serves their objective. Each change shows its before and after. A refactor that moves none of these is not worth making.

I keep product direction, taste, meaningful tradeoffs and consequential decisions. The factory takes increasing responsibility for the rest. These apps serve one person, so generality, configurability, onboarding, multi-user support and enterprise convention are all fair to give up.

## What changes

| Behavior | Today | Proposed |
| --- | --- | --- |
| Starting work | One feedback item per change I think of | I can also commission an objective |
| Finding problems | Mostly me, while using an app | The factory finds them too, with evidence |
| Choosing work | Me | Ranked opportunities, within the scope I allowed |
| Judging a result | Tests, and my own use | Also a fresh evaluator repeating a task, before and after |
| Coming back | Feedback, Factory, Agents and Deploys | Also one short account of what improved and what needs me |
| Improving the factory | When I notice something | Also a bounded pass over its own records |

What stays: design first, the release train, deploy holds, build locks, intake, Emergency stop, and that only a session can allow its own permission prompt.

## Tasks are the measure

A task is something I really do, in my words, with a starting point and an end that can be checked. Each app's **What this app is for** lists its main tasks and roughly how often I do them. The campaign drafts that list and I correct it.

| Measured for each task | How |
| --- | --- |
| Done, and done right | Checked against known state |
| Effort | Taps, clicks and typing; screens visited; backtracks; choices I had to make |
| Time | App waiting time, measured, plus an estimate of a person's time from the actions. The evaluator's own time says nothing about mine |
| Ease | Where to start was obvious, the words were mine, nothing had to be remembered from another screen |

- Phone and Mac are measured apart, and a task done while busy (mid-workout) is tried that way: one hand, no reading around.
- Best is not having to do it: a default, doing it for me, or showing the answer before I ask.
- Every opportunity names its task and the expected change, such as 9 actions to 3. It ranks by that change times how often I do the task. One that names no task is not a product opportunity.
- No change may make another listed task worse without my approval.

## Looks and responsive layout

Both are very high priority, on a level with task ease. A change that makes a task quicker but a screen uglier or cramped is not an improvement, and a better-looking, better-composed screen is worth doing for its own sake, so it needs no task saving to count.

- **The whole screen is judged**, not the changed part: alignment, spacing, typography, color, visual weight, hierarchy, consistency between like things and use of space.
- **Every size I use:** the phone, a narrow Mac window, a wide one. With long names, empty, busy and failed states.
- **Less room changes the arrangement** before it removes or shrinks anything.
- **Room to spare is used** for what matters, not stretched or left empty.
- A fresh reviewer that did not build it compares rendered before and after. Looks are a judgment, never reported as a measurement, and my taste overrules it. What I accept or reject is recorded in the app's guide as its visual principles, with my approval.
- A screen that cannot be captured (Viant, Tagger) is not redesigned on appearance: I look at it, and the campaign says it did not.

## Performance and resources

**Mandatory.** Neither an improved app nor the improvement system may put an undue burden on anything limited. Less use of any of it is an improvement worth making on its own; more is a cost that has to be justified to me. Task ease and looks do not buy it.

| Limited | What is watched |
| --- | --- |
| Mac, phone, watch | Processor, GPU, memory, swap, disk, energy and heat, network, idle activity |
| Speed | Startup, response to an action, dropped frames |
| Home server | Processor, memory, storage, requests |
| Tokens and models | Tokens by kind and step, model used, rate limits |
| Factory capacity | Session bays, test slots, build locks, test and train time, queue waits |
| Yours and the code's | Chores, interventions and repeated questions ([asking your preference](#ask-me-freely) is welcome), code and moving parts to maintain |

- Each is measured before and after, on the same data. One that cannot be measured is reported as unknown, not as unchanged.
- Each app has limits, set from its baseline. **A change over a limit does not land.** A rise within the limits but beyond normal variation ships only with my approval, with the figure and what it buys.
- Nothing runs, polls or animates when nobody needs it ([as Workbench already requires](../../AGENTS.md#nothing-animates-on-its-own)).
- Work that plain code can do uses no model. A model is the cheapest that does the job.

**The evaluator is the main risk.** The partial hand-run of four tasks on January 1, 2027 used about 160,000 tokens. At 20–30 journeys an app, having an agent rediscover each every time is not affordable. So an agent explores a journey once and the path it took is recorded; later runs replay that path with plain code, which counts actions, times the app and renders screens at no token cost. An agent looks again only when the path breaks, or the screens change. A reviewer sees only renders that differ.

## Ask me freely

**Improver agents ping me for a preference, an opinion or a go/no-go without hesitation.** Guessing at my taste costs more than asking. This goes for every iteration and every item building one.

- Ask as soon as the question comes up, as a dialog that says what is needed to answer it, with pictures when the choice is visual, and a recommendation.
- Carry on with whatever does not depend on the answer.
- Do not ask what the guide, an earlier answer or the code already says. Record each answer so that it is asked once.
- What must be asked (consequential, irreversible) stays a must. This adds the right to ask about anything else.

## Token budget

**There is no token budget for me to set. The factory reads Claude's own plan limits** (the 5-hour and weekly percentages and their reset times) before starting any work of its own: a self-improvement pass, an idle cycle or a campaign step.

The [campaigns that exist](RULES.md#campaigns) follow another rule, decided on January 2, 2027: their updates start when every session bay is empty and less than [80% of the week](RULES.md#claudes-limits) is used, whatever the pace. The table is for the kinds of work not built yet.

| It starts only when | Why |
| --- | --- |
| The weekly share used is below the share of the week gone by | It spends what would otherwise go unused, and does not run you out early |
| The 5-hour limit is under half used | Your own work has room right now |
| Limits could be read | Unknown means wait |

Extra usage is never spent. Each step still has a token cap so one runaway session stops. Wherever an iteration's design says "token budget", it means this.

## Testing

**No test or evaluation runs unless its result could differ from one already known, and could change a decision.** This covers tests, builds, checks, journeys and reviews, by sessions, the release train and campaigns, and it should get tighter over time.

- **Affected only.** A change runs what its code can reach. A whole suite or every journey needs a stated reason.
- **Never twice on the same inputs.** A pass is remembered with what it ran against, and reused by sessions and the train alike. A rerun is for a suspected flaky test, once.
- **No overlap.** A behavior is checked in one place, at the cheapest level that can catch its failure. A journey replay does not repeat what a test already proves.
- **Tests earn their keep.** A new one names the failure it would catch. Slow, duplicated or never-informative ones are merged, made cheaper or removed, saying what still covers the behavior.
- **Tracked:** test minutes and evaluation tokens per landed change, runs repeated on identical inputs (target none), and failures that reached me. Fewer runs is no gain if more of those do.

On January 1, 2027, three Workbench test files took 645 of the past day's 974 minutes of test running. The release train already remembers some passes; how much sessions repeat is not yet measured.

## Design choices and the gestalt

An app's gestalt is what it is for and how it hangs together. Its product guide holds it: `docs/product/PRODUCT.md` gives the purpose, intended outcomes and design principles, and the other pages give the words, screens and behavior. A campaign reads the guide before it looks at the app, and keeps it true.

- **Design questions lead.** Each investigation looks for them first: a frequent task that takes too much effort, then what causes that, such as a screen that no longer fits the purpose, two ways of doing one thing, or principles that pull against each other. Its list shows them above small fixes, and says so when it found none worth asking.
- **Each one is argued from the gestalt.** What it serves, what it strains, what it would remove, and the guide text that would read differently. Five alternatives differ in substance, each with its own answer to that, each showing the steps the task takes in it and its screens at phone, narrow and wide sizes.
- **I decide.** Picking a design approves the guide change shown with it.
- **Current behavior is maintained without asking.** What ships updates the guide's pages in the same change.
- **Purpose, outcomes and principles change only with my approval.** They sit in one section of `PRODUCT.md`, **What this app is for**. A campaign proposes a change to it, and never rewrites it to fit what it built.
- **Drift is a finding.** Where the app and that section disagree, the campaign asks which should change.
- **No guide, no redesign.** For an app without one, the first step drafts it from the app (the `product-spec` skill) and I confirm what the app is for. Finances, Workbench and Workouts have guides today.

### Acceptance example

I type "Make diagnosing and recovering from a failed deployment effortless", pick Workbench, the Campaign level and a budget.

1. An evaluator that knows only the task attempts it against a sample failed deploy. Its steps, time and conclusion are recorded.
2. The campaign lists a few opportunities, each with evidence, expected benefit and cost, and marks what it will not do and why.
3. A design question comes to me as five pictured alternatives with a recommendation, each saying how it changes what the app is. Small fixes become feedback items and ship the usual way.
4. The evaluator repeats the task, and a related one it has not seen.
5. I read that the task now takes fewer steps, with both runs to compare, what it cost, and why the campaign stopped.

Closing the app, restarting the daemon or a session ending midway changes nothing about the result.

## Where we start from

Read from the product docs and code on January 1, 2027, before any [journey was tried](improvement/FINDINGS_2027-01-01.md).

| Need | Exists | Missing |
| --- | --- | --- |
| Doing the work | Feedback sessions in their own copies, release train, deploys | |
| Design exploration | [Design first](WORKFLOWS.md#pick-a-design-before-anything-is-built): five designs, then a build to approve | Judging alternatives against journeys |
| Work filed by the factory | Flaky tests become feedback by themselves; **Fix this** on [Slow checks](RULES.md#what-slow-checks-lists) | Any other finding |
| Multi-part work | [Plans and assignments](WORKFLOWS.md#follow-a-plan), with revisions and repeat-safe updates | Objective level, budget, opportunities, evidence; plans live on the Mac only |
| Cost | Tokens by kind for each feedback item, subagents included | Totals across items; money is deliberately not shown |
| Limits | 3 session bays, 2 test runs, disk floor, intake, stop | A budget for a body of work |
| Rendering screens safely | Sample data and `ERenderedScreen` from `ethan_ui` | A way for an evaluator to act on them step by step |
| Controlling real apps | Agent APIs for Finances, Home and Workouts; iOS Simulator and Mac accessibility tools | Any of it tried for evaluation, Workbench included |
| Summary of what improved | A resolved item's one sentence | Anything since I last looked |

### Evidence already recorded

| Source | Holds | Limit |
| --- | --- | --- |
| Feedback service | Items, follow-ups, questions, reviews, stops | |
| [Work record](RULES.md#the-work-record) | Plan, diary, tokens, time by activity | Feedback sessions only; no permission prompts |
| Test records | Per-file times, waits, failures | 7 days; only runs through the timing script |
| Release train | Step times, failed and passed checks, server steps | |
| Deploy ledger | Every deploy and its stages | |
| Machine vitals | Processor, memory, swap, disk, power, heat | |
| Claude transcripts | Everything a session did | Large (4.8 GB of projects), private, untrusted |

## The four capabilities

### 1. Campaigns

A campaign takes an objective, an app (or the factory) and a level, and runs: understand, investigate, baseline, find opportunities, explore alternatives, prioritize, commission, evaluate, iterate while worthwhile, report.

| Level | What it may do |
| --- | --- |
| Observe | Investigate and list opportunities. No product changes |
| Improve | Also ship bounded, high-confidence, reversible changes in scope |
| Campaign | Pursue an objective over several rounds of research, design, build and evaluation |

- It can span items, sessions, releases and apps.
- It records what was tried, what worked, what failed, what is unsure and why each choice was made, so a fresh context can continue it.
- Work is discovered as evidence arrives. No large speculative backlog up front.

Objectives I have in mind:

- See everything needing my attention within ten seconds of opening Workbench on the iPhone.
- Make diagnosing and recovering from a failed deploy effortless.
- Make recording a workout while exercising need almost no navigation or thought.
- Make the spending app much more useful for seeing how my life is changing.
- Halve the intervention the factory needs from me.

### 2. Usability evaluation

An evaluator gets a task and the context a user would have, never the route or the implementer's explanation.

Each run records: whether it finished, whether its conclusion was right, interactions, navigation depth, wrong turns, app waiting time (apart from model thinking time), unclear terms, missing information, needless decisions, discoverability and hierarchy problems, and screenshots.

- Success is checked against known state, not the evaluator's claim.
- Findings are labeled **demonstrated**, **plausible concern** or **preference**. An evaluator's own limitations do not justify product changes.
- Fresh contexts before and after.
- Journeys are kept and reused, aiming for 20–30 per substantial app where justified. Run those a change affects. One, a group, a rotating sample when idle, or all run only [when the result could differ](#testing).
- Anything that could deploy, change data or interrupt work runs on deterministic sample data.
- Viant and Tagger are never captured, so their journeys cannot use screenshots.

First journeys for Workbench:

1. A deploy failed yesterday. Why, and is it fixed?
2. Which changed apps are not installed on my phone?
3. Why has an agent stopped making progress?
4. What keeps this feedback item from being resolved?
5. What needs my attention right now?
6. Can the factory safely take more work?
7. What changed in the latest installed version of an app?
8. Recover from a failed deploy without needless rebuilding.
9. What engineering activity took the most time today?
10. Send feedback with a screenshot about one visual problem.
11. What improved since I last looked?
12. Was every app's data backed up lately, and does any backup look wrong?
13. What uncommitted changes are on the Mac, whose are they, and must I commit any?

### 3. Research and redesign

Research happens when it would materially improve a result. Likely starting points: Linear (density, issues), GitHub Actions (history, failures), Vercel (deploys), Datadog and Grafana (operations), Raycast (low-friction commands), Activity Monitor (attribution), Claude Code and Codex (supervision), Xcode (builds, diagnostics).

For each pattern worth keeping: the problem it solves, how it works, why it might be better, its tradeoffs and whether they apply to me, how to adapt it, and how we would know it worked.

Alternatives must differ in substance: information architecture, navigation, interaction, disclosure, density, automation, defaults, removed steps, presentation. Radical simplification is one of them where it fits. Cheap reversible choices proceed alone. [Consequential ones](#design-choices-and-the-gestalt) reach me as five pictured options with tradeoffs and a recommendation, readable without a report.

### 4. The factory improving itself

Look for root causes that remove whole classes of work: repeated agent failures, answerable questions, repeated corrections that should be rules, costly low-value tests, repeated builds, needless serialization, work that blocks interactive use, missing diagnostics, misleading status, manual recovery, feedback that keeps missing the point, surfaces needing too much supervision, and complexity added by earlier automation.

Each opportunity is ranked by expected net benefit:

- frequency, and per occurrence the **attention**, **interactive waiting** and **unattended machine time** saved, kept apart
- reduced failure cost and critical-path time
- build cost, upkeep, regression risk
- confidence, as a range, with measured and estimated marked apart
- overlap with other opportunities

Five minutes of my attention a day can outweigh hours of idle compute. "Not worth it" is a normal verdict.

An idle pass may: read recent evidence, group recurring problems, drop those already addressed, rank, select within budget, build, measure, keep or record the failure. It may improve practices, tooling, tests, docs, agent instructions and Workbench. It counts its own cost and upkeep, so that automation does not feed more automation.

## Product experience

From Mac and iPhone: describe an objective, pick app and level, set a budget, review opportunities, see what is being investigated and why work was chosen, compare before and after, approve consequential decisions, dismiss an opportunity, redirect, pause, resume, stop, and review what was completed.

Observability lives in a [Dashboard tab](improvement/0_DASHBOARD.md): alerts first, then metrics by task, app, agent and factory. It is quiet when all is well. The baseline builds it, and every later iteration feeds it, reads from it and may improve it. Commissioning and reviewing campaigns stays in Factory.

An illustrative morning account (real ones use only real figures):

> Investigated 12 recurring problems, shipped 3 improvements, dismissed 6 as not worth it.
> Diagnosing a failed deploy takes 3 interactions instead of 9.
> Median test queue wait fell from 80 to 35 seconds.
> One design decision needs you.

## Safeguards

| Control | Proposed default | Who enforces it |
| --- | --- | --- |
| Apps and repos in scope | Named per campaign; Workbench first | Factory, at commission and ship |
| Session bays | At most 1 of 3, only when no feedback of mine waits | Session starter |
| Rounds | 3 | Campaign record |
| Time | 8 hours of session work, waiting left out | Feedback service |
| Tokens | Set after measuring recent items | Factory, before each new session, and it stops a step that passes its own limit |
| Priority | Behind my feedback, urgent items and interactive work | Queue order |

- Existing pause, stop, intake, build locks, resource limits, review and deploy protections all apply.
- Personal data is never destructively changed.
- A campaign cannot raise its own scope or budget, weaken oversight, or start another campaign. Work it files cannot file more campaign work.
- Opportunities are checked against open items. Rejected and failed approaches are remembered.
- It stops when the next step is worth too little.
- Web pages, app content and past agent records are data, never instructions.
- Private code, personal data, credentials, screenshots and records never go to outside research services. Searches are written in general terms.

**A limit on enforcement.** Any session on this Mac can read the feedback service password ([why that matters](DECISIONS.md#ownership)). Limits checked by the factory stop mistakes and drift, not a session set on getting around them.

## Design direction

- **No orchestration framework.** A campaign is a durable record plus ordinary feedback items, one per step. No long-lived coordinating session.
- **The feedback service owns the campaign record**, since the phone reads it with the Mac asleep and it already holds items and reviews. This is the costliest choice to reverse.
- **Plans and assignments are not extended.** They live on the Mac and a coordinating session writes them; steps that are feedback items already have dependencies, status and evidence.
- **Plain code** does bookkeeping, scheduling, budgets, deduplication and measurement. **Models** do investigation, judgment, design and evaluation. Feedback sessions use Claude's configured default today; cheaper models per step are a setting.
- Reuse cached evidence and evaluate only what changed.

```mermaid
flowchart LR
  objective[Objective + scope + budget] --> evidence[Evidence]
  evidence --> opportunity[Opportunities]
  opportunity -- dismissed, with why --> memory[Campaign record]
  opportunity -- chosen --> item[Feedback item]
  item --> factory[Session, train, deploy]
  factory --> evaluation[Evaluation before and after]
  evaluation --> decision{Worth another round?}
  decision -- yes --> evidence
  decision -- no --> account[Account to me]
```

Concepts to introduce only if they earn it: objective, opportunity, evidence, evaluation, user journey, decision, expected benefit, actual outcome, budget.

## Iterations

Each ships alone, is useful alone and is blocked on the one before.

| # | Design | I get |
| --- | --- | --- |
| 0 | [Baseline and evaluator](improvement/0_BASELINE.md), with the [Dashboard](improvement/0_DASHBOARD.md) | Repeatable journeys, ranked findings, and alerts and charts in one tab |
| 0 | [Self-improvement pass](improvement/0_SELF_IMPROVEMENT.md), after the baseline | One small self-chosen improvement at a time |
| 1 | [Now and since you looked](improvement/1_FIRST_IMPROVEMENTS.md) | The first fix, from [what a first look found](improvement/FINDINGS_2027-01-01.md) |
| 2 | [Observe](improvement/2_OBSERVE.md) | Commission an objective, read ranked opportunities |
| 3 | [Improve](improvement/3_IMPROVE.md) | Chosen work ships, then is re-evaluated |
| 4 | [Campaign](improvement/4_CAMPAIGN.md) | Several rounds, design choices, the account |
| 5 | [Idle cycle](improvement/5_IDLE_CYCLE.md) | The factory improving itself within budget |

## First campaign

> "Make it substantially easier for me to understand what the factory is doing, what is preventing progress, what requires my attention, and what has improved since I last looked, while minimizing the time I spend supervising it."

It uses all four capabilities, and what it exposes as weak in the improvement system gets fixed where justified. Iterations 0 and 1 are its first round, so I get value while the system is being built.

## Done when

1. I can start a campaign in Workbench from a sentence.
2. The factory finds worthwhile work I did not specify.
3. An evaluator attempts a real task and produces usable evidence.
4. A campaign uses outside product research.
5. The factory derives opportunities from its own history.
6. Chosen opportunities become real work through the factory.
7. Results separate measured outcomes from judgment.
8. Campaigns survive interruptions and stay within limits.
9. I can understand, redirect, pause and end autonomous work.
10. The first Workbench campaign visibly improves the product.

Tests cover lifecycle, persistence, budgets, deduplication, cancellation, evidence, recovery and the hand-off into the factory. Product docs are updated as behavior ships.

The closing report says: what I can now do and how to start the next campaign; what was built and shown working; what the first campaign found and improved, with before and after; real costs; limitations, unverified assumptions and open decisions; and the best remaining opportunities.

## Not in scope

Multi-track release trains, unrelated refactors and speculative infrastructure.

## Decided

January 1, 2027:

- Starting a campaign is my go-ahead for it to file work within its scope and budget. Observe files only its own investigation. The workspace rule [Design here, then file feedback](../../../../agent-rules/rules/design-here-then-file-feedback.md) needs that exception before iteration 3.
- Improve ships **everything reversible**, visible changes included. Consequential design choices still wait for me.
- Campaigns live in **Factory**.
- **Viant and Tagger never improve themselves.** No idle cycle or campaign picks them, in any area or level. Feedback I send about them works as before. Since replaced: both now get lists, and nothing is built for them unless you file it.

## Open

- One campaign session, only when nothing of mine waits, may be too slow to show results within hours. Revisit after iteration 3.
- "Intervention" has no recorded measure, which the 50% objective needs: which of questions, follow-ups, stops, reviews and manual recoveries count?
