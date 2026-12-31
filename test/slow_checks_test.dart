import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/checks/slow_checks.dart';
import 'package:workbench/checks/test_run_log.dart';

void main() {
  late Directory folder;
  final now = DateTime(2026, 12, 30, 12);

  setUp(() => folder = Directory.systemTemp.createTempSync('test-times'));
  tearDown(() => folder.deleteSync(recursive: true));

  void record(
    String project, {
    required DateTime startedAt,
    required Duration length,
    required Map<String, Duration> files,
    bool isWholeSuite = true,
    double? load,
  }) {
    final DateTime endedAt = startedAt.add(length);
    File('${folder.path}/${endedAt.microsecondsSinceEpoch}-$project.json')
        .writeAsStringSync(
          jsonEncode({
            'project': project,
            'startedAt': startedAt.millisecondsSinceEpoch,
            'endedAt': endedAt.millisecondsSinceEpoch,
            'isWholeSuite': isWholeSuite,
            'load': ?load,
            'files': [
              for (final MapEntry(key: file, value: length) in files.entries)
                {
                  'file': file,
                  'ms': length.inMilliseconds,
                  'slowestTest': 'draws every month',
                  'slowestTestMs': length.inMilliseconds ~/ 2,
                },
            ],
          }),
        );
  }

  Future<SlowChecks> slowChecks() =>
      TestRunLog(folder).readSlowChecks(now: now);

  test('lists files over 15 s by their typical run, costliest first', () async {
    final DateTime yesterday = now.subtract(const Duration(days: 1));
    record(
      'books',
      startedAt: yesterday,
      length: const Duration(minutes: 2),
      files: {
        'test/shelf_test.dart': const Duration(seconds: 20),
        'test/fixed_test.dart': const Duration(seconds: 40),
      },
    );
    record(
      'books',
      startedAt: yesterday.add(const Duration(hours: 1)),
      length: const Duration(minutes: 1),
      files: {
        'test/shelf_test.dart': const Duration(seconds: 30),
        'test/fixed_test.dart': const Duration(seconds: 2),
        'test/quick_test.dart': const Duration(seconds: 1),
      },
    );
    record(
      'books',
      startedAt: yesterday.add(const Duration(hours: 2)),
      length: const Duration(minutes: 1),
      files: {'test/fixed_test.dart': const Duration(seconds: 2)},
    );
    record(
      'books',
      startedAt: now.subtract(const Duration(days: 9)),
      length: const Duration(minutes: 9),
      files: {'test/forgotten_test.dart': const Duration(minutes: 9)},
    );

    final SlowChecks checks = await slowChecks();

    final SlowTestFile listed = checks.ranked.single as SlowTestFile;
    expect(listed.file, 'test/shelf_test.dart');
    expect(listed.typicalRun, const Duration(seconds: 25));
    expect(listed.weekTotal, const Duration(seconds: 50));
    expect(checks.costliestSuite!.length, const Duration(minutes: 1));
  });

  test('one slow run among quick ones does not list a file', () async {
    final DateTime start = now.subtract(const Duration(days: 2));
    // The first is older than the five that count.
    for (final (index, seconds) in [60, 4, 40, 5, 6, 40].indexed) {
      record(
        'books',
        startedAt: start.add(Duration(hours: index)),
        length: const Duration(minutes: 1),
        files: {'test/shelf_test.dart': Duration(seconds: seconds)},
      );
    }

    expect((await slowChecks()).ranked, isEmpty);
  });

  test('an overloaded run says nothing about how slow a file is', () async {
    final DateTime start = now.subtract(const Duration(hours: 3));
    record(
      'books',
      startedAt: start,
      length: const Duration(minutes: 1),
      load: 2,
      files: {
        'test/shelf_test.dart': const Duration(seconds: 20),
        'test/quick_test.dart': const Duration(seconds: 2),
      },
    );
    record(
      'books',
      startedAt: start.add(const Duration(hours: 1)),
      length: const Duration(minutes: 9),
      load: 10.0 * Platform.numberOfProcessors,
      files: {
        'test/shelf_test.dart': const Duration(minutes: 4),
        'test/quick_test.dart': const Duration(minutes: 3),
      },
    );

    final SlowChecks checks = await slowChecks();

    final listed = checks.ranked.single as SlowTestFile;
    expect(listed.file, 'test/shelf_test.dart');
    expect(listed.typicalRun, const Duration(seconds: 20));
    expect(listed.weekTotal, const Duration(seconds: 20));
    expect(checks.costliestSuite!.length, const Duration(minutes: 1));
  });

  test('counts the time whole suites ran beside each other once', () async {
    final DateTime start = now.subtract(const Duration(hours: 2));
    record(
      'books',
      startedAt: start,
      length: const Duration(minutes: 4),
      files: {'test/a_test.dart': const Duration(seconds: 1)},
    );
    for (final project in ['health', 'home']) {
      record(
        project,
        startedAt: start.add(const Duration(minutes: 3)),
        length: const Duration(minutes: 3),
        files: {'test/a_test.dart': const Duration(seconds: 1)},
      );
    }
    record(
      'finances',
      startedAt: start,
      length: const Duration(minutes: 4),
      isWholeSuite: false,
      files: {'test/a_test.dart': const Duration(seconds: 1)},
    );

    final SlowChecks checks = await slowChecks();

    final sideBySide = checks.ranked.single as WholeSuitesSideBySide;
    expect(sideBySide.wholeRuns, 3);
    expect(sideBySide.overlappedRuns, 3);
    // books shared 1 minute, health and home all 3 of theirs.
    expect(sideBySide.weekTotal, const Duration(minutes: 7));
  });

  test('a check survives the trip to the phone', () async {
    record(
      'books',
      startedAt: now.subtract(const Duration(hours: 1)),
      length: const Duration(minutes: 1),
      files: {'test/shelf_test.dart': const Duration(seconds: 30)},
    );

    final SlowChecks sent = await slowChecks();
    final SlowChecks received = SlowChecks.fromJson(
      jsonDecode(jsonEncode(sent.toJson())) as Map<String, dynamic>,
    );

    expect(received.ranked.single.fixFeedback, sent.ranked.single.fixFeedback);
    expect(received.costliestSuite!.project, 'books');
  });
}
