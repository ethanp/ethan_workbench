import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'source_changes_progress.dart';
import 'workbench_list_status_line.dart';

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
  static String _checkedAgoCaption(DateTime checkedAt) =>
      'checked ${checkedAt.relativeTimeAgo()}';

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SourceChangesProgress?>(
      valueListenable: changesProgress,
      builder: (context, progress, _) => WorkbenchListStatusLine(
        tooltip: [
          'Changed rechecks every ${recheckInterval.formattedSeconds}',
          if (lastCheckedAt != null) _checkedAgoCaption(lastCheckedAt!),
          'click to check now',
        ].join(' · '),
        onActivated: busy ? null : onCheckNow,
        // Never indeterminate: this check runs on its own all day, and a
        // spinning ring would redraw the whole window at the display's rate.
        progressRing: checkingShown
            ? CircularProgressIndicator(
                strokeWidth: 1.5,
                value: progress?.fraction ?? 0,
                color: EColors.pending,
                backgroundColor: EColors.border,
              )
            : null,
        captionsLongestFirst: _captionsLongestFirst(progress),
      ),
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
