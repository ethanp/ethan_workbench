import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'line_age_report.dart';
import 'line_age_legend.dart';
import 'line_age_legend_bar.dart';
import 'line_age_histogram_geometry.dart';
import 'line_age_histogram_painter.dart';

/// Line-age histogram + group legend. Selection and the hovered
/// group live on [LineAgeScreen], so other charts share them.
class const LineAgeChart({
  required final LineAgeReport report,
  required final LineAgeLegend legend,
  required final LineAgeMonth? selectedMonth,
  required final String? selectedGroup,
  required final String? emphasizedGroup,
  required final void Function(LineAgeMonth? month, String? group)
  onMonthAndGroupSelected,

  /// Pointer over a group's stack or legend entry; null when it leaves.
  required final ValueChanged<String?> onGroupHovered,
}) extends StatefulWidget {
  @override
  State<LineAgeChart> createState() => _LineAgeChartState();
}

class _LineAgeChartState() extends State<LineAgeChart> {
  LineAgeMonth? _hoveredMonth;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: _histogram()),
        ELayout.vSpace.sm,
        LineAgeLegendBar(
          legend: widget.legend,
          emphasizedGroup: widget.emphasizedGroup,
          onHoverGroup: widget.onGroupHovered,
        ),
      ],
    );
  }

  Widget _histogram() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final geometry = LineAgeHistogramGeometry(size);
        return MouseRegion(
          onExit: (_) {
            setState(() => _hoveredMonth = null);
            widget.onGroupHovered(null);
          },
          onHover: (event) {
            final hit = geometry.hitTestStack(
              report: widget.report,
              legend: widget.legend,
              position: event.localPosition,
            );
            widget.onGroupHovered(hit?.group);
            if (hit?.month == _hoveredMonth) return;
            setState(() => _hoveredMonth = hit?.month);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              final hit = geometry.hitTestStack(
                report: widget.report,
                legend: widget.legend,
                position: details.localPosition,
              );
              widget.onMonthAndGroupSelected(hit?.month, hit?.group);
            },
            child: CustomPaint(
              painter: LineAgeHistogramPainter(
                report: widget.report,
                legend: widget.legend,
                hoveredMonth: _hoveredMonth?.month,
                selectedMonth: widget.selectedMonth?.month,
                emphasizedGroup: widget.emphasizedGroup,
              ),
              child: const SizedBox.expand(),
            ),
          ),
        );
      },
    );
  }
}
