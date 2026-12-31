import 'dart:math';
import 'dart:typed_data';

import '../feedback/received_feedback.dart';
import '../feedback/session_progress.dart';
import 'factory_pipeline.dart';

/// From [from] until [to].
class const TimelineSpan({
  required final DateTime from,
  required final DateTime to,
}) {
  Duration get length => to.difference(from);
}

/// One change from when a session began it until it was resolved, or so far.
class const TimelineChange({
  required final String title,
  required final String app,
  required final Uint8List? iconPngBytes,
  required final DateTime sentAt,
  required final DateTime startedAt,

  /// Null while it is in flight, and then [until] is now.
  required final DateTime? resolvedAt,
  required final DateTime until,

  /// When an unresolved change should be resolved, if anything says.
  required final DateTime? expectedBy,

  /// Working, merging and deploying, in turn; only those it has reached.
  required final Map<PipelineStage, TimelineSpan> stages,

  /// Within working.
  required final List<TimelineSpan> testRuns,
  required final String? resolution,

  /// Changes of one session share a bay.
  required final String sessionKey,
}) {
  DateTime get drawnUntil =>
      expectedBy != null && expectedBy!.isAfter(until) ? expectedBy! : until;

  PipelineStage get reachedStage => stages.keys.lastOrNull ?? .working;
}

/// One session slot's changes. Those of one session overlap, so they stand in
/// [rows] of changes that do not.
class const SessionBay({required final List<List<TimelineChange>> rows});

