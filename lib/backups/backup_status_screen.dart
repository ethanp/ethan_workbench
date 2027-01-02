import 'dart:async';
import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../app_identity.dart';
import '../mac_status/mac_status_kind.dart';
import '../phone/mac_presence.dart';
import '../phone/server_unreachable_notice.dart';
import 'backup_overview.dart';
import 'backup_report.dart';
import 'backup_watch.dart';

/// What is wrong with the backups, when the last round was, and when they were
/// last test-restored.
class const BackupStatusScreen({
  super.key,
  required final BackupWatch watch,
  required final Map<String, Uint8List?> iconsByDatabaseName,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return ShowsMacStatus(
      statusUpdates: watch.trigger.statusUpdates,
      kinds: const {MacStatusKind.backups},
      child: EScaffoldShell(
        appBar: const EAppHeader(
          eyebrow: AppIdentity.displayName,
          title: 'Backups',
        ),
        body: ListenableBuilder(listenable: watch, builder: (_, _) => _body()),
      ),
    );
  }

  Widget _body() {
    final BackupReport? report = watch.report;
    if (report == null) {
      final Object? loadError = watch.loadError;
      if (loadError == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return ServerLoadFailureView(
        screenName: 'Backups',
        error: loadError,
        onRetry: () => unawaited(watch.load()),
      );
    }
    return EPullToRefresh(
      onRefresh: watch.refresh,
      child: EPageScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: BackupOverview(
          report: report,
          iconsByDatabaseName: iconsByDatabaseName,
        ),
      ),
    );
  }
}
