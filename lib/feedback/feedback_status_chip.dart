import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../session_bays/answer_wait.dart';
import '../factory/factory_pipeline.dart';
import '../factory/factory_style.dart';
import 'feedback_status.dart';
import 'inbox_style.dart';

/// Where a piece of feedback stands, by the name and color of its Factory
/// stage. What only the user can move, or a ship the factory keeps failing at,
/// is filled in and says why instead.
class const FeedbackStatusChip({
  super.key,
  required final FeedbackStatus status,

  /// Null once resolved, or when [status] is unknown.
  required final PipelineStage? stage,
  final bool isFactoryStuck = false,
  final AnswerWait? answerWait,
}) extends StatelessWidget {
  String get label => isFactoryStuck
      ? 'Factory stuck'
      : status.needsUserLabel ??
            answerWait?.chipLabel ??
            stage?.title ??
            (status == FeedbackStatus.unknown ? 'Unknown status' : 'Resolved');

  Color get color {
    if (isFactoryStuck) return EColors.danger;
    return _needsUser ? EColors.warning : stage?.color ?? EColors.textMuted;
  }

  bool get _needsUser => status.needsUser || answerWait == AnswerWait.user;

  bool get _isFilled => isFactoryStuck || _needsUser;

  @override
  Widget build(BuildContext context) => InboxStatusChip(
    label: label,
    color: color,
    isFilled: _isFilled,
    icon: status == FeedbackStatus.unknown
        ? Icons.help_outline_rounded
        : stage == null
        ? Icons.check_rounded
        : null,
  );
}
