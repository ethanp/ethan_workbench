import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeEach, test } from 'node:test';
import { sessionToContinue, tellOfAnswer } from './continued_session.mjs';
import { feedbackClient } from './feedback_client.mjs';
import { FeedbackStore } from './feedback_store.mjs';
import { createFeedbackServer } from './server.mjs';
import { reasonNotToStartSession, startNextSession } from './start_sessions.mjs';
import { lastModelRequestAt } from './token_usage.mjs';

const password = 'long shared password';
const minute = 60_000;
const png = Buffer.from('89504e470d0a1a0a', 'hex').toString('base64');

let root;
let server;
let request;
let id;
/** Minutes that have passed, for the service and the starter alike. */
let minutes;
/** What Claude Code lists, and what was asked of it. */
let listing;
let calls;
let lastRequestAt;

const now = () => Date.now() + minutes * minute;

beforeEach(async () => {
  root = await mkdtemp(join(tmpdir(), 'continued_session_'));
  [minutes, listing, calls] = [0, [], []];
  server = createFeedbackServer({ store: new FeedbackStore(root), password, now });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  request = feedbackClient({ urls: `http://127.0.0.1:${server.address().port}`, password });
  id = randomUUID();
  await request('PUT', `/feedback/${id}`, { app: 'workouts', message: 'Plan a week', sentAt: '2026-12-24T18:00:00Z', platform: 'ios', designFirst: true });
});

afterEach(async () => {
  server.closeAllConnections();
  server.close();
  await rm(root, { recursive: true, force: true });
});

const item = async () => (await request('GET', `/feedback/${id}`)).json();
const sessionWith = (claudeSession) => listing.find((session) => session.id === claudeSession);

function endProcessOf(claudeSession) {
  const session = sessionWith(claudeSession);
  delete session.pid;
  delete session.status;
  session.state = 'stopped';
}

/** One pass of the starter over a Claude Code that behaves, unless `faults` says otherwise. */
const pass = (faults = {}) => startNextSession({
  request,
  now: now(),
  startSession: async (feedback) => {
    const claudeSession = randomUUID().slice(0, 8);
    calls.push(['new', claudeSession]);
    listing.push({ id: claudeSession, name: `Feedback ${feedback.id.slice(0, 8)}`, pid: 1, status: 'busy', state: 'working', startedAt: now() });
    return { claudeSession, isIsolated: true };
  },
  chooseSession: async () => ({ session: null }),
  claudeSessions: async () => listing,
  claudeSessionWith: async (claudeSession) => sessionWith(claudeSession),
  sessionToContinue: async (feedback, at) => {
    const session = await sessionToContinue(feedback, { sessions: listing, lastRequestAt: async () => lastRequestAt, now: at });
    return session && { ...session, isIsolated: true };
  },
  stopSession: async (claudeSession) => {
    calls.push(['stop', claudeSession]);
    endProcessOf(claudeSession);
  },
  resumeSession: async (session, prompt) => {
    calls.push(['continue', session.id, prompt]);
    Object.assign(sessionWith(session.id), { pid: 2, status: 'busy', state: 'working' });
  },
  removeSession: async (claudeSession) => { calls.push(['remove', claudeSession]); },
  ...faults,
});

const report = (step = 'Reading') => request('POST', `/feedback/${id}/progress`, { step });

/** The session on the item asks a review, ends its turn and waits. */
async function handOver(kind = 'design') {
  const { claudeSession } = await item();
  const labels = kind === 'design' ? ['One', 'Two', 'Three', 'Four', 'Five'] : ['Ship it'];
  await request('POST', `/feedback/${id}/review`, {
    kind, question: 'Well?', options: labels.map((label) => ({ label })),
    pictures: labels.map((label) => ({ label, option: label, data: png })),
  });
  Object.assign(sessionWith(claudeSession), { status: 'idle', state: 'done' });
  lastRequestAt = Date.now() + 1000;
  return claudeSession;
}

async function answer(text) {
  const { questions: [asked] } = await (await request('GET', '/questions')).json();
  await request('POST', `/questions/${id}/answer`, { id: asked.id, answers: { 'Well?': text } });
}

/** The item's first session has drawn designs and waits for the pick. */
async function designed() {
  await pass();
  await report();
  const asker = await handOver();
  calls = [];
  return asker;
}

const kinds = () => calls.map(([kind]) => kind);

