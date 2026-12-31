import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/factory/build_sweep.dart';
import 'package:workbench/factory/factory_machine.dart';

void main() {
  final now = DateTime.utc(2026, 11, 30);
  late Directory flutterRoot;

  setUp(() async {
    flutterRoot = await Directory.systemTemp.createTemp('build-sweep-');
  });
  tearDown(() => flutterRoot.delete(recursive: true));

  File written(String relativePath, int daysAgo) {
    final file = File(path.join(flutterRoot.path, relativePath))
      ..createSync(recursive: true)
      ..writeAsStringSync('built');
    file.setLastModifiedSync(now.subtract(Duration(days: daysAgo)));
    return file;
  }

  Future<int> sweep({bool isDryRun = false, MacProcess? running}) => BuildSweep(
    flutterRoot.path,
    running: () async =>
        (processes: [?running], workingFolders: <int, String>{}),
    log: (_) {},
  ).sweep(now: now, isDryRun: isDryRun);

  test(
    'removes only what nothing wrote for 3 days, in nested apps too',
    () async {
      written('notes/pubspec.yaml', 9);
      written('suite/apps/viewer/pubspec.yaml', 9);
      final gone = [
        written('notes/build/test_cache/build/old.cache.dill.track.dill', 4),
        written('notes/build/old.cache.dill.track.dill', 30),
        written('notes/build/ios/Debug-iphonesimulator/Runner.app/Runner', 3),
        written(
          'suite/apps/viewer/build/macos/Build/Products/Release/Viewer.app/Viewer',
          100,
        ),
      ];
      final kept = [
        written('notes/build/test_cache/build/new.cache.dill.track.dill', 2),
        written('notes/build/ios/Release-iphoneos/Runner.app/Runner', 0),
        // One fresh file keeps the whole configuration.
        written(
          'notes/build/macos/Build/Products/Profile/Notes.app/Info.plist',
          40,
        ),
        written('notes/build/macos/Build/Products/Profile/Notes.app/Notes', 1),
        written('notes/build/macos/ModuleCache.noindex/Foundation.pcm', 40),
        written('notes/build/ios/SourcePackages/checkout', 40),
        written('notes/build/.ios_built_source_hash', 40),
      ];

      await sweep();

      expect(gone.where((file) => file.existsSync()), isEmpty);
      expect(kept.where((file) => !file.existsSync()), isEmpty);
    },
  );

  test('a dry run removes nothing and counts what it would', () async {
    written('notes/pubspec.yaml', 9);
    final File old = written('notes/build/old.cache.dill.track.dill', 9);
    expect(await sweep(isDryRun: true), greaterThan(0));
    expect(old.existsSync(), isTrue);
  });

  test('leaves an app alone while something uses its build', () async {
    written('notes/pubspec.yaml', 9);
    final File old = written(
      'notes/build/macos/Build/Products/Debug/Notes.app/Notes',
      9,
    );
    await sweep(
      running: MacProcess(
        pid: 7,
        parentPid: 1,
        cpuPercent: 0,
        memoryKB: 1,
        command: old.path,
      ),
    );
    expect(old.existsSync(), isTrue);
  });

  test('a deploy, test or running app marks its own package in use, no '
      'other', () {
    const notes = '/active/Flutter/notes';
    bool isInUse(String command, [String workingFolder = '/']) =>
        BuildSweep.isInUse(
          notes,
          processes: [
            MacProcess(
              pid: 7,
              parentPid: 1,
              cpuPercent: 0,
              memoryKB: 1,
              command: command,
            ),
          ],
          workingFolders: {7: workingFolder},
        );
    expect(
      isInUse('/opt/ruby /active/Flutter/workbench/deploy.rb ios', notes),
      isTrue,
    );
    expect(
      isInUse('/sdk/bin/dartvm flutter_tools.snapshot test', '$notes/test'),
      isTrue,
    );
    expect(
      isInUse('/usr/bin/xcodebuild -workspace $notes/macos/Runner.xcworkspace'),
      isTrue,
    );
    expect(
      isInUse('$notes/build/macos/Build/Products/Debug/Notes.app/Notes'),
      isTrue,
    );
    expect(isInUse('/bin/zsh', notes), isFalse);
    expect(isInUse('/opt/ruby deploy.rb ios', '${notes}_archive'), isFalse);
  });
}
