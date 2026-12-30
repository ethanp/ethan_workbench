import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/workbench_domain_appearance.dart';
import 'deploy_checklist.dart';
import 'deploy_job.dart';

/// The app and target of a deploy that has not begun.
class const QueuedDeployTitle({
  super.key,
  required final DeployJob job,

  /// Typical run time; null with no past deploy to go by.
  final Duration? typicalDuration,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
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
        if (job.waitingForBuild case final holder?)
          Text('Waiting for $holder', style: EText.caption),
      ],
    );
  }
}
