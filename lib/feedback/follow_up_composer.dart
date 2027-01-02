import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'cut_off_button.dart';
import 'device_picture_clipboard.dart';
import '../session_bays/answer_wait.dart';
import 'feedback_status.dart';
import 'inbox_style.dart';
import 'received_feedback.dart';
import 'session_progress.dart';

/// Dialog that adds words and marked-up pictures to feedback already sent.
/// Closes itself once the service has them; says so when they have to wait on
/// this device instead.
class const FollowUpComposer({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackOutbox outbox,

  /// What the user already wrote elsewhere.
  final String initialText = '',

  /// Picture files the user chooses: from Photos on the phone, from a file
  /// dialog on the Mac. Empty when they cancel.
  final Future<List<Uint8List>> Function() pickPictures = _pickFromDevice,
  final PictureClipboard? clipboard = const DevicePictureClipboard(),
}) extends StatefulWidget {
  static Future<List<Uint8List>> _pickFromDevice() async {
    // Without full metadata iOS needs no permission to the photo library.
    final List<XFile> files = await ImagePicker().pickMultiImage(
      requestFullMetadata: false,
    );
    return Future.wait(files.map((file) => file.readAsBytes()));
  }

  @override
  State<FollowUpComposer> createState() => _FollowUpComposerState();
}

class _FollowUpComposerState() extends State<FollowUpComposer> {
  static const _dialogWidth = 520.0;

  late final _text = TextEditingController(text: widget.initialText);
  final List<AttachedPicture> _pictures = [];
  bool _isSending = false;
  bool _isWaitingForServer = false;
  String? _failure;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  String get _whatHappensNext => switch (widget.feedback.status) {
    FeedbackStatus.review =>
      'This answers what Claude asked, and a session goes on from it.',
    FeedbackStatus.resolved =>
      'This reopens it, and a Claude session goes on from here.',
    FeedbackStatus.shipping when widget.feedback.isWithFactory =>
      'The factory has this: it goes back to a Claude session, which reads it.',
    FeedbackStatus.working || FeedbackStatus.shipping
        when widget.feedback.canInterrupt =>
      _whatClaudeIsDoing,
    FeedbackStatus.shipping
        when widget.feedback.progress?.isInShippingCommand ?? false =>
      'Claude is shipping, which is not cut off. It reads this once that ends.',
    FeedbackStatus.working ||
    FeedbackStatus.shipping => 'Claude reads this at its next step.',
    FeedbackStatus.stopped =>
      'A Claude session goes on from this within a few minutes.',
    FeedbackStatus.waiting when widget.feedback.answerWait == AnswerWait.bay =>
      'Claude reads this when it goes on with your answer.',
    FeedbackStatus.waiting ||
    FeedbackStatus.blocked => 'Claude reads this when it starts on it.',
    FeedbackStatus.unknown => 'Claude reads this when it next works on it.',
  };

  String get _whatClaudeIsDoing {
    final FeedbackProgress? progress = widget.feedback.progress;
    if (progress == null) return 'Claude is working on it.';
    return 'Claude’s latest step, ${progress.updatedAt.relativeTimeAgo()}: '
        '${progress.step}';
  }

  bool get _canSend =>
      !_isSending && (_text.text.trim().isNotEmpty || _pictures.isNotEmpty);

  Future<void> _attachPictures() async {
    setState(() => _failure = null);
    String? failure;
    try {
      final List<Uint8List> files = await widget.pickPictures();
      final int room = OutgoingFeedback.maxPictures - _pictures.length;
      if (files.length > room) {
        failure = 'Only ${OutgoingFeedback.maxPictures} pictures fit.';
      }
      for (final file in files.take(room)) {
        final picture = AttachedPicture(
          screenshot: await FeedbackScreenshot.fromPicture(file),
        );
        if (!mounted) return;
        setState(() => _pictures.add(picture));
      }
    } catch (error) {
      failure = 'Could not open the picture: $error';
    }
    if (mounted && failure != null) setState(() => _failure = failure);
  }

