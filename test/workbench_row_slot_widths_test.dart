import 'package:ethan_workbench/projects/workbench_row_layout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  WorkbenchRowSlotWidths allocate(double maxWidth, {bool showSource = true}) =>
      WorkbenchRowSlotWidths.allocate(
        maxWidth: maxWidth,
        runDeviceCount: 3,
        platformCount: 2,
        compact: false,
        showSource: showSource,
      );

  test('a wide row gives every column its preferred width', () {
    final WorkbenchRowSlotWidths widths = allocate(1400);
    expect(widths.identity, WorkbenchRowLayout.identityMaxWidth);
    expect(
      widths.run,
      WorkbenchRowLayout.runWidth(
        runDeviceCount: 3,
        tile: WorkbenchRowLayout.runTileWidth,
      ),
    );
    expect(widths.deploy, WorkbenchRowLayout.deployWidth);
    expect(widths.source, WorkbenchRowLayout.sourceWidth);
  });

  test('RUN and DEPLOY narrow before SOURCE hides', () {
    final WorkbenchRowSlotWidths preferred = allocate(1400);
    final WorkbenchRowSlotWidths narrower = allocate(
      preferred.occupied(columnGap: WorkbenchRowLayout.columnGap) - 60,
    );
    expect(narrower.source, WorkbenchRowLayout.sourceWidth);
    expect(narrower.identity, WorkbenchRowLayout.identityMaxWidth);
    expect(narrower.run, lessThan(preferred.run));
    expect(narrower.deploy, lessThan(preferred.deploy));
  });

  test('allocated slots never occupy more than the inner width', () {
    const budgets = [120.0, 200.0, 280.0, 400.0, 600.0, 800.0, 1400.0];
    for (final maxWidth in budgets) {
      for (final showSource in [true, false]) {
        expect(
          allocate(
            maxWidth,
            showSource: showSource,
          ).occupied(columnGap: WorkbenchRowLayout.columnGap),
          lessThanOrEqualTo(maxWidth),
          reason: 'maxWidth=$maxWidth showSource=$showSource',
        );
      }
    }
  });
}
