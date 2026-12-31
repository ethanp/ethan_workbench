import 'dart:math';
import 'dart:typed_data';

import 'package:ethan_utils/ethan_utils.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as path;

import '../agents/agent_progress.dart';
import '../agents/agent_work.dart';
import '../deploy/deploy_duration_estimate.dart';
import '../deploy/deploy_job.dart';
import '../deploy/deploy_platform.dart';
import '../deploy/deploy_queue.dart';
import '../deploy/deploy_run_record.dart';
import '../feedback/received_feedback.dart';
import '../feedback/session_progress.dart';
import '../projects/workbench_project.dart';
import 'factory_report.dart';
import 'factory_timeline.dart';

/// Where a change is between being asked for and being installed, in order.
enum PipelineStage() {
  waiting,
  working,
  testing,
  merging,
  deploying;

  String get title => nameAsCapitalizedWords;
}

/// Which release train a change being merged goes on.
enum MergeTrain({required final String heading}) {
  running(heading: 'On the train'),
  next(heading: 'Next train'),
}

/// What Claude is doing on a change, and for how long it has been.
class const ClaudeAction({
  /// Such as `Running workbench tests`.
  required final String step,

  /// Such as `for 2m`.
  required final String duration,

  /// It has been on this one [step] so long that it may be stuck.
  required final bool isLikelyStuck,
});

/// Changes that cannot move on from a [stage] until a limit frees up.
class const PipelineHoldup({
  required final PipelineStage stage,
  required final int count,

  /// The limit that stops them, such as `2 of 2 test slots taken`.
  required final String reason,
}) {
  String get caption => '$count stopped · $reason';
}

/// One change, or one app's deploy, as it stands in a [stage].
class const PipelineCard({
  required final PipelineStage stage,
  required final String app,
  required final Uint8List? iconPngBytes,

  /// One change each. A deploy carries every change that travels with it.
  required final List<String> titles,
  required final String detail,

  /// [detail] in the few words the one-line pipeline has room for; empty when
  /// there is nothing to add to the stage itself.
  required final String brief,

  /// Null where no session is at work on it.
  final ClaudeAction? claudeAction,

  /// Nothing moves it until the user does something.
  final bool needsUser = false,

  /// It cannot move on until a limit of the pipeline frees up.
  final bool isStopped = false,

  /// It has been in its stage longer than usual.
  final bool isSlow = false,

  /// No time can be given for when it will be resolved.
  final bool isUntimed = false,

  /// When it should be installed and its feedback resolved.
  final DateTime? resolvedBy,

  /// The first [resolvedBy] given, once that has slipped by a minute or more.
  final DateTime? wasDueBy,

  /// Where its first deploy is in the deploy queue, the ongoing one first;
  /// -1 while none of it is queued.
  final int queuePosition = -1,

  /// Set on the cards of [PipelineStage.merging] alone.
  final MergeTrain? mergeTrain,
});

/// The factory as a pipeline: every change in flight by stage, where changes
/// are stopped, and estimates from what past work took.
class const FactoryPipeline({
  /// By app, but for deploys, which are in the order the queue takes them.
  required final List<PipelineCard> cards,
  required final Map<PipelineStage, String> stageCaptions,

  /// In pipeline order; empty while every change can move on.
  required final List<PipelineHoldup> holdups,
  required final String headline,

  /// What each session bay has had over the past day.
  required final FactoryTimeline timeline,
  required final int workingSessionCount,

  /// How long the running release train has been going; null while none runs.
  required final Duration? runningTrainLength,
  required final Duration? usualTrainLength,
}) {
  factory from({
    required List<ReceivedFeedback> feedback,
    required FactoryReport report,
    required DeployQueue queue,
    required List<DeployRunRecord> history,
    required List<AgentWork> agents,
    required List<WorkbenchProject> projects,
    required DateTime now,
  }) => _PipelineReading(
    feedback: feedback,
    report: report,
    queue: queue,
    history: history,
    agents: agents,
    projects: projects,
    now: now,
  ).read();

  PipelineHoldup? holdupAt(PipelineStage stage) =>
      holdups.where((holdup) => holdup.stage == stage).firstOrNull;

  static String clock(DateTime time) =>
      DateFormat('h:mm').format(time.toLocal());

  static String lengthCaption(Duration length) {
    if (length.inMinutes < 1) return '<1m';
    if (length.inHours < 1) return '${length.inMinutes}m';
    return '${length.inHours}h ${length.inMinutes % 60}m';
  }
}

