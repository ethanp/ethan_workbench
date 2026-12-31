# Factory: see and stop what the software factory uses

Approved December 30, 2026, after the Mac ran out of disk and then ran at a load of about 60.

## What changes

- **`scripts/factory status`** lists each owner (a session, a service, the Workbench app, or **unowned**) with its CPU, memory and process count, the booted simulators and GPU use. `--disk` adds what takes space and whether it can be regenerated.
- **`pause`** starts no new feedback sessions, deploys or test runs. Work under way finishes.
- **`stop`** pauses, then ends background sessions, their processes, unowned build processes and booted simulators, and reports what survived. Workbench stays up so you can resume from it. **`stop --all`** also turns off the daemon, the feedback launcher and the app.
- **`resume`** lifts the pause and starts whatever `stop --all` turned off.
- **Limits:** at most 3 feedback sessions working (4 until December 31, 2026) and 2 test runs at once. Under 20 GB of free disk, no new sessions, deploys or test runs start. The deploy queue already bounds builds.
- A **Factory** tab on the Mac and phone shows the same list (now behind **Processes**), with Pause, Stop and Resume, and a Stop for each owner.

Interactive Claude sessions are listed and never stopped. Chrome and the Claude app are not the factory's.

## Acceptance

With sessions, a test run and a booted simulator under way, `factory stop` leaves no factory process behind, and `factory resume` lets new work start again.

## How a process gets its owner

By the process tree under a session or service. A build process whose parent has gone is **unowned** when it runs from `Active/`. No tag is stamped on processes: the folder already says whose it is, a feedback copy naming the item.
