import 'package:path/path.dart' as path;

import 'feedback_copies.dart';
import 'json_lines.dart';
import 'mac_load.dart';
import 'train_check.dart';
import 'train_progress.dart';
import 'train_progress_folder.dart';
import 'train_queue.dart';
import 'train_timings.dart';

/// What the release train holds now and how long it should take, read from the
/// files [ReleaseTrainRunner] keeps.
///
/// `{startedAt, riders: [{feedbackIds, queuedAt, isOnTrain}], usualSeconds,
/// runningUsualSeconds, nextUsualSeconds, progress}`, riders first come first.
/// `startedAt` is of the train under way, or null. `usualSeconds` is of any
/// train that ran checks and landed. The other two follow what the running
/// train and the one after it check, and are null without such a train or
/// without knowing.
Map<String, Object?> releaseTrainState(
  /// `Active/`.
  String codeRoot, {
  String? testTimes,
  MacLoad Function() macLoad = MacLoad.now,
}) {
  final FeedbackCopies copies = FeedbackCopies(codeRoot);
  final TrainQueue queue = TrainQueue(copies.root);
  final RunningTrain? train = queue.running();
  final List<QueuedRider> riders = queue.riders()
    ..sort((left, right) => left.queuedAt.compareTo(right.queuedAt));
  final TrainTimings timings = TrainTimings(
    JsonLines(path.join(queue.folder, 'timings.jsonl')).read(),
  );
  // A train not yet started takes what the Mac allows now. The one under way
  // has chosen, and memory may have changed since.
  final int nextPackagesAtOnce = macLoad().packagesAtOnce;
  final int runningPackagesAtOnce = train?.packagesAtOnce ?? nextPackagesAtOnce;
  final List<QueuedRider> waiting = [
    for (final rider in riders)
      if (!(train?.carries(rider) ?? false)) rider,
  ];
  // The next train takes all that waits, and runs a check two of them share
  // once.
  final List<TrainCheck>? nextChecks =
      waiting.isNotEmpty && waiting.every((rider) => rider.checks != null)
      ? {
          for (final rider in waiting)
            for (final check in rider.checks!) check.label: check,
        }.values.toList()
      : null;
  return {
    'startedAt': train?.startedAt,
    'riders': [
      for (final rider in riders)
        {
          // The start of each feedback id that works in the copy: it may hold
          // several.
          'feedbackIds': copies.sharersOf(rider.name),
          'queuedAt': rider.queuedAt,
          'isOnTrain': train?.carries(rider) ?? false,
        },
    ],
    'usualSeconds': timings.usualSeconds,
    'runningUsualSeconds': timings.secondsFor(
      train?.checks,
      packagesAtOnce: runningPackagesAtOnce,
    ),
    'nextUsualSeconds': timings.secondsFor(
      nextChecks,
      packagesAtOnce: nextPackagesAtOnce,
    ),
    // A train started before its checks were recorded has no lanes to draw.
    'progress': train?.checks == null
        ? null
        : TrainProgressReading(
            timings: timings,
            packagesAtOnce: runningPackagesAtOnce,
            progress: TrainProgressFolder(queue.folder),
            load: oneMinuteLoad(),
            timesFolder: testTimes,
          ).of(train!.checks!),
  };
}
