import { randomUUID } from 'node:crypto';
import { mkdir, readFile, readdir, rename, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { unreadFollowUps, withExchange, withMessage } from './conversation.mjs';
import { currentRound, openReview, openSession } from './feedback_status.mjs';
import { planAfter, progressAfter } from './session_progress.mjs';

/** Work cannot be handed over before the session has read what the user added. */
export class UnreadFollowUp extends Error {
  status = 409;

  constructor() {
    super('The user added a follow-up. Read it with get_feedback and do what it asks first');
  }
}

/** Said for a follow-up that is only pictures. */
const picturesOnly = 'See the pictures.';

/**
 * Feedback on disk, one folder each: `<id>/feedback.json`, plus
 * `<id>/screenshot.png` when one was sent and `<id>/marked_screenshot.png` when
 * the user marked it, `<id>/review_*` for the pictures of its reviews and
 * `<id>/message_*` for those of its conversation, and `<id>/result_<round>_*` for
 * those of each round's fix. What feedback.json holds is described in
 * feedback_status.mjs and conversation.mjs. A folder without feedback.json is a
 * save that never finished and does not count as feedback.
 */
export class FeedbackStore {
  // Settles when the latest change has been written.
  #changes = Promise.resolve();

  constructor(root) {
    this.root = root;
  }

  /** Keeps the first save of an id, so a sender that missed the reply can send again. */
  async save(feedback, screenshot, markedScreenshot) {
    if (await this.find(feedback.id)) return;
    await mkdir(join(this.root, feedback.id), { recursive: true });
    if (screenshot) await writeFile(this.#screenshotPath(feedback.id), screenshot);
    if (markedScreenshot) await writeFile(this.#markedScreenshotPath(feedback.id), markedScreenshot);
    await this.#write({ ...feedback, rounds: [{ sessions: [] }] });
  }

  /** Oldest first. */
  async all() {
    const folders = await readdir(this.root, { withFileTypes: true });
    const found = await Promise.all(
      folders.filter((entry) => entry.isDirectory()).map((entry) => this.find(entry.name)),
    );
    return found.filter(Boolean).sort((a, b) => a.sentAt.localeCompare(b.sentAt));
  }

  async find(id) {
    const json = await readOrNull(join(this.root, id, 'feedback.json'));
    return json && JSON.parse(json);
  }

  screenshotOf(id) {
    return readOrNull(this.#screenshotPath(id));
  }

  markedScreenshotOf(id) {
    return readOrNull(this.#markedScreenshotPath(id));
  }

  /** A session takes it, now, from any that had it. */
  start(id, { claudeSession, isIsolated } = {}) {
    const startedAt = new Date().toISOString();
    return this.#updateRound(id, (feedback) => ({
      sessions: [...sessionsEnded(feedback, 'replaced'), { startedAt, claudeSession, isIsolated }],
    }));
  }

  /** Its session is over, or cannot start, and had done nothing. */
  neverBegan(id) {
    return this.#updateRound(id, (feedback) => ({ sessions: sessionsEnded(feedback, 'neverBegan') }));
  }

  /**
   * Hands design-first feedback to the user. `kind` is `design` or `build`;
   * asking again replaces that review, and new designs drop any build review.
   * `pictures` are `{ label, option?, bytes }`.
   */
  async askReview(id, kind, { question, context, options, pictures }) {
    const reviewId = randomUUID();
    const kept = [];
    for (const [index, { label, option, bytes }] of pictures.entries()) {
      const file = `review_${reviewId}_${index}`;
      await writeFile(join(this.root, id, file), bytes);
      kept.push({ label, option, file });
    }
    const review = { id: reviewId, askedAt: new Date().toISOString(), question, context, options, pictures: kept };
    return this.#updateRound(id, (feedback) => {
      if (unreadFollowUps(feedback).length > 0) throw new UnreadFollowUp();
      const { designReview } = currentRound(feedback);
      // Shown beside what was built, to compare them.
      const picked = designReview?.pictures.find(({ option }) => option && option === designReview.answer);
      return {
        ...(kind === 'design'
          ? { designReview: review, buildReview: undefined }
          : { buildReview: { ...review, pictures: [...(picked ? [{ label: 'The design you picked', file: picked.file }] : []), ...kept] } }),
        sessions: sessionsEnded(feedback, 'handedOver'),
      };
    });
  }

  /** Null when that review is no longer open. */
  async answerReview(id, reviewId, answer) {
    let isTaken = false;
    const updated = await this.#update(id, (feedback) => {
      const review = openReview(feedback);
      if (review?.id !== reviewId) return {};
      isTaken = true;
      const answeredAt = new Date().toISOString();
      return {
        ...reviewAnswered(feedback, answer, answeredAt),
        conversation: withExchange(feedback.conversation, { ...exchangeOf(feedback, answer), answer, at: answeredAt }),
      };
    });
    return isTaken ? updated : null;
  }

  /**
   * Keeps what a session heard from the user or told them. Text of Claude's is
   * the reply it ended a turn with: kept when it answers the user or leaves the
   * feedback open, since otherwise the resolution or the review says the same.
   */
  say(id, { from, text, question }) {
    return this.#update(id, (feedback) => {
      const { conversation = [] } = feedback;
      if (question) return { conversation: withExchange(conversation, { question, answer: text }) };
      const isDue = from === 'user' || conversation.at(-1)?.from === 'user' || text.endsWith('?')
        || !(currentRound(feedback).result || openReview(feedback));
      return isDue ? { conversation: withMessage(conversation, { from, text }) } : {};
    });
  }

  /**
   * Adds what the user has to say since, with `pictures` of
   * `{ bytes, markedBytes?, markup? }`. Repeating a `messageId` changes nothing.
   * It answers an open review, and begins another round of resolved feedback,
   * whose result then becomes part of the conversation.
   */
  async followUp(id, messageId, { at, text, pictures }) {
    const kept = [];
    for (const [index, { bytes, markedBytes, markup }] of pictures.entries()) {
      const file = `message_${messageId}_${index}`;
      await writeFile(join(this.root, id, file), bytes);
      if (markedBytes) await writeFile(join(this.root, id, `${file}_marked`), markedBytes);
      kept.push({
        label: pictures.length === 1 ? 'Picture' : `Picture ${index + 1}`,
        file,
        ...(markedBytes ? { markedFile: `${file}_marked` } : {}),
        ...(markup ? { markup } : {}),
      });
    }
    const message = { id: messageId, at, from: 'user', kind: 'followUp', text: text || picturesOnly, ...(kept.length ? { pictures: kept } : {}) };
    return this.#update(id, (feedback) => {
      const { conversation = [] } = feedback;
      if (conversation.some((said) => said.id === messageId)) return {};
      const review = openReview(feedback);
      if (review) {
        const { question, askedAt, pictures: shown } = exchangeOf(feedback, message.text);
        const asked = withMessage(conversation, { from: 'claude', text: question, at: askedAt, pictures: shown });
        return { ...reviewAnswered(feedback, message.text, at), conversation: withMessage(asked, message) };
      }
      const { result, designReview } = currentRound(feedback);
      if (result) {
        return {
          conversation: withMessage(withMessage(conversation, resultAsMessage(result)), message),
          // A design that was picked still holds; it is changed, not drawn anew.
          rounds: [...feedback.rounds, { sessions: [], designReview }],
        };
      }
      return { conversation: withMessage(conversation, message) };
    });
  }

  /** A session was told of these follow-ups. */
  read(id, messageIds) {
    return this.#update(id, ({ conversation = [] }) => ({
      conversation: conversation.map((message) => (messageIds.includes(message.id) ? { ...message, isRead: true } : message)),
    }));
  }

  /** `file` is as a review, a result or a message of the conversation names it. */
  picture(id, file) {
    return readOrNull(join(this.root, id, file));
  }

  /**
   * What the session on it reports. What is left out stays as it was. Nothing
   * changes when no session has it: one that handed it over or closed it still
   * reports its own end.
   */
  progress(id, { hasStopped, ...report }) {
    return this.#update(id, (feedback) => {
      const session = openSession(feedback);
      if (!session) return {};
      const now = new Date().toISOString();
      return withSession(feedback, {
        progress: progressAfter(session.progress, report, now),
        stoppedAt: hasStopped ? now : undefined,
      });
    });
  }

  /** The steps the session on it means to take, and how many of them it has. */
  plan(id, { steps, done }) {
    return this.#update(id, (feedback) => {
      const session = openSession(feedback);
      if (!session) return {};
      const now = new Date().toISOString();
      const progress = session.progress ?? progressAfter(undefined, { step: 'Planning' }, now);
      return withSession(feedback, {
        progress: { ...progress, updatedAt: now, plan: planAfter(progress.plan, { steps, done }, now) },
      });
    });
  }

  /**
   * Closes it with what was done. `pictures` holds optional `before` and `after`
   * PNGs of the fix. Resolving again rewrites the note, its summary and any picture
   * given, and keeps when it was first resolved.
   */
  async resolve(id, resolution, { changeSummary, before, after } = {}) {
    const found = await this.find(id);
    if (!found) return null;
    if (unreadFollowUps(found).length > 0) throw new UnreadFollowUp();
    const kept = {};
    for (const [moment, bytes] of Object.entries({ before, after })) {
      if (!bytes) continue;
      kept[moment] = `result_${found.rounds.length - 1}_${moment}`;
      await writeFile(join(this.root, id, kept[moment]), bytes);
    }
    return this.#updateRound(id, (feedback) => {
      // Again, for one that came while the pictures were being written.
      if (unreadFollowUps(feedback).length > 0) throw new UnreadFollowUp();
      const { result } = currentRound(feedback);
      return {
        sessions: sessionsEnded(feedback, 'resolved'),
        // Left out, an earlier summary goes: it may no longer say what was done.
        result: { ...result, at: result?.at ?? new Date().toISOString(), resolution, changeSummary, ...kept },
      };
    });
  }

  /** @param {'before' | 'after'} moment */
  async fixScreenshotOf(id, moment) {
    const feedback = await this.find(id);
    const file = feedback && currentRound(feedback).result?.[moment];
    return file ? this.picture(id, file) : null;
  }

  /** `changesTo(feedback)` gives what changes in its current round. */
  #updateRound(id, changesTo) {
    return this.#update(id, (feedback) => withRound(feedback, changesTo(feedback)));
  }

  /**
   * The feedback as changed, or null when there is none with that id. One change
   * at a time, so a progress report cannot write over a resolve.
   */
  #update(id, changesTo) {
    const change = this.#changes.then(async () => {
      const feedback = await this.find(id);
      if (!feedback) return null;
      const updated = { ...feedback, ...(await changesTo(feedback)) };
      await this.#write(updated);
      return updated;
    });
    this.#changes = change.catch(() => {});
    return change;
  }

  #screenshotPath(id) {
    return join(this.root, id, 'screenshot.png');
  }

  #markedScreenshotPath(id) {
    return join(this.root, id, 'marked_screenshot.png');
  }

  async #write(feedback) {
    const path = join(this.root, feedback.id, 'feedback.json');
    // Renamed into place so a crash mid-write cannot leave half a file.
    await writeFile(`${path}.partial`, JSON.stringify(feedback, null, 2));
    await rename(`${path}.partial`, path);
  }
}

