import 'package:intl/intl.dart';

import '../version_skew/known_names.dart';

/// What a session spends its time on.
enum SessionActivity() {
  reading,
  changing,
  testing,
  running,
  shipping,

  /// A dialog of its is open, for the user to answer.
  waiting,

  /// What another version wrote and this one does not know.
  unknown;

  /// What its time is told as. A command that reads as a test run says what the
  /// session is doing now, not how long testing took: `scripts/timed_test`
  /// measures that.
  SessionActivity get timedAs => this == testing ? running : this;
}

/// One step of the plan the session wrote for itself.
class const PlanStep({
  required final String title,

  /// Null until the session says it has finished the step.
  final DateTime? doneAt,

  /// The id of the feedback it serves, of those worked as one; null for a step
  /// that serves them all.
  final String? item,
}) {
  factory fromJson(Map<String, dynamic> json) => PlanStep(
    title: json['title'] as String,
    doneAt: DateTime.tryParse(json['doneAt'] as String? ?? ''),
    item: json['item'] as String?,
  );

  Map<String, Object?> toJson() => {
    'title': title,
    'doneAt': doneAt?.toUtc().toIso8601String(),
    'item': ?item,
  };
}

/// From [startedAt] until the next span, the session was at [activity].
class const ActivitySpan({
  required final SessionActivity activity,
  required final DateTime startedAt,
});

/// Something the session said about the work.
class const SessionSentence({
  required final DateTime at,
  required final String text,

  /// The line for the owner; empty when the sentence holds nothing for them,
  /// null until it is written.
  final String? summary,
});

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
/// at how far along it is: the plan is the session's own.
class const FeedbackProgress({
  /// Its current action, such as `Running workbench tests`.
  required final String step,
  required final DateTime updatedAt,

  /// When it began [step]; null for a report older than this record.
  final DateTime? stepStartedAt,

  /// When it ended its turn without finishing.
  final DateTime? stoppedAt,
  final List<PlanStep> plan = const [],

  /// Oldest first.
  final List<SessionSentence> diary = const [],

  /// Oldest first.
  final List<ActivitySpan> spans = const [],

  /// Null when nothing has counted them.
  final TokenCounts? tokens,
  final DateTime? landedAt,
  final Map<String, String> landedInputs = const {},
}) {
  /// A session on one action for longer than this may be stuck.
  static const longestUnremarkedStep = Duration(minutes: 15);

  bool isLikelyStuckAt(DateTime now) =>
      now.difference(stepStartedAt ?? updatedAt) > longestUnremarkedStep;

  /// Whether what it last did was commit, push or install.
  bool get isInShippingCommand =>
      spans.lastOrNull?.activity == SessionActivity.shipping;

  /// When work on the plan's first step began, as far as is known.
  DateTime? get planBeganAt => spans.firstOrNull?.startedAt;

  /// The step it is on: the first of [plan] not done. Null without a plan, and
  /// once every step is done.
  PlanStep? get currentPlanStep =>
      plan.where((planStep) => planStep.doneAt == null).firstOrNull;

  factory fromJson(Map<String, dynamic> json) {
    List<Map<String, dynamic>> listOf(String name) =>
        (json[name] as List<dynamic>? ?? const []).cast();
    DateTime? timeOf(String name) =>
        DateTime.tryParse(json[name] as String? ?? '');
    final tokens = json['tokens'] as Map<String, dynamic>?;
    return FeedbackProgress(
      step: json['step'] as String,
      updatedAt: DateTime.parse(json['updatedAt'] as String),
      stepStartedAt: timeOf('stepStartedAt'),
      stoppedAt: timeOf('stoppedAt'),
      plan: [
        for (final planStep in listOf('plan')) PlanStep.fromJson(planStep),
      ],
      diary: [
        for (final sentence in listOf('diary'))
          SessionSentence(
            at: DateTime.parse(sentence['at'] as String),
            text: sentence['text'] as String,
            summary: sentence['summary'] as String?,
          ),
      ],
      spans: [
        for (final span in listOf('spans'))
          ActivitySpan(
            activity: SessionActivity.values.namedOr(
              span['activity'],
              .unknown,
            ),
            startedAt: DateTime.parse(span['at'] as String),
          ),
      ],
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
    );
  }
}
