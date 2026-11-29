import 'package:ethan_ui/theme/e_layout.dart';

import '../deploy/deploy_platform.dart';
import 'workbench_row_run_column.dart';

/// Preferred and narrowest widths for the identity and RUN / DEPLOY / SOURCE
/// columns, shared by every row and the column headers above them.
abstract final class WorkbenchRowLayout() {
  /// Fits a live tile's stop control beside `Mac` over `Exception`.
  static double get runTileWidth =>
      (8.0 * 2 + 18 + 6 + 62.0 * ELayout.typeScale).ceilToDouble();

  /// Icon and short label (`Sim`).
  static const runTileFloor = 52.0;

  /// Fits `🚀 iPhone  12h ago  [Changed]` on one line.
  /// The narrowest deploy cell is its icon and the widest status chip, which
  /// grows with the user's text size.
  static const deployWidth = 210.0;
  static double deployFloorAt(double textScale) =>
      8.0 * 2 + 18 + 6 + 64.0 * textScale;

  /// Fits `Commit  +1.2k / -502` on one line.
  static double get sourceWidth =>
      (8.0 * 2 + 14 + 6 * 2 + 118.0 * ELayout.typeScale).ceilToDouble();

  static const columnGap = 10.0;
  static const compactColumnGap = 6.0;

  /// Icon-above-name column — sized for typical project names.
  static const identityMaxWidth = 140.0;
  static const compactIdentityMaxWidth = 112.0;

  /// Identity keeps at least this much; the row must always say which app
  /// it is.
  static const identityMinWidth = 76.0;

  static const rowPadH = 14.0;
  static const compactRowPadH = 8.0;
  static const rowPadV = 12.0;

  static double runWidth({required int runDeviceCount, required double tile}) =>
      runDeviceCount == 0 ? 0 : runDeviceCount * tile + (runDeviceCount - 1);
}

/// Which columns the project list shows. Every row and the column headers
/// allocate from the same instance, so columns line up down the list.
class const WorkbenchRowColumns({
  /// The screen's preferred platforms, not one project's.
  required final List<DeployPlatform> platforms,
  required final bool canRunLocally,
  required final bool showSource,
}) {
  int get runDeviceCount => canRunLocally
      ? platforms.fold(
          0,
          (count, platform) => count + platform.runDevices.length,
        )
      : 0;

  WorkbenchRowSlotWidths widthsFor(
    double maxWidth, {
    required bool compact,
    required double textScale,
  }) => WorkbenchRowSlotWidths.allocate(
    maxWidth: maxWidth,
    textScale: textScale,
    runDeviceCount: runDeviceCount,
    platformCount: platforms.length,
    compact: compact,
    showSource: showSource,
  );

  /// Width at which every slot sits at its preferred width; further width is
  /// blank inside the row (list padding is not included).
  double saturatedRowWidth({required bool compact}) {
    final double rowPadH = compact
        ? WorkbenchRowLayout.compactRowPadH
        : WorkbenchRowLayout.rowPadH;
    return rowPadH * 2 +
        WorkbenchRowSlotWidths.preferred(
          runDeviceCount: runDeviceCount,
          platformCount: platforms.length,
          compact: compact,
          showSource: showSource,
        ).occupied(
          columnGap: compact
              ? WorkbenchRowLayout.compactColumnGap
              : WorkbenchRowLayout.columnGap,
        );
  }
}

