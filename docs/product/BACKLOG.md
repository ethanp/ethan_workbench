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

- [Product improvement](IMPROVEMENT_ITERATION.md): improvements start with you noticing something, or with filing from a [campaign's lists](RULES.md#campaigns). Still open:
  - [0. Baseline and evaluator](improvement/0_BASELINE.md), with the [Dashboard tab](improvement/0_DASHBOARD.md): nothing shows whether a change made a task easier, and health is spread over several screens. Aim: journeys a fresh agent can try again, one tab for alerts and metrics, and [red alerts on the phone](improvement/0_PHONE_ALERTS.md).
  - [1. Now and since you looked](improvement/1_FIRST_IMPROVEMENTS.md): what needs you, whether there is room and what changed take several screens. Aim: answered at the top of the Dashboard.
- Measure what uses the Mac's memory (Claude sessions, deploy builds, test runs, train lanes) before limiting sessions or builds. Seen December 31, 2026: processes matching "claude" held about 4.6 GB, the largest group counted, by a rough name match only. The [overloaded Mac](RULES.md#an-overloaded-mac) rules limit test runs and train lanes, not sessions or deploy builds.
- After a few days of memory pressure records, say whether short of memory should mean critical (4) instead of warning (2) or more, and change `mac_load.dart` only once you say. If the Mac sits at warning most of the day, flaky reporting is effectively off and tests always run at the reduced rate. The level is in `~/.claude/test-times/*.json` and the train's `timings.jsonl`, recorded since December 31, 2026. Seen that day about 14:30: level 2 at load 17, swap 11.3 of 12 GB.
- Check that the installed apps know their version. It is read from the app bundle, which only a real install has. Once the iPhone and Mac both have a build from after January 1, 2027, copy any error report: its App section should list a date for this app, the Mac or daemon, and the home server, not **version not known**. The [notice about differing versions](SCREENS.md#versions-that-differ) depends on it: without a version it never shows.
- Check that [test runs leave no temp files](RULES.md#temp-files-of-a-test-run) in real use. From January 5, 2027: **Left by runs that died** on the Dashboard's Mac page should list only runs whose files are gone, and the temp directory should hold no `test_run_*` folder without a live run and no new `flutter_tools.*` folder of hundreds of MB. Large new ones would come from builds or other tools, which the folder per run does not cover.
- Compare the iPhone app with the Mac app, once both have the version in which the phone reads its [synced copy](SCREENS.md#macbook-out-of-reach) (January 2027). Before it shipped, it read a download of what the Mac had really published, but never synced with the home server on a device:
  - Actions, Deploys, Agents and Factory list the same projects, queue, history and sessions on both.
  - A deploy started on the Mac shows on the phone within about 3 seconds.
  - With the MacBook asleep for some minutes, every tab opens with **As of** and the time it went to sleep, and a finished deploy's log opens. In airplane mode the tabs still open.
  - The first launch of that version says that it is syncing, then fills in by itself.
  - The phone taking over from live answers depends on this. If the phone stays behind, the `PhoneDatabase` and `StatusFromHomeServer` lines of its app log say why.
- Check the closed port once the daemon that [listens on the Mac only](DECISIONS.md#ownership) is installed (January 2027). The Mac app, command line, Claude's tools and a feedback ship should all work as before, and:
  - From the home server, a connection to port 8787 at the Mac's home address is refused, and at its Tailscale address when Tailscale is on. On the Mac, `lsof -nP -iTCP:8787 -sTCP:LISTEN` shows `127.0.0.1:8787`, not `*:8787`.
  - At home with Tailscale off on the Mac, the phone shows status and a command from it works.
  - If the phone cannot send commands, its app is from before January 1, 2027 10:22 PM and has to be installed again.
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
- Check that a real answer waits for a bay. The next time you answer a session's question in Workbench while 3 others work, its item should read **Answered** and leave **Needs you**, Factory should still count 3 bays, and the session should go on with your answer once one frees, its dialog closing by itself. Only tests have shown this so far. Count bays on the Session bays screen for that time: never more than 3, unless you answered in a session itself.
- Check that a real question outlasts its hook. The one on feedback `20536d9e` (Whole Foods refunds), asked January 1, 2027 at 10:34 PM, reaches the hook's limit about 10:34 PM on January 2. After that, if it is still unanswered, it should still be in **Needs you**, and your answer should have session `37c263b9` going on within about two minutes of having a bay. If you answered it before then, check the next question left for a day. Only tests have shown this so far.
- Require tokens on the home server's database APIs, one app at a time, from about January 8, 2027. Until an app is switched, any device on the home network or Tailscale can read and change its data, and a website can add rows blindly. All ten apps are still open. You OK each app before it is switched.
  - How, and what to show first: "Requiring tokens" in `infra/README.md`. It needs several days in which the app was used on the phone and the Mac with no request without a token in the server's log. The versions that send tokens were installed the evening of January 1, 2027.
  - Order: Stocks, whose table looked empty, then Weather, Home and the rest, then Finances, then Health.
  - On the first app that saves something, confirm live that a refused upload stays queued and goes through once accepted. Only tests show it so far.
  - Finances also needs a signed 06:00 bank pull, and the Amazon order reader to have [its key](../../../finances/amazon_order_reader/README.md). Health also needs its MCP server and Workouts on the iPhone to read as `health_read_only`.
  - Done when, for every app, reads, writes and a website's form post without a token are refused, and both its iPhone and Mac versions still sync in both directions.
- Check agents' notes live once the January 2, 2027 change to them has landed and the daemon has restarted. Only tests have shown it so far.
  - `workbench agents workbench` answers and names the session `2150a856` as having notes that cannot be read, while that session is open. Line 21 of its log is the bad one.
  - For a feedback session at work, `workbench agents` shows the same steps done as its page in **Feedback**, also after a `report_plan` with `done` alone.
  - `~/.claude/settings.json` no longer registers the change hook for `report_plan`. Then the one-time step for it in `feedback_service/mac/feedback-env.sh` can go.
- Delete the Mac database left in `~/Documents` by the move to Application Support (December 31, 2026): `workbench_powersync.db` and `workbench_powersync.db.owner`. Nothing reads them now. A session's shell is refused when it opens the database, so whether it held changes not yet uploaded is not checked.
- Delete the two Node files kept for sessions opened before the port to Dart, each once no such session is open:
  - `agent_work/timed_test_run.mjs`, which forwards to `scripts/timed_test` (port landed December 31, 2026). Its match in the command evidence goes with it.
  - `agent_work/record_change_hook.mjs`, once the session hooks port has landed and `~/.claude/settings.json` names `record-change-hook.sh`. The one-time migration at the end of `feedback_service/mac/feedback-env.sh` and the installer's filter for the old name go with it. `line_age.yaml` keeps the path while it still classifies old commits.

## Discrepancies and risks

| Observation | Why it matters |
| --- | --- |
| A credential that does not look like one is still sent when a commit message is drafted | Only recognizable ones are blanked out |
| Once a commit's screen is closed after its push failed, nothing in Workbench offers to push it | It goes out with that repo's next commit, or by hand |