  Future<void> _send({bool isInterrupting = false}) async {
    if (!_canSend) return;
    setState(() {
      _isSending = true;
      _failure = null;
    });
    FeedbackDelivery? delivery;
    String? failure;
    try {
      delivery = await widget.outbox.send(
        FeedbackFollowUp.now(
          followUpTo: widget.feedback.id,
          text: _text.text.trim(),
          isInterrupting: isInterrupting,
          pictures: [
            for (final picture in _pictures)
              await picture.markup.applyTo(picture.screenshot),
          ],
        ),
      );
    } on FeedbackRefused catch (refusal) {
      failure = refusal.message;
    } catch (error) {
      failure = 'Could not send: $error';
    }
    if (!mounted) return;
    if (delivery == FeedbackDelivery.delivered) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _isSending = false;
      _failure = failure;
      _isWaitingForServer = delivery == FeedbackDelivery.waitingForServer;
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    // Esc waits for a send to finish, as the close button does.
    canPop: !_isSending,
    child: _isWaitingForServer
        ? _waitingForServerNotice()
        : CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.enter, meta: true):
                  _send,
            },
            child: ClipboardPictureAttacher(
              clipboard: widget.clipboard,
              hasRoom: _pictures.length < OutgoingFeedback.maxPictures,
              isEnabled: !_isSending,
              onAttached: (picture) => setState(() => _pictures.add(picture)),
              onFailureChanged: (failure) => setState(() => _failure = failure),
              builder: (context, clipboardPictures) =>
                  _composer(clipboardPictures),
            ),
          ),
  );

  Widget _waitingForServerNotice() => AlertDialog(
    title: Text('Follow-up saved', style: EText.sectionTitle),
    content: Text(
      'The server did not answer. Workbench will send this the next time it '
      'opens with a connection.',
      style: InboxText.detail,
    ),
    actions: [
      TextButton(
        style: inboxButtonStyle(),
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('OK'),
      ),
    ],
  );

  Widget _composer(ClipboardPictures clipboardPictures) => Dialog(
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
                Expanded(child: Text('Follow up', style: EText.sectionTitle)),
                IconButton(
                  tooltip: 'Cancel',
                  visualDensity: VisualDensity.compact,
                  onPressed: _isSending
                      ? null
                      : () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close, size: ELayout.typeSize(18)),
                ),
              ],
            ),
            Text(
              _whatHappensNext,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: InboxText.meta,
            ),
            ELayout.vSpace.md,
            if (clipboardPictures.offer != null) ...[
              clipboardPictures.offer!,
              ELayout.vSpace.md,
            ],
            _textField(clipboardPictures),
            if (_pictures.isNotEmpty) ...[
              ELayout.vSpace.md,
              AttachedPictureTiles(
                pictures: _pictures,
                isEnabled: !_isSending,
                onPictureMarkedUp: (index, markup) => setState(
                  () => _pictures[index] = _pictures[index].markedUp(markup),
                ),
                onPictureRemoved: (index) =>
                    setState(() => _pictures.removeAt(index)),
              ),
            ],
            if (_failure != null) ...[
              ELayout.vSpace.sm,
              SelectableText(_failure!, style: InboxText.error),
            ],
            ELayout.vSpace.md,
            _actions(),
            if (widget.feedback.canInterrupt) ...[
              ELayout.vSpace.sm,
              Text(
                'Stop and send cuts off what is running, and Claude reads this '
                'at once. Otherwise it reads this at its next step.',
                style: InboxText.meta,
              ),
            ],
          ],
        ),
      ),
    ),
  );

  Widget _textField(ClipboardPictures clipboardPictures) {
    final TextStyle written = InboxText.rowTitle;
    return TextField(
      controller: _text,
      // A Mac click outside a field unfocuses it; adding a picture should leave
      // the user ready to type.
      onTapOutside: (_) {},
      style: written,
      decoration: EInput.filled(
        hintText: 'What else should Claude know or change?',
        hintStyle: written.muted,
        fillColor: EColors.backgroundLift,
      ),
      autofocus: true,
      minLines: 4,
      maxLines: 6,
      enabled: !_isSending,
      onChanged: (_) => setState(() {}),
      contextMenuBuilder: clipboardPictures.contextMenuBuilder,
    );
  }

  /// Where the screen is too narrow for one line, the sending buttons take the
  /// line below.
  Widget _actions() => OverflowBar(
    alignment: MainAxisAlignment.spaceBetween,
    overflowAlignment: OverflowBarAlignment.start,
    overflowSpacing: ELayout.spaceSm,
    children: [
      TextButton(
        style: inboxButtonStyle(),
        onPressed:
            _isSending || _pictures.length >= OutgoingFeedback.maxPictures
            ? null
            : _attachPictures,
        child: const Text('Add pictures'),
      ),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.feedback.canInterrupt) ...[
            CutOffButton(
              icon: Icons.bolt_rounded,

              label: 'Stop and send',
              onPressed: _canSend ? () => _send(isInterrupting: true) : null,
            ),
            ELayout.hSpace.sm,
          ],
          TextButton(
            style: inboxButtonStyle(isPrimary: true),
            onPressed: _canSend ? _send : null,
            child: Text(
              _isSending
                  ? 'Sending'
                  : widget.feedback.canInterrupt
                  ? 'Send after this step'
                  : 'Send',
            ),
          ),
        ],
      ),
    ],
  );
}
