import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'factory_report.dart';
import 'release_train.dart';

/// Runs `factory/factory.mjs`, the one place that knows what the factory runs.
class const FactoryCommand(final String workbenchRoot) {
  /// Why no new work may start, or null. A script that cannot run holds
  /// nothing: deploys must not depend on node being well.
  Future<String?> reasonNotToStart() async {
    try {
      final String printed = (await _run(['hold'])).trim();
      return printed.isEmpty ? null : printed;
    } on ProcessException {
      return null;
    }
  }

  Future<FactoryReport> report() async =>
      FactoryReport.fromJson(await rawReport());

  Future<Map<String, dynamic>> rawReport() async =>
      jsonDecode(await _run(['status', '--json'])) as Map<String, dynamic>;

  Future<Map<String, dynamic>> rawReleaseTrain() async =>
      jsonDecode(await _run(['train'])) as Map<String, dynamic>;

  Future<ReleaseTrain> releaseTrain() async =>
      ReleaseTrain.fromJson(await rawReleaseTrain());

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
