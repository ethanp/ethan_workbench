import 'dart:math';

import 'package:ethan_utils/headless.dart';

import '../agents/agent_work.dart';
import '../app_identity.dart';
import '../build/build_requester.dart';
import 'deploy.dart';
import 'deploy_checklist.dart';
import 'deploy_platform.dart';
import 'deploy_queue_wait.dart';
import 'deployed_changes.dart';
import 'install.dart';

enum DeployJobStatus({final String? _pillLabel}) {
  /// Waiting in the FIFO behind the active deploy.
  waiting(),

  /// Accepted; deploy script is about to start.
  queued(),
  running(),
  succeeded(),

  /// Built, but the iPhone was not on the home network or a cable, so nothing
  /// was installed. A success: there is nothing to fix.
  notOnPhone(pillLabel: 'Not on iPhone'),

  /// Ended on its own without deploying.
  failed(),

  /// Stopped by a person.
  cancelled();

  String get pillLabel => _pillLabel ?? nameAsCapitalizedWords;

  static DeployJobStatus fromName(String name) {
    return DeployJobStatus.values.firstWhere(
      (status) => status.name == name,
      orElse: () => DeployJobStatus.failed,
    );
  }

  bool get isTerminal =>
      this == DeployJobStatus.succeeded ||
      this == DeployJobStatus.notOnPhone ||
      endedWithoutDeploying;

  bool get endedWithoutDeploying => isFailed || this == cancelled;

  bool get isFailed => this == DeployJobStatus.failed;

  bool get isWaiting => this == DeployJobStatus.waiting;

  /// Active runner (not sitting in the wait queue).
  bool get isActiveRunner =>
      this == DeployJobStatus.queued || this == DeployJobStatus.running;
}

