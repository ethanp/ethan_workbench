# Iteration 3: Improve

**Replaced** on January 1, 2027 by [campaigns on a schedule](../RULES.md#campaigns): the owner got little use out of campaigns that chose and built by themselves, and wanted a list for each repo to choose from. Kept for what was learned.

[Overview](../IMPROVEMENT_ITERATION.md). Built on January 1, 2027, on [iteration 2](2_OBSERVE.md).

## What changed in building it

| Designed | Built | Why |
| --- | --- | --- |
| Any app in scope | Workbench and the factory only (your answer) | Only they have journeys, so only there can the checks below run |
| A `choose` session files the work | The service files it from the investigation's ranking | The investigation already judged what is worth it; a second session would reread it |
| `PUT /feedback/<id>` takes `blockedOn` | Not needed | The service files the change and its blocked evaluation in one write |
| With Claude's limits short, nothing new is filed | It is filed, and no session starts; the campaign says why | Room is read only while an item waits |
| Resources measured before and after | After, against main's limits | The limits come from the baseline; a before run would double the wait. A rise within them is the change session's to ask about |

## You get

The campaign files the work it chose, it ships, and you read what changed with a before and after.

## What ships without you

Your choice, January 1, 2027: **everything reversible**, visible changes included.

| Change | What happens |
| --- | --- |
| Fix, speed, tooling, tests, reversible visible change | Ships, then is shown with before and after |
| Consequential design choice (information architecture, navigation, a feature removed, a change to what the app is for) | Filed **Design first**, with the guide change beside each design: you pick and approve |
| Irreversible, security-sensitive, personal data, anything visible outside your devices | Asks you a question first, however small |

A change is reversible when reverting its commits restores the behavior and the data. The choosing step records which row applies and why; a migration or server change is never in the first row.

## Flow

1. A `choose` step takes the highest opportunities that are worth their cost and files each as a `change` item with the opportunity's evidence in its message.
2. An `evaluate` step is filed blocked on that item. It reruns the journeys the change affects.
3. It missed its aim (less effort, or a better screen), or made another task, a size or a screen's looks worse: the opportunity reads **Did not work**, with why. It is not retried, and a visible change is proposed for revert in the account.

Every `change` item updates the guide's pages in the same change ([what needs approval](../IMPROVEMENT_ITERATION.md#design-choices-and-the-gestalt)).

Items can be filed already blocked: `PUT /feedback/<id>` takes `blockedOn`, so a step cannot start in the gap between filing and blocking.

## Limits the factory checks

| Limit | Where |
| --- | --- |
| Only a campaign that is `running` files items | Service |
| Only repos in scope | Release train, from the change itself |
| A design-first item without an approved build does not land | Release train |
| **What this app is for** does not change without an approved build | Release train |
| A campaign step cannot create a campaign or change its limits or scope | Service |
| No change lands over an app's [resource limits](../IMPROVEMENT_ITERATION.md#performance-and-resources) | Release train, from measured before and after |
| At most 3 open items per campaign | Service |
| Not a repeat of an open item or a dismissed or failed opportunity | Service, on the opportunity's fingerprint; the choosing step also reads them |

The train checks are new. Today the design review is enforced when a session calls ship, not by the train, and session settings let a session run the train's ship command itself.

These stop mistakes. A session set on evading them still could, having the service password.

## Rule change

[Design here, then file feedback](../IMPROVEMENT_ITERATION.md#decided) gains one exception: a campaign you started may file items within its scope and limits. Added on January 1, 2027.

## Dismiss and undo

**Dismiss** on an opportunity stops its item and is remembered with your reason. **Revert** on a shipped one files an item that reverts those commits.

## Acceptance

- A campaign scoped to Workbench cannot land a change to `finances`.
- A dismissed opportunity is not filed again by a later campaign.
- A change that edits **What this app is for** without approval does not land.
- After a change ships, the guide describes the new behavior.
- A planted change that doubles memory or keeps a ticker running does not land.
- A change runs no test or journey it cannot affect, and none already passed on the same inputs.
- A visible change has before and after renders at phone, narrow and wide sizes, reviewed before it lands.
- A planted overflow or misalignment at the narrow size fails that review.
- An evaluation never starts before its change is installed.
- With Claude's limits short or unreadable, nothing new is filed and the campaign says so.
