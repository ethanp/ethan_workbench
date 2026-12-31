import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { chmod, mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, beforeEach, test } from 'node:test';
import { setTimeout as sleep } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';
import { FeedbackStore } from './feedback_store.mjs';
import { createFeedbackServer } from './server.mjs';

const password = 'long shared password';
const startSessions = fileURLToPath(new URL('./start_sessions.mjs', import.meta.url));

/** Stands in for Claude Code: notes each session it is asked to start, slowly. */
const fakeClaude = `#!/bin/bash
case "$1" in
  auth) echo '{"loggedIn":true}' ;;
  agents) if [ -e "$HOME/listing" ]; then
      # A session that runs is one whose process does.
      if kill -0 "$(cat "$HOME/pid")" 2>/dev/null; then sed "s/\"PID\"/$(cat "$HOME/pid")/" "$HOME/listing"; else sed 's/"pid":"PID",//' "$HOME/listing"; fi
    else echo "[$(paste -sd, "$HOME/started" 2>/dev/null)]"; fi ;;
  stop) echo "stop $2" >> "$HOME/calls"; [ -e "$HOME/pid" ] && (sleep 1; kill "$(cat "$HOME/pid")") > /dev/null 2>&1 & ;;
  --bg)
    if [ "$2" = --resume ]; then
      kill -0 "$(cat "$HOME/pid")" 2>/dev/null && echo 'resumed too soon' >> "$HOME/calls"
      echo "resume $3 $4" >> "$HOME/calls"
      echo "backgrounded · \${3%%-*} · Feedback"
      exit
    fi
    echo "{\\"id\\":\\"d4c23ad2\\",\\"name\\":\\"$3\\",\\"state\\":\\"working\\",\\"startedAt\\":$(($(date +%s) * 1000 + 999))}" >> "$HOME/started"
    # The first one hangs where a test wants a pass to die.
    if [ -e "$HOME/hang" ]; then rm "$HOME/hang"; exec sleep 5 > /dev/null 2>&1; fi
    sleep 1
    echo 'backgrounded · d4c23ad2 · Feedback' ;;
esac
`;

let home;
let server;
let passes;
let feedbackId;

beforeEach(async () => {
  home = await mkdtemp(join(tmpdir(), 'start_sessions_overlap_'));
  passes = [];
  server = createFeedbackServer({ store: new FeedbackStore(join(home, 'feedback')), password });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  await writeFile(join(home, 'claude'), fakeClaude);
  await chmod(join(home, 'claude'), 0o755);
  await writeFile(join(home, 'prompt.md'), 'Handle the feedback.');
  feedbackId = randomUUID();
  const sent = await service(`/feedback/${feedbackId}`, {
    method: 'PUT',
    body: JSON.stringify({ app: 'workouts', message: 'Rest timer covers the set list', sentAt: '2026-12-24T18:00:00Z', platform: 'ios' }),
  });
  assert.equal(sent.status, 200);
});

afterEach(async () => {
  for (const { process: pass } of passes) pass.kill('SIGKILL');
  server.closeAllConnections();
  server.close();
  await rm(home, { recursive: true, force: true });
});

const service = (path, { headers, ...options } = {}) => fetch(`http://127.0.0.1:${server.address().port}${path}`, {
  headers: { Authorization: `Bearer ${password}`, ...headers },
  ...options,
});

const listedSession = async () =>
  (await (await service('/feedback?status=all')).json()).feedback[0].claudeSession;

/** One run of the script, as the loop, the installer or a person would make it. */
function startPass() {
  const pass = spawn(process.execPath, [startSessions], {
    env: {
      HOME: home,
      PATH: process.env.PATH,
      CLAUDE_BIN: join(home, 'claude'),
      FEEDBACK_URLS: `http://127.0.0.1:${server.address().port}`,
      FEEDBACK_PASSWORD: password,
      FEEDBACK_SESSION_DIR: home,
      FEEDBACK_SESSION_PROMPT: join(home, 'prompt.md'),
      FEEDBACK_DESIGN_FIRST_PROMPT: join(home, 'prompt.md'),
      FEEDBACK_PROGRESS_HOOK: '/bin/true',
    },
  });
  let output = '';
  pass.stdout.on('data', (chunk) => { output += chunk; });
  pass.stderr.on('data', (chunk) => { output += chunk; });
  const ended = new Promise((resolve) => pass.on('close', (exitCode) => resolve({ exitCode, output })));
  passes.push({ process: pass });
  return { process: pass, ended };
}

