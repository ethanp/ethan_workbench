import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'feedback_reading.dart';
import 'feedback_status_appearance.dart';
import 'inbox_style.dart';
import 'received_feedback.dart';

/// Records that [feedback] waits for one more item to be resolved, which the
/// user picks and says why.
class const BlockFeedbackButton({
  super.key,
  required final ReceivedFeedback feedback,
  required final List<ReceivedFeedback> candidates,
  required final FeedbackService service,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => TextButton.icon(
    style: inboxButtonStyle(),
    onPressed: () => showDialog<void>(
      context: context,
      builder: (_) => _BlockFeedbackDialog(
        feedback: feedback,
        candidates: candidates,
        service: service,
      ),
    ),
    icon: Icon(Icons.link_rounded, size: ELayout.typeSize(16)),
    label: const Text('Block on another'),
  );
}

/// Has a blocked item stop waiting: for [blockerId] alone, as an icon beside
/// it, or for everything, as a button saying [label].
class const UnblockFeedbackButton({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackService service,
  final String? blockerId,
  final String label = 'Unblock',
}) extends StatefulWidget {
  @override
  State<UnblockFeedbackButton> createState() => _UnblockFeedbackButtonState();
}

class _UnblockFeedbackButtonState() extends State<UnblockFeedbackButton> {
  /// Until a poll shows it unblocked.
  bool _isRequested = false;
  String? _failure;

  Future<void> _unblock() async {
    setState(() {
      _isRequested = true;
      _failure = null;
    });
    try {
      await widget.service.unblockFeedback(
        widget.feedback.id,
        onId: widget.blockerId,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isRequested = false;
        _failure = error is FeedbackServiceUnreachable
            ? 'The server did not answer.'
            : '$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    mainAxisSize: MainAxisSize.min,
    children: [
      if (widget.blockerId == null)
        TextButton.icon(
          style: inboxButtonStyle(),
          onPressed: _isRequested ? null : _unblock,
          icon: Icon(Icons.link_off_rounded, size: ELayout.typeSize(16)),
          label: Text(_isRequested ? 'Unblocking' : widget.label),
        )
      else
        IconButton(
          tooltip: 'Stop waiting for this one',
          style: const ButtonStyle(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(),
          color: EColors.textMuted,
          onPressed: _isRequested ? null : _unblock,
          icon: Icon(Icons.link_off_rounded, size: ELayout.typeSize(16)),
        ),
      if (_failure != null) Text(_failure!, style: InboxText.error),
    ],
  );
}

class const _BlockFeedbackDialog({
  required final ReceivedFeedback feedback,
  required final List<ReceivedFeedback> candidates,
  required final FeedbackService service,
}) extends StatefulWidget {
  @override
  State<_BlockFeedbackDialog> createState() => _BlockFeedbackDialogState();
}

class _BlockFeedbackDialogState() extends State<_BlockFeedbackDialog> {
  static const _width = 440.0;
  static const _listHeight = 260.0;

  final _reason = TextEditingController();
  String? _blockerId;
  bool _isBlocking = false;
  String? _failure;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _block(String blockerId) async {
    setState(() {
      _isBlocking = true;
      _failure = null;
    });
    try {
      await widget.service.blockFeedback(
        widget.feedback.id,
        onId: blockerId,
        reason: _reason.text.trim(),
      );
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isBlocking = false;
        _failure = error is FeedbackServiceUnreachable
            ? 'The server did not answer.'
            : '$error';
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Blocked until which is resolved?', style: InboxText.rowTitle),
    content: SizedBox(
      width: _width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: _listHeight),
            child: ListView(
              shrinkWrap: true,
              children: [for (final other in widget.candidates) _choice(other)],
            ),
          ),
          ELayout.vSpace.md,
          TextField(
            controller: _reason,
            maxLength: 200,
            style: InboxText.detail,
            decoration: const InputDecoration(
              hintText: 'Why it has to wait',
              counterText: '',
            ),
          ),
          if (_failure != null) Text(_failure!, style: InboxText.error),
        ],
      ),
    ),
    actions: [
      TextButton(
        style: inboxButtonStyle(),
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      ValueListenableBuilder(
        valueListenable: _reason,
        builder: (_, reason, _) => TextButton(
          style: inboxButtonStyle(isPrimary: true),
          onPressed:
              _isBlocking || _blockerId == null || reason.text.trim().isEmpty
              ? null
              : () => _block(_blockerId!),
          child: Text(_isBlocking ? 'Blocking' : 'Block'),
        ),
      ),
    ],
  );

  Widget _choice(ReceivedFeedback other) => ListTile(
    dense: true,
    visualDensity: VisualDensity.compact,
    selected: other.id == _blockerId,
    selectedTileColor: EColors.accentSoft,
    title: Text(
      other.headline,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: InboxText.detail,
    ),
    subtitle: Text(other.app, style: InboxText.meta),
    onTap: () => setState(() => _blockerId = other.id),
  );
}
