// What the release train holds now and how long it should take, read from the
// files `release_train.mjs` keeps in `.feedback_copies/.release_train`.
import { readFile, readdir, readlink } from 'node:fs/promises';
import { join } from 'node:path';
import { packagesAtOnce, runningTrain } from '../feedback_service/mac/feedback_copies/release_train.mjs';
import { TrainProgressFolder } from '../feedback_service/mac/feedback_copies/train_progress.mjs';
import { readTestTimes, trainProgress } from './release_train_progress.mjs';

/** Trains that the usual time of any train is the median of. */
const trainsSampled = 20;

/**
 * Passed runs of a check that its usual time is the average of. Few, and
 * averaged, since that came closest when replayed on recorded trains: what a
 * check takes follows how busy the Mac is lately.
 */
const runsSampled = 5;

/** Steps of a train that are not checks of the code on it. */
const stackStep = 'stack';
const landStep = 'land and queue deploys';

const median = (seconds) => {
  if (seconds.length === 0) return null;
  const sorted = [...seconds].sort((left, right) => left - right);
  return (sorted[(sorted.length - 1) >> 1] + sorted[sorted.length >> 1]) / 2;
};

/**
 * What `timings.jsonl` says about how long trains take. A train's line follows
 * the lines of its steps.
 */
class TrainTimings {
  /** Seconds of each train that ran checks and landed, oldest first. */
  #landed = [];

  /** By a check's label, its passed runs as `{ seconds, load }`, oldest first. */
  #passedRuns = new Map();

  #stackSeconds = [];
  #landSeconds = [];

  constructor(jsonl) {
    let steps = [];
    for (const entry of jsonl.split('\n').filter(Boolean).map((line) => JSON.parse(line))) {
      if (!entry.step.startsWith('train of ')) {
        steps.push(entry);
        continue;
      }
      // A killed train leaves steps and no line of its own.
      const own = steps.filter(({ at }) => at >= entry.at);
      steps = [];
      const isCheck = ({ step }) => step !== stackStep && step !== landStep;
      if (own.some(isCheck) && own.some(({ step, passed }) => step === landStep && passed !== false)) {
        this.#landed.push(entry.seconds);
      }
      for (const { step, seconds, load, passed } of own) {
        if (step === stackStep) this.#stackSeconds.push(seconds);
        else if (step === landStep) this.#landSeconds.push(seconds);
        // A rerun of a few files names them after a colon and says nothing of the whole.
        else if (passed && !step.includes(': ')) this.#passedRuns.set(step, [...this.#passedRuns.get(step) ?? [], { seconds, load }]);
      }
    }
  }

