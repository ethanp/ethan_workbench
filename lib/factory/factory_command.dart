import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as path;

import '../release_train/release_train_state.dart';
import 'factory_hold.dart';
import 'factory_report.dart';
import 'release_train.dart';

/// Runs `factory/factory.mjs`, the one place that knows what the factory runs.
class const FactoryCommand(final String workbenchRoot) {
  /// Why no new work may start, or null.
  Future<String?> reasonNotToStart() => FactoryHold(workbenchRoot).reason();

  Future<FactoryReport> report() async =>
      FactoryReport.fromJson(await rawReport());

  Future<Map<String, dynamic>> rawReport() async {
    final (String status, Map<String, dynamic> releaseTrain) = await (
      _run(['status', '--json']),
      rawReleaseTrain(),
    ).wait;
    return {
      ...jsonDecode(status) as Map<String, dynamic>,
      'releaseTrain': releaseTrain,
    };
  }

  /// Read on another isolate: it reads every kept test time.
  Future<Map<String, dynamic>> rawReleaseTrain() {
    final String codeRoot = path.dirname(path.dirname(workbenchRoot));
    return Isolate.run(() => releaseTrainState(codeRoot));
  }

  Future<ReleaseTrain> releaseTrain() async =>
      ReleaseTrain.fromJson(await rawReleaseTrain());

  /// Adds the processor's load now to the history the report carries.
  Future<void> recordLoad() => _run(['sample']);

  Future<void> pause() => _run(['pause']);

  Future<void> resume() => _run(['resume']);

  /// Stops one owner, or every stoppable one without [ownerId]. Throws with
  /// what survived.
  Future<void> stop({String? ownerId}) => _run(['stop', ?ownerId]);

  Future<String> _run(List<String> arguments) async {
    final ProcessResult factoryRun = await Process.run(
      '/opt/homebrew/bin/node',
      [path.join(workbenchRoot, 'factory', 'factory.mjs'), ...arguments],
    );
    if (factoryRun.exitCode != 0) {
      throw ProcessException(
        'factory',
        arguments,
        '${factoryRun.stdout}${factoryRun.stderr}'.trim(),
        factoryRun.exitCode,
      );
    }
    return factoryRun.stdout as String;
  }
}
