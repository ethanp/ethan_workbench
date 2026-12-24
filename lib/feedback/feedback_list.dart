import 'dart:typed_data';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../projects/project_app_icon_tile.dart';
import 'feedback_status_appearance.dart';

/// One line per piece of feedback: its app, what it says, and how it stands.
class const FeedbackList({
  super.key,
  required final List<ReceivedFeedback> feedback,
  required final Map<String, Uint8List> iconsByApp,
  required final ValueChanged<ReceivedFeedback> onFeedbackSelected,

  /// The one shown beside the list, which is highlighted. Null where selecting
  /// opens a page; rows then line up with the rest of the page.
  final String? selectedId,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: feedback.mapL(_row),
  );

  Widget _row(ReceivedFeedback feedback) {
    return Material(
      color: feedback.id == selectedId
          ? EColors.accent.withValues(alpha: 0.22)
          : Colors.transparent,
      child: InkWell(
        onTap: () => onFeedbackSelected(feedback),
        child: Container(
          padding: EdgeInsets.symmetric(
            vertical: 7,
            horizontal: selectedId == null ? 0 : 6,
          ),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: EColors.border)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ProjectAppIconTile(
                iconPngBytes: iconsByApp[feedback.app],
                size: ELayout.typeSize(28),
              ),
              ELayout.hSpace.sm,
              Expanded(child: _appAndMessage(feedback)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _appAndMessage(ReceivedFeedback feedback) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  text: feedback.app,
                  style: EText.label.medium,
                  children: [
                    TextSpan(
                      text: '  ${feedback.sentAt.relativeTimeAgo()}',
                      style: EText.caption.muted,
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            ELayout.hSpace.sm,
            EStatusChip(
              label: feedback.status.label,
              tone: feedback.status.tone,
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          feedback.message.isEmpty ? 'Screenshot only' : feedback.message,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: EText.body.small.copyWith(height: 1.3),
        ),
      ],
    );
  }
}
