import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../version_skew/version_skew_watch.dart';
import 'inbox_style.dart';

/// Says that the feedback below it stopped updating, since when, and what to do
/// about it.
class const StaleFeedbackNotice({
  super.key,

  /// What the last load threw.
  required final Object loadError,
  required final DateTime lastUpdatedAt,

  /// Quits and opens Workbench again. Null where the app cannot do that itself.
  required final VoidCallback? onReopenSelected,
}) extends StatelessWidget {
  String get _title => switch (loadError) {
    FeedbackServiceUnreachable() => 'Server not answering',
    FeedbackRefused() => 'Server refused this Workbench',
    _ => "Can't read the server's answer",
  };

  /// The server is updated on its own, so an app left open falls behind it.
  /// Only known versions say so: any other unreadable answer is a plain error.
  bool get _isOutdated => switch (loadError) {
    UnreadableAnswer(:final skew?) => skew.newer == WorkbenchProgram.homeServer,
    _ => false,
  };

  String get _whatToDo => switch (loadError) {
    FeedbackServiceUnreachable() =>
      'The server answers on the home Wi-Fi or over Tailscale.',
    FeedbackRefused(:final message) => message,
    _ when _isOutdated && onReopenSelected != null =>
      'This Workbench is older than the server. '
          'Reopen it to get the installed one.',
    final error => '$error',
  };

  @override
  Widget build(BuildContext context) {
    return EErrorCard(
      title: _title,
      body: Text(
        'Nothing below has updated since ${lastUpdatedAt.clockTime()} '
        '(${lastUpdatedAt.relativeTimeAgo()}). $_whatToDo',
        style: InboxText.detail,
      ),
      actions: [
        if (_isOutdated && onReopenSelected != null)
          FilledButton(
            style: FilledButton.styleFrom(textStyle: InboxText.rowTitle),
            onPressed: onReopenSelected,
            child: const Text('Reopen Workbench'),
          ),
      ],
    );
  }
}
