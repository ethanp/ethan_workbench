import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../deploy/deploy_platform.dart';
import '../factory_style.dart';
import '../factory_timeline.dart';
import 'bay_time_buckets.dart';
import 'bay_time_range.dart';
import 'session_bays_layout.dart';

/// A stretch too long to tell sessions apart, a row per few hours, day, week or
/// month: how much of it each bay was in use, by app, and how many trains ran
/// and installs were made. Selecting a row shows that stretch alone.
class const SessionBaysTotals({
  super.key,
  required final FactoryTimeline timeline,
  required final SessionBaysLayout layout,
  required final Color Function(String app) tintOf,
  required final ValueChanged<BayTimeRange> onStretchSelected,
}) extends StatelessWidget {
  /// Lower than this a row has no room for its figures.
  static const _lowestWithText = 15.0;

  /// Longer than this, [SessionBaysChart]'s bars are too short to tell apart.
  static const _longestTold = Duration(hours: 36);

  static bool suits(BayTimeRange range) => range.length > _longestTold;

  @override
  Widget build(BuildContext context) {
    final BucketLength bucketLength = BucketLength.fitting(layout.range);
    final List<BayTimeRange> buckets = bucketLength.covering(layout.range);
    final List<BusyTime> busyByBay = [
      for (final sessions in timeline.bays.take(layout.bayCount))
        BusyTime.of(sessions, buckets),
    ];
    return Stack(
      children: [
        for (final (index, bucket) in buckets.indexed)
          _row(bucket, bucketLength, [
            for (final busy in busyByBay) busy.byAppIn(index),
          ]),
      ],
    );
  }

  Widget _row(
    BayTimeRange bucket,
    BucketLength bucketLength,
    List<List<MapEntry<String, Duration>>> busyByBay,
  ) {
    final double top = max(0, layout.y(bucket.to));
    final double height = min(layout.height, layout.y(bucket.from)) - top;
    final bool hasRoomForText = height >= _lowestWithText;
    final DateTime until = bucket.to.isAfter(timeline.now)
        ? timeline.now
        : bucket.to;
    Widget count(LaneSpan lane, int count) => Positioned(
      left: lane.left,
      width: lane.width,
      top: 0,
      bottom: 0,
      child: Center(
        child: !hasRoomForText || count == 0
            ? null
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('$count', style: FactoryText.changeTitle),
              ),
      ),
    );
    return Positioned(
      key: ValueKey('stretch ${bucket.from}'),
      left: 0,
      width: layout.lanesRight,
      top: top,
      height: max(0, height),
      child: InkWell(
        onTap: () =>
            onStretchSelected(BayTimeRange(from: bucket.from, to: until)),
        child: Stack(
          children: [
            const Positioned(
              left: SessionBaysLayout.timesWidth,
              right: 0,
              top: 0,
              height: 1,
              child: ColoredBox(color: Color(0x14FFFFFF)),
            ),
            if (hasRoomForText)
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                child: Align(
                  // The word for the newest end stands above the first.
                  alignment: top == 0 && height > 40
                      ? Alignment.bottomLeft
                      : Alignment.centerLeft,
                  child: Text(
                    top == 0 && height <= 40
                        ? ''
                        : bucketLength.labelOf(bucket.from),
                    style: FactoryText.note.copyWith(fontSize: 10),
                  ),
                ),
              ),
            for (final (bay, busy) in busyByBay.indexed)
              _busy(layout.bay(bay), busy, of: until.difference(bucket.from)),
            count(
              layout.train,
              _startedIn(bucket, timeline.trains, (train) => train.startedAt),
            ),
            for (final platform in DeployPlatform.targetOrder)
              count(
                layout.device(platform),
                _startedIn(
                  bucket,
                  timeline.deploys.where(
                    (deploy) => deploy.platform == platform,
                  ),
                  (deploy) => deploy.startedAt,
                ),
              ),
          ],
        ),
      ),
    );
  }

  static int _startedIn<T>(
    BayTimeRange bucket,
    Iterable<T> things,
    DateTime Function(T thing) startOf,
  ) => things
      .where(
        (thing) =>
            !startOf(thing).isBefore(bucket.from) &&
            startOf(thing).isBefore(bucket.to),
      )
      .length;

  /// As wide across the lane as its bay was in use during [of].
  Widget _busy(
    LaneSpan lane,
    List<MapEntry<String, Duration>> busy, {
    required Duration of,
  }) {
    return Positioned(
      left: lane.left + 2,
      width: lane.width - 4,
      top: 2,
      bottom: 1,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final MapEntry(key: app, value: length) in busy)
            SizedBox(
              width: (lane.width - 4) * length.inSeconds / max(1, of.inSeconds),
              child: ColoredBox(
                color: Color.lerp(const Color(0xFF232540), tintOf(app), 0.8)!,
              ),
            ),
        ],
      ),
    );
  }
}
