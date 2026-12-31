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
import '../projects/workbench_project.dart';
import 'factory_report.dart';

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
});

/// One change, or one app's deploy, as it stands in a [stage].
class const PipelineCard({
  required final PipelineStage stage,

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

  /// It has been in its stage longer than usual.
  final bool isSlow = false,

  /// No time can be given for when it will be installed.
  final bool isUntimed = false,

  /// Where its first deploy is in the deploy queue, the ongoing one first;
  /// -1 while none of it is queued.
  final int queuePosition = -1,

  /// Set on the cards of [PipelineStage.merging] alone.
  final MergeTrain? mergeTrain,
});

/// One app's changes in flight and when the last of them should be installed.
class const PipelineLane({
  required final String app,
  required final Uint8List? iconPngBytes,
  required final List<PipelineCard> cards,

  /// Null when nothing gives a time: it waits for the user, or nothing like it
  /// has been timed yet.
  required final DateTime? installedBy,
  required final String installedByNote,

  /// [installedBy] is later than it was when work began.
  final bool isLate = false,

  /// [installedBy] is for work no session has begun.
  final bool isRough = false,
});

/// What was resolved in an app today.
class const InstalledToday({
  required final String app,
  required final Uint8List? iconPngBytes,
  required final int changeCount,
  required final DateTime lastAt,
});