/// A deploy in the queue and when it should finish.
class const _QueuedDeploy({
  required final DeployJob job,
  required final bool isOngoing,
  required final DateTime? doneBy,
});

class _PipelineReading({
  required final List<ReceivedFeedback> feedback,
  required final FactoryReport report,
  required final DeployQueue queue,
  required final List<DeployRunRecord> history,
  required final List<AgentWork> agents,
  required final List<WorkbenchProject> projects,
  required final DateTime now,
}) {
  /// Resolved items the usual time is the median of.
  static const _itemsSampled = 20;

  /// Longer than this from start to resolved says more about waiting for the
  /// user than about the factory.
  static const _longestSampled = Duration(hours: 4);

  late final List<_QueuedDeploy> _deploys = _timedDeploys();

  FactoryPipeline read() {
    final List<ReceivedFeedback> inFlight = [
      for (final item in feedback)
        if (item.status != FeedbackStatus.resolved) item,
    ];
    final Map<String, PipelineCard> cardOfItem = {
      for (final item in inFlight)
        if (!_isLanded(item)) item.id: _place(item),
    };
    final List<ReceivedFeedback> landed = inFlight.where(_isLanded).toList();
    final Set<String> apps = {
      for (final card in cardOfItem.values) card.app,
      for (final item in landed) item.app,
      for (final deploy in _deploys) _appOf(deploy.job.projectId),
      for (final agent in _ownSessions) ..._appsOf(agent),
    };
    final List<PipelineCard> cards = [
      for (final app in apps.toList()..sort())
        ..._cardsOf(app, cardOfItem.values, landed),
    ];
    final Map<PipelineStage, List<PipelineCard>> cardsByStage = {
      for (final stage in PipelineStage.values)
        stage: [...cards.where((card) => card.stage == stage)],
    };
    cardsByStage[PipelineStage.deploying]!.sort(
      (left, right) => left.queuePosition.compareTo(right.queuePosition),
    );
    return FactoryPipeline(
      cards: [
        for (final stage in PipelineStage.values) ...cardsByStage[stage]!,
      ],
      stageCaptions: _stageCaptions(cardsByStage),
      holdups: _holdups(cardsByStage),
      headline: _headline(cards),
      timeline: FactoryTimeline.from(
        feedback: feedback,
        expectedBy: {
          for (final MapEntry(key: id, value: card) in cardOfItem.entries)
            id: ?card.resolvedBy,
          for (final item in landed) item.id: ?_deployDoneBy(item.app),
        },
        trainBoardedAt: {
          for (final item in inFlight) item.id: ?_riderOf(item)?.queuedAt,
        },
        titleOf: _titleOf,
        iconOf: _iconOf,
        now: now,
      ),
      workingSessionCount: _workingSessionCount,
      runningTrainLength: _trainLength,
      usualTrainLength: _usualShownTrain,
    );
  }

  /// Sessions taking one of the feedback session slots. One queued for the
  /// release train costs the Mac nothing, so the starter does not count it.
  late final int _workingSessionCount = feedback
      .where(
        (item) =>
            item.status.isAtWork &&
            item.sharedSession == null &&
            _riderOf(item) == null,
      )
      .length;

  /// Why no session starts on anything waiting; null while one can.
  late final String? _reasonNoSessionStarts = report.isPaused
      ? 'intake is closed'
      : report.holdReason != null
      ? 'disk is nearly full'
      : _workingSessionCount >= report.feedbackSessionLimit
      ? '$_workingSessionCount of ${report.feedbackSessionLimit} sessions busy'
      : null;

  static String _appOf(String projectId) => projectId.split('/').first;

  static String _titleOf(ReceivedFeedback item) {
    final String words = item.summary ?? item.message;
    return words.isEmpty ? 'A screenshot' : words.split('\n').first;
  }

  bool _isLanded(ReceivedFeedback item) =>
      item.status.isAtWork && item.progress?.landedAt != null;

  TrainRider? _riderOf(ReceivedFeedback item) => report.trainRiders
      .where(
        (rider) => rider.feedbackIds.any((start) => item.id.startsWith(start)),
      )
      .firstOrNull;

  PipelineCard _place(ReceivedFeedback item) {
    final String title = _titleOf(item);
    final DateTime? startedAt = item.startedAt;
    if (item.status == FeedbackStatus.waiting ||
        item.status == FeedbackStatus.blocked) {
      final Duration? usual = _usualItem(before: now);
      final DateTime? resolvedBy = usual == null ? null : now.add(usual);
      return PipelineCard(
        app: item.app,
        iconPngBytes: _iconOf(item.app),
        resolvedBy: resolvedBy,
        stage: PipelineStage.waiting,
        titles: [title],
        isStopped:
            _reasonNoSessionStarts != null ||
            item.status == FeedbackStatus.blocked,
        detail: item.status == FeedbackStatus.blocked
            ? 'behind another item'
            : report.holdReason != null
            ? 'factory is holding'
            : 'for a session',
        brief: item.status == FeedbackStatus.blocked
            ? 'behind another'
            : report.holdReason != null
            ? 'held'
            : resolvedBy == null
            ? 'queued'
            : '~${FactoryPipeline.clock(resolvedBy)}',
      );
    }
    if (item.status.needsUser) {
      return PipelineCard(
        app: item.app,
        iconPngBytes: _iconOf(item.app),
        stage: PipelineStage.working,
        titles: [title],
        detail: item.status == FeedbackStatus.stopped
            ? 'stopped: needs you'
            : item.designFirstStep == DesignFirstStep.pick
            ? 'your pick of 5 designs'
            : 'your approval to ship',
        brief: item.status == FeedbackStatus.stopped
            ? 'stopped'
            : item.designFirstStep == DesignFirstStep.pick
            ? 'your pick'
            : 'your OK',
        needsUser: true,
      );
    }
    final Duration? usual = _usualItem(before: startedAt ?? now);
    // A design-first item's time since it started is mostly yours.
    final DateTime? firstEstimate =
        usual == null || startedAt == null || item.designFirstStep != null
        ? null
        : startedAt.add(usual);
    final Duration deployTypical = _usualDeployOf(item.app) ?? Duration.zero;
    final TrainRider? rider = _riderOf(item);
    if (rider != null) {
      final DateTime resolvedBy = _mergedBy(rider).add(deployTypical);
      return _mergingCard(
        item,
        rider,
        resolvedBy: resolvedBy,
        wasDueBy: _slippedFrom(firstEstimate, resolvedBy),
      );
    }
    // Its first design or its build still has to be approved, which no past
    // time says anything about.
    final bool stopsForReview =
        item.designFirstStep == DesignFirstStep.design ||
        item.designFirstStep == DesignFirstStep.build;
    final DateTime shippedNow = now.add(
      (report.usualTrain ?? Duration.zero) + deployTypical,
    );
    final DateTime? resolvedBy =
        stopsForReview ||
            (firstEstimate == null &&
                item.designFirstStep != DesignFirstStep.ship)
        ? null
        : _later(firstEstimate ?? shippedNow, shippedNow);
    final TestRun? testRun = _testRunOf(item);
    final bool isSlow = firstEstimate != null && now.isAfter(firstEstimate);
    final progress = item.progress;
    return PipelineCard(
      app: item.app,
      iconPngBytes: _iconOf(item.app),
      resolvedBy: resolvedBy,
      wasDueBy: _slippedFrom(firstEstimate, resolvedBy),
      stage: testRun == null ? PipelineStage.working : PipelineStage.testing,
      titles: [title],
      detail: _sessionDetail(item, testRun, isSlow: isSlow),
      brief: testRun?.isWaiting ?? false
          ? 'waits for a slot'
          : isSlow
          ? _runningLong
          : '',
      claudeAction: progress == null ? null : _sessionAction(progress),
      isSlow: isSlow,
      isStopped: testRun?.isWaiting ?? false,
      isUntimed: resolvedBy == null,
    );
  }

  static DateTime? _slippedFrom(DateTime? firstEstimate, DateTime? estimate) =>
      firstEstimate != null &&
          estimate != null &&
          estimate.difference(firstEstimate) >= const Duration(minutes: 1)
      ? firstEstimate
      : null;

  /// How long the running train has been going; null while none runs.
  Duration? get _trainLength => report.trainStartedAt == null
      ? null
      : now.difference(report.trainStartedAt!);

  bool get _isTrainSlow =>
      _trainLength != null &&
      _usualRunningTrain != null &&
      _trainLength! > _usualRunningTrain!;

  /// By what the train checks, or by any train when that is not known.
  Duration? get _usualRunningTrain =>
      report.usualRunningTrain ?? report.usualTrain;

  Duration? get _usualNextTrain => report.usualNextTrain ?? report.usualTrain;

  /// The usual time on screen: of the running train, else of the one waiting to
  /// leave, else of any.
  Duration? get _usualShownTrain => report.trainStartedAt != null
      ? _usualRunningTrain
      : report.trainRiders.isNotEmpty
      ? _usualNextTrain
      : report.usualTrain;

  PipelineCard _mergingCard(
    ReceivedFeedback item,
    TrainRider rider, {
    required DateTime resolvedBy,
    required DateTime? wasDueBy,
  }) {
    final MergeTrain train = rider.isOnTrain
        ? MergeTrain.running
        : MergeTrain.next;
    final Duration length = rider.isOnTrain
        ? _trainLength!
        : now.difference(rider.queuedAt);
    return PipelineCard(
      app: item.app,
      iconPngBytes: _iconOf(item.app),
      resolvedBy: resolvedBy,
      wasDueBy: wasDueBy,
      stage: PipelineStage.merging,
      mergeTrain: train,
      titles: [_titleOf(item)],
      detail:
          '${train.heading.toLowerCase()} · '
          '${FactoryPipeline.lengthCaption(length)}',
      // The one-line pipeline heads each train instead.
      brief: '',
      // With no train under way, the next one leaves at once.
      isStopped: !rider.isOnTrain && report.trainStartedAt != null,
      isSlow: rider.isOnTrain && _isTrainSlow,
    );
  }

  /// When the train that takes [rider] should land: the running one, or the one
  /// that leaves after it.
  DateTime _mergedBy(TrainRider rider) {
    final DateTime? startedAt = report.trainStartedAt;
    final DateTime runningDone = startedAt == null
        ? now
        : _later(startedAt.add(_usualRunningTrain ?? Duration.zero), now);
    return rider.isOnTrain
        ? runningDone
        : runningDone.add(_usualNextTrain ?? Duration.zero);
  }

  /// The item is past the time its first estimate gave it.
  static const String _runningLong = 'running long';

  /// A session on one action for longer than this may be stuck.
  static const _longestUnremarkedAction = Duration(minutes: 15);

  ClaudeAction _actionSince(String step, DateTime startedAt) {
    final Duration length = now.difference(startedAt);
    return ClaudeAction(
      step: step,
      duration: 'for ${FactoryPipeline.lengthCaption(length)}',
      isLikelyStuck: length > _longestUnremarkedAction,
    );
  }

  ClaudeAction _sessionAction(FeedbackProgress progress) =>
      _actionSince(progress.step, _actionCountedFrom(progress));

  /// When the current action began, or when the change landed if that is later:
  /// an action begun before then was spent queued for the release train.
  static DateTime _actionCountedFrom(FeedbackProgress progress) {
    final DateTime startedAt = progress.stepStartedAt ?? progress.updatedAt;
    final DateTime? landedAt = progress.landedAt;
    return landedAt == null ? startedAt : _later(startedAt, landedAt);
  }

  /// The item's test run, one that holds a slot before one that waits.
  TestRun? _testRunOf(ReceivedFeedback item) {
    final List<TestRun> ofItem = [
      for (final testRun in report.testRuns)
        if (testRun.feedbackIds.any((start) => item.id.startsWith(start)))
          testRun,
    ];
    return ofItem.where((testRun) => !testRun.isWaiting).firstOrNull ??
        ofItem.firstOrNull;
  }

  String _sessionDetail(
    ReceivedFeedback item,
    TestRun? testRun, {
    required bool isSlow,
  }) {
    final plan = item.progress?.plan ?? const [];
    final int doneCount = plan.where((step) => step.doneAt != null).length;
    return [
      if (testRun != null)
        testRun.isWaiting ? 'waiting for a test slot' : 'running tests',
      if (testRun == null && plan.isNotEmpty)
        'step ${min(doneCount + 1, plan.length)} of ${plan.length}',
      if (isSlow) _runningLong,
    ].join(' · ');
  }

  static DateTime _later(DateTime first, DateTime second) =>
      first.isAfter(second) ? first : second;

  /// From a session's start to the item resolved, installs included, as items
  /// resolved before [before] took. Items you asked to review are left out:
  /// their time is mostly yours.
  Duration? _usualItem({required DateTime before}) {
    final List<ReceivedFeedback> resolved = [
      for (final item in feedback)
        if (item.status == FeedbackStatus.resolved &&
            item.designFirstStep == null &&
            item.startedAt != null &&
            item.resolvedAt != null &&
            item.resolvedAt!.isBefore(before) &&
            item.resolvedAt!.difference(item.startedAt!) < _longestSampled)
          item,
    ]..sort((left, right) => right.resolvedAt!.compareTo(left.resolvedAt!));
    return DurationSpread.from([
      for (final item in resolved.take(_itemsSampled))
        item.resolvedAt!.difference(item.startedAt!),
    ])?.typical;
  }

  Duration? _usualDeploy(String projectId, DeployPlatform platform) =>
      DeployDurationEstimate.wholeRunSpreadWithPlatformFallback(
        runs: history,
        projectId: projectId,
        platform: platform,
      )?.typical;

  /// Every platform of the app in turn, as the one deploy queue takes them.
  Duration? _usualDeployOf(String app) {
    final List<Duration> durations = [
      for (final project in projects)
        if (_appOf(project.projectId) == app)
          for (final platform in project.platforms)
            ?_usualDeploy(project.projectId, platform),
    ];
    if (durations.isEmpty) return null;
    return durations.reduce((left, right) => left + right);
  }

  List<_QueuedDeploy> _timedDeploys() {
    final List<_QueuedDeploy> timed = [];
    DateTime free = now;
    for (final job in queue.active ?? const <DeployJob>[]) {
      final Duration? usual = _usualDeploy(job.projectId, job.platform);
      final DateTime? doneBy = usual == null
          ? null
          : _later((job.startedAt ?? now).add(usual), now);
      if (doneBy != null) free = _later(free, doneBy);
      timed.add(_QueuedDeploy(job: job, isOngoing: true, doneBy: doneBy));
    }
    for (final job in queue.waiting) {
      final Duration? usual = _usualDeploy(job.projectId, job.platform);
      // A held deploy begins when another session is done, at no known time.
      final DateTime? doneBy = usual == null || job.hold != null
          ? null
          : free.add(usual);
      if (doneBy != null) free = doneBy;
      timed.add(_QueuedDeploy(job: job, isOngoing: false, doneBy: doneBy));
    }
    return timed;
  }

  /// Sessions you opened yourself; those on feedback show as their items.
  Iterable<AgentWork> get _ownSessions => agents.where(
    (agent) => agent.state.isUnfinished && agent.feedbackIdStart == null,
  );

  Set<String> _appsOf(AgentWork agent) => {
    for (final file in agent.changedFiles)
      for (final project in projects)
        if (path.isWithin(project.path, file)) _appOf(project.projectId),
  };

  /// The one card for everything of an app that is past the train: what landed
  /// travels together.
  PipelineCard? _deployCard(
    String app,
    List<ReceivedFeedback> landed,
    List<_QueuedDeploy> deploys,
  ) {
    if (landed.isEmpty && deploys.isEmpty) return null;
    // The card has room for one session's action: the longest one, whose
    // change is named first so that the one-line pipeline shows it beside it.
    final List<ReceivedFeedback> longestActionFirst = [...landed]
      ..sort(
        (left, right) =>
            _actionCountedFrom(left.progress!)
                .compareTo(_actionCountedFrom(right.progress!)),
      );
    String left(_QueuedDeploy deploy) =>
        '~${FactoryPipeline.lengthCaption(deploy.doneBy!.difference(now))}';
    String state(_QueuedDeploy deploy) => deploy.job.hold != null
        ? 'held'
        : deploy.isOngoing
        ? 'now'
        : 'queued';
    final List<String> jobLines = [
      for (final deploy in deploys)
        [
          deploy.job.platform.deployTargetLabel,
          state(deploy),
          if (deploy.doneBy != null) left(deploy),
        ].join(' · '),
    ];
    final List<String> briefJobLines = [
      for (final deploy in deploys)
        '${deploy.job.platform.deployTargetLabel}, '
            '${deploy.isOngoing && deploy.doneBy != null ? left(deploy) : state(deploy)}',
    ];
    return PipelineCard(
      app: app,
      iconPngBytes: _iconOf(app),
      resolvedBy: _deployDoneBy(app),
      stage: PipelineStage.deploying,
      isStopped:
          deploys.isNotEmpty &&
          deploys.every(
            (deploy) =>
                !deploy.isOngoing &&
                (deploy.job.hold != null ||
                    _deploys.any((other) => other.isOngoing)),
          ),
      titles: landed.isEmpty
          ? ['Deploy $app']
          : [...longestActionFirst.map(_titleOf)],
      claudeAction: longestActionFirst.isEmpty
          ? null
          : _sessionAction(longestActionFirst.first.progress!),
      queuePosition: deploys.isEmpty ? -1 : _deploys.indexOf(deploys.first),
      detail: jobLines.isEmpty ? 'on main, finishing' : jobLines.join('\n'),
      brief: briefJobLines.isEmpty ? 'finishing' : briefJobLines.join('\n'),
    );
  }

  /// When the last of the app's deploys in the queue should finish.
  DateTime? _deployDoneBy(String app) => _deploys
      .where((deploy) => _appOf(deploy.job.projectId) == app)
      .map((deploy) => deploy.doneBy)
      .nonNulls
      .fold<DateTime?>(
        null,
        (latest, doneBy) => latest == null ? doneBy : _later(latest, doneBy),
      );

  List<PipelineCard> _cardsOf(
    String app,
    Iterable<PipelineCard> itemCards,
    List<ReceivedFeedback> landed,
  ) => [
    ...itemCards.where((card) => card.app == app),
    for (final agent in _ownSessions)
      if (_appsOf(agent).contains(app))
        PipelineCard(
          app: app,
          iconPngBytes: _iconOf(app),
          stage: PipelineStage.working,
          titles: [agent.name],
          detail: agent.state == AgentState.waitingForAnswer
              ? 'your session: needs you'
              : 'your session',
          brief: agent.state == AgentState.waitingForAnswer
              ? 'needs you'
              : 'your session',
          claudeAction: switch (agent.progress) {
            AgentProgress(:final lastStep?, :final lastStepAt?)
                when agent.state == AgentState.working =>
              _actionSince(lastStep, lastStepAt),
            _ => null,
          },
          needsUser: agent.state == AgentState.waitingForAnswer,
          isUntimed: true,
        ),
    ?_deployCard(app, landed.where((item) => item.app == app).toList(), [
      for (final deploy in _deploys)
        if (_appOf(deploy.job.projectId) == app) deploy,
    ]),
  ];

  Uint8List? _iconOf(String app) => projects
      .where(
        (project) =>
            _appOf(project.projectId) == app && project.iconPngBytes != null,
      )
      .firstOrNull
      ?.iconPngBytes;

  /// What each stage has room for, and what is in it.
  Map<PipelineStage, String> _stageCaptions(
    Map<PipelineStage, List<PipelineCard>> cardsByStage,
  ) => {
    PipelineStage.waiting:
        '${cardsByStage[PipelineStage.waiting]!.length} in line',
    PipelineStage.working:
        '$_workingSessionCount of ${report.feedbackSessionLimit} session bays in use',
    PipelineStage.testing: [
      '${report.takenTestSlotCount} of ${report.testSlotCount} test slots',
      if (_waitingTestRunCount > 0) '$_waitingTestRunCount waiting',
    ].join(' · '),
    // The counts keep a line to themselves in a narrow station.
    PipelineStage.merging: [
      [
        '${_countOn(MergeTrain.running, cardsByStage)} on the train',
        if (_countOn(MergeTrain.next, cardsByStage) > 0)
          '${_countOn(MergeTrain.next, cardsByStage)} next',
      ].join(' · '),
      if (_usualShownTrain != null)
        'usual ${FactoryPipeline.lengthCaption(_usualShownTrain!)}',
    ].join('\n'),
    PipelineStage.deploying: 'one at a time',
  };

  static int _countOn(
    MergeTrain train,
    Map<PipelineStage, List<PipelineCard>> cardsByStage,
  ) => cardsByStage[PipelineStage.merging]!
      .where((card) => card.mergeTrain == train)
      .length;

  int get _waitingTestRunCount =>
      report.testRuns.where((testRun) => testRun.isWaiting).length;

  List<PipelineHoldup> _holdups(
    Map<PipelineStage, List<PipelineCard>> cardsByStage,
  ) => [
    for (final MapEntry(key: stage, value: cards) in cardsByStage.entries)
      if (cards.any((card) => card.isStopped))
        PipelineHoldup(
          stage: stage,
          count: cards
              .where((card) => card.isStopped)
              .fold(0, (total, card) => total + card.titles.length),
          reason: _reasonStoppedAt(stage),
        ),
  ];

  /// A test run that waits for a slot stands under Testing.
  String _reasonStoppedAt(PipelineStage stage) => switch (stage) {
    PipelineStage.waiting =>
      _reasonNoSessionStarts ??
          (feedback.any((item) => item.block?.isAwaitingReview ?? false)
              ? 'behind a build you have to review'
              : 'behind another item'),
    PipelineStage.testing =>
      report.takenTestSlotCount >= report.testSlotCount
          ? '${report.testSlotCount} of ${report.testSlotCount} test slots taken'
          : 'the release train is testing',
    PipelineStage.merging => 'one train at a time',
    PipelineStage.deploying =>
      queue.waiting.every((job) => job.hold != null)
          ? 'held for another session'
          : 'one deploy at a time',
    PipelineStage.working => throw StateError('No change stops in working'),
  };

  String _headline(List<PipelineCard> cards) {
    if (cards.isEmpty) return 'Nothing is in flight';
    final int yours = cards.where((card) => card.needsUser).length;
    final Iterable<DateTime> estimates = cards
        .map((card) => card.resolvedBy)
        .nonNulls;
    if (estimates.isEmpty) {
      return yours == 0
          ? 'Work is in flight, with no estimate yet'
          : '$yours ${yours == 1 ? 'change waits' : 'changes wait'} for you';
    }
    final String by = '~${FactoryPipeline.clock(estimates.reduce(_later))}';
    if (yours > 0) return 'All but what needs you resolved by $by';
    if (cards.any((card) => card.isUntimed)) {
      return 'What can be timed resolved by $by';
    }
    return 'Every change resolved by $by';
  }
}