/// What each session bay has had over the past day.
class const FactoryTimeline({
  required final List<SessionBay> bays,

  /// The hour the earliest change shown began in, and the hour after the latest
  /// time shown.
  required final DateTime from,
  required final DateTime to,
  required final DateTime now,
  required final int resolvedCount,
}) {
  static const _shown = Duration(hours: 24);

  factory from({
    required List<ReceivedFeedback> feedback,

    /// By item id, as are [trainBoardedAt].
    required Map<String, DateTime> expectedBy,
    required Map<String, DateTime> trainBoardedAt,
    required String Function(ReceivedFeedback item) titleOf,
    required Uint8List? Function(String app) iconOf,
    required DateTime now,
  }) {
    final DateTime earliest = now.subtract(_shown);
    final List<TimelineChange> changes = [];
    for (final item in feedback) {
      final DateTime? startedAt = item.startedAt;
      final DateTime? resolvedAt = item.status == FeedbackStatus.resolved
          ? item.resolvedAt
          : null;
      // What waits for the user holds no bay.
      if (startedAt == null ||
          item.status == FeedbackStatus.waiting ||
          item.status == FeedbackStatus.blocked ||
          item.status.needsUser ||
          (item.status == FeedbackStatus.resolved &&
              (resolvedAt == null || resolvedAt.isBefore(earliest)))) {
        continue;
      }
      final DateTime from = startedAt.isBefore(earliest) ? earliest : startedAt;
      final DateTime until = resolvedAt ?? now;
      final Map<PipelineStage, TimelineSpan> stages = _stagesOf(
        item,
        from: from,
        until: until,
        trainBoardedAt: trainBoardedAt[item.id],
      );
      changes.add(
        TimelineChange(
          title: titleOf(item),
          app: item.app,
          iconPngBytes: iconOf(item.app),
          sentAt: item.sentAt,
          startedAt: from,
          resolvedAt: resolvedAt,
          until: until,
          expectedBy: resolvedAt == null ? expectedBy[item.id] : null,
          stages: stages,
          testRuns: _testRunsOf(item.progress, stages[PipelineStage.working]),
          resolution: item.resolution,
          sessionKey: item.workedInSession ?? item.id,
        ),
      );
    }
    changes.sort((left, right) => left.startedAt.compareTo(right.startedAt));
    final DateTime first = changes.isEmpty ? now : changes.first.startedAt;
    final DateTime last = changes.fold(
      now,
      (latest, change) =>
          change.drawnUntil.isAfter(latest) ? change.drawnUntil : latest,
    );
    DateTime hourOf(DateTime time) {
      final DateTime local = time.toLocal();
      return DateTime(local.year, local.month, local.day, local.hour);
    }

    return FactoryTimeline(
      bays: _baysOf(changes),
      from: hourOf(first),
      to: hourOf(last).add(const Duration(hours: 1)),
      now: now,
      resolvedCount: changes
          .where((change) => change.resolvedAt != null)
          .length,
    );
  }

  /// A change merges from when its session last ran a shipping command before
  /// it landed, or from when it boarded the train.
  static Map<PipelineStage, TimelineSpan> _stagesOf(
    ReceivedFeedback item, {
    required DateTime from,
    required DateTime until,
    required DateTime? trainBoardedAt,
  }) {
    DateTime within(DateTime time, DateTime floor) => time.isBefore(floor)
        ? floor
        : time.isAfter(until)
        ? until
        : time;

    final DateTime? landedAt = item.progress?.landedAt;
    final DateTime? boardedAt =
        trainBoardedAt ??
        (landedAt == null
            ? null
            : item.progress!.spans
                  .where(
                    (span) =>
                        span.activity == SessionActivity.shipping &&
                        !span.startedAt.isAfter(landedAt),
                  )
                  .lastOrNull
                  ?.startedAt);
    final DateTime mergingFrom = within(boardedAt ?? landedAt ?? until, from);
    final DateTime deployingFrom = within(landedAt ?? until, mergingFrom);
    return {
      PipelineStage.working: TimelineSpan(from: from, to: mergingFrom),
      if (deployingFrom.isAfter(mergingFrom))
        PipelineStage.merging: TimelineSpan(
          from: mergingFrom,
          to: deployingFrom,
        ),
      if (until.isAfter(deployingFrom))
        PipelineStage.deploying: TimelineSpan(from: deployingFrom, to: until),
    };
  }

  static List<TimelineSpan> _testRunsOf(
    FeedbackProgress? progress,
    TimelineSpan? working,
  ) {
    if (working == null) return const [];
    final List<ActivitySpan> spans = progress?.spans ?? const [];
    return [
      for (final (index, span) in spans.indexed)
        if (span.activity == SessionActivity.testing &&
            span.startedAt.isBefore(working.to))
          // A span lasts until the next begins.
          if ((index + 1 < spans.length
                  ? spans[index + 1].startedAt
                  : working.to)
              case final endedAt when endedAt.isAfter(working.from))
            TimelineSpan(
              from: span.startedAt.isBefore(working.from)
                  ? working.from
                  : span.startedAt,
              to: endedAt.isAfter(working.to) ? working.to : endedAt,
            ),
    ];
  }

  /// Which bay a session took is not recorded, so each goes in the first one
  /// free when it began. [changes] are oldest first.
  static List<SessionBay> _baysOf(List<TimelineChange> changes) {
    final List<List<TimelineChange>> bays = [];
    final List<DateTime> busyUntil = [];
    final Map<String, int> bayOfSession = {};
    for (final change in changes) {
      int bay =
          bayOfSession[change.sessionKey] ??
          busyUntil.indexWhere((until) => !until.isAfter(change.startedAt));
      if (bay < 0) {
        bay = bays.length;
        bays.add([]);
        busyUntil.add(change.drawnUntil);
      }
      bays[bay].add(change);
      bayOfSession[change.sessionKey] = bay;
      busyUntil[bay] = DateTime.fromMicrosecondsSinceEpoch(
        max(
          busyUntil[bay].microsecondsSinceEpoch,
          change.drawnUntil.microsecondsSinceEpoch,
        ),
      );
    }
    return [for (final bay in bays) SessionBay(rows: _rowsOf(bay))];
  }

  static List<List<TimelineChange>> _rowsOf(List<TimelineChange> changes) {
    final List<List<TimelineChange>> rows = [];
    for (final change in changes) {
      final List<TimelineChange>? freeRow = rows
          .where((row) => !row.last.drawnUntil.isAfter(change.startedAt))
          .firstOrNull;
      if (freeRow == null) {
        rows.add([change]);
      } else {
        freeRow.add(change);
      }
    }
    return rows;
  }
}
