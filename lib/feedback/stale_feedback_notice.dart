import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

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
  bool get _isProbablyOutdated => switch (loadError) {
    FeedbackServiceUnreachable() || FeedbackRefused() => false,
    _ => true,
  };

  String get _whatToDo => switch (loadError) {
    FeedbackServiceUnreachable() =>
      'The server answers on the home Wi-Fi or over Tailscale.',
    FeedbackRefused(:final message) => message,
    _ =>
      'This Workbench is probably older than the server. '
          '${onReopenSelected == null ? 'Quit and reopen it.' : 'Reopen it to get the installed one.'}',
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
        if (_isProbablyOutdated && onReopenSelected != null)
          FilledButton(
            style: FilledButton.styleFrom(textStyle: InboxText.rowTitle),
            onPressed: onReopenSelected,
            child: const Text('Reopen Workbench'),
          ),
      ],
    );
  }
}
