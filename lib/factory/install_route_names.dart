import 'dart:math';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_job.dart';
import '../feedback/received_feedback.dart';
import 'factory_gantt_layout.dart';
import 'factory_gantt_popovers.dart';
import 'factory_pipeline.dart';
import 'factory_style.dart';
import 'factory_timeline.dart';
import 'install_route.dart';

/// The names of what is on [route], laid over the session bay chart's view:
/// each beside its bar, or at the edge of the view its bar is scrolled past.
/// No two share a height, so none covers another however the chart is scrolled.
class const InstallRouteNames({
  super.key,
  required final InstallRoute route,
  required final FactoryGanttLayout layout,
  required final ScrollController chartScroll,
  required final Color Function(String app) tintOf,
  required final ValueChanged<ReceivedFeedback> onFeedbackSelected,
  required final ValueChanged<TimelineBar> onTrainSelected,
  required final VoidCallback onInstallSelected,
}) extends StatelessWidget {
  static const _nameHeight = 28.0;
  static const _rowHeight = _nameHeight + 2;

  /// What a bar wide enough to show its app's icon keeps in view beside the
  /// name.
  static const _iconInBar = 24.0;

  @override
  Widget build(BuildContext context) {
    final List<_PlacedName> names = [
      ..._itemNames(),
      ..._trainNames(),
      _installName(),
    ];
    return CustomMultiChildLayout(
      delegate: _BesideBars(
        names: names,
        chartWidth: layout.width,
        chartScroll: chartScroll,
      ),
      children: [
        for (final (index, name) in names.indexed)
          LayoutId(id: index, child: _tag(name)),
      ],
    );
  }

  /// Between the bays and the train. Those there is no height left for are
  /// counted in one more name, which opens the install's page.
  List<_PlacedName> _itemNames() {
    const double from = FactoryGanttLayout.axisHeight;
    final double to = layout.trainTop - 2;
    final List<_PlacedName> all = [
      // Those with a bar to stand beside come first, for when not all fit.
      for (final hasBar in [true, false])
        for (final train in route.trains)
          for (final routed in train.brought)
            if ((routed.carried != null) == hasBar)
              _itemName(routed, train.train),
    ];
    final int most = (to - from) ~/ _rowHeight;
    if (all.length <= most) return _spreadOut(all, from: from, to: to);
    final List<_PlacedName> named = all.take(max(0, most - 1)).toList();
    return _spreadOut(
      [
        ...named,
        _PlacedName(
          text: '+${all.length - named.length} more',
          outline: tintOf(route.deploy.app),
          bar: layout.trainRect(route.trains.first.train),
          top: to,
          onSelected: onInstallSelected,
        ),
      ],
      from: from,
      to: to,
    );
  }

  _PlacedName _itemName(RouteItem routed, TimelineBar train) {
    final CarriedSession? carried = routed.carried;
    // One with no session on record stands above its train.
    final Rect bar = carried == null
        ? layout.trainRect(train)
        : layout.sessionRect(carried.session, carried.bay);
    return _PlacedName(
      text: routed.item.title,
      outline: tintOf(routed.item.app),
      bar: carried != null && bar.width >= _iconInBar
          ? Rect.fromLTWH(bar.left, bar.top, _iconInBar, bar.height)
          : bar,
      top: carried == null
          ? layout.trainTop - _rowHeight
          : bar.center.dy - _nameHeight / 2,
      onSelected: () => onFeedbackSelected(routed.item.feedback),
    );
  }

  /// Between the top of the train lane and the devices. Trains there is no
  /// height left for are told of on the install's page.
  List<_PlacedName> _trainNames() {
    final double from = layout.trainTop;
    final double to = layout.deviceLaneTop(layout.platforms.first);
    return _spreadOut(
      [
        for (final RouteTrain(:train) in route.trains.take(
          (to - from) ~/ _rowHeight,
        ))
          _PlacedName(
            text:
                '${FactoryPipeline.clock(train.startedAt)} train · '
                '${train.items.length} aboard',
            outline: EColors.textSecondary,
            bar: layout.trainRect(train),
            top: layout.trainRect(train).center.dy - _nameHeight / 2,
            onSelected: () => onTrainSelected(train),
          ),
      ],
      from: from,
      to: to,
    );
  }

  _PlacedName _installName() {
    final TimelineDeploy deploy = route.deploy;
    final Rect mark = layout.deployRects[deploy.jobId]!;
    final String outcome = deploy.status == DeployJobStatus.succeeded
        ? 'On ${deploy.platform.deployTargetLabel}'
        : deploy.status.pillLabel;
    return _PlacedName(
      text: '$outcome ${FactoryPipeline.clock(deploy.startedAt)}',
      outline: deploy.status.markColor,
      bar: mark,
      top: mark.center.dy - _nameHeight / 2,
      onSelected: onInstallSelected,
    );
  }

  /// [names] moved up or down as little as gives each a height of its own.
  /// There is room for all of them between [from] and [to].
  static List<_PlacedName> _spreadOut(
    List<_PlacedName> names, {
    required double from,
    required double to,
  }) {
    final List<_PlacedName> topFirst = names.toList()
      ..sort((left, right) => left.top.compareTo(right.top));
    final List<double> tops = [];
    for (final name in topFirst) {
      tops.add(max(name.top, tops.isEmpty ? from : tops.last + _rowHeight));
    }
    double lowest = to - _nameHeight;
    for (var index = tops.length - 1; index >= 0; index--) {
      tops[index] = min(tops[index], lowest);
      lowest = tops[index] - _rowHeight;
    }
    return [
      for (final (index, name) in topFirst.indexed) name.movedTo(tops[index]),
    ];
  }

  Widget _tag(_PlacedName name) => Material(
    color: const Color(0xFF34365A),
    elevation: 6,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(9),
      side: BorderSide(color: name.outline.withValues(alpha: 0.8)),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: name.onSelected,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            Flexible(
              child: Text(
                name.text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: FactoryText.changeTitle,
              ),
            ),
            Text('›', style: FactoryText.changeTitle),
          ],
        ),
      ),
    ),
  );
}

