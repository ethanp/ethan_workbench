import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_workbench/deploy/deploy_history_screen.dart';
import 'package:ethan_workbench/deploy/deploy_job.dart';
import 'package:ethan_workbench/deploy/deploy_platform.dart';
import 'package:ethan_workbench/deploy/deploy_run_record.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/projects_screen_sample.dart';

/// The meSim simulator's screen in logical points (1290x2796 at 3x), with the
/// text size the simulator is set to.
const _meSimScreenSize = Size(430, 932);
const _meSimTextScaler = TextScaler.linear(1.235);

/// The History tab as it opens on the phone: no text may be cut off, and the
/// golden shows how it looks.
void main() {
  setUpAll(ETheme.loadFontsForWidgetTests);

  DeployRunRecord deploy(
    String projectName,
    DeployPlatform platform, {
    required Duration startedAgo,
    required Duration took,
    bool force = false,
    DeployJobStatus status = DeployJobStatus.succeeded,
  }) {
    final DateTime startedAt = DateTime.now().subtract(startedAgo);
    return DeployRunRecord(
      runId: '$projectName-${platform.name}-${startedAgo.inMinutes}',
      projectId: projectName,
      projectName: projectName,
      platform: platform,
      force: force,
      status: status,
      startedAt: startedAt,
      finishedAt: startedAt.add(took),
    );
  }

  testWidgets('history fits the meSim screen without cutting off text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = _meSimScreenSize * 3;
    addTearDown(tester.view.reset);

    final trigger = sampleDeployTrigger(
      const [],
      deployHistory: [
        deploy(
          'spend_trends',
          DeployPlatform.macos,
          startedAgo: const Duration(minutes: 25),
          took: const Duration(minutes: 1, seconds: 58),
        ),
        deploy(
          'ethan_workbench',
          DeployPlatform.macos,
          startedAgo: const Duration(minutes: 25),
          took: const Duration(minutes: 1, seconds: 26),
          force: true,
        ),
        deploy(
          'ethan_workbench',
          DeployPlatform.ios,
          startedAgo: const Duration(minutes: 26),
          took: const Duration(minutes: 1, seconds: 17),
          status: DeployJobStatus.failed,
        ),
        deploy(
          'weather',
          DeployPlatform.macos,
          startedAgo: const Duration(hours: 11),
          took: const Duration(seconds: 41),
        ),
        deploy(
          'a_project_with_a_very_long_name',
          DeployPlatform.ios,
          startedAgo: const Duration(days: 3),
          took: const Duration(minutes: 12, seconds: 5),
          force: true,
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ETheme.material3Dark,
        debugShowCheckedModeBanner: false,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: _meSimTextScaler),
          child: child!,
        ),
        home: DeployHistoryScreen(trigger: trigger),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    final List<String> truncated = [
      for (final RenderParagraph paragraph in tester.renderObjectList(
        find.byType(RichText),
      ))
        if (paragraph.didExceedMaxLines) paragraph.text.toPlainText(),
    ];
    expect(truncated, isEmpty);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../screenshots/history-iphone14promax.png'),
    );
    // The history screen polls on a timer; end it before the test ends.
    await tester.pumpWidget(const SizedBox());
  });
}
