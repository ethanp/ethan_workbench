import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { existsSync } from 'node:fs';
import { mkdir, mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { endAbandonedTestRuns, holdTestRun } from './test_run_processes.mjs';

const module = new URL('./test_run_processes.mjs', import.meta.url).href;
const idle = 'setInterval(() => {}, 1000)';

const isRunning = (processId) => {
  try {
    return process.kill(processId, 0);
  } catch {
    return false;
  }
};

async function until(condition) {
  while (!condition()) await new Promise((done) => setTimeout(done, 20));
}

async function markerIn(context) {
  const scratch = await mkdtemp(join(tmpdir(), 'test-run-processes-'));
  context.after(() => rm(scratch, { recursive: true, force: true }));
  await mkdir(join(scratch, 'running'));
  return join(scratch, 'running', '1');
}

/** The first line [child] prints: the process ids it names. */
async function processIdsFrom(context, child) {
  const [line] = await once(child.stdout, 'data');
  const processIds = String(line).trim().split(' ').map(Number);
  context.after(() => processIds.filter(isRunning).forEach((id) => process.kill(id, 'SIGKILL')));
  return processIds;
}

/** A stand-in runner whose run is a child with a child of its own, as flutter has its testers. */
async function startRunner(context, marker) {
  const run = `const tester = require('node:child_process').spawn(process.execPath, ['-e', '${idle}']);
    console.log(process.pid, tester.pid); ${idle}`;
  const runner = spawn(process.execPath, ['--input-type=module', '-e', `
    import { spawn } from 'node:child_process';
    import { holdTestRun } from ${JSON.stringify(module)};
    const testRun = await holdTestRun(${JSON.stringify(marker)});
    spawn(process.execPath, ['-e', ${JSON.stringify(run)}], { env: testRun.environment, stdio: 'inherit' });
  `], { stdio: ['ignore', 'pipe', 'inherit'] });
  context.after(() => runner.kill('SIGKILL'));
  return { runner, processIds: await processIdsFrom(context, runner) };
}

test('the run of a live runner is left alone, and ended once the runner is killed', async (context) => {
  const marker = await markerIn(context);
  const { runner, processIds } = await startRunner(context, marker);

  await endAbandonedTestRuns();
  assert.deepEqual(processIds.map(isRunning), [true, true]);

  runner.kill('SIGKILL');
  await once(runner, 'exit');
  // Any test run on this Mac may end them first, and while it tries the
  // marker's lock ours takes the run for a live one. So neither the first sweep
  // nor its count is ours to rely on.
  do await endAbandonedTestRuns(); while (processIds.some(isRunning) || existsSync(marker));
});

test('a process that only mentions the variable in its arguments is left alone', async (context) => {
  const marker = await markerIn(context);
  const bystander = spawn(process.execPath, ['-e', idle, `WORKBENCH_TEST_RUN=${marker}`]);
  context.after(() => bystander.kill('SIGKILL'));
  await once(bystander, 'spawn');

  await endAbandonedTestRuns();
  assert.ok(isRunning(bystander.pid));
});

test('ending a run stops what it started, and what that left without a parent', async (context) => {
  const testRun = await holdTestRun(await markerIn(context));
  // The shell hides its environment and the middle process exits, which leaves
  // one child found only as a descendant and one only by the marker.
  const leftBehind = `const child = require('node:child_process')
    .spawn(process.execPath, ['-e', '${idle}'], { detached: true, stdio: 'ignore' });
    console.log(child.pid); child.unref();`;
  const middle = spawn(process.execPath, ['-e', leftBehind], { env: testRun.environment });
  const [orphanId] = await processIdsFrom(context, middle);
  const shell = spawn('/bin/sh', ['-c', 'sleep 30 & echo $!; wait'], { env: testRun.environment });
  const [sleepId] = await processIdsFrom(context, shell);

  await testRun.end();
  await until(() => ![orphanId, sleepId, shell.pid].some(isRunning));
});
