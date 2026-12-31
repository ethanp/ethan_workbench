import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { constants } from 'node:fs';
import { mkdir, mkdtemp, readdir, readFile, realpath, rm, symlink, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, beforeEach, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { factoryFolder, limits } from '../factory/factory_hold.mjs';
import { openLocked } from '../factory/file_lock.mjs';

const script = fileURLToPath(new URL('./timed_test_run.mjs', import.meta.url));
const report = fileURLToPath(new URL('./test_time_report.mjs', import.meta.url));
let root;
let copyPackage;

beforeEach(async () => {
  root = await realpath(await mkdtemp(join(tmpdir(), 'timed_test_run_')));
  const copies = join(root, '.feedback_copies');
  copyPackage = join(copies, 'copy_ab', 'app');
  await mkdir(copyPackage, { recursive: true });
  await symlink('copy_ab', join(copies, '0a1b2c3d-item'));
});
afterEach(() => rm(root, { recursive: true, force: true }));

/** The environment of a session whose home is the scratch folder. */
function environment() {
  const { RELEASE_TRAIN_TEST_RUN, NODE_TEST_CONTEXT, TEST_FAILURES_FILE, ...inherited } = process.env;
  return { ...inherited, HOME: root, CLAUDE_CODE_SESSION_ID: 'session-one' };
}

function start(path, ...args) {
  const child = spawn(process.execPath, [path, ...args], { cwd: copyPackage, env: environment() });
  let output = '';
  child.stdout.on('data', (chunk) => { output += chunk; });
  child.stderr.on('data', (chunk) => { output += chunk; });
  const ended = new Promise((done) => child.on('close', (exitCode) => done({ exitCode, output })));
  return { child, ended, printed: () => output };
}

const keptRuns = async () => {
  const folder = join(root, '.claude', 'test-times');
  const names = (await readdir(folder).catch(() => [])).filter((name) => name.endsWith('.json'));
  return Promise.all(names.map(async (name) => JSON.parse(await readFile(join(folder, name), 'utf8'))));
};

test('a Node test run is kept with its session, item and file times, and read back per session', async () => {
  await writeFile(join(copyPackage, 'sums.test.mjs'),
    "import { test } from 'node:test';\ntest('adds', () => {});\ntest('breaks (badly)', () => { throw new Error('no'); });\n");
  const { exitCode, output } = await start(script, 'sums.test.mjs').ended;
  assert.equal(exitCode, 1, output);
  assert.match(output, /Some tests failed\./);
  const [run] = await keptRuns();
  assert.deepEqual(
    [run.project, run.session, run.feedbackIds, run.outcome, run.waitedMs, run.files.map((file) => file.file)],
    ['app', 'session-one', ['0a1b2c3d-item'], 'failed', 0, ['sums.test.mjs']]);
  const read = await start(report).ended;
  assert.match(read.output, /session- \(feedback 0a1b2c3d\): 1 runs, waited 0\.0 min/);
});

test('a feedback copy runs its whole suite only when told to', async () => {
  const { exitCode, output } = await start(script).ended;
  assert.equal(exitCode, 64, output);
  assert.match(output, /--whole-suite/);
  assert.deepEqual(await keptRuns(), []);
});

test('a run stopped while it waits for a slot keeps how long it waited', async () => {
  const factory = factoryFolder.replace(process.env.HOME, root);
  await mkdir(factory, { recursive: true });
  const taken = await Promise.all(Array.from({ length: limits.testRunsAtOnce }, (_, index) =>
    openLocked(join(factory, `test-run-slot-${index + 1}`), constants.O_RDWR | constants.O_CREAT)));
  try {
    const run = start(script, 'test/shelf_test.dart');
    await new Promise((done) => run.child.stdout.on('data', () => run.printed().includes('Waiting:') && done()));
    run.child.kill('SIGTERM');
    await run.ended;
  } finally {
    await Promise.all(taken.map((handle) => handle.close()));
  }
  const [kept] = await keptRuns();
  assert.equal(kept.outcome, 'stopped');
  assert.equal(kept.isWholeSuite, false);
  assert.ok(kept.waitedMs >= 0 && kept.startedAt === kept.endedAt);
});
