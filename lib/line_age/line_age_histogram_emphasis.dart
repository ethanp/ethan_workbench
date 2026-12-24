import 'dart:math' as math;

/// Hover, selection, and group emphasis for the line-age chart.
class const LineAgeHistogramEmphasis({
  required final String? hoveredMonth,
  required final String? selectedMonth,
  required final String? emphasizedGroup,
}) {
  bool isSelected(String yearMonth) => selectedMonth == yearMonth;

  bool isHovered(String yearMonth) => hoveredMonth == yearMonth;

  bool isEmphasized(String groupKey) =>
      emphasizedGroup == null || emphasizedGroup == groupKey;

  double opacityDimUnemphasizedAndUnselected({
    required bool groupEmphasized,
    required String yearMonth,
  }) {
    var alpha = groupEmphasized ? 0.92 : 0.18;
    if (!isSelected(yearMonth) &&
        !isHovered(yearMonth) &&
        selectedMonth != null) {
      alpha *= 0.55;
    }
    if (isHovered(yearMonth) && groupEmphasized) {
      alpha = math.min(1.0, alpha + 0.06);
    }
    return alpha;
  }
}
