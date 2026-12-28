import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../projects/project_app_icon_tile.dart';
import '../ui/workbench_domain_appearance.dart';
import 'deploy_checklist.dart';
import 'deploy_job.dart';

/// A deploy waiting in the queue: place in line, app, target, a handle to drag
/// it to another place in line, and a button to remove it.
class const WaitingDeployRow({
  super.key,
  required final DeployJob job,

  /// 1-based place in line.
  required final int position,

  /// Index in the surrounding reorderable list; the handle drags this item.
  required final int reorderIndex,
  required final Uint8List? iconPngBytes,

  /// Typical run time; null with no past deploy to go by.
  required final Duration? typicalDuration,
  required final VoidCallback onRemove,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return ESurface(
      kind: ESurfaceKind.row,
      accent: job.platform.accent,
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      child: Row(
        children: [
          _placeInLine(),
          ELayout.hSpace.md,
          ProjectAppIconTile(iconPngBytes: iconPngBytes, size: 40),
          ELayout.hSpace.md,
          Expanded(child: _nameAndTarget()),
          _dragHandle(),
          _removeButton(),
        ],
      ),
    );
  }

  Widget _placeInLine() {
    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: EColors.surfaceInset,
        border: Border.all(color: EColors.border),
      ),
      child: Text(
        '$position',
        style: EText.mono.copyWith(
          color: EColors.textTertiary,
          fontSize: ELayout.typeSize(12),
        ),
      ),
    );
  }

  Widget _nameAndTarget() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(job.projectName, style: EText.projectName, maxLines: 1),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(job.platform.icon, color: job.platform.accent, size: 13),
            ELayout.hSpace.sm,
            Text(
              [
                job.platform.label,
                if (job.force) 'force',
                if (typicalDuration != null)
                  '~${DeployChecklist.formatElapsed(typicalDuration!)}',
              ].join(' · '),
              style: EText.caption,
            ),
          ],
        ),
      ],
    );
  }

  Widget _dragHandle() {
    return ReorderableDragStartListener(
      index: reorderIndex,
      child: const Padding(
        padding: EdgeInsets.all(8),
        child: Icon(
          Icons.drag_indicator_rounded,
          size: 20,
          color: EColors.textMuted,
        ),
      ),
    );
  }

  Widget _removeButton() {
    return IconButton(
      tooltip: 'Remove from queue',
      onPressed: onRemove,
      visualDensity: VisualDensity.compact,
      icon: const Icon(Icons.close_rounded, size: 18),
      color: EColors.textMuted,
    );
  }
}
