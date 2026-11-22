import 'package:ethan_workbench/deploy/deploy_platform.dart';
import 'package:ethan_workbench/projects/project_workbench_row.dart';
import 'package:ethan_workbench/projects/workbench_project.dart';
import 'package:ethan_workbench/projects/workbench_row_identity.dart';
import 'package:ethan_workbench/run/local_run_state.dart';
import 'package:ethan_workbench/ui/widgets/e_action_cluster.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const project = WorkbenchProject(
    projectId: 'spend_trends',
    name: 'spend_trends',
    path: '/tmp/spend_trends',
    platforms: {DeployPlatform.macos, DeployPlatform.ios},
  );

  Future<void> pumpRow(WidgetTester tester, double width) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(Size(width, 600));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ProjectWorkbenchRow(
              project: project,
              platforms: const [DeployPlatform.macos, DeployPlatform.ios],
              runStateFor: (_) => LocalRunState.idle,
              canRunLocally: true,
              showLineAge: true,
              showCommit: true,
              onLineAge: () {},
              onDeploy: (_) {},
              onRun: (_) {},
              onStopRun: (_) {},
              onOpenOngoingDeploy: () {},
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  }

  Finder platformCluster(String railLabel) => find.ancestor(
    of: find.text(railLabel),
    matching: find.byType(EActionCluster),
  );

  testWidgets('platform clusters sit side by side, top-aligned', (
    tester,
  ) async {
    await pumpRow(tester, 1300);
    final Offset macosOrigin = tester.getTopLeft(platformCluster('macOS'));
    final Offset iosOrigin = tester.getTopLeft(platformCluster('iOS'));
    expect(iosOrigin.dy, macosOrigin.dy);
    expect(iosOrigin.dx, greaterThan(macosOrigin.dx));
  });

  testWidgets('every cluster stacks its cells, Line age over Commit', (
    tester,
  ) async {
    await pumpRow(tester, 1300);
    for (final railLabel in ['macOS', 'iOS']) {
      final Finder cluster = platformCluster(railLabel);
      final List<double> cellTops = tester
          .widgetList(find.descendant(of: cluster, matching: find.text('Run')))
          .map((run) => tester.getTopLeft(find.byWidget(run)).dy)
          .toList();
      final double deployTop = tester
          .getTopLeft(
            find.descendant(of: cluster, matching: find.text('Deploy')),
          )
          .dy;
      for (final double runTop in cellTops) {
        expect(deployTop, greaterThan(runTop), reason: railLabel);
      }
    }
    expect(
      tester.getTopLeft(find.text('Commit')).dy,
      greaterThan(tester.getTopLeft(find.text('Line age')).dy),
    );
  });

  testWidgets('identity centers on the row height', (tester) async {
    await pumpRow(tester, 1300);
    final Rect identity = tester.getRect(find.byType(WorkbenchRowIdentity));
    final Rect iosCluster = tester.getRect(platformCluster('iOS'));
    expect(identity.center.dy, closeTo(iosCluster.center.dy, 1));
  });
}
