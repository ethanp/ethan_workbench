import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'workbench_row_layout.dart';

/// RUN / DEPLOY / SOURCE, once above the project list, each over its well.
class const WorkbenchColumnHeaders({required final WorkbenchRowColumns columns})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final compact = EWidthClass.of(context).isCompact;
    final double columnGap = compact
        ? WorkbenchRowLayout.compactColumnGap
        : WorkbenchRowLayout.columnGap;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact
            ? WorkbenchRowLayout.compactRowPadH
            : WorkbenchRowLayout.rowPadH,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final WorkbenchRowSlotWidths widths = columns.widthsFor(
            constraints.maxWidth,
            compact: compact,
          );
          final headers = <Widget>[];
          void addHeader(double width, String label) {
            if (width <= 0) return;
            if (headers.isNotEmpty) headers.add(SizedBox(width: columnGap));
            headers.add(SizedBox(width: width, child: _ColumnLabel(label)));
          }

          addHeader(widths.run, 'RUN');
          addHeader(widths.deploy, 'DEPLOY');
          addHeader(widths.source, 'SOURCE');
          return Row(
            children: [
              if (widths.identity > 0)
                SizedBox(width: widths.identity + ELayout.spaceMd),
              ...headers,
            ],
          );
        },
      ),
    );
  }
}

class const _ColumnLabel(final String label) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Text(
        label,
        style: EText.caption.copyWith(
          color: EColors.textMuted,
          fontSize: ELayout.typeSize(10),
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
          height: 1.0,
        ),
        maxLines: 1,
      ),
    );
  }
}