class const DeployJob({
  required final String jobId,
  required final String projectId,
  required final String projectName,
  required final DeployPlatform platform,
  required final bool force,

  final Deploy? deploy,
  required final DeployJobStatus status,
  required final String log,
  required final DateTime createdAt,

  /// When the job began running; null while it waits in the queue.
  final DateTime? startedAt,
  final DateTime? dispatchedAt,

  /// The build holder that currently prevents this queued target from running.
  final String? waitingForBuild,
  final DateTime? finishedAt,
  final int? exitCode,
  final List<DeployChecklistItem> checklist = const [],

  /// Who asked for this deploy; named in build lock listings while it waits
  /// for or holds the project's build lock.
  final String requestedBy = BuildRequester.unknownClient,

  /// The Claude session that asked for it; null when none did.
  final String? requestingSessionId,

  /// The unfinished sessions it waits for before it may begin; null when it
  /// may. Only while [status] is waiting.
  final AgentWait? hold,

  /// A person let it begin whatever other sessions have not finished.
  final bool startsAnyway = false,

  /// Someone moved it up in the waiting queue, so no later request passes it.
  final bool queuePositionExplicit = false,

  /// Waits as a background deploy. Begins as [Deploy.isBackground] and ends
  /// when someone asks for this target by itself.
  final bool isBackground = false,
  final DeployQueueWait queueWait = const DeployQueueWait(),

  /// What is new in it. Null until it begins running, and when not known.
  final DeployedChanges? changes,
}) {
  /// Timestamp + short hex suffix, unique enough for local deploy runs.
  static String newId() {
    final random = Random();
    final suffix = List.generate(
      6,
      (_) => random.nextInt(16).toRadixString(16),
    ).join();
    return '${DateTime.now().millisecondsSinceEpoch}-$suffix';
  }

  factory fromJson(Map<String, dynamic> json) {
    final checklistJson = json['checklist'] as List<dynamic>?;
    return DeployJob(
      jobId: json['jobId'] as String,
      projectId: json['projectId'] as String,
      projectName: json['projectName'] as String,
      platform: DeployPlatform.fromName(
        json['platform'] as String? ?? DeployPlatform.ios.name,
      ),
      force: json['force'] as bool? ?? false,
      deploy: json['deploy'] == null
          ? null
          : Deploy.fromJson(json['deploy'] as Map<String, dynamic>),
      status: DeployJobStatus.fromName(json['status'] as String),
      log: json['log'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      startedAt: json['startedAt'] == null
          ? null
          : DateTime.parse(json['startedAt'] as String),
      dispatchedAt: DateTime.tryParse(json['dispatchedAt'] as String? ?? ''),
      waitingForBuild: json['waitingForBuild'] as String?,
      finishedAt: json['finishedAt'] == null
          ? null
          : DateTime.parse(json['finishedAt'] as String),
      exitCode: json['exitCode'] as int?,
      checklist: checklistJson == null
          ? const []
          : checklistJson.mapL(
              (item) =>
                  DeployChecklistItem.fromJson(item as Map<String, dynamic>),
            ),
      requestedBy: BuildRequester.fromHeader(json['requestedBy'] as String?),
      requestingSessionId: json['requestingSessionId'] as String?,
      hold: json['hold'] == null
          ? null
          : AgentWait.fromJson(json['hold'] as Map<String, dynamic>),
      startsAnyway: json['startsAnyway'] as bool? ?? false,
      queuePositionExplicit: json['queuePositionExplicit'] as bool? ?? false,
      isBackground: json['isBackground'] as bool? ?? false,
      queueWait: DeployQueueWait.fromJson(
        json['queueWait'] as Map<String, dynamic>? ?? const {},
      ),
      changes: json['changes'] == null
          ? null
          : DeployedChanges.fromJson(json['changes'] as Map<String, dynamic>),
    );
  }

  String? get capturedSourceHash => RegExp(
    r'^DEPLOY_BUILD_SOURCE_HASH:([a-f0-9]{32})$',
    multiLine: true,
  ).allMatches(log).lastOrNull?.group(1);

  String? get stagedInstallJobId {
    final retry = RegExp(
      r'^DEPLOY_RETRY_ARTIFACT:(\d+-[a-f0-9]+)$',
      multiLine: true,
    ).firstMatch(log)?.group(1);
    if (retry != null) return retry;
    return log.split('\n').contains('DEPLOY_ARTIFACT_READY') ? jobId : null;
  }

  bool get isHeld => hold != null;

  /// Whether it waits for other sessions. A person's own deploy never does,
  /// nor does one that installs an existing build, which takes no source.
  bool get waitsForOtherSessions =>
      requestingSessionId != null &&
      !startsAnyway &&
      !asDeploy.installStep.existingBuild;

  /// The deploy that replaces Workbench on the Mac, so its server restarts.
  bool get isWorkbenchMacInstall =>
      projectId == AppIdentity.syncAppName && platform == DeployPlatform.macos;

  Map<String, dynamic> toJson() => {
    'jobId': jobId,
    'projectId': projectId,
    'projectName': projectName,
    'platform': platform.name,
    'force': force,
    'deploy': ?deploy?.toJson(),
    'status': status.name,
    'log': log,
    'createdAt': createdAt.toIso8601String(),
    'startedAt': startedAt?.toIso8601String(),
    'dispatchedAt': ?dispatchedAt?.toIso8601String(),
    'waitingForBuild': ?waitingForBuild,
    'finishedAt': finishedAt?.toIso8601String(),
    'exitCode': exitCode,
    'checklist': checklist.map((item) => item.toJson()).toList(),
    'requestedBy': requestedBy,
    'requestingSessionId': ?requestingSessionId,
    'hold': ?hold?.toJson(),
    'startsAnyway': startsAnyway,
    if (queuePositionExplicit) 'queuePositionExplicit': true,
    if (isBackground) 'isBackground': true,
    'queueWait': queueWait.toJson(),
    'changes': ?changes?.toJson(),
  };

  DeployJob copyWith({
    Deploy? deploy,
    DeployJobStatus? status,
    String? log,
    DateTime? startedAt,
    DateTime? dispatchedAt,
    String? Function()? waitingForBuild,
    DateTime? finishedAt,
    int? exitCode,
    List<DeployChecklistItem>? checklist,
    DeployedChanges? changes,
    AgentWait? Function()? hold,
    bool? startsAnyway,
    bool? queuePositionExplicit,
    bool? isBackground,
    DeployQueueWait? queueWait,
  }) {
    return DeployJob(
      jobId: jobId,
      projectId: projectId,
      projectName: projectName,
      platform: platform,
      force: force,
      deploy: deploy ?? this.deploy,
      status: status ?? this.status,
      log: log ?? this.log,
      createdAt: createdAt,
      startedAt: startedAt ?? this.startedAt,
      dispatchedAt: dispatchedAt ?? this.dispatchedAt,
      waitingForBuild: waitingForBuild == null
          ? this.waitingForBuild
          : waitingForBuild(),
      finishedAt: finishedAt ?? this.finishedAt,
      exitCode: exitCode ?? this.exitCode,
      checklist: checklist ?? this.checklist,
      requestedBy: requestedBy,
      requestingSessionId: requestingSessionId,
      hold: hold == null ? this.hold : hold(),
      startsAnyway: startsAnyway ?? this.startsAnyway,
      queuePositionExplicit:
          queuePositionExplicit ?? this.queuePositionExplicit,
      isBackground: isBackground ?? this.isBackground,
      queueWait: queueWait ?? this.queueWait,
      changes: changes ?? this.changes,
    );
  }

  /// Where elapsed and run duration are measured from: when the job began
  /// running, else when it was enqueued. Never use [createdAt] for either, since
  /// it includes time spent waiting behind other deploys.
  DateTime get runStartedAt => startedAt ?? createdAt;

  /// Queue / row chrome: job id, status, checklist. Ignores log text.
  bool sameQueueChromeAs(DeployJob other) {
    if (jobId != other.jobId ||
        status != other.status ||
        waitingForBuild != other.waitingForBuild) {
      return false;
    }
    if (checklist.length != other.checklist.length) return false;
    for (var index = 0; index < checklist.length; index++) {
      final item = checklist[index];
      final otherItem = other.checklist[index];
      if (item.id != otherItem.id || item.status != otherItem.status) {
        return false;
      }
    }
    return true;
  }

  /// Compact snapshot for deploy-stream diagnostics.
  String get debugSummary {
    final checklistSummary = checklist.isEmpty
        ? 'none'
        : checklist.map((item) => '${item.id}:${item.status.name}').join(',');
    return '$jobId $projectName/${platform.name} ${status.name} '
        'log=${log.length}c checklist=[$checklistSummary]';
  }

  /// This job as a [Deploy]. Older records without one are a full deploy.
  Deploy get asDeploy =>
      deploy ?? Deploy.full(platform: platform, force: force);

  String get modeLabel => asDeploy.modeLabel;

  /// Live install step from the checklist, including a failure.
  InstallStep? get installStep =>
      InstallStep.onChecklist(checklist: checklist, platform: platform);

  /// Label of the checklist step currently marked active, if any.
  String? get activeStageLabel {
    for (final item in checklist) {
      if (item.status == DeployChecklistItemStatus.active) return item.label;
    }
    if (status == DeployJobStatus.queued) return 'Starting…';
    return null;
  }

  /// Wall time of each stage that ran to completion, by checklist stage id.
  /// Stages that never started, were skipped, or failed are left out.
  Map<String, Duration> get stageDurations => {
    for (final item in checklist)
      if (item.status == DeployChecklistItemStatus.done &&
          item.startedAt != null &&
          item.finishedAt != null)
        item.id: item.finishedAt!.difference(item.startedAt!),
  };

  /// Share of checklist steps finished; null until the checklist exists.
  double? get checklistFraction {
    if (checklist.isEmpty) return null;
    final int finishedSteps = checklist
        .where(
          (item) =>
              item.status == DeployChecklistItemStatus.done ||
              item.status == DeployChecklistItemStatus.skipped,
        )
        .length;
    return finishedSteps / checklist.length;
  }

  /// Time-left line for a running job given [remaining] vs typical runs, or
  /// null without an estimate. Past the typical wall time it says "Taking
  /// longer than usual": the install step alone can run a minute or more, so
  /// a late step is never reported as nearly done.
  String? timeLeftCaption(Duration? remaining) {
    if (remaining == null) return null;
    if (remaining > Duration.zero) {
      return '~${DeployChecklist.formatElapsed(remaining)} left';
    }
    return 'Taking longer than usual';
  }

  /// [timeLeftCaption] for a narrow cell: whole minutes rounded up
  /// (`~13m left`), seconds under a minute (`~40s left`), and `Overdue`
  /// past the typical wall time. Null without an estimate.
  static String? compactTimeLeftCaption(Duration? remaining) {
    if (remaining == null) return null;
    if (remaining <= Duration.zero) return 'Overdue';
    if (remaining < const Duration(minutes: 1)) {
      return '~${remaining.inSeconds}s left';
    }
    final Duration wholeMinutes = Duration(
      minutes: (remaining.inSeconds / 60).ceil(),
    );
    return '~${DeployChecklist.formatElapsed(wholeMinutes)} left';
  }
}
