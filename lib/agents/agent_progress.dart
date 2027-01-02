import '../feedback/session_progress.dart';

/// An app a session's own deploy put on a device.
class const AgentInstall({
  /// As the deploy named it, such as `books`.
  required final String projectName,
  required final bool onPhone,
  required final DateTime at,
}) {
  factory fromJson(Map<String, dynamic> json) => AgentInstall(
    projectName: json['projectName'] as String,
    onPhone: json['onPhone'] as bool,
    at: DateTime.parse(json['at'] as String),
  );

  Map<String, Object?> toJson() => {
    'projectName': projectName,
    'onPhone': onPhone,
    'at': at.toUtc().toIso8601String(),
  };

  String get caption =>
      '$projectName installed on ${onPhone ? 'your iPhone' : 'the Mac'}';
}

/// The last test run whose output showed how it went.
class const ProvenTestRun({
  required final bool passed,
  required final DateTime at,

  /// How many passed, when the output said.
  final int? count,

  /// False once a file differs from what was tested.
  required final bool isSinceLastChange,
}) {
  String get caption {
    if (!passed) return 'Tests failed';
    if (!isSinceLastChange) return 'Tests passed before the last change';
    return switch (count) {
      null => 'Tests passed',
      1 => '1 test passed',
      final count => '$count tests passed',
    };
  }
}

/// Something a session's commands showed to be true, and when.
class const ProvenFact({
  required final String caption,
  required final DateTime at,
  final bool isFailure = false,

  /// What has happened since that lessens it.
  final String? since,
}) {
  /// With [moment] saying when it was, such as `3m ago`.
  String captionAt(String moment) => ['$caption $moment', ?since].join(', ');
}

/// How far a session is, as far as it has shown. Nothing here is a guess: the
/// plan is the session's own, and the rest is what its commands proved. Free of
/// Flutter: the command line reads it too.
class const AgentProgress({
  /// Empty when it wrote none where Workbench can see it.
  final List<PlanStep> plan = const [],

  /// When the session first showed [plan].
  final DateTime? planBeganAt,

  /// What its last command was for, in its own words.
  final String? lastStep,
  final DateTime? lastStepAt,
  final ProvenTestRun? testRun,
  final DateTime? committedAt,

  /// The latest of each app on each device.
  final List<AgentInstall> installs = const [],
}) {
  factory fromJson(Map<String, dynamic> json) {
    DateTime? timeOf(String name) =>
        DateTime.tryParse(json[name] as String? ?? '');
    final testRun = json['testRun'] as Map<String, dynamic>?;
    return AgentProgress(
      plan: [
        for (final step in json['plan'] as List<dynamic>? ?? const [])
          PlanStep.fromJson(step as Map<String, dynamic>),
      ],
      planBeganAt: timeOf('planBeganAt'),
      lastStep: json['lastStep'] as String?,
      lastStepAt: timeOf('lastStepAt'),
      testRun: testRun == null
          ? null
          : ProvenTestRun(
              passed: testRun['passed'] as bool,
              at: DateTime.parse(testRun['at'] as String),
              count: testRun['count'] as int?,
              isSinceLastChange: testRun['isSinceLastChange'] as bool,
            ),
      committedAt: timeOf('committedAt'),
      installs: [
        for (final install in json['installs'] as List<dynamic>? ?? const [])
          AgentInstall.fromJson(install as Map<String, dynamic>),
      ],
    );
  }

  Map<String, Object?> toJson() {
    String? moment(DateTime? at) => at?.toUtc().toIso8601String();
    return {
      'plan': [for (final step in plan) step.toJson()],
      'planBeganAt': moment(planBeganAt),
      'lastStep': lastStep,
      'lastStepAt': moment(lastStepAt),
      'testRun': testRun == null
          ? null
          : {
              'passed': testRun!.passed,
              'at': moment(testRun!.at),
              'count': testRun!.count,
              'isSinceLastChange': testRun!.isSinceLastChange,
            },
      'committedAt': moment(committedAt),
      'installs': [for (final install in installs) install.toJson()],
    };
  }

  /// The same facts with [plan] in place of the plan it had.
  AgentProgress planned(List<PlanStep> plan, {required DateTime? beganAt}) =>
      AgentProgress(
        plan: plan,
        planBeganAt: beganAt,
        lastStep: lastStep,
        lastStepAt: lastStepAt,
        testRun: testRun,
        committedAt: committedAt,
        installs: installs,
      );

  List<ProvenFact> get proven => [
    if (testRun case final testRun?)
      ProvenFact(
        caption: !testRun.passed || testRun.isSinceLastChange
            ? testRun.caption
            : 'Tests passed',
        at: testRun.at,
        isFailure: !testRun.passed,
        since: testRun.passed && !testRun.isSinceLastChange
            ? 'before the last change'
            : null,
      ),
    if (committedAt case final committedAt?)
      ProvenFact(caption: 'Committed', at: committedAt),
    for (final install in installs)
      ProvenFact(caption: install.caption, at: install.at),
  ];

  int get doneStepCount => plan.where((step) => step.doneAt != null).length;

  /// Null without a plan, and once every step is done.
  PlanStep? get currentStep =>
      plan.where((step) => step.doneAt == null).firstOrNull;

  /// `3 of 7 done · Now: Add the shelf`; null without a plan.
  String? planCaption({required bool isFinished}) {
    if (plan.isEmpty) return null;
    return [
      '$doneStepCount of ${plan.length} done',
      if (currentStep case final step?)
        '${isFinished ? 'Next' : 'Now'}: ${step.title}',
    ].join(' · ');
  }
}
