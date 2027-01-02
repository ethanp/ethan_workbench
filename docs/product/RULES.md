# Rules

## Is an app changed?

Workbench compares the source now with the source that the last successfully installed build for that platform was made from.

| Status | Condition | In "Deploy N changed"? |
| --- | --- | --- |
| Never | No recorded deploy on this Mac | No |
| Changed | Source differs | Yes |
| Current | Source is the same | No |

| Edited | iPhone cell | Mac cell |
| --- | --- | --- |
| The app's `lib`, `pubspec.yaml` or `pubspec.lock` | Changed | Changed |
| An asset, font or shader that the pubspec bundles, including `.env` | Changed | Changed |
| Anything in `ios`, such as a Watch app or the Xcode project | Changed | Stays |
| Anything in `macos` | Stays | Changed |
| Files that builds generate, tests, docs, assets the pubspec does not bundle | Stays | Stays |
| A local package's Dart file that the app's code reaches | Changed | Changed |
| A local package's Dart file that it does not reach | Stays | Stays |
| Anything else in a local package's `lib`, its pubspec, or what its pubspec bundles | Changed | Changed |
| The rest of a local package, such as its README | Stays | Stays |

Renaming a counted file is a change too. Packages count directly or through another package.

Example: `books` and `health` both use a shared package. Editing a file only `books` imports makes `books` Changed and leaves `health` Current.

The source is noted just before the build starts and recorded once that build is installed. An edit made while it builds leaves the app Changed, and so does one made between a failed install and **Install again**. The next deploy picks it up.

The comparison is with the recorded source, not the device. Workbench cannot tell that someone deleted the app from the phone.

The deployed age is the later of this Mac's record and the synced one. A **No change** deploy does not reset it.

## One verdict per batch

A deploy joins the batch when it starts less than 10 minutes after the previous one finished.

| Previous finished | Next started | Batch |
| --- | --- | --- |
| 9:00:00 | 9:09:59 | Same |
| 9:00:00 | 9:10:00 | New |

Within a batch, each app and platform counts once, by its last try. The first of these that applies is the verdict: ongoing, failed, cancelled, not on iPhone, succeeded, nothing to deploy.

Example: `books` on iPhone, `books` on Mac and `health` on iPhone run together, and `health` fails. That reads `1 of 3 deploys failed`. Deploy `health` again 4 minutes later and it succeeds. There were four deploys but three count, so it reads `All 3 deploys succeeded`.

The failure a retry got past is still told: the batch's row reads `3 · 1 retried`, and opening it shows the first try's reason. Wait 10 minutes instead, and the old batch keeps its failure while a new batch says `Deploy succeeded`.

The Deploys screen loads 100 deploys at a time, back to the first one recorded. While older ones are still loading, a batch that may be missing its first deploys is held back, so no verdict is given on part of a batch.

## Time left

Each step's typical time is the median of that app and platform's successful deploys, up to the latest 12. If at least two of them match on forced or not forced, only those are used. An even count averages the middle two.

Time left is what remains of the current step plus the typical time of each later step.

Say Build typically takes 70 s, with 90 s the longest seen. Install takes 20 s and Save 1 s.

| Time in Build | Left in Build | Total left | In the list |
| --- | --- | --- | --- |
| 30 s | 70 − 30 = 40 s | 61 s | `~2m left` |
| 31 s | 39 s | 60 s | `~1m left` |
| 75 s | 90 − 75 = 15 s | 36 s | `~36s left` |
| 95 s | 0 | 21 s | `~21s left` |

The list rounds minutes up. The open job shows `~1m 1s left`. When nothing remains, the list says **Overdue** and the job says **Taking longer than usual**. Neither means it failed.

If a remaining step has no history, the whole deploy's typical time is used instead. A new app borrows the platform's recent deploys of other apps. An install-only retry gets no estimate. The queue total adds the waiting deploys' typical times, with `+` when any of them has none.

## Backup problems

A red project row always has a problem behind it in Backups. Backups also reports problems that turn no project row red. Its own list turns a row red for any problem of that database.

| Where | Rule |
| --- | --- |
| Project row turns red | The app's newest backup is more than 40 hours old, or missing |
| Backups list, its badge and the Actions tab's | The problems below |

| Problem | Condition |
| --- | --- |
| Not reaching the home server | Mac has not copied for more than 24 hours |
| No backups on the Mac | No round was ever copied |
| Nightly backups have stopped | Last round is more than 40 hours old |
| Never restore-checked, Restore check overdue | None, or more than 8 days old |
| Home server warning | The server reported one |
| Last backup failed | The app's dump failed in the last round |
| Not in the last round | The app's newest dump is 12 hours or more older than the round |
| Backup overdue | The app's newest dump has just passed 40 hours, minutes before its round does |
| Backup cannot be read | The Mac cannot read the dump |
| Restore check failed | Restored data did not match |

When the Mac is not reaching the server, the stopped-round and overdue-check problems are held back, since the Mac cannot know.

Example: the last round ran Monday at 3:30 AM. If Tuesday's never reaches the Mac, the rows turn red just after 7:30 PM Tuesday, 40 hours later, and Backups says nightly backups have stopped. A Mac that sleeps through Tuesday morning has until that evening to copy the new one without any row turning red.

## What Needs you lists

| From | Listed |
| --- | --- |
| A terminal, editor, desktop or project thread session on the Mac: a question dialog, or a reply ending in a question | Yes |
| The same sessions: a permission prompt or plan of any length | Yes, in full, to turn down only |
| A subagent's question | Through the session that started it |
| A question a project thread puts in a message | The session is told to ask it as a dialog, which is then listed |
| An unattended run's permission prompt | No. It is refused at once |
| A cloud session | No. The project's Overview in Claude lists threads that wait |

