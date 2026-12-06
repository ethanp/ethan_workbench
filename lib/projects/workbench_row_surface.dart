import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'workbench_row_detail.dart';
import 'workbench_row_layout.dart';

/// Row chrome and slot allocation shared by project rows and repo group
/// headers: identity, then RUN / DEPLOY / SOURCE wells at the widths every
/// row allocates from [columns], so wells line up under the column headers.
/// A null well keeps its slot blank. The wells read the row's
/// [WorkbenchRowDetails] to leave out what no longer fits.
class const WorkbenchRowSurface({
  super.key,
  required final WorkbenchRowColumns columns,
  required final Widget identity,
  final Widget? run,
  final Widget? deploy,
  required final Widget source,
  final bool attention = false,

  /// Rows of a repo group join into one block: only the block's outer
  /// corners are round.
  final BorderRadius? borderRadius,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final bool compact = EWidthClass.of(context).isCompact;
    final double rowPadH = compact
        ? WorkbenchRowLayout.compactRowPadH
        : WorkbenchRowLayout.rowPadH;
    return ESurface(
      kind: ESurfaceKind.row,
      attention: attention,
      borderRadius: borderRadius,
      padding: EdgeInsets.fromLTRB(
        rowPadH,
        WorkbenchRowLayout.rowPadV,
        rowPadH,
        WorkbenchRowLayout.rowPadV,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => _identityBesideWells(
          columns.widthsFor(
            constraints.maxWidth,
            compact: compact,
            textScale: MediaQuery.textScalerOf(context).scale(1),
          ),
          columnGap: compact
              ? WorkbenchRowLayout.compactColumnGap
              : WorkbenchRowLayout.columnGap,
        ),
      ),
    );
  }

  Widget _identityBesideWells(
    WorkbenchRowSlotWidths widths, {
    required double columnGap,
  }) {
    final wells = <Widget>[];
    for (final (double width, Widget? well) in [
      (widths.run, run),
      (widths.deploy, deploy),
      (widths.source, source),
    ]) {
      if (width <= 0) continue;
      if (wells.isNotEmpty) wells.add(SizedBox(width: columnGap));
      wells.add(SizedBox(width: width, child: well));
    }
    return WorkbenchRowDetailsScope(
      details: widths.details,
      child: Row(
        children: [
          if (widths.identity > 0) ...[
            SizedBox(width: widths.identity, child: identity),
            if (wells.isNotEmpty) ELayout.hSpace.md,
          ],
          ...wells,
        ],
      ),
    );
  }
}
