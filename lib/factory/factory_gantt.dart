import 'dart:math';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../projects/project_app_icon_tile.dart';
import 'factory_pipeline.dart';
import 'factory_style.dart';
import 'factory_timeline.dart';

/// A lane per session bay over the past day, so idle capacity shows as gaps,
/// and one under them for the release train. Selecting a bar tells its times.
class const FactoryGantt({
  super.key,
  required final FactoryTimeline timeline,
  required final int bayLimit,
}) extends StatelessWidget {
  static const _labelWidth = 56.0;
  static const _laneHeight = 32.0;
  static const _barHeight = 24.0;
  static const _axisHeight = 18.0;

  /// Narrower than this an hour says too little, and the lanes scroll.
  static const _narrowestHour = 150.0;

  /// A bar shorter than this has no room for any of its name.
  static const _narrowestLabel = 40.0;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: ELayout.spaceSm,
      children: [
        _heading(),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _bayLabels(),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  // Opens on now, at the right.
                  reverse: true,
                  child: _lanes(context, width: _width(constraints.maxWidth)),
                ),
              ),
            ),
          ],
        ),
        Text(
          '${_counted(timeline.sessionCount, 'session')} and '
          '${_counted(timeline.trains.length, 'release train')} in the past '
          '24 hours · testing as the test runner timed it · outlined is still '
          'to come · select a bar for its times',
          style: FactoryText.note,
        ),
      ],
    );
  }

  static String _counted(int count, String thing) =>
      '$count $thing${count == 1 ? '' : 's'}';

  double _width(double available) => max(
    available,
    _narrowestHour * timeline.to.difference(timeline.from).inMinutes / 60,
  );

  Widget _heading() {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: ELayout.spaceMd,
      runSpacing: ELayout.spaceXs,
      children: [
        Text('What each session bay did', style: FactoryText.sectionTitle),
        Wrap(
          spacing: ELayout.spaceMd,
          children: [
            for (final (color, label) in [
              (PipelineStage.working.color, PipelineStage.working.title),
              (PipelineStage.testing.color, PipelineStage.testing.title),
              (PipelineStage.merging.color, 'Train run'),
            ])
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: ELayout.spaceXs,
                children: [
                  ColoredBox(
                    color: color,
                    child: const SizedBox.square(dimension: 9),
                  ),
                  Text(label, style: FactoryText.note),
                ],
              ),
          ],
        ),
      ],
    );
  }

  Widget _bayLabels() {
    return SizedBox(
      width: _labelWidth,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: _axisHeight),
          for (var index = 0; index < timeline.bays.length; index++)
            _laneLabel(
              index < bayLimit ? 'Bay ${index + 1}' : 'Over $bayLimit',
            ),
          if (timeline.trains.isNotEmpty) _laneLabel('Train'),
        ],
      ),
    );
  }

  Widget _laneLabel(String label) => SizedBox(
    height: _laneHeight,
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(label, style: FactoryText.note),
    ),
  );

  Widget _lanes(BuildContext context, {required double width}) {
    final int spanMicroseconds = timeline.to
        .difference(timeline.from)
        .inMicroseconds;
    double x(DateTime time) =>
        width *
        time.difference(timeline.from).inMicroseconds /
        spanMicroseconds;
    final List<DateTime> hours = [
      for (
        DateTime hour = timeline.from;
        hour.isBefore(timeline.to);
        hour = hour.add(const Duration(hours: 1))
      )
        hour,
    ];
    final double nowX = x(timeline.now);
    return SizedBox(
      width: width,
      child: Stack(
        children: [
          for (final hour in hours)
            Positioned(
              left: x(hour),
              top: _axisHeight,
              bottom: 0,
              width: 1,
              child: const ColoredBox(color: EColors.border),
            ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: _axisHeight,
                child: Stack(
                  children: [
                    for (final hour in hours)
                      // The word for now takes the place of an hour it covers.
                      if ((x(hour) - nowX).abs() > 46)
                        Positioned(
                          left: x(hour) + 3,
                          child: Text(
                            DateFormat('h a').format(hour),
                            style: FactoryText.note,
                          ),
                        ),
                    Positioned(
                      left: max(0, nowX - 24),
                      child: Text(
                        'now',
                        style: FactoryText.note.copyWith(color: EColors.danger),
                      ),
                    ),
                  ],
                ),
              ),
              for (final bay in timeline.bays)
                _lane(context, bay, x, color: PipelineStage.working.color),
              if (timeline.trains.isNotEmpty)
                _lane(
                  context,
                  timeline.trains,
                  x,
                  color: PipelineStage.merging.color,
                ),
            ],
          ),
          Positioned(
            left: nowX - 0.75,
            top: _axisHeight,
            bottom: 0,
            width: 1.5,
            child: const IgnorePointer(
              child: ColoredBox(color: EColors.danger),
            ),
          ),
        ],
      ),
    );
  }

  Widget _lane(
    BuildContext context,
    List<TimelineBar> bars,
    double Function(DateTime time) x, {
    required Color color,
  }) => SizedBox(
    height: _laneHeight,
    child: Stack(
      children: [
        for (final bar in bars)
          Positioned(
            left: x(bar.startedAt),
            top: ELayout.spaceXs,
            width: max(3, x(bar.drawnUntil) - x(bar.startedAt) - 1),
            height: _barHeight,
            child: _bar(context, bar, x, color: color),
          ),
      ],
    ),
  );

  Widget _bar(
    BuildContext context,
    TimelineBar bar,
    double Function(DateTime time) x, {
    required Color color,
  }) {
    final double left = x(bar.startedAt);
    final double solidWidth = x(bar.until) - left;
    final double wholeWidth = x(bar.drawnUntil) - left;
    // The name stands on the solid part in dark, or with too little of that,
    // over what is still to come in light.
    final bool isNamedOnSolid = solidWidth >= wholeWidth / 2;
    Widget span(DateTime from, DateTime to, Color color) => Positioned(
      left: x(from) - left,
      width: max(0, x(to) - x(from)),
      top: 0,
      bottom: 0,
      child: ColoredBox(color: color),
    );
    return Tooltip(
      message: bar.items.map((item) => '${item.app}: ${item.title}').join('\n'),
      child: GestureDetector(
        onTap: () => _showBarTimes(context, bar, color),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Stack(
            children: [
              span(bar.startedAt, bar.until, color),
              for (final run in bar.testRuns)
                span(run.from, run.to, PipelineStage.testing.color),
              if (bar.drawnUntil.isAfter(bar.until))
                Positioned(
                  left: solidWidth,
                  right: 0,
                  top: 0,
                  bottom: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.18),
                      border: Border.all(color: color.withValues(alpha: 0.7)),
                    ),
                  ),
                ),
              if (wholeWidth >= _narrowestLabel)
                Positioned(
                  left: isNamedOnSolid ? 5 : solidWidth + 5,
                  right: 4,
                  top: 0,
                  bottom: 0,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      bar.title,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: FactoryText.changeTitle.copyWith(
                        fontSize: 11,
                        color: isNamedOnSolid
                            ? EColors.background
                            : EColors.textPrimary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showBarTimes(
    BuildContext context,
    TimelineBar bar,
    Color color,
  ) {
    final bool isTrain = color == PipelineStage.merging.color;
    final List<String> times = [
      '${isTrain ? 'Left' : 'Took its bay'} '
          '${FactoryPipeline.clock(bar.startedAt)}',
      if (!bar.isOngoing)
        '${isTrain ? 'Ended' : 'Let it go'} ${FactoryPipeline.clock(bar.until)}',
      '${isTrain ? 'Running' : 'Working'} '
          '${FactoryPipeline.lengthCaption(bar.length)}, '
          '${bar.testRuns.isEmpty ? 'no test run timed' : 'testing ${FactoryPipeline.lengthCaption(bar.tested)} of it'}',
      if (bar.expectedBy != null)
        'Should be resolved ~${FactoryPipeline.clock(bar.expectedBy!)}',
    ];
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          isTrain ? 'Release train' : 'Session',
          style: FactoryText.sectionTitle,
        ),
        content: ESelectionArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: ELayout.spaceMd,
              children: [
                Text(times.join('\n'), style: FactoryText.summary),
                for (final item in bar.items) _itemTold(item),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _itemTold(TimelineItem item) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: ELayout.spaceSm,
    children: [
      ProjectAppIconTile(iconPngBytes: item.iconPngBytes, size: 20),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.title, style: FactoryText.changeTitle),
            Text(
              [
                'Sent ${FactoryPipeline.clock(item.sentAt)}',
                if (item.resolvedAt != null)
                  'resolved ${FactoryPipeline.clock(item.resolvedAt!)}',
              ].join(' · '),
              style: FactoryText.note,
            ),
            if (item.resolution != null)
              Text(item.resolution!, style: FactoryText.summary),
          ],
        ),
      ),
    ],
  );
}
