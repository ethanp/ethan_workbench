import 'dart:math';

import 'factory_machine.dart';
import 'factory_report.dart';

/// Processes that only building and testing start. Not the factory's own kernel
/// file, which a session's feedback tools and hooks run on `dart`.
final _buildTool = RegExp(
  r'(?:^|/)(?:flutter_tester|dartvm|dartaotruntime|dart|xcodebuild|swift-frontend|SWBBuildService|ld)(?!.*feedback_factory\.dill)(?:\s|$)|frontend_server|flutter_tools|\bnode\s+(?:--\S+\s+)*\S*\.test\.mjs|feedback_factory timed-test|deploy\.rb',
);

/// What the daemon starts for a deploy or a local run, as opposed to itself.
final _daemonJob = RegExp(
  r'deploy\.rb|flutter_tools\S*\s+(?:run|build)\b|\bflutter\s+(?:run|build)\b|xcodebuild',
);

final _copyFolder = RegExp(r'\.feedback_copies/copy_([0-9a-f]{8})');

/// An owner and the processes that are its, which [FactoryOwner] only counts.
class const OwnedProcesses(
  final FactoryOwner owner,
  final List<int> pids, {

  /// What `claude stop` takes, for a background session's owner.
  final String? claudeId,
});

/// Gives every running process of the software factory an owner, heaviest
/// first. Stoppable owners are ended by `stop`; `service:` ones only by
/// `stop --all`; the rest never.
List<OwnedProcesses> ownersOf({
  required List<MacProcess> processes,
  required List<ClaudeProcess> sessions,
  required FactoryServices services,
  required int? appPid,
  required Map<int, String> workingFolders,
  required String activeRoot,
}) {
  final children = <int, List<MacProcess>>{};
  for (final process in processes) {
    (children[process.parentPid] ??= []).add(process);
  }
  final byPid = {for (final process in processes) process.pid: process};
  final taken = <int>{};

  List<MacProcess> treeOf(int pid) {
    final MacProcess? process = byPid[pid];
    if (process == null || !taken.add(pid)) return [];
    return [
      process,
      for (final child in children[pid] ?? const <MacProcess>[])
        ...treeOf(child.pid),
    ];
  }

  final owners = <OwnedProcesses>[];
  void add(
    String id,
    String name,
    List<MacProcess> owned, {
    required bool isStoppable,
    String? claudeId,
  }) {
    if (owned.isEmpty) return;
    owners.add(
      OwnedProcesses(
        FactoryOwner(
          id: id,
          name: name,
          isStoppable: isStoppable,
          processCount: owned.length,
          cpuPercent: owned
              .fold<double>(0, (sum, process) => sum + process.cpuPercent)
              .round(),
          memoryMB:
              (owned.fold<int>(0, (sum, process) => sum + process.memoryKB) /
                      1024)
                  .round(),
        ),
        [for (final process in owned) process.pid],
        claudeId: claudeId,
      ),
    );
  }

  // Interactive sessions first, so nothing under one is ever stopped.
  for (final session in sessions.where((session) => !session.isBackground)) {
    add(
      'session:${session.sessionId}',
      session.name,
      treeOf(session.pid),
      isStoppable: false,
    );
  }
  for (final session in sessions.where((session) => session.isBackground)) {
    add(
      'session:${session.id}',
      session.name,
      treeOf(session.pid),
      isStoppable: true,
      claudeId: session.id,
    );
  }

  final int? daemonPid = services.daemonPid;
  final List<MacProcess> daemonTree = daemonPid == null
      ? []
      : treeOf(daemonPid);
  final jobPids = <int>{};
  void markJob(int pid) {
    jobPids.add(pid);
    for (final child in children[pid] ?? const <MacProcess>[]) {
      markJob(child.pid);
    }
  }

  for (final process in daemonTree) {
    if (process.pid != daemonPid && _daemonJob.hasMatch(process.command)) {
      markJob(process.pid);
    }
  }
  add('jobs', 'Deploys and local runs', [
    for (final process in daemonTree)
      if (jobPids.contains(process.pid)) process,
  ], isStoppable: true);
  add('service:daemon', 'Workbench daemon', [
    for (final process in daemonTree)
      if (!jobPids.contains(process.pid)) process,
  ], isStoppable: false);
  if (services.launcherPid case final launcherPid?) {
    add(
      'service:launcher',
      'Feedback launcher',
      treeOf(launcherPid),
      isStoppable: false,
    );
  }
  if (appPid != null) {
    add('service:app', 'Workbench app', treeOf(appPid), isStoppable: false);
  }

  // What is left of a session or job that has gone: a build tool running from
  // Active/.
  final unowned = <String, List<MacProcess>>{};
  for (final process in processes) {
    final where = '${workingFolders[process.pid] ?? ''} ${process.command}';
    if (taken.contains(process.pid) ||
        !_buildTool.hasMatch(process.command) ||
        !where.contains(activeRoot)) {
      continue;
    }
    (unowned[_copyFolder.firstMatch(where)?[1] ?? ''] ??= []).add(process);
  }
  for (final MapEntry(key: feedbackId, value: left) in unowned.entries) {
    add(
      'unowned:$feedbackId',
      feedbackId.isEmpty
          ? 'Unowned build processes'
          : 'Left behind by Feedback $feedbackId',
      left,
      isStoppable: true,
    );
  }

  int heavier(OwnedProcesses left, OwnedProcesses right) {
    final int byCpu = right.owner.cpuPercent - left.owner.cpuPercent;
    return byCpu != 0
        ? byCpu
        : max(-1, min(1, right.owner.memoryMB - left.owner.memoryMB));
  }

  return owners..sort(heavier);
}
