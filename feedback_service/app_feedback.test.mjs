import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { after, before, beforeEach, test } from 'node:test';
import { FeedbackStore } from './feedback_store.mjs';
import { QuestionBoard } from './question_board.mjs';
import { createFeedbackServer } from './server.mjs';
import { progressAfter } from './session_progress.mjs';

const password = 'long shared password';
const png = Buffer.concat([
  Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
  Buffer.from('pixels'),
]);
let root;
let server;
let baseUrl;
let clock = Date.now;

before(async () => {
  root = await mkdtemp(join(tmpdir(), 'app_feedback_'));
  server = createFeedbackServer({ store: new FeedbackStore(root), password, now: () => clock(), arrivalHoldMs: 100 });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  baseUrl = `http://127.0.0.1:${server.address().port}`;
});
beforeEach(async () => {
  await rm(root, { recursive: true });
  await mkdir(root);
});
after(async () => {
  server.close();
  await rm(root, { recursive: true });
});

const call = (method, path, { authorization = `Bearer ${password}`, body } = {}) =>
  fetch(baseUrl + path, {
    method,
    headers: { Authorization: authorization },
    body: body && JSON.stringify(body),
  });

const send = (id, body = {}, authorization) =>
  call('PUT', `/feedback/${id}`, {
    authorization,
    body: { app: 'workouts', message: 'Rest timer covers the set list', sentAt: '2026-12-24T18:00:00Z', platform: 'ios', ...body },
  });

const listed = async (query = '') => (await (await call('GET', `/feedback${query}`)).json()).feedback;

/** Takes what the service says comes next, as the session starter does, `minutes` from now. Resolves to its id. */
async function startNext({ minutes = 0 } = {}) {
  clock = () => Date.now() + minutes * 60_000;
  try {
    const { feedback } = await (await call('GET', '/next')).json();
    if (!feedback) return null;
    await call('POST', `/feedback/${feedback.id}/start`, { body: {} });
    return feedback.id;
  } finally {
    clock = Date.now;
  }
}

test('a step keeps the time it began while the reports about it go on', () => {
  const began = progressAfter(undefined, { step: 'Running tests' }, '2026-01-01T10:00:00Z');
  const ended = progressAfter(began, { step: 'Running tests' }, '2026-01-01T10:04:00Z');
  assert.equal(ended.stepStartedAt, '2026-01-01T10:00:00Z');
  assert.equal(progressAfter(ended, { step: 'Editing a.dart' }, '2026-01-01T10:05:00Z').stepStartedAt, '2026-01-01T10:05:00Z');
});

test('feedback reads back under the app that sent it, screenshot intact', async () => {
  const id = randomUUID();
  assert.equal((await send(id, { screenshotPngBase64: png.toString('base64') })).status, 200);

  const [feedback] = await listed();
  assert.equal(feedback.app, 'workouts');
  assert.equal(feedback.message, 'Rest timer covers the set list');
  assert.equal(feedback.hasScreenshot, true);
  const screenshot = await call('GET', `/feedback/${id}/screenshot`);
  assert.deepEqual(Buffer.from(await screenshot.arrayBuffer()), png);
});

test('marked-up feedback keeps the clean picture, the marked one and the marks apart', async () => {
  const id = randomUUID();
  const marked = Buffer.concat([png, Buffer.from('marks')]);
  const screenshotMarkup = { imageWidth: 10, imageHeight: 10, marks: [{ number: 1, kind: 'point', x: 1, y: 2, note: 'here' }] };
  const sent = await send(id, {
    screenshotPngBase64: png.toString('base64'),
    markedScreenshotPngBase64: marked.toString('base64'),
    screenshotMarkup,
  });
  assert.equal(sent.status, 200);

  const [feedback] = await listed();
  assert.deepEqual(feedback.screenshotMarkup, screenshotMarkup);
  assert.equal(feedback.hasMarkedScreenshot, true);
  for (const [route, picture] of [['screenshot', png], ['marked-screenshot', marked]]) {
    const served = await call('GET', `/feedback/${id}/${route}`);
    assert.deepEqual(Buffer.from(await served.arrayBuffer()), picture, route);
  }
  assert.equal((await call('GET', `/feedback/${id}/marked-screenshot`, { authorization: '' })).status, 401);
  assert.equal((await send(randomUUID(), { screenshotMarkup })).status, 400);
});

test('pictures attached to new feedback are kept and served, and can be all it says', async () => {
  const id = randomUUID();
  const second = Buffer.concat([png, Buffer.from('second')]);
  const marked = Buffer.concat([png, Buffer.from('marks')]);
  const pictures = [
    { pngBase64: png.toString('base64'), markedPngBase64: null, markup: null },
    { pngBase64: second.toString('base64'), markedPngBase64: marked.toString('base64'), markup: { marks: [] } },
  ];
  assert.equal((await send(id, { message: '', pictures })).status, 200);

  const [feedback] = await listed();
  assert.equal(feedback.hasScreenshot, false);
  assert.deepEqual(feedback.pictures.map(({ label }) => label), ['Picture 1', 'Picture 2']);
  const served = async (file) => Buffer.from(await (await call('GET', `/feedback/${id}/pictures/${file}`)).arrayBuffer());
  assert.deepEqual(await served(feedback.pictures[0].file), png);
  assert.deepEqual(await served(feedback.pictures[1].file), second);
  assert.deepEqual(await served(feedback.pictures[1].markedFile), marked);
  assert.equal((await send(randomUUID(), { pictures: Array(7).fill(pictures[0]) })).status, 400);
  assert.equal((await send(randomUUID(), { pictures: [{ pngBase64: 'aGVsbG8=' }] })).status, 400);
});

