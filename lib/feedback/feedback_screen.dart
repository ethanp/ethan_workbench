import 'dart:async';
import 'dart:typed_data';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../hand_over/held_checkout.dart';
import '../hand_over/held_checkout_detail.dart';
import '../app_identity.dart';
import '../factory/factory_pipeline.dart';
import '../factory/factory_report.dart';
import '../factory/factory_style.dart';
import '../deploy/deploy_queue.dart';
import '../deploy/deploy_run_record.dart';
import '../deploy/deploy_trigger.dart';
import '../deploy/job_screen.dart';
import '../factory/release_train.dart';
import '../factory/release_train_screen.dart';

import 'package:flutter/foundation.dart' show listEquals, mapEquals;

import '../mac_status/mac_status_kind.dart';
import '../mac_status/one_read_at_a_time.dart';
import '../mac_status/status_updates.dart';
import '../phone/mac_presence.dart';
import '../projects/workbench_project.dart';
import 'feedback_before_after.dart';
import 'feedback_changes_dialog.dart';
import 'feedback_deploy_evidence.dart';
import 'feedback_detail.dart';
import 'feedback_page_opener.dart';
import 'feedback_queue.dart';
import 'feedback_reading.dart';
import 'feedback_status.dart';
import 'feedback_status_appearance.dart';
import 'inbox_list.dart';
import 'inbox_style.dart';
import 'open_question.dart';
import 'question_detail.dart';
import 'received_feedback.dart';
import 'received_feedback_feed.dart';
import 'route_question_detail.dart';
import 'shipping_progress.dart';
import 'remembered_sync_apps.dart';
import 'stale_feedback_notice.dart';

const _log = ELogger('FeedbackScreen');

