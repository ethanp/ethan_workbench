import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdir, mkdtemp, rm, symlink, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { releaseTrainState } from './release_train_state.mjs';

test('each queued rider names every item of its copy, and the usual time is the median train', async (context) => {
  const activeRoot = await mkdtemp(join(tmpdir(), 'release-train-state-'));
  context.after(() => rm(activeRoot, { recursive: true, force: true }));
  const copies = join(activeRoot, '.feedback_copies');
  await mkdir(join(copies, '.release_train', 'queue'), { recursive: true });
  await mkdir(join(copies, 'copy_aaaa1111'));
  await symlink('copy_aaaa1111', join(copies, 'aaaa1111'));
  await symlink('copy_aaaa1111', join(copies, 'bbbb2222'));
  await writeFile(join(copies, '.release_train', 'queue', 'copy_aaaa1111.json'),
    JSON.stringify({ name: 'copy_aaaa1111', queuedAt: '2026-01-02T10:00:00.000Z' }));
  await writeFile(join(copies, '.release_train', 'timings.jsonl'), timingsOf([
    train(0, 60, ['flutter analyze in app']),
    // Stacked only, then checked and sent back: neither landed.
    [{ step: 'stack', seconds: 1 }, { step: 'train of 1', seconds: 2 }],
    [{ step: 'flutter test in app', seconds: 5, passed: false }, { step: 'train of 1', seconds: 6 }],
    // Landed with nothing to check.
    [{ step: 'land and queue deploys', seconds: 3, passed: true }, { step: 'train of 1', seconds: 4 }],
    train(1, 200, ['flutter analyze in app']),
    train(2, 100, ['flutter analyze in app']),
  ]));

  const state = await releaseTrainState(activeRoot);

  assert.deepEqual(state.riders, [{ feedbackIds: ['aaaa1111', 'bbbb2222'], queuedAt: '2026-01-02T10:00:00.000Z', isOnTrain: false }]);
  assert.equal(state.startedAt, null);
  assert.equal(state.usualSeconds, 100);
});

const timingsOf = (trains) => trains.flat().map((entry) => `${JSON.stringify({ at: '2026-01-01', ...entry })}\n`).join('');

/** The lines of a train that ran `checks`, each taking `checkSeconds`, and landed. */
const train = (day, seconds, checks, checkSeconds = 10) => [
  { step: 'stack', seconds: 2 },
  ...checks.map((step) => ({ step, seconds: checkSeconds, passed: true })),
  { step: 'land and queue deploys', seconds: 8, passed: true },
  { step: `train of 1`, seconds },
].map((entry) => ({ at: `2026-01-0${day + 1}`, ...entry }));

test('the running and the next train are timed by what each checks, two packages at a time and builds last', async (context) => {
  const activeRoot = await mkdtemp(join(tmpdir(), 'release-train-state-'));
  context.after(() => rm(activeRoot, { recursive: true, force: true }));
  const folder = join(activeRoot, '.feedback_copies', '.release_train');
  await mkdir(join(folder, 'queue'), { recursive: true });
  const check = (kind, packageFolder, label) => ({ kind, folder: packageFolder, label: `${label} in ${packageFolder}` });
  const analyzeApp = check('analyze', 'app', 'flutter analyze');
  const testApp = check('test', 'app', 'flutter test');
  const analyzeShared = check('analyze', 'shared', 'flutter analyze');
  const smokeOther = check('smoke', 'other', 'smoke test');
  const buildApp = check('build-macos', 'app', 'flutter build macos');
  await writeFile(join(folder, 'timings.jsonl'), timingsOf([
    train(0, 500, [analyzeApp.label], 30),
    train(1, 500, [testApp.label], 300),
    train(2, 500, [analyzeShared.label], 100),
    train(3, 500, ['smoke test in third'], 50),
    train(4, 500, [buildApp.label], 200),
    // A rerun of one file says nothing of the whole check.
    train(5, 500, [`${testApp.label}: a_test.dart`], 1),
  ]));
  const queuedAt = '2026-01-02T10:00:00.000Z';
  const queue = (name, checks) => writeFile(join(folder, 'queue', `${name}.json`), JSON.stringify({ name, queuedAt, checks }));
  await queue('copy_aaaa1111', [analyzeApp]);
  await queue('copy_cccc3333', [analyzeShared]);
  await queue('copy_eeee5555', [analyzeShared, smokeOther]);
  await writeFile(join(folder, 'running.json'), JSON.stringify({
    pid: process.pid, startedAt: queuedAt, riders: [`copy_aaaa1111 ${queuedAt}`],
    checks: [analyzeApp, testApp, analyzeShared, smokeOther, buildApp],
  }));

  const state = await releaseTrainState(activeRoot);

  // app takes one lane (330), shared and other (never run, so a usual smoke test) the other (150).
  assert.equal(state.runningUsualSeconds, 2 + 330 + 200 + 8);
  // What two riders both check runs once: shared (100) beside other (50).
  assert.equal(state.nextUsualSeconds, 2 + 100 + 8);
  assert.equal(state.usualSeconds, 500);

  // A rider queued by a train that did not note its checks.
  await queue('copy_cccc3333', undefined);
  assert.equal((await releaseTrainState(activeRoot)).nextUsualSeconds, null);
});

test('a Mac that has never run a train has an empty one', async (context) => {
  const activeRoot = await mkdtemp(join(tmpdir(), 'release-train-state-'));
  context.after(() => rm(activeRoot, { recursive: true, force: true }));

  assert.deepEqual(await releaseTrainState(activeRoot), {
    startedAt: null, riders: [], usualSeconds: null, runningUsualSeconds: null, nextUsualSeconds: null, progress: null,
  });
});

test('only what the running train carries is on it, and a killed train carries nothing', async (context) => {
  const activeRoot = await mkdtemp(join(tmpdir(), 'release-train-state-'));
  context.after(() => rm(activeRoot, { recursive: true, force: true }));
  const train = join(activeRoot, '.feedback_copies', '.release_train');
  await mkdir(join(train, 'queue'), { recursive: true });
  const queuedAt = { copy_aaaa1111: '2026-01-02T10:00:00.000Z', copy_cccc3333: '2026-01-02T10:02:00.000Z' };
  for (const [name, at] of Object.entries(queuedAt)) {
    await writeFile(join(train, 'queue', `${name}.json`), JSON.stringify({ name, queuedAt: at }));
  }
  const running = (pid) => writeFile(join(train, 'running.json'), JSON.stringify({
    pid, startedAt: '2026-01-02T10:01:00.000Z', riders: [`copy_aaaa1111 ${queuedAt.copy_aaaa1111}`],
  }));
  const onTrain = async () => (await releaseTrainState(activeRoot)).riders.map((rider) => rider.isOnTrain);

  await running(process.pid);
  assert.deepEqual(await onTrain(), [true, false]);
  assert.equal((await releaseTrainState(activeRoot)).startedAt, '2026-01-02T10:01:00.000Z');

  await running(spawnSync(process.execPath, ['-e', '']).pid);
  assert.deepEqual(await onTrain(), [false, false]);
});
