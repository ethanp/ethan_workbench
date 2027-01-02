import 'dart:async';
import 'dart:math';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback/feedback_reading.dart';
import '../feedback/feedback_status.dart';
import '../feedback/received_feedback.dart';
import '../mac_status/mac_status_kind.dart';
import '../mac_status/status_updates.dart';
import '../phone/mac_presence.dart';
import '../phone/server_unreachable_notice.dart';
import 'slow_checks.dart';

const _logger = ELogger('SlowChecks');

/// What makes agents' checks slow, ranked, each with a button that asks Claude
/// to fix it.
class const SlowChecksView({
  super.key,
  required final Future<SlowChecks> Function() fetchSlowChecks,
  required final StatusUpdates statusUpdates,
  required final FeedbackService feedbackService,
}) extends StatefulWidget {
  @override
  State<SlowChecksView> createState() => _SlowChecksViewState();
}

class _SlowChecksViewState() extends State<SlowChecksView> {
  static const _pollInterval = Duration(seconds: 30);
  static const _wideFrom = 900.0;

  SlowChecks? _slowChecks;
  Object? _loadError;

  /// The messages of the feedback that is not resolved yet.
  List<String> _openFeedbackMessages = const [];
  final Set<String> _sentFixRequests = {};
  StreamSubscription<void>? _statusChanges;

