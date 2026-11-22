import 'package:ethan_utils/ethan_utils.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../deploy/deploy_job.dart';
import '../../deploy/deploy_platform.dart';
import '../../projects/workbench_project.dart';
import '../workbench_domain_appearance.dart';
import 'e_action_cluster.dart';

/// Compact platform identity for status headers and job summaries.
class const DeployPlatformBadge({
  super.key,
  required final DeployPlatform platform,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return EStatusChip(
      label: platform.label,
      tone: platform.badgeTone,
    );
  }
}
