import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'feedback_reading.dart';
import 'inbox_style.dart';
import 'received_feedback.dart';

/// What [EditMessageDialog] closes with, unless it was cancelled.
sealed class const MessageEditOutcome(
  /// The item as the service then had it.
  final ReceivedFeedback feedback,
);

class const MessageEdited(super.feedback) extends MessageEditOutcome;

/// A session started before it was saved, and the user wants what they wrote
/// to go to it as a follow-up.
class const MessageKeptAsFollowUp(super.feedback, {required final String text})
    extends MessageEditOutcome;

/// Dialog that changes what feedback says before a session starts on it. It
/// never loses what was typed: when it cannot be saved it stays open, and when
/// a session got there first it offers to send the words as a follow-up.
class const EditMessageDialog({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackService service,
}) extends StatefulWidget {
  @override
  State<EditMessageDialog> createState() => _EditMessageDialogState();
}

class _EditMessageDialogState() extends State<EditMessageDialog> {
  static const _dialogWidth = 520.0;

  late final _message = TextEditingController(text: widget.feedback.message);
  bool _isSaving = false;
  String? _failure;

  /// Set once it can no longer be edited, as it then stands.
  ReceivedFeedback? _started;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  bool get _canSave {
    final String written = _message.text.trim();
    return !_isSaving &&
        written.isNotEmpty &&
        written != widget.feedback.message.trim();
  }

  Future<void> _save() async {
    if (!_canSave || _started != null) return;
    setState(() {
      _isSaving = true;
      _failure = null;
    });
    ReceivedFeedback? edited;
    ReceivedFeedback? started;
    String? failure;
    try {
      edited = await widget.service.editMessage(
        widget.feedback.id,
        _message.text.trim(),
      );
    } on FeedbackServiceUnreachable {
      failure = 'The server did not answer. Nothing was changed yet.';
    } on FeedbackRefused catch (refusal) {
      failure = refusal.message;
      try {
        final ReceivedFeedback now = await widget.service.fetchOne(
          widget.feedback.id,
        );
        if (!now.canEdit) started = now;
      } catch (_) {
        // The refusal is shown, and saving again asks once more.
      }
    } catch (error) {
      failure = 'Could not save: $error';
    }
    if (!mounted) return;
    if (edited != null) {
      Navigator.of(context).pop(MessageEdited(edited));
      return;
    }
    setState(() {
      _isSaving = false;
      _started = started;
      _failure = started == null ? failure : null;
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_isSaving,
    child: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): _save,
      },
      child: Dialog(
        insetPadding: const EdgeInsets.all(ELayout.spaceLg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _dialogWidth),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(ELayout.spaceLg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Edit', style: EText.sectionTitle)),
                    IconButton(
                      tooltip: 'Cancel',
                      visualDensity: VisualDensity.compact,
                      onPressed: _isSaving
                          ? null
                          : () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close, size: ELayout.typeSize(18)),
                    ),
                  ],
                ),
                if (_started == null)
                  Text(
                    'Claude reads this when it starts. What it said before is '
                    'kept.',
                    style: InboxText.meta,
                  ),
                ELayout.vSpace.md,
                _messageField(),
                if (_failure case final failure?) ...[
                  ELayout.vSpace.sm,
                  SelectableText(failure, style: InboxText.error),
                ],
                if (_started != null) ...[
                  ELayout.vSpace.sm,
                  Text(
                    'A session got to this first, so it can no longer be '
                    'edited. Your words are still here: send them as a '
                    'follow-up instead.',
                    style: InboxText.detail.copyWith(color: EColors.warning),
                  ),
                ],
                ELayout.vSpace.md,
                Align(
                  alignment: Alignment.centerRight,
                  child: _saveOrSendButton(),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _messageField() => TextField(
    controller: _message,
    style: InboxText.rowTitle,
    decoration: EInput.filled(fillColor: EColors.backgroundLift),
    autofocus: true,
    minLines: 6,
    maxLines: 14,
    enabled: !_isSaving,
    onChanged: (_) => setState(() {}),
  );

  Widget _saveOrSendButton() {
    if (_started case final started?) {
      return TextButton(
        style: inboxButtonStyle(isPrimary: true),
        onPressed: _message.text.trim().isEmpty
            ? null
            : () => Navigator.of(
                context,
              ).pop(MessageKeptAsFollowUp(started, text: _message.text.trim())),
        child: const Text('Write as a follow-up'),
      );
    }
    return TextButton(
      style: inboxButtonStyle(isPrimary: true),
      onPressed: _canSave ? _save : null,
      child: Text(_isSaving ? 'Saving' : 'Save'),
    );
  }
}
