# Backlog

Nothing on this page describes finished behavior.

## Seeing agent work

[Seeing agents work](PRODUCT.md#see-your-agents-work) is a core requirement. These are the gaps against it. None of them has been designed or scheduled.

| Gap | What it means for you |
| --- | --- |
| A plan is seen only for feedback sessions and project threads | Any other session shows the last thing it did, its tests, commits and installs, and no plan |
| The diary covers feedback sessions only | What any other session said along the way is in Claude |
| The diary does not see permission prompts or plan approvals | Time spent on them counts as whatever Claude was doing before |
| A subagent does not show by itself | Its changes count as those of the session that started it |
| A closed session is not listed | Changes it left uncommitted belong to no one in the list. A deploy that holds them says **A closed session**, without its title |
| A wait to commit names no app | It reads as waiting for the other sessions, not for what |
| Cloud sessions and other tools are not seen | Their work appears only as changed files, once it reaches this Mac. Leaving cloud sessions out of Needs you was [a decision](DECISIONS.md#attention) |
| Only feedback sessions can be stopped here | Any other has to be stopped in Claude |
| Who holds a build lock is on the command line only | In the app a waiting build names its holder only in its log |

## Requested

- The Factory tab as a deploy pipeline: it lists processes, so you cannot see where each app's work stands, where it is queuing or when it will be installed. Designs await your pick (feedback 4c6312a2). [What is known today](PIPELINE.md#what-the-factory-knows-about-time)
- [Faster deploy iteration](DEPLOY_ITERATION.md): the queue order, the install status in Feedback and the Plans view are built. Still open:
  - The staged install and two-build settings have only run against fake builds. Neither is on, and no timing target is verified.
  - Feedback does not show **Queued** or **Building**.
  - A build is not reused across jobs.

## Discrepancies and risks

| Observation | Why it matters |
| --- | --- |
| A credential that does not look like one is still sent when a commit message is drafted | Only recognizable ones are blanked out |
| Traffic between the phone and the Mac is not encrypted, password included | Someone who can read it on the network could then read diffs, commit and push, as well as deploy |
| Once a commit's screen is closed after its push failed, nothing in Workbench offers to push it | It goes out with that repo's next commit, or by hand |
