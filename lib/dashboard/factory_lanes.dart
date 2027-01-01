import 'dart:async';

import 'package:clock/clock.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_queue.dart';
import '../deploy/deploy_trigger.dart';
import '../deploy/deploys_screen.dart';
import '../factory/factory_gantt.dart';
import '../factory/factory_pipeline.dart';
import '../factory/release_train_screen.dart';
import '../feedback/received_feedback_feed.dart';
import 'dashboard_style.dart';

const _log = ELogger('FactoryLanes');

/// What each session bay and the release train did over the past day. Read when
/// shown: it costs the Mac a couple of seconds of work.
class const FactoryLanes({
  super.key,
  required final DeployTrigger trigger,
  required final ReceivedFeedbackFeed feedback,
  required final ValueChanged<String> onFeedbackSelected,
  final DateTime Function() readNow = _currentTime,
}) extends StatefulWidget {
  static DateTime _currentTime() => clock.now();

  @override
  State<FactoryLanes> createState() => _FactoryLanesState();
}

class _FactoryLanesState() extends State<FactoryLanes> {
  FactoryPipeline? _pipeline;
  int _bayLimit = 0;
  bool _isUnread = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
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
      return Text(
        _isUnread
            ? 'Could not read what the bays did in the past 24 hours.'
            : 'Reading the past 24 hours',
        style: DashboardText.note,
      );
    }
    if (pipeline.timeline.isEmpty) {
      return Text(
        'No session or train in the past 24 hours.',
        style: DashboardText.note,
      );
    }
    return FactoryGantt(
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
  }

  void _push(Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }
}
