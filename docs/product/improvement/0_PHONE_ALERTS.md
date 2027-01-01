# Iteration 0: alerts on the phone

Part of the [baseline](0_BASELINE.md). Blocked on the [Dashboard](0_DASHBOARD.md). [Overview](../IMPROVEMENT_ITERATION.md).

## You get

A red alert reaches your iPhone with Workbench closed. Pressing it opens the alert on the Dashboard.

## Behavior

| Case | Result |
| --- | --- |
| A red alert is raised | One notification: what, which app, and why, in a line |
| The same cause goes on | No repeat |
| It clears before you look | The notification is withdrawn where iOS allows |
| Amber alert | Dashboard only |
| Several at once | Grouped into one |

A switch on the Dashboard turns each kind off: Failed, Needs you.

## How

- The iPhone app registers its device token with the feedback service.
- Alerts are decided in one place. The Mac reports what it detects to the service, and the home server adds what it detects itself, such as backups, so a sleeping Mac does not silence them.
- The service sends through Apple's push service (APNs). The message holds no code, no diff and no personal data.
- The service also notices that the Mac has stopped reporting, and raises **Blind**.

## Not built yet

The home server does not read its own backup status, which its container
cannot see: a failed backup reaches the phone through the Mac's report, so not
while the Mac is asleep.

## Needs from you

An APNs key from your Apple Developer account, placed on the home server. It is a credential: the session asks and never creates or reads it beyond using it. Push needs a paid developer membership, which I have not checked. Without one, the session stops and asks.

## Acceptance

- With the app closed and the Mac asleep, a failed backup reaches the phone.
- One cause sends once across service and daemon restarts.
- A wrong or revoked key shows as an alert on the Dashboard, not silence.
- Nothing polls from the phone in the background.
