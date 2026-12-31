import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'backup_report.dart';
import 'postgres_dump.dart';

/// The tables in one app's backup, largest first, with the empty ones named
/// together at the end.
class const BackedUpTableList({super.key, required final AppBackup app})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    if (!app.isReadable) {
      return Text(
        app.unreadableReason == null
            ? 'No backup on the Mac.'
            : 'Cannot be read. ${app.unreadableReason}.',
        style: EText.caption,
      );
    }
    final List<DumpedTable> tablesWithRows = app.tables.whereL(
      (table) => table.rowCount > 0,
    );
    final List<String> emptyTableNames = [
      for (final table in app.tables)
        if (table.rowCount == 0) table.name,
    ]..sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (tablesWithRows.isNotEmpty)
          _AmountRow(
            name: Text('Table', style: EText.label.small.muted),
            rows: Text('Rows', style: EText.label.small.muted),
            size: Text('Size', style: EText.label.small.muted),
          ),
        ...tablesWithRows.map(_tableRow),
        if (emptyTableNames.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: ELayout.spaceSm),
            child: Text(
              'Empty: ${emptyTableNames.join(', ')}',
              style: EText.caption.muted,
            ),
          ),
      ],
    );
  }

  Widget _tableRow(DumpedTable table) {
    final TextStyle style = EText.body.small.copyWith(height: 1.4);
    return _AmountRow(
      name: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(table.name, style: style),
      ),
      rows: Text(table.rowCount.withThousandsSeparators, style: style),
      size: Text(table.byteCount.asByteSize, style: style),
    );
  }
}

/// A name, then a row count and a size in columns that line up down the page.
class const _AmountRow({
  required final Widget name,
  required final Widget rows,
  required final Widget size,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final TextScaler textScaler = MediaQuery.textScalerOf(context);
    return Container(
      constraints: BoxConstraints(minHeight: ELayout.typeSize(28)),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: EColors.border)),
      ),
      child: Row(
        children: [
          Expanded(child: name),
          ELayout.hSpace.sm,
          // Wide enough for "9,999,999" and "999 bytes".
          _amount(rows, textScaler.scale(ELayout.typeSize(62))),
          _amount(size, textScaler.scale(ELayout.typeSize(72))),
        ],
      ),
    );
  }

  Widget _amount(Widget amount, double width) => SizedBox(
    width: width,
    child: Align(alignment: Alignment.centerRight, child: amount),
  );
}
