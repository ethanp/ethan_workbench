import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'workbench_row_layout.dart';
import 'workbench_row_surface.dart';

/// Projects that share one git repo, joined into one block: a header row
/// for the repo (its Line age and Commit in SOURCE), then each app's row.
class const WorkbenchRepoGroup({
  super.key,
  required final WorkbenchRowColumns columns,
  required final String repoName,

  /// The repo's Line age and Commit.
  required final Widget repoSource,

  /// [ProjectWorkbenchRow]s, each built with [appRowRadius].
  required final List<Widget> appRows,
}) extends StatelessWidget {
  static const _joinGap = 2.0;
  static const _outerRadius = Radius.circular(ELayout.radiusMd);
  static const _innerRadius = Radius.circular(3);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _repoHeaderRow(),
        for (final appRow in appRows) ...[
          const SizedBox(height: _joinGap),
          appRow,
        ],
      ],
    );
  }

  /// Only the last app row rounds the block's bottom corners.
  static BorderRadius appRowRadius(int appIndex, {required int appCount}) =>
      appIndex == appCount - 1
      ? const BorderRadius.vertical(top: _innerRadius, bottom: _outerRadius)
      : const BorderRadius.all(_innerRadius);

  Widget _repoHeaderRow() {
    return WorkbenchRowSurface(
      columns: columns,
      borderRadius: const BorderRadius.vertical(
        top: _outerRadius,
        bottom: _innerRadius,
      ),
      identity: _repoIdentity(),
      source: repoSource,
    );
  }

  Widget _repoIdentity() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.folder_rounded,
          size: ELayout.listRowIcon,
          color: EColors.textMuted,
        ),
        const SizedBox(height: ELayout.spaceXs),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            repoName,
            maxLines: 1,
            style: EText.caption.copyWith(
              color: EColors.textPrimary,
              fontWeight: FontWeight.w600,
              height: 1.15,
            ),
          ),
        ),
        Text(
          '${appRows.length} apps',
          maxLines: 1,
          style: EText.caption.copyWith(
            color: EColors.textMuted,
            fontSize: ELayout.typeSize(10),
            height: 1.1,
          ),
        ),
      ],
    );
  }
}
