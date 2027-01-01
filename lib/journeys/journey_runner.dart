import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'evaluator_agent.dart';
import 'journey.dart';
import 'journey_controls_server.dart';
import 'journey_host_process.dart';
import 'journey_step.dart';

/// Tries journeys, with a fresh agent or by repeating the path one found, and
/// keeps what happened under `.workbench/journeys/`.
class JourneyRunner(final String appFolder, {final String model = 'sonnet'}) {
  static const _runsKept = 20;

  static const _systemPrompt = '''
You are trying an app as its owner would, to do one task. You see it only as
pictures and act only with the journey tools. Start with look. Be quick: go
where an owner would, and do not explore further than the task needs. Do not
guess: answer only what the app showed you. Finish by calling answer once.''';

  Directory get _journeys => Directory(path.join(appFolder, 'journeys'));

  String get _records => path.join(appFolder, '.workbench', 'journeys');

  File _pathFile(Journey journey) =>
      File(path.join(_journeys.path, 'paths', '${journey.id}.json'));

  /// The named journeys, or all of them.
  List<Journey> journeys(List<String> ids) {
    final List<Journey> all = Journey.readAll(_journeys);
    if (ids.isEmpty) return all;
    return [
      for (final id in ids) all.singleWhere((journey) => journey.id == id),
    ];
  }

  /// A fresh agent tries [journey]. A right result records the path it took.
  Future<Map<String, Object?>> tryWithAgent(Journey journey) async {
    final String runFolder = _newRunFolder(journey.id);
    final JourneyHostProcess host = await JourneyHostProcess.start(
      appFolder: appFolder,
      runFolder: runFolder,
      world: journey.world,
      size: journey.size,
    );
    final EvaluatorReply reply;
    try {
      reply = await EvaluatorAgent(model: model).ask(
        'Task: ${journey.task}\nWhat you already know: ${journey.knows}',
        folder: path.join(runFolder, 'agent'),
        systemPrompt: _systemPrompt,
        mcpServers: {
          'journey': {
            'command': path.join(appFolder, 'scripts', 'workbench'),
            'args': ['journeys', 'controls', runFolder, '${host.port}'],
          },
        },
      );
    } finally {
      await host.close();
    }
    final answerFile = File(JourneyControlsServer.answerFile(runFolder));
    final Map<String, dynamic>? answer = answerFile.existsSync()
        ? jsonDecode(answerFile.readAsStringSync()) as Map<String, dynamic>
        : null;
    final List<JourneyStep> steps = _readSteps(runFolder);
    final missing = [
      ...Journey.missingFrom(
        answer?['answer'] as String? ?? '',
        journey.answerStates,
      ),
      ..._missingOnTheWay(journey, steps),
    ];
    final bool isFinished = answer != null && answer['gaveUp'] != true;
    final bool isRight = isFinished && missing.isEmpty;
    if (isRight) await _recordPath(journey, steps);
    return _record(journey, runFolder, steps, {
      'how': 'agent',
      'model': model,
      'finished': isFinished,
      'right': isRight,
      'missingFacts': missing,
      'answer': answer?['answer'] ?? reply.text,
      'confusions': answer?['confusions'] ?? const [],
      'tokens': reply.tokensJson,
      'modelMs': reply.modelMs,
    });
  }

  bool hasRecordedPath(Journey journey) => _pathFile(journey).existsSync();

  /// Repeats the recorded path with no model. The path is broken where a step
  /// finds nothing to act on.
  Future<Map<String, Object?>> replay(
    Journey journey, {
    JourneySize? size,
  }) async {
    final File pathFile = _pathFile(journey);
    if (!pathFile.existsSync()) {
      throw StateError('${journey.id} has no recorded path: run it first');
    }
    final List<JourneyStep> recorded = [
      for (final step in jsonDecode(pathFile.readAsStringSync()) as List)
        JourneyStep.fromJson(step as Map<String, dynamic>),
    ];
    final String runFolder = _newRunFolder(journey.id);
    final JourneyHostProcess host = await JourneyHostProcess.start(
      appFolder: appFolder,
      runFolder: runFolder,
      world: journey.world,
      size: size ?? journey.size,
    );
    final steps = <JourneyStep>[];
    String? brokenAt;
    try {
      for (final step in recorded) {
        final Map<String, Object?> command = step.replayCommand;
        try {
          steps.add(
            JourneyStep.fromReply(
              command,
              await JourneyHostProcess.send(host.port, command),
            ),
          );
        } on StateError catch (problem) {
          brokenAt = '${jsonEncode(step.toPathJson())}: ${problem.message}';
          break;
        }
      }
    } finally {
      await host.close();
    }
    final List<String> missing = _missingOnTheWay(journey, steps);
    return _record(journey, runFolder, steps, {
      'how': 'replay',
      'size': (size ?? journey.size).name,
      'finished': brokenAt == null,
      'right': brokenAt == null && missing.isEmpty,
      'missingFacts': missing,
      'brokenAt': ?brokenAt,
      'tokens': const <String, Object?>{},
    });
  }

