import 'dart:math';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'feedback_conversation_panel.dart';
import 'feedback_reading.dart';
import 'inbox_style.dart';
import 'open_question.dart';
import 'question_picture.dart';
import 'received_feedback.dart';

/// One session's question in full, with its pictures, answered in place. A
/// single choice is sent by choosing it; anything more waits for Answer. A plan
/// or permission prompt is shown word for word, and allowed only in its session.
class const QuestionDetail({
  super.key,
  required final OpenQuestion question,
  required final FeedbackService service,

  /// The feedback the session was opened for, whose screenshot is context.
  required final ReceivedFeedback? about,
  required final Uint8List? appIcon,

  /// Completes once the answer is with the server; throws when it was not taken.
  required final Future<void> Function(Map<String, String> answers) onAnswered,
}) extends StatefulWidget {
  @override
  State<QuestionDetail> createState() => _QuestionDetailState();
}

class _QuestionDetailState() extends State<QuestionDetail> {
  static const _contextMaxHeight = 160.0;
  static const _pictureMaxHeight = 440.0;

  /// The narrowest a choice between pictures is still worth comparing side by
  /// side, and the widest it needs to be.
  static const _optionColumnWidths = (least: 110.0, most: 260.0);

  /// Each design has its idea under it, so there are words to read, not only
  /// shapes to compare.
  static ({double least, double most}) get _designColumnWidths =>
      (least: ELayout.typeSize(165), most: 320);

  /// Pictures that are only context, such as before and after, are read rather
  /// than compared at a glance, so they stack sooner.
  static const _contextColumnWidths = (least: 300.0, most: 420.0);

  late final List<TextEditingController> _typed = [
    for (final _ in widget.question.prompts) TextEditingController(),
  ];
  late final List<Set<String>> _chosen = [
    for (final _ in widget.question.prompts) <String>{},
  ];
  late final List<List<QuestionPictureShown>> _pictures = [
    for (var index = 0; index < widget.question.prompts.length; index++)
      _picturesOf(index),
  ];
  bool _isSending = false;
  String? _failure;

  @override
  void dispose() {
    for (final controller in _typed) {
      controller.dispose();
    }
    super.dispose();
  }

  /// The user's own screenshot leads, then context, then one per option.
  List<QuestionPictureShown> _picturesOf(int promptIndex) {
    final ReceivedFeedback? about = widget.about;
    final Iterable<QuestionPicture> attached = widget.question.pictures.where(
      (picture) => picture.promptIndex == promptIndex,
    );
    QuestionPictureShown shown(QuestionPicture picture) => QuestionPictureShown(
      // An option's picture goes by the option's name, which its button,
      // the same for every column, then need not repeat.
      label: picture.option ?? picture.label,
      option: picture.option,
      description:
          widget.question.prompts[promptIndex].options
              .where((option) => option.label == picture.option)
              .firstOrNull
              ?.description ??
          '',
      png: widget.service.fetchQuestionPicture(widget.question, picture)
        ..ignore(),
    );
    return [
      if (promptIndex == 0 && about != null && about.hasScreenshot)
        QuestionPictureShown.ofFeedback(about, widget.service),
      ...attached.where((picture) => picture.option == null).map(shown),
      ...attached.where((picture) => picture.option != null).map(shown),
    ];
  }

  bool get _isOneChoice =>
      widget.question.prompts.length == 1 &&
      !widget.question.prompts.single.multiSelect &&
      widget.question.prompts.single.options.isNotEmpty;

  /// Typed text wins over the chosen options; empty while unanswered.
  String _answerTo(int index) {
    final String typed = _typed[index].text.trim();
    return typed.isNotEmpty ? typed : _chosen[index].join(', ');
  }

  bool get _canSend =>
      !_isSending &&
      List.generate(
        widget.question.prompts.length,
        _answerTo,
      ).every((answer) => answer.isNotEmpty);

  Future<void> _send() async {
    if (!_canSend) return;
    setState(() {
      _isSending = true;
      _failure = null;
    });
    try {
      await widget.onAnswered({
        for (final (index, prompt) in widget.question.prompts.indexed)
          prompt.question: _answerTo(index),
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSending = false;
        _failure = error is FeedbackServiceUnreachable
            ? 'The server did not answer.'
            : '$error';
      });
    }
  }

  void _choose(int index, String option) {
    if (_isSending) return;
    setState(() {
      final Set<String> chosen = _chosen[index];
      if (!widget.question.prompts[index].multiSelect) chosen.clear();
      if (!chosen.remove(option)) chosen.add(option);
      _typed[index].clear();
    });
    if (_isOneChoice) _send();
  }

