import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:workbench/checks/test_run_log.dart';
import 'package:workbench/checks/timed_test_run_record.dart';
import 'package:workbench/factory/factory_timeline_reader.dart';
import 'package:workbench/factory/factory_timeline_record.dart';

void main() {
  final DateTime now = DateTime.utc(2026, 12, 31, 12);
  DateTime ago(int minutes) => now.subtract(Duration(minutes: minutes));
  late Directory codeRoot;
  late Directory testTimes;

  setUp(() {
    codeRoot = Directory.systemTemp.createTempSync('timeline_reader');
    testTimes = Directory(path.join(codeRoot.path, 'test-times'))..createSync();
  });
  tearDown(() => codeRoot.deleteSync(recursive: true));

  void noteTestRun(
    String session, {
    required int from,
    required int to,
    bool isForTrain = false,
  }) =>
      File(path.join(testTimes.path, '$session-$from-$isForTrain.json'))
          .writeAsStringSync(
            jsonEncode(
              TimedTestRun(
                project: 'books',
                startedAt: ago(from),
                endedAt: ago(to),
                isWholeSuite: false,
                files: const [],
                load: 1,
                memoryPressure: 1,
                session: session,
                isForTrain: isForTrain,
              ).toJson(),
            ),
          );

  Map<String, Object?> stint(
    String claudeSession, {
    required int from,
    int? to,
  }) => {
    'claudeSession': claudeSession,
    'itemIds': ['$claudeSession-item'],
    'startedAt': ago(from).toIso8601String(),
    if (to != null) 'endedAt': ago(to).toIso8601String(),
  };

  Future<FactoryTimelineRecord> read(List<Map<String, Object?>> stints) =>
      FactoryTimelineReader(
        codeRoot.path,
        fetchBayStints: (since) async => {'stints': stints},
        testRunLog: TestRunLog(testTimes),
      ).read(now);

  List<(int, int)> minutesAgo(List<TimelineSpan> spans) => [
    for (final span in spans)
      (now.difference(span.from).inMinutes, now.difference(span.to).inMinutes),
  ];

  test('each session takes a free bay, the one it had before if it can, and '
      'holds its own test runs', () async {
    noteTestRun('aaaa-full-id', from: 95, to: 85);
    // Beside the one before, so both are one stretch of testing.
    noteTestRun('aaaa-full-id', from: 90, to: 80);
    noteTestRun('aaaa-full-id', from: 70, to: 60, isForTrain: true);
    noteTestRun('bbbb-full-id', from: 40, to: 30);

    final FactoryTimelineRecord record = await read([
      stint('aaaa', from: 100, to: 75),
      stint('bbbb', from: 90, to: 50),
      stint('cccc', from: 70, to: 60),
      stint('bbbb', from: 45),
    ]);

    expect([for (final session in record.sessions) session.bay], [0, 1, 0, 1]);
    expect(minutesAgo(record.sessions.first.testRuns), [(95, 80)]);
    expect(record.sessions[1].testRuns, isEmpty);
    expect(minutesAgo(record.sessions.last.testRuns), [(40, 30)]);
  });

  test(
    'a release train keeps its items and the time of its test steps',
    () async {
      Map<String, Object?> step(String name, int from, int seconds) => {
        'at': ago(from).toIso8601String(),
        'step': name,
        'seconds': seconds,
      };
      File(
          path.join(
            codeRoot.path,
            '.feedback_copies',
            '.release_train',
            'timings.jsonl',
          ),
        )
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          [
            // Of a train that was killed.
            step('flutter test in Flutter/books', 90, 60),
            step('flutter analyze in Flutter/books', 29, 60),
            step('flutter test in Flutter/books', 28, 300),
            step('node --test in Flutter/workbench', 27, 60),
            step('land and queue deploys', 20, 30),
            {
              ...step('train of 2', 30, 660),
              'items': ['aaaa1111', 'bbbb2222'],
              'deploys': ['job-mac'],
            },
          ].map((line) => '${jsonEncode(line)}\n').join(),
        );

      final TrainRun train = (await read([])).trains.single;

      expect(train.itemIdStarts, ['aaaa1111', 'bbbb2222']);
      expect(train.deployJobIds, ['job-mac']);
      expect((train.startedAt, train.endedAt), (ago(30), ago(19)));
      expect(minutesAgo(train.testRuns), [(28, 23)]);
      expect(
        FactoryTimelineRecord.fromJson(
          jsonDecode(
            jsonEncode(
              FactoryTimelineRecord(
                sessions: const [],
                trains: [train],
              ).toJson(),
            ),
          ) as Map<String, dynamic>,
        ).trains.single.itemIdStarts,
        train.itemIdStarts,
      );
    },
  );
}
