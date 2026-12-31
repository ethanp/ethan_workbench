import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';

import 'feedback_status.dart';
import 'received_feedback.dart';

extension FeedbackStatusAppearance on FeedbackStatus {
  String get label => switch (this) {
    FeedbackStatus.working => 'In progress',
    FeedbackStatus.review => 'Your review',
    FeedbackStatus.shipping ||
    FeedbackStatus.waiting ||
    FeedbackStatus.blocked ||
    FeedbackStatus.stopped ||
    FeedbackStatus.resolved => name.capitalize,
  };

  EStatusTone get tone => switch (this) {
    FeedbackStatus.waiting => EStatusTone.pending,
    FeedbackStatus.working => EStatusTone.accent,
    FeedbackStatus.shipping => EStatusTone.shipping,
    FeedbackStatus.blocked ||
    FeedbackStatus.stopped ||
    FeedbackStatus.review => EStatusTone.warning,
    FeedbackStatus.resolved => EStatusTone.success,
  };
}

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
