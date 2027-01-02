import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../factory/factory_pipeline.dart';
import '../factory/factory_style.dart';
import 'dashboard_report.dart';

extension AlertKindAppearance on AlertKind {
  IconData get icon => switch (this) {
    AlertKind.failed => Icons.error_rounded,
    AlertKind.needsYou => Icons.front_hand_rounded,
    AlertKind.stuck => Icons.hourglass_bottom_rounded,
    AlertKind.overLimit => Icons.trending_up_rounded,
    AlertKind.blind => Icons.visibility_off_rounded,
    AlertKind.unknown => Icons.help_outline_rounded,
  };
}

extension DashboardAlertAppearance on DashboardAlert {
  Color get color => isRed ? EColors.danger : EColors.warning;
}

/// As the Factory tab colors the stages these are made of.
extension InstallTimePartColor on InstallTimePart {
  Color get color => switch (this) {
    InstallTimePart.waiting => PipelineStage.waiting.color,
    InstallTimePart.building => PipelineStage.working.color,
    InstallTimePart.testing => PipelineStage.testing.color,
    InstallTimePart.shipping => PipelineStage.merging.color,
  };
}

/// How far back the charts reach.
enum DashboardRange({
  required final String label,
  required final Duration length,
}) {
  day(label: 'Day', length: Duration(hours: 24)),
  week(label: 'Week', length: Duration(days: 7)),
  month(label: 'Month', length: Duration(days: 30));

  bool get isByHour => this == day;

  /// The figures of [series] within this range before [now]: by the hour for a
  /// day, and by the day beyond.
  List<MeasurePoint> points(MeasureSeries series, DateTime now) {
    final DateTime from = now.subtract(length);
    return [
      for (final point in isByHour ? series.hours : series.days)
        if (!point.start.isBefore(from)) point,
    ];
  }

  /// The hour or day that [at] is in.
  DateTime startOf(DateTime at) => isByHour
      ? DateTime(at.year, at.month, at.day, at.hour)
      : DateTime(at.year, at.month, at.day);

  /// The start of the hour or day after the one [start] begins.
  DateTime after(DateTime start) => isByHour
      ? start.add(const Duration(hours: 1))
      : DateTime(start.year, start.month, start.day + 1);
}

/// The Dashboard's type, as dense as the Factory's.
abstract final class DashboardText() {
  static TextStyle get sectionTitle => EText.serifTitle(15);
  static TextStyle get figure => _emphasized(13);
  static TextStyle get name => _emphasized(12.5);
  static TextStyle get note =>
      EText.body.small.muted.copyWith(fontSize: 11.5, height: 1.25);
  static TextStyle get detail => EText.body.small.copyWith(
    fontSize: 12.5,
    height: 1.25,
    color: EColors.textPrimary,
  );

  static TextStyle _emphasized(double size) => EText.body.small.copyWith(
    fontSize: size,
    fontWeight: EText.emphasisWeight,
    color: EColors.textPrimary,
    height: 1.25,
  );
}
