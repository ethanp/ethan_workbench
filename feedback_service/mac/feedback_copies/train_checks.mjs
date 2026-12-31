// Which checks and which apps a set of changed files reaches.
import { execFile } from 'node:child_process';
import { existsSync } from 'node:fs';
import { mkdtemp, readdir, readFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join, relative, resolve } from 'node:path';
import { promisify } from 'node:util';
import { nodeTestFailures } from '../../../agent_work/test_failures.mjs';

const run = promisify(execFile);

/** Every folder under `root` holding a pubspec.yaml, by its path from there. */
async function dartPackages(root, folder = '', depth = 4) {
  const entries = await readdir(join(root, folder), { withFileTypes: true }).catch(() => []);
  const nested = depth === 0 ? [] : await Promise.all(entries
    .filter((entry) => entry.isDirectory() && !entry.name.startsWith('.') && !['build', 'example'].includes(entry.name))
    .map((entry) => dartPackages(root, join(folder, entry.name), depth - 1)));
  return [...(entries.some(({ name }) => name === 'pubspec.yaml') ? [folder] : []), ...nested.flat()];
}

/** The packages each one takes by path. */
async function pathDependencies(root, packages) {
  return new Map(await Promise.all(packages.map(async (folder) => {
    const pubspec = await readFile(join(root, folder, 'pubspec.yaml'), 'utf8');
    const paths = [...pubspec.matchAll(/^\s+path:\s*["']?(\.\.?\/[^\s"'#]+)/gm)].map(([, path]) => path);
    return [folder, paths.map((path) => relative(root, resolve(root, folder, path)))];
  })));
}

/** The nearest folder above `file` that `isHome` accepts. */
function homeOf(file, isHome) {
  for (let folder = dirname(file); folder !== '.'; folder = dirname(folder)) {
    if (isHome(folder)) return folder;
  }
  return undefined;
}

/** The repo a file is in: a folder under Flutter/, or a top-level one. */
const repoOf = (file) => file.split('/').slice(0, file.startsWith('Flutter/') ? 2 : 1).join('/');

async function foldersWithNodeTests(root, folder) {
  const entries = await readdir(join(root, folder), { withFileTypes: true }).catch(() => []);
  const nested = await Promise.all(entries
    .filter((entry) => entry.isDirectory() && !entry.name.startsWith('.') && !['build', 'node_modules'].includes(entry.name))
    .map((entry) => foldersWithNodeTests(root, join(folder, entry.name))));
  return [...(entries.some(({ name }) => name.endsWith('.test.mjs')) ? [folder] : []), ...nested.flat()];
}

/** Scripts import across folders, so one changed script runs every node test in its repo. */
async function nodeTestFolders(root, changed) {
  const repos = [...new Set(changed.filter((file) => file.endsWith('.mjs')).map(repoOf))];
  return (await Promise.all(repos.map((repo) => foldersWithNodeTests(root, repo)))).flat().sort();
}

/**
 * Whether a change to `file` can change what Flutter makes of its package: not
 * a document or screenshot the app does not bundle, and not inside a folder of
 * node scripts, which has tests of its own.
 */
async function reachesFlutter(root, folder, file) {
  const inside = relative(folder, file);
  const [top] = inside.split('/');
  if (['lib', 'test', 'assets'].includes(top)) return true;
  if (inside.endsWith('.md') || top === 'screenshots') {
    const pubspec = await readFile(join(root, folder, 'pubspec.yaml'), 'utf8').catch(() => '');
    return pubspec.includes(`- ${inside}`) || pubspec.includes(`- ${dirname(inside)}/`);
  }
  return (await foldersWithNodeTests(root, join(folder, top))).length === 0;
}

/** The changed packages: those with a changed file that reaches Flutter. */
async function changedPackages(root, packages, changed) {
  const own = await Promise.all(changed.map(async (file) => {
    const folder = homeOf(file, (candidate) => packages.includes(candidate));
    return folder && await reachesFlutter(root, folder, file) ? folder : undefined;
  }));
  return new Set(own.filter(Boolean));
}

/** The package and all it takes by path, the taken ones first. */
function withDependencies(folder, takes, seen = new Set()) {
  if (seen.has(folder)) return [];
  seen.add(folder);
  return [...(takes.get(folder) ?? []).flatMap((taken) => withDependencies(taken, takes, seen)), folder];
}

/**
 * The test files of the package in `folder` with a test tagged `smoke`: the one
 * short test that stands for the suite when only what is under it changed.
 */
async function smokeTestFiles(folder) {
  const files = await readdir(join(folder, 'test'), { recursive: true }).catch(() => []);
  const tagged = await Promise.all(files.filter((file) => file.endsWith('_test.dart')).map(async (file) => (
    /\btags:\s*'smoke'/.test(await readFile(join(folder, 'test', file), 'utf8')) ? join('test', file) : undefined)));
  return tagged.filter(Boolean).sort();
}

/**
 * The test files a run of `check` in `cwd` takes, by their path from there.
 * Empty for a check that is not of test files.
 */
export async function testFilesOf({ kind, files }, cwd) {
  // Main may not have them yet.
  if (files) return files.filter((file) => existsSync(join(cwd, file)));
  if (kind === 'smoke') return smokeTestFiles(cwd);
  if (kind === 'node') return (await readdir(cwd).catch(() => [])).filter((name) => name.endsWith('.test.mjs')).sort();
  if (kind !== 'test') return [];
  const inTest = await readdir(join(cwd, 'test'), { recursive: true }).catch(() => []);
  return inTest.filter((file) => file.endsWith('_test.dart')).map((file) => join('test', file)).sort();
}

/** What an app under Flutter/ installs on. */
export const appPlatforms = (root, id) => ['macos', 'ios'].filter((platform) => existsSync(join(root, 'Flutter', id, platform)));

/** What can stop an app's native build: its platform folders, and what it depends on. */
function nativelyChanged(changed, platform) {
  return changed.some((file) => file.split('/').includes(platform) || file.endsWith('pubspec.yaml'));
}

/**
 * `checks` to run on the code at `root`, and the `apps` under Flutter/ to deploy:
 * those changed themselves (`hasOwnChange`) and those that take a changed
 * package. Each package reached is analyzed. Those changed themselves and the
 * apps `asked` for (project ids) run their whole suite; the others only their
 * smoke test, since every suite under a shared package holds a ship for many
 * minutes. An app is also built for a platform whose native code or
 * dependencies changed.
 */
export async function affectedBy(root, changed, asked = []) {
  const packages = await dartPackages(root);
  const own = await changedPackages(root, packages, changed);
  const takes = await pathDependencies(root, packages);
  const reached = new Set(own);
  for (let grew = true; grew;) {
    grew = false;
    for (const folder of packages.filter((folder) => !reached.has(folder))) {
      if (takes.get(folder).some((taken) => reached.has(taken))) grew = Boolean(reached.add(folder));
    }
  }
  const tested = new Set([...own, ...asked.map((id) => `Flutter/${id}`)]);
  const smoked = new Set((await Promise.all([...reached].filter((folder) => !tested.has(folder))
    .map(async (folder) => (await smokeTestFiles(join(root, folder))).length > 0 && folder))).filter(Boolean));
  const checks = [
    ...[...reached].sort().map((folder) => ({ kind: 'analyze', folder, label: `flutter analyze in ${folder}` })),
    ...[...reached].sort().filter((folder) => tested.has(folder) && existsSync(join(root, folder, 'test')))
      .map((folder) => ({ kind: 'test', folder, label: `flutter test in ${folder}` })),
    ...[...smoked].sort().map((folder) => ({ kind: 'smoke', folder, label: `smoke test in ${folder}` })),
    ...(await nodeTestFolders(root, changed)).map((folder) => ({ kind: 'node', folder, label: `node --test in ${folder}` })),
  ];
  for (const check of checks.filter(({ kind }) => kind !== 'node')) check.needs = withDependencies(check.folder, takes);
  const apps = [...reached].filter((folder) => folder.startsWith('Flutter/')).flatMap((folder) => {
    const id = folder.slice('Flutter/'.length);
    const platforms = appPlatforms(root, id);
    return platforms.length === 0 ? [] : [{ id, platforms, hasOwnChange: own.has(folder) }];
  });
  // Last, being the slowest.
  for (const { id, platforms } of apps) {
    for (const platform of platforms.filter((platform) => nativelyChanged(changed, platform))) {
      const folder = join('Flutter', id);
      checks.push({ kind: `build-${platform}`, folder, label: `flutter build ${platform} in ${folder}`, needs: withDependencies(folder, takes) });
    }
  }
  return { checks, apps };
}

/** Generated Dart is not committed, so it is built from whatever is stacked. */
async function generate(cwd) {
  const pubspec = await readFile(join(cwd, 'pubspec.yaml'), 'utf8').catch(() => '');
  if (!/^\s+build_runner:/m.test(pubspec)) return;
  await run('/opt/homebrew/bin/flutter', ['pub', 'run', 'build_runner', 'build', '--delete-conflicting-outputs'],
    { cwd, timeout: 30 * 60_000, maxBuffer: 256 * 1024 * 1024 });
}

/** The test runner, which ends a run left behind; it times it unless told not to. */
const testRunner = (codeRoot) => join(codeRoot, 'Flutter/workbench/agent_work/timed_test_run.mjs');

/** Node appends what the reporter says to `progressFile`, beside its own report. */
const progressReporting = (codeRoot, progressFile) => (progressFile ? [
  '--test-reporter=spec', '--test-reporter-destination=stdout',
  `--test-reporter=${join(codeRoot, 'Flutter/workbench/agent_work/node_progress_reporter.mjs')}`,
  `--test-reporter-destination=${progressFile}`,
] : []);

const commandOf = ({ kind }, codeRoot, cwd) => ({
  analyze: ['/opt/homebrew/bin/flutter', ['analyze', '--no-fatal-infos']],
  test: ['/opt/homebrew/bin/node', [testRunner(codeRoot), ...cwd.tests]],
  // Not timed: one test's time would read as its whole file's in Slow checks.
  smoke: ['/opt/homebrew/bin/node', [testRunner(codeRoot), '--untimed', ...cwd.tests, '--tags', 'smoke']],
  node: ['/opt/homebrew/bin/node', ['--test', '--test-timeout=60000', ...progressReporting(codeRoot, cwd.progressFile), ...cwd.tests]],
  // In the mode a deploy builds, so that it fails here if it would fail there.
  'build-macos': ['/opt/homebrew/bin/flutter', ['build', 'macos', '--profile']],
  'build-ios': ['/opt/homebrew/bin/flutter', ['build', 'ios', '--release', '--no-codesign', '--no-tree-shake-icons']],
})[kind];

/**
 * The test files the failures name, from the current folder. Empty when some
 * failure names none, so that only the whole check can stand for it.
 */
export function failedTestFiles(failures, folder) {
  if (!failures.every(({ file }) => /(_test\.dart|\.test\.mjs)$/.test(file))) return [];
  return [...new Set(failures.map(({ file }) => file))].filter((file) => existsSync(join(folder, file)));
}

/** The failing tests of a failed run of `check`. */
async function failuresOf(check, output, reportFile) {
  if (check.kind === 'node') return nodeTestFailures(output);
  return JSON.parse(await readFile(reportFile, 'utf8').catch(() => '[]'));
}

/**
 * Runs one check on the code in `folder`, or just its `files`. True when it
 * passes, and otherwise `{ failedFiles, failures, output }`. A run of tests
 * appends how far along each file is to `progressFile`, when given one.
 */
export const runCheckIn = (codeRoot) => {
  // Checks of different packages share dependencies, so one generates at a time.
  let generating = Promise.resolve();
  const generateFor = (folder, needs) => {
    const done = generating.then(async () => {
      for (const needed of needs) await generate(join(folder, needed));
    });
    generating = done.catch(() => {});
    return done;
  };
  return async (check, folder, { progressFile } = {}) => {
    const cwd = join(folder, check.folder);
    // Main may not have the package or its tests yet.
    if (!existsSync(cwd)) return true;
    // A whole suite is left to the runner, which bundles it.
    const tests = check.files || check.kind !== 'test' ? await testFilesOf(check, cwd) : [];
    // Main may not have them yet.
    if (tests.length === 0 && (check.files || check.kind === 'smoke')) return true;
    const [command, args] = commandOf(check, codeRoot, { tests, progressFile });
    console.log(`Checking: ${check.label}`);
    const reportFolder = await mkdtemp(join(tmpdir(), 'train_check_'));
    const reportFile = join(reportFolder, 'test_failures.json');
    try {
      await generateFor(folder, check.needs ?? []);
      const env = ['test', 'smoke'].includes(check.kind)
        ? {
          ...process.env,
          RELEASE_TRAIN_TEST_RUN: '1',
          TEST_FAILURES_FILE: reportFile,
          ...(progressFile && { TEST_PROGRESS_FILE: progressFile }),
        }
        : process.env;
      await run(command, args, { cwd, env, timeout: 30 * 60_000, maxBuffer: 256 * 1024 * 1024 });
      return true;
    } catch (error) {
      // 75 is timed_test_run refusing to start, and a string is a missing tool:
      // neither says anything about the code, so neither may count as a failure.
      if (error.code === 75 || typeof error.code === 'string') throw error;
      const output = `${error.stdout ?? ''}${error.stderr ?? ''}`;
      const failures = await failuresOf(check, output, reportFile);
      return { failedFiles: ['test', 'node'].includes(check.kind) ? failedTestFiles(failures, cwd) : [], failures, output };
    } finally {
      await rm(reportFolder, { recursive: true, force: true });
    }
  };
};
