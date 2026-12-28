import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'inbox_style.dart';
import 'received_feedback.dart';

/// A picture the user is about to send, with what they marked on it.
class const _AttachedPicture({
  required final FeedbackScreenshot screenshot,
  final FeedbackMarkup markup = const FeedbackMarkup(),
});

/// Dialog that adds words and marked-up pictures to feedback already sent.
/// Closes itself once the service has them; says so when they have to wait on
/// this device instead.
class const FollowUpComposer({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackOutbox outbox,

  /// Picture files the user chooses: from Photos on the phone, from a file
  /// dialog on the Mac. Empty when they cancel.
  final Future<List<Uint8List>> Function() pickPictures = _pickFromDevice,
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
  static const _dialogWidth = 460.0;

  static double get _tileHeight => ELayout.typeSize(96);

  final _text = TextEditingController();
  final List<_AttachedPicture> _pictures = [];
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
    FeedbackStatus.working => 'Claude is told while it works on it.',
    FeedbackStatus.stopped =>
      'A Claude session goes on from this within a few minutes.',
    FeedbackStatus.waiting ||
    FeedbackStatus.blocked => 'Claude reads this when it starts on it.',
  };

  bool get _canSend =>
      !_isSending && (_text.text.trim().isNotEmpty || _pictures.isNotEmpty);

  Future<void> _attachPictures() async {
    setState(() => _failure = null);
    String? failure;
    try {
      final List<Uint8List> files = await widget.pickPictures();
      final int room = FeedbackFollowUp.maxPictures - _pictures.length;
      if (files.length > room) {
        failure = 'Only ${FeedbackFollowUp.maxPictures} pictures fit.';
      }
      for (final file in files.take(room)) {
        final picture = _AttachedPicture(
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

  Future<void> _markUp(int index) async {
    final _AttachedPicture picture = _pictures[index];
    final FeedbackMarkup? markup = await showDialog<FeedbackMarkup>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Dialog.fullscreen(
        child: FeedbackMarkupEditor(
          screenshot: picture.screenshot,
          markup: picture.markup,
        ),
      ),
    );
    if (markup == null || !mounted) return;
    setState(
      () => _pictures[index] = _AttachedPicture(
        screenshot: picture.screenshot,
        markup: markup,
      ),
    );
  }

  Future<void> _send() async {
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
  Widget build(BuildContext context) => _isWaitingForServer
      ? _waitingForServerNotice()
      : CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.enter, meta: true): _send,
          },
          child: _composer(),
        );

  Widget _waitingForServerNotice() => AlertDialog(
    title: Text('Follow-up saved', style: EText.sectionTitle),
    content: Text(
      'The server did not answer. Workbench will send this the next time it '
      'opens with a connection.',
      style: EText.body.medium,
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('OK'),
      ),
    ],
  );

  Widget _composer() => Dialog(
    insetPadding: const EdgeInsets.all(ELayout.spaceLg),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _dialogWidth),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(ELayout.spaceLg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Follow up', style: EText.sectionTitle),
            Text(_whatHappensNext, style: InboxText.meta),
            ELayout.vSpace.md,
            _textField(),
            if (_pictures.isNotEmpty) ...[
              ELayout.vSpace.md,
              Wrap(
                spacing: ELayout.spaceSm,
                runSpacing: ELayout.spaceSm,
                children: [
                  for (var index = 0; index < _pictures.length; index++)
                    _pictureTile(index),
                ],
              ),
              ELayout.vSpace.xs,
              Text(
                'Select a picture to crop it or mark it up.',
                style: InboxText.meta,
              ),
            ],
            if (_failure != null) ...[
              ELayout.vSpace.sm,
              SelectableText(_failure!, style: EText.error),
            ],
            ELayout.vSpace.md,
            _actions(),
          ],
        ),
      ),
    ),
  );

  Widget _textField() {
    final TextStyle written = EText.body.small.copyWith(
      color: EColors.textPrimary,
    );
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
    );
  }

  Widget _pictureTile(int index) {
    final _AttachedPicture picture = _pictures[index];
    final Rect kept = picture.markup.keptRegion(picture.screenshot.pixelSize);
    return SizedBox(
      height: _tileHeight,
      child: AspectRatio(
        aspectRatio: kept.size.aspectRatio.clamp(0.45, 2.2),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Tooltip(
              message: 'Mark up picture ${index + 1}',
              child: GestureDetector(
                onTap: _isSending ? null : () => _markUp(index),
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    border: Border.all(color: EColors.borderStrong),
                    borderRadius: ELayout.borderRadiusSm,
                  ),
                  child: ClipRRect(
                    borderRadius: ELayout.borderRadiusSm,
                    child: ColoredBox(
                      color: EColors.backgroundLift,
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: kept.size.aspectRatio,
                          child: MarkedScreenshotView(
                            screenshot: picture.screenshot,
                            markup: picture.markup,
                            shownRegion: kept,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(top: 2, right: 2, child: _removeButton(index)),
          ],
        ),
      ),
    );
  }

  Widget _removeButton(int index) => Tooltip(
    message: 'Remove picture ${index + 1}',
    child: Material(
      color: EColors.surfaceRaised,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: _isSending
            ? null
            : () => setState(() => _pictures.removeAt(index)),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Icon(
            Icons.close,
            size: ELayout.typeSize(12),
            color: EColors.textPrimary,
          ),
        ),
      ),
    ),
  );

  Widget _actions() => Row(
    children: [
      TextButton(
        style: inboxButtonStyle(),
        onPressed:
            _isSending || _pictures.length >= FeedbackFollowUp.maxPictures
            ? null
            : _attachPictures,
        child: const Text('Add pictures'),
      ),
      const Spacer(),
      TextButton(
        style: inboxButtonStyle().copyWith(
          backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
        ),
        onPressed: _isSending ? null : () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      ELayout.hSpace.xs,
      TextButton(
        style: inboxButtonStyle(isPrimary: true),
        onPressed: _canSend ? _send : null,
        child: Text(_isSending ? 'Sending' : 'Send'),
      ),
    ],
  );
}
