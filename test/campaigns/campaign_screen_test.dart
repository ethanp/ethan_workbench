import 'dart:convert';

import 'package:ethan_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:workbench/campaigns/campaign_requests.dart';
import 'package:workbench/campaigns/campaign_screen.dart';
import 'package:workbench/campaigns/campaigns_card.dart';
import 'package:workbench/feedback/received_feedback_feed.dart';
import 'package:workbench/feedback_service/campaign.dart';

import '../support/campaign_sample.dart';
import '../support/feedback_service_sample.dart';

void main() {
  late List<http.Request> changes;
  late List<String> opened;

  Widget screenOf(String campaignId) {
    changes = [];
    opened = [];
    return CampaignScreen(
      campaignId: campaignId,
      opened: CampaignsReading(
        campaigns: [
          for (final each in sampleCampaigns) Campaign.fromJson(each),
        ],
        repos: sampleCampaignRepos,
      ),
      feed: ReceivedFeedbackFeed(
        sampleFeedbackService(
          campaigns: sampleCampaigns,
          onCampaignChanged: changes.add,
        ),
      ),
      iconsByRepo: const {},
      onFeedbackSelected: opened.add,
    );
  }

  Map<String, dynamic> lastSent() =>
      jsonDecode(changes.last.body) as Map<String, dynamic>;

  /// Renews a picture of the product guide, when asked to.
  Future<void> keepForGuide(String picture) async {
    if (!autoUpdateGoldenFiles) return;
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../../screenshots/$picture.png'),
    );
  }

  for (final (EScreenFixture screen, String name) in [
    (EScreenFixture.ethansIphone, 'phone'),
    (EScreenFixture.macWindow(width: 1280, height: 860), 'mac'),
  ]) {
    testWidgetsAtScreenshotMoment('on $name, wins are paged through, read and '
        'filed', (tester) async {
      await ERenderedScreen.show(
        tester,
        screen: screen,
        home: screenOf('deep'),
        body: (rendered) async {
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('repo workouts')),
            100,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(
            find.byKey(const ValueKey('repo workouts')),
          );
          await rendered.settle();
          await tester.tap(find.byKey(const ValueKey('repo workouts')));
          await rendered.settle();
          expect(find.text('Repo 10 of 10'), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('pick timer')));
          await tester.tap(find.byKey(const ValueKey('pick ending')));
          await rendered.settle();
          expect(find.text('2 and 7 picked'), findsOneWidget);
          await rendered.capture('campaign_$name');
          await keepForGuide('campaign-$name');

          await tester.enterText(
            find.byKey(const ValueKey('words workouts')),
            'Keep the sound',
          );
          await rendered.settle();
          await tester.tap(find.text('File as one'));
          await rendered.settle();
          expect(changes.single.url.path, '/campaigns/deep/file');
          expect(
            lastSent(),
            allOf(
              containsPair('winIds', ['timer', 'ending']),
              containsPair('isOne', true),
              containsPair('words', 'Keep the sound'),
              containsPair('repo', 'workouts'),
            ),
          );
          expect(find.textContaining('picked'), findsNothing);

          await tester.tap(find.text('Filed ›'));
          expect(opened, ['filed-plan']);

          await tester.tap(find.text('One RestTimer that owns its countdown'));
          await rendered.settle();
          expect(find.text('Domain'), findsOneWidget);
          expect(
            find.bySemanticsLabel(RegExp('RestTimer owns Countdown')),
            findsOneWidget,
          );
          await rendered.capture('design_doc_$name');
          await keepForGuide('design-doc-$name');
          if (name == 'phone') {
            for (var page = 2; page <= 4; page++) {
              await tester.drag(
                find.byType(SingleChildScrollView).first,
                const Offset(0, -560),
              );
              await rendered.settle();
              await rendered.capture('design_doc_${name}_$page');
            }
          }
          await tester.tap(find.text('File it'));
          await rendered.settle();
          expect(lastSent(), containsPair('winIds', ['timer']));
        },
      );
    });

    testWidgetsAtScreenshotMoment('on $name, the schedule is changed', (
      tester,
    ) async {
      await ERenderedScreen.show(
        tester,
        screen: screen,
        home: screenOf('backlog'),
        body: (rendered) async {
          expect(find.textContaining('10 to update'), findsOneWidget);
          await rendered.capture('backlog_$name');
          await tester.tap(find.text('Schedule ›'));
          await rendered.settle();
          await tester.tap(find.text('Tue'));
          await tester.ensureVisible(find.text('infra'));
          await rendered.settle();
          await tester.tap(find.text('infra'));
          await rendered.settle();
          await rendered.capture('schedule_$name');
          if (name == 'phone') await keepForGuide('campaign-schedule-phone');
          await tester.tap(find.text('Save'));
          await rendered.settle();
          expect(changes.single.method, 'PUT');
          expect(lastSent()['weekdays'], unorderedEquals([1, 2, 4]));
          expect(lastSent()['leftOutRepos'], ['infra']);
        },
      );
    });
  }

  testWidgetsAtScreenshotMoment(
    'a swipe goes to the next repo, and words alone '
    'file from its list',
    (tester) async {
      await ERenderedScreen.show(
        tester,
        home: screenOf('deep'),
        body: (rendered) async {
          expect(find.text('Repo 1 of 10'), findsOneWidget);
          await tester.fling(
            find.byType(PageView),
            const Offset(-300, 0),
            1200,
          );
          await rendered.settle();
          expect(find.text('Repo 2 of 10'), findsOneWidget);
          await tester.enterText(
            find.byKey(const ValueKey('words books')),
            '1 to 3 as one',
          );
          await rendered.settle();
          await tester.tap(find.text('File it'));
          await rendered.settle();
          expect(
            lastSent(),
            allOf(
              containsPair('repo', 'books'),
              containsPair('winIds', isEmpty),
              containsPair('words', '1 to 3 as one'),
            ),
          );
        },
      );
    },
  );

  testWidgetsAtScreenshotMoment('the card says when each runs and how many '
      'wins wait', (tester) async {
    await ERenderedScreen.show(
      tester,
      screen: const EScreenFixture(
        name: 'card',
        logicalSize: Size(430, 190),
        pixelRatio: 3,
        platform: TargetPlatform.iOS,
        textScale: 1,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: CampaignsCard(
            campaigns: [
              for (final each in sampleCampaigns) Campaign.fromJson(each),
            ],
            loadError: null,
            onNewSelected: () {},
            onSelected: (_) {},
          ),
        ),
      ),
      body: (rendered) async {
        expect(find.text('60 wins'), findsOneWidget);
        await rendered.capture('campaigns_card');
        await keepForGuide('campaigns-card-phone');
      },
    );
  });
}
