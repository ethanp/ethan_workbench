# Backlog

This page describes behavior we still want to implement.

## Seeing agent work

[Seeing agents work](PRODUCT.md#see-your-agents-work) is a core requirement. These are the gaps against it. None of them has been designed or scheduled.

| Gap | What it means for you |
| --- | --- |
| A plan is seen only for feedback sessions and project threads | Any other session shows the last thing it did, its tests, commits and installs, and no plan |
| The diary does not see permission prompts or plan approvals | Time spent on them counts as whatever Claude was doing before |
| A closed session is not listed | Changes it left uncommitted belong to no one in the list. A deploy that carries them says **A closed session**, without its title |

## Requested

- Factory pipeline gaps: a session you opened yourself has no stage past Working and no estimate, and past time in a stage is not shown. [What is known](PIPELINE.md#what-the-factory-knows-about-time)
- [Faster deploy iteration](DEPLOY_ITERATION.md): the queue order, the install status in Feedback and the Plans view are built. Still open:
  - The staged install and two-build settings have only run against fake builds. Neither is on, and no timing target is verified.
  - Feedback does not show **Queued** or **Building**.
  - A build is not reused across jobs.

## Discrepancies and risks

| Observation | Why it matters |
| --- | --- |
| A credential that does not look like one is still sent when a commit message is drafted | Only recognizable ones are blanked out |
| Once a commit's screen is closed after its push failed, nothing in Workbench offers to push it | It goes out with that repo's next commit, or by hand |
