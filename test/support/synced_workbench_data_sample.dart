import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/backups/backup_report.dart';
import 'package:workbench/deploy/deploy_job.dart';
import 'package:workbench/deploy/deploy_queue.dart';
import 'package:workbench/deploy/deploy_run_record.dart';
import 'package:workbench/mac_status/mac_status_kind.dart';
import 'package:workbench/phone/last_known_status.dart';
import 'package:workbench/phone/published_status_tables.dart';
import 'package:workbench/phone/synced_workbench_data.dart';
import 'package:workbench/projects/source_repos_snapshot.dart';
import 'package:workbench/projects/workbench_project.dart';
import 'package:workbench/run/local_run_state.dart';
import 'package:workbench/sync/deploy_history.dart';

/// What the phone has synced, without a database: a widget test's fake clock
/// does not wait for one.
class SampleSyncedData({bool hasSynced = true, bool isConnected = true})
    implements SyncedWorkbenchData {
  this : _hasSynced = hasSynced {
    this.isConnected.value = isConnected;
    isCaughtUp.value = isConnected;
  }

  /// Synced with a Mac that has published every kind, with nothing in those
  /// not given.
  factory ofMac({
    List<WorkbenchProject> projects = const [],
    DeployQueue queue = const DeployQueue(waiting: []),
    List<DeployRunRecord> history = const [],
    List<LocalRunState> runs = const [],
    OpenAgents agents = const OpenAgents(agents: []),
    BackupReport backups = const BackupReport(apps: []),
    Map<String, Object?> factory = emptyFactory,
    bool isConnected = true,
  }) {
    final data = SampleSyncedData(isConnected: isConnected);
    data.publish(MacStatusKind.projects, {
      'projects': [for (final project in projects) project.toJson()],
    });
    data.publish(MacStatusKind.deployQueue, queue.toJson());
    data.publish(MacStatusKind.localRuns, {
      'runs': [for (final run in runs) run.toJson()],
    });
    data.publish(MacStatusKind.agents, agents.toJson());
    data.publish(MacStatusKind.plans, {'plans': <Object>[]});
    data.publish(MacStatusKind.backups, backups.toJson());
    data.publish(
      MacStatusKind.repos,
      const SourceReposSnapshot(
        repos: [],
        fleetLineAgeSubtitle: '226.8k',
        agents: [],
      ).toJson(),
    );
    data.publish(MacStatusKind.releaseTrain, {'riders': <Object>[]});
    data.publish(MacStatusKind.heldCheckouts, {'checkouts': <Object>[]});
    data.publish(MacStatusKind.factory, factory);
    data.deployHistory.runs = history;
    for (final project in projects) {
      if (project.iconPngBytes case final Uint8List icon) {
        data._icons[project.projectId] = icon;
      }
    }
    return data;
  }

  static const emptyFactory = <String, Object?>{
    'isPaused': false,
    'warnings': <String>[],
    'load': 1,
    'memoryTotalGB': 16,
    'swapTotalGB': 2,
    'diskTotalGB': 460,
    'power': <String, Object?>{},
    'coreCount': 8,
    'freeDiskGB': 100,
    'gpu': {'devicePercent': 0, 'apps': <Object>[]},
    'owners': <Object>[],
    'simulators': <Object>[],
    'releaseTrain': {'riders': <Object>[]},
    'testRuns': <Object>[],
    'limits': {'workingFeedbackSessions': 4, 'testRunsAtOnce': 2},
  };

  bool _hasSynced;
  final Map<MacStatusKind, PublishedStatus> _published = {};
  final Map<String, Uint8List> _icons = {};
  final _changes = StreamController<SyncedChange>.broadcast();

  @override
  final ValueNotifier<bool> isConnected = ValueNotifier(true);
  @override
  final ValueNotifier<bool> isCaughtUp = ValueNotifier(true);

  @override
  bool get hasSynced => _hasSynced;

  @override
  Stream<SyncedChange> get changes => _changes.stream;

  @override
  final SampleDeployHistory deployHistory = SampleDeployHistory();

  /// As the Mac writes [kind]: without what it leaves out.
  void publish(
    MacStatusKind kind,
    Map<String, Object?> report, {
    DateTime? changedAt,
  }) {
    _published[kind] = PublishedStatus(
      report: jsonDecode(
        jsonEncode(_without(kind.leftOut, report)),
      ) as Map<String, dynamic>,
      changedAt: changedAt ?? clock.now(),
    );
    _changes.add(SyncedChange(kinds: {kind}));
  }

  /// The first sync brings all that [mac] has.
  void syncFirst(SampleSyncedData mac) {
    _hasSynced = true;
    _published.addAll(mac._published);
    _icons.addAll(mac._icons);
    deployHistory.runs = mac.deployHistory.runs;
    _changes.add(
      SyncedChange(kinds: MacStatusKind.values.toSet(), inDeployHistory: true),
    );
  }

  /// The network goes, or comes back.
  void setConnected(bool isNowConnected) {
    isConnected.value = isNowConnected;
    isCaughtUp.value = isNowConnected;
  }

  void record(DeployRunRecord run, {DeployJob? job}) {
    deployHistory.runs = [run, ...deployHistory.runs];
    if (job != null) deployHistory.jobs[job.jobId] = job;
    _changes.add(const SyncedChange(inDeployHistory: true));
  }

  @override
  Future<PublishedStatus?> published(MacStatusKind kind) async =>
      _published[kind];

  @override
  Future<Map<String, Uint8List>> projectIcons() async => _icons;

  @override
  Future<void> close() async {}

  static Object? _without(Set<String> keys, Object? json) => switch (json) {
    final Map<Object?, Object?> fields => {
      for (final MapEntry(:key, :value) in fields.entries)
        if (!keys.contains(key)) '$key': _without(keys, value),
    },
    final List<Object?> entries => [
      for (final entry in entries) _without(keys, entry),
    ],
    _ => json,
  };
}

/// Over the tables themselves, where [SampleSyncedData] holds copies.
class SampleSyncedTables(final PublishedStatusTables _tables)
    extends SampleSyncedData {
  @override
  Future<PublishedStatus?> published(MacStatusKind kind) =>
      _tables.published(kind);

  @override
  Future<Map<String, Uint8List>> projectIcons() => _tables.icons();
}

class SampleDeployHistory() extends Fake implements DeployHistory {
  /// Newest first.
  List<DeployRunRecord> runs = const [];
  final Map<String, DeployJob> jobs = {};

  @override
  Future<List<DeployRunRecord>> listHistoryPage({
    DateTime? startedBefore,
  }) async => runs
      .where(
        (run) => startedBefore == null || run.startedAt.isBefore(startedBefore),
      )
      .take(DeployRunRecord.historyPageSize)
      .toList();

  @override
  Future<DeployJob?> fetchJob(String jobId) async => jobs[jobId];
}

/// Keeps it in memory, as a widget test cannot wait for a file.
class SampleLastHeardFile([DateTime? heardAt]) implements LastHeardFile {
  DateTime? heardAt = heardAt;

  @override
  Future<DateTime?> recall() async => heardAt;

  @override
  Future<void> remember(DateTime moment) async => heardAt = moment;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
