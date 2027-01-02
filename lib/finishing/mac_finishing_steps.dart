import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../factory/factory_hold.dart';
import '../feedback_service/feedback_service_client.dart';
import '../release_train/feedback_copies.dart';
import '../release_train/later_deploys.dart';
import '../release_train/mac_train_steps.dart';
import '../release_train/owed_landings.dart';
import '../release_train/train_queue.dart';
import '../server/daemon_code.dart';
import 'finishing_steps.dart';
import 'server_step_times.dart';
import 'shipped_change.dart';

/// [FinishingSteps] through the scripts under `Active/`.
class MacFinishingSteps({
  /// `Active/`.
  required final String codeRoot,
  required final FeedbackServiceClient feedbackService,
  required final void Function(String line) log,
}) implements FinishingSteps {
  /// What `feedback-copy.sh ship` exits with when the copy itself cannot land.
  static const _copyCannotLandExitCode = 65;

  /// The `workbench wait` and `deploy --wait` output that says a deploy itself
  /// failed, as opposed to the daemon not being asked or not answering.
  static final _deployFailed = RegExp(
    r'\t(failed|cancelled)$|was removed from the queue',
  );

  String get _workbench =>
      path.join(codeRoot, 'Flutter/workbench/scripts/workbench');

  String get _feedbackCopy => path.join(
    codeRoot,
    'Flutter/workbench/feedback_service/mac/feedback-copy.sh',
  );

  /// Resolves to the exit code and standard output, passing both streams on to
  /// [log] as they arrive, and standard output to [onOutputLine] too.
  Future<({int exitCode, List<String> lines})> _run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    void Function(String line)? onOutputLine,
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
          onOutputLine?.call(line);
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

  String _lastLines(List<String> lines) =>
      lines.reversed.take(20).toList().reversed.join('\n');

  String _failureOf(
    String executable,
    List<String> arguments,
    List<String> lines,
  ) =>
      '`${[path.basename(executable), ...arguments].join(' ')}` failed:\n'
      '${_lastLines(lines)}';

  Future<void> _succeed(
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
    if (result.exitCode == 0) return;
    throw FinishingFailure(
      _failureOf(executable, arguments, result.lines),
      cause: cause,
    );
  }

  Future<void> _deployAndWait(
    List<String> arguments, {
    void Function(String line)? onOutputLine,
  }) async {
    final result = await _run(
      _workbench,
      arguments,
      onOutputLine: onOutputLine,
    );
    if (result.exitCode == 0) return;
    final String failure = _failureOf(_workbench, arguments, result.lines);
    if (result.lines.any(_deployFailed.hasMatch)) {
      throw FinishingFailure(failure, cause: 'Install failed');
    }
    throw FinishingInterrupted(failure);
  }

  /// Kept on this Mac until the service has it: a train run again would find
  /// nothing new, and so nothing to deploy.
  File _unnotedOutcome(ShippedChange change) => File(
    path.join(
      codeRoot,
      'Flutter/workbench/.workbench/finishing',
      '${change.shipmentId ?? change.feedbackId}.landed.json',
    ),
  );

  @override
  Future<TrainOutcome> land(List<ShippedChange> changes) async {
    final List<TrainOutcome> unnoted = [
      for (final change in changes)
        if (_unnotedOutcome(change).existsSync())
          TrainOutcome.fromJson(
            jsonDecode(_unnotedOutcome(change).readAsStringSync())
                as Map<String, dynamic>,
          ),
    ];
    if (unnoted.length == changes.length) return unnoted.first;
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
    if (answer == null) {
      final String why =
          'The release train did not take it:\n${_lastLines(result.lines)}';
      if (result.exitCode == _copyCannotLandExitCode) {
        return TrainOutcome(isLanded: false, message: why);
      }
      throw FinishingInterrupted(why);
    }
    var outcome = TrainOutcome.fromJson(
      jsonDecode(answer) as Map<String, dynamic>,
    );
    if (outcome.isLanded) {
      // What an earlier train landed with some of these is still to install.
      outcome = outcome.including(unnoted);
      for (final change in changes) {
        _unnotedOutcome(change)
          ..createSync(recursive: true)
          ..writeAsStringSync(jsonEncode(outcome.toJson()));
      }
    }
    return outcome;
  }

  @override
  Future<void> noteLanded(ShippedChange change, TrainOutcome outcome) async {
    await _report(change, 'landed', {'outcome': outcome.toJson()});
    final File unnoted = _unnotedOutcome(change);
    if (unnoted.existsSync()) unnoted.deleteSync();
  }

  /// Posts to the item, quoting the ship this is about.
  Future<void> _report(
    ShippedChange change,
    String action,
    Map<String, Object?> body,
  ) async {
    try {
      await feedbackService.post('/feedback/${change.feedbackId}/$action', {
        'shipmentId': ?change.shipmentId,
        ...body,
      });
    } on FeedbackServiceFailure catch (failure) {
      throw switch (failure.statusCode) {
        412 => SupersededShipment(failure.message),
        // Such as a follow-up no session has read: a session has to.
        409 => FinishingFailure(failure.message),
        _ => FinishingInterrupted(failure.message),
      };
    }
  }

  @override
  Future<String?> reasonNotToDeploy() => FactoryHold.onThisMac().reason();

  @override
  Future<String?> queueDeploy(
    UnqueuedDeploy deploy, {
    required List<ShippedChange> changes,
  }) async {
    try {
      final String? jobId = await MacTrainSteps(codeRoot)
          .deploy(deploy.appId, deploy.platform.name);
      _noteLaterDeploy(jobId, changes, isAfterWorkout: false);
      return jobId;
    } on Exception catch (error) {
      throw FinishingInterrupted('$error');
    }
  }

  /// The train that landed [changes] has already recorded the deploys it queued.
  void _noteLaterDeploy(
    String? jobId,
    List<ShippedChange> changes, {
    required bool isAfterWorkout,
  }) {
    if (jobId == null) return;
    LaterDeploys(_trainFolder).note(
      LaterDeploy(
        jobId: jobId,
        queuedAt: DateTime.now(),
        itemIds: [for (final change in changes) change.feedbackId],
        isAfterWorkout: isAfterWorkout,
      ),
    );
  }

  @override
  Future<void> deployServer() => _timed(
    ServerStep.serverDeploy,
    () => _succeed('/bin/bash', [
      'infra/deploy.sh',
      '--up',
    ], cause: 'Server deploy failed'),
  );

  /// Without `--run`: the next daily run builds its image from what this ships.
  @override
  Future<void> deployBankPull() => _timed(
    ServerStep.bankPullDeploy,
    () => _succeed('/bin/bash', [
      'Flutter/finances/scheduled_bank_pull/deploy.sh',
    ], cause: 'Bank pull deploy failed'),
  );

  /// Records what a step that succeeded took, by which estimates go.
  Future<void> _timed(ServerStep step, Future<void> Function() run) async {
    final Stopwatch stopwatch = Stopwatch()..start();
    await run();
    ServerStepTimes(_trainFolder).note(step, stopwatch.elapsed);
  }

  @override
  Future<void> migrate(ShippedChange change, String migrationPath) async {
    final String? copyName = _copyNameOf(change);
    if (copyName != null && _owedLandings.isMigrated(copyName, migrationPath)) {
      return;
    }
    // One a later commit renamed or dropped is still among what landed.
    if (!File(path.join(codeRoot, migrationPath)).existsSync()) {
      log('$migrationPath is no longer on main, so it is not applied.');
      return;
    }
    final List<String> segments = path.split(migrationPath);
    // `Flutter/<app>/db/migrations/<file>`, which the script takes from `db/`.
    await _timed(
      ServerStep.migration,
      () => _succeed(
        '/bin/bash',
        ['scripts/migrate.sh', path.joinAll(segments.skip(3))],
        workingDirectory: path.join(codeRoot, segments[0], segments[1]),
        cause: 'Migration failed',
      ),
    );
    if (copyName != null) {
      _owedLandings.noteMigrated(copyName, migrationPath);
    }
  }

  String get _trainFolder => TrainQueue(FeedbackCopies(codeRoot).root).folder;

  OwedLandings get _owedLandings => OwedLandings(_trainFolder);

  /// Null once the copy is gone, and with it whatever it was owed.
  String? _copyNameOf(ShippedChange change) {
    try {
      return FeedbackCopies(codeRoot).copyNameOf(change.feedbackId);
    } on CannotLand {
      return null;
    }
  }

  @override
  Future<void> noteLandingFinished(ShippedChange change) async {
    if (_copyNameOf(change) case final String copyName) {
      _owedLandings.settle(copyName);
    }
  }

  @override
  Future<void> waitForDeploys(List<String> jobIds) =>
      _deployAndWait(['wait', ...jobIds]);

  @override
  Future<bool> installWorkoutsOnPhone(List<ShippedChange> changes) async {
    final agents = await _run(_workbench, ['agents', 'workouts', '--wait']);
    if (agents.exitCode != 0) {
      throw FinishingInterrupted(
        'Could not wait for the other sessions in Workouts:\n'
        '${_lastLines(agents.lines)}',
      );
    }
    final workout = await _run('/bin/bash', [
      'Flutter/workouts/scripts/wait_for_open_workout.sh',
    ]);
    // It exits 1 when the workout is still open.
    if (workout.exitCode == 1) return false;
    if (workout.exitCode != 0) {
      throw const FinishingInterrupted(
        'Could not tell whether a workout is open.',
      );
    }
    var isNoted = false;
    await _deployAndWait(
      ['deploy', 'workouts', '--wait'],
      // As it is queued: the wait can outlive this process.
      onOutputLine: (line) {
        final String? jobId = isNoted ? null : MacTrainSteps.jobIdIn(line);
        if (jobId == null) return;
        isNoted = true;
        _noteLaterDeploy(jobId, changes, isAfterWorkout: true);
      },
    );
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
  }) async => _report(change, 'resolve', {
    'resolution': resolution,
    'changeSummary': change.changeSummary,
    'changes': ?await _landedChanges(change.feedbackId),
  });

  /// The diff of what the feedback put on main, or null: it is worth less than
  /// the resolution, which goes through without it.
  Future<Object?> _landedChanges(String feedbackId) async {
    final String item = '/feedback/$feedbackId';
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
  }) => _report(change, 'send-back', {'reason': reason, 'cause': cause});

  @override
  Future<void> noteStall(ShippedChange change, {required String reason}) =>
      _report(change, 'stalled', {'reason': reason});
}
