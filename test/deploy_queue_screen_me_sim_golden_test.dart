import 'package:clock/clock.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_workbench/deploy/deploy_checklist.dart';
import 'package:ethan_workbench/deploy/deploy_job.dart';
import 'package:ethan_workbench/deploy/deploy_platform.dart';
import 'package:ethan_workbench/deploy/deploy_queue.dart';
import 'package:ethan_workbench/deploy/deploy_queue_screen.dart';
import 'package:ethan_workbench/deploy/deploy_trigger.dart';
import 'package:ethan_workbench/projects/active_deploy_watch.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/projects_screen_sample.dart';

/// The meSim simulator's screen in logical points, at the text size the
/// simulator is set to.
const _meSimScreenSize = Size(430, 932);
const _meSimTextScaler = TextScaler.linear(1.235);

final DateTime _now = DateTime(2026, 11, 29, 14, 30, 40);

DeployJob _deployJob(
  String projectName,
  DeployPlatform platform, {
  required DeployJobStatus status,
  Duration startedAgo = Duration.zero,
  bool force = false,
  List<DeployChecklistItem> checklist = const [],
}) {
  return DeployJob(
    jobId: '$projectName-${platform.name}',
    projectId: projectName,
    projectName: projectName,
    platform: platform,
    force: force,
    status: status,
    log: '',
    createdAt: _now.subtract(startedAgo),
    checklist: checklist,
  );
}

/// A full deploy with the first [finishedSteps] steps done and the next active.
List<DeployChecklistItem> _checklistAtStep(int finishedSteps) {
  final List<DeployChecklistItem> planned = DeployChecklist.planned(
    platform: DeployPlatform.ios,
    force: false,
  );
  return [
    for (var index = 0; index < planned.length; index++)
      if (index < finishedSteps)
        planned[index].asDone(at: _now)
      else if (index == finishedSteps)
        planned[index].asActive(at: _now)
      else
        planned[index],
  ];
}

/// Rebuilds the queue screen whenever its watch reports a change, as the
/// phone's tab bar does.
class const _QueueScreenHarness({required final DeployTrigger trigger})
    extends StatefulWidget {
  @override
  State<_QueueScreenHarness> createState() => _QueueScreenHarnessState();
}

class _QueueScreenHarnessState() extends State<_QueueScreenHarness> {
  late final ActiveDeployWatch _activeDeploy = ActiveDeployWatch(
    trigger: widget.trigger,
    onActiveDeployChanged: () => setState(() {}),
  )..start();

  @override
  void dispose() {
    _activeDeploy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DeployQueueScreen(
      trigger: widget.trigger,
      activeDeploy: _activeDeploy,
    );
  }
}

Future<void> _pumpQueueScreen(
  WidgetTester tester,
  DeployTrigger trigger,
) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = _meSimScreenSize * 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ETheme.material3Dark,
      debugShowCheckedModeBanner: false,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: _meSimTextScaler),
        child: child!,
      ),
      home: _QueueScreenHarness(trigger: trigger),
    ),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

Future<void> _expectNoTruncatedText(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  final List<String> truncated = [
    for (final RenderParagraph paragraph in tester.renderObjectList(
      find.byType(RichText),
    ))
      if (paragraph.didExceedMaxLines) paragraph.text.toPlainText(),
  ];
  expect(truncated, isEmpty);
}

/// The Queue tab as it opens on the phone: no text may be cut off, and the
/// goldens show how it looks.
void main() {
  setUpAll(ETheme.loadFontsForWidgetTests);

  testWidgets('queue with a running deploy and three waiting', (tester) async {
    await withClock(Clock.fixed(_now), () async {
      final DeployJob ongoing = _deployJob(
        'ethan_workbench',
        DeployPlatform.ios,
        status: DeployJobStatus.running,
        startedAgo: const Duration(minutes: 1, seconds: 12),
        checklist: _checklistAtStep(2),
      );
      await _pumpQueueScreen(
        tester,
        sampleDeployTrigger(
          const [],
          activeJob: ongoing,
          deployQueue: DeployQueue(
            waiting: [
              _deployJob(
                'spend_trends',
                DeployPlatform.macos,
                status: DeployJobStatus.waiting,
              ),
              _deployJob(
                'a_project_with_a_very_long_name',
                DeployPlatform.ios,
                status: DeployJobStatus.waiting,
                force: true,
              ),
              _deployJob(
                'weather',
                DeployPlatform.ios,
                status: DeployJobStatus.waiting,
              ),
            ],
            restartAfterQueue: true,
          ),
        ),
      );
      expect(find.text('Now'.toUpperCase()), findsOneWidget);
      expect(find.byTooltip('Remove from queue'), findsNWidgets(3));
      await _expectNoTruncatedText(tester);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../screenshots/queue-iphone14promax.png'),
      );
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('idle queue says so', (tester) async {
    await _pumpQueueScreen(tester, sampleDeployTrigger(const []));
    expect(find.text('Queue is idle'), findsOneWidget);
    await _expectNoTruncatedText(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../screenshots/queue-idle-iphone14promax.png'),
    );
    await tester.pumpWidget(const SizedBox());
  });
}