test('sending the same feedback again changes nothing, even once resolved', async () => {
  const id = randomUUID();
  await send(id);
  await call('POST', `/feedback/${id}/resolve`, { body: { resolution: 'Moved the timer' } });

  assert.equal((await send(id, { message: 'other' })).status, 200);

  assert.deepEqual(await listed(), []);
  const [resolved] = await listed('?status=resolved');
  assert.equal(resolved.message, 'Rest timer covers the set list');
  assert.equal(resolved.resolution, 'Moved the timer');
});

test('started feedback stays open until resolved, and cannot be started after', async () => {
  const id = randomUUID();
  await send(id);
  assert.equal((await listed())[0].startedAt, undefined);

  assert.equal((await call('POST', `/feedback/${id}/start`)).status, 200);
  const [started] = await listed();
  assert.ok(Math.abs(Date.now() - Date.parse(started.startedAt)) < 60_000);
  assert.equal(started.message, 'Rest timer covers the set list');

  await call('POST', `/feedback/${id}/resolve`, { body: { resolution: 'Moved the timer' } });
  const [resolved] = await listed('?status=resolved');
  assert.equal(resolved.startedAt, started.startedAt);
  assert.equal((await call('POST', `/feedback/${id}/start`)).status, 409);
  assert.equal((await call('POST', `/feedback/${randomUUID()}/start`)).status, 404);
});

test('progress keeps what it is not told again, refuses what it does not know, and never undoes a resolve', async () => {
  const id = randomUUID();
  await send(id);
  await call('POST', `/feedback/${id}/start`);
  const report = (body) => call('POST', `/feedback/${id}/progress`, { body });
  await report({ step: 'Editing a.dart', note: 'Found it', saidAt: '2026-12-24T18:00:00Z', activity: 'changing' });
  await report({ step: 'Reading b.dart', note: 'Found it', activity: 'reading' });
  await report({ step: 'Reading c.dart', activity: 'reading' });
  const { progress } = await (await call('GET', `/feedback/${id}`)).json();
  assert.deepEqual([progress.step, progress.note], ['Reading c.dart', 'Found it']);
  assert.deepEqual(progress.diary, [{ at: '2026-12-24T18:00:00Z', text: 'Found it' }]);
  assert.deepEqual(progress.spans.map(({ activity }) => activity), ['changing', 'reading']);
  for (const wrong of [{ step: 's', activity: 'napping' }, { step: 's', stage: 'fixing' }, { note: 'no step' }]) {
    assert.equal((await report(wrong)).status, 400);
  }
  await Promise.all([call('POST', `/feedback/${id}/resolve`, { body: { resolution: 'done' } }), report({ step: 'late' })]);
  assert.equal((await (await call('GET', `/feedback/${id}`)).json()).status, 'resolved');
});

test('the work record keeps each finished session, through a resolve and a reopening', async () => {
  const id = randomUUID();
  await send(id);
  const stands = async () => (await (await call('GET', `/feedback/${id}`)).json());
  const work = async () => (await (await call('GET', `/feedback/${id}/work`)).json()).sessions;
  const session = async (step) => {
    await call('POST', `/feedback/${id}/start`);
    await call('POST', `/feedback/${id}/plan`, { body: { steps: [step], done: 0 } });
    await call('POST', `/feedback/${id}/progress`, { body: { step, note: step, activity: 'reading' } });
  };

  await session('First');
  // The session at work is on screen already, as `progress`.
  assert.deepEqual([(await stands()).pastSessionCount, await work()], [undefined, []]);
  await session('Second');
  assert.equal((await stands()).pastSessionCount, 1);
  await call('POST', `/feedback/${id}/resolve`, { body: { resolution: 'done' } });

  const resolved = await stands();
  assert.deepEqual([resolved.progress, resolved.pastSessionCount], [undefined, 2]);
  assert.deepEqual((await work()).map(({ progress }) => [progress.plan[0].title, progress.diary[0].text, progress.spans.length]),
    [['First', 'First', 1], ['Second', 'Second', 1]]);

  await call('PUT', `/feedback/${id}/follow-ups/${randomUUID()}`, { body: { text: 'again' } });
  assert.equal((await stands()).pastSessionCount, 2);
});

test('which session had the item outlasts its resolve', async () => {
  const id = randomUUID();
  await send(id);
  await call('POST', `/feedback/${id}/start`, { body: { claudeSession: 'aaaa1111' } });
  await call('POST', `/feedback/${id}/resolve`, { body: { resolution: 'done' } });
  assert.equal((await (await call('GET', `/feedback/${id}`)).json()).workedInSession, 'aaaa1111');
});

