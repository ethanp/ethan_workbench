import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../feedback_service/feedback_service_client.dart';
import '../server/daemon_code.dart';
import 'finishing_steps.dart';
import 'shipped_change.dart';

/// [FinishingSteps] through the scripts under `Active/`.
class MacFinishingSteps({
  /// `Active/`.
  required final String codeRoot,
  required final FeedbackServiceClient feedbackService,
  required final void Function(String line) log,
}) implements FinishingSteps {
  String get _workbench =>
      path.join(codeRoot, 'Flutter/workbench/scripts/workbench');

  String get _feedbackCopy => path.join(
    codeRoot,
    'Flutter/workbench/feedback_service/mac/feedback-copy.sh',
  );

  /// Resolves to the exit code and standard output, passing both streams on to
  /// [log] as they arrive.
  Future<({int exitCode, List<String> lines})> _run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
  }) async {
    final process = await Process.start(
      executable,
      arguments,
      workingDirectory: workingDirectory ?? codeRoot,
    );
    final lines = <String>[];
    final Future<void> output = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .forEach((line) {
          lines.add(line);
          log(line);
        });
    final Future<void> errors = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .forEach((line) {
          lines.add(line);
          log(line);
        });
    await (output, errors).wait;
    return (exitCode: await process.exitCode, lines: lines);
  }

  Future<List<String>> _succeed(
    String executable,
    List<String> arguments, {
    required String cause,
    String? workingDirectory,
  }) async {
    final result = await _run(
      executable,
      arguments,
      workingDirectory: workingDirectory,
    );
    if (result.exitCode == 0) return result.lines;
    throw FinishingFailure(
      '`${[path.basename(executable), ...arguments].join(' ')}` failed:\n'
      '${result.lines.reversed.take(20).toList().reversed.join('\n')}',
      cause: cause,
    );
  }

  @override
  Future<TrainOutcome> land(List<ShippedChange> changes) async {
    // Any one of their ids ships all the copy holds.
    final result = await _run('/bin/bash', [
      _feedbackCopy,
      'ship',
      changes.first.feedbackId,
      ...{for (final change in changes) ...change.apps},
    ]);
    // The train's answer is its last JSON line, landed or not.
    final String? answer = result.lines.reversed
        .where((line) => line.startsWith('{"isShipped"'))
        .firstOrNull;
    if (answer != null) {
      return TrainOutcome.fromJson(jsonDecode(answer) as Map<String, dynamic>);
    }
    return TrainOutcome(
      isLanded: false,
      message:
          'The release train did not take it:\n'
          '${result.lines.reversed.take(20).toList().reversed.join('\n')}',
    );
  }

  @override
  Future<void> noteLanded(ShippedChange change, TrainOutcome outcome) =>
      feedbackService.post('/feedback/${change.feedbackId}/landed', {
        'outcome': outcome.toJson(),
      });

  @override
  Future<void> deployServer() => _succeed('/bin/bash', [
    'infra/deploy.sh',
    '--up',
  ], cause: 'Server deploy failed');

  @override
  Future<void> migrate(String migrationPath) {
    final List<String> segments = path.split(migrationPath);
    // `Flutter/<app>/db/migrations/<file>`, which the script takes from `db/`.
    return _succeed(
      '/bin/bash',
      ['scripts/migrate.sh', path.joinAll(segments.skip(3))],
      workingDirectory: path.join(codeRoot, segments[0], segments[1]),
      cause: 'Migration failed',
    );
  }

  @override
  Future<void> waitForDeploys(List<String> jobIds) =>
      _succeed(_workbench, ['wait', ...jobIds], cause: 'Install failed');

  @override
  Future<bool> installWorkoutsOnPhone() async {
    await _succeed(_workbench, [
      'agents',
      'workouts',
      '--wait',
    ], cause: 'Install failed');
    final workout = await _run('/bin/bash', [
      'Flutter/workouts/scripts/wait_for_open_workout.sh',
    ]);
    // It exits 1 when the workout is still open.
    if (workout.exitCode == 1) return false;
    if (workout.exitCode != 0) {
      throw const FinishingFailure('Could not tell whether a workout is open.');
    }
    await _succeed(_workbench, [
      'deploy',
      'workouts',
      '--wait',
    ], cause: 'Install failed');
    return true;
  }

  /// A restart covers Dart edits; anything native or in the manifest needs a
  /// rebuild. A run that fails to take it is left for its owner, not sent back.
  @override
  Future<void> refreshRunningApps(List<String> landedFiles) async {
    final List<String> runs = (await _run(_workbench, ['runs'])).lines;
    for (final line in runs) {
      final [...fields] = line.split('\t');
      if (fields.length < 3 || fields[2] != 'running') continue;
      final String projectFolder = 'Flutter/${fields[0].split('/').first}/';
      final Iterable<String> touched = landedFiles.where(
        (file) =>
            file.startsWith(projectFolder) || file.startsWith('Flutter/ethan_'),
      );
      if (touched.isEmpty) continue;
      final bool needsRebuild = touched.any(
        RegExp(
          r'(pubspec\.yaml|\.env|Podfile|\.entitlements|\.swift|\.pbxproj)$',
        ).hasMatch,
      );
      await _run(_workbench, [
        'run',
        needsRebuild ? 'rebuild' : 'restart',
        fields[0],
        '--${fields[1]}',
      ]);
    }
  }

  @override
  Future<bool> restartDaemonRunning(List<String> landedFiles) async {
    try {
      final bool isDaemonCode = await DaemonCode(
        path.join(codeRoot, 'Flutter/workbench'),
      ).runsAnyOf([for (final file in landedFiles) path.join(codeRoot, file)]);
      if (!isDaemonCode) return true;
      // A daemon that is off stays off: it starts with the new code anyway.
      if ((await _run(_workbench, ['daemon', 'status'])).exitCode != 0) {
        return true;
      }
      return (await _run(_workbench, ['daemon', 'restart'])).exitCode == 0;
    } on Exception catch (error) {
      log('The daemon was not restarted: $error');
      return false;
    } on StateError catch (error) {
      log('The daemon was not restarted: $error');
      return false;
    }
  }

  @override
  Future<void> resolve(
    ShippedChange change, {
    required String resolution,
  }) async {
    final String item = '/feedback/${change.feedbackId}';
    await feedbackService.post('$item/resolve', {
      'resolution': resolution,
      'changeSummary': change.changeSummary,
      'changes': ?await _landedChanges(item, change.feedbackId),
    });
  }

  /// The diff of what the feedback put on main, or null: it is worth less than
  /// the resolution, which goes through without it.
  Future<Object?> _landedChanges(String item, String feedbackId) async {
    try {
      final served = await feedbackService.get(item);
      final startedAt = served['startedAt'] as String?;
      if (startedAt == null) return null;
      final Object earlierCommits = served['changes'] == null
          ? const <Object>[]
          : (await feedbackService.get('$item/changes'))['commits'] as Object;
      final diff = await Process.run('/bin/bash', [
        _feedbackCopy,
        'changes',
        feedbackId,
        startedAt,
        jsonEncode(earlierCommits),
      ], workingDirectory: codeRoot);
      if (diff.exitCode != 0) throw FinishingFailure('${diff.stderr}');
      return jsonDecode(diff.stdout as String);
    } on Exception catch (error) {
      log('Its diff was not kept: $error');
      return null;
    }
  }

  @override
  Future<void> sendBack(
    ShippedChange change, {
    required String reason,
    required String cause,
  }) => feedbackService.post('/feedback/${change.feedbackId}/send-back', {
    'reason': reason,
    'cause': cause,
  });
}
