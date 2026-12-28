import 'dart:async';
import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../app_identity.dart';
import '../projects/active_deploy_watch.dart';
import '../phone/deploy_http_client.dart';
import 'deploy_job.dart';
import 'deploy_trigger.dart';
import 'job_screen.dart';
import 'now_deploying_card.dart';
import 'restart_after_queue_tile.dart';
import 'waiting_deploy_row.dart';

/// The deploy queue on the phone: the deploy running now, then the deploys
/// waiting behind it in order. The Mac shows the same in its queue rail.
///
/// [activeDeploy] is owned by the caller, which rebuilds this screen whenever
/// it reports a change (the tab bar shows the queue length too).
class const DeployQueueScreen({
  super.key,
  required final DeployTrigger trigger,
  required final ActiveDeployWatch activeDeploy,
}) extends StatefulWidget {
  @override
  State<DeployQueueScreen> createState() => _DeployQueueScreenState();
}

class _DeployQueueScreenState() extends State<DeployQueueScreen> {
  Map<String, Uint8List> _iconsByProjectId = const {};

  @override
  void initState() {
    super.initState();
    unawaited(_loadIconsByProjectId());
  }

  Future<void> _loadIconsByProjectId() async {
    try {
      final projects = await widget.trigger.listProjects();
      if (!mounted) return;
      setState(() {
        _iconsByProjectId = {
          for (final project in projects)
            if (project.iconPngBytes != null)
              project.projectId: project.iconPngBytes!,
        };
      });
    } on ServerUnreachableException {
      // The unreachable strip says it; the rows do without icons.
    } catch (error) {
      if (!mounted) return;
      context.textSnackBar('Could not load app icons: $error');
    }
  }

  Future<void> _showJobScreen(DeployJob job) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) =>
            JobScreen(trigger: widget.trigger, initialJob: job),
      ),
    );
  }

  Future<void> _tryAction(
    Future<void> Function() action, {
    required String failureMessage,
  }) async {
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      context.textSnackBar('$failureMessage: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    return EScaffoldShell(
      contentMaxWidth: ELayout.feedContentMaxWidth,
      appBar: EAppHeader(
        eyebrow: AppIdentity.displayName,
        title: 'Queue',
        actions: [
          TextButton(
            onPressed: () => unawaited(widget.activeDeploy.refresh()),
            child: const Text('Refresh'),
          ),
        ],
      ),
      body: widget.activeDeploy.hasQueuePanelContent
          ? _nowAndUpNext()
          : _idleMessage(),
    );
  }

  Widget _idleMessage() {
    return const EEmptyState(
      icon: Icons.check_circle_outline_rounded,
      title: 'Queue is idle',
      message: 'Nothing is deploying or waiting. Start one from Deploy.',
    );
  }

  Widget _nowAndUpNext() {
    final ActiveDeployWatch activeDeploy = widget.activeDeploy;
    final EdgeInsets pagePadding = ELayout.pagePadding
        .copyWith(left: ELayout.spaceXl, right: ELayout.spaceXl)
        .plusBottomInset(context);
    return EPullToRefresh(
      onRefresh: activeDeploy.refresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: pagePadding.copyWith(bottom: 0),
            sliver: SliverToBoxAdapter(child: _nowSection()),
          ),
          SliverPadding(
            padding: pagePadding.copyWith(top: 0, bottom: 0),
            sliver: SliverToBoxAdapter(child: _upNextHeader()),
          ),
          SliverPadding(
            padding: pagePadding.copyWith(top: 0, bottom: 0),
            sliver: _upNextList(),
          ),
          SliverPadding(
            padding: pagePadding.copyWith(top: ELayout.spaceSm),
            sliver: SliverToBoxAdapter(
              child: activeDeploy.restartAfterQueue
                  ? const RestartAfterQueueTile()
                  : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _nowSection() {
    final DeployJob? ongoing = widget.activeDeploy.ongoing;
    if (ongoing == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionLabel('Now'),
        NowDeployingCard(
          key: ValueKey(ongoing.jobId),
          job: ongoing,
          iconPngBytes: _iconsByProjectId[ongoing.projectId],
          remaining: widget.activeDeploy.ongoingRemainingEstimate,
          onActivated: () => unawaited(_showJobScreen(ongoing)),
          onCancel: () => unawaited(
            _tryAction(
              widget.activeDeploy.cancelOngoing,
              failureMessage: 'Could not cancel deploy',
            ),
          ),
        ),
      ],
    );
  }

  Widget _upNextHeader() {
    final int waitingCount = widget.activeDeploy.waiting.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionLabel('Up next', count: waitingCount),
        if (waitingCount == 0)
          Padding(
            padding: const EdgeInsets.only(bottom: ELayout.spaceSm),
            child: Text('Nothing queued', style: EText.caption),
          ),
      ],
    );
  }

  Widget _upNextList() {
    final List<DeployJob> waiting = widget.activeDeploy.waiting;
    return SliverReorderableList(
      itemCount: waiting.length,
      proxyDecorator: (child, index, animation) => child,
      onReorderItem: _reorderWaiting,
      itemBuilder: (context, index) {
        final DeployJob job = waiting[index];
        return Padding(
          key: ValueKey(job.jobId),
          padding: const EdgeInsets.only(bottom: ELayout.spaceSm),
          child: WaitingDeployRow(
            job: job,
            position: index + 1,
            reorderIndex: index,
            iconPngBytes: _iconsByProjectId[job.projectId],
            onRemove: () => unawaited(
              _tryAction(
                () => widget.activeDeploy.cancelWaiting(job.jobId),
                failureMessage: 'Could not remove deploy',
              ),
            ),
          ),
        );
      },
    );
  }

  void _reorderWaiting(int oldIndex, int newIndex) {
    if (newIndex == oldIndex) return;
    unawaited(
      _tryAction(
        () => widget.activeDeploy.reorderWaiting(
          jobId: widget.activeDeploy.waiting[oldIndex].jobId,
          toIndex: newIndex,
        ),
        failureMessage: 'Could not reorder queue',
      ),
    );
  }

  Widget _sectionLabel(String title, {int? count}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        2,
        ELayout.spaceLg,
        0,
        ELayout.spaceSm,
      ),
      child: Row(
        children: [
          Text(
            title.toUpperCase(),
            style: EText.label.small.copyWith(
              color: EColors.textMuted,
              letterSpacing: 1.4,
            ),
          ),
          if (count != null && count > 0) ...[
            ELayout.hSpace.sm,
            Text(
              '$count',
              style: EText.mono.copyWith(
                color: EColors.accentGlow,
                fontSize: ELayout.typeSize(12),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
