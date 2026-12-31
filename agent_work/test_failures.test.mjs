import assert from 'node:assert/strict';
import test from 'node:test';
import { describeFailures, flutterTestFailures } from './test_failures.mjs';

const report = [
  { type: 'suite', suite: { id: 0, path: '/app/test/screen_test.dart' } },
  { type: 'testStart', test: { id: 1, suiteID: 0, name: 'loading /app/test/screen_test.dart' } },
  { type: 'testDone', testID: 1 },
  { type: 'testStart', test: { id: 2, suiteID: 0, name: 'shows the title' } },
  { type: 'print', testID: 2, message: 'app log warning' },
  { type: 'print', testID: 2, message: '══╡ EXCEPTION CAUGHT BY FLUTTER TEST FRAMEWORK ╞══\nExpected: one widget' },
  { type: 'error', testID: 2, error: 'Test failed. See exception logs above.', stackTrace: '' },
  { type: 'testStart', test: { id: 3, suiteID: 0, name: 'saves' } },
].map((event) => JSON.stringify(event)).join('\n');

test("a widget test's failure carries the exception it printed", () => {
  const [failure, ...others] = flutterTestFailures(`${report}\n{"type":"err`, '/app');
  assert.equal(others.length, 0);
  assert.equal(failure.file, 'test/screen_test.dart');
  assert.match(describeFailures([failure]), /^shows the title \(test\/screen_test\.dart\)\n[\s\S]*Expected: one widget/);
});

test('a test still running when the run stopped is named', () => {
  const failures = flutterTestFailures(report, '/app', { unfinishedIds: [3], unfinishedError: 'had not finished' });
  assert.deepEqual(failures.map(({ name, error }) => [name, error.slice(0, 16)]),
    [['shows the title', 'Test failed. See'], ['saves', 'had not finished']]);
});
