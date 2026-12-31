import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../projects/dart_import_reachability.dart';
import '../projects/deploy_source_hasher.dart';
import '../projects/local_path_dependency_closure.dart';
import '../tooling/homebrew_flutter.dart';

/// The code the workbench daemon runs. It runs from the checkout's source, so
/// an edit there takes effect the next time it starts.
class const DaemonCode(
  /// The workbench package.
  final String packageRoot,
) {
  static const _entryFile = 'tool/workbench_daemon_harness.dart';

  /// Makes the entry file compile everything and start nothing.
  static const compileOnlyDefine = 'WORKBENCH_COMPILE_ONLY';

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

  /// Compiles the daemon as it would start now, uncommitted edits included.
  /// Resolves to what the compiler said when it cannot, and to null when the
  /// daemon would start.
  Future<String?> compileProblem() async {
    final Process compile = await Process.start(HomebrewFlutter.executable, [
      'test',
      _entryFile,
      '--dart-define=$compileOnlyDefine=true',
      '--no-test-assets',
      '--reporter',
      'failures-only',
    ], workingDirectory: packageRoot);
    final Future<String> output = utf8.decodeStream(compile.stdout);
    final Future<String> errors = utf8.decodeStream(compile.stderr);
    var isOverLimit = false;
    final int exitCode = await compile.exitCode.timeout(
      _compileLimit,
      onTimeout: () {
        isOverLimit = true;
        compile.kill(ProcessSignal.sigkill);
        return compile.exitCode;
      },
    );
    if (isOverLimit) {
      return 'Compiling it took over ${_compileLimit.inMinutes} minutes.';
    }
    if (exitCode == 0) return null;
    final List<String> said = const LineSplitter().convert(
      '${await output}${await errors}',
    );
    return said.reversed.take(20).toList().reversed.join('\n');
  }
}
