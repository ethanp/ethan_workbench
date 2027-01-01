import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/campaigns/campaign_screen.dart';
import 'package:workbench/campaigns/campaigns_card.dart';
import 'package:workbench/campaigns/new_campaign_dialog.dart';
import 'package:workbench/feedback/received_feedback_feed.dart';
import 'package:workbench/feedback_service/campaign.dart';

import 'support/campaign_sample.dart';
import 'support/feedback_service_sample.dart';

void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);

  Future<void> open(
    WidgetTester tester,
    EScreenFixture screen,
    Widget home,
  ) async {
    screen.apply(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        debugShowCheckedModeBanner: false,
        home: home,
      ),
    );
    await tester.pumpAndSettle();
    addTearDown(() => tester.pumpWidget(const SizedBox()));
  }

  for (final (screen, size) in [
    (EScreenFixture.ethansIphone, 'phone'),
    (EScreenFixture.macWindow(width: 640, height: 1000), 'narrow'),
    (EScreenFixture.macWindow(width: 1384, height: 1000), 'mac'),
  ]) {
    testWidgetsAtScreenshotMoment('a read campaign fits the $size', (
      tester,
    ) async {
      await open(
        tester,
        screen,
        CampaignScreen(
          campaignId: 'recovery',
          feed: ReceivedFeedbackFeed(
            sampleFeedbackService(campaigns: sampleCampaigns),
          ),
          onFeedbackSelected: (_) {},
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Done: 3 opportunities'), findsOneWidget);
      expect(find.text('File it'), findsNWidgets(2));
      if (!autoUpdateGoldenFiles) return;
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../screenshots/campaign-$size.png'),
      );
    });
  }

  for (final (screen, size) in [
    (EScreenFixture.ethansIphone, 'phone'),
    (EScreenFixture.macWindow(width: 640, height: 1000), 'narrow'),
    (EScreenFixture.macWindow(width: 1384, height: 1000), 'mac'),
  ]) {
    testWidgetsAtScreenshotMoment('an improving campaign fits the $size', (
      tester,
    ) async {
      await open(
        tester,
        screen,
        CampaignScreen(
          campaignId: 'improving',
          feed: ReceivedFeedbackFeed(
            sampleFeedbackService(campaigns: [sampleImprovingCampaign]),
          ),
          onFeedbackSelected: (_) {},
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('File it'), findsNothing);
      expect(find.text('Revert'), findsNWidgets(2));
      // The one under way and the one queued can still be turned down.
      expect(find.text('Dismiss'), findsNWidgets(2));
      if (!autoUpdateGoldenFiles) return;
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../screenshots/campaign-improve-$size.png'),
      );
    });
  }

  for (final (screen, size) in [
    (EScreenFixture.ethansIphone, 'phone'),
    (EScreenFixture.macWindow(width: 640, height: 1000), 'narrow'),
    (EScreenFixture.macWindow(width: 1384, height: 1000), 'mac'),
  ]) {
    testWidgetsAtScreenshotMoment('the account of a campaign fits the $size', (
      tester,
    ) async {
      await open(
        tester,
        screen,
        CampaignScreen(
          campaignId: 'ended',
          feed: ReceivedFeedbackFeed(
            sampleFeedbackService(campaigns: [sampleEndedCampaign]),
          ),
          onFeedbackSelected: (_) {},
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Done: met'), findsOneWidget);
      if (autoUpdateGoldenFiles) {
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../screenshots/campaign-account-$size.png'),
        );
      }

      await tester.tap(find.textContaining('failed deploy, phone:'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Evidence (3)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('3 actions, 1 screen,'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (screen, size, isCompact) in [
    (EScreenFixture.ethansIphone, 'phone', true),
    (EScreenFixture.macWindow(width: 640, height: 420), 'narrow', true),
    (EScreenFixture.macWindow(width: 1200, height: 380), 'mac', false),
  ]) {
    testWidgetsAtScreenshotMoment('the card with the idle cycles fits the '
        '$size', (tester) async {
      await open(
        tester,
        screen,
        Scaffold(
          body: SafeArea(
            child: SingleChildScrollView(
              child: CampaignsCard(
                campaigns: [
                  for (final campaign in [
                    sampleIdleCycleCampaign,
                    ...sampleCampaigns,
                  ])
                    Campaign.fromJson(campaign),
                ],
                loadError: null,
                isCompact: isCompact,
                idleCycles: sampleIdleCycles(screenshotMoment),
                onIdleCyclesSwitched: (_) {},
                now: screenshotMoment,
                onNewSelected: () {},
                onSelected: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        find.text(
          'Past 4 weeks: 6 cycles · 37.2M tokens · 2 improved their figure · '
          '1 not yet known',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Consider turning it off'), findsOneWidget);
      if (!autoUpdateGoldenFiles) return;
      await expectLater(
        find.byType(CampaignsCard),
        matchesGoldenFile('../screenshots/campaigns-card-$size.png'),
      );
    });
  }

  testWidgets('a new campaign cannot be about my private apps', (tester) async {
    await open(
      tester,
      EScreenFixture.ethansIphone,
      const Scaffold(
        body: NewCampaignDialog(apps: ['tagger', 'viant', 'workouts']),
      ),
    );
    expect(find.text('viant'), findsNothing);
    expect(find.text('tagger'), findsNothing);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'workouts'))
          .selected,
      isTrue,
    );
  });

  testWidgetsAtScreenshotMoment('a new campaign needs an objective', (
    tester,
  ) async {
    await open(
      tester,
      EScreenFixture.ethansIphone,
      const Scaffold(
        body: NewCampaignDialog(apps: ['finances', 'workbench', 'workouts']),
      ),
    );
    FilledButton start() =>
        tester.widget<FilledButton>(find.byType(FilledButton));
    expect(start().onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'Make logging a set faster');
    await tester.pumpAndSettle();
    expect(start().onPressed, isNotNull);
    expect(tester.takeException(), isNull);
    if (!autoUpdateGoldenFiles) return;
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../screenshots/campaign-new-phone.png'),
    );
  });
}
