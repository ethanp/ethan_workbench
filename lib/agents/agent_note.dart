import 'agent_progress.dart';

/// One line of a session's log in `~/.claude/agent-work`, as the change hook
/// (change_record_hook.dart) writes it and `AgentChangeLog` reads it back: this
/// file alone decides what a note looks like. Free of `ethan_utils`, which the
/// compiled hook cannot import.
sealed class const AgentNote() {
  /// Throws a [FormatException] or [TypeError] for one it cannot read.
  factory fromJson(Map<String, dynamic> json) => isOfToolCall(json)
      ? AgentToolCall.fromJson(json)
      : AgentEvidence.fromJson(json);

  /// Whether a note tells who changed what, and not only how far a session is.
  static bool isOfToolCall(Map<String, dynamic> json) =>
      json.containsKey('startedAt');

  Map<String, Object?> toJson();
}

/// One tool call that may have changed files: an edit of [editedFile], or a
/// command, for which that is null.
///
///     {"startedAt": ms, "endedAt": ms, "file": "/absolute/path"}
class const AgentToolCall({
  required final DateTime startedAt,
  required final DateTime endedAt,
  required final String? editedFile,
}) extends AgentNote {
  /// The hook notes a call shortly after it ended, and its length without the
  /// time around it.
  static const _clockSlack = Duration(seconds: 2);

  factory fromJson(Map<String, dynamic> json) => AgentToolCall(
    startedAt: DateTime.fromMillisecondsSinceEpoch(json['startedAt'] as int),
    endedAt: DateTime.fromMillisecondsSinceEpoch(json['endedAt'] as int),
    editedFile: json['file'] as String?,
  );

  @override
  Map<String, Object?> toJson() => {
    'startedAt': startedAt.millisecondsSinceEpoch,
    'endedAt': endedAt.millisecondsSinceEpoch,
    'file': ?editedFile,
  };

  Duration get length => endedAt.difference(startedAt);

  bool wasRunningAt(DateTime moment) =>
      !moment.isBefore(startedAt.subtract(_clockSlack)) &&
      !moment.isAfter(endedAt.add(_clockSlack));
}

/// What one tool call showed of how far its session is. Null or empty for what
/// it did not show, which the note leaves out.
///
///     {"at": ms, "step": "Run every test",
///      "tests": {"passed": true, "count": 12, "beganAt": ms},
///      "hasCommitted": true,
///      "installs": [{"apps": "books", "onPhone": false}],
///      "plan": [{"title": "Add the shelf", "isDone": true}]}
class const AgentEvidence({
  required final DateTime at,

  /// The session's own words for the command.
  final String? step,
  final AgentTestRun? testRun,
  final bool hasCommitted = false,

  /// Each [AgentInstall.at] this note's [at].
  final List<AgentInstall> installs = const [],

  /// The whole checklist as the session showed it then. The plan of a session
  /// on feedback is not noted: the feedback service holds it
  /// (feedback_session_plans.dart).
  final List<AgentPlanStep>? plan,
}) extends AgentNote {
  factory fromJson(Map<String, dynamic> json) {
    final at = DateTime.fromMillisecondsSinceEpoch(json['at'] as int);
    final tests = json['tests'] as Map<String, dynamic>?;
    return AgentEvidence(
      at: at,
      step: json['step'] as String?,
      testRun: tests == null ? null : AgentTestRun.fromJson(tests),
      hasCommitted: json['hasCommitted'] as bool? ?? false,
      installs: [
        for (final install in json['installs'] as List<dynamic>? ?? const [])
          AgentInstall(
            projectName: (install as Map<String, dynamic>)['apps'] as String,
            onPhone: install['onPhone'] as bool,
            at: at,
          ),
      ],
      plan: switch (json['plan'] as List<dynamic>?) {
        null => null,
        final steps => [
          for (final step in steps)
            AgentPlanStep.fromJson(step as Map<String, dynamic>),
        ],
      },
    );
  }

  @override
  Map<String, Object?> toJson() => {
    'at': at.millisecondsSinceEpoch,
    'step': ?step,
    'tests': ?testRun?.toJson(),
    if (hasCommitted) 'hasCommitted': true,
    if (installs.isNotEmpty)
      'installs': [
        for (final install in installs)
          {'apps': install.projectName, 'onPhone': install.onPhone},
      ],
    if (plan case final plan?) 'plan': [for (final step in plan) step.toJson()],
  };

  bool get showsNothing =>
      step == null &&
      testRun == null &&
      !hasCommitted &&
      installs.isEmpty &&
      plan == null;
}

class const AgentTestRun({
  required final bool passed,
  required final int? count,
  required final DateTime beganAt,
}) {
  factory fromJson(Map<String, dynamic> json) => AgentTestRun(
    passed: json['passed'] as bool,
    count: json['count'] as int?,
    beganAt: DateTime.fromMillisecondsSinceEpoch(json['beganAt'] as int),
  );

  Map<String, Object?> toJson() => {
    'passed': passed,
    'count': ?count,
    'beganAt': beganAt.millisecondsSinceEpoch,
  };
}

class const AgentPlanStep({
  required final String title,
  required final bool isDone,
}) {
  factory fromJson(Map<String, dynamic> json) => AgentPlanStep(
    title: json['title'] as String,
    isDone: json['isDone'] as bool,
  );

  Map<String, Object?> toJson() => {'title': title, 'isDone': isDone};
}