class const _PlacedName({
  required final String text,
  required final Color outline,

  /// What it stands beside, on the chart.
  required final Rect bar,
  required final double top,
  required final VoidCallback onSelected,
}) {
  _PlacedName movedTo(double top) => _PlacedName(
    text: text,
    outline: outline,
    bar: bar,
    top: top,
    onSelected: onSelected,
  );
}

/// Follows the chart as it scrolls: right of the bar where that fits, else left
/// of it, else against the edge of the view.
class _BesideBars({
  required final List<_PlacedName> names,
  required final double chartWidth,
  required final ScrollController chartScroll,
}) extends MultiChildLayoutDelegate {
  this : super(relayout: chartScroll);

  static const _gap = 4.0;

  @override
  void performLayout(Size size) {
    // The chart scrolls from its right end.
    final double viewLeft = chartWidth - size.width - chartScroll.offset;
    for (final (index, name) in names.indexed) {
      final double width = layoutChild(
        index,
        BoxConstraints(
          maxWidth: size.width,
          minHeight: InstallRouteNames._nameHeight,
          maxHeight: InstallRouteNames._nameHeight,
        ),
      ).width;
      final double rightOfBar = name.bar.right - viewLeft + _gap;
      final double leftOfBar = name.bar.left - viewLeft - _gap - width;
      final double furthest = size.width - width;
      final double left = [rightOfBar, leftOfBar].firstWhere(
        (left) => left >= 0 && left <= furthest,
        orElse: () => rightOfBar.clamp(0, furthest),
      );
      positionChild(index, Offset(left, name.top));
    }
  }

  @override
  bool shouldRelayout(_BesideBars oldDelegate) => true;
}
