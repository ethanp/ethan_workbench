import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../factory/factory_pipeline.dart';
import '../factory/factory_style.dart';
import 'feedback_status.dart';

/// Where a piece of feedback stands, by the name and color of its Factory
/// stage. What only the user can move is filled in, and says why instead.
class const FeedbackStatusChip({
  super.key,
  required final FeedbackStatus status,

  /// Null once resolved.
  required final PipelineStage? stage,
}) extends StatelessWidget {
  String get label => status.needsUserLabel ?? stage?.title ?? 'Resolved';

  Color get color =>
      status.needsUser ? EColors.warning : stage?.color ?? EColors.textMuted;

  @override
  Widget build(BuildContext context) {
    final Color textColor = status.needsUser ? EColors.background : color;
    return Container(
      decoration: BoxDecoration(
        color: status.needsUser ? color : color.withValues(alpha: 0.13),
        borderRadius: ELayout.borderRadiusPill,
        border: Border.all(color: color.withValues(alpha: 0.38)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: ELayout.spaceXs,
        children: [
          if (stage == null)
            Icon(Icons.check_rounded, size: ELayout.typeSize(11), color: color),
          Text(
            label,
            maxLines: 1,
            style: EText.label.small.copyWith(
              color: textColor,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }
}