  @override
  void initState() {
    super.initState();
    _statusChanges = widget.statusUpdates
        .changes({MacStatusKind.slowChecks}, pollEvery: _pollInterval)
        .listen((_) => unawaited(_load()));
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_statusChanges?.cancel());
    super.dispose();
  }

  Future<void> _load() async {
    unawaited(_loadOpenFeedback());
    try {
      final SlowChecks slowChecks = await widget.fetchSlowChecks();
      if (!mounted) return;
      setState(() {
        _slowChecks = slowChecks;
        _loadError = null;
      });
    } catch (error) {
      if (mounted) setState(() => _loadError = error);
    }
  }

  /// The ranking is worth showing without it, so a failure is left for the
  /// next poll.
  Future<void> _loadOpenFeedback() async {
    final List<ReceivedFeedback> received;
    try {
      received = await FeedbackReading(widget.feedbackService).fetchReceived();
    } on Exception catch (error) {
      _logger.log('Could not read what Claude is already fixing: $error');
      return;
    }
    if (!mounted) return;
    setState(() {
      _openFeedbackMessages = [
        for (final feedback in received)
          if (feedback.status != FeedbackStatus.resolved) feedback.message,
      ];
    });
  }

  Future<void> _askClaudeToFix(SlowCheck check, FeedbackOutbox outbox) async {
    setState(() => _sentFixRequests.add(check.fixRequest));
    try {
      final FeedbackDelivery delivery = await outbox.send(
        AppFeedback.now(
          message: check.fixFeedback,
          platform: defaultTargetPlatform.name,
        ),
      );
      if (!mounted || delivery == FeedbackDelivery.delivered) return;
      context.textSnackBar('It sends once the server can be reached.');
    } on FeedbackRefused catch (refusal) {
      if (!mounted) return;
      setState(() => _sentFixRequests.remove(check.fixRequest));
      context.textSnackBar(refusal.message);
    }
  }

  @override
  Widget build(BuildContext context) => ShowsMacStatus(
    statusUpdates: widget.statusUpdates,
    kinds: const {MacStatusKind.slowChecks},
    child: _body(),
  );

  Widget _body() {
    final SlowChecks? slowChecks = _slowChecks;
    if (slowChecks == null) {
      if (_loadError == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return ServerLoadFailureView(
        screenName: 'Slow checks',
        error: _loadError!,
        onRetry: () => unawaited(_load()),
      );
    }
    return EPullToRefresh(
      onRefresh: () async {
        await widget.statusUpdates.refresh({MacStatusKind.slowChecks});
        await _load();
      },
      child: EPageScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final bool isWide = constraints.maxWidth >= _wideFrom;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _headline(slowChecks, isWide: isWide),
                ELayout.vSpace.md,
                if (slowChecks.ranked.isNotEmpty) ...[
                  _ranking(slowChecks.ranked, isWide: isWide),
                  ELayout.vSpace.md,
                ],
                Text(
                  'A test file over ${SlowTestFile.slowFrom.inSeconds} s shows '
                  'up here by itself, timed only while the Mac was not '
                  'overloaded. Fix this sends it to Claude as feedback.',
                  style: EText.caption,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _headline(SlowChecks slowChecks, {required bool isWide}) {
    final WholeSuiteRun? suite = slowChecks.costliestSuite;
    final Widget verdict = Text(
      suite == null
          ? 'No whole test suite was timed in the past 7 days.'
          : 'The whole ${suite.project} test suite takes '
                '${suite.length.formattedElapsed}.',
      style: EText.label.large,
    );
    final Widget macLoad = Text(
      'This Mac: load ${slowChecks.loadAverage.round()} on '
      '${slowChecks.coreCount} cores, ${switch (slowChecks.testRunsNow) {
        0 => 'no test run',
        1 => '1 test run',
        final count => '$count test runs',
      }} now',
      style: EText.caption.copyWith(
        color: slowChecks.loadAverage > slowChecks.coreCount
            ? EColors.warning
            : EColors.textMuted,
      ),
    );
    if (!isWide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [verdict, ELayout.vSpace.xs, macLoad],
      );
    }
    return Row(
      children: [
        Expanded(child: verdict),
        macLoad,
      ],
    );
  }

  Widget _ranking(List<SlowCheck> ranked, {required bool isWide}) {
    // Ranked by week total, so the first is the longest.
    final int longest = max(1, ranked.first.weekTotal.inMilliseconds);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: EColors.backgroundLift,
        borderRadius: ELayout.borderRadiusSm,
        border: Border.all(color: EColors.border),
      ),
      child: Column(
        children: [
          for (final (index, check) in ranked.indexed)
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: ELayout.spaceMd,
                vertical: ELayout.spaceSm,
              ),
              decoration: BoxDecoration(
                color: index == 0 ? EColors.accentSoft : null,
                border: index == 0
                    ? null
                    : const Border(top: BorderSide(color: EColors.border)),
              ),
              child: isWide
                  ? _wideRow(index + 1, check, longest)
                  : _narrowRow(index + 1, check, longest),
            ),
        ],
      ),
    );
  }

  Widget _wideRow(int rank, SlowCheck check, int longest) => Row(
    children: [
      _rank(rank),
      Expanded(flex: 3, child: _name(check)),
      ELayout.hSpace.md,
      Expanded(flex: 3, child: _cost(check, longest)),
      ELayout.hSpace.xl,
      Expanded(
        flex: 4,
        child: Text(
          check.why,
          style: EText.body.small,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      ELayout.hSpace.md,
      _fixAction(check),
    ],
  );

  Widget _narrowRow(int rank, SlowCheck check, int longest) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _rank(rank),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _name(check)),
                ELayout.hSpace.sm,
                _fixAction(check),
              ],
            ),
            ELayout.vSpace.xs,
            _cost(check, longest),
            ELayout.vSpace.xs,
            Text(check.why, style: EText.body.small),
          ],
        ),
      ),
    ],
  );

  Widget _rank(int rank) => SizedBox(
    width: ELayout.typeSize(24),
    child: Text('$rank', style: EText.label.large.tertiary),
  );

  Widget _name(SlowCheck check) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(check.title, style: EText.label.medium),
      Text(check.scope, style: EText.caption),
    ],
  );

  /// What it costs: a bar against the costliest, and the figures.
  Widget _cost(SlowCheck check, int longest) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LinearProgressIndicator(
        value: check.weekTotal.inMilliseconds / longest,
        minHeight: 6,
        color: EColors.warning,
        backgroundColor: EColors.surfaceInset,
        borderRadius: ELayout.borderRadiusPill,
      ),
      ELayout.vSpace.xs,
      Text(
        [
          if (check case SlowTestFile(:final typicalRun))
            '${typicalRun.formattedElapsed} a run',
          check.weekTotal < const Duration(hours: 1)
              ? '${check.weekTotal.inMinutes} min this week'
              : '${check.weekTotal.formattedHm} this week',
        ].join(' · '),
        style: EText.caption,
      ),
    ],
  );

  Widget _fixAction(SlowCheck check) {
    final FeedbackOutbox? outbox = SendFeedbackAnywhere.outboxOf(context);
    final bool isBeingFixed =
        _sentFixRequests.contains(check.fixRequest) ||
        _openFeedbackMessages.any(
          (message) => message.startsWith(check.fixRequest),
        );
    return SizedBox(
      width: ELayout.typeSize(104),
      child: isBeingFixed
          ? Text(
              'Claude is on it',
              textAlign: TextAlign.center,
              style: EText.label.medium.copyWith(color: EColors.accentGlow),
            )
          : FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: EColors.accentDeep,
                foregroundColor: EColors.textPrimary,
                textStyle: EText.label.medium,
                padding: const EdgeInsets.symmetric(
                  horizontal: ELayout.spaceSm,
                ),
                minimumSize: Size(0, ELayout.typeSize(30)),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: outbox == null
                  ? null
                  : () => unawaited(_askClaudeToFix(check, outbox)),
              child: const Text('Fix this'),
            ),
    );
  }
}
