// Which checks and which apps a set of changed files reaches.
import { execFile } from 'node:child_process';
import { existsSync } from 'node:fs';
import { readdir, readFile } from 'node:fs/promises';
import { dirname, join, relative, resolve } from 'node:path';
import { promisify } from 'node:util';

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

/** What an app under Flutter/ installs on. */
export const appPlatforms = (root, id) => ['macos', 'ios'].filter((platform) => existsSync(join(root, 'Flutter', id, platform)));

/** What can stop an app's native build: its platform folders, and what it depends on. */
function nativelyChanged(changed, platform) {
  return changed.some((file) => file.split('/').includes(platform) || file.endsWith('pubspec.yaml'));
}

/**
 * `checks` to run on the code at `root`, and the `apps` under Flutter/ to deploy:
 * those changed themselves (`hasOwnChange`) and those that take a changed
 * package. Each package reached is analyzed. Only those changed themselves are
 * tested, and the apps `asked` for (project ids): running the tests of every app
 * under a shared package holds a ship for many minutes. An app is also built for
 * a platform whose native code or dependencies changed.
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
  const checks = [
    ...[...reached].sort().map((folder) => ({ kind: 'analyze', folder, label: `flutter analyze in ${folder}` })),
    ...[...reached].sort().filter((folder) => tested.has(folder) && existsSync(join(root, folder, 'test')))
      .map((folder) => ({ kind: 'test', folder, label: `flutter test in ${folder}` })),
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

const commandOf = ({ kind }, codeRoot, cwd) => ({
  analyze: ['/opt/homebrew/bin/flutter', ['analyze', '--no-fatal-infos']],
  test: ['/opt/homebrew/bin/node', [join(codeRoot, 'Flutter/workbench/agent_work/timed_test_run.mjs')]],
  node: ['/opt/homebrew/bin/node', ['--test', '--test-timeout=60000', ...cwd.tests]],
  // In the mode a deploy builds, so that it fails here if it would fail there.
  'build-macos': ['/opt/homebrew/bin/flutter', ['build', 'macos', '--profile']],
  'build-ios': ['/opt/homebrew/bin/flutter', ['build', 'ios', '--release', '--no-codesign', '--no-tree-shake-icons']],
})[kind];

/** Runs one check on the code in `folder`; false when it fails. */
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
  return async (check, folder) => {
    const cwd = join(folder, check.folder);
    // Main may not have the package or its tests yet.
    if (!existsSync(cwd)) return true;
    const tests = check.kind === 'node' ? (await readdir(cwd)).filter((name) => name.endsWith('.test.mjs')) : [];
    const [command, args] = commandOf(check, codeRoot, { tests });
    console.log(`Checking: ${check.label}`);
    try {
      await generateFor(folder, check.needs ?? []);
      await run(command, args, { cwd, timeout: 30 * 60_000, maxBuffer: 256 * 1024 * 1024 });
      return true;
    } catch (error) {
      // 75 is timed_test_run refusing to start, and a string is a missing tool:
      // neither says anything about the code, so neither may count as a failure.
      if (error.code === 75 || typeof error.code === 'string') throw error;
      console.log(`${error.stdout ?? ''}${error.stderr ?? ''}`.trim().split('\n').slice(-30).join('\n'));
      return false;
    }
  };
};
