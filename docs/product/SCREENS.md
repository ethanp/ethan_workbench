# Screens

The apps, counts and dates shown are made up.

## Actions

![Project list on the Mac with the run panel](../../screenshots/projects.png)

Read across a row: what is uncommitted, what is installed, what is being debugged. Press a cell to act on that target.

- `books` was deployed 7 hours ago and is **Changed**. Pressing the cell deploys it.
- `health` is red because its last backup is 5 days old. Its **Never** is unrelated.
- `ethan_ui` has only source actions.
- **Claude working** under a name means a Claude session on the Mac is still changing that project. **Claude waiting** means it stopped to ask something. On the Mac, hover to see which session and how many files. A finished session shows nothing.
- `monorepo` commits once for its three apps. Each has its own Diff.
- `stocks` has a red Mac cell under DEBUG RUN: the app is up and threw an exception.
- The panel shows the chosen debug run, and folds. A deploying cell shows its time left; press it to open that deploy's log.

<img src="../../screenshots/projects-iphone14promax.png" alt="Project list on iPhone" width="300"> <img src="../../screenshots/projects-mac-away.png" alt="Project list on iPhone when the Mac cannot be reached" width="300">

The phone shows one thing at a time: **Source**, **Deploy** or **Run**, chosen at the top. It opens on Deploy. Each column is one target, named once in the header. Under the switch are that view's actions for every app: deploy all changed, or **Commit all** and **Line age**.

- **Deploy** and **Run** list only apps that can be installed. An amber cell means Changed.
- **Source** lists every project. A repo shared by several apps commits and measures from its own row.

In the second picture the Mac did not answer: the rows are the last ones known and nothing can be started until it does.

## Agents

**Slow checks**, at the top, swaps the list for what makes agents' checks slow. It leads with how long the costliest whole test suite takes and how loaded the Mac is, then one row each, costliest first, with **Fix this**. A row already sent says **Claude is on it** until that feedback is resolved. [What it lists](RULES.md#what-slow-checks-lists)

**Plans**, at the top, swaps the list for recorded plans. A plan lists its assignments by track, each with its state, and marks the **Next** one ready. A wide window shows the chosen assignment beside the list. When the Mac cannot be reached, the last state stays with its time.

What else is changing my apps? Feedback already shows each session it started, so this lists the others: every session you started yourself that is still at work, and any session with uncommitted changes on the Mac or work waiting to ship. It leads with how many of those need you, or how many are working, and how many have uncommitted changes. When sessions are at work that only Feedback shows, a button says how many and opens it. The listed ones are under the app each is changing.

An app's heading says whether what is in its source is installed. Apps with a session that needs you come first. Within an app:

| Standing | Who it is |
| --- | --- |
| needs you | Asked a question, or waits for a permission or plan. **Answer** opens Feedback |
| waiting to ship | Has finished work that goes out once another session is done. It says which app and which session |
| working | In the middle of a turn. With a plan, which step it is on |
| finished | Its turn is over and it asked nothing |

A session started on feedback, listed only for its changes on the Mac or its wait to ship, is named by what you asked for, with its feedback's id under it. Any other keeps its title. Under the name are the step of its plan it is on, its changes (lines added and removed, and how many files), its last tests, commit and installs. Failed tests are red. [What each is based on](RULES.md#how-far-a-session-is)

Press a session to open it over the list, or on the phone as its own screen. It shows what you asked with your screenshot and marks, the conversation, what the session is doing and its plan, and **Changes so far**: every changed file by repo and folder, new ones marked. Press a file, or **Browse diff**, to read the diff. Every diff is set in SeriousShanns Nerd Font Mono.

A feedback session works in its own copy of the code, so its changes are what differs there from main, committed or not, until they land. Any other session's are its uncommitted changes on the Mac.

**No uncommitted changes** means it changed nothing, or all of it is committed. **No changes recorded** means Workbench never heard from that session. It may have changed files before recording began.