/// The factory as a pipeline: every change in flight by app and stage, the stage
/// holding the most up, and estimates from what past work took.
class const FactoryPipeline({
  required final List<PipelineLane> lanes,
  required final Map<PipelineStage, String> stageCaptions,
  required final PipelineStage? chokepoint,
  required final String headline,
  required final String chokepointNote,

  /// Why the [chokepoint] is one, short enough to sit beside its name.
  required final String? chokepointFigure,

  /// The headline and the line under it over the one-line pipeline.
  required final String lineHeadline,
  required final String lineSummary,
  required final List<InstalledToday> installedToday,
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

/// An item in flight with its place and estimate.
class const _PlacedItem({
  required final ReceivedFeedback item,
  required final PipelineCard card,
  final DateTime? installedBy,
  final DateTime? firstEstimate,
});

/// The stage holding the most up.
class const _Chokepoint({
  required final PipelineStage stage,
  required final int heldUpCount,
  required final String reason,
  required final String figure,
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
    final List<_PlacedItem> placed = [
      for (final item in inFlight)
        if (!_isLanded(item)) _place(item),
    ];
    final List<ReceivedFeedback> landed = inFlight.where(_isLanded).toList();
    final Set<String> apps = {
      for (final placedItem in placed) placedItem.item.app,
      for (final item in landed) item.app,
      for (final deploy in _deploys) _appOf(deploy.job.projectId),
      for (final agent in _ownSessions) ..._appsOf(agent),
    };
    final List<PipelineLane> lanes = [
      for (final app in apps) _lane(app, placed, landed),
    ]..sort((left, right) => left.app.compareTo(right.app));
    final Map<PipelineStage, List<PipelineCard>> cardsByStage = {
      for (final stage in PipelineStage.values)
        stage: [
          for (final lane in lanes)
            ...lane.cards.where((card) => card.stage == stage),
        ],
    };
    final int workingSessions = inFlight
        .where(
          (item) =>
              item.status == FeedbackStatus.working &&
              item.sharedSession == null,
        )
        .length;
    final _Chokepoint? chokepoint = _chokepoint(cardsByStage, workingSessions);
    return FactoryPipeline(
      lanes: lanes,
      stageCaptions: _stageCaptions(cardsByStage),
      chokepoint: chokepoint?.stage,
      headline: _headline(lanes),
      chokepointNote: chokepoint == null
          ? 'Nothing is queuing.'
          : '${chokepoint.stage.title} is the chokepoint: ${chokepoint.reason}.',
      chokepointFigure: chokepoint?.figure,
      lineHeadline: lanes.isEmpty
          ? 'Nothing is in flight'
          : chokepoint == null
          ? 'Nothing is queuing'
          : '${chokepoint.stage.title} is backed up',
      lineSummary: _lineSummary(lanes, chokepoint?.stage),
      installedToday: _installedToday(),
      workingSessionCount: workingSessions,
      runningTrainLength: _trainLength,
      usualTrainLength: report.usualTrain,
    );
  }

  static String _appOf(String projectId) => projectId.split('/').first;

  static String _titleOf(ReceivedFeedback item) {
    final String words = item.summary ?? item.message;
    return words.isEmpty ? 'A screenshot' : words.split('\n').first;
  }

  bool _isLanded(ReceivedFeedback item) =>
      item.status == FeedbackStatus.working && item.progress?.landedAt != null;

  TrainRider? _riderOf(ReceivedFeedback item) => report.trainRiders
      .where(
        (rider) => rider.feedbackIds.any((start) => item.id.startsWith(start)),
      )
      .firstOrNull;

  _PlacedItem _place(ReceivedFeedback item) {
    final String title = _titleOf(item);
    final DateTime? startedAt = item.startedAt;
    if (item.status == FeedbackStatus.waiting ||
        item.status == FeedbackStatus.blocked) {
      final Duration? usual = _usualItem(before: now);
      final DateTime? installedBy = usual == null ? null : now.add(usual);
      return _PlacedItem(
        item: item,
        card: PipelineCard(
          stage: PipelineStage.waiting,
          titles: [title],
          detail: item.status == FeedbackStatus.blocked
              ? 'behind another item'
              : report.holdReason != null
              ? 'factory is holding'
              : 'for a session',
          brief: item.status == FeedbackStatus.blocked
              ? 'behind another'
              : report.holdReason != null
              ? 'held'
              : installedBy == null
              ? 'queued'
              : '~${FactoryPipeline.clock(installedBy)}',
        ),
        installedBy: installedBy,
      );
    }
    if (item.status.needsUser) {
      return _PlacedItem(
        item: item,
        card: PipelineCard(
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
        ),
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
      return _PlacedItem(
        item: item,
        card: _mergingCard(title, rider),
        installedBy: _mergedBy(rider).add(deployTypical),
        firstEstimate: firstEstimate,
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
    final DateTime? installedBy =
        stopsForReview ||
            (firstEstimate == null &&
                item.designFirstStep != DesignFirstStep.ship)
        ? null
        : _later(firstEstimate ?? shippedNow, shippedNow);
    final TestRun? testRun = _testRunOf(item);
    final bool isSlow = firstEstimate != null && now.isAfter(firstEstimate);
    final progress = item.progress;
    return _PlacedItem(
      item: item,
      card: PipelineCard(
        stage: testRun == null
            ? PipelineStage.working
            : PipelineStage.testing,
        titles: [title],
        detail: _sessionDetail(item, testRun, isSlow: isSlow),
        brief: testRun?.isWaiting ?? false
            ? 'waits for a slot'
            : isSlow
            ? _runningLong
            : '',
        claudeAction: progress == null
            ? null
            : _actionSince(
                progress.step,
                progress.stepStartedAt ?? progress.updatedAt,
              ),
        isSlow: isSlow,
        isUntimed: installedBy == null,
      ),
      installedBy: installedBy,
      firstEstimate: firstEstimate,
    );
  }

  /// How long the running train has been going; null while none runs.
  Duration? get _trainLength => report.trainStartedAt == null
      ? null
      : now.difference(report.trainStartedAt!);

  bool get _isTrainSlow =>
      _trainLength != null &&
      report.usualTrain != null &&
      _trainLength! > report.usualTrain!;

  PipelineCard _mergingCard(String title, TrainRider rider) {
    final MergeTrain train = rider.isOnTrain
        ? MergeTrain.running
        : MergeTrain.next;
    final Duration length = rider.isOnTrain
        ? _trainLength!
        : now.difference(rider.queuedAt);
    return PipelineCard(
      stage: PipelineStage.merging,
      mergeTrain: train,
      titles: [title],
      detail:
          '${train.heading.toLowerCase()} · '
          '${FactoryPipeline.lengthCaption(length)}',
      // The one-line pipeline heads each train instead.
      brief: '',
      isSlow: rider.isOnTrain && _isTrainSlow,
    );
  }

  /// When the train that takes [rider] should land: the running one, or the one
  /// that leaves after it.
  DateTime _mergedBy(TrainRider rider) {
    final Duration usualTrain = report.usualTrain ?? Duration.zero;
    final DateTime? startedAt = report.trainStartedAt;
    final DateTime runningDone = startedAt == null
        ? now
        : _later(startedAt.add(usualTrain), now);
    return rider.isOnTrain ? runningDone : runningDone.add(usualTrain);
  }

  /// The item is past the time its first estimate gave it.
  static const String _runningLong = 'running long';

  ClaudeAction _actionSince(String step, DateTime startedAt) => ClaudeAction(
    step: step,
    duration: 'for ${FactoryPipeline.lengthCaption(now.difference(startedAt))}',
  );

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
      stage: PipelineStage.deploying,
      titles: landed.isEmpty ? ['Deploy $app'] : [...landed.map(_titleOf)],
      queuePosition: deploys.isEmpty ? -1 : _deploys.indexOf(deploys.first),
      detail: jobLines.isEmpty ? 'on main, finishing' : jobLines.join('\n'),
      brief: briefJobLines.isEmpty ? 'finishing' : briefJobLines.join('\n'),
    );
  }

  PipelineLane _lane(
    String app,
    List<_PlacedItem> placed,
    List<ReceivedFeedback> landed,
  ) {
    final List<_PlacedItem> ofApp = [
      for (final placedItem in placed)
        if (placedItem.item.app == app) placedItem,
    ];
    final List<_QueuedDeploy> deploys = [
      for (final deploy in _deploys)
        if (_appOf(deploy.job.projectId) == app) deploy,
    ];
    final List<PipelineCard> cards = [
      for (final placedItem in ofApp) placedItem.card,
      for (final agent in _ownSessions)
        if (_appsOf(agent).contains(app))
          PipelineCard(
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
      ?_deployCard(
        app,
        landed.where((item) => item.app == app).toList(),
        deploys,
      ),
    ];
    final _PlacedItem? last = ofApp
        .where((placedItem) => placedItem.installedBy != null)
        .fold<_PlacedItem?>(
          null,
          (latest, placedItem) =>
              latest == null ||
                  placedItem.installedBy!.isAfter(latest.installedBy!)
              ? placedItem
              : latest,
        );
    final DateTime? lastDeploy = deploys
        .map((deploy) => deploy.doneBy)
        .nonNulls
        .fold<DateTime?>(
          null,
          (latest, doneBy) => latest == null ? doneBy : _later(latest, doneBy),
        );
    final DateTime? installedBy = last == null
        ? lastDeploy
        : lastDeploy == null
        ? last.installedBy
        : _later(last.installedBy!, lastDeploy);
    final bool isRough = last?.card.stage == PipelineStage.waiting;
    final DateTime? firstEstimate = last?.firstEstimate;
    final bool isLate =
        firstEstimate != null &&
        installedBy!.difference(firstEstimate) >= const Duration(minutes: 1);
    return PipelineLane(
      app: app,
      iconPngBytes: _iconOf(app),
      cards: cards,
      installedBy: installedBy,
      isLate: isLate,
      isRough: isRough,
      installedByNote: installedBy == null
          ? (cards.any((card) => card.needsUser) ? 'after you' : 'no estimate')
          : isRough
          ? 'rough: not begun'
          : isLate
          ? 'was ${FactoryPipeline.clock(firstEstimate)}'
          : cards.any((card) => card.needsUser)
          ? 'plus what needs you'
          : 'on time',
    );
  }

  Uint8List? _iconOf(String app) => projects
      .where(
        (project) =>
            _appOf(project.projectId) == app && project.iconPngBytes != null,
      )
      .firstOrNull
      ?.iconPngBytes;

  Map<PipelineStage, String> _stageCaptions(
    Map<PipelineStage, List<PipelineCard>> cardsByStage,
  ) {
    final Duration? usualItem = _usualItem(before: now);
    final int queuedDeployCount = _deploys
        .where((deploy) => !deploy.isOngoing)
        .length;
    return {
      PipelineStage.waiting: '${cardsByStage[PipelineStage.waiting]!.length}',
      PipelineStage.working: [
        '${cardsByStage[PipelineStage.working]!.length}',
        if (usualItem != null)
          'usual ${FactoryPipeline.lengthCaption(usualItem)}',
      ].join(' · '),
      PipelineStage.testing: [
        '$_takenTestSlotCount of ${report.testSlotCount} slots',
        if (_waitingTestRunCount > 0) '$_waitingTestRunCount waiting',
      ].join(' · '),
      // The counts keep a line to themselves in a narrow column.
      PipelineStage.merging: [
        [
          '${_countOn(MergeTrain.running, cardsByStage)} on the train',
          if (_countOn(MergeTrain.next, cardsByStage) > 0)
            '${_countOn(MergeTrain.next, cardsByStage)} next',
        ].join(' · '),
        if (report.usualTrain != null)
          'usual ${FactoryPipeline.lengthCaption(report.usualTrain!)}',
      ].join('\n'),
      PipelineStage.deploying:
          '${_deploys.length - queuedDeployCount} now · '
          '$queuedDeployCount queued',
    };
  }

  static int _countOn(
    MergeTrain train,
    Map<PipelineStage, List<PipelineCard>> cardsByStage,
  ) => cardsByStage[PipelineStage.merging]!
      .where((card) => card.mergeTrain == train)
      .length;

  int get _takenTestSlotCount =>
      report.testRuns.where((testRun) => !testRun.isWaiting).length;

  int get _waitingTestRunCount =>
      report.testRuns.where((testRun) => testRun.isWaiting).length;

  /// The stage with the most held up at its limit, the later one on a tie.
  _Chokepoint? _chokepoint(
    Map<PipelineStage, List<PipelineCard>> cardsByStage,
    int workingSessions,
  ) {
    final int waiting = cardsByStage[PipelineStage.waiting]!.length;
    final int testing = cardsByStage[PipelineStage.testing]!.length;
    final int onTrain = _countOn(MergeTrain.running, cardsByStage);
    final int nextTrain = _countOn(MergeTrain.next, cardsByStage);
    final int queued = _deploys.where((deploy) => !deploy.isOngoing).length;
    final bool areSessionsFull = workingSessions >= report.feedbackSessionLimit;
    final List<_Chokepoint> heldUp = [
      if (waiting > 0 && (areSessionsFull || report.holdReason != null))
        _Chokepoint(
          stage: PipelineStage.waiting,
          heldUpCount: waiting,
          reason: report.holdReason == null
              ? 'every session is busy, and $waiting ${_are(waiting)} queued'
              : 'the factory is starting nothing new',
          figure: report.holdReason == null ? 'sessions full' : 'held',
        ),
      if (testing > 0 &&
          (_waitingTestRunCount > 0 ||
              _takenTestSlotCount >= report.testSlotCount))
        _Chokepoint(
          stage: PipelineStage.testing,
          heldUpCount: testing,
          reason: 'every test slot is taken',
          figure: 'every slot taken',
        ),
      if (nextTrain > 0 || _isTrainSlow)
        _Chokepoint(
          stage: PipelineStage.merging,
          heldUpCount: _isTrainSlow ? onTrain + nextTrain : nextTrain,
          reason: _isTrainSlow
              ? 'the train is taking longer than usual, with $onTrain on it'
              : '${report.trainStartedAt == null ? '' : 'one train runs at a time, and '}'
                    '$nextTrain ${nextTrain == 1 ? 'change waits' : 'changes wait'} '
                    'for the next one',
          figure: _isTrainSlow ? 'train is slow' : '$nextTrain waiting',
        ),
      if (queued > 0)
        _Chokepoint(
          stage: PipelineStage.deploying,
          heldUpCount: queued,
          reason:
              'one deploy runs at a time, and $queued ${_are(queued)} queued',
          figure: '$queued queued',
        ),
    ];
    if (heldUp.isEmpty) return null;
    return heldUp.reduce(
      (worst, next) => next.heldUpCount >= worst.heldUpCount ? next : worst,
    );
  }

  static String _are(int count) => count == 1 ? 'is' : 'are';

  String _headline(List<PipelineLane> lanes) {
    if (lanes.isEmpty) return 'Nothing is in flight';
    final int yours = lanes
        .expand((lane) => lane.cards)
        .where((card) => card.needsUser)
        .length;
    final Iterable<DateTime> estimates = lanes
        .map((lane) => lane.installedBy)
        .nonNulls;
    if (estimates.isEmpty) {
      return yours == 0
          ? 'Work is in flight, with no estimate yet'
          : '$yours ${yours == 1 ? 'change waits' : 'changes wait'} for you';
    }
    final DateTime last = estimates.reduce(_later);
    final String by = '~${FactoryPipeline.clock(last)}';
    if (yours > 0) return 'All but what needs you installs by $by';
    if (lanes.any((lane) => lane.cards.any((card) => card.isUntimed))) {
      return 'What can be timed installs by $by';
    }
    return 'Everything in flight installs by $by';
  }

  String _lineSummary(List<PipelineLane> lanes, PipelineStage? chokepoint) {
    if (lanes.isEmpty) return '';
    final Iterable<PipelineCard> cards = lanes.expand((lane) => lane.cards);
    final int yours = cards.where((card) => card.needsUser).length;
    final Iterable<DateTime> estimates = lanes
        .map((lane) => lane.installedBy)
        .nonNulls;
    final bool isEverythingElseMoving =
        chokepoint != null &&
        cards.any((card) => card.stage != chokepoint) &&
        report.holdReason == null &&
        !report.isPaused;
    return [
      if (isEverythingElseMoving) 'Everything else moves.',
      if (estimates.isEmpty)
        yours == 0
            ? 'No estimate yet.'
            : '$yours ${yours == 1 ? 'change waits' : 'changes wait'} for you.'
      else
        '${yours > 0
            ? 'All but yours'
            : cards.any((card) => card.isUntimed)
            ? 'All that can be timed'
            : 'All'} in by ~${FactoryPipeline.clock(estimates.reduce(_later))}.',
    ].join(' ');
  }

  List<InstalledToday> _installedToday() {
    final DateTime today = now.toLocal();
    bool isToday(DateTime time) {
      final DateTime local = time.toLocal();
      return local.year == today.year &&
          local.month == today.month &&
          local.day == today.day;
    }

    final Map<String, List<DateTime>> resolvedByApp = {};
    for (final item in feedback) {
      final DateTime? resolvedAt = item.resolvedAt;
      if (item.status != FeedbackStatus.resolved || resolvedAt == null) {
        continue;
      }
      if (isToday(resolvedAt)) {
        resolvedByApp.putIfAbsent(item.app, () => []).add(resolvedAt);
      }
    }
    return [
      for (final MapEntry(key: app, value: times) in resolvedByApp.entries)
        InstalledToday(
          app: app,
          iconPngBytes: _iconOf(app),
          changeCount: times.length,
          lastAt: times.reduce(_later),
        ),
    ]..sort((left, right) => right.lastAt.compareTo(left.lastAt));
  }
}
