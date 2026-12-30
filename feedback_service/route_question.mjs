// The question put to the user when it is unsure which session should take a new
// item: that item's own, or one already at work. Listed with the sessions'
// questions, so it is answered in the same place; see feedback_status.mjs for
// how long it stays open.
import { answersRoutingWithinMs, currentRound, openSession } from './feedback_status.mjs';

const ownSessionOption = { label: 'Its own session', description: 'Starts clean. Costs one more session.' };

/** Enough to tell one item from another on a button. */
const maxHeadlineLength = 90;

/** What an item is about, in the line that stands for it. */
function headlineOf({ summary, message, screenshotMarkup }) {
  const line = summary
    ?? message.split('\n').find((text) => text.trim())?.trim()
    ?? screenshotMarkup?.marks?.map(({ note }) => note).find(Boolean)
    ?? 'a screenshot';
  return line.length > maxHeadlineLength ? `${line.slice(0, maxHeadlineLength - 3).trimEnd()}...` : line;
}

/**
 * The choices for `candidates` of `{ claudeSession, note }`, each named by the
 * item of `all` (oldest first) that its session was started for.
 */
export function routeOptions(candidates, all) {
  const labels = new Set();
  return [ownSessionOption, ...candidates.flatMap(({ claudeSession, note }) => {
    const items = all.filter((feedback) => openSession(feedback)?.claudeSession === claudeSession);
    const first = items.find((feedback) => !openSession(feedback).hasJoined) ?? items[0];
    if (!first) return [];
    let label = `With: ${headlineOf(first)}`;
    // An answer names its option by label, so no two may share one.
    for (let count = 2; labels.has(label); count += 1) label = `With: ${headlineOf(first)} (${count})`;
    labels.add(label);
    return [{ label, description: note, claudeSession }];
  })];
}

/** An open routing question in the shape `GET /questions` lists a session's. */
export function questionOfRouting(feedback) {
  const { routing } = currentRound(feedback);
  return {
    // Filed under the feedback's own id, which no session shares.
    sessionId: feedback.id,
    id: routing.id,
    // The name a session of its own would have, by which Workbench finds the feedback.
    title: `Feedback ${feedback.id.slice(0, 8)}`,
    askedAt: routing.askedAt,
    defaultsAt: new Date(Date.parse(routing.askedAt) + answersRoutingWithinMs).toISOString(),
    context: routing.reason,
    questions: [{
      question: `Which session should fix "${headlineOf(feedback)}"?`,
      header: 'Route',
      multiSelect: false,
      options: routing.options.map(({ label, description }) => ({ label, description })),
    }],
    pictures: [],
  };
}
