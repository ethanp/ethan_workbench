# Features

## Where things are

| Destination | Mac | iPhone |
| --- | --- | --- |
| Actions: the project list, backups included | Yes, with the run panel beside it | Yes, on its own |
| Agents: the Claude sessions Feedback does not show | Yes | Yes |
| Deploys: the queue and past deploys | Yes, with the selected batch or log beside them | Yes, one screen at a time |
| Feedback, Factory, Dashboard | Yes | Yes |
| Server | Yes | No |
| Commit, Commit all, Diff, Line age | Yes | Yes, done by the Mac |

Tab badges count what is waiting. Red means a problem and the others mean work in hand.

| Badge | Counts |
| --- | --- |
| Agents | Listed sessions working or waiting for you. A red 1 when changes are not being recorded or a note of one cannot be read |
| Factory | Failed deploys in the latest batch, in red. With none, the deploys ongoing and waiting |
| Feedback | Open questions, permission prompts and plans, plus open feedback |
| Actions, and Backups above the list | Backup problems |

## Deploy

| Capability | Choices | What happens automatically |
| --- | --- | --- |
| Find projects | None: every Flutter project under the configured folder appears | Repos beside that folder appear with source actions only. Apps sharing a repo are grouped |
| Spot changes | Refresh by hand | Rechecked every 30 seconds and after each deploy |
| Deploy one app | Mac or iPhone | It goes ahead of waiting fleet deploys. Unchanged source ends as **No change**, and an iPhone that is not home as **Not on iPhone** |
| Deploy everything changed | One button | Queues each changed target in list order |
| Manage the queue | Drag to reorder, remove a waiting deploy, cancel the ongoing one | The next waiting deploy starts |
| Start a held deploy | **Deploy anyway**, or deploy the app yourself | Begins without waiting for the sessions it was held for |
| Watch a deploy | Open its checklist and log | Time left comes from past runs |
| Look back through past deploys | Scroll | Older deploys load as the end nears, back to the first |
| Retry | Install only, or in full | A failed iPhone install is retried once before it counts |

## Debug run

| Capability | Choices | What happens automatically |
| --- | --- | --- |
| Start an app | Mac, iPhone, or the `meSim` Simulator | The Simulator is booted and shown |
| Apply a change | Reload, Restart, Rebuild | Isolates left over from before a restart are ended |
| Read the run log | Turn info logs on or off | Tool chatter is removed. An exception is lifted out, ready to copy |
| Run several at once | Switch between them | Runs survive a daemon restart |

## Source

