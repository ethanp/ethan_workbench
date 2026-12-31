// Ships what feedback sessions committed in their copies, everything waiting in
// one go: stacked on main, checked once as a whole, landed, and deployed once.
//
// There is no service. Each session runs `ship` and waits. Whichever holds the
// train's lock ships all that is queued, and the others find their answer when
// the lock reaches them. What arrives during a run goes on the next one.
//
//   release_train.mjs ship <id> [<app>...]  queues what its copy committed and waits
//                                            until a train has shipped it or sent it back
//   release_train.mjs deploy-deferred        deploys what shared changes left for an idle Mac
//
// A pass is remembered with the committed code it ran on, so that stacking again,
// or a train started again, re-runs only what reads code that changed since.
// Which rider broke a check is found by running just the test files that failed.
//
// A rider goes back only for what has landed or its own checks. It keeps its
// place in the queue while riders ahead of it, which it conflicts with, are
// still on their way, or `Active/` has unfinished edits to its files.
//
// Every failed run of a check is kept (see failed_checks.mjs), and what it said
// goes to whoever it sends back, or ships after it passed on rerun.
//
// A test that fails and then passes on the same code is flaky: feedback is filed
// to get it fixed, and the riders go on (see flaky_tests.mjs).
//
// Nothing lands while a check fails. When main itself fails one, the first rider
// is sent to fix it and the rest wait in the queue until it has. One that no
// train has tried since is tried once first, in case it brings the fix.
import { execFile } from 'node:child_process';
import { constants, existsSync } from 'node:fs';
import { appendFile, mkdir, open, readdir, readFile, rm, writeFile } from 'node:fs/promises';
import { loadavg } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';
import { reasonToHold } from '../../../factory/factory_hold.mjs';
import { FailedChecks } from './failed_checks.mjs';
import { feedbackClient } from '../../feedback_client.mjs';
import { CannotLand, FeedbackCopies, gitIn, stagingId } from './feedback_copy.mjs';
import { FlakyTests, fileThroughFeedbackService } from './flaky_tests.mjs';
import { affectedBy, appPlatforms, runCheckIn, testFilesOf } from './train_checks.mjs';
import { TrainProgressFolder } from './train_progress.mjs';

const run = promisify(execFile);

const readJson = async (path, otherwise) => JSON.parse(await readFile(path, 'utf8').catch(() => JSON.stringify(otherwise)));

/** Waits for the file's lock, which the kernel drops with the process holding it. */
async function lockedFile(path) {
  // Node does not name macOS's O_EXLOCK.
  return open(path, constants.O_RDWR | constants.O_CREAT | 0x20);
}

/** How long a pass stands in for running the check again on the same code. */
const passHoldsMs = 3 * 60 * 60 * 1000;

/** How long riders wait for the one sent to fix main before another is sent. */
const fixMayTakeMs = 60 * 60 * 1000;

const queueFolder = (codeRoot) => join(codeRoot, '.feedback_copies', '.release_train', 'queue');

/** What the Factory needs of a check to say how long a train running it takes. */
const estimatedBy = ({ kind, folder, label }) => ({ kind, folder, label });

/** One time a rider joined the queue: shipping again makes another. */
const queuing = ({ name, queuedAt }) => `${name} ${queuedAt}`;

const runningFile = (codeRoot) => join(codeRoot, '.feedback_copies', '.release_train', 'running.json');

const isAlive = (pid) => {
  try {
    return process.kill(pid, 0);
  } catch (error) {
    return error.code === 'EPERM';
  }
};

/**
 * The train under way, as `{ startedAt, checks, carries(rider) }`, or null.
 * `checks` are those it set out to run, without the ones a recent pass stands
 * for, each with the test `files` it takes. What is queued and not carried waits for the next one. A train that was
 * killed leaves its file behind, so its process must still be there.
 */
export async function runningTrain(codeRoot) {
  const train = await readJson(runningFile(codeRoot), null);
  if (!train || !isAlive(train.pid)) return null;
  return { startedAt: train.startedAt, checks: train.checks, carries: (rider) => train.riders.includes(queuing(rider)) };
}

/** Builds are left to run alone; other checks go two packages at a time. */
export const packagesAtOnce = 2;

