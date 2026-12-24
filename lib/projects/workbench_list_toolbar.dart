import 'dart:math' as math;

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'source_changes_progress.dart';
import 'workbench_row_cell.dart';
import 'workbench_row_layout.dart';

/// An action across every project in the list (Deploy every changed
/// platform, the fleet's Line age).
class const WorkbenchListAction({
  required final IconData icon,
  required final String title,

  /// Muted count or size after the title (`4 changed`, `226.8k`).
  required final String detail,
  required final Color accent,

  /// Null disables the action.
  required final VoidCallback? onActivated,
});

/// Above the project list's panel, in line with its rows' content: when
/// Changed was last checked, then the list's actions, drawn as the same
/// cells the rows use. Short of room, the actions drop their titles before
/// the check status gives up its caption; when even that is too tight (very
/// large text), they take a line of their own.
class const WorkbenchListToolbar({
  required final WorkbenchChangesCheckStatus changesCheck,
  required final List<WorkbenchListAction> actions,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final TextScaler textScaler = MediaQuery.textScalerOf(context);
    final double cellGap = WorkbenchRowLayout.cellGap * 2;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal:
            WorkbenchRowLayout.panelBorderWidth + WorkbenchRowLayout.rowPadH,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final bool actionTitlesFit =
              _actionsWidth(textScaler, showsTitles: true, cellGap: cellGap) +
                  WorkbenchChangesCheckStatus.shortestCaptionWidth(
                    textScaler,
                  ) <=
              constraints.maxWidth;
          final List<Widget> actionCells = [
            for (final WorkbenchListAction action in actions) ...[
              SizedBox(width: cellGap),
              _actionCell(
                action,
                showsTitle: actionTitlesFit,
                textScaler: textScaler,
              ),
            ],
          ];
          if (actionTitlesFit ||
              _actionsWidth(textScaler, showsTitles: false, cellGap: cellGap) +
                      WorkbenchChangesCheckStatus.captionlessWidth <=
                  constraints.maxWidth) {
            return _line(context, [
              Expanded(child: changesCheck),
              ...actionCells,
            ]);
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _line(context, [Expanded(child: changesCheck)]),
              SizedBox(height: WorkbenchRowLayout.cellGap),
              _line(context, [const Spacer(), ...actionCells]),
            ],
          );
        },
      ),
    );
  }

  Widget _line(BuildContext context, List<Widget> children) => SizedBox(
    height: WorkbenchRowLayout.of(context).actionHeight,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  double _actionsWidth(
    TextScaler textScaler, {
    required bool showsTitles,
    required double cellGap,
  }) => actions.fold(
    0.0,
    (sum, action) =>
        sum +
        cellGap +
        _actionCellWidth(
          action,
          showsTitle: showsTitles,
          textScaler: textScaler,
        ),
  );

  static double _actionCellWidth(
    WorkbenchListAction action, {
    required bool showsTitle,
    required TextScaler textScaler,
  }) => WorkbenchRowCell.widthFor(
    textScaler: textScaler,
    titles: [if (showsTitle) action.title],
    values: [action.detail],
  );

  Widget _actionCell(
    WorkbenchListAction action, {
    required bool showsTitle,
    required TextScaler textScaler,
  }) {
    return SizedBox(
      width: _actionCellWidth(
        action,
        showsTitle: showsTitle,
        textScaler: textScaler,
      ),
      child: WorkbenchRowCell(
        icon: action.icon,
        accent: action.accent,
        title: showsTitle ? action.title : null,
        value: TextSpan(text: action.detail),
        tooltip: '${action.title} · ${action.detail}',
        onActivated: action.onActivated,
      ),
    );
  }
}

/// When the project list last checked which platforms changed, and how
/// often it rechecks on its own; a click checks now. While a slow check
/// runs, a ring fills with its progress.
class const WorkbenchChangesCheckStatus({
  required final ValueListenable<SourceChangesProgress?> changesProgress,

  /// A check has run long enough to show (quick ones never flicker).
  required final bool checkingShown,

  /// A load or check is running; clicking does nothing until it ends.
  required final bool busy,
  required final DateTime? lastCheckedAt,
  required final Duration recheckInterval,
  required final VoidCallback onCheckNow,
}) extends StatelessWidget {
  static double get _iconSize => ELayout.typeSize(12);
  static double get _iconGap => ELayout.typeSize(5);

  static TextStyle get _captionStyle =>
      EText.label.small.copyWith(color: EColors.textMuted, height: 1.15);

  static double get captionlessWidth =>
      _iconSize + _iconGap + WorkbenchRowCell.contentInset * 2;

  /// The status with its shortest caption (`checked 59m ago`).
  static double shortestCaptionWidth(TextScaler textScaler) =>
      captionlessWidth +
      _checkedAgoCaption(DateTime.now().subtract(const Duration(minutes: 59)))
          .laidOutWidth(_captionStyle, textScaler: textScaler);

  static String _checkedAgoCaption(DateTime checkedAt) =>
      'checked ${checkedAt.relativeTimeAgo()}';

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SourceChangesProgress?>(
      valueListenable: changesProgress,
      builder: (context, progress, _) => Tooltip(
        message: [
          'Changed rechecks every ${recheckInterval.formattedSeconds}',
          if (lastCheckedAt != null) _checkedAgoCaption(lastCheckedAt!),
          'click to check now',
        ].join(' · '),
        child: InkWell(
          onTap: busy ? null : onCheckNow,
          borderRadius: BorderRadius.circular(ELayout.typeSize(6)),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: WorkbenchRowCell.contentInset,
              vertical: ELayout.typeSize(4),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _refreshOrProgressRing(progress),
                  SizedBox(width: _iconGap),
                  Flexible(
                    child: Text(
                      _longestCaptionThatFits(
                        progress,
                        room: constraints.maxWidth - _iconSize - _iconGap,
                        textScaler: MediaQuery.textScalerOf(context),
                      ),
                      style: _captionStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _refreshOrProgressRing(SourceChangesProgress? progress) {
    if (!checkingShown) {
      return Icon(
        Icons.refresh_rounded,
        size: _iconSize,
        color: EColors.textMuted,
      );
    }
    return SizedBox.square(
      dimension: _iconSize,
      child: CircularProgressIndicator(
        strokeWidth: 1.5,
        value: progress?.fraction,
        color: EColors.pending,
      ),
    );
  }

  /// The first caption, longest first, that fits [room]; none when even the
  /// shortest would truncate.
  String _longestCaptionThatFits(
    SourceChangesProgress? progress, {
    required double room,
    required TextScaler textScaler,
  }) {
    final List<String> captions = _captionsLongestFirst(progress);
    return captions.firstWhere(
      (caption) =>
          caption.laidOutWidth(_captionStyle, textScaler: textScaler) <=
          math.max(0, room),
      orElse: () => '',
    );
  }

  List<String> _captionsLongestFirst(SourceChangesProgress? progress) {
    if (checkingShown) {
      // Before the scan knows its total, its caption is only `Checking…`.
      final String? counted = progress?.fraction == null
          ? null
          : progress!.caption;
      return [
        if (counted != null) 'Checking for changes · $counted',
        'Checking for changes',
        ?counted,
      ];
    }
    final DateTime? checkedAt = lastCheckedAt;
    final String rechecksEvery =
        'rechecks every ${recheckInterval.formattedSeconds}';
    if (checkedAt == null) return [rechecksEvery];
    final String checkedAgo = _checkedAgoCaption(checkedAt);
    return [
      'Changes $checkedAgo · $rechecksEvery',
      'Changes $checkedAgo',
      checkedAgo,
    ];
  }
}
