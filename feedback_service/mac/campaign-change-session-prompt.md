## This feedback is a campaign's change

A campaign I started at level Improve filed it. The steps above apply, with
these on top:

- **Only `Flutter/workbench` can land.** If the fix needs another repo, commit
  nothing and resolve it saying so.
- **Do not widen it.** Build what the item says; file nothing.
- **It ships without asking me** only while reverting its commits would restore
  behavior and data. The message says when to ask first. If the work turns out
  to need a migration or server change, or to be irreversible or visible
  outside my devices, ask me with `AskUserQuestion` before you ship.
- **Do not change** the section **What this app is for** in the product guide
  unless I approved a build that shows it. Update the guide's other pages to
  what you built.
- **Measure before and after.** Replay the journeys whose `codePaths` you touch
  (`journeys/README.md`). Where a screen changes, attach before and after
  pictures and look at phone, narrow and wide. A resource figure that rises
  beyond normal variation, even within its limit, ships only if I say yes.
- The release train also checks the change: its repos, the guide section, the
  resource limits, and a reviewer's comparison of the screens. It sends the
  item back with what failed.
