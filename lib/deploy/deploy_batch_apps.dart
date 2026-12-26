import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../projects/project_app_icon_tile.dart';
import 'deploy_batch.dart';

/// The apps of a batch on one line, by icon. An app without an icon shows its
/// name. Apps that do not fit are counted at the end, as in `+3`.
class const DeployBatchApps({
  super.key,
  required final DeployBatch batch,
  required final Map<String, Uint8List> iconsByProjectId,
}) extends StatelessWidget {
  static double get _iconSize => ELayout.typeSize(20);
  static const _gap = 5.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final List<String> appNames = batch.appNames;
        final int shownCount = _countThatFits(context, constraints.maxWidth);
        final List<String> leftOut = appNames.sublist(shownCount);
        // Only a single name wider than the line is ever scaled down.
        return FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            spacing: _gap,
            children: [
              for (final appName in appNames.take(shownCount)) _app(appName),
              if (leftOut.isNotEmpty)
                Tooltip(
                  message: leftOut.join(', '),
                  child: Text(
                    '+${leftOut.length}',
                    style: EText.label.medium.tertiary,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _app(String appName) {
    final Uint8List? iconPngBytes = batch.iconOf(appName, iconsByProjectId);
    if (iconPngBytes == null) return Text(appName, style: EText.label.medium);
    return Tooltip(
      message: appName,
      child: ProjectAppIconTile(iconPngBytes: iconPngBytes, size: _iconSize),
    );
  }

  /// At least one, so a row always says what was deployed.
  int _countThatFits(BuildContext context, double lineWidth) {
    final List<String> appNames = batch.appNames;
    final double leftOutCountWidth =
        _gap +
        '+${appNames.length}'.laidOutWidthIn(context, EText.label.medium);
    var width = 0.0;
    for (final (index, appName) in appNames.indexed) {
      if (index > 0) width += _gap;
      width += batch.iconOf(appName, iconsByProjectId) == null
          ? appName.laidOutWidthIn(context, EText.label.medium)
          : _iconSize;
      final bool isLast = index == appNames.length - 1;
      if (index > 0 && width + (isLast ? 0 : leftOutCountWidth) > lineWidth) {
        return index;
      }
    }
    return appNames.length;
  }
}
