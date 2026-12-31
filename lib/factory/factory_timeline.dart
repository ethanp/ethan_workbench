import 'dart:typed_data';

import '../feedback/feedback_status.dart';
import '../feedback/received_feedback.dart';
import 'factory_timeline_record.dart';

/// One item a session worked on or a release train carried.
class const TimelineItem({
  required final String title,
  required final String app,
  required final Uint8List? iconPngBytes,
  required final DateTime sentAt,

  /// Null while it is unresolved.
  required final DateTime? resolvedAt,
  required final String? resolution,
});

/// One session's stretch in a bay, or one release train.
class const TimelineBar({
  required final List<TimelineItem> items,
  required final DateTime startedAt,

  /// Now while it is ongoing.
  required final DateTime until,
  required final bool isOngoing,

  /// When an ongoing session's items should be resolved, if anything says.
  required final DateTime? expectedBy,
  required final List<TimelineSpan> testRuns,
}) {
  DateTime get drawnUntil =>
      expectedBy != null && expectedBy!.isAfter(until) ? expectedBy! : until;

  Duration get length => until.difference(startedAt);

  Duration get tested =>
      testRuns.fold(Duration.zero, (total, run) => total + run.length);

  /// Its first item's title and how many more there are; empty without one.
  String get title => switch (items) {
    [] => '',
    [final only] => only.title,
    [final first, ...final others] => '${first.title} +${others.length}',
  };
}

/// What each session bay and the release train did over the past day.
class const FactoryTimeline({
  /// Each bay's sessions, oldest first. They do not overlap.
  required final List<List<TimelineBar>> bays,

  /// Oldest first. One runs at a time.
  required final List<TimelineBar> trains,

  /// The hour the earliest bar shown began in, and the hour after the latest
  /// time shown.
  required final DateTime from,
  required final DateTime to,
  required final DateTime now,
}) {
  static const _shown = Duration(hours: 24);

  factory from({
    required FactoryTimelineRecord record,

    /// What names the record's items.
    required List<ReceivedFeedback> feedback,

    /// By item id.
    required Map<String, DateTime> expectedBy,
    required String Function(ReceivedFeedback item) titleOf,
    required Uint8List? Function(String app) iconOf,
    required DateTime now,
  }) {
    final DateTime earliest = now.subtract(_shown);
    List<TimelineItem> itemsStarting(List<String> idStarts) => [
      for (final idStart in idStarts)
        if (feedback.where((item) => item.id.startsWith(idStart)).firstOrNull
            case final ReceivedFeedback item)
          TimelineItem(
            title: titleOf(item),
            app: item.app,
            iconPngBytes: iconOf(item.app),
            sentAt: item.sentAt,
            resolvedAt: item.status == FeedbackStatus.resolved
                ? item.resolvedAt
                : null,
            resolution: item.resolution,
          ),
    ];
    TimelineBar? bar({
      required List<String> idStarts,
      required DateTime startedAt,
      required DateTime? endedAt,
      required List<TimelineSpan> testRuns,
      DateTime? expected,
    }) {
      final DateTime until = endedAt ?? now;
      if (until.isBefore(earliest)) return null;
      final DateTime from = startedAt.isBefore(earliest) ? earliest : startedAt;
      return TimelineBar(
        items: itemsStarting(idStarts),
        startedAt: from,
        until: until,
        isOngoing: endedAt == null,
        expectedBy: expected,
        testRuns: [for (final run in testRuns) ?run.within(from, until)],
      );
    }

    final List<List<TimelineBar>> bays = [];
    for (final session in record.sessions) {
      final DateTime? expected = session.endedAt != null
          ? null
          : session.itemIds
                .map((id) => expectedBy[id])
                .nonNulls
                .fold<DateTime?>(
                  null,
                  (latest, time) =>
                      latest == null || time.isAfter(latest) ? time : latest,
                );
      final TimelineBar? ofSession = bar(
        idStarts: session.itemIds,
        startedAt: session.startedAt,
        endedAt: session.endedAt,
        testRuns: session.testRuns,
        expected: expected,
      );
      if (ofSession == null) continue;
      while (bays.length <= session.bay) {
        bays.add([]);
      }
      bays[session.bay].add(ofSession);
    }
    final List<TimelineBar> trains = [
      for (final train in record.trains)
        ?bar(
          idStarts: train.itemIdStarts,
          startedAt: train.startedAt,
          endedAt: train.endedAt,
          testRuns: train.testRuns,
        ),
    ];
    final List<TimelineBar> bars = [...bays.expand((bay) => bay), ...trains];
    DateTime hourOf(DateTime time) {
      final DateTime local = time.toLocal();
      return DateTime(local.year, local.month, local.day, local.hour);
    }

    return FactoryTimeline(
      bays: bays,
      trains: trains,
      from: hourOf(
        bars.fold(
          now,
          (first, bar) => bar.startedAt.isBefore(first) ? bar.startedAt : first,
        ),
      ),
      to: hourOf(
        bars.fold(
          now,
          (last, bar) => bar.drawnUntil.isAfter(last) ? bar.drawnUntil : last,
        ),
      ).add(const Duration(hours: 1)),
      now: now,
    );
  }

  bool get isEmpty => bays.isEmpty && trains.isEmpty;

  int get sessionCount => bays.fold(0, (count, bay) => count + bay.length);
}
