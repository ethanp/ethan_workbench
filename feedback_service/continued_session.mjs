// Whether the session that handed design-first feedback to the user goes on once
// they answer, instead of a new one that has to read everything again. Works on
// feedback as the service serves it, and on sessions as `claude agents` lists
// them, so it needs nothing of the server.

/**
 * Claude keeps what a session has read ready for an hour after its last request.
 * Later than this, going on costs as much as starting over.
 */
const staysReadyMs = 55 * 60 * 1000;

/** Workbench finds the feedback a question is about by this: what the session was started for. */
export const sessionNameOf = (feedback) => `Feedback ${feedback.id.slice(0, 8)}`;

/** The session last started for `feedback`, or undefined when none of `sessions` was. */
export const latestSessionOf = (feedback, sessions) => sessions
  .filter(({ name }) => name === sessionNameOf(feedback))
  .sort((a, b) => a.startedAt - b.startedAt)
  .at(-1);

/** Whether the session that has it handed it over for a review before, and was given the answer. */
export const isContinued = ({ claudeSession, supersededSessions = [] }) => supersededSessions.includes(claudeSession);

/** The answered review that waiting `feedback` goes on from, or undefined when it waits for another reason. */
export function answeredReview({ designFirst, claudeSession, reviews = [], conversation = [] }) {
  const review = reviews.at(-1);
  if (!designFirst || claudeSession || !review?.answeredAt) return undefined;
  // Resolved and reopened since: what it goes on from is a follow-up.
  return conversation.some(({ kind, at }) => kind === 'result' && at > review.answeredAt) ? undefined : review;
}

/**
 * The session of `sessions` that goes on with waiting `feedback`, or null for a
 * new one. It asked the review that was answered, still runs, is not in the middle
 * of a turn, and is recent enough. One that was stopped, as after it did not
 * respond to an answer, no longer runs, so it is never tried twice.
 * `lastRequestAt(session)` resolves to when it last asked the model something, in
 * milliseconds, or undefined.
 */
export async function sessionToContinue(feedback, { sessions, lastRequestAt, now }) {
  const review = answeredReview(feedback);
  const session = review && latestSessionOf(feedback, sessions);
  if (!session?.pid || session.status !== 'idle') return null;
  const requestedAt = await lastRequestAt(session);
  // The asker closed its turn after asking. An earlier session did not.
  const isAsker = requestedAt >= Date.parse(review.askedAt);
  return isAsker && now - requestedAt < staysReadyMs ? session : null;
}

/** What the session is told. The answer itself stays out, as every message of the user's does. */
export const tellOfAnswer = (feedback) =>
  'The user answered the review you asked for, and you go on with this item, in the same copy of the code. Read the ' +
  'answer with the feedback MCP\'s get_feedback, which also says which step the item is at now: Design, Build or Ship. ' +
  'Write a plan for that step with report_plan, do only that step as your instructions say, then end your turn.' +
  `\n\nFeedback id: ${feedback.id}`;
