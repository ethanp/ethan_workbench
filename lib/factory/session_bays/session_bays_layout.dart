import 'dart:math';

import '../../deploy/deploy_platform.dart';
import 'bay_time_range.dart';

/// Where the lanes stand side by side, and where a time stands down them, now
/// at the top.
class const SessionBaysLayout({
  required final BayTimeRange range,
  required final int bayCount,
  required final double width,

  /// Of the lanes, without the names above them.
  required final double height,
}) {
  /// The times at the leading edge.
  static const timesWidth = 46.0;
  static const _trainWidth = 26.0;
  static const _deviceWidth = 30.0;

  double get _gap => bayCount > 4 ? 3 : 5;

  double get bayWidth =>
      (width -
          timesWidth -
          _trainWidth -
          _deviceWidth * DeployPlatform.values.length -
          _gap * (bayCount + DeployPlatform.values.length)) /
      bayCount;

  LaneSpan bay(int bay) =>
      LaneSpan(left: timesWidth + bay * (bayWidth + _gap), width: bayWidth);

  LaneSpan get train => LaneSpan(left: bay(bayCount).left, width: _trainWidth);

  LaneSpan device(DeployPlatform platform) => LaneSpan(
    left:
        train.left +
        _trainWidth +
        _gap +
        DeployPlatform.targetOrder.indexOf(platform) * (_deviceWidth + _gap),
    width: _deviceWidth,
  );

  List<LaneSpan> get lanes => [
    for (int index = 0; index < bayCount; index++) bay(index),
    train,
    for (final platform in DeployPlatform.targetOrder) device(platform),
  ];

  /// The trailing edge of the last lane.
  double get lanesRight => lanes.last.left + lanes.last.width;

  /// Not kept within the lanes.
  double y(DateTime time) =>
      height *
      range.to.difference(time).inMilliseconds /
      range.length.inMilliseconds;

  Duration timeOver(double distance) =>
      range.length * (distance / max(1, height));
}

/// A lane's place across the chart.
class const LaneSpan({required final double left, required final double width});
