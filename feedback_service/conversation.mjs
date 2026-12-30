// What the user and Claude said about a piece of feedback after it was sent,
// kept with it, oldest first:
//
//   { id, at, from: 'user' | 'claude', text, kind?, isRead?, pickedUpAt?, pictures? }
//
// `kind` is `followUp` for what the user sent from Workbench, which a session
// has to be told of and which has `isRead` once one was; and `result` for what
// an earlier session did, before a follow-up reopened the feedback. `pictures`
// are `{ label, file, markedFile?, markup? }`, with files as
// FeedbackStore.picture takes them.
//
// `isRead` is false on what no session has been told of: a follow-up, or an
// answer to a review, which the session that asked is no longer there to hear.
// `pickedUpAt` is when one was. What was typed or answered in the session itself
// has neither.
import { randomUUID } from 'node:crypto';

/** An answer given in Workbench is also reported by the session it reached. */
const sameAnswerWithinMs = 2 * 60 * 1000;

const withoutPictureLinks = (text) => text.replace(/!\[[^\]]*\]\([^)\n]*\)/g, '').trim();

export function withMessage(conversation = [], { id = randomUUID(), at = new Date().toISOString(), text, ...rest }) {
  return [...conversation, { id, at, text: withoutPictureLinks(text), ...rest }].sort((a, b) => a.at.localeCompare(b.at));
}

/** Leaves out a question Claude's last message already asked, and an exchange told twice. */
export function withExchange(conversation = [], { question, askedAt, pictures, answer, at = new Date().toISOString(), isRead }) {
  const asked = withoutPictureLinks(question);
  const isKept = conversation.some((message, index) =>
    message.from === 'user' && message.text === answer.trim()
    && Math.abs(Date.parse(at) - Date.parse(message.at)) < sameAnswerWithinMs
    && conversation.slice(0, index).some(({ from, text }) => from === 'claude' && text.includes(asked)));
  if (isKept) return conversation;
  const last = conversation.at(-1);
  const isAsked = last?.from === 'claude' && last.text.endsWith(asked);
  return withMessage(
    isAsked ? conversation : withMessage(conversation, { from: 'claude', text: question, at: askedAt ?? at, pictures }),
    { from: 'user', text: answer, at, ...(isRead === undefined ? {} : { isRead }) },
  );
}

/** What the user added that no session has been told of yet. */
export const unreadFollowUps = ({ conversation = [] }) =>
  conversation.filter(({ kind, isRead }) => kind === 'followUp' && !isRead);

/**
 * The conversation as served: each message of the user's with `pickedUpAt`, when
 * a session got it, or `isAwaitingPickUp`. With neither, it was read and nothing
 * recorded when, as on feedback from before that was kept. `reviewAnswers` is
 * when each review was answered, which tells an old answer to one from what was
 * said straight to a session.
 */
export const withPickUps = (conversation, reviewAnswers) => conversation?.map((message) => {
  const { from, kind, isRead, pickedUpAt, at } = message;
  if (from !== 'user' || pickedUpAt) return message;
  if (isRead === false || (kind === 'followUp' && !isRead)) return { ...message, isAwaitingPickUp: true };
  return kind === 'followUp' || isRead || reviewAnswers.includes(at) ? message : { ...message, pickedUpAt: at };
});

/**
 * Whether the user wrote `quote` in a follow-up of the current round: since the
 * last result, when it has been reopened. Only the user can send a follow-up, so
 * this is what a session cannot make up to approve its own work.
 */
export function isInFollowUpOfThisRound({ conversation = [] }, quote) {
  if (typeof quote !== 'string' || !quote.trim()) return false;
  return conversation
    .slice(conversation.findLastIndex(({ kind }) => kind === 'result') + 1)
    .some(({ kind, text }) => kind === 'followUp' && text.includes(quote.trim()));
}

/** What a session is told when it is continued after being interrupted. */
export const tellOfInterrupt =
  'The user stopped what you were doing so that you read their follow-up now. Whatever command was running was cut off: ' +
  'check what it left before you run it again. Read the follow-up with the feedback MCP\'s get_feedback, do what it asks, ' +
  'then carry on with the job.';

/** A question as listed under /questions, as Claude would say it. */
export function spokenQuestion({ header, question }) {
  const requestStart = question.indexOf('\n\n');
  if (!['Permission', 'Plan'].includes(header) || requestStart < 0) return question;
  return `${header === 'Plan' ? 'Proposed this plan:' : 'Asked for permission:'}${question.slice(requestStart)}`;
}