| Capability | Choices | What happens automatically |
| --- | --- | --- |
| Commit a repo | Write the message, commit | Everything in the repo is staged, then pushed when it has a remote |
| Commit all | Tick repos, edit messages, show the changes behind each | A message is drafted for each changed repo |
| [See whether Claude](PRODUCT.md#see-your-agents-work) is still changing a project | None | **Claude working** or **Claude waiting** shows under its name. Commit and Commit all name the session |
| See one app's changes in a shared repo | **Diff**, read only | None |
| Line age of a repo | Pick a month, a domain or a file | Only files changed since the last look are measured again |
| Line age of every repo | Narrow the months, compare shares | Opens from November 2024 |

## Watch and answer

| Capability | Choices | What happens automatically |
| --- | --- | --- |
| Trace a deploy to a session | Look under an app in Deploys, or open the deploy | Names who asked for it and says what was new in it |
| See what every agent is doing and how far it is | Open a session to see its plan and files. **Answer** goes to Feedback | Checked every 15 seconds. Says when changes are not being recorded |
| See where each change is and when it will be resolved | **Factory**. **Deploy queue ›** (**Deploys ›** on the phone) opens the queue and past deploys. **Processes** lists what holds the Mac | Feedback items are read every 5 seconds, from the same list as the **Feedback** tab; the rest every 30 seconds, and on the phone when it changes. [Estimates](RULES.md#resolved-by) come from past times |
| Backups | Choose **Backups** above the list, or its column in a wide window. Tap a cell for the app's tables, or the status button for when backups ran and were restore-checked | Report refreshed every minute. An overdue app turns its project row red |
| Answer Claude's questions | An option, a picture, or your own words | The answer reaches the waiting session. The next question opens |
| Unstick the release train | **Needs you** lists the uncommitted files in its way, with who wrote them. **Hand over to the train** | They move to a branch and go through the train as [an item already built](RULES.md#when-uncommitted-files-hold-the-train) |
| Turn down a permission prompt or plan | Deny, Keep planning, or say what to do instead. On the Mac, open its session to allow it | It is listed word for word, and leaves once settled in either place |
| Send feedback from a Mac app | **Feedback** in the top bar, or ⌘⇧F. In Workbench, paste up to six pictures too | A session takes it up. With **Design first**, five designs to pick from, and your pick ships once built |
| File feedback through Claude | Ask a Claude Code session to file one or more items | Each is listed as sent from **MCP** and gets a session of its own. Steps that must happen in order are filed [blocked](PRODUCT.md) on the one before |
| Correct what you sent | **Edit** on an item that has not started, or ask Claude to | It keeps its place in line, pictures and blocks. [Earlier versions](WORKFLOWS.md#edit-before-it-starts) stay readable |
| Follow feedback | Open an item | Plan, proofs and **How it went** refresh every 5 seconds. [Install status](RULES.md#what-feedback-says-about-an-install) per device |
| Follow a plan | **Agents**, then **Plans** | [Readiness, handoffs and installs](WORKFLOWS.md#follow-a-plan), refreshed every 8 seconds |
| See whether a follow-up was taken in | Open the item and press a number in **How it went** | When it was sent and picked up; one no session has is hollow and named above the bar |
| See where feedback's time went | Open an item and read **How it went** | Totals of work, waits and tokens over one bar of its time; press a stretch for what Claude said then. It stays after the item is resolved |
| See where a shipped change is | Open the item while the factory has it | Waiting for the train, on it or installing, live in **How it went** |
| Stop a session | **Stop** on an item in progress | Its work is kept, and the item reads Stopped until a follow-up |
| Take an item back | **Take back** on an item its session has not read | That session goes on without it, and the item waits until you press **Start** |
| Look back at design-first work | Press a step of the item | The designs you were shown, your answers, and the screens it shipped with |
| Follow up on feedback | In an item, add words and marked-up pictures at any time | Claude is told. A resolved item reopens |
| Cut in with a follow-up | **Stop and send** while writing, or **Interrupt now** on an unread one | What the session runs is cut off, and the same session reads it and goes on |
| Get each repo's best next changes | **Campaigns** on **Factory** | A list per repo of at most 10 recommended changes, [updated on your schedule](RULES.md#campaigns), each with a design doc |
| Build from those lists | **File**, or pick numbers and say how | One item, one each, or what your words say |
| See where the time, memory, tokens and disk go | **Dashboard**, a grain's bar; press it for its page | Each figure split by step or app, over a day, week or month, every app on one chart. Select a day for its parts and the records behind it |
| See what the Mac has left | **Dashboard**, **Mac**; press a tile of the strip for its past 3 hours | Processor, memory, swap, disk, chip power and heat, read by the Mac |
| See what test runs hold on the disk | **Dashboard**, **Mac** | Each run's temp files go when it ends. What a run that died left goes when the next begins |

## Outside the app

The command line and Claude's MCP tools reach the same queue, runs and build locks.

| Action | Command line | MCP |
| --- | --- | --- |
| List projects and their status | Yes | Yes |
| Deploy, optionally forced, optionally waiting for the result | Yes | Yes |
| Read a job or recent history, cancel | Yes | Yes |
| Start, stop, reload, restart, rebuild a run, read its log | Yes | Yes |
| Evaluate Dart in a running app | Yes | Yes |
| See who holds or waits for a build lock | Yes | Yes |
| See every open Claude session, whether it is finished, how far it is, and its uncommitted changes | Yes, and can wait until the others are | Yes |
| Start, stop, restart or install the daemon | Yes | Status only |
| Commit, Line age, Backups, Feedback | No | No |

Both deploy to the iPhone unless told otherwise. The command line debugs on the Mac unless told otherwise.
