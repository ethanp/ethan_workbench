// Which waiting feedback one session takes. Small new items of one app go
// together, since a session's start costs far more than one more small fix.
// Works on feedback as the service serves it, so it needs nothing of the server.

/** More would crowd one session, and fail together. */
export const maxBatchSize = 4;

/** The user is done sending for now once an app has been quiet this long. */
const quietForMs = 3 * 60 * 1000;

/** No item waits longer than this for others to join it. */
const heldAtMostMs = 10 * 60 * 1000;

/** Anything said about it, reviewed or tried before needs a session's whole attention. */
const canShareSession = ({ designFirst, startedAt, conversation = [] }) =>
  !designFirst && !startedAt && conversation.length === 0;

/** A phone's clock may be off. What it dates in the future is not held. */
const isWithin = (time, ms, now) => now >= time && now - time < ms;

/**
 * What the next session takes, or null while all that waits is held for more to
 * join it. `next` is what the service says comes next, and `open` all open
 * feedback, oldest first. An item that is held holds up nothing else.
 */
export function nextBatch(next, open, now) {
  const waiting = [next, ...open.filter(({ id, status }) => id !== next.id && status === 'waiting')];
  for (const feedback of waiting) {
    if (!canShareSession(feedback)) return [feedback];
    const batch = waiting.filter((other) => other.app === feedback.app && canShareSession(other)).slice(0, maxBatchSize);
    const lastSentAt = Math.max(...[next, ...open].filter(({ app }) => app === feedback.app).map(({ sentAt }) => Date.parse(sentAt)));
    const isHeld = batch.length < maxBatchSize
      && isWithin(lastSentAt, quietForMs, now)
      && isWithin(Date.parse(batch[0].sentAt), heldAtMostMs, now);
    if (!isHeld) return batch;
  }
  return null;
}
