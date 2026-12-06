import 'package:ethan_ui/theme/e_layout.dart';

import '../deploy/deploy_platform.dart';
import 'workbench_row_deploy_column.dart';
import 'workbench_row_detail.dart';
import 'workbench_row_run_column.dart';
import 'workbench_row_source_column.dart';

/// Gaps, padding, and identity widths shared by every row and the column
/// headers above them. Each column owns its own width at each level of
/// detail (`widthShowing`).
abstract final class WorkbenchRowLayout() {
  static const columnGap = 10.0;
  static const compactColumnGap = 6.0;

  /// Icon-above-name column — sized for typical project names.
  static const identityMaxWidth = 140.0;
  static const compactIdentityMaxWidth = 112.0;

  /// Identity without its spare room: the narrowest that still names the
  /// app. Past this it hides.
  static const identityMinWidth = 76.0;

  static const rowPadH = 14.0;
  static const compactRowPadH = 8.0;
  static const rowPadV = 12.0;

  /// [phoneWidth] of text, measured at the phone's type size, as laid out
  /// here: grown by the app's type scale and the user's [textScale].
  static double textWidth(double phoneWidth, double textScale) =>
      phoneWidth * ELayout.typeScale * textScale;
}

/// Which columns the project list shows. Every row and the column headers
/// allocate from the same instance, so columns line up down the list.
class const WorkbenchRowColumns({
  /// The screen's preferred platforms, not one project's.
  required final List<DeployPlatform> platforms,
  required final bool canRunLocally,
  required final bool showSource,
}) {
  bool get _hasRunColumn =>
      canRunLocally &&
      platforms.any((platform) => platform.runDevices.isNotEmpty);

  /// The slots for a row [maxWidth] wide: the most detailed level whose
  /// boundary ([rowWidthShowing]) fits. Past the last boundary the identity
  /// hides, then RUN and DEPLOY shrink to share what is left.
  WorkbenchRowSlotWidths widthsFor(
    double maxWidth, {
    required bool compact,
    required double textScale,
  }) {
    if (!maxWidth.isFinite || maxWidth <= 0) return WorkbenchRowSlotWidths.none;
    final WorkbenchRowDetails? fittingDetails = WorkbenchRowDetails.narrowing
        .where(
          (details) =>
              rowWidthShowing(
                details,
                compact: compact,
                textScale: textScale,
              ) <=
              maxWidth,
        )
        .firstOrNull;
    if (fittingDetails != null) {
      return _widthsShowing(
        fittingDetails,
        compact: compact,
        textScale: textScale,
      );
    }
    final double columnGap = compact
        ? WorkbenchRowLayout.compactColumnGap
        : WorkbenchRowLayout.columnGap;
    final WorkbenchRowSlotWidths noIdentity = _widthsShowing(
      WorkbenchRowDetails.narrowing.last,
      compact: compact,
      textScale: textScale,
    ).withIdentity(0);
    if (noIdentity.occupied(columnGap: columnGap) <= maxWidth) {
      return noIdentity;
    }
    return noIdentity._scaledToFit(maxWidth, columnGap);
  }

  /// The boundary of [details]: the narrowest row (inside its padding) that
  /// shows them. A row this wide or wider shows them; narrower, it drops the
  /// next [WorkbenchRowDetail].
  double rowWidthShowing(
    WorkbenchRowDetails details, {
    required bool compact,
    required double textScale,
  }) =>
      _widthsShowing(details, compact: compact, textScale: textScale).occupied(
        columnGap: compact
            ? WorkbenchRowLayout.compactColumnGap
            : WorkbenchRowLayout.columnGap,
      );

  /// Width at which the row shows every detail; further width is blank
  /// inside the row (list padding is not included).
  double saturatedRowWidth({
    required bool compact,
    required double textScale,
  }) =>
      (compact
              ? WorkbenchRowLayout.compactRowPadH
              : WorkbenchRowLayout.rowPadH) *
          2 +
      rowWidthShowing(
        WorkbenchRowDetails.all,
        compact: compact,
        textScale: textScale,
      );

  WorkbenchRowSlotWidths _widthsShowing(
    WorkbenchRowDetails details, {
    required bool compact,
    required double textScale,
  }) {
    return WorkbenchRowSlotWidths(
      details: details,
      identity: !details.shows(WorkbenchRowDetail.identitySpareRoom)
          ? WorkbenchRowLayout.identityMinWidth
          : compact
          ? WorkbenchRowLayout.compactIdentityMaxWidth
          : WorkbenchRowLayout.identityMaxWidth,
      run: _hasRunColumn
          ? WorkbenchRowRunColumn.widthShowing(details, textScale: textScale)
          : 0,
      deploy: platforms.isNotEmpty
          ? WorkbenchRowDeployColumn.widthShowing(details, textScale: textScale)
          : 0,
      source: showSource
          ? WorkbenchRowSourceColumn.widthShowing(details, textScale: textScale)
          : 0,
    );
  }
}

/// Widths of a row's slots and the details they leave room for; a zero
/// width hides that slot.
class const WorkbenchRowSlotWidths({
  required final WorkbenchRowDetails details,
  required final double identity,
  required final double run,
  required final double deploy,
  required final double source,
}) {
  static final none = WorkbenchRowSlotWidths(
    details: WorkbenchRowDetails.narrowing.last,
    identity: 0,
    run: 0,
    deploy: 0,
    source: 0,
  );

  WorkbenchRowSlotWidths withIdentity(double identityWidth) =>
      WorkbenchRowSlotWidths(
        details: details,
        identity: identityWidth,
        run: run,
        deploy: deploy,
        source: source,
      );

  /// Too narrow for even the icons: RUN and DEPLOY share what is left.
  WorkbenchRowSlotWidths _scaledToFit(double maxWidth, double columnGap) {
    final double gap = run > 0 && deploy > 0 ? columnGap : 0;
    final double scale = ((maxWidth - gap) / (run + deploy)).clamp(0.0, 1.0);
    return WorkbenchRowSlotWidths(
      details: details,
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
