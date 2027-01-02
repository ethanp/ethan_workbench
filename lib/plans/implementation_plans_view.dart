import 'dart:async';

import 'package:clock/clock.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_checklist.dart';
import '../deploy/deploy_job.dart';
import '../deploy/deploy_trigger.dart';
import '../deploy/job_screen.dart';
import '../mac_status/mac_status_kind.dart';
import '../mac_status/one_read_at_a_time.dart';
import '../phone/mac_presence.dart';
import '../phone/server_unreachable_notice.dart';
import '../phone/synced_workbench_data.dart';
import 'implementation_plan.dart';

class const ImplementationPlansView({
  super.key,
  required final Future<List<ImplementationPlan>> Function() fetchPlans,
  required final DeployTrigger trigger,
  required final void Function(String) openSession,
  required final bool Function(String) hasSession,
}) extends StatefulWidget {
  @override
  State<ImplementationPlansView> createState() =>
      _ImplementationPlansViewState();
}

class _ImplementationPlansViewState() extends State<ImplementationPlansView> {
  List<ImplementationPlan>? _plans;
  Map<String, DeployJob> _jobs = {};
  String? _planId;
  String? _assignmentId;
  DateTime? _lastRead;
  bool _offline = false;
  NotSyncedYet? _notSynced;
  late final _refresh = OneReadAtATime(_readPlans);
  late final StreamSubscription<void> _statusChanges;

