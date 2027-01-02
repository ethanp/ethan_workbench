import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:ethan_utils/headless.dart';

import '../deploy/deploy_job.dart';
import '../deploy/deploy_platform.dart';
import '../feedback/received_feedback.dart';
import 'factory_timeline_record.dart';
import 'install_route.dart';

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

  /// The deploys queued for what a release train landed; none for a session.
  final List<String> deployJobIds = const [],

  /// Those of [deployJobIds] kept back until no workout was open.
  final List<String> jobIdsAfterWorkout = const [],
}) {
  Duration get length => until.difference(startedAt);

  Duration get tested =>
      testRuns.fold(Duration.zero, (total, run) => total + run.length);

  /// The app that colors it: its first item's. Empty without one.
  String get app => items.firstOrNull?.app ?? '';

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

  /// When it joined the deploy queue. Null when not known.
  final DateTime? requestedAt,

  /// Who asked for it, such as `iPhone app`. Null when not known.
  final String? requestedBy,
}) {
  /// Such as `Workouts on iPhone`.
  String get name => '${app.capitalize} on ${platform.deployTargetLabel}';
}

/// A session whose item a release train carried.
class const CarriedSession({
  required final TimelineBar session,
  required final int bay,
});

/// What each session bay and the release train did, and what was installed.
class const FactoryTimeline({
  /// Each bay's sessions, oldest first. They do not overlap.
  required final List<List<TimelineBar>> bays,

  /// Oldest first. One runs at a time.
  required final List<TimelineBar> trains,

  /// Oldest first, whether a train queued them or not.
  required final List<TimelineDeploy> deploys,

  /// When the oldest on record began, which may be before the oldest here.
  required final DateTime earliest,
  required final DateTime now,
}) {
  factory from({
    required FactoryTimelineRecord record,

    /// What names the record's items.
    required List<ReceivedFeedback> feedback,

    /// By item id.
    required Map<String, DateTime> expectedBy,
    required String Function(ReceivedFeedback item) titleOf,

    /// As feedback names the app of a project.
    required String Function(String projectId) appOf,
    required Uint8List? Function(String app) iconOf,
    required DateTime now,
  }) {
    // A session and a train both name an item, so each is looked up once.
    final Map<String, ReceivedFeedback?> itemByIdStart = {};
    List<TimelineItem> itemsStarting(List<String> idStarts) => [
      for (final idStart in idStarts)
        if (itemByIdStart.putIfAbsent(
              idStart,
              () => feedback
                  .where((item) => item.id.startsWith(idStart))
                  .firstOrNull,
            )
            case final ReceivedFeedback item)
          TimelineItem(
            feedback: item,
            title: item.shortName ?? titleOf(item),
            iconPngBytes: iconOf(item.app),
          ),
    ];
    TimelineBar bar({
      required List<String> idStarts,
      required DateTime startedAt,
      required DateTime? endedAt,
      required List<TimelineSpan> testRuns,
      DateTime? expected,
      List<String> deployJobIds = const [],
      List<String> jobIdsAfterWorkout = const [],
    }) {
      final DateTime until = endedAt ?? now;
      return TimelineBar(
        items: itemsStarting(idStarts),
        startedAt: startedAt,
        until: until,
        isOngoing: endedAt == null,
        expectedBy: expected,
        testRuns: [for (final run in testRuns) ?run.within(startedAt, until)],
        deployJobIds: deployJobIds,
        jobIdsAfterWorkout: jobIdsAfterWorkout,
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
      while (bays.length <= session.bay) {
        bays.add([]);
      }
      bays[session.bay].add(
        bar(
          idStarts: session.itemIds,
          startedAt: session.startedAt,
          endedAt: session.endedAt,
          testRuns: session.testRuns,
          expected: expected,
        ),
      );
    }
    final List<TimelineBar> trains = [
      for (final train in record.trains)
        bar(
          idStarts: train.itemIdStarts,
          startedAt: train.startedAt,
          endedAt: train.endedAt,
          testRuns: train.testRuns,
          deployJobIds: train.deployJobIds,
          jobIdsAfterWorkout: train.jobIdsAfterWorkout,
        ),
    ];
    final List<TimelineDeploy> deploys = [
      for (final install in record.installs)
        TimelineDeploy(
          jobId: install.jobId,
          app: appOf(install.projectId),
          iconPngBytes: iconOf(appOf(install.projectId)),
          platform: install.platform,
          status: install.status,
          startedAt: install.startedAt,
          until: install.endedAt ?? now,
          requestedAt: install.requestedAt,
          requestedBy: install.requestedBy,
        ),
    ];
    return FactoryTimeline(
      bays: bays,
      trains: trains,
      deploys: deploys,
      earliest: [
        ?record.earliest,
        for (final bay in bays) ?bay.firstOrNull?.startedAt,
        ?trains.firstOrNull?.startedAt,
        ?deploys.firstOrNull?.startedAt,
      ].fold(now, (first, start) => start.isBefore(first) ? start : first),
      now: now,
    );
  }

  bool get isEmpty => bays.isEmpty && trains.isEmpty && deploys.isEmpty;

  /// The last session with [item] that began before the train left.
  CarriedSession? _sessionThatShipped(
    TimelineItem item, {
    required TimelineBar on,
  }) {
    CarriedSession? latest;
    for (final (bay, sessions) in bays.indexed) {
      for (final session in sessions) {
        if (!session.carries(item) || session.startedAt.isAfter(on.startedAt)) {
          continue;
        }
        if (latest == null ||
            session.startedAt.isAfter(latest.session.startedAt)) {
          latest = CarriedSession(session: session, bay: bay);
        }
      }
    }
    return latest;
  }

  List<TimelineDeploy> deploysOf(TimelineBar train) => [
    for (final deploy in deploys)
      if (train.deployJobIds.contains(deploy.jobId)) deploy,
  ];

  /// What [deploy] brought is the feedback about its app. An app installed with
  /// none of its own aboard got there by a shared package, which any of the
  /// train's items may have changed, so then it is all of them.
  InstallRoute routeOf(TimelineDeploy deploy) {
    final List<TimelineBar> itsTrains = [
      for (final train in trains.reversed)
        if (train.deployJobIds.contains(deploy.jobId)) train,
    ];
    return InstallRoute(
      deploy: deploy,
      trains: [for (final train in itsTrains) _routeTrain(train, deploy.app)],
      onOtherDevices: [
        for (final other in deploys)
          if (other.app == deploy.app &&
              other.platform != deploy.platform &&
              itsTrains.any(
                (train) => train.deployJobIds.contains(other.jobId),
              ))
            other,
      ],
    );
  }

  RouteTrain _routeTrain(TimelineBar train, String app) {
    final bool isAppAboard = train.items.any((item) => item.app == app);
    bool isBrought(TimelineItem item) => !isAppAboard || item.app == app;
    return RouteTrain(
      train: train,
      brought: [
        for (final item in train.items)
          if (isBrought(item))
            RouteItem(
              item: item,
              carried: _sessionThatShipped(item, on: train),
            ),
      ].sortedBy((routed) => routed.startedAt).reversed.toList(),
      others: [
        for (final item in train.items)
          if (!isBrought(item)) item,
      ],
    );
  }
}
