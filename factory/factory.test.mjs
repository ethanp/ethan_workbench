import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdir, mkdtemp, rm, symlink, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { reasonToHold } from './factory_hold.mjs';
import { ownersOf } from './factory_inventory.mjs';
import { readLoadHistory, recordLoad } from './load_history.mjs';
import { takeTestRunSlot, testRunsUnderWay } from './test_run_slot.mjs';

const running = (pid, ppid, command, cpuPercent = 1) => ({ pid, ppid, command, cpuPercent, rssKB: 1024 });

const owners = ownersOf({
  activeRoot: '/Active',
  services: { daemon: 30 },
  appPid: 40,
  sessions: [
    { pid: 10, kind: 'interactive', sessionId: 'mine', name: 'Mine' },
    { pid: 20, kind: 'background', id: 'aaaa1111', name: 'Feedback aaaa1111' },
  ],
  processes: [
    running(10, 1, 'claude'),
    running(11, 10, '/bin/flutter_tester --x'),
    running(20, 1, 'claude bg-spare'),
    running(21, 20, '/bin/dartaotruntime frontend_server', 90),
    running(30, 1, 'dartvm flutter_tools test daemon'),
    running(31, 30, 'ruby deploy.rb books'),
    running(32, 31, 'xcodebuild -workspace'),
    running(40, 1, '/Applications/workbench.app/Contents/MacOS/workbench'),
    running(50, 1, '/bin/flutter_tester --packages=/Active/.feedback_copies/copy_bbbb2222/x'),
    running(51, 1, '/bin/flutter_tester --elsewhere'),
    running(52, 1, '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'),
  ],
  cwdByPid: new Map([[51, '/Users/someone/other']]),
});
const pidsOf = (id) => owners.find((owner) => owner.id === id)?.pids.toSorted();

test('each process goes to the session or service whose tree it is in', () => {
  assert.deepEqual(pidsOf('session:mine'), [10, 11]);
  assert.deepEqual(pidsOf('session:aaaa1111'), [20, 21]);
  assert.deepEqual(pidsOf('jobs'), [31, 32]);
  assert.deepEqual(pidsOf('service:daemon'), [30]);
  assert.deepEqual(pidsOf('service:app'), [40]);
});

test('a build tool left behind under Active/ is unowned, and names its feedback', () => {
  assert.deepEqual(pidsOf('unowned:bbbb2222'), [50]);
  assert.equal(owners.flatMap(({ pids }) => pids).some((pid) => pid === 51 || pid === 52), false);
});

test('only background sessions, daemon jobs and leftovers are stopped', () => {
  assert.deepEqual(owners.filter(({ stoppable }) => stoppable).map(({ id }) => id).sort(), ['jobs', 'session:aaaa1111', 'unowned:bbbb2222']);
});

test('the load history keeps the past 3 hours, oldest first', async () => {
  const folder = await mkdtemp(join(tmpdir(), 'load-history-'));
  try {
    const file = join(folder, 'nested', 'load-history.json');
    const hour = 60 * 60_000;
    assert.deepEqual(await readLoadHistory(10 * hour, file), []);
    await recordLoad(2, 6 * hour, file);
    await recordLoad(5, 8 * hour, file);
    await recordLoad(9, 10 * hour, file);
    assert.deepEqual(await readLoadHistory(10 * hour, file), [{ at: 8 * hour, load: 5 }, { at: 10 * hour, load: 9 }]);
    assert.deepEqual(await readLoadHistory(12 * hour, file), [{ at: 10 * hour, load: 9 }]);
  } finally {
    await rm(folder, { recursive: true, force: true });
  }
});

test('new work is held while paused or short of disk', async () => {
  assert.match(await reasonToHold({ isPaused: true, freeGB: 100 }), /paused/);
  assert.match(await reasonToHold({ isPaused: false, freeGB: 3 }), /3 GB/);
  assert.equal(await reasonToHold({ isPaused: false, freeGB: 100 }), null);
});

test('a test run waits while every slot is taken', async () => {
  const folder = await mkdtemp(join(tmpdir(), 'factory_slots_'));
  const options = { folder, slots: 1, retryMs: 10, log: () => {} };
  const first = await takeTestRunSlot(options);
  let second;
  const waiting = takeTestRunSlot(options).then((handle) => { second = handle; });
  await new Promise((done) => setTimeout(done, 50));
  assert.equal(second, undefined);
  await first.close();
  await waiting;
  await second.close();
  await rm(folder, { recursive: true });
});

test('the train never waits for a slot, and sessions get one fewer while it tests', async () => {
  const folder = await mkdtemp(join(tmpdir(), 'factory_slots_'));
  const options = { folder, slots: 2, retryMs: 10, log: () => {} };
  const trainRuns = await Promise.all([1, 2].map(() => takeTestRunSlot({ ...options, isForTrain: true })));
  const first = await takeTestRunSlot(options);
  let second;
  const waiting = takeTestRunSlot(options).then((handle) => { second = handle; });
  await new Promise((done) => setTimeout(done, 50));
  assert.equal(second, undefined);
  await Promise.all(trainRuns.map((handle) => handle.close()));
  await waiting;
  await Promise.all([first.close(), second.close()]);
  await rm(folder, { recursive: true });
});

test('each test run says whether it holds a slot or waits, and for which items', async () => {
  const activeRoot = await mkdtemp(join(tmpdir(), 'factory_runs_'));
  const folder = join(activeRoot, 'factory');
  const copies = join(activeRoot, '.feedback_copies');
  await mkdir(join(copies, 'copy_aaaa1111'), { recursive: true });
  await symlink('copy_aaaa1111', join(copies, 'aaaa1111'));
  const options = { folder, slots: 1, retryMs: 10, log: () => {} };
  const inCopy = join(copies, 'copy_aaaa1111/Flutter/workbench');
  const held = await takeTestRunSlot({ ...options, runFolder: activeRoot });
  const waiting = takeTestRunSlot({ ...options, runFolder: inCopy });
  await new Promise((done) => setTimeout(done, 50));
  const byWaiting = (runs) => runs.toSorted((left, right) => Number(left.isWaiting) - Number(right.isWaiting));
  assert.deepEqual(byWaiting(await testRunsUnderWay(activeRoot, folder)), [
    { feedbackIds: [], isWaiting: false },
    { feedbackIds: ['aaaa1111'], isWaiting: true },
  ]);

  await held.close();
  const next = await waiting;
  assert.deepEqual(await testRunsUnderWay(activeRoot, folder), [{ feedbackIds: ['aaaa1111'], isWaiting: false }]);
  await next.close();
  assert.deepEqual(await testRunsUnderWay(activeRoot, folder), []);

  // What a killed run leaves behind.
  const gone = spawnSync(process.execPath, ['-e', '']).pid;
  await writeFile(join(folder, 'test-runs', 'left.json'), JSON.stringify({ pid: gone, copy: null, isWaiting: false }));
  assert.deepEqual(await testRunsUnderWay(activeRoot, folder), []);
  await rm(activeRoot, { recursive: true });
});