/// What is Claude Code waiting on me for, what have I asked for from inside my
/// apps, and is it on that? Reads the nucbox directly, so the phone shows it with the Mac asleep. A wide
/// window shows one piece of feedback beside the rest.
class const FeedbackScreen({
  super.key,
  required final ReceivedFeedbackFeed feed,

  /// Lists the projects, for their names and icons.
  required final DeployTrigger trigger,

  /// What [trigger] last listed, for when the Mac does not answer.
  final RememberedSyncApps rememberedSyncApps = const RememberedSyncApps(),

  /// Quits and opens Workbench again. Null where the app cannot do that itself.
  final VoidCallback? onReopenSelected,

  /// Called when the number of things needing the user or Claude Code changes,
  /// for the count on the Feedback tab.
  final ValueChanged<int>? onOpenCountChanged,

  /// Lets another tab open a piece of feedback's page over itself.
  final FeedbackPageOpener? pageOpener,
}) extends StatefulWidget {
  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState() extends State<FeedbackScreen> {
  static const _resolvedShown = 20;

  /// Often, since a session is stopped while it asks.
  static const _questionPollInterval = Duration(seconds: 5);

  FeedbackQueue? _queue;

  /// The Mac's test runs, by which an item reads as testing; empty while it
  /// cannot be reached.
  List<TestRun> _testRuns = const [];
  final ValueNotifier<List<FeedbackDeployEvidence>> _deployEvidence =
      ValueNotifier(const []);

  /// Tells a feedback screen opened from the list that there is a newer queue.
  final ValueNotifier<FeedbackQueue?> _latestQueue = ValueNotifier(null);

  /// Where the factory's changes stand on the Mac, followed by the screens
  /// opened from the list too.
  final ValueNotifier<ShippingReading?> _shippingReading = ValueNotifier(null);

  /// For the release train's own screen.
  final ValueNotifier<TrainBoard?> _trainBoards = ValueNotifier(null);
  late final _loadShippingReading = OneReadAtATime(_readShipping);

  /// What of the feed [_queue] was made from.
  List<ReceivedFeedback>? _shownReceived;

  /// Every synced app the Mac listed, now or when it last could.
  Map<String, Uint8List?> _iconsByApp = const {};
  late final FeedbackBeforeAfters _beforeAfters = FeedbackBeforeAfters(
    widget.feed.service,
  );
  bool _hasMacListedApps = false;
  int _openCount = 0;
  Timer? _questionPoll;
  StreamSubscription<void>? _statusChanges;
  late final StatusUpdates _statusUpdates = widget.trigger.statusUpdates;

  /// What the Mac last said is under way is then left out: nobody knows
  /// whether it still is.
  bool _isMacAway = false;
  List<OpenQuestion> _questions = const [];

  final ValueNotifier<List<HeldCheckout>> _heldCheckouts = ValueNotifier(
    const [],
  );

  /// Answered here, and so hidden even if a poll that started earlier lists it.
  final Set<String> _answeredQuestionIds = {};

  /// Counts the queues shown, so evidence for an older one is dropped.
  int _shownQueueCount = 0;

  /// Null selects the first in the queue.
  String? _selectedId;

  @override
  void initState() {
    super.initState();
    _questionPoll = Timer.periodic(_questionPollInterval, (_) {
      unawaited(_loadQuestions());
    });
    _statusChanges = _statusUpdates
        .changes(
          {
            MacStatusKind.factory,
            MacStatusKind.releaseTrain,
            MacStatusKind.deployQueue,
            MacStatusKind.heldCheckouts,
          },
          withDeployHistory: true,
          pollEvery: _questionPollInterval,
        )
        .listen((_) {
          unawaited(_loadTestRuns());
          unawaited(_loadShippingReading());
          unawaited(_loadHeldCheckouts());
        });
    unawaited(_loadQuestions());
    unawaited(_loadTestRuns());
    unawaited(_loadHeldCheckouts());
    widget.feed.addListener(_showReceived);
    widget.pageOpener?.onPageRequested = _showItemScreen;
    // The feed tells only of later answers, and may already hold one.
    if (widget.feed.received != null) scheduleMicrotask(_showReceived);
    unawaited(_recallApps());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool isMacAway = MacPresence.isAway(context);
    if (isMacAway == _isMacAway) return;
    _isMacAway = isMacAway;
    unawaited(_loadTestRuns());
    unawaited(_loadShippingReading());
  }

  @override
  void dispose() {
    _questionPoll?.cancel();
    unawaited(_statusChanges?.cancel());
    widget.feed.removeListener(_showReceived);
    widget.pageOpener?.onPageRequested = null;
    _latestQueue.dispose();
    _shippingReading.dispose();
    _trainBoards.dispose();
    _deployEvidence.dispose();
    _heldCheckouts.dispose();
    super.dispose();
  }

  Future<void> _loadTestRuns() async {
    List<TestRun> testRuns;
    try {
      testRuns = _isMacAway ? const [] : await widget.trigger.fetchTestRuns();
    } catch (_) {
      // A sleeping Mac is expected on the phone.
      testRuns = const [];
    }
    if (!mounted ||
        listEquals(
          [for (final run in testRuns) run.signature],
          [for (final run in _testRuns) run.signature],
        )) {
      return;
    }
    _testRuns = testRuns;
    final List<ReceivedFeedback>? received = _shownReceived;
    if (received == null) return;
    final queue = FeedbackQueue(received: received, testRuns: testRuns);
    _latestQueue.value = queue;
    setState(() => _queue = queue);
  }

  Future<void> _loadHeldCheckouts() async {
    final fetch = widget.trigger.fetchHeldCheckouts;
    if (fetch == null) return;
    List<HeldCheckout> heldCheckouts;
    try {
      heldCheckouts = await fetch();
    } catch (error) {
      // A sleeping Mac is expected on the phone; what was seen stays.
      _log.log('Could not load what holds the release train: $error');
      return;
    }
    if (!mounted ||
        listEquals(
          [for (final checkout in heldCheckouts) checkout.signature],
          [for (final checkout in _heldCheckouts.value) checkout.signature],
        )) {
      return;
    }
    setState(() => _heldCheckouts.value = heldCheckouts);
    _reportOpenCount();
  }

  Future<void> _handOver(HeldCheckout checkout) async {
    await widget.trigger.handOverCheckout!(checkout);
    await _loadHeldCheckouts();
  }

  void _showReceived() {
    if (!mounted) return;
    final List<ReceivedFeedback>? received = widget.feed.received;
    // A failed load: only what says so changes.
    if (received == null || identical(received, _shownReceived)) {
      setState(() {});
      return;
    }
    _shownReceived = received;
    final queue = FeedbackQueue(received: received, testRuns: _testRuns);
    final int shownQueue = ++_shownQueueCount;
    _latestQueue.value = queue;
    setState(() {
      final previous = _queue;
      _deployEvidence.value = [
        for (final evidence in _deployEvidence.value)
          if (mapEquals(
            previous?.find(evidence.feedbackId)?.progress?.landedInputs,
            queue.find(evidence.feedbackId)?.progress?.landedInputs,
          ))
            evidence,
      ];
      _queue = queue;
    });
    _reportOpenCount();
    unawaited(_loadDeployEvidence(queue, shownQueue));
    unawaited(_loadShippingReading());
    if (!_hasMacListedApps) unawaited(_loadApps());
  }

  /// A failure keeps what was last seen; the queue's load is what reports an
  /// unreachable server.
  Future<void> _loadDeployEvidence(FeedbackQueue queue, int shownQueue) async {
    final fetch = widget.trigger.fetchFeedbackDeployEvidence;
    if (fetch == null) return;
    final requests = [
      for (final item in [
        ...queue.open,
        ...queue.resolved.take(_resolvedShown),
      ])
        if (item.progress case final progress?
            when progress.landedAt != null && progress.landedInputs.isNotEmpty)
          FeedbackDeployRequest(
            id: item.id,
            app: item.app,
            inputs: progress.landedInputs,
          ),
    ];
    var evidence = const <FeedbackDeployEvidence>[];
    try {
      if (requests.isNotEmpty) evidence = await fetch(requests);
    } catch (error) {
      _log.log('Could not load feedback deploy evidence: $error');
    }
    if (!mounted || shownQueue != _shownQueueCount) return;
    setState(() => _deployEvidence.value = evidence);
  }

  bool get _hasShipmentUnderWay =>
      (_queue?.open.any((feedback) => feedback.isWithFactory) ?? false) ||
      (_trainBoards.value?.releaseTrain.isUnderWay ?? false);

  /// Read only while the factory has something, or a train last seen under way
  /// may still be on screen. A Mac that does not answer leaves what the
  /// feedback service says, with no times that would go stale.
  Future<void> _readShipping() async {
    if (!_hasShipmentUnderWay) return;
    final List<ReceivedFeedback> withFactory = [
      ...?_queue?.open.where((feedback) => feedback.isWithFactory),
    ];
    ShippingReading? reading;
    try {
      final (
        ReleaseTrain releaseTrain,
        DeployQueue deployQueue,
        List<DeployRunRecord> history,
      ) = await (
        widget.trigger.fetchReleaseTrain(),
        widget.trigger.fetchDeployQueue(),
        withFactory.any((feedback) => feedback.isShipmentLanded)
            ? widget.trigger.listDeployHistory()
            : Future.value(const <DeployRunRecord>[]),
      ).wait;
      reading = ShippingReading(
        releaseTrain: releaseTrain,
        deployQueue: deployQueue,
        history: history,
        readAt: _statusUpdates.asOf,
      );
    } catch (error) {
      _log.log('Could not read where shipped changes stand: $error');
    }
    if (!mounted) return;
    setState(() {
      _shippingReading.value = _isMacAway ? null : reading;
      _trainBoards.value = reading == null
          ? _trainBoards.value
          : _trainBoard(reading);
    });
  }

  TrainBoard _trainBoard(ShippingReading reading) {
    List<String> titles({required bool isOnTrain}) => [
      for (final rider in reading.releaseTrain.riders)
        if (rider.isOnTrain == isOnTrain)
          for (final feedback in _queue!.open)
            if (rider.feedbackIds.any(feedback.id.startsWith))
              feedback.headline,
    ];
    return TrainBoard(
      releaseTrain: reading.releaseTrain,
      aboardTitles: titles(isOnTrain: true),
      waitingTitles: titles(isOnTrain: false),
      readAt: reading.readAt,
    );
  }

  Future<void> _showReleaseTrain() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ReleaseTrainScreen(
        boards: _trainBoards,
        statusUpdates: _statusUpdates,
      ),
    ),
  );

  Future<void> _loadQuestions() async {
    final List<OpenQuestion> questions;
    try {
      questions = await widget.feed.service.fetchOpenQuestions();
    } catch (error) {
      _log.log('Could not load open questions: $error');
      return;
    }
    if (!mounted) return;
    setState(
      () => _questions = [
        for (final question in questions)
          if (!_answeredQuestionIds.contains(question.id)) question,
      ],
    );
    _reportOpenCount();
  }

  Future<void> _answer(
    OpenQuestion question,
    Map<String, String> answers,
  ) async {
    await widget.feed.service.answerQuestion(question, answers);
    if (!mounted) return;
    setState(() {
      _answeredQuestionIds.add(question.id);
      _questions = [
        for (final open in _questions)
          if (open.id != question.id) open,
      ];
    });
    _reportOpenCount();
  }

  void _reportOpenCount() {
    final int count =
        _questions.length +
        _openBesidesQuestions.length +
        _heldCheckouts.value.length;
    if (count == _openCount) return;
    _openCount = count;
    widget.onOpenCountChanged?.call(count);
  }

  /// The queue is worth showing without its icons, so a failure here is left
  /// for the next poll.
  Future<void> _loadApps() async {
    final Map<String, Uint8List?> listed;
    try {
      listed = (await widget.trigger.listProjects()).iconsBySyncApp;
    } catch (_) {
      return;
    }
    if (!mounted || listed.isEmpty) return;
    setState(() {
      _iconsByApp = listed;
      _hasMacListedApps = true;
    });
    if (_statusUpdates.readsFromMac) {
      await widget.rememberedSyncApps.remember(listed);
    }
  }

  /// The Mac's own list, once it is here, is the newer one. The phone has that
  /// list in its database.
  Future<void> _recallApps() async {
    if (!_statusUpdates.readsFromMac) return _loadApps();
    final Map<String, Uint8List?> remembered = await widget.rememberedSyncApps
        .recall();
    if (!mounted || _hasMacListedApps) return;
    setState(() => _iconsByApp = remembered);
  }

  /// Open feedback, except what a question is already asking about: that is
  /// listed once, under what needs the user.
  List<ReceivedFeedback> get _openBesidesQuestions {
    final FeedbackQueue? queue = _queue;
    if (queue == null) return const [];
    final Set<String?> askedAbout = {
      for (final question in _questions) queue.askedAbout(question)?.id,
    };
    return [
      for (final feedback in queue.open)
        if (!askedAbout.contains(feedback.id)) feedback,
    ];
  }

  Future<void> _showEntryScreen(Widget detail) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => _entryScreen(detail)));

  Widget _entryScreen(Widget detail) => EScaffoldShell(
    contentMaxWidth: ELayout.feedContentMaxWidth,
    appBar: const EAppHeader(
      eyebrow: AppIdentity.displayName,
      title: 'Feedback',
    ),
    body: EPageScrollView(child: detail),
  );

  /// Answering one question on its own screen moves on to the next, and closes
  /// the screen after the last.
  Widget _questionScreen(OpenQuestion question) => _entryScreen(
    Builder(
      builder: (screenContext) => _questionDetail(
        question,
        onAnswered: (answers) async {
          await _answer(question, answers);
          if (!screenContext.mounted) return;
          final OpenQuestion? next = _questions.firstOrNull;
          if (next == null) return Navigator.of(screenContext).pop();
          await Navigator.of(screenContext).pushReplacement(
            MaterialPageRoute<void>(builder: (_) => _questionScreen(next)),
          );
        },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ShowsMacStatus(
      statusUpdates: _statusUpdates,
      kinds: _shownKinds,
      child: EScaffoldShell(
        contentMaxWidth: ESplitPanes.showsBothPanes(context)
            ? double.infinity
            : ELayout.feedContentMaxWidth,
        appBar: const EAppHeader(
          eyebrow: AppIdentity.displayName,
          title: 'Feedback',
        ),
        body: _body(),
      ),
    );
  }

  Set<MacStatusKind> get _shownKinds => {
    MacStatusKind.factory,
    MacStatusKind.heldCheckouts,
    if (_hasShipmentUnderWay) ...[
      MacStatusKind.releaseTrain,
      MacStatusKind.deployQueue,
    ],
  };

  Widget _body() {
    final FeedbackQueue? queue = _queue;
    if (queue == null) {
      if (widget.feed.loadError == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return widget.feed.loadError is FeedbackServiceUnreachable
          ? EEmptyState(
              titleStyle: InboxText.heading,
              messageStyle: InboxText.message,
              icon: Icons.cloud_off_rounded,
              title: "Can't reach the home server",
              message:
                  'Feedback is kept there. It answers on the home Wi-Fi '
                  'or over Tailscale.',
              action: FilledButton(
                style: FilledButton.styleFrom(textStyle: InboxText.rowTitle),
                onPressed: () => unawaited(widget.feed.refresh()),
                child: const Text('Try again'),
              ),
            )
          : ELoadErrorView(
              screenName: 'Feedback',
              error: widget.feed.loadError!,
              onRetry: () => unawaited(widget.feed.refresh()),
            );
    }
    // The same tree with and without the notice, so that a missed poll does not
    // reset the scroll position or what is being typed.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.feed.lastingLoadError case final Object loadError)
          Padding(
            padding: ELayout.pagePadding.copyWith(bottom: 0),
            child: StaleFeedbackNotice(
              loadError: loadError,
              lastUpdatedAt: widget.feed.lastAnsweredAt!,
              onReopenSelected: widget.onReopenSelected,
            ),
          ),
        Expanded(child: _loaded(queue)),
      ],
    );
  }

  Widget _loaded(FeedbackQueue queue) {
    if (queue.isEmpty && _questions.isEmpty && _heldCheckouts.value.isEmpty) {
      return EEmptyState(
        titleStyle: InboxText.heading,
        messageStyle: InboxText.message,
        icon: Icons.inbox_rounded,
        title: 'No feedback yet',
        message:
            'To send some from a synced app: '
            '${SendFeedbackAnywhere.gestureCaption}.',
      );
    }
    if (!ESplitPanes.showsBothPanes(context)) {
      return _inbox(queue, onEntrySelected: _showEntry);
    }
    // An answered question drops out, which moves on to the next one.
    final String? selectedId = _selectedId;
    final bool isItemSelected =
        selectedId != null && queue.find(selectedId) != null;
    final HeldCheckout? selectedCheckout = _heldCheckoutWith(selectedId);
    final OpenQuestion? question =
        _questionWith(selectedId) ??
        (isItemSelected || selectedCheckout != null
            ? null
            : _questions.firstOrNull);
    final HeldCheckout? checkout = question != null || isItemSelected
        ? null
        : selectedCheckout ?? _heldCheckouts.value.firstOrNull;
    final ReceivedFeedback? feedback = question != null || checkout != null
        ? null
        : (selectedId == null ? null : queue.find(selectedId)) ??
              queue.open.firstOrNull ??
              queue.resolved.firstOrNull;
    return ESplitPanes(
      kind: ESplitPanesKind.browse,
      sizedSide: ESplitPaneSide.left,
      growth: const ESplitPaneGrowth(
        leftComfortWidth: 380,
        rightComfortWidth: 860,
      ),
      left: _inbox(
        queue,
        selectedId: question?.id ?? checkout?.entryId ?? feedback?.id,
        onEntrySelected: _showEntry,
      ),
      right: EPageScrollView(
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 780),
            child: question != null
                ? _questionDetail(
                    question,
                    onAnswered: (answers) => _answer(question, answers),
                  )
                : checkout != null
                ? _heldCheckoutDetail(checkout)
                : feedback == null
                ? const SizedBox.shrink()
                : _feedbackDetail(feedback, onFeedbackSelected: _showItem),
          ),
        ),
      ),
    );
  }

  OpenQuestion? _questionWith(String? id) =>
      _questions.where((question) => question.id == id).firstOrNull;

  HeldCheckout? _heldCheckoutWith(String? entryId) => _heldCheckouts.value
      .where((checkout) => checkout.entryId == entryId)
      .firstOrNull;

  Widget _heldCheckoutDetail(HeldCheckout checkout) => HeldCheckoutDetail(
    key: ValueKey(checkout.entryId),
    checkout: checkout,
    appIcon: _iconsByApp[checkout.repoName],
    onHandOver: _handOver,
  );

  /// Follows the polls, and says when nothing holds the train there any more.
  Widget _liveHeldCheckoutDetail(String entryId) => ValueListenableBuilder(
    valueListenable: _heldCheckouts,
    builder: (_, _, _) => switch (_heldCheckoutWith(entryId)) {
      final HeldCheckout checkout => _heldCheckoutDetail(checkout),
      null => const Text('Nothing holds the train here now.'),
    },
  );

  Widget _questionDetail(
    OpenQuestion question, {
    required Future<void> Function(Map<String, String> answers) onAnswered,
  }) {
    final ReceivedFeedback? about = _queue?.askedAbout(question);
    if (question.prompts.firstOrNull?.asksWhereToRoute ?? false) {
      return RouteQuestionDetail(
        key: ValueKey(question.id),
        question: question,
        service: widget.feed.service,
        about: about,
        appIcon: _iconsByApp[about?.app],
        onAnswered: onAnswered,
      );
    }
    return QuestionDetail(
      key: ValueKey(question.id),
      question: question,
      service: widget.feed.service,
      about: about,
      appIcon: _iconsByApp[about?.app],
      onAnswered: onAnswered,
    );
  }

  Widget _feedbackDetail(
    ReceivedFeedback feedback, {
    required ValueChanged<String> onFeedbackSelected,
  }) => FeedbackDetail(
    feedback: feedback,
    service: widget.feed.service,
    sourceRepos: widget.trigger.sourceRepos,
    listProjects: widget.trigger.listProjects,
    appIcon: _iconsByApp[feedback.app],
    stage: _queue?.stageOf(_queue?.jointWorkOf(feedback)?.lead ?? feedback),
    blocker: _queue?.blockerOf(feedback),
    recordedBlockers: _queue?.recordedBlockersOf(feedback) ?? const {},
    blockCandidates: _queue?.blockCandidatesFor(feedback) ?? const [],
    sessionmate: _queue?.sessionmateOf(feedback),
    jointWork: _queue?.jointWorkOf(feedback),
    onFeedbackSelected: onFeedbackSelected,
    deployEvidence: _evidenceFor(feedback),
    onDeploySelected: (jobId) => unawaited(_showDeploy(jobId)),
    beforeAfter: _beforeAfters.of(feedback),
    shippingReading: _shippingReading.value,
    onReleaseTrainSelected: () => unawaited(_showReleaseTrain()),
  );

  void _showChanges(String feedbackId) {
    final ReceivedFeedback? feedback = _queue?.find(feedbackId);
    if (feedback?.changeCounts case final changeCounts?) {
      unawaited(
        showFeedbackChangesDialog(
          context,
          feedbackId: feedbackId,
          changeCounts: changeCounts,
          service: widget.feed.service,
          sourceRepos: widget.trigger.sourceRepos,
          listProjects: widget.trigger.listProjects,
        ),
      );
    }
  }

  void _showBeforeAfter(String feedbackId) {
    final ReceivedFeedback? feedback = _queue?.find(feedbackId);
    if (feedback == null) return;
    if (_beforeAfters.of(feedback) case final beforeAfter?) {
      unawaited(
        showFeedbackBeforeAfterDialog(context, beforeAfter: beforeAfter),
      );
    }
  }

  Iterable<FeedbackDeployEvidence> _evidenceFor(ReceivedFeedback feedback) =>
      _deployEvidence.value.where((item) => item.feedbackId == feedback.id);

  Future<void> _showDeploy(String jobId) async {
    try {
      final job = await widget.trigger.fetchJob(jobId);
      if (!mounted) return;
      await _showEntryScreen(
        JobScreen(trigger: widget.trigger, initialJob: job),
      );
    } catch (error) {
      _log.log('Could not open feedback deploy: $error');
    }
  }

  /// Opens a piece of feedback, or what it asks when it is asking: that is
  /// where it can be answered. Beside the list on a wide window, else a screen.
  void _showItem(String feedbackId) => _showEntry(_entryIdOf(feedbackId));

  /// [_showItem] for a caller on another tab, where there is no list to show it
  /// beside: always a screen.
  void _showItemScreen(String feedbackId) =>
      _showEntryOnScreen(_entryIdOf(feedbackId), onRelated: _showItemScreen);

  String _entryIdOf(String feedbackId) =>
      _questions
          .where((open) => _queue?.askedAbout(open)?.id == feedbackId)
          .firstOrNull
          ?.id ??
      feedbackId;

  void _showEntry(String id) {
    if (ESplitPanes.showsBothPanes(context)) {
      setState(() => _selectedId = id);
      return;
    }
    _showEntryOnScreen(id, onRelated: _showItem);
  }

  /// [onRelated] opens an item the shown one names.
  void _showEntryOnScreen(
    String id, {
    required ValueChanged<String> onRelated,
  }) {
    final OpenQuestion? question = _questionWith(id);
    final ReceivedFeedback? feedback = _queue?.find(id);
    if (question != null) {
      unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => _questionScreen(question)),
        ),
      );
    } else if (feedback != null) {
      unawaited(
        _showEntryScreen(
          _liveFeedbackDetail(feedback, onFeedbackSelected: onRelated),
        ),
      );
    } else if (_heldCheckoutWith(id) != null) {
      unawaited(_showEntryScreen(_liveHeldCheckoutDetail(id)));
    }
  }

  /// Follows the polls, as the pane beside a wide list does.
  Widget _liveFeedbackDetail(
    ReceivedFeedback opened, {
    required ValueChanged<String> onFeedbackSelected,
  }) => ValueListenableBuilder(
    valueListenable: _latestQueue,
    builder: (_, queue, _) => ListenableBuilder(
      listenable: Listenable.merge([_deployEvidence, _shippingReading]),
      builder: (_, _) => _feedbackDetail(
        queue?.find(opened.id) ?? opened,
        onFeedbackSelected: onFeedbackSelected,
      ),
    ),
  );

  Widget _inbox(
    FeedbackQueue queue, {
    String? selectedId,
    required ValueChanged<String> onEntrySelected,
  }) {
    InboxEntry entryOf(ReceivedFeedback feedback) => InboxEntry.ofFeedback(
      feedback,
      stage: queue.stageOf(feedback),
      appIcon: _iconsByApp[feedback.app],
      blocker: queue.blockerOf(feedback),
      sessionmate: queue.sessionmateOf(feedback),
      deployEvidence: _evidenceFor(feedback),
      beforeAfter: _beforeAfters.of(feedback),
      shipping: ShippingProgress.of(feedback, _shippingReading.value),
    );
    // Listed under the one they are worked with, when that one is listed.
    final List<ReceivedFeedback> listed = _openBesidesQuestions;
    final Set<String> listedIds = {for (final feedback in listed) feedback.id};
    final List<ReceivedFeedback> openBesidesQuestions = listed.whereL(
      (feedback) => !listedIds.contains(feedback.joint?.withId),
    );
    InboxEntry groupOf(ReceivedFeedback feedback) =>
        entryOf(feedback).withJoined([
          for (final joined in queue.joinedTo(feedback))
            if (listedIds.contains(joined.id)) entryOf(joined),
        ]);
    int itemsIn(List<ReceivedFeedback> section) => listed
        .where(
          (item) => section.any(
            (lead) => lead.id == item.id || lead.id == item.joint?.withId,
          ),
        )
        .length;
    final List<ReceivedFeedback> needsUser = openBesidesQuestions.whereL(
      (feedback) => feedback.waitsOnUser,
    );
    final List<ReceivedFeedback> blocked = openBesidesQuestions.whereL(
      (feedback) => feedback.status == FeedbackStatus.blocked,
    );
    final List<ReceivedFeedback> underWay = openBesidesQuestions.whereL(
      (feedback) =>
          !needsUser.contains(feedback) && !blocked.contains(feedback),
    );
    final List<ReceivedFeedback> ofUnknownStatus = underWay.whereL(
      (feedback) => queue.stageOf(feedback) == null,
    );
    return EPullToRefresh(
      onRefresh: () => Future.wait([
        widget.feed.refresh(),
        _statusUpdates.refresh(_shownKinds),
      ]),
      child: EPageScrollView(
        selectable: false,
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_questions.isEmpty &&
                openBesidesQuestions.isEmpty &&
                _heldCheckouts.value.isEmpty) ...[
              Text('Nothing needs you', style: InboxText.heading),
              ELayout.vSpace.md,
            ],
            InboxList(
              selectedId: selectedId,
              onEntrySelected: onEntrySelected,
              onChangesSelected: _showChanges,
              onBeforeAfterSelected: _showBeforeAfter,
              sections: [
                InboxSection(
                  title:
                      'Needs you ${_questions.length + _heldCheckouts.value.length + itemsIn(needsUser)}',
                  entries: [
                    for (final checkout in _heldCheckouts.value)
                      InboxEntry.ofHeldCheckout(
                        checkout,
                        appIcon: _iconsByApp[checkout.repoName],
                      ),
                    for (final question in _questions)
                      InboxEntry.ofQuestion(
                        question,
                        about: queue.askedAbout(question),
                        appIcon: _iconsByApp[queue.askedAbout(question)?.app],
                      ),
                    ...needsUser.map(groupOf),
                  ],
                ),
                // In the Factory's order. What is blocked has yet to be
                // built, so it follows what waits.
                for (final stage in PipelineStage.values) ...[
                  _stageSection(
                    stage,
                    underWay.whereL(
                      (feedback) => queue.stageOf(feedback) == stage,
                    ),
                    itemsIn: itemsIn,
                    groupOf: groupOf,
                  ),
                  if (stage == PipelineStage.waiting)
                    InboxSection(
                      title: 'Blocked ${itemsIn(blocked)}',
                      entries: blocked.mapL(groupOf),
                    ),
                ],
                InboxSection(
                  title: 'Unknown status ${itemsIn(ofUnknownStatus)}',
                  entries: ofUnknownStatus.mapL(groupOf),
                ),
                InboxSection(
                  title: queue.resolved.length > _resolvedShown
                      ? 'Last $_resolvedShown resolved'
                      : 'Resolved',
                  entries: queue.resolved
                      .take(_resolvedShown)
                      .map(entryOf)
                      .toList(),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  InboxSection _stageSection(
    PipelineStage stage,
    List<ReceivedFeedback> inStage, {
    required int Function(List<ReceivedFeedback> leads) itemsIn,
    required InboxEntry Function(ReceivedFeedback lead) groupOf,
  }) => InboxSection(
    title: '${stage.title} ${itemsIn(inStage)}',
    headingColor: stage.color,
    entries: inStage.mapL(groupOf),
  );
}
