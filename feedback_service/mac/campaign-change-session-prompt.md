## This feedback is a campaign's change

A campaign at level Improve or Campaign filed it, which I started or, for an
idle cycle, the factory did. The steps above apply, with these on top:

- **Read `get_campaign`** with the campaign id at the end before you plan: what I
  said to the campaign since holds for this change too.
- **Only `Flutter/workbench` can land**, an idle cycle aside. If the fix needs
  another repo, commit nothing and resolve it saying so.
- **An idle cycle's change** (`get_campaign` says so) differs in three ways:
  - It lands in the repo of the app it is about, `Flutter/<app>`, and no other.
  - It **always asks me before it ships**, once it is built and checked: what
    changed, the figure before and after on the same data, and pictures when it
    shows on screen. On a no, ship nothing and resolve it saying so. If the
    figure did not improve, or another got worse, do not ask: ship nothing.
  - Behavior stays the same unless the question says how it changed. Replay
    journeys only in Workbench, and only those whose code you touched. It gets
    no evaluation session: the factory reads the figure again after a week.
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
- **When it is design first**, its five designs differ in substance: what is on
  the first screen, how parts connect, what the app does for me. One of them
  removes steps or surface. Each picture shows the design at phone, narrow and
  wide size side by side, and each `idea` gives the steps the affected tasks take
  in it, what it serves and strains in **What this app is for**, and what that
  section would say differently. Say in `need` which one you recommend and why.
- The release train also checks the change: its repos, the guide section, the
  resource limits, and a reviewer's comparison of the screens. It sends the
  item back with what failed.