const withRound = (feedback, changes) => ({ rounds: feedback.rounds.with(-1, { ...currentRound(feedback), ...changes }) });

/** Changes to the latest session of the current round. */
const withSession = (feedback, changes) => {
  const { sessions } = currentRound(feedback);
  return withRound(feedback, { sessions: sessions.with(-1, { ...sessions.at(-1), ...changes }) });
};

/** The current round's sessions once the one that has it, if any, is over. */
const sessionsEnded = (feedback, end) => currentRound(feedback).sessions.map((session) => (
  session.end ? session : { ...session, stoppedAt: undefined, endedAt: new Date().toISOString(), end }
));

const reviewAnswered = (feedback, answer, answeredAt) => withRound(feedback, {
  [currentRound(feedback).buildReview ? 'buildReview' : 'designReview']: { ...openReview(feedback), answer, answeredAt },
});

function resultAsMessage({ at, resolution, before, after }) {
  const pictures = [
    ...(before ? [{ label: 'Before', file: before }] : []),
    ...(after ? [{ label: 'After', file: after }] : []),
  ];
  return { at, from: 'claude', kind: 'result', text: resolution, ...(pictures.length ? { pictures } : {}) };
}

/** The open review as Claude asked it, with the pictures `answer` was about. */
function exchangeOf(feedback, answer) {
  const { question, context, askedAt, pictures } = openReview(feedback);
  const { designReview, buildReview } = currentRound(feedback);
  const picked = pictures.filter(({ option }) => option && option === answer);
  const designs = new Set(buildReview ? designReview.pictures.map(({ file }) => file) : []);
  return {
    question: [context, question].filter(Boolean).join('\n\n'),
    askedAt,
    pictures: (picked.length ? picked : pictures).filter(({ file }) => !designs.has(file)).map(({ label, file }) => ({ label, file })),
  };
}

async function readOrNull(path) {
  try {
    return await readFile(path);
  } catch (error) {
    if (error.code === 'ENOENT') return null;
    throw error;
  }
}
