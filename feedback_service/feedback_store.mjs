import { randomUUID } from 'node:crypto';
import { mkdir, readFile, readdir, rename, rm, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { unreadFollowUps, withExchange, withMessage } from './conversation.mjs';
import { allReviews, buildReviewOf, currentRound, designReviewOf, openReview, openSession } from './feedback_status.mjs';
import { planAfter, progressAfter } from './session_progress.mjs';

/** Only what no session has read can be unsent. */
export class FollowUpAlreadyRead extends Error {
  status = 409;

  constructor() {
    super('A session has already read that follow-up');
  }
}

/** Work cannot be handed over before the session has read what the user added. */
export class UnreadFollowUp extends Error {
  status = 409;

  constructor() {
    super('The user added a follow-up. Read it with get_feedback and do what it asks first');
  }
}

/** Said for a follow-up that is only pictures. */
/** An item cannot be resolved ahead of those worked as one with it. */
export class JoinedUnresolved extends Error {
  constructor(joined) {
    super(`Worked as one with this and not resolved yet: ${joined.map(({ id }) => id).join(', ')}. ` +
      'Resolve each whose part has shipped, and split_feedback any that has not, so it gets a session of its own.');
  }
}

/** The unresolved items of `all` that are worked as one under `id`. */
export const joinedTo = (all, id) => all.filter((feedback) => !currentRound(feedback).result && currentRound(feedback).joint?.withId === id);

const picturesOnly = 'See the pictures.';

/**
 * Feedback on disk, one folder each: `<id>/feedback.json`, plus
 * `<id>/screenshot.png` when one was sent and `<id>/marked_screenshot.png` when
 * the user marked it, `<id>/review_*` for the pictures of its reviews,
 * `<id>/message_*` for those the user sent with it or said since, and `<id>/result_<round>_*` for
 * those of each round's fix, and `<id>/changes.json` for the combined diff of
 * the code it put on main. What feedback.json holds is described in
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
  async save(feedback, screenshot, markedScreenshot, pictures = []) {
    if (await this.find(feedback.id)) return;
    await mkdir(join(this.root, feedback.id), { recursive: true });
    if (screenshot) await writeFile(this.#screenshotPath(feedback.id), screenshot);
    if (markedScreenshot) await writeFile(this.#markedScreenshotPath(feedback.id), markedScreenshot);
    // Named as those of a message, the one that began the conversation.
    const kept = await this.#keepPictures(feedback.id, feedback.id, pictures);
    await this.#write({ ...feedback, ...(kept.length ? { pictures: kept } : {}), rounds: [{ sessions: [] }] });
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
    return json && withFinishedPlansTicked(withReviewsListed(JSON.parse(json)));
  }

  screenshotOf(id) {
    return readOrNull(this.#screenshotPath(id));
  }

  markedScreenshotOf(id) {
    return readOrNull(this.#markedScreenshotPath(id));
  }

  /**
   * A session takes it, now, from any that had it. `hasJoined` when that session
   * is at work on something else and has yet to be told, with why it went there.
   */
  start(id, { claudeSession, isIsolated, hasJoined, joinReason } = {}) {
    const startedAt = new Date().toISOString();
    return this.#updateRound(id, (feedback) => ({
      joint: undefined,
      sessions: [...sessionsEnded(feedback, 'replaced'), { startedAt, claudeSession, isIsolated, ...(hasJoined ? { hasJoined, joinReason, isUnread: true } : {}) }],
    }));
  }

  /**
   * From now on it is worked on as one with the item `withId`, by whatever
   * session has that one: its own session, if it has one, is over.
   */
  join(id, withId, reason) {
    return this.#updateRound(id, (feedback) => ({
      joint: { withId, at: new Date().toISOString(), reason, isUnread: true },
      routing: undefined,
      sessions: sessionsEnded(feedback, 'joined'),
    }));
  }

  /** It goes back to waiting for a session of its own. */
  split(id) {
    return this.#updateRound(id, () => ({ joint: undefined }));
  }

  /** Asks the user which session takes it: see feedback_status.mjs. */
  askRouting(id, { reason, options }) {
    const routing = { id: randomUUID(), askedAt: new Date().toISOString(), reason, options };
    return this.#updateRound(id, () => ({ routing }));
  }

  /** Null when that question is no longer open. `answer` is the label of one of its options. */
  async answerRouting(id, routingId, answer, question) {
    let isTaken = false;
    await this.#update(id, (feedback) => {
      const { routing } = currentRound(feedback);
      if (routing?.id !== routingId || routing.answeredAt) return {};
      isTaken = true;
      const answeredAt = new Date().toISOString();
      return {
        rounds: [...feedback.rounds.slice(0, -1), { ...currentRound(feedback), routing: { ...routing, answer, answeredAt } }],
        conversation: withExchange(feedback.conversation, { question, answer, at: answeredAt }),
      };
    });
    return isTaken;
  }

  /** Its session is over, or cannot start, and had done nothing. */
  neverBegan(id) {
    return this.#updateRound(id, (feedback) => ({ sessions: sessionsEnded(feedback, 'neverBegan') }));
  }

  /**
   * The session it was given to while at work on something else does not take it.
   * One the user no longer wanted there waits for them, not for another session.
   */
  handBack(id) {
    return this.#updateRound(id, (feedback) => ({
      sessions: sessionsEnded(feedback, openSession(feedback)?.stopRequestedAt ? 'takenBack' : 'handedBack'),
    }));
  }

  /**
   * The user wants the session on it stopped, which the Mac has yet to do. A
   * session that has yet to read it is at work on something else: the item is
   * taken back from it at once, and it is not stopped.
   */
  requestStop(id) {
    const at = new Date().toISOString();
    return this.#update(id, (feedback) => {
      const isTakenBack = openSession(feedback)?.isUnread === true;
      return {
        ...(isTakenBack
          ? withRound(feedback, { sessions: sessionsEnded(feedback, 'takenBack', { stopRequestedAt: at }) })
          : withSession(feedback, { stopRequestedAt: at })),
        conversation: withMessage(feedback.conversation, { from: 'user', text: isTakenBack ? 'Take it back.' : 'Stop the session.', at }),
      };
    });
  }

  /** The user wants the session on it to read their follow-up now. */
  requestInterrupt(id) {
    return this.#update(id, (feedback) => withSession(feedback, { interruptRequestedAt: new Date().toISOString() }));
  }

  /**
   * The Mac has interrupted the session on `id`, which answers what was asked on
   * every item that session has.
   */
  async interrupted(id) {
    const found = await this.find(id);
    const claudeSession = found && openSession(found)?.claudeSession;
    if (!claudeSession) return;
    const sharing = (await this.all()).filter((feedback) => openSession(feedback)?.claudeSession === claudeSession);
    for (const { id: sharingId } of sharing) {
      await this.#update(sharingId, (feedback) => (openSession(feedback)?.interruptRequestedAt
        ? withSession(feedback, { interruptRequestedAt: undefined })
        : {}));
    }
  }

  /**
   * The Mac has stopped the session on `id`, as the user asked. Other items it
   * shared were not to be stopped, and go to another session.
   */
  async stopped(id) {
    const found = await this.find(id);
    const stoppedSession = found && openSession(found);
    if (!stoppedSession?.stopRequestedAt) return;
    const sharing = (await this.all()).filter((feedback) => openSession(feedback)?.claudeSession === stoppedSession.claudeSession);
    for (const { id: sharingId } of sharing) {
      await this.#updateRound(sharingId, (feedback) => ({
        sessions: sessionsEnded(feedback, openSession(feedback)?.stopRequestedAt ? 'stoppedByUser' : 'replaced'),
      }));
    }
  }

  /**
   * Hands design-first feedback to the user. `kind` is `design` or `build`;
   * asking again before an answer replaces that review.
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
    const review = { id: reviewId, kind, askedAt: new Date().toISOString(), question, context, options, pictures: kept };
    return this.#updateRound(id, (feedback) => {
      if (unreadFollowUps(feedback).length > 0) throw new UnreadFollowUp();
      const designReview = designReviewOf(feedback);
      // Shown beside what was built, to compare them.
      const picked = designReview?.pictures.find(({ option }) => option && option === designReview.answer);
      if (kind === 'build' && picked) review.pictures = [{ label: 'The design you picked', file: picked.file }, ...kept];
      return {
        reviews: [...(currentRound(feedback).reviews ?? []).filter(({ answeredAt }) => answeredAt), review],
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
        conversation: withExchange(feedback.conversation, { ...exchangeOf(feedback, answer), answer, at: answeredAt, isRead: false }),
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
   * A session that resolved feedback and then asks the user something has not
   * finished: the feedback it closed last is its own again, until it resolves it
   * again. One that still has other feedback open asks under that.
   */
  async reopenForQuestion(claudeSessionId) {
    const isOfAsker = (session) => Boolean(session?.claudeSession) && claudeSessionId.startsWith(session.claudeSession);
    const all = await this.all();
    if (all.some((feedback) => isOfAsker(openSession(feedback)))) return;
    const [closedLast] = all
      .map((feedback) => ({ id: feedback.id, resolving: currentRound(feedback).sessions.at(-1) }))
      .filter(({ resolving }) => resolving?.end === 'resolved' && isOfAsker(resolving))
      .sort((a, b) => b.resolving.endedAt.localeCompare(a.resolving.endedAt));
    if (!closedLast) return;
    await this.#update(closedLast.id, (feedback) => {
      const { sessions, result } = currentRound(feedback);
      if (!result) return {};
      return {
        ...withRound(feedback, {
          sessions: sessions.with(-1, { ...sessions.at(-1), end: undefined, endedAt: undefined }),
          result: undefined,
          // Resolving again builds on it, pictures and first time included.
          earlierResult: result,
        }),
        conversation: withMessage(feedback.conversation, resultAsMessage(result)),
      };
    });
  }

  /** Writes what the user attached to `messageId`, and returns how it is listed. */
  async #keepPictures(id, messageId, pictures) {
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
    return kept;
  }

  /**
   * Adds what the user has to say since, with `pictures` of
   * `{ bytes, markedBytes?, markup? }`. Repeating a `messageId` changes nothing.
   * It answers an open review, and begins another round of resolved feedback,
   * whose result then becomes part of the conversation. With `interrupt`, a
   * session at work on it is to be interrupted for it.
   */
  async followUp(id, messageId, { at, text, pictures, interrupt }) {
    const kept = await this.#keepPictures(id, messageId, pictures);
    const message = { id: messageId, at, from: 'user', kind: 'followUp', text: text || picturesOnly, ...(kept.length ? { pictures: kept } : {}) };
    return this.#update(id, (feedback) => {
      const { conversation = [] } = feedback;
      // Unsent stays so, though the sender's retry can arrive after.
      if (feedback.unsentMessageIds?.includes(messageId) || conversation.some((said) => said.id === messageId)) return {};
      const review = openReview(feedback);
      if (review) {
        const { question, askedAt, pictures: shown } = exchangeOf(feedback, message.text);
        const asked = withMessage(conversation, { from: 'claude', text: question, at: askedAt, pictures: shown });
        return { ...reviewAnswered(feedback, message.text, at), conversation: withMessage(asked, message) };
      }
      const { result } = currentRound(feedback);
      if (result) {
        return {
          conversation: withMessage(withMessage(conversation, resultAsMessage(result)), message),
          rounds: [...feedback.rounds, { sessions: [] }],
        };
      }
      const session = openSession(feedback);
      return {
        ...(interrupt && session?.claudeSession ? withSession(feedback, { interruptRequestedAt: new Date().toISOString() }) : {}),
        conversation: withMessage(conversation, message),
      };
    });
  }

  /**
   * Unsends a follow-up no session has read, with what sending it did: an
   * interrupt asked for it, the answer it gave a review, and the round it began,
   * unless a session has started on that. Throws [FollowUpAlreadyRead]. One
   * that has not arrived is refused when it does.
   */
  async unsendFollowUp(id, messageId) {
    let pictureFiles = [];
    const updated = await this.#update(id, (feedback) => {
      const message = feedback.conversation?.find((said) => said.id === messageId);
      if (message && (message.kind !== 'followUp' || message.isRead)) throw new FollowUpAlreadyRead();
      const unsentMessageIds = [...new Set([...(feedback.unsentMessageIds ?? []), messageId])];
      if (!message) return { unsentMessageIds };
      pictureFiles = (message.pictures ?? []).flatMap(({ file, markedFile }) => [file, markedFile].filter(Boolean));
      return { unsentMessageIds, ...withFollowUpUnsent(feedback, message) };
    });
    await Promise.all(pictureFiles.map((file) => rm(join(this.root, id, file), { force: true })));
    return updated;
  }

  /** A session has read it, with these follow-ups and any answer to a review it had yet to get. */
  read(id, messageIds) {
    const pickedUpAt = new Date().toISOString();
    const isPickedUp = ({ id: messageId, kind, isRead }) => isRead !== true
      && (messageIds.includes(messageId) || (kind !== 'followUp' && isRead === false));
    return this.#update(id, (feedback) => ({
      conversation: (feedback.conversation ?? []).map((message) => (isPickedUp(message) ? { ...message, isRead: true, pickedUpAt } : message)),
      ...(currentRound(feedback).joint?.isUnread ? withRound(feedback, { joint: { ...currentRound(feedback).joint, isUnread: undefined } }) : {}),
      // A request to interrupt is for what was unread then, not for a later one.
      ...(openSession(feedback) ? withSession(feedback, { isUnread: undefined, interruptRequestedAt: undefined }) : {}),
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

  /**
  /**
   * The steps the session on it means to take, and how many of them it has. One
   * that plans it knows of it. `steps` left out, those it wrote before stay, and
   * nothing changes unless `done` of them exist: it then returns null. `summary` says what the feedback is about and
   * outlasts the session; left out, the one before stays.
   */
  async plan(id, { steps, done, summary }) {
    let isShort = false;
    const updated = await this.#update(id, (feedback) => {
      const session = openSession(feedback);
      if (!session) return {};
      const planned = steps ?? session.progress?.plan?.map(({ title, item }) => ({ title, item })) ?? [];
      isShort = done > planned.length || planned.length === 0;
      if (isShort) return {};
      const now = new Date().toISOString();
      const progress = session.progress ?? progressAfter(undefined, { step: 'Planning' }, now);
      return {
        ...withSession(feedback, {
          isUnread: undefined,
          progress: { ...progress, updatedAt: now, plan: planAfter(progress.plan, { steps: planned, done }, now) },
        }),
        ...(summary ? { summary } : {}),
      };
    });
    return isShort ? null : updated;
  }

  /**
   * The session on it is done: the change is committed in its copy, and this is
   * what the factory resolves it with once it is installed.
   */
  async ship(id, { apps, resolution, changeSummary, preApprovalQuote, before, after }) {
    const found = await this.find(id);
    if (!found) return null;
    if (unreadFollowUps(found).length > 0) throw new UnreadFollowUp();
    const kept = await this.#keepFixScreenshots(found, { before, after });
    return this.#updateRound(id, (feedback) => {
      // Again, for one that came while the pictures were being written.
      if (unreadFollowUps(feedback).length > 0) throw new UnreadFollowUp();
      return {
        sessions: sessionsEnded(feedback, 'shipped'),
        shipment: { at: new Date().toISOString(), apps, resolution, changeSummary, preApprovalQuote, ...kept },
      };
    });
  }

  /** Kept, so that a factory cut off after landing still knows what is left to do. */
  noteLanded(id, outcome) {
    return this.#update(id, (feedback) => {
      const { shipment } = currentRound(feedback);
      return shipment ? withRound(feedback, { shipment: { ...shipment, landed: outcome } }) : {};
    });
  }

  /** The factory could not finish it, and says why. Another session takes it up. */
  async sendBack(id, reason) {
    const all = await this.all();
    return this.#update(id, (feedback) => {
      const { shipment, joint } = currentRound(feedback);
      if (!shipment) return {};
      // With the other resolved, no session is left that would do this one too.
      const isLeftAlone = all.some((other) => other.id === joint?.withId && currentRound(other).result);
      return {
        ...withRound(feedback, { shipment: undefined, ...(isLeftAlone ? { joint: undefined } : {}) }),
        conversation: withMessage(feedback.conversation, { from: 'claude', text: reason }),
      };
    });
  }

  async #keepFixScreenshots(found, pictures) {
    const kept = {};
    for (const [moment, bytes] of Object.entries(pictures)) {
      if (!bytes) continue;
      kept[moment] = `result_${found.rounds.length - 1}_${moment}`;
      await writeFile(join(this.root, found.id, kept[moment]), bytes);
    }
    return kept;
  }

  /**
   * Closes it with what was done, which ticks off what is left of the resolving
   * session's plan unless `isDropped`. `pictures` holds optional `before` and `after`
   * PNGs of the fix. Resolving again rewrites the note, its summary and any picture
   * given, and keeps when it was first resolved. `changes` is the whole diff of
   * every round so far; left out, the one kept stays.
   */
  async resolve(id, resolution, { changeSummary, isDropped, preApprovalQuote, before, after, changes } = {}) {
    const found = await this.find(id);
    if (!found) return null;
    if (unreadFollowUps(found).length > 0) throw new UnreadFollowUp();
    // What the factory already has resolves on its own, in either order.
    const joined = joinedTo(await this.all(), id).filter((other) => !currentRound(other).shipment);
    if (joined.length > 0 && !isDropped) throw new JoinedUnresolved(joined);
    // What was to come of a dropped item does not go with it.
    for (const follower of joined) await this.split(follower.id);
    const kept = await this.#keepFixScreenshots(found, { before, after });
    if (changes) await writeFile(this.#changesPath(id), JSON.stringify(changes));
    // Nothing landed, so what was shown of the unfinished work is not what it did.
    const isNeverLanded = !changes && found.changes?.commitCount === 0;
    if (isNeverLanded) await rm(this.#changesPath(id), { force: true });
    return this.#update(id, (feedback) => {
      // Again, for one that came while the pictures were being written.
      if (unreadFollowUps(feedback).length > 0) throw new UnreadFollowUp();
      const { earlierResult, result = earlierResult, shipment } = currentRound(feedback);
      const shipped = shipment ? { shippedAt: shipment.at, before: shipment.before, after: shipment.after, preApprovalQuote: shipment.preApprovalQuote } : {};
      const resolved = withRound(feedback, {
        sessions: sessionsEnded(feedback, 'resolved', isDropped ? { isDropped: true } : {}),
        earlierResult: undefined,
        shipment: undefined,
        // Left out, an earlier summary goes: it may no longer say what was done.
        result: {
          ...result,
          ...Object.fromEntries(Object.entries(shipped).filter(([, value]) => value !== undefined)),
          at: result?.at ?? new Date().toISOString(),
          resolution,
          changeSummary,
          ...(preApprovalQuote ? { preApprovalQuote } : {}),
          ...kept,
        },
      });
      // Ticked here too, so that a question reopening the session finds them ticked.
      return {
        ...withFinishedPlansTicked({ ...feedback, ...resolved }),
        ...(changes ? { changes: countsOf(changes) } : {}),
        ...(isNeverLanded ? { changes: undefined } : {}),
      };
    });
  }

  /**
   * Keeps the diff of unresolved feedback as it stands, or none for null. That
   * of resolved feedback is what it put on main, and stays.
   */
  async keepChangesSoFar(id, changes) {
    const found = await this.find(id);
    if (!found || currentRound(found).result) return;
    if (changes) await writeFile(this.#changesPath(id), JSON.stringify(changes));
    else await rm(this.#changesPath(id), { force: true });
    await this.#update(id, () => ({ changes: changes ? countsOf(changes) : undefined }));
  }

  changesOf(id) {
    return readOrNull(this.#changesPath(id));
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

  #changesPath(id) {
    return join(this.root, id, 'changes.json');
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
const sessionsEnded = (feedback, end, marks = {}) => currentRound(feedback).sessions.map((session) => (
  session.end ? session : { ...session, ...marks, stoppedAt: undefined, endedAt: new Date().toISOString(), end }
));

const reviewAnswered = (feedback, answer, answeredAt) => {
  const { id } = openReview(feedback);
  return {
    rounds: feedback.rounds.map((round) => (round.reviews ? {
      ...round,
      reviews: round.reviews.map((review) => (review.id === id ? { ...review, answer, answeredAt } : review)),
    } : round)),
  };
};

/** What changes when the unread `followUp` was never sent. */
function withFollowUpUnsent(feedback, followUp) {
  let conversation = feedback.conversation.filter((said) => said !== followUp);
  let { rounds } = feedback;
  const round = currentRound(feedback);
  // Sessions that never began leave things as they were when it arrived.
  const begun = round.sessions.filter(({ end }) => end !== 'neverBegan');

  const answered = round.reviews?.find(({ answer, answeredAt }) => answeredAt === followUp.at && answer === followUp.text);
  if (answered && (begun.length === 0 || begun.at(-1).end === 'handedOver')) {
    const [next] = unreadFollowUps({ conversation }).filter(({ at }) => at >= followUp.at);
    const reviews = round.reviews.map((review) => (
      review === answered ? { ...review, answer: next?.text, answeredAt: next?.at } : review
    ));
    rounds = rounds.with(-1, { ...round, reviews });
    if (!next) conversation = conversation.filter(({ from, at }) => from !== 'claude' || at !== answered.askedAt);
  }

  const reopened = rounds.at(-2)?.result;
  const resultIndex = conversation.findLastIndex(({ kind, at }) => kind === 'result' && at === reopened?.at);
  const isStillFollowedUp = conversation.slice(resultIndex + 1).some(({ kind }) => kind === 'followUp');
  if (reopened && begun.length === 0 && !round.result && !round.earlierResult && resultIndex >= 0 && !isStillFollowedUp) {
    rounds = rounds.slice(0, -1);
    conversation = conversation.toSpliced(resultIndex, 1);
  }

  const changed = { conversation, rounds };
  const session = openSession({ ...feedback, ...changed });
  if (!session?.interruptRequestedAt || unreadFollowUps(changed).length > 0) return changed;
  return { ...changed, ...withSession({ ...feedback, ...changed }, { interruptRequestedAt: undefined }) };
}

/**
 * Once feedback is resolved, or handed to the user for a review, no session on
 * it until then has anything left to do, whatever it last reported of its plan:
 * not the one that got it there, nor one it took over from. So the steps left
 * are done when each ended, and no session has to spend a report saying so.
 */
function withFinishedPlansTicked(feedback) {
  const sessions = feedback.rounds.flatMap((round) => round.sessions);
  const delivered = sessions.findLastIndex(({ end, isDropped }) => end === 'handedOver' || (end === 'resolved' && !isDropped));
  const finished = new Set(sessions.slice(0, delivered + 1));
  const ticked = (session) => {
    const { endedAt, progress } = session;
    if (!finished.has(session) || !progress?.plan?.some(({ doneAt }) => !doneAt)) return session;
    const plan = progress.plan.map((step) => ({ ...step, doneAt: step.doneAt ?? endedAt }));
    return { ...session, progress: { ...progress, plan } };
  };
  return { ...feedback, rounds: feedback.rounds.map((round) => ({ ...round, sessions: round.sessions.map(ticked) })) };
}

/**
 * Feedback saved before every review was kept has `designReview` and
 * `buildReview` on its rounds, a design one repeated on each later round.
 */
function withReviewsListed(feedback) {
  const listed = new Set(allReviews(feedback).map(({ id }) => id));
  const rounds = feedback.rounds.map(({ designReview, buildReview, ...round }) => {
    const earlier = [designReview && { kind: 'design', ...designReview }, buildReview && { kind: 'build', ...buildReview }]
      .filter((review) => review && !listed.has(review.id));
    for (const { id } of earlier) listed.add(id);
    return earlier.length > 0 ? { ...round, reviews: [...earlier, ...(round.reviews ?? [])] } : round;
  });
  return { ...feedback, rounds };
}

/** What the list says of a diff, so that the apps need not fetch it to offer it. */
function countsOf({ commitCount, repos }) {
  const lines = repos.flatMap(({ diff }) => {
    let isInHunk = false;
    return diff.split('\n').filter((line) => {
      // Before a file's first hunk, `+++` and `---` name it.
      if (line.startsWith('diff --git ')) isInHunk = false;
      if (line.startsWith('@@')) isInHunk = true;
      return isInHunk && (line.startsWith('+') || line.startsWith('-'));
    });
  });
  return {
    commitCount,
    repoCount: repos.length,
    added: lines.filter((line) => line.startsWith('+')).length,
    removed: lines.filter((line) => line.startsWith('-')).length,
  };
}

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
  const picked = pictures.filter(({ option }) => option && option === answer);
  const designs = new Set(buildReviewOf(feedback) ? designReviewOf(feedback).pictures.map(({ file }) => file) : []);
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
