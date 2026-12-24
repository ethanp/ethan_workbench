# Workbench

The workspace rules (`Active/AGENTS.md`, from `agent-rules/`) govern this repo.
These notes cover only what is specific to Workbench.

The product's words are in the README (Ubiquitous language).

## Product guide

Use the [product-spec skill](../../agent-rules/skills/product-spec/SKILL.md)
for every behavioral change and product-doc revision. Start at the
[Workbench guide](docs/product/PRODUCT.md). Keep examples and captures fictional.

## Project List Layout

Group actions by verb. The pinned headers name DEPLOY,
DEBUG RUN and SOURCE once for the list. Each cell identifies its target
with an icon, shows the labels selected for its column, and provides a
tooltip with its full action and state.

### Measure and allocate the list once

- `WorkbenchRowColumns` measures the catalog's identities, the preferred
  platforms and run devices, and the possible contents of each column at
  the current text scale. Reserve room for deploy ages and statuses, source
  counts, and a live run's stop control before those values appear.
- `HomescreenLayout` allocates the list at its chosen arrangement's natural
  width. A compact screen with nothing beside the list gives it the whole
  width, evens out the columns, and shrinks app icons (to 1.5 cells beside
  the columns) before dropping a label. iOS sets row text and glyphs larger
  (`WorkbenchRowCell.touchTextScale`). A queue on its own takes a compact
  width and only the height its jobs need. Opening a job log or run can
  change the arrangement when a full-detail list and detail panel fit
  together. On a narrower screen, open the detail as a route.
- `WorkbenchRowLayout` supplies the geometry for the pinned headers, repo
  group headers, and project rows. Measure at list scope. A row's own state
  determines which cells it fills.

### Compose before reducing detail

1. In a table, put identity and targets side by side.
2. In a card, put the name on its own line and the targets below.
3. In a tall card, stack SOURCE directly below DEPLOY, with RUN beside both.
4. When the full-detail arrangements exceed the available width, follow
   `WorkbenchRowDetail` for the whole list. Drop DEPLOY target names,
   SOURCE titles, the separate DEPLOY status word, then DEPLOY ages. Shorten
   iPhone and Simulator to Phone and Sim before dropping RUN names. A queued
   or ongoing deploy keeps a visible status or time-left caption.

### Align targets and preserve actions

- Keep the app icon at the leading edge of the identity. Give the name a
  bold, light tint sampled from the launcher icon. Use the regular text color
  for projects without an icon. Align card actions under the name when space permits. Show a backup only when
  it is overdue: the whole row turns red and the trailing edge of the name line
  says why. Indent a grouped app's identity while
  keeping its targets aligned with the list.
- List supported physical devices in the screen's preferred platform order.
  Align DEPLOY and RUN for the same device, then put Simulator last in RUN.
  Omit unsupported targets so short rows can use less height.
- Stack one target per line. Use the same cell height, title widths and
  leading insets across repositories. DEPLOY shows status inside the
  cell. RUN uses a tint and an inline stop control. Under the padded Material
  tap-target policy, provide 48 logical pixels for each action, including Stop. SOURCE keeps its
  change counts and line-age values when titles disappear.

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
