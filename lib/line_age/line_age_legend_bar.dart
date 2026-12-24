import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'line_age_legend.dart';

/// Color key for group stacks. Hovering a group highlights it in the charts;
/// on a phone a tap does, and a second tap clears it.
class const LineAgeLegendBar({
  required final LineAgeLegend legend,
  required final String? emphasizedGroup,
  required final ValueChanged<String?> onHoverGroup,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    // One entry per line would leave a phone's histogram no height.
    if (EWidthClass.of(context).isCompact) return _entriesInRunningLines();
    return Padding(
      padding: const EdgeInsets.only(left: 56, right: 8),
      child: EChartLegend(entries: legend.orderedKeys.mapL(_groupEntry)),
    );
  }

  Widget _entriesInRunningLines() => Wrap(
    spacing: ELayout.spaceMd,
    children: legend.orderedKeys.mapL(
      (key) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onHoverGroup(emphasizedGroup == key ? null : key),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: ELayout.spaceXs),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: ELayout.spaceXs,
            children: [
              _swatch(key),
              Text(
                key,
                style: EText.caption.inChartFont.copyWith(
                  color: _isDimmed(key)
                      ? EColors.textMuted
                      : EColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  bool _isDimmed(String key) =>
      emphasizedGroup != null && emphasizedGroup != key;

  Widget _swatch(String key) {
    final Color color = legend.colorForKey(key);
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        color: _isDimmed(key) ? color.withValues(alpha: 0.35) : color,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }

  EChartLegendEntry _groupEntry(String key) {
    return EChartLegendEntry(
      swatch: _swatch(key),
      label: key,
      labelStyle: EText.caption.copyWith(color: EColors.textSecondary),
      dimmed: _isDimmed(key),
      onHoverChanged: (hovering) => onHoverGroup(hovering ? key : null),
    );
  }
}