So an empty list does not prove that no session is waiting.

How long it stays:

| Asked by | Stays until |
| --- | --- |
| A session on a piece of feedback: a question | You answer it, it is answered in the session, you stop the session, or the item is closed or goes to another session. Days, a restart of the Mac and a session that has ended do not remove it |
| Any other session: a question | The same, but for at most 24 hours, and only while the session runs. After that no answer from here could reach it: answer in the session |
| Any session: a permission prompt or plan | It is settled in the session or turned down here, for at most 24 hours and only while the session runs |

Workbench's own question of [which session takes new feedback](WORKFLOWS.md#say-where-new-feedback-goes) is listed too, for 2 minutes. It holds up no steps.

The question holding up the most steps comes first, and among equals the one waiting longest.

| Asked by | Steps held up |
| --- | --- |
| A session that keeps a progress checklist, as project threads do | The steps left on it, and at least 1 for a dialog or prompt |
| Any other session: a dialog, plan or permission prompt | 1 |
| Any other session: a reply that ended in a question | 0 |
| A subagent's permission prompt | 1, since the session can go on |

The row names the number when it is more than 1.

A checkout whose uncommitted files the release train waits on is listed too, on the Mac and the phone. [Its rules](#when-uncommitted-files-hold-the-train)

## When uncommitted files hold the train

The train will not land a change on a file that has uncommitted changes on the Mac. **Needs you** then shows one entry for each such checkout, saying how many items wait. It goes once the files are out of the way.

| The entry lists | Rule |
| --- | --- |
| Files | Those a waiting item also changes, and any other uncommitted file there by a writer of one of them, so that handing over does not split a change |
| Writer | A session only when its own edit is the latest write and no other session edited the file since its last commit. A change made by a shell command, such as `sed` or `git apply`, reads **Unknown writer** |
| Still working | A session that wrote to the file has not finished its turn |

**Hand over to the train** moves the listed files to a branch and files them as [an item already built](WORKFLOWS.md#hand-over-work-done-on-main). It asks first while a writer is still working. Nothing is discarded from there.

`workbench hand-over` run by a session is stricter: it refuses a file that another session edited since its last commit, or whose latest change it cannot trace to the caller. It takes a whole file, never some of its lines. A change another session made earlier with a shell command cannot be seen.

## What line age counts

| Repo has `line_age.yaml` | Counts | Grouped by |
| --- | --- | --- |
| Yes | Only the paths it lists. The first matching domain wins | Domain |
| No | All code except Flutter's platform folders | Directory, up to three levels |

A listed folder counts code in any of the languages Workbench knows. Markdown, and files in no known language, count only when a pattern names them. Generated Dart files, installed dependencies, ignored files and package or tool configuration never count. JSON is not treated as code.

Two measures share the screen:

| Measure | Question | Changes when you rewrite 100 old lines in place |
| --- | --- | --- |
| Project size | How many lines existed at each month's end? | No |
| Last-touched | When was each line that exists now last committed? | 100 lines move to this month |

Uncommitted lines count as this month, and this month's size is as of today. So last-touched bars add up to today's lines, while past bars shrink as old lines are replaced. A past month's bar is not how much was written then.

The 20 largest groups get their own color. The rest share `other`.

## What the list shows

Projects are alphabetical, ignoring case. Repo groups sort by repo name among them.

| Signal | Meaning |
| --- | --- |
| Amber DEPLOY cell | Changed |
| Green DEBUG RUN cell with a stop square | App is up |
| Red DEBUG RUN cell | The app threw an exception |
| Whole row red | Backup overdue. Outside the Backups list, no other problem does this |
| `+12 / -3` | Uncommitted lines added and removed |
| `…` | Not measured yet |

As the window narrows, the list first changes shape, from table to card to tall card to stacked card. Only then does it drop words, starting with those the icon already says. The tooltip always gives the full action and state.

## What a commit shows

| File | Shown on the phone |
| --- | --- |
| Text, up to 400 lines | All of it |
| Longer text | The first 400 lines, and **Show all** for the rest |
| Image | Before and after, loaded when opened |
| Other binary | Its name and that it is binary |
| New file | Its whole contents, as added lines |
| Environment file, key or certificate | Only its name. The contents stay on the Mac |

One repo sends at most 4,000 lines at first. The files past that open with **Show all**. All of them are committed, however much is shown.

## When a picked design asks again

[Picking a design](WORKFLOWS.md#pick-a-design-before-anything-is-built) approves shipping the build that matches it.

| The build | What happens |
|---|---|
| Matches the drawing | It ships |
| Differs in small things the drawing left open, such as how overlapping labels are spread | It ships, and the resolution lists them |
| Has a control moved to fit another change that landed first | It ships, and the resolution says so |
| Cannot have something you picked, or has to work or look in a way you would not expect from the drawing | It asks about that alone, and waits for you |

The feedback service refuses to ship an item:

- before you have answered a set of designs, unless a follow-up of yours says to go without;
- when you answered in words, unless the session quotes the ones that settle the design;
- while a question about its build is open, whatever you wrote earlier.

A build that was already waiting for your approval when this rule came in (January 2027) still waits for your answer.

## Room for more work

The Dashboard's first line says **Room for more work**, or **No room:** and the one thing holding it, the first of: intake is closed, disk is under 20 GB, the Mac is hot, memory is short, Claude's week or 5-hour limit is 95% used, all 3 bays are busy, or the free bay is held for a release train or a deploy. Beside it are the bays in use, Claude's use as read within the past hour, and the free disk.

## Since you looked

Under the way to the session bays, what got better since the Dashboard was last looked at: **Fixed**, a deploy that failed since then and has succeeded, then **New**, feedback that shipped, in its one sentence. An item with no picture of the change folds into **under the hood**. **Looked at** is the Dashboard on screen for 5 seconds, one mark on the Mac and iPhone, kept on the home server. A visit within 30 minutes of the last keeps the earlier mark. With no mark it covers 24 hours. It reaches back 14 days at most.

## Dashboard alerts

| Alert | Raised when | Red |
|---|---|---|
| **Needs you** | An item waits for your review or has stopped, or a session waits for an answer | Yes |
| **Failed** | The newest deploy of an app to a platform failed in the past 14 days, the factory cannot ship, a backup or restore check has a problem, or the Mac has been awake without its [link to the home server](#the-link-to-the-home-server) for 5 minutes | Yes |
| **Stuck** | A feedback session is on one action for over 15 minutes | |
| **Over limit** | A day's figure is above its limit in `dashboard_limits.json` | |
| **Blind** | The feedback service, deploy history, sessions, backups, change recording or the power reading does not answer | |

One cause is one alert, and it goes when the condition ends.

### The link to the home server

The daemon keeps a connection open to the home server and restores it by itself after sleep, a network change or a restart at either end, at the home address first and then over Tailscale. Attempts are 1 second apart at first and at most 30. The alert **Link to the home server** says why there is none:

| It says | Means |
|---|---|
| This Mac is not on a network | No Wi-Fi or cable |
| The home server does not answer, and Tailscale is off on this Mac | Turn Tailscale on when away from home. At home, the server is down |
| The home server does not answer, at home or over Tailscale | The server is down or not reachable |
| The home server refused the feedback password | The two are set differently |
| The home server answered but did not take the link | The service there is older than the daemon, or failing |

### Dismissing an alert

**×** at the end of any alert line dismisses that one happening. It leaves the list, the tab's count and the phone notification, on the Mac and the iPhone alike, because the home server keeps what is dismissed. While its condition lasts it stays under **N dismissed** at the foot of the alerts, where it still opens its evidence and the arrow brings it back.

The same thing happening again is a new alert: a later failed deploy, a new question from a session, a new thing an item waits for, a new action a session is stuck on, or any condition that ends and starts again. The Mac reports to the home server every 5 minutes, so a break shorter than that can go unseen and the alert stays dismissed. Restoring does not send the phone notification again.

A notification that told of several alerts is rewritten without the dismissed one, quietly, and withdrawn once none are left. Dismissing needs the home server; without it the line stays and an error says so.

## Dashboard figures

The daemon records every 5 minutes, into `~/.workbench-factory/dashboard-history.json`: a figure an hour for 2 days and a figure a day for a year. Memory and processor are of the apps open from Applications, their helpers included; size is of the installed app; startup is from `main` to the first frame on screen, which each installed Mac app notes. The phone's apps are not measured. Message to installed, tokens, test time, trains and deploys come from the records of those, as far back as they reach.

- **Tokens** are those of each session on feedback, context read again included, on the day the session began. **A change** is the median over the items installed that day, all their sessions counted.
- **Where the minutes go** splits the median time to installed as the day's items spent theirs. An item asked for at 4:00, begun at 4:05, handed to the factory at 4:40 and installed at 4:47, with 9 minutes of test runs, took 47 minutes: waiting 5, building 26, testing 9, shipping 7. Waiting is also the time a review waits for your answer. Testing includes waits for a test slot.
- **Deploys** leaves out those that were cancelled or had nothing to install.

### What a grain's link says

| Link | Finding | Bar | Under it |
|---|---|---|---|
| **Factory** | Median time from message to installed | Waiting, building, testing, shipping | Minutes of each |
| **Apps** | Memory of all open apps, and the change; size on disk until one has been open | By app | The app that takes the most, and the one that came to open slowest by 10% and 0.1 s or more |
| **Agents** | Tokens of the sessions begun today, and how many work, wait or are stuck | By app | The app that used the most, and the tokens a change takes |
| **Mac** | Free disk, and the change | Used, free to use, and the last 20 GB in red | How much is left before new work stops |
| **Tasks** | **No journey runs yet** | | |

**Was** is the first day with a figure in the past 7. A page compares over its own range instead, and under **Day** with yesterday. A finding is green when a tenth better or more, orange when a tenth worse, and white between. Tests and tokens grow through the day, so they stand beside yesterday's whole count and have no color. Nor has the processor, which follows what is running.

## Campaigns

A campaign asks the same thing of every repo on a schedule, and keeps a list of the answers for you to choose from. The factory starts with two, both every day at 6:00:

| Campaign | Each repo's list holds |
|---|---|
| **Deep interfaces** | The changes that would hide the most behind the least, in the domain's words |
| **Product backlog** | The repo's backlog, groomed: the entries most worth building next. Entries that are built, no longer apply or wait on a decision of yours are left out. A repo without a backlog file is judged by what its guide, README and open feedback say is wanted |

You write others: a name, your words, days, a time and the repos. Every repo is in until you leave it out, libraries, `infra`, Viant and Tagger included, and a new repo joins by itself.

Each run files one item per repo, an **update**. Its session reads the code and changes nothing. It hands in at most 10 changes it recommends, best first, called **wins**, each with a [design doc](SCREENS.md#a-design-doc). What it does not recommend is left out, so a list can be short or empty. **Nothing is built until you file it.**

| Rule | Meaning |
|---|---|
| When a run is due | At its time in the Mac's time zone, or as soon after as the Mac is awake. Times missed meanwhile run once, not once each. A changed or new campaign waits for its next time |
| A repo is skipped | When nothing was committed since its last list, or its last update still waits. **Update the lists now** covers the same repos |
| When an update starts | None of your feedback waits, every [session bay](#what-the-factory-runs) is empty, and there is [room in Claude's limits](#claudes-limits). A session that waits for your answer holds no bay. A bay held while the factory ships is not empty. **Make urgent** does not get an update past this |
| While one waits | Its own page gives [its place among the updates and what holds it](SCREENS.md#an-update-that-waits). The campaign's page says what holds them all |
| Once it has started | New feedback takes the other bays beside it, and it is not stopped when the limits fill. One you have answered, or that was stopped for an urgent item, goes on when a bay is open, like other work |
| Cost | An update past 8 million tokens, rereads included, is stopped |
| Stopped or ended early | The list stays as it was and says why. The next run tries again, also without new commits |
| What the next list keeps | A win that is still recommended stays the same win. One that was not there before reads **New** |
| Filed | It leaves the list and stands below it with where it is: **Filed**, **Shipped** or **Dropped**. Later lists do not bring it back, unless it was dropped |
| **Not worth it** | Takes a win off, with your reason if you give one. Later lists do not bring it back |
| Off | Nothing runs and updates that wait are dropped. The lists stay, and can still be filed from |
| Delete | Its lists and design docs go. What you filed stays |

Updates do not show in the Feedback tab. What you file does, as your own feedback, and it is built like any other; its session reads the design docs.

**Filing several.** With wins 2 and 7 picked, **File as one** makes one item that does both and **File 2 items** makes one each. Words you add go with every item. Words alone, such as "1 to 3 as one, without the sound", make one item that carries the whole numbered list, and its session works out which you mean; the list stays as it is.

### Claude's limits

The daemon reads them from `claude -p /usage`, which costs no tokens, at most every 15 minutes and only while an update waits. There is room while less than 80% of the week's limit is used, which keeps the last 20% for your own work, and the 5-hour limit is under half used. Limits that cannot be read mean wait. The 80% is `_weeklyCapForUpdates` in `lib/claude_limits/claude_plan_limits.dart`.

## Machine vitals

The strip on the **Dashboard**'s Mac grain reads the Mac under the factory. Selecting a tile charts its past 3 hours; selecting it again, or the close button, puts the chart away.

| Tile | What it says |
|---|---|
| **Processor** | [Utilization](#utilization) now: room to spare, on target or overloaded |
| **Memory free** | What a new process could use: everything but app, wired and compressed memory, as Activity Monitor counts those |
| **Swap** | Swap in use, of what macOS has set aside |
| **Disk free** | Free on the volume with your home folder. Red under 20 GB, when new work waits |
| **Chip power** | CPU, GPU and Neural Engine together, averaged over 15 seconds, and the average of the past 3 hours |
| **Heat** | **Cool** means the Mac is not being slowed. Warm, Hot, Very hot and Too hot are rising limits, and `Throttling 30%` means speed is capped at 70% |

Gigabytes are binary. The daemon records every vital each minute (kept in `~/.workbench-factory/vitals-history.json`). Nothing is filled in: time the Mac slept or the daemon was off stays empty, and a silence over 3 minutes breaks the line.

The daemon samples power and heat for the Mac and the phone alike. `n/a` means the reading failed, often because the one-time permission script (`scripts/install_powermetrics_sudoers.sh`) was not run. The sampler ends when the daemon does, however it ends; starting the daemon also ends any sampler left behind.

## Defaults

| Item | Default |
| --- | --- |
| Command line and Claude deploy target | iPhone |
| Command line debug target | Mac |
| Resolved feedback shown | Latest 20 |
| Drafted commit subject | Up to 72 characters |

## Whose changes a deploy held

When a deploy begins, Workbench takes the app's source files that changed since the installed version was built, shared packages included, committed or not.

| A changed file | Counts for |
| --- | --- |
| A session edited it since then | That session, and each other one that did |
| It was last written while a session's command ran | That session too |
| Neither | **No known session**: by hand, by another tool, or before recording began |

- A change is tagged **uncommitted edits** if its session was working or waiting for an answer and had edits in what was built that it had neither committed nor asked to ship. The one that asked for the deploy never is.
- Deleted files are not counted.
- **Install again** holds what the build it installs held.
- An app's first known deploy says only who asked for it.

## Which deploy goes next

A waiting deploy is one of two kinds:

- **Background:** targets asked for together (**Deploy N changed**, or several ids in one command or MCP call), which make one batch. A session that redeploys many apps names them all in one request.
- **Waited on:** everything else, the release train's deploys of a shipped change included.

The order:

- A deploy someone waits on goes ahead of every waiting background one, however long that has waited, behind earlier waited-on ones. A build in progress is never interrupted.
- While both kinds wait, at least one start in four is background, so a stream of requests cannot hold it up for good. With one kind waiting, it just runs.
- Asking by itself for an app that waits as background moves it up, as does **Deploy anyway** on it. It is built once and stays in its batch. Installing a build again is always waited on.
- A deploy you moved up in the queue is not passed. One you moved down waits where you put it among the background ones, and a later request still goes ahead of those.
- A deploy whose app is being built by something else is passed over until the build is free, and keeps its place.
- One deploy runs at a time. Two experimental settings of the daemon, off by default, change that: `WORKBENCH_STAGED_DEPLOYS=1` lets an install overlap the next build, and `WORKBENCH_DEPLOY_WORKERS=2` builds two apps at once. Two builds are wanted only when CPU use is already low and nothing else is using it. Nothing checks that yet, so the second worker stays off.

Each past run records its kind when it began and how long it waited for its turn, for other sessions' changes, for a build lock and [for the server](#when-a-deploy-waits-for-the-server) (`deploy_runs.queue_wait`).

## What Feedback says about an install

Once a feedback session's work has landed, an open item says **Installing**, **Installed** or how the install failed, per device. It is credited only when the build's files match, byte for byte, the files that landed. Anything else says nothing: an older item, a file changed again since, or a build whose files changed while it ran. Queued and building are not shown.

## When a deploy is held

A deploy a Claude session asks for is held while another session is **unfinished in what it builds**: the app's folder and the shared packages it uses.

| The other session | Held for it? |
| --- | --- |
| Is working, with uncommitted changes there | Yes |
| Waits for your answer, with uncommitted changes there | Yes, until you answer and it finishes |
| Has finished its turn, or committed its changes there | No |
| Has itself asked to deploy or ship them, and not changed them since | No. Otherwise two that both want to deploy would wait for each other for good |

- Checked when the deploy is asked for, about every 10 seconds while it is held, and again right before it begins.
- Never held: a deploy you start from Workbench or a terminal, one you let go with **Deploy anyway**, and an install of an existing build.
- Deploying an app that has a held deploy starts that one.
- A session may skip the hold with `--anyway`, meant for when you told it to.
- If Workbench is not told what sessions change, it cannot know, so the deploy goes ahead and its log says so.
- Held deploys do not keep the daemon from restarting, and are still held after it.

## When a deploy waits for the server

A landed change with a new migration or a change to what the home server runs holds the apps that depend on it until that step has succeeded: the apps the landing reaches or asked for, and for a migration every app of its folder.

- It holds every deploy of those apps, whoever asked and whenever it was queued. **Deploy anyway** and `--anyway` do not skip it. Other apps deploy as usual, and the deploy says what it waits for.
- The factory runs the step. When it fails, the item goes back with what failed, and the deploys stay in the queue.
- The step is tried again when the factory finishes another change that needs it, changes the code of a held app or goes to one. A migration taken out of the checkout no longer holds anything. One that has run holds nothing and is not run again, whichever change it ran for, until it lands again.

The [daily bank pull](PIPELINE.md#the-daily-bank-pull) is shipped the same way but holds no app.

## How far a session is

Nothing here is a guess. What a session has not shown is left out.

| Shown | Based on |
| --- | --- |
| Plan | The checklist a project thread keeps, or the plan a feedback session reports, the same one as on its item in **Feedback**. While the home server cannot be reached, a feedback session shows none rather than an old one. Other sessions have none that Workbench can see |
| Last | The session's own few words for its last command. Shown while it works, when no step of a plan says more |
| Tests | The verdict in the output of its last test run. The number is the largest suite in that command |
| Before the last change | It began changing a file in one of your repos after that run began |
| Committed | A commit command of its own that succeeded |
| Installed | A deploy whose output it saw succeed. One it did not wait for is in Deploys only |

- Output that was cut short proves nothing, so a run can be missing here.
- When some of a session's notes cannot be read, **Agents** and `workbench agents` name it and say what may be missing. Its other notes still count, and so do everyone else's. A bad note of how far it is never hides what it changed, so deploys still wait for its files. With a bad note of a change, a deploy still waits for everyone known to be unfinished. If that is nobody, it goes ahead and its log says it could not be told.
- A subagent's tests and commits count as its session's. Its plan does not.
- Kept on the Mac for 14 days after the session's last note: the checklist and these facts, never a command, its output or a file's contents.

## The work record

Every session that was on a piece of feedback adds to its work record, which **How it went** is drawn from, if it wrote a plan, said something or did something. That covers the design and build sessions of design-first work, and the sessions from before a follow-up reopened the item. Sessions already on record when this shipped are included.

- A session still shown as at work, or as stopped, is not repeated in the record.
- A session's time runs from its start to its last report, or to when it handed its change to the factory. A session that never reported anything is left out.
- A session handed several items reports to the item it was started for, so the others may have less on record.
- Tokens are those the session's transcripts record, its subagents' included: input read for the first time (written to the cache or not), context reread from the cache, and what Claude wrote. They are not turned into money, and the three do not cost the same.
- They are counted up to the session's last report, so what it says after resolving is left out.
- A session on several items counts its tokens on each: all of them on the one it was started for, and on one given to it later, those used from then on. Adding items together counts some twice.
- A session with no count, as all from before they were counted, adds nothing. The total then says how many sessions it is from.

## What a test run records

`scripts/timed_test` keeps a file for each run in `~/.claude/test-times/`, for 7 days:

- how long it waited for a test slot, and how long it then ran;
- the Mac's load and memory pressure level (1 normal, 2 warning, 4 critical) while it ran;
- the Claude session it ran in, the feedback items of its copy, and whether it was the release train's;
- what each test file took, and whether the run passed, failed or was stopped. A run stopped while waiting or running keeps its wait and length, and no files. One killed outright leaves nothing.

A whole suite passes only once every test file has run. When a bundled run ends without finishing some, as one stopped for a hung test does, they run on their own along with those that failed.

Given JavaScript files, or `--node` where none is named, the script runs `node --test` and records them the same way. Those take no test slot, so their wait is zero.

A Claude session's bare `flutter test` or `node --test` is refused by `lib/session_hooks/test_runner_hook.dart`, which says what to run instead. Feedback sessions always have it; `agent_work/install-test-runner-hook.sh` registers it for every other session on this Mac. A terminal, scripts and other coding tools are not covered.

`scripts/test_times` (`--hours 24` by default) adds them up: in all and per session, with the files that cost most.

Two things shorten what sessions spend testing:

- In a feedback session's copy the whole suite is refused unless `--whole-suite` is given: the release train runs what the change can affect, and it holds a test slot for minutes.
- The train runs only the test files that import what changed, or a whole suite when imports cannot tell, and runs the rest later on main while the Mac is idle ([which tests the train runs](../../feedback_service/README.md#which-tests-the-train-runs)).
- A failed run of up to five tests prints the command that reruns only those.

### Temp files of a test run

Each run through the script has one folder in the temp directory for everything Flutter and the tests write there. It is removed when the run ends: passed, failed, stopped or stuck.

| The run | Its folder |
| --- | --- |
| Goes on | Never touched. The runner holds a lock for as long as it lives, and only a folder whose lock is free is removed, whatever its age |
| Ends because nobody reads its output any more, as when it is piped into `head` | Removed at once. The run counts as stopped |
| Loses its runner, killed or crashed | Removed when the next test run on this Mac begins, or by the daily [sweep](#unused-build-output). Processes it left are ended first |

**Mac** on the Dashboard shows what the runs going on hold, and for 7 days the last two kinds with when they began and what they left. Folders of builds and of other tools are not covered: macOS clears them after some days.

## What slow checks lists

Only test runs through `scripts/timed_test` count, over the past 7 days.

A run made while the Mac was overloaded, with a load above twice its number of cores, says nothing about the tests: it counts for no file and for no suite's length. It still counts toward suites run side by side.

- A test file is listed when the median of its last five runs is over 15 s, so one run on a busy Mac does not list it. Its week figure adds up all its runs; a fixed file leaves the list once most of those five are quick.
- **Whole suites run side by side** is listed once whole-suite runs spent a minute or more in all beside another one.
- Rows go by week figure. The line on top is the latest whole run of the project whose whole runs took the most time.

## How it went

One card covers every session of a piece of feedback and its time with the factory. It takes the place of the diary and the work record cards.

- The bar's stretches are as long as their share of the time: **Reading**, **Changing**, **Running**, **Shipping**, **Waiting for you**, **Waiting for a session**, **Waiting for the train**, **On the train** and **With the factory**. A command that runs tests is **Running**. No moment counts twice: a wait for you covers what a session seemed to do during it.
- **Waiting for you** is time on designs or a build, on a question a session had open, or since a session stopped without finishing. A permission prompt and a plan to approve are not counted.
- **Waiting for a session** is from **Sent** to the first session's start. Other time with nothing on it, such as between sessions, is left off the bar and the totals.
- The train is told apart only while the change rides: **Waiting for the train** from the hand-over until its train leaves, then **On the train**. Landed or resolved, it is **With the factory**.
- The totals name a wait for a session only from one minute.
- A message of yours is numbered, and the conversation gives it the same number. A follow-up or an answer to a review is picked up when a session first reads it; what you type or answer in the session itself, at once.
- Press a number for when it was sent and picked up, to the second, and its words. **still waiting** with a hollow number is a message no session has yet. **pick-up time not recorded** is one read before the time was kept.
- Press or drag along the bar for a stretch: when it began, what it was, how long, and what Claude had last said by then. With nothing pressed, what was said last shows, except while the factory has the item.
- What Claude said is shown as a summary written for you, in three lines at most. What holds nothing for you, such as that it is reading a file, is left out. Until a summary is written, or if writing it failed, the sentence itself shows.

## How code is colored

Diffs use the colors of the owner's IntelliJ scheme, on its near-black background. Keywords are green, classes blue, abstract classes light blue, interfaces light purple, declared methods orange-yellow, calls yellow, variables pink, fields and constants purple, and punctuation grey or brown. Green and red text are no guide to what changed: the + or - and the line behind it are.

A file's name picks its language. A file in none stays one color.

Code is read line by line, not compiled, so a name declared outside the lines shown is guessed from the words around it. Interfaces and abstract classes are looked up across the repo's Dart files; ones from another repo or a package read as classes. Finer distinctions are Dart's only.

## Unused simulator runtimes

Xcode keeps old simulator runtimes after an update, at several GB each. The daemon deletes every runtime except:

- the one **meSim** is on,
- any with a booted device,
- the newest watchOS.

While there is no meSim, every iOS runtime is kept. A runtime you download for anything else is gone within a day; Xcode can download it again. Each deletion is written to the daemon's log.

## Unused build output

Every day at 4:00, or when the Mac next wakes, each app and package loses the build output nothing has written for 3 days:

- compiled Dart kernels, which test runs and builds leave one of per set of `--dart-define` values;
- the products of an iOS or Mac build configuration, such as a Simulator or Debug build of an app you only deploy.

The same job removes what [test runs that died](#temp-files-of-a-test-run) left, and the pictures of resolved feedback that were saved for a session to read.

What you keep building stays, so the next deploy is as quick as the last. A removed part is built again when next needed, which takes a few minutes. Xcode's module caches and downloaded Swift packages stay. An app with a deploy, run or test under way is left until the next day. What was removed is listed in `~/Library/Logs/workbench-build-sweep.log`, and `feedback_service/mac/feedback-factory.sh build-sweep --dry-run` says what would go now. `factory/mac/install-build-sweep.sh` sets up the daily job.

## What the factory runs

Every process has one owner: a Claude session, the deploys and local runs under the daemon, the daemon, the feedback launcher or the app, whichever's process tree it is in. A build tool running from `Active/` outside all of those is **unowned**, left by a session or job that has gone. Chrome and the Claude app are not the factory's.

Stop ends background sessions, deploys, local runs, unowned processes and, for all work, booted simulators. It never ends an interactive session or the process that asked. It names anything that survives.

No new deploy, feedback session or timed test run starts while the factory is paused or under 20 GB of disk is free. A new feedback session also waits while no bay is open ([3, less what the factory ships](#bays-held-while-the-factory-ships)), and a test run while 2 are under way (1 while memory is short).

An [urgent item](../../feedback_service/README.md#urgent-items) does not wait for a bay: when sessions hold all 3, the session on other than urgent work that is least far along is stopped, and goes on once a bay is free.

A session holds its bay until it ships, asks you something or stops. One waiting for your answer, at a question, a review, a permission prompt or a plan, holds none and shows as **Your answer**, outside the count. It can still be stopped or sent a follow-up.

Once you answer, the session needs a bay before it goes on:

| When you answer | What happens |
| --- | --- |
| A bay is open | It goes on within seconds |
| Every bay is taken, or the free one is held while the factory ships | Your answer is kept. The item leaves **Needs you**, reads **Answered** and waits for a bay |
| The factory is paused or short of disk | The same: it waits until work may start again |

The next open bay goes to urgent items, then to what you have answered (the oldest answer first), then to work stopped for an urgent item, then to new work, and last to campaign updates, which start only [when every bay is empty](#campaigns).

An answer you give in the session itself, in the terminal or the Claude app, cannot be held back. Neither can a permission prompt you settle, wherever you do it. That session holds a bay again at once, which can make 4 or more in use. Nothing else starts or goes on until the count is back under 3.

Example: 3 sessions work and one asks you something at 2:00. New feedback takes its bay at 2:01. You answer at 2:10, and the item reads **Answered**. At 2:25 another session ships, and the one you answered goes on.

### Bays held while the factory ships

So that a release train and deploys do not run on top of a full set of sessions, each keeps one bay from new work and from what you answer:

- one while a release train runs;
- one while the deploy queue has any deploy running or waiting, your own included, until the queue is empty. A deploy [held](#when-a-deploy-is-held) for another session's changes does not count, so it can neither keep a bay for hours nor keep the session it waits for from starting.

With both, new feedback starts only while sessions hold no bay or one does. No session or test run is stopped for it: where all 3 are at work, the next bay to free up stays closed. Only an urgent item takes a held bay. The Factory says under its line what each free bay is held for. A daemon that does not answer holds no bay, so a broken one cannot keep the session that would fix it from starting.

## An overloaded Mac

The Mac is **short of memory** while macOS reports memory pressure, and **overloaded** while it is that or its one-minute load is over 3 times its cores. Then:

- While memory is short, one session's test run works at once, each `flutter test` runs 2 test files side by side, and the release train checks one package at a time.
- A test file that fails bundled and passes alone stays bundled and is not reported as flaky, unless its error shows that something else had already set up what it sets up.
- Test files that still fail run once more, one at a time, and that decides.
- What failed before any rerun is kept with its errors and output, even when the run then passes. Overload decides only what stays bundled and what is reported as flaky.

The train's `timings.jsonl` notes load and memory pressure beside each step's time, as test runs do.
- A train check whose failures are all timeouts waits up to 15 minutes for the Mac to ease and runs again. If it times out again, nothing is judged and what is queued stays for the next train. After 2 such trains in a day it is judged as any failure. A whole suite owed after landing that times out the same way stays owed.

## Utilization

The processor's load, averaged over the past minute, as a percentage of its cores: 100 is every core busy with nothing waiting. Under 100 there is room to send more, 100 to 200 is the target, and over 200 is overloaded: work waits its turn and test times count for nothing.

The **Processor** tile charts the past 3 hours over those three zones, with the average and the peak. The line is lightly smoothed (two passes of a 5-minute centered average, within each unbroken stretch), so its peak and its end can read lower or higher than a single minute did; the big figure is the load as read. The chart ends with the load as just read.

## Session bays

One bay per feedback session that may work at once. The [Session bays](SCREENS.md#session-bays) screen draws what each had over any stretch on record: a bar per session, from when it was given an item until it had ended its work on all it was given (shipped, resolved or stopped) or asked you something. A session continued after you answered has a bar on each side of the wait, which lasts until it had a bay again. The wait at a permission prompt shows only while it lasts: once settled, it counts as part of the bar. A session you opened yourself holds no bay. Which bay a session took is not recorded, so each goes in the first one free when it began, or the one it had before if that is free; more at once than there are bays show as **Over 3**, which [answering in the session itself can cause](#what-the-factory-runs).

Testing inside a bar is what the [test runner](#what-a-test-run-records) timed for that session, so a run shows once it has ended. The lane with the train beside the bays has each release train with the items it carried and, inside it, the time of its test steps, the wait for a test slot included. The Workbench daemon reads all of it when asked: the sessions from the feedback service, the test runs and trains from this Mac. None of it is stored again.

## An install's route

The train an install came on is the one whose landing it was queued for, by the train itself or by the factory afterwards. Workouts on the iPhone is always queued afterwards, once no workout is open. An install two trains asked for before it began has both. One deployed by hand, or queued afterwards before this was recorded, has none.

It brought the feedback aboard that is about its app. With none about its app aboard, it was installed for a shared package, and everything aboard counts.

## How long a train takes

The usual time of any train is the median of the last 20 trains that ran checks and landed. Trains that only stacked, sent everything back or had nothing to check do not count.

A running or waiting train is timed by what it checks, so one that changes a shared package reads longer than one that changes a single app:

- Each check takes the average of its last 5 passed runs. A check never run takes the usual one of its sort.
- Each package's checks run one after another, two packages side by side (one while [memory is short](#an-overloaded-mac)), and builds after all of them. Stacking and landing add their usual times.
- A check that a recent pass stands for is not counted.
- The running train is timed by how many packages it chose to check at once; one not yet started by what memory allows now.
- A waiting train checks what its riders need between them. Its builds are judged without resolving dependencies, so the running train may add or drop some.

These headline times do not adjust for how busy the Mac is. The time until the running train lands, and each test file's range, come from past runs at a load like now's. Scaling every estimate by the load was replayed on Dec 31, 2026 knowing only the load before each started, and did no better: median error 34% against 35% on 39 checks, 44% against 37% on 14 whole trains, and 48% against 49% on 8,570 test file runs. Each step records the load at its start (`loadAtStart`) as well as the higher of start and end (`load`), so a later replay need not guess it.

When that cannot be said, the usual time of any train stands in. The Factory shows the running train's usual time, else the waiting one's, else that of any train. A running train past its own usual time is slow.

## Resolved by

The usual time is the median, from a session's start to the item resolved, of the last 20 items resolved before that session began. The usual session is the same median from the start to the item shipped, which is how long it holds a bay, of the last 20 resolved by now. Items designed first and items that took over 4 hours are left out, since that time is mostly yours.

What waits is in the order [the next open bay](#what-the-factory-runs) is given, what you have answered included. In that order each item takes the bay that frees first: a free one now, a busy one a usual session after its session started, and never before now.

| The change is | Its estimate |
| --- | --- |
| Waiting | When its bay frees, a usual session, a usual [train](#how-long-a-train-takes) and the app's usual deploys, marked `~` and never sooner than one ahead of it |
| Working or testing, nothing changed yet | Its start plus the usual time, and never sooner than a usual [train](#how-long-a-train-takes) and the app's usual deploys from now |
| Working or testing, with [changed files](#what-a-change-is-charged-for) | When its usual session ends, and never before now, then what its change is charged for |
| Merging | On the running train: when it left plus that train's usual time. Waiting for the next: the next train's usual time after that. Then what its change is charged for, past the train |
| Deploying | Its place in the deploy queue, by [usual deploy times](#time-left) |
| Blocked, waiting while intake is closed or the disk is nearly full, waiting for you, being designed or built from your pick, or a session you opened | None |

### What a change is charged for

Once an item's copy holds something main lacks, committed or not, its estimate, waiting included, follows from those files. Workbench asks the code that will act on them, every 2 minutes at most, so a docs-only change that grows code gets a later time.

| Part | Charged |
| --- | --- |
| Train | The [checks the train would pick](#how-long-a-train-takes) for this change and its app. A docs-only change has none |
| Migrations, server deploy and bank pull deploy | The median of the finisher's last 5, when the change has them; nothing before one is recorded |
| Deploys | For each platform the train would deploy: the usual build, unless the deploy would [find nothing changed](#is-an-app-changed), which takes no time. A change that reaches no build still counts a build when main holds something not installed and no queued deploy takes it |
| Turn in the deploy queue | After what is queued now, also with nothing to build |

With no changed files, the app's every usual deploy is charged.

Once an estimate is a minute or more past the first one given, the start plus the usual time, the change also says **was** and that first time.

## A session that may be stuck

A session on one action for over 15 minutes has that action and its time in amber on the Factory tab. This covers feedback sessions and sessions you opened yourself. Time it waits for you does not count. A shipped change has no session, so it shows no action.

## Where changes are stopped

Factory names a step under its headline only where a change cannot move on until a limit frees up, and says how many and which limit. Every such stage shows at once. A limit that is full with nothing wanting it holds nothing up.

| Step | When | It says |
| --- | --- | --- |
| Waiting | Every session bay is in use or held while the factory ships, intake is closed or the disk is nearly full, or another item holds the queue | `all 3 bays are busy`, `the free bay is held for the release train`, `intake is closed`, `disk is nearly full`, `behind another item` or `behind a build you have to review` |
| Wait to test (**Waiting to test** when only your own session waits) | A session's test run, yours included, waits for a slot and none of its runs holds one | `2 of 2 test slots taken` or `the release train is testing` |
| Wait for train | A change waits for the next train while one is under way | `one train at a time` |
| Deploy + install | An app's deploys are all still queued behind another, or held | `one deploy at a time` or `held for another session` |

## What ships together

Feedback sessions do not land or deploy their own work: they ship it to the factory and end. All that waits is stacked on main and checked once: analyzed and tested wherever the change reaches, and [built where the native build changed](#what-a-train-builds). Documents, screenshots and node scripts with their own tests neither check nor deploy the app. An item that conflicts or breaks a check goes back to Waiting with what failed, for a new session, and the rest ship. Nothing ships while a check fails. When main fails one by itself, one session is sent to fix it and the others wait; after an hour without a fix another is sent.

### What a train builds

Only an app the train deploys is built: one whose own code changed, or that the feedback came from. It is built for iPhone or Mac only when the change reaches what goes into that native build, in the app or a package it takes by path:

| Change | Builds |
|---|---|
| A file under `ios/`, `macos/` or `darwin/`, or under `hook/` or `src/` of a plugin or a package with a build step | That platform (`darwin/`: both) |
| A plugin, or a package with its own build step, is added, removed or changes version | The platforms it is native on |
| The `flutter:` section or SDK limits of a `pubspec.yaml` | Both |
| A Dart-only dependency, and all other Dart | Nothing |

Where a `pubspec.yaml` or `pubspec.lock` changed, the train runs `flutter pub get` for each of those apps and compares the lock file with the one committed before the change. Where it cannot tell (dependencies do not resolve, no committed lock file, a package no longer on disk), it builds. A build that fails for a reason this misses fails at deploy instead.

Each changed app deploys once. An app that only takes a changed shared package is analyzed, and neither built nor deployed unless the feedback came from it: it gets the change with its next deploy, where a build it breaks shows up. Each item then waits only for the deploys of [its own apps](DOMAIN.md#shipments): a deploy that fails, or an open workout, holds the items that reach that app and no other.
