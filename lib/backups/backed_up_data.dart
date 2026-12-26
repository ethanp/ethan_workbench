import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../projects/project_app_icon_tile.dart';
import 'backup_report.dart';
import 'postgres_dump.dart';

/// How much each app's backup holds, one line per app. A selected app is
/// highlighted; an expanded one lists its tables under its line.
class const BackedUpAppList({
  super.key,
  required final BackupReport report,
  required final Map<String, Uint8List?> iconsByDatabaseName,
  required final ValueChanged<AppBackup> onAppSelected,

  /// The app whose tables are shown beside the list. Null where they are
  /// shown within it, and each line then has an arrow.
  final String? selectedDatabaseName,
  final Set<String> expandedDatabaseNames = const {},
}) extends StatelessWidget {
  static double get _icon => ELayout.typeSize(20);
  static double get _arrow => ELayout.typeSize(16);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AmountRow(
          inset: _inset,
          name: Text('App', style: EText.label.small.muted),
          rows: Text('Rows', style: EText.label.small.muted),
          size: Text('Size', style: EText.label.small.muted),
          trailing: _showsTablesInList ? SizedBox(width: _arrow) : null,
        ),
        for (final app in report.apps) ...[
          _appRow(app),
          if (expandedDatabaseNames.contains(app.database.databaseName))
            Padding(
              // Under the app's name, and level with its amounts.
              padding: EdgeInsets.only(
                left: _icon + ELayout.spaceSm,
                right: _arrow,
                bottom: ELayout.spaceSm,
              ),
              child: BackedUpTableList(app: app, showsHeader: false),
            ),
        ],
      ],
    );
  }

  bool get _showsTablesInList => selectedDatabaseName == null;

  /// Keeps text off the highlight's edge. Without a highlight, rows line up
  /// with the rest of the page.
  double get _inset => _showsTablesInList ? 0 : 6;

  Widget _appRow(AppBackup app) {
    final String databaseName = app.database.databaseName;
    final TextStyle amountStyle = EText.body.small.copyWith(height: 1.4);
    return Material(
      color: databaseName == selectedDatabaseName
          ? EColors.accent.withValues(alpha: 0.22)
          : Colors.transparent,
      child: InkWell(
        onTap: () => onAppSelected(app),
        child: _AmountRow(
          inset: _inset,
          name: Row(
            children: [
              ProjectAppIconTile(
                iconPngBytes: iconsByDatabaseName[databaseName],
                size: _icon,
              ),
              ELayout.hSpace.sm,
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(databaseName, style: EText.label.medium),
                ),
              ),
              if (report.problemsOf(app).isNotEmpty) ...[
                ELayout.hSpace.xs,
                Icon(
                  Icons.close_rounded,
                  size: ELayout.typeSize(14),
                  color: EColors.danger,
                ),
              ],
            ],
          ),
          rows: Text(
            app.isReadable ? app.rowCount.withThousandsSeparators : '–',
            style: amountStyle,
          ),
          size: Text(
            app.isReadable ? app.byteCount.asByteSize : '–',
            style: amountStyle,
          ),
          trailing: _showsTablesInList
              ? Icon(
                  expandedDatabaseNames.contains(databaseName)
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: _arrow,
                  color: EColors.textMuted,
                )
              : null,
        ),
      ),
    );
  }
}

/// The tables in one app's backup, largest first, with the empty ones named
/// together at the end.
class const BackedUpTableList({
  super.key,
  required final AppBackup app,
  final bool showsHeader = true,
}) extends StatelessWidget {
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
        if (showsHeader && tablesWithRows.isNotEmpty)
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
  final Widget? trailing,
  final double inset = 0,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final TextScaler textScaler = MediaQuery.textScalerOf(context);
    return Container(
      constraints: BoxConstraints(minHeight: ELayout.typeSize(28)),
      padding: EdgeInsets.symmetric(horizontal: inset),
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
          ?trailing,
        ],
      ),
    );
  }

  Widget _amount(Widget amount, double width) => SizedBox(
    width: width,
    child: Align(alignment: Alignment.centerRight, child: amount),
  );
}
