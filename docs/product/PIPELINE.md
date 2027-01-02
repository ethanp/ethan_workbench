# How work moves through the factory

The factory exists to shorten the loop of building your apps: you notice
something while using an app, and soon the change is on your devices and you
are using it again. You send several of these and walk away. What makes the
loop long is where to look: a stage with a fixed capacity that work queues
behind, a step that takes longer than it usually does, or an item waiting for
you.

## From a message to an installed app

Most work starts as feedback sent from inside an app.

```mermaid
flowchart LR
  sent[Feedback sent] --> waiting[Waiting for a session]
  waiting --> session[A session works and tests<br>in its own copy]
  session <--> you[Waits for you]
  session --> queue[Ships and ends:<br>the factory queues it for the release train]
  queue --> check[Train checks the stack]
  check -- fails --> waiting
  check --> land[Lands on main]
  land --> deploy[Deploy queue]
  deploy --> installed[Installed]
```

A session holds one of the factory's bays from when it starts until it ships,
asks you something or stops. Once you have answered, it
[waits for a bay](RULES.md#what-the-factory-runs) like other work, ahead of
anything new. Once it has shipped the factory needs no session:
`workbench finish` (`lib/finishing`), which the session launcher runs, lands
the change, deploys and resolves it. What is wrong with the change goes back to
Waiting with the reason, for a new session. When the factory itself fails, such
as the daemon or the feedback service not answering, the change stays shipped
and is retried; one that keeps failing shows under Needs you as Factory stuck.
While the factory is paused or short of disk, a landed change with a deploy still
to queue is not sent back either: it stays in Deploying, reads **install held by
the factory**, and a later pass queues its deploys and resolves it.
Shipping an item that is already resolved reopens it. One finisher works on a
copy of the code at a time, and its waits for deploys sit out a restart of the
daemon.

Until the factory has finished it, the release train keeps what each copy put
on main (`.release_train/owed_landings`). Shipping the copy again, after a
finisher was cut off or a change was sent back, therefore applies its
migrations, server deploy and installs even though nothing new lands.

An [urgent item](../../feedback_service/README.md#urgent-items) cuts the line
at both ends: it takes a bay at once, stopping the session least far along when
all are held, and ships on a release train of its own.

A [campaign](RULES.md#campaigns)'s updates go the other way: they wait behind
every item you sent until all bays are empty, go one at a time, and ship nothing. What you file from its
lists is your feedback, in line like any other.

The unit is one piece of feedback. A session can hold several, each still
its own item. The release train only carries and lands: what travels on it is
checked as one stack, and each app it reaches deploys once with everything in
it. Delivery belongs to each [shipment](DOMAIN.md#shipments): it waits for the
deploys of its own apps alone and resolves or goes back on those. Items shipped
from one copy of the code are the exception, and are delivered together.

| Stage | What moves it on | What can hold it | How many at once |
| --- | --- | --- | --- |
| Waiting for a session | The starter gives it a new session, or adds it to one at work on the same thing | No open bay (3, less one each while a [release train or deploys run](RULES.md#bays-held-while-the-factory-ships)), factory paused, under 20 GB free, a question about which session takes it, or a [block on other items](../../feedback_service/README.md#an-item-blocked-on-another) | |
| Session | It reads, changes and tests, then commits in its copy, ships (`ship_feedback`, with what was done) and ends | Test slots, a build lock | 3 bays, more only when you answer [in the session itself](RULES.md#what-the-factory-runs); 2 timed test runs, 1 while [memory is short](RULES.md#an-overloaded-mac) (a bare `flutter test` is [refused](RULES.md#what-a-test-run-records)) |
| Waits for you | You answer, pick a design, or answer about a build that [cannot be as drawn](RULES.md#when-a-picked-design-asks-again). A build that matches your pick ships without this stage. The session that asked goes on if you answer within about 55 minutes, otherwise a new one does | You, and once you have answered, [an open bay](RULES.md#what-the-factory-runs) | |
| Release train | The factory queues each shipped change; whoever holds the lock takes all that is queued, analyzes and tests what the change reaches and [builds what its native code needs](RULES.md#what-a-train-builds) | A train already under way; main failing its own checks | 1 train |
| Deploy queue | The daemon takes the next one, a deploy [someone waits on](RULES.md#which-deploy-goes-next) before background ones | A [migration or server deploy the app depends on](RULES.md#when-a-deploy-waits-for-the-server) that has not succeeded, a hold for another session's unfinished changes, a build lock, an open workout (Workouts on iPhone) | 1 deploy |
| Installed | The factory queues any deploy the train could not, applies new migrations and deploys the server if it changed, [before those apps can deploy](#the-server-goes-first), ships the [daily bank pull](#the-daily-bank-pull) if it changed, waits for the deploys of the shipment's apps, installs Workouts on the iPhone once no workout is open, restarts or rebuilds running apps, [restarts the daemon](#daemon-restarts) if its code changed and resolves the item | A paused factory or under 20 GB free, which keeps its deploys pending; a failed migration, server deploy, bank pull deploy or app deploy, which sends it back to Waiting | |

The details have their own homes:

- [Which session an item gets](../../feedback_service/README.md#new-items-join-a-session-at-work)
- [Flaky tests the train finds become feedback](../../feedback_service/README.md#the-release-train), except failures an [overloaded Mac](RULES.md#an-overloaded-mac) may have caused
- [Design first](WORKFLOWS.md#pick-a-design-before-anything-is-built)
- [What the train checks and sends back](../../feedback_service/README.md#the-release-train)
- [Which tests it runs, and the whole suites owed after landing](../../feedback_service/README.md#which-tests-the-train-runs)
- [When a deploy is held](RULES.md#when-a-deploy-is-held) and [which goes next](RULES.md#which-deploy-goes-next)
- [Limits of the factory](RULES.md#what-the-factory-runs)

An app that only takes a changed shared package is not deployed: it gets the
change with its next deploy.

### The server goes first

Before a train lands a new migration or a change to what the home server runs,
it notes what is owed, in `.feedback_copies/.release_train/owed_server_steps`,
with the apps that depend on it. The daemon begins no deploy of those apps while
a step is owed, so the deploys the train queues wait in the deploy queue. The
finisher runs the migrations and then the server deploy, and each step is struck
off once it succeeds. All of it is on disk, so a restarted finisher or daemon
goes on from there, and steps are safe to run again. A change that owes nothing
waits only if its app already depends on an owed step.

### The daily bank pull

The home server pulls bank transactions every day at 06:00 with Finances code of
its own copy. A change to Finances, `ethan_sync`, `ethan_ui` or `ethan_utils`
therefore also owes a run of `Flutter/finances/scheduled_bank_pull/deploy.sh`,
unless it only touches tests, docs or other files the job does not use. It is
recorded, timed and tried again like the steps above, and runs after them, but
no app waits for it. When it fails, the item goes back with what failed. The
image is built by the next pull, so a build that fails shows only then, in the
server's journal.

### Where a shipped item says it is

**Feedback** shows an item the factory has as one line with a bar in the list,
and on the item as the same line and bar in **How it went**, whose time strip
counts the wait for the train and the ride. An item sent back shows its steps:
handed to the factory, release train checks, install, resolved. The check under way, the checks passed and **Release train**
come from the Mac's train; the platforms installed or building from its deploy
queue and history. An item sent back says what failed until a session takes it.
While the Mac does not answer, only what the feedback service knows is said.

The install time is a range: the 10th to the 90th percentile of the last 20
deploys of the app and platform that built and installed, for this item's
deploys and every one queued ahead of them. The stages a running deploy has
finished narrow it. It is left out with under 5 such deploys, or while the
deploy is held for another session, which is named instead; a deploy past the
90th percentile is **taking longer than usual**.

## Daemon restarts

The daemon is compiled from the checkout's source into a program named
`workbench_daemon`, so landed code reaches it only when it starts again. When what landed is a Dart file the daemon imports, shared
packages included, or a manifest of those packages, the factory asks for
[restart after queue](../../README.md#ubiquitous-language). Docs, tests, screens
and native files do not restart it.

Before it exits, the daemon compiles its code as it now is, uncommitted edits
included. Code that does not compile keeps the old daemon running: the restart
is dropped, `daemon.stdout.log` says why, and the next such landing asks again.
A refusal known by the time the item resolves is said in its resolution.

The daemon tells the home server that it restarts, so that a request made there
meanwhile is refused as **restarting** and not as a Mac that is away.

Work finished on main outside a feedback session joins at the release train,
[handed over](WORKFLOWS.md#hand-over-work-done-on-main) as an item already
built. While uncommitted files hold the train, **Needs you** says
[which and whose](RULES.md#when-uncommitted-files-hold-the-train).

## A hung deploy step

A step that is not a build, such as finding the iPhone or installing on it,
has a time limit: four times the longest it has taken in the deploy ledger, and
at least 2 minutes, not counting time the Mac was asleep. Over it, the deploy
fails, naming the step and how long it ran, and the queue goes on. The limits
are `DeployStepLimit` in `deploy.rb`.

## Work you start in Claude

A session you open yourself works on main, not in a copy. There is no release
train: you say when to commit and deploy, and its deploy joins the same deploy
queue, held while another unfinished session has changes in what it builds.

## What the factory knows about time

An ETA or a holdup can only rest on what is recorded.

| Stage | Recorded | Not recorded |
| --- | --- | --- |
| Waiting for a session | When the item was sent and when work on it began, and its turn in the queue; [when it should be resolved](RULES.md#resolved-by) counts the bays and everything ahead of it, and [what its change calls for](RULES.md#what-a-change-is-charged-for) once its copy holds one | Which limit it waited on |
| Session | Its plan with a time for each finished step, its activity (reading, changing, testing, running, shipping, waiting) and when each began, its current action and when that began, which Claude session it was; [work record](RULES.md#the-work-record) shown as [How it went](RULES.md#how-it-went) | A plan for a session that writes none |
| Test runs | Which session holds each test slot or waits for one. For runs through the timing script, Node ones included: what each waited for a slot and ran, what each file took, which session and items it was, and each failing test's error and stack, for 7 days; [what is kept](RULES.md#what-a-test-run-records), [Slow checks](RULES.md#what-slow-checks-lists) | Other test runs, such as the release train's Node checks |
| Release train | Who is queued and what they need checked, what the running train checks and how far each test file is, what each step and whole train took, which items each train carried, which deploys it queued and which the factory queued for it later ([how long a train takes](RULES.md#how-long-a-train-takes)), and [what each failed check said](../../feedback_service/README.md#the-release-train), in `.feedback_copies/.release_train/` | Which of a train's items a step was for |
| Deploy | Each stage of each deploy, and what it [waited on in the queue](RULES.md#which-deploy-goes-next); [time left](RULES.md#time-left) is the median of past runs | |
| Installed | What each migration, server deploy and bank pull deploy the factory ran took, in `.feedback_copies/.release_train/server_steps.jsonl` | Refreshing running apps and restarting the daemon |

**Factory** follows each change from sent to resolved: one line of stations, each
change hanging under the step it is at, the
[steps stopping changes](RULES.md#where-changes-are-stopped) named under the headline,
when each change [should be resolved](RULES.md#resolved-by) and what each
[session bay and the release train](RULES.md#session-bays) did. Pressing a change opens
its item's page. **Agents** shows sessions, **Feedback** one item at a time and
**Deploys** the deploy queue.

**Dashboard**, **Factory** adds these up by day:
[where the minutes to installed go](RULES.md#dashboard-figures), tests by app and
deploys that worked and failed. The split is kept for a year, past the 7 days the
test runs it is made from are.

Items worked as one share one card, named with each of them.

| Step | What stands there |
| --- | --- |
| Design | A design-first session drawing designs, whatever it runs meanwhile, and designs waiting for your pick |
| Implement | A session at work with no test run, and one that asked you something or stopped |
| Wait to test | Its run through the timing script waits for a test slot |
| Test | A run of it holds a slot, or its build waits for your answer |
| Wait for train | Shipped, and no train has taken it |
| Board train | The running train is stacking it on main, before any check |
| Ride train | The running train is checking it |
| Land on main | Every check passed, and the train is moving main |
| Deploy + install | One card per app: what landed, with its deploys in the queue or not yet queued |
| Resolve | Landed with no deploy of its app left: running apps are refreshed and it is resolved |

Waiting for a session is not a step: **In line** lists it under the line, after
**Your sessions**, which are the ones you opened yourself in Claude and hold no
bay. A change that waits for you stands at the step it waits in, outlined in
pink. Under the line are the session bays in use, any [held while the factory
ships](RULES.md#bays-held-while-the-factory-ships), test slots taken (your own
sessions' included), what the train carries and the deploy queue.
