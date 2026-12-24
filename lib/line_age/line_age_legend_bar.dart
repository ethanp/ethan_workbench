import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'line_age_legend.dart';

/// Color key for group stacks — hover previews emphasis on the histogram.
class const LineAgeLegendBar({
  required final LineAgeLegend legend,
  required final String? emphasizedGroup,
  required final ValueChanged<String?> onHoverGroup,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 56, right: 8),
      child: EChartLegend(entries: legend.orderedKeys.mapL(_groupEntry)),
    );
  }

  EChartLegendEntry _groupEntry(String key) {
    final dimmed = emphasizedGroup != null && emphasizedGroup != key;
    final color = legend.colorForKey(key);
    return EChartLegendEntry(
      swatch: Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: dimmed ? color.withValues(alpha: 0.35) : color,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
      label: key,
      labelStyle: EText.caption.copyWith(color: EColors.textSecondary),
      dimmed: dimmed,
      onHoverChanged: (hovering) => onHoverGroup(hovering ? key : null),
    );
  }
}
