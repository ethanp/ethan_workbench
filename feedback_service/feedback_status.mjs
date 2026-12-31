// Where a piece of feedback stands. This is the only place that decides it: the
// service serves the answer, and the session starter and the apps read it.
//
// Feedback is worked on in rounds. The first begins when it is sent, and each
// follow-up on a resolved item begins another. A round is what happened in it:
//
//   { sessions, routing?, reviews?, shipment?, joint?, result?, earlierResult? }
//
// `shipment` is what the session that shipped it left for the factory: `{ at,
// apps, resolution, changeSummary, preApprovalQuote?, before?, after?, landed? }`,
// `landed` being what the release train answered. The
// session ends with it. The factory lands, installs and resolves it, or takes
// the shipment back, and then another session is needed.
//
// A round with a result is resolved. A question its session asks afterwards
// takes the result back, as `earlierResult`, and reopens the round until the
// session resolves it again.
//
// `routing` is the question of which session takes a new item, asked when that is
// unsure: `{ id, askedAt, reason, options: [{ label, description,
// claudeSession? }], answeredAt?, answer? }`. The option without a session is one
// of the item's own, which is also what silence gets.
//
// `joint` says the item is worked on as one with another, `{ withId, at, reason?,
// isUnread? }`: it has no session of its own, the one on `withId` does its work,
// and it is resolved before that one is, or split off. `isUnread` until that
// session has been told. `withId` is never itself joined to a third.
//
// `reviews` is every time design-first feedback was handed to the user in that
// round, oldest first, each `{ kind: design | build, ... }` and, once answered,
// with the answer. None is dropped when a later one is asked, so what was shown
// and decided can be looked up again.
//
// and a session, which is one attempt by one Claude Code session:
//
//   { startedAt, claudeSession?, isIsolated?, hasJoined?, joinReason?, isUnread?,
//     progress?, stoppedAt?, stopRequestedAt?, interruptRequestedAt?, endedAt?, end? }
//
// `claudeSession` is its short id in `claude agents`; only sessions that the
// starter began have one. `isIsolated` says it works in a copy of the code of
// its own, or in one it shares with the session's other items. `hasJoined` says
// the session was at work on something else when it was given this, and `isUnread`
// that it has yet to read it. `stoppedAt` is when its turn ended with the feedback still open; it
// may go on from there. `stopRequestedAt` is when the user asked to have it
// stopped, which the Mac then does. `interruptRequestedAt` is when the user asked
// to have what it runs cut off so it reads their follow-up now; the Mac stops it
// and continues the same session. `end` is why it never will:
//   resolved     it closed the feedback
//   joined       the item became one work with another, whose session does it
//   handedOver   it asked the user for a review
//   shipped      it left a finished change to the factory
//   neverBegan   it ended, or was given up on, before it did anything
//   replaced     another session took the feedback over, or it was stopped for
//                another item it shared
//   handedBack   it was given this while at work on something else, and did not take it
//   takenBack    it was given this while at work on something else, and the user took
//                it back before it was read; that session goes on with the rest
//   stoppedByUser
import { unreadFollowUps, withPickUps } from './conversation.mjs';
import { servedProgress } from './session_progress.mjs';

export const shipIt = 'Ship it';

/** A session told of a follow-up as it stops has reported going on by then. */
const goesOnWithinMs = 2 * 60 * 1000;

/** A session silent for longer than this no longer keeps others from starting. */
const holdsQueueMs = 2 * 60 * 60 * 1000;

/** Long enough to tap an answer, short enough that an item never sits. */
export const answersRoutingWithinMs = 2 * 60 * 1000;

/** More would fail the same way, again and again, with nobody told. */
const maxFalseStarts = 3;

export const currentRound = ({ rounds }) => rounds.at(-1);

/** The session that has it, or undefined when none does. */
export function openSession(feedback) {
  const session = currentRound(feedback).sessions.at(-1);
  return session?.end ? undefined : session;
}

/** Every review of the feedback, oldest first. */
export const allReviews = ({ rounds }) => rounds.flatMap(({ reviews = [] }) => reviews);

/** The designs last handed over: a pick among them holds through later rounds. */
export const designReviewOf = (feedback) => allReviews(feedback).findLast(({ kind }) => kind === 'design');

