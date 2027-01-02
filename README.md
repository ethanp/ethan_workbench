# Workbench

[Product guide](docs/product/PRODUCT.md) · [Screen walkthrough](docs/product/SCREENS.md)

Personal Flutter workbench for your app fleet and the agents that work on it. Seeing
what each agent does is a [core requirement](docs/product/PRODUCT.md#see-your-agents-work).

A **daemon** on the Mac wraps `deploy.rb` and answers an HTTP API on that Mac only. A macOS **companion**,
the command line and Claude's tools use it there. The **iPhone app** reaches it through the home server, and
Mac-side tools (line age, more later) operate on local repos.

## Ubiquitous language

These words **are** the product. Use them in the UI, HTTP, types, tests, and
comments. Do not invent a parallel vocabulary (for example `desk` for the
deploy queue). Workspace rule: `.cursor/rules/ubiquitous-language.mdc`.

| Term | Means |
|---|---|
| daemon | Headless process that owns port `8787` (open to this Mac only), the deploy queue, and local runs. It is a compiled program, seen in the process list as `workbench_daemon`; `scripts/workbench-daemon` builds it when its source has changed |
| Mac link | The one connection the daemon keeps open to the home server, so that a request made there reaches the Mac without an open port on it (`lib/mac_link`) |
| relay | The home server's end of the Mac link: answers `/mac/<path>` with the daemon's own answer, or says why there is none. It stores neither. The phone reaches the daemon only this way |
| version | When the newest commit to the source a program was built from was made. Of two, the later is the newer |
| version skew | The app and a program that answers it are of different versions, and something could not be read because of it (`lib/version_skew`) |
| companion | Mac UI. Client of the daemon when the daemon is already listening |
| deploy queue | Waiting jobs plus the one active run |
| idle | No waiting job and no active runner |
| factory | Everything that works for you on this Mac: sessions, deploys, local runs, their builds and simulators, and the services that start them |
| intake | The switch in front of the factory's pipeline. Closed, nothing new starts: no feedback session, timed test run or deploy |
| session bay | One of the 3 places for a feedback session at work. Held from when the session is given an item until it ships, asks something or stops (`lib/session_bays`, decided by `FeedbackBays`) |
| answered | The user has answered a session's question or review, and it waits for a bay to go on in |
| step | Where a change is on the Factory tab's line: design, implement, wait to test, test, wait for train, board train, ride train, land on main, deploy + install, resolve (`FactoryStep`). Finer than its stage |
| route | How an install came to its device: the feedback it brought, the train that carried it, the install. Selecting an install on the Session bays screen opens it |
| urgent | An item I want ahead of all else. It takes a session bay at once and ships on a release train of its own |
| bumped | A session stopped to free its bay for an urgent item. It keeps its conversation and copy, and goes on first once a bay is free |
| resolved | Installed and its feedback closed: the end of a change's time in the factory |
| shipment | What a session hands the factory for one item. It owns the apps that item reaches and their deploys, and is installed when those succeed ([shipments](docs/product/DOMAIN.md#shipments)) |
| utilization | The processor's load as a percentage of its cores |
| alert | One thing not running smoothly, told on the Dashboard: Failed, Needs you, Stuck, Over limit or Blind. A **dismissed** one is hidden until it happens again |
| grain | What the Dashboard watches, each with a page: Factory, Apps, Agents, Mac, Tasks |
| part | One app, step or outcome of a figure: a stretch of a grain's bar, a layer or line of its charts |
| campaign | The same request to every repo on a schedule, which keeps a list of wins for each ([rules](docs/product/RULES.md#campaigns)) |
| update | The feedback item that renews one repo's list. It changes no code |
| win | A change a campaign recommends for a repo |
| design doc | What a win would change and why, with code and UML diagrams |
| machine vitals | What the Mac under the factory has and draws: processor, memory, swap, disk, chip power and heat |
| held deploy | A waiting job a Claude session asked for, kept back while another unfinished session has uncommitted changes in what it builds. **Deploy anyway** or `--anyway` lets it go |
| job | Queue record of one deploy |
| deploy | A project on a platform, including its install step |
| plan / assignment | A recorded piece of work and its parts, kept by the daemon and shown under **Agents** → **Plans**. A coordinating session writes it with `workbench plans` |
| background deploy | A waiting deploy asked for together with others. One you wait on [goes ahead of it](docs/product/RULES.md#which-deploy-goes-next) |
| batch | Targets asked for together, or else deploys that ran one after another, each starting within 10 minutes of the previous one finishing. The Deploys screen gives one verdict per batch; a deploy done again within it counts by its last try |
| no change / cancelled | How a deploy can end besides succeeded and failed: it found nothing changed and installed nothing, it built the app but the iPhone was not home (not on iPhone, a success), or a person stopped it |
| journey | A task I really do, tried on the real screens over sample data by an agent that knows only the task ([journeys](journeys/README.md)) |
| sample world | The sample data and recorded effects a journey runs on |
| replay | A journey's recorded path repeated by plain code, with no model |
| install step | The deploy step that puts the built app on the iPhone or into /Applications |
| install | Performs an install step. A failed install step can be performed again without rebuilding |
| state folder | `.workbench/` in the Workbench checkout: the deploy and local run logs and status that coding agents read, and what Workbench saves to read back |
| ledger | PowerSync `deploy_runs`: the past deploys on the Deploys screen (not the live queue) |
| Mac status | What the daemon last knew of this Mac, kept on the home server: a PowerSync `mac_status` row for each kind of report (`MacStatusKind`), and the launcher icons in `project_icons` |
| local run | One `flutter run` the daemon owns for a project on a device (`macos`, `meSim`, `iphone`) |
| reload / restart / rebuild | The three ways to apply a code change to a local run, lightest first. **Reload** hot-reloads changed code (`r`); **restart** hot-restarts the app and resets its state (`R`); **rebuild** stops and runs `flutter run` again for native, `pubspec.yaml`, and pod changes. CLI: `workbench run reload|restart|rebuild` |
| build lock | One per project and platform (`workouts` macOS; the iPhone and the Simulator share iOS), because their builds write the same `build/` folder. A deploy holds it for the whole deploy and a local run from start until the app is up. A build that finds it held waits its turn, first come, first served, and says who holds it. `workbench builds` lists each lock's holder and waiters, named by Claude session title, `Workbench app`, `iPhone app`, or `workbench CLI` |
| unfinished session | A Claude Code session on the Mac with uncommitted changes that is still working or waiting for an answer. The project list marks its projects **Claude working** or **Claude waiting**. `workbench agents [project] [--wait]` lists every open session with how far it is and its uncommitted changes, or waits until the others are finished. The **Agents** tab lists those Feedback does not show, under the app each is changing, with each one's diff: sessions not started on feedback that are unfinished, and any with uncommitted changes on the Mac or work waiting to ship. A project's list covers the shared packages it uses. Needs the hook `agent_work/install-record-change-hook.sh` registers |
| copy | The checkout of every repo that a feedback session works in by itself, under `Active/.feedback_copies/`. **Feedback** reads that session's diff from it |
| run log | A local run's live `flutter run` output: warnings, errors, and the tool's own lines |
| info logs | The app's `ELogger.log` lines, which `flutter run` never prints, streamed from its VM service into the run log while the toggle is on |
| restart after queue | Daemon exits once no deploy is left and no debug run is starting, and its code compiles; LaunchAgent brings it back |
| SOURCE / DEPLOY / DEBUG RUN | The pinned headers over repository actions, install targets, and local run devices. Supported physical devices line up across DEPLOY and RUN, followed by Simulator in RUN. SOURCE shows Commit or folder Diff, then Line age where available. The phone shows one of the three at a time, switched between **Source**, **Deploy** and **Run**, with a column per target. |
| project identity | The launcher icon leads the row. Its color lightly tints the project name. When the app's backup is overdue, the whole row is red and the end of the name line says `No backup in 2d`. |
| table / card / tall card | The list chooses the first arrangement that fits. A table puts targets beside the project name. A card puts them below it. A tall card puts SOURCE and BACKUPS on one line, with DEPLOY and RUN side by side under it; when that is too wide, BACKUPS moves to a last line. Every entry shares the measured widths. |
| detail order | Once stacking is insufficient, all rows drop the same labels in order from DEPLOY target names through SOURCE titles, separate DEPLOY status words, full RUN device names (`Phone` and `Sim` remain), DEPLOY ages, and the short RUN names. Queued and running deploys keep a visible status or estimate. |
| Actions tab | The project list: deploy, run, commit and measure each project |
| Deploys screen | Opened from Factory. The deploy queue, then past deploys by batch. The same on the Mac and the phone; a wide window shows the selected batch or a deploy's log beside them |
| side panel | The selected run, beside the project list. It folds to a strip, and opens on its own screen where both do not fit |
| Commit all | The sparkle action beside Deploy. Drafts a commit message for every changed repo through the home server's LLM proxy, shows them all for editing with the changes behind each, then commits the ticked repos and pushes those with a remote. Diffs go to OpenAI; the contents of `.env` and key files do not, and credentials recognized in other files are blanked out |
| project order | Always alphabetical by the name shown, ignoring case, on the Mac and the phone. Deploys and source changes never move a row. A repo group sorts by its repo name, and its apps are alphabetical within it |
| repo group | Projects that share one git repo (a monorepo's apps), joined into one block in the project list. Its header row holds the repo's Line age and Commit; each app row's SOURCE shows a Diff of that app's own folder |
| line age | How many of a repo's lines were last touched in each month. The button shows the repo's line count, `…` while it is first counted, `no code` when nothing in it counts, or `failed` |
| user code | The files Line age counts: the paths a repo's `line_age.yaml` lists. Without that file, all its code except Flutter's `ios/`, `macos/` and other platform folders |
| domain | What a part of the code is for, in the app's own words (`Plan retirement`, `Read Apple Health`). `line_age.yaml` names each one, across languages, and Line age colors the chart by it |
| backup | A sync app's newest nightly database dump copied to this Mac (`~/Backups/postgres/<app>/`). **Overdue** when the newest is more than 40 hours old or there is none |
| round | One nightly run on the home server that backs up every sync app. The Mac copies its dumps hourly |
| slow checks | What makes agents' checks slow, ranked by what it cost in the past 7 days: a test file whose last five timed runs took over 15 s at the median, and whole test suites that ran side by side. **Slow checks** on the Agents tab lists them, and **Fix this** sends one to Claude as feedback. A whole suite run through it goes as a few bundle files (`lib/checks/test_bundles.dart`), and a file that fails bundled but passes alone is listed in `~/.claude/test-unbundled.json` and not bundled again until it is taken off; on the release train it also joins the flaky tests item. Only runs through `scripts/timed_test` are timed, `*.test.mjs` files included; `scripts/test_times` says what each session waited and ran ([what is recorded](docs/product/RULES.md#what-a-test-run-records)). A run made while the Mac was overloaded counts for no file. The script also stops a run in which one test has not finished after 90 s (`STUCK_TEST_SECONDS`) and names it, in place of Flutter's silent ten-minute wait. Stopping the script, or whatever called it, ends everything the run started and removes its [temp files](docs/product/RULES.md#temp-files-of-a-test-run), and each run first does so for a force-killed one |
| restore check | The home server's Sunday test: it restores each app's newest dump and compares it with the live database |
| backup problem | Something wrong with the backups now: a stopped or failed round, an app left out of the last one, a dump that cannot be read, a failed or overdue restore check, or the Mac not reaching the home server for a day. The Backups list leads with these, and its badge and the Actions tab's count them. One cause that affects every app counts once |
| feedback | A message, a screenshot or both, sent from inside a synced app and kept on the home server (the service in `feedback_service/`). The Feedback tab reads it straight from there, so it works with the Mac asleep |
| waiting / working / waiting to test / testing / merging / deploying / resolved | How a piece of feedback stands, as its section of the list and the chip on its page say it: the name and color of its Factory stage, decided by the same code that places its card (`FeedbackStages`). **Waiting to test** is a test run that holds no test slot yet, the release train's testing included; one run of the session holding a slot makes it **testing**. Both are known only from the Mac's test runs, so with the Mac out of reach it reads **working**. Claude Code moves the item over the `feedback` MCP server, **resolved** with a sentence on what was done, a shorter one the list shows, plus before and after screenshots when the fix shows on screen. **Open** is everything not resolved |
| your review | Feedback that waits for me to pick a design, or to answer about a build that departs from it. It holds up no other item |
| stopped | Feedback whose session I stopped, or whose session ended without resolving it, or whose sessions never began three times in a row. Nothing more happens until I press Resume or send a follow-up, so it is listed under **Needs you** |
| blocked | Feedback no session is on because of another item, listed apart from the stage cards, with a link to that item. Either a session or I recorded that it cannot be done until that one is resolved, with why, or that one's session has no copy of the code of its own, so its unfinished work is where the next one would work |
| question | What a Claude Code session on the Mac is waiting to be told: an open dialog, or a reply that ended in a question. It covers terminal, IDE, desktop app and project thread sessions, not cloud ones. Answered in the Feedback tab or in the session, whichever comes first. It may carry pictures, and a feedback session's question also shows the screenshot that was sent |
| permission prompt / plan | A tool call or plan a session may not go ahead with until I allow it. Listed with the questions and shown word for word. The Feedback tab can turn it down or open the session; only the session can allow it, since any session could read the feedback service's password and approve its own |
| progress | What a feedback session has shown so far: its own **plan**, its **diary** (how its time went and a summary of each thing it said, with its time) and the **tokens** it used. Nothing guesses how far along it is |
| How it went | The card on feedback that draws its sessions' progress and its time with the factory as one bar, with your messages on it |
| work record | The progress of every earlier session on a piece of feedback, kept after it is resolved, so slow or token-heavy sessions can be looked into |
| design first | Feedback I want to see designed before it is built. Its steps: **design** (a session draws five), **pick** (I choose), **build**, **review** (only when the build departs from the design: I answer about that), **ship**. My pick approves shipping a build that matches it. A follow-up of mine saying to ship without showing designs waives the pick; the session ships by quoting it |
| hand-over | Sending finished, uncommitted changes in the checkouts under `Active/` to the release train as feedback that is already built: `workbench hand-over`, or the button on a held checkout. [How](docs/product/WORKFLOWS.md#hand-over-work-done-on-main) |
| held checkout | A checkout whose uncommitted files the release train waits on, listed under **Needs you** |
| With the factory | Feedback its session has shipped and the factory has yet to resolve. It is listed under its Factory stage, and a line says where it is: waiting for a release train, the check the train runs, what is installing. One sent back says what failed until a session takes it |
| Needs you / stage cards | The Feedback tab's working sections: open questions, held checkouts and stopped feedback, then a card per Factory stage for feedback a session or the factory has or will take, only what no question is already asking about. The stages run in the Factory's order, from Waiting to Deploying, with Blocked right after Waiting. The tab's badge counts both |
| steps held up | How many of a session's steps wait for an answer. Needs you lists the question holding up the most first, then the one waiting longest |
| rows / size | What a table's backup holds, counted by reading the dump on the Mac (`GET /backups`). Size is the uncompressed data, so it is larger than the dump file |

### `line_age.yaml`

Each repo keeps its own, at its root. A new repo works without one, grouped by
folder.

```yaml
user_code:
  Read Apple Health:
    - ios/Runner/HealthKitBridge.swift
    - lib/**/*health*
  Rules: rules/**.md
  Shared UI: lib
```

- Only listed paths count, and a file goes to the **first** domain that lists
  it. End with a broad path such as `lib`, so new files still count.
- A path is a folder, a file, or a glob for either.
- A folder counts its code in any language, not its prose, JSON or images. To
  count those, name the file or its type: `rules/**.md`, `scripts/deploy`.
- Generated Dart, `pubspec.yaml` and files git ignores never count.

### Screenshots

![Projects](screenshots/projects.png)

## Security

The daemon, or the Mac app when it serves instead, listens on **loopback only**: no other device can connect to its port. Requests from elsewhere reach it only down the [Mac link](feedback_service/README.md#the-mac-link), which the Mac opens to the home server. Every request also needs a **shared password** from `.env`:

1. Set `SERVER_PASSWORD` in the Mac companion `.env` (gitignored) and restart the server.
2. The iPhone app has the same `.env` bundled in it, so there is nothing to type. It sends the password with every request, through the home server ([both passwords](feedback_service/README.md#the-mac-link)).
3. Project list / deploy / job APIs require a matching bearer password. `/health` stays open for checks that it is up.
4. If `SERVER_PASSWORD` is empty/unset, the server **fails closed** (everything except `/health` returns 401).
5. To revoke phones: change `SERVER_PASSWORD` and restart the daemon. A phone then says that the passwords differ until its app is installed again.

Keep the home server on a network you trust (home network or Tailscale), and don’t port-forward its service to the public internet. A stranger who can reach it **and** knows both passwords could **deploy or run your Flutter apps** on your Mac/sim/phone, **read your uncommitted changes, and commit and push your repos**. The phone and the Mac talk to the home server over plain HTTP, so anyone who can read that network's traffic can read the phone's passwords.

## Setup

```bash
cp .env.example .env
```

Edit `.env`:

| Variable | Purpose |
|---|---|
| `SERVER_PORT` | The daemon's port on loopback (default `8787`) |
| `SERVER_PASSWORD` | Shared password for everything that asks the daemon (required). Install the phone app again after changing it |
| `FLUTTER_ROOT` | Absolute path to the folder that contains your Flutter apps |
| `DEPLOY_RB` | Optional. Defaults to `$FLUTTER_ROOT/workbench/deploy.rb` |

The phone and sync need the home-server hosts and `FEEDBACK_PASSWORD` in `../ethan_sync/home_server.env`. Sync (optional but required for deploy history / ledger) also needs `POWERSYNC_JWT_SECRET` in this `.env`.

```bash
flutter pub get
```

## Local data (debugging)

| What | Where |
|---|---|
| Sync / server env | `Flutter/workbench/.env` (gitignored) |
| PowerSync SQLite | Mac: `~/Library/Application Support/com.ethan.workbench/workbench_powersync.db`; phone: its Documents folder (`AppIdentity`) |
| macOS app support | `~/Library/Application Support/com.ethan.workbench` |
| Bundle id | `com.ethan.workbench` |

Server-side history lives in Postgres `workbench.deploy_runs` on the home server.

The daemon also keeps its status there, in `mac_status` and `project_icons`, for
the phone to read with the Mac asleep. Each row is what the HTTP API answers for
that kind, without logs, diffs or file contents, and is written only when what it
says has changed: after queue, job and run updates, every 5 minutes, and at once
for the kinds named in `POST /status/refresh`, as `{"kinds": ["agents"]}`,
which the phone posts for what its open screen shows. The phone syncs these
tables and `deploy_runs` into its own database, reads status only there, and
writes none of them.

## Run

**1. Mac companion** (without the daemon it does the daemon's work, so leave it running):

```bash
cd workbench
flutter run -d macos
```

**2. iPhone app** (to install it: same Wi‑Fi, phone unlocked, Developer Mode on):

```bash
cd workbench
ruby deploy.rb ios --force
# or: flutter run -d <your-iphone-id>
```

Open Workbench on the phone and deploy projects from the list. The phone connects only to the home server, never to the Mac. Away from home it needs Tailscale on, only to reach the home server.

On the Mac companion, projects with an `ios/` folder also get a **meSim** plate: boots the iPhone Simulator named `meSim` if needed, then `flutter run` on it (same hot reload / stop controls as macOS Run). Its **iPhone** Run cell does the same on the physical phone `flutter devices` finds (cable or Wi‑Fi, unlocked, Developer Mode on).

## Manual deploys from other apps

`deploy.rb` ships in this repo. From any Flutter app directory:

```bash
ruby ../workbench/deploy.rb ios
ruby ../workbench/deploy.rb ios --force
ruby ../workbench/deploy.rb macos
```

A deploy keeps its `.deploy_*_hash` fingerprints beside the app and adds them to
the repo's `.git/info/exclude`, so they never show as changes and an app needs no
`.gitignore` line for them.

## Dependencies

- [ethan_utils](https://github.com/ethanp/ethan_utils) (via path)
- Flutter, Xcode, a physical iPhone for device installs

## Renaming this app

See [RENAME.md](RENAME.md).
