# Backlog

This page describes behavior we still want to implement.

## Seeing agent work

[Seeing agents work](PRODUCT.md#see-your-agents-work) is a core requirement. These are the gaps against it. None of them has been designed or scheduled.

| Gap | What it means for you |
| --- | --- |
| A plan is seen only for feedback sessions and project threads | Any other session shows the last thing it did, its tests, commits and installs, and no plan |
| The diary does not see permission prompts or plan approvals | Time spent on them counts as whatever Claude was doing before |
| A closed session is not listed | Changes it left uncommitted belong to no one in the list. A deploy that carries them says **A closed session**, without its title |

## Requested

- Measure what uses the Mac's memory (Claude sessions, deploy builds, test runs, train lanes) before limiting sessions or builds. Seen December 31, 2026: processes matching "claude" held about 4.6 GB, the largest group counted, by a rough name match only. The [overloaded Mac](RULES.md#an-overloaded-mac) rules limit test runs and train lanes, not sessions or deploy builds.
- After a few days of memory pressure records, say whether short of memory should mean critical (4) instead of warning (2) or more, and change `mac_load.dart` only once you say. If the Mac sits at warning most of the day, flaky reporting is effectively off and tests always run at the reduced rate. The level is in `~/.claude/test-times/*.json` and the train's `timings.jsonl`, recorded since December 31, 2026. Seen that day about 14:30: level 2 at load 17, swap 11.3 of 12 GB.
- Factory pipeline gaps: a session you opened yourself has no stage past Working and no estimate, and past time in a stage is not shown. [What is known](PIPELINE.md#what-the-factory-knows-about-time)
- [Faster deploy iteration](DEPLOY_ITERATION.md): the queue order, the install status in Feedback and the Plans view are built. Still open:
  - The staged install and two-build settings have only run against fake builds. Neither is on, and no timing target is verified.
  - Feedback does not show **Queued** or **Building**.
  - A build is not reused across jobs.
- Delete the Mac database left in `~/Documents` by the move to Application Support (December 31, 2026): `workbench_powersync.db` and `workbench_powersync.db.owner`. Nothing reads them now. A session's shell is refused when it opens the database, so whether it held changes not yet uploaded is not checked.
- Delete the two Node files kept for sessions opened before the port to Dart, each once no such session is open:
  - `agent_work/timed_test_run.mjs`, which forwards to `scripts/timed_test` (port landed December 31, 2026). Its match in the command evidence goes with it.
  - `agent_work/record_change_hook.mjs`, once the session hooks port has landed and `~/.claude/settings.json` names `record-change-hook.sh`. The one-time migration at the end of `feedback_service/mac/feedback-env.sh` and the installer's filter for the old name go with it. `line_age.yaml` keeps the path while it still classifies old commits.

## Discrepancies and risks

| Observation | Why it matters |
| --- | --- |
| A credential that does not look like one is still sent when a commit message is drafted | Only recognizable ones are blanked out |
| Once a commit's screen is closed after its push failed, nothing in Workbench offers to push it | It goes out with that repo's next commit, or by hand |