  get usualSeconds() {
    const usual = median(this.#landed.slice(-trainsSampled));
    return usual === null ? null : Math.round(usual);
  }

  passedRunsOf(label) {
    return this.#passedRuns.get(label) ?? [];
  }

  /**
   * A whole train running `checks`. Null when the checks are unknown or one is
   * of a sort never run.
   */
  secondsFor(checks) {
    if (!checks) return null;
    const lengths = new Map(checks.map((check) => [check.label, this.#usualCheck(check)]));
    if ([...lengths.values()].includes(null)) return null;
    return Math.round((median(this.#stackSeconds) ?? 0) + this.secondsAlong(checks, lengths));
  }

  /**
   * `checks` of the `lengths` given by label, laid out as the train runs them:
   * each package's one after another, `packagesAtOnce` packages side by side,
   * then the builds, then landing.
   */
  secondsAlong(checks, lengths) {
    const isBuild = ({ kind }) => kind.startsWith('build-');
    const lanes = Array(packagesAtOnce).fill(0);
    for (const ofPackage of Map.groupBy(checks.filter((check) => !isBuild(check)), ({ folder }) => folder).values()) {
      const free = lanes.indexOf(Math.min(...lanes));
      for (const { label } of ofPackage) lanes[free] += lengths.get(label);
    }
    const builds = checks.filter(isBuild).reduce((total, { label }) => total + lengths.get(label), 0);
    return Math.max(...lanes) + builds + (median(this.#landSeconds) ?? 0);
  }

  /** For a check never passed before, such as a new package's: the usual one of its sort. */
  #usualCheck({ label }) {
    const own = this.#passedRuns.get(label);
    if (own) {
      const recent = own.slice(-runsSampled);
      return recent.reduce((total, { seconds }) => total + seconds, 0) / recent.length;
    }
    const sort = label.slice(0, label.indexOf(' in ') + 4);
    return median([...this.#passedRuns].filter(([other]) => other.startsWith(sort))
      .flatMap(([, runs]) => runs.slice(-runsSampled).map(({ seconds }) => seconds)));
  }
}

const orNothing = (reading, nothing) => reading.catch((error) => {
  if (error.code !== 'ENOENT') throw error;
  return nothing;
});

/** The start of each feedback id that works in the copy: it may hold several. */
export async function feedbackIdsIn(copiesFolder, copyName) {
  const links = await Promise.all((await orNothing(readdir(copiesFolder, { withFileTypes: true }), []))
    .filter((entry) => entry.isSymbolicLink())
    .map(async ({ name }) => [name, await readlink(join(copiesFolder, name))]));
  return links.filter(([, target]) => target === copyName).flatMap(([name]) => name.split('_'));
}

/**
 * `{ startedAt, riders: [{ feedbackIds, queuedAt, isOnTrain }], usualSeconds,
 * runningUsualSeconds, nextUsualSeconds, progress }`, riders first come first.
 * `progress` is `trainProgress` of the train under way, or null.
 * `startedAt` is of the train under way, or null. `usualSeconds` is of any train
 * that ran checks and landed. The other two follow what the running train and
 * the one after it check, and are null without such a train or without knowing.
 */
export async function releaseTrainState(activeRoot) {
  const copiesFolder = join(activeRoot, '.feedback_copies');
  const trainFolder = join(copiesFolder, '.release_train');
  const train = await runningTrain(activeRoot);
  const queued = await orNothing(readdir(join(trainFolder, 'queue')), []);
  const riders = await Promise.all(queued.map(async (file) => {
    // A train takes its riders off the queue as it goes.
    const rider = JSON.parse(await orNothing(readFile(join(trainFolder, 'queue', file), 'utf8'), 'null'));
    return rider && {
      feedbackIds: await feedbackIdsIn(copiesFolder, rider.name),
      queuedAt: rider.queuedAt,
      isOnTrain: train?.carries(rider) ?? false,
      checks: rider.checks,
    };
  }));
  const timings = new TrainTimings(await orNothing(readFile(join(trainFolder, 'timings.jsonl'), 'utf8'), ''));
  const waiting = riders.filter((rider) => rider && !rider.isOnTrain);
  // The next train takes all that waits, and runs a check two of them share once.
  const nextChecks = waiting.length > 0 && waiting.every((rider) => rider.checks)
    ? [...new Map(waiting.flatMap((rider) => rider.checks).map((check) => [check.label, check])).values()]
    : null;
  return {
    startedAt: train?.startedAt ?? null,
    riders: riders.filter(Boolean)
      .map(({ feedbackIds, queuedAt, isOnTrain }) => ({ feedbackIds, queuedAt, isOnTrain }))
      .sort((left, right) => left.queuedAt.localeCompare(right.queuedAt)),
    usualSeconds: timings.usualSeconds,
    runningUsualSeconds: timings.secondsFor(train?.checks),
    nextUsualSeconds: timings.secondsFor(nextChecks),
    // A train started before its checks were recorded has no lanes to draw.
    progress: train?.checks
      ? await trainProgress(train.checks, { timings, progress: new TrainProgressFolder(trainFolder), times: await readTestTimes() })
      : null,
  };
}
