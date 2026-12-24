import 'dart:async';
import 'dart:typed_data';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../app_identity.dart';
import '../deploy/deploy_trigger.dart';
import '../projects/workbench_project.dart';
import 'feedback_detail.dart';
import 'feedback_list.dart';
import 'feedback_overview.dart';
import 'feedback_queue.dart';

const _log = ELogger('FeedbackScreen');

/// What have I asked for from inside my apps, and is Claude Code on it? Reads
/// the nucbox directly, so the phone shows it with the Mac asleep. A wide
/// window shows one piece of feedback beside the rest.
class const FeedbackScreen({
  super.key,
  required final FeedbackService service,

  /// Lists the projects, for their icons.
  required final DeployTrigger trigger,

  /// Called when the number waiting or in progress changes, for the count on
  /// the Feedback tab.
  final ValueChanged<int>? onOpenCountChanged,
}) extends StatefulWidget {
  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState() extends State<FeedbackScreen> {
  static const _resolvedShown = 20;

  FeedbackQueue? _queue;
  DateTime? _lastAnsweredAt;
  Object? _loadError;
  Map<String, Uint8List> _iconsByApp = const {};
  int _openCount = 0;
  Timer? _queuePoll;

  /// Null selects the first in the queue.
  String? _selectedId;

  @override
  void initState() {
    super.initState();
    _queuePoll = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(_loadQueue()),
    );
    unawaited(_loadQueue());
  }

  @override
  void dispose() {
    _queuePoll?.cancel();
    super.dispose();
  }

  Future<void> _loadQueue() async {
    try {
      final queue = FeedbackQueue(
        received: await widget.service.fetchReceived(),
      );
      if (!mounted) return;
      setState(() {
        _queue = queue;
        _lastAnsweredAt = DateTime.now();
        _loadError = null;
      });
      if (queue.open.length != _openCount) {
        _openCount = queue.open.length;
        widget.onOpenCountChanged?.call(_openCount);
      }
    } catch (error, stackTrace) {
      _log.warn('Could not load feedback', error, stackTrace);
      if (!mounted) return;
      setState(() => _loadError = error);
      return;
    }
    if (_iconsByApp.isEmpty) await _loadIcons();
  }

  /// The queue is worth showing without its icons, so a failure here is left
  /// for the next poll.
  Future<void> _loadIcons() async {
    final List<WorkbenchProject> projects;
    try {
      projects = await widget.trigger.listProjects();
    } catch (_) {
      return;
    }
    if (!mounted) return;
    setState(() => _iconsByApp = projects.iconsBySyncApp);
  }

  Future<void> _showFeedbackScreen(ReceivedFeedback feedback) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => EScaffoldShell(
            contentMaxWidth: ELayout.feedContentMaxWidth,
            appBar: const EAppHeader(
              eyebrow: AppIdentity.displayName,
              title: 'Feedback',
            ),
            body: EPageScrollView(child: _detail(feedback)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return EScaffoldShell(
      contentMaxWidth: ESplitPanes.showsBothPanes(context)
          ? double.infinity
          : ELayout.feedContentMaxWidth,
      appBar: const EAppHeader(
        eyebrow: AppIdentity.displayName,
        title: 'Feedback',
      ),
      body: _body(),
    );
  }

  Widget _body() {
    final FeedbackQueue? queue = _queue;
    if (queue == null) {
      if (_loadError == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return _loadError is FeedbackServiceUnreachable
          ? EEmptyState(
              icon: Icons.cloud_off_rounded,
              title: "Can't reach the home server",
              message:
                  'Feedback is kept there. It answers on the home Wi-Fi '
                  'or over Tailscale.',
              action: FilledButton(
                onPressed: () => unawaited(_loadQueue()),
                child: const Text('Try again'),
              ),
            )
          : ELoadErrorView(
              screenName: 'Feedback',
              error: _loadError!,
              onRetry: () => unawaited(_loadQueue()),
            );
    }
    if (queue.isEmpty) {
      return EEmptyState(
        icon: Icons.inbox_rounded,
        title: 'No feedback yet',
        message:
            'To send some from a synced app: '
            '${SendFeedbackAnywhere.gestureCaption}.',
      );
    }
    if (!ESplitPanes.showsBothPanes(context)) {
      return _overviewAndQueue(queue, onSelected: _showFeedbackScreen);
    }
    final ReceivedFeedback selected =
        (_selectedId == null ? null : queue.find(_selectedId!)) ??
        queue.open.firstOrNull ??
        queue.resolved.first;
    return ESplitPanes(
      kind: ESplitPanesKind.browse,
      sizedSide: ESplitPaneSide.left,
      growth: const ESplitPaneGrowth(
        leftComfortWidth: 520,
        rightComfortWidth: 760,
      ),
      left: _overviewAndQueue(
        queue,
        selectedId: selected.id,
        onSelected: (feedback) => setState(() => _selectedId = feedback.id),
      ),
      right: EPageScrollView(
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: _detail(selected),
          ),
        ),
      ),
    );
  }

  Widget _detail(ReceivedFeedback feedback) => FeedbackDetail(
    feedback: feedback,
    service: widget.service,
    appIcon: _iconsByApp[feedback.app],
  );

  Widget _overviewAndQueue(
    FeedbackQueue queue, {
    String? selectedId,
    required ValueChanged<ReceivedFeedback> onSelected,
  }) {
    Widget list(Iterable<ReceivedFeedback> feedback) => FeedbackList(
      feedback: feedback.toList(),
      iconsByApp: _iconsByApp,
      selectedId: selectedId,
      onFeedbackSelected: onSelected,
    );
    return EPullToRefresh(
      onRefresh: _loadQueue,
      child: EPageScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FeedbackOverview(
              queue: queue,
              notAnsweringSince: _loadError == null ? null : _lastAnsweredAt,
            ),
            if (queue.open.isNotEmpty) ...[ELayout.vSpace.xl, list(queue.open)],
            ELayout.vSpace.xl,
            FeedbackByApp(queue: queue, iconsByApp: _iconsByApp),
            if (queue.resolved.isNotEmpty) ...[
              ELayout.vSpace.xl,
              Text(
                queue.resolved.length > _resolvedShown
                    ? 'Last $_resolvedShown resolved'
                    : 'Resolved',
                style: EText.label.small.muted,
              ),
              list(queue.resolved.take(_resolvedShown)),
            ],
          ],
        ),
      ),
    );
  }
}
