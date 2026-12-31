// Feedback the user asked to see designed before it is built. It passes two
// reviews: the user picks one of several designs, then says whether what was
// built may ship. No session has to stay alive while a review is open: the
// answer is kept with the feedback, and the session that asked goes on from it, or
// a new one.
import { buildReviewOf, openReview } from './feedback_status.mjs';

export const designCount = 5;

/** An open review in the shape `GET /questions` lists a session's question. */
export function questionOfReview(feedback) {
  const review = openReview(feedback);
  const isOfBuild = Boolean(buildReviewOf(feedback));
  return {
    // Filed under the feedback's own id, which no session shares.
    sessionId: feedback.id,
    id: review.id,
    // The name its sessions have, by which Workbench finds the feedback.
    title: `Feedback ${feedback.id.slice(0, 8)}`,
    askedAt: review.askedAt,
    context: review.context,
    questions: [{
      question: review.question,
      header: isOfBuild ? 'Review' : 'Design',
      multiSelect: false,
      options: review.options,
      stepsHeldUp: isOfBuild ? 1 : 3,
    }],
    pictures: review.pictures.map(({ label, option }) => ({ label, prompt: 0, ...(option ? { option } : {}) })),
  };
}
