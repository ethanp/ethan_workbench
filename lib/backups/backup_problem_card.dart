import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../projects/project_app_icon_tile.dart';
import '../ui/failure_card.dart';
import 'backup_report.dart';

class const BackupProblemCard({
  super.key,
  required final BackupProblem problem,

  /// The app's icon, for a problem about one app.
  final Uint8List? iconPngBytes,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final double iconSize = ELayout.typeSize(26);
    return FailureCard(
      icon: problem.databaseName == null
          ? Icon(Icons.dns_rounded, size: iconSize, color: EColors.danger)
          : ProjectAppIconTile(iconPngBytes: iconPngBytes, size: iconSize),
      appName: problem.databaseName,
      whatFailed: problem.label,
      why: problem.detail,
    );
  }
}
