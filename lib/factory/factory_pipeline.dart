import 'dart:math';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as path;

import '../finishing/shipped_change.dart';
import '../agents/agent_progress.dart';
import '../agents/agent_work.dart';
import '../deploy/deploy_duration_estimate.dart';
import '../deploy/deploy_job.dart';
import '../deploy/deploy_platform.dart';
import '../deploy/deploy_queue.dart';
import '../deploy/deploy_run_record.dart';
import '../feedback/feedback_status.dart';
import '../feedback/received_feedback.dart';
import '../feedback/session_progress.dart';
import '../projects/workbench_project.dart';
import 'bay_hold.dart';
import 'change_forecast.dart';
import 'factory_report.dart';
import 'feedback_stages.dart';
import 'release_train.dart';
import 'factory_timeline.dart';
import '../feedback/design_first_step.dart';
import 'factory_timeline_record.dart';

/// Where a change is between being asked for and being installed, in order.
enum PipelineStage({final String? _title}) {
  waiting(),
  working(),

  /// A test run that holds no test slot yet.
  waitingToTest(title: 'Waiting to test'),
  testing(),
  merging(),
  deploying();

  String get title => _title ?? nameAsCapitalizedWords;

  /// Past its session: shipped, and the factory is finishing it.
  bool get isWithFactory => this == merging || this == deploying;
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

  /// The item behind each of the [titles], in their order, whose page a press
  /// on it opens. Empty where no feedback is behind the card: your own session,
  /// or a deploy you asked for.
  final List<String> feedbackIds = const [],

  /// When the leading item was sent.
  final DateTime? sentAt,

  /// The plan its session wrote; empty where it wrote none.
  final List<PlanStep> plan = const [],

  /// The lines its items change, by the diff kept of them so far.
  final int linesAdded = 0,
  final int linesRemoved = 0,

  /// How far through its usual time the running train or the ongoing deploy is,
  /// from 0 to 1; null where neither carries it or no usual time is known.
  final double? elapsedShare,

  /// Its [titles] are of items worked as one, the first leading.
  final bool isJointWork = false,
  required final String detail,

  /// [detail] in the few words the one-line pipeline has room for; empty when
  /// there is nothing to add to the stage itself.
  required final String brief,

  /// Null where no session is at work on it.
  final ClaudeAction? claudeAction,

  /// Which session bay it holds, counted from 1; null where it holds none.
  final int? bay,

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

  /// Where it is in its stage's queue: under [PipelineStage.waiting] its turn
  /// for a session, under [PipelineStage.deploying] where its first deploy is in
  /// the deploy queue, the ongoing one first. -1 while it is in neither.
  final int queuePosition = -1,

  /// Set on the cards of [PipelineStage.merging] alone.
  final MergeTrain? mergeTrain,
});