  static const _shownKinds = {
    MacStatusKind.plans,
    // For the deploys of an assignment.
    MacStatusKind.deployQueue,
  };

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    _statusChanges = widget.trigger.statusUpdates
        .changes(
          _shownKinds,
          withDeployHistory: true,
          pollEvery: const Duration(seconds: 8),
        )
        .listen((_) => unawaited(_refresh()));
  }

  @override
  void dispose() {
    unawaited(_statusChanges.cancel());
    super.dispose();
  }

  Future<void> _readPlans() async {
    try {
      final plans = await widget.fetchPlans();
      if (!mounted) return;
      setState(() {
        _plans = plans;
        _lastRead = clock.now();
        _offline = false;
      });
      final ids = <String>{
        for (final plan in plans)
          if (plan.id == _planId)
            for (final assignment in plan.assignments)
              if (assignment.id == _assignmentId) ...assignment.deployJobIds,
      };
      final jobs = (await Future.wait(ids.map(_fetchJob))).nonNulls;
      if (!mounted) return;
      setState(() => _jobs = {for (final job in jobs) job.jobId: job});
    } on NotSyncedYet catch (notSynced) {
      if (mounted) setState(() => _notSynced = notSynced);
    } catch (_) {
      if (mounted) setState(() => _offline = true);
    }
  }

  Future<DeployJob?> _fetchJob(String id) async {
    try {
      return await widget.trigger.fetchJob(id);
    } catch (_) {
      return null;
    }
  }

  static const _listWidth = 340.0;
  static const _twoPaneMinWidth = 720.0;

  @override
  Widget build(BuildContext context) => ShowsMacStatus(
    statusUpdates: widget.trigger.statusUpdates,
    kinds: _shownKinds,
    child: _body(),
  );

  Widget _body() {
    final plans = _plans;
    if (plans == null) {
      if (_notSynced case final NotSyncedYet notSynced) {
        return NotSyncedYetNotice(notSynced);
      }
      return Center(
        child: _offline
            ? TextButton(
                onPressed: () => unawaited(_refresh()),
                child: const Text('Could not load plans. Retry'),
              )
            : const CircularProgressIndicator(),
      );
    }
    final plan = plans.where((plan) => plan.id == _planId).firstOrNull;
    return Column(
      children: [
        if (_offline) _unavailableNotice(),
        Expanded(child: plan == null ? _planList(plans) : _planPage(plan)),
      ],
    );
  }

  Widget _unavailableNotice() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: ELayout.spaceLg),
    child: Row(
      children: [
        Text('Mac unavailable', style: EText.label.medium),
        ELayout.hSpace.sm,
        Expanded(
          child: Text(
            'Last updated ${TimeOfDay.fromDateTime(_lastRead!).format(context)}',
            style: EText.caption,
          ),
        ),
        TextButton(
          onPressed: () => unawaited(_refresh()),
          child: const Text('Retry'),
        ),
      ],
    ),
  );

  Widget _planList(List<ImplementationPlan> plans) {
    if (plans.isEmpty) return const Center(child: Text('No plans recorded'));
    return EPageScrollView(
      selectable: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final plan in plans)
            ECard(
              margin: const EdgeInsets.only(bottom: ELayout.spaceSm),
              padding: const EdgeInsets.all(ELayout.spaceMd),
              onActivated: () => setState(() => _planId = plan.id),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(plan.title, style: EText.cardTitle),
                  Text(plan.objective, style: EText.caption),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _planPage(ImplementationPlan plan) {
    final assignment = plan.assignments
        .where((assignment) => assignment.id == _assignmentId)
        .firstOrNull;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < _twoPaneMinWidth) {
          return assignment == null
              ? _assignmentList(plan)
              : _detail(plan, assignment, showBack: true);
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: _listWidth, child: _assignmentList(plan)),
            const VerticalDivider(width: 1),
            Expanded(
              child: assignment == null
                  ? Padding(
                      padding: ELayout.pagePadding,
                      child: Text('Select an assignment', style: EText.caption),
                    )
                  : _detail(plan, assignment, showBack: false),
            ),
          ],
        );
      },
    );
  }

  Widget _assignmentList(ImplementationPlan plan) {
    final next = plan.assignments
        .where(
          (assignment) =>
              assignment.state == AssignmentState.pending &&
              plan.outstandingPrerequisites(assignment).isEmpty,
        )
        .firstOrNull;
    return EPageScrollView(
      selectable: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _back('All plans', () {
            setState(() {
              _planId = null;
              _assignmentId = null;
            });
          }),
          Text(plan.title, style: EText.sectionTitle),
          Text(plan.objective, style: EText.caption),
          SelectableText(plan.documentPath, style: EText.caption),
          for (final track
              in plan.assignments.map((item) => item.track).toSet()) ...[
            ELayout.vSpace.md,
            Text(track, style: EText.frameTitle),
            for (final item in plan.assignments.where(
              (item) => item.track == track,
            ))
              _assignmentRow(plan, item, isNext: item == next),
          ],
        ],
      ),
    );
  }

  Widget _back(String label, VoidCallback onActivated) => Align(
    alignment: Alignment.centerLeft,
    child: EIconLabelButton(
      icon: Icons.arrow_back,
      label: label,
      onPressed: onActivated,
    ),
  );

  Widget _assignmentRow(
    ImplementationPlan plan,
    ImplementationAssignment item, {
    required bool isNext,
  }) {
    final caption = [
      ?item.owner,
      if (isNext) 'Next',
      if (item.needsOwner) 'Needs you',
    ].join(' · ');
    return Material(
      color: item.id == _assignmentId ? EColors.accentSoft : Colors.transparent,
      borderRadius: ELayout.borderRadiusSm,
      child: InkWell(
        borderRadius: ELayout.borderRadiusSm,
        onTap: () => _select(item),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ELayout.spaceSm,
            vertical: ELayout.spaceXs,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${item.id}. ${item.title}', style: EText.body.medium),
                    if (caption.isNotEmpty) Text(caption, style: EText.caption),
                  ],
                ),
              ),
              ELayout.hSpace.sm,
              _statusChip(plan, item),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusChip(
    ImplementationPlan plan,
    ImplementationAssignment assignment,
  ) => EStatusChip(
    label: _wasInProgress(assignment)
        ? 'Was in progress'
        : _status(plan, assignment),
    tone: switch (assignment.state) {
      _ when _wasInProgress(assignment) => EStatusTone.muted,
      AssignmentState.pending || AssignmentState.unknown => EStatusTone.muted,
      AssignmentState.inProgress => EStatusTone.accent,
      AssignmentState.blocked => EStatusTone.warning,
      AssignmentState.handoffSubmitted => EStatusTone.pending,
      AssignmentState.accepted => EStatusTone.success,
    },
  );

  /// With the Mac away it may have been handed over since.
  bool _wasInProgress(ImplementationAssignment assignment) =>
      assignment.state == AssignmentState.inProgress &&
      MacPresence.isAway(context);

  void _select(ImplementationAssignment item) {
    setState(() => _assignmentId = item.id);
    unawaited(_refresh());
  }

  Widget _detail(
    ImplementationPlan plan,
    ImplementationAssignment assignment, {
    required bool showBack,
  }) {
    final session = assignment.sessionId;
    return EPageScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showBack)
            _back('Assignments', () => setState(() => _assignmentId = null)),
          Text(
            '${assignment.id}. ${assignment.title}',
            style: EText.sectionTitle,
          ),
          ELayout.vSpace.xs,
          _statusChip(plan, assignment),
          if (assignment.owner case final owner?) _evidence('Owner', owner),
          if (session != null) ...[
            _evidence('Session', session),
            if (widget.hasSession(session))
              TextButton(
                onPressed: () => widget.openSession(session),
                child: const Text('Open session'),
              ),
          ],
          if (assignment.prerequisites.isNotEmpty)
            _evidence('Prerequisites', assignment.prerequisites.join(', ')),
          if (assignment.revision case final revision?)
            _evidence('Checkout revision', revision),
          if (assignment.note case final note?)
            _evidence(assignment.needsOwner ? 'Needs you' : 'Note', note),
          if (assignment.reportedTests case final tests?)
            _evidence('Reported tests', tests),
          if (assignment.verifiedTests case final tests?)
            _evidence('Verified tests', tests),
          for (final jobId in assignment.deployJobIds) _release(jobId),
        ],
      ),
    );
  }

  Widget _evidence(String title, String value) => Padding(
    padding: const EdgeInsets.only(top: ELayout.spaceMd),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: EText.caption),
        Text(value, style: EText.body.medium),
      ],
    ),
  );

  Widget _release(String jobId) {
    final job = _jobs[jobId];
    if (job == null) return _evidence('Deploy evidence unavailable', jobId);
    return Padding(
      padding: const EdgeInsets.only(top: ELayout.spaceMd),
      child: InkWell(
        onTap: () => Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => JobScreen(trigger: widget.trigger, initialJob: job),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${job.projectName} · ${job.platform.deployTargetLabel}',
                  style: EText.caption,
                ),
                Text(
                  _offline || MacPresence.isAway(context)
                      ? 'Last seen: ${_releaseStatus(job)}'
                      : _releaseStatus(job),
                  style: EText.body.medium,
                ),
              ],
            ),
            ELayout.hSpace.sm,
            const Icon(Icons.chevron_right, size: 18),
          ],
        ),
      ),
    );
  }

  String _releaseStatus(DeployJob job) => switch (job.installStep?.status) {
    _ when job.status == DeployJobStatus.notOnPhone => 'Not on iPhone',
    DeployChecklistItemStatus.done => 'Installed',
    DeployChecklistItemStatus.active => 'Installing',
    DeployChecklistItemStatus.failed => 'Install failed',
    _ when job.status.isWaiting => 'Queued',
    _ when job.status == DeployJobStatus.succeeded => 'Install unverified',
    _ => job.activeStageLabel ?? job.status.pillLabel,
  };

  String _status(ImplementationPlan plan, ImplementationAssignment assignment) {
    return switch (assignment.state) {
      AssignmentState.pending => switch (plan.outstandingPrerequisites(
        assignment,
      )) {
        [] => 'Ready',
        final prerequisites => 'Waiting for ${prerequisites.join(', ')}',
      },
      AssignmentState.inProgress => 'In progress',
      AssignmentState.blocked => 'Blocked',
      AssignmentState.handoffSubmitted => 'Handoff submitted',
      AssignmentState.accepted => 'Accepted',
      AssignmentState.unknown => 'Unknown',
    };
  }
}
