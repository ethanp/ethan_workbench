import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';

extension FeedbackStatusAppearance on FeedbackStatus {
  String get label => switch (this) {
    FeedbackStatus.working => 'In progress',
    FeedbackStatus.review => 'Your review',
    FeedbackStatus.waiting ||
    FeedbackStatus.blocked ||
    FeedbackStatus.stopped ||
    FeedbackStatus.resolved => name.capitalize,
  };

  EStatusTone get tone => switch (this) {
    FeedbackStatus.waiting => EStatusTone.pending,
    FeedbackStatus.working => EStatusTone.accent,
    FeedbackStatus.blocked ||
    FeedbackStatus.stopped ||
    FeedbackStatus.review => EStatusTone.warning,
    FeedbackStatus.resolved => EStatusTone.success,
  };
}

extension ReceivedFeedbackAppearance on ReceivedFeedback {
  String get messageOrScreenshotOnly =>
      message.isEmpty ? 'Screenshot only' : message;
}
