# Decisions

## Agent work

- **Seeing agents work is a core requirement, not an extra.** The owner asked for it on December 29, 2026, after asking that Workbench track agents' unfinished work. A change that lets agents do more must also show what they do. [What it must answer](PRODUCT.md#see-your-agents-work)
- **Situations that really came up decide what is shown, not a list of facts about sessions.** The owner asked for this. Each came from the owner's own use, and what Workbench cannot do in one is recorded as a gap.
- **Agents has its own tab, and lists only what Feedback does not.** A feedback session's plan, proof, changes and questions are on its item, so listing it again told you nothing new. What is left is what no item shows: sessions you started yourself, and anything that can end up in your next deploy or commit. Questions are still answered in one place, Feedback.
- **The hook that records changes is tried, not just looked up.** Every 10 minutes at most, Workbench runs it once in an empty folder. A hook that is registered but broken would otherwise look like nobody working.
- **A deploy names the sessions behind what is new in it, not only those with uncommitted work.** Shipping commits first, so uncommitted files alone would leave out the very change that shipped.
- **How far a session is comes from its own plan and what its commands proved.** No percentage and no estimate, for the reason feedback sessions have none.
- **Feedback keeps its work record after it is resolved**, and shows it with the diary as one card, **How it went**. The owner found two tall cards held more than was useful. The owner asked for this, because feedback sessions are too slow and token-heavy, and improving them starts from seeing what they did.
- **A session's cost is shown as tokens by kind, not as money.** Prices change and differ by model, so a figure in money would be a guess that goes stale.
- **A wait is shown only while its session keeps asking.** If its command stops, the wait leaves the list within 45 seconds, so the list never promises a deploy nobody will make.
- **Waiting for others fails when changes are not recorded.** `workbench agents --wait` stops with an error, because "nobody is working" would be a guess.

## Attention

