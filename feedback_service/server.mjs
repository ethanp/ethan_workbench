// Receives feedback (a message, often with a screenshot) from apps and hands it
// to Claude Code through feedback_mcp.mjs.
//
//   PUT  /feedback/<uuid>              an app, or send_feedback, sends; repeating
//                                      it is harmless
//   GET  /feedback?status=open&app=x   list, oldest first; open means
//                                      not resolved, so it includes started
//   GET  /feedback/<uuid>              one
//   GET  /feedback/<uuid>/work         { sessions: [{ startedAt, progress }] } what
//                                      earlier sessions on it planned, did and said,
//                                      oldest first
//   GET  /feedback/<uuid>/screenshot   PNG, cropped as the user cropped it
//   GET  /feedback/<uuid>/marked-screenshot
//                                      the same with the user's marks drawn on
//   GET  /next                         { feedback } the one a new session should
//                                      take now, or null
//   GET  /arrivals?after=<n>           { arrivals } a number that changes when
//                                      the user sends feedback, follows up or
//                                      answers a review. While it is still
//                                      <n>, the reply is held back, for a while
//   POST /feedback/<uuid>/start        { claudeSession?, isIsolated?, hasJoined?,
//                                      joinReason? } a session took it: its id
//                                      for Claude Code, whether it has a copy of
//                                      the code, whether it was already at work,
//                                      and if so why it went there
//   POST /feedback/<uuid>/route-question
//                                      { reason, candidates: [{ claudeSession,
//                                      note }] } asks the user which session takes
//                                      new feedback; listed and answered under
//                                      /questions, by the feedback's own id
//   POST /feedback/<uuid>/never-began  that session ended before it did anything
//   POST /feedback/<uuid>/hand-back    a session it was given to while at work
//                                      does not take it
//   POST /feedback/<uuid>/join         { withId, reason? } from now on worked
//                                      on as one with that item, by its session
//   POST /feedback/<uuid>/split        { byUser? } back to a session of its own
//   POST /feedback/<uuid>/progress     { step, hasStopped?, ...evidence } what the
//                                      session on it is doing, and what that
//                                      shows: see session_progress.mjs
//   POST /feedback/<uuid>/plan         { steps: [title], done, summary? } the
//                                      plan the session wrote, how many are done,
//                                      and what the feedback is about, for lists
//   POST /feedback/<uuid>/stop         the user wants the session on it stopped. One
//                                      that has yet to read it goes on without it
//   POST /feedback/<uuid>/stopped      the Mac has stopped it
//   POST /feedback/<uuid>/interrupt    cut off what the session runs, so it reads
//                                      the user's follow-up now
//   POST /feedback/<uuid>/interrupted  the Mac has done so
//   POST /feedback/<uuid>/resolve      { resolution, changeSummary?,
//                                      preApprovalQuote?: the user's own words
//                                      from a follow-up, which stand in for the
//                                      reviews of design-first feedback,
//                                      beforeScreenshotPngBase64?,
//                                      afterScreenshotPngBase64? } what was done,
//                                      in full and in one short sentence for
//                                      lists, with PNGs of the fix when it shows
//   POST /feedback/<uuid>/review       { kind: design | build, question, context?,
//                                      options: [{ label, description? }],
//                                      pictures: [{ label, option?, data }] }
//                                      asks the user about design-first feedback;
//                                      listed and answered under /questions, by
//                                      the feedback's own id
//   PUT  /feedback/<uuid>/follow-ups/<uuid>
//                                      { text, sentAt, pictures: [{ pngBase64,
//                                      markedPngBase64?, markup? }] } the user
//                                      adds to it, at any time; reopens it when
//                                      resolved. Repeating it is harmless
//   DELETE /feedback/<uuid>/follow-ups/<uuid>
//                                      the user unsends one no session has
//                                      read, and what sending it did; 409 once read
//   POST /feedback/<uuid>/read         { messageIds } a session read it, and these
//   POST /feedback/<uuid>/conversation { from: user | claude, text, question? }
//                                      what was said in its session
//   GET  /feedback/<uuid>/pictures/<file>
//                                      one of its reviews, results or conversation
//
// What is served says where it stands in `status`: see feedback_status.mjs.
//
//   POST /feedback/<uuid>/changes      { changesSoFar } the diff of unresolved
//                                      feedback as it stands, or null for none
//   GET  /feedback/<uuid>/before-screenshot
//   GET  /feedback/<uuid>/after-screenshot
//   PUT  /questions/<session uuid>     a hook posts or keeps up a question;
//                                      the reply holds its answers, once given,
//                                      and the pictures it still lacks
//   PUT  /questions/<session uuid>/pictures/<n>   { data: base64 PNG or JPEG }
//   GET  /questions/<session uuid>/pictures/<n>
//   GET  /questions                    the open ones, oldest first
//   POST /questions/<session uuid>/answer   { id, answers }
//   DELETE /questions/<session uuid>   it was dealt with in the session
//   GET  /health                      no password
//
// Everything else needs `Authorization: Bearer <FEEDBACK_PASSWORD>`.
import { createHash, randomUUID, timingSafeEqual } from 'node:crypto';
import { createServer } from 'node:http';
import { fileURLToPath } from 'node:url';
import { isInFollowUpOfThisRound, spokenQuestion, unreadFollowUps } from './conversation.mjs';
import { designCount, questionOfReview } from './design_first.mjs';
import {
  answersRoutingWithinMs, currentRound, designFirstStep, designReviewOf, openReview, openRouting, openSession, pastSessions, queueOf, served,
  shipIt, statusOf,
} from './feedback_status.mjs';
import { FeedbackStore, JoinedUnresolved, joinedTo } from './feedback_store.mjs';
import { QuestionBoard } from './question_board.mjs';
import { questionOfRouting, routeOptions } from './route_question.mjs';
import { activities, servedProgress } from './session_progress.mjs';

