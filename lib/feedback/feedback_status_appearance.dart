import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';

extension FeedbackStatusAppearance on FeedbackStatus {
  String get label => switch (this) {
    FeedbackStatus.inProgress => 'In progress',
    FeedbackStatus.waiting || FeedbackStatus.resolved => name.capitalize,
  };

  EStatusTone get tone => switch (this) {
    FeedbackStatus.waiting => EStatusTone.pending,
    FeedbackStatus.inProgress => EStatusTone.accent,
    FeedbackStatus.resolved => EStatusTone.success,
  };
}

extension ReceivedFeedbackAppearance on ReceivedFeedback {
  /// Blocked is said over In progress: nothing is working on it.
  String get statusLabel => block == null ? status.label : 'Blocked';

  EStatusTone get statusTone =>
      block == null ? status.tone : EStatusTone.warning;

  String get messageOrScreenshotOnly =>
      message.isEmpty ? 'Screenshot only' : message;
}
