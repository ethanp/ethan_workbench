import 'dart:async';

import 'package:clock/clock.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../app_identity.dart';
import '../build/build_requester.dart';
import '../deploy/deploy_job.dart';
import '../feedback/feedback_before_after.dart';
import '../feedback/received_feedback.dart';
import '../projects/project_app_icon_tile.dart';
import 'timeline_popovers.dart';
import 'factory_pipeline.dart';
import 'factory_style.dart';
import 'factory_timeline.dart';
import 'install_route.dart';
import 'labeled_before_after.dart';

/// One install read back in time: how it went and what it waited for, the
/// release train it came on, then each piece of feedback it brought, in the
/// user's words with the pictures of the fix.
class const InstallScreen({
  super.key,
  required final TimelineDeploy deploy,

  /// Where [deploy] is looked up, as of when the page was opened.
  required final FactoryTimeline timeline,
  required final int bayLimit,
  required final Color Function(String app) tintOf,
  required final FeedbackBeforeAfter? Function(ReceivedFeedback item)
  beforeAfterOf,
  required final ValueChanged<String> onFeedbackSelected,
  required final VoidCallback onDeploysSelected,
}) extends StatelessWidget {
  static const _pageWidth = 640.0;

  @override
  Widget build(BuildContext context) {
    final InstallRoute route = timeline.routeOf(deploy);
    return EScaffoldShell(
      contentMaxWidth: _pageWidth,
      appBar: EAppHeader(eyebrow: AppIdentity.displayName, title: deploy.name),
      body: EPageScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _installed(context, route),
            if (route.trains.isEmpty) _noTrain(),
            for (final (index, train) in route.trains.indexed) ...[
              _train(train, isLast: index == route.trains.length - 1),
              for (final routed in train.brought)
                _feedback(
                  context,
                  routed,
                  isLast:
                      index == route.trains.length - 1 &&
                      routed == train.brought.last,
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _installed(BuildContext context, InstallRoute route) => _RouteStop(
    marker: Icon(
      deploy.platform.deviceIcon,
      size: 22,
      color: deploy.status.markColor,
    ),
    title: deploy.status == DeployJobStatus.succeeded
        ? 'Installed on ${deploy.platform.deployTargetLabel}'
        : 'Deploy to ${deploy.platform.deployTargetLabel}',
    at: deploy.startedAt,
    caption: [_outcome, ?_wait(route)].join(' · '),
    lineColor: tintOf(deploy.app),
    children: [
      for (final other in route.onOtherDevices)
        _LinkRow(
          leading: Icon(
            other.platform.deviceIcon,
            size: 20,
            color: other.status.markColor,
          ),
          title: other.status == DeployJobStatus.succeeded
              ? 'Also on ${other.platform.deployTargetLabel}'
              : 'On ${other.platform.deployTargetLabel}: '
                    '${other.status.pillLabel}',
          caption: _clock(other.startedAt),
          // In this page's place, so that back still leads to the chart.
          onSelected: () => unawaited(
            Navigator.of(context).pushReplacement(
              MaterialPageRoute<void>(
                builder: (_) => InstallScreen(
                  deploy: other,
                  timeline: timeline,
                  bayLimit: bayLimit,
                  tintOf: tintOf,
                  beforeAfterOf: beforeAfterOf,
                  onFeedbackSelected: onFeedbackSelected,
                  onDeploysSelected: onDeploysSelected,
                ),
              ),
            ),
          ),
        ),
      _LinkRow(
        leading: const Icon(
          Icons.rocket_launch_outlined,
          size: 20,
          color: EColors.textMuted,
        ),
        title: 'Deploys',
        caption: 'Its log, and every other deploy',
        onSelected: onDeploysSelected,
      ),
    ],
  );

  String get _outcome {
    final String took = FactoryPipeline.lengthCaption(
      deploy.until.difference(deploy.startedAt),
    );
    return deploy.status.isTerminal
        ? '${deploy.status.pillLabel} in $took'
        : '${deploy.status.pillLabel} for $took';
  }

  /// What came between the train and the install; null when next to nothing.
  String? _wait(InstallRoute route) {
    for (final RouteTrain(:train) in route.trains) {
      if (!train.jobIdsAfterWorkout.contains(deploy.jobId)) continue;
      return 'began ${_length(train.until, deploy.startedAt)} after the train, '
          'as no install runs during a workout';
    }
    final DateTime? requestedAt = deploy.requestedAt;
    if (requestedAt == null ||
        deploy.startedAt.difference(requestedAt).inMinutes < 1) {
      return null;
    }
    return 'waited ${_length(requestedAt, deploy.startedAt)} in the deploy '
        'queue';
  }

  Widget _noTrain() {
    final String? requestedBy = deploy.requestedBy;
    return _RouteStop(
      marker: const Icon(Icons.train, size: 22, color: EColors.textMuted),
      title: 'No release train',
      caption:
          requestedBy == null || requestedBy == BuildRequester.unknownClient
          ? 'None is on record for this install.'
          : 'None is on record for this install. Asked for by $requestedBy.',
    );
  }

  Widget _train(RouteTrain routed, {required bool isLast}) {
    final TimelineBar train = routed.train;
    return _RouteStop(
      marker: const Icon(Icons.train, size: 22, color: Color(0xFFD5D8EE)),
      title: 'Release train',
      at: train.startedAt,
      caption: [
        train.tested.inMinutes < 1
            ? FactoryPipeline.lengthCaption(train.length)
            : '${FactoryPipeline.lengthCaption(train.length)}, '
                  '${FactoryPipeline.lengthCaption(train.tested)} of it testing',
        '${train.items.length} aboard',
      ].join(' · '),
      lineColor: isLast && routed.brought.isEmpty ? null : tintOf(deploy.app),
      children: [
        for (final item in routed.others)
          _LinkRow(
            leading: ProjectAppIconTile(
              iconPngBytes: item.iconPngBytes,
              size: 20,
            ),
            title: item.title,
            caption: 'Also aboard, for ${item.app.capitalize}',
            onSelected: () => onFeedbackSelected(item.feedback.id),
          ),
      ],
    );
  }

  Widget _feedback(
    BuildContext context,
    RouteItem routed, {
    required bool isLast,
  }) {
    final TimelineItem item = routed.item;
    final FeedbackBeforeAfter? beforeAfter = beforeAfterOf(item.feedback);
    final String words = item.feedback.message.isNotEmpty
        ? item.feedback.message
        : item.feedback.markNotes.where((note) => note.isNotEmpty).join('\n');
    return _RouteStop(
      marker: ProjectAppIconTile(iconPngBytes: item.iconPngBytes, size: 24),
      title: item.title,
      at: routed.startedAt,
      caption: switch (routed.carried) {
        null => 'Its session is not on record',
        CarriedSession(:final session, :final bay) =>
          '${bay < bayLimit ? 'Bay ${bay + 1}' : 'Over the $bayLimit bays'} '
              'for ${FactoryPipeline.lengthCaption(session.length)}',
      },
      lineColor: isLast ? null : tintOf(deploy.app),
      onSelected: () => onFeedbackSelected(item.feedback.id),
      children: [
        if (words.isNotEmpty && words != item.title)
          Text(
            '“$words”',
            maxLines: 8,
            overflow: TextOverflow.ellipsis,
            style: FactoryText.summary.copyWith(color: EColors.textPrimary),
          ),
        if (beforeAfter != null)
          LabeledBeforeAfter(
            beforeAfter: beforeAfter,
            afterOutline: tintOf(item.app),
            pictureHeight: 130,
            onSelected: () => unawaited(
              showFeedbackBeforeAfterDialog(context, beforeAfter: beforeAfter),
            ),
          ),
      ],
    );
  }

  static String _length(DateTime from, DateTime to) =>
      FactoryPipeline.lengthCaption(to.difference(from));

  static String _clock(DateTime time) {
    final DateTime local = time.toLocal();
    return DateUtils.isSameDay(local, clock.now())
        ? DateFormat.jm().format(local)
        : DateFormat('MMM d, h:mm a').format(local);
  }
}

/// One stop on the way back from an install, a line leading on to the next.
class const _RouteStop({
  required final Widget marker,
  required final String title,
  final DateTime? at,
  required final String caption,

  /// Null for the last stop.
  final Color? lineColor,
  final VoidCallback? onSelected,
  final List<Widget> children = const [],
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: ELayout.spaceMd,
      children: [
        SizedBox(
          width: 24,
          child: Column(
            spacing: ELayout.spaceXs,
            children: [
              marker,
              if (lineColor case final color?)
                Expanded(
                  child: ColoredBox(
                    color: color.withValues(alpha: 0.6),
                    child: const SizedBox(width: 2),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(
              bottom: lineColor == null ? 0 : ELayout.spaceLg,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: ELayout.spaceSm,
              children: [_heading(), ...children],
            ),
          ),
        ),
      ],
    ),
  );

  Widget _heading() => InkWell(
    onTap: onSelected,
    borderRadius: BorderRadius.circular(8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 2,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: ELayout.spaceSm,
          children: [
            Expanded(
              child: Text(
                onSelected == null ? title : '$title ›',
                style: FactoryText.cardTitle,
              ),
            ),
            if (at case final time?)
              Text(InstallScreen._clock(time), style: FactoryText.note),
          ],
        ),
        Text(caption, style: FactoryText.note),
      ],
    ),
  );
}

/// A line at a stop that opens something else.
class const _LinkRow({
  required final Widget leading,
  required final String title,
  required final String caption,
  required final VoidCallback onSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white.withValues(alpha: 0.06),
    borderRadius: BorderRadius.circular(10),
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onSelected,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        child: Row(
          spacing: ELayout.spaceSm,
          children: [
            leading,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: FactoryText.changeTitle),
                  Text(caption, style: FactoryText.note),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 18, color: EColors.textMuted),
          ],
        ),
      ),
    ),
  );
}
