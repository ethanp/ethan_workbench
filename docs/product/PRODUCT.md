# Workbench product guide

> "Did my recent deploys succeed, and does any app need me?"

Workbench runs one person's app fleet from a Mac or an iPhone. It puts new versions on devices, runs apps for debugging, commits and measures their source, watches their backups, and carries feedback to Claude Code and questions back.

It should let you:

- start work on many apps and walk away
- get one verdict when you return, with the reason and the next action beside any failure
- see a problem that needs you without looking for it, and nothing red when there is none
- do the same things from the phone ([Commit and Line age are not there yet](BACKLOG.md#requested))

It is a personal tool on a trusted network. It does not manage users, teams or app store releases.

## Follow one decision

You changed a shared package and several apps now differ from what is installed.

1. On **Deploy**, each affected cell reads **Changed**. The header says how many, such as `Deploy 5 changed`. An app that has never been deployed is not in that count ([what counts as changed](RULES.md#is-an-app-changed)).
2. Press it. Deploys run one at a time and the rest wait in order ([deploy a changed fleet](WORKFLOWS.md#deploy-a-changed-fleet)).
3. Leave. Closing the app does not stop the queue while the daemon owns it.
4. Come back to **History**. It says `2 of 14 deploys failed`, names both, and gives one line of reason for each ([one verdict per batch](RULES.md#one-verdict-per-batch)).
5. One reads **Install failed: No physical iPhone connected**. Connect the phone and press **Install again**, which skips the build ([recover a failed deploy](WORKFLOWS.md#recover-a-failed-deploy)).
6. The retry counts in the same batch if it starts within 10 minutes of the last deploy finishing. The verdict then drops to one failure.

## Find a decision

- What can it do, and where? [Features](FEATURES.md)
- What does a word mean, and what is always true? [Domain](DOMAIN.md)
- What happens when I press this, cancel it, or it fails? [Workflows](WORKFLOWS.md)
- Where does this number, color or status come from? [Rules](RULES.md)
- What does each screen show? [Screens](SCREENS.md)
- Why does it work this way? [Decisions](DECISIONS.md)
- What is still open or odd? [Backlog](BACKLOG.md)

[Verification notes](../verification.md)