/// The factory as a pipeline: every change in flight by stage, where changes
/// are stopped, and estimates from what past work took.
class const FactoryPipeline({
  /// By app, but for what waits for a session and for deploys, which are in the
  /// order their queue takes them.
  required final List<PipelineCard> cards,

  /// In pipeline order; empty while every change can move on.
  required final List<PipelineHoldup> holdups,
  required final String headline,

  /// What each session bay and the release train did over the past day.
  required final FactoryTimeline timeline,

  /// Session bays in use: one [PipelineCard] stands for each.
  required final int bayCount,

  /// The bays kept from new work while the factory ships.
  required final List<BayHold> bayHolds,

  /// How long the running release train has been going; null while none runs.
  required final Duration? runningTrainLength,
  required final Duration? usualTrainLength,
  required final ReleaseTrain releaseTrain,

  /// The time this was read at.
  required final DateTime readAt,
}) {
  /// The stage of the card [feedbackId] is on; null when it is on none, as
  /// once resolved.
  PipelineStage? stageOf(String feedbackId) => cards
      .where((card) => card.feedbackIds.contains(feedbackId))
      .firstOrNull
      ?.stage;

  factory from({
    required List<ReceivedFeedback> feedback,
    required FactoryReport report,
    required DeployQueue queue,
    required List<DeployRunRecord> history,
    required List<AgentWork> agents,
    required List<WorkbenchProject> projects,
    required DateTime now,
    FactoryTimelineRecord timelineRecord = FactoryTimelineRecord.empty,
  }) => _PipelineReading(
    feedback: feedback,
    report: report,
    queue: queue,
    history: history,
    agents: agents,
    projects: projects,
    timelineRecord: timelineRecord,
    now: now,
  ).read();

  /// The cards in [stage]. What waits for the user is in none: see [yourCards].
  Iterable<PipelineCard> cardsAt(PipelineStage stage) =>
      cards.where((card) => card.stage == stage && !card.needsUser);

  Iterable<PipelineCard> get yourCards => cards.where((card) => card.needsUser);

  /// The changes aboard the running release train, or waiting for the next.
  List<String> titlesOn(MergeTrain train) => [
    for (final card in cards)
      if (card.mergeTrain == train) ...card.titles,
  ];

  TrainBoard get trainBoard => TrainBoard(
    releaseTrain: releaseTrain,
    aboardTitles: titlesOn(.running),
    waitingTitles: titlesOn(.next),
    readAt: readAt,
  );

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
  required final FactoryTimelineRecord timelineRecord,
  required final DateTime now,
}) {
  /// Resolved items a usual time is the median of.
  static const _itemsSampled = 20;

  /// Longer than this from a session's start says more about waiting for the
  /// user than about the factory.
  static const _longestSampled = Duration(hours: 4);

  late final List<_QueuedDeploy> _deploys = _timedDeploys();

  late final FeedbackStages _stages = FeedbackStages(
    feedback: feedback,
    testRuns: report.testRuns,
  );

  FactoryPipeline read() {
    final List<ReceivedFeedback> inFlight = [
      for (final item in feedback)
        if (item.status != FeedbackStatus.resolved &&
            _stages.leadOf(item) == null)
          item,
    ];
    final List<ReceivedFeedback> landed = inFlight
        .where((item) => item.isLandedByFactory)
        .toList();
    final List<PipelineCard> itemCards = [
      for (final (index, items) in _bays.indexed)
        _sessionCard(items, bay: index + 1),
      for (final item in inFlight)
        if (!item.isLandedByFactory && !item.holdsBay) _place(item),
    ];
    final Set<String> apps = {
      for (final card in itemCards) card.app,
      for (final item in landed) item.app,
      for (final deploy in _deploys) _appOf(deploy.job.projectId),
      for (final agent in _ownSessions) ..._appsOf(agent),
    };
    final List<PipelineCard> cards = [
      for (final app in apps.toList()..sort())
        ..._cardsOf(app, itemCards, landed),
    ];
    final Map<PipelineStage, List<PipelineCard>> cardsByStage = {
      for (final stage in PipelineStage.values)
        stage: [...cards.where((card) => card.stage == stage)],
    };
    // In turn, and what has none after it.
    mergeSort(
      cardsByStage[PipelineStage.waiting]!,
      compare: (left, right) =>
          (left.queuePosition < 0 ? 1 : 0) != (right.queuePosition < 0 ? 1 : 0)
          ? (left.queuePosition < 0 ? 1 : -1)
          : left.queuePosition.compareTo(right.queuePosition),
    );
    cardsByStage[PipelineStage.deploying]!.sort(
      (left, right) => left.queuePosition.compareTo(right.queuePosition),
    );
    for (final stage in [
      PipelineStage.working,
      PipelineStage.waitingToTest,
      PipelineStage.testing,
    ]) {
      // By bay, and your own sessions after them.
      cardsByStage[stage]!.sort(
        (left, right) => (left.bay ?? _bays.length + 1).compareTo(
          right.bay ?? _bays.length + 1,
        ),
      );
    }
    return FactoryPipeline(
      cards: [
        for (final stage in PipelineStage.values) ...cardsByStage[stage]!,
      ],
      holdups: _holdups(cardsByStage),
      headline: _headline(cards),
      timeline: FactoryTimeline.from(
        record: timelineRecord,
        feedback: feedback,
        expectedBy: {
          for (final (index, items) in _bays.indexed)
            for (final item in items) item.id: ?itemCards[index].resolvedBy,
        },
        titleOf: _titleOf,
        iconOf: _iconOf,
        deploys: _timelineDeploys(),
        now: now,
      ),
      bayCount: _bays.length,
      bayHolds: _bayHolds,
      runningTrainLength: _trainLength,
      usualTrainLength: _usualShownTrain,
      releaseTrain: report.releaseTrain,
      readAt: now,
    );
  }

  /// The changes of each session that holds a bay, the longest at work first.
  late final List<List<ReceivedFeedback>> _bays = () {
    final Map<String, List<ReceivedFeedback>> bySession = {};
    final List<ReceivedFeedback> oldestFirst =
        feedback.where((item) => item.holdsBay).toList()..sort(
          (left, right) => (left.startedAt ?? left.sentAt).compareTo(
            right.startedAt ?? right.sentAt,
          ),
        );
    for (final item in oldestFirst) {
      bySession.putIfAbsent(item.baySession!, () => []).add(item);
    }
    return bySession.values.toList();
  }();

  late final List<BayHold> _bayHolds = BayHold.whileShipping(
    isTrainRunning: report.releaseTrain.startedAt != null,
    deployQueue: queue,
  );

  /// When [hold] should end, as far as that can be said.
  DateTime _openAgainBy(BayHold hold) => switch (hold.cause) {
    BayHoldCause.releaseTrain => _later(
      report.releaseTrain.startedAt!.add(_usualRunningTrain ?? Duration.zero),
      now,
    ),
    BayHoldCause.deployQueue => _deploys.fold(
      now,
      (latest, deploy) => _later(latest, deploy.doneBy ?? now),
    ),
  };

  /// Why no session starts on anything waiting; null while one can.
  late final String? _reasonNoSessionStarts = report.isPaused
      ? 'intake is closed'
      : report.holdReason != null
      ? 'disk is nearly full'
      : _bays.length >= report.feedbackSessionLimit
      ? '${_bays.length} of ${report.feedbackSessionLimit} bays busy'
      : _bays.length >= report.feedbackSessionLimit - _bayHolds.length
      ? 'the free bay is ${_bayHolds.first.caption}'
      : null;

  /// When each item in line should be resolved: the bays are filled in queue
  /// order, each busy one freeing when its session has had a usual time to ship.
  /// Never sooner than one ahead of it. Empty while no session starts, however
  /// many bays are free.
  late final Map<String, DateTime> _queuedResolvedBy = () {
    final Duration? usualSession = _usualSession;
    if (report.isPaused || report.holdReason != null || usualSession == null) {
      return const <String, DateTime>{};
    }
    final List<DateTime> baysFreeAt = [
      for (final items in _bays)
        _later((items.first.startedAt ?? now).add(usualSession), now),
      for (var free = _bays.length; free < report.feedbackSessionLimit; free++)
        now,
    ]..sort();
    // With more sessions at work than bays, the first to end open none.
    baysFreeAt.removeRange(0, baysFreeAt.length - report.feedbackSessionLimit);
    // What the factory ships keeps the first of them to free up.
    for (final (index, hold) in _bayHolds.indexed) {
      baysFreeAt[index] = _later(baysFreeAt[index], _openAgainBy(hold));
    }
    baysFreeAt.sort();
    final List<ReceivedFeedback> inLine =
        [
          for (final item in feedback)
            if (item.status == FeedbackStatus.waiting &&
                item.queuePosition != null &&
                _stages.leadOf(item) == null)
              item,
        ]..sort(
          (left, right) => left.queuePosition!.compareTo(right.queuePosition!),
        );
    final Map<String, DateTime> resolvedBy = {};
    DateTime latest = now;
    for (final item in inLine) {
      final DateTime shippedBy = baysFreeAt.first.add(usualSession);
      baysFreeAt
        ..[0] = shippedBy
        ..sort();
      latest = _later(
        latest,
        _installedAfter(item, mergedBy: shippedBy.add(_trainFor(item))),
      );
      resolvedBy[item.id] = latest;
    }
    return resolvedBy;
  }();

  static String _appOf(String projectId) => projectId.split('/').first;

  /// Past deploys and then those under way, which say more of a job both
  /// have.
  List<TimelineDeploy> _timelineDeploys() => [
    for (final run in history)
      TimelineDeploy(
        jobId: run.runId,
        app: _appOf(run.projectId),
        iconPngBytes: _iconOf(_appOf(run.projectId)),
        platform: run.platform,
        status: run.status,
        startedAt: run.startedAt,
        until: run.finishedAt ?? now,
      ),
    for (final job in queue.active ?? const <DeployJob>[])
      if (job.startedAt case final startedAt?)
        TimelineDeploy(
          jobId: job.jobId,
          app: _appOf(job.projectId),
          iconPngBytes: _iconOf(_appOf(job.projectId)),
          platform: job.platform,
          status: job.status,
          startedAt: startedAt,
          until: job.finishedAt ?? now,
        ),
  ];

  static String _titleOf(ReceivedFeedback item) {
    final String words = item.summary ?? item.message;
    return words.isEmpty ? 'A screenshot' : words.split('\n').first;
  }

  /// [item], then the unresolved items worked as one under it.
  List<ReceivedFeedback> _workedAsOne(ReceivedFeedback item) => [
    item,
    for (final other in feedback)
      if (other.status != FeedbackStatus.resolved &&
          other.joint?.withId == item.id)
        other,
  ];

  static int _linesAdded(Iterable<ReceivedFeedback> items) =>
      items.fold(0, (total, item) => total + (item.changeCounts?.added ?? 0));

  static int _linesRemoved(Iterable<ReceivedFeedback> items) =>
      items.fold(0, (total, item) => total + (item.changeCounts?.removed ?? 0));

  double? _shareElapsed(DateTime? startedAt, Duration? usual) =>
      startedAt == null || usual == null || usual == Duration.zero
      ? null
      : min(1, now.difference(startedAt).inSeconds / usual.inSeconds);

  TrainRider? _riderOf(ReceivedFeedback item) => report.releaseTrain.riders
      .where(
        (rider) => rider.feedbackIds.any((start) => item.id.startsWith(start)),
      )
      .firstOrNull;

  PipelineCard _place(ReceivedFeedback item) {
    final List<ReceivedFeedback> asOne = _workedAsOne(item);
    final List<String> titles = asOne.map(_titleOf).toList();
    final List<String> feedbackIds = [for (final other in asOne) other.id];
    final bool isJointWork = asOne.length > 1;
    final PipelineStage? stage = _stages.stageOf(item);
    if (stage == PipelineStage.merging) return _mergingCard(item);
    // Started by hand, so it holds no bay.
    if (stage != PipelineStage.waiting) {
      return _sessionCard([item], bay: null);
    }
    if (!item.status.needsUser) {
      final DateTime? resolvedBy = _queuedResolvedBy[item.id];
      return PipelineCard(
        app: item.app,
        iconPngBytes: _iconOf(item.app),
        resolvedBy: resolvedBy,
        isUntimed: resolvedBy == null,
        queuePosition: item.queuePosition ?? -1,
        stage: PipelineStage.waiting,
        titles: titles,
        feedbackIds: feedbackIds,
        sentAt: item.sentAt,
        linesAdded: _linesAdded(asOne),
        linesRemoved: _linesRemoved(asOne),
        isJointWork: isJointWork,
        isStopped:
            _reasonNoSessionStarts != null ||
            item.status == FeedbackStatus.blocked,
        detail: item.status == FeedbackStatus.blocked
            ? 'behind another item'
            : report.holdReason != null
            ? 'factory is holding'
            : 'for a free bay',
        brief: item.status == FeedbackStatus.blocked
            ? 'behind another'
            : report.holdReason != null
            ? 'held'
            : resolvedBy == null
            ? 'queued'
            : '~${FactoryPipeline.clock(resolvedBy)}',
      );
    }
    return PipelineCard(
      app: item.app,
      iconPngBytes: _iconOf(item.app),
      // Answered, it goes to the head of this stage.
      stage: PipelineStage.waiting,
      titles: titles,
      feedbackIds: feedbackIds,
      sentAt: item.sentAt,
      linesAdded: _linesAdded(asOne),
      linesRemoved: _linesRemoved(asOne),
      isJointWork: isJointWork,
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

  PipelineCard _sessionCard(List<ReceivedFeedback> items, {required int? bay}) {
    final ReceivedFeedback item = items.first;
    final DateTime? startedAt = item.startedAt;
    final Duration? usual = _usualItem(before: startedAt ?? now);
    // A design-first item's time since it started is mostly yours.
    final DateTime? firstEstimate =
        usual == null || startedAt == null || item.designFirstStep != null
        ? null
        : startedAt.add(usual);
    // Its first design or its build still has to be approved, which no past
    // time says anything about.
    final bool stopsForReview =
        item.designFirstStep == DesignFirstStep.design ||
        item.designFirstStep == DesignFirstStep.build;
    final DateTime? resolvedBy =
        stopsForReview ||
            (firstEstimate == null &&
                item.designFirstStep != DesignFirstStep.ship)
        ? null
        : _workResolvedBy(item, firstEstimate: firstEstimate);
    final PipelineStage stage = _stages.stageOf(item)!;
    final bool isSlow = firstEstimate != null && now.isAfter(firstEstimate);
    final List<ReceivedFeedback> ofSession = items
        .expand(_workedAsOne)
        .toList();
    // The one it said something about last.
    final FeedbackProgress? progress =
        (items.map((other) => other.progress).nonNulls.toList()..sort(
              (left, right) => right.updatedAt.compareTo(left.updatedAt),
            ))
            .firstOrNull;
    return PipelineCard(
      app: item.app,
      iconPngBytes: _iconOf(item.app),
      resolvedBy: resolvedBy,
      wasDueBy: _slippedFrom(firstEstimate, resolvedBy),
      stage: stage,
      titles: ofSession.map(_titleOf).toList(),
      feedbackIds: [for (final shared in ofSession) shared.id],
      sentAt: item.sentAt,
      plan: progress?.plan ?? const [],
      linesAdded: _linesAdded(ofSession),
      linesRemoved: _linesRemoved(ofSession),
      isJointWork: items.any((shared) => _workedAsOne(shared).length > 1),
      bay: bay,
      detail: isSlow ? _runningLong : '',
      brief: stage == PipelineStage.waitingToTest
          ? stage.title
          : isSlow
          ? _runningLong
          : bay != null
          ? 'bay $bay'
          : stage == PipelineStage.testing
          ? stage.title
          : 'your session',
      claudeAction: progress == null ? null : _sessionAction(progress),
      isSlow: isSlow,
      isStopped: stage == PipelineStage.waitingToTest,
      isUntimed: resolvedBy == null,
    );
  }

  /// Until the copy holds a change, what items usually took. From then on, what
  /// is left of a usual session and what the factory will do with that change.
  DateTime _workResolvedBy(
    ReceivedFeedback item, {
    required DateTime? firstEstimate,
  }) {
    final Duration? usualSession = _usualSession;
    final DateTime? startedAt = item.startedAt;
    if (_forecastOf(item) != null && usualSession != null) {
      // Designed and approved, only the shipping is left.
      final DateTime shippedBy =
          item.designFirstStep != null || startedAt == null
          ? now
          : _later(startedAt.add(usualSession), now);
      return _installedAfter(item, mergedBy: shippedBy.add(_trainFor(item)));
    }
    final DateTime shippedNow = now.add(
      (report.releaseTrain.usual ?? Duration.zero) +
          (_usualDeployOf(item.app) ?? Duration.zero),
    );
    return _later(firstEstimate ?? shippedNow, shippedNow);
  }

  ChangeForecast? _forecastOf(ReceivedFeedback item) => report.changeForecasts
      .where((forecast) => forecast.feedbackIds.any(item.id.startsWith))
      .firstOrNull;

  /// The train that would carry [item] alone.
  Duration _trainFor(ReceivedFeedback item) =>
      _forecastOf(item)?.train ?? _usualNextTrain ?? Duration.zero;

  /// When [item] should be installed, once on main at [mergedBy]. With nothing
  /// known of its change: after every deploy of its app. Otherwise after the
  /// server's steps and then, in turn behind the deploy queue, the builds its
  /// change calls for; an unchanged app is skipped in no time.
  DateTime _installedAfter(
    ReceivedFeedback item, {
    required DateTime mergedBy,
  }) {
    final ChangeForecast? forecast = _forecastOf(item);
    if (forecast == null) {
      return mergedBy.add(_usualDeployOf(item.app) ?? Duration.zero);
    }
    final DateTime onServer = mergedBy.add(forecast.server);
    if (forecast.deploys.isEmpty) return onServer;
    var installedBy = _deploys
        .map((deploy) => deploy.doneBy)
        .nonNulls
        .fold(onServer, _later);
    for (final deploy in forecast.deploys) {
      final bool isQueued = _deploys.any(
        (queued) =>
            queued.job.projectId == deploy.projectId &&
            queued.job.platform == deploy.platform,
      );
      final bool isSkipped = switch (deploy.build) {
        ForecastBuild.ofChange => false,
        ForecastBuild.ofEarlierChange => isQueued,
        ForecastBuild.skipped => true,
      };
      if (isSkipped) continue;
      installedBy = installedBy.add(
        _usualDeploy(deploy.projectId, deploy.platform) ?? Duration.zero,
      );
    }
    return installedBy;
  }

  static DateTime? _slippedFrom(DateTime? firstEstimate, DateTime? estimate) =>
      firstEstimate != null &&
          estimate != null &&
          estimate.difference(firstEstimate) >= const Duration(minutes: 1)
      ? firstEstimate
      : null;

  /// How long the running train has been going; null while none runs.
  Duration? get _trainLength => report.releaseTrain.startedAt == null
      ? null
      : now.difference(report.releaseTrain.startedAt!);

  bool get _isTrainSlow =>
      _trainLength != null &&
      _usualRunningTrain != null &&
      _trainLength! > _usualRunningTrain!;

  /// By what the train checks, or by any train when that is not known.
  Duration? get _usualRunningTrain =>
      report.releaseTrain.usualRunning ?? report.releaseTrain.usual;

  Duration? get _usualNextTrain =>
      report.releaseTrain.usualNext ?? report.releaseTrain.usual;

  /// The usual time on screen: of the running train, else of the one waiting to
  /// leave, else of any.
  Duration? get _usualShownTrain => report.releaseTrain.startedAt != null
      ? _usualRunningTrain
      : report.releaseTrain.riders.isNotEmpty
      ? _usualNextTrain
      : report.releaseTrain.usual;

  /// A shipped change that no train has put on main yet.
  PipelineCard _mergingCard(ReceivedFeedback item) {
    final TrainRider? rider = _riderOf(item);
    final bool isOnTrain = rider?.isOnTrain ?? false;
    final MergeTrain train = isOnTrain ? MergeTrain.running : MergeTrain.next;
    final DateTime merged = rider != null
        ? _mergedBy(rider)
        : now.add(_trainFor(item));
    final List<ReceivedFeedback> asOne = _workedAsOne(item);
    return PipelineCard(
      app: item.app,
      iconPngBytes: _iconOf(item.app),
      resolvedBy: _installedAfter(item, mergedBy: merged),
      stage: PipelineStage.merging,
      mergeTrain: train,
      titles: asOne.map(_titleOf).toList(),
      feedbackIds: [for (final other in asOne) other.id],
      sentAt: item.sentAt,
      linesAdded: _linesAdded(asOne),
      linesRemoved: _linesRemoved(asOne),
      elapsedShare: isOnTrain
          ? _shareElapsed(report.releaseTrain.startedAt, _usualRunningTrain)
          : null,
      isJointWork: asOne.length > 1,
      // The floor heads each train, with how long the running one has been.
      detail: [
        if (!isOnTrain && rider != null)
          'waiting ${FactoryPipeline.lengthCaption(now.difference(rider.queuedAt))}',
        'resolution written ✓',
        if (!isOnTrain) 'if a check fails, takes a bay again',
      ].join('\n'),
      // The one-line pipeline heads each train instead.
      brief: '',
      // With no train under way, the next one leaves at once.
      isStopped: !isOnTrain && report.releaseTrain.startedAt != null,
      isSlow: isOnTrain && _isTrainSlow,
    );
  }

  /// When the train that takes [rider] should land: the running one, or the one
  /// that leaves after it.
  DateTime _mergedBy(TrainRider rider) {
    final DateTime? startedAt = report.releaseTrain.startedAt;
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
      _actionSince(progress.step, progress.stepStartedAt ?? progress.updatedAt);

  static DateTime _later(DateTime first, DateTime second) =>
      first.isAfter(second) ? first : second;

  /// From a session's start to the item resolved, installs included, as items
  /// resolved before [before] took.
  Duration? _usualItem({required DateTime before}) =>
      _usualFromStart(before: before, until: (item) => item.resolvedAt);

  /// From a session's start to its item shipped, which is how long it holds a
  /// bay.
  late final Duration? _usualSession = _usualFromStart(
    before: now,
    until: (item) => item.shippedAt,
  );

  /// The median from a session's start to [until], of the items last resolved
  /// before [before]. Items you asked to review are left out: their time is
  /// mostly yours.
  Duration? _usualFromStart({
    required DateTime before,
    required DateTime? Function(ReceivedFeedback item) until,
  }) {
    final List<ReceivedFeedback> resolved = [
      for (final item in feedback)
        if (item.status == FeedbackStatus.resolved &&
            item.designFirstStep == null &&
            item.startedAt != null &&
            item.resolvedAt != null &&
            item.resolvedAt!.isBefore(before) &&
            until(item) != null &&
            until(item)!.difference(item.startedAt!) < _longestSampled)
          item,
    ]..sort((left, right) => right.resolvedAt!.compareTo(left.resolvedAt!));
    return DurationSpread.from([
      for (final item in resolved.take(_itemsSampled))
        until(item)!.difference(item.startedAt!),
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
    final List<String> unqueuedLines = {
      for (final item in landed)
        for (final deploy in item.landed?.notQueued ?? const <UnqueuedDeploy>[])
          '${deploy.platform.deployTargetLabel} · not queued',
    }.toList();
    final List<String> briefJobLines = [
      for (final deploy in deploys)
        '${deploy.job.platform.deployTargetLabel}, '
            '${deploy.isOngoing && deploy.doneBy != null ? left(deploy) : state(deploy)}',
    ];
    final List<ReceivedFeedback> travelling = landed
        .expand(_workedAsOne)
        .toList();
    final _QueuedDeploy? ongoing = deploys
        .where((deploy) => deploy.isOngoing)
        .firstOrNull;
    return PipelineCard(
      app: app,
      iconPngBytes: _iconOf(app),
      resolvedBy: _deployDoneBy(app),
      stage: PipelineStage.deploying,
      isStopped:
          (deploys.isNotEmpty || unqueuedLines.isNotEmpty) &&
          deploys.every(
            (deploy) =>
                !deploy.isOngoing &&
                (deploy.job.hold != null ||
                    _deploys.any((other) => other.isOngoing)),
          ),
      titles: landed.isEmpty
          ? ['Deploy $app']
          : travelling.map(_titleOf).toList(),
      feedbackIds: [for (final item in travelling) item.id],
      sentAt: travelling.firstOrNull?.sentAt,
      linesAdded: _linesAdded(travelling),
      linesRemoved: _linesRemoved(travelling),
      elapsedShare: ongoing == null
          ? null
          : _shareElapsed(
              ongoing.job.startedAt,
              _usualDeploy(ongoing.job.projectId, ongoing.job.platform),
            ),
      queuePosition: deploys.isEmpty ? -1 : _deploys.indexOf(deploys.first),
      detail: [
        if (landed.isNotEmpty) '✓ landed',
        ...jobLines,
        ...unqueuedLines,
        if (landed.isNotEmpty) 'then: refresh, resolve',
      ].join('\n'),
      brief: briefJobLines.isNotEmpty
          ? briefJobLines.join('\n')
          : unqueuedLines.isEmpty
          ? 'finishing'
          : 'install held',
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
      if (_appsOf(agent).contains(app)) _ownSessionCard(agent, app),
    ?_deployCard(app, landed.where((item) => item.app == app).toList(), [
      for (final deploy in _deploys)
        if (_appOf(deploy.job.projectId) == app) deploy,
    ]),
  ];

  PipelineCard _ownSessionCard(AgentWork agent, String app) {
    final PipelineStage stage = _stages.stageOfOwnSession(agent.sessionId);
    final bool needsUser = agent.state == AgentState.waitingForAnswer;
    return PipelineCard(
      app: app,
      iconPngBytes: _iconOf(app),
      stage: stage,
      titles: [agent.name],
      detail: needsUser ? 'your session: needs you' : 'your session',
      brief: needsUser
          ? 'needs you'
          : stage == PipelineStage.working
          ? 'your session'
          : stage.title,
      isStopped: stage == PipelineStage.waitingToTest,
      claudeAction: switch (agent.progress) {
        AgentProgress(:final lastStep?, :final lastStepAt?)
            when agent.state == AgentState.working =>
          _actionSince(lastStep, lastStepAt),
        _ => null,
      },
      needsUser: needsUser,
      isUntimed: true,
    );
  }

  Uint8List? _iconOf(String app) => projects
      .where(
        (project) =>
            _appOf(project.projectId) == app && project.iconPngBytes != null,
      )
      .firstOrNull
      ?.iconPngBytes;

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

  String _reasonStoppedAt(PipelineStage stage) => switch (stage) {
    PipelineStage.waiting =>
      _reasonNoSessionStarts ??
          (feedback.any((item) => item.block?.isAwaitingReview ?? false)
              ? 'behind a build you have to review'
              : 'behind another item'),
    PipelineStage.waitingToTest =>
      report.takenTestSlotCount >= report.testSlotCount
          ? '${report.testSlotCount} of ${report.testSlotCount} test slots taken'
          : 'the release train is testing',
    PipelineStage.merging => 'one train at a time',
    PipelineStage.deploying =>
      queue.waiting.every((job) => job.hold != null)
          ? 'held for another session'
          : 'one deploy at a time',
    PipelineStage.working || PipelineStage.testing => throw StateError(
      'No change stops in ${stage.title}',
    ),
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
    if (yours > 0) {
      return 'Resolved by $by · $yours ${yours == 1 ? 'waits' : 'wait'} for you';
    }
    if (cards.any((card) => card.isUntimed)) {
      return 'What can be timed resolved by $by';
    }
    return 'Every change resolved by $by';
  }
}
