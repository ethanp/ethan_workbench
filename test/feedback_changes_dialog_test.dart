import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_ui/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/feedback/feedback_changes.dart';
import 'package:workbench/feedback/feedback_result_panel.dart';
import 'package:workbench/feedback/received_feedback.dart';

import 'support/feedback_service_sample.dart';

/// The Changes button of a result and the diff it opens.
void main() {
  setUpAll(() async {
    await ETheme.loadAssetsForWidgetTests();
    // The diff's font, which would otherwise draw as blocks.
    final codeFont = FontLoader('SeriousShanns Nerd Font Mono')
      ..addFont(
        rootBundle.load('fonts/SeriousShannsNerdFontMono-Regular.otf'),
      );
    await codeFont.load();
  });

  String fileDiff(String path, List<String> hunk) => [
    'diff --git a/$path b/$path',
    '--- a/$path',
    '+++ b/$path',
    ...hunk,
  ].join('\n');

  final changes = <String, Object?>{
    'commits': <Object?>[],
    'repos': [
      {
        'repo': 'Flutter/workouts',
        'diff': [
          fileDiff('lib/session/rest_timer_bar.dart', [
            '@@ -8,9 +8,11 @@ class RestTimerBar extends StatelessWidget {',
            '   @override',
            '   Widget build(BuildContext context) {',
            '-    return Positioned(',
            '-      bottom: 0,',
            '-      child: _countdown(context),',
            '+    return SafeArea(',
            '+      top: false,',
            '+      child: Padding(',
            '+        padding: ELayout.pagePadding,',
            '+        child: _countdown(context),',
            '+      ),',
            '     );',
            '   }',
          ]),
          fileDiff('lib/session/session_screen.dart', [
            '@@ -40,4 +40,4 @@ Widget _sessionBody(WorkoutSession session) {',
            '--- an old comment',
            '-    return Stack(',
            '+    return Column(',
            '       children: [',
          ]),
          // A second run that could not be combined with the first.
          fileDiff('lib/session/session_screen.dart', [
            '@@ -90,2 +90,3 @@',
            '+      if (session.isResting) RestTimerBar(session: session),',
            '       ],',
          ]),
          fileDiff('test/session/rest_timer_test.dart', [
            '@@ -0,0 +1,900 @@',
            for (var line = 1; line <= 900; line++) '+// line $line',
          ]),
        ].join('\n'),
      },
      {
        'repo': 'Flutter/ethan_ui',
        'diff': fileDiff('lib/theme/e_layout.dart', [
          '@@ -3,2 +3,2 @@',
          '-  static const pagePadding = EdgeInsets.all(12);',
          '+  static const pagePadding = EdgeInsets.all(16);',
        ]),
      },
    ],
  };

  final resolved = ReceivedFeedback(
    id: 'resolved',
    app: 'workouts',
    message: 'The rest timer covers the last set.',
    sentAt: DateTime(2026, 12, 29),
    platform: 'iOS 430x932',
    status: FeedbackStatus.resolved,
    hasScreenshot: false,
    resolvedAt: DateTime(2026, 12, 30),
    resolution: 'Moved the rest timer under the set list.',
    changeCounts: const FeedbackChangeCounts(
      commitCount: 3,
      repoCount: 2,
      added: 909,
      removed: 5,
    ),
  );

  Future<void> openChanges(
    WidgetTester tester, {
    required EScreenFixture screen,
    Map<String, Object?>? served,
  }) async {
    screen.apply(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: FeedbackResultPanel(
            feedback: resolved,
            service: sampleFeedbackService(changes: served),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Changes'));
    await tester.pumpAndSettle();
  }

  Future<void> updateScreenshot(WidgetTester tester, String name) async {
    if (!autoUpdateGoldenFiles) return;
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../screenshots/$name.png'),
    );
  }

  test('a file of two runs reads as one, removed comments included', () {
    final FeedbackChanges read = FeedbackChanges.fromJson(changes);
    final screenFile = read.repos.first.files[1];
    expect(read.fileCount, 4);
    expect((screenFile.added, screenFile.removed), (2, 2));
    expect(screenFile.lines.map((line) => line.patchLine), [
      '@@ -40,4 +40,4 @@ Widget _sessionBody(WorkoutSession session) {',
      '--- an old comment',
      '-    return Stack(',
      '+    return Column(',
      '       children: [',
      '@@ -90,2 +90,3 @@',
      '+      if (session.isResting) RestTimerBar(session: session),',
      '       ],',
    ]);
  });

  testWidgets('the Mac lists the files by repo beside their diffs', (
    tester,
  ) async {
    await openChanges(
      tester,
      screen: EScreenFixture.macWindow(width: 1440, height: 900),
      served: changes,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('3 commits combined, 2 repos'), findsOneWidget);
    expect(find.text('WORKOUTS'), findsOneWidget);
    expect(find.text('ETHAN_UI'), findsOneWidget);
    await updateScreenshot(tester, 'feedback-changes-mac');

    await tester.tap(find.text('rest_timer_test.dart'));
    await tester.pumpAndSettle();
    final Finder showAll = find.text('Show all 901 lines');
    await tester.ensureVisible(showAll);
    await tester.tap(showAll);
    await tester.pumpAndSettle();
    // Picking another file leaves the long one whole.
    await tester.tap(find.text('e_layout.dart'));
    await tester.pumpAndSettle();
    expect(showAll, findsNothing);
  });

  testWidgets('a narrow Mac window keeps both columns readable', (tester) async {
    await openChanges(
      tester,
      screen: EScreenFixture.macWindow(width: 900, height: 700),
      served: changes,
    );
    expect(tester.takeException(), isNull);
    await updateScreenshot(tester, 'feedback-changes-mac-narrow');
  });

  testWidgets('the phone fills the screen with the diffs under each repo', (
    tester,
  ) async {
    await openChanges(
      tester,
      screen: EScreenFixture.ethansIphone,
      served: changes,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('WORKOUTS'), findsOneWidget);
    await updateScreenshot(tester, 'feedback-changes-iphone');
  });

  testWidgets('a diff that cannot be read can be asked for again', (
    tester,
  ) async {
    await openChanges(tester, screen: EScreenFixture.ethansIphone);
    expect(find.text('The changes could not be read'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });
}
