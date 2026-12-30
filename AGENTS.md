# Workbench

The workspace rules (`Active/AGENTS.md`, from `agent-rules/`) govern this repo.
These notes cover only what is specific to Workbench.

The product's words are in the README (Ubiquitous language).

## Product guide

Use the [product-spec skill](../../agent-rules/skills/product-spec/SKILL.md)
for every behavioral change and product-doc revision. Start at the
[Workbench guide](docs/product/PRODUCT.md). Keep examples and captures fictional.

## Agent work is observable

Seeing what agents do is a core requirement
([See your agents work](docs/product/PRODUCT.md#see-your-agents-work)). For every
change that agents take part in, or that adds something they can do:

- Name the situation in that section it helps with. If the owner has run into a
  new one, add it there first.
- Say in the functional diff what the owner will see of it, on the Mac and the
  phone, and what other sessions can ask about it.
- Take a session's state from evidence. Show unknown as unknown.
- When it closes or opens a gap, update its situation there and
  [Backlog](docs/product/BACKLOG.md#seeing-agent-work).

## Project List Layout

Group actions by verb. A compact screen (the phone, or a window that narrow)
lists one verb at a time; a wider one shows all three as a table. Text is the
app's standard size on both, and controls are dense: no 48pt minimum.

### Compact: one verb at a time

- `WorkbenchVerbBar` switches between Source, Deploy and Run and holds that
  verb's list-wide actions: deploy every changed target; Commit all and the
  fleet's Line age.
- `WorkbenchVerbColumns` owns the geometry: a column per target at the
  trailing edge (iPhone and Mac; Run adds Sim; Source has Changes and Line
  age), headed once, so cells show only what the header does not say.
- Deploy and Run leave out projects that install nowhere. Source lists every
  project, and repo group headers carry Commit and Line age there.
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
  open a panel here: the Deploys tab shows the queue, logs and results.
- `WorkbenchRowLayout` supplies the geometry for the pinned headers, repo
  group headers, and project rows. Measure at list scope. A row's own state
  determines which cells it fills.

Columns and verbs read Source, Deploy, Debug run everywhere, in the order of
`WorkbenchColumn` and `WorkbenchVerb`.

Compose before reducing detail:

1. In a table, put identity and targets side by side.
2. In a card, put the name on its own line and the targets below.
3. In a tall card, give SOURCE its own line, with DEPLOY and RUN side by side
   directly below it.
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
DEPLOY, RUN or SOURCE column.

## Line age

`UserCode` alone decides which files count and what domain each has, from the
repo's `line_age.yaml` (format in the README). The blame, the month-end sizes
and the chart's colors all ask it, by path, so it must also answer for paths
from old commits: do not decide from file contents.

When you add a feature folder to a repo, add it to the domain it belongs to in
that repo's `line_age.yaml`, or give it a new one.

## Unfinished sessions

`lib/agents` decides which open Claude Code session changed which file, and how
far it is, from what `agent_work/record_change_hook.mjs` notes in every session on
this Mac. The hook is live as saved, so teach `agent_change_log.dart` a new kind of
note and restart the daemon before the hook writes it. The daemon answers
`workbench agents`: restart it after changing `lib/agents`.

`agent_work/command_evidence.mjs` alone reads test verdicts, commits and installs
out of commands. The feedback service's `progress_hook.mjs` uses it too.

## Feedback service

`feedback_service/` runs on the home server and on this Mac, not in the app. Its
README covers both, and `node --test` there runs its tests.

- Installing Workbench does not update it. After a change to the server's files,
  run `infra/deploy.sh --up` from `Active/`; the container, its volume and the
  backups are defined in `infra`. The scripts in `mac/` are live as saved.
- The apps send feedback with the client in `ethan_sync`. The code that reads it
  is in `lib/feedback`, so a field the service adds to its answers goes there.
- This repo is public: keep addresses, passwords and home folder paths out of it.
