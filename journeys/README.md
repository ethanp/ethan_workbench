# Journeys

A journey is a task I really do, tried on the real screens over sample data.
[Design](../docs/product/improvement/0_BASELINE.md).

```bash
scripts/workbench journeys list
scripts/workbench journeys run [id ...]      # a fresh agent tries it: costs tokens
scripts/workbench journeys replay [id ...]   # repeats its path: no model
scripts/workbench journeys review            # looks at every size: new pictures only
scripts/workbench journeys resources         # against resources/limits.json
```

Run from the Workbench checkout. Replay the journeys whose `codePaths` a change
touches, before and after. Run an agent only when a replay reports a broken
path or the screens it takes changed.

| File | Holds |
|---|---|
| `<id>.json` | Task, what a user knows, sample world, size, how often, facts a right answer and the screens state, effects expected, code paths |
| `paths/<id>.json` | The path of the last right agent run |
| `looks/every_tab.json` | The walk that resources and looks take besides the paths |
| `resources/limits.json` | The most each resource figure may be |

## What runs

- `test/journeys/journey_host.dart`, a `flutter test` process, shows the real
  screens on a world from `test/journeys/journey_worlds.dart` and takes
  commands on a loopback port. It holds a test slot and reaches no daemon,
  service or window of mine. A deploy or sent feedback is only written down.
- The agent is `claude -p` with no settings, project rules or tools but
  `look`, `tap`, `scroll`, `type`, `three_finger_hold` and `answer`.
- Records are in `.workbench/journeys/<id>/<time>/`, the last 20 of each.
  `.workbench/journeys/latest.json` holds the latest line of every journey.

## Limits of what it shows

- Time, memory and frames are measured in a debug test process. They compare
  one build with another; they are not what the installed app uses. Startup,
  memory and dropped frames of the installed app are not measured.
- The Mac window is shown without its Server tab.
- Person time is an estimate from the actions.
