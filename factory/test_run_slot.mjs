// Lets only so many test runs work at once across every session. A slot is a
// file held with macOS's O_EXLOCK, which the kernel releases with the process,
// so a killed run never leaves one taken.
import { constants } from 'node:fs';
import { mkdir, open } from 'node:fs/promises';
import { join } from 'node:path';
import { factoryFolder, limits } from './factory_hold.mjs';

// Node does not name O_EXLOCK.
const exclusiveWithoutWaiting = constants.O_RDWR | constants.O_CREAT | constants.O_NONBLOCK | 0x20;

/** Resolves to the held slot's handle, once one is free. */
export async function takeTestRunSlot({ folder = factoryFolder, slots = limits.testRunsAtOnce, retryMs = 2000, log = console.log } = {}) {
  await mkdir(folder, { recursive: true });
  for (let attempt = 0; ; attempt += 1) {
    for (let slot = 1; slot <= slots; slot += 1) {
      try {
        return await open(join(folder, `test-run-slot-${slot}`), exclusiveWithoutWaiting);
      } catch (error) {
        if (error.code !== 'EAGAIN') throw error;
      }
    }
    if (attempt === 0) log(`Waiting: ${slots} test runs are already under way.`);
    await new Promise((done) => setTimeout(done, retryMs));
  }
}
