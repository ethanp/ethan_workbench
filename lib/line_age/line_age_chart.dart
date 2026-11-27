import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'line_age_report.dart';
import 'line_age_directory_groups.dart';
import 'line_age_directory_legend_bar.dart';
import 'line_age_histogram_geometry.dart';
import 'line_age_histogram_painter.dart';

/// Line-age histogram + directory legend. Selection and the hovered
/// directory live on [LineAgeScreen], so other charts share them.
class const LineAgeChart({
  required final LineAgeReport report,
  required final LineAgeDirectoryLegend legend,
  required final LineAgeMonth? selectedMonth,
  required final String? selectedDirectory,
  required final String? emphasizedDirectory,
  required final void Function(LineAgeMonth? month, String? directory)
  onMonthAndDirectorySelected,

  /// Pointer over a directory's stack or legend entry; null when it leaves.
  required final ValueChanged<String?> onDirectoryHovered,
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
        const SizedBox(height: ELayout.spaceSm),
        LineAgeDirectoryLegendBar(
          legend: widget.legend,
          emphasizedDirectory: widget.emphasizedDirectory,
          onHoverDirectory: widget.onDirectoryHovered,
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
            widget.onDirectoryHovered(null);
          },
          onHover: (event) {
            final hit = geometry.hitTestStack(
              report: widget.report,
              legend: widget.legend,
              position: event.localPosition,
            );
            widget.onDirectoryHovered(hit?.directory);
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
              widget.onMonthAndDirectorySelected(hit?.month, hit?.directory);
            },
            child: CustomPaint(
              painter: LineAgeHistogramPainter(
                report: widget.report,
                legend: widget.legend,
                hoveredMonth: _hoveredMonth?.month,
                selectedMonth: widget.selectedMonth?.month,
                emphasizedDirectory: widget.emphasizedDirectory,
              ),
              child: const SizedBox.expand(),
            ),
          ),
        );
      },
    );
  }
}
