# Workbench

The workspace rules (`Active/AGENTS.md`, from `agent-rules/`) govern this repo.
These notes cover only what is specific to Workbench.

The product's words are in the README (Ubiquitous language).

## The factory shortens the loop

Before changing feedback, sessions, the release train, the deploy queue or the
Factory tab, read [how work moves](docs/product/PIPELINE.md): the stages, what
holds each and what is recorded about its time. Keep it current in the same
change.

## Agent work is observable

See [See your agents work](docs/product/PRODUCT.md#see-your-agents-work) and
[Seeing agent work in the backlog](docs/product/BACKLOG.md#seeing-agent-work).
Cover what the owner sees on the Mac and phone and what other sessions can
ask about the work.

## Project List Layout

Group actions by verb. A compact screen (the phone, or a window that narrow)
lists one verb at a time; a wider one shows all four as a table.

### Compact: one verb at a time

- `WorkbenchVerbBar` switches between Source, Deploy, Backups and Run and
  holds that verb's list-wide actions: deploy every changed target; Commit
  all and the fleet's Line age; the backup status. Backups counts its
  problems there.
- `WorkbenchVerbColumns` owns the geometry: a column per target at the
  trailing edge (iPhone and Mac; Run adds Sim; Source has Changes and Line
  age; Backups has Last and Size), headed once, so cells show only what the
  header does not say.
- Deploy and Run leave out projects that install nowhere. Source lists every
  project, and repo group headers carry Commit and Line age there. Backups
  (`BackupList`) has a row per database in the report, so none is left out.
- A name that does not fit beside its cells takes its own line, the cells
  staying in their columns. Never truncate or shrink to keep one line.

### Wider: the table

- `WorkbenchRowColumns` measures the catalog's identities, the preferred
  platforms and run devices, and the possible contents of each column at
  the current text scale. Reserve room for deploy ages and statuses, source
  counts, and a live run's stop control before those values appear.
- `HomescreenLayout` allocates the table at its chosen arrangement's natural
  width. Opening a run can change the arrangement when a full-detail list
  and the run fit together. Otherwise open the run as a route. Deploys never
  open a panel here: the Deploys screen, opened from Factory, shows the queue,
  logs and results.
- `WorkbenchRowLayout` supplies the geometry for the pinned headers, repo
  group headers, and project rows. Measure at list scope. A row's own state
  determines which cells it fills.

Columns and verbs read Source, Deploy, Backups, Debug run, in the order of
`WorkbenchColumn` and `WorkbenchVerb`.

Compose before reducing detail:

1. In a table, put identity and targets side by side.
2. In a card, put the name on its own line and the targets below.
3. In a tall card, put SOURCE and BACKUPS on their own line, with DEPLOY and
   RUN side by side directly below. When that is too wide, BACKUPS takes a
   last line of its own (stacked card).
4. When the full-detail arrangements exceed the available width, follow
   `WorkbenchRowDetail` for the whole list. Drop DEPLOY target names,
   SOURCE titles, the separate DEPLOY status word. Shorten iPhone and
   Simulator to Phone and Sim, then drop DEPLOY ages, then RUN names. A queued
   or ongoing deploy keeps a visible status or time-left caption.

### Align targets and preserve actions

- Keep the app icon at the leading edge of the identity. Give the name a
  bold, light tint sampled from the launcher icon. Use the regular text color
  for projects without an icon. Show a backup only when it is overdue: the
  whole row turns red and the name says why, beside it in a table and under
  it on a compact screen. Indent a grouped app's identity while keeping its
  targets aligned with the list.
- List supported physical devices in the screen's preferred platform order
  (the phone puts iPhone first). Align DEPLOY and RUN for the same device,
  then put Simulator last in RUN.
- Use the same cell height, title widths and leading insets across
  repositories. A table's DEPLOY shows status inside the cell; a compact one
  shows it by tint. RUN uses a tint and an inline stop control. SOURCE keeps
  its change counts and line-age values when titles disappear.

Cell padding, text measurement, and controls belong to `WorkbenchRowCell`.
Keep the column-specific labels and their measurement in the corresponding
DEPLOY, RUN, SOURCE or BACKUPS column.

## Nothing animates on its own

Every frame redraws the whole window, which on a full 4K screen is real GPU
work. So nothing that lasts may animate: no indeterminate progress indicator
(give it a `value`, or show a still hourglass), and a hidden tab runs no
tickers. The brief spinner of a page's first load is the exception.

## Line age

`UserCode` alone decides which files count and what domain each has, from the
repo's `line_age.yaml` (format in the README). The blame, the month-end sizes
and the chart's colors all ask it, by path, so it must also answer for paths
from old commits: do not decide from file contents.

## Unfinished sessions

`lib/agents` decides which open Claude Code session changed which file, and how
far it is, from what the change hook (`lib/session_hooks/change_record_hook.dart`,
run by `agent_work/record-change-hook.sh`) notes in every session on this Mac.
`lib/agents/agent_note.dart` alone says what a note looks like, for both. The
hook is live once compiled, so teach it a new kind of note and restart the daemon
before the hook writes one. The plan of a session on feedback is never noted:
the feedback service holds it, and `feedback_session_plans.dart` reads it there. The daemon answers
`workbench agents`. The factory [restarts it](docs/product/PIPELINE.md#daemon-restarts)
when its code lands; after committing such a change any other way, run
`workbench daemon restart`.

`lib/session_hooks/command_evidence.dart` alone reads test verdicts, commits and
installs out of commands. The progress hook of feedback sessions uses it too.

## The daemon is plain Dart

`bin/workbench_daemon.dart` is compiled by `scripts/workbench-daemon`
(`scripts/run-compiled`, which also builds the CLI and the MCP server) and cannot import Flutter, in this package or in what
it reaches of `ethan_utils` and `ethan_sync`: import their `headless.dart`,
and keep colors and widgets in files only the app imports. Check with
`scripts/workbench-daemon --build`. `daemon restart` compiles before the old
daemon exits.

It is signed with the developer certificate and built to one path, so that
macOS asks only once about what it may reach. It must not open `~/Documents`,
`~/Desktop` or `~/Downloads`: macOS asks first, and the daemon waits.

## Mac status on the home server

`lib/mac_status` alone writes the synced `mac_status` and `project_icons`, each
row being what an HTTP endpoint answers. PowerSync keeps every version of a row,
so when you add to one of those answers a figure that moves while nothing
happens (a load, an elapsed time, a count over the past week), name its key in
`MacStatusKind.movesByItself`. Name one that holds a log, a diff or file contents
in `leftOut`. Each report is stamped with the version that wrote it: read it with
`WorkbenchVersion.writerOf` (see below).

The phone reads status only from its synced copy (`SyncedStatus`), never from an
HTTP answer too. So a new piece of status is a `MacStatusKind` or part of one,
and what needs the Mac awake (commands, live logs, diffs, vitals) goes through
the relay. In a screen both apps share:

- Read again on `trigger.statusUpdates.changes(...)`, not on a timer of its own,
  and wrap the screen in `ShowsMacStatus` with the kinds it shows.
- Measure running times to `MacPresence.timeShown` and word what was under way in
  the past when `MacPresence.isAway`. `LastKnownStatusWatch` alone decides that.
- Put a control that the Mac has to carry out in `NeedsMac`.

## Versions that differ

The iPhone app, the Mac app, the daemon and the feedback service are installed
at different times, so each reads what another version wrote. A new name must
keep the old versions working (`lib/version_skew`):

- Read an enum's name from another program with `values.named`, `namedOr` or
  `namedOrNull`, never `byName`, and a list of such items with `readEach`, which
  leaves out an item it does not know. A test fails on a new `byName`.
- Where leaving it out would mislead (the state of a session, deploy or feedback
  item, an alert), the enum has an `unknown` constant. It is shown as unknown,
  never as another state, and nothing acts on it: the factory and the release
  train stop at a name they do not know.
- Read every answer through `DeployServerClient` or
  `FeedbackService.requestJson`. They compare the version in the
  `x-workbench-version` header, and `VersionSkewWatch` then says which side is
  older. Never guess that in a message: without two known, different versions it
  is an ordinary error.
- A report stored for later goes through `WorkbenchVersion.stamped`, and is read
  with `writtenBy: WorkbenchVersion.writerOf(report)`.

`scripts/source-version` prints the version, the time of the newest commit to the
source. Each build is stamped with it; a local `flutter run` has none.

## Feedback service

The service on the home server is `bin/feedback_service.dart` and
`lib/feedback_service/server`; `feedback_service/` holds its image and what runs
on this Mac, and its README covers both. Run its tests by file through
`scripts/timed_test`, so their time is recorded.

- Installing Workbench does not update it. After a change to what it is built
  from, run `infra/deploy.sh --up` from `Active/`; the container, its volume and
  the backups are defined in `infra`. The factory does this for a shipped change
  to the files `ShippedChangeFinisher` lists, which a test holds to the server's
  imports. The scripts in `mac/` are live as saved.
- `lib/mac_link` runs at both ends, the service and the daemon, which are
  installed at different times: keep each understanding the other's last version,
  and add new kinds of frame at the end.
- The session starter, the release train, timed test runs, `scripts/factory`,
  the feedback MCP server and the hooks are Dart (`lib/session_starter`,
  `lib/release_train`, `lib/checks`, `lib/factory`, `lib/feedback_mcp`,
  `lib/session_hooks`, `bin/feedback_factory.dart`), compiled by
  `mac/feedback-factory.sh` when their source changes, so they are live too once
  in the checkout. The compiled program cannot import Flutter: keep
  `ethan_utils`, `ethan_ui` and widgets out of everything it reaches, and check
  with `mac/feedback-factory.sh --build`.
- The apps send feedback with the client in `ethan_sync`. The code that reads it
  is in `lib/feedback`, so a field the service adds to its answers goes there.
- This repo is public: keep addresses, passwords and home folder paths out of it.
