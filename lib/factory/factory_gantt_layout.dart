import 'dart:math';

import 'package:collection/collection.dart';
import 'package:flutter/rendering.dart';

import '../deploy/deploy_platform.dart';
import 'factory_timeline.dart';

/// Where everything on the session bay chart stands, [width] wide. The bars and
/// the threads between them are placed from this one answer.
class FactoryGanttLayout({
  required final FactoryTimeline timeline,
  required final double width,
}) {
  static const axisHeight = 20.0;
  static const bayLaneHeight = 44.0;
  static const barHeight = 30.0;
  static const trainLaneHeight = 34.0;
  static const deployMark = 24.0;

  /// The room threads cross, above the train lane and above the device lanes.
  static const _threadRoom = 46.0;
  static const _deviceThreadRoom = 30.0;
  static const _deviceLaneGap = 6.0;
  static const _deployRowHeight = 28.0;

  /// On a busier stretch than this holds, marks overlap rather than push the
  /// chart ever taller.
  static const _mostDeployRows = 3;

  /// Narrower than this a bar says nothing and is hard to select.
  static const _narrowestSession = 8.0;
  static const _narrowestTrain = 16.0;

  late final int _spanMicroseconds = timeline.to
      .difference(timeline.from)
      .inMicroseconds;

  double x(DateTime time) =>
      width * time.difference(timeline.from).inMicroseconds / _spanMicroseconds;

  double bayTop(int bay) => axisHeight + 4 + bay * bayLaneHeight;

  double get trainTop => bayTop(timeline.bays.length) + _threadRoom;

  /// Only the devices something was installed on get a lane.
  late final List<DeployPlatform> platforms = [
    for (final platform in DeployPlatform.values)
      if (timeline.deploys.any((deploy) => deploy.platform == platform))
        platform,
  ];

  /// Each device's installs, one that would cover another a row lower, up to
  /// [_mostDeployRows].
  late final Map<DeployPlatform, List<List<TimelineDeploy>>> _deployRows = {
    for (final platform in platforms) platform: _rowsOf(platform),
  };

  List<List<TimelineDeploy>> _rowsOf(DeployPlatform platform) {
    final List<List<TimelineDeploy>> rows = [];
    for (final deploy in timeline.deploys) {
      if (deploy.platform != platform) continue;
      final double left = x(deploy.startedAt);
      final List<TimelineDeploy>? free = rows
          .where((row) => x(row.last.startedAt) + deployMark <= left)
          .firstOrNull;
      if (free != null) {
        free.add(deploy);
        continue;
      }
      if (rows.length < _mostDeployRows) {
        rows.add([deploy]);
        continue;
      }
      // The one covered least: its last mark began longest ago.
      minBy(
        rows,
        (row) => row.last.startedAt.microsecondsSinceEpoch,
      )!.add(deploy);
    }
    return rows;
  }

  double deviceLaneTop(DeployPlatform platform) {
    double top = trainTop + trainLaneHeight + _deviceThreadRoom;
    for (final above in platforms.takeWhile((other) => other != platform)) {
      top += deviceLaneHeight(above) + _deviceLaneGap;
    }
    return top;
  }

  double deviceLaneHeight(DeployPlatform platform) =>
      _deployRows[platform]!.length * _deployRowHeight + 4;

  double get height {
    if (platforms.isEmpty) return trainTop + trainLaneHeight;
    return deviceLaneTop(platforms.last) + deviceLaneHeight(platforms.last);
  }

  /// The part of a session that has happened; what is still expected runs on
  /// past it.
  Rect sessionRect(TimelineBar session, int bay) => Rect.fromLTWH(
    x(session.startedAt),
    bayTop(bay) + (bayLaneHeight - barHeight) / 2,
    max(_narrowestSession, x(session.until) - x(session.startedAt) - 2),
    barHeight,
  );

  Rect trainRect(TimelineBar train) => Rect.fromLTWH(
    x(train.startedAt),
    trainTop + 4,
    max(_narrowestTrain, x(train.until) - x(train.startedAt) - 2),
    trainLaneHeight - 8,
  );

  late final Map<String, Rect> deployRects = {
    for (final platform in platforms)
      for (final (rowIndex, row) in _deployRows[platform]!.indexed)
        for (final deploy in row)
          deploy.jobId: Rect.fromLTWH(
            x(deploy.startedAt),
            deviceLaneTop(platform) + 4 + rowIndex * _deployRowHeight,
            deployMark,
            deployMark,
          ),
  };
}
