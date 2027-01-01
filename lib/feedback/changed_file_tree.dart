import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../commit/file_diff.dart';
import '../commit/file_diff_card.dart';
import 'changed_folder.dart';
import 'inbox_style.dart';

/// One repo's changed files as an indented tree.
class const ChangedFileTree({
  super.key,
  required final ChangedFolder repoFolder,
  required final FileDiff? selectedFile,
  required final ValueChanged<FileDiff> onFileSelected,
}) extends StatelessWidget {
  static double get _indent => ELayout.typeSize(18);
  static double get _iconSize => ELayout.typeSize(13);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: _rowsIn(repoFolder, depth: 0),
  );

  List<Widget> _rowsIn(ChangedFolder folder, {required int depth}) => [
    for (final subfolder in folder.folders) ...[
      _folderRow(subfolder, depth: depth),
      ..._rowsIn(subfolder, depth: depth + 1),
    ],
    for (final file in folder.files) _fileRow(file, depth: depth),
  ];

  Widget _folderRow(ChangedFolder folder, {required int depth}) => _indented(
    depth,
    icon: Icon(
      Icons.folder_outlined,
      size: _iconSize,
      color: EColors.accentGlow,
    ),
    label: Text(folder.name, style: InboxText.meta),
  );

  Widget _fileRow(FileDiff file, {required int depth}) => Material(
    color: file == selectedFile ? EColors.accentSoft : Colors.transparent,
    child: InkWell(
      onTap: () => onFileSelected(file),
      child: _indented(
        depth,
        icon: Icon(
          Icons.description_outlined,
          size: _iconSize,
          color: EColors.textMuted,
        ),
        label: Text(p.url.basename(file.path), style: InboxText.rowTitle),
        counts: file.isBinary
            ? Text(
                file.imageChange?.name ?? file.statCaption,
                style: EText.caption,
              )
            : ChangedLineCounts(added: file.added, removed: file.removed),
      ),
    ),
  );

  /// A guide line runs down under each folder the row is inside.
  Widget _indented(
    int depth, {
    required Widget icon,
    required Widget label,
    Widget? counts,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: ELayout.spaceMd),
    child: IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var level = 0; level < depth; level++) _guideLine(),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical: ELayout.spaceXs - 1,
              ),
              child: Row(
                spacing: ELayout.spaceSm - 2,
                children: [
                  icon,
                  Expanded(child: label),
                  ?counts,
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _guideLine() => SizedBox(
    width: _indent,
    child: const Align(
      alignment: Alignment(-0.3, 0),
      child: VerticalDivider(width: 1, color: EColors.borderStrong),
    ),
  );
}
