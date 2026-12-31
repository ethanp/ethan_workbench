// Lets only so many test runs work at once across every session. A slot is a
// locked file, so a killed run never leaves one taken.
//
// The release train goes first, as every waiting ship is behind it: its runs
// never wait, and while one is under way sessions have one slot fewer.
//
// Each session's run also says in `test-runs/` whether it holds a slot or waits
// for one, which is what the Factory shows under Testing.
import { constants } from 'node:fs';
import { randomUUID } from 'node:crypto';
import { mkdir, open, readdir, readFile, readlink, rename, rm, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { factoryFolder, limits } from './factory_hold.mjs';
import { openLocked } from './file_lock.mjs';

// Node does not name O_SHLOCK. The train's runs share this one, and waiting for
// it only outlasts a session looking whether it is held.
const shared = constants.O_RDWR | constants.O_CREAT | 0x10;

/** Resolves once a slot is free, at once for the train. `close` gives it back. */
export async function takeTestRunSlot({
  folder = factoryFolder, slots = limits.testRunsAtOnce, retryMs = 2000, log = console.log,
  isForTrain = process.env.RELEASE_TRAIN_TEST_RUN === '1', runFolder = process.cwd(),
} = {}) {
  await mkdir(folder, { recursive: true });
  const trainRuns = join(folder, 'test-run-train');
  if (isForTrain) return open(trainRuns, shared);
  const record = join(folder, 'test-runs', `${process.pid}-${randomUUID()}.json`);
  const copy = /\.feedback_copies\/(copy_[^/]+)/.exec(runFolder)?.[1] ?? null;
  const say = async (isWaiting) => {
    await mkdir(join(folder, 'test-runs'), { recursive: true });
    await writeFile(`${record}.new`, JSON.stringify({ pid: process.pid, copy, isWaiting }));
    await rename(`${record}.new`, record);
  };
  for (let attempt = 0; ; attempt += 1) {
    const probe = await openLocked(trainRuns, constants.O_RDWR | constants.O_CREAT);
    await probe?.close();
    const usable = probe ? slots : slots - 1;
    for (let slot = 1; slot <= usable; slot += 1) {
      const handle = await openLocked(join(folder, `test-run-slot-${slot}`), constants.O_RDWR | constants.O_CREAT);
      if (!handle) continue;
      await say(false);
      return {
        close: async () => {
          await rm(record, { force: true });
          await handle.close();
        },
      };
    }
    if (attempt === 0) {
      log(probe ? `Waiting: ${slots} test runs are already under way.` : 'Waiting: the release train is testing.');
      await say(true);
    }
    await new Promise((done) => setTimeout(done, retryMs));
  }
}

/** The start of each feedback id that works in the copy: it may hold several. */
export async function feedbackIdsIn(copiesFolder, copyName) {
  const entries = await readdir(copiesFolder, { withFileTypes: true }).catch((error) => {
    if (error.code !== 'ENOENT') throw error;
    return [];
  });
  const links = await Promise.all(entries.filter((entry) => entry.isSymbolicLink())
    .map(async ({ name }) => [name, await readlink(join(copiesFolder, name))]));
  return links.filter(([, target]) => target === copyName).flatMap(([name]) => name.split('_'));
}

function isAlive(pid) {
  try {
    process.kill(pid, 0);
    return true;
  } catch (error) {
    return error.code === 'EPERM';
  }
}

/**
 * `[{ feedbackIds, isWaiting }]` for the sessions' test runs; `feedbackIds` is
 * empty for a session with no copy. Forgets what a killed run left behind.
 */
export async function testRunsUnderWay(activeRoot, folder = factoryFolder) {
  const records = join(folder, 'test-runs');
  const names = await readdir(records).catch((error) => {
    if (error.code !== 'ENOENT') throw error;
    return [];
  });
  const runs = await Promise.all(names.filter((name) => name.endsWith('.json')).map(async (name) => {
    // A run may end between the listing and the read.
    const text = await readFile(join(records, name), 'utf8').catch((error) => {
      if (error.code !== 'ENOENT') throw error;
    });
    if (text === undefined) return null;
    const { pid, copy, isWaiting } = JSON.parse(text);
    if (!isAlive(pid)) {
      await rm(join(records, name), { force: true });
      return null;
    }
    const feedbackIds = copy ? await feedbackIdsIn(join(activeRoot, '.feedback_copies'), copy) : [];
    return { feedbackIds, isWaiting };
  }));
  return runs.filter(Boolean);
}
