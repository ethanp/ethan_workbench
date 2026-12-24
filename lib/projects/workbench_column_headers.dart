import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'workbench_row_cell.dart';
import 'workbench_row_layout.dart';

/// The project list's column labels, each over its column and in line with
/// the icons of the cells below it, in the same lines as the rows' columns.
/// A table also labels its name column PROJECT; a card's name line needs no
/// label.
class const WorkbenchColumnHeaders() extends StatelessWidget {
  static TextStyle get _labelStyle => EText.body.tiny.copyWith(
    fontSize: EText.body.tiny.fontSize! * WorkbenchRowCell.touchTextScale,
    color: EColors.textMuted,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.2,
    height: 1.0,
  );

  static const _projectLabel = 'PROJECT';

  static double projectLabelWidth(TextScaler scaler) => _projectLabel
      .laidOutWidth(_labelStyle, textScaler: scaler)
      .ceilToDouble();

  /// Room [label] takes over its column, the cells' inset included.
  static double labelWidth(String label, {required TextScaler textScaler}) =>
      (WorkbenchRowCell.contentInset +
              label.laidOutWidth(_labelStyle, textScaler: textScaler))
          .ceilToDouble();

  @override
  Widget build(BuildContext context) {
    final WorkbenchRowLayout layout = WorkbenchRowLayout.of(context);
    final TextScaler textScaler = MediaQuery.textScalerOf(context);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: ELayout.typeSize(8)),
      child: layout.arrangeHeaderLabels(
        projectLabel: _label(_projectLabel, inset: 0),
        columnLabel: (column) => _label(
          labelWidth(column.label, textScaler: textScaler) <=
                  layout.widthOf(column)
              ? column.label
              : column.narrowLabel,
        ),
      ),
    );
  }

  Widget _label(String text, {double? inset}) {
    return Padding(
      padding: EdgeInsets.only(left: inset ?? WorkbenchRowCell.contentInset),
      child: Text(text, style: _labelStyle, maxLines: 1, softWrap: false),
    );
  }
}
