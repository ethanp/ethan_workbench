import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { constants, existsSync } from 'node:fs';
import { mkdir, mkdtemp, open, readdir, readFile, realpath, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, beforeEach, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { FeedbackCopies } from './feedback_copy.mjs';
import { fileThroughFeedbackService } from './flaky_tests.mjs';
import { deployThroughWorkbench, ReleaseTrain } from './release_train.mjs';
import { affectedBy, failedTestFiles, runCheckIn } from './train_checks.mjs';

const first = '0a1b2c3d-0000-4000-8000-000000000000';
const second = '1a1b2c3d-0000-4000-8000-000000000000';
const failingAppTest = {
  failedFiles: ['test/app_test.dart'],
  failures: [{ name: 'opens', file: 'test/app_test.dart', error: 'Timed out', stack: '', printed: '' }],
};
let root;
let copies;
let deployed;
let checked;
let filed;

const git = (path, ...args) =>
  execFileSync('git', ['-C', join(root, path), ...args], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim();
const write = async (path, text) => {
  await mkdir(join(root, path, '..'), { recursive: true });
  await writeFile(join(root, path), text);
};
const read = (path) => readFile(join(root, path), 'utf8');
const commit = (path, message) => { git(path, 'add', '.'); git(path, 'commit', '-qm', message); };

async function repo(path, files) {
  await mkdir(join(root, path), { recursive: true });
  git(path, 'init', '-q', '-b', 'main');
  git(path, 'config', 'user.name', 'Test');
  git(path, 'config', 'user.email', 'test@example.com');
  for (const [file, text] of Object.entries(files)) await write(join(path, file), text);
  commit(path, 'first');
}

/** Commits `text` to the app file in the copy of `id`. */
async function commitInCopy(id, file, text) {
  const folder = (await copies.make(id)).slice(root.length + 1);
  await write(join(folder, 'Flutter/app', file), text);
  commit(join(folder, 'Flutter/app'), file);
}

/** A train whose test check fails while any file in the app says "broken". */
const train = (runCheck) => new ReleaseTrain(copies, {
  runCheck: async (check, folder) => {
    checked.push(check.kind);
    if (runCheck) await runCheck();
    const files = execFileSync('git', ['-C', join(folder, 'Flutter/app'), 'ls-files'], { encoding: 'utf8' }).trim().split('\n');
    const texts = await Promise.all(files.map((file) => readFile(join(folder, 'Flutter/app', file), 'utf8')));
    return check.kind !== 'test' || !texts.some((text) => text.includes('broken'));
  },
  deploy: async (id, platform) => { deployed.push(`${id} ${platform}`); },
  fileFeedback: async (report) => { filed.push(report); },
  holdReason: async () => null,
  log: () => {},
  retryMs: 20,
});

beforeEach(async () => {
  root = await realpath(await mkdtemp(join(tmpdir(), 'release_train_')));
  copies = new FeedbackCopies(root);
  deployed = [];
  checked = [];
  filed = [];
  await repo('Flutter/app', {
    'pubspec.yaml': 'dependencies:\n  shared:\n    path: ../shared\n', 'a.txt': 'one\n', 'b.txt': 'one\n',
    'test/app_test.dart': '', 'macos/keep': '', 'ios/keep': '',
  });
  await repo('Flutter/shared', { 'pubspec.yaml': 'name: shared\n', 'shared.txt': 'one\n' });
});
afterEach(() => rm(root, { recursive: true }));

test('everything queued is checked once, landed together and deployed once', async () => {
  await commitInCopy(first, 'a.txt', 'first\n');
  await commitInCopy(second, 'b.txt', 'second\n');
  const [one, two] = await Promise.all([train().ship(first), train().ship(second)]);
  assert.equal(one.isShipped && two.isShipped, true);
  assert.equal(await read('Flutter/app/a.txt'), 'first\n');
  assert.equal(await read('Flutter/app/b.txt'), 'second\n');
  await copies.check(first);
  await copies.check(second);
  // One or two trains, by which session got the lock first; never a rebase by hand.
  assert.ok(checked.filter((kind) => kind === 'test').length <= 2);
  assert.ok(deployed.includes('app macos') && deployed.includes('app ios'));
  assert.equal((await copies.landedChanges(first, { since: '2000' })).commitCount, 1);
});

test('a later train checks against the real data exported since the last one', async () => {
  await write('Flutter/app/.gitignore', '.real_data/\n');
  commit('Flutter/app', 'ignore real data');
  await write('Flutter/app/.real_data/check_ins.json', 'old shape');
  const snapshotsChecked = [];
  const readingSnapshot = () => new ReleaseTrain(copies, {
    runCheck: async (check, folder) => {
      if (check.kind === 'test') {
        snapshotsChecked.push(await readFile(join(folder, 'Flutter/app/.real_data/check_ins.json'), 'utf8'));
      }
      return true;
    },
    deploy: async () => {},
    holdReason: async () => null,
    log: () => {},
    retryMs: 20,
  });
  await commitInCopy(first, 'a.txt', 'first\n');
  await readingSnapshot().ship(first);
  await write('Flutter/app/.real_data/check_ins.json', 'migrated');
  await commitInCopy(second, 'b.txt', 'second\n');
  await readingSnapshot().ship(second);
  assert.deepEqual(snapshotsChecked, ['old shape', 'migrated']);
});

test('the item that breaks the tests goes back, and the rest ship', async () => {
  await commitInCopy(first, 'a.txt', 'broken\n');
  await commitInCopy(second, 'b.txt', 'fine\n');
  const shipped = await Promise.all([train().ship(first), train().ship(second)]);
  assert.deepEqual(shipped.map(({ isShipped }) => isShipped), [false, true]);
  assert.match(shipped[0].message, /flutter test in Flutter\/app fails/);
  assert.equal(await read('Flutter/app/a.txt'), 'one\n');
  assert.equal(await read('Flutter/app/b.txt'), 'fine\n');
});

test('nothing ships past a failing main: one session is sent to fix it and the rest wait', async () => {
  await write('Flutter/app/b.txt', 'broken\n');
  commit('Flutter/app', 'broke main');
  await commitInCopy(first, 'a.txt', 'first\n');
  const told = await train().ship(first);
  assert.equal(told.isShipped, false);
  assert.match(told.message, /fails on main itself/);

  await commitInCopy(second, 'c.txt', 'second\n');
  let hasAnswered = false;
  const waiting = train().ship(second).finally(() => { hasAnswered = true; });
  await new Promise((done) => setTimeout(done, 300));
  assert.equal(hasAnswered, false);
  assert.equal(existsSync(join(root, 'Flutter/app/c.txt')), false);

  await commitInCopy(first, 'b.txt', 'mended\n');
  assert.equal((await train().ship(first)).isShipped, true);
  assert.equal((await waiting).isShipped, true);
  assert.equal(await read('Flutter/app/c.txt'), 'second\n');
});

test('a fix for main does not let another rider break it again', async () => {
  await write('Flutter/app/b.txt', 'broken\n');
  commit('Flutter/app', 'broke main');
  await commitInCopy(first, 'b.txt', 'mended\n');
  await commitInCopy(second, 'c.txt', 'broken\n');
  // Both in one train, the breaking one first, where it hides the fix.
  const folder = join(root, '.feedback_copies/.release_train');
  await mkdir(join(folder, 'queue'), { recursive: true });
  const lock = await open(join(folder, 'lock'), constants.O_RDWR | constants.O_CREAT | 0x20);
  const queued = async (name) => {
    while (!existsSync(join(folder, 'queue', `${name}.json`))) await new Promise((done) => setTimeout(done, 10));
  };
  const breaking = train().ship(second);
  await queued('copy_1a1b2c3d');
  const fixing = train().ship(first);
  await queued('copy_0a1b2c3d');
  await lock.close();
  const shipped = await Promise.all([fixing, breaking]);
  assert.deepEqual(shipped.map(({ isShipped }) => isShipped), [true, false]);
  assert.equal(existsSync(join(root, 'Flutter/app/c.txt')), false);
});

test('a fix that joins while main is found broken ships without waiting', async () => {
  await write('Flutter/app/b.txt', 'broken\n');
  commit('Flutter/app', 'broke main');
  await commitInCopy(first, 'b.txt', 'mended\n');
  await commitInCopy(second, 'c.txt', 'second\n');
  let fix;
  const told = await train(async () => {
    if (fix) return;
    fix = train().ship(first);
    const queued = join(root, '.feedback_copies/.release_train/queue/copy_0a1b2c3d.json');
    while (!existsSync(queued)) await new Promise((done) => setTimeout(done, 10));
  }).ship(second);
  assert.match(told.message, /fails on main itself/);
  assert.equal((await fix).isShipped, true);
});

test('a check that passes when tried again records the commits that landed', async () => {
  await commitInCopy(first, 'a.txt', 'first\n');
  let runs = 0;
  const flaky = train();
  const runCheck = flaky.runCheck;
  flaky.runCheck = async (check, folder) => {
    runs += 1;
    // Long enough that a commit picked again gets another id.
    await new Promise((done) => setTimeout(done, 1100));
    return runs > 1 && runCheck(check, folder);
  };
  assert.equal((await flaky.ship(first)).isShipped, true);
  const { commits } = await copies.landedChanges(first, { since: '2000' });
  assert.equal(commits.at(-1).head, git('Flutter/app', 'rev-parse', 'HEAD'));
});

test('what already passed is not checked again after a check fails only once', async () => {
  await commitInCopy(first, 'a.txt', 'first\n');
  let hasFailed = false;
  const flaky = train();
  const runCheck = flaky.runCheck;
  flaky.runCheck = async (check, folder) => {
    const passes = await runCheck(check, folder);
    if (check.kind !== 'test' || hasFailed) return passes;
    hasFailed = true;
    return false;
  };
  assert.equal((await flaky.ship(first)).isShipped, true);
  assert.equal(checked.filter((kind) => kind === 'analyze').length, 1);
});

test('what a check writes does not ship, or hold the train', async () => {
  await commitInCopy(first, 'a.txt', 'first\n');
  const staging = '.feedback_copies/copy_00000000/Flutter/app';
  const scribble = async () => {
    await write(`${staging}/b.txt`, 'scribbled\n');
    await write(`${staging}/stray.txt`, 'stray\n');
  };
  assert.equal((await train(scribble).ship(first)).isShipped, true);
  assert.equal(await read('Flutter/app/b.txt'), 'one\n');
  assert.equal(existsSync(join(root, 'Flutter/app/stray.txt')), false);
});

test('an item that conflicts goes back, and main moving during checks is checked again', async () => {
  await commitInCopy(first, 'a.txt', 'mine\n');
  await write('Flutter/app/a.txt', 'theirs\n');
  commit('Flutter/app', 'theirs');
  assert.match((await train().ship(first)).message, /conflicts in Flutter\/app/);

  await commitInCopy(second, 'b.txt', 'second\n');
  let hasMoved = false;
  const shipped = await train(async () => {
    if (hasMoved) return;
    hasMoved = true;
    await write('Flutter/app/other.txt', 'meanwhile\n');
    commit('Flutter/app', 'meanwhile');
  }).ship(second);
  assert.equal(shipped.isShipped, true);
  assert.equal(await read('Flutter/app/other.txt'), 'meanwhile\n');
  assert.equal(await read('Flutter/app/b.txt'), 'second\n');
});

test('a failed check is tried again on the files that failed, not as a whole', async () => {
  await commitInCopy(first, 'a.txt', 'first\n');
  const runs = [];
  const release = train();
  release.runCheck = async (check) => {
    if (check.kind !== 'test') return true;
    runs.push(check.files ?? 'whole');
    return runs.length > 1 || failingAppTest;
  };
  assert.equal((await release.ship(first)).isShipped, true);
  // Main alone, then with the rider. Its pass stands for the whole check.
  assert.deepEqual(runs, ['whole', ['test/app_test.dart'], ['test/app_test.dart']]);
  assert.deepEqual(filed.map(({ heading, app }) => [app, heading]), [['app', 'Flaky test: Flutter/app/test/app_test.dart: opens']]);
});

test('a test that a rider breaks is not filed as flaky', async () => {
  await commitInCopy(first, 'a.txt', 'broken\n');
  const release = train();
  const runCheck = release.runCheck;
  release.runCheck = async (check, folder) => await runCheck(check, folder) || failingAppTest;
  assert.equal((await release.ship(first)).isShipped, false);
  assert.deepEqual(filed, []);
});

test('a flaky test the service did not take is filed by the next train, with its output', async () => {
  await commitInCopy(first, 'a.txt', 'first\n');
  let hasFailed = false;
  const offline = train();
  offline.flakyTests.fileFeedback = async () => { throw new Error('offline'); };
  offline.runCheck = async (check) => {
    if (check.kind !== 'test' || hasFailed) return true;
    hasFailed = true;
    return { failedFiles: [], failures: [], output: 'Timed out\n' };
  };
  assert.equal((await offline.ship(first)).isShipped, true);
  assert.deepEqual(filed, []);

  await commitInCopy(second, 'b.txt', 'second\n');
  assert.equal((await train().ship(second)).isShipped, true);
  assert.equal(filed.length, 1);
  assert.match(filed[0].message, /^Flaky check: flutter test in Flutter\/app\n[^]*The failure:\nTimed out\nAll of it: /);
});

test('a flaky test with feedback still open is not filed again', async () => {
  const sent = [];
  const file = fileThroughFeedbackService(async (method, path, body) => {
    if (method === 'PUT') sent.push(body);
    return { json: async () => ({ feedback: sent }) };
  });
  const report = { heading: 'Flaky test: a_test.dart', app: 'app', message: 'Flaky test: a_test.dart\n\nfailed' };
  await file(report);
  await file({ ...report, message: 'Flaky test: a_test.dart\n\nfailed again' });
  assert.equal(sent.length, 1);
  assert.equal(sent[0].ownSession, true);
});

test('the test files to run again are those the failures name, unless one names none', async () => {
  const folder = join(root, 'Flutter/app');
  await write('Flutter/app/test/a_test.dart', '');
  await write('Flutter/app/b.test.mjs', '');
  const files = (...named) => failedTestFiles(named.map((file) => ({ file })), folder);
  assert.deepEqual(files('test/a_test.dart', 'test/a_test.dart'), ['test/a_test.dart']);
  assert.deepEqual(files('test/a_test.dart', undefined), []);
  assert.deepEqual(files('b.test.mjs'), ['b.test.mjs']);
});

test('a failed node check says which test failed, where and why', async () => {
  await write('scripts/adds.test.mjs', "import assert from 'node:assert';\nimport test from 'node:test';\n" +
    "test('adds a shelf', () => assert.fail('no room left'));\n");
  // Set by this test run, it would make the check's `node --test` pass for a part of it.
  delete process.env.NODE_TEST_CONTEXT;
  const outcome = await runCheckIn(root)({ kind: 'node', folder: 'scripts', label: 'node --test in scripts' }, root);
  assert.deepEqual(outcome.failedFiles, ['adds.test.mjs']);
  const [failure] = outcome.failures;
  assert.equal(failure.name, 'adds a shelf');
  assert.match(failure.error, /no room left[\s\S]*adds\.test\.mjs:3/);
});

/** A failed run of the test check, as `runCheckIn` answers one. */
const failedRun = {
  failedFiles: ['test/app_test.dart'],
  failures: [{ name: 'opens', file: 'test/app_test.dart', error: 'Bad state: boom', stack: 'test/app_test.dart 3:5  main', printed: '' }],
  output: 'the whole output',
};

const keptRecords = async () => {
  const folder = join(root, '.feedback_copies/.release_train/failed_checks');
  return Promise.all((await readdir(folder)).map((name) => readFile(join(folder, name), 'utf8')));
};

test('a rider sent back is told the failing test, and the whole run is kept', async () => {
  await commitInCopy(first, 'a.txt', 'broken\n');
  const release = train();
  const passes = release.runCheck;
  release.runCheck = async (check, folder) => (await passes(check, folder)) || failedRun;
  const { isShipped, message } = await release.ship(first);
  assert.equal(isShipped, false);
  assert.match(message, /opens \(test\/app_test\.dart\)\n {2}Bad state: boom\n {2}test\/app_test\.dart 3:5[\s\S]*All of it: /);
  assert.ok((await keptRecords()).some((record) => record.includes('Bad state: boom') && record.includes('the whole output')));
});

test('a check that passes on rerun still leaves what failed, and the riders are told', async () => {
  await commitInCopy(first, 'a.txt', 'first\n');
  const release = train();
  let hasFailed = false;
  release.runCheck = async (check) => {
    if (check.kind !== 'test' || hasFailed) return true;
    hasFailed = true;
    return failedRun;
  };
  const { isShipped, message } = await release.ship(first);
  assert.equal(isShipped, true);
  assert.match(message, /then passed on rerun:\nflutter test in Flutter\/app\nopens \(test\/app_test\.dart\)/);
  const [record] = await keptRecords();
  assert.match(record, /Bad state: boom[\s\S]*It then passed on rerun/);
});

/** Holds the train's lock until both have queued, so that one train takes them in that order. */
async function shippedInOneTrain(ids) {
  const folder = join(root, '.feedback_copies/.release_train');
  await mkdir(join(folder, 'queue'), { recursive: true });
  const lock = await open(join(folder, 'lock'), constants.O_RDWR | constants.O_CREAT | 0x20);
  const shipped = [];
  for (const id of ids) {
    shipped.push(train().ship(id));
    const queued = join(folder, 'queue', `copy_${id.slice(0, 8)}.json`);
    while (!existsSync(queued)) await new Promise((done) => setTimeout(done, 10));
  }
  await lock.close();
  return Promise.all(shipped);
}

test('a conflict with a rider ahead waits for it, and goes back only once that one lands', async () => {
  await commitInCopy(first, 'a.txt', 'mine\n');
  await commitInCopy(second, 'a.txt', 'theirs\n');
  const [one, two] = await shippedInOneTrain([first, second]);
  assert.equal(one.isShipped, true);
  assert.match(two.message, /conflicts in Flutter\/app/);
});

test('a conflict with a rider that is sent back ships on the next train', async () => {
  await commitInCopy(first, 'a.txt', 'broken\n');
  await commitInCopy(second, 'a.txt', 'fine\n');
  const shipped = await shippedInOneTrain([first, second]);
  assert.deepEqual(shipped.map(({ isShipped }) => isShipped), [false, true]);
  assert.equal(await read('Flutter/app/a.txt'), 'fine\n');
});

test('unfinished edits to its files hold a rider, in its place and without trains, until they are gone', async () => {
  await commitInCopy(first, 'a.txt', 'first\n');
  await write('Flutter/app/a.txt', 'someone at work\n');
  const said = [];
  const release = train();
  let saidSomething;
  const firstLine = new Promise((resolve) => { saidSomething = resolve; });
  release.log = (line) => {
    said.push(line);
    saidSomething();
  };
  let hasAnswered = false;
  const waiting = release.ship(first).finally(() => { hasAnswered = true; });
  await firstLine;
  assert.equal(hasAnswered, false);
  assert.deepEqual(checked, []);
  assert.deepEqual(said, ['copy_0a1b2c3d: Waiting for the unfinished edits in Flutter/app to be committed: a.txt.']);
  git('Flutter/app', 'checkout', '-q', 'a.txt');
  assert.equal((await waiting).isShipped, true);
});

test('edits begun during the checks hold the rider rather than send it back', async () => {
  await commitInCopy(first, 'a.txt', 'first\n');
  let hasEdited = false;
  const release = train(async () => {
    if (hasEdited) return;
    hasEdited = true;
    await write('Flutter/app/a.txt', 'someone at work\n');
    setTimeout(() => git('Flutter/app', 'checkout', '-q', 'a.txt'), 1500);
  });
  assert.equal((await release.ship(first)).isShipped, true);
});

test('after main moves, only what reads the moved code is checked again', async () => {
  await repo('Flutter/other', { 'pubspec.yaml': 'name: other\n', 'mine.txt': 'one\n' });
  const folder = (await copies.make(first)).slice(root.length + 1);
  for (const [path, file] of [['Flutter/app', 'a.txt'], ['Flutter/other', 'mine.txt']]) {
    await write(join(folder, path, file), 'two\n');
    commit(join(folder, path), file);
  }
  const labels = [];
  let hasMoved = false;
  const release = train();
  release.runCheck = async (check) => {
    labels.push(check.label);
    if (!hasMoved) {
      hasMoved = true;
      await write('Flutter/other/theirs.txt', 'meanwhile\n');
      commit('Flutter/other', 'meanwhile');
    }
    return true;
  };
  assert.equal((await release.ship(first)).isShipped, true);
  const timesChecked = (label) => labels.filter((checkedLabel) => checkedLabel === label).length;
  assert.equal(timesChecked('flutter analyze in Flutter/app'), 1);
  assert.equal(timesChecked('flutter test in Flutter/app'), 1);
  assert.equal(timesChecked('flutter analyze in Flutter/other'), 2);
});

test('an app under a changed shared package deploys only once the Mac is idle', async () => {
  const folder = (await copies.make(first)).slice(root.length + 1);
  await write(join(folder, 'Flutter/shared/shared.txt'), 'two\n');
  commit(join(folder, 'Flutter/shared'), 'shared');
  const release = train();
  assert.match((await release.ship(first)).message, /once the Mac is idle: app/);
  assert.deepEqual(deployed, []);
  await release.deployDeferred();
  assert.deepEqual(deployed, ['app macos', 'app ios']);
  assert.equal(existsSync(join(root, '.feedback_copies/.release_train/deferred.json')), false);
});

test('shipping again queues the app asked for, though nothing is left to land', async () => {
  await commitInCopy(first, 'a.txt', 'first\n');
  await train().ship(first, ['app']);
  deployed = [];
  const again = await train().ship(first, ['app']);
  assert.equal(again.message, 'On main: nothing new. Queued to deploy: app macos, app ios.');
  assert.deepEqual(deployed, ['app macos', 'app ios']);
});

test('the answer to a ship says how to wait for the deploys it queued', async () => {
  await commitInCopy(first, 'a.txt', 'first\n');
  const release = train();
  release.deploy = async (id, platform) => `job-${platform}`;
  const { message } = await release.ship(first);
  assert.match(message, /scripts\/workbench wait job-macos job-ios`/);
});

test('a queued deploy is known by the job id the Workbench CLI prints', async () => {
  const scripts = join(root, 'cli/Flutter/workbench/scripts');
  await mkdir(scripts, { recursive: true });
  // Dart writes its build notice on the same line.
  await writeFile(join(scripts, 'workbench'), '#!/bin/sh\nprintf "Running build hooks...17-a1\\tapp\\tios\\twaiting\\n"\n', { mode: 0o755 });
  assert.equal(await deployThroughWorkbench(join(root, 'cli'))('app', 'ios'), '17-a1');
});

test('every package a change reaches is analyzed, and tested if it changed or its app is asked for', async () => {
  const labels = async (asked) => (await affectedBy(root, ['Flutter/shared/shared.txt'], asked)).checks.map(({ label }) => label);
  const analyses = ['flutter analyze in Flutter/app', 'flutter analyze in Flutter/shared'];
  assert.deepEqual(await labels(), analyses);
  assert.deepEqual(await labels(['app']), [...analyses, 'flutter test in Flutter/app']);
  await write('Flutter/app/test/app_test.dart', "testWidgets('opens', opens, tags: 'smoke');");
  assert.deepEqual(await labels(), [...analyses, 'smoke test in Flutter/app']);
  assert.deepEqual(await labels(['app']), [...analyses, 'flutter test in Flutter/app']);
});

test('native code and new dependencies are built before landing, on their platform', async () => {
  const builds = async (file) => (await affectedBy(root, [file])).checks
    .filter(({ kind }) => kind.startsWith('build-')).map(({ label }) => label);
  assert.deepEqual(await builds('Flutter/app/macos/Runner/AppDelegate.swift'), ['flutter build macos in Flutter/app']);
  assert.deepEqual(await builds('Flutter/shared/pubspec.yaml'), ['flutter build macos in Flutter/app', 'flutter build ios in Flutter/app']);
  assert.deepEqual(await builds('Flutter/app/a.txt'), []);
});

/** As feedback-copy.sh runs it: nothing else catches the two files importing each other. */
const command = (...args) => execFileSync(process.execPath, [fileURLToPath(new URL('release_train.mjs', import.meta.url)), ...args],
  { encoding: 'utf8', env: { ...process.env, FEEDBACK_CODE_ROOT: root }, timeout: 60_000 });

test('ship and deploy-deferred run from the command line', async () => {
  await copies.make(first);
  assert.match(command('ship', first), /On main: nothing new/);
  assert.equal(command('deploy-deferred'), '');
});

test('documents and node scripts inside a package do not check or deploy the app', async () => {
  await write('Flutter/app/scripts_service/service.mjs', '');
  await write('Flutter/app/scripts_service/service.test.mjs', '');
  const reach = async (file) => {
    const { checks, apps } = await affectedBy(root, [file]);
    return [checks.map(({ kind }) => kind), apps.length];
  };
  assert.deepEqual(await reach('Flutter/app/README.md'), [[], 0]);
  assert.deepEqual(await reach('Flutter/app/scripts_service/service.mjs'), [['node'], 0]);
  assert.deepEqual(await reach('Flutter/app/lib/notes.md'), [['analyze', 'test'], 1]);
});

test('two packages are checked at a time, and each step is timed', async () => {
  const folder = (await copies.make(first)).slice(root.length + 1);
  await write(join(folder, 'Flutter/shared/shared.txt'), 'two\n');
  commit(join(folder, 'Flutter/shared'), 'shared');
  let running = 0;
  let most = 0;
  const release = train();
  // No check ends until two have run side by side, however slowly each starts.
  let meet;
  const twoRunning = new Promise((done) => { meet = done; });
  release.runCheck = async () => {
    running += 1;
    most = Math.max(most, running);
    if (running === 2) meet();
    await twoRunning;
    running -= 1;
    return true;
  };
  assert.equal((await release.ship(first)).isShipped, true);
  assert.equal(most, 2);
  const steps = (await read('.feedback_copies/.release_train/timings.jsonl')).trim().split('\n').map((line) => JSON.parse(line).step);
  for (const step of ['stack', 'flutter analyze in Flutter/app', 'land and queue deploys', 'train of 1']) assert.ok(steps.includes(step), step);
});

test('the queue and the running train name what will be checked, for the Factory to time', async () => {
  await commitInCopy(first, 'a.txt', 'first\n');
  const noted = [];
  await train(async () => {
    noted.push(JSON.parse(await read('.feedback_copies/.release_train/running.json')).checks);
    noted.push(JSON.parse(await read('.feedback_copies/.release_train/queue/copy_0a1b2c3d.json')).checks);
  }).ship(first);
  for (const checks of noted.slice(0, 2)) {
    assert.deepEqual(checks.map(({ kind, folder }) => `${kind} ${folder}`), ['analyze Flutter/app', 'test Flutter/app']);
  }
});