/** What was last built and handed over in this round, unless designs were drawn since. */
export function buildReviewOf(feedback) {
  const review = currentRound(feedback).reviews?.at(-1);
  return review?.kind === 'build' ? review : undefined;
}

/**
 * Where design-first feedback is, or null for any other. `design`, `build` and
 * `ship` are a session's to do; `pick` and `review` wait for the user.
 */
export function designFirstStep(feedback) {
  if (!feedback.designFirst) return null;
  const buildReview = buildReviewOf(feedback);
  if (buildReview) {
    if (!buildReview.answeredAt) return 'review';
    return buildReview.answer === shipIt ? 'ship' : 'build';
  }
  const designReview = designReviewOf(feedback);
  if (!designReview) return 'design';
  return designReview.answeredAt ? 'build' : 'pick';
}

/** The review the user has yet to answer, or null. */
export function openReview(feedback) {
  const { result } = currentRound(feedback);
  const review = buildReviewOf(feedback) ?? designReviewOf(feedback);
  return result || !review || review.answeredAt ? null : review;
}

/** A follow-up makes it an item for a session of its own, whatever was asked. */
const isFollowedUp = ({ conversation = [] }) => conversation.some(({ kind }) => kind === 'followUp');

/** The routing question the user can still answer, or null. */
export function openRouting(feedback, now) {
  const { routing, sessions, result } = currentRound(feedback);
  const isOpen = routing && !routing.answeredAt && !result && sessions.length === 0 && !isFollowedUp(feedback)
    && now - Date.parse(routing.askedAt) < answersRoutingWithinMs;
  return isOpen ? routing : null;
}

/**
 * For feedback that was asked about and no longer is, `{ claudeSession? }`: the
 * session the user picked, or none for one of its own. Else undefined.
 */
function settledRoute(feedback, now) {
  const { routing } = currentRound(feedback);
  if (!routing || openRouting(feedback, now)) return undefined;
  const picked = isFollowedUp(feedback) ? undefined : routing.options.find(({ label }) => label === routing.answer);
  return { claudeSession: picked?.claudeSession };
}

/**
 *   waiting    for a session to start on it
 *   working    a session is on it, or the factory is finishing what one shipped
 *   stopped    its session ended without finishing, or the user stopped it or took it
 *              back, and only the user can say how to go on
 *   review     the user has a design to pick or a build to approve
 *   resolved
 */
export function statusOf(feedback, now) {
  const { sessions, result, shipment } = currentRound(feedback);
  if (result) return 'resolved';
  if (openReview(feedback)) return 'review';
  // Also with an unread follow-up: the factory sends it back when it gets there.
  if (shipment) return 'working';
  // Never stopped or waiting itself: where the work stands is the other's to say.
  if (currentRound(feedback).joint) return 'working';
  const session = sessions.at(-1);
  if (!session) return 'waiting';
  const wroteSince = (time) => unreadFollowUps(feedback).some(({ at }) => at > time);
  if (['stoppedByUser', 'takenBack'].includes(session.end)) {
    // By when it was written, not whether it was read: the dying session may have.
    const followedUp = feedback.conversation?.some(({ kind, at }) => kind === 'followUp' && at > session.stopRequestedAt);
    return followedUp ? 'waiting' : 'stopped';
  }
  if (session.end) {
    const falseStarts = sessions.slice(-maxFalseStarts).filter(({ end }) => end === 'neverBegan').length;
    return falseStarts === maxFalseStarts && !wroteSince(session.startedAt) ? 'stopped' : 'waiting';
  }
  if (!session.stoppedAt) return 'working';
  // Its own session is told first. One that does not go on will not be.
  const isIdle = now - Date.parse(session.stoppedAt) > goesOnWithinMs;
  return isIdle && unreadFollowUps(feedback).length > 0 ? 'waiting' : 'stopped';
}

/**
 * Whether the session has its change made and is committing, shipping and
 * confirming it: it has run a command that ships since it last changed code.
 * What it reads or runs after that, such as checking the deploys, is part of it.
 */
