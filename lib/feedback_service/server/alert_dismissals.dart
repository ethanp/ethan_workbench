import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../../dashboard/dashboard_report.dart';

/// The Dashboard alerts the user has dismissed, one a cause, kept across
/// restarts and shared by every device.
class AlertDismissals({required final String folder}) {
  /// Settles when the latest change has been written.
  Future<void> _changes = Future.value();

  File get _recordFile => File(path.join(folder, 'alert-dismissals.json'));

  Future<List<AlertDismissal>> all() async => [
    if (await _recordFile.exists())
      for (final dismissal
          in jsonDecode(await _recordFile.readAsString()) as List<dynamic>)
        // A kind no longer raised has nothing left to hide.
        if (AlertKind.values.asNameMap().containsKey(
          ((dismissal as Map<String, dynamic>)['alert']
              as Map<String, dynamic>)['kind'],
        ))
          AlertDismissal.fromJson(dismissal),
  ];

  Future<void> dismiss(DashboardAlert alert, DateTime at) => _change(
    (dismissals) => dismissals
      ..removeWhere((dismissal) => dismissal.alert.cause == alert.cause)
      ..add(AlertDismissal(alert: alert, dismissedAt: at)),
  );

  Future<void> restore(String cause) => _change(
    (dismissals) =>
        dismissals.removeWhere((dismissal) => dismissal.alert.cause == cause),
  );

  /// Drops each dismissal whose happening is not among [raised], and returns
  /// their causes. One made after [readAt] stays, as [raised] may predate its
  /// alert, and so does one whose cause starts with any of [unreadCauseStarts].
  Future<Set<String>> dropEnded({
    required List<DashboardAlert> raised,
    required DateTime readAt,
    required List<String> unreadCauseStarts,
  }) async {
    final Set<String> dropped = {};
    await _change(
      (dismissals) => dismissals.removeWhere((dismissal) {
        final String cause = dismissal.alert.cause;
        final bool isOver =
            dismissal.dismissedAt.isBefore(readAt) &&
            !unreadCauseStarts.any(cause.startsWith) &&
            !raised.any(dismissal.hides);
        if (isOver) dropped.add(cause);
        return isOver;
      }),
    );
    return dropped;
  }

  /// One change at a time, so that none is lost under another.
  Future<void> _change(void Function(List<AlertDismissal> dismissals) apply) {
    final Future<void> changed = _changes.then((_) async {
      final List<AlertDismissal> dismissals = await all();
      apply(dismissals);
      await Directory(folder).create(recursive: true);
      await File('${_recordFile.path}.writing').writeAsString(
        jsonEncode([for (final dismissal in dismissals) dismissal.toJson()]),
      );
      await File('${_recordFile.path}.writing').rename(_recordFile.path);
    });
    _changes = changed.then((_) {}, onError: (_) {});
    return changed;
  }
}
