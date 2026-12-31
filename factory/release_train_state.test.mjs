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
  const timing = (step, seconds) => JSON.stringify({ step, seconds });
  await writeFile(join(copies, '.release_train', 'timings.jsonl'),
    [timing('train of 1', 60), timing('stack', 1), timing('train of 2', 200), timing('train of 1', 100), ''].join('\n'));

  const state = await releaseTrainState(activeRoot);

  assert.deepEqual(state.riders, [{ feedbackIds: ['aaaa1111', 'bbbb2222'], queuedAt: '2026-01-02T10:00:00.000Z', isOnTrain: false }]);
  assert.equal(state.startedAt, null);
  assert.equal(state.usualSeconds, 100);
});

test('a Mac that has never run a train has an empty one', async (context) => {
  const activeRoot = await mkdtemp(join(tmpdir(), 'release-train-state-'));
  context.after(() => rm(activeRoot, { recursive: true, force: true }));

  assert.deepEqual(await releaseTrainState(activeRoot), { startedAt: null, riders: [], usualSeconds: null });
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
