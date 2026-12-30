import 'agent_work.dart';

enum TimelineStretchKind() {
  doneStep,
  currentStep,
  needsYou,
  installed,
}

/// A stretch of a session's time, and what it was spent on.
class const TimelineStretch({
  required final TimelineStretchKind kind,
  required final String label,
  required final DateTime from,
  required final DateTime to,
});

/// Where a session's time went, as far as it has shown: the steps of its own
/// plan, the question it waits on, and what it installed. Nothing is filled in
/// for time it says nothing about.
class const SessionTimeline(final List<TimelineStretch> stretches) {
  factory of(AgentWork agent, DateTime now) {
    final bool isFinished = agent.state == AgentState.finished;
    final bool isAsking = agent.state == AgentState.waitingForAnswer;
    final DateTime? stateSince = agent.stateSince;
    final stretches = <TimelineStretch>[];
    void add(
      TimelineStretchKind kind,
      String label,
      DateTime from,
      DateTime to,
    ) => stretches.add(
      TimelineStretch(
        kind: kind,
        label: label,
        from: from.isAfter(to) ? to : from,
        to: to,
      ),
    );

    DateTime? reachedAt = agent.progress.planBeganAt;
    for (final step in agent.progress.plan) {
      final DateTime? doneAt = step.doneAt;
      if (doneAt == null) continue;
      add(
        TimelineStretchKind.doneStep,
        step.title,
        reachedAt ?? doneAt,
        doneAt,
      );
      reachedAt = doneAt;
    }
    final DateTime? currentUntil = isAsking ? stateSince : now;
    if (agent.progress.currentStep case final step?
        when !isFinished && reachedAt != null && currentUntil != null) {
      add(TimelineStretchKind.currentStep, step.title, reachedAt, currentUntil);
    }
    if (agent.progress.plan.isEmpty && stateSince != null) {
      if (agent.state == AgentState.working) {
        add(
          TimelineStretchKind.currentStep,
          'Working, no plan',
          stateSince,
          now,
        );
      }
      if (isFinished) {
        add(TimelineStretchKind.doneStep, 'Ended', stateSince, stateSince);
      }
    }
    for (final install in agent.progress.installs) {
      final DateTime from = reachedAt != null && reachedAt.isBefore(install.at)
          ? reachedAt
          : install.at;
      add(TimelineStretchKind.installed, install.caption, from, install.at);
      reachedAt = install.at;
    }
    if (isAsking && stateSince != null) {
      add(TimelineStretchKind.needsYou, '? you', stateSince, now);
    }
    return SessionTimeline(stretches);
  }

  DateTime? get beganAt => stretches.isEmpty
      ? null
      : stretches
            .map((stretch) => stretch.from)
            .reduce((a, b) => a.isBefore(b) ? a : b);
}
