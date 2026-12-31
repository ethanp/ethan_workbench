import 'package:intl/intl.dart';

/// What a session spends its time on, in the order the diary's legend lists it.
enum SessionActivity() {
  reading,
  changing,
  running,
  shipping,

  /// A dialog of its is open, for the user to answer.
  waiting,
}

/// One step of the plan the session wrote for itself.
class const PlanStep({
  required final String title,

  /// Null until the session says it has finished the step.
  final DateTime? doneAt,
});

/// From [startedAt] until the next span, the session was at [activity].
class const ActivitySpan({
  required final SessionActivity activity,
  required final DateTime startedAt,
});

/// Something the session said about the work.
class const SessionSentence({
  required final DateTime at,
  required final String text,
});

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

/// The tokens a session has used, its subagents' included, by what they cost:
/// context reread from the cache is by far the cheapest, what Claude writes the
/// dearest.
class const TokenCounts({
  /// Input read for the first time, what was put in the cache included.
  required final int newInput,

  /// Context read again from the cache.
  required final int reread,
  required final int written,
}) {
  int get total => newInput + reread + written;

  TokenCounts operator +(TokenCounts other) => TokenCounts(
    newInput: newInput + other.newInput,
    reread: reread + other.reread,
    written: written + other.written,
  );

  /// Such as `1.21M tokens`.
  String get totalCaption => '${_shortened(total)} tokens';

  /// Such as `1.21M tokens: 1.11M reread, 90.4K new, 12.3K written`.
  String get caption =>
      '$totalCaption: ${_shortened(reread)} reread, '
      '${_shortened(newInput)} new, ${_shortened(written)} written';

  String _shortened(int tokens) =>
      NumberFormat.compact(locale: 'en_US').format(tokens);
}

/// A session on feedback that is no longer on screen as at work, with what it
/// had shown by its last report.
class const PastSession({
  required final DateTime startedAt,
  required final FeedbackProgress progress,
}) {
  /// From its start to its last report, waits for the user included.
  Duration get length => progress.updatedAt.difference(startedAt);

  factory fromJson(Map<String, dynamic> json) => PastSession(
    startedAt: DateTime.parse(json['startedAt'] as String),
    progress: FeedbackProgress.fromJson(
      json['progress'] as Map<String, dynamic>,
    ),
  );
}

/// What a session working on feedback has shown so far. Nothing here is a guess
/// at how far along it is: the plan is the session's own, and the rest is what
/// its changes and commands prove.
class const FeedbackProgress({
  /// Its current action, such as `Running workbench tests`.
  required final String step,
  required final DateTime updatedAt,

  /// When it ended its turn without finishing.
  final DateTime? stoppedAt,
  final List<PlanStep> plan = const [],

  /// Oldest first.
  final List<SessionSentence> diary = const [],

  /// Oldest first.
  final List<ActivitySpan> spans = const [],
  final int changedFileCount = 0,

  /// Whether the command it is running now is a test run.
  final bool isTesting = false,
  final DateTime? filesChangedAt,
  final ProvenTestRun? testRun,

  /// Null when nothing has counted them.
  final TokenCounts? tokens,
  final DateTime? landedAt,
  final Map<String, String> landedInputs = const {},
  final DateTime? serverDeployedAt,

  /// When the app was last installed on the phone, and on the Mac.
  final DateTime? phoneInstalledAt,
  final DateTime? macInstalledAt,

  /// Whether the changes reach the user only through a server deploy, or a
  /// phone install.
  final bool needsServerDeploy = false,
  final bool needsPhoneInstall = false,
}) {
  /// Whether what it last did was commit, push or install.
  bool get isInShippingCommand =>
      spans.lastOrNull?.activity == SessionActivity.shipping;

  /// The step it is on: the first of [plan] not done. Null without a plan, and
  /// once every step is done.
  PlanStep? get currentPlanStep =>
      plan.where((planStep) => planStep.doneAt == null).firstOrNull;

  factory fromJson(Map<String, dynamic> json) {
    List<Map<String, dynamic>> listOf(String name) =>
        (json[name] as List<dynamic>? ?? const []).cast();
    DateTime? timeOf(String name) =>
        DateTime.tryParse(json[name] as String? ?? '');
    DateTime? lastInstall({required bool onPhone}) => DateTime.tryParse(
      listOf('installs')
                  .where((install) => install['onPhone'] == onPhone)
                  .lastOrNull?['at']
              as String? ??
          '',
    );
    final tests = json['tests'] as Map<String, dynamic>?;
    final tokens = json['tokens'] as Map<String, dynamic>?;
    return FeedbackProgress(
      step: json['step'] as String,
      isTesting: json['isTesting'] as bool? ?? false,
      updatedAt: DateTime.parse(json['updatedAt'] as String),
      stoppedAt: timeOf('stoppedAt'),
      plan: [
        for (final planStep in listOf('plan'))
          PlanStep(
            title: planStep['title'] as String,
            doneAt: DateTime.tryParse(planStep['doneAt'] as String? ?? ''),
          ),
      ],
      diary: [
        for (final sentence in listOf('diary'))
          SessionSentence(
            at: DateTime.parse(sentence['at'] as String),
            text: sentence['text'] as String,
          ),
      ],
      spans: [
        for (final span in listOf('spans'))
          ActivitySpan(
            activity: SessionActivity.values.byName(span['activity'] as String),
            startedAt: DateTime.parse(span['at'] as String),
          ),
      ],
      changedFileCount: (json['files'] as List<dynamic>? ?? const []).length,
      filesChangedAt: timeOf('filesChangedAt'),
      testRun: tests == null
          ? null
          : ProvenTestRun(
              passed: tests['passed'] as bool,
              at: DateTime.parse(tests['at'] as String),
              count: tests['count'] as int?,
              isSinceLastChange: tests['isSinceLastChange'] as bool,
            ),
      tokens: tokens == null
          ? null
          : TokenCounts(
              newInput: tokens['newInput'] as int,
              reread: tokens['reread'] as int,
              written: tokens['written'] as int,
            ),
      landedAt: timeOf('landedAt'),
      landedInputs:
          (json['landedInputs'] as Map<String, dynamic>?)
              ?.cast<String, String>() ??
          const {},
      serverDeployedAt: timeOf('serverDeployedAt'),
      phoneInstalledAt: lastInstall(onPhone: true),
      macInstalledAt: lastInstall(onPhone: false),
      needsServerDeploy: json['needsServerDeploy'] as bool? ?? false,
      needsPhoneInstall: json['needsPhoneInstall'] as bool? ?? false,
    );
  }
}
