import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

/// Says that the feedback below it stopped updating, since when, and what to do
/// about it.
class const StaleFeedbackNotice({
  super.key,

  /// What the last load threw.
  required final Object loadError,
  required final DateTime lastUpdatedAt,
}) extends StatelessWidget {
  String get _title => switch (loadError) {
    FeedbackServiceUnreachable() => 'Server not answering',
    FeedbackRefused() => 'Server refused this Workbench',
    _ => "Can't read the server's answer",
  };

  String get _whatToDo => switch (loadError) {
    FeedbackServiceUnreachable() =>
      'The server answers on the home Wi-Fi or over Tailscale.',
    FeedbackRefused(:final message) => message,
    // The server is updated on its own, so an app left open falls behind it.
    _ =>
      'This Workbench is probably older than the server. '
          'Quit and reopen it.',
  };

  @override
  Widget build(BuildContext context) {
    return EErrorCard(
      title: _title,
      body: Text(
        'Nothing below has updated since ${lastUpdatedAt.clockTime()} '
        '(${lastUpdatedAt.relativeTimeAgo()}). $_whatToDo',
        style: EText.body.medium,
      ),
    );
  }
}
