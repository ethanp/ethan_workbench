import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'feedback_reading.dart';
import 'feedback_status_appearance.dart';
import 'inbox_style.dart';
import 'joint_work.dart';
import 'received_feedback.dart';

/// The items of one joint work, side by side where there is room. The one
/// whose message and conversation the page goes on to show is [shownId].
class const JointItemCards({
  super.key,
  required final JointWork jointWork,
  required final String shownId,
  required final ValueChanged<String> onItemSelected,
}) extends StatelessWidget {
  static const _sideBySideWidth = 260.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final List<Widget> cards = jointWork.items.mapL(_card);
      if (constraints.maxWidth < _sideBySideWidth * cards.length) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: ELayout.spaceSm,
          children: cards,
        );
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: ELayout.spaceSm,
          children: [for (final card in cards) Expanded(child: card)],
        ),
      );
    },
  );

  Widget _card(ReceivedFeedback item) {
    final Color color = jointWork.colorOf(item.id)!;
    final bool isShown = item.id == shownId;
    final DateFormat clock = DateFormat.jm();
    final String cameIn = switch (item.joint) {
      null => 'its own session',
      final joint => 'joined ${clock.format(joint.at.toLocal())}',
    };
    return Material(
      color: isShown ? EColors.accentSoft : EColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: color.withValues(alpha: isShown ? 1 : 0.4)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => onItemSelected(item.id),
        child: Padding(
          padding: const EdgeInsets.all(ELayout.spaceMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.circle, size: ELayout.typeSize(10), color: color),
                  ELayout.hSpace.xs,
                  Expanded(
                    child: Text(
                      'Sent ${clock.format(item.sentAt.toLocal())} · $cameIn',
                      style: InboxText.meta,
                    ),
                  ),
                ],
              ),
              ELayout.vSpace.xs,
              Text(
                item.headline,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: InboxText.rowTitle,
              ),
              if (item.joint?.reason case final reason?)
                Text(reason, style: InboxText.meta),
            ],
          ),
        ),
      ),
    );
  }
}

/// What it means that the items are worked as one, and the button that splits
/// every joined item off again.
class const SplitJointWork({
  super.key,
  required final JointWork jointWork,
  required final FeedbackService service,
}) extends StatefulWidget {
  @override
  State<SplitJointWork> createState() => _SplitJointWorkState();
}

class _SplitJointWorkState() extends State<SplitJointWork> {
  bool _isSplitting = false;
  String? _failure;

  Future<void> _split() async {
    setState(() {
      _isSplitting = true;
      _failure = null;
    });
    try {
      for (final item in widget.jointWork.joined) {
        await widget.service.splitFeedback(item.id);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSplitting = false;
        _failure = error is FeedbackServiceUnreachable
            ? 'The server did not answer.'
            : '$error';
      });
    }
  }

  String get _whatJoinedItemsDo => widget.jointWork.joined.length == 1
      ? 'the item that joined goes back to Waiting and gets its own session'
      : 'the items that joined go back to Waiting and each gets its own session';

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: ELayout.spaceSm,
    children: [
      Text(
        'One session is building these as one change, and they ship together. '
        'If you split them, $_whatJoinedItemsDo.',
        style: InboxText.meta,
      ),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(textStyle: InboxText.rowTitle),
        onPressed: _isSplitting ? null : _split,
        icon: const Icon(Icons.call_split_rounded),
        label: Text(_isSplitting ? 'Splitting' : 'Split them'),
      ),
      if (_failure != null) Text(_failure!, style: InboxText.error),
    ],
  );
}