test('one session goes on through every review, at the step each answer leads to', async () => {
  const asker = await designed();
  assert.equal((await item()).status, 'review');
  assert.equal(await pass(), null, 'nothing is answered yet');
  assert.equal((await item()).claudeSession, undefined);

  for (const [kind, said, step] of [['design', 'Two', 'build'], ['build', 'Smaller title', 'build'], ['build', 'Ship it', 'ship']]) {
    if (kind === 'build') await handOver('build');
    // Handed over more than once, it still stays listed while it waits.
    await pass();
    await answer(said);
    calls = [];

    assert.deepEqual(await pass(), { id, claudeSession: asker, isContinued: true });

    assert.deepEqual(kinds(), ['stop', 'continue']);
    const { status, claudeSession, designFirstStep } = await item();
    assert.deepEqual([status, claudeSession, designFirstStep], ['working', asker, step]);
    const [, , prompt] = calls.at(-1);
    assert.ok(prompt.includes(id) && !prompt.includes(said), 'it reads the answer as feedback, not as instructions');
    await report('Building');
    assert.equal(await pass(), null);
    assert.deepEqual(kinds(), ['stop', 'continue']);
  }
  await request('POST', `/feedback/${id}/resolve`, { resolution: 'Shipped' });
  await pass();
  assert.ok(!kinds().includes('remove'), 'the session that finished stays listed, as any other does');
});

test('a follow-up that answers the review continues the session too', async () => {
  const asker = await designed();
  await request('PUT', `/feedback/${id}/follow-ups/${randomUUID()}`, { text: 'Mix One and Three', sentAt: new Date().toISOString() });
  assert.equal((await pass()).claudeSession, asker);
});

test('an answer that comes too late starts a new session', async () => {
  const asker = await designed();
  await answer('Two');
  minutes = 56;
  const found = await pass();
  assert.notEqual(found.claudeSession, asker);
  assert.deepEqual(kinds(), ['new']);
  assert.deepEqual(calls.slice(1), []);
  await report();
  await pass();
  assert.deepEqual(calls.at(-1), ['remove', asker]);
});

for (const [why, change] of [
  ['has ended', (asker) => endProcessOf(asker)],
  ['reads as done with no process left', (asker) => { endProcessOf(asker); sessionWith(asker).state = 'done'; }],
  ['is no longer listed', () => { listing = []; }],
  ['is still in the middle of a turn', (asker) => { sessionWith(asker).status = 'busy'; }],
  ['never asked the model anything after the review', () => { lastRequestAt = Date.now() - 10 * minute; }],
  ['has no conversation to be found', () => { lastRequestAt = undefined; }],
]) {
  test(`an answer starts a new session when the one that asked ${why}`, async () => {
    const asker = await designed();
    await answer('Two');
    change(asker);
    assert.notEqual((await pass()).claudeSession, asker);
    assert.deepEqual(kinds(), ['new']);
    assert.equal(await pass(), null);
  });
}

test('a continued session that does not respond is stopped, and one new session takes over', async () => {
  const asker = await designed();
  await answer('Two');
  await pass();
  // It wakes and goes quiet, and Claude Code calls that done though it still runs.
  Object.assign(sessionWith(asker), { status: 'idle', state: 'done' });
  minutes = 1;
  assert.equal(await pass(), null);
  assert.deepEqual(kinds(), ['stop', 'continue']);

  minutes = 3;
  calls = [];
  const { claudeSession } = await pass();
  assert.notEqual(claudeSession, asker);
  assert.deepEqual(kinds(), ['stop', 'new']);
  assert.equal(sessionWith(asker).pid, undefined);
  await report();
  minutes = 4;
  await pass();
  assert.deepEqual(kinds(), ['stop', 'new', 'remove']);
});

test('one that does not respond and cannot be stopped keeps the item, so that two never have it', async () => {
  const asker = await designed();
  await answer('Two');
  await pass();
  minutes = 3;
  calls = [];
  assert.equal(await pass({ stopSession: async () => { throw new Error('still running'); } }), null);
  assert.deepEqual(kinds(), []);
  assert.equal((await item()).claudeSession, asker);
  await pass();
  assert.deepEqual(kinds(), ['stop', 'new']);
});

test('a session that cannot be continued is stopped before a new one starts, in the same pass', async () => {
  const asker = await designed();
  await answer('Two');
  const { claudeSession } = await pass({ resumeSession: async () => { throw new Error('gone'); } });
  assert.notEqual(claudeSession, asker);
  assert.deepEqual(kinds(), ['stop', 'stop', 'new']);
});

test('a pass that dies between stopping the session and waking it leaves one session to start', async () => {
  await designed();
  await answer('Two');
  // Resuming never returns: the pass is gone.
  void pass({ resumeSession: () => new Promise(() => {}) });
  while ((await item()).status !== 'working') await new Promise((resolve) => setTimeout(resolve, 5));
  calls = [];
  assert.equal(await pass(), null);
  assert.deepEqual(kinds(), []);
  minutes = 3;
  await pass();
  assert.deepEqual(kinds(), ['stop', 'new']);
});

