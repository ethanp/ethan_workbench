import 'dart:async';
import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../app_identity.dart';
import '../deploy/deploy_trigger.dart';
import '../phone/deploy_http_client.dart';
import '../phone/server_unreachable_notice.dart';
import '../projects/project_app_icon_tile.dart';
import '../projects/workbench_project.dart';
import 'backed_up_data.dart';
import 'backup_overview.dart';
import 'backup_report.dart';

/// Would I lose anything if the home server died now? What is wrong with the
/// backups, when the last round was, and how much each table's backup holds.
/// A wide window shows one app's tables beside the rest.
class const BackupsScreen({
  super.key,
  required final DeployTrigger trigger,

  /// Called when the number of problems changes, for the count on the Backups
  /// tab.
  final ValueChanged<int>? onProblemCountChanged,
}) extends StatefulWidget {
  @override
  State<BackupsScreen> createState() => _BackupsScreenState();
}

class _BackupsScreenState() extends State<BackupsScreen> {
  BackupReport? _report;
  Object? _loadError;
  Map<String, Uint8List> _iconsByDatabaseName = const {};
  int _problemCount = 0;
  Timer? _reportPoll;

  /// Null selects the app whose backup holds the most.
  String? _selectedDatabaseName;
  final Set<String> _expandedDatabaseNames = {};

  @override
  void initState() {
    super.initState();
    // Also keeps "19h ago" and the staleness checks current.
    _reportPoll = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(_loadReport()),
    );
    unawaited(_loadReport());
  }

  @override
  void dispose() {
    _reportPoll?.cancel();
    super.dispose();
  }

  Future<void> _loadReport() async {
    try {
      final BackupReport report = await widget.trigger.fetchBackupReport();
      if (!mounted) return;
      setState(() {
        _report = report;
        _loadError = null;
      });
      _reportProblemCount(report.problems.length);
      if (_iconsByDatabaseName.isEmpty) await _loadIcons();
    } on ServerRequestException catch (error) {
      if (!mounted) return;
      if (error.isUnauthorized) {
        _reportPoll?.cancel();
        await widget.trigger.onUnauthorized?.call();
        return;
      }
      setState(() => _loadError = error);
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadError = error);
    }
  }

  void _reportProblemCount(int problemCount) {
    if (problemCount == _problemCount) return;
    _problemCount = problemCount;
    widget.onProblemCountChanged?.call(problemCount);
  }

  /// The report is worth showing without its icons, so a failure here is
  /// left for the next poll.
  Future<void> _loadIcons() async {
    final List<WorkbenchProject> projects;
    try {
      projects = await widget.trigger.listProjects();
    } catch (_) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _iconsByDatabaseName = {
        for (final project in projects)
          if (project.syncDatabaseBackup != null &&
              project.iconPngBytes != null)
            project.syncDatabaseBackup!.databaseName: project.iconPngBytes!,
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    return EScaffoldShell(
      contentMaxWidth: ESplitPanes.showsBothPanes(context)
          ? double.infinity
          : ELayout.feedContentMaxWidth,
      appBar: const EAppHeader(
        eyebrow: AppIdentity.displayName,
        title: 'Backups',
      ),
      body: _body(),
    );
  }

  Widget _body() {
    final BackupReport? report = _report;
    if (report == null) {
      if (_loadError == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return ServerLoadFailureView(
        screenName: 'Backups',
        error: _loadError!,
        onRetry: () => unawaited(_loadReport()),
      );
    }
    if (report.apps.isEmpty) return _noSyncAppsMessage();
    if (!ESplitPanes.showsBothPanes(context)) {
      return _overviewAndApps(report);
    }
    return _appsBesideSelectedTables(report);
  }

  Widget _overviewAndApps(BackupReport report, {String? selectedDatabaseName}) {
    return EPullToRefresh(
      onRefresh: _loadReport,
      child: EPageScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BackupOverview(
              report: report,
              iconsByDatabaseName: _iconsByDatabaseName,
            ),
            ELayout.vSpace.xl,
            BackedUpAppList(
              report: report,
              iconsByDatabaseName: _iconsByDatabaseName,
              selectedDatabaseName: selectedDatabaseName,
              expandedDatabaseNames: selectedDatabaseName == null
                  ? _expandedDatabaseNames
                  : const {},
              onAppSelected: (app) => setState(() {
                final String databaseName = app.database.databaseName;
                if (selectedDatabaseName != null) {
                  _selectedDatabaseName = databaseName;
                } else if (!_expandedDatabaseNames.remove(databaseName)) {
                  _expandedDatabaseNames.add(databaseName);
                }
              }),
            ),
          ],
        ),
      ),
    );
  }

  Widget _appsBesideSelectedTables(BackupReport report) {
    final AppBackup selectedApp = report.apps.firstWhere(
      (app) => app.database.databaseName == _selectedDatabaseName,
      orElse: () => report.apps.maxBy<num>((app) => app.byteCount),
    );
    return ESplitPanes(
      kind: ESplitPanesKind.browse,
      sizedSide: ESplitPaneSide.left,
      growth: const ESplitPaneGrowth(
        leftComfortWidth: 520,
        rightComfortWidth: 760,
      ),
      left: _overviewAndApps(
        report,
        selectedDatabaseName: selectedApp.database.databaseName,
      ),
      right: EPageScrollView(
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _selectedAppHeading(selectedApp),
                ELayout.vSpace.md,
                BackedUpTableList(app: selectedApp),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _selectedAppHeading(AppBackup app) {
    final DateTime? backupAt = app.database.lastBackupAt;
    return Row(
      children: [
        ProjectAppIconTile(
          iconPngBytes: _iconsByDatabaseName[app.database.databaseName],
          size: ELayout.typeSize(36),
        ),
        ELayout.hSpace.md,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                app.database.databaseName,
                style: EText.headline.medium.copyWith(height: 1.15),
              ),
              if (backupAt != null)
                Text(
                  '${app.tables.length} '
                  '${app.tables.length == 1 ? 'table' : 'tables'} · '
                  'backed up ${backupAt.relativeTimeAgo()}',
                  style: EText.caption,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _noSyncAppsMessage() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(ELayout.spaceXl),
        child: Text(
          'Apps with a db/powersync.yaml show their backups here.',
          style: EText.body.medium,
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
