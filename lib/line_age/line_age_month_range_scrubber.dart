import 'package:clock/clock.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/workbench_action_accents.dart';
import 'line_age_directory_groups.dart';
import 'line_age_report.dart';

/// All-history miniature of last-touched lines per month, stacked in legend
/// colors. Dragging its window narrows the Line age charts to the months it
/// covers.
class const LineAgeMonthRangeScrubber({
  /// The whole report, not one already narrowed to a window.
  required final LineAgeReport report,
  required final LineAgeDirectoryLegend legend,

  /// The window as last dragged; null before the first drag.
  required final EChartVisibleRange? draggedRange,

  /// Where the window starts before the first drag; it runs through today.
  required final DateTime defaultStart,
  required final ValueChanged<EChartVisibleRange> onVisibleRangeChanged,
}) extends StatelessWidget {
  static const _height = 44.0;

  /// [draggedRange], or [defaultStart] through today before the first drag,
  /// kept within [report]'s timeline. Null when the report has no months.
  static EChartVisibleRange? shownRange(
    LineAgeReport report, {
    required EChartVisibleRange? draggedRange,
    required DateTime defaultStart,
  }) {
    final List<LineAgeMonth> timeline = report.timelineMonths;
    if (timeline.isEmpty) return null;
    final DateTime fullStart = _firstDayOf(timeline.first);
    final DateTime fullEnd = _lastDayOf(timeline.last);
    return (draggedRange ??
            EChartVisibleRange(start: defaultStart, end: fullEnd))
        .clampedTo(earliest: fullStart, latest: fullEnd);
  }

  /// Months [shownRange] touches, from the month of its first day through
  /// the month of its last.
  static LineAgeMonthWindow monthWindowOf(EChartVisibleRange shownRange) =>
      LineAgeMonthWindow(
        firstMonth: shownRange.start.yearMonthKey,
        lastMonth: shownRange.end.yearMonthKey,
      );

  @override
  Widget build(BuildContext context) {
    final EChartVisibleRange? visible = shownRange(
      report,
      draggedRange: draggedRange,
      defaultStart: defaultStart,
    );
    if (visible == null) return const SizedBox.shrink();
    final List<LineAgeMonth> timeline = report.timelineMonths;
    return EChartAllTimeRangeScrubber(
      rangeStart: _firstDayOf(timeline.first),
      rangeEnd: _lastDayOf(timeline.last),
      bars: timeline.mapL(_lastTouchedBar),
      height: _height,
      windowColor: WorkbenchActionAccents.lineAge,
      visible: visible,
      onVisibleRangeChanged: onVisibleRangeChanged,
    );
  }

  EChartAllTimeRangeBar _lastTouchedBar(LineAgeMonth month) {
    return EChartAllTimeRangeBar(
      start: _firstDayOf(month),
      end: _lastDayOf(month),
      segments: legend
          .stacksForMonth(month)
          .mapL(
            (stack) => EChartAllTimeRangeBarSegment(
              value: stack.lineCount.toDouble(),
              color: legend.colorForKey(stack.key),
            ),
          ),
    );
  }

  static DateTime _firstDayOf(LineAgeMonth month) =>
      DateTime(month.year!, month.monthNumber!);

  /// The current month ends today, not at its calendar end.
  static DateTime _lastDayOf(LineAgeMonth month) {
    final calendarEnd = DateTime(month.year!, month.monthNumber! + 1, 0);
    final DateTime today = clock.now().startOfDay;
    return calendarEnd.isAfter(today) ? today : calendarEnd;
  }
}
