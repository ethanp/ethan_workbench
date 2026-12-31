# Workbench verification

Paths are relative to Flutter/workbench. The product guide describes behavior at commit 16b3c0f, plus the later layout fixes to Commit all and the project list on the phone.

## Observed

```sh
flutter test
```

All 409 tests passed on December 24, 2026. The suite uses made-up projects, jobs, backups and feedback. It covers queue order and cancellation, session restore, batch verdicts, time left, change checks, install retries, build locks, backup problems, commit flows, question answering, line age and the command line and MCP interfaces.

After permission prompts and plans were added, these passed 21 and 22 tests:

```sh
flutter test --no-pub test/feedback_screen_test.dart
cd feedback_service && node --test
```

With older pages in History and the fixes to change checks, installs, cancelled deploys, backup limits, daemon restarts and drafted messages, the whole suite passed, 454 tests. That run used a copy with lib/commit as last committed plus credential redaction, because commit on the phone was being built at the time. The ledger query for older pages was run against a throwaway SQLite table, not through PowerSync.

With Commit, Commit all, Diff and Line age on the phone, the whole suite passed, 480 tests. repo_http_routes_test commits and pushes only throwaway repos with a local bare remote. It covers refusal without the password, unknown repos, a repeated submission, a lost connection and a repo that changed after review.

These were also done by hand against three made-up repos and a copy of the service on another port:

- In the iPhone simulator: a commit refused because the repo had changed, the same commit then made and pushed once, Commit all over two repos, and Line age with one month opened.
- In a debug Mac build: Commit all with changes open, committing three repos and pushing two.
- Every new route answered 401 without the password and with a wrong one.

The Commit, Commit all and first iPhone Line age images are captures of those runs. The other images in SCREENS.md already existed in screenshots and test/goldens and were not rerendered. Each was inspected against its caption. Those come from widget tests with made-up data. Some widths and the Server screen have no image.

On December 28, 2026, stopping a session and looking back at design-first work were checked by `node --test` in feedback_service and by feedback_screen_test, which rerendered the design and progress images. `claude stop` was replaced by a stand-in there, so no real session has been stopped from Workbench. Reviews asked before this change that a later one had replaced were not kept and cannot be shown.

On December 29, 2026, unfinished sessions were checked with the whole suite, 533 tests, and projects_screen_agents_test drew the list at iPhone width and three window widths with made-up sessions. With the hook installed, `workbench agents` listed the real open session that wrote this line from a command.

The Agents tab passed with the whole suite, 540 tests, and agents_screen_test drew it at iPhone width and two window widths. In a debug Mac build against the running daemon, the project list marked the right repos and the tab counted the sessions at work.

earlier_deploys_test and changes_since_install_test cover whose changes a deploy held, on real files. deploy_waits_test covers who waits to ship. deploy_holds_test covers when a session's deploy is held and what lets it go, and agents_at_work_test that asking to deploy counts as done. agents_at_work_test also runs the real hook on made-up tool calls to check how far a session is, and agents_screen_test draws it.

deploy_script_test runs the real `deploy.rb` with a fake `flutter` and a throwaway Applications folder. It covers edits during a build, Install again, a failed copy and an interrupted swap. Separately, the source hash from `deploy.rb` matched Workbench's own for all 18 app and platform pairs in the workspace.

Unused build output, December 30, 2026: `node --test factory/build_sweep.test.mjs` passes. The launchd job's first run removed 13.6 GB, left Workbench alone while it was in use, and free disk rose from 58 GB to 71 GB. The 4:00 schedule itself was not yet observed.

## Source map

