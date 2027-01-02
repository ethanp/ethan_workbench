# Feedback service

Takes the feedback sent from inside the apps and has Claude Code work through it.
Workbench's Feedback tab shows it.

- The service, `bin/feedback_service.dart` in Workbench, receives a message, a
  screenshot, or both from each app and keeps them on disk. Its code is in
  `lib/feedback_service/server`.
- An MCP server (`lib/feedback_mcp`) gives Claude Code the queue: file
  an item, list it, look at a screenshot, mark an item in progress, resolve it with a sentence on
  what was done, a shorter one for the app's list, and, when the fix shows on screen, screenshots from before and
  after it.

- `mac/` runs all of that on this Mac; see [On this Mac](#on-this-mac).

Everything that runs on the Mac is Dart: the MCP server and the hooks
(`lib/feedback_mcp`, `lib/session_hooks`), the session starter, the sessions'
copies of the code and the release train (`lib/session_starter`,
`lib/release_train`), so that they and the Factory share one definition of a
change and its session. They run as one compiled program,
`bin/feedback_factory.dart`.

Node tests of the reporters aside, nothing here needs Node.

The home server's container, deploy and backups are in `infra`
(`docker-compose.yml`, `deploy.sh`, `backup/`). Installing Workbench does not
update the service: run `infra/deploy.sh --up`, which compiles it for Linux with
`build-server.sh`. The apps send feedback with the
client in `ethan_sync` (`lib/src/feedback`).

## Run the service

Pick one password. Your apps and Claude Code all use it.

```bash
export FEEDBACK_PASSWORD="$(openssl rand -hex 32)"
FEEDBACK_ROOT=./data "$(./build-server.sh --host)"
```

| Variable | Means |
|---|---|
| `FEEDBACK_PASSWORD` | Required. Whoever has it can send, read and resolve feedback |
| `FEEDBACK_ROOT` | Folder the feedback is kept in. Default `/data` |
| `PORT` | Default `3005` |

Or with Docker, for an x86-64 Linux: `./build-server.sh` then
`docker build -t feedback-service .`, with a volume on `/data`.

It reads every item's `feedback.json` once, as it starts, and answers from memory
after that. A change is on disk before it is in memory, so the two agree. Only
the service may write these files while it runs: stop it before changing or
restoring any, and start it again afterwards, as
`infra/backup/restore-app-feedback.sh` does. Reading them, as the nightly backup
does, needs no stop.

An item whose `feedback.json` cannot be read is named in the log as it starts and
left out of every list. Its file stays as it is. Mend it with the service
stopped.

The service speaks plain HTTP, so the password and the screenshots cross the
network unencrypted. Keep it on a home network or a VPN, or put it behind a TLS
proxy. An app you give to other people would give them the password too.

## Connect Claude Code

```bash
claude mcp add feedback \
  --env FEEDBACK_URLS="http://localhost:3005" \
  --env FEEDBACK_PASSWORD="$FEEDBACK_PASSWORD" \
  -- /path/to/feedback_service/mac/feedback-mcp.sh
```

That script takes both settings from `ethan_sync/home_server.env`, so on a Mac
set up as this one, `claude mcp add feedback -- <script>` is enough.

`FEEDBACK_URLS` can hold several addresses separated by spaces. The first that
answers is used, so a laptop can move between a LAN and a VPN. When none
does, the error says what failed at each.

Then ask Claude Code to look at the feedback. New feedback does not start a
session by itself.

## Start a session for each new item

`mac/feedback-factory.sh start-sessions` checks the queue once and, oldest
first, finds a Claude Code session for each item that waits for one: a session
already at work that [it fits](#new-items-join-a-session-at-work), or a new
background session. Run it on the machine that holds your code.

To start on feedback as soon as it arrives, run `mac/feedback-factory.sh
await-arrival` before each pass, in a loop. It holds a request open until the
service has new feedback, a follow-up or an answered review, and returns after a
minute regardless, so the pass also finds what nothing announces, such as a
session that ended silently. It prints a count to give it the next time. A timer
(cron, launchd) that only runs `start-sessions` works too, and is as slow as its
interval.

`feedback-factory.sh` compiles the program into `.workbench/feedback_factory/`
and builds it again once `bin/`, `lib/`, the pubspec or `ethan_utils` or
`ethan_sync` has changed, so these are live as saved,
like the scripts. A change that does not compile leaves the last
build that did in use, and says so.

Its `ship`, `run-owed-full-suites` and `timed-test` commands, and what they
start, run Apple's git from Xcode, which starts faster than Homebrew's.

Only one pass runs at a time on a machine, whoever started it: two at once would
each start a session for the same item. A second one waits for the first. The
lock is on `~/.feedback-start-sessions.lock` and goes with the process that holds
it, so a pass that crashed leaves nothing to clear. It needs macOS.

A pass can also end after its session started and before the service heard of it.
It notes each start in `~/.feedback-unreported-starts.json` first, and the next
pass reports that session instead of starting another.

Before it starts a session the pass says so with `POST /feedback/<id>/starting`,
since the session can read the item before the service has its id. From then on
the item can [no longer be edited](#edit-an-item-that-has-not-started). `start`
and `never-began` clear it.

Without a [copy of the code](#a-copy-of-the-code-for-each-item)
for each item, one session works at a time.

The service decides whether anything may start, what comes first (`GET /next`) and
what each item's `status` is, so nothing else has to work it out:

| `status` | Means |
|---|---|
| `waiting` | A session starts on it next |
| `blocked` | [Waits for another item](#an-item-blocked-on-another), or is ready for a session but another item holds the queue. `blockedOn` has that item's `id`, `isAwaitingReview` when it waits for your build review, and `aheadCount`, how many blocked items start first |
| `working` | A session is on it |
| `review` | Waits for you to pick a design, or to answer about a build that departs from it |
| `stopped` | The user stopped its session or took the item back, or it ended without resolving it, or three in a row never began. A follow-up starts a new one |
| `resolved` | Done |

On disk an item is a list of `rounds`, a new one each time it is reopened, each
with the sessions that worked on it, its reviews and its result.

### New items join a session at work

Two sessions on one screen change the same lines, and a session given unrelated
work muddles both. So a new item is not held until others arrive. It gets a
session at once, or a question, and the session router (`lib/session_starter/session_router.dart`) decides which. It asks
Claude (one `claude -p` call without tools, about 2 seconds), which sees the item's
text and what each session has to do, has done and has changed, and says for each
what they share. The code decides from that:

| Claude finds | The item |
|---|---|
| A screen, control, file or problem it can name | Joins that session, and keeps the name as why |
| Something that may overlap, which the text does not settle | Waits while you are asked which session takes it |
| Neither. The same app is not enough | Gets its own session |

The question is listed by `GET /questions` under the item's own id, with
`defaultsAt`. Unanswered by then (2 minutes), or followed up, the item gets its
own session. It holds nothing else up meanwhile.

- Only new items join: one that is design-first or `ownSession`, has a follow-up,
  was reopened, or that a session had before gets a session of its own.
- A session can take an item while it is in the middle of a turn, has fewer than 4
  open and none of them is design-first or `ownSession`. With no such session,
  nothing is asked.
- If the router fails, or takes longer than 45 seconds, the item gets a new session.

The item then works in that session's copy of the code. The service serves it with
`sharedSession`: `{ id, isUnread, reason }`, the other item that session is on and
why the item went there. The progress hook tells
the session at its next tool call, or wakes it as it stops, until it has read the
item with `get_feedback`. It can return an item that does not fit with
`hand_back_feedback`. One it has not read goes to a new session: after 30 seconds if
it is no longer at work, after 10 minutes in any case.

### An item blocked on another

`POST /feedback/:id/block` `{ onId, reason }` (the `block_feedback` tool, or
**Block on another** in the app) records that the item cannot be done until
`onId` is resolved. Blocking it again on another item adds that one; on the same
item, replaces the reason. It reads **blocked**, its session is over, it holds no
bay and none is started for it. `blockedOn` has the `id` and `reason` of the
first item still open, and `blockers`, every one recorded as `{ id, reason,
isOpen }`.

A new item can be blocked from the start: `PUT /feedback/<uuid>` takes
`blockedOn`, a list of `{ onId, reason }` (`send_feedback` has the same). The
item and its blocks are saved as one, so no session can take it in between, and
when one of them is refused nothing is filed.

Resolving or dropping one of them closes its entry. Once none is open the block
goes and the item waits for a session again; reopening one later does not bring
it back. `POST /feedback/:id/unblock` `{ onId? }` (`unblock_feedback`, or
**Unblock**) takes one away, or all of them without `onId`.

Refused: an unknown or resolved `onId`, one that waits on this item itself,
directly or through others, an item that is joint work, shipped or in review,
and, from the app, one a session is at work on. A blocked item cannot be
started, joined, shipped or reviewed.

### One item's work moving to another

`POST /feedback/:id/join` `{ withId, reason }` (the `join_feedback` tool) records
that the item's work is now done with `withId`'s. It is served with
`joint: { withId, at, reason, isUnread }`, reads **working**, has no session of
its own and is never started. `POST /feedback/:id/split` (`split_feedback`, or
**Split them**) ends that, and it waits for a session again.

- The other item cannot itself be joined to a third, and an item others are joined
  to cannot join. A design-first item that has not shipped and whose build you have not approved, or an item with an
  open review, cannot be joined.
- An item with others joined to it cannot be shipped until they are shipped or
  split, nor resolved until the factory has them, or they are resolved or split.
  Dropping it (`isDropped`) splits them.
- One the factory sends back after the other was resolved is no longer joined, and
  gets a session of its own.
- The one plan is reported on the item worked. A step given as `{ title, item }`
  serves that item.

Each item has its own plan, progress, follow-ups and result, and is resolved on its
own. A session that ends early leaves the rest as any session does: given back if it
never began, otherwise stopped until a follow-up. The session is named after the item
it was started for, so a question it asks is listed under that one. Items share
sessions only where each has [a copy of the code](#a-copy-of-the-code-for-each-item).

### Pictures in one reply

Claude Code drops an MCP server's connection when one message passes 16 MB, and
a few full-size pictures pass that. `get_feedback` sends the screenshot and then
the newest pictures, up to 12 MB of them in base64. It saves each of the others
to a file under the temporary folder and names it in the reply, for the session
to read. The daily build sweep removes the files of items that are resolved.

### A copy of the code for each item

Without more, sessions share one checkout, so only one works at a time, and a
build that waits for your review holds up everything else: other work would mix
with it. So each item gets its own copy, made by `mac/feedback-copy.sh`, and
items no longer wait on each other. At most 3 feedback sessions then
work at once, and none starts while the factory is paused or short of disk
(`lib/factory/factory_hold.dart`). One that waits for you gives up its bay, and what
you answer waits for one. `FeedbackBays` alone decides who holds a bay, and each
item is served with the answer: `holdsBay` and `bayHeldSince`, or `answerWait`,
which is `user` while its session asks and `bay` once that is answered.
`hasSessionUnderWay` says that a session has more to do on it, bay or not.
`feedback-copy.sh` takes

- `make <id>`: make the copy, or find the one already there, and print its folder.
  The session is told that folder. An item that later gets a session of its own,
  while others still use the copy it had, gets a new one with a link `earlier_copy`
  to it.
- `join <id> <other id>`: have the item work in the copy that the other one has.
- `check <id>`: exit with an error, saying why, while the copy has work that is
  not in the real checkout. `resolve_feedback` refuses until it passes, unless the
  item is dropped.
- `prune <id>...`: remove every copy but these. A shared one stays while any of its
  items does.

| Variable | Means |
|---|---|
| `FEEDBACK_URLS`, `FEEDBACK_PASSWORD` | As above |
| `FEEDBACK_SESSION_DIR` | Folder the session works in |
| `FEEDBACK_SESSION_PROMPT` | File with the session's instructions. The id of each item is added |
| `FEEDBACK_DESIGN_FIRST_PROMPT` | File with what a session is told as well when its item is design-first |
| `FEEDBACK_CAMPAIGN_PROMPT` | File with what a session is told as well when its item updates a campaign's list |
| `FEEDBACK_SESSION_SETTINGS` | Optional file of Claude Code settings (JSON) for these sessions only, such as `autoMode` rules |
| `CLAUDE_BIN` | The `claude` command, signed in. Default `claude` |

Run `claude` in that folder once first, to sign in and accept the folder; a
background session cannot answer that prompt. MCP servers in the folder's
`.mcp.json` that you have not approved are left out of these sessions, so a new
one does not stop them.

If a session still waits at a prompt two minutes after it started, the item's
progress says so and gives the command that opens it. If the session is over and
never began, the item gets a new one.

The session runs unattended on text that came from your apps. Anyone who has the
password can put text in front of it, so give your instructions and its
permissions with that in mind.

## On this Mac

The scripts in `mac/` set those variables for this workspace. The addresses and
the password come from `Flutter/ethan_sync/home_server.env`.

| Script | Does |
|---|---|
| `install-feedback-sessions.sh` | Installs the LaunchAgent that keeps `start-feedback-sessions.sh` running, which starts sessions as feedback arrives. Run it again if this folder moves |
| `install-question-hook.sh` | Registers `question-hook.sh` in `~/.claude/settings.json`. Run it again if this folder moves |
| `feedback-factory.sh` | Runs the compiled program, building it first when its source changed. The hooks run the last build, which the session starter keeps current. What a Claude session starts that calls the home server runs as a kernel file on `dart`, which macOS lets onto the local network |
| `feedback-mcp.sh` | Starts the MCP server; `Active/.mcp.json` names it |
| `feedback-copy.sh` | Makes, ships, diffs and removes the copy of the code each item gets, in `Active/.feedback_copies/`. Generated Dart is rebuilt in a new copy where the checkout has Dart edits under way. Shipping deletes the copy's build output |
| `feedback-session-prompt.md`, `design-first-session-prompt.md` | What a session is told |
| `feedback-session-settings.json` | The sessions' own permissions, and what they go without to use fewer tokens |

Those sessions leave out rules that do not apply to them (`claudeMdExcludes`) and
every skill but `product-spec` and `flutter-widget-decomposition`
(`disableBundledSkills`, `skillOverrides`). A skill added to the claude.ai account
is listed to them until it is named there. `Active/AGENTS.md` is left out because it
only lists the rules, which load by themselves; what else it says is in the prompt.

`agent-rules` is not copied: its git hooks repoint the live rules at whatever
checkout they run in.

## Which tests the train runs

`lib/release_train/affected_tests.dart` follows the imports of each test file,
through other files and into the packages taken by path, and runs those that
reach a changed Dart file, changed test files among them. A program a test names
(`bin/*.dart`), directly or through a shell script, counts as imported.

The whole suite runs when something changed that imports cannot trace:
`pubspec.yaml` or its lock, assets, scripts, native code, data and config files,
`flutter_test_config.dart`, or a program or test helper that no test reaches.

A suite the train ran only part of, or none of, is owed a whole run. Once no
feedback session is working and no train has items on the way,
`run-owed-full-suites` runs it on main in a copy of its own, once for all that
landed since it last ran whole. It holds no ship and no deploy. What fails again
on rerun is filed as feedback, since main or an installed app may be broken;
what passes on rerun is filed as flaky.

## The release train

A session commits in its copy and runs `feedback-copy.sh ship`, which waits.
Whichever waiting session holds the train's lock ships everything queued
(`lib/release_train/release_train_runner.dart`); what arrives meanwhile goes next.
An [urgent item](#urgent-items) goes alone.

1. Each item's commits are stacked on main in a staging copy, which takes the
   `.env` files and real-data snapshots from `Active/` again. The Dart files an
   item changes are run through `dart format` as part of its last commit. One that conflicts
   with main goes back to its session. It keeps its place in the queue, and its
   `ship` says what it waits for, when it conflicts only with items stacked ahead
   of it, or touches a file with unfinished edits under `Active/`.
2. The stack is checked once, two packages at a time (one while the Mac is
   short of memory): `flutter analyze` in every
   package the change reaches, after `build_runner` where one uses it,
   `flutter test` in the packages that changed and the apps the items named,
   on [the test files the change can affect](#which-tests-the-train-runs);
   one of these with no such test file, and another shared package the change
   reaches, run just their smoke test, the one test tagged `smoke` (under 30
   seconds); and every
   `node --test` in a repo whose scripts changed. An app that changed or was
   named is also built where the change reaches
   [what goes into its native build](../docs/product/RULES.md#what-a-train-builds).
   Nothing lands while a check fails. The first item that breaks one goes back and the rest are checked
   again. When main fails it without them, the first item's session is told to
   fix main and the others wait in the queue, for up to an hour. One that no
   train has tried since main broke is tried once, in case it brings the fix.
   A node test is stopped after a minute. A pass stands for three hours while
   the committed code the check reads is unchanged: the packages it takes by
   path, or the whole repo for node tests. So a check that fails only once, or a
   train started again, does not run the rest again.
   Which item broke a check is found by running only the test files that failed.
   While the train runs Flutter tests, sessions get one test slot fewer, and the
   train never waits for one.
   A test that fails and then passes on the same committed code is flaky
   (`lib/release_train/flaky_tests.dart`), also when the pass is a later
   train's, and so is a test file that fails inside a bundle and passes alone.
   The train sends them all at once to `POST /flaky-tests`, which adds them to
   the one flaky tests item no session has started yet, or files one, with each
   failure. A test an open item already lists is left out. That item gets a
   session of its own. The riders do not wait for it. What the service does not
   take, the next train files.
   None of that holds for what an
   [overloaded Mac](../docs/product/RULES.md#an-overloaded-mac) may have caused.
   Every failed run is kept for 7 days in the train's `failed_checks`, also
   one that passed once it, or files of it, ran again.
3. It lands and is pushed. If main moved meanwhile, it is stacked again and
   what reads the moved code is checked again.
   Documents and screenshots the app does not bundle, and folders of node
   scripts with their own tests, do not check or deploy the app.
4. Each changed app is queued to deploy once. An app that only takes a changed
   shared package is not deployed, unless an item named it. Workouts on the phone
   is left to the session, which waits for an open workout. An app an item named
   is queued even when nothing is left to land, so shipping again retries a
   deploy that failed. Each `ship` answers with the jobs of the apps its own
   copy reaches, and what of those was left out: deploys that could not be
   queued, and an install on the phone that waits for an open workout. The
   factory waits for those jobs alone.

Every failed run of a check is kept for 7 days in
`.feedback_copies/.release_train/failed_checks/`, one file each: the failing
tests with their file, error, stack and what they printed, then the whole
output. An item sent back is told the failing tests and the file. A check that
passes on rerun keeps its file, and the items that then ship are told of it.

`.feedback_copies/.release_train/timings.jsonl` has when each step began and
what it took, then a line per train with the items it carried, and
`running.json` there what the running train carries and checks. A queued rider
names the checks it would need. The Factory
[times trains](../docs/product/RULES.md#how-long-a-train-takes) from these.
`later_deploys.jsonl` there has the deploys the factory queued for a landed
change once its train was over, such as Workouts on the iPhone.

## Sessions that handed over

A session that asks for a design or build review ends its turn. It keeps its copy
of the code and does not count against the limit on sessions at work.

When you answer, the session starter has it go on
(`lib/session_starter/continued_session.dart`) if it
is not mid-turn, last asked the model something under 55 minutes ago, and no
session has had the item since (`reviewAskerSession`). It may have been
[stopped](#finished-sessions-are-stopped) meanwhile. Claude keeps what it has read cached for an hour after that, so going on is
then much cheaper than a new session. Otherwise a new session starts. Either way
it does not wait for a place among the sessions at work, only while the factory
is paused or short of disk.

- The session is stopped with `claude stop`, and once its process has exited,
  continued with `claude --bg --resume`, under the same id. Before that the item is
  recorded as its own, so no other pass starts one for it.
- It is told only that you answered. It reads what, and which step is next, with
  `get_feedback`.
- If it does nothing for 2 minutes, or cannot be continued, it is stopped, and one
  new session takes the item. A stopped session is not continued again.

Once another session has gone on with the item, the watcher takes the earlier one
off Claude Code's list (`claude rm`, which keeps the conversation), unless it is
mid-turn or has another item open.

## Finished sessions are stopped

An idle session's process holds hundreds of MB, and Claude Code itself ends one
only after 8 hours. So on each pass the session starter runs `claude stop` on
every `Feedback ` session that runs, is not busy, has had nothing in its
conversation for 10 minutes, and either is over (`done`) or has had all its items
resolved, whatever `claude agents` calls it. A session with an unresolved item
that reads as `working` or `blocked` is left. The conversation is kept.

## Work handed over from main

`workbench hand-over` (`lib/hand_over`) makes a copy for a new item, commits the
named files there, keeps them on a `handover/<id>` branch, and files the item
with `POST /feedback/<id>/hand-over`, which saves it already shipped, so no
session is started for it. [What you see](../docs/product/WORKFLOWS.md#hand-over-work-done-on-main)

## Stop a session

`POST /feedback/<id>/stop` asks for the session on an item to be stopped. The
service cannot reach it, so the session starter does, with `claude stop`, on its
next pass, which the request wakes. Until it has, the item stays `working` with a
`stopRequestedAt`. Other items that shared the session go to a new one. Only a
session the starter began can be stopped.

An item given to a session at work, which has yet to read it (`sharedSession.isUnread`),
is taken back instead. The service does that at once, without the Mac: the session
goes on with its other items, and the item reads `stopped`, with `takenBackAt`, until a
follow-up gives it a session of its own.

## Urgent items

An item is urgent when it is sent with `urgent: true` (the apps' composer and
the MCP `send_feedback`), or once `POST /feedback/<id>/urgent {"urgent": true}`
says so (**Make urgent** in Workbench). The mark lasts until it resolves.

- It is first in the queue, and gets a session of its own. That session is not
  given other items.
- When all bays are held, the session starter stops the session on other than
  urgent work that is least far along: fewest steps of its plan done, those that
  ship after all others. One that waits for you holds no bay, so it is left alone. Its items read `waiting` with
  `bumpedSession`, its copy and conversation are kept, and it goes on, with the
  same plan, when a bay is free, ahead of new work. A command it was running is
  cut off, and it is told to check what that left.
- Urgent items never stop each other: with every bay urgent, the next one waits.
- Once shipped, it takes the next release train alone. A train under way
  finishes first. While main fails its checks, all that is queued goes together,
  since a fix may be among them.

## Interrupt a session for a follow-up

A follow-up reaches a working session at its next step, which after a long command
can be minutes. `interrupt: true` on the follow-up, or `POST
/feedback/<id>/interrupt` once it is sent, has it read now: the session starter
runs `claude stop` and then `claude --bg --resume`, which cuts off the running
command and continues the same session, with what it knew. An item says
`canInterrupt` while that may be done: a session the starter began is working, has
read the item and is not shipping. A request made before a push or install waits
for it to end, and is dropped once the session reads the follow-up by itself. A
session that cannot be continued reads as stopped, and a new one takes over.

## Pick a design before anything is built

Feedback sent with `"designFirst": true` waits for a pick. A session draws
five designs and hands them over with the `review_designs` tool. Once you pick
one, a session builds it and ships it with `ship_feedback`, without asking again.
It sends the finished screens as `screenshots`, served as `shippedScreens`.

It asks with `review_build` only when the build cannot be as you would expect from
the drawing, and the question is just that. Your answer approves what it asks for.

The service refuses to ship or resolve an item (409):

- with no answered designs;
- whose designs you answered in words, unless `preApprovalQuote` has words of that
  answer. The session gives those that settle the design, and draws again when none
  do;
- with a review still open. No quote stands in for that answer.

`preApprovalQuote` can also be words of a follow-up of yours that says to ship
without designs. It is not needed once you picked a design as drawn. A build review
opened before a pick approved its build stays open until you answer it.

The session that asked goes on, so that it need not read everything again:
[see below](#sessions-that-handed-over).

Reviews are listed at `GET /questions` under the feedback's own id, and are
answered like any other question. They are kept on disk with the feedback, so no
session has to wait for the answer. Every review and its answer is kept and served
as `reviews`, oldest first. While a build waits for your answer,
the session starter starts nothing else, unless each item has its own copy of the
code.

`FEEDBACK_DESIGN_FIRST_PROMPT` says how each step is done; `get_feedback` says
which one an item is at. Sessions for other feedback get neither those
instructions nor the two review tools.

## Follow up

### The diff of an item

Shipping notes in the copy each run of commits it puts on a main. `resolve_feedback`
combines those landed since work on the item began with the ones kept from
earlier rounds, and sends the diff with the resolution. It is kept as
`<id>/changes.json` and served at `GET /feedback/<id>/changes`; the list carries
only its counts. Should making it fail, the item resolves without it and the
tool says so.

While a session is at work, the progress hook keeps the same file current after
each change to its copy, with what has not landed included, and sends it to
`POST /feedback/<id>/changes`. The server ignores it once the item is resolved.

### Edit an item that has not started

`PUT /feedback/<id>/message` `{ message, editedBy: user | agent }` (**Edit** in
the app, or the `edit_feedback` tool) replaces what an item says. Nothing else of
it changes: its id, turn, pictures, settings and blocks stay. Each version it
replaces is kept in `earlierMessages`, as `{ message, replacedAt, replacedBy }`,
oldest first. Sending the message it already has changes nothing.

`isUnstartedAt` in `feedback_standing.dart` alone decides whether it can be
edited, and the item is served with `canEdit` while it can: it waits for a
session or is blocked, and no session has worked from what it says. Otherwise
the answer is a 409 with the reason, pointing to a follow-up. The check and the
change take one turn among the store's changes, as the start of a session does,
so a session never reads words that change afterwards.

### Follow up on an item

The user can add text and marked-up pictures to an item at any time with
`PUT /feedback/<id>/follow-ups/<uuid>`. `get_feedback` shows them and marks them
as read. While one is unread, the item can be neither resolved nor handed over
for review. What it does depends on where the item stands:

- Waiting: the session that starts on it reads it.
- In progress: the progress hook tells the session at its next tool call, or
  wakes it when it stops. It can be [interrupted](#interrupt-a-session-for-a-follow-up)
  to read it at once. If the session has ended, a new one starts.
- In review: it is the answer.
- Resolved: it reopens the item for a new session. The earlier result moves into
  the conversation.

An agent the user asked to adds one with the `follow_up_feedback` tool, which
sends `from: agent`. It reaches sessions, reopens a resolved item and restarts a
stopped one like the user's, and is kept, told and shown as an agent's. It is
never the user's word: a review stays open, the question of which session takes
an item stays asked, and it cannot be quoted as an approval.

A session that resolved an item and then asks you something reopens it the same
way, but keeps it: the item is in progress, with the question, until that
session resolves it again. A permission prompt does not reopen it.

While it is unread you can unsend it with `DELETE` on the same path (Unsend
in Workbench). What it did goes with it: an answer to a review, an
interrupt asked for it, and the reopening of a resolved item, unless a session
has started on that already.

Each item keeps that `conversation`: follow-ups, the questions sessions asked with
their answers, what the user typed into the session, and the replies to it.

Any session that calls `get_feedback` marks follow-ups as read, so one that only
looks can hide a follow-up from the session at work.

## Answer a session's questions from elsewhere

Each session starts with Remote Control on, so it is listed in the Claude app on
your other devices.

The progress hook (`lib/session_hooks/progress_hook.dart`) reports what a
feedback session is doing to
`POST /feedback/<id>/progress`, which Workbench shows while you wait. It also
reports what is said in the session and passes on follow-ups.
The session starter registers it with `--settings` on the sessions it starts
and no others; `FEEDBACK_PROGRESS_HOOK` names the command, which gets the
id of the feedback the session was started for.

Nothing guesses how far along a session is. `session_progress_record.dart` keeps:

- **Current action**: what it is doing and when it began that, which the
  Factory shows on the change.
- **Plan**: the steps the session wrote itself with `report_plan`. Resolving
  the item, unless it is dropped, or handing it over for a review ticks what is
  left, in that session's plan and in those of the sessions before it.
- **Changes**: the files its copy changes (read from git, so an edit made by a
  shell script counts), and the landing on main, read from what the release
  train recorded in the copy at whichever report comes next.
- **Diary**: what it said, each sentence with its time. The hook then has a
  small model rewrite each one for the owner, in a process of its own so that
  the session does not wait (`lib/session_hooks/said_summarizer.dart`), and
  keeps that with `POST /feedback/<id>/said-summary`.
- **Tokens**: counted by `lib/session_hooks/token_usage.dart` from the session's transcripts and its
  subagents'. Each report carries the total so far.
- **Time**: how long went on reading, changing, testing, running, shipping, and waiting
  on a dialog it had open.

The conversation says when each message for a session was picked up:
`pickedUpAt`, or `isAwaitingPickUp` while no session has it. A follow-up or an
answer to a review is picked up when a session first reads it; what was typed or
answered in the session itself, at once. Messages read before this was kept have
neither.

All of it stays on the session's record after the session ends.
`GET /feedback/<id>/work` serves the finished sessions of every round, which
Workbench shows as the item's work record, in **How it went**. The session whose progress is served
with the item is left out. The list of feedback carries only their count, since
it is polled and the diaries would swell it.

The question hook (`lib/session_hooks/question_hook.dart`) is a Claude Code
hook. While a session waits on an
`AskUserQuestion` dialog, or ends a reply with a question, the question is also
listed at `GET /questions`, and an answer posted there reaches the session. The
dialog and prompt in the session keep working.

Plans and permission prompts are listed the same way, word for word, but can only
be turned down from there. Allowing one stays in the session: any session on the
machine can read the service's password, and could otherwise approve its own
requests. A request of any length is listed in full. One from an unattended run
(`claude -p`) is not listed; it is refused at once as before.

What a session asks about its piece of feedback is kept on disk with that item,
on the record of the session that asked (`session_question.dart`). It stays listed
until you answer it, it is dealt with in the session, or that session no longer has
the item: the item is closed, you stop the session, or another one takes over. The
hook ending, its session's process ending and a restart of the Mac or the service
do not remove it. This is what happens around it:

| What ends | What Claude Code does | The question |
|---|---|---|
| The hook, at its `timeout` | Sends it `SIGTERM`. The dialog stays, and the session stays `blocked` | Stays |
| The session's process, by `claude stop` or a restart | Runs `SessionEnd`. The dialog is gone, and the session can be resumed | Stays |
| An idle session, after 8 hours | Ends its process. Not seen on a session at a dialog, but it would be the case above | Stays |

An answer is kept with the time it was given, and the item is then `waiting`, in
the queue for a bay. Once one is open, the session starter says so (`POST
/feedback/<id>/give-bay`), and only then does the hook get the answer. It has 30
seconds to take it. After that, or at once when the session's process is gone, the
session starter stops the session that asked and resumes it, however long ago it asked. It is told to read the answer with
`get_feedback`. If Claude Code no longer lists that session or cannot resume it, a
new one gets the item, with the question and the answer in its conversation. The service hands an answer to
the hook or to the session starter, never to both.

A permission prompt, a plan, and a question of a session on no feedback have
nobody but the hook to bring the answer, so they are listed only while it asks for
one, as before. They leave the list at the hook's time limit, though the session
may still show its dialog.

When a question is dealt with in the session while the service cannot be reached,
its file in `~/.claude/open-questions` says so, and the session's next hook tells
the service.

The first of a question's `questions` carries `stepsHeldUp`: how many steps wait
for the answer. It is the steps left on the session's progress checklist, if it
keeps one. Without a checklist, a dialog or prompt counts as 1 and a reply that
ended in a question as 0. A subagent's prompt counts as 1.

The hook covers every session on the machine that reads the settings it is
registered in: terminal, IDE extension, desktop app and Claude project threads
that run there. A subagent cannot ask the user; its question comes from the
session that started it. Cloud sessions do not run your hooks, so theirs are
not listed.

A project thread talks to you through a message tool, and a question in such a
message is not listed. The hook answers the tool call by telling the session to
ask it as a dialog.

To show pictures with a question, name the files as Markdown images,
`![Before](/absolute/path.png)`: in an option's `preview` for that option, in
the question text for all of them, or anywhere in a reply that ends in a
question. PNG or JPEG, up to 10 MB each.

Register it for `PermissionRequest` (no matcher), `Stop` (with
`"asyncRewake": true`), `PostToolUse` (matcher
`AskUserQuestion|mcp__hearthbot__post_message`, the second being the message
tool of project threads), `UserPromptSubmit` and
`SessionEnd`, with `FEEDBACK_URLS` and `FEEDBACK_PASSWORD` set. Give the first
two a long `timeout`: the answer can take hours, and only a question about a piece
of feedback outlasts it.

## The Dashboard's copy

The Mac's daemon leaves its latest Dashboard report here every 5 minutes, with
`PUT /dashboard-snapshot`, so the phone can show it while the Mac is asleep.
`GET /dashboard-snapshot` returns it as `report`. Only the latest is kept. Once
the Mac has been silent for 15 minutes, the copy says so (**Blind**).

`GET /dashboard-dismissals` lists the alerts the user dismissed as
`dismissals`, and `PUT` takes `{dismiss: <alert>}` or `{restore: <cause>}`.
They are kept in `alert-dismissals.json`. A report the Mac leaves drops each
one whose happening is over, except where the report could not read that
cause's records (`unreadCauseStarts`).

## The Mac link

The daemon keeps one WebSocket open to `/mac-link`. A request to `/mac/<path>`
goes down it, and the daemon's answer to `<path>` is streamed back: status,
headers, body and events. Nothing of either is stored or logged. The phone
app asks the daemon for everything this way, and knows no address of the Mac.

| Header | Holds |
|---|---|
| `Authorization` | `Bearer <FEEDBACK_PASSWORD>`, as everywhere here |
| `X-Workbench-Password` | The daemon's own password (`SERVER_PASSWORD`), which reaches the daemon as its `Authorization` |

Every synced app has the feedback password, so it alone must not command the
Mac, nor learn the password that does. The daemon therefore connects with a hash
of its password, and the relay refuses a request whose password does not match
instead of passing it on.

`GET /mac-link` says `isConnected`, `isRestarting` and `lastSeenAt`, which is kept
in `mac-last-seen.json`. When the relay answers by itself, its JSON has `error`,
`lastSeenAt` and a `reason`:

| `reason` | Status | Means |
|---|---|---|
| `macAway` | 503 | No Mac is connected, or it was lost before it answered a read |
| `daemonRestarting` | 503 | The daemon said it restarts, in the past 2 minutes |
| `outcomeUnknown` | 502 | The Mac was lost after it was sent a command, which it may have carried out. The relay never sends one again |
| `wrongDaemonPassword` | 401 | As above |
| `tooLarge` | 413 | The request is over 20 MB |

A Mac that falls asleep leaves its connection open, so each end says every 2
seconds that it is there, and one silent for 8 is gone. An answer may take any
time while the Mac is heard from. An answer cut off midway closes the connection
before its end, so it never reads as whole. A newer connection replaces the
older one.

Each answer is sent at most 256 KB ahead of its reader, so a slow one holds up
only itself. One more than 4 MB behind on events is cut off.

## Campaigns

Kept in `campaign_lists.json` ([rules](../docs/product/RULES.md#campaigns)).

| Request | Does |
| --- | --- |
| `GET /campaigns` | Lists them with each repo's wins, without the designs, and the `repos` there are |
| `PUT /campaigns/<id>` | Makes or changes one: `name`, `words`, `weekdays` (1 is Monday), `minuteOfDay`, `isOn`, `leftOutRepos` |
| `DELETE /campaigns/<id>` | Deletes it with its lists |
| `POST /campaigns/<id>/request-run` | Asks the Mac to update the lists now |
| `POST /campaigns/<id>/run` | Files the updates of the run due at `dueAt`, given each repo's commit as `heads`. Once for each `dueAt` |
| `GET /campaigns/<id>/wins/<id>` | One win with its design |
| `GET /campaigns/<id>/lists/<repo>` | A repo's list as its update's session reads it |
| `POST /campaigns/<id>/wins/<id>/take-off` | Takes a win off, with a `reason` |
| `POST /campaigns/<id>/file` | Files `winIds` of a `repo`, as one with `isOne`, or `words` about its list |
| `POST /feedback/<id>/wins` | The list an update's session reports |
| `PUT /campaigns/clearance` | Why no update may start now, or null |
| `PUT /campaigns/repos` | The repos there are |

The session starter asks for the runs that are due on every pass, since only the
Mac knows its time zone and the repos' commits, and says whether an update may
start: every bay is empty, and the daemon's `GET /claude-limits` gives no reason to
wait. It asks again once the service has named an update to start, as a bay may have
filled since. Each waiting update is served with its `updateTurn`: its `place` of
`waitingCount`, and the `reason` it waits. An update must report a list before it
resolves, and cannot ship.

## Phone alerts

Each report the Mac leaves is also what the iPhone is told from
(`lib/feedback_service/server/phone_alerts.dart`): each red alert once, several
at once as one notification, withdrawn once they clear or are dismissed. The answer to the
`PUT` says why pushing fails, which the Mac raises as an alert. `GET` and `PUT
/phone-alerts` read and change the Dashboard's switches (`{muted: [kind]}`) and
register the iPhone (`{deviceToken}`).

The service also reads how the home server's own nightly backup and weekly
restore check went (`BACKUP_STATUS_DIR`, the two status files, read-only), and
looks every 15 minutes, so a failed backup reaches the phone while the Mac
sleeps.

Pushing needs an APNs key from the Apple Developer account, kept on the home
server as `apns/AuthKey_<key id>.p8` in the service's volume:

```bash
docker exec infra-app-feedback-1 mkdir -p /data/apns
docker cp AuthKey_<key id>.p8 infra-app-feedback-1:/data/apns/
```

The file must be readable by user 1000, the one the service runs as.

## Send feedback from an app

```
PUT /feedback/<uuid>
Authorization: Bearer <password>

{
  "app": "notes",
  "message": "The timer covers the last row",
  "sentAt": "2026-01-31T18:00:00Z",
  "platform": "iOS 430x932",
  "screenshotPngBase64": "...",
  "markedScreenshotPngBase64": "...",
  "screenshotMarkup": {
    "imageWidth": 800,
    "imageHeight": 600,
    "croppedFrom": { "x": 0, "y": 120, "width": 860, "height": 1864 },
    "marks": [{ "number": 1, "kind": "box", "x": 20, "y": 40, "width": 200, "height": 60, "note": "Too small" }]
  }
}
```

The last two are optional. Send the screenshot already cropped, the marked copy
with the marks drawn on it, and each mark's place in pixels of the cropped image.
A mark is a `box` (`x`, `y`, `width`, `height`), a `point` (`x`, `y`) or an
`arrow` (`fromX`, `fromY`, `toX`, `toY`), with an optional `note`.

Pictures the user attached to what they wrote go in `pictures`, at most 6, each
`{ "pngBase64": "...", "markedPngBase64": "...", "markup": {...} }` as for the
screenshot, the last two optional.

Add `"designFirst": true` to pick a design before anything is built, and
`"ownSession": true` to have it worked on apart: it joins no session at work, and
no other item joins its own. `"blockedOn": [{ "onId": "...", "reason": "..." }]`
has it [wait for other items](#an-item-blocked-on-another) from the start.

The MCP server's `send_feedback` sends this way too, so you can ask Claude Code to
file items. Each gets `ownSession`, and `MCP` as its platform.

Make the UUID once per piece of feedback. Sending the same one again changes
nothing, so an app can retry until it gets a 200.

The other routes are listed at the top of
`lib/feedback_service/server/feedback_server.dart`.

## Test

From `Flutter/workbench`, by file: the tests of the server, the starter and the
release train.

```bash
scripts/timed_test test/feedback_service/feedback_server_test.dart
scripts/timed_test test/session_starter/session_starter_test.dart
```

## Shipping and finishing

A session ships a committed change with `ship_feedback` and ends
(`POST /feedback/<id>/ship`). The item stays `working`, holding no bay, until
`workbench finish` on the Mac has landed it (`/landed` records what the train
said), deployed and resolved it. Shipping a resolved item reopens it as another
round.

One finisher has a copy of the code at a time, before its change lands and
after, and reads the items again once it has it. Each ship has its own id,
which `/landed`, `/send-back`, `/stalled` and the factory's `/resolve` quote:
what quotes an earlier one is refused with 412.

Only what is wrong with the change (a conflict, a failing check, a failed
migration or deploy, a follow-up no session has read) is given back with
`/send-back`, which says why (`reason`) and in a few words what failed
(`cause`). It waits for a new session, and is served with `sentBack` until one
takes it. When the factory's own plumbing fails (the daemon or this service
not answering, the train not answering), the item stays shipped, `/stalled`
counts the failed pass and the next one retries. After three, or two ten
minutes apart, the item is listed under Needs you as Factory stuck, with the
reason.