// Marked-up pictures arrive twice, clean and marked, and one request can have several.
const maxBodyBytes = 100 * 1024 * 1024;
const maxMessageLength = 10_000;
const maxAppNameLength = 100;
// What a phone's list shows whole, in two lines.
const maxChangeSummaryLength = 90;
const maxSummaryLength = 140;
// How many the user can attach to feedback, or to one follow-up.
const maxAttachedPictures = 6;
const maxPlanSteps = 12;
const maxPlanStepLength = 120;
const pngSignature = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
const feedbackPath =
  /^\/feedback\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})(\/screenshot|\/marked-screenshot|\/start|\/route-question|\/never-began|\/hand-back|\/progress|\/plan|\/stop|\/stopped|\/interrupt|\/interrupted|\/ship|\/landed|\/send-back|\/resolve|\/review|\/read|\/conversation|\/join|\/split|\/before-screenshot|\/after-screenshot|\/work|\/changes)?$/;

const picturePath = /^\/feedback\/([0-9a-f-]{36})\/pictures\/((?:review|message)_[0-9a-f-]{36}_\d{1,2}(?:_marked)?|result_\d+_(?:before|after))$/;

const followUpPath =
  /^\/feedback\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/follow-ups\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$/;

const questionPath =
  /^\/questions\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})(?:(\/answer)|\/pictures\/(\d{1,2}))?$/;

/**
 * What the user has sent for a session to act on, counted so that whoever
 * starts sessions can wait for the next one instead of asking over and over.
 */
class Arrivals {
  // Not from zero: after a restart, a waiter's old count must not match.
  #count = Date.now();
  #waiting = new Set();

