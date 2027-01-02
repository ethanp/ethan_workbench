import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../phone/mac_presence.dart';
import '../projects/project_app_icon_tile.dart';
import '../ui/workbench_domain_appearance.dart';
import 'deploy_job.dart';
import 'queued_deploy_title.dart';

/// A deploy that a Claude session asked for and that waits for others to
/// finish what they are changing in the app: whom for, who asked, and a way to
/// start it without them.
class const HeldDeployRow({
  super.key,
  required final DeployJob job,
  required final Uint8List? iconPngBytes,
  required final VoidCallback onStartAnyway,
  required final VoidCallback onRemove,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return ESurface(
      kind: ESurfaceKind.row,
      accent: job.platform.accent,
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ProjectAppIconTile(iconPngBytes: iconPngBytes, size: 40),
              ELayout.hSpace.md,
              Expanded(child: QueuedDeployTitle(job: job)),
              NeedsMac(
                child: IconButton(
                  tooltip: 'Remove from queue',
                  onPressed: onRemove,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close_rounded, size: 18),
                  color: EColors.textMuted,
                ),
              ),
            ],
          ),
          ELayout.vSpace.xs,
          if (job.hold case final hold?)
            Text(
              hold.caption,
              style: EText.caption.copyWith(color: EColors.warning),
            ),
          Text('Asked for by ${job.requestedBy}', style: EText.caption),
          Align(
            alignment: Alignment.centerRight,
            child: NeedsMac(
              child: TextButton(
                onPressed: onStartAnyway,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Deploy anyway'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
