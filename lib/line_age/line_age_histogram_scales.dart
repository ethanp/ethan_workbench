import 'dart:math' as math;

import 'package:ethan_ui/ethan_ui.dart';

import 'line_age_report.dart';

/// Left axis is last-touched peak; right axis is project-size peak.
class LineAgeHistogramScales({
  required final EChartValueScale lastTouched,
  required final EChartValueScale projectSize,
}) {
  factory from(
    LineAgeReport report, {
    required int lastTouchedTickCount,
    required int projectSizeTickCount,
  }) {
    return LineAgeHistogramScales(
      lastTouched: EChartValueScale.nice(
        _lastTouchedPeak(report),
        targetTickCount: lastTouchedTickCount,
        labelHeadroomInSteps: _peakLabelHeadroomInSteps,
      ),
      projectSize: EChartValueScale.nice(
        report.projectSizeByMonth.peak.toDouble(),
        targetTickCount: projectSizeTickCount,
        labelHeadroomInSteps: _peakLabelHeadroomInSteps,
      ),
    );
  }

  static const double _peakLabelHeadroomInSteps = 0.25;

  static double _lastTouchedPeak(LineAgeReport report) {
    if (report.timelineMonths.isEmpty) return 0;
    return report.timelineMonths
        .map((month) => month.totalLines)
        .reduce(math.max)
        .toDouble();
  }
}