test('resolving ticks what is left of the plan, and dropping does not', async () => {
  const planAfterResolving = async (body) => {
    const id = randomUUID();
    await send(id);
    await call('POST', `/feedback/${id}/start`);
    const plan = async (report) => (await call('POST', `/feedback/${id}/plan`, { body: report })).status;
    assert.equal(await plan({ done: 0 }), 409);
    assert.equal(await plan({ steps: ['Fix it', 'Resolve'], done: 0 }), 200);
    assert.equal(await plan({ done: 3 }), 409);
    assert.equal(await plan({ done: 1 }), 200);
    await call('POST', `/feedback/${id}/resolve`, { body: { resolution: 'done', ...body } });
    const [{ progress }] = (await (await call('GET', `/feedback/${id}/work`)).json()).sessions;
    return progress.plan.map(({ title, doneAt }) => [title, Boolean(doneAt)]);
  };

  assert.deepEqual(await planAfterResolving({}), [['Fix it', true], ['Resolve', true]]);
  assert.deepEqual(await planAfterResolving({ isDropped: true }), [['Fix it', true], ['Resolve', false]]);
});

test('resolving ticks the plan of a session another took over from', async () => {
  const id = randomUUID();
  await send(id);
  const work = async (body) => {
    await call('POST', `/feedback/${id}/start`);
    await call('POST', `/feedback/${id}/plan`, { body });
  };
  await work({ steps: ['Fix it', 'Test it'], done: 1 });
  await work({ steps: ['Test it'], done: 0 });
  await call('POST', `/feedback/${id}/resolve`, { body: { resolution: 'done' } });

  const { sessions } = await (await call('GET', `/feedback/${id}/work`)).json();
  assert.deepEqual(sessions.flatMap(({ progress }) => progress.plan.map(({ doneAt }) => Boolean(doneAt))), [true, true, true]);
});

test("a plan keeps when each step was done, and shows before anything else is reported", async () => {
  const id = randomUUID();
  await send(id);
  await call('POST', `/feedback/${id}/start`);
  const plan = async (steps, done) => {
    const response = await call('POST', `/feedback/${id}/plan`, { body: { steps, done } });
    return response.ok ? (await (await call('GET', `/feedback/${id}`)).json()).progress.plan : response.status;
  };
  const [first] = await plan(['Find it', 'Fix it'], 1);
  assert.ok(first.doneAt);
  const later = await plan(['Find it', 'Fix it', 'Ship it'], 2);
  assert.equal(later[0].doneAt, first.doneAt);
  assert.deepEqual(later.map(({ doneAt }) => Boolean(doneAt)), [true, true, false]);
  assert.equal(await plan([], 0), 400);
  assert.equal(await plan(['Find it'], 2), 400);
});

test('an edit counts as changing, and landing does not take the files back', async () => {
  const id = randomUUID();
  await send(id);
  await call('POST', `/feedback/${id}/start`);
  const report = async (body) => {
    await call('POST', `/feedback/${id}/progress`, { body: { step: 's', ...body } });
    return (await (await call('GET', `/feedback/${id}`)).json()).progress;
  };
  const app = ['Flutter/workbench/lib/a.dart'];
  await report({ files: [], fingerprint: 'none', activity: 'running' });
  // A shell script's edit is a change, though the command read as running.
  let progress = await report({ files: app, fingerprint: 'one' });
  assert.deepEqual(progress.spans.map(({ activity }) => activity), ['changing']);
  // Landing empties the copy, which is not the changes being taken back.
  progress = await report({ files: [], fingerprint: 'none', hasLanded: true });
  assert.equal(progress.files.length, 1);
  assert.ok(progress.landedAt);
});

test("the server's container holds every file its own files import", async () => {
  const dockerfile = await readFile(new URL('Dockerfile', import.meta.url), 'utf8');
  const copied = dockerfile.match(/^COPY (.+) \.\/$/m)[1].split(' ');
  for (const file of copied.filter((file) => file.endsWith('.mjs'))) {
    const source = await readFile(new URL(file, import.meta.url), 'utf8');
    for (const [, imported] of source.matchAll(/from '\.\/([^']+)'/g)) assert.ok(copied.includes(imported), `${file} imports ${imported}`);
  }
});

test('a resolve keeps the diff of what landed, which its counts are read from', async () => {
  const id = randomUUID();
  await send(id);
  const resolve = (body) => call('POST', `/feedback/${id}/resolve`, { body });
  assert.equal((await call('GET', `/feedback/${id}/changes`)).status, 404);
  assert.equal((await resolve({ resolution: 'Done', changes: { repos: [] } })).status, 400);
  const changes = {
    commits: [{ repo: 'Flutter/app', base: 'a', head: 'b' }],
    commitCount: 2,
    repos: [{ repo: 'Flutter/app', diff: 'diff --git a/x b/x\n--- a/x\n+++ b/x\n@@ -1 +1,2 @@\n--- a comment\n+two\n+three' }],
  };
  const resolved = await (await resolve({ resolution: 'Done', changes })).json();
  assert.deepEqual(resolved.changes, { commitCount: 2, repoCount: 1, added: 2, removed: 1 });
  assert.deepEqual(await (await call('GET', `/feedback/${id}/changes`)).json(), changes);
  assert.deepEqual((await (await resolve({ resolution: 'Reworded' })).json()).changes, resolved.changes);
});

