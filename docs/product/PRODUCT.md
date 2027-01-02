# Workbench product guide

> "Did my recent deploys succeed, does any app need me, and what are my agents doing?"

Workbench runs one person's app fleet, and shows the agents that work on it, from a Mac or an iPhone. It puts new versions on devices, runs apps for debugging, commits and measures their source, watches their backups, and carries feedback to Claude Code and questions back.

It should let you:

- start work on many apps and walk away
- get one verdict when you return, with the reason and the next action beside any failure
- see a problem that needs you without looking for it, and nothing red when there is none
- see what every agent is doing to your apps, how far its work has got, and whether it needs you
- do the same things from the phone

It is a personal tool on a trusted network. It does not manage users, teams or app store releases.

## See your agents work

Most changes to the fleet are made by Claude Code sessions, several at once in the same repos. Seeing that work is a core requirement, equal to deploying. It is shaped by the situations below. Something new about agents belongs in Workbench when it helps with one of them, or with a new one that has really come up.

### Ship while another agent is still changing the same app

You tell a session "ship it". A deploy builds what is in the folder, so another session's half-done work would go out too.

- Workbench holds any deploy a session asks for while another unfinished session has uncommitted changes in the app or a shared package it uses. It begins by itself once they are done, even if the session that asked has ended. You do not coordinate them. [When it is held](RULES.md#when-a-deploy-is-held)
- **Deploys** lists it under **Held**, with who asked and whom it waits for. **Deploy anyway** starts it. A deploy you start yourself is never held.
- You see the same thing: **Claude working** on the app's row, and the session's name and files in **Agents**. A feedback session works in its own copy, so it holds nothing up and is left to **Feedback**.
- The session that waits is listed in **Agents** under **Waiting to ship**, with the app and whom it waits for. If that one needs your answer, it says so, since only you can end that wait.

### Commit everything when some of it is not done

You press **Commit all** at the end of the day. Commit and Commit all name each unfinished session whose files would go in, and you decide. They do not block.

### Come back after leaving several agents to work

You want to know who is stuck on you, who is still going, and who is done, without opening each session.

- For work that began as feedback, **Feedback** answers it: its item shows where it stands, the plan and what is installed.
- For any other session, **Agents** answers it at the top, on the Mac and the phone. **Answer** takes you to the question.
- When the release train waits on uncommitted files, **Needs you** names them and who wrote them, and hands them over to the train at one press. A session that finished work on main hands it over itself. [How](WORKFLOWS.md#hand-over-work-done-on-main)
- Feedback given to a session already at work names the item that session is on, links to it and says why it went there. When that is unsure, **Needs you** asks which session takes it.
- An item that cannot be done before others is **blocked** on each of them, with why. A session records that, or you do with **Block on another**, once per item. Work filed through Claude in steps can have each step blocked on the one before from the start. It gets a session by itself once all of them are resolved, and **Unblock** lets it stop waiting for one or for all.
- When one item's work moves into another's, the two are listed as **One piece of work**, with one page, one plan and one Factory card. Each step of the plan is marked with the item it serves. **Split them** gives the second its own session again. [How](SCREENS.md#one-piece-of-work)
- A session that handed you designs or a build to review goes on once you have answered and [a bay is free](RULES.md#what-the-factory-runs). It leaves Claude Code's list only when another session took over. Its conversation is kept.
- A finished session does not keep holding the Mac's memory. After 10 quiet minutes it is stopped: one that is done, or whose items are all resolved. Its conversation is kept, and an answer still continues it.
- Each session in **Agents** shows how far it is: the step of its plan it is on, how its last tests went, and what it committed and installed. [What each is based on](RULES.md#how-far-a-session-is)
- Missing: a session that writes no plan where Workbench can see it shows only the last thing it did. What a session said along the way is shown for feedback only.

### See where an agent is taking the code

An agent is halfway through something and you want to know whether it is building it the way you mean: which files, which folders, under which names.

- A session in **Agents** opens its changes so far by repo and folder, and each file's diff. A feedback session's are on its item in **Feedback**, read from its own copy of the code, so you see them before they reach main. A diff opened after its changes were committed says nothing is left uncommitted. [What Agents shows](SCREENS.md#agents)
- You steer from the same place, with a follow-up.
- Missing: a file a command deleted in a session without a copy of its own.

### Something on your device broke, and an agent may have caused it

An app stops opening on your phone or watch while three sessions are at work. You want to know which one installed it, and what changed.

- In **Deploys**, each app in a batch says what was new in it, a bullet for each change: its commit's subject, or while nothing was committed, its feedback item's title or else the session's name. One that went out with uncommitted edits behind it has an orange tag.
- Open the deploy to see who asked for it and how many files each session changed. Its log lists the files.
- Deploys from before December 30, 2026 do not say. [How it is told](RULES.md#whose-changes-a-deploy-held)

### A build is not moving

Another session may be building the same app. The waiting build's log names the one it waits for, and `workbench builds` lists them all, by session title.

### An agent is going the wrong way

You answer, refuse or follow up from **Feedback**, on the phone too. **Stop** works for sessions that Workbench started on feedback, and **Resume** on stopped feedback has it go on.

- **Session** in an item's heading opens its Claude Code session: in the Claude app on the phone, in Claude on the Mac. It is there for sessions started on feedback that reported with Remote Control on, also once resolved; items worked before December 31, 2026 have none.
- An item that has not started has **Edit**, whoever filed it. What it said before stays readable. [How](WORKFLOWS.md#edit-before-it-starts)
- A follow-up nothing has read yet has **Unsend**, which also takes back what sending it did, such as reopening a resolved item.
- A follow-up says what the session is doing before it gets to read it. **Stop and send**, or **Interrupt now** once sent, cuts that off so it reads at once. [How](WORKFLOWS.md#interrupt-for-a-follow-up)

- Missing: any other session has to be stopped in Claude.

### You added something while it worked, and want to know it was taken in

You send follow-ups as you think of them. Later you look at what was built and cannot tell whether your words came before or after it.

- **How it went**, on the item, pins your messages by number on one bar of the item's time, where you sent them. A hollow number is one no session has yet, and the line above the bar says so, such as **4 is still waiting**. Press a number for when it was sent and picked up. [How to read it](RULES.md#how-it-went)
- The conversation numbers your messages the same way and says when each was picked up.
- Missing: a message read before this was kept has no time, and feedback is the only work with this record.

### A piece of feedback took too long, or cost too much

A small fix took half an hour, or used far more tokens than it should have. You want to see where the time went, so that the feedback agent can be made faster and cheaper.

- **How it went** answers it in one card, during the work and after. The line on top totals the work, each wait that took time (for you, for a session, for the release train) and the tokens. The bar shows when each happened, across every session. [What it holds](RULES.md#how-it-went)
- Best use: read the top line first. Much **waiting for you** means answer reviews and questions sooner, or ask for less review. Much **waiting for a session** means more bays or making it urgent. Much **waiting for the train** or **on the train** means look at **Release train** and **Slow checks**. Much work is the session itself: press the longest stretches for what Claude said then.
- Missing: no price in money. The time of each plan step and of each session is not shown once they are over.
- **Agents** > **Slow checks**, also linked from the **Dashboard**, ranks what makes checks slow: test files over 15 s, and whole suites run side by side. **Fix this** asks Claude to make one faster. [What it lists](RULES.md#what-slow-checks-lists)
- Missing: tests run without the timing script are not counted, nor are Node tests.

### A fix broke something later, or took the code somewhere new

An item was resolved days ago. You want to read what the agent put on main, under which names, without hunting for its commits.

- Its heading keeps **Changes**: the combined diff of its commits, as a tree of files by repo, on the Mac and the phone, with its commits to open on GitHub and how each repo stands. While it is still being worked on, its row and heading already say how big the change is. [What it shows](SCREENS.md#feedback)
- Missing: it does not say why each part changed, and work committed outside a feedback session is not kept.

### A plan is spread over several sessions

**Agents**, then **Plans**, shows each assignment of a recorded plan: who has it, what it waits for, the tests reported and verified, and what each linked deploy installed. A coordinating session records this with `workbench plans`. Nothing is taken from a session's silence. [Following a plan](WORKFLOWS.md#follow-a-plan)

### It is with the factory and you want to know what it waits for

You shipped, or a session did, and the item is not resolved yet.

- **How it went** moves up under your message and shows the change live: waiting for the next train, on it with the check under way and the time left, or installing. **Release train** opens the whole train. The same time counts on the bar as **Waiting for the train** or **On the train**.
- Missing: once a change has landed, the bar says **With the factory** for the whole stretch, since when its train left is not kept.

### What holds in all of them

Every part of Workbench that shows agent work keeps to this:

- **It shows evidence, not guesses.** State comes from what a session did: files, tests, commits, installs. What cannot be known is said to be unknown.
- **What needs you comes first.** Work going well stays quiet, and a finished session leaves nothing to clear.
- **It names the session**, so you can tell which one to go to.
- **You and the agents read the same facts.** What a screen shows about a session, another session can ask for, so that they can wait for each other.
- **It works from the phone.**

[Everything still missing](BACKLOG.md#seeing-agent-work)

## Follow one decision

You changed a shared package and several apps now differ from what is installed.

1. On **Actions**, each affected cell reads **Changed**. The header says how many, such as `Deploy 5 changed`. An app that has never been deployed is not in that count ([what counts as changed](RULES.md#is-an-app-changed)).
2. Press it. Deploys run one at a time and the rest wait in order ([deploy a changed fleet](WORKFLOWS.md#deploy-a-changed-fleet)).
3. Leave. Closing the app does not stop the queue while the daemon owns it.
4. Come back to the **Dashboard**; each failure is an alert and its tab counts it. **Deploys ›** says `2 of 14 deploys failed`, names both, and gives one line of reason for each ([one verdict per batch](RULES.md#one-verdict-per-batch)).
5. One reads **Install failed**, with the install's own error. Press **Install again**, which skips the build ([recover a failed deploy](WORKFLOWS.md#recover-a-failed-deploy)). An iPhone that is away from home is not a failure: it reads **Away**.
6. The retry counts in the same batch if it starts within 10 minutes of the last deploy finishing. The verdict then drops to one failure.

## Light on the Mac while you watch

Workbench can fill a large screen all day without keeping the GPU busy. Work in progress shows as a still mark or a bar that moves only when there is more to report, a log that follows its end shows no scrollbar until you scroll, and tabs you are not on animate nothing. The check for changed source, every 30 seconds, reads and hashes only what has been written since the last one.

## Housekeeping on the Mac

Once a day, and when it starts, the daemon deletes the Xcode simulator runtimes nothing runs on. [Which ones it keeps](RULES.md#unused-simulator-runtimes)

## Jump the line

Mark feedback **Urgent** when you send it, or **Make urgent** on it later, and
it starts at once, stopping the session least far along if every bay is held,
and ships on a release train of its own. The stopped one goes on where it was.

## Feedback ships in batches

Sessions that finish while others wait ship together: checked once, deployed once. [What ships together](RULES.md#what-ships-together)

The list groups items by the Factory stage they are in, and an item's page names it in a chip, so a shipped item reads **Merging** and then **Deploying** until it resolves. **Your review** and **Stopped** are filled-in chips on the row too, since only you move those on.

## Build your apps faster

The factory is the point of the rest: an idea that comes to you while using an app should be in your hands again soon, with many of them under way at once. To shorten that loop you watch where work piles up, what is taking longer than usual and what waits for you, and then fix the factory itself, as **Slow checks** does for tests.

[How work moves from a message to an installed app](PIPELINE.md), where it can queue and what is known about its time.

## Watch and stop the software factory

The **Factory** tab, on the Mac and the phone, is the [pipeline](PIPELINE.md) as a line of steps: which step each change is at, how many session bays are held, which step is holding work up, and when each should be resolved. The **Dashboard** tab says what is not running smoothly, which way things are heading, what each session bay and the release train did over any stretch of time and what the Mac has left.

Closing **Intake** starts nothing new and lets work finish. **Emergency stop** (**Stop all** on the phone), beside it in the top bar, ends everything but interactive sessions and Workbench itself. **Processes** lists who holds the Mac's processor and memory, with a **Stop** for each owner. In a terminal, `scripts/factory status --disk` also says what takes the disk, and `scripts/factory stop --all` turns Workbench off too; both work while the daemon is down. [Limits and owners](RULES.md#what-the-factory-runs)

## Find a decision

- What can it do, and where? [Features](FEATURES.md)
- How does work get from an idea to my devices? [Pipeline](PIPELINE.md)
- What does a word mean, and what is always true? [Domain](DOMAIN.md)
- What happens when I press this, cancel it, or it fails? [Workflows](WORKFLOWS.md)
- Where does this number, color or status come from? [Rules](RULES.md)
- What does each screen show? [Screens](SCREENS.md)
- Why does it work this way? [Decisions](DECISIONS.md)
- What is still open or odd? [Backlog](BACKLOG.md)
