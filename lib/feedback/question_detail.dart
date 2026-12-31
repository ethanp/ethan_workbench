import 'dart:typed_data';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'design_first_steps.dart';
import 'feedback_conversation_panel.dart';
import 'feedback_reading.dart';
import 'inbox_style.dart';
import 'open_question.dart';
import 'picture_columns.dart';
import 'question_picture.dart';
import 'received_feedback.dart';
import 'stop_session_button.dart';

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
    final QuestionPrompt prompt = widget.question.prompts[promptIndex];
    QuestionPictureShown shown(QuestionPicture picture) {
      final int optionIndex = prompt.options.indexWhere(
        (option) => option.label == picture.option,
      );
      return QuestionPictureShown(
        // An option's picture goes by the option's name, which its button,
        // the same for every column, then need not repeat. Designs are
        // numbered, to be referred to by number in the answer.
        label: prompt.asksForDesign && optionIndex >= 0
            ? '${optionIndex + 1} · ${prompt.options[optionIndex].name}'
            : optionIndex >= 0
            ? prompt.options[optionIndex].name
            : picture.option ?? picture.label,
        option: picture.option,
        description: optionIndex >= 0
            ? prompt.options[optionIndex].description
            : '',
        png: widget.service.fetchQuestionPicture(widget.question, picture)
          ..ignore(),
      );
    }

    return [
      if (promptIndex == 0 && about != null)
        ...QuestionPictureShown.sentWith(about, widget.service),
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
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _heading(),
      for (final (index, prompt) in widget.question.prompts.indexed) ...[
        ELayout.vSpace.md,
        _card(index, prompt),
      ],
      if (_failure != null) ...[
        ELayout.vSpace.sm,
        SelectableText(_failure!, style: InboxText.error),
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
      if (widget.about?.reviews.any((review) => review.answeredAt != null) ??
          false) ...[
        ELayout.vSpace.lg,
        DesignFirstSteps(feedback: widget.about!, service: widget.service),
      ],
      if (widget.about != null) ...[
        ELayout.vSpace.sm,
        FeedbackConversationPanel(
          feedback: widget.about!,
          service: widget.service,
          isBesideQuestion: true,
        ),
      ],
    ],
  );

  Widget _heading() {
    final ReceivedFeedback? about = widget.about;
    final String asked = 'asked ${widget.question.askedAt.relativeTimeAgo()}';
    return InboxDetailHeading(
      appIcon: widget.appIcon,
      title: about?.app ?? widget.question.sessionTitle,
      subtitle: about == null ? asked : 'Feedback session · $asked',
      trailing: const InboxStatusChip(
        label: 'Your answer',
        color: EColors.warning,
        isFilled: true,
      ),
      actions: [
        if ((about?.canStop ?? false) || about?.stopRequestedAt != null)
          StopSessionButton(feedback: about!, service: widget.service),
      ],
    );
  }

  /// One card: what led up to the question, the question, then its answers as
  /// rows.
  Widget _card(int index, QuestionPrompt prompt) {
    final Set<String?> pictured = {
      for (final picture in _pictures[index]) picture.option,
    };
    return InboxPanel(
      child: InboxRows(
        rows: [
          _asked(index, prompt),
          for (final option in prompt.options)
            if (!pictured.contains(option.label))
              _option(index, prompt, option),
          _typedAnswer(index, prompt),
        ],
      ),
    );
  }

  Widget _asked(int index, QuestionPrompt prompt) {
    final String? requestToAllow = prompt.requestToAllow;
    final List<Widget> ledUp = [
      if (index == 0 && (widget.about?.message.isNotEmpty ?? false))
        _scrolled('You asked: ${widget.about!.message}'),
      if (index == 0 && widget.question.context.isNotEmpty)
        // Scrolled to its end, where the question was asked.
        _scrolled(widget.question.context, isFromEnd: true),
      if (requestToAllow == null && prompt.background.isNotEmpty)
        SelectableText(prompt.background, style: InboxText.meta),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ELayout.spaceMd,
        vertical: ELayout.spaceMd,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final words in ledUp) ...[words, ELayout.vSpace.sm],
          if (requestToAllow != null)
            ..._requestToAllow(prompt, requestToAllow)
          else
            SelectableText(prompt.askedSentence, style: InboxText.asked),
          if (_pictures[index].isNotEmpty) ...[
            ELayout.vSpace.md,
            _pictureColumns(index, prompt),
          ],
        ],
      ),
    );
  }

  Widget _scrolled(String words, {bool isFromEnd = false}) => ConstrainedBox(
    constraints: const BoxConstraints(maxHeight: _contextMaxHeight),
    child: SingleChildScrollView(
      reverse: isFromEnd,
      child: SelectableText(words, style: InboxText.meta),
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
        prompt.sessionLink != null)
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          style: inboxButtonStyle(isPrimary: true),
          onPressed: () => launchUrl(prompt.sessionLink!),
          child: const Text('Open session to allow'),
        ),
      )
    else
      Text(
        prompt.header == 'Plan'
            ? 'Approve it in its session on the Mac.'
            : 'Allow it in its session on the Mac.',
        style: InboxText.meta,
      ),
  ];

  Widget _pictureColumns(int index, QuestionPrompt prompt) {
    final List<QuestionPictureShown> pictures = _pictures[index];
    final ({double least, double most}) widths = prompt.asksForDesign
        ? _designColumnWidths
        : pictures.any((picture) => picture.option != null)
        ? _optionColumnWidths
        : _contextColumnWidths;
    return PictureColumns(
      widths: widths,
      children: [
        for (final (pictureIndex, picture) in pictures.indexed)
          _pictureColumn(index, prompt, pictureIndex, picture),
      ],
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

  Widget _option(int index, QuestionPrompt prompt, QuestionOption option) {
    final bool isChosen = _chosen[index].contains(option.label);
    return Material(
      color: isChosen ? EColors.accentSoft : Colors.transparent,
      child: InkWell(
        onTap: _isSending ? null : () => _choose(index, option.label),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ELayout.spaceMd,
            vertical: ELayout.spaceSm,
          ),
          child: Row(
            spacing: ELayout.spaceSm,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        text: option.name,
                        style: InboxText.rowTitle,
                        children: [
                          if (option.isRecommended)
                            TextSpan(
                              text: '  recommended',
                              style: InboxText.meta.copyWith(
                                color: EColors.accentGlow,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (option.description.isNotEmpty)
                      Text(option.description, style: InboxText.meta),
                  ],
                ),
              ),
              Icon(
                prompt.multiSelect
                    ? isChosen
                          ? Icons.check_box
                          : Icons.check_box_outline_blank
                    : Icons.chevron_right,
                size: ELayout.typeSize(18),
                color: isChosen ? EColors.accentGlow : EColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The last row of the card.
  Widget _typedAnswer(int index, QuestionPrompt prompt) {
    final Widget field = TextField(
      controller: _typed[index],
      enabled: !_isSending,
      style: InboxText.rowTitle,
      onChanged: (_) => setState(_chosen[index].clear),
      onSubmitted: (_) => _send(),
      decoration: InputDecoration(
        hintText: prompt.requestToAllow != null
            ? 'Turn it down and say what to do instead'
            : prompt.options.isEmpty
            ? 'Type your answer…'
            : prompt.asksForDesign
            ? 'Combine them, or say what to try instead'
            : prompt.asksToShip
            ? 'Say what to change first'
            : 'Something else…',
        hintStyle: InboxText.meta,
        isDense: true,
        filled: false,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: ELayout.spaceMd,
          vertical: ELayout.spaceMd,
        ),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
      ),
    );
    // The same row with and without Send, so the field keeps its focus.
    return Row(
      children: [
        Expanded(child: field),
        // Offered once there is something of one's own to send.
        if (_isOneChoice && _typed[index].text.trim().isNotEmpty) ...[
          TextButton(
            style: inboxButtonStyle(isPrimary: true),
            onPressed: _canSend ? _send : null,
            child: const Text('Send'),
          ),
          ELayout.hSpace.sm,
        ],
      ],
    );
  }
}
