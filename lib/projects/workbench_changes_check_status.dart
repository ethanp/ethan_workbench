import 'dart:math' as math;

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'source_changes_progress.dart';
import 'workbench_row_cell.dart';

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
