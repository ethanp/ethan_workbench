// Lets only so many test runs work at once across every session. A slot is a
// file held with macOS's O_EXLOCK, which the kernel releases with the process,
// so a killed run never leaves one taken.
//
// The release train goes first, as every waiting ship is behind it: its runs
// never wait, and while one is under way sessions have one slot fewer.
import { constants } from 'node:fs';
import { mkdir, open } from 'node:fs/promises';
import { join } from 'node:path';
import { factoryFolder, limits } from './factory_hold.mjs';

// Node does not name O_EXLOCK.
const exclusiveWithoutWaiting = constants.O_RDWR | constants.O_CREAT | constants.O_NONBLOCK | 0x20;
// Nor O_SHLOCK: the train's runs share this one, and waiting for it only
// outlasts a session looking whether it is held.
const shared = constants.O_RDWR | constants.O_CREAT | 0x10;

/** The lock on the file in `path`, or null when another process holds it. */
async function lockedUnlessHeld(path) {
  try {
    return await open(path, exclusiveWithoutWaiting);
  } catch (error) {
    if (error.code !== 'EAGAIN') throw error;
    return null;
  }
}

/** Resolves to the held slot's handle, once one is free; at once for the train. */
export async function takeTestRunSlot({
  folder = factoryFolder, slots = limits.testRunsAtOnce, retryMs = 2000, log = console.log,
  isForTrain = process.env.RELEASE_TRAIN_TEST_RUN === '1',
} = {}) {
  await mkdir(folder, { recursive: true });
  const trainRuns = join(folder, 'test-run-train');
  if (isForTrain) return open(trainRuns, shared);
  for (let attempt = 0; ; attempt += 1) {
    const probe = await lockedUnlessHeld(trainRuns);
    await probe?.close();
    const usable = probe ? slots : slots - 1;
    for (let slot = 1; slot <= usable; slot += 1) {
      const handle = await lockedUnlessHeld(join(folder, `test-run-slot-${slot}`));
      if (handle) return handle;
    }
    if (attempt === 0) log(probe ? `Waiting: ${slots} test runs are already under way.` : 'Waiting: the release train is testing.');
    await new Promise((done) => setTimeout(done, retryMs));
  }
}
