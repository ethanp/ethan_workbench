import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/factory/factory_pipeline.dart';
import 'package:workbench/feedback/feedback_detail.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/feedback/update_turn.dart';
import 'package:workbench/projects/source_repos.dart';

import 'support/feedback_service_sample.dart';

class _UnusedSourceRepos() implements SourceRepos {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  test('a place reads as an ordinal, the teens included', () {
    for (final ordinal in const [
      '1st', '2nd', '3rd', '4th', '11th', '12th', '13th', '21st', //
      '32nd', '101st', '111th', '112th',
    ]) {
      final int place = int.parse(ordinal.substring(0, ordinal.length - 2));
      expect(
        UpdateTurn(place: place, waitingCount: 120, reason: '').caption,
        '$ordinal of 120 updates',
      );
    }
  });

  const ordinaryText = 'Waiting for your Mac to start a Claude session.';
  const reason = "Claude's weekly limit is 83% used, not under 80%.";

  ReceivedFeedback waiting({UpdateTurn? updateTurn}) => ReceivedFeedback(
    id: 'waiting',
    app: 'workbench',
    message: 'Groom the product backlog of agent-rules.',
    sentAt: screenshotMoment.subtract(const Duration(hours: 3)),
    platform: 'campaign',
    campaignRepo: updateTurn == null ? null : 'agent-rules',
    status: FeedbackStatus.waiting,
    hasScreenshot: false,
    updateTurn: updateTurn,
  );

  for (final (name, screen) in [
    ('iphone', EScreenFixture.ethansIphone),
    ('mac', EScreenFixture.macWindow(width: 900, height: 600)),
  ]) {
    Future<void> show(
      WidgetTester tester,
      ReceivedFeedback feedback,
      Future<void> Function(ERenderedScreen rendered) body,
    ) => ERenderedScreen.show(
      tester,
      screen: screen,
      home: Scaffold(
        body: SafeArea(
          child: EPageScrollView(
            child: FeedbackDetail(
              feedback: feedback,
              stage: PipelineStage.waiting,
              service: sampleFeedbackService(),
              sourceRepos: _UnusedSourceRepos(),
              listProjects: () async => const [],
              appIcon: null,
              blockCandidates: [waiting()],
              onFeedbackSelected: (_) {},
            ),
          ),
        ),
      ),
      body: body,
    );

    testWidgetsAtScreenshotMoment(
      'a waiting update gives its place and the reason of the service ($name)',
      (tester) => show(
        tester,
        waiting(
          updateTurn: const UpdateTurn(
            place: 32,
            waitingCount: 34,
            reason: reason,
          ),
        ),
        (rendered) async {
          expect(find.text('32nd of 34 updates'), findsOneWidget);
          expect(find.text(reason), findsOneWidget);
          expect(find.text(ordinaryText), findsNothing);
          await rendered.capture('waiting_update_$name');
        },
      ),
    );

    testWidgetsAtScreenshotMoment(
      'ordinary feedback that waits keeps its text ($name)',
      (tester) => show(
        tester,
        waiting(),
        (_) async => expect(find.text(ordinaryText), findsOneWidget),
      ),
    );
  }
}