function isShipping(session) {
  const last = session?.progress?.spans?.findLast(({ activity }) => ['changing', 'shipping'].includes(activity));
  return last?.activity === 'shipping';
}

/**
 * Whether the session on it holds one of the factory's session bays: from when it
 * starts until it ships, asks for a review or stops.
 */
export const holdsBay = (feedback, now) => statusOf(feedback, now) === 'working' && Boolean(openSession(feedback)?.claudeSession);

/**
 * Whether what the session on it runs may be cut off for a follow-up. Not while
 * it ships, which would leave a push or an install half done, and not before it
 * has read this item, when what runs is for another one.
 */
export function canInterrupt(feedback, now) {
  const session = openSession(feedback);
  return holdsBay(feedback, now) && !session.isUnread
    && !session.stopRequestedAt && session.progress?.spans?.at(-1)?.activity !== 'shipping';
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
  // One the user stopped left its work there too.
  const hasLeftWork = !session.end || session.end === 'stoppedByUser';
  if (!['working', 'stopped'].includes(statusOf(feedback, now)) || !hasLeftWork) return false;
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
  // One the user is being asked about waits for that, and holds nothing up.
  const waiting = all.filter((feedback) => statusOf(feedback, now) === 'waiting' && !openRouting(feedback, now));
  // Work the user has looked at goes on before anything new.
  const isReviewed = (feedback) => Boolean(currentRound(feedback).reviews?.some(({ answeredAt }) => answeredAt));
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
 * For feedback given to a session already at work, `{ id, isUnread, reason? }`: the
 * item of `all` that the same session is on, whether it has yet to read this one,
 * and why it went there.
 * Of several, one it has not finished with, the one it last reported on.
 */
function sharedSessionOf(feedback, all) {
  const session = openSession(feedback);
  if (!session?.hasJoined) return undefined;
  const [closest] = all
    .filter(({ id }) => id !== feedback.id)
    .flatMap((other) => {
      const ownTurn = other.rounds.flatMap(({ sessions }) => sessions).findLast(({ claudeSession, isUnread, end }) =>
        claudeSession === session.claudeSession && !isUnread && !['handedBack', 'neverBegan', 'replaced'].includes(end));
      return ownTurn ? [{ id: other.id, isOpen: !ownTurn.end, reportedAt: ownTurn.progress?.updatedAt ?? ownTurn.startedAt }] : [];
    })
    .sort((a, b) => b.isOpen - a.isOpen || b.reportedAt.localeCompare(a.reportedAt));
  return closest && { id: closest.id, isUnread: session.isUnread === true, reason: session.joinReason };
}

/** The session that last worked on it in its current or an earlier round. */
const workedInSessionOf = ({ rounds }) => rounds.flatMap(({ sessions }) => sessions)
  .findLast(({ claudeSession }) => claudeSession)?.claudeSession;

/** Shown until the session that was given it while at work begins on it. */
const notReadYet = ({ startedAt }) => ({ step: 'Given to a session already at work, which reads it next', updatedAt: startedAt });

/** The session whose progress is served with the item, when one's is. */
function sessionShownLive(feedback, status) {
  const session = openSession(feedback);
  if (session?.isUnread || status === 'working') return session;
  if (status !== 'stopped') return undefined;
  const last = currentRound(feedback).sessions.at(-1);
  return session ?? (last?.end === 'stoppedByUser' ? last : undefined);
}

/**
 * The sessions of every round that wrote a plan, said something or did something,
 * oldest first, but for the one whose progress is served with the item. Together
 * with that one they are the item's work record.
 */
export function pastSessions(feedback, status) {
  const shownLive = sessionShownLive(feedback, status);
  return feedback.rounds.flatMap(({ sessions }) => sessions).filter((session) => {
    const { plan = [], diary = [], spans = [] } = session.progress ?? {};
    return session !== shownLive && plan.length + diary.length + spans.length > 0;
  });
}

/** The sessions that handed it to the user for a review, and that another has since taken over from. */
const supersededSessions = ({ rounds }) => rounds.flatMap(({ sessions }) => sessions).slice(0, -1)
  .flatMap(({ end, claudeSession }) => (end === 'handedOver' && claudeSession ? [claudeSession] : []));

function shipmentOf({ shipment }) {
  if (!shipment) return undefined;
  const { at, apps, resolution, changeSummary, landed } = shipment;
  return { at, apps, resolution, changeSummary, landed };
}

/**
 * Feedback as it is served: what was sent and said, and where the current round
 * stands. `status` is that of statusOf, or `blocked` for what waits behind another item.
 * `all` is every piece of feedback, which `sharedSession` is found in.
 */
export function served(feedback, { now, blockedOn, all = [] }) {
  const { rounds, ...sent } = feedback;
  const { sessions, result, joint } = currentRound(feedback);
  const status = statusOf(feedback, now);
  const session = openSession(feedback);
  const stoppedByUser = status === 'stopped' && sessions.at(-1).end === 'stoppedByUser' ? sessions.at(-1) : undefined;
  const takenBack = status === 'stopped' && sessions.at(-1).end === 'takenBack' ? sessions.at(-1) : undefined;
  const shownLive = sessionShownLive(feedback, status);
  const reviews = allReviews(feedback);
  const interruptible = canInterrupt(feedback, now);
  // Moot once the session has read the follow-up, or has stopped by itself.
  const interruptRequestedAt = status === 'working' && session && unreadFollowUps(feedback).length > 0
    ? session.interruptRequestedAt
    : undefined;
  const superseded = supersededSessions(feedback);
  return {
    ...sent,
    conversation: withPickUps(sent.conversation, reviews.map(({ answeredAt }) => answeredAt)),
    status: blockedOn ? 'blocked' : status,
    // Beside the status, not one of them: an app installed before this knows no
    // more statuses, and would fail to read the whole list.
    isShipping: status === 'working' && session && !session.isUnread && isShipping(session) ? true : undefined,
    holdsBay: holdsBay(feedback, now) ? true : undefined,
    // For the factory, which finishes it: pictures are served on their own.
    shipment: result ? undefined : shipmentOf(currentRound(feedback)),
    // When its session let go of its bay, kept once resolved.
    shippedAt: result ? result.shippedAt : currentRound(feedback).shipment?.at,
    blockedOn,
    sharedSession: sharedSessionOf(feedback, all),
    joint,
    // For the Mac: what was decided about an item the user was asked about.
    route: status === 'waiting' ? settledRoute(feedback, now) : undefined,
    designFirstStep: designFirstStep(feedback) ?? undefined,
    designReview: designReviewOf(feedback),
    buildReview: buildReviewOf(feedback),
    reviews: reviews.length > 0 ? reviews : undefined,
    startedAt: sessions.find(({ end }) => !['neverBegan', 'handedBack', 'takenBack'].includes(end))?.startedAt,
    hasHadSession: sessions.length > 0 ? true : undefined,
    isNewToSession: session?.isUnread,
    claudeSession: session?.claudeSession,
    // Which session slot it took, also once resolved: items sharing one took no other.
    workedInSession: workedInSessionOf(joint ? all.find(({ id }) => id === joint.withId) ?? feedback : feedback),
    supersededSessions: superseded.length > 0 ? superseded : undefined,
    sessionStartedAt: session?.startedAt,
    progress: session?.isUnread ? servedProgress(notReadYet(session)) : servedProgress(shownLive?.progress, shownLive?.stoppedAt ?? shownLive?.endedAt),
    pastSessionCount: pastSessions(feedback, status).length || undefined,
    // Only a session the starter began has an id to stop it by.
    canStop: holdsBay(feedback, now) && !session.stopRequestedAt ? true : undefined,
    stopRequestedAt: session?.stopRequestedAt,
    canInterrupt: interruptible ? true : undefined,
    interruptRequestedAt,
    // For the Mac: asked for, and nothing is shipping right now.
    isInterruptDue: interruptRequestedAt && interruptible ? true : undefined,
    stoppedByUserAt: stoppedByUser?.endedAt,
    takenBackAt: takenBack?.endedAt,
    resolvedAt: result?.at,
    resolution: result?.resolution,
    changeSummary: result?.changeSummary,
    hasBeforeScreenshot: result?.before ? true : undefined,
    hasAfterScreenshot: result?.after ? true : undefined,
  };
}
