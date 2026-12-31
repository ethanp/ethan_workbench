// Which processes a test run owns, and ending them. The runner holds its marker
// file locked for as long as it lives, and names that file in the environment of
// what it starts, which every process below inherits. A process that names a
// marker nobody holds has therefore been left behind. Having no parent says
// nothing: the Workbench daemon is itself a `flutter test` without one.
import { spawnSync } from 'node:child_process';
import { constants } from 'node:fs';
import { rm } from 'node:fs/promises';
import { openLocked } from '../factory/file_lock.mjs';

const markerVariable = 'WORKBENCH_TEST_RUN';
const namedMarker = new RegExp(`(?:^| )${markerVariable}=(.*?/running/\\d+)(?= |$)`);
const timeToStop = 3000;

function listProcesses(args) {
  const listing = spawnSync('/bin/ps', ['-A', '-ww', ...args], { encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
  if (listing.status !== 0) throw new Error(`ps failed: ${listing.error?.message ?? listing.stderr}`);
  return listing.stdout.split('\n').flatMap((line) => {
    const fields = line.match(/^\s*(\d+)\s+(.*)$/);
    return fields && Number(fields[1]) !== listing.pid ? [{ id: Number(fields[1]), rest: fields[2] }] : [];
  });
}

/** The marker each process of a test run names, by process id. */
function markersNamed() {
  const commands = new Map(listProcesses(['-o', 'pid=,command=']).map(({ id, rest }) => [id, rest]));
  const markers = new Map();
  // -E puts the environment after the command. Looking only there keeps an
  // argument that mentions the variable, such as a search for it, from counting.
  for (const { id, rest } of listProcesses(['-E', '-o', 'pid=,command='])) {
    const command = commands.get(id);
    if (command === undefined || !rest.startsWith(command)) continue;
    const marker = rest.slice(command.length).match(namedMarker)?.[1];
    if (marker) markers.set(id, marker);
  }
  return markers;
}

/** [roots] and every process below them. */
function withDescendants(roots) {
  const parents = listProcesses(['-o', 'pid=,ppid=']).map(({ id, rest }) => ({ id, parent: Number(rest) }));
  const family = new Set(roots);
  for (const member of family) {
    for (const { id, parent } of parents) if (parent === member) family.add(id);
  }
  family.delete(process.pid);
  return [...family];
}

function signal(processIds, name) {
  for (const processId of processIds) {
    try {
      process.kill(processId, name);
    } catch (error) {
      // It had already exited.
      if (error.code !== 'ESRCH') throw error;
    }
  }
}

const isRunning = (processId) => {
  try {
    return process.kill(processId, 0);
  } catch {
    return false;
  }
};

/** Asks them to stop, and kills those still running after [timeToStop]. */
async function end(processIds) {
  signal(processIds, 'SIGTERM');
  const deadline = Date.now() + timeToStop;
  while (processIds.some(isRunning) && Date.now() < deadline) {
    await new Promise((done) => setTimeout(done, 50));
  }
  // Listed again for what was started meanwhile.
  signal(withDescendants(processIds.filter(isRunning)), 'SIGKILL');
}

async function isHeld(marker) {
  try {
    const handle = await openLocked(marker, constants.O_RDWR);
    await handle?.close();
    return handle === null;
  } catch (error) {
    if (error.code === 'ENOENT') return false;
    throw error;
  }
}

/** Ends what runs whose runner is gone have left; returns how many processes. */
export async function endAbandonedTestRuns() {
  // Listed before the markers are tried: a runner locks its marker before it starts anything.
  const markers = markersNamed();
  const abandoned = new Set();
  for (const marker of new Set(markers.values())) {
    if (!await isHeld(marker)) abandoned.add(marker);
  }
  const left = [...markers].filter(([, marker]) => abandoned.has(marker)).map(([processId]) => processId);
  if (left.length === 0) return 0;
  const processIds = withDescendants(left);
  await end(processIds);
  for (const marker of abandoned) await rm(marker, { force: true });
  return processIds.length;
}

/**
 * Takes [marker] for the run this process is about to start. Spawn the run with
 * `environment`; `end` stops everything it started and removes the marker.
 */
export async function holdTestRun(marker) {
  let handle;
  // Another run may be trying the lock of a marker an earlier process left here.
  while (!(handle = await openLocked(marker, constants.O_RDWR | constants.O_CREAT))) {
    await new Promise((done) => setTimeout(done, 10));
  }
  let ending;
  return {
    environment: { ...process.env, [markerVariable]: marker },
    end: () => ending ??= (async () => {
      const named = [...markersNamed()].filter(([, namedByProcess]) => namedByProcess === marker);
      // The system's own tools hide their environment, so those are found as descendants.
      const processIds = withDescendants([process.pid, ...named.map(([processId]) => processId)]);
      await end(processIds);
      await rm(marker, { force: true });
      await handle.close();
    })(),
  };
}
