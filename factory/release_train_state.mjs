// What the release train holds now and how long one usually takes, read from the
// files `release_train.mjs` keeps in `.feedback_copies/.release_train`.
import { readFile, readdir, readlink } from 'node:fs/promises';
import { join } from 'node:path';

/** Trains that the usual time is the median of. */
const trainsSampled = 20;

const orNothing = (reading, nothing) => reading.catch((error) => {
  if (error.code !== 'ENOENT') throw error;
  return nothing;
});

/** The start of each feedback id that works in the copy: it may hold several. */
async function feedbackIdsIn(copiesFolder, copyName) {
  const links = await Promise.all((await readdir(copiesFolder, { withFileTypes: true }))
    .filter((entry) => entry.isSymbolicLink())
    .map(async ({ name }) => [name, await readlink(join(copiesFolder, name))]));
  return links.filter(([, target]) => target === copyName).flatMap(([name]) => name.split('_'));
}

/** `{ riders: [{ feedbackIds, queuedAt }], usualSeconds }`, riders first come first. */
export async function releaseTrainState(activeRoot) {
  const copiesFolder = join(activeRoot, '.feedback_copies');
  const trainFolder = join(copiesFolder, '.release_train');
  const queued = await orNothing(readdir(join(trainFolder, 'queue')), []);
  const riders = await Promise.all(queued.map(async (file) => {
    // A train takes its riders off the queue as it goes.
    const rider = JSON.parse(await orNothing(readFile(join(trainFolder, 'queue', file), 'utf8'), 'null'));
    return rider && { feedbackIds: await feedbackIdsIn(copiesFolder, rider.name), queuedAt: rider.queuedAt };
  }));
  const seconds = (await orNothing(readFile(join(trainFolder, 'timings.jsonl'), 'utf8'), ''))
    .split('\n')
    .filter((line) => line.includes('"train of '))
    .slice(-trainsSampled)
    .map((line) => JSON.parse(line).seconds)
    .sort((left, right) => left - right);
  return {
    riders: riders.filter(Boolean).sort((left, right) => left.queuedAt.localeCompare(right.queuedAt)),
    usualSeconds: seconds.length > 0 ? Math.round(seconds[Math.floor(seconds.length / 2)]) : null,
  };
}