const sessionsStarted = async () =>
  (await readFile(join(home, 'started'), 'utf8').catch(() => '')).split('\n').filter(Boolean).length;

test('two passes at once start one session for an item', { timeout: 30_000 }, async () => {
  const outcomes = await Promise.all([startPass().ended, startPass().ended]);

  assert.deepEqual(outcomes.map(({ exitCode }) => exitCode), [0, 0], outcomes.map(({ output }) => output).join('\n'));
  assert.equal(await sessionsStarted(), 1);
});

test('the session of a killed pass is reported by the next, not started again', { timeout: 30_000 }, async () => {
  await writeFile(join(home, 'hang'), '');
  const killed = startPass();
  while (await sessionsStarted() === 0) await sleep(50);
  killed.process.kill('SIGKILL');
  assert.equal(await listedSession(), undefined);

  const { exitCode, output } = await startPass().ended;

  assert.equal(exitCode, 0, output);
  assert.doesNotMatch(output, /waiting for another pass/);
  assert.equal(await sessionsStarted(), 1);
  assert.equal(await listedSession(), 'd4c23ad2');
});

test('a session from before this start is not taken for it', { timeout: 30_000 }, async () => {
  await writeFile(join(home, 'started'), `${JSON.stringify({ id: '0000aaaa', name: `Feedback ${feedbackId.slice(0, 8)}`, state: 'blocked', startedAt: 1 })}\n`);

  const { exitCode, output } = await startPass().ended;

  assert.equal(exitCode, 0, output);
  assert.equal(await sessionsStarted(), 2);
  assert.equal(await listedSession(), 'd4c23ad2');
});

test('an answered review continues the session that asked, once its process has exited', { timeout: 30_000 }, async () => {
  const id = randomUUID();
  const post = (path, body) => service(path, { method: 'POST', body: JSON.stringify(body) });
  await post(`/feedback/${feedbackId}/resolve`, { resolution: 'Done' });
  await service(`/feedback/${id}`, {
    method: 'PUT',
    body: JSON.stringify({ app: 'workouts', message: 'Plan a week', sentAt: '2026-12-24T18:00:00Z', platform: 'ios', designFirst: true }),
  });
  await post(`/feedback/${id}/start`, { claudeSession: 'aaaa1111' });
  const designs = ['A', 'B', 'C', 'D', 'E'];
  const png = Buffer.from('89504e470d0a1a0a', 'hex').toString('base64');
  await post(`/feedback/${id}/review`, {
    kind: 'design', question: 'Which?', options: designs.map((label) => ({ label })),
    pictures: designs.map((label) => ({ label, option: label, data: png })),
  });
  const { questions: [asked] } = await (await service('/questions')).json();
  await post(`/questions/${id}/answer`, { id: asked.id, answers: { 'Which?': 'B' } });

  const sessionId = 'aaaa1111-0000-4000-8000-000000000000';
  const idle = spawn('sleep', ['30']);
  try {
    await writeFile(join(home, 'pid'), String(idle.pid));
    await writeFile(join(home, 'listing'), JSON.stringify([{
      pid: 'PID', id: 'aaaa1111', sessionId, cwd: '/some/Active', name: `Feedback ${id.slice(0, 8)}`, status: 'idle', state: 'done', startedAt: 1,
    }]));
    const conversations = join(home, '.claude/projects/-some-Active');
    await mkdir(conversations, { recursive: true });
    await writeFile(join(conversations, `${sessionId}.jsonl`),
      `${JSON.stringify({ type: 'assistant', timestamp: new Date().toISOString(), message: { usage: { output_tokens: 9 } } })}\n`);

    const { exitCode, output } = await startPass().ended;

    assert.equal(exitCode, 0, output);
    const calls = await readFile(join(home, 'calls'), 'utf8');
    assert.match(calls, /^stop aaaa1111\nresume aaaa1111-0000-4000-8000-000000000000 The user answered the review/);
    assert.doesNotMatch(calls, /too soon/);
    assert.equal(await sessionsStarted(), 0);
    const listed = (await (await service(`/feedback/${id}`)).json());
    assert.deepEqual([listed.status, listed.claudeSession], ['working', 'aaaa1111']);
  } finally {
    idle.kill();
  }
});