test('the diff of unresolved work is served until a resolve says what landed', async () => {
  const id = randomUUID();
  await send(id);
  const keep = (changesSoFar) => call('POST', `/feedback/${id}/changes`, { body: { changesSoFar } });
  const unlanded = { commits: [], commitCount: 0, repos: [{ repo: 'Flutter/app', diff: 'diff --git a/x b/x\n@@ -1 +1 @@\n-one\n+two' }] };
  assert.equal((await keep({ repos: [] })).status, 400);
  assert.deepEqual((await (await keep(unlanded)).json()).changes, { commitCount: 0, repoCount: 1, added: 1, removed: 1 });
  assert.deepEqual(await (await call('GET', `/feedback/${id}/changes`)).json(), unlanded);
  assert.equal((await (await keep(null)).json()).changes, undefined);
  assert.equal((await call('GET', `/feedback/${id}/changes`)).status, 404);

  await keep(unlanded);
  const dropped = await (await call('POST', `/feedback/${id}/resolve`, { body: { resolution: 'Dropped', isDropped: true } })).json();
  assert.equal(dropped.changes, undefined);
  assert.equal((await (await keep(unlanded)).json()).changes, undefined);
  assert.equal((await call('GET', `/feedback/${id}/changes`)).status, 404);
});

test('a resolve says what was done, and keeps the pictures of the fix', async () => {
  const id = randomUUID();
  await send(id);
  const resolve = (body) => call('POST', `/feedback/${id}/resolve`, { body });
  for (const body of [{}, { resolution: '  ' }, { note: 'Moved the timer' }]) {
    assert.equal((await resolve(body)).status, 400);
  }
  assert.equal((await listed()).length, 1);

  const fixed = Buffer.concat([png, Buffer.from('fixed')]);
  const resolved = await (await resolve({ resolution: 'Moved the timer', afterScreenshotPngBase64: fixed.toString('base64') })).json();
  assert.equal(resolved.hasAfterScreenshot, true);
  assert.equal(resolved.hasBeforeScreenshot, undefined);
  const served = await call('GET', `/feedback/${id}/after-screenshot`);
  assert.deepEqual(Buffer.from(await served.arrayBuffer()), fixed);
  assert.equal((await call('GET', `/feedback/${id}/before-screenshot`)).status, 404);
  assert.equal((await call('GET', `/feedback/${id}/after-screenshot`, { authorization: '' })).status, 401);

  const reworded = await (await resolve({ resolution: 'Moved the timer under the list' })).json();
  assert.equal(reworded.resolvedAt, resolved.resolvedAt);
  assert.equal(reworded.hasAfterScreenshot, true);

  for (const changeSummary of ['  ', 'x'.repeat(91), 7]) {
    assert.equal((await resolve({ resolution: 'Moved it', changeSummary })).status, 400);
  }
  const summarized = await (await resolve({ resolution: 'Moved it', changeSummary: ' Moved the timer. ' })).json();
  assert.equal(summarized.changeSummary, 'Moved the timer.');
  assert.equal((await (await resolve({ resolution: 'Moved it again' })).json()).changeSummary, undefined);
});

test('lists oldest first and filters by app', async () => {
  await send(randomUUID(), { message: 'second', sentAt: '2026-12-24T19:00:00+01:00' });
  await send(randomUUID(), { message: 'first', sentAt: '2026-12-24T17:00:00Z' });
  await send(randomUUID(), { app: 'workbench', message: 'mine' });

  assert.deepEqual((await listed('?app=workouts')).map((item) => item.message), ['first', 'second']);
  assert.equal((await listed()).length, 3);
});

test('nothing but health answers without the password', async () => {
  const id = randomUUID();
  await send(id);
  for (const authorization of ['', 'Bearer ', 'Bearer guess', password, `Bearer ${password}x`]) {
    assert.equal((await send(randomUUID(), {}, authorization)).status, 401);
    for (const [method, path] of [
      ['GET', '/feedback'],
      ['GET', `/feedback/${id}`],
      ['GET', `/feedback/${id}/screenshot`],
      ['POST', `/feedback/${id}/start`],
      ['POST', `/feedback/${id}/resolve`],
    ]) {
      assert.equal((await call(method, path, { authorization })).status, 401, `${method} ${path}`);
    }
  }
  const [untouched, ...others] = await listed();
  assert.equal(untouched.startedAt, undefined);
  assert.deepEqual(others, []);
  assert.equal((await call('GET', '/health', { authorization: '' })).status, 200);
});

