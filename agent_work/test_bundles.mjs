// Runs a package's whole suite as a few bundle files. Flutter compiles and
// starts each test file on its own, which on Workbench was about 30 percent of
// the suite's CPU. Files in a bundle share static state, so one that fails
// bundled and passes alone is kept out of every later bundle.
import { mkdir, readdir, readFile, rm, writeFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import { join, relative, sep } from 'node:path';

const bundlesAtMost = 8;

/** Widget tests apart from the rest: their binding answers real HTTP with 400. */
const usesWidgetBinding = /\btestWidgets\b|TestWidgetsFlutterBinding/;

/** A library annotation applies to a whole file, and a group cannot wait. */
const cannotBeGrouped = /^@[A-Za-z]|\bmain\s*\([^)]*\)\s*async\b|\bFuture(?:<[^>]*>)?\s+main\s*\(/m;

const unbundledList = () => process.env.TEST_UNBUNDLED_LIST ?? join(homedir(), '.claude', 'test-unbundled.json');

async function readUnbundledByProject() {
  return JSON.parse(await readFile(unbundledList(), 'utf8').catch(() => '{}'));
}

/** Keeps [files] of [project] out of every later bundle. */
export async function keepUnbundled(project, files) {
  const byProject = await readUnbundledByProject();
  byProject[project] = [...new Set([...(byProject[project] ?? []), ...files])].sort();
  await writeFile(unbundledList(), `${JSON.stringify(byProject, null, 2)}\n`);
}

function isAlive(processId) {
  try {
    process.kill(processId, 0);
    return true;
  } catch (error) {
    return error.code === 'EPERM';
  }
}

function bundleSource(packageFolder, bundleFolder, files) {
  const imports = files.map((file, index) => (
    `import '${relative(bundleFolder, join(packageFolder, file)).split(sep).join('/')}' as file${index};`));
  const groups = files.map((file, index) => (
    `  _testFile('${file}', '${join(packageFolder, file)}', file${index}.main);`));
  return `import 'package:flutter_test/flutter_test.dart';

${imports.join('\n')}

void main() {
${groups.join('\n')}
}

/// Goldens are found beside the file that names them, as when it runs alone.
void _testFile(String name, String path, void Function() declareTests) {
  group(name, () {
    late GoldenFileComparator bundleComparator;
    setUpAll(() {
      bundleComparator = goldenFileComparator;
      goldenFileComparator = LocalFileComparator(Uri.file(path));
    });
    tearDownAll(() => goldenFileComparator = bundleComparator);
    declareTests();
  });
}
`;
}

/**
 * Writes the bundles for the whole suite of [packageFolder]. Returns what to
 * hand `flutter test`, which files each bundle holds (both as paths relative
 * to the package), and how to remove the bundles. Null when the suite runs as
 * it is: a `flutter_test_config.dart` would not reach a bundle, or nothing
 * would be bundled.
 */
export async function writeTestBundles(packageFolder, { project, processId = process.pid }) {
  const testFolder = join(packageFolder, 'test');
  const entries = await readdir(testFolder, { recursive: true }).catch(() => []);
  if (entries.some((entry) => entry.endsWith('flutter_test_config.dart'))) return null;
  const testFiles = entries.filter((entry) => entry.endsWith('_test.dart'))
    .map((entry) => join('test', entry)).sort();
  const unbundled = new Set((await readUnbundledByProject())[project] ?? []);
  const alone = [];
  const widgetFiles = [];
  const plainFiles = [];
  for (const file of testFiles) {
    const source = await readFile(join(packageFolder, file), 'utf8');
    if (unbundled.has(file) || cannotBeGrouped.test(source)) alone.push(file);
    else (usesWidgetBinding.test(source) ? widgetFiles : plainFiles).push(file);
  }
  const bundledCount = widgetFiles.length + plainFiles.length;
  if (bundledCount <= bundlesAtMost) return null;

  const allBundles = join(packageFolder, '.dart_tool', 'test_bundles');
  for (const name of await readdir(allBundles).catch(() => [])) {
    if (!isAlive(Number(name))) await rm(join(allBundles, name), { recursive: true, force: true });
  }
  const bundleFolder = join(allBundles, String(processId));
  await mkdir(bundleFolder, { recursive: true });
  const bundles = new Map();
  for (const [kind, files] of [['widget', widgetFiles], ['plain', plainFiles]]) {
    if (files.length === 0) continue;
    const count = Math.max(1, Math.round(bundlesAtMost * files.length / bundledCount));
    for (let bundle = 0; bundle < count; bundle += 1) {
      const held = files.filter((_, index) => index % count === bundle);
      if (held.length === 0) continue;
      const path = join(bundleFolder, `${kind}_bundle_${bundle}_test.dart`);
      await writeFile(path, bundleSource(packageFolder, bundleFolder, held));
      bundles.set(relative(packageFolder, path), held);
    }
  }
  return {
    targets: [...bundles.keys(), ...alone],
    bundles,
    remove: () => rm(bundleFolder, { recursive: true, force: true }),
  };
}

/**
 * What the lines of the JSON reporter say of each test file, bundled or not:
 * how long it took, which files did not pass, and, of those begun, how far
 * along each is: `running` until all its tests are done, then `passed` or
 * `failed`. `startedMs` counts from the run's start. The report may be of a run
 * still under way.
 */
export function readTestReport(report, { packageFolder, bundles = new Map() }) {
  const suites = new Map();
  const groups = new Map();
  const unfinished = new Map();
  const spans = new Map();
  const failedFiles = new Set();
  /** By file: the tests it holds and those done. */
  const testCounts = new Map();
  const doneCounts = new Map();
  const startedTimes = new Map();
  const doneTimes = new Map();
  /** The unnamed group around each suite. */
  const rootGroups = new Set();
  const fileOf = (test) => {
    const suite = suites.get(test.suiteID);
    if (!bundles.has(suite)) return { files: [suite], name: test.name };
    // The outermost group has no name; the one inside it is the file's.
    const file = groups.get(test.groupIDs?.[1]);
    if (file === undefined) return { files: bundles.get(suite), name: test.name };
    return { files: [file], name: test.name.slice(file.length + 1) };
  };
  for (const line of report.split('\n')) {
    if (!line.startsWith('{') || !line.endsWith('}')) continue;
    const event = JSON.parse(line);
    if (event.type === 'suite') suites.set(event.suite.id, relative(packageFolder, event.suite.path));
    if (event.type === 'group') {
      const { id, name, parentID, suiteID, testCount } = event.group;
      groups.set(id, name);
      const suite = suites.get(suiteID);
      if (parentID === null || parentID === undefined) {
        rootGroups.add(id);
        if (!bundles.has(suite)) testCounts.set(suite, testCount);
      } else if (bundles.has(suite) && rootGroups.has(parentID)) {
        testCounts.set(name, testCount);
      }
    }
    if (event.type === 'testStart') {
      unfinished.set(event.test.id, { ...event.test, startedAt: event.time });
      if (!event.test.name.startsWith('loading ')) {
        const { files: ofTest } = fileOf(event.test);
        if (ofTest.length === 1 && !startedTimes.has(ofTest[0])) startedTimes.set(ofTest[0], event.time);
      }
    }
    if (event.type !== 'testDone') continue;
    const test = unfinished.get(event.testID);
    unfinished.delete(event.testID);
    const { files, name } = fileOf(test);
    if (event.result !== 'success') for (const file of files) failedFiles.add(file);
    if (!event.hidden && files.length === 1) {
      doneCounts.set(files[0], (doneCounts.get(files[0]) ?? 0) + 1);
      doneTimes.set(files[0], event.time);
    }
    // Loading a file is compiling it, which is shared with the other files.
    if (test.name.startsWith('loading ') || files.length !== 1) continue;
    const [file] = files;
    const span = spans.get(file) ?? { startedAt: test.startedAt, endedAt: event.time, slowestTestMs: -1 };
    span.startedAt = Math.min(span.startedAt, test.startedAt);
    span.endedAt = Math.max(span.endedAt, event.time);
    const ms = event.time - test.startedAt;
    if (!event.hidden && ms > span.slowestTestMs) Object.assign(span, { slowestTest: name, slowestTestMs: ms });
    spans.set(file, span);
  }
  // A test the run ended under, as a stuck one is.
  for (const test of unfinished.values()) for (const file of fileOf(test).files) failedFiles.add(file);
  const files = [...spans].map(([file, { startedAt, endedAt, slowestTest, slowestTestMs }]) => (
    { file, ms: endedAt - startedAt, slowestTest, slowestTestMs }
  ));
  const progress = new Map([...startedTimes].map(([file, startedMs]) => {
    const isDone = doneCounts.get(file) >= testCounts.get(file);
    const state = failedFiles.has(file) ? 'failed' : isDone ? 'passed' : 'running';
    return [file, { state, startedMs, ...(isDone && { ms: doneTimes.get(file) - startedMs }) }];
  }));
  return { files, failedFiles, progress };
}
