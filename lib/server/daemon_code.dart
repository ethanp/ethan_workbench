import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../projects/dart_import_reachability.dart';
import '../projects/deploy_source_hasher.dart';
import '../projects/local_path_dependency_closure.dart';

/// The code the workbench daemon runs. It runs from the checkout's source, so
/// an edit there takes effect the next time it starts.
class const DaemonCode(
  /// The workbench package.
  final String packageRoot,
) {
  static const _entryFile = 'bin/workbench_daemon.dart';

  /// Several times what a compile from nothing takes, so only a hang reaches it.
  static const _compileLimit = Duration(minutes: 5);

  /// Whether one of [changedFiles], absolute paths, is compiled into the
  /// daemon or says which packages are. A deleted file does not count by
  /// itself: whatever imported it changed with it.
  Future<bool> runsAnyOf(Iterable<String> changedFiles) async {
    final List<String> sharedPackageRoots = await LocalPathDependencyClosure(
      packageRoot,
    ).resolve();
    final Set<String>? importedFiles = await DartImportReachability(
      appPackageRoot: packageRoot,
      localDependencyRoots: sharedPackageRoots,
      hashMemo: DeploySourceHashMemo(),
    ).reachableFrom([path.join(packageRoot, _entryFile)]);
    if (importedFiles == null) {
      throw StateError('$packageRoot has no package config: run pub get.');
    }
    final Set<String> manifests = {
      path.join(packageRoot, 'pubspec.lock'),
      for (final root in [packageRoot, ...sharedPackageRoots])
        path.join(root, 'pubspec.yaml'),
    };
    return changedFiles.any(
      (file) => importedFiles.contains(file) || manifests.contains(file),
    );
  }

  /// Compiles the daemon as it would start now, uncommitted edits included,
  /// when its source has changed since its last build. Passes on each line the
  /// build says. Resolves to the last of them when it cannot compile, and to
  /// null when the daemon would start.
  Future<String?> compileProblem({
    void Function(String line)? onCompilerLine,
  }) async {
    final Process build = await Process.start('/bin/bash', [
      path.join(packageRoot, 'scripts', 'workbench-daemon'),
      '--build',
    ]);
    final compilerLines = <String>[];
    final Future<void> isSaidInFull = Future.wait([
      for (final output in [build.stdout, build.stderr])
        output.transform(utf8.decoder).transform(const LineSplitter()).forEach((
          line,
        ) {
          compilerLines.add(line);
          onCompilerLine?.call(line);
        }),
    ]);
    var isOverLimit = false;
    final int exitCode = await build.exitCode.timeout(
      _compileLimit,
      onTimeout: () {
        isOverLimit = true;
        build.kill(ProcessSignal.sigkill);
        return build.exitCode;
      },
    );
    // What the script started holds the pipes open after it is killed.
    if (isOverLimit) {
      return 'Compiling it took over ${_compileLimit.inMinutes} minutes.';
    }
    await isSaidInFull;
    if (exitCode == 0) return null;
    return compilerLines.reversed.take(20).toList().reversed.join('\n');
  }
}
