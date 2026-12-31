import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../factory/factory_pipeline.dart';
import '../factory/factory_style.dart';
import 'feedback_status.dart';
import 'inbox_style.dart';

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
  Widget build(BuildContext context) => InboxStatusChip(
    label: label,
    color: color,
    isFilled: status.needsUser,
    icon: stage == null ? Icons.check_rounded : null,
  );
}
