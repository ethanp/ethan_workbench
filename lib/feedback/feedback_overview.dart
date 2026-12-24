import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../projects/project_app_icon_tile.dart';
import '../ui/dated_fact_row.dart';
import '../ui/verdict_header.dart';
import 'feedback_queue.dart';

/// How much feedback is left to do, and how old the oldest is.
class const FeedbackOverview({
  super.key,
  required final FeedbackQueue queue,

  /// When the service last answered, if it no longer does.
  final DateTime? notAnsweringSince,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _verdict(),
        ELayout.vSpace.md,
        if (notAnsweringSince != null)
          DatedFactRow(
            name: 'Server not answering',
            value: 'Last answer',
            moment: notAnsweringSince,
          ),
        DatedFactRow(
          name: 'Oldest waiting',
          value: queue.waiting.firstOrNull?.app ?? 'None',
          moment: queue.waiting.firstOrNull?.sentAt,
        ),
        DatedFactRow(name: 'Last sent', moment: queue.latestSent?.sentAt),
        DatedFactRow(
          name: 'Last resolved',
          moment: queue.resolved.firstOrNull?.resolvedAt,
        ),
      ],
    );
  }

  Widget _verdict() {
    final String resolvedCaption =
        '${queue.resolvedInPast7Days} resolved in the past 7 days';
    if (queue.open.isEmpty) {
      return VerdictHeader(
        icon: Icons.check_rounded,
        tone: EStatusTone.success,
        verdict: 'No feedback waiting',
        caption: resolvedCaption,
      );
    }
    if (queue.waiting.isEmpty) {
      return VerdictHeader(
        icon: Icons.inbox_rounded,
        tone: EStatusTone.accent,
        verdict: '${queue.inProgress.length} in progress',
        caption: 'None waiting · $resolvedCaption',
      );
    }
    return VerdictHeader(
      icon: Icons.inbox_rounded,
      tone: EStatusTone.pending,
      verdict: '${queue.waiting.length} waiting',
      caption: '${queue.inProgress.length} in progress · $resolvedCaption',
    );
  }
}

/// How each app's feedback stands, one line per app.
class const FeedbackByApp({
  super.key,
  required final FeedbackQueue queue,
  required final Map<String, Uint8List> iconsByApp,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final TextStyle headerStyle = EText.label.small.muted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _row(
          context,
          name: Text('App', style: headerStyle),
          waiting: Text('Waiting', style: headerStyle),
          inProgress: Text('In progress', style: headerStyle),
          resolved: Text('Resolved', style: headerStyle),
        ),
        for (final tally in queue.tallies)
          _row(
            context,
            name: Row(
              children: [
                ProjectAppIconTile(
                  iconPngBytes: iconsByApp[tally.app],
                  size: ELayout.typeSize(20),
                ),
                ELayout.hSpace.sm,
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(tally.app, style: EText.label.medium),
                  ),
                ),
              ],
            ),
            waiting: _count(tally.waiting),
            inProgress: _count(tally.inProgress),
            resolved: _count(tally.resolved),
          ),
      ],
    );
  }

  /// Zeros are faint so the counts that matter stand out.
  Widget _count(int count) => Text(
    '$count',
    style: EText.body.small.copyWith(
      height: 1.4,
      color: count == 0 ? EColors.textMuted : EColors.textPrimary,
    ),
  );

  Widget _row(
    BuildContext context, {
    required Widget name,
    required Widget waiting,
    required Widget inProgress,
    required Widget resolved,
  }) {
    final TextScaler textScaler = MediaQuery.textScalerOf(context);
    Widget column(Widget count, double width) => SizedBox(
      width: textScaler.scale(ELayout.typeSize(width)),
      child: Align(alignment: Alignment.centerRight, child: count),
    );
    return Container(
      constraints: BoxConstraints(minHeight: ELayout.typeSize(28)),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: EColors.border)),
      ),
      child: Row(
        children: [
          Expanded(child: name),
          column(waiting, 52),
          column(inProgress, 72),
          column(resolved, 60),
        ],
      ),
    );
  }
}
