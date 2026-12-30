#!/usr/bin/env node
// Removes build output under Flutter/ that no build or test has written for a
// few days, and leaves what the next one would reuse. Run daily by launchd
// (mac/install-build-sweep.sh).
//
//   build_sweep.mjs [--dry-run]
import { existsSync } from 'node:fs';
import { lstat, readdir, rm } from 'node:fs/promises';
import { join, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import { readProcesses, readWorkingFolders } from './factory_machine.mjs';

export const unusedDays = 3;

const dayMs = 24 * 60 * 60 * 1000;

/** What builds, tests and deploys: one of these in an app's folder is using its build/. */
const buildsOrDeploys = /(?:^|\/)(?:flutter|flutter_tester|dart|dartvm|dartaotruntime|xcodebuild|swift-frontend)(?:\s|$)|flutter_tools|frontend_server|deploy\.rb/;

const entriesIn = (folder) => readdir(folder, { withFileTypes: true }).catch(() => []);

/** Every package folder under `flutterRoot` that has a build/, nested apps included. */
export async function packagesWithBuildOutput(flutterRoot, depth = 3) {
  const entries = await entriesIn(flutterRoot);
  const isPackage = entries.some(({ name }) => name === 'pubspec.yaml') && existsSync(join(flutterRoot, 'build'));
  const nested = depth === 0 ? [] : await Promise.all(entries
    .filter((entry) => entry.isDirectory() && entry.name !== 'build' && !entry.name.startsWith('.'))
    .map((entry) => packagesWithBuildOutput(join(flutterRoot, entry.name), depth - 1)));
  return [...(isPackage ? [flutterRoot] : []), ...nested.flat()];
}

/**
 * The parts of a build/ that can go one at a time, each rebuilt whole when next
 * needed: a compiled Dart kernel (one per set of --dart-define values) or one
 * configuration's products. Xcode's caches are not among them: it reads them
 * without writing, so their age says nothing.
 */
async function removableParts(build) {
  const kernels = async (folder) => (await entriesIn(folder))
    .filter((entry) => entry.isFile() && entry.name.endsWith('.dill'))
    .map((entry) => join(folder, entry.name));
  const folders = async (folder, named = /./) => (await entriesIn(folder))
    .filter((entry) => entry.isDirectory() && named.test(entry.name))
    .map((entry) => join(folder, entry.name));
  return [
    ...await kernels(build),
    ...await kernels(join(build, 'test_cache', 'build')),
    ...await folders(join(build, 'ios'), /^(Debug|Profile|Release|iphone)/),
    ...await folders(join(build, 'macos', 'Build', 'Products')),
  ];
}

/** Size on disk, and when anything inside was last written. */
async function measured(path) {
  const stats = await lstat(path);
  let bytes = stats.blocks * 512;
  if (!stats.isDirectory()) return { bytes, writtenAt: stats.mtimeMs };
  let writtenAt = 0;
  for (const name of await readdir(path)) {
    const inside = await measured(join(path, name));
    bytes += inside.bytes;
    writtenAt = Math.max(writtenAt, inside.writtenAt);
  }
  return { bytes, writtenAt: writtenAt || stats.mtimeMs };
}

/**
 * Whether a deploy, run or test is using the package's build/: a build tool
 * working in the package, or any process (a Mac app under `flutter run`) whose
 * command reaches into its build/.
 */
export function isInUse(packageFolder, { processes, cwdByPid }) {
  return processes.some(({ pid, command }) => {
    if (command.includes(join(packageFolder, 'build') + sep)) return true;
    if (!buildsOrDeploys.test(command)) return false;
    const cwd = cwdByPid.get(pid) ?? '';
    return cwd === packageFolder || cwd.startsWith(packageFolder + sep) || command.includes(packageFolder + sep);
  });
}

async function readRunning() {
  const processes = await readProcesses();
  // An empty list means ps failed, and then nothing is known to be idle.
  if (processes.length === 0) throw new Error('Could not list processes; nothing removed.');
  return { processes, cwdByPid: await readWorkingFolders(processes.map(({ pid }) => pid)) };
}

export async function sweepBuildOutput({ flutterRoot, now = Date.now(), isDryRun = false, running = readRunning, log = console.log }) {
  let removedBytes = 0;
  for (const packageFolder of await packagesWithBuildOutput(flutterRoot)) {
    const name = packageFolder.slice(flutterRoot.length + 1);
    const unused = [];
    for (const part of await removableParts(join(packageFolder, 'build'))) {
      const { bytes, writtenAt } = await measured(part);
      if (now - writtenAt >= unusedDays * dayMs) unused.push({ part, bytes });
    }
    if (unused.length === 0) continue;
    // Asked after measuring, so a build that started meanwhile is seen.
    if (isInUse(packageFolder, await running())) {
      log(`${name}: in use, left alone`);
      continue;
    }
    for (const { part, bytes } of unused) {
      if (!isDryRun) await rm(part, { recursive: true, force: true });
      removedBytes += bytes;
    }
    const gigabytes = unused.reduce((sum, { bytes }) => sum + bytes, 0) / 1024 ** 3;
    log(`${name}: ${gigabytes.toFixed(2)} GB in ${unused.length} unused parts`);
  }
  log(`${isDryRun ? 'Would remove' : 'Removed'} ${(removedBytes / 1024 ** 3).toFixed(1)} GB not written in ${unusedDays} days`);
  return removedBytes;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  console.log(new Date().toISOString());
  await sweepBuildOutput({
    flutterRoot: resolve(fileURLToPath(import.meta.url), '../../..'),
    isDryRun: process.argv.includes('--dry-run'),
  });
}