  /// Number keys choose, unless one is being typed into the answer.
  KeyEventResult _chooseByNumber(FocusNode node, KeyEvent event) {
    final bool isTyping =
        FocusManager.instance.primaryFocus?.context?.widget is EditableText;
    if (!_isOneChoice || isTyping || event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    final int? number = int.tryParse(event.logicalKey.keyLabel);
    final List<QuestionOption> options = widget.question.prompts.single.options;
    if (number == null || number < 1 || number > options.length) {
      return KeyEventResult.ignored;
    }
    _choose(0, options[number - 1].label);
    return KeyEventResult.handled;
  }

  Future<void> _showPictureViewer(int promptIndex, int pictureIndex) async {
    final String? option = await showDialog<String>(
      context: context,
      builder: (_) => QuestionPictureViewer(
        pictures: _pictures[promptIndex],
        startingAt: pictureIndex,
      ),
    );
    if (option != null && mounted) _choose(promptIndex, option);
  }

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: true,
    onKeyEvent: _chooseByNumber,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(),
        if (widget.about?.message.isNotEmpty ?? false) ...[
          ELayout.vSpace.md,
          _quoted(
            'You asked',
            SelectableText(widget.about!.message, style: InboxText.detail),
          ),
        ],
        if (widget.question.context.isNotEmpty) ...[
          ELayout.vSpace.md,
          _quoted('Claude said', _replySoFar()),
        ],
        for (final (index, prompt) in widget.question.prompts.indexed) ...[
          ELayout.vSpace.lg,
          ..._prompt(index, prompt),
        ],
        if (_failure != null) ...[
          ELayout.vSpace.sm,
          SelectableText(_failure!, style: EText.error),
        ],
        if (!_isOneChoice) ...[
          ELayout.vSpace.md,
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              style: inboxButtonStyle(isPrimary: true),
              onPressed: _canSend ? _send : null,
              child: Text(_isSending ? 'Sending' : 'Answer'),
            ),
          ),
        ],
        if (widget.about != null) ...[
          ELayout.vSpace.lg,
          FeedbackConversationPanel(
            feedback: widget.about!,
            service: widget.service,
          ),
        ],
      ],
    ),
  );

  Widget _heading() {
    final ReceivedFeedback? about = widget.about;
    final String asked = 'asked ${widget.question.askedAt.relativeTimeAgo()}';
    return InboxDetailHeading(
      appIcon: widget.appIcon,
      title: about?.app ?? widget.question.sessionTitle,
      subtitle: about == null ? asked : 'Feedback session · $asked',
    );
  }

  Widget _quoted(String speaker, Widget words) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: ELayout.spaceMd,
      vertical: ELayout.spaceSm,
    ),
    decoration: const BoxDecoration(
      color: EColors.surface,
      borderRadius: BorderRadius.all(Radius.circular(8)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(speaker.toUpperCase(), style: InboxText.sectionLabel),
        words,
      ],
    ),
  );

  /// Scrolled to its end, where the question was asked.
  Widget _replySoFar() => ConstrainedBox(
    constraints: const BoxConstraints(maxHeight: _contextMaxHeight),
    child: SingleChildScrollView(
      reverse: true,
      child: SelectableText(widget.question.context, style: InboxText.detail),
    ),
  );

  /// Shown whole: what a cut or a scroll hides could be the part to refuse.
  List<Widget> _requestToAllow(QuestionPrompt prompt, String request) => [
    Text(
      prompt.header == 'Plan' ? 'Plan to approve' : 'Needs your permission',
      style: InboxText.asked,
    ),
    ELayout.vSpace.sm,
    Container(
      padding: const EdgeInsets.symmetric(
        horizontal: ELayout.spaceMd,
        vertical: ELayout.spaceSm,
      ),
      decoration: const BoxDecoration(
        color: EColors.surfaceInset,
        borderRadius: BorderRadius.all(Radius.circular(8)),
      ),
      child: SelectableText(
        request,
        style: prompt.header == 'Plan'
            ? InboxText.detail
            : EText.mono.copyWith(fontSize: ELayout.typeSize(12)),
      ),
    ),
    ELayout.vSpace.sm,
    if (Theme.of(context).platform == TargetPlatform.macOS &&
        prompt.sessionLink != null) ...[
      TextButton(
        style: inboxButtonStyle(isPrimary: true),
        onPressed: () => launchUrl(prompt.sessionLink!),
        child: const Text('Open session to allow'),
      ),
      ELayout.vSpace.xs,
    ] else ...[
      Text(
        prompt.header == 'Plan'
            ? 'Approve it in its session on the Mac.'
            : 'Allow it in its session on the Mac.',
        style: InboxText.meta,
      ),
      ELayout.vSpace.sm,
    ],
  ];

  List<Widget> _prompt(int index, QuestionPrompt prompt) {
    final String? requestToAllow = prompt.requestToAllow;
    final Set<String?> pictured = {
      for (final picture in _pictures[index]) picture.option,
    };
    return [
      if (requestToAllow != null)
        ..._requestToAllow(prompt, requestToAllow)
      else ...[
        Text(prompt.textWithoutPictures, style: InboxText.asked),
        ELayout.vSpace.sm,
      ],
      if (_pictures[index].isNotEmpty) ...[
        _pictureColumns(index, prompt),
        ELayout.vSpace.sm,
      ],
      for (final (number, option) in prompt.options.indexed)
        if (!pictured.contains(option.label)) ...[
          _option(index, prompt, option, number + 1),
          ELayout.vSpace.xs,
        ],
      _typedAnswer(index, prompt),
    ];
  }

  Widget _pictureColumns(int index, QuestionPrompt prompt) {
    final List<QuestionPictureShown> pictures = _pictures[index];
    final ({double least, double most}) widths = prompt.asksForDesign
        ? _designColumnWidths
        : pictures.any((picture) => picture.option != null)
        ? _optionColumnWidths
        : _contextColumnWidths;
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = ELayout.spaceSm;
        final int fitting = max(
          1,
          ((constraints.maxWidth + gap) / (widths.least + gap)).floor(),
        );
        final int perRow = min(fitting, pictures.length);
        final double width = min(
          widths.most,
          (constraints.maxWidth - gap * (perRow - 1)) / perRow,
        );
        return Wrap(
          spacing: gap,
          runSpacing: ELayout.spaceMd,
          children: [
            for (final (pictureIndex, picture) in pictures.indexed)
              SizedBox(
                width: width,
                child: _pictureColumn(index, prompt, pictureIndex, picture),
              ),
          ],
        );
      },
    );
  }

  Widget _pictureColumn(
    int index,
    QuestionPrompt prompt,
    int pictureIndex,
    QuestionPictureShown picture,
  ) {
    final String? option = picture.option;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          picture.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: InboxText.meta,
        ),
        ELayout.vSpace.xs,
        InkWell(
          onTap: () => _showPictureViewer(index, pictureIndex),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: _pictureMaxHeight),
            child: QuestionPictureImage(picture: picture),
          ),
        ),
        if (option != null) ...[
          ELayout.vSpace.xs,
          TextButton(
            onPressed: _isSending ? null : () => _choose(index, option),
            style: inboxButtonStyle(isPrimary: _chosen[index].contains(option)),
            child: Text(_chosen[index].contains(option) ? 'Chosen' : 'Choose'),
          ),
          if (prompt.asksForDesign) ...[
            ELayout.vSpace.xs,
            Text(picture.description, style: InboxText.detail),
          ],
        ],
      ],
    );
  }

  Widget _option(
    int index,
    QuestionPrompt prompt,
    QuestionOption option,
    int number,
  ) {
    return TextButton(
      onPressed: _isSending ? null : () => _choose(index, option.label),
      style: inboxButtonStyle(isPrimary: _chosen[index].contains(option.label)),
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: option.description.isEmpty ? 0 : ELayout.spaceXs,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_isOneChoice) ...[
              Text('$number', style: InboxText.meta),
              ELayout.hSpace.sm,
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(option.label, style: InboxText.rowTitle),
                  if (option.description.isNotEmpty)
                    Text(option.description, style: InboxText.meta),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _typedAnswer(int index, QuestionPrompt prompt) {
    const OutlineInputBorder border = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(8)),
      borderSide: BorderSide(color: EColors.border),
    );
    final Widget field = TextField(
      controller: _typed[index],
      enabled: !_isSending,
      style: InboxText.detail,
      onChanged: (_) => setState(_chosen[index].clear),
      onSubmitted: (_) => _send(),
      decoration: InputDecoration(
        hintText: prompt.requestToAllow != null
            ? 'Turn it down and say what to do instead'
            : prompt.options.isEmpty
            ? 'Your answer'
            : prompt.asksForDesign
            ? 'Combine them, or say what to try instead'
            : prompt.asksToShip
            ? 'Say what to change first'
            : 'Something else',
        hintStyle: InboxText.meta,
        isDense: true,
        fillColor: EColors.surfaceInset,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: ELayout.spaceMd,
          vertical: ELayout.spaceMd,
        ),
        border: border,
        enabledBorder: border,
        disabledBorder: border,
      ),
    );
    if (!_isOneChoice) return field;
    final bool hasTypedAnswer = _typed[index].text.trim().isNotEmpty;
    return Row(
      children: [
        Expanded(child: field),
        // Offered once there is something of one's own to send.
        if (hasTypedAnswer) ...[
          ELayout.hSpace.sm,
          TextButton(
            style: inboxButtonStyle(isPrimary: true),
            onPressed: _canSend ? _send : null,
            child: const Text('Send'),
          ),
        ],
      ],
    );
  }
}
