import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { mkdir, mkdtemp, rm, utimes, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { afterEach, beforeEach, test } from 'node:test';
import { isInUse, sweepBuildOutput } from './build_sweep.mjs';

const now = Date.UTC(2026, 11, 30);
const daysAgo = (days) => new Date(now - days * 24 * 60 * 60 * 1000);
const idle = async () => ({ processes: [], cwdByPid: new Map() });

let flutterRoot;
beforeEach(async () => { flutterRoot = await mkdtemp(join(tmpdir(), 'build-sweep-')); });
afterEach(() => rm(flutterRoot, { recursive: true, force: true }));

async function written(relativePath, days) {
  const path = join(flutterRoot, relativePath);
  await mkdir(dirname(path), { recursive: true });
  await writeFile(path, 'built');
  await utimes(path, daysAgo(days), daysAgo(days));
  return path;
}

const sweep = (options) => sweepBuildOutput({ flutterRoot, now, running: idle, log: () => {}, ...options });

test('removes only what nothing wrote for 3 days, in nested apps too', async () => {
  await written('notes/pubspec.yaml', 9);
  await written('suite/apps/viewer/pubspec.yaml', 9);
  const gone = [
    await written('notes/build/test_cache/build/old.cache.dill.track.dill', 4),
    await written('notes/build/old.cache.dill.track.dill', 30),
    await written('notes/build/ios/Debug-iphonesimulator/Runner.app/Runner', 3),
    await written('suite/apps/viewer/build/macos/Build/Products/Release/Viewer.app/Viewer', 100),
  ];
  const kept = [
    await written('notes/build/test_cache/build/new.cache.dill.track.dill', 2),
    await written('notes/build/ios/Release-iphoneos/Runner.app/Runner', 0),
    // One fresh file keeps the whole configuration.
    await written('notes/build/macos/Build/Products/Profile/Notes.app/Info.plist', 40),
    await written('notes/build/macos/Build/Products/Profile/Notes.app/Notes', 1),
    await written('notes/build/macos/ModuleCache.noindex/Foundation.pcm', 40),
    await written('notes/build/ios/SourcePackages/checkout', 40),
    await written('notes/build/.ios_built_source_hash', 40),
  ];

  await sweep();

  assert.deepEqual(gone.filter(existsSync), []);
  assert.deepEqual(kept.filter((path) => !existsSync(path)), []);
});

test('a dry run removes nothing and counts what it would', async () => {
  await written('notes/pubspec.yaml', 9);
  const old = await written('notes/build/old.cache.dill.track.dill', 9);
  assert.ok(await sweep({ isDryRun: true }) > 0);
  assert.ok(existsSync(old));
});

test('leaves an app alone while something uses its build', async () => {
  await written('notes/pubspec.yaml', 9);
  const old = await written('notes/build/macos/Build/Products/Debug/Notes.app/Notes', 9);
  await sweep({ running: async () => ({ processes: [{ pid: 7, command: old }], cwdByPid: new Map() }) });
  assert.ok(existsSync(old));
});

test('a deploy, test or running app marks its own package in use, no other', () => {
  const notes = '/active/Flutter/notes';
  const running = (command, cwd = '/') => ({ processes: [{ pid: 7, command }], cwdByPid: new Map([[7, cwd]]) });
  assert.ok(isInUse(notes, running('/opt/ruby /active/Flutter/workbench/deploy.rb ios', notes)));
  assert.ok(isInUse(notes, running('/sdk/bin/dartvm flutter_tools.snapshot test', `${notes}/test`)));
  assert.ok(isInUse(notes, running(`/usr/bin/xcodebuild -workspace ${notes}/macos/Runner.xcworkspace`)));
  assert.ok(isInUse(notes, running(`${notes}/build/macos/Build/Products/Debug/Notes.app/Contents/MacOS/Notes`)));
  assert.ok(!isInUse(notes, running('/bin/zsh', notes)));
  assert.ok(!isInUse(notes, running('/opt/ruby deploy.rb ios', `${notes}_archive`)));
});
