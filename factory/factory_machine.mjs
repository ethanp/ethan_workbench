// What this Mac is running and holding, for the factory inventory.
import { execFile } from 'node:child_process';
import { existsSync } from 'node:fs';
import { homedir, loadavg, tmpdir } from 'node:os';
import { join } from 'node:path';
import { promisify } from 'node:util';
import { packagesWithBuildOutput } from './build_sweep.mjs';

const run = promisify(execFile);

export const claude = existsSync(join(homedir(), '.local/bin/claude')) ? join(homedir(), '.local/bin/claude') : 'claude';

export const serviceLabels = {
  daemon: 'com.ethan.workbench.daemon',
  launcher: 'com.ethan.feedback-sessions',
};

/** What a command printed, or `otherwise` when it failed: one unreadable source never hides the rest. */
export const printed = async (command, args, otherwise = '') => {
  try {
    return (await run(command, args, { maxBuffer: 64 * 1024 * 1024, timeout: 60_000 })).stdout;
  } catch (error) {
    // lsof and du exit nonzero and still print what they could read.
    return error.stdout || otherwise;
  }
};

export async function readProcesses() {
  const listed = await printed('/bin/ps', ['-axww', '-o', 'pid=,ppid=,%cpu=,rss=,command=']);
  return listed.split('\n').flatMap((line) => {
    const fields = /^\s*(\d+)\s+(\d+)\s+([\d.]+)\s+(\d+)\s+(.*)$/.exec(line);
    if (!fields) return [];
    const [, pid, ppid, cpuPercent, rssKB, command] = fields;
    return [{ pid: Number(pid), ppid: Number(ppid), cpuPercent: Number(cpuPercent), rssKB: Number(rssKB), command }];
  });
}

export async function readSessions() {
  return JSON.parse(await printed(claude, ['agents', '--json'], '[]')).filter(({ pid }) => pid);
}

/** The pid of each launchd job that is loaded and running, and which are loaded at all. */
export async function readServices() {
  const listed = (await printed('/bin/launchctl', ['list'])).split('\n').map((line) => line.split('\t'));
  const services = { loaded: [] };
  for (const [name, label] of Object.entries(serviceLabels)) {
    const row = listed.find((fields) => fields[2] === label);
    if (!row) continue;
    services.loaded.push(name);
    if (row[0] !== '-') services[name] = Number(row[0]);
  }
  return services;
}

export const readAppPid = async () => Number((await printed('/usr/bin/pgrep', ['-x', 'workbench'])).split('\n')[0]) || null;

export async function readWorkingFolders(pids) {
  const folders = new Map();
  if (pids.length === 0) return folders;
  let pid;
  for (const line of (await printed('/usr/sbin/lsof', ['-a', '-d', 'cwd', '-Fpn', '-p', pids.join(',')])).split('\n')) {
    if (line.startsWith('p')) pid = Number(line.slice(1));
    else if (line.startsWith('n')) folders.set(pid, line.slice(1));
  }
  return folders;
}

export async function readBootedSimulators() {
  const listed = JSON.parse(await printed('/usr/bin/xcrun', ['simctl', 'list', 'devices', 'booted', '-j'], '{"devices":{}}'));
  return Object.values(listed.devices).flat().map(({ name, udid }) => ({ name, udid }));
}

/** Each app's share of the GPU over a second, above 1%, and the whole device's. */
export async function readGpu() {
  const spent = async () => {
    const totals = new Map();
    let creator;
    for (const line of (await printed('/usr/sbin/ioreg', ['-r', '-c', 'IOAccelerator', '-l', '-w0'])).split('\n')) {
      creator = /"IOUserClientCreator" = "pid \d+, ([^"]*)"/.exec(line)?.[1] ?? creator;
      if (!creator || !line.includes('accumulatedGPUTime')) continue;
      for (const [, nanoseconds] of line.matchAll(/"accumulatedGPUTime"=(\d+)/g)) {
        totals.set(creator, (totals.get(creator) ?? 0) + Number(nanoseconds));
      }
    }
    return totals;
  };
  const before = await spent();
  const startedAt = Date.now();
  await new Promise((done) => setTimeout(done, 1000));
  const after = await spent();
  const elapsedNanoseconds = (Date.now() - startedAt) * 1e6;
  const device = /"Device Utilization %"=(\d+)/.exec(await printed('/usr/sbin/ioreg', ['-r', '-d', '1', '-c', 'IOAccelerator']));
  return {
    devicePercent: device ? Number(device[1]) : null,
    apps: [...after]
      .map(([name, total]) => ({ name, percent: Math.round(((total - (before.get(name) ?? 0)) / elapsedNanoseconds) * 100) }))
      .filter(({ percent }) => percent > 1)
      .sort((left, right) => right.percent - left.percent),
  };
}

export const readLoad = () => loadavg()[0];

/**
 * What the factory keeps on disk, largest first. `isRegenerable` is what a build
 * or a download makes again. Feedback copies hold work, and are mostly clones
 * that take less than their size.
 */
export async function readDiskUse(activeRoot) {
  const temporary = tmpdir().replace(/\/$/, '');
  const groups = [
    { name: 'Build output', isRegenerable: true, paths: (await packagesWithBuildOutput(join(activeRoot, 'Flutter'))).map((app) => join(app, 'build')) },
    { name: 'Xcode derived data', isRegenerable: true, paths: [join(homedir(), 'Library/Developer/Xcode/DerivedData')] },
    { name: 'Temporary files', isRegenerable: false, paths: [temporary] },
    { name: 'Feedback copies', isRegenerable: false, paths: [join(activeRoot, '.feedback_copies')] },
  ];
  const sizes = await Promise.all(groups.map(async ({ name, isRegenerable, paths }) => {
    const present = paths.filter((path) => existsSync(path));
    const listed = present.length === 0 ? '' : await printed('/usr/bin/du', ['-sk', ...present]);
    const kilobytes = listed.split('\n').reduce((sum, line) => sum + (Number.parseInt(line, 10) || 0), 0);
    return { name, isRegenerable, gigabytes: Math.round((kilobytes / 1024 ** 2) * 10) / 10 };
  }));
  const runtimes = JSON.parse(await printed('/usr/bin/xcrun', ['simctl', 'runtime', 'list', '-j'], '{}'));
  sizes.push({
    name: 'Simulator runtimes',
    isRegenerable: true,
    gigabytes: Math.round(Object.values(runtimes).reduce((sum, { sizeBytes }) => sum + sizeBytes, 0) / 1024 ** 3 * 10) / 10,
  });
  return sizes.sort((left, right) => right.gigabytes - left.gigabytes);
}
