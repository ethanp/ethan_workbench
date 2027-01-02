# Workflows

## Deploy one app

Press a DEPLOY cell (on the phone, a cell under **Deploy**). There is no confirmation. What happens depends on what is already going on:

| State of that app and platform | Result |
| --- | --- |
| Nothing deploying | Starts. The phone opens its log. The Mac stays on the list, where the cell shows progress |
| Another app deploying | Joins the queue ahead of waiting fleet deploys ([order](RULES.md#which-deploy-goes-next)) |
| Already deploying | Opens the ongoing deploy's log |
| Already waiting in a fleet deploy | Moves ahead in the queue, as the same job |
| Already waiting | Refused: a deploy is already queued |
| Held for unfinished sessions | Starts without waiting for them |
| Current | Runs the change check, then ends as **No change** without installing |

The steps are Ensure app has changed, Resolve dependencies, Build app, Install, Save deploy hash. A forced deploy leaves out the first. The app offers no force button, so use the command line or Claude. Retrying a forced deploy keeps the force.

An iPhone install that fails is tried again after 3 seconds. If that also fails, the app is cleaned, rebuilt and installed again, with one more retry, before the deploy fails. The iPhone is looked for after the build, not before. With none on the home network or a cable, nothing is installed and the job ends as **Not on iPhone**, which is a success. Its screen offers **Install on iPhone**, which installs that build without rebuilding once the phone is home. The same applies when the phone leaves while an install is failing. The job notes that a retry was needed and keeps the first error.

A Mac deploy replaces the app in Applications. It does not quit or reopen a copy that is running. The open copy keeps its file choosers and its synced database until you quit it: the bundle it runs from stays in Applications, hidden, and a later install removes it. The Workbench daemon keeps running through an install of Workbench too: it reads the deploy history with its own copy of the database libraries, taken from the installed app when it starts.

## Try a task as a user

`workbench journeys run <id>` has a fresh agent try one [journey](../../journeys/README.md)
on the real screens over sample data, and records whether it got it right, its
actions, the app's time and its tokens. A right run records its path, which
`workbench journeys replay` repeats with no model, before and after a change.
`journeys review` has a fresh reviewer judge the screens at three sizes, and
`journeys resources` holds the sample-world figures to their limits. Nothing in
it reaches the daemon, the feedback service or your window.

## Follow a plan

1. A coordinating session registers a plan: `workbench plans apply <event.json>`.
2. It records each assignment as started, blocked, submitted, accepted or reopened, and links deploys to accepted work. The event fields are in [the iteration plan](DEPLOY_ITERATION.md#register-this-workflow).
3. In **Agents**, press **Plans** and open one. An assignment reads **Ready** once everything before it is accepted, and **Waiting for** those until then.
4. Press an assignment for its evidence, and a deploy in it for the job.

A repeated event changes nothing. An event made against an old revision of the plan is refused.

## Deploy a changed fleet

1. Press **Deploy N changed** (on the phone, **Deploy all N changed**). Each Changed target is requested in list order.
2. The first one starts. The phone opens its log; the Mac stays on the list.
3. In **Deploys**, reorder or remove waiting deploys at any time. The ongoing one can only be cancelled.
4. One failure does not stop the rest.

Targets already deploying or waiting are passed over. If the Mac refuses a request for another reason, the remaining targets are not requested. Press the button again to pick up what is still Changed. Never-deployed targets are skipped, so deploy those once from their own cells.

## Cancel a deploy

Cancelling stops the build and its child processes, and starts the next waiting deploy. The log and the Deploys screen both call it cancelled, and it does not count as a failure. The app keeps the Changed or Current status it had.

## Recover a failed deploy

| It failed at | Offered | Does |
| --- | --- | --- |
| Install | Retry, or **Install again** in Deploys | Installs the build already on disk |
| Install | Full retry | Starts over |
| Anything earlier | Retry, or **Deploy again** in Deploys | Starts over |

Use Full retry if you edited the source since the failure. Installing again installs the older build, and the app then still reads Changed.

On the Mac, the new app is copied beside the installed one and swapped in only when the copy is complete. If the copy fails, the installed app is untouched.

Once a newer deploy of that app and platform exists, the Deploys screen replaces the button with **Deployed again since**, and pressing the failure then opens that newer deploy.

Until a later deploy of it succeeds, the app's cell on Actions › Deploy reads **Failed** in red. A cancelled deploy leaves it so.

## Look back through past deploys

Press an app's name on Actions › Deploy for that app's deploys alone, with what each install changed. The queue is not shown there.

Scroll down. Older deploys load by themselves until the first one recorded. If they cannot be loaded, the end of the list says so, and **Try again** is the only thing that asks again. New deploys keep appearing at the top meanwhile.

## Restart Workbench or the daemon

A running deploy and any debug runs continue without the daemon. When it returns:

| Before | After |
| --- | --- |
| Deploy still running | Its log resumes |
| Deploy ended meanwhile | Recorded by how it ended, or as failed if that is unknown |
| Deploy accepted but not started | Failed |
| Deploys waiting | Still waiting, in order |
| App up in a debug run | Reattached. If that does not work, only Stop and Rebuild do |

**Restart after queue** makes the daemon restart once no deploy is ongoing or up next and no debug run is still starting. Either one added meanwhile postpones it. A debug run whose app is up does not, since it can be reattached.

If the daemon is not running, the Mac app does its job itself for as long as it is open.

## Debug an app

1. Press a DEBUG RUN cell. Pressing an active one shows it again.
2. Edit code, then apply it with the lightest step that covers the edit.
3. Stop from the row or the panel.

| Step | App state | Use for |
| --- | --- | --- |
| Reload | Kept | Screens and method bodies |
| Restart | Reset | Startup code and global state |
| Rebuild | App relaunched | Native code, packages, configuration, or a run that cannot reload |

The run log normally holds warnings and errors. **info logs** adds the app's own information lines from then on and does not replay earlier ones. An exception colors the row's cell red and shows its widget, location and a copy button. Reload or Restart clears it.

The phone can start and control runs on the Mac, including on the Mac's own screen.

## Commit one repo

1. Press **Commit**. It opens on every change in the repo, including new files. In a shared repo this covers all its apps.
2. Write a message and press **Commit & push**, or **Commit** if there is no remote.
3. Progress shows in place. The screen closes when it is through.

| Problem | Result |
| --- | --- |
| Unresolved merge conflict | Refused, nothing committed |
| Nothing to commit | Refused |
| The repo changed after you opened it | Refused, nothing committed. The new changes appear and your message stays |
| Committed, but the push failed | Message locks and the button becomes **Push** |
| The phone loses the Mac on the way | The Mac carries on. The phone says it is still trying and asks again, which cannot commit twice |
| The phone still has no answer after 15 tries | It says it does not know. Uncommitted changes that remain show that it did not commit |

You cannot commit only some of a repo's files.

## Commit everything

1. Press **Commit all**. One dialog lists each changed repo with a tick, and drafting starts for all.
2. Press **Show changes** under a message to see its files, and a file to read its diff. Added lines keep a green + and removed ones a red -, and code in every common language is [colored by its syntax](RULES.md#how-code-is-colored). Edit a draft, ask for another, or untick a repo. The button waits until every ticked repo has a message.
3. Confirm. Repos commit and push side by side.
4. The dialog closes when every ticked repo is through. A failed repo stays with its error, ready to retry.

Clicking outside does not close the dialog. **Close** does, but work already started carries on.

Drafts come from the language model proxy on the home server. It receives file names, recent commit subjects and part of the diff. The contents of environment files, keys and certificates are held back, though their names are sent. Credentials in other files are blanked out when their shape gives them away; one that looks like ordinary text is still sent.

## Look into line age

Press a repo's **Line age**, or the header's for all repos. A stored chart shows at once and refreshes behind a progress bar. Leaving cancels the measurement and keeps the stored one. Leaving on the phone lets the Mac finish, so the chart is ready next time. If the phone can't reach the Mac, Line age [says why](#sign-in-from-the-iphone) and offers **Try again**.

Click a bar to list that month's files. Point at a color anywhere, or press its name on the phone, to pick out the same domain or repo in every chart. With all repos, drag the strip at the top to change the months shown.

A repo chooses what counts in its own `line_age.yaml` ([what counts](RULES.md#what-line-age-counts)). If that file is malformed, the cell reads `failed` and the screen says what is wrong.

## Answer Claude

1. A session's question appears under **Needs you**, titled with the session's name, with any pictures it carries. [Which sessions are listed](RULES.md#what-needs-you-lists)
2. Press an option or a picture's **Choose**. A single-choice question sends at once, with no undo. The numbers beside options and designs are names to refer to them by when you type, as in `2, with 1's days`. Number keys choose nothing.
3. For several questions together, or one that allows several choices, fill in all of them and press **Answer**. Anything you type replaces the chosen options.
4. The next question opens.

A question about a piece of feedback waits for as long as you need. Answer it days later, and the session that asked goes on with your answer, within about two minutes of having [a bay](RULES.md#what-the-factory-runs). Until then the item reads **Answered**. If that session no longer exists, a new one takes the item and reads your answer. [How long each question stays](RULES.md#what-needs-you-lists)

The question can also be answered in the session itself. Whichever comes first counts, and it leaves the list. If sending fails, the question stays and says so.

## Settle a permission prompt or plan

Workbench shows the whole request, word for word. You can refuse it here, but only its session can allow it.

| You want to | Do | Result |
| --- | --- | --- |
| Refuse | **Deny**, or **Keep planning** for a plan | Sent at once. The session is told you turned it down |
| Refuse and redirect | Type what to do instead | The session gets your words, and the request is still refused |
| Allow, on the Mac | **Open session to allow**, then allow it there | The request leaves the list |
| Allow, otherwise | Go to the session on the Mac | The request leaves the list |

The Mac offers **Open session to allow** only for sessions in the Claude desktop app. Typing "yes, go ahead" here still refuses the request.

## Follow a piece of feedback

You send it from inside another app. It shows as **Waiting** until a session takes it. While your Mac is awake, that takes seconds. A new item goes to a session already at work only when it shares a named screen, file or problem with that work, up to 4 items each, and otherwise a new session starts. Being about the same app is not enough. When the overlap is unsure, you are [asked where it goes](#say-where-new-feedback-goes). Several work side by side. Such an item names the item that session is on and links to it, both in the list and on its own page, until the session reads it. After that it still says **Same session as**, with the link. Both say why it went there. A session can hand an item back, and then a new one starts on it. A design first item, a follow-up on a finished session and a reopened item each get a session of their own. Once a session has it, the list names it with a one-sentence summary Claude writes and keeps accurate. While it is in progress you see the plan Claude wrote and what it said. Nothing guesses how far along it is. A resolved item says what was done and may show before and after pictures.

If the session has a question about it, the item moves to **Needs you** so that it is never listed twice. A session with several items asks under the first of them. You cannot edit, reorder or withdraw feedback here.

## Say where new feedback goes

Under **Needs you**, an item whose place is unsure asks **Where should this go?**, with your message, what may overlap, and a choice between **Its own session** and each session that could take it. One tap answers. After 2 minutes unanswered it gets its own session, so nothing waits on you. Other feedback is not held up meanwhile. If the session you picked can no longer take it, it gets its own and the item says so. A follow-up on an item being asked about does the same.

## Stop a session

Press **Stop** on an item in progress, in its detail or beside its question. During design-first work the button says what it stops, such as **Stop the build**.

It reads **Stopping** until your Mac has stopped the session, which takes a Mac that is awake and reaches the home server. The item then reads **Stopped**, under **Needs you**, and says **You stopped it**. The session's copy of the code is kept, and a follow-up starts a session that goes on from it. Items that shared the session are not stopped: they go to another one.

Only sessions Workbench started on feedback have a Stop button.

### Take an item back

An item given to a session that has not read it yet says **Take back** instead. The session keeps working on what it was on and never sees the item. The item reads **Stopped**, under **Needs you**, and says **You took it back**. Press **Start** or follow up to give it a session of its own.

## Edit before it starts

While an item waits for a session or is blocked, press **Edit** under its message. It keeps its place in line, pictures, settings and blocks. The item then says who edited it last and when, and **Earlier version** opens what it said before, back to what was sent.

You can also ask a Claude Code session to edit one, yours included. The item then says **Edited by an agent**.

Once a session has an item, or is starting on it, **Edit** is gone: the session has read the old words. If one starts while you type, your words stay in the form, and **Write as a follow-up** takes them into a follow-up.

## Say more about feedback

Every item keeps its **conversation**: Claude's questions and your answers, wherever you gave them, what you type into its session, and Claude's replies to that. The newest line also shows in the list.

Press **Follow up** on an item at any time to add words, pictures or both. Choose picture files, paste one with Cmd+V, or take the one the form offers from the clipboard. Select a picture to crop it or mark it up. What happens then depends on where the item stands:

| The item is | Your follow-up |
| --- | --- |
| Waiting | Is read with the item when a session starts |
| In progress | Reaches the session at its next step, or at once if you [interrupt](#interrupt-for-a-follow-up). It cannot resolve the item before reading it |
| Waiting for your pick or review | Counts as your answer |
| Stopped, by you or by itself | Starts a new session, which goes on from it |
| Resolved | Reopens the item. A new session goes on from it, and the earlier result moves into the conversation |

Ask a Claude Code session to add to an item that has started, and it sends the follow-up for you. It reads **An agent** in the conversation, has no number, and does not count as your answer to a pick, a review or a question, nor as your approval.

A session can also reopen one: if it asks you something after resolving an item, the item is **In progress** again until that session resolves it once more. The earlier result moves into the conversation, above the question. A permission prompt does not reopen it.

A message no session has seen says **Claude has not read this yet**. Without a connection, a follow-up is kept on the device and sent later.

### Interrupt for a follow-up

After a long command, the next step can be minutes away. While a session works on the item, send with **Stop and send**, or press **Interrupt now** on a follow-up it has not read. **Send after this step**, also ⌘Enter, leaves it running.

Interrupting cuts off the running command. The same session then goes on, knowing what it knew, reads your follow-up and checks what the command left behind. It reads **Interrupting** until your Mac has done it, which takes a Mac that is awake and reaches the home server. If the session cannot be continued, a new one takes the item over within a few minutes.

It is not offered while the session commits, pushes or installs, for a session Workbench did not start, or before a busy session has read the item at all.

## Pick a design before anything is built

1. In the app you want it in, open the feedback form and tick **Design first**. On the Mac, press **Feedback** in the top bar or ⌘⇧F; on the iPhone, hold three fingers on the screen. Say what it should let you do and why. Workbench's own form also takes up to six pictures: paste with Cmd+V, or press and hold in the message and choose **Paste**. A picture already on the clipboard is offered with an **Add** button, and iOS may ask you to allow reading it. Select a picture to crop it or mark it up.
2. A session draws five different designs. They appear under **Needs you**, each with a picture and its idea. Choose one, or write what to combine or try instead. Other feedback goes on meanwhile.

   Answer within about 55 minutes and the session that asked goes on, which uses fewer tokens. Later, a new session does. The item reads **Your review** until you answer, **Answered** until [a bay is free](RULES.md#what-the-factory-runs) and **In progress** once a session is on it.
3. Your pick approves shipping it. A session builds it in its own copy of the code, compares the finished screens with the drawing, puts it on the newest code and ships it without asking again. What you wrote instead of picking counts as the pick if it settles the design. Otherwise you get new drawings.
4. The item resolves with a list of what differs from the drawing, and its finished screens under **Build**. If something is not right, send a follow-up, which reopens it.

You are asked about the build only when it cannot be as you would expect from the drawing: [see the rule](RULES.md#when-a-picked-design-asks-again). The question is under **Needs you**, beside the design you picked. Choose **Ship it**, or write what to do instead. Either way the session does what you said and ships. Nothing of it ships while the question is open.

To skip the designs, say so in a follow-up, such as **just ship it, don't ask me**. The session builds, checks the screens itself and ships, and the item resolves without waiting for you. It keeps the words that allowed it.

The item shows these steps as Design, Pick, Build, Review and Ship. Press a step to see what you saw at it, at any time, also after the item is resolved:

| Step | Shows |
| --- | --- |
| Design | What the feature is for and the five designs, each at full size |
| Pick | The same five side by side, your pick marked, and what you answered |
| Build | The screens it shipped with, and any build you were asked about, at full size |
| Review | The build you were asked about, side by side with what you answered. Reads **Not needed** when it shipped on your pick |

Every set of designs and every build you were asked about is listed, newest first. While work goes on, the latest step with something to show is already open.

Items do not wait on each other, and neither does a build that waits for your answer, because each session has its own copy of the code. The copy is made when a session starts and removed after the item is resolved. Only an item whose session has no copy holds others up. An item held up reads **Blocked**, not In progress, and is listed under **Blocked**. It says **Blocked on** the other item, with that item's message as a link that opens it.

An item reads **Stopped** when you [stop its session](#stop-a-session) or [take it back](#take-an-item-back), when its session ended without resolving it, or when three sessions in a row never began. It is listed under **Needs you**, since nothing more happens until you send a follow-up.

The iPhone has the list of apps and their icons as the Mac last reported them, so you can ask for any of them while the Mac sleeps. An app added since then appears once the Mac answers.

## Act on a backup problem

The tab diagnoses. It does not run a backup, restore or check. Read the problem, then fix the home server, the network or the app's database there. The problem disappears on a later refresh once the evidence changes.

## Use Workbench from the iPhone

There is nothing to sign in to: the app is installed with the password in it. At home it needs the home network, and elsewhere Tailscale on the iPhone, only to reach the home server. Everything asked of the MacBook goes through the home server, so Tailscale being off on the MacBook does not matter while it is at home.

When a part is missing, a [strip under every title](SCREENS.md#macbook-out-of-reach) says which, and how old what you see is. Projects, the deploy queue and history, debug runs, agents, plans, backups, slow checks and the factory come from the copy on the phone. Live logs, diffs, Line age, session bays and machine vitals are read from the MacBook, and say so with **Try again** when it is away. Feedback does not need it.

An open screen has the MacBook look again every few seconds to a minute, depending on what it shows. Pull down to have it look now. A hidden tab, or the app in the background, asks for nothing.

What you ask the MacBook to do happens now or not at all:

| Message | Means |
| --- | --- |
| The MacBook is asleep or offline. | It was not done, and will not be done later |
| The connection was lost before the Mac answered. Whether this was done is not known. | Look before you ask again. A commit is asked for again by itself and never made twice |
| The connection to the Mac was lost. Try again. | Something was being read, so nothing changed |

## Hand over work done on main

A session you started yourself has finished a change in the checkouts on the Mac. It runs:

```bash
Flutter/workbench/scripts/workbench hand-over "Say the rest time in seconds" \
  Flutter/workouts/lib/rest_timer.dart Flutter/workouts/test/rest_timer_test.dart
```

The summary is one sentence of at most 90 characters. Each changed file is named, deleted ones too. `--app <project id>` also installs an app that only a changed shared package reaches.

1. The changes are committed on a branch, `handover/<id>`, in each repo they touch, and read back from it.
2. A feedback item is filed, already built. No session starts for it.
3. Only then do the files leave main. A file that changed meanwhile stays, and the command says so.
4. The train checks, lands, deploys to the Mac and the iPhone, and resolves the item, as for any other. Handing over is your go-ahead for the iPhone. The branch is then deleted.

Until it lands, main does not have the change, so what runs from the checkout (the daemon, the CLI, launchers) is without it. If the train sends it back, a new session takes it up from the branch.
