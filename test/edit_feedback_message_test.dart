import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/factory/factory_pipeline.dart';
import 'package:workbench/feedback/edit_message_dialog.dart';
import 'package:workbench/feedback/feedback_detail.dart';
import 'package:workbench/feedback/follow_up_composer.dart';
import 'package:workbench/feedback/received_feedback.dart';
import 'package:workbench/projects/source_repos.dart';

class _UnusedSourceRepos() implements SourceRepos {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _KeptOutbox() implements FeedbackOutbox {
  final List<OutgoingFeedback> sent = [];

  @override
  Future<FeedbackDelivery> send(OutgoingFeedback feedback) async {
    sent.add(feedback);
    return FeedbackDelivery.delivered;
  }

  @override
  Future<void> deliverWaiting() async {}
}

/// One item as the service has it, edited and started as the service would.
class _ServedItem() {
  bool isStarted = false;
  bool isReachable = true;
  late final Map<String, Object?> json = {
    'id': 'item',
    'app': 'workouts',
    'message':
        'The rest timer covers the last set when the phone is held sideways.',
    'sentAt': _ago(const Duration(hours: 5)),
    'platform': 'iOS 430x932',
    'hasScreenshot': false,
    'status': 'waiting',
    'canEdit': true,
    'conversation': <Object?>[],
  };

  static String _ago(Duration duration) =>
      clock.now().subtract(duration).toUtc().toIso8601String();

  ReceivedFeedback get feedback =>
      ReceivedFeedback.fromJson(jsonDecode(jsonEncode(json)));

  void edit(String message, {required String by, Duration? ago}) {
    json['earlierMessages'] = [
      ...json['earlierMessages'] as List? ?? const [],
      {
        'message': json['message'],
        'replacedAt': _ago(ago ?? Duration.zero),
        'replacedBy': by,
      },
    ];
    json['message'] = message;
  }

  late final FeedbackService service = FeedbackService(
    app: 'workbench',
    password: 'password',
    resolveBaseUrl: () async => isReachable ? 'http://nucbox.test' : null,
    httpClient: MockClient((request) async {
      if (request.method == 'PUT') {
        if (isStarted) {
          json
            ..['status'] = 'working'
            ..remove('canEdit');
          return http.Response('{"error": "A session has it"}', 409);
        }
        edit((jsonDecode(request.body) as Map)['message'], by: 'user');
      }
      return http.Response.bytes(utf8.encode(jsonEncode(json)), 200);
    }),
  );
}

void main() {
  for (final (name, screen) in [
    ('iphone', EScreenFixture.ethansIphone),
    ('mac', EScreenFixture.macWindow(width: 900, height: 800)),
  ]) {
    Future<void> show(
      WidgetTester tester,
      _ServedItem item,
      Future<void> Function(ERenderedScreen rendered, _KeptOutbox outbox) body,
    ) async {
      final outbox = _KeptOutbox();
      final navigatorKey = GlobalKey<NavigatorState>();
      await ERenderedScreen.show(
        tester,
        screen: screen,
        home: SendFeedbackAnywhere(
          appName: 'Workbench',
          outbox: outbox,
          navigatorKey: navigatorKey,
          routes: Navigator(
            key: navigatorKey,
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (_) => Scaffold(
                body: SafeArea(
                  child: EPageScrollView(
                    child: FeedbackDetail(
                      feedback: item.feedback,
                      stage: PipelineStage.waiting,
                      service: item.service,
                      sourceRepos: _UnusedSourceRepos(),
                      listProjects: () async => const [],
                      appIcon: null,
                      onFeedbackSelected: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        body: (rendered) => body(rendered, outbox),
      );
    }

    testWidgetsAtScreenshotMoment(
      'a waiting item is edited, says so and shows what it said ($name)',
      (tester) async {
        final item = _ServedItem()
          ..edit(
            'The rest timer covers the last set.',
            by: 'agent',
            ago: const Duration(hours: 1),
          );
        await show(tester, item, (rendered, _) async {
          expect(find.textContaining('Edited by an agent'), findsOneWidget);
          await tester.tap(find.text('Edit'));
          await rendered.settle();
          await rendered.capture('edit_dialog_$name');

          const String better = 'The rest timer covers the last two sets.';
          await tester.enterText(find.byType(TextField), better);
          await tester.pump();
          item.isReachable = false;
          await tester.tap(find.text('Save'));
          await rendered.settle();
          expect(find.textContaining('did not answer'), findsOneWidget);
          expect(find.text(better), findsOneWidget);

          item.isReachable = true;
          await tester.tap(find.text('Save'));
          await rendered.settle();
          expect(find.byType(EditMessageDialog), findsNothing);
          expect(find.text(better), findsOneWidget);
          expect(find.textContaining('Edited by you'), findsOneWidget);

          await tester.tap(find.text('2 earlier versions'));
          await rendered.settle();
          expect(
            find.text('The rest timer covers the last set.'),
            findsOneWidget,
          );
          expect(find.textContaining('held sideways'), findsOneWidget);
          await rendered.capture('earlier_versions_$name');
        });
      },
    );

    testWidgetsAtScreenshotMoment(
      'words typed while a session started go on as a follow-up ($name)',
      (tester) async {
        final item = _ServedItem()..isStarted = true;
        await show(tester, item, (rendered, outbox) async {
          await tester.tap(find.text('Edit'));
          await rendered.settle();
          await tester.enterText(find.byType(TextField), 'Both sets, always.');
          await tester.pump();
          await tester.tap(find.text('Save'));
          await rendered.settle();
          expect(find.text('Both sets, always.'), findsOneWidget);
          await rendered.capture('started_while_editing_$name');

          await tester.tap(find.text('Write as a follow-up'));
          await rendered.settle();
          expect(
            find.descendant(
              of: find.byType(FollowUpComposer),
              matching: find.text('Both sets, always.'),
            ),
            findsOneWidget,
          );
          await tester.tap(find.text('Send'));
          await rendered.settle();
          expect(
            (outbox.sent.single as FeedbackFollowUp).text,
            'Both sets, always.',
          );
        });
      },
    );

    testWidgetsAtScreenshotMoment(
      'an agent’s follow-up is not shown as mine, and a started item has no '
      'Edit ($name)',
      (tester) async {
        final item = _ServedItem();
        item.json
          ..remove('canEdit')
          ..['conversation'] = [
            {
              'id': 'one',
              'at': _ServedItem._ago(const Duration(minutes: 20)),
              'from': 'user',
              'kind': 'followUp',
              'isRead': true,
              'text': 'The clock too.',
            },
            {
              'id': 'two',
              'at': _ServedItem._ago(const Duration(minutes: 5)),
              'from': 'agent',
              'kind': 'followUp',
              'isAwaitingPickUp': true,
              'text': 'The clock is covered on the Mac as well.',
            },
          ];
        await show(tester, item, (rendered, _) async {
          expect(find.text('Edit'), findsNothing);
          expect(find.textContaining('An agent'), findsOneWidget);
          expect(find.textContaining('You'), findsOneWidget);
          await rendered.captureScrolled('agent_follow_up_$name');
        });
      },
    );
  }
}