/// Widths of a row's slots; a zero width hides that slot.
class const WorkbenchRowSlotWidths({
  required final double identity,
  required final double run,
  required final double deploy,
  required final double source,
}) {
  /// Every column at its preferred width when it fits. Otherwise RUN and
  /// DEPLOY narrow toward their floors, then SOURCE hides, then identity
  /// narrows to its minimum, then hides.
  factory allocate({
    required double maxWidth,
    required int runDeviceCount,
    required int platformCount,
    required bool compact,
    required bool showSource,
    double textScale = 1.0,
  }) {
    const hidden = WorkbenchRowSlotWidths(
      identity: 0,
      run: 0,
      deploy: 0,
      source: 0,
    );
    if (!maxWidth.isFinite || maxWidth <= 0) return hidden;

    final double columnGap = compact
        ? WorkbenchRowLayout.compactColumnGap
        : WorkbenchRowLayout.columnGap;
    final preferred = WorkbenchRowSlotWidths.preferred(
      runDeviceCount: runDeviceCount,
      platformCount: platformCount,
      compact: compact,
      showSource: showSource,
    );
    final narrowest = WorkbenchRowSlotWidths(
      identity: preferred.identity,
      run: WorkbenchRowLayout.runWidth(
        runDeviceCount: runDeviceCount,
        tile: WorkbenchRowLayout.runTileFloor,
      ),
      deploy: platformCount > 0
          ? WorkbenchRowLayout.deployFloorAt(textScale)
          : 0,
      source: preferred.source,
    );
    for (final double source in {preferred.source, 0.0}) {
      final WorkbenchRowSlotWidths fitted = narrowest
          .withSource(source)
          ._widenedToward(preferred.withSource(source), maxWidth, columnGap);
      if (fitted.occupied(columnGap: columnGap) <= maxWidth) return fitted;
    }

    final WorkbenchRowSlotWidths noIdentity = narrowest
        .withSource(0)
        .withIdentity(0);
    final double identityBudget =
        maxWidth - noIdentity.occupied(columnGap: columnGap) - ELayout.spaceMd;
    if (identityBudget >= WorkbenchRowLayout.identityMinWidth) {
      return noIdentity.withIdentity(identityBudget);
    }
    return noIdentity._scaledToFit(maxWidth, columnGap);
  }

  factory preferred({
    required int runDeviceCount,
    required int platformCount,
    required bool compact,
    required bool showSource,
  }) {
    return WorkbenchRowSlotWidths(
      identity: compact
          ? WorkbenchRowLayout.compactIdentityMaxWidth
          : WorkbenchRowLayout.identityMaxWidth,
      run: WorkbenchRowLayout.runWidth(
        runDeviceCount: runDeviceCount,
        tile: WorkbenchRowLayout.runTileWidth,
      ),
      deploy: platformCount > 0 ? WorkbenchRowLayout.deployWidth : 0,
      source: showSource ? WorkbenchRowLayout.sourceWidth : 0,
    );
  }

  WorkbenchRowSlotWidths withSource(double sourceWidth) =>
      WorkbenchRowSlotWidths(
        identity: identity,
        run: run,
        deploy: deploy,
        source: sourceWidth,
      );

  WorkbenchRowSlotWidths withIdentity(double identityWidth) =>
      WorkbenchRowSlotWidths(
        identity: identityWidth,
        run: run,
        deploy: deploy,
        source: source,
      );

  /// RUN and DEPLOY grow from these widths toward [preferred] by the same
  /// fraction until the row is full.
  WorkbenchRowSlotWidths _widenedToward(
    WorkbenchRowSlotWidths preferred,
    double maxWidth,
    double columnGap,
  ) {
    final double narrowestWidth = occupied(columnGap: columnGap);
    final double growth =
        preferred.occupied(columnGap: columnGap) - narrowestWidth;
    if (growth <= 0) return this;
    final double fraction = ((maxWidth - narrowestWidth) / growth).clamp(
      0.0,
      1.0,
    );
    return WorkbenchRowSlotWidths(
      identity: identity,
      run: (run + (preferred.run - run) * fraction).floorToDouble(),
      deploy: (deploy + (preferred.deploy - deploy) * fraction).floorToDouble(),
      source: source,
    );
  }

  /// Too narrow for even the floors: RUN and DEPLOY share what is left.
  WorkbenchRowSlotWidths _scaledToFit(double maxWidth, double columnGap) {
    final double gap = run > 0 && deploy > 0 ? columnGap : 0;
    final double scale = ((maxWidth - gap) / (run + deploy)).clamp(0.0, 1.0);
    return WorkbenchRowSlotWidths(
      identity: 0,
      run: (run * scale).floorToDouble(),
      deploy: (deploy * scale).floorToDouble(),
      source: 0,
    );
  }

  /// Identity is followed by [ELayout.spaceMd]; columns by [columnGap].
  double occupied({required double columnGap}) {
    final List<double> columns = [
      run,
      deploy,
      source,
    ].where((width) => width > 0).toList();
    var width = columns.fold(0.0, (sum, column) => sum + column);
    if (columns.length > 1) width += (columns.length - 1) * columnGap;
    if (identity > 0) {
      width += identity;
      if (columns.isNotEmpty) width += ELayout.spaceMd;
    }
    return width;
  }
}
