// Why the software factory is starting nothing new, and the limits it keeps to.
// Read by everything that starts work: the feedback sessions, timed test runs
// and, through `scripts/factory hold`, the deploy queue.
import { existsSync } from 'node:fs';
import { statfs } from 'node:fs/promises';
import { homedir } from 'node:os';
import { join } from 'node:path';

export const limits = {
  workingFeedbackSessions: 4,
  testRunsAtOnce: 2,
  freeDiskGB: 20,
};

export const factoryFolder = join(homedir(), '.workbench-factory');
export const pauseFile = join(factoryFolder, 'paused');

export const freeDiskGB = async () => {
  const volume = await statfs(homedir());
  return (volume.bavail * volume.bsize) / 1024 ** 3;
};

/** The reason no new work may start, or null. */
export async function reasonToHold({ isPaused = existsSync(pauseFile), freeGB } = {}) {
  if (isPaused) return 'The factory is paused. Resume it with scripts/factory resume.';
  const free = freeGB ?? await freeDiskGB();
  if (free < limits.freeDiskGB) return `Only ${Math.floor(free)} GB of disk is free; new work waits for ${limits.freeDiskGB} GB.`;
  return null;
}
