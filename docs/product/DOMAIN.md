# Domain

The [README glossary](../../README.md#ubiquitous-language) is the full vocabulary. This page explains how the ideas fit together.

```mermaid
flowchart LR
  Project --> Deploy[Deploy: one platform]
  Project --> Run[Local run: one device]
  Deploy --> Lock[Build lock: project + iOS or macOS]
  Run --> Lock
  Deploy --> Queue[Deploy queue]
  Queue --> Job
  Job --> Ledger --> Batch[Batch in Deploys]
  Repo --> Project
  Repo --> Commit
  Repo --> LineAge[Line age]
  Project --> Backup[Backup of its database]
```

## Projects and repos

A **project** is a folder with a `pubspec.yaml`, found up to five levels below the configured Flutter folder. Its id is its path there, so two apps with the same folder name stay distinct. It can be deployed to a platform only when it has that platform's folder.

A **repo** is the unit of committing and measuring. When two or more projects share one, the list shows a **repo group**: Commit and Line age belong to the group, and each app gets a read-only Diff of its own folder. A repo beside the Flutter folder is **source only**: no deploy, no run.

An **unfinished session** is an open Claude Code session on this Mac that has uncommitted changes and is working or waiting for an answer. Workbench knows a file is its work when it edited it, or when the file was last written while one of its commands ran. It cannot tell who deleted a file, who wrote one from a command left running in the background, or what a cloud session or another tool changed.

## Deploys

| Word | Meaning |
| --- | --- |
| Deploy | One project on one platform, including installing it |
| Job | The queue's record of one deploy |
| Deploy queue | The ongoing deploy and the ones waiting, in order |
| Held deploy | A waiting deploy that a Claude session asked for and that other sessions' unfinished changes keep from beginning. Those after it go past |
| Batch | Targets asked for together, or deploys that ran one after another, judged together |
| Plan | A recorded piece of work split into assignments, each waiting for those before it to be accepted |
| Ledger | The synced record of past deploys on the Deploys screen |

A job is waiting, then queued, then running, and ends succeeded, failed, or cancelled when a person stopped it. "Queued" means it is next but still waiting for its build lock. An iPhone deploy can also end **not on iPhone**: the app was built, but the Mac could see no iPhone on the home network or a cable, so nothing was installed. It is a success, and the app stays Changed. The Deploys screen sets apart one more ending: **no change**, where nothing was installed.

Installs go over the existing app. On the iPhone that keeps the app's data and its Health access.

## Local runs

A **local run** is one debug session of a project on one device. Each project and device pair has at most one, and many pairs can run together. It is starting, running, stopping, exited or failed.

A debug run is not a deploy. It never changes the deployed age or the Changed status.

## Build locks

Builds of one project for one platform write to the same folder, so only one happens at a time. The iPhone and the Simulator share the iOS lock. A deploy holds its lock to the end. A run holds it only until the app is up.

| Already happening | You ask for | Result |
| --- | --- | --- |
| Deploy `books` to iPhone | Run `books` on Simulator | Run waits |
| Deploy `books` to iPhone | Run `books` on Mac | Both build |
| `books` up on Simulator | Deploy `books` to iPhone | Deploy proceeds |
| Deploy `books` to iPhone | Deploy `health` to iPhone | Second waits in the queue |

Reload and Restart build nothing and never wait.

## Backups

The home server dumps every synced app's database nightly. That is one **round**. The Mac copies the dumps hourly. On Sundays the server restores each newest dump and compares it with the live database. That is the **restore check**. Size is uncompressed data, larger than the dump file.

## Shipments

A **shipment** is what a feedback session hands the factory for one item with `ship_feedback`: the apps it asks for and what was done. The **release train** only carries shipments and lands them on main. What it takes to reach you belongs to each shipment:

- the apps whose own code its change touched, and those it asks for. A changed shared package is followed to an app only when asked for;
- the deploy jobs of those apps;
- what was left out: deploys that could not be queued, and an install waiting for an open workout.

A shipment is **installed**, and its item resolves, when those succeed. Another item's failed deploy or open workout neither holds it nor sends it back. Two shipments that reach one app share that app's one deploy job, so both wait for it.

The train takes a copy of the code whole. Items shipped from one copy cannot be told apart by their commits, so they are installed together, each waiting for all of it rather than resolve before its app is installed.

## Session bays

A **session bay** is a place for one feedback session at work. There are 3.

| Word | Meaning |
| --- | --- |
| Holds a bay | The session is at work on its items: from when it is given one until it has shipped them all, asks you something or stops |
| Your answer | The session asked you something and holds no bay |
| Answered | You answered, and the session waits for a bay to go on in. Your answer is kept with the item meanwhile |
| Held bay | One kept free while a release train or deploys run |

One place decides who holds a bay: the feedback service (`FeedbackBays`), from what is recorded of each item. It says so with every item it serves. `SessionBays` holds the rest: how many bays there are, which are held, whether one is open and why not. The session starter, the queue, the Factory tab, the Dashboard, the estimates and the Session bays screen all go by these two.

The session starter also looks at what Claude Code says is running. A session it sees at work that the service takes to be waiting counts for the starter too, so a lost report cannot start a fourth. The other way round, a session the service takes to be at work keeps its bay until the starter finds that it ended.

Whether a session can be stopped, or its copy of the code is in use, is a separate question: one waiting for you holds no bay and has both.

## Feedback and questions

**Feedback** is a message, a screenshot or both, sent from inside a synced app, or filed by a Claude Code session you asked to. A filed item gets a session of its own. Sent from Workbench itself, it can carry up to six pasted pictures. It is waiting, in progress, then resolved. It can also wait for your review, or have stopped, by itself or because you stopped its session. Claude moves it along. Its **conversation** is what you and Claude said about it afterwards. Until a session starts on it, it can be **edited**, and every **earlier version** is kept. A **follow-up** is what you add from the Feedback tab, or have an agent add, and it reopens a resolved item. So does a question asked by the session that resolved it. A resolved item therefore has nothing left for it to ask or do. **Design first** feedback also waits for you to pick a design, which approves shipping it. It waits again only if the build cannot be as drawn. A **question** is what a Claude Code session on the Mac is waiting to be told, whether or not the session works on feedback. A **permission prompt** or **plan** is something a session may not go ahead with until you allow it.

All of them are kept on the home server, so the tab works while the Mac sleeps.

## Always true

- At most one deploy runs at a time, across all projects and both platforms.
- The same project and platform is never waiting twice.
- No session starts, or goes on from an answer given in Workbench, without an open bay. An urgent item makes one.
- At most one build per project and platform goes through Workbench at a time.
- The deployed source record names the source of the build that is installed. Only a successful install changes it. A failed or cancelled deploy leaves the app's status as it was.
- The project list is alphabetical. Status never moves a row.
- One cause that affects every app's backup is one problem, not one per app.
- Workbench can turn down a permission prompt or plan, never allow one.
- The daemon takes connections from its own Mac only. From elsewhere it is reached through the home server alone.
- Without the password, a caller learns only that the daemon is up.
