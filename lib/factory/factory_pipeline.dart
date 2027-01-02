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
import '../session_bays/answer_wait.dart';
import '../session_bays/bay_hold.dart';
import '../session_bays/bay_holder.dart';
import '../session_bays/session_bays.dart';
import 'change_forecast.dart';
import 'factory_report.dart';
import 'factory_step.dart';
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
enum MergeTrain() {
  running,
  next,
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

  /// The step they stand at, or the stage where they are at none.
  required final String title,
  required final int count,

  /// The limit that stops them, such as `2 of 2 test slots taken`.
  required final String reason,
}) {
  String get caption => '$count stopped · $reason';
}

/// One change, or one app's deploy, as it stands in a [stage] and at a [step].
class const PipelineCard({
  required final PipelineStage stage,

  /// Null off the station line: waiting for a session, or your own session.
  final FactoryStep? step,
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

  /// Its [titles] are of items worked as one, the first leading.
  final bool isJointWork = false,
  required final String detail,

  /// What a row off the station line says at its end; empty on the line.
  final String brief = '',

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

  /// Empty when no record of it was given.
  required final FactoryTimeline timeline,

  /// Session bays in use: one [PipelineCard] stands for each.
  required final int bayCount,

  /// The bays kept from new work while the factory ships.
  required final List<BayHold> bayHolds,

  /// Deploys running or waiting in the deploy queue.
  required final int deployCount,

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

  /// [clock], with the day before it unless that is the day of [now].
  static String dayAndClock(DateTime time, {required DateTime now}) =>
      time.toLocal().startOfDay == now.toLocal().startOfDay
      ? clock(time)
      : '${DateFormat('EEE, MMM d').format(time.toLocal())}, ${clock(time)}';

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
      for (final (index, holder) in _bays.holders.indexed)
        _sessionCard(_itemsOf(holder), bay: index + 1),
      for (final items in _answerWaits) _answerWaitCard(items),
      for (final item in inFlight)
        // One with no stage is of a status this version does not know.
        if (!item.isLandedByFactory &&
            !item.holdsBay &&
            item.answerWait == null &&
            _stages.stageOf(item) != null)
          _place(item),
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
        (left, right) => (left.bay ?? _bays.inUse + 1).compareTo(
          right.bay ?? _bays.inUse + 1,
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
          for (final (index, holder) in _bays.holders.indexed)
            for (final itemId in holder.itemIds)
              itemId: ?itemCards[index].resolvedBy,
        },
        titleOf: _titleOf,
        appOf: _appOf,
        iconOf: _iconOf,
        now: now,
      ),
      bayCount: _bays.inUse,
      bayHolds: _bays.holds,
      deployCount: _deploys.length,
      runningTrainLength: _trainLength,
      usualTrainLength: _usualShownTrain,
      releaseTrain: report.releaseTrain,
      readAt: now,
    );
  }

  late final SessionBays _bays = SessionBays(
    heldForItems: feedback.map((item) => item.bayHolder).nonNulls,
    holds: BayHold.whileShipping(
      isTrainRunning: report.releaseTrain.startedAt != null,
      deployingProjectName: queue.deployingProjectName,
    ),
    limit: report.feedbackSessionLimit,
  );

  List<ReceivedFeedback> _itemsOf(BayHolder holder) => [
    for (final item in feedback)
      if (holder.itemIds.contains(item.id)) item,
  ]..sort(_byStart);

  static int _byStart(ReceivedFeedback left, ReceivedFeedback right) =>
      (left.startedAt ?? left.sentAt).compareTo(
        right.startedAt ?? right.sentAt,
      );

  /// The items of each session that waits for an answer of yours, or for a bay
  /// now that it has one, the item in line for the bay first.
  late final List<List<ReceivedFeedback>> _answerWaits = [
    for (final items
        in feedback
            .where((item) => item.answerWait != null)
            .groupListsBy((item) => item.workedInSession ?? item.id)
            .values)
      items..sort(
        (left, right) => (left.queuePosition == null ? 1 : 0).compareTo(
          right.queuePosition == null ? 1 : 0,
        ),
      ),
  ];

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
      : _bays.reasonNoneIsOpen();

  /// When each item in line should be resolved: the bays are filled in queue
  /// order, each busy one freeing when its session has had a usual time to ship.
  /// Never sooner than one ahead of it. Empty while no session starts, however
  /// many bays are free.
  late final Map<String, DateTime> _queuedResolvedBy = () {
    final Duration? usualSession = _usualSession;
    if (report.isPaused || report.holdReason != null || usualSession == null) {
      return const <String, DateTime>{};
    }
    final List<DateTime> baysFreeAt = _bays.openFrom(
      now: now,
      doneBy: (holder) =>
          (_itemsOf(holder).first.startedAt ?? now).add(usualSession),
      shippedBy: _openAgainBy,
    );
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
      step: switch (item.designFirstStep) {
        DesignFirstStep.design || DesignFirstStep.pick => FactoryStep.design,
        // Built and tested: your answer is what stands before shipping it.
        DesignFirstStep.review => FactoryStep.test,
        DesignFirstStep.build ||
        DesignFirstStep.ship ||
        null => FactoryStep.implement,
      },
      titles: titles,
      feedbackIds: feedbackIds,
      sentAt: item.sentAt,
      isJointWork: isJointWork,
      detail: item.status == FeedbackStatus.stopped
          ? 'stopped: needs you'
          : item.designFirstStep == DesignFirstStep.pick
          ? 'your pick of 5 designs'
          : 'your answer on the build',
      needsUser: true,
    );
  }

  /// The card of a session that waits for your answer or, answered, for a bay.
  PipelineCard _answerWaitCard(List<ReceivedFeedback> items) {
    final ReceivedFeedback item = items.first;
    final List<ReceivedFeedback> ofSession = items
        .expand(_workedAsOne)
        .toList();
    final bool isAnswered = item.answerWait == AnswerWait.bay;
    final DateTime? resolvedBy = isAnswered ? _queuedResolvedBy[item.id] : null;
    return PipelineCard(
      app: item.app,
      iconPngBytes: _iconOf(item.app),
      resolvedBy: resolvedBy,
      isUntimed: isAnswered && resolvedBy == null,
      queuePosition: item.queuePosition ?? -1,
      stage: PipelineStage.waiting,
      step: isAnswered
          ? null
          : item.designFirstStep == DesignFirstStep.design
          ? FactoryStep.design
          : FactoryStep.implement,
      titles: ofSession.map(_titleOf).toList(),
      feedbackIds: [for (final shared in ofSession) shared.id],
      sentAt: item.sentAt,
      isJointWork: ofSession.length > items.length,
      isStopped: isAnswered && _reasonNoSessionStarts != null,
      detail: isAnswered ? 'answered, for a free bay' : 'your answer',
      brief: !isAnswered
          ? ''
          : resolvedBy == null
          ? 'answered'
          : 'answered · ~${FactoryPipeline.clock(resolvedBy)}',
      needsUser: !isAnswered,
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
    // No past time says how long designing takes, or building a pick.
    final bool isDesigningOrBuildingPick =
        item.designFirstStep == DesignFirstStep.design ||
        item.designFirstStep == DesignFirstStep.build;
    final DateTime? resolvedBy =
        isDesigningOrBuildingPick ||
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
      // Designing goes before any test run: drawing the designs takes some.
      step: item.designFirstStep == DesignFirstStep.design
          ? FactoryStep.design
          : switch (stage) {
              PipelineStage.waitingToTest => FactoryStep.waitToTest,
              PipelineStage.testing => FactoryStep.test,
              _ => FactoryStep.implement,
            },
      titles: ofSession.map(_titleOf).toList(),
      feedbackIds: [for (final shared in ofSession) shared.id],
      sentAt: item.sentAt,
      isJointWork: items.any((shared) => _workedAsOne(shared).length > 1),
      bay: bay,
      detail: [
        if (stage == PipelineStage.waitingToTest) _reasonNoTestSlot,
        if (isSlow) _runningLong,
      ].join(' · '),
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
    final DateTime merged = rider != null
        ? _mergedBy(rider)
        : now.add(_trainFor(item));
    final TrainProgress? checks = report.releaseTrain.progress;
    final FactoryStep step = !isOnTrain
        ? FactoryStep.waitForTrain
        : checks == null
        ? FactoryStep.boardTrain
        : checks.isLanding
        ? FactoryStep.landOnMain
        : FactoryStep.rideTrain;
    final List<ReceivedFeedback> asOne = _workedAsOne(item);
    return PipelineCard(
      app: item.app,
      iconPngBytes: _iconOf(item.app),
      resolvedBy: _installedAfter(item, mergedBy: merged),
      stage: PipelineStage.merging,
      step: step,
      mergeTrain: isOnTrain ? MergeTrain.running : MergeTrain.next,
      titles: asOne.map(_titleOf).toList(),
      feedbackIds: [for (final other in asOne) other.id],
      sentAt: item.sentAt,
      isJointWork: asOne.length > 1,
      detail: switch (step) {
        FactoryStep.boardTrain => 'being stacked on main',
        FactoryStep.rideTrain => _checkUnderWay(checks!),
        FactoryStep.landOnMain => 'checks passed',
        _ => [
          if (rider == null)
            'waiting'
          else
            'waiting ${FactoryPipeline.lengthCaption(now.difference(rider.queuedAt))}',
          if (report.releaseTrain.startedAt != null) 'for the train under way',
        ].join(' '),
      },
      // With no train under way, the next one leaves at once.
      isStopped: !isOnTrain && report.releaseTrain.startedAt != null,
      isSlow: isOnTrain && _isTrainSlow,
    );
  }

  /// Such as `app tests 12 of 40`: the check the train has the most left of.
  String _checkUnderWay(TrainProgress checks) {
    // A train that is not landing has a check that has not passed.
    final TrainStep check = checks.currentStep!;
    final String name = checks.nameOf(check).toLowerCase();
    return check.tests.length > 1
        ? '$name ${check.overCount} of ${check.tests.length}'
        : name;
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

  ClaudeAction _actionSince(String step, DateTime startedAt) {
    final Duration length = now.difference(startedAt);
    return ClaudeAction(
      step: step,
      duration: 'for ${FactoryPipeline.lengthCaption(length)}',
      isLikelyStuck: length > FeedbackProgress.longestUnremarkedStep,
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
    final List<ReceivedFeedback> travelling = landed
        .expand(_workedAsOne)
        .toList();
    final bool isInstalled = deploys.isEmpty && unqueuedLines.isEmpty;
    return PipelineCard(
      app: app,
      iconPngBytes: _iconOf(app),
      resolvedBy: _deployDoneBy(app),
      stage: PipelineStage.deploying,
      step: isInstalled ? FactoryStep.resolve : FactoryStep.deployAndInstall,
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
      queuePosition: deploys.isEmpty ? -1 : _deploys.indexOf(deploys.first),
      detail: isInstalled
          ? 'refreshing running apps'
          : [...jobLines, ...unqueuedLines].join('\n'),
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
          // Your own session is at no step, so one on the line names it.
          title:
              cards
                  .where((card) => card.isStopped)
                  .map((card) => card.step?.title)
                  .nonNulls
                  .firstOrNull ??
              stage.title,
          count: cards
              .where((card) => card.isStopped)
              .fold(0, (total, card) => total + card.titles.length),
          reason: _reasonStoppedAt(stage),
        ),
  ];

  late final String _reasonNoTestSlot =
      report.takenTestSlotCount >= report.testSlotCount
      ? '${report.testSlotCount} of ${report.testSlotCount} test slots taken'
      : 'the release train is testing';

  String _reasonStoppedAt(PipelineStage stage) => switch (stage) {
    PipelineStage.waiting =>
      _reasonNoSessionStarts ??
          (feedback.any((item) => item.block?.isAwaitingReview ?? false)
              ? 'behind a build you have to review'
              : 'behind another item'),
    PipelineStage.waitingToTest => _reasonNoTestSlot,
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
      return 'Timed changes resolved by $by';
    }
    return 'Every change resolved by $by';
  }
}
