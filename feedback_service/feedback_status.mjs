// Where a piece of feedback stands. This is the only place that decides it: the
// service serves the answer, and the session starter and the apps read it.
//
// Feedback is worked on in rounds. The first begins when it is sent, and each
// follow-up on a resolved item begins another. A round is what happened in it:
//
//   { sessions, designReview?, buildReview?, result? }
//
// and a session, which is one attempt by one Claude Code session:
//
//   { startedAt, claudeSession?, isIsolated?, progress?, stoppedAt?, endedAt?, end? }
//
// `claudeSession` is its short id in `claude agents`; only sessions that the
// starter began have one. `isIsolated` says it works in a copy of the code of
// its own. `stoppedAt` is when its turn ended with the feedback still open; it
// may go on from there. `end` is why it never will:
//   resolved     it closed the feedback
//   handedOver   it asked the user for a review
//   neverBegan   it ended, or was given up on, before it did anything
//   replaced     another session took the feedback over
import { unreadFollowUps } from './conversation.mjs';
import { servedProgress } from './session_progress.mjs';

export const shipIt = 'Ship it';

/** A session told of a follow-up as it stops has reported going on by then. */
const goesOnWithinMs = 2 * 60 * 1000;

/** A session silent for longer than this no longer keeps others from starting. */
const holdsQueueMs = 2 * 60 * 60 * 1000;

/** More would fail the same way, again and again, with nobody told. */
const maxFalseStarts = 3;

export const currentRound = ({ rounds }) => rounds.at(-1);

/** The session that has it, or undefined when none does. */
export function openSession(feedback) {
  const session = currentRound(feedback).sessions.at(-1);
  return session?.end ? undefined : session;
}

/**
 * Where design-first feedback is, or null for any other. `design`, `build` and
 * `ship` are a session's to do; `pick` and `review` wait for the user.
 */
export function designFirstStep(feedback) {
  if (!feedback.designFirst) return null;
  const { designReview, buildReview } = currentRound(feedback);
  if (buildReview) {
    if (!buildReview.answeredAt) return 'review';
    return buildReview.answer === shipIt ? 'ship' : 'build';
  }
  if (!designReview) return 'design';
  return designReview.answeredAt ? 'build' : 'pick';
}

/** The review the user has yet to answer, or null. */
export function openReview(feedback) {
  const { designReview, buildReview, result } = currentRound(feedback);
  const review = buildReview ?? designReview;
  return result || !review || review.answeredAt ? null : review;
}

/**
 *   waiting    for a session to start on it
 *   working    a session is on it
 *   stopped    its session ended without finishing, and only the user can say how to go on
 *   review     the user has a design to pick or a build to approve
 *   resolved
 */
export function statusOf(feedback, now) {
  const { sessions, result } = currentRound(feedback);
  if (result) return 'resolved';
  if (openReview(feedback)) return 'review';
  const session = sessions.at(-1);
  if (!session) return 'waiting';
  const wroteSince = (time) => unreadFollowUps(feedback).some(({ at }) => at > time);
  if (session.end) {
    const falseStarts = sessions.slice(-maxFalseStarts).filter(({ end }) => end === 'neverBegan').length;
    return falseStarts === maxFalseStarts && !wroteSince(session.startedAt) ? 'stopped' : 'waiting';
  }
  if (!session.stoppedAt) return 'working';
  // Its own session is told first. One that does not go on will not be.
  const isIdle = now - Date.parse(session.stoppedAt) > goesOnWithinMs;
  return isIdle && unreadFollowUps(feedback).length > 0 ? 'waiting' : 'stopped';
}

const isAwaitingBuildReview = (feedback) => designFirstStep(feedback) === 'review' && !currentRound(feedback).result;

/**
 * Whether no session may start while this one stands as it does. A session
 * with a copy of the code of its own never holds others up. One without leaves
 * its work in the shared checkout, where another would build on it and ship it.
 */
function holdsQueue(feedback, now) {
  const session = currentRound(feedback).sessions.at(-1);
  if (!session || session.isIsolated) return false;
  if (isAwaitingBuildReview(feedback)) return true;
  if (!['working', 'stopped'].includes(statusOf(feedback, now)) || session.end) return false;
  return now - Date.parse(session.progress?.updatedAt ?? session.startedAt) < holdsQueueMs;
}

/**
 * The queue of `all` feedback, given oldest first. `next` is what a new session
 * should take, or null when there is nothing or something holds the queue.
 * `blockedOn` maps the id of each item held up to
 * `{ id, isAwaitingReview, aheadCount }`: the one holding the queue, whether
 * that waits for the user's review, and how many others get a session first.
 */
export function queueOf(all, now) {
  const waiting = all.filter((feedback) => statusOf(feedback, now) === 'waiting');
  // Work the user has looked at goes on before anything new.
  const isReviewed = (feedback) => Boolean(currentRound(feedback).buildReview);
  const inOrder = [...waiting.filter(isReviewed), ...waiting.filter((feedback) => !isReviewed(feedback))];
  const holders = all.filter((feedback) => holdsQueue(feedback, now));
  const holder = holders.find(isAwaitingBuildReview) ?? holders[0];
  return {
    next: holder ? null : inOrder[0] ?? null,
    blockedOn: new Map(holder
      ? inOrder.map(({ id }, aheadCount) => [id, { id: holder.id, isAwaitingReview: isAwaitingBuildReview(holder), aheadCount }])
      : []),
  };
}

/**
 * Feedback as it is served: what was sent and said, and where the current round
 * stands. `status` is that of statusOf, or `blocked` for what waits behind another item.
 */
export function served(feedback, { now, blockedOn }) {
  const { rounds, ...sent } = feedback;
  const { sessions, designReview, buildReview, result } = currentRound(feedback);
  const status = statusOf(feedback, now);
  const session = openSession(feedback);
  return {
    ...sent,
    status: blockedOn ? 'blocked' : status,
    blockedOn,
    designFirstStep: designFirstStep(feedback) ?? undefined,
    designReview,
    buildReview,
    startedAt: sessions.find(({ end }) => end !== 'neverBegan')?.startedAt,
    claudeSession: session?.claudeSession,
    sessionStartedAt: session?.startedAt,
    progress: ['working', 'stopped'].includes(status) ? servedProgress(session?.progress, session?.stoppedAt) : undefined,
    resolvedAt: result?.at,
    resolution: result?.resolution,
    changeSummary: result?.changeSummary,
    hasBeforeScreenshot: result?.before ? true : undefined,
    hasAfterScreenshot: result?.after ? true : undefined,
  };
}
