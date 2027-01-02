import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;

import 'evaluator_agent.dart';
import 'journey.dart';
import 'journey_host_process.dart';
import 'journey_step.dart';

/// Draws every screen the journeys pass at phone, narrow and wide sizes, and
/// has a reviewer that built none of it say what is wrong with their looks.
/// Only pictures that differ from the last reviewed ones are sent.
class JourneyLooks(final String appFolder, {final String model = 'sonnet'}) {
  static const _picturesPerReview = 8;

  static const _systemPrompt = '''
You review the looks and responsive layout of an app you did not build, used by
one person who wants it dense, crisp and immediately legible. Judge each whole
screen: alignment, spacing, typography, color, visual weight, hierarchy,
consistency between like things, use of space, truncation and overlap. Read
every picture named. Report only what is wrong, worst first, at most two a
picture. Answer with nothing but a JSON array of objects with "picture",
"finding" (one sentence) and "label": "demonstrated" (plainly broken in the
picture), "plausible" or "preference".''';

  String get _records =>
      path.join(appFolder, '.workbench', 'journeys', 'looks');

  /// Every screen at every size, its pictures copied under one folder and named
  /// for size and screen.
  Future<Map<String, File>> renders(List<Journey> journeys) async {
    final folder = Directory(path.join(_records, 'pictures'));
    if (folder.existsSync()) folder.deleteSync(recursive: true);
    folder.createSync(recursive: true);
    final walks = <List<JourneyStep>>[
      _pathNamed('looks/every_tab'),
      for (final journey in journeys)
        if (_pathNamed('paths/${journey.id}') case final walk
            when walk.isNotEmpty)
          walk,
    ];
    final pictureByContent = <String, File>{};
    final pictures = <String, File>{};
    for (final size in JourneySize.values) {
      for (final (int walkIndex, List<JourneyStep> walk) in walks.indexed) {
        final String runFolder = Directory.systemTemp
            .createTempSync('looks_walk')
            .path;
        final JourneyHostProcess host = await JourneyHostProcess.start(
          appFolder: appFolder,
          runFolder: runFolder,
          world: 'busy_day',
          size: size,
        );
        try {
          for (final (int stepIndex, JourneyStep step) in walk.indexed) {
            final Map<String, dynamic> reply;
            try {
              reply = await JourneyHostProcess.send(
                host.port,
                step.replayCommand,
              );
            } on StateError {
              // A path found on one size need not exist on another.
              break;
            }
            final drawn = File(reply['picture'] as String);
            final String content = sha1
                .convert(drawn.readAsBytesSync())
                .toString();
            if (pictureByContent.containsKey(content)) continue;
            final String screen = (reply['screen'] as String)
                .toLowerCase()
                .replaceAll(RegExp('[^a-z]+'), '_');
            final String name =
                '${size.name}_${screen}_${walkIndex}_$stepIndex.png';
            pictureByContent[content] = pictures[name] = drawn.copySync(
              path.join(folder.path, name),
            );
          }
        } finally {
          await host.close();
          Directory(runFolder).deleteSync(recursive: true);
        }
      }
    }
    return pictures;
  }

  /// Writes `review.json`: the findings about pictures not reviewed before.
  Future<Map<String, Object?>> review(List<Journey> journeys) async {
    final Map<String, File> pictures = await renders(journeys);
    final reviewedFile = File(path.join(_records, 'reviewed.json'));
    final Set<String> reviewed = reviewedFile.existsSync()
        ? {...List<String>.from(jsonDecode(reviewedFile.readAsStringSync()))}
        : {};
    final Map<String, String> unreviewed = {
      for (final MapEntry(key: name, value: file) in pictures.entries)
        if (!reviewed.contains(sha1.convert(file.readAsBytesSync()).toString()))
          name: sha1.convert(file.readAsBytesSync()).toString(),
    };
    final findings = <Object?>[];
    final tokens = <Map<String, Object?>>[];
    final List<String> names = unreviewed.keys.toList();
    for (var at = 0; at < names.length; at += _picturesPerReview) {
      final List<String> batch = names
          .skip(at)
          .take(_picturesPerReview)
          .toList();
      final EvaluatorReply reply = await EvaluatorAgent(model: model, maxUsd: 1)
          .ask(
            'Review these pictures in your working directory:\n'
            '${batch.join('\n')}',
            folder: path.join(_records, 'pictures'),
            systemPrompt: _systemPrompt,
            builtInTools: 'Read',
          );
      tokens.add(reply.tokensJson);
      findings.addAll(_findingsIn(reply));
      reviewed.addAll([for (final name in batch) unreviewed[name]!]);
    }
    final Map<String, Object?> review = {
      'pictures': pictures.length,
      'reviewed': unreviewed.length,
      'tokens': tokens,
      'findings': findings,
    };
    const encoder = JsonEncoder.withIndent('  ');
    File(path.join(_records, 'review.json'))
        .writeAsStringSync(encoder.convert(review));
    reviewedFile.writeAsStringSync(encoder.convert(reviewed.toList()));
    return review;
  }

  static List<dynamic> _findingsIn(EvaluatorReply reply) {
    final String? array = RegExp(
      r'\[.*\]',
      dotAll: true,
    ).stringMatch(reply.text);
    if (array == null) throw StateError('No findings in: ${reply.text}');
    return jsonDecode(array) as List<dynamic>;
  }

  /// What the app costs on the sample world, as measured in the test process.
  Future<Map<String, Object?>> resources() async {
    final measured = <String, Object?>{};
    for (final size in JourneySize.values) {
      final String runFolder = Directory.systemTemp
          .createTempSync('resources')
          .path;
      final JourneyHostProcess host = await JourneyHostProcess.start(
        appFolder: appFolder,
        runFolder: runFolder,
        world: 'busy_day',
        size: size,
      );
      final steps = <JourneyStep>[];
      var idleFrames = 0;
      try {
        for (final step in _pathNamed('looks/every_tab')) {
          final Map<String, dynamic> reply;
          try {
            reply = await JourneyHostProcess.send(
              host.port,
              step.replayCommand,
            );
          } on StateError {
            // The wide table has no verbs to switch between.
            continue;
          }
          steps.add(JourneyStep.fromReply(step.replayCommand, reply));
          final Map<String, dynamic> idle = await JourneyHostProcess.send(
            host.port,
            {'do': 'idle'},
          );
          idleFrames += idle['framesIn10s'] as int;
        }
      } finally {
        await host.close();
        Directory(runFolder).deleteSync(recursive: true);
      }
      measured[size.name] = {
        'firstScreenComputedMs': steps.first.computedMs,
        'slowestActionComputedMs': steps
            .skip(1)
            .fold<int>(
              0,
              (slowest, step) =>
                  step.computedMs > slowest ? step.computedMs : slowest,
            ),
        'peakMemoryMB': steps.fold<int>(
          0,
          (peak, step) => step.memoryMB > peak ? step.memoryMB : peak,
        ),
        'idleFrames': idleFrames,
      };
    }
    return measured;
  }

  List<JourneyStep> _pathNamed(String name) {
    final file = File(path.join(appFolder, 'journeys', '$name.json'));
    if (!file.existsSync()) return [];
    return [
      for (final step in jsonDecode(file.readAsStringSync()) as List)
        JourneyStep.fromJson(step as Map<String, dynamic>),
    ];
  }
}
