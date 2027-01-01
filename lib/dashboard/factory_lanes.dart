import 'dart:async';

import 'package:clock/clock.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_queue.dart';
import '../deploy/deploy_trigger.dart';
import '../deploy/deploys_screen.dart';
import '../factory/factory_gantt.dart';
import '../factory/factory_pipeline.dart';
import '../factory/factory_style.dart';
import '../factory/release_train_screen.dart';
import '../feedback/received_feedback_feed.dart';
import 'dashboard_style.dart';

const _log = ELogger('FactoryLanes');

/// What each session bay, the release train and the installs did over the past
/// day. A read costs the Mac a couple of seconds of work, so it reads only while
/// on screen: when it comes on, and every 5 minutes it stays.
class const FactoryLanes({
  super.key,
  required final DeployTrigger trigger,
  required final ReceivedFeedbackFeed feedback,
  required final ValueChanged<String> onFeedbackSelected,
  final DateTime Function() readNow = _currentTime,
}) extends StatefulWidget {
  static DateTime _currentTime() => clock.now();

  @override
  State<FactoryLanes> createState() => FactoryLanesState();
}

class FactoryLanesState() extends State<FactoryLanes> {
  static const _betweenReads = Duration(minutes: 5);

  /// About as tall as the chart, so that what is below it stays put when the
  /// first read lands.
  static const _chartHeightWhileReading = 420.0;

  FactoryPipeline? _pipeline;
  int _bayLimit = 0;

  /// Whether the newest read failed.
  bool _isUnread = false;

  bool _isOnScreen = false;
  Timer? _poll;
  Future<void>? _ongoingRead;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A hidden tab, or a screen under another, runs no tickers.
    final bool isOnScreen = TickerMode.valuesOf(context).enabled;
    if (isOnScreen == _isOnScreen) return;
    _isOnScreen = isOnScreen;
    _poll?.cancel();
    if (!isOnScreen) return;
    _poll = Timer.periodic(_betweenReads, (_) {
      // Off while the window is minimized or hidden.
      if (SchedulerBinding.instance.framesEnabled) unawaited(read());
    });
    unawaited(read());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  /// Reads again now, joining a read already under way.
  Future<void> read() =>
      _ongoingRead ??= _readPastDay().whenComplete(() => _ongoingRead = null);

  Future<void> _readPastDay() async {
    try {
      final (report, timeline, history, agents, projects, queue, _) = await (
        widget.trigger.fetchFactoryReport(),
        widget.trigger.fetchFactoryTimeline(),
        widget.trigger.listDeployHistory(),
        widget.trigger.fetchOpenAgents(),
        widget.trigger.listProjects(),
        widget.trigger.fetchDeployQueue(),
        widget.feedback.refresh(),
      ).wait;
      if (!mounted) return;
      setState(() {
        _isUnread = false;
        _bayLimit = report.feedbackSessionLimit;
        _pipeline = FactoryPipeline.from(
          timelineRecord: timeline,
          feedback: widget.feedback.received ?? const [],
          report: report,
          queue: DeployQueue(active: queue.active, waiting: queue.waiting),
          history: history,
          agents: agents.agents,
          projects: projects,
          now: widget.readNow(),
        );
      });
    } catch (error, stackTrace) {
      _log.warn('Could not read what the bays did', error, stackTrace);
      if (mounted) setState(() => _isUnread = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final FactoryPipeline? pipeline = _pipeline;
    if (pipeline == null) {
      if (_isUnread) {
        return FactoryGanttCard(
          child: Text(
            'Could not read what the bays did in the past 24 hours.',
            style: DashboardText.note,
          ),
        );
      }
      return FactoryGanttCard(
        child: SizedBox(
          height: _chartHeightWhileReading,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'What each session bay did',
                style: FactoryText.sectionTitle,
              ),
              Expanded(
                child: Center(
                  child: Text(
                    'Reading the past 24 hours',
                    style: DashboardText.note,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (pipeline.timeline.isEmpty) {
      return FactoryGanttCard(
        child: Text(
          'No session or train in the past 24 hours.',
          style: DashboardText.note,
        ),
      );
    }
    final Widget chart = FactoryGantt(
      timeline: pipeline.timeline,
      bayLimit: _bayLimit,
      stageOf: pipeline.stageOf,
      service: widget.feedback.service,
      sourceRepos: widget.trigger.sourceRepos,
      listProjects: widget.trigger.listProjects,
      onFeedbackSelected: widget.onFeedbackSelected,
      onReleaseTrainSelected: () =>
          _push(ReleaseTrainScreen(boards: ValueNotifier(pipeline.trainBoard))),
      onDeploysSelected: () => _push(DeploysScreen(trigger: widget.trigger)),
    );
    // Always a column, so that a failed read does not rebuild the chart and
    // lose where it was scrolled to.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: ELayout.spaceXs,
      children: [
        if (_isUnread)
          Text(
            'Could not read the bays again. As of '
            '${pipeline.readAt.relativeTimeAgo()}.',
            style: DashboardText.note,
          ),
        chart,
      ],
    );
  }

  void _push(Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }
}
