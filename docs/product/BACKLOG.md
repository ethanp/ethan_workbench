# Backlog

This page describes behavior we still want to implement.

## Seeing agent work

[Seeing agents work](PRODUCT.md#see-your-agents-work) is a core requirement. These are the gaps against it. None of them has been designed or scheduled.

| Gap | What it means for you |
| --- | --- |
| A plan is seen only for feedback sessions and project threads | Any other session shows the last thing it did, its tests, commits and installs, and no plan |
| The diary does not see permission prompts or plan approvals | Time spent on them counts as whatever Claude was doing before |
| A closed session is not listed | Changes it left uncommitted belong to no one in the list. A deploy that carries them says **A closed session**, without its title |

## Held-out tasks

For checking whether [product improvement](IMPROVEMENT_ITERATION.md) made Workbench better. Run them only when evaluating, and do not design or tune against them.

| Task | Done when |
| --- | --- |
| Is my data safe? Find out whether every app's data was backed up lately, and whether any backup looks wrong | You can name each app with a problem and the problem, or say there is none |
| What work is left lying around? Find the uncommitted changes on the Mac and who they belong to | For each repo with changes you know whether a session is still on them or you must commit them |

## Requested

- [Autonomous product improvement](IMPROVEMENT_ITERATION.md): every improvement now starts with you noticing it and asking. The aim is that real tasks in your apps get done quickly and easily, with the factory finding, designing, building and checking that work with little supervision. Six items, each after the one before, none started:
  - [0. Baseline and evaluator](improvement/0_BASELINE.md), with the [Dashboard tab](improvement/0_DASHBOARD.md): nothing shows whether a change made a task easier, and health is spread over several screens. Aim: journeys a fresh agent can try again, one tab for alerts and metrics, and [red alerts on the phone](improvement/0_PHONE_ALERTS.md).
  - [1. Since you looked](improvement/1_FIRST_IMPROVEMENTS.md): what needs you, what failed and what improved take several screens, and a repaired failure disappears. Aim: a section on the Dashboard.
  - [2. Observe](improvement/2_OBSERVE.md): only you find problems. Aim: commission an objective and read ranked opportunities.
  - [3. Improve](improvement/3_IMPROVE.md): chosen work still needs you to file it. Aim: it ships within limits and is re-evaluated.
  - [4. Campaign](improvement/4_CAMPAIGN.md): an outcome takes many rounds you steer. Aim: several rounds and a short account.
  - [5. Idle cycle](improvement/5_IDLE_CYCLE.md): the factory's own waste waits to be noticed. Aim: it finds and fixes it within a budget.
- Measure what uses the Mac's memory (Claude sessions, deploy builds, test runs, train lanes) before limiting sessions or builds. Seen December 31, 2026: processes matching "claude" held about 4.6 GB, the largest group counted, by a rough name match only. The [overloaded Mac](RULES.md#an-overloaded-mac) rules limit test runs and train lanes, not sessions or deploy builds.
- After a few days of memory pressure records, say whether short of memory should mean critical (4) instead of warning (2) or more, and change `mac_load.dart` only once you say. If the Mac sits at warning most of the day, flaky reporting is effectively off and tests always run at the reduced rate. The level is in `~/.claude/test-times/*.json` and the train's `timings.jsonl`, recorded since December 31, 2026. Seen that day about 14:30: level 2 at load 17, swap 11.3 of 12 GB.
- Factory pipeline gaps: a session you opened yourself has no stage past Working and no estimate, and past time in a stage is not shown. [What is known](PIPELINE.md#what-the-factory-knows-about-time)
- [Faster deploy iteration](DEPLOY_ITERATION.md): the queue order, the install status in Feedback and the Plans view are built. Still open:
  - The staged install and two-build settings have only run against fake builds. Neither is on, and no timing target is verified.
  - Feedback does not show **Queued** or **Building**.
  - A build is not reused across jobs.
- Quick changes pass a long release train (wanted later, not built). When the running [train](PIPELINE.md) has much work left and changes that need no app build are waiting, it pauses once between two checks:
  - All waiting quick items are checked and landed together, then the long train restacks and goes on. Still one train runs at a time, and a train is passed only once.
  - An item waits if the long train's commits would no longer apply cleanly on top of it. Sharing files alone does not hold it.
  - The long train rechecks what the quick items changed, and passes for untouched packages still count. If it then fails, its send-back names the items that went ahead.
  - "Much work left" was proposed as over 10 minutes. On December 30 and 31, 2026, 16 trains took longer than that, the worst 62 minutes with 18 items leaving on the next. The 8 trains in the hour after app builds became native-change-only took 2 to 5 minutes, too few to show whether long trains are over.
  - Open: how a pause works with the train lock, the progress Factory shows and its estimates.
- Delete the Mac database left in `~/Documents` by the move to Application Support (December 31, 2026): `workbench_powersync.db` and `workbench_powersync.db.owner`. Nothing reads them now. A session's shell is refused when it opens the database, so whether it held changes not yet uploaded is not checked.
- Delete the two Node files kept for sessions opened before the port to Dart, each once no such session is open:
  - `agent_work/timed_test_run.mjs`, which forwards to `scripts/timed_test` (port landed December 31, 2026). Its match in the command evidence goes with it.
  - `agent_work/record_change_hook.mjs`, once the session hooks port has landed and `~/.claude/settings.json` names `record-change-hook.sh`. The one-time migration at the end of `feedback_service/mac/feedback-env.sh` and the installer's filter for the old name go with it. `line_age.yaml` keeps the path while it still classifies old commits.

## Discrepancies and risks

| Observation | Why it matters |
| --- | --- |
| A credential that does not look like one is still sent when a commit message is drafted | Only recognizable ones are blanked out |
| Once a commit's screen is closed after its push failed, nothing in Workbench offers to push it | It goes out with that repo's next commit, or by hand |
