#!/usr/bin/env node
// `flutter test`, timed per test file, so that Workbench can rank the slow ones.
// Run it from a package folder with the arguments `flutter test` takes. It
// prints only failures, the slowest files and the verdict, so that a session
// reads no more than it needs.
//
// Each run becomes one file in ~/.claude/test-times/, kept for 7 days:
//   {"project": "books", "startedAt": ms, "endedAt": ms, "isWholeSuite": true,
//    "load": 3.2,
//    "files": [{"file": "test/shelf_test.dart", "ms": 900,
//               "slowestTest": "adds a book", "slowestTestMs": 400}]}
// While it runs, ~/.claude/test-times/running/<pid> exists.
// With `--untimed` first, no file is written for it.
// With no other arguments the whole suite runs as bundles (test_bundles.mjs).
// The failing tests of a run, with their errors and stacks (see
// test_failures.mjs), are kept for 7 days in ~/.claude/test-times/failed/, or
// in the file TEST_FAILURES_FILE names.
// A test left unfinished for STUCK_TEST_SECONDS (90) ends the run, named.
// Stopping this script, or the process that called it, ends everything the run
// started. Each run first ends what an earlier one, killed outright, left behind.
//
// lib/checks/test_run_log.dart reads them.
import { spawn } from 'node:child_process';
import { mkdir, readdir, readFile, rm, stat, writeFile } from 'node:fs/promises';
import { homedir, loadavg, tmpdir } from 'node:os';
import { basename, dirname, join } from 'node:path';
import { reasonToHold } from '../factory/factory_hold.mjs';
import { takeTestRunSlot } from '../factory/test_run_slot.mjs';
import { stuckAfterSeconds, unfinishedTests, watchForStuckTest } from './stuck_test_watch.mjs';
import { keepUnbundled, readTestReport, writeTestBundles } from './test_bundles.mjs';
import { flutterTestFailures } from './test_failures.mjs';
import { endAbandonedTestRuns, holdTestRun } from './test_run_processes.mjs';

const keptFor = 7 * 24 * 60 * 60 * 1000;
const listedSlowest = 3;
const folder = join(homedir(), '.claude', 'test-times');

/** Options that leave tests out of the files they name. */
const narrowing = /^(?:-n|-N|-t|-x|--name|--plain-name|--tags|--exclude-tags)(?:=|$)/;

async function forgetOldRuns(runsFolder) {
  for (const name of await readdir(runsFolder)) {
    if (!name.endsWith('.json')) continue;
    const path = join(runsFolder, name);
    if (Date.now() - (await stat(path)).mtimeMs > keptFor) await rm(path, { force: true });
  }
}

const isTimed = process.argv[2] !== '--untimed';
const testArguments = process.argv.slice(isTimed ? 2 : 3);
const callerId = process.ppid;
const reportPath = join(tmpdir(), `test-report-${process.pid}.jsonl`);
const namedFailuresFile = process.env.TEST_FAILURES_FILE;
// Not for the runs that the tests themselves start.
delete process.env.TEST_FAILURES_FILE;

const readReport = () => readFile(reportPath, 'utf8').catch(() => '');

async function keepFailures(failures) {
  if (failures.length === 0) return;
  const failedFolder = join(folder, 'failed');
  const failuresFile = namedFailuresFile ?? join(failedFolder, `${Date.now()}-${process.pid}.json`);
  await mkdir(dirname(failuresFile), { recursive: true });
  await writeFile(failuresFile, JSON.stringify(failures));
  console.log(`Failing tests kept in ${failuresFile}`);
  if (!namedFailuresFile) await forgetOldRuns(failedFolder);
}

let testRun;
async function stop(exitCode) {
  const report = await readReport();
  await keepFailures(flutterTestFailures(report, process.cwd(), {
    unfinishedIds: [...unfinishedTests(report).keys()],
    unfinishedError: 'Still running when the run was stopped.',
  }));
  await testRun?.end();
  process.exit(exitCode);
}
for (const [signalName, exitCode] of [['SIGHUP', 129], ['SIGINT', 130], ['SIGTERM', 143]]) {
  process.on(signalName, () => stop(exitCode));
}
// A caller that dies sends no signal; this process just gets another parent.
setInterval(() => {
  if (process.ppid !== callerId) stop(1);
}, 500).unref();
const abandonedCount = await endAbandonedTestRuns();
if (abandonedCount > 0) console.log(`Ended ${abandonedCount} processes left by an earlier test run.`);
const holdReason = await reasonToHold();
if (holdReason) {
  console.error(holdReason);
  process.exit(75);
}
// Referred to again at the end, so that node does not collect it, and free the slot, mid-run.
const testRunSlot = await takeTestRunSlot();
const runningMarker = join(folder, 'running', String(process.pid));
await mkdir(join(folder, 'running'), { recursive: true });