- **One Deploys screen holds ongoing, waiting and past deploys, the same on the Mac and the phone.** The phone had separate Queue and History tabs and the Mac had a queue panel beside the project list. The owner merged them, and the project list became **Actions**.
- **Deploys are part of Factory, not a tab of their own.** Deploying is the pipeline's last stage, so the owner had the Deploys tab removed. The Deploys screen keeps its queue, history, verdicts and buttons, and opens from Factory, whose tab count took over its count.
- **Health is on the Dashboard tab, and nothing shows in both.** The Factory tab keeps the work under way; the machine tiles, bay and train lanes and failure warnings moved, so there is one place to see whether everything runs smoothly. A failed deploy is a Dashboard alert and no longer counts on the Factory tab. [The Dashboard](SCREENS.md#dashboard)
- **The session bays have a screen of their own, with time running down.** On the Dashboard the chart scrolled sideways through one day, which was hard to get around in. The owner chose upright lanes with a time rail and quick ranges, opened from the Dashboard instead of on it. The threads from session to train to install were dropped with it; an install's page tells its route. [Session bays](SCREENS.md#session-bays)
- **A campaign recommends, and you decide what is built.** Campaigns used to choose, build and judge changes themselves, and a switch had the factory improve itself when idle. The owner did not understand them and got little use out of them, and asked for feedback on a schedule whose lists hold only what is recommended. [Campaigns](RULES.md#campaigns)
- **Each win opens a full design doc.** The owner asked for code and UML diagrams that make the benefit, the intention and the domain clear, over a line of why.
- **Any alert can be dismissed, not only failures.** The owner chose this over failures only, so that one dealt with stops asking for attention. A dismissal is of one happening, shared by Mac and phone, and stays restorable rather than being deleted. [Dismissing an alert](RULES.md#dismissing-an-alert)
- **Past deploys answer whether the recent ones succeeded.** So they lead with a verdict on a batch rather than a list of jobs.
- **Backups leads with ongoing problems, then the last round, then what each table holds.** Those are the three things the owner wants from it.
- **Backups is a view of the project list, between Deploy and Run.** The owner asked for it to move from the bottom bar to the selector and to match the other views there.
- **A project row turns red only for a backup more than 40 hours old.** Backups are nightly, so a 24-hour limit turned healthy rows red each morning until the next copy. Showing the backup age on every row was tried first. Healthy backups now stay silent.
- **The project list is always alphabetical.** An app keeps its place whatever its state.
- **What you answer waits for a bay.** It used to go on at once, which could put more than 3 sessions at work. The owner: "let's stop doing that. it should have to wait for abay". They said it of questions; the rule for reviews was the same one and stays so. The bays held while the factory ships are kept from it too, as it waits like other work.
- **One model of the session bays.** The starter, the queue, Factory and the Dashboard each worked out who holds a bay, and disagreed about a session waiting for an answer. The owner: "the feedback is the DDD is wrong and we need bays to be a unified model which these various features utilize". The service decides, as it has every item and works while the Mac sleeps.
- **A session at a permission prompt gives up its bay, and goes on without waiting for one.** It asks you something like any other, and a prompt left overnight would cost a bay. Allowing it happens in the session, where nothing can hold it back.
- **A question about feedback waits for its answer, not for its session.** It is kept with the item, so a day, a restart or an ended session does not drop it. Questions of other sessions still go with the session: nothing could carry on from the answer.
- **Questions and feedback share one tab.** The owner chose this over a separate Questions tab.
- **Feedback puts questions before work in hand.** A question blocks a session and work in hand needs nothing.
- **Design first is a choice for each piece of feedback.** Other feedback still ships without asking. Your own follow-up can waive the designs; a session cannot, since it has to quote words only you can send.
- **Picking a design approves shipping it.** Every finished build used to ask whether it was ready to ship. One that was exactly as designed waited about 2 hours over two such questions, and the answers changed nothing. Never asking at all was turned down: a build that cannot be as drawn still asks, about that alone. What differs in small ways is listed once it has shipped, and a follow-up reopens the item.
- **A written answer to the designs is a pick only if it settles the design.** The session judges that, and has to quote the words that settle it, so that "show me others" cannot ship by mistake.
- **New feedback joins a session at work only for something it can name.** Claude reads the item and what each session is doing. A shared screen, file or problem joins it, the same app alone does not, and a doubtful overlap asks the owner, who has 2 minutes before it gets its own session. Nothing waits for more items to arrive. Two sessions on one screen would change the same lines. A session given unrelated work because it was nearly done confused the owner more than the extra session costs. The price is more sessions, an occasional question, and that a session that fails leaves all its unfinished items open.
- **An item can be edited only until a session starts.** After that the session has read the old words, and a follow-up is how it hears of new ones. Agents may edit your items too, when you ask: filing a copy and dropping the original lost its place in line and its blocks.
- **An agent's follow-up is never your word.** It is marked as an agent's, and cannot approve or answer anything.
- **A follow-up reopens a resolved item.** It stays with its history instead of becoming a new item.
- **Nothing waiting for you holds up other feedback.** An unapproved build used to, because it sat in the working copy. Each feedback session now has its own copy of the code. This is the one exception to working straight on `main`.
- **The feedback service decides an item's status.** The Mac, the iPhone and the queue used to work it out separately and could disagree.
- **The question holding up the most work comes first.** Work is counted in steps left on the session's checklist ([how](RULES.md#what-needs-you-lists)).
- **Cloud sessions stay out of Needs you.** Listing them would need a service on the public internet that sees every question, would still miss some, and an answer from it would not count as the owner's. Claude's own project Overview lists the threads that wait.

## Deploying

- **One deploy at a time, in order.** The queue replaced overlapping requests. Debug runs may still overlap a deploy of something else.
- **Builds of the same project and platform wait for each other.** They write to the same folder, and overlapping builds crashed debug runs.
- **The first deploy to a platform is by hand.** Deploy N changed covers only apps already deployed there. The owner chose to keep it that way.
- **The app has no force button.** The owner has not needed one. The command line and Claude can force a deploy.
- **A failed deploy does not pause the queue.** The rest carry on. A broken shared package can therefore fail several apps in a row, which the owner accepts.
- **Retrying a failed install does not rebuild.** The build is already there.
- **An install goes over the existing app.** Removing it first deletes the app's data on the phone and resets its Health access.
- **An unchanged app is not redeployed unless forced.** A shared package is followed only as far as the app's code reaches, so one edit there does not mark every app Changed.
- **A slow step is never reported as nearly done.** Install alone can take over a minute, so past the usual time the app says it is taking longer.

## Ownership

- **A background daemon owns deploys and debug runs.** The Mac app, iPhone, command line and Claude all reach the same queue, and closing one leaves the work running.
- **One shared password replaced pairing.** It is suited to one person. The phone app is built with it, since it held a copy anyway while asking for it to be typed. Changing it means installing the phone app again.
- **Only a session can allow its own request.** Any session on the Mac could read the feedback service's password, so allowing from Workbench would let a session approve itself. Refusing is safe from anywhere. So text typed under a permission prompt refuses it whatever it says, and the field reads **Turn it down and say what to do instead**.
- **A permission request is always listed, and shown whole.** A shortened one could hide the part to refuse.
- **The Mac is reached through the home server, by a connection the Mac opens.** The phone once could not connect because Tailscale was off on the MacBook, and nothing said so. The owner wanted everything to come through the home server. So the phone knows no address of the Mac, and says which part is missing when one is.
- **The daemon listens on the Mac only.** Until January 2027 its port was open to the home network and Tailscale, for the phone. Anyone there with the password could deploy, read uncommitted changes, commit and push, over plain HTTP. With the phone going through the home server, nothing outside the Mac needs the port. The Mac app, command line and Claude's tools are on the Mac.
- **A command reaches the Mac now or fails now.** None is kept to run later. One whose connection drops midway is reported as unknown, since repeating it could do it twice.
- **The home server needs both passwords to command the Mac.** Every synced app contains the feedback password. The daemon still checks its own on every request.
- **A lost link to the home server is a red alert after 5 minutes.** It counts on the Dashboard tab, because last time nobody noticed.
- **A version difference is named only when it is known.** A new Dashboard figure once crashed an older iPhone app. The owner wanted the error to say that it is version skew. Each program states its version with every answer, so Workbench never guesses.
- **Feedback bypasses the Mac.** It is read from the home server so that it works while the Mac sleeps.
- **The Mac leaves its status on the home server.** Projects, the queue, debug runs, agents, plans, backups, slow checks, repos, the release train and the factory's state are kept there as last known, so that the phone reads them with the Mac asleep. Run logs, diffs and file contents are not. Nothing is written only to say that the Mac is still there.
- **Status is synced, and live work is relayed.** Status is small, useful when old, and wanted while the Mac sleeps, so the phone keeps a copy. Commands, live logs, diffs, Line age and machine vitals mean nothing without a Mac that is awake, or are too large or private to keep on the server, so they are asked of it each time. The phone reads no status from both: two sources could disagree about the same deploy. What a command did therefore shows once it has synced, usually within a second or two.
- **Old status says so once.** One line under the title gives the time and the reason, and everything that ran is worded in the past. A label on every row would repeat it.

## Source

- **Commit all drafts, you approve.** Messages for every repo appear in one dialog, then Workbench pushes where there is a remote. Each can show the changes behind it, so approving does not mean trusting the draft. They start folded to keep the messages easy to scan.
- **Commit and Line age work from the phone.** The owner wants both there. The repos stay on the Mac, which does the work, so it must be awake.
- **You commit what you reviewed.** If the repo changed after its changes were shown, Workbench refuses and shows the new ones. On a phone, minutes can pass between the two, and other sessions edit the same repos.
- **The phone never guesses how a commit went.** Only the Mac's word counts as success, and asking again cannot commit twice.
- **Commit screens close themselves.** Submit, watch the progress, and it is gone when done.
- **Line age counts your own code, in every language, by what it is for.** Each repo names its domains and their paths, so the count and the color cannot disagree.
- **A commit takes everything in the repo.** The owner does not want leftover work sitting uncommitted, so another session's unfinished changes go in too. Review the diff first. When a session is still working, or waits for an answer, the commit screens name it. They warn and do not block.
- **A session's deploy waits for other sessions. Yours does not.** Sessions used to be told to wait and some did not, so half-finished work reached the iPhone. Now the queue holds the deploy, whoever forgets. You may want to try half-done work, so your own deploys go right away.
- **Asking to deploy counts as done.** A session that waits for its deploy is still working by every other sign. Counting its changes as unfinished would leave two such sessions waiting for each other.
- **A session is finished when its turn ends without a question.** Nothing better is known: it may still be told to go on.
- **Credentials are blanked out before a diff goes to the language model.** They are recognized by shape: known token formats, private keys, passwords in URLs, and values assigned to names like `secret` or `password`. One that looks like ordinary text would still be sent.

## Layout

- **Change the arrangement before removing information.** A narrow list becomes cards before it loses words.
- **Group actions by verb.** Source, deploy and debug run are columns, so the same target lines up down the list.