test('refuses what is not feedback', async () => {
  assert.equal((await send(randomUUID(), { app: ' ' })).status, 400);
  assert.equal((await send(randomUUID(), { message: '  ' })).status, 400);
  assert.equal((await send(randomUUID(), { sentAt: 'yesterday' })).status, 400);
  assert.equal((await send(randomUUID(), { screenshotPngBase64: 'aGVsbG8=' })).status, 400);
  assert.equal((await send('..%2f..%2fetc')).status, 404);
  assert.equal((await send(randomUUID(), { screenshotPngBase64: 'A'.repeat(101 * 1024 * 1024) })
    .catch(() => ({ status: 413 }))).status, 413);
  assert.equal((await call('GET', `/feedback/${randomUUID()}`)).status, 404);
  assert.deepEqual(await listed(), []);
});

test('reviews saved on rounds, before all were kept, still read and answer', async () => {
  const id = randomUUID();
  await send(id, { designFirst: true });
  const designReview = { id: randomUUID(), askedAt: '2026-12-24T18:00:00Z', question: 'Which?', context: 'Why', options: [{ label: 'One' }], pictures: [], answer: 'One', answeredAt: '2026-12-24T19:00:00Z' };
  const buildReview = { ...designReview, id: randomUUID(), question: 'Ship it?', answer: undefined, answeredAt: undefined };
  const path = join(root, id, 'feedback.json');
  const saved = JSON.parse(await readFile(path, 'utf8'));
  await writeFile(path, JSON.stringify({ ...saved, rounds: [{ sessions: [], designReview }, { sessions: [], designReview, buildReview }] }));

  assert.equal((await listed())[0].designFirstStep, 'review');
  assert.deepEqual((await listed())[0].reviews.map(({ kind }) => kind), ['design', 'build']);
  assert.equal((await answerQuestion((await openQuestions())[0], 'Ship it')).status, 200);
  assert.equal((await listed())[0].designFirstStep, 'ship');
});

test('feedback reads as shipping from a command that ships until code changes again', async () => {
  const id = randomUUID();
  await send(id);
  await call('POST', `/feedback/${id}/start`, { body: { claudeSession: 'abcd1234', isIsolated: true } });
  const shippingAfter = async (activity) => {
    await call('POST', `/feedback/${id}/progress`, { body: { step: 'Working', activity } });
    const item = (await listed()).find((feedback) => feedback.id === id);
    assert.equal(item.status, 'working');
    return item.isShipping;
  };
  assert.equal(await shippingAfter('changing'), undefined);
  assert.equal(await shippingAfter('running'), undefined);
  assert.equal(await shippingAfter('shipping'), true);
  // Waiting for the release train and checking the deploys are part of it.
  assert.equal(await shippingAfter('reading'), true);
  assert.equal(await shippingAfter('running'), true);
  assert.equal(await shippingAfter('changing'), undefined);
});

/** Runs question_hook.mjs as Claude Code would, with `root` as the home folder. */
function hook(event) {
  const child = spawn('node', [fileURLToPath(new URL('question_hook.mjs', import.meta.url))], {
    env: { ...process.env, HOME: root, FEEDBACK_URLS: baseUrl, FEEDBACK_PASSWORD: password, QUESTION_POLL_MS: '20' },
  });
  let stdout = '';
  let stderr = '';
  child.stdout.on('data', (data) => (stdout += data));
  child.stderr.on('data', (data) => (stderr += data));
  child.stdin.end(JSON.stringify({ cwd: '/work/Active', transcript_path: '/none', ...event }));
  return new Promise((resolve) => child.on('close', (code) => resolve({ code, stdout, stderr })));
}

const openQuestions = async () => (await (await call('GET', '/questions')).json()).questions;

async function firstOpenQuestion() {
  for (;;) {
    const [question] = await openQuestions();
    if (question) return question;
    await new Promise((resolve) => setTimeout(resolve, 20));
  }
}

const answerQuestion = ({ sessionId, id, questions: [{ question }] }, answer) =>
  call('POST', `/questions/${sessionId}/answer`, { body: { id, answers: { [question]: answer } } });

test('a question nobody is waiting on any more is not offered', () => {
  let now = 0;
  const board = new QuestionBoard(() => now);
  board.keep('session', { id: 'q', questions: [] });
  assert.equal(board.open().length, 1);
  now = 60_000;
  assert.deepEqual(board.open(), []);
  assert.equal(board.answer('session', 'q', {}), false);
});

const conversationOf = async (id) => (await (await call('GET', `/feedback/${id}`)).json()).conversation ?? [];
const said = async (id) => (await conversationOf(id)).map(({ from, text }) => `${from}: ${text}`);

const followUp = (id, text, { messageId = randomUUID(), sentAt = new Date().toISOString(), pictures } = {}) =>
  call('PUT', `/feedback/${id}/follow-ups/${messageId}`, { body: { text, sentAt, pictures } });

