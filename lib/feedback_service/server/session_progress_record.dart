import '../../feedback/session_progress.dart';
import 'stored_json.dart';

/// What a session working on feedback has shown so far: its own plan, what it
/// said and did and when, the tokens it used, and whether its changes are on
/// main. Built up one report at a time; nothing here guesses how far along the
/// session is.
extension type const SessionProgressRecord(Map<String, dynamic> json) {
  static const _maxDiaryEntries = 60;
  static const _maxSpans = 300;

  /// The fields of a report of this kind that are wrong or unknown.
  static List<String> wrongFieldsOf(Map<String, dynamic> report) => [
    for (final MapEntry(:key, :value) in report.entries)
      if (!_isValidField(key, value)) key,
  ];

  static bool _isValidField(String name, Object? value) => switch (name) {
    'step' || 'note' || 'fingerprint' => value is String,
    'saidAt' => value is String && DateTime.tryParse(value) != null,
    'activity' =>
      value != SessionActivity.unknown.name &&
          SessionActivity.values.asNameMap().containsKey(value),
    'files' => value is List && value.every((path) => path is String),
    'hasLanded' || 'hasStopped' => value is bool,
    'landedInputs' =>
      value is Map &&
          value.entries.every(
            (input) =>
                (input.key as String).isNotEmpty &&
                input.value is String &&
                RegExp(r'^[0-9a-f]{64}$').hasMatch(input.value as String),
          ),
    'claudeAppSession' =>
      value is Map &&
          value.entries.every(
            (id) =>
                const ['remoteControlId', 'desktopId'].contains(id.key) &&
                id.value is String &&
                RegExp(r'^[\w-]+$').hasMatch(id.value as String),
          ),
    'tokens' =>
      value is Map &&
          [
            'newInput',
            'reread',
            'written',
          ].every((kind) => value[kind] is int && (value[kind] as int) >= 0),
    _ => false,
  };

  /// This after [report], made at [now]. What a report leaves out stays as it
  /// was. `files` is everything the copy holds that main does not, so it is
  /// empty both after landing and after taking a change back: only `hasLanded`
  /// tells the two apart.
  SessionProgressRecord after(Map<String, dynamic> report, String now) {
    final String step = report.text('step')!;
    final Map<String, dynamic> next = {
      ...json,
      'step': step,
      'updatedAt': now,
      'spans': json.objects('spans'),
      'diary': json.objects('diary'),
    };
    // A command reports when it begins and again when it ends, under the same
    // step, so the step's start outlasts the reports about it.
    if (step != json['step']) next['stepStartedAt'] = now;

    // Each report counts from the start, so the latest replaces the one before.
    final Object? tokens = report['tokens'];
    if (tokens != null) next['tokens'] = tokens;
    final String? note = report.text('note');
    if (note != null && note.isNotEmpty && note != next['note']) {
      next['note'] = note;
      next['diary'] = _latest([
        ...next.objects('diary'),
        {'at': report['saidAt'] ?? now, 'text': note},
      ], _maxDiaryEntries);
    }
    final String? activity = report.text('activity');
    if (activity != null &&
        next.objects('spans').lastOrNull?['activity'] != activity) {
      next['spans'] = _latest([
        ...next.objects('spans'),
        {'at': now, 'activity': activity},
      ], _maxSpans);
    }
    final List<dynamic>? files = report['files'] as List?;
    final String? fingerprint = report.text('fingerprint');
    final bool hasLanded = report['hasLanded'] == true;
    final bool hasFiles = files?.isNotEmpty ?? false;
    // A command after which the files differ was changing them, whatever it
    // looked like. Without an earlier look at them there is nothing to differ
    // from.
    final bool hasNewContent =
        hasFiles &&
        json['fingerprint'] != null &&
        fingerprint != json['fingerprint'];
    final List<Map<String, dynamic>> spans = next.objects('spans');
    if (hasNewContent &&
        !hasLanded &&
        const ['reading', 'running'].contains(spans.lastOrNull?['activity'])) {
      next['spans'] = [
        ...spans.take(spans.length - 1),
        {...spans.last, 'activity': 'changing'},
      ];
    }
    if (files != null &&
        fingerprint != next['fingerprint'] &&
        !hasLanded &&
        next['landedAt'] == null) {
      next['files'] = files;
      next['fingerprint'] = fingerprint;
    } else if (hasFiles &&
        next['landedAt'] != null &&
        fingerprint != next['fingerprint']) {
      // More work after landing: what was on main is no longer all of it.
      next
        ..['files'] = files
        ..['fingerprint'] = fingerprint
        ..remove('landedAt')
        ..remove('landedInputs');
    }
    if (hasLanded) {
      next['landedAt'] ??= now;
      final Object? landedInputs = report['landedInputs'];
      if (landedInputs != null) next['landedInputs'] = landedInputs;
    }
    next.removeWhere((key, value) => value == null);
    return SessionProgressRecord(next);
  }

  /// With [summary] beside what was said at [at], for the diary to show in its
  /// place; empty hides that sentence. Unchanged when nothing was said then.
  SessionProgressRecord summarized(String at, String summary) =>
      SessionProgressRecord({
        ...json,
        'diary': [
          for (final sentence in json.objects('diary'))
            sentence['at'] == at ? {...sentence, 'summary': summary} : sentence,
        ],
      });

  /// With the steps Claude wrote, each `{ title, item? }`, of which the first
  /// [done] are done. `item` is the id of the one it serves, of those worked as
  /// one. A step keeps the time it was first done, by its title.
  SessionProgressRecord planned(
    List<Map<String, dynamic>> steps, {
    required int done,
    required String now,
  }) {
    final Map<Object?, Object?> doneAtByTitle = {
      for (final step in json.objects('plan')) step['title']: step['doneAt'],
    };
    return SessionProgressRecord({
      ...json,
      'updatedAt': now,
      'plan': [
        for (final (int index, Map<String, dynamic> step) in steps.indexed)
          index < done
              ? {...step, 'doneAt': doneAtByTitle[step['title']] ?? now}
              : step,
      ],
    });
  }

  /// As it is served, with what follows from the files worked out.
  Map<String, dynamic> served({String? stoppedAt}) {
    final Map<String, dynamic> shown = {...json}..remove('fingerprint');
    return shown.patched({
      'stoppedAt': stoppedAt,
      'files': json['files'] ?? const [],
      'spans': json.objects('spans'),
      'diary': json.objects('diary'),
      'plan': json.objects('plan'),
    });
  }

  static List<Map<String, dynamic>> _latest(
    List<Map<String, dynamic>> entries,
    int count,
  ) => entries.length <= count
      ? entries
      : entries.sublist(entries.length - count);
}
