import 'dart:math' as math;

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'workbench_row_cell.dart';

/// The line above the list's panel: when what it lists was last checked; a
/// click checks now.
class const WorkbenchListStatusLine({
  required final List<String> captionsLongestFirst,
  required final String tooltip,

  /// Null while a check is running.
  required final VoidCallback? onActivated,

  /// Takes the refresh icon's place during a slow check.
  final Widget? progressRing,
}) extends StatelessWidget {
  static double get _iconSize => ELayout.typeSize(12);
  static double get _iconGap => ELayout.typeSize(5);

  static TextStyle get _captionStyle =>
      EText.label.small.copyWith(color: EColors.textMuted, height: 1.15);

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onActivated,
        borderRadius: BorderRadius.circular(ELayout.typeSize(6)),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: WorkbenchRowCell.contentInset,
            vertical: ELayout.typeSize(4),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(
                  dimension: _iconSize,
                  child:
                      progressRing ??
                      Icon(
                        Icons.refresh_rounded,
                        size: _iconSize,
                        color: EColors.textMuted,
                      ),
                ),
                SizedBox(width: _iconGap),
                Flexible(
                  child: Text(
                    _longestCaptionThatFits(
                      room: constraints.maxWidth - _iconSize - _iconGap,
                      textScaler: MediaQuery.textScalerOf(context),
                    ),
                    style: _captionStyle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// None when even the shortest would truncate.
  String _longestCaptionThatFits({
    required double room,
    required TextScaler textScaler,
  }) => captionsLongestFirst.firstWhere(
    (caption) =>
        caption.laidOutWidth(_captionStyle, textScaler: textScaler) <=
        math.max(0, room),
    orElse: () => '',
  );
}
