#!/usr/bin/env node
// Lists and stops what the software factory runs on this Mac. Plain node, so it
// works while the daemon is off and starts no compiler on a loaded machine.
//
//   factory status [--json] [--disk]
//   factory sample        records the processor's load for the utilization chart
//   factory pause
//   factory stop [--all | <owner id>]
//   factory resume
//   factory hold          prints why no new work may start, if it may not
//   factory limits        prints the limits it keeps to, as JSON
import { existsSync } from 'node:fs';
import { mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import { cpus, homedir } from 'node:os';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { factoryFolder, freeDiskGB, limits, pauseFile, reasonToHold } from './factory_hold.mjs';
import { ownersOf } from './factory_inventory.mjs';
import * as machine from './factory_machine.mjs';
import { readLoadHistory, recordLoad } from './load_history.mjs';
import { testRunsUnderWay } from './test_run_slot.mjs';

const workbenchRoot = resolve(fileURLToPath(import.meta.url), '../..');
const activeRoot = resolve(workbenchRoot, '../..');
const stoppedServicesFile = join(factoryFolder, 'stopped-services.json');
const launchdDomain = `gui/${process.getuid()}`;

async function takeInventory() {
  const [processes, sessions, services, appPid] = await Promise.all(
    [machine.readProcesses(), machine.readSessions(), machine.readServices(), machine.readAppPid()],
  );
  const cwdByPid = await machine.readWorkingFolders(processes.map(({ pid }) => pid));
  return { services, appPid, processes, owners: ownersOf({ processes, sessions, services, appPid, cwdByPid, activeRoot }) };
}

async function status({ withDisk }) {
  const [{ owners, services }, simulators, gpu, free, holdReason, isPaused, testRuns] = await Promise.all(
    [takeInventory(), machine.readBootedSimulators(), machine.readGpu(), freeDiskGB(), reasonToHold(), existsSync(pauseFile), testRunsUnderWay(activeRoot)],
  );
  const load = Math.round(machine.readLoad() * 10) / 10;
  const now = Date.now();
  return {
    isPaused,
    holdReason,
    warnings: [
      ...(free < limits.freeDiskGB ? ['Disk nearly full'] : []),
    ],
    load,
    // Ends with the reading above, so the chart ends where the figure does.
    loadHistory: [...(await readLoadHistory(now)), { at: now, load }],
    coreCount: cpus().length,
    freeDiskGB: Math.round(free),
    gpu,
    services: services.loaded,
    owners: owners.map(({ pids, claudeId, ...owner }) => owner),
    simulators,
    testRuns,
    limits,
    disk: withDisk ? await machine.readDiskUse(activeRoot) : null,
  };
}

function described(report) {
  const lines = [
    `Load ${report.load} · GPU ${report.gpu.devicePercent}% · ${report.freeDiskGB} GB free`,
    ...(report.holdReason ? [report.holdReason] : []),
    '',
    ...report.owners.map(({ id, name, cpuPercent, memoryMB, processCount }) =>
      `${String(cpuPercent).padStart(4)}% ${String(memoryMB).padStart(6)} MB ${String(processCount).padStart(3)}  ${name}  [${id}]`),
    ...report.simulators.map(({ name }) => `Booted simulator: ${name}`),
    ...(report.disk ?? []).map(({ name, gigabytes, isRegenerable }) =>
      `${String(gigabytes).padStart(6)} GB  ${name}${isRegenerable ? ' (regenerable)' : ''}`),
  ];
  return lines.join('\n');
}

async function pause() {
  await mkdir(factoryFolder, { recursive: true });
  await writeFile(pauseFile, new Date().toISOString());
}

/** Never this process or what started it, so a session can run this about others. */
function ownLineage(processes) {
  const byPid = new Map(processes.map((entry) => [entry.pid, entry]));
  const lineage = new Set();
  for (let pid = process.pid; pid > 1 && !lineage.has(pid); pid = byPid.get(pid)?.ppid) lineage.add(pid);
  return lineage;
}

function signalEach(pids, signal) {
  for (const pid of pids) {
    try {
      process.kill(pid, signal);
    } catch (error) {
      if (error.code !== 'ESRCH') console.error(`Could not stop ${pid}: ${error.message}`);
    }
  }
}

async function endOwners(owners, spared) {
  for (const { claudeId } of owners) {
    if (claudeId) await machine.printed(machine.claude, ['stop', claudeId]);
  }
  const pids = owners.flatMap((owner) => owner.pids).filter((pid) => !spared.has(pid));
  signalEach(pids, 'SIGTERM');
  if (pids.length > 0) await new Promise((done) => setTimeout(done, 5000));
  signalEach(pids, 'SIGKILL');
}

/** Has the daemon drop its queue and end its runs, so that nothing starts after the kill. */
async function clearDaemonWork() {
  const env = await readFile(join(workbenchRoot, '.env'), 'utf8').catch(() => '');
  const value = (name) => new RegExp(`^${name}=["']?([^"'\\n]*)`, 'm').exec(env)?.[1];
  const send = (method, path, body) => fetch(`http://127.0.0.1:${value('SERVER_PORT') || 8787}${path}`, {
    method,
    headers: { authorization: `Bearer ${value('SERVER_PASSWORD')}`, 'content-type': 'application/json' },
    body: body && JSON.stringify(body),
    signal: AbortSignal.timeout(20_000),
  });
  try {
    const queue = await (await send('GET', '/deploy/queue')).json();
    for (const { id } of queue.waiting ?? []) await send('DELETE', `/deploy/queue/${id}`);
    for (const { id } of [queue.active ?? []].flat()) await send('DELETE', `/jobs/${id}/cancel`);
    const { runs = [] } = await (await send('GET', '/runs')).json();
    for (const { projectId, deviceKey } of runs) await send('POST', '/runs/stop', { projectId, deviceKey });
  } catch {
    // The daemon is off or stuck; its processes are ended below all the same.
  }
}

/** One owner, or every stoppable one; resolves to what survived. */
async function stop(target) {
  const isWhole = !target || target === '--all';
  if (isWhole) {
    await pause();
    await clearDaemonWork();
  }
  const before = await takeInventory();
  const spared = ownLineage(before.processes);
  const chosen = before.owners.filter((owner) => isWhole ? owner.stoppable : owner.id === target && owner.stoppable);
  if (!isWhole && chosen.length === 0) throw new Error(`Nothing stoppable is called ${target}. See factory status.`);
  await endOwners(chosen, spared);
  if (isWhole) {
    for (const { udid } of await machine.readBootedSimulators()) await machine.printed('/usr/bin/xcrun', ['simctl', 'shutdown', udid]);
  }
  if (target === '--all') await stopServices(before, spared);
  const after = await takeInventory();
  return after.owners.filter((owner) => isWhole
    ? owner.stoppable || (target === '--all' && owner.kind === 'service')
    : owner.id === target);
}

async function stopServices({ services, appPid }, spared) {
  const earlier = JSON.parse(await readFile(stoppedServicesFile, 'utf8').catch(() => '{"services":[]}'));
  await writeFile(stoppedServicesFile, JSON.stringify({
    services: [...new Set([...earlier.services, ...services.loaded])],
    hadApp: earlier.hadApp || Boolean(appPid),
  }));
  if (appPid && !spared.has(appPid)) signalEach([appPid], 'SIGTERM');
  // The daemon last: the Factory tab may be what asked for this.
  for (const name of ['launcher', 'daemon']) {
    if (services.loaded.includes(name)) await machine.printed('/bin/launchctl', ['bootout', `${launchdDomain}/${machine.serviceLabels[name]}`]);
  }
}

async function resume() {
  await rm(pauseFile, { force: true });
  const stopped = JSON.parse(await readFile(stoppedServicesFile, 'utf8').catch(() => '{"services":[]}'));
  const { loaded } = await machine.readServices();
  for (const name of stopped.services.filter((service) => !loaded.includes(service))) {
    const plist = join(homedir(), 'Library/LaunchAgents', `${machine.serviceLabels[name]}.plist`);
    await machine.printed('/bin/launchctl', ['bootstrap', launchdDomain, plist]);
    console.log(`Started ${machine.serviceLabels[name]}`);
  }
  if (stopped.hadApp) await machine.printed('/usr/bin/open', ['-g', '-a', 'workbench']);
  await rm(stoppedServicesFile, { force: true });
}

const [verb, ...rest] = process.argv.slice(2);
if (verb === 'sample') {
  await recordLoad(Math.round(machine.readLoad() * 10) / 10, Date.now());
} else if (verb === 'status') {
  const report = await status({ withDisk: rest.includes('--disk') });
  console.log(rest.includes('--json') ? JSON.stringify(report) : described(report));
} else if (verb === 'pause') {
  await pause();
  console.log('Paused. Work under way finishes; nothing new starts.');
} else if (verb === 'stop') {
  const survivors = await stop(rest[0]);
  if (survivors.length === 0) console.log('Stopped.');
  else {
    console.log(`Still running: ${survivors.map(({ name, processCount }) => `${name} (${processCount})`).join(', ')}`);
    process.exitCode = 1;
  }
} else if (verb === 'resume') {
  await resume();
  console.log('Resumed.');
} else if (verb === 'hold') {
  const reason = await reasonToHold();
  if (reason) console.log(reason);
} else if (verb === 'limits') {
  console.log(JSON.stringify(limits));
} else {
  console.error('Usage: factory status [--json] [--disk] | sample | pause | stop [--all | <owner id>] | resume | hold | limits');
  process.exitCode = 2;
}
