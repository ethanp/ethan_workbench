// How far the running release train is, test by test, and how long what is left
// should take, as ranges from past runs.
//
// A range is the 10th to the 90th percentile of past runs at a load like now's:
// of a file, or a whole check, the `samplesAtLoad` runs whose load was nearest.
// Under `fewestRuns` of them there is no range. What is left of a train takes
// every file at its 10th percentile for the low end and at its 90th for the
// high one, as a busy Mac slows them all together.
import { readdir, readFile } from 'node:fs/promises';
import { loadavg } from 'node:os';
import { basename, join } from 'node:path';
import { testTimesFolder } from '../feedback_service/mac/feedback_copies/train_progress.mjs';

export const samplesAtLoad = 20;
export const fewestRuns = 5;

/** The test times kept, by `<project> <file>`, as `{ seconds, load }`. */
export async function readTestTimes(folder = testTimesFolder()) {
  const times = new Map();
  for (const inside of [folder, join(folder, 'node')]) {
    const names = (await readdir(inside).catch(() => [])).filter((name) => name.endsWith('.json'));
    const runs = await Promise.all(names.map((name) => readFile(join(inside, name), 'utf8')
      .then(JSON.parse)
      // Forgotten or half written while being read.
      .catch(() => null)));
    for (const { project, load, files } of runs.filter(Boolean)) {
      for (const { file, ms } of files) {
        const key = `${project} ${file}`;
        if (!times.has(key)) times.set(key, []);
        times.get(key).push({ seconds: ms / 1000, load });
      }
    }
  }
  return times;
}

function percentile(sorted, share) {
  const place = (sorted.length - 1) * share;
  const below = Math.floor(place);
  return sorted[below] + (sorted[Math.ceil(place)] - sorted[below]) * (place - below);
}

/** `{ low, high }` seconds, or null with too few runs. Runs with no load noted count as at any. */
export function rangeAtLoad(samples, load) {
  if (samples.length < fewestRuns) return null;
  const nearest = [...samples]
    .sort((left, right) => Math.abs((left.load ?? load) - load) - Math.abs((right.load ?? load) - load))
    .slice(0, samplesAtLoad)
    .map(({ seconds }) => seconds)
    .sort((left, right) => left - right);
  return { low: percentile(nearest, 0.1), high: percentile(nearest, 0.9) };
}

const rounded = (range) => range && { low: Math.round(range.low * 10) / 10, high: Math.round(range.high * 10) / 10 };

/** What a check without test files is called as its one test. */
const commandName = ({ kind }) => (kind === 'analyze' ? 'flutter analyze' : `flutter build ${kind.slice('build-'.length)}`);

/**
 * How long a check of test files still takes at one end of the ranges: the
 * share its unfinished files are of all its files, of what the whole check took
 * before, but no more than that less the time gone, and never less than its
 * longest unfinished file.
 */
function checkSecondsLeft(tests, { whole, elapsed, end }) {
  const known = tests.filter((test) => test.range);
  const usual = known.map((test) => test.range[end]).sort((left, right) => left - right);
  const standIn = usual.length === 0 ? 1 : percentile(usual, 0.5);
  let total = 0;
  let left = 0;
  let longest = 0;
  for (const test of tests) {
    const seconds = test.range?.[end] ?? standIn;
    total += seconds;
    if (test.state === 'passed' || test.state === 'failed') continue;
    const remaining = test.state === 'running' ? Math.max(0, seconds - test.elapsed) : seconds;
    left += remaining;
    if (test.range) longest = Math.max(longest, remaining);
  }
  if (left === 0) return 0;
  return Math.max(longest, Math.min(whole * left / total, Math.max(0, whole - elapsed)));
}

/**
 * One check of the running train. `timings` gives the past runs of a whole
 * check, `progress` how far this one is, `times` the past runs of test files.
 */
async function step(check, { timings, progress, times, load, now }) {
  const { run, tests: noted } = await progress.read(check);
  const state = run === null ? 'waiting' : run.endedAt === undefined ? 'running' : run.passed ? 'passed' : 'failed';
  const isOver = state === 'passed' || state === 'failed';
  const elapsed = run === null ? 0 : ((run.endedAt ?? now) - run.startedAt) / 1000;
  const whole = rangeAtLoad(timings.passedRunsOf(check.label), load);
  // The timing script names a project by its folder, the train node's by path.
  const project = check.kind === 'node' ? check.folder : basename(check.folder);
  const files = check.files ?? [];

  const tests = files.length === 0
    ? [{
      name: commandName(check),
      state: state === 'waiting' ? 'waiting' : state,
      startedAt: run?.startedAt,
      seconds: isOver ? elapsed : undefined,
      elapsed,
      runs: timings.passedRunsOf(check.label).length,
      range: whole,
    }]
    : files.map((file) => {
      const test = noted.get(file);
      const samples = times.get(`${project} ${file}`) ?? [];
      // A file a passed check never named ran all the same.
      const testState = state === 'passed' ? 'passed' : test?.state ?? 'waiting';
      return {
        name: file,
        state: testState,
        startedAt: test?.startedAt,
        seconds: test?.ms === undefined ? undefined : test.ms / 1000,
        elapsed: test?.startedAt === undefined ? 0 : Math.max(0, (now - test.startedAt) / 1000),
        runs: samples.length,
        range: rangeAtLoad(samples, load),
      };
    });

  let left = null;
  if (isOver) {
    left = { low: 0, high: 0 };
  } else if (whole !== null) {
    left = files.length === 0
      ? { low: Math.max(0, whole.low - elapsed), high: Math.max(0, whole.high - elapsed) }
      : {
        low: checkSecondsLeft(tests, { whole: whole.low, elapsed, end: 'low' }),
        high: checkSecondsLeft(tests, { whole: whole.high, elapsed, end: 'high' }),
      };
  }
  return {
    kind: check.kind,
    folder: check.folder,
    label: check.label,
    state,
    left: rounded(left),
    tests: tests.map(({ elapsed: _, range, startedAt, ...test }) => ({
      ...test,
      startedAt: startedAt === undefined ? undefined : new Date(startedAt).toISOString(),
      range: rounded(range),
    })),
  };
}

/**
 * `{ steps, left }` of a train running `checks`. `left` is null while some
 * check has too little history to say.
 */
export async function trainProgress(checks, { timings, progress, times, load = loadavg()[0], now = Date.now() }) {
  const steps = await Promise.all(checks.map((check) => step(check, { timings, progress, times, load, now })));
  const isKnown = steps.every(({ left }) => left !== null);
  const leftOf = (end) => new Map(steps.map(({ label, left }) => [label, left[end]]));
  // Those begun hold their places, so they are laid out first.
  const begunFirst = [...checks].sort((left, right) => {
    const isWaiting = (check) => Number(steps[checks.indexOf(check)].state === 'waiting');
    return isWaiting(left) - isWaiting(right);
  });
  const along = (end) => Math.round(timings.secondsAlong(begunFirst, leftOf(end)));
  return { steps, left: isKnown ? { low: along('low'), high: along('high') } : null };
}
