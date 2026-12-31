import assert from 'node:assert/strict';
import { execFileSync, spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { appendFile, mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { homedir, tmpdir } from 'node:os';
import { join } from 'node:path';
import { after, before, beforeEach, test } from 'node:test';
import { awaitArrival } from './await_arrival.mjs';
import { feedbackClient } from './feedback_client.mjs';
import { FeedbackStore } from './feedback_store.mjs';
import { QuestionBoard } from './question_board.mjs';
import { FeedbackCopies } from './mac/feedback_copies/feedback_copy.mjs';
import { createFeedbackServer } from './server.mjs';
import { progressAfter } from './session_progress.mjs';
import { canJoin, maxOpenItems, routeFrom, routingQuestion } from './session_router.mjs';
import { feedbackSessionSettings, sessionInstructions, startNextSession as startNextSessionOf, stuckStep, takesASlot, unapprovedMcpServers } from './start_sessions.mjs';

/**
 * Resolves to the feedback's id. Its sessions are at work, and take nothing more,
 * unless a test says otherwise. `now` is the service's clock too.
 */
const startNextSession = ({ now = Date.now(), ...options }) => {
  clock = () => now;
  return startNextSessionOf({
    claudeSessionWith: async (id) => ({ id, state: 'working' }), chooseSession: async () => ({ session: null }),
    claudeSessions: async () => [], sessionToContinue: async () => null, stopSession: async () => {}, removeSession: async () => {}, now, ...options,
  })
    .then((found) => found && found.id)
    .finally(() => { clock = Date.now; });
};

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

test('a session that hands over for review has finished its plan', async () => {
  const id = randomUUID();
  await send(id, { designFirst: true });
  await call('POST', `/feedback/${id}/start`);
  await call('POST', `/feedback/${id}/plan`, { body: { steps: ['Draw five designs', 'Send them to you'], done: 1 } });
  const designs = await fiveDesigns();
  assert.equal((await tool('review_designs', { id, need: 'Why', designs })).isError, false);
  // The next session has it, so the one that handed it over is a past one.
  await answerQuestion((await openQuestions())[0], 'Idea One');
  await call('POST', `/feedback/${id}/start`);

  const [{ progress }] = (await (await call('GET', `/feedback/${id}/work`)).json()).sessions;
  assert.deepEqual(progress.plan.map(({ doneAt }) => Boolean(doneAt)), [true, true]);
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

test('one session at a time, oldest first, and a failed start is tried again', async () => {
  const [older, newer] = [randomUUID(), randomUUID()];
  await send(newer, { app: 'books', sentAt: '2026-12-24T19:00:00Z' });
  await send(older, { sentAt: '2026-12-24T18:00:00Z' });
  const request = feedbackClient({ urls: baseUrl, password });
  const sessions = [];
  const startSession = async (feedback) => { sessions.push(feedback.id); };

  const signedOut = async () => { throw new Error('Not logged in'); };
  await assert.rejects(startNextSession({ request, startSession: signedOut }), /Not logged in/);
  assert.equal((await listed())[0].startedAt, undefined);

  assert.equal(await startNextSession({ request, startSession }), older);
  assert.equal(await startNextSession({ request, startSession }), null);
  await call('POST', `/feedback/${older}/resolve`, { body: { resolution: 'done' } });
  assert.equal(await startNextSession({ request, startSession }), newer);
  assert.equal(await startNextSession({ request, startSession, now: Date.now() + 3 * 3_600_000 }), null);
  assert.deepEqual(sessions, [older, newer]);
});

test('whoever starts sessions hears of feedback and follow-ups as they arrive', async () => {
  const request = feedbackClient({ urls: baseUrl, password });
  const nothingSeen = await awaitArrival(request, '');
  assert.equal(await awaitArrival(request, nothingSeen, { waitMs: 250 }), nothingSeen);

  /** The count once `act` has happened, which must cut the wait short. */
  const heardOf = async (seen, act) => {
    const began = Date.now();
    const heard = awaitArrival(request, seen, { waitMs: 10_000 });
    await act();
    const count = await heard;
    assert.notEqual(count, seen);
    assert.ok(Date.now() - began < 5_000);
    return count;
  };
  const id = randomUUID();
  const sent = await heardOf(nothingSeen, () => send(id));
  await heardOf(sent, () => call('PUT', `/feedback/${id}/follow-ups/${randomUUID()}`, {
    body: { text: 'and the timer', sentAt: '2026-12-24T18:05:00Z' },
  }));
});

/** Runs one tool of feedback_mcp.mjs, as Claude Code would. */
async function tool(name, input) {
  const child = spawn('node', [fileURLToPath(new URL('feedback_mcp.mjs', import.meta.url))], {
    env: { ...process.env, FEEDBACK_URLS: baseUrl, FEEDBACK_PASSWORD: password },
  });
  child.stdin.end(`${JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name, arguments: input } })}\n`);
  let stdout = '';
  child.stdout.on('data', (data) => (stdout += data));
  await new Promise((resolve) => child.on('close', resolve));
  const { content, isError = false } = JSON.parse(stdout).result;
  return {
    isError,
    text: content.filter(({ type }) => type === 'text').map(({ text }) => text).join('\n'),
    images: content.filter(({ type }) => type === 'image').map(({ data }) => Buffer.from(data, 'base64').toString('latin1')),
  };
}

/** Five designs, each picture ending in its own name. */
async function fiveDesigns() {
  const folder = await mkdtemp(join(tmpdir(), 'designs_'));
  return Promise.all(['One', 'Two', 'Three', 'Four', 'Five'].map(async (name) => {
    const imagePath = join(folder, `${name}.png`);
    await writeFile(imagePath, Buffer.concat([png, Buffer.from(name)]));
    return { name, idea: `Idea ${name}`, imagePath };
  }));
}

test('feedback filed over MCP arrives as an app sends it, and asks for its own session', async () => {
  const folder = await mkdtemp(join(tmpdir(), 'filed_'));
  const picturePath = join(folder, 'timer.png');
  await writeFile(picturePath, png);

  const filed = await tool('send_feedback', { app: 'Workouts', message: 'Show the rest timer', picturePaths: [picturePath] });
  await tool('send_feedback', { app: 'books', message: 'Sort by author' });

  assert.equal(filed.isError, false);
  const [first, second] = await listed();
  assert.match(filed.text, new RegExp(`^${first.id}\\nworkouts on MCP`));
  assert.deepEqual(
    [first, second].map(({ app, message, ownSession, status }) => [app, message, ownSession, status]),
    [['workouts', 'Show the rest timer', true, 'waiting'], ['books', 'Sort by author', true, 'waiting']],
  );
  const picture = await call('GET', `/feedback/${first.id}/pictures/${first.pictures[0].file}`);
  assert.deepEqual(Buffer.from(await picture.arrayBuffer()), png);
  assert.equal((await tool('send_feedback', { app: 'books', message: ' ' })).isError, true);
});

test('pictures too large to send in one reply are saved to files it names', async () => {
  const folder = await mkdtemp(join(tmpdir(), 'large_'));
  const names = ['One', 'Two', 'Three', 'Four'];
  const picturePaths = await Promise.all(names.map(async (name) => {
    const picturePath = join(folder, `${name}.png`);
    await writeFile(picturePath, Buffer.concat([png, Buffer.alloc(4 * 1024 * 1024), Buffer.from(name)]));
    return picturePath;
  }));
  await tool('send_feedback', { app: 'books', message: 'Too cramped', picturePaths });
  const [{ id }] = await listed();

  const reply = await tool('get_feedback', { id });

  // The newest two fit under Claude Code's 16 MB limit for one message.
  assert.deepEqual(reply.images.map((image) => names.find((name) => image.endsWith(name))), ['Three', 'Four']);
  const saved = [...reply.text.matchAll(/Read it: (.*)\)/g)].map(([, file]) => file);
  assert.equal(saved.length, 2);
  for (const [index, file] of saved.entries()) {
    assert.deepEqual(await readFile(file), await readFile(picturePaths[index]));
  }
});

test('design-first feedback is picked, built, reviewed, changed, approved and only then resolved', async () => {
  const [id, other] = [randomUUID(), randomUUID()];
  await send(id, { designFirst: true, sentAt: '2026-12-24T18:00:00Z' });
  await send(other, { sentAt: '2026-12-24T19:00:00Z' });
  const request = feedbackClient({ urls: baseUrl, password });
  const nextSession = () => startNextSession({ request, startSession: async () => {} });
  const step = async () => (await listed()).find((item) => item.id === id).designFirstStep;
  const designs = await fiveDesigns();
  const screenshots = [{ label: 'iPhone', imagePath: designs[0].imagePath }];

  assert.equal(await nextSession(), id);
  const { startedAt } = (await listed())[0];
  assert.match((await tool('get_feedback', { id })).text, /DESIGN FIRST[\s\S]*Change no app code/);
  assert.equal((await tool('review_build', { id, summary: 'Built', screenshots })).isError, true);
  assert.equal((await tool('review_designs', { id, need: 'Why', designs: designs.slice(1) })).isError, true);
  assert.equal(await step(), 'design');
  assert.equal((await tool('review_designs', { id, need: 'Why', designs })).isError, false);
  assert.equal(await step(), 'pick');

  // The session's own last report must not hide that it waits for the user.
  await call('POST', `/feedback/${id}/progress`, { body: { step: 'Stopped', hasStopped: true } });
  assert.equal((await listed())[0].status, 'review');
  assert.equal((await call('POST', `/feedback/${id}/start`)).status, 409);

  const [pick] = await openQuestions();
  assert.equal(pick.title, `Feedback ${id.slice(0, 8)}`);
  assert.deepEqual(pick.questions[0].options.map(({ label }) => label), ['One', 'Two', 'Three', 'Four', 'Five']);
  const fourth = await call('GET', `/questions/${pick.sessionId}/pictures/3`);
  assert.ok(Buffer.from(await fourth.arrayBuffer()).toString('latin1').endsWith('Four'));

  // Other feedback goes on while designs wait, and is not interrupted by the pick.
  assert.equal(await nextSession(), other);
  assert.equal((await answerQuestion(pick, 'Four')).status, 200);
  assert.equal((await answerQuestion(pick, 'One')).status, 409);
  assert.deepEqual(await openQuestions(), []);
  assert.equal(await step(), 'build');
  assert.equal(await nextSession(), null);
  const blockedOn = async (held) => (await listed()).find((item) => item.id === held).blockedOn;
  assert.deepEqual(await blockedOn(id), { id: other, isAwaitingReview: false, aheadCount: 0 });
  assert.equal(await blockedOn(other), undefined);
  assert.deepEqual((await listed()).map(({ status }) => status), ['blocked', 'working']);
  await call('POST', `/feedback/${other}/resolve`, { body: { resolution: 'done' } });

  const pickOf = async () => (await conversationOf(id)).find(({ from, text }) => from === 'user' && text === 'Four');
  assert.equal((await pickOf()).isAwaitingPickUp, true, 'the session that asked is over');
  assert.equal(await nextSession(), id);
  const toBuild = await tool('get_feedback', { id });
  assert.ok((await pickOf()).pickedUpAt);
  assert.match(toBuild.text, /picked the design "Four": Idea Four/);
  assert.deepEqual(toBuild.images.map((image) => image.endsWith('Four')), [true]);

  const older = randomUUID();
  await send(older, { sentAt: '2026-12-24T17:00:00Z' });
  await tool('review_build', { id, summary: 'Built it', screenshots });
  const [review] = await openQuestions();
  assert.deepEqual(review.pictures.map(({ label }) => label), ['The design you picked', 'iPhone']);
  // Unapproved work is in the checkout, so nothing else may start, however long it waits.
  assert.deepEqual(await blockedOn(older), { id, isAwaitingReview: true, aheadCount: 0 });
  assert.equal(await startNextSession({ request, startSession: async () => {}, now: Date.now() + 9 * 3_600_000 }), null);
  assert.equal((await tool('resolve_feedback', { id, changeSummary: 'Done.', resolution: 'Shipped' })).isError, true);

  await answerQuestion(review, 'Make the title smaller');
  assert.equal(await step(), 'build');
  assert.equal(await nextSession(), id);
  assert.match((await tool('get_feedback', { id })).text, /answered: Make the title smaller/);
  assert.equal((await tool('resolve_feedback', { id, changeSummary: 'Done.', resolution: 'Shipped' })).isError, true);

  await tool('review_build', { id, summary: 'Smaller title', screenshots });
  await answerQuestion((await openQuestions())[0], 'Ship it');
  assert.equal(await step(), 'ship');
  assert.equal(await nextSession(), id);
  assert.equal((await tool('resolve_feedback', { id, changeSummary: 'Done.', resolution: 'Shipped' })).isError, false);
  assert.equal((await listed('?status=resolved')).find((item) => item.id === id).startedAt, startedAt);
});

test('a written answer to the designs reaches the session with every design', async () => {
  const id = randomUUID();
  await send(id, { designFirst: true });
  const designs = await fiveDesigns();
  await tool('review_designs', { id, need: 'Why', designs });
  await answerQuestion((await openQuestions())[0], 'Two, with the list from Five');
  const toBuild = await tool('get_feedback', { id });
  assert.match(toBuild.text, /wrote: Two, with the list from Five/);
  assert.equal(toBuild.images.length, 5);

  await tool('review_designs', { id, need: 'Why', designs });
  assert.equal((await listed())[0].designFirstStep, 'pick');
  assert.equal((await tool('resolve_feedback', { id, changeSummary: 'Done.', resolution: 'Not wanted', isDropped: true })).isError, false);
  assert.deepEqual(await openQuestions(), []);
});

test('every review stays to be read, through redraws and reopening', async () => {
  const id = randomUUID();
  await send(id, { designFirst: true });
  const designs = await fiveDesigns();
  const screenshots = [{ label: 'iPhone', imagePath: designs[0].imagePath }];
  const answer = async (text) => answerQuestion((await openQuestions())[0], text);

  await tool('review_designs', { id, need: 'First why', designs });
  await answer('None of these');
  await tool('review_designs', { id, need: 'Second why', designs });
  await answer('Two');
  await tool('review_build', { id, summary: 'Built it', screenshots });
  await answer('Smaller title');
  await tool('review_build', { id, summary: 'Smaller', screenshots });
  await answer('Ship it');
  await tool('resolve_feedback', { id, changeSummary: 'Done.', resolution: 'Shipped' });

  const kept = async () => (await listed('?status=all'))[0].reviews.map(({ kind, context, answer: said }) => [kind, context, said]);
  const all = [
    ['design', 'First why', 'None of these'],
    ['design', 'Second why', 'Two'],
    ['build', 'Built it', 'Smaller title'],
    ['build', 'Smaller', 'Ship it'],
  ];
  assert.deepEqual(await kept(), all);
  const [first] = (await listed('?status=all'))[0].reviews;
  assert.equal((await call('GET', `/feedback/${id}/pictures/${first.pictures[4].file}`)).status, 200);

  // Reopened, the pick still holds and nothing is listed twice.
  await call('PUT', `/feedback/${id}/follow-ups/${randomUUID()}`, { body: { text: 'Bigger again', sentAt: new Date().toISOString() } });
  assert.equal((await listed())[0].designFirstStep, 'build');
  assert.deepEqual(await kept(), all);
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

test('a session the user stops is stopped by the Mac, and only a follow-up starts another', async () => {
  const [id, sharing] = [randomUUID(), randomUUID()];
  await send(id, { sentAt: '2026-12-24T18:00:00Z' });
  await send(sharing, { sentAt: '2026-12-24T18:01:00Z' });
  const item = async (held) => (await listed()).find((feedback) => feedback.id === held);
  assert.equal((await call('POST', `/feedback/${id}/stop`)).status, 409);
  for (const held of [id, sharing]) await call('POST', `/feedback/${held}/start`, { body: { claudeSession: 'abcd1234', isIsolated: true } });
  await call('POST', `/feedback/${id}/progress`, { body: { step: 'Running tests' } });
  assert.equal((await item(id)).canStop, true);

  assert.equal((await call('POST', `/feedback/${id}/stop`)).status, 200);
  assert.equal((await item(id)).status, 'working');
  assert.ok((await item(id)).stopRequestedAt);
  assert.equal((await item(id)).canStop, undefined);
  assert.equal((await call('POST', `/feedback/${id}/stop`)).status, 409);

  const request = feedbackClient({ urls: baseUrl, password });
  const stops = [];
  const pass = (state) => startNextSession({
    request,
    startSession: async () => ({ isIsolated: true }),
    stopSession: async (claudeSession) => stops.push(claudeSession),
    claudeSessionWith: async (claudeSession) => ({ id: claudeSession, state }),
  });
  // Not stopped yet: asked again on the next pass.
  await pass('working');
  assert.ok((await item(id)).stopRequestedAt);
  // The other item was not to be stopped, so a session takes it.
  assert.equal(await pass('stopped'), sharing);
  assert.deepEqual(stops, ['abcd1234', 'abcd1234']);
  const stopped = await item(id);
  assert.equal(stopped.status, 'stopped');
  assert.ok(stopped.stoppedByUserAt);
  assert.equal(stopped.progress.step, 'Running tests');
  assert.equal(stopped.conversation.at(-1).text, 'Stop the session.');

  await call('PUT', `/feedback/${id}/follow-ups/${randomUUID()}`, { body: { text: 'Go on', sentAt: new Date().toISOString() } });
  assert.equal((await item(id)).status, 'waiting');
});

test('stopping an item its session has yet to read takes it back, and that session goes on', async () => {
  const [first, second] = [randomUUID(), randomUUID()];
  await send(first);
  await pass();
  await call('POST', `/feedback/${first}/progress`, { body: { step: 'Building' } });
  await send(second);
  await pass({ chosen: shortId });
  assert.equal((await call('POST', `/feedback/${second}/stop`)).status, 200);

  // At once: it does not wait for the Mac.
  const takenBack = await itemOf(second);
  assert.ok(takenBack.takenBackAt);
  assert.deepEqual(
    [takenBack.status, takenBack.claudeSession, takenBack.sharedSession, takenBack.stopRequestedAt, takenBack.startedAt, takenBack.stoppedByUserAt],
    ['stopped', undefined, undefined, undefined, undefined, undefined],
  );
  assert.equal((await progressHook(first, toolCall)).stdout, '', 'the session is not told of it');
  const later = await pass({ chosen: shortId, stopSession: async () => assert.fail('it is on something else') });
  assert.deepEqual(later.started, [], 'it waits for the user');
  assert.deepEqual([(await itemOf(first)).status, (await itemOf(first)).claudeSession], ['working', shortId]);

  await followUp(second, 'Start.');
  const started = await pass({ chosen: shortId });
  assert.deepEqual([started.started, started.asked], [[second], []], 'it gets a session of its own');
  assert.equal((await itemOf(second)).takenBackAt, undefined);
});

test('a stop still pending on an item its session has not read never stops that session', async () => {
  const requests = [];
  const unread = { id: 'x', status: 'working', claudeSession: shortId, isNewToSession: true, stopRequestedAt: new Date().toISOString() };
  await startNextSession({
    request: async (method, path) => {
      requests.push(`${method} ${path}`);
      return { json: async () => (path === '/next' ? { feedback: null } : { feedback: [unread] }) };
    },
    stopSession: async () => assert.fail('it is on something else'),
  });
  assert.ok(requests.includes('POST /feedback/x/hand-back'));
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

test('a follow-up can interrupt the session, which the Mac stops and continues, though never while it ships', async () => {
  const [id, sharing] = [randomUUID(), randomUUID()];
  await send(id, { sentAt: '2026-12-24T18:00:00Z' });
  await send(sharing, { sentAt: '2026-12-24T18:01:00Z' });
  const item = async (held) => (await listed()).find((feedback) => feedback.id === held);
  for (const held of [id, sharing]) await call('POST', `/feedback/${held}/start`, { body: { claudeSession: 'abcd1234', isIsolated: true } });
  const report = (activity) => call('POST', `/feedback/${id}/progress`, { body: { step: 'Working', activity } });
  const followUp = (held, interrupt) => call('PUT', `/feedback/${held}/follow-ups/${randomUUID()}`,
    { body: { text: 'Wrong screen', sentAt: new Date().toISOString(), interrupt } });
  const read = async (held) => call('POST', `/feedback/${held}/read`,
    { body: { messageIds: (await item(held)).conversation.map((message) => message.id) } });
  await report('running');
  assert.equal((await item(id)).canInterrupt, true);
  // Nothing unread to interrupt for.
  assert.equal((await call('POST', `/feedback/${id}/interrupt`)).status, 409);

  // Sent to wait: it asks for no interrupt until the user does.
  await followUp(id, false);
  assert.equal((await item(id)).interruptRequestedAt, undefined);
  await report('shipping');
  assert.equal((await item(id)).canInterrupt, undefined);
  assert.equal((await call('POST', `/feedback/${id}/interrupt`)).status, 409);
  await report('running');
  assert.equal((await call('POST', `/feedback/${id}/interrupt`)).status, 200);
  assert.equal((await item(id)).isInterruptDue, true);
  // A push that begins before the Mac gets there is left to finish.
  await report('shipping');
  assert.ok((await item(id)).interruptRequestedAt);
  assert.equal((await item(id)).isInterruptDue, undefined);
  // Reading it first leaves nothing to cut off, for this message or the next.
  await read(id);
  await report('running');
  await followUp(id, false);
  assert.equal((await item(id)).interruptRequestedAt, undefined);

  await followUp(id, true);
  await followUp(sharing, true);
  const request = feedbackClient({ urls: baseUrl, password });
  const stops = [];
  const resumed = [];
  let state = 'working';
  const pass = (resumeSession = async (session, prompt) => resumed.push({ session: session.id, prompt })) => startNextSession({
    request,
    startSession: async () => ({ isIsolated: true }),
    stopSession: async (claudeSession) => stops.push(claudeSession),
    claudeSessionWith: async (claudeSession) => ({ id: claudeSession, sessionId: `${claudeSession}-0000`, state }),
    resumeSession,
  });
  // Would not stop: tried again, and not continued beside itself.
  await pass();
  assert.deepEqual(resumed, []);
  state = 'stopped';
  await pass();
  assert.deepEqual(stops, ['abcd1234', 'abcd1234']);
  assert.equal(resumed.length, 1);
  assert.ok(resumed[0].prompt.includes(id) && resumed[0].prompt.includes(sharing));
  for (const held of [id, sharing]) {
    assert.equal((await item(held)).interruptRequestedAt, undefined);
    assert.equal((await item(held)).claudeSession, 'abcd1234');
    assert.equal((await item(held)).status, 'working');
  }

  // One that cannot be continued stops, so that a new session takes its items.
  await followUp(id, true);
  await pass(async () => { throw new Error('gone'); });
  assert.equal((await item(id)).status, 'stopped');
  clock = () => Date.now() + 3 * 60 * 1000;
  assert.equal((await item(id)).status, 'waiting');
  clock = Date.now;
});

test('a written answer about the designs lists them numbered, as the user sees them', async () => {
  const id = randomUUID();
  await send(id, { designFirst: true });
  await tool('review_designs', { id, need: 'Why', designs: await fiveDesigns() });
  await answerQuestion((await openQuestions())[0], '2, with 1');
  assert.match((await tool('get_feedback', { id })).text, /2\. Two: Idea Two/);
});

test('ordinary feedback asks for no review', async () => {
  const id = randomUUID();
  await send(id);
  assert.equal((await tool('review_designs', { id, need: 'Why', designs: await fiveDesigns() })).isError, true);
  assert.equal((await listed())[0].designFirstStep, undefined);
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

const dialog = (session_id) => ({
  session_id,
  hook_event_name: 'PermissionRequest',
  tool_name: 'AskUserQuestion',
  tool_input: { questions: [{ question: 'Which color?', options: [{ label: 'Red' }, { label: 'Blue' }] }] },
});

test('an answer to a dialog question goes back to the session, once', async () => {
  const session = randomUUID();
  const waiting = hook(dialog(session));
  const question = await firstOpenQuestion();
  assert.equal(question.title, 'Active');
  const body = { id: question.id, answers: { 'Which color?': 'Blue' } };
  const answerPath = `/questions/${question.sessionId}/answer`;
  assert.equal((await call('POST', answerPath, { body, authorization: '' })).status, 401);
  assert.equal((await call('POST', answerPath, { body })).status, 200);

  const { code, stdout } = await waiting;
  assert.equal(code, 0);
  assert.deepEqual(JSON.parse(stdout).hookSpecificOutput.decision.updatedInput.answers, body.answers);
  assert.deepEqual(await openQuestions(), []);
  assert.equal((await call('POST', answerPath, { body })).status, 409);
});

test('a reply ending in a question wakes the session with the answer', async () => {
  const session_id = randomUUID();
  const waiting = hook({ session_id, hook_event_name: 'Stop', last_assistant_message: 'Done.\n\nDeploy it?' });
  const question = await firstOpenQuestion();
  assert.equal(question.context, 'Done.');
  await answerQuestion(question, 'Yes');
  const { code, stderr } = await waiting;
  assert.equal(code, 2);
  assert.match(stderr, /Answer: Yes/);
});

test('answering in the session withdraws the question and ends the wait', async () => {
  const session_id = randomUUID();
  const waiting = hook(dialog(session_id));
  await firstOpenQuestion();
  await hook({ session_id, hook_event_name: 'PostToolUse', tool_name: 'AskUserQuestion' });
  assert.deepEqual(await waiting, { code: 0, stdout: '', stderr: '' });
  assert.deepEqual(await openQuestions(), []);
  assert.equal((await hook({ session_id, hook_event_name: 'Stop', last_assistant_message: 'All done.' })).code, 0);
});

/** A hook event for a permission prompt, in a session whose app shows prompts. */
async function permissionPrompt(tool_name, tool_input, { isShown = true } = {}) {
  const sessions = join(root, '.claude', 'sessions');
  await mkdir(sessions, { recursive: true });
  await writeFile(join(sessions, `${process.pid}.json`), JSON.stringify({ status: isShown ? 'waiting' : 'busy' }));
  const transcript_path = join(root, `${randomUUID()}.jsonl`);
  const line = (part) => `${JSON.stringify({ message: { content: [part] } })}\n`;
  const call = (id) => line({ type: 'tool_use', id, name: tool_name, input: tool_input });
  const result = (id) => line({ type: 'tool_result', tool_use_id: id, content: 'done' });
  // The same call was made, and allowed, before.
  await writeFile(transcript_path, call('earlier') + result('earlier') + call('this'));
  return {
    event: { session_id: randomUUID(), transcript_path, hook_event_name: 'PermissionRequest', tool_name, tool_input },
    settle: () => appendFile(transcript_path, result('this')),
  };
}

test('a permission prompt shows the whole request and can only be denied', async () => {
  const { event } = await permissionPrompt('Bash', { command: 'rm -rf build\ngit push', description: 'Tidy up' });
  const waiting = hook(event);
  const question = await firstOpenQuestion();
  const [{ question: asked, options }] = question.questions;
  assert.ok(asked.endsWith('\n\nrm -rf build\ngit push'));
  assert.deepEqual(options.map(({ label }) => label), ['Deny']);
  // Even "Allow" is an instruction that comes with the denial.
  await answerQuestion(question, 'Allow');
  const { decision } = JSON.parse((await waiting).stdout).hookSpecificOutput;
  assert.equal(decision.behavior, 'deny');
  assert.match(decision.message, /saying: Allow$/);
});

test('a prompt settled in the session leaves the list, whatever else the session does', async () => {
  const { event, settle } = await permissionPrompt('ExitPlanMode', { plan: '# Plan\n1. Do it' });
  const waiting = hook(event);
  assert.match((await firstOpenQuestion()).questions[0].question, /1\. Do it$/);
  await hook({ session_id: event.session_id, hook_event_name: 'Stop', last_assistant_message: 'Waiting on a subagent.' });
  assert.equal((await openQuestions()).length, 1);
  await settle();
  assert.deepEqual(await waiting, { code: 0, stdout: '', stderr: '' });
  assert.deepEqual(await openQuestions(), []);
});

test('a prompt nobody could answer is left to the session', async () => {
  const unattended = await permissionPrompt('Bash', { command: 'ls' }, { isShown: false });
  assert.equal((await hook(unattended.event)).stdout, '');
});

test('a request of any length is listed whole, and can be turned down', async () => {
  const command = `echo ${'x'.repeat(2_000_000)} && rm -rf build`;
  const { event } = await permissionPrompt('Bash', { command });
  const waiting = hook(event);
  const question = await firstOpenQuestion();
  assert.ok(question.questions[0].question.endsWith(`\n\n${command}`));
  await answerQuestion(question, 'Deny');
  assert.equal(JSON.parse((await waiting).stdout).hookSpecificOutput.decision.behavior, 'deny');
});

test('a question says how many steps wait for it', async () => {
  const transcript_path = join(root, `${randomUUID()}.jsonl`);
  const checklist = (text) =>
    `${JSON.stringify({ message: { content: [{ type: 'tool_use', name: 'mcp__hearthbot__update_progress_checklist', input: { text } }] } })}\n`;
  const heldUpBy = async (event) => {
    const session_id = randomUUID();
    const waiting = hook({ ...event, session_id, transcript_path });
    const { questions: [{ stepsHeldUp }] } = await firstOpenQuestion();
    await hook({ session_id, hook_event_name: 'UserPromptSubmit' });
    await waiting;
    return stepsHeldUp;
  };
  const reply = { hook_event_name: 'Stop', last_assistant_message: 'Deploy it?' };
  assert.equal(await heldUpBy(dialog()), 1);
  assert.equal(await heldUpBy(reply), 0);

  await writeFile(transcript_path, checklist('Old\n\n○ a\n○ b\n○ c\n○ d') + checklist('New\n\n✓ a\n✱ b\n○ c\n○ d'));
  assert.equal(await heldUpBy(dialog()), 3);
  assert.equal(await heldUpBy(reply), 3);
  assert.equal(await heldUpBy({ ...dialog(), agent_id: 'a1' }), 1);

  await appendFile(transcript_path, checklist('New\n\n✓ a\n✓ b'));
  assert.equal(await heldUpBy(dialog()), 1);
});

test('two prompts of one session are listed side by side', async () => {
  const [first, second] = [await permissionPrompt('Bash', { command: 'a' }), await permissionPrompt('Bash', { command: 'b' })];
  second.event.session_id = first.event.session_id;
  const waiting = [hook(first.event), hook(second.event)];
  while ((await openQuestions()).length < 2) await new Promise((resolve) => setTimeout(resolve, 20));
  await Promise.all([first.settle(), second.settle()]);
  await Promise.all(waiting);
  assert.deepEqual(await openQuestions(), []);
});

test('a question in a message to the user is sent back to be asked as a dialog', async () => {
  const replyTo = async (text) => {
    const { code, stdout } = await hook({
      session_id: randomUUID(),
      hook_event_name: 'PostToolUse',
      tool_name: 'mcp__hearthbot__post_message',
      tool_input: { text },
    });
    assert.equal(code, 0);
    return stdout && JSON.parse(stdout).hookSpecificOutput.additionalContext;
  };
  assert.match(await replyTo('**Can I apply the migration?** It adds a column.'), /AskUserQuestion/);
  assert.match(await replyTo('Should I publish it at `me/repo`?'), /AskUserQuestion/);
  assert.match(await replyTo('Which one, A or B?\n\nI would pick A.'), /AskUserQuestion/);
  assert.equal(await replyTo('Every (?) opens now, and "Ready to go?" is gone. See [it](https://x.test/?a=1).'), '');
  assert.equal(await replyTo('Run `ls a?` to check.'), '');
});

test('a question nobody is waiting on any more is not offered', () => {
  let now = 0;
  const board = new QuestionBoard(() => now);
  board.keep('session', { id: 'q', questions: [] });
  assert.equal(board.open().length, 1);
  now = 60_000;
  assert.deepEqual(board.open(), []);
  assert.equal(board.answer('session', 'q', {}), false);
});

test("a dialog's pictures can be read while it waits", async () => {
  const session = randomUUID();
  const png = Buffer.from('89504e470d0a1a0a', 'hex');
  const file = join(root, 'option a.png');
  await writeFile(file, png);
  const event = dialog(session);
  event.tool_input.questions[0].options[0].preview = `![Red](${file}) ![Missing](/no/such.png)`;
  const waiting = hook(event);
  const question = await firstOpenQuestion();
  assert.deepEqual(question.pictures, [{ label: 'Red', prompt: 0, option: 'Red' }]);
  let picture;
  do picture = await call('GET', `/questions/${question.sessionId}/pictures/0`);
  while (picture.status === 404);
  assert.equal(picture.headers.get('content-type'), 'image/png');
  assert.deepEqual(Buffer.from(await picture.arrayBuffer()), png);
  assert.equal((await call('GET', `/questions/${question.sessionId}/pictures/0`, { authorization: '' })).status, 401);

  await hook({ session_id: session, hook_event_name: 'SessionEnd' });
  await waiting;
  assert.equal((await call('GET', `/questions/${question.sessionId}/pictures/0`)).status, 404);
});

test('a tool call of a feedback session is reported with its step, note and what it is doing', async () => {
  const id = randomUUID();
  await send(id);
  await call('POST', `/feedback/${id}/start`);
  const transcript = join(root, 'transcript.jsonl');
  await writeFile(transcript, `${JSON.stringify({ type: 'assistant', timestamp: '2026-12-24T18:00:00Z', message: { content: [{ type: 'text', text: 'Found the cause.' }] } })}\n`);
  const before = (tool_name, tool_input) =>
    progressHook(id, { hook_event_name: 'PreToolUse', tool_name, tool_input, transcript_path: transcript });
  const progress = async () => (await (await call('GET', `/feedback/${id}`)).json()).progress;
  const run = async (command) => {
    await before('Bash', { command });
    return (await progress()).spans.at(-1).activity;
  };

  await before('Bash', { command: 'flutter test', description: 'Run the tests' });
  const { step, note, diary, spans } = await progress();
  assert.equal(spans.at(-1).activity, 'testing');
  assert.deepEqual([step, note, diary[0].at], ['Run the tests', 'Found the cause.', '2026-12-24T18:00:00Z']);
  // Naming a command is not running it.
  assert.equal(await run('cat infra/deploy.sh; git log --grep commit; rg "git push" .'), 'reading');
  assert.equal(await run("python3 - <<'EOF'\nprint('x; git commit')\nEOF"), 'running');
  assert.equal(await run('git -C "$repo" add . && git -C "$repo" commit -qm "fix"'), 'shipping');
  assert.equal(await run('cd app && RENDER_DIR=out node ../agent_work/timed_test_run.mjs test/a_test.dart'), 'testing');
  assert.equal(await run('rg "flutter test" .'), 'reading');
  assert.equal(await run('Flutter/workbench/scripts/workbench wait j1'), 'shipping');
  await before('Edit', { file_path: '/work/app/lib/a.dart' });
  assert.equal((await progress()).spans.at(-1).activity, 'changing');
});

test('the tokens of a session count each model call once, its subagents included, and given feedback from then on', async () => {
  const [startedFor, given] = [randomUUID(), randomUUID()];
  const session_id = randomUUID();
  await send(startedFor);
  await send(given);
  await call('POST', `/feedback/${startedFor}/start`, { body: { claudeSession: session_id.slice(0, 8) } });
  const transcript = join(root, `${session_id}.jsonl`);
  const modelCall = (id, at, written) => `${JSON.stringify({ type: 'assistant', timestamp: at, message: {
    id,
    usage: { input_tokens: 2, cache_creation_input_tokens: 100, cache_read_input_tokens: 1000, output_tokens: written },
    content: [{ type: 'text', text: 'Looking.' }],
  } })}\n`;
  // A reply is one entry per part, and the count of what was written grows.
  await writeFile(transcript, modelCall('one', '2020-01-01T00:00:00Z', 1) + modelCall('one', '2020-01-01T00:00:01Z', 40));
  await mkdir(join(root, session_id, 'subagents'), { recursive: true });
  await writeFile(join(root, session_id, 'subagents', 'agent-a.jsonl'), modelCall('two', '2020-01-01T00:00:02Z', 5));
  await call('POST', `/feedback/${given}/start`, { body: { claudeSession: session_id.slice(0, 8), hasJoined: true } });
  await call('POST', `/feedback/${given}/plan`, { body: { steps: ['Read it'], done: 0 } });
  await appendFile(transcript, `${modelCall('three', new Date(Date.now() + 1000).toISOString(), 7)}{"type":"assistant","message":{"usage"`);

  await progressHook(startedFor, { session_id, hook_event_name: 'PreToolUse', tool_name: 'Read', tool_input: {}, transcript_path: transcript });
  const tokensOn = async (id) => (await (await call('GET', `/feedback/${id}`)).json()).progress.tokens;
  assert.deepEqual(await tokensOn(startedFor), { newInput: 306, reread: 3000, written: 52 });
  assert.deepEqual(await tokensOn(given), { newInput: 102, reread: 1000, written: 7 });
  // A report without a count, as when the transcript cannot be read, keeps the last one.
  await progressHook(startedFor, { session_id, hook_event_name: 'PreToolUse', tool_name: 'Read', tool_input: {} });
  assert.equal((await tokensOn(startedFor)).written, 52);
});

test('work is landed once the copy records it, however the ship was run', async () => {
  const id = randomUUID();
  await send(id);
  await call('POST', `/feedback/${id}/start`);
  const codeRoot = await mkdtemp(join(root, 'code-'));
  const repo = join(codeRoot, 'Flutter/app');
  await mkdir(join(repo, 'lib'), { recursive: true });
  const git = (folder, ...args) => execFileSync('git', ['-C', folder, '-c', 'user.name=Test', '-c', 'user.email=test@example.com', ...args]);
  git(repo, 'init', '-q', '-b', 'main');
  await writeFile(join(repo, 'lib/a.dart'), 'one\n');
  git(repo, 'add', '.');
  git(repo, 'commit', '-qm', 'first');
  const copy = join(await new FeedbackCopies(codeRoot).make(id), 'Flutter/app');
  const after = async (command, stdout = '') => {
    await progressHook(id, { hook_event_name: 'PostToolUse', tool_name: 'Bash', tool_input: { command }, tool_response: { stdout } }, { FEEDBACK_CODE_ROOT: codeRoot });
    return (await (await call('GET', `/feedback/${id}`)).json()).progress;
  };

  await after('ls');
  await writeFile(join(copy, 'lib/a.dart'), 'two\n');
  let progress = await after('python3 edit.py');
  assert.deepEqual(progress.files, ['Flutter/app/lib/a.dart']);
  git(copy, 'commit', '-qam', 'fix');
  // A ship in the background ends its command before the release train lands.
  progress = await after('bash x/feedback-copy.sh ship abc');
  assert.equal(progress.landedAt, undefined);
  await new FeedbackCopies(codeRoot).land(id);
  // Any later report finds the copy's record of it.
  await progressHook(id, { hook_event_name: 'PreToolUse', tool_name: 'mcp__workbench__deploy_history', tool_input: {} }, { FEEDBACK_CODE_ROOT: codeRoot });
  progress = (await (await call('GET', `/feedback/${id}`)).json()).progress;
  assert.ok(progress.landedAt);
  assert.deepEqual(Object.keys(progress.landedInputs), ['Flutter/app/lib/a.dart']);
  assert.deepEqual(progress.files, ['Flutter/app/lib/a.dart']);
});

test("an owner's settings apply to a feedback session without displacing its progress hook", () => {
  const settings = JSON.parse(feedbackSessionSettings('/hook.sh', { id: 'item-1' }, {
    autoMode: { allow: ['$defaults', 'Deploying is authorized.'] },
    hooks: {},
  }));
  assert.deepEqual(settings.autoMode.allow, ['$defaults', 'Deploying is authorized.']);
  assert.equal(settings.remoteControlAtStartup, true);
  assert.equal(settings.hooks.PreToolUse[0].hooks[0].command, '"/hook.sh" item-1');
});

test('only a session for design-first feedback is told of design reviews and can ask for one', async () => {
  const promptPath = join(root, 'prompt.md');
  const designFirstPromptPath = join(root, 'design-first.md');
  await writeFile(promptPath, 'Fix it.\n');
  await writeFile(designFirstPromptPath, 'Draw designs.\n');
  const told = (feedback) => sessionInstructions(feedback, { promptPath, designFirstPromptPath });
  assert.equal(await told({ id: 'x' }), 'Fix it.\n\nFeedback id: x');
  assert.equal(await told({ id: 'x', designFirst: true }), 'Fix it.\n\nDraw designs.\n\nFeedback id: x');

  // Bare, a test run would take no test slot.
  const bareTestRuns = ['Bash(flutter test:*)', 'Bash(/opt/homebrew/bin/flutter test:*)', 'Bash(/opt/homebrew/share/flutter/bin/flutter test:*)'];
  const permissions = (feedback) =>
    JSON.parse(feedbackSessionSettings('/hook.sh', feedback, { permissions: { allow: ['Bash(git push)'], deny: ['WebFetch'] } })).permissions;
  assert.deepEqual(permissions({ id: 'x' }), {
    allow: ['Bash(git push)'], deny: ['WebFetch', 'mcp__feedback__review_designs', 'mcp__feedback__review_build', ...bareTestRuns],
  });
  assert.deepEqual(permissions({ id: 'x', designFirst: true }).deny, ['WebFetch', ...bareTestRuns]);
  assert.match(await sessionInstructions({ id: 'x' }, { promptPath, copyFolder: '/copies/x' }), /Your copy of the code: \/copies\/x\n\nFeedback id: x$/);
});

test('a session that never began gives its feedback back, or says it is stuck', async () => {
  const [stuck, waiting] = [randomUUID(), randomUUID()];
  await send(stuck, { sentAt: '2026-12-24T18:00:00Z' });
  await send(waiting, { app: 'books', sentAt: '2026-12-24T19:00:00Z' });
  const request = feedbackClient({ urls: baseUrl, password });
  const pass = (minutes, session) => startNextSession({
    request, startSession: async () => ({ claudeSession: 'abc' }), claudeSessionWith: async () => session, now: Date.now() + minutes * 60_000,
  });
  const stands = async () => (await listed()).find(({ id }) => id === stuck);
  assert.equal(await pass(0), stuck);
  assert.equal(await pass(1), null);
  assert.equal(await pass(3, { id: 'abc', state: 'working' }), null);
  assert.equal((await stands()).progress, undefined);

  assert.equal(await pass(3, { id: 'abc', state: 'blocked' }), null);
  assert.equal((await stands()).progress.step, stuckStep);
  assert.match((await stands()).progress.note, /claude attach abc/);

  assert.equal(await pass(4, undefined), stuck);
  assert.equal((await stands()).progress, undefined);
  assert.equal(await pass(8, { id: 'abc', state: 'stopped' }), stuck);
  // The third in a row to fail is the last: the next item gets its turn.
  assert.equal(await pass(12, { id: 'abc', state: 'failed' }), waiting);
  assert.equal((await stands()).status, 'stopped');
  await call('POST', `/feedback/${waiting}/resolve`, { body: { resolution: 'done' } });
  assert.equal(await pass(20), null);
  await followUp(stuck, 'Try again', { sentAt: new Date(Date.now() + 60_000).toISOString() });
  assert.equal(await pass(20), stuck);
});

test('a session that was cut off reads as stopped, and as working again when it goes on', async () => {
  const id = randomUUID();
  await send(id);
  const request = feedbackClient({ urls: baseUrl, password });
  const pass = (minutes, session) => startNextSession({
    request, startSession: async () => ({ claudeSession: 'abc' }), claudeSessionWith: async () => session, now: Date.now() + minutes * 60_000,
  });
  const status = async () => (await listed())[0].status;
  const report = () => call('POST', `/feedback/${id}/progress`, { body: { step: 'Reading main.dart' } });
  assert.equal(await status(), 'waiting');
  await pass(0);
  await report();
  assert.equal(await pass(1, undefined), null);
  assert.equal(await status(), 'working');
  assert.equal(await pass(3, undefined), null);
  assert.equal(await status(), 'stopped');
  assert.equal((await listed())[0].progress.step, 'Its session ended without finishing');
  assert.equal(await pass(30, undefined), null);
  await report();
  assert.equal(await status(), 'working');
});

test('a session waiting on its background work has not ended', async () => {
  const id = randomUUID();
  await send(id);
  const request = feedbackClient({ urls: baseUrl, password });
  const pass = (minutes, session) => startNextSession({
    request, startSession: async () => ({ claudeSession: 'abc' }), claudeSessionWith: async () => session, now: Date.now() + minutes * 60_000,
  });
  await pass(0);
  await call('POST', `/feedback/${id}/progress`, { body: { step: 'Waiting on its background work' } });
  await pass(30, { id: 'abc', state: 'done', status: 'busy' });
  assert.equal((await listed())[0].status, 'working');
  await pass(30, { id: 'abc', state: 'done', status: 'idle' });
  assert.equal((await listed())[0].status, 'stopped');
});

test('sessions with copies of their own hold nothing up', async () => {
  const [first, second, third] = [randomUUID(), randomUUID(), randomUUID()];
  await send(first, { sentAt: '2026-12-24T18:00:00Z' });
  await send(second, { app: 'books', sentAt: '2026-12-24T19:00:00Z' });
  const request = feedbackClient({ urls: baseUrl, password });
  const next = () => startNextSession({ request, startSession: async () => ({ claudeSession: 'abc', isIsolated: true }) });
  assert.equal(await next(), first);
  assert.equal(await next(), second);
  // Each has its one session, however many are being worked on.
  assert.equal(await next(), null);
  await call('POST', `/feedback/${first}/progress`, { body: { step: 'Stopped', hasStopped: true } });
  await send(third, { sentAt: '2026-12-24T20:00:00Z' });
  assert.deepEqual((await listed()).map(({ status, blockedOn }) => [status, blockedOn]),
    [['stopped', undefined], ['working', undefined], ['waiting', undefined]]);
  assert.equal(await next(), third);
});

test('only MCP servers the user approved are kept', async () => {
  const [project, home] = [await mkdtemp(join(tmpdir(), 'project_')), await mkdtemp(join(tmpdir(), 'home_'))];
  assert.deepEqual(await unapprovedMcpServers(project, home), []);
  await writeFile(join(project, '.mcp.json'), JSON.stringify({ mcpServers: { old: {}, added: {} } }));
  assert.deepEqual(await unapprovedMcpServers(project, home), ['old', 'added']);
  await mkdir(join(project, '.claude'));
  await writeFile(join(project, '.claude/settings.local.json'), JSON.stringify({ enabledMcpjsonServers: ['old'] }));
  assert.deepEqual(await unapprovedMcpServers(project, home), ['added']);
  assert.deepEqual(JSON.parse(feedbackSessionSettings('/hook.sh', { id: 'x' }, {}, ['added'])).disabledMcpjsonServers, ['added']);
  await rm(project, { recursive: true });
  await rm(home, { recursive: true });
});

const conversationOf = async (id) => (await (await call('GET', `/feedback/${id}`)).json()).conversation ?? [];
const said = async (id) => (await conversationOf(id)).map(({ from, text }) => `${from}: ${text}`);

const followUp = (id, text, { messageId = randomUUID(), sentAt = new Date().toISOString(), pictures } = {}) =>
  call('PUT', `/feedback/${id}/follow-ups/${messageId}`, { body: { text, sentAt, pictures } });

/** Runs progress_hook.mjs as Claude Code would in the session started for `id`. */
function progressHook(id, event, env = {}) {
  const child = spawn(process.execPath, [fileURLToPath(new URL('progress_hook.mjs', import.meta.url)), id], {
    env: { ...process.env, FEEDBACK_URLS: baseUrl, FEEDBACK_PASSWORD: password, ...env },
  });
  let stdout = '';
  let stderr = '';
  child.stdout.on('data', (data) => (stdout += data));
  child.stderr.on('data', (data) => (stderr += data));
  child.stdin.end(JSON.stringify({ transcript_path: '/none', ...event }));
  return new Promise((resolve) => child.on('close', (code) => resolve({ code, stdout, stderr })));
}

test('what the user types into the session is kept with the replies to it, and nothing the machine typed', async () => {
  const id = randomUUID();
  await send(id);
  await call('POST', `/feedback/${id}/start`);
  const type = (prompt) => progressHook(id, { hook_event_name: 'UserPromptSubmit', prompt });
  const reply = (last_assistant_message) => progressHook(id, { hook_event_name: 'Stop', last_assistant_message });
  await type(`Handle one piece of feedback.\n\nFeedback id: ${id}`);
  await call('POST', `/feedback/${id}/resolve`, { body: { resolution: 'Moved it' } });
  await reply('Moved it, as the result says.');
  assert.deepEqual(await said(id), []);

  await type('<task-notification>\n<task-id>1</task-id>');
  await type('<!-- reply 1 -->\n> the timer\n\nmake it smaller');
  await reply('It is smaller now.');
  await reply('Nothing more to do.');
  assert.deepEqual(await said(id), ['user: > the timer\n\nmake it smaller', 'claude: It is smaller now.']);
});

test('an answer is kept once, whether given in Workbench, in the session, or reported by both', async () => {
  const id = randomUUID();
  await send(id);
  const title = `Feedback ${id.slice(0, 8)}`;
  const askFrom = async (question, header) => {
    const sessionId = randomUUID();
    await call('PUT', `/questions/${sessionId}`, { body: { id: 'q', title, questions: [{ question, header }] } });
    return (text) => call('POST', `/questions/${sessionId}/answer`, { body: { id: 'q', answers: { [question]: text } } });
  };
  const dialogAnswered = (answers) =>
    progressHook(id, { hook_event_name: 'PostToolUse', tool_name: 'AskUserQuestion', tool_input: {}, tool_response: { answers } });

  await (await askFrom('Which color? ![Red](/a/red.png)', 'Color'))('Blue');
  await dialogAnswered({ 'Which color? ![Red](/a/red.png)': 'Blue' });
  await dialogAnswered({ 'Which size?': 'Small' });
  await progressHook(id, { hook_event_name: 'Stop', last_assistant_message: 'Built it.\n\nDeploy it?' });
  await (await askFrom('Deploy it?', 'Reply'))('Yes');
  await (await askFrom('Allow this in its session, or turn it down here\n\nrm -rf build', 'Permission'))('Deny');

  assert.deepEqual(await said(id), [
    'claude: Which color?', 'user: Blue',
    'claude: Which size?', 'user: Small',
    'claude: Built it.\n\nDeploy it?', 'user: Yes',
    'claude: Asked for permission:\n\nrm -rf build', 'user: Deny',
  ]);
});

test('a follow-up reaches the session at work, which cannot resolve before reading it', async () => {
  const id = randomUUID();
  const messageId = randomUUID();
  await send(id);
  await call('POST', `/feedback/${id}/start`);
  const tool = { hook_event_name: 'PreToolUse', tool_name: 'Bash', tool_input: { command: 'ls' } };
  assert.equal((await progressHook(id, tool)).stdout, '');

  const markup = { marks: [{ number: 1, kind: 'point', x: 1, y: 2, note: 'here' }] };
  const pictures = [{ pngBase64: png.toString('base64'), markedPngBase64: png.toString('base64'), markup }, { pngBase64: png.toString('base64') }];
  assert.equal((await followUp(id, 'Also the header', { messageId, pictures })).status, 200);
  assert.equal((await followUp(id, 'Also the header', { messageId, pictures })).status, 200);
  const [message, ...others] = await conversationOf(id);
  assert.equal(others.length, 0);
  assert.deepEqual(message.pictures[0].markup, markup);
  for (const file of [message.pictures[0].file, message.pictures[0].markedFile, message.pictures[1].file]) {
    const picture = await call('GET', `/feedback/${id}/pictures/${file}`);
    assert.deepEqual(Buffer.from(await picture.arrayBuffer()), png);
  }

  assert.match(JSON.parse((await progressHook(id, tool)).stdout).hookSpecificOutput.additionalContext, /get_feedback/);
  const stopped = { hook_event_name: 'Stop', last_assistant_message: 'Done.' };
  assert.equal((await progressHook(id, stopped)).code, 2);
  assert.equal((await progressHook(id, { ...stopped, stop_hook_active: true })).code, 0);
  const resolve = () => call('POST', `/feedback/${id}/resolve`, { body: { resolution: 'Moved it' } });
  assert.equal((await resolve()).status, 409);

  assert.equal((await conversationOf(id))[0].isAwaitingPickUp, true);

  await call('POST', `/feedback/${id}/read`, { body: { messageIds: [messageId] } });
  const [{ pickedUpAt, isAwaitingPickUp }] = await conversationOf(id);
  assert.ok(pickedUpAt);
  assert.equal(isAwaitingPickUp, undefined);
  await call('POST', `/feedback/${id}/read`, { body: { messageIds: [messageId] } });
  assert.equal((await conversationOf(id))[0].pickedUpAt, pickedUpAt, 'the first time it was read');
  assert.equal((await progressHook(id, tool)).stdout, '');
  assert.equal((await resolve()).status, 200);
});

test('time with a dialog open counts as waiting for the user', async () => {
  const id = randomUUID();
  await send(id);
  await call('POST', `/feedback/${id}/start`);
  const dialog = { tool_name: 'AskUserQuestion', tool_input: { questions: [] } };
  const spans = async () => (await listed()).find((item) => item.id === id).progress.spans.map(({ activity }) => activity);

  await progressHook(id, { hook_event_name: 'PreToolUse', ...dialog });
  assert.deepEqual(await spans(), ['waiting']);
  await progressHook(id, { hook_event_name: 'PostToolUse', ...dialog, tool_response: { answers: { 'Which one?': 'The second' } } });
  assert.deepEqual(await spans(), ['waiting', 'reading']);
});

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

  const started = [];
  const request = feedbackClient({ urls: baseUrl, password });
  await startNextSession({ request, startSession: async (feedback) => { started.push(feedback.id); } });
  assert.deepEqual(started, [id]);

  // The next fix shows its own picture, and the earlier one stays in the conversation.
  await call('POST', `/feedback/${id}/read`, { body: { messageIds: [(await conversationOf(id)).at(-1).id] } });
  const second = Buffer.concat([png, Buffer.from('second')]);
  await call('POST', `/feedback/${id}/resolve`, { body: { resolution: 'Moved again', afterScreenshotPngBase64: second.toString('base64') } });
  const pictureAt = async (path) => Buffer.from(await (await call('GET', `/feedback/${id}/${path}`)).arrayBuffer());
  assert.deepEqual(await pictureAt('after-screenshot'), second);
  assert.deepEqual(await pictureAt(`pictures/${after.file}`), png);
});

test('a session that stopped unresolved is followed by a new one once the user writes', async () => {
  const id = randomUUID();
  await send(id);
  await call('POST', `/feedback/${id}/start`);
  await progressHook(id, { hook_event_name: 'Stop', last_assistant_message: 'I could not find it.' });
  const request = feedbackClient({ urls: baseUrl, password });
  const startsIn = async (minutes) =>
    startNextSession({ request, startSession: async () => {}, now: Date.now() + minutes * 60_000 });
  assert.equal(await startsIn(5), null);
  await followUp(id, 'It is on the second tab');
  assert.equal(await startsIn(0), null, 'its own session is being told');
  assert.equal(await startsIn(5), id);
  assert.deepEqual(await said(id), ['claude: I could not find it.', 'user: It is on the second tab']);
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

const atWork = 'aaaa1111-0000-4000-8000-000000000000';
const shortId = atWork.slice(0, 8);
const itemOf = async (id) => (await call('GET', `/feedback/${id}`)).json();
const toolCall = { session_id: atWork, hook_event_name: 'PreToolUse', tool_name: 'Bash', tool_input: { command: 'ls', description: 'Look' } };

/** One pass in which the router picks the session of `chosen`, or none. Resolves to what it did. */
async function pass({ chosen, minutes = 0, state = 'working', ...options } = {}) {
  const did = { started: [], asked: [], shared: [] };
  did.found = await startNextSession({
    request: feedbackClient({ urls: baseUrl, password }),
    now: Date.now() + minutes * 60_000,
    startSession: async ({ id }) => { did.started.push(id); return { claudeSession: did.started.length === 1 ? shortId : 'bbbb2222', isIsolated: true }; },
    chooseSession: async (feedback, sessions) => {
      did.asked.push(sessions.map(({ claudeSession, items }) => [claudeSession, items.length]));
      return { session: sessions.find(({ claudeSession }) => claudeSession === chosen) ?? null, reason: 'Shares the set list.' };
    },
    shareCopy: async (feedback, other) => { did.shared.push([feedback.id, other.id]); },
    claudeSessionWith: async (id) => (state ? { id, state } : undefined),
    removeSession: async () => {},
    ...options,
  });
  return did;
}

test('new feedback starts a session at once, and the next joins it if it fits', async () => {
  const [first, second, third] = [randomUUID(), randomUUID(), randomUUID()];
  await send(first, { sentAt: new Date().toISOString() });
  const one = await pass();
  assert.deepEqual([one.started, one.asked], [[first], []], 'with nobody at work there is nothing to choose');

  await send(second);
  const two = await pass({ chosen: shortId });
  assert.deepEqual([two.started, two.asked, two.shared], [[], [[[shortId, 1]]], [[second, first]]]);
  const given = await itemOf(second);
  assert.deepEqual([given.status, given.claudeSession, given.isNewToSession], ['working', shortId, true]);
  assert.match(given.progress.step, /reads it next/);
  assert.deepEqual(given.sharedSession, { id: first, isUnread: true, reason: 'Shares the set list.' });
  assert.equal((await itemOf(first)).sharedSession, undefined, 'the session started on that one');

  await send(third);
  assert.deepEqual((await pass()).started, [third]);
});

test('a session is told of new feedback until it has read it, and reports on it only then', async () => {
  const [first, second] = [randomUUID(), randomUUID()];
  await send(first);
  await pass();
  await send(second);
  await pass({ chosen: shortId });
  const { additionalContext } = JSON.parse((await progressHook(first, toolCall)).stdout).hookSpecificOutput;
  assert.ok(additionalContext.includes(second) && !additionalContext.includes(first));
  assert.match((await itemOf(second)).progress.step, /reads it next/);
  // Also when it was about to stop, even after an earlier wake.
  const stopping = await progressHook(first, { session_id: atWork, hook_event_name: 'Stop', last_assistant_message: 'Done.' });
  assert.equal(stopping.code, 2);
  assert.ok(stopping.stderr.includes(second));
  // The notice comes back as a prompt; the user did not type it.
  await progressHook(first, { session_id: atWork, hook_event_name: 'UserPromptSubmit', prompt: stopping.stderr });
  assert.deepEqual(await said(second), []);

  await tool('get_feedback', { id: second });
  assert.equal((await itemOf(second)).isNewToSession, undefined);
  assert.deepEqual((await itemOf(second)).sharedSession, { id: first, isUnread: false, reason: 'Shares the set list.' });
  assert.equal((await progressHook(first, toolCall)).stdout, '');
  assert.equal((await itemOf(second)).progress.step, 'Look');

  // It goes on with the second once the first is done, and hears of follow-ups to it.
  await call('POST', `/feedback/${first}/resolve`, { body: { resolution: 'done' } });
  await followUp(second, 'Bigger');
  assert.ok(JSON.parse((await progressHook(first, toolCall)).stdout).hookSpecificOutput.additionalContext.includes(second));
});

test('feedback a session never read goes to one of its own', async () => {
  const [first, second] = [randomUUID(), randomUUID()];
  await send(first);
  await pass();
  await call('POST', `/feedback/${first}/progress`, { body: { step: 'Reading' } });
  await send(second);
  await pass({ chosen: shortId });
  assert.deepEqual((await pass({ minutes: 0.4, state: 'done' })).started, [], 'it may be waking up');
  const later = await pass({ minutes: 0.6, state: 'blocked', chosen: shortId });
  assert.deepEqual([later.started, later.asked], [[second], []], 'it does not go round again');
  assert.equal((await itemOf(first)).status, 'working');
});

test('a session that plans what it was given has taken it', async () => {
  const [first, second] = [randomUUID(), randomUUID()];
  await send(first);
  await pass();
  await call('POST', `/feedback/${first}/progress`, { body: { step: 'Building' } });
  await send(second);
  await pass({ chosen: shortId });
  await tool('report_plan', { id: second, summary: 'Dates overlap.', steps: ['Fix it'], done: 0 });
  assert.equal((await itemOf(second)).isNewToSession, undefined);
  assert.deepEqual((await pass({ minutes: 11 })).started, []);
});

test('a session in one very long step does not keep new feedback waiting', async () => {
  const [first, second] = [randomUUID(), randomUUID()];
  await send(first);
  await pass();
  await call('POST', `/feedback/${first}/progress`, { body: { step: 'Building' } });
  await send(second);
  await pass({ chosen: shortId });
  assert.deepEqual((await pass({ minutes: 9 })).started, []);
  assert.deepEqual((await pass({ minutes: 11 })).started, [second]);
});

/** Claude's doubt whether the new item overlaps the session of `shortId`. */
const unsure = async (feedback, sessions) => routeFrom(
  { doubt: 'The message does not say which button.', sessions: [{ session: shortId, link: 'possible', name: '', why: 'Possibly the same screen.' }] },
  sessions,
);

const routingQuestions = async () =>
  (await (await call('GET', '/questions')).json()).questions.filter(({ questions }) => questions[0].header === 'Route');

/** A first item with a session at work, and a second the user is asked about. */
async function askedAboutSecond() {
  const [first, second] = [randomUUID(), randomUUID()];
  await send(first);
  await pass();
  await call('POST', `/feedback/${first}/plan`, { body: { summary: 'Dates overlap.', steps: ['Fix', 'Ship'], done: 1 } });
  await send(second, { message: 'Sync button label is unclear' });
  const did = await pass({ chooseSession: unsure });
  return { first, second, did };
}

const answerRouting = async (label) => {
  const [asked] = await routingQuestions();
  return call('POST', `/questions/${asked.sessionId}/answer`, { body: { id: asked.id, answers: { [asked.questions[0].question]: label } } });
};

test('a session takes a new item only for something shared that can be named, and doubt asks', () => {
  const sessions = ['near', 'far'].map((claudeSession) => ({
    claudeSession,
    items: [{ progress: { plan: [{ title: 'Fix', doneAt: null }, ...(claudeSession === 'far' ? [{ title: 'Ship' }] : [])] } }],
  }));
  const route = (near, far) => routeFrom({ doubt: '', sessions: [{ session: 'near', why: '', name: '', ...near }, { session: 'far', why: '', name: '', ...far }] }, sessions);
  assert.equal(route({ link: 'none' }, { link: 'none' }).session, null);
  assert.equal(route({ link: 'shared', name: 'the rest timer' }, { link: 'shared', name: 'the rest timer' }).session.claudeSession, 'near', 'less left to do');
  assert.deepEqual(
    route({ link: 'none' }, { link: 'shared', name: ' ' }).doubt.candidates,
    [{ claudeSession: 'far', note: 'No shared screen found. 2 steps left.' }, { claudeSession: 'near', note: 'No shared screen found. 1 step left.' }],
  );
});

test('doubt asks the user, holds nothing up, and the answer is followed', async () => {
  const { first, second, did } = await askedAboutSecond();
  assert.deepEqual([did.found, did.started, did.shared], [second, [], []]);
  const [asked] = await routingQuestions();
  assert.equal(asked.questions[0].question, 'Which session should fix "Sync button label is unclear"?');
  assert.equal(asked.context, 'The message does not say which button.');
  assert.equal(Date.parse(asked.defaultsAt) - Date.parse(asked.askedAt), 2 * 60_000);
  assert.deepEqual(asked.questions[0].options, [
    { label: 'Its own session', description: 'Starts clean. Costs one more session.' },
    { label: 'With: Dates overlap.', description: 'Possibly the same screen. 1 step left.' },
  ]);
  assert.equal((await itemOf(second)).status, 'waiting');

  // Another item does not wait behind it.
  const third = randomUUID();
  await send(third);
  const elsewhere = await pass({ startSession: async () => ({ claudeSession: 'cccc3333', isIsolated: true }) });
  assert.equal(elsewhere.found, third);

  assert.equal((await answerRouting('Whichever')).status, 400);
  assert.equal((await answerRouting('With: Dates overlap.')).status, 200);
  assert.deepEqual(await routingQuestions(), []);
  const followed = await pass({ chooseSession: async () => assert.fail('it was decided') });
  assert.deepEqual([followed.started, followed.shared], [[], [[second, first]]]);
  assert.deepEqual((await itemOf(second)).sharedSession, { id: first, isUnread: true, reason: 'You picked it.' });
});

test('an item the user keeps apart, or says nothing about for two minutes, gets its own session', async () => {
  const kept = await askedAboutSecond();
  await answerRouting('Its own session');
  assert.deepEqual((await pass()).started, [kept.second]);

  await rm(root, { recursive: true });
  await mkdir(root);
  const silent = await askedAboutSecond();
  assert.deepEqual((await pass({ minutes: 1.9 })).found, null);
  assert.deepEqual((await pass({ minutes: 2.1, chooseSession: async () => assert.fail('asked once') })).started, [silent.second]);
});

test('a session picked after it stopped taking items leaves the item its own, and says so', async () => {
  const { second } = await askedAboutSecond();
  await answerRouting('With: Dates overlap.');
  assert.deepEqual((await pass({ state: 'done' })).started, [second]);
  assert.match((await said(second)).at(-1), /could no longer take it/);
});

test('a follow-up on an item being asked about withdraws the question', async () => {
  const { second } = await askedAboutSecond();
  await followUp(second, 'Bigger too');
  assert.deepEqual(await routingQuestions(), []);
  assert.deepEqual((await pass({ chooseSession: async () => assert.fail('asked once') })).started, [second]);
});

test('a session that handed over a review leaves the list once another has taken the item on', async () => {
  const id = randomUUID();
  await send(id, { designFirst: true });
  await pass();
  const designs = ['A', 'B', 'C', 'D', 'E'];
  await call('POST', `/feedback/${id}/review`, { body: {
    kind: 'design', question: 'Which?', options: designs.map((label) => ({ label })),
    pictures: designs.map((label) => ({ label, option: label, data: png.toString('base64') })),
  } });
  const removed = [];
  const name = `Feedback ${id.slice(0, 8)}`;
  const listing = (state) => async () => [{ id: shortId, name, state, startedAt: 1 }, ...(hasSecond ? [{ id: 'bbbb2222', name, state, startedAt: 2 }] : [])];
  let hasSecond = false;
  const watch = { removeSession: async (session) => { removed.push(session); }, state: 'blocked', claudeSessions: listing('blocked') };
  await pass(watch);
  assert.deepEqual(removed, [], 'nothing is picked yet');

  const [asked] = (await (await call('GET', '/questions')).json()).questions;
  await call('POST', `/questions/${id}/answer`, { body: { id: asked.id, answers: { 'Which?': 'B' } } });
  await pass({ ...watch, startSession: async () => ({ claudeSession: 'bbbb2222', isIsolated: true }) });
  hasSecond = true;
  await pass({ ...watch, state: 'working', claudeSessions: listing('working') });
  assert.deepEqual(removed, [], 'one in the middle of a turn is left to end it');
  await pass(watch);
  assert.deepEqual(removed, [shortId]);
});

test('a session can hand back what it was given, and only that', async () => {
  const [first, second] = [randomUUID(), randomUUID()];
  await send(first);
  await pass();
  await send(second);
  await pass({ chosen: shortId });
  await tool('get_feedback', { id: second });
  await tool('hand_back_feedback', { id: second });
  const handedBack = await itemOf(second);
  assert.deepEqual([handedBack.status, handedBack.startedAt, handedBack.progress], ['waiting', undefined, undefined]);
  assert.equal((await progressHook(first, toolCall)).stdout, '');
  assert.deepEqual((await pass({ chosen: shortId })).started, [second]);
  assert.equal((await call('POST', `/feedback/${first}/hand-back`)).status, 409);
});

test('a router that fails, or a copy that cannot be shared, leaves feedback a session of its own', async () => {
  const [first, second, third] = [randomUUID(), randomUUID(), randomUUID()];
  await send(first);
  await pass();
  await send(second);
  assert.deepEqual((await pass({ chooseSession: async () => { throw new Error('No answer'); } })).started, [second]);
  await send(third);
  const { started } = await pass({ chosen: shortId, shareCopy: async () => { throw new Error('No copy'); } });
  assert.deepEqual(started, [third]);
  assert.equal((await itemOf(third)).isNewToSession, undefined);
});

test('only new feedback joins, and only a session with room that is in the middle of something', async () => {
  const first = randomUUID();
  await send(first);
  await pass();
  for (const state of ['blocked', 'done', null]) {
    const id = randomUUID();
    await send(id);
    assert.deepEqual((await pass({ state, chosen: shortId })).asked, [], `${state} would not hear of it`);
    await call('POST', `/feedback/${id}/resolve`, { body: { resolution: 'done' } });
  }
  for (let count = 1; count < maxOpenItems; count += 1) {
    await send(randomUUID());
    assert.deepEqual((await pass({ chosen: shortId })).asked, [[[shortId, count]]]);
  }
  await send(randomUUID());
  assert.deepEqual((await pass({ chosen: shortId })).asked, [], 'it is full');

  assert.equal(canJoin({}), true);
  assert.equal(canJoin({ designFirst: true }), false);
  assert.equal(canJoin({ hasHadSession: true }), false);
  assert.equal(canJoin({ ownSession: true }), false);
  assert.equal(canJoin({ conversation: [{ text: 'Also this' }] }), false);
});

test('a design-first session takes nothing else', async () => {
  await send(randomUUID(), { designFirst: true });
  await pass();
  await send(randomUUID());
  assert.deepEqual((await pass({ chosen: shortId })).asked, []);
});

test('a session on an item with its own session takes nothing else', async () => {
  await send(randomUUID(), { ownSession: true });
  await pass();
  await send(randomUUID());
  assert.deepEqual((await pass({ chosen: shortId })).asked, []);
});

test('the router sees what an item says and how far each session is', () => {
  const asked = JSON.parse(routingQuestion(
    { app: 'books', message: '', hasScreenshot: true, screenshotMarkup: { marks: [{ note: 'Cut off' }, {}] } },
    [{ claudeSession: shortId, items: [{ app: 'books', message: 'Dates', progress: { plan: [{ title: 'Fix', doneAt: 'x' }], files: ['a.dart'] } }] }],
  ));
  assert.deepEqual(asked.newItem, { app: 'books', notesOnScreenshot: ['Cut off'] });
  assert.deepEqual(asked.sessions[0].items[0].plan, [{ title: 'Fix', isDone: true }]);
});

test('a session takes over what an earlier one of its item left unfinished', async () => {
  const promptPath = join(root, 'prompt.md');
  await writeFile(promptPath, 'Fix it.');
  const copyFolder = join(root, 'copy');
  await mkdir(join(copyFolder, 'earlier_copy'), { recursive: true });
  assert.match(await sessionInstructions({ id: 'x' }, { promptPath, copyFolder }), /unfinished is in .*earlier_copy/);
});

test('a shared session speaks only for what it still works on', async () => {
  const [first, second] = [randomUUID(), randomUUID()];
  for (const id of [first, second]) {
    await send(id);
    await call('POST', `/feedback/${id}/start`, { body: { claudeSession: shortId } });
  }
  await progressHook(first, {
    session_id: atWork, hook_event_name: 'PostToolUse', tool_name: 'Bash', tool_input: { command: 'node --test' }, tool_response: { stdout: '' },
  });
  assert.deepEqual([(await itemOf(first)).progress.step, (await itemOf(second)).progress.step], ['Running node --test', 'Running node --test']);

  // Reopened, the first belongs to another session. This one must not speak for it.
  await call('POST', `/feedback/${first}/resolve`, { body: { resolution: 'Moved it' } });
  await followUp(first, 'Not there');
  assert.equal((await progressHook(first, toolCall)).stdout, '');
  await call('POST', `/feedback/${first}/start`, { body: { claudeSession: 'ffffffff' } });
  await call('POST', `/feedback/${first}/progress`, { body: { step: 'Another session' } });
  assert.equal((await progressHook(first, { session_id: atWork, hook_event_name: 'Stop', last_assistant_message: 'Which one?' })).code, 0);
  assert.deepEqual([(await itemOf(first)).status, (await itemOf(first)).progress.step], ['working', 'Another session']);
  assert.equal((await itemOf(second)).status, 'stopped');
  assert.deepEqual(await said(first), ['claude: Moved it', 'user: Not there']);
  assert.deepEqual(await said(second), ['claude: Which one?']);
});

test('a turn that ends with background work pending does not read as stopped', async () => {
  const id = randomUUID();
  await send(id);
  await call('POST', `/feedback/${id}/start`, { body: { claudeSession: 'abcd1234' } });
  const stop = { hook_event_name: 'Stop', session_id: 'abcd1234-0000', last_assistant_message: 'Waiting.' };
  const status = async () => (await listed())[0].status;
  await progressHook(id, { ...stop, background_tasks: [{ id: 'b1', type: 'shell', status: 'running' }] });
  assert.equal(await status(), 'working');
  await progressHook(id, { ...stop, background_tasks: [], session_crons: [] });
  assert.equal(await status(), 'stopped');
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

test('the limit counts sessions just started, and none that have finished', () => {
  const now = Date.now();
  const session = (state, startedAgoMs = 0) => ({ name: 'Feedback 1234abcd', state, startedAt: now - startedAgoMs });
  const withOpenItems = new Set(['a1']);
  for (const state of ['working', 'blocked', undefined]) assert.equal(takesASlot(session(state), withOpenItems, now), true, `${state}`);
  assert.equal(takesASlot(session('blocked', 10 * 60_000), withOpenItems, now), false);
  for (const state of ['done', 'failed', 'stopped']) assert.equal(takesASlot(session(state), withOpenItems, now), false, state);
  assert.equal(takesASlot({ name: 'Another session', state: 'working' }, withOpenItems, now), false);
  const longAgo = { id: 'b2', name: 'Feedback 78e5b334', state: 'working', startedAt: now - 2 * 60 * 60_000 };
  assert.equal(takesASlot({ ...longAgo, status: 'idle' }, withOpenItems, now), false, 'finished, though still called working');
  assert.equal(takesASlot({ ...longAgo, status: 'busy' }, withOpenItems, now), true, 'winding up');
  assert.equal(takesASlot({ ...longAgo, id: 'a1', status: 'idle' }, withOpenItems, now), true, 'between turns on an open item');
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
