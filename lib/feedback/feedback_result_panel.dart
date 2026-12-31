import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'inbox_style.dart';
import 'received_feedback.dart';

/// What was done about resolved feedback.
class const FeedbackResultPanel({
  super.key,
  required final ReceivedFeedback feedback,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => InboxPanel(
    heading: 'Result',
    padding: const EdgeInsets.all(ELayout.spaceMd),
    child: SelectableText(
      feedback.resolution.trimmedOrEmpty.isEmpty
          ? 'Nothing was written about what was done.'
          : feedback.resolution!,
      style: InboxText.detail,
    ),
  );
}
