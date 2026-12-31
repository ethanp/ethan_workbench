// The processor's load over the past 3 hours, for the Factory's utilization
// chart. The daemon records it once a minute; time the Mac sleeps has none.
import { mkdir, readFile, rename, writeFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { factoryFolder } from './factory_hold.mjs';

export const loadHistoryFile = join(factoryFolder, 'load-history.json');

const historyMs = 3 * 60 * 60_000;

/** `{ at, load }` readings of the 3 hours up to `now`, oldest first. */
export async function readLoadHistory(now, file = loadHistoryFile) {
  let recorded;
  try {
    recorded = JSON.parse(await readFile(file, 'utf8'));
  } catch (error) {
    if (error.code === 'ENOENT') return [];
    throw error;
  }
  return recorded.filter(({ at }) => now - at <= historyMs && at <= now);
}

/** Appends a reading and drops the ones older than 3 hours. */
export async function recordLoad(load, now, file = loadHistoryFile) {
  const readings = [...(await readLoadHistory(now, file)), { at: now, load }];
  await mkdir(dirname(file), { recursive: true });
  // Renamed into place, so a status read never sees half a file.
  await writeFile(`${file}.writing`, JSON.stringify(readings));
  await rename(`${file}.writing`, file);
}