  note() {
    this.#count += 1;
    for (const wake of this.#waiting) wake();
  }

  /** The count, once it is no longer `seen` or `holdMs` have passed, or `response` has closed. */
  async since(seen, holdMs, response) {
    if (seen === String(this.#count)) {
      await new Promise((resolve) => {
        const wake = () => {
          clearTimeout(timer);
          this.#waiting.delete(wake);
          response.off('close', wake);
          resolve();
        };
        const timer = setTimeout(wake, holdMs);
        this.#waiting.add(wake);
        response.on('close', wake);
      });
    }
    return this.#count;
  }
}

/** What a progress report may say; anything else in it is refused. */
function progressReport(body) {
  const kinds = {
    step: (value) => typeof value === 'string',
    note: (value) => typeof value === 'string',
    saidAt: (value) => !Number.isNaN(Date.parse(value)),
    activity: (value) => activities.includes(value),
    files: (value) => Array.isArray(value) && value.every((path) => typeof path === 'string'),
    fingerprint: (value) => typeof value === 'string',
    hasLanded: (value) => typeof value === 'boolean',
    landedInputs: (value) => value != null && typeof value === 'object' && !Array.isArray(value)
      && Object.entries(value).every(([path, digest]) => path.length > 0 && typeof digest === 'string' && /^[0-9a-f]{64}$/.test(digest)),
    hasStopped: (value) => typeof value === 'boolean',
    tokens: (value) => ['newInput', 'reread', 'written'].every((kind) => Number.isInteger(value?.[kind]) && value[kind] >= 0),
  };
  const wrong = Object.entries(body).filter(([name, value]) => !kinds[name]?.(value)).map(([name]) => name);
  if (typeof body.step !== 'string' || wrong.length > 0) {
    throw new RequestError(400, `Progress needs a step, and known fields: ${wrong.join(', ')}`);
  }
  return body;
}

/** The combined diff of an item's code: see lib/release_train/feedback_copies.dart. */
function isChanges(changes) {
  const isText = (value) => typeof value === 'string';
  return Array.isArray(changes?.commits) && changes.commits.every((run) => [run?.repo, run?.base, run?.head].every(isText))
    && Number.isInteger(changes.commitCount)
    && Array.isArray(changes.repos) && changes.repos.every((one) => isText(one?.repo) && isText(one.diff));
}

/** Null for anything but a PNG or JPEG. */
function imageType(bytes) {
  if (bytes.subarray(0, 4).toString('hex') === '89504e47') return 'image/png';
  if (bytes.subarray(0, 3).toString('hex') === 'ffd8ff') return 'image/jpeg';
  return null;
}

class RequestError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

/** Equal length whatever the text, which timingSafeEqual requires. */
const digestOf = (text) => createHash('sha256').update(text).digest();

/** The bytes of an optional base64 PNG field, or null when it was not sent. */
function decodePng(base64, field) {
  if (!base64) return null;
  const png = Buffer.from(base64, 'base64');
  if (!png.subarray(0, 8).equals(pngSignature)) throw new RequestError(400, `${field} must be a PNG`);
  return png;
}

/** The attached `pictures` of a request, as the store keeps them. */
function decodePictures(pictures) {
  if (!Array.isArray(pictures) || pictures.length > maxAttachedPictures) {
    throw new RequestError(400, `pictures must be a list of at most ${maxAttachedPictures}`);
  }
  return pictures.map(({ pngBase64, markedPngBase64, markup }) => {
    const bytes = decodePng(pngBase64, 'pngBase64');
    if (!bytes) throw new RequestError(400, 'Each picture needs its pngBase64');
    return { bytes, markedBytes: decodePng(markedPngBase64, 'markedPngBase64'), markup };
  });
}

/** @param {{ store: FeedbackStore, password: string, questions?: QuestionBoard, now?: () => number, arrivalHoldMs?: number }} options */
export function createFeedbackServer({ store, password, questions = new QuestionBoard(), now = Date.now, arrivalHoldMs = 25_000 }) {
  const expectedAuthorization = digestOf(`Bearer ${password}`);
  const arrivals = new Arrivals();

  function requirePassword(request) {
    const given = digestOf(request.headers.authorization ?? '');
    if (!timingSafeEqual(given, expectedAuthorization)) throw new RequestError(401, 'Wrong password');
  }

  async function receive(request, id) {
    const {
      app, message, sentAt, platform, screenshotPngBase64, markedScreenshotPngBase64, screenshotMarkup, designFirst,
      ownSession, pictures = [],
    } = await readJson(request);
    if (typeof app !== 'string' || !app.trim() || app.length > maxAppNameLength) {
      throw new RequestError(400, `app must be a name of at most ${maxAppNameLength} characters`);
    }
    if (typeof message !== 'string' || message.length > maxMessageLength) {
      throw new RequestError(400, `message must be text of at most ${maxMessageLength} characters`);
    }
    if (typeof sentAt !== 'string' || Number.isNaN(Date.parse(sentAt))) {
      throw new RequestError(400, 'sentAt must be an ISO 8601 time');
    }
    if (typeof platform !== 'string') throw new RequestError(400, 'platform is required');
    const screenshot = decodePng(screenshotPngBase64, 'screenshotPngBase64');
    const markedScreenshot = decodePng(markedScreenshotPngBase64, 'markedScreenshotPngBase64');
    if (screenshotMarkup !== undefined && (typeof screenshotMarkup !== 'object' || !Array.isArray(screenshotMarkup?.marks))) {
      throw new RequestError(400, 'screenshotMarkup must be an object with a marks list');
    }
    if (!screenshot && (markedScreenshot || screenshotMarkup)) {
      throw new RequestError(400, 'Markup needs the screenshot it marks');
    }
    const attached = decodePictures(pictures);
    if (!message.trim() && !screenshot && attached.length === 0) {
      throw new RequestError(400, 'Send a message, a picture, or both');
    }
    await store.save(
      {
        id,
        app,
        message,
        sentAt: new Date(sentAt).toISOString(),
        platform,
        hasScreenshot: screenshot !== null,
        ...(markedScreenshot ? { hasMarkedScreenshot: true } : {}),
        ...(screenshotMarkup ? { screenshotMarkup } : {}),
        ...(designFirst === true ? { designFirst } : {}),
        ...(ownSession === true ? { ownSession } : {}),
      },
      screenshot,
      markedScreenshot,
      attached,
    );
    arrivals.note();
    console.log(`[${app}] feedback ${id} from ${platform}`);
    return { ok: true };
  }

  async function receiveFollowUp(request, id, messageId) {
    const { text, sentAt, pictures = [], interrupt = false } = await readJson(request);
    if (typeof text !== 'string' || text.length > maxMessageLength) {
      throw new RequestError(400, `text must be text of at most ${maxMessageLength} characters`);
    }
    if (typeof sentAt !== 'string' || Number.isNaN(Date.parse(sentAt))) {
      throw new RequestError(400, 'sentAt must be an ISO 8601 time');
    }
    if (typeof interrupt !== 'boolean') throw new RequestError(400, 'interrupt must be true or false');
    const attached = decodePictures(pictures);
    if (!text.trim() && attached.length === 0) throw new RequestError(400, 'Send text, pictures, or both');
    if (!(await store.find(id))) throw new RequestError(404, `No feedback ${id}`);
    await store.followUp(id, messageId, { at: new Date(sentAt).toISOString(), text: text.trim(), pictures: attached, interrupt });
    arrivals.note();
    return { ok: true };
  }

  async function unsendFollowUp(id, messageId) {
    if (!(await store.find(id))) throw new RequestError(404, `No feedback ${id}`);
    await store.unsendFollowUp(id, messageId);
    arrivals.note();
    return { ok: true };
  }

  /** Keeps an answer given here with the feedback its session is on, if it is on one. */
  async function keepAnswers({ title, questions: asked }, answers) {
    const [, idStart] = title?.match(/^Feedback ([0-9a-f]{8})$/) ?? [];
    const feedback = idStart && (await store.all()).find(({ id }) => id.startsWith(idStart));
    if (!feedback) return;
    for (const prompt of asked) {
      const text = answers[prompt.question]?.trim();
      if (text) await store.say(feedback.id, { from: 'user', text, question: spokenQuestion(prompt) });
    }
  }

  async function list(query) {
    const status = query.get('status') ?? 'open';
    const app = query.get('app');
    const all = await allServed();
    return {
      feedback: all.filter(
        (item) =>
          (!app || item.app === app) &&
          (status === 'all' || (status === 'resolved') === (item.status === 'resolved')),
      ),
    };
  }

  /** Everything, since another app's feedback can hold an item up. */
  async function allServed() {
    const all = await store.all();
    const { blockedOn } = queueOf(all, now());
    return all.map((item) => served(item, { now: now(), blockedOn: blockedOn.get(item.id), all }));
  }

  const servedWithId = async (id) => (await allServed()).find((item) => item.id === id);

  /** The id `joining` may become one work with, which `other` asks for. */
  function checkedJoin(joining, other, all) {
    const refuse = (reason) => { throw new RequestError(409, reason); };
    if (!other) refuse('No feedback to work it with');
    if (other.id === joining.id) refuse('An item cannot be worked as one with itself');
    if (currentRound(joining).result || currentRound(other).result) refuse('Both items must be unresolved');
    if (currentRound(other).joint) refuse(`${other.id} is itself worked with ${currentRound(other).joint.withId}: join that one`);
    if (joinedTo(all, joining.id).length > 0) refuse('Others are worked as one with it: split them first');
    if (currentRound(joining).shipment || currentRound(other).shipment) refuse('The factory already has one of them');
    if (openReview(joining)) refuse('It waits for the user to answer its review');
    if (![null, 'ship'].includes(designFirstStep(joining))) refuse('Its designs are the user\'s to pick, so it needs a session of its own');
    return other.id;
  }

  /** What a session shows the user, checked. */
  async function reviewIn(request) {
    const { kind, question, context = '', options, pictures } = await readJson(request);
    const isText = (value) => typeof value === 'string' && value.trim() !== '';
    if (!['design', 'build'].includes(kind) || !isText(question) || typeof context !== 'string') {
      throw new RequestError(400, 'A review needs a kind (design or build) and a question');
    }
    if (!Array.isArray(options) || !options.every((option) => isText(option?.label)) || !Array.isArray(pictures)) {
      throw new RequestError(400, 'A review needs options with labels, and a pictures list');
    }
    const labels = new Set(options.map(({ label }) => label));
    if (kind === 'design' && (labels.size !== designCount || pictures.length !== designCount
      || !pictures.every(({ option }) => labels.delete(option)))) {
      throw new RequestError(400, `A design review needs ${designCount} designs with different names, and one picture of each`);
    }
    if (kind === 'build' && !labels.has(shipIt)) throw new RequestError(400, `A build review needs the option "${shipIt}"`);
    return {
      kind,
      question,
      context,
      options: options.map(({ label, description = '' }) => ({ label, description })),
      pictures: pictures.map(({ label, option, data }) => {
        const bytes = Buffer.from(typeof data === 'string' ? data : '', 'base64');
        if (!isText(label) || !imageType(bytes)) throw new RequestError(400, 'Each picture needs a label and a PNG or JPEG');
        return { label, option, bytes };
      }),
    };
  }

  /** The feedback with this id whose review the user has yet to answer. */
  async function inReview(id) {
    const feedback = await store.find(id);
    return feedback && openReview(feedback) ? feedback : null;
  }

  async function allQuestions() {
    const all = await store.all();
    const reviews = all.filter(openReview).map(questionOfReview);
    const routings = all.filter((feedback) => openRouting(feedback, now())).map(questionOfRouting);
    return [...questions.open(), ...reviews, ...routings].sort((a, b) => a.askedAt.localeCompare(b.askedAt));
  }

  async function questionPicture(sessionId, index) {
    const feedback = await inReview(sessionId);
    if (!feedback) return questions.picture(sessionId, index);
    const picture = openReview(feedback).pictures[index];
    return picture ? store.picture(sessionId, picture.file) : null;
  }

  /** The reply to a request under /questions, or null when there is no such route. */
  async function questionReply(request, pathname) {
    if (request.method === 'GET' && pathname === '/questions') return { questions: await allQuestions() };
    const [, sessionId, answerPart, pictureIndex] = pathname.match(questionPath) ?? [];
    if (!sessionId) return null;
    if (pictureIndex !== undefined) {
      if (request.method !== 'PUT') return null;
      const { data } = await readJson(request);
      const bytes = Buffer.from(typeof data === 'string' ? data : '', 'base64');
      if (!imageType(bytes)) throw new RequestError(400, 'A picture must be a PNG or JPEG');
      if (!questions.keepPicture(sessionId, Number(pictureIndex), bytes)) {
        throw new RequestError(404, 'No such picture');
      }
      return { ok: true };
    }
    if (request.method === 'PUT' && !answerPart) {
      const asked = await readJson(request);
      if (typeof asked.id !== 'string' || !Array.isArray(asked.questions) || asked.questions.length === 0) {
        throw new RequestError(400, 'A question needs an id and a questions list');
      }
      // A permission prompt is about a command, not about the feedback.
      const isAboutItsWork = !['Permission', 'Plan'].includes(asked.questions[0].header);
      if (isAboutItsWork && !questions.holds(sessionId, asked.id)) await store.reopenForQuestion(sessionId);
      return questions.keep(sessionId, asked);
    }
    if (request.method === 'POST' && answerPart) {
      const { id, answers } = await readJson(request);
      if (!answers || typeof answers !== 'object' || Object.values(answers).some((text) => typeof text !== 'string')) {
        throw new RequestError(400, 'answers must map each question to text');
      }
      const reviewed = await inReview(sessionId);
      if (reviewed) {
        const answer = answers[openReview(reviewed).question]?.trim();
        if (!answer) throw new RequestError(400, 'The answer is empty');
        if (await store.answerReview(sessionId, id, answer)) {
          arrivals.note();
          return { ok: true };
        }
      }
      const unrouted = await store.find(sessionId);
      if (unrouted && openRouting(unrouted, now())) {
        const [{ question, options }] = questionOfRouting(unrouted).questions;
        const answer = answers[question]?.trim();
        if (!options.some(({ label }) => label === answer)) throw new RequestError(400, 'Choose one of the options');
        if (await store.answerRouting(sessionId, id, answer, question)) {
          arrivals.note();
          return { ok: true };
        }
      }
      const question = questions.open().find((open) => open.sessionId === sessionId);
      if (!questions.answer(sessionId, id, answers)) throw new RequestError(409, 'That question is no longer open');
      await keepAnswers(question, answers);
      return { ok: true };
    }
    if (request.method === 'DELETE' && !answerPart) {
      questions.withdraw(sessionId);
      return { ok: true };
    }
    return null;
  }

  /** What both shipping and resolving say was done. */
  function checkResolution({ resolution, changeSummary, preApprovalQuote }, feedback) {
    if (typeof resolution !== 'string' || !resolution.trim()) {
      throw new RequestError(400, 'resolution must say what was done');
    }
    if (changeSummary !== undefined && (typeof changeSummary !== 'string' || !changeSummary.trim() || changeSummary.trim().length > maxChangeSummaryLength)) {
      throw new RequestError(400, `changeSummary must be one sentence of at most ${maxChangeSummaryLength} characters`);
    }
    if (preApprovalQuote !== undefined && !isInFollowUpOfThisRound(feedback, preApprovalQuote)) {
      throw new RequestError(409, 'preApprovalQuote must be words from a follow-up the user sent since it was last resolved');
    }
  }

  async function answer(request, response) {
    const { pathname, searchParams } = new URL(request.url, 'http://feedback');
    if (request.method === 'GET' && pathname === '/health') {
      return sendJson(response, 200, { ok: true });
    }
    requirePassword(request);
    if (request.method === 'GET' && pathname === '/feedback') {
      return sendJson(response, 200, await list(searchParams));
    }
    if (request.method === 'GET' && pathname === '/next') {
      const { next } = queueOf(await store.all(), now());
      return sendJson(response, 200, { feedback: next && served(next, { now: now() }) });
    }
    if (request.method === 'GET' && pathname === '/arrivals') {
      return sendJson(response, 200, { arrivals: await arrivals.since(searchParams.get('after'), arrivalHoldMs, response) });
    }

    const [, pictureSession, , picture] = pathname.match(questionPath) ?? [];
    if (request.method === 'GET' && picture !== undefined) {
      const bytes = await questionPicture(pictureSession, Number(picture));
      if (!bytes) return sendJson(response, 404, { error: 'No such picture' });
      response.writeHead(200, { 'Content-Type': imageType(bytes), 'Content-Length': bytes.length });
      return response.end(bytes);
    }

    const reply = await questionReply(request, pathname);
    if (reply) return sendJson(response, 200, reply);

    const [, followedUpId, messageId] = pathname.match(followUpPath) ?? [];
    if (request.method === 'PUT' && messageId) {
      return sendJson(response, 200, await receiveFollowUp(request, followedUpId, messageId));
    }
    if (request.method === 'DELETE' && messageId) {
      return sendJson(response, 200, await unsendFollowUp(followedUpId, messageId));
    }

    const [, picturedId, pictureFile] = pathname.match(picturePath) ?? [];
    if (request.method === 'GET' && pictureFile) {
      const bytes = await store.picture(picturedId, pictureFile);
      if (!bytes) throw new RequestError(404, 'No such picture');
      response.writeHead(200, { 'Content-Type': imageType(bytes) }).end(bytes);
      return;
    }

    const [, id, part] = pathname.match(feedbackPath) ?? [];
    const action = id && `${request.method} ${part ?? ''}`;
    if (action === 'PUT ') return sendJson(response, 200, await receive(request, id));
    if (!['GET ', 'GET /work', 'GET /changes', 'GET /screenshot', 'GET /marked-screenshot', 'GET /before-screenshot', 'GET /after-screenshot', 'POST /start', 'POST /route-question', 'POST /never-began', 'POST /hand-back', 'POST /progress', 'POST /plan', 'POST /stop', 'POST /stopped', 'POST /interrupt', 'POST /interrupted', 'POST /ship', 'POST /landed', 'POST /send-back', 'POST /resolve', 'POST /review', 'POST /read', 'POST /conversation', 'POST /changes', 'POST /join', 'POST /split'].includes(action)) {
      throw new RequestError(404, 'Not found');
    }

    const [, fixMoment] = action.match(/^GET \/(before|after)-screenshot$/) ?? [];
    if (fixMoment) {
      const screenshot = await store.fixScreenshotOf(id, fixMoment);
      if (!screenshot) throw new RequestError(404, `No ${fixMoment} screenshot for ${id}`);
      response.writeHead(200, { 'Content-Type': 'image/png' }).end(screenshot);
      return;
    }
    if (action === 'GET /screenshot' || action === 'GET /marked-screenshot') {
      const screenshot = await (part === '/screenshot' ? store.screenshotOf(id) : store.markedScreenshotOf(id));
      if (!screenshot) throw new RequestError(404, `No screenshot for ${id}`);
      response.writeHead(200, { 'Content-Type': 'image/png' }).end(screenshot);
      return;
    }
    const feedback = await store.find(id);
    if (!feedback) throw new RequestError(404, `No feedback ${id}`);
    const isResolved = Boolean(currentRound(feedback).result);
    // Asked for one item at a time: the diaries of everything ever resolved would
    // swell the list the apps poll.
    if (action === 'GET /work') {
      return sendJson(response, 200, {
        sessions: pastSessions(feedback, statusOf(feedback, now())).map(({ startedAt, progress }) => (
          { startedAt, progress: servedProgress(progress) }
        )),
      });
    }
    if (action === 'GET /changes') {
      const changes = await store.changesOf(id);
      if (!changes) throw new RequestError(404, `No changes kept for ${id}`);
      return response.writeHead(200, { 'Content-Type': 'application/json' }).end(changes);
    }
    if (action === 'POST /start') {
      const { claudeSession, isIsolated, hasJoined, joinReason } = await readJson(request);
      if (claudeSession !== undefined && typeof claudeSession !== 'string') throw new RequestError(400, 'claudeSession must be text');
      if (joinReason !== undefined && typeof joinReason !== 'string') throw new RequestError(400, 'joinReason must be text');
      if (isResolved) throw new RequestError(409, 'Already resolved');
      if (currentRound(feedback).joint) throw new RequestError(409, 'It is worked as one with another item: split it first');
      if (openReview(feedback)) throw new RequestError(409, 'It waits for the user to answer its review');
      await store.start(id, { claudeSession, isIsolated: isIsolated === true, hasJoined: hasJoined === true, joinReason });
    } else if (action === 'POST /route-question') {
      const { reason, candidates } = await readJson(request);
      const isText = (value) => typeof value === 'string' && value.trim() !== '';
      if (!isText(reason) || !Array.isArray(candidates) || !candidates.every((one) => isText(one?.claudeSession) && isText(one.note))) {
        throw new RequestError(400, 'A routing question needs a reason, and candidates of claudeSession and note');
      }
      if (currentRound(feedback).sessions.length > 0 || currentRound(feedback).routing || isResolved) {
        throw new RequestError(409, 'Only new feedback is asked about, once');
      }
      const options = routeOptions(candidates, await store.all());
      if (options.length < 2) throw new RequestError(409, 'No session is at work to choose');
      await store.askRouting(id, { reason: reason.trim(), options });
      arrivals.note();
      // Silence decides it too, and whoever starts sessions is to hear of that.
      setTimeout(() => arrivals.note(), answersRoutingWithinMs).unref();
    } else if (action === 'POST /never-began') {
      await store.neverBegan(id);
    } else if (action === 'POST /hand-back') {
      if (!openSession(feedback)?.hasJoined) throw new RequestError(409, 'Only feedback given to a session already at work can be handed back');
      await store.handBack(id);
      arrivals.note();
    } else if (action === 'POST /join') {
      const { withId, reason } = await readJson(request);
      if (reason !== undefined && typeof reason !== 'string') throw new RequestError(400, 'reason must be text');
      await store.join(id, checkedJoin(feedback, typeof withId === 'string' ? await store.find(withId) : null, await store.all()), reason?.trim());
      arrivals.note();
    } else if (action === 'POST /split') {
      const { joint } = currentRound(feedback);
      if (!joint || isResolved) throw new RequestError(409, 'It is not worked as one with another');
      const { byUser } = await readJson(request);
      await store.split(id);
      // The session at work on the other may hold this one's part already.
      if (byUser === true && (await servedWithId(joint.withId))?.status === 'working') {
        await store.followUp(joint.withId, randomUUID(), {
          at: new Date().toISOString(),
          text: `I split “${(feedback.summary ?? feedback.message).slice(0, 120)}” (${id}) off: it gets a session of its own, so leave its part out of what you ship.`,
          pictures: [],
        });
      }
      arrivals.note();
    } else if (action === 'POST /progress') {
      await store.progress(id, progressReport(await readJson(request)));
    } else if (action === 'POST /changes') {
      const { changesSoFar } = await readJson(request);
      if (changesSoFar !== null && !isChanges(changesSoFar)) {
        throw new RequestError(400, 'changesSoFar must be null, or commits, a commitCount, and repos of repo and diff');
      }
      await store.keepChangesSoFar(id, changesSoFar);
    } else if (action === 'POST /plan') {
      const { steps, done, summary } = await readJson(request);
      if (summary !== undefined && (typeof summary !== 'string' || !summary.trim() || summary.trim().length > maxSummaryLength)) {
        throw new RequestError(400, `summary must be one sentence of at most ${maxSummaryLength} characters`);
      }
      if (currentRound(feedback).joint) {
        throw new RequestError(409, `It is worked as one with ${currentRound(feedback).joint.withId}: report the plan there, naming this item on its steps`);
      }
      const isTitle = (title) => typeof title === 'string' && title.trim() && title.length <= maxPlanStepLength;
      const stepOf = (step) => (typeof step === 'string' ? { title: step } : { title: step?.title, item: step?.item });
      const isStep = (step) => isTitle(stepOf(step).title) && ['undefined', 'string'].includes(typeof stepOf(step).item);
      if (steps !== undefined && (!Array.isArray(steps) || steps.length === 0 || steps.length > maxPlanSteps || !steps.every(isStep))) {
        throw new RequestError(400, `steps must be 1 to ${maxPlanSteps} short titles`);
      }
      if (!Number.isInteger(done) || done < 0 || done > (steps?.length ?? maxPlanSteps)) {
        throw new RequestError(400, 'done must count the steps finished, from the first');
      }
      if (!(await store.plan(id, { steps: steps?.map(stepOf), done, summary: summary?.trim() }))) {
        throw new RequestError(409, 'done counts more steps than the plan has: send steps');
      }
    } else if (action === 'POST /stop') {
      if (!(await servedWithId(id)).canStop) throw new RequestError(409, 'No session on it can be stopped');
      await store.requestStop(id);
      arrivals.note();
    } else if (action === 'POST /stopped') {
      await store.stopped(id);
    } else if (action === 'POST /interrupt') {
      if (!(await servedWithId(id)).canInterrupt || unreadFollowUps(feedback).length === 0) {
        throw new RequestError(409, 'There is nothing to interrupt for');
      }
      await store.requestInterrupt(id);
      arrivals.note();
    } else if (action === 'POST /interrupted') {
      await store.interrupted(id);
    } else if (action === 'POST /read') {
      const { messageIds } = await readJson(request);
      if (!Array.isArray(messageIds)) throw new RequestError(400, 'messageIds must be a list');
      await store.read(id, messageIds);
    } else if (action === 'POST /conversation') {
      const { from, text, question } = await readJson(request);
      if (!['user', 'claude'].includes(from) || typeof text !== 'string' || !text.trim()) {
        throw new RequestError(400, 'A message needs from (user or claude) and text');
      }
      if (question !== undefined && (typeof question !== 'string' || from !== 'user')) {
        throw new RequestError(400, 'question must be text that the user answered');
      }
      await store.say(id, { from, text: text.trim().slice(0, maxMessageLength), question });
    } else if (action === 'POST /review') {
      const { kind, ...review } = await reviewIn(request);
      if (isResolved) throw new RequestError(409, 'Already resolved');
      if (!feedback.designFirst) throw new RequestError(409, 'The user did not ask to see designs first');
      if (kind === 'build' && !designReviewOf(feedback)?.answeredAt) throw new RequestError(409, 'The user has not picked a design yet');
      await store.askReview(id, kind, review);
    } else if (action === 'POST /ship') {
      const {
        apps, resolution, changeSummary, preApprovalQuote, beforeScreenshotPngBase64, afterScreenshotPngBase64,
      } = await readJson(request);
      if (!Array.isArray(apps) || !apps.every((app) => typeof app === 'string' && app)) {
        throw new RequestError(400, 'apps must list project ids');
      }
      checkResolution({ resolution, changeSummary, preApprovalQuote }, feedback);
      if (isResolved) throw new RequestError(409, 'Already resolved');
      const unshipped = joinedTo(await store.all(), id).filter((other) => !currentRound(other).shipment);
      if (unshipped.length > 0) {
        throw new RequestError(409, `Ship what is joined to it first, or split it off: ${unshipped.map((other) => other.id).join(', ')}`);
      }
      if (preApprovalQuote === undefined && !currentRound(feedback).earlierResult && ![null, 'ship'].includes(designFirstStep(feedback))) {
        throw new RequestError(409, 'The user has not approved what was built yet. Ask with review_build first');
      }
      await store.ship(id, {
        apps,
        resolution: resolution.trim(),
        changeSummary: changeSummary?.trim(),
        preApprovalQuote: preApprovalQuote?.trim(),
        before: decodePng(beforeScreenshotPngBase64, 'beforeScreenshotPngBase64'),
        after: decodePng(afterScreenshotPngBase64, 'afterScreenshotPngBase64'),
      });
      // The factory and the session starter both act on it.
      arrivals.note();
    } else if (action === 'POST /landed') {
      const { outcome } = await readJson(request);
      if (typeof outcome?.message !== 'string') throw new RequestError(400, 'outcome must be what the release train said');
      if (!currentRound(feedback).shipment) throw new RequestError(409, 'The factory does not have it');
      await store.noteLanded(id, outcome);
    } else if (action === 'POST /send-back') {
      const { reason } = await readJson(request);
      if (typeof reason !== 'string' || !reason.trim()) throw new RequestError(400, 'reason must say what failed');
      if (!currentRound(feedback).shipment) throw new RequestError(409, 'The factory does not have it');
      await store.sendBack(id, reason.trim().slice(0, maxMessageLength));
      arrivals.note();
    } else if (action === 'POST /resolve') {
      const {
        resolution, changeSummary, isDropped, preApprovalQuote, beforeScreenshotPngBase64, afterScreenshotPngBase64, changes,
      } = await readJson(request);
      if (changes !== undefined && !isChanges(changes)) {
        throw new RequestError(400, 'changes needs commits, a commitCount, and repos of repo and diff');
      }
      checkResolution({ resolution, changeSummary, preApprovalQuote }, feedback);
      // What a question reopened was approved, or needed no approval, when first resolved.
      const wasResolved = isResolved || Boolean(currentRound(feedback).earlierResult);
      const isShipped = Boolean(currentRound(feedback).shipment);
      if (!wasResolved && !isShipped && !isDropped && preApprovalQuote === undefined && ![null, 'ship'].includes(designFirstStep(feedback))) {
        throw new RequestError(409, 'The user has not approved what was built yet. Ask with review_build first');
      }
      await store.resolve(id, resolution.trim(), {
        changeSummary: changeSummary?.trim(),
        isDropped: isDropped === true,
        preApprovalQuote: preApprovalQuote?.trim(),
        changes,
        before: decodePng(beforeScreenshotPngBase64, 'beforeScreenshotPngBase64'),
        after: decodePng(afterScreenshotPngBase64, 'afterScreenshotPngBase64'),
      });
    }
    sendJson(response, 200, await servedWithId(id));
  }

  return createServer(async (request, response) => {
    try {
      await answer(request, response);
    } catch (error) {
      if (error instanceof JoinedUnresolved) error.status = 409;
      if (!error.status) console.error(error);
      // The rest of a refused body is never read, so the connection cannot be reused.
      response.setHeader('Connection', 'close');
      sendJson(response, error.status ?? 500, { error: error.status ? error.message : 'Server error' });
    }
  });
}

function sendJson(response, status, body) {
  response.writeHead(status, { 'Content-Type': 'application/json' }).end(JSON.stringify(body));
}

async function readJson(request) {
  const chunks = [];
  let byteCount = 0;
  for await (const chunk of request) {
    byteCount += chunk.length;
    if (byteCount > maxBodyBytes) throw new RequestError(413, 'Feedback is too large');
    chunks.push(chunk);
  }
  if (byteCount === 0) return {};
  try {
    const body = JSON.parse(Buffer.concat(chunks).toString());
    if (body && typeof body === 'object') return body;
  } catch {}
  throw new RequestError(400, 'Body must be a JSON object');
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const port = Number(process.env.PORT ?? 3005);
  const password = process.env.FEEDBACK_PASSWORD;
  if (!password) {
    console.error('Set FEEDBACK_PASSWORD');
    process.exit(1);
  }
  const root = process.env.FEEDBACK_ROOT ?? '/data';
  createFeedbackServer({
    store: new FeedbackStore(root),
    password,
  }).listen(port, () => console.log(`App feedback listening on port ${port}`));
}
