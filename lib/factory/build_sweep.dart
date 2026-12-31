import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as path;

import 'factory_machine.dart';

/// Build output no build or test has written for this long is removed.
const unusedDays = 3;

/// What builds, tests and deploys: one of these in an app's folder is using its
/// build/.
final _buildsOrDeploys = RegExp(
  r'(?:^|/)(?:flutter|flutter_tester|dart|dartvm|dartaotruntime|xcodebuild|swift-frontend)(?:\s|$)|flutter_tools|frontend_server|deploy\.rb',
);

List<FileSystemEntity> _entriesIn(String folder) {
  try {
    return Directory(folder).listSync(followLinks: false);
  } on FileSystemException {
    return const [];
  }
}

/// Every package folder under [flutterRoot] that has a build/, nested apps
/// included.
List<String> packagesWithBuildOutput(String flutterRoot, {int depth = 3}) {
  final List<FileSystemEntity> entries = _entriesIn(flutterRoot);
  final bool isPackage =
      entries.any((entry) => path.basename(entry.path) == 'pubspec.yaml') &&
      Directory(path.join(flutterRoot, 'build')).existsSync();
  return [
    if (isPackage) flutterRoot,
    if (depth > 0)
      for (final folder in entries.whereType<Directory>())
        if (path.basename(folder.path) != 'build' &&
            !path.basename(folder.path).startsWith('.'))
          ...packagesWithBuildOutput(folder.path, depth: depth - 1),
  ];
}

/// The parts of a build/ that can go one at a time, each rebuilt whole when
/// next needed: a compiled Dart kernel (one per set of --dart-define values) or
/// one configuration's products. Xcode's caches are not among them: it reads
/// them without writing, so their age says nothing.
List<String> _removableParts(String build) {
  Iterable<String> kernels(String folder) =>
      _entriesIn(folder)
          .whereType<File>()
          .map((file) => file.path)
          .where((file) => file.endsWith('.dill'));
  Iterable<String> folders(String folder, [Pattern named = '']) =>
      _entriesIn(folder)
          .whereType<Directory>()
          .map((part) => part.path)
          .where((part) => path.basename(part).startsWith(named));
  return [
    ...kernels(build),
    ...kernels(path.join(build, 'test_cache', 'build')),
    ...folders(path.join(build, 'ios'), RegExp('Debug|Profile|Release|iphone')),
    ...folders(path.join(build, 'macos', 'Build', 'Products')),
  ];
}

/// Size, and when anything inside was last written.
class const _Measured(final int bytes, final DateTime? writtenAt) {
  factory of(String target) {
    if (FileSystemEntity.typeSync(target, followLinks: false) !=
        FileSystemEntityType.directory) {
      if (FileSystemEntity.isLinkSync(target)) return const _Measured(0, null);
      final FileStat stats = FileStat.statSync(target);
      return _Measured(stats.size, stats.modified);
    }
    var bytes = 0;
    DateTime? writtenAt;
    for (final entry in _entriesIn(target)) {
      final inside = _Measured.of(entry.path);
      bytes += inside.bytes;
      final DateTime? written = inside.writtenAt;
      if (written != null && (writtenAt?.isBefore(written) ?? true)) {
        writtenAt = written;
      }
    }
    return _Measured(bytes, writtenAt ?? FileStat.statSync(target).modified);
  }
}

/// Removes build output under `Flutter/` that nothing has written for
/// [unusedDays] days, and leaves what the next build would reuse. Run daily by
/// launchd (`factory/mac/install-build-sweep.sh`).
class const BuildSweep(
  final String flutterRoot, {
  required final Future<
    ({List<MacProcess> processes, Map<int, String> workingFolders})
  >
  Function()
  running,
  final void Function(String line) log = print,
}) {
  static Future<({List<MacProcess> processes, Map<int, String> workingFolders})>
  runningOnThisMac() async {
    const machine = FactoryMachine();
    final List<MacProcess> processes = await machine.processes();
    // An empty list means ps failed, and then nothing is known to be idle.
    if (processes.isEmpty) {
      throw const ProcessException(
        'ps',
        [],
        'Could not list processes; nothing removed.',
      );
    }
    return (
      processes: processes,
      workingFolders: await machine.workingFolders([
        for (final process in processes) process.pid,
      ]),
    );
  }

  /// Whether a deploy, run or test is using the package's build/: a build tool
  /// working in the package, or any process (a Mac app under `flutter run`)
  /// whose command reaches into its build/.
  static bool isInUse(
    String packageFolder, {
    required List<MacProcess> processes,
    required Map<int, String> workingFolders,
  }) => processes.any((process) {
    final String command = process.command;
    if (command.contains('${path.join(packageFolder, 'build')}/')) return true;
    if (!_buildsOrDeploys.hasMatch(command)) return false;
    final String workingFolder = workingFolders[process.pid] ?? '';
    return workingFolder == packageFolder ||
        workingFolder.startsWith('$packageFolder/') ||
        command.contains('$packageFolder/');
  });

  /// The bytes removed, or that a dry run would remove.
  Future<int> sweep({DateTime? now, bool isDryRun = false}) async {
    final DateTime latestUnused = (now ?? DateTime.now()).subtract(
      const Duration(days: unusedDays),
    );
    String gigabytes(int bytes, int digits) =>
        (bytes / pow(1024, 3)).toStringAsFixed(digits);
    var removedBytes = 0;
    for (final packageFolder in packagesWithBuildOutput(flutterRoot)) {
      final String name = path.relative(packageFolder, from: flutterRoot);
      final unused = <(String, int)>[];
      for (final part in _removableParts(path.join(packageFolder, 'build'))) {
        final measured = _Measured.of(part);
        if (!(measured.writtenAt?.isAfter(latestUnused) ?? false)) {
          unused.add((part, measured.bytes));
        }
      }
      if (unused.isEmpty) continue;
      // Asked after measuring, so a build that started meanwhile is seen.
      final state = await running();
      if (isInUse(
        packageFolder,
        processes: state.processes,
        workingFolders: state.workingFolders,
      )) {
        log('$name: in use, left alone');
        continue;
      }
      var unusedBytes = 0;
      for (final (part, bytes) in unused) {
        if (!isDryRun) {
          Directory(part).existsSync()
              ? Directory(part).deleteSync(recursive: true)
              : File(part).deleteSync();
        }
        unusedBytes += bytes;
      }
      removedBytes += unusedBytes;
      log(
        '$name: ${gigabytes(unusedBytes, 2)} GB in ${unused.length} unused parts',
      );
    }
    log(
      '${isDryRun ? 'Would remove' : 'Removed'} ${gigabytes(removedBytes, 1)} '
      'GB not written in $unusedDays days',
    );
    return removedBytes;
  }
}
