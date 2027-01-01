import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/checks/timed_test_run_record.dart';
import 'package:workbench/feedback/feedback_message.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/idle_cycle/factory_records.dart';
import 'package:workbench/release_train/recorded_train.dart';

final _since = DateTime(2027, 1, 10);

void main() {
  FeedbackMessage said(int day, {bool isFollowUp = true}) => FeedbackMessage(
    id: '$day',
    isFromUser: true,
    text: 'Sample',
    at: DateTime(2027, 1, day),
    isFollowUp: isFollowUp,
    isAnswer: !isFollowUp,
  );
  ReceivedFeedback item(
    String id,
    String app,
    List<FeedbackMessage> conversation, {
    String? campaignId,
  }) => ReceivedFeedback(
    id: id,
    app: app,
    message: 'Sample',
    sentAt: _since,
    platform: 'iOS',
    campaignId: campaignId,
    status: FeedbackStatus.resolved,
    hasScreenshot: false,
    conversation: conversation,
  );
  TimedTestRun run(String project, int minutes, {String outcome = 'passed'}) =>
      TimedTestRun(
        project: '/code/Flutter/$project',
        startedAt: DateTime(2027, 1, 11),
        endedAt: DateTime(2027, 1, 11, 0, minutes),
        isWholeSuite: false,
        load: null,
        memoryPressure: null,
        outcome: outcome,
        files: [
          TimedTestFile(
            file: 'test/shelf_test.dart',
            length: Duration(minutes: minutes),
            slowestTest: null,
            slowestTestRun: Duration.zero,
          ),
        ],
      );
  final records = FactoryRecords(
    feedback: [
      item('a', 'books', [said(9), said(11), said(12)]),
      item('b', 'workouts', [said(11, isFollowUp: false)]),
      item('c', 'books', [said(11)], campaignId: 'cycle'),
    ],
    testRuns: [
      run('books', 3, outcome: 'failed'),
      run('books', 2),
    ],
    deploys: const [],
    trains: [
      RecordedTrain(
        startedAt: DateTime(2027, 1, 11),
        length: const Duration(minutes: 2),
        itemIdStarts: const [],
        deployJobIds: const [],
        steps: const [
          {'step': 'tests', 'seconds': 90.4},
          {'step': 'merge', 'seconds': 3},
        ],
      ),
    ],
  );

  test('an app reads only its own, since the last cycle, and nothing of '
      'campaigns', () {
    expect(records.groupsSince(_since, app: 'books'), [
      'Follow-ups you sent on feedback: 2 (a 2)',
      'Failed runs, by the test files in them: 1 (books/test/shelf_test.dart 1)',
      'Test files that took the most time: '
          'books/test/shelf_test.dart (5.0 min in 2 runs)',
    ]);
  });

  test('the factory reads every app\'s, and its trains', () {
    final List<String> groups = records.groupsSince(_since, app: null);
    expect(
      groups,
      contains('Questions and permission prompts you answered: 1 (b 1)'),
    );
    expect(
      groups,
      contains('Seconds of release trains, by step: 93 (tests 90, merge 3)'),
    );
  });
}