/**
 * The first check in the list's order that `passes` turns down, or null. A
 * package's own checks run one after another, and builds after all the rest.
 */
async function firstFailing(checks, passes) {
  const isBuild = ({ kind }) => kind.startsWith('build-');
  const byPackage = [...Map.groupBy(checks.filter((check) => !isBuild(check)), ({ folder }) => folder).values()];
  const failed = [];
  const work = async () => {
    while (failed.length === 0 && byPackage.length > 0) {
      for (const check of byPackage.shift()) {
        if (!await passes(check)) {
          failed.push(check);
          break;
        }
      }
    }
  };
  // All are waited for, so that none still runs while the staging copy is reset.
  const ended = await Promise.allSettled(Array.from({ length: packagesAtOnce }, work));
  const broken = ended.find(({ status }) => status === 'rejected');
  if (broken) throw broken.reason;
  if (failed.length > 0) return failed.sort((left, right) => checks.indexOf(left) - checks.indexOf(right))[0];
  for (const check of checks.filter(isBuild)) {
    if (!await passes(check)) return check;
  }
  return null;
}

/** By their path under the code root. */
const changedFiles = (stacked) =>
  stacked.flatMap(({ ranges }) => ranges.flatMap(({ repo, files }) => files.map((file) => join(repo, file))));

export class ReleaseTrain {
  /**
   * `runCheck(check, folder, { progressFile })` resolves to true when the check
   * passes on the code in `folder`, and otherwise to false or
   * `{ failedFiles, failures, output }`; `check.files` narrows a run to those
   * test files, and `progressFile` is where it says how far its files are. `deploy(app, platform)` puts one app in
   * Workbench's deploy queue. `fileFeedback` is what `FlakyTests` files with.
   */
  constructor(copies, { runCheck, deploy, fileFeedback, holdReason = reasonToHold, log = console.log, retryMs = 15_000 }) {
    Object.assign(this, { copies, runCheck, deploy, holdReason, log, retryMs });
    this.folder = join(copies.root, '.release_train');
    this.failedChecks = new FailedChecks(this.folder);
    this.progress = new TrainProgressFolder(this.folder);
    this.flakyTests = new FlakyTests(this.folder, { fileFeedback, log });
  }

  /**
   * By check, its last failed run: `{ failedFiles, path, report }`. A check and
   * the run of just its failed files are one.
   */
  #lastFailure = new Map();

  /** The copies on the train under way. */
  #aboard = [];

  /** What failed on this train and then passed on rerun. */
  #passedOnRerun = [];

  #queueFile = (name) => join(this.folder, 'queue', `${name}.json`);
  #resultFile = (name) => join(this.folder, 'results', `${name}.json`);

