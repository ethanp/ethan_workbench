import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_checklist.dart';
import '../deploy/deploy_job.dart';
import '../deploy/deploy_trigger.dart';
import '../deploy/job_screen.dart';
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
  bool _loading = false;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    _timer = Timer.periodic(const Duration(seconds: 8), (_) {
      unawaited(_refresh());
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_loading) return;
    _loading = true;
    try {
      final plans = await widget.fetchPlans();
      if (!mounted) return;
      setState(() {
        _plans = plans;
        _lastRead = DateTime.now();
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
    } catch (_) {
      if (mounted) setState(() => _offline = true);
    } finally {
      _loading = false;
    }
  }

  Future<DeployJob?> _fetchJob(String id) async {
    try {
      return await widget.trigger.fetchJob(id);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final plans = _plans;
    if (plans == null) {
      return Center(
        child: _offline
            ? TextButton(
                onPressed: _refresh,
                child: const Text('Could not load plans. Retry'),
              )
            : const CircularProgressIndicator(),
      );
    }
    final plan = plans.where((plan) => plan.id == _planId).firstOrNull;
    return Column(
      children: [
        if (_offline)
          ListTile(
            title: const Text('Mac unavailable'),
            subtitle: Text('Last updated ${_lastRead?.toLocal()}'),
            trailing: TextButton(
              onPressed: _refresh,
              child: const Text('Retry'),
            ),
          ),
        Expanded(child: plan == null ? _planList(plans) : _planPage(plan)),
      ],
    );
  }

  Widget _planList(List<ImplementationPlan> plans) {
    if (plans.isEmpty) return const Center(child: Text('No plans recorded'));
    return ListView(
      children: [
        for (final plan in plans)
          ListTile(
            title: Text(plan.title),
            subtitle: Text(plan.objective),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() => _planId = plan.id),
          ),
      ],
    );
  }

  Widget _planPage(ImplementationPlan plan) {
    final assignment = plan.assignments
        .where((assignment) => assignment.id == _assignmentId)
        .firstOrNull;
    final next = plan.assignments
        .where(
          (assignment) =>
              assignment.state == AssignmentState.pending &&
              plan.outstandingPrerequisites(assignment).isEmpty,
        )
        .firstOrNull;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 720;
        final assignments = ListView(
          children: [
            ListTile(
              leading: const Icon(Icons.arrow_back),
              title: const Text('All plans'),
              onTap: () => setState(() {
                _planId = null;
                _assignmentId = null;
              }),
            ),
            ListTile(title: Text(plan.title), subtitle: Text(plan.objective)),
            ListTile(
              title: const Text('Plan document'),
              subtitle: SelectableText(plan.documentPath),
            ),
            if (next != null)
              ListTile(
                title: const Text('Next ready assignment'),
                subtitle: Text(next.title),
                onTap: () => _select(next),
              ),
            for (final track
                in plan.assignments.map((item) => item.track).toSet()) ...[
              ListTile(
                title: Text(
                  track,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              for (final item in plan.assignments.where(
                (item) => item.track == track,
              ))
                ListTile(
                  selected: item.id == _assignmentId,
                  title: Text('${item.id}. ${item.title}'),
                  subtitle: Text(
                    [
                      _status(plan, item),
                      ?item.owner,
                      if (item.needsOwner) 'Needs you',
                    ].join(' · '),
                  ),
                  onTap: () => _select(item),
                ),
            ],
          ],
        );
        if (!wide) {
          return assignment == null
              ? assignments
              : _detail(plan, assignment, showBack: true);
        }
        return Row(
          children: [
            SizedBox(width: 330, child: assignments),
            const VerticalDivider(width: 1),
            Expanded(
              child: assignment == null
                  ? const Center(child: Text('Select an assignment'))
                  : _detail(plan, assignment, showBack: false),
            ),
          ],
        );
      },
    );
  }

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
    return ListView(
      children: [
        if (showBack)
          ListTile(
            leading: const Icon(Icons.arrow_back),
            title: const Text('Assignments'),
            onTap: () => setState(() => _assignmentId = null),
          ),
        ListTile(
          title: Text('${assignment.id}. ${assignment.title}'),
          subtitle: Text(_status(plan, assignment)),
        ),
        if (assignment.owner case final owner?)
          ListTile(
            title: Text(owner),
            subtitle: session == null ? null : SelectableText(session),
            trailing: session != null && widget.hasSession(session)
                ? TextButton(
                    onPressed: () => widget.openSession(session),
                    child: const Text('Session'),
                  )
                : null,
          ),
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
    );
  }

  Widget _evidence(String title, String value) =>
      ListTile(title: Text(title), subtitle: SelectableText(value));

  Widget _release(String jobId) {
    final job = _jobs[jobId];
    if (job == null) return _evidence('Deploy evidence unavailable', jobId);
    return ListTile(
      title: Text('${job.projectName} · ${job.platform.deployTargetLabel}'),
      subtitle: Text(
        _offline ? 'Last seen: ${_releaseStatus(job)}' : _releaseStatus(job),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => JobScreen(trigger: widget.trigger, initialJob: job),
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
    };
  }
}
