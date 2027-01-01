import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'dashboard_report.dart';

extension AlertKindAppearance on AlertKind {
  Color get color => isRed ? EColors.danger : EColors.warning;

  IconData get icon => switch (this) {
    AlertKind.failed => Icons.error_rounded,
    AlertKind.needsYou => Icons.front_hand_rounded,
    AlertKind.stuck => Icons.hourglass_bottom_rounded,
    AlertKind.overLimit => Icons.trending_up_rounded,
    AlertKind.capacity => Icons.storage_rounded,
    AlertKind.blind => Icons.visibility_off_rounded,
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

  /// The figures of [series] within this range before [now]: by the hour for a
  /// day, and by the day beyond.
  List<MeasurePoint> points(MeasureSeries series, DateTime now) {
    final DateTime from = now.subtract(length);
    return [
      for (final point in this == day ? series.hours : series.days)
        if (!point.start.isBefore(from)) point,
    ];
  }

  /// Whether [at] falls in the hour or day [point] tells.
  bool covers(MeasurePoint point, DateTime at) => this == day
      ? at.difference(point.start) >= Duration.zero &&
            at.difference(point.start) < const Duration(hours: 1)
      : DateUtils.isSameDay(point.start, at);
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