/** The starter's own holds, with every place among those at work taken. */
const withFullPlaces = (holdReason = null) => (sessionsWithOpenItems, { isAnswer }) => reasonNotToStartSession(sessionsWithOpenItems, {
  isAnswer,
  sessions: async () => Array.from({ length: 4 }, (_, index) => ({ id: `busy${index}`, name: 'Feedback 1234abcd', state: 'working', status: 'busy', startedAt: now() })),
  reasonFactoryHolds: async () => holdReason,
});

test('new feedback waits for a place among the sessions at work', async () => {
  assert.equal(await pass({ reasonNotToStart: withFullPlaces() }), null);
  assert.deepEqual(kinds(), []);
});

test('an answer goes on at once, however many sessions are at work', async () => {
  const asker = await designed();
  await answer('Two');
  assert.equal((await pass({ reasonNotToStart: withFullPlaces() })).claudeSession, asker);
});

test('an answer still waits while the factory holds all work', async () => {
  await designed();
  await answer('Two');
  assert.equal(await pass({ reasonNotToStart: withFullPlaces('The factory is paused.') }), null);
  assert.deepEqual(kinds(), []);
});

test('an answered design pick goes on before feedback that came first', async () => {
  await designed();
  const earlier = randomUUID();
  await request('PUT', `/feedback/${earlier}`, { app: 'workouts', message: 'Bigger timer', sentAt: '2026-12-01T18:00:00Z', platform: 'ios' });
  await answer('Two');
  assert.equal((await pass()).id, id);
});

test('feedback reopened after it was resolved gets a new session, however fresh the old one is', async () => {
  await designed();
  await answer('Two');
  await pass();
  await handOver('build');
  await answer('Ship it');
  const { claudeSession } = await pass();
  await request('POST', `/feedback/${id}/resolve`, { resolution: 'Shipped' });
  Object.assign(sessionWith(claudeSession), { status: 'idle', state: 'done' });
  await request('PUT', `/feedback/${id}/follow-ups/${randomUUID()}`, { text: 'Now in blue', sentAt: new Date().toISOString() });
  calls = [];
  await pass();
  assert.deepEqual(kinds(), ['new']);
});

test('the last request is that of the session itself, and one that used nothing is none', async () => {
  const transcript = join(root, 'session.jsonl');
  const reply = (timestamp, written) => JSON.stringify({ type: 'assistant', timestamp, message: { usage: { output_tokens: written } } });
  assert.equal(await lastModelRequestAt(transcript), undefined);
  await writeFile(transcript, `${reply('2026-12-30T10:00:00Z', 5)}\n${reply('2026-12-30T11:00:00Z', 0)}\n{"type":"assistant","message":{"usage"`);
  assert.equal(await lastModelRequestAt(transcript), Date.parse('2026-12-30T10:00:00Z'));
});

test('a continued session reports only what it used since, and its wake-up is not taken for the user typing', async () => {
  const asker = await designed();
  const transcript = join(root, 'transcript.jsonl');
  const modelCall = (messageId, at, written) => JSON.stringify({ type: 'assistant', timestamp: new Date(at).toISOString(), message: {
    id: messageId, usage: { input_tokens: 1, output_tokens: written }, content: [],
  } });
  await writeFile(transcript, `${modelCall('drawing', Date.now() - minute, 500)}\n${modelCall('building', Date.now() + minute, 7)}\n`);
  await answer('Two');
  await pass();
  const hook = async (event) => {
    const run = spawn(process.execPath, [fileURLToPath(new URL('./progress_hook.mjs', import.meta.url)), id], {
      env: { ...process.env, FEEDBACK_URLS: `http://127.0.0.1:${server.address().port}`, FEEDBACK_PASSWORD: password, FEEDBACK_CODE_ROOT: '' },
    });
    run.stdin.end(JSON.stringify({ session_id: `${asker}-0000`, transcript_path: transcript, ...event }));
    await new Promise((resolve) => run.on('close', resolve));
  };
  const said = (await item()).conversation.length;
  await hook({ hook_event_name: 'UserPromptSubmit', prompt: tellOfAnswer({ id }) });
  assert.equal((await item()).conversation.length, said);

  await hook({ hook_event_name: 'PreToolUse', tool_name: 'Read', tool_input: { file_path: '/x' } });

  const { progress } = await item();
  assert.deepEqual([progress.step, progress.tokens.written], ['Reading x', 7]);
});
