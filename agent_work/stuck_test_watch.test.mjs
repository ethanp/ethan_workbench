import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { unfinishedTests, watchForStuckTest } from './stuck_test_watch.mjs';

const lines = (...events) => events.map((event) => JSON.stringify(event)).join('\n');
const suite = { type: 'suite', suite: { id: 0, path: 'test/screen_test.dart' } };
const started = (id, name) => ({ type: 'testStart', test: { id, name, suiteID: 0 } });

test('a finished test and a compiling file are not unfinished tests', () => {
  const report = lines(suite, started(1, 'loading test/screen_test.dart'), started(2, 'draws'),
    { type: 'testDone', testID: 2 }, started(3, 'loads icons'));
  assert.deepEqual([...unfinishedTests(`${report}\n{"type":"testDo`).values()],
    [{ name: 'loads icons', file: 'test/screen_test.dart' }]);
});

test('a run with a test that never finishes is killed with its children', async (context) => {
  const scratch = await mkdtemp(join(tmpdir(), 'stuck-test-watch-'));
  context.after(() => rm(scratch, { recursive: true, force: true }));
  const reportPath = join(scratch, 'report.jsonl');
  await writeFile(reportPath, lines(suite, started(1, 'loads icons')));
  const testRun = spawn('/bin/sh', ['-c', 'sleep 30 & wait'], { stdio: 'pipe' });
  context.mock.method(console, 'error', () => {});

  const endWatch = watchForStuckTest({ testRun, reportPath, stuckAfter: 0.2, checkEveryMs: 50 });
  // Closes only once the child holding its pipes is gone too.
  const [, signal] = await once(testRun, 'close');
  endWatch();

  assert.equal(signal, 'SIGKILL');
});
