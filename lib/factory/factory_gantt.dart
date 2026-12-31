import 'dart:math';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../projects/project_app_icon_tile.dart';
import 'factory_pipeline.dart';
import 'factory_style.dart';
import 'factory_timeline.dart';

/// A lane per session bay over the past day, so idle capacity shows as gaps.
/// Selecting a bar tells that change's whole story.
class const FactoryGantt({
  super.key,
  required final FactoryTimeline timeline,
  required final int bayLimit,
}) extends StatelessWidget {
  static const _labelWidth = 56.0;
  static const _rowHeight = 28.0;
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
          '${timeline.resolvedCount} resolved in the past 24 hours · outlined '
          'is still to come · select a bar for its times',
          style: FactoryText.note,
        ),
      ],
    );
  }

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
        Text(
          'What each session bay turned out',
          style: FactoryText.sectionTitle,
        ),
        Wrap(
          spacing: ELayout.spaceMd,
          children: [
            for (final stage in const [
              PipelineStage.working,
              PipelineStage.testing,
            ])
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: ELayout.spaceXs,
                children: [
                  ColoredBox(
                    color: stage.color,
                    child: const SizedBox.square(dimension: 9),
                  ),
                  Text(stage.title, style: FactoryText.note),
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
          for (final (index, bay) in timeline.bays.indexed)
            SizedBox(
              height: _rowHeight * bay.rows.length + ELayout.spaceSm,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  index < bayLimit ? 'Bay ${index + 1}' : 'Over $bayLimit',
                  style: FactoryText.note,
                ),
              ),
            ),
        ],
      ),
    );
  }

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
                SizedBox(
                  height: _rowHeight * bay.rows.length + ELayout.spaceSm,
                  child: Stack(
                    children: [
                      for (final (rowIndex, row) in bay.rows.indexed)
                        for (final change in row)
                          Positioned(
                            left: x(change.startedAt),
                            top: ELayout.spaceXs + rowIndex * _rowHeight,
                            width: max(
                              3,
                              x(change.drawnUntil) - x(change.startedAt) - 1,
                            ),
                            height: _barHeight,
                            child: _bar(context, change, x),
                          ),
                    ],
                  ),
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

  Widget _bar(
    BuildContext context,
    TimelineChange change,
    double Function(DateTime time) x,
  ) {
    final double left = x(change.startedAt);
    final double solidWidth = x(change.until) - left;
    final double wholeWidth = x(change.drawnUntil) - left;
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
      message: '${change.app}: ${change.title}',
      child: GestureDetector(
        onTap: () => _showChangeTimes(context, change),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Stack(
            children: [
              for (final MapEntry(key: stage, value: stageSpan)
                  in change.stages.entries)
                span(stageSpan.from, stageSpan.to, stage.color),
              for (final run in change.testRuns)
                span(run.from, run.to, PipelineStage.testing.color),
              if (change.drawnUntil.isAfter(change.until))
                Positioned(
                  left: solidWidth,
                  right: 0,
                  top: 0,
                  bottom: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: change.reachedStage.color.withValues(alpha: 0.18),
                      border: Border.all(
                        color: change.reachedStage.color.withValues(alpha: 0.7),
                      ),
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
                      change.title,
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

  Future<void> _showChangeTimes(BuildContext context, TimelineChange change) {
    String length(TimelineSpan span) =>
        FactoryPipeline.lengthCaption(span.length);
    final Duration tested = change.testRuns.fold(
      Duration.zero,
      (total, run) => total + run.length,
    );
    final List<String> times = [
      'Sent ${FactoryPipeline.clock(change.sentAt)}',
      'Begun ${FactoryPipeline.clock(change.startedAt)}',
      for (final MapEntry(key: stage, value: span) in change.stages.entries)
        if (stage == PipelineStage.working && tested > Duration.zero)
          '${stage.title} ${length(span)}, '
              'testing ${FactoryPipeline.lengthCaption(tested)} of it'
        else
          '${stage.title} ${length(span)}',
      if (change.resolvedAt != null)
        'Resolved ${FactoryPipeline.clock(change.resolvedAt!)}'
      else if (change.expectedBy != null)
        'Should be resolved ~${FactoryPipeline.clock(change.expectedBy!)}',
    ];
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          spacing: ELayout.spaceSm,
          children: [
            ProjectAppIconTile(iconPngBytes: change.iconPngBytes, size: 20),
            Expanded(
              child: Text(change.title, style: FactoryText.sectionTitle),
            ),
          ],
        ),
        content: SelectionArea(
          child: Text(
            [
              ...times,
              if (change.resolution != null) '\n${change.resolution}',
            ].join('\n'),
            style: FactoryText.summary,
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
}
