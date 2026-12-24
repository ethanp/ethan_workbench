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