| Topic | Source | Behavioral check |
| --- | --- | --- |
| Projects, repo groups | lib/projects/project_scanner.dart, project_list_entry.dart | project_scanner_test, project_list_entry_test |
| Changed status | lib/deploy, lib/projects, deploy.rb `source_files` | deploy_source_hasher_test, deploy_script_test |
| Queue and cancel | lib/deploy/deploy_pipeline.dart, deploy_wait_queue.dart | deploy_pipeline_queue_test, deploy_wait_queue_test |
| Restart and restore | lib/deploy/deploy_session_persistence.dart, lib/server | deploy_session_restore_test, daemon_restart_after_queue_test |
| Install retry | deploy.rb, lib/deploy/install.dart | deploy_install_retry_test, deploy_install_retry_contract_test |
| Time left | lib/deploy/deploy_duration_estimate.dart, deploy_job.dart | deploy_duration_estimate_test, deploy_stage_duration_estimate_test, deploy_job_time_left_caption_test |
| Deploys screen: queue, verdicts and older pages | lib/deploy/deploy_batch.dart, deploy_batch_apps.dart, loaded_deploy_history.dart, deploys_screen.dart, deploy_queue_section.dart | deploy_batch_test, loaded_deploy_history_test, deploys_screen_test, phone_home_tabs_test |
| Build locks | lib/build | build_locks_test |
| Debug runs | lib/run | local_run_progress_test, flutter_run_output_test, run_log_noise_filter_test |
| Commit and Line age from the phone | lib/server/repo_http_routes.dart, lib/server/known_repos.dart, lib/phone/remote_working_tree.dart, lib/phone/remote_line_age.dart | repo_http_routes_test |
| Who is changing what | lib/agents, agent_work, lib/server/agent_http_routes.dart, lib/cli/agent_commands.dart | agents_at_work_test, agent_commands_test, projects_screen_agents_test, commit_all_dialog_test, agents_screen_test |
| Commits and drafts | lib/commit | commit_screen_test, commit_all_dialog_test, commit_message_writer_test, git_working_tree_test |
| Line age | lib/line_age | user_code_test, line_age_analyzer_test, line_age_cache_test, line_age_repo_shares_test |
| Backups | lib/backups | backup_report_test, backups_list_test, postgres_dump_test |
| Feedback and questions | lib/feedback, feedback_service | feedback_screen_test |
| Phone and sign-in | lib/phone | phone_home_tabs_test, server_unreachable_test |
| Layout | lib/projects/homescreen_layout.dart and row columns | workbench_row_composition_test, project_workbench_row_widths_test |
| Command line and MCP | lib/cli, bin | workbench_cli_test, workbench_mcp_server_test, smoke_server_api_test |
| Power | lib/power | None |
| Pipeline stages and recorded times | feedback_service (start_sessions.mjs, session_router.mjs, session_progress.mjs, mac/feedback_copies/release_train.mjs), factory, lib/deploy | release_train.test.mjs, start_sessions_overlap.test.mjs |

## Inferred from source

- A daemon restart waits for a starting debug run through `needsDaemonUntilUp`. The rule is tested, the wait with a live run is not.
- The 7:30 PM example and the gap a 24-hour limit left follow from the 03:30 dump timer and hourly copy in ../../infra/backup, a copy that keeps file times, and `overdueAfter` in lib/backups/sync_database_backup.dart.
- Which questions are listed comes from feedback_service/README.md and question_hook.mjs.
- The time-left and batch examples were worked by hand from the rules.

DECISIONS.md draws on the owner's statements, README.md, AGENTS.md, comments beside the code and commit messages.

## Remaining gaps

- No live deploy or feedback answer was performed, and no real repo was committed or pushed.
- Commit from a physical iPhone, and a connection lost during a commit on a real network, were not tried. Tests cover the second with a simulated loss.
- The power reading was not exercised.
- Recording the built source and the swap into /Applications were not run in a live deploy.

On December 30, 2026, the work record was checked with the whole suite, 598 tests, and `node --test` in feedback_service, 77 tests. feedback_screen_test drew it at iPhone and Mac widths with made-up sessions (the two feedback-work-record images). It was not viewed with real sessions on the deployed server.

On December 30, 2026, **Changes** on a resolved item was checked with feedback_changes_dialog_test (which drew the three feedback-changes images with made-up data), feedback_screen_test, and `node --test` for the landing, the combined diff and the service. No item has been resolved against the deployed server with it.
