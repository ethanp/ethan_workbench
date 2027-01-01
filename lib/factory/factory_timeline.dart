import 'dart:typed_data';

import 'package:collection/collection.dart';

import '../deploy/deploy_job.dart';
import '../deploy/deploy_platform.dart';
import '../feedback/received_feedback.dart';
import 'factory_timeline_record.dart';

/// One item a session worked on or a release train carried.
class const TimelineItem({
  required final ReceivedFeedback feedback,

  /// A few words, as a bar has room for.
  required final String title,
  required final Uint8List? iconPngBytes,
}) {
  String get app => feedback.app;
}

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

  /// The deploys a release train queued; none for a session.
  final List<String> deployJobIds = const [],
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

  bool carries(TimelineItem item) =>
      items.any((carried) => carried.feedback.id == item.feedback.id);
}

/// One app being installed on one device.
class const TimelineDeploy({
  required final String jobId,

  /// As feedback names the app.
  required final String app,
  required final Uint8List? iconPngBytes,
  required final DeployPlatform platform,
  required final DeployJobStatus status,
  required final DateTime startedAt,

  /// Now while it is ongoing.
  required final DateTime until,
});

/// A session whose item a release train carried.
class const CarriedSession({
  required final TimelineBar session,
  required final int bay,
});

/// What each session bay and the release train did over the past day.
class const FactoryTimeline({
  /// Each bay's sessions, oldest first. They do not overlap.
  required final List<List<TimelineBar>> bays,

  /// Oldest first. One runs at a time.
  required final List<TimelineBar> trains,

  /// Oldest first, whether a train queued them or not.
  required final List<TimelineDeploy> deploys,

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

    /// Those ongoing and past, from any day; one given twice counts once.
    required List<TimelineDeploy> deploys,
    required DateTime now,
  }) {
    final DateTime earliest = now.subtract(_shown);
    List<TimelineItem> itemsStarting(List<String> idStarts) => [
      for (final idStart in idStarts)
        if (feedback.where((item) => item.id.startsWith(idStart)).firstOrNull
            case final ReceivedFeedback item)
          TimelineItem(
            feedback: item,
            title: item.shortName ?? titleOf(item),
            iconPngBytes: iconOf(item.app),
          ),
    ];
    TimelineBar? bar({
      required List<String> idStarts,
      required DateTime startedAt,
      required DateTime? endedAt,
      required List<TimelineSpan> testRuns,
      DateTime? expected,
      List<String> deployJobIds = const [],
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
        deployJobIds: deployJobIds,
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
          deployJobIds: train.deployJobIds,
        ),
    ];
    final Map<String, TimelineDeploy> shownDeploys = {
      for (final deploy in deploys)
        if (!deploy.until.isBefore(earliest)) deploy.jobId: deploy,
    };
    final List<TimelineBar> bars = [...bays.expand((bay) => bay), ...trains];
    DateTime hourOf(DateTime time) {
      final DateTime local = time.toLocal();
      return DateTime(local.year, local.month, local.day, local.hour);
    }

    final List<DateTime> starts = [
      for (final bar in bars) bar.startedAt,
      for (final deploy in shownDeploys.values) deploy.startedAt,
    ];
    return FactoryTimeline(
      bays: bays,
      trains: trains,
      deploys: shownDeploys.values.sortedBy((deploy) => deploy.startedAt),
      from: hourOf(
        starts.fold(
          now,
          (first, start) => start.isBefore(first) ? start : first,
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

  bool get isEmpty => bays.isEmpty && trains.isEmpty && deploys.isEmpty;

  /// The stretches of bays whose items [train] carried: for each item, the last
  /// session with it that began before the train left. Each with its bay,
  /// counted from 0.
  List<CarriedSession> sessionsCarriedBy(TimelineBar train) {
    final Map<TimelineBar, int> carried = {};
    for (final item in train.items) {
      CarriedSession? latest;
      for (final (bay, sessions) in bays.indexed) {
        for (final session in sessions) {
          if (!session.carries(item) ||
              session.startedAt.isAfter(train.startedAt)) {
            continue;
          }
          if (latest == null ||
              session.startedAt.isAfter(latest.session.startedAt)) {
            latest = CarriedSession(session: session, bay: bay);
          }
        }
      }
      if (latest != null) carried[latest.session] = latest.bay;
    }
    return [
      for (final MapEntry(key: session, value: bay) in carried.entries)
        CarriedSession(session: session, bay: bay),
    ];
  }

  List<TimelineDeploy> deploysOf(TimelineBar train) => [
    for (final deploy in deploys)
      if (train.deployJobIds.contains(deploy.jobId)) deploy,
  ];

  int get sessionCount => bays.fold(0, (count, bay) => count + bay.length);
}
