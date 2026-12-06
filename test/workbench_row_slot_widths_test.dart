import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/projects/workbench_row_detail.dart';
import 'package:workbench/projects/workbench_row_layout.dart';
import 'package:workbench/ui/widgets/workbench_action_cluster.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const columns = WorkbenchRowColumns(
    platforms: [DeployPlatform.ios, DeployPlatform.macos],
    canRunLocally: true,
    showSource: true,
  );

  WorkbenchRowSlotWidths widthsAt(double maxWidth) =>
      columns.widthsFor(maxWidth, compact: false, textScale: 1);

  double boundaryOf(WorkbenchRowDetails details) =>
      columns.rowWidthShowing(details, compact: false, textScale: 1);

  test('each level shows from its boundary; one pixel under, the next', () {
    final List<WorkbenchRowDetails> levels = WorkbenchRowDetails.narrowing;
    for (var index = 0; index < levels.length - 1; index++) {
      final WorkbenchRowDetails details = levels[index];
      expect(boundaryOf(levels[index + 1]), lessThan(boundaryOf(details)));
      expect(widthsAt(boundaryOf(details)).details, details);
      expect(widthsAt(boundaryOf(details) - 1).details, levels[index + 1]);
    }
  });

  test('a level never occupies more than its boundary', () {
    for (final WorkbenchRowDetails details in WorkbenchRowDetails.narrowing) {
      final double boundary = boundaryOf(details);
      expect(
        widthsAt(boundary).occupied(columnGap: WorkbenchRowLayout.columnGap),
        lessThanOrEqualTo(boundary),
      );
    }
  });

  test('SOURCE outlasts RUN names, status words, and DEPLOY ages', () {
    final WorkbenchRowDetails iconsBesideSource = WorkbenchRowDetails.narrowing
        .firstWhere((details) => !details.shows(WorkbenchRowDetail.deployAges));
    final WorkbenchRowSlotWidths widths = widthsAt(
      boundaryOf(iconsBesideSource),
    );
    expect(widths.source, greaterThan(0));
    expect(widths.run, WorkbenchActionCluster.iconOnlyWidth);
    expect(widths.deploy, WorkbenchActionCluster.iconOnlyWidth);
  });

  test('without its spare room the identity is at its minimum', () {
    final WorkbenchRowDetails snugIdentity = WorkbenchRowDetails.narrowing
        .firstWhere(
          (details) => !details.shows(WorkbenchRowDetail.identitySpareRoom),
        );
    expect(
      widthsAt(boundaryOf(snugIdentity)).identity,
      WorkbenchRowLayout.identityMinWidth,
    );
  });
}
