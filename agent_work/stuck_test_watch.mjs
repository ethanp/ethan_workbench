// Ends a test run in which one test has stopped finishing. A widget test that
// awaits real work (a picture, a file) on its fake clock never returns, and
// Flutter gives it ten minutes before saying so, without saying why.
import { readFile } from 'node:fs/promises';

export const stuckAfterSeconds = Number(process.env.STUCK_TEST_SECONDS ?? 90);

/** The tests the JSON reporter has started and not finished, by id. */
export function unfinishedTests(report) {
  const suitePaths = new Map();
  const unfinished = new Map();
  for (const line of report.split('\n')) {
    // The last line may be half written.
    if (!line.startsWith('{') || !line.endsWith('}')) continue;
    const event = JSON.parse(line);
    if (event.type === 'suite') suitePaths.set(event.suite.id, event.suite.path);
    if (event.type === 'testDone') unfinished.delete(event.testID);
    if (event.type !== 'testStart') continue;
    // Loading a file is compiling it, which may rightly take long.
    if (event.test.name.startsWith('loading ')) continue;
    unfinished.set(event.test.id, { name: event.test.name, file: suitePaths.get(event.test.suiteID) });
  }
  return unfinished;
}

/**
 * Reads the JSON report at [reportPath] while a run writes it, and
 * calls [endTestRun] with the id of a test, once it has been unfinished for [stuckAfter] seconds.
 * Returns a function that ends the watch.
 */
export function watchForStuckTest({ endTestRun, reportPath, stuckAfter = stuckAfterSeconds, checkEveryMs = 2000 }) {
  const firstSeen = new Map();
  const timer = setInterval(async () => {
    const unfinished = unfinishedTests(await readFile(reportPath, 'utf8').catch(() => ''));
    const now = Date.now();
    for (const [id, test] of unfinished) {
      if (!firstSeen.has(id)) firstSeen.set(id, now);
      if (now - firstSeen.get(id) < stuckAfter * 1000) continue;
      clearInterval(timer);
      console.error(`STUCK: "${test.name}" in ${test.file} had not finished after ${stuckAfter}s, so the run was stopped.`);
      console.error('A testWidgets body runs on a fake clock: awaiting a picture, a file, a socket or a process');
      console.error('there never returns. Do that inside tester.runAsync, and draw screens with');
      console.error('ERenderedScreen or tester.loadImages() from package:ethan_ui/testing.dart.');
      await endTestRun(id);
      return;
    }
  }, checkEveryMs);
  return () => clearInterval(timer);
}