test('a follow-up on resolved feedback reopens it for a new session, and keeps the earlier result', async () => {
  const id = randomUUID();
  await send(id);
  await call('POST', `/feedback/${id}/start`);
  await call('POST', `/feedback/${id}/resolve`, { body: { resolution: 'Moved it', changeSummary: 'Moved it.', afterScreenshotPngBase64: png.toString('base64') } });
  assert.equal((await followUp(id, '')).status, 400);
  await followUp(id, 'Now it covers the title');

  const [reopened] = await listed();
  assert.equal(reopened.id, id);
  for (const field of ['startedAt', 'resolvedAt', 'resolution', 'changeSummary', 'hasAfterScreenshot']) assert.equal(reopened[field], undefined);
  assert.deepEqual(await said(id), ['claude: Moved it', 'user: Now it covers the title']);
  const [{ pictures: [after] }] = await conversationOf(id);
  assert.equal((await call('GET', `/feedback/${id}/pictures/${after.file}`)).status, 200);

  assert.equal(await startNext(), id);

  // The next fix shows its own picture, and the earlier one stays in the conversation.
  await call('POST', `/feedback/${id}/read`, { body: { messageIds: [(await conversationOf(id)).at(-1).id] } });
  const second = Buffer.concat([png, Buffer.from('second')]);
  await call('POST', `/feedback/${id}/resolve`, { body: { resolution: 'Moved again', afterScreenshotPngBase64: second.toString('base64') } });
  const pictureAt = async (path) => Buffer.from(await (await call('GET', `/feedback/${id}/${path}`)).arrayBuffer());
  assert.deepEqual(await pictureAt('after-screenshot'), second);
  assert.deepEqual(await pictureAt(`pictures/${after.file}`), png);
});

test('a follow-up answers an open design review, and the picks stay in the conversation', async () => {
  const id = randomUUID();
  await send(id, { designFirst: true });
  const names = ['A', 'B', 'C', 'D', 'E'];
  const review = (body) => call('POST', `/feedback/${id}/review`, { body });
  const designs = {
    kind: 'design', question: 'Which design should be built?', context: 'See it at once.',
    options: names.map((label) => ({ label })),
    pictures: names.map((option) => ({ label: option, option, data: png.toString('base64') })),
  };
  assert.equal((await review(designs)).status, 200);
  await followUp(id, 'B, but with the bar of D');
  assert.deepEqual(await openQuestions(), []);
  assert.equal((await listed())[0].designFirstStep, 'build');
  assert.equal((await review(designs)).status, 409, 'the follow-up is unread');
  await call('POST', `/feedback/${id}/read`, { body: { messageIds: [(await conversationOf(id)).at(-1).id] } });
  await review(designs);
  await answerQuestion(await firstOpenQuestion(), 'C');

  const conversation = await conversationOf(id);
  assert.deepEqual(conversation.map(({ text, pictures }) => [text, pictures?.length]), [
    ['See it at once.\n\nWhich design should be built?', 5], ['B, but with the bar of D', undefined],
    ['See it at once.\n\nWhich design should be built?', 1], ['C', undefined],
  ]);
});

test('unsending the follow-up that answered a review asks it again', async () => {
  const id = randomUUID();
  await send(id, { designFirst: true });
  const names = ['A', 'B', 'C', 'D', 'E'];
  const review = (body) => call('POST', `/feedback/${id}/review`, { body });
  const designs = {
    kind: 'design', question: 'Which design should be built?', context: 'See it at once.',
    options: names.map((label) => ({ label })),
    pictures: names.map((option) => ({ label: option, option, data: png.toString('base64') })),
  };
  assert.equal((await review(designs)).status, 200);
  const messageId = randomUUID();
  await followUp(id, 'B, but with the bar of D', { messageId });
  assert.equal((await unsend(id, messageId)).status, 200);
  assert.equal((await openQuestions()).length, 1);
  assert.equal((await servedItem(id)).status, 'review');
  assert.deepEqual(await said(id), []);
});

test('the summary a session gives names the feedback after the session too', async () => {
  const id = randomUUID();
  await send(id);
  await call('POST', `/feedback/${id}/start`);
  const plan = (body) => call('POST', `/feedback/${id}/plan`, { body: { steps: ['Fix it'], done: 0, ...body } });
  assert.equal((await plan({ summary: 'x'.repeat(141) })).status, 400);
  await plan({ summary: ' The rest timer covers the set list. ' });
  await plan({});
  assert.equal((await listed())[0].summary, 'The rest timer covers the set list.');

  await call('POST', `/feedback/${id}/resolve`, { body: { resolution: 'Moved the timer' } });
  assert.equal((await listed('?status=resolved'))[0].summary, 'The rest timer covers the set list.');
});

