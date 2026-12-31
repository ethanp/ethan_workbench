import 'package:ethan_utils/ethan_utils.dart';

import 'received_feedback.dart';

extension ReceivedFeedbackAppearance on ReceivedFeedback {
  /// The one line that names this in a list: what was done once resolved, else
  /// what it is about, else the user's own words.
  String get headline {
    if (resolution.trimmedOrEmpty.isNotEmpty) {
      return changeSummary ?? resolution!;
    }
    if (summary != null) return summary!;
    if (message.isNotEmpty) return message;
    return markNotes.where((note) => note.isNotEmpty).firstOrNull ??
        'Screenshot only';
  }
}