When recording itself is off or broken, a red card says so and why. Until it is fixed, a session without changes may still have some. A card also names each session with [notes that cannot be read](RULES.md#how-far-a-session-is).

## MacBook out of reach

<img src="../../screenshots/job-mac-away-iphone.png" alt="A deploy's job screen on iPhone while the MacBook is asleep" width="300">

The iPhone keeps its own copy of what the MacBook last reported, so every tab opens with the MacBook asleep, and with no network. An amber strip under the title of every screen then says how old that is and what is missing:

> As of 2:14 PM. The MacBook is asleep or offline.

The time is when the MacBook was last heard from, with the day once that is not today. While the MacBook answers there is no strip.

| After the time | Means |
| --- | --- |
| Can't reach the home server. Away from home, check that Tailscale is on. | The iPhone got no answer from the home server |
| The MacBook is asleep or offline. | The home server answers and has no connection from the MacBook |
| Workbench on the Mac is restarting. | It said so before it stopped, in the past 2 minutes |
| The phone and the Mac have different passwords. The phone app needs to be installed again. | The password was changed on the Mac after the phone app was built. It can also name the home server |

| The home server is not sending updates. | The Mac can be reached, but for 10 seconds nothing it reported has come down. What you ask it to do still works |

While the strip names a part that keeps the MacBook out of reach:

- **Nothing looks as if it still runs.** A deploy reads **Was deploying** with the time it had taken, a debug run **Up?** in the list and **Was running** on its own screen, a session **was working**, and an assignment of a plan **Was in progress**. Deploys heads its queue **When last seen**. No time left or expected finish is given, and the counts of work under way leave the Agents and Factory tabs.
- **What needs the MacBook is dimmed.** Pressing it says why it cannot be done.
- **Logs.** A finished deploy opens with its whole log. The log of a deploy or run that was under way is on the MacBook, and the screen says so.
- **Feedback and the Dashboard come from the home server.** They keep working while it answers. With no network, Feedback cannot be read, and the Dashboard shows what it last had while the app stays open.

The strip and all of this clear within 10 seconds of the Mac answering again.

The first time the app opens, before anything has come down, a tab reads **Syncing for the first time**, never an empty list.

<img src="../../screenshots/phone-factory-mac-away.png" alt="Factory on iPhone while the MacBook is asleep" width="300"> <img src="../../screenshots/phone-deploys-mac-away.png" alt="Deploys on iPhone while the MacBook is asleep" width="300">

## Versions that differ

The iPhone app, the Mac app, the background daemon and the home server are updated at different times. When one sends something that an older or newer one does not know, the rest is still shown, and the same amber strip says which side is older and what to do:

> This iPhone's Workbench is older than the Mac's, so some things are not shown. Install the new version.

| What is not known | What you see |
| --- | --- |
| A Dashboard figure | It is left out |
| A kind of alert | The alert, by its own text. It counts as red unless the version that raised it says it is not |
| The state of a session, deploy, run or feedback item | **Unknown**, never another state |
| A whole answer | The screen's own error, with the same explanation. The Dashboard shows the copy on the home server if that one can be read |

The strip stays until the versions are the same. Different versions alone show nothing. When a version is not known, or both are the same, an answer that cannot be read is an ordinary error. Every error report you email or copy lists the versions.

## Deploys

![Deploys on the Mac with a queue](../../screenshots/deploys-queue-mac.png)

The queue is on top while there is one, with past deploys below it. The large time is how long the deploy has run, not time left. Time left joins it when past runs allow an estimate. The bar has one part per step. Drag a waiting deploy by its handle, or remove it with the cross. The time beside **Up next** leaves out held deploys. **Restart after queue** appears once a daemon restart has been requested.

Press any deploy for its log. On the Mac the ongoing one opens on the right. Above the log is who asked for it and what was new in it, by session.

<img src="../../screenshots/job-whose-changes-iphone.png" alt="A deploy on iPhone, naming the session that asked for it and saying what was new in it" width="300">

<img src="../../screenshots/deploys-queue-iphone14promax.png" alt="Deploys with a queue on iPhone" width="300"> <img src="../../screenshots/deploys-iphone14promax.png" alt="Deploys with nothing in the queue on iPhone" width="300">

**Held** lists the deploys that wait for other sessions to finish, with whom each waits for. The others go past them. On the app's row in Actions such a deploy reads **Held**.

<img src="../../screenshots/deploys-held-iphone14promax.png" alt="Held deploys below the one up next on iPhone" width="300">

The phone has the same order on one page: queue, latest batch in full, then earlier ones.

![Deploys on the Mac with nothing in the queue](../../screenshots/deploys-mac.png)

The newest batch is selected. Failures come first, with a reason and an action, then every app by platform with how long each took. **Install again** skips the build, and **Deploy again** does not. **No change** and cancelled deploys are gray, not failures. A build the iPhone did not get is green with a crossed-out phone and reads **Away**. Under an app is a gray bullet for each change new in that version, with an orange **uncommitted edits** tag where it may have gone out half done. A batch joins the list once it holds more than the ongoing deploy.

Each row in the list shows its apps by icon. Hover over one, or press and hold it on the phone, for its name. An app without an icon shows its name instead, and `+3` counts apps that do not fit.

## Backups

<img src="../../screenshots/backups-problems-iphone14promax.png" alt="Backups on iPhone, with two problems" width="300">

**Backups** sits between Deploy and Run. Each database has a row with how long ago it was backed up and how much the backup holds. A row with a problem is red and names it. Here `books` has two: its last dump failed, and its restore check found missing or short tables. The button above the list counts them and opens the whole picture.

<img src="../../screenshots/backups-status-iphone14promax.png" alt="Backup status on iPhone" width="300">

Tap a cell to see how many rows each table holds. Empty tables are named together at the end, so an unexpected name there is worth a look.

<img src="../../screenshots/backups-tables-iphone14promax.png" alt="One app's backed up tables" width="300">

A wide Mac window shows the same as a **BACKUPS** column, with the status button in the header.

![Backups on the Mac](../../screenshots/backups-mac.png)

## Factory

![Factory on the Mac](../../screenshots/factory_mac.png)

A headline gives when every change should be resolved, installed and its feedback closed, then [each stage that is stopping changes](RULES.md#where-changes-are-stopped), how many and why. The top bar holds **Intake**, a switch that stops anything new from starting, and beside it **Emergency stop**. Under the headline, one line holds every step, grouped as **Design**, **Implement**, **Test** and **Ship**, and each change hangs under the [step it is at](PIPELINE.md#from-a-message-to-an-installed-app), so a queue shows as a stack. A card says what holds it or what Claude is doing, and when it should be resolved; one that waits for you is outlined in pink. Below the line: bays held, test slots taken, what the train carries and **Deploy queue ›**, then **Your sessions** and **In line**. Press a change to open its feedback item's page; press another title on a shared card to open that item. A deploy you asked for yourself opens the Deploys screen. While a train runs or changes wait for one, the **Release train** panel shows a lane per check, a square per test file and what failed, is running, is next and just passed, with how long each should take. A change a session is at work on also says what Claude is doing and for how long, such as `Running workbench tests · for 2m`; so does a session you opened yourself while it works. It turns amber once the session [may be stuck](RULES.md#a-session-that-may-be-stuck). On a narrow screen (the phone) the line runs down the screen, with a short release train card (tap it for the whole train) below. What is wrong is told on the [Dashboard](#dashboard).

**Deploy queue ›** opens the Deploys screen: the queue, past deploys, logs, cancel and deploy again. The Factory tab's count is the deploys ongoing and waiting.

<img src="../../screenshots/factory_phone.png" alt="Factory on iPhone" width="300">

Below the line and the release train, the **Campaigns** card lists the [campaigns](RULES.md#campaigns), each with its schedule and how many wins wait on its lists, and **New**. It is read from the home server, so it shows while the Mac does not answer.

<img src="../../screenshots/campaigns-card-phone.png" alt="The Campaigns card on iPhone" width="300">

### A campaign

One page for each repo. Swipe, or press a repo in the strip, whose numbers say how many wins each has; on a wide window the repos stand in a column. Press a win to read its [design doc](#a-design-doc), **File** to file it, or its number to pick it with others. The bar at the bottom then files them [as one or one each](RULES.md#campaigns), with your words. Picks and words are kept for each repo while the page is open. Wins you filed stand below the list; press where one stands to open its feedback.

<img src="../../screenshots/campaign-phone.png" alt="One repo's wins on iPhone, two of them picked" width="300">

![One repo's wins on the Mac](../../screenshots/campaign-mac.png)

**Schedule ›** opens what it asks, when, and of which repos, with the switch, **Update the lists now** and **Delete campaign**.

<img src="../../screenshots/campaign-schedule-phone.png" alt="A campaign's schedule on iPhone" width="300">

### An update that waits

An update's own page, until its session starts, says under **Progress** where it is in line among the updates of every campaign and what it waits for: `32nd of 34 updates`, then `1 bay is in use.` It names an update already at work, [what keeps updates from starting](RULES.md#campaigns), or your own feedback going first. The home server words the reason, so it is the same on the Mac and the iPhone.

### A design doc

What a win would change, to judge without opening the code: the **Benefit**, the **Intention** and the **Domain**, which says what concept is at stake, who owns its rules and what callers no longer need to know. Then **Today** and **Proposed**, each in words, a UML diagram of classes or of who calls whom, and code; and what it **costs**. **File it** and **Not worth it** are at the bottom, both with your words if you add any.

<img src="../../screenshots/design-doc-phone.png" alt="The start of a design doc on iPhone" width="300">

![A design doc on the Mac](../../screenshots/design-doc-mac.png)

## Dashboard

Whether everything is running smoothly. It starts with [whether there is room for more work](RULES.md#room-for-more-work), then the [alerts](RULES.md#dashboard-alerts), needs-you first, each a line that opens its evidence, with **×** to [dismiss](RULES.md#dismissing-an-alert) it; with none it says **Nothing needs you and nothing is wrong**. Dismissed ones fold under **N dismissed**. Directly under them, **Session bays ›** opens [what each bay did](#session-bays). Then [what got better since you looked](RULES.md#since-you-looked), each line opening its deploys or its item. Then the way to each grain's page, **Factory**, **Apps**, **Agents**, **Mac** and **Tasks**, [saying what the page would](RULES.md#what-a-grains-link-says), so that you know whether to go deeper; on the phone they share one card. Under them, **Slow checks ›** opens [what makes agents' checks slow](RULES.md#what-slow-checks-lists), the same list the Agents tab shows. Pressing a grain opens its page.

A grain's page charts a **Day**, **Week** or **Month**. All apps share one chart, each layer or line named at its right end by the app's icon, and the title's line says what the chart shows. Layers add up: where the minutes to installed go, tests, deploys, memory, processor, size and tokens. Lines do not: how long each app takes to open, and the Mac's memory and swap. With more than 7 apps the smallest share one layer. Select a day, or an hour under **Day**, for its parts in figures and the newest records behind it, each opening its feedback; select it again to put them away. A limit is dotted. **Agents** first lists each session as working, waiting or stuck. **Factory** has **Deploys ›** above its charts. **Mac** shows the [machine vitals](RULES.md#machine-vitals) tiles, the [temp files of test runs](RULES.md#temp-files-of-a-test-run), those going on and those that died, and **Processes ›**. Tasks has figures once journeys are run.

The tab's count is the red alerts that are not dismissed. With the Mac asleep the screen shows the copy the Mac left on the home server, and says how old it is. [What is recorded](RULES.md#dashboard-figures).

## Session bays

Opened from the Dashboard. Time runs down from **now**: [a lane per session bay](RULES.md#session-bays), then one for the release train and one per device installed on. Sessions are colored by app, and an install is outlined by how it went. Installs too close together to stand apart share a mark that says how many. Sessions beyond the limit of bays get lanes of their own, together headed **Over 3**.

**3h**, **12h**, **24h**, **72h**, **1w**, **1m**, **1y** and **All** each show that long until now; it opens on 12h. The time rail down the side is a miniature of the bays: drag a handle to show more or less, down to an hour, or drag the window to slide it. Dragging the chart up or down slides it too. The rail covers about six times what shows and centers on it again when you let go.

Past 36 hours sessions are too short to tell apart, so each row totals a stretch: 6 hours, a day, a week or a month, as fits. A bay's bar is as wide as the bay was in use, by app, beside how many trains ran and installs were made. Select a row to show that stretch alone.

Select a session for a small version of its item's page, or a train for what was aboard. Select an install for [its route](RULES.md#an-installs-route): how it went and what it waited for, its train, then each item it brought with your words and the before and after pictures.

A read takes the Mac a couple of seconds, so it reads only while the screen shows: when you come to it, every 5 minutes, and when the rail reaches further back than was read. When a read fails, the chart stays and says how old it is.

## Feedback

![Feedback on the Mac](../../screenshots/feedback-mac.png)

Each section is a card of rows: what is asked or wanted, the app and how long ago, and on the right why it waits for you, or a check once resolved. What a session or the factory has or will take is listed in a card per Factory stage (**Working**, **Waiting to test**, **Testing**, **Merging**, **Deploying**, then **Waiting**), each headed with its name, color and count, so its rows carry no chip. A stage with nothing in it is left out. Everything reads in the serif; code, diffs and commands stay monospace.

**Needs you** also lists a checkout [whose uncommitted files hold the release train](RULES.md#when-uncommitted-files-hold-the-train). Its page names each file and who wrote it, warns while that session is still working, and has **Hand over to the train**.

![Uncommitted files holding the train, on the Mac](../../screenshots/held-train-mac.png)

The stage cards put work in progress first, then what is waiting, oldest first. An item's page shows a card with your message and when it was sent, started and resolved, then a card with your screenshot, each mark's note beside its mark and joined to it by a line, then **Progress**. A picture too wide for notes beside it lists them under it by number. Selecting a picture shows it as large as the window. **Waiting** here means no session is at work on it: none has started, or one waits for you (**Your answer**) or, once you have answered, for a bay (**Answered**). What a session has shipped stays here: it is listed under its Factory stage, and a line with a bar says where it is. A resolved row shows one short sentence on what changed in place of your message.

When the home server has not answered for about 2 minutes, **Server not answering** shows above the list, with when it last updated. A shorter gap is not mentioned, and the count starts over when you come back to the app. An answer Workbench cannot read, or a refusal, is said at once.

The screenshot is a small tile with a magnifier. Select it to fill the window with the picture, your marks and your notes, then pinch or scroll to zoom in.

![A resolved item on the Mac](../../screenshots/feedback-diffs-detail-mac.png)

A resolved item ends with **Result**: what was done.

### One piece of work

![Two items worked as one, on the Mac](../../screenshots/feedback-joint-work-mac.png)

A session that takes over another item's work records it, and Feedback brackets the two under one state. The first is the one whose session works; the other says when it joined. Selecting either opens the page of the work: a card for each item, the plan with a colored dot on each step that serves one item, and below them the message, times and conversation of the card selected. A follow-up to either reaches the session.

**Split them** ends the joining: each item that joined goes back to **Waiting** and gets its own session, and the session at work is told to leave its part out. The same happens to it when the first item is dropped. The first cannot be resolved while another is still open with it.

An item's row and its heading say how big its change is and, once fixed, show the fix:

- **Lines added and removed**, while a session is at work too. The totals leave out whitespace-only changes and `zz_*` scratch files, which the code and each file's own counts still show. Select them, or **Changes** in the heading, for the code. Until it is resolved that includes what the session has not put on main, uncommitted edits too. The files are an indented tree for each repo beside their diffs. On the phone the dialog fills the screen, and the diffs follow one another under each repo's name. A file longer than 600 lines is cut short until you ask for all of it.
- **Changed pictures** come first, as small copies that are old on one side of the divider and new on the other. A new or deleted picture shows whole and says so. Select one, there or in the tree, to fill the window with it: drag the divider, or switch to side by side or fade. The other files follow under **Code**. Pictures are read from the Mac's checkouts, so on the phone they need the Mac awake, and one that could not be read offers **Retry**.
- **Before and after**, when the fix shows on screen: two miniatures on the row, the fixed one outlined green, and **Before / after** in the heading. Either fills the window with the two side by side, with a button to fade or drag a divider between them. Before is the picture the session took of the problem, or else your screenshot.

A message longer than six lines is folded, with **Show all** under it. **Session** beside the status chip opens the item's [Claude Code session](PRODUCT.md#an-agent-is-going-the-wrong-way).

The buttons under the heading say what landed where:

- **Commits** lists each commit by repo. One in a repo pushed to GitHub opens there.
- Each **repo** button opens how that repo stands: its lines and their growth this month, when it was last deployed, whether it has uncommitted changes, project size at month-end, last-touched project source by month, **GitHub** and **Open Line age**. A shared package has no deploy time.

Both are read from the Mac's checkouts, so on the phone they need the Mac awake. The diffs do not.

![A repo's standing over the changes of a resolved item](../../screenshots/feedback-changes-mac-repo.png)

![The changes of a resolved item on the Mac](../../screenshots/feedback-changes-mac.png)

<img src="../../screenshots/feedback-changes-pictures-iphone.png" alt="Changed pictures ahead of the code on iPhone" width="300"> <img src="../../screenshots/feedback-changes-compare-iphone.png" alt="One changed picture compared in full on iPhone" width="300">

- The commits of one repo read as one diff, without what others committed in between. Where a later commit changed lines that someone else had changed since the earlier one, its part follows in the same file.
- Items worked on in one session at the same time can share commits, so each shows them.
- There is no **Changes** on items resolved before this was kept, or where no feedback session's copy of the code landed anything. Edits to `agent-rules` and to files in no repo are not in it, and neither are `.env` files and keys.

Between **Result** and the conversation is **How it went**: the totals, one bar of the item's time with your messages pinned on it, and what was pressed or said last. An item that is waiting on you or was reopened shows it too. While the factory has an item, the card is above its progress, with where the change is now. [How to read it](RULES.md#how-it-went)

<img src="../../screenshots/feedback-how-it-went-iphone.png" alt="How a resolved item went, on iPhone" width="300">

![The conversation about an item on the Mac](../../screenshots/conversation-mac.png)

Under it is what you and Claude have said since: your words on the right, Claude's on the left. Long replies are folded until you press **Show all**.

<img src="../../screenshots/follow-up-iphone.png" alt="A follow-up with a marked picture on iPhone" width="300"> <img src="../../screenshots/conversation-iphone.png" alt="The conversation on iPhone" width="300">

**Follow up** takes text and up to six pictures, chosen or pasted. Esc closes it, as it does the feedback form; a click outside does not. The line under its title says what sending will do.

While a session works on the item, that line is its latest step, and there are two ways to send. An unread follow-up says what it waits behind.

<img src="../../screenshots/urgent-follow-up-iphone.png" alt="Stop and send, or send after this step, on iPhone" width="300"> <img src="../../screenshots/unread-follow-up-iphone.png" alt="An unread follow-up with Interrupt now on iPhone" width="300">

![A question with pictures to choose from](../../screenshots/feedback-pictures-mac.png)

A question is one card: what you originally asked and what led up to the question, small, then its last sentence on a line of its own, then the answers as rows, the session's recommendation marked. Tapping a row sends it; **Something else…**, the last row, takes your own words. Answers shown as pictures stand side by side, each with **Choose**. **Add a note without answering**, under the card, sends a follow-up instead.

![Where new feedback should go, on the Mac](../../screenshots/feedback-routing-mac.png)

[Where new feedback should go](WORKFLOWS.md#say-where-new-feedback-goes) is asked only when unsure. The outlined choice is what silence gets.

![Five designs to pick from on the Mac](../../screenshots/design-pick-mac.png)

Feedback sent as **Design first** asks for a pick, which approves shipping it. Five designs come, each with its idea, after what the feature is for. Select a picture to compare them full size.

![A build that cannot be as drawn, on the Mac](../../screenshots/design-review-mac.png)

Only a build that [cannot be as drawn](RULES.md#when-a-picked-design-asks-again) asks again, about that alone, with its screens beside the design you picked. It waits for your answer.

![What was shown at Pick, during the build](../../screenshots/design-history-mac.png)

The item keeps its steps. Here the build is running, **Stop the build** ends it, and **Pick** is open: the designs numbered, the chosen one marked, and the answer.

<img src="../../screenshots/design-shipped-iphone.png" alt="The screens a picked design shipped with, on iPhone" width="300">

Once shipped, **Build** has the finished screens. **Review** reads **Not needed** when nothing was asked.

<img src="../../screenshots/design-steps-iphone.png" alt="The steps of design-first work on iPhone" width="300">

**Design first**, in the feedback form, asks for designs before anything is built. The item then shows its own five steps.

<img src="../../screenshots/feedback-questions-iphone14promax.png" alt="Questions on iPhone" width="300"> <img src="../../screenshots/progress-iphone.png" alt="Progress of one item on iPhone" width="300">

Questions come first. An item in progress shows its current step and **Stop**, then Claude's own plan and the tokens used. Under it is **How it went**, with your numbered messages on the bar. [How to read it](RULES.md#how-it-went)

<img src="../../screenshots/feedback-how-it-went-messages-iphone14promax.png" alt="The time strip with numbered messages, one still waiting, on iPhone" width="300">

![A permission prompt on the Mac](../../screenshots/feedback-permission-mac.png)

A permission prompt shows everything it would run. Here that is two commands, so read both. **Deny** sends at once, and text you type refuses it too. **Open session to allow** takes you to where it can be allowed.

<img src="../../screenshots/feedback-permission-iphone14promax.png" alt="A permission prompt on iPhone" width="300">

The phone can only turn it down.

## Commit and Commit all

<img src="../../screenshots/commit-iphone.png" alt="Commit on iPhone" width="300"> <img src="../../screenshots/commit-all-iphone.png" alt="Commit all on iPhone" width="300">

Commit shows every change in one repo above its message. Commit all shows the messages, each with its changes folded underneath. The contents of `.env` stay on the Mac, though it would be committed.

![Commit all on the Mac](../../screenshots/commit-all-mac.png)

## Line age

![Line age across repos](../../test/goldens/line_age_fleet_default_window.png)

The strip on top is all history, and its window sets the months below. The upper chart is total size. The lower one shows when today's lines were last touched, colored by repo. September has no dot yet and October 2025 has no bar because nothing that survives was touched then.

![Repo shares across months](../../test/goldens/line_age_fleet_repo_shares.png)

Scroll down for each repo's share of size, then of last-touched lines. A rising band means the repo grew relative to the others, which can happen while it stands still.

<img src="../../screenshots/line-age-iphone.png" alt="Line age on iPhone" width="300"> <img src="../../test/goldens/line_age_fleet_iphone_month.png" alt="One month's files on iPhone" width="300">

On the phone only some months are labelled. Press any bar to name its month and list its files. Press a name in the legend to pick it out, and again to stop.