test('design-first feedback resolves without reviews only on words the user sent in a follow-up of this round', async () => {
  const id = randomUUID();
  await send(id, { designFirst: true, sentAt: '2026-12-24T18:00:00Z' });
  await call('POST', `/feedback/${id}/start`);
  const resolveOn = (preApprovalQuote) =>
    call('POST', `/feedback/${id}/resolve`, { body: { resolution: 'Shipped', preApprovalQuote } });
  const followUp = async (text) => {
    await call('PUT', `/feedback/${id}/follow-ups/${randomUUID()}`, { body: { text, sentAt: new Date().toISOString(), pictures: [] } });
    const { conversation } = (await listed('?status=all')).find((item) => item.id === id);
    await call('POST', `/feedback/${id}/read`, { body: { messageIds: conversation.map((message) => message.id) } });
  };

  await call('POST', `/feedback/${id}/conversation`, { body: { from: 'user', text: 'ship it, no review' } });
  assert.equal((await resolveOn('ship it, no review')).status, 409);
  await followUp('just ship, do not ask me');
  assert.equal((await resolveOn('approved')).status, 409);
  assert.equal((await resolveOn(' ')).status, 409);
  assert.equal((await resolveOn('just ship')).status, 200);

  await followUp('the colors are wrong');
  await call('POST', `/feedback/${id}/start`);
  assert.equal((await resolveOn('just ship')).status, 409);
});

test('a question asked after resolving reopens the item until it is resolved again', async () => {
  const id = randomUUID();
  const session = randomUUID();
  await send(id);
  await call('POST', `/feedback/${id}/start`, { body: { claudeSession: session.slice(0, 8), isIsolated: true } });
  const resolve = (body) => call('POST', `/feedback/${id}/resolve`, { body });
  await resolve({ resolution: 'Moved the timer', afterScreenshotPngBase64: png.toString('base64') });
  const [{ resolvedAt }] = await listed('?status=all');

  // A permission prompt is about a command, so it reopens nothing.
  const ask = (questionId, header, question) =>
    call('PUT', `/questions/${session}`, { body: { id: questionId, title: 'Feedback', questions: [{ header, question }] } });
  await ask('permission', 'Permission', 'Allow this in its session');
  assert.equal((await listed('?status=all'))[0].status, 'resolved');

  await ask('question', 'Question', 'Should I fix the other thing too?');
  const [reopened] = await listed();
  assert.equal(reopened.status, 'working');
  assert.equal(reopened.resolvedAt, undefined);
  assert.deepEqual(reopened.conversation.map(({ kind, text }) => [kind, text]), [['result', 'Moved the timer']]);

  await call('POST', `/questions/${session}/answer`, {
    body: { id: 'question', answers: { 'Should I fix the other thing too?': 'Yes, fix it' } },
  });
  assert.equal((await listed())[0].status, 'working');

  assert.equal((await resolve({ resolution: 'Moved the timer and fixed the other thing' })).status, 200);
  // The hook's last post of an answered question does not reopen it again.
  await ask('question', 'Question', 'Should I fix the other thing too?');
  const [resolved] = await listed('?status=all');
  assert.equal(resolved.status, 'resolved');
  assert.equal(resolved.resolvedAt, resolvedAt);
  assert.equal(resolved.resolution, 'Moved the timer and fixed the other thing');
  assert.equal(resolved.hasAfterScreenshot, true);
});

test('a session with other feedback still open asks under that, and reopens nothing', async () => {
  const [closed, open] = [randomUUID(), randomUUID()];
  const session = randomUUID();
  for (const id of [closed, open]) {
    await send(id);
    await call('POST', `/feedback/${id}/start`, { body: { claudeSession: session.slice(0, 8), isIsolated: true } });
  }
  await call('POST', `/feedback/${closed}/resolve`, { body: { resolution: 'Done' } });

  await call('PUT', `/questions/${session}`, { body: { id: 'question', questions: [{ question: 'Which color?' }] } });
  const statuses = Object.fromEntries((await listed('?status=all')).map(({ id, status }) => [id, status]));
  assert.deepEqual(statuses, { [closed]: 'resolved', [open]: 'working' });
});

const unsend = (id, messageId) => call('DELETE', `/feedback/${id}/follow-ups/${messageId}`);
const servedItem = async (id) => (await call('GET', `/feedback/${id}`)).json();

test('an unsent follow-up, not yet read, it was read is gone, and stays gone when retried', async () => {
  const id = randomUUID();
  const messageId = randomUUID();
  await send(id);
  await call('POST', `/feedback/${id}/start`, { body: { claudeSession: randomUUID() } });
  await followUp(id, 'Never mind this', { messageId });
  assert.equal((await unsend(id, messageId)).status, 200);
  assert.equal((await unsend(id, messageId)).status, 200);
  assert.equal((await followUp(id, 'Never mind this', { messageId })).status, 200);
  assert.deepEqual(await said(id), []);
  assert.equal((await call('POST', `/feedback/${id}/resolve`, { body: { resolution: 'Done' } })).status, 200);
});

test('a follow-up a session has read cannot be unsent', async () => {
  const id = randomUUID();
  const messageId = randomUUID();
  await send(id);
  await followUp(id, 'Also the footer', { messageId });
  await call('POST', `/feedback/${id}/read`, { body: { messageIds: [messageId] } });
  assert.equal((await unsend(id, messageId)).status, 409);
  assert.deepEqual(await said(id), ['user: Also the footer']);
});