  /**
   * Queues what the copy of `id` has committed and resolves, once a train has
   * taken it, to `{ isShipped, message }`. `apps` are the project ids to deploy
   * at once even if only a shared package changed under them.
   */
  async ship(id, apps = []) {
    const name = await this.copies.copyNameOf(id);
    await this.#join(name, apps);
    let toldWaitingFor;
    while (existsSync(this.#queueFile(name))) {
      const lock = await lockedFile(join(this.folder, 'lock'));
      try {
        if (existsSync(this.#queueFile(name)) && await this.#isRunDue()) await this.#runOnce();
      } finally {
        await lock.close();
      }
      const waitingFor = (await readJson(this.#queueFile(name), null))?.waitingFor;
      if (waitingFor && waitingFor !== toldWaitingFor) this.log(`${name}: ${toldWaitingFor = waitingFor}`);
      if (existsSync(this.#queueFile(name))) await new Promise((done) => setTimeout(done, this.retryMs));
    }
    return readJson(this.#resultFile(name));
  }

  #brokenFile = () => join(this.folder, 'broken_main.json');

  /** What is known of main failing a check, while main has not moved and a fix may still come. */
  async #brokenMain() {
    const broken = await readJson(this.#brokenFile(), null);
    return broken !== null && Date.now() - broken.at < fixMayTakeMs && broken.mains === await this.#mains() ? broken : null;
  }

  /**
   * Whether a train now could get anywhere: some rider is clear of unfinished
   * edits, and, while main is broken, one of those is the fixer or untried.
   */
  async #isRunDue() {
    const clear = [];
    for (const rider of await this.#queued()) {
      // A broken copy is for the train to find and answer.
      const edits = await this.#unfinishedEdits(rider).catch(() => null);
      await this.#noteWait(rider, edits);
      if (!edits) clear.push(rider);
    }
    const broken = await this.#brokenMain();
    if (broken === null) return clear.length > 0;
    return clear.some((rider) => rider.name === broken.fixer || !broken.tried.includes(queuing(rider)));
  }

  /** Records on the queued rider what holds it, or null, keeping its place. */
  async #noteWait({ name, queuedAt }, waitingFor) {
    const rider = await readJson(this.#queueFile(name), null);
    if (rider?.queuedAt !== queuedAt || (rider.waitingFor ?? null) === waitingFor) return;
    await writeFile(this.#queueFile(name), JSON.stringify({ ...rider, waitingFor }));
  }

  async #mains() {
    const heads = await Promise.all((await this.copies.repos()).map((path) => gitIn(join(this.copies.codeRoot, path))('rev-parse', 'HEAD')));
    return heads.join(' ');
  }

  async #join(name, apps) {
    const folder = join(this.copies.root, name);
    const heads = {};
    const changed = [];
    for (const path of await this.copies.repos()) {
      if (!existsSync(join(folder, path, '.git'))) continue;
      const git = gitIn(join(folder, path));
      if (await git('status', '--porcelain')) throw new CannotLand(`Commit these in the copy first: ${join(folder, path)}`);
      const main = await gitIn(join(this.copies.codeRoot, path))('rev-parse', 'HEAD');
      const head = await git('rev-parse', 'HEAD');
      const base = await git('merge-base', head, main);
      if (base !== head) {
        heads[path] = { base, head };
        changed.push(...(await this.#filesBetween(path, base, head)).map((file) => join(path, file)));
      }
    }
    // What a train would check for this rider, by which its time is estimated.
    const { checks } = await affectedBy(folder, changed, apps);
    await mkdir(dirname(this.#queueFile(name)), { recursive: true });
    await rm(this.#resultFile(name), { force: true });
    await writeFile(this.#queueFile(name), JSON.stringify({
      name, apps, heads, checks: checks.map(estimatedBy), queuedAt: new Date().toISOString(),
    }));
  }

  async #queued() {
    const folder = dirname(this.#queueFile('any'));
    const entries = await Promise.all((await readdir(folder)).map((file) => readJson(join(folder, file))));
    // A fix for main goes under the others, so that they are checked on top of it.
    const fixer = (await readJson(this.#brokenFile(), null))?.fixer;
    const place = ({ name, queuedAt }) => `${name === fixer ? 0 : 1} ${queuedAt}`;
    return entries.sort((left, right) => place(left).localeCompare(place(right)));
  }

  async #answer({ name }, isShipped, message, finishing = {}) {
    await mkdir(dirname(this.#resultFile(name)), { recursive: true });
    await writeFile(this.#resultFile(name), JSON.stringify({ isShipped, message, ...finishing }));
    await rm(this.#queueFile(name), { force: true });
    this.log(`${name}: ${message}`);
  }

  /** Runs `step` and notes what it took in timings.jsonl, to see what is worth speeding up. */
  async #timed(step, action) {
    const startedAt = Date.now();
    // The busier of the two, as the one-minute load lags behind what starts.
    const loadAtStart = loadavg()[0];
    let outcome;
    try {
      outcome = await action();
      return outcome;
    } finally {
      const seconds = Math.round((Date.now() - startedAt) / 100) / 10;
      const load = Math.max(loadAtStart, loadavg()[0]);
      const entry = { at: new Date(startedAt).toISOString(), step, seconds, load, ...(typeof outcome === 'boolean' && { passed: outcome }) };
      await appendFile(join(this.folder, 'timings.jsonl'), `${JSON.stringify(entry)}\n`);
      this.log(`${step}: ${seconds}s`);
    }
  }

  #passedFile = () => join(this.folder, 'passed_checks.jsonl');

  async #recentPasses() {
    const lines = (await readFile(this.#passedFile(), 'utf8').catch(() => '')).split('\n').filter(Boolean);
    return lines.map((line) => JSON.parse(line)).filter(({ at }) => Date.now() - at < passHoldsMs);
  }

  /** The check by name with the committed code it reads, or null like `#treesReadBy`. */
  async inputsOf(check, folder) {
    const trees = await this.#treesReadBy(check, folder);
    return trees && [check.label, ...trees].join(' ');
  }

  /**
   * The committed code the check reads in `folder`: the packages it takes by
   * path, or the whole repo for node tests, whose scripts import across folders.
   * Null when some of that is in no repo, so no pass can stand for it.
   */
  async #treesReadBy(check, folder) {
    const repos = await this.copies.repos();
    const trees = await Promise.all((check.needs ?? [check.folder]).map(async (path) => {
      const repo = repos.find((candidate) => path === candidate || path.startsWith(`${candidate}/`));
      if (!repo) return null;
      const within = check.needs ? path.slice(repo.length + 1) : '';
      return gitIn(join(folder, repo))('rev-parse', `HEAD:${within}`).catch(() => null);
    }));
    return trees.includes(null) ? null : trees;
  }

  /**
   * With `isShown` the run is the one the Factory follows; a rerun that looks
   * for who broke a check is not.
   */
  async #passes(check, folder, { isShown = false } = {}) {
    const trees = await this.#treesReadBy(check, folder);
    const inputs = trees && [check.label, ...trees].join(' ');
    // Unlike `inputs`, the same for a whole check and a run of a few of its files.
    const code = trees && ['test', 'smoke', 'node'].includes(check.kind) && [check.kind, check.folder, ...trees].join(' ');
    if (inputs && (await this.#recentPasses()).some((pass) => pass.inputs === inputs)) {
      // It may have failed earlier on this train and passed since.
      if (isShown) await this.progress.notePassed(check);
      return true;
    }
    const isPassing = await this.#timed(check.label, async () => {
      const progressFile = isShown ? await this.progress.start(check) : undefined;
      const outcome = await this.runCheck(check, folder, { progressFile });
      if (isShown) await this.progress.end(check, outcome === true);
      if (outcome === true) {
        if (code) await this.flakyTests.notePass(code, check);
        return true;
      }
      const kept = await this.failedChecks.keep(check, outcome || {}, this.#aboard);
      this.#lastFailure.set(`${check.kind} ${check.folder}`, { failedFiles: outcome?.failedFiles ?? [], ...kept });
      this.log(`Failed: ${check.label}\n${kept.report}`);
      if (code) await this.flakyTests.noteFailure(code, { label: check.label, failures: outcome?.failures ?? [], report: kept.report });
      return false;
    });
    if (isPassing) await this.#rememberPass(inputs);
    return isPassing;
  }

  async #withoutRecentPass(checks, folder) {
    const passed = new Set((await this.#recentPasses()).map((pass) => pass.inputs));
    const inputs = await Promise.all(checks.map((check) => this.inputsOf(check, folder)));
    return checks.filter((_, index) => !passed.has(inputs[index]));
  }

  async #rememberPass(inputs) {
    if (inputs) await appendFile(this.#passedFile(), `${JSON.stringify({ inputs, at: Date.now() })}\n`);
  }

  /** Takes what is queued now to main, dropping what cannot go. */
  async #runOnce() {
    for (let reason; (reason = await this.holdReason());) {
      this.log(`Waiting: ${reason}`);
      await new Promise((done) => setTimeout(done, 30_000));
    }
    // Under the lock, so nothing is appending while the expired ones are dropped.
    await writeFile(this.#passedFile(), (await this.#recentPasses()).map((pass) => `${JSON.stringify(pass)}\n`).join(''));
    const riders = await this.#queued();
    this.log(`Shipping ${riders.map(({ name }) => name).join(', ')}`);
    const startedAt = new Date().toISOString();
    try {
      await this.#timed(`train of ${riders.length}`, () => this.#carry(riders, startedAt));
    } finally {
      // After the riders have their answers, so that filing holds none of them up.
      await this.flakyTests.fileWaiting();
      await rm(runningFile(this.copies.codeRoot), { force: true });
    }
  }

  async #carry(queued, startedAt) {
    let riders = queued;
    this.#passedOnRerun = [];
    for (;;) {
      const train = await this.#timed('stack', () => this.#stack(riders));
      riders = train.stacked.map(({ rider }) => rider);
      if (riders.length === 0) return;
      this.#aboard = riders.map(({ name }) => name);
      const { checks } = await affectedBy(train.folder, changedFiles(train.stacked), train.stacked.flatMap(({ rider }) => rider.apps));
      const toRun = await this.#withoutRecentPass(checks, train.folder);
      await this.progress.clear();
      await writeFile(runningFile(this.copies.codeRoot), JSON.stringify({
        pid: process.pid,
        startedAt,
        riders: riders.map(queuing),
        checks: await Promise.all(toRun.map(async (check) => (
          { ...estimatedBy(check), files: await testFilesOf(check, join(train.folder, check.folder)) }))),
      }));
      const failure = await this.#failureOf(train, checks);
      if (failure?.isOnMain) return this.#sendToFixMain(riders, train.behind, failure.check);
      if (failure) {
        await this.#answer(failure.rider, false, `Not shipped: ${failure.check.label} fails with your commits and passes without them. ` +
          'Run it in your copy after `git rebase` onto main, fix, commit and ship again.\n' +
          this.#lastFailureOf(failure.check).report);
        riders = riders.filter((rider) => rider !== failure.rider);
        continue;
      }
      if (await this.#timed('land and queue deploys', () => this.#land(train))) return;
      this.log('main or its pending edits moved while the checks ran. Stacking and checking again.');
    }
  }

  /** The staging copy at each repo's main, keeping its build output warm. */
  async #freshStaging() {
    const folder = this.copies.folderOf(stagingId);
    const paths = await this.copies.repos();
    if (!paths.every((path) => existsSync(join(folder, path, '.git')))) return this.copies.make(stagingId);
    for (const path of paths) {
      const git = gitIn(join(folder, path));
      // Left under way if main changed the same lines while the last checks ran.
      await git('rebase', '--abort').catch(() => {});
      await git('reset', '--quiet', '--hard');
      await git('clean', '-fdq');
      await git('checkout', '--quiet', '--detach', await gitIn(join(this.copies.codeRoot, path))('rev-parse', 'HEAD'));
    }
    for (const stale of ['.landed_commits.json', '.landed_inputs.json']) await rm(join(folder, stale), { force: true });
    await this.copies.retakeSettingsAndRealData(folder);
    return folder;
  }

  /**
   * Each rider's commits on top of main and of those queued before it. One that
   * cannot go on now waits or goes back; `behind` are those left waiting for
   * riders in this stack.
   */
  async #stack(riders) {
    const folder = await this.#freshStaging();
    const stacked = [];
    const behind = [];
    for (const rider of riders) {
      // One rider's broken copy must not stop every train after it.
      const picked = await this.#pick(folder, rider).catch((error) => ({ error: error.message }));
      if (picked.ranges) {
        stacked.push({ rider, ranges: picked.ranges });
      } else if (picked.edits) {
        await this.#noteWait(rider, picked.edits);
      } else if (picked.conflictsIn && stacked.length > 0 && await this.#appliesToMain(rider)) {
        behind.push(rider);
        await this.#noteWait(rider, `Waiting for ${stacked.map((ahead) => ahead.rider.name).join(', ')} to land or go back: ` +
          `it conflicts with them in ${picked.conflictsIn}, not with main.`);
      } else {
        await this.#answer(rider, false, `Not shipped: ${picked.error ?? `It conflicts in ${picked.conflictsIn}. ` +
          "In your copy, `git rebase` onto that repo's main, resolve, run your checks and ship again."}`);
      }
    }
    return { folder, stacked, behind };
  }

  /**
   * Cherry-picks the rider onto `folder`: `{ ranges }`, or, leaving `folder` as
   * it was, `{ edits }` or `{ conflictsIn }`.
   */
  async #pick(folder, rider) {
    const edits = await this.#unfinishedEdits(rider);
    if (edits) return { edits };
    const ranges = [];
    for (const [repo, { base, head }] of Object.entries(rider.heads)) {
      const git = gitIn(join(folder, repo));
      const before = await git('rev-parse', 'HEAD');
      const isPicked = await git('cherry-pick', '--empty=drop', `${base}..${head}`).then(() => true, async () => {
        await git('cherry-pick', '--abort');
        return false;
      });
      if (!isPicked) {
        for (const done of ranges) await gitIn(join(folder, done.repo))('reset', '--quiet', '--hard', done.base);
        await git('reset', '--quiet', '--hard', before);
        return { conflictsIn: repo };
      }
      ranges.push({ repo, base: before, head: await git('rev-parse', 'HEAD'), files: await this.#filesBetween(repo, base, head) });
    }
    return { ranges };
  }

  async #filesBetween(repo, base, head) {
    const git = gitIn(join(this.copies.codeRoot, repo));
    return (await git('diff', '--name-only', '-z', base, head)).split('\0').filter(Boolean);
  }

  /** What to wait for when `Active/` has unfinished edits to the rider's files, else null. */
  async #unfinishedEdits({ heads }) {
    for (const [repo, { base, head }] of Object.entries(heads)) {
      const files = await this.#filesBetween(repo, base, head);
      const pending = (await gitIn(join(this.copies.codeRoot, repo))('status', '--porcelain', '-z', '--no-renames', '--untracked-files=all'))
        .split('\0').filter(Boolean).map((line) => line.slice(3));
      const inTheWay = pending.filter((file) => files.includes(file));
      if (inTheWay.length > 0) return `Waiting for the unfinished edits in ${repo} to be committed: ${inTheWay.join(', ')}.`;
    }
    return null;
  }

  /** Whether the rider conflicts with nothing that has landed. */
  async #appliesToMain({ heads }) {
    const merges = Object.entries(heads).map(([repo, { base, head }]) => (
      gitIn(join(this.copies.codeRoot, repo))('merge-tree', '--write-tree', `--merge-base=${base}`, 'HEAD', head)));
    return Promise.all(merges).then(() => true, () => false);
  }

  /**
   * Sends the first rider to fix main. The others are not yet tried: one of them
   * may hold the fix, hidden in this train under a rider that fails the check too.
   */
  async #sendToFixMain(riders, behind, check) {
    const broken = await this.#brokenMain();
    if (broken && !riders.some(({ name }) => name === broken.fixer)) {
      // Those behind would only be stacked behind the same riders again.
      return writeFile(this.#brokenFile(), JSON.stringify({ ...broken, tried: [...riders, ...behind].map(queuing) }));
    }
    const [fixer] = riders;
    await writeFile(this.#brokenFile(), JSON.stringify({
      label: check.label, fixer: fixer.name, mains: await this.#mains(), at: Date.now(), tried: [],
    }));
    await this.#answer(fixer, false, `Not shipped: ${check.label} fails on main itself, so nothing can ship until it passes. ` +
      'Fix it in your copy along with your work, commit and ship again. Whatever else is queued waits for you.\n' +
      this.#lastFailureOf(check).report);
  }

  #lastFailureOf = ({ kind, folder }) => this.#lastFailure.get(`${kind} ${folder}`);

  /**
   * The first check the stack fails, with the rider that breaks it or with
   * `isOnMain` when no rider does and main fails it alone. Null when all pass.
   */
  async #failureOf(train, checks) {
    const riders = train.stacked.map(({ rider }) => rider);
    const passesOnStack = (check) => this.#passes(check, train.folder, { isShown: true });
    for (let check; (check = await firstFailing(checks, passesOnStack));) {
      const { rider, isPassing } = await this.#addOneByOne(check, riders);
      if (rider) return { check, rider };
      if (!isPassing) return { check, isOnMain: true };
      const { path, report } = this.#lastFailureOf(check);
      await this.failedChecks.notePassedOnRerun(path);
      this.#passedOnRerun.push(`${check.label}\n${report}`);
      // It passed this time with every rider on. Picked anew, under new commit ids.
      train.stacked = (await this.#stack(riders)).stacked;
    }
    return null;
  }

  /**
   * Stacks the riders on main one at a time, up to the one that turns `check`
   * from passing to failing, running only the test files that failed. When they
   * pass with every rider on, the whole check has: the rest of it passed before.
   */
  async #addOneByOne(check, riders) {
    const files = this.#lastFailureOf(check).failedFiles;
    const retried = files.length > 0 ? { ...check, files, label: `${check.label}: ${files.join(' ')}` } : check;
    const folder = await this.#freshStaging();
    let isPassing = await this.#passes(retried, folder);
    for (const rider of riders) {
      await this.#pick(folder, rider);
      const passesWithIt = await this.#passes(retried, folder);
      if (isPassing && !passesWithIt) return { rider };
      isPassing = passesWithIt;
    }
    if (isPassing && retried !== check) await this.#rememberPass(await this.inputsOf(check, folder));
    return { isPassing };
  }

  /** False when main moved, so that the riders must be stacked and checked again. */
  async #land({ folder, stacked }) {
    // What a check wrote is not part of what ships.
    for (const path of await this.copies.repos()) {
      const git = gitIn(join(folder, path));
      await git('checkout', '--quiet', '--', '.');
      await git('clean', '-fdq');
    }
    let warning = '';
    try {
      await this.copies.land(stagingId, { keepsBuildOutput: true });
    } catch (error) {
      if (!(error instanceof CannotLand)) throw error;
      if (/main (had moved on|has changed the same lines)/.test(error.message)) return false;
      // Edits made since stacking: stacking again leaves those riders waiting.
      const edited = await Promise.all(stacked.map(({ rider }) => this.#unfinishedEdits(rider)));
      if (edited.some(Boolean)) return false;
      if (!error.message.includes('was not pushed')) {
        for (const { rider } of stacked) await this.#answer(rider, false, `Not shipped: ${error.message}`);
        return true;
      }
      warning = ` ${error.message}`;
    }
    await rm(this.#brokenFile(), { force: true });
    const inputs = await readJson(join(folder, '.landed_inputs.json'), null);
    const { said: apps, ...deploys } = await this.#deployFor(folder, changedFiles(stacked), stacked.flatMap(({ rider }) => rider.apps));
    const flaky = this.#passedOnRerun.length === 0 ? ''
      : `\nFailed on this train, then passed on rerun:\n${this.#passedOnRerun.join('\n')}`;
    for (const { rider, ranges } of stacked) {
      const unmoved = await this.#recordOn(rider, ranges, inputs)
        .then(() => '', (error) => ` Your copy could not be moved up to main: ${error.message}`);
      // What the factory has left to do for it: see lib/finishing.
      await this.#answer(rider, true, `On main: ${ranges.map(({ repo }) => repo).join(', ') || 'nothing new'}. ${apps}${warning}${unmoved}${flaky}`,
        { files: changedFiles([{ ranges }]), ...deploys });
    }
    return true;
  }

  /** What Feedback reads about the landing, and the rider's copy moved up to main. */
  async #recordOn(rider, ranges, inputs) {
    const folder = join(this.copies.root, rider.name);
    const own = changedFiles([{ ranges }]);
    const inputsFile = join(folder, '.landed_inputs.json');
    await rm(inputsFile, { force: true });
    if (inputs) await writeFile(inputsFile, JSON.stringify(Object.fromEntries(Object.entries(inputs).filter(([file]) => own.includes(file)))));
    for (const { repo, base, head } of ranges) {
      await this.copies.recordLanded(folder, { repo, base, head, at: new Date().toISOString() });
      const main = await gitIn(join(this.copies.codeRoot, repo))('rev-parse', 'HEAD');
      // Only what was queued is replaced; anything committed since stays on top.
      await gitIn(join(folder, repo))('rebase', '--quiet', '--autostash', '--onto', main, rider.heads[repo].head);
    }
    await this.copies.deleteBuildOutput(folder);
  }

  /**
   * Deploys the apps whose own code changed and those asked for; the rest that a
   * shared package reaches wait for the Mac to be idle. Resolves to what to say.
   * One asked for deploys even when nothing changed under it, so that shipping
   * again retries a failed deploy; Workbench skips an app it already installed.
   */
  async #deployFor(folder, changed, asked) {
    const { apps } = await affectedBy(folder, changed);
    const untouched = [...new Set(asked)].filter((id) => !apps.some((app) => app.id === id))
      .map((id) => ({ id, platforms: appPlatforms(folder, id) }));
    const now = [...apps.filter((app) => app.hasOwnChange || asked.includes(app.id)), ...untouched];
    const later = apps.filter((app) => !now.includes(app));
    const deferredFile = join(this.folder, 'deferred.json');
    const deferred = new Map([...await readJson(deferredFile, []), ...later].map((app) => [app.id, app]));
    for (const { id } of now) deferred.delete(id);
    await writeFile(deferredFile, JSON.stringify([...deferred.values()]));
    const { said, ...deploys } = await this.#deployEach(now);
    if (later.length > 0) said.push(`Deploys once the Mac is idle: ${later.map(({ id }) => id).join(', ')}.`);
    return { said: said.join(' '), ...deploys };
  }

  async #deployEach(apps) {
    const queued = [];
    const jobIds = [];
    const failed = [];
    const yours = [];
    for (const { id, platforms } of apps) {
      for (const platform of platforms) {
        // An install on the phone during a workout stops the Watch recording.
        if (id === 'workouts' && platform === 'ios') yours.push(`${id} ${platform}`);
        else await this.deploy(id, platform).then((jobId) => {
          queued.push(`${id} ${platform}`);
          if (jobId) jobIds.push(jobId);
        }, (error) => failed.push(`${id} ${platform} (${error.message})`));
      }
    }
    const said = [
      ...(queued.length > 0 ? [`Queued to deploy: ${queued.join(', ')}.`] : []),
      ...(jobIds.length > 0 ? [`Wait for them with \`Flutter/workbench/scripts/workbench wait ${jobIds.join(' ')}\`, not a loop of your own.`] : []),
      ...(failed.length > 0 ? [`Could not queue, so deploy these yourself: ${failed.join(', ')}.`] : []),
      ...(yours.length > 0 ? [`Deploy yourself, waiting for any open workout: ${yours.join(', ')}.`] : []),
    ];
    return { said, jobIds, notQueued: failed, afterAnyWorkout: yours };
  }

  /** The deploys that shared changes left for later, unless a train has riders on the way. */
  async deployDeferred() {
    const queued = await this.#queued().catch(() => []);
    const deferredFile = join(this.folder, 'deferred.json');
    const deferred = await readJson(deferredFile, []);
    if (queued.some(({ waitingFor }) => !waitingFor) || deferred.length === 0 || await this.holdReason()) return;
    await rm(deferredFile, { force: true });
    for (const line of (await this.#deployEach(deferred)).said) this.log(line);
  }
}

/**
 * Puts one app in Workbench's deploy queue, where an earlier waiting one covers
 * it, and resolves to that job's id.
 */
export const deployThroughWorkbench = (codeRoot) => async (id, platform) => {
  const workbench = join(codeRoot, 'Flutter/workbench/scripts/workbench');
  // An already queued app is no failure: the command prints the job that has it.
  const { stdout } = await run(workbench, ['deploy', id, ...(platform === 'macos' ? ['--macos'] : [])], { cwd: codeRoot, timeout: 5 * 60_000 })
    .catch((error) => {
      throw new Error((error.stderr || error.message).trim());
    });
  // Dart may print "Running build hooks..." ahead of the job's line, unbroken.
  return /([^\s.]+)\t[^\t\n]+\t(?:ios|macos)\t\w+$/m.exec(stdout)?.[1];
};

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const [verb, id, ...apps] = process.argv.slice(2);
  const codeRoot = process.env.FEEDBACK_CODE_ROOT;
  const feedbackService = feedbackClient({ urls: process.env.FEEDBACK_URLS ?? '', password: process.env.FEEDBACK_PASSWORD });
  const train = new ReleaseTrain(new FeedbackCopies(codeRoot), {
    runCheck: runCheckIn(codeRoot),
    deploy: deployThroughWorkbench(codeRoot),
    fileFeedback: fileThroughFeedbackService(feedbackService),
  });
  try {
    if (verb === 'deploy-deferred') await train.deployDeferred();
    else if (verb === 'ship' && id) {
      const outcome = await train.ship(id, apps);
      // The last line, for the factory to read.
      console.log(JSON.stringify(outcome));
      if (!outcome.isShipped) process.exitCode = 1;
    } else throw new Error('Usage: release_train.mjs ship <id> [<app>...] | deploy-deferred');
  } catch (error) {
    console.error(error instanceof CannotLand ? error.message : error);
    process.exitCode = 1;
  }
}
