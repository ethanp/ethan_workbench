import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { chmod, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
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
  agents) echo '[]' ;;
  --bg)
    echo started >> "$HOME/started"
    # The first one hangs where a test wants a pass to die.
    if [ -e "$HOME/hang" ]; then rm "$HOME/hang"; exec sleep 5 > /dev/null 2>&1; fi
    sleep 1
    echo 'backgrounded · d4c23ad2 · Feedback' ;;
esac
`;

let home;
let server;
let passes;

beforeEach(async () => {
  home = await mkdtemp(join(tmpdir(), 'start_sessions_overlap_'));
  passes = [];
  server = createFeedbackServer({ store: new FeedbackStore(join(home, 'feedback')), password });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  await writeFile(join(home, 'claude'), fakeClaude);
  await chmod(join(home, 'claude'), 0o755);
  await writeFile(join(home, 'prompt.md'), 'Handle the feedback.');
  const sent = await fetch(`http://127.0.0.1:${server.address().port}/feedback/${randomUUID()}`, {
    method: 'PUT',
    headers: { Authorization: `Bearer ${password}` },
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

test('a pass that was killed holds nothing up', { timeout: 30_000 }, async () => {
  await writeFile(join(home, 'hang'), '');
  const killed = startPass();
  while (await sessionsStarted() === 0) await sleep(50);
  killed.process.kill('SIGKILL');

  const { exitCode, output } = await startPass().ended;

  assert.equal(exitCode, 0, output);
  assert.doesNotMatch(output, /waiting for another pass/);
  assert.equal(await sessionsStarted(), 2);
});