/**
 * One `flutter test` of [targets]. With [isOutputHeld] what it prints comes
 * back instead of showing, as a run that may be repeated has no verdict yet.
 */
async function runFlutterTest(targets, { bundles, isOutputHeld = false } = {}) {
  testRun = await holdTestRun(runningMarker);
  const output = [];
  let stuckTestId;
  const exitCode = await new Promise((done) => {
    const flutterTest = spawn('/opt/homebrew/bin/flutter', ['test', '--reporter=failures-only', `--file-reporter=json:${reportPath}`, ...targets], {
      stdio: isOutputHeld ? ['inherit', 'pipe', 'pipe'] : 'inherit',
      env: testRun.environment,
    });
    flutterTest.stdout?.on('data', (chunk) => output.push(chunk));
    flutterTest.stderr?.on('data', (chunk) => output.push(chunk));
    // Flutter may exit cleanly when asked to stop, which says nothing of the tests.
    const endStuckTestWatch = watchForStuckTest({
      reportPath,
      endTestRun: (testId) => {
        stuckTestId = testId;
        return testRun.end();
      },
    });
    flutterTest.on('close', (code) => {
      endStuckTestWatch();
      done(stuckTestId === undefined ? code ?? 1 : 1);
    });
  });
  await testRun.end();
  const report = await readReport();
  await rm(reportPath, { force: true });
  return {
    exitCode,
    report,
    stuckTestId,
    output: Buffer.concat(output),
    ...readTestReport(report, { packageFolder: process.cwd(), bundles }),
  };
}

const project = basename(process.cwd());
const startedAt = Date.now();
const loadAtStart = loadavg()[0];
const bundled = testArguments.length === 0 ? await writeTestBundles(process.cwd(), { project }) : null;
let outcome = await runFlutterTest(bundled?.targets ?? testArguments, { bundles: bundled?.bundles, isOutputHeld: bundled !== null });
let { files } = outcome;
if (bundled) {
  await bundled.remove();
  const bundledFiles = [...bundled.bundles.values()].flat();
  let suspects = bundledFiles.filter((file) => outcome.failedFiles.has(file));
  // A failure that names no file, such as a crash, could be any bundled one's.
  if (outcome.exitCode !== 0 && outcome.failedFiles.size === 0) suspects = bundledFiles;
  if (suspects.length === 0) {
    process.stdout.write(outcome.output);
  } else {
    const failedAlone = [...outcome.failedFiles].filter((file) => !bundledFiles.includes(file));
    console.log(`Running ${suspects.length + failedAlone.length} test files on their own, as the bundled run failed.`);
    const namedByBundle = outcome.failedFiles.size > 0;
    outcome = await runFlutterTest([...suspects, ...failedAlone]);
    const failedByBundling = suspects.filter((file) => !outcome.failedFiles.has(file));
    // After a crash no file is known to be at fault, so none is singled out.
    if (namedByBundle && failedByBundling.length > 0) {
      await keepUnbundled(project, failedByBundling);
      console.log(`Kept out of bundles from now on, as they pass alone:\n  ${failedByBundling.join('\n  ')}`);
    }
    files = [...new Map([...files, ...outcome.files].map((file) => [file.file, file])).values()];
  }
}
const { exitCode, report, stuckTestId } = outcome;
const endedAt = Date.now();
// The busier of the two, as the one-minute load lags behind what starts.
const load = Math.max(loadAtStart, loadavg()[0]);

if (exitCode !== 0) {
  await keepFailures(flutterTestFailures(report, process.cwd(), {
    unfinishedIds: stuckTestId === undefined ? [] : [stuckTestId],
    unfinishedError: `Had not finished after ${stuckAfterSeconds}s, so the run was stopped.`,
  }));
}
if (isTimed && files.length > 0) {
  const namesFiles = testArguments.some((argument) => argument.endsWith('.dart') || argument.startsWith('test'));
  await writeFile(join(folder, `${endedAt}-${process.pid}.json`), JSON.stringify({
    project,
    startedAt,
    endedAt,
    load,
    isWholeSuite: !namesFiles && !testArguments.some((argument) => narrowing.test(argument)),
    files,
  }));
  await forgetOldRuns(folder);
  for (const { file, ms } of files.toSorted((a, b) => b.ms - a.ms).slice(0, listedSlowest)) {
    console.log(`${(ms / 1000).toFixed(1)}s ${file}`);
  }
}
console.log(`${files.length} test files in ${Math.round((endedAt - startedAt) / 1000)}s`);
console.log(exitCode === 0 ? 'All tests passed!' : 'Some tests failed.');
await testRunSlot.close();
process.exitCode = exitCode;
