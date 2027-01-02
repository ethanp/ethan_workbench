/// Campaigns as the feedback service, the Mac and the apps share them: feedback
/// on a schedule, which keeps a list of the biggest wins of each repo.
library;

import 'win_design.dart';
import '../version_skew/known_names.dart';

/// When a campaign files its feedback, in the Mac's own time.
class const CampaignSchedule({
  /// As [DateTime.weekday] counts them, from Monday, 1.
  required final Set<int> weekdays,
  required final int minuteOfDay,
}) {
  static const _dayNames = [
    'Monday', 'Tuesday', 'Wednesday', 'Thursday', //
    'Friday', 'Saturday', 'Sunday',
  ];
  static const everyDay = {1, 2, 3, 4, 5, 6, 7};

  /// The latest time at or before [now] it was to run. Null without any day.
  DateTime? latestRunBefore(DateTime now) {
    for (var daysAgo = 0; daysAgo <= DateTime.daysPerWeek; daysAgo++) {
      final time = DateTime(
        now.year,
        now.month,
        now.day - daysAgo,
        minuteOfDay ~/ 60,
        minuteOfDay % 60,
      );
      if (weekdays.contains(time.weekday) && !time.isAfter(now)) return time;
    }
    return null;
  }

  String get timeCaption =>
      '${minuteOfDay ~/ 60}:${'${minuteOfDay % 60}'.padLeft(2, '0')}';

  /// Such as `Every day at 6:00` or `Mon and Thu at 18:30`.
  String get caption {
    final List<int> days = weekdays.toList()..sort();
    final String said = switch (days) {
      [] => 'No day',
      [1, 2, 3, 4, 5, 6, 7] => 'Every day',
      [1, 2, 3, 4, 5] => 'Weekdays',
      [final day] => '${_dayNames[day - 1]}s',
      [...final earlier, final last] =>
        '${earlier.map(shortDayName).join(', ')} and ${shortDayName(last)}',
    };
    return '$said at $timeCaption';
  }

  static String shortDayName(int weekday) =>
      _dayNames[weekday - 1].substring(0, 3);
}

/// Where the feedback filed for a win stands.
enum FiledWinState({required final String said}) {
  open(said: 'Filed'),
  shipped(said: 'Shipped'),
  dropped(said: 'Dropped'),
}

/// Something worth changing in a repo. Only what is recommended is ever one.
class const Win({
  required final String id,
  required final String title,

  /// One line: what is wrong now.
  required final String why,

  /// Whether the latest update of its list added it.
  final bool isNew = false,

  /// Left out of lists: read with one win.
  final WinDesign? design,

  /// The feedback that was filed to build it.
  final String? filedItemId,
  final FiledWinState? filedState,
}) {
  factory fromJson(Map<String, dynamic> json) => Win(
    id: json['id'] as String,
    title: json['title'] as String,
    why: json['why'] as String,
    isNew: json['isNew'] == true,
    design: switch (json['design']) {
      final Map<String, dynamic> design => WinDesign.fromJson(design),
      _ => null,
    },
    filedItemId: json['filedItemId'] as String?,
    filedState: FiledWinState.values.namedOrNull(json['filedState']),
  );
}

/// What stands between a repo's list and its next update.
enum WinListUpdate({required final String said}) {
  waiting(said: 'update waits'),
  atWork(said: 'updating now'),
}

/// The biggest wins of one repo, best first.
class const RepoWins({
  required final String repo,

  /// Null before its first update.
  final DateTime? updatedAt,

  /// The feedback that updates it now, and where that stands.
  final String? updateItemId,
  final WinListUpdate? update,

  /// Why the latest update left the list as it was, or null.
  final String? problem,

  /// Not filed yet.
  final List<Win> open = const [],

  /// Filed, newest first.
  final List<Win> filed = const [],
}) {
  factory fromJson(Map<String, dynamic> json) {
    final wins = [
      for (final win in json['wins'] as List<dynamic>? ?? const [])
        Win.fromJson(win as Map<String, dynamic>),
    ];
    return RepoWins(
      repo: json['repo'] as String,
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '')
          ?.toLocal(),
      updateItemId: json['updateItemId'] as String?,
      update: WinListUpdate.values.namedOrNull(json['update']),
      problem: json['problem'] as String?,
      open: [
        for (final win in wins)
          if (win.filedItemId == null) win,
      ],
      filed: [
        for (final win in wins.reversed)
          if (win.filedItemId != null) win,
      ],
    );
  }
}

class const Campaign({
  required final String id,
  required final String name,

  /// What the user wants of every repo: the message of each item it files.
  required final String words,
  required final CampaignSchedule schedule,

  /// Off, it files nothing. Its lists stay.
  final bool isOn = true,

  /// Every repo but these has a list, also one that is made later.
  final Set<String> leftOutRepos = const {},

  /// The time of its schedule it last ran for.
  final DateTime? lastRunAt,

  /// Whether the user asked for an update now.
  final bool isRunRequested = false,

  /// Why none of its updates that wait starts now; null when none waits.
  final String? holdReason,

  /// By name.
  final List<RepoWins> lists = const [],
}) {
  /// The most wins a list holds.
  static const maxWins = 10;

  /// A session that updates one list is stopped past this many tokens, what it
  /// rereads included.
  static const updateTokenCap = 8000000;

  /// How many repos it covers, and when.
  String get caption => [
    isOn ? schedule.caption : 'Off',
    '${lists.length} ${lists.length == 1 ? 'repo' : 'repos'}',
  ].join(' · ');

  int get openWinCount =>
      lists.fold(0, (count, list) => count + list.open.length);

  int get updatesLeft => lists.where((list) => list.update != null).length;

  /// The time it should run for now, or null. One missed while the Mac slept
  /// runs late, once.
  DateTime? dueRun(DateTime now) {
    if (isRunRequested) return now;
    if (!isOn) return null;
    final DateTime? latest = schedule.latestRunBefore(now);
    return latest == null || !(lastRunAt?.isBefore(latest) ?? true)
        ? null
        : latest;
  }

  factory fromJson(Map<String, dynamic> json) => Campaign(
    id: json['id'] as String,
    name: json['name'] as String,
    words: json['words'] as String,
    schedule: CampaignSchedule(
      weekdays: (json['weekdays'] as List<dynamic>).cast<int>().toSet(),
      minuteOfDay: json['minuteOfDay'] as int,
    ),
    isOn: json['isOn'] == true,
    leftOutRepos: (json['leftOutRepos'] as List<dynamic>? ?? const [])
        .cast<String>()
        .toSet(),
    lastRunAt: DateTime.tryParse(json['lastRunAt'] as String? ?? '')?.toLocal(),
    isRunRequested: json['isRunRequested'] == true,
    holdReason: json['holdReason'] as String?,
    lists: [
      for (final list in json['lists'] as List<dynamic>? ?? const [])
        RepoWins.fromJson(list as Map<String, dynamic>),
    ],
  );
}