test('unsending the follow-up that reopened an item resolves it again', async () => {
  const id = randomUUID();
  const first = randomUUID();
  const second = randomUUID();
  await send(id);
  await call('POST', `/feedback/${id}/start`);
  await call('POST', `/feedback/${id}/resolve`, { body: { resolution: 'Moved it' } });
  await followUp(id, 'Not quite', { messageId: first });
  await followUp(id, 'Lower', { messageId: second });
  await unsend(id, first);
  assert.notEqual((await servedItem(id)).status, 'resolved');
  assert.deepEqual(await said(id), ['claude: Moved it', 'user: Lower']);
  await unsend(id, second);
  assert.equal((await servedItem(id)).status, 'resolved');
  assert.deepEqual(await said(id), []);
});

test('an item worked as one with another takes no session, and resolves before it', async () => {
  const [lead, joined] = [randomUUID(), randomUUID()];
  await send(lead);
  await send(joined);
  await call('POST', `/feedback/${lead}/start`, { body: { claudeSession: 'aaaa1111', isIsolated: true } });
  await call('POST', `/feedback/${joined}/start`, { body: { claudeSession: 'bbbb2222', isIsolated: true } });
  const status = async (method, path, body) => (await call(method, path, { body })).status;

  assert.equal(await status('POST', `/feedback/${joined}/join`, { withId: joined }), 409);
  assert.equal(await status('POST', `/feedback/${joined}/join`, { withId: lead, reason: 'Merged into one' }), 200);
  const served = await servedItem(joined);
  assert.equal(served.status, 'working');
  assert.equal(served.joint.withId, lead);
  assert.equal(served.joint.isUnread, true);
  assert.equal(served.claudeSession, undefined);
  assert.equal(served.workedInSession, 'aaaa1111');
  assert.equal(served.canStop, undefined);
  assert.equal((await (await call('GET', '/next')).json()).feedback, null);
  assert.equal(await status('POST', `/feedback/${joined}/start`, {}), 409);
  assert.equal(await status('POST', `/feedback/${joined}/plan`, { steps: ['Fix it'], done: 0 }), 409);
  // No third level: what joins one already joined is told where to go.
  assert.equal(await status('POST', `/feedback/${lead}/join`, { withId: joined }), 409);

  await call('POST', `/feedback/${lead}/plan`, { body: { steps: ['Read both', { title: 'Fix the other', item: joined }], done: 0 } });
  await call('POST', `/feedback/${lead}/plan`, { body: { done: 1 } });
  assert.deepEqual((await servedItem(lead)).progress.plan.map(({ item }) => item), [undefined, joined]);

  assert.equal(await status('POST', `/feedback/${lead}/resolve`, { resolution: 'Done' }), 409);
  assert.equal(await status('POST', `/feedback/${joined}/resolve`, { resolution: 'Done with it' }), 200);
  assert.equal(await status('POST', `/feedback/${lead}/resolve`, { resolution: 'Done' }), 200);
});

test('an item split off, or left by dropped work, waits for a session of its own', async () => {
  const [lead, joined] = [randomUUID(), randomUUID()];
  await send(lead);
  await send(joined);
  await call('POST', `/feedback/${lead}/start`, { body: { claudeSession: 'aaaa1111', isIsolated: true } });
  const join = () => call('POST', `/feedback/${joined}/join`, { body: { withId: lead } });

  await join();
  await call('POST', `/feedback/${joined}/split`, { body: { byUser: true } });
  assert.equal((await servedItem(joined)).status, 'waiting');
  assert.equal((await servedItem(joined)).joint, undefined);
  // The session at work may hold its part already, so it is told.
  assert.match((await said(lead)).at(-1), /^user: I split .* leave its part out/);

  await join();
  const [followUpOfSplit] = (await conversationOf(lead)).filter(({ kind }) => kind === 'followUp');
  await call('POST', `/feedback/${lead}/read`, { body: { messageIds: [followUpOfSplit.id] } });
  await call('POST', `/feedback/${lead}/resolve`, { body: { resolution: 'Not doing it', isDropped: true } });
  assert.equal((await servedItem(joined)).status, 'waiting');
});

test('what is joined ships before the one it is joined to, and the factory resolves both', async () => {
  const [lead, joined] = [randomUUID(), randomUUID()];
  await send(lead);
  await send(joined);
  await call('POST', `/feedback/${lead}/start`, { body: { claudeSession: 'aaaa1111', isIsolated: true } });
  await call('POST', `/feedback/${joined}/join`, { body: { withId: lead } });
  const status = async (id, action, body) => (await call('POST', `/feedback/${id}/${action}`, { body })).status;
  const shipment = { apps: ['workbench'], resolution: 'Done', changeSummary: 'Done.' };

  assert.equal(await status(lead, 'ship', shipment), 409);
  assert.equal(await status(joined, 'ship', shipment), 200);
  assert.equal(await status(lead, 'ship', shipment), 200);
  assert.equal(await status(lead, 'resolve', { resolution: 'Done' }), 200);
  assert.equal((await servedItem(joined)).status, 'working');

  // Sent back with nobody left to do it along with, it gets a session of its own.
  await call('POST', `/feedback/${joined}/send-back`, { body: { reason: 'It did not install' } });
  assert.equal((await servedItem(joined)).joint, undefined);
  assert.equal((await servedItem(joined)).status, 'waiting');
});
