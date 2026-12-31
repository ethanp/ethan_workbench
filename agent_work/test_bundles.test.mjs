import assert from 'node:assert/strict';
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { after, test } from 'node:test';
import { keepUnbundled, readTestReport, writeTestBundles } from './test_bundles.mjs';

const scratch = await mkdtemp(join(tmpdir(), 'test-bundles-'));
process.env.TEST_UNBUNDLED_LIST = join(scratch, 'unbundled.json');
after(() => rm(scratch, { recursive: true, force: true }));

async function packageWith(name, sources) {
  const folder = join(scratch, name);
  await mkdir(join(folder, 'test', 'nested'), { recursive: true });
  for (const [file, source] of Object.entries(sources)) await writeFile(join(folder, file), source);
  return folder;
}

const plain = "void main() { test('adds', () {}); }";
const widget = "void main() { testWidgets('shows', (tester) async {}); }";
const many = (count, source) => Object.fromEntries(
  Array.from({ length: count }, (_, index) => [`test/file_${index}_test.dart`, source]));
const held = (bundled) => [...bundled.bundles.values()].flat();

test('a suite is split into bundles, widget tests apart from the rest', async () => {
  const folder = await packageWith('split', {
    ...many(12, plain),
    'test/nested/screen_test.dart': widget,
    'test/nested/notes.dart': '',
  });
  const bundled = await writeTestBundles(folder, { project: 'split' });
  assert.equal(held(bundled).length, 13);
  assert.ok(bundled.bundles.size <= 9);
  for (const [bundle, files] of bundled.bundles) {
    assert.equal(bundle.includes('widget'), files.includes(join('test', 'nested', 'screen_test.dart')));
    const source = await readFile(join(folder, bundle), 'utf8');
    for (const file of files) assert.ok(source.includes(`_testFile('${file}'`));
  }
  await bundled.remove();
});

test('files that cannot share a bundle run on their own', async () => {
  const folder = await packageWith('alone', {
    ...many(10, plain),
    'test/tagged_test.dart': `@Tags(['slow'])\nlibrary;\n${plain}`,
    'test/waits_test.dart': 'Future<void> main() async {}',
    'test/leaky_test.dart': plain,
  });
  await keepUnbundled('alone', ['test/leaky_test.dart']);
  const bundled = await writeTestBundles(folder, { project: 'alone' });
  const alone = bundled.targets.filter((target) => !bundled.bundles.has(target));
  assert.deepEqual(alone, ['test/leaky_test.dart', 'test/tagged_test.dart', 'test/waits_test.dart']);
  assert.equal(held(bundled).length, 10);
});

test('a suite too small to gain, or with a test config, runs as it is', async () => {
  assert.equal(await writeTestBundles(await packageWith('small', many(8, plain)), { project: 'small' }), null);
  const configured = await packageWith('configured', { ...many(12, plain), 'test/flutter_test_config.dart': '' });
  assert.equal(await writeTestBundles(configured, { project: 'configured' }), null);
});

test('a report of a bundle is read back file by file', () => {
  const bundle = '.dart_tool/test_bundles/1/plain_bundle_0_test.dart';
  const bundles = new Map([[bundle, ['test/a_test.dart', 'test/b_test.dart']]]);
  const events = [
    { type: 'suite', suite: { id: 0, path: `/app/${bundle}` } },
    { type: 'group', group: { id: 1, name: '' } },
    { type: 'group', group: { id: 2, name: 'test/a_test.dart' } },
    { type: 'group', group: { id: 3, name: 'test/b_test.dart' } },
    { type: 'testStart', time: 10, test: { id: 4, suiteID: 0, groupIDs: [1, 2], name: 'test/a_test.dart adds' } },
    { type: 'testDone', time: 40, testID: 4, result: 'success', hidden: false },
    { type: 'testStart', time: 40, test: { id: 5, suiteID: 0, groupIDs: [1, 3], name: 'test/b_test.dart removes' } },
    { type: 'testDone', time: 45, testID: 5, result: 'failure', hidden: false },
  ];
  const report = events.map((event) => JSON.stringify(event)).join('\n');
  assert.deepEqual(readTestReport(report, { packageFolder: '/app', bundles }), {
    files: [
      { file: 'test/a_test.dart', ms: 30, slowestTest: 'adds', slowestTestMs: 30 },
      { file: 'test/b_test.dart', ms: 5, slowestTest: 'removes', slowestTestMs: 5 },
    ],
    failedFiles: new Set(['test/b_test.dart']),
    progress: new Map([
      // A file in a bundle may have tests still to come until the run ends.
      ['test/a_test.dart', { state: 'running', startedMs: 10 }],
      ['test/b_test.dart', { state: 'failed', startedMs: 40 }],
    ]),
  });
});

test('a bundle that does not load, or never ends a test, names its files', () => {
  const bundles = new Map([['bundle_test.dart', ['test/a_test.dart', 'test/b_test.dart']]]);
  const events = [
    { type: 'suite', suite: { id: 0, path: '/app/bundle_test.dart' } },
    { type: 'testStart', time: 0, test: { id: 1, suiteID: 0, groupIDs: [], name: 'loading /app/bundle_test.dart' } },
  ];
  const report = events.map((event) => JSON.stringify(event)).join('\n');
  assert.deepEqual(
    readTestReport(report, { packageFolder: '/app', bundles }).failedFiles,
    new Set(['test/a_test.dart', 'test/b_test.dart']),
  );
});
