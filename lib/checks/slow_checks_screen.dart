import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../mac_status/status_updates.dart';
import 'slow_checks.dart';
import 'slow_checks_view.dart';

/// [SlowChecksView] as a screen of its own, opened from the Dashboard.
class const SlowChecksScreen({
  super.key,
  required final Future<SlowChecks> Function() fetchSlowChecks,
  required final StatusUpdates statusUpdates,
  required final FeedbackService feedbackService,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return EScaffoldShell(
      contentMaxWidth: ELayout.sheetMaxWidth,
      appBar: const EAppHeader(title: 'Slow checks'),
      body: SlowChecksView(
        fetchSlowChecks: fetchSlowChecks,
        statusUpdates: statusUpdates,
        feedbackService: feedbackService,
      ),
    );
  }
}
