import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'received_feedback.dart';

/// Items worked on as one: [lead], whose session does the work, and those
/// [joined] to it.
class const JointWork({
  required final ReceivedFeedback lead,
  required final List<ReceivedFeedback> joined,
}) {
  static const _joinedColors = [
    EColors.pending,
    EColors.warning,
    EColors.success,
  ];

  List<ReceivedFeedback> get items => [lead, ...joined];

  /// The color that marks what is [feedbackId]'s, null for an item not in it.
  Color? colorOf(String feedbackId) {
    if (feedbackId == lead.id) return EColors.accentGlow;
    final int index = joined.indexWhere((item) => item.id == feedbackId);
    return index < 0 ? null : _joinedColors[index % _joinedColors.length];
  }
}
