/// How another tab opens the page of a piece of feedback over itself. The
/// Feedback screen, which holds what that page is drawn from, answers it for as
/// long as it is built.
class FeedbackPageOpener() {
  /// Set by the Feedback screen.
  void Function(String feedbackId)? onPageRequested;

  /// Does nothing while no Feedback screen is built.
  void openPage(String feedbackId) => onPageRequested?.call(feedbackId);
}