  List<String> _missingOnTheWay(Journey journey, List<JourneyStep> steps) => [
    ...Journey.missingFrom(steps.allText, journey.screensShow),
    ...Journey.missingFrom(
      steps.isEmpty ? '' : steps.last.effects.join('\n'),
      journey.effects,
    ),
  ];

  Future<void> _recordPath(Journey journey, List<JourneyStep> steps) async {
    final File file = _pathFile(journey);
    await file.parent.create(recursive: true);
    await file.writeAsString(
      '${const JsonEncoder.withIndent('  ').convert([for (final step in steps) step.toPathJson()])}\n',
    );
  }

  List<JourneyStep> _readSteps(String runFolder) {
    final file = File(JourneyControlsServer.stepsFile(runFolder));
    if (!file.existsSync()) return [];
    return [
      for (final line in file.readAsLinesSync())
        JourneyStep.fromJson(jsonDecode(line) as Map<String, dynamic>),
    ];
  }

  /// Also drops the oldest runs of the journey beyond those kept.
  String _newRunFolder(String journeyId) {
    final journeyRecords = Directory(path.join(_records, journeyId))
      ..createSync(recursive: true);
    final List<Directory> earlier =
        journeyRecords.listSync().whereType<Directory>().toList()
          ..sort((first, second) => first.path.compareTo(second.path));
    for (
      var index = 0;
      index <= earlier.length - _runsKept;
      index++
    ) {
      earlier[index].deleteSync(recursive: true);
    }
    final String time = DateTime.now().toIso8601String().replaceAll(':', '-');
    return (Directory(path.join(journeyRecords.path, time))..createSync()).path;
  }

  Future<String> _buildRevision() async {
    Future<String> git(List<String> arguments) async =>
        ((await Process.run('git', [
                  ...arguments,
                ], workingDirectory: appFolder))
                .stdout
            as String)
            .trim();
    final String commit = await git(['rev-parse', '--short', 'HEAD']);
    return (await git(['status', '--porcelain', 'lib', 'test/journeys']))
            .isEmpty
        ? commit
        : '$commit+uncommitted';
  }

  /// Writes `run.json`, and the journey's line of `latest.json`, which is what
  /// a dashboard reads.
  Future<Map<String, Object?>> _record(
    Journey journey,
    String runFolder,
    List<JourneyStep> steps,
    Map<String, Object?> outcome,
  ) async {
    final Map<String, Object?> run = {
      'journey': journey.id,
      'at': DateTime.now().toUtc().toIso8601String(),
      'build': await _buildRevision(),
      'size': journey.size.name,
      ...outcome,
      'actions': steps.actions.length,
      'screens': steps.screensVisited,
      'backtracks': steps.backtracks,
      'estimatedPersonSeconds': steps.estimatedPersonSeconds.round(),
      'appSettleMs': steps.fold<int>(0, (sum, step) => sum + step.settledAfterMs),
      'appComputedMs': steps.fold<int>(0, (sum, step) => sum + step.computedMs),
      'hostMemoryMB': steps.fold<int>(
        0,
        (peak, step) => step.memoryMB > peak ? step.memoryMB : peak,
      ),
      'diskKB': _sizeKB(runFolder),
      'folder': runFolder,
    };
    File(path.join(runFolder, 'run.json')).writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(run),
    );
    final latest = File(path.join(_records, 'latest.json'));
    final Map<String, dynamic> lines = latest.existsSync()
        ? jsonDecode(latest.readAsStringSync()) as Map<String, dynamic>
        : {};
    lines['${journey.id}/${outcome['how']}/${run['size']}'] = run;
    latest.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(lines),
    );
    return run;
  }

  int _sizeKB(String folder) =>
      Directory(folder)
          .listSync(recursive: true)
          .whereType<File>()
          .fold(0, (bytes, file) => bytes + file.lengthSync()) ~/
      1024;
}
