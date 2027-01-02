import 'dart:typed_data';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'feedback_reading.dart';
import 'feedback_review.dart';
import 'feedback_status.dart';
import 'inbox_style.dart';
import 'picture_columns.dart';
import 'question_picture.dart';
import 'received_feedback.dart';
import '../feedback_service/session_contract.dart';
import 'design_first_step.dart';

/// Where design-first feedback is, as its five steps, each opening what the user
/// saw at it. A work step shows what Claude handed over at full size; the step
/// after it shows the same small, with what the user answered.
class const DesignFirstSteps({
  super.key,
  required final ReceivedFeedback feedback,
  required final FeedbackService service,

  /// What is happening now, shown between the steps and what one of them shows.
  final Widget? status,

  /// The session's plan and tokens, shown last so that pressing a
  /// step shows what it opens beside the steps.
  final Widget? sessionSoFar,
}) extends StatefulWidget {
  @override
  State<DesignFirstSteps> createState() => _DesignFirstStepsState();
}

class _DesignFirstStepsState() extends State<DesignFirstSteps> {
  static const _fullPictureMaxHeight = 560.0;
  static const _comparedPictureMaxHeight = 280.0;

  /// Five designs stay in one row beside the list on a Mac.
  static ({double least, double most}) get _comparedWidths =>
      (least: ELayout.typeSize(108), most: 320);

  /// Null until a step is pressed.
  DesignFirstStep? _selected;

  /// The latest step with something to show, while the work goes on. A resolved
  /// item leads with its result, and a question with what it asks, so neither
  /// opens a step before one is pressed.
  DesignFirstStep? get _openAtFirst => switch (widget.feedback.status) {
    FeedbackStatus.resolved || FeedbackStatus.review => null,
    FeedbackStatus.waiting ||
    FeedbackStatus.blocked ||
    FeedbackStatus.working ||
    FeedbackStatus.shipping ||
    FeedbackStatus.stopped ||
    FeedbackStatus.unknown =>
      DesignFirstStep.values
          .where((step) => _shownAt(step).isNotEmpty)
          .lastOrNull,
  };

  /// Fetched once though the steps rebuild on every poll.
  final Map<String, Future<Uint8List>> _pictures = {};

  /// A review still awaited is shown where it is answered, not here.
  List<FeedbackReview> get _reviews => [
    for (final review in widget.feedback.reviews)
      if (review.answeredAt != null ||
          widget.feedback.status != FeedbackStatus.review)
        review,
  ];

  /// What [step] shows, newest first.
  List<FeedbackReview> _shownAt(DesignFirstStep step) => switch (step) {
    DesignFirstStep.design => _reviewsOf(FeedbackReviewKind.design),
    DesignFirstStep.pick => _reviewsOf(
      FeedbackReviewKind.design,
    ).whereL((review) => review.answeredAt != null),
    DesignFirstStep.build => [
      ?_shippedBuild,
      ..._reviewsOf(FeedbackReviewKind.build),
    ],
    DesignFirstStep.review => _reviewsOf(
      FeedbackReviewKind.build,
    ).whereL((review) => review.answeredAt != null),
    DesignFirstStep.ship => const [],
  };

  /// The build as it shipped, shown like one the user was asked about.
  FeedbackReview? get _shippedBuild {
    final ReceivedFeedback feedback = widget.feedback;
    final DateTime? shippedAt = feedback.shippedAt ?? feedback.resolvedAt;
    if (feedback.shippedScreens.isEmpty || shippedAt == null) return null;
    return FeedbackReview(
      id: 'shipped',
      kind: FeedbackReviewKind.build,
      askedAt: shippedAt,
      prose: '',
      designs: const [],
      pictures: feedback.shippedScreens,
    );
  }

  List<FeedbackReview> _reviewsOf(FeedbackReviewKind kind) => [
    for (final review in _reviews.reversed)
      if (review.kind == kind) review,
  ];

  @override
  Widget build(BuildContext context) {
    final DesignFirstStep? shown =
        _selected != null && _shownAt(_selected!).isNotEmpty
        ? _selected
        : _openAtFirst;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _stepBar(shown),
        if (widget.status != null) ...[ELayout.vSpace.sm, widget.status!],
        if (shown != null)
          for (final review in _shownAt(shown)) ...[
            ELayout.vSpace.md,
            ..._review(shown, review),
          ],
        if (widget.sessionSoFar != null) ...[
          ELayout.vSpace.md,
          widget.sessionSoFar!,
        ],
      ],
    );
  }

  Widget _stepBar(DesignFirstStep? shown) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: ELayout.spaceXs,
      children: [
        for (final step in DesignFirstStep.values)
          Expanded(child: _step(step, isShown: step == shown)),
      ],
    ),
  );

  Widget _step(DesignFirstStep step, {required bool isShown}) {
    final DesignFirstStep current = widget.feedback.designFirstStep!;
    return Semantics(
      selected: isShown,
      child: Material(
        color: isShown ? EColors.accentSoft : Colors.transparent,
        child: InkWell(
          onTap: _shownAt(step).isEmpty
              ? null
              : () => setState(() => _selected = step),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 3,
                color: step.index <= current.index
                    ? EColors.accentGlow
                    : EColors.border,
              ),
              Padding(
                padding: const EdgeInsets.all(ELayout.spaceXs),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      step.nameAsCapitalizedWords,
                      style: step == current
                          ? InboxText.rowTitle
                          : InboxText.meta,
                    ),
                    Text(_caption(step), style: InboxText.meta),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// What happened at [step], or whose turn it is.
  String _caption(DesignFirstStep step) {
    final ReceivedFeedback feedback = widget.feedback;
    final DesignFirstStep current = feedback.designFirstStep!;
    final bool isResolved = feedback.status == FeedbackStatus.resolved;
    if (step == current && !isResolved) {
      if (step.isUsers) return 'Yours';
      return switch (feedback.status) {
        FeedbackStatus.working || FeedbackStatus.shipping => 'Now',
        FeedbackStatus.stopped => 'Stopped',
        _ => 'Waiting',
      };
    }
    final FeedbackReview? latest = _shownAt(step).firstOrNull;
    if (latest != null) {
      final String happened = switch (step) {
        DesignFirstStep.design => '${latest.designs.length} drawn',
        DesignFirstStep.pick => latest.pickedDesign ?? 'Your notes',
        DesignFirstStep.build => 'Built',
        DesignFirstStep.review =>
          latest.answer == shipItAnswer ? 'Approved' : 'You answered',
        DesignFirstStep.ship => '',
      };
      final DateTime moment = step.isUsers
          ? latest.answeredAt!
          : latest.askedAt;
      return '$happened\n${moment.relativeTimeAgo()}';
    }
    if (step == DesignFirstStep.ship && isResolved) {
      return 'Resolved\n${feedback.resolvedAt!.relativeTimeAgo()}';
    }
    if (step == DesignFirstStep.review) {
      return current.index > step.index ? 'Not needed' : 'If needed';
    }
    return step == DesignFirstStep.pick && current == DesignFirstStep.design
        ? 'Yours next'
        : '–';
  }

  List<Widget> _review(DesignFirstStep step, FeedbackReview review) {
    final bool isDesign = review.kind == FeedbackReviewKind.design;
    final List<QuestionPictureShown> pictures = _picturesOf(review);
    return [
      Text(
        'What you were shown at ${step.nameAsCapitalizedWords}'
        '${_shownAt(step).length > 1 ? ' · ${review.askedAt.relativeTimeAgo()}' : ''}',
        style: InboxText.sectionLabel,
      ),
      if (review.prose.isNotEmpty)
        SelectableText(review.prose, style: InboxText.detail),
      ELayout.vSpace.sm,
      if (step.isUsers)
        PictureColumns(
          widths: _comparedWidths,
          children: [
            for (final index in pictures.indexed.map((entry) => entry.$1))
              _comparedPicture(review, pictures, index),
          ],
        )
      else
        for (final index in pictures.indexed.map((entry) => entry.$1)) ...[
          _fullPicture(pictures, index),
          ELayout.vSpace.lg,
        ],
      if (step.isUsers) ...[
        ELayout.vSpace.sm,
        _answer(
          isDesign ? review.pickedDesign ?? review.answer! : review.answer!,
        ),
      ],
    ];
  }

  /// The designs of a design review numbered as they were when asked; the
  /// screenshots of a build review, without the design shown beside them.
  List<QuestionPictureShown> _picturesOf(FeedbackReview review) {
    QuestionPictureShown shown(
      ReviewPicture picture,
      String label, {
      String description = '',
    }) => QuestionPictureShown(
      label: label,
      description: description,
      png: _pictures[picture.file] ??= widget.service.fetchKeptPicture(
        widget.feedback.id,
        picture.file,
      )..ignore(),
    );
    if (review.kind == FeedbackReviewKind.build) {
      return [
        for (final picture in widget.feedback.picturesShownAt(review))
          shown(picture, picture.label),
      ];
    }
    return [
      for (final (index, design) in review.designs.indexed)
        for (final picture in review.pictures)
          if (picture.design == design.name)
            shown(
              picture,
              '${index + 1} · ${design.name}',
              description: design.idea,
            ),
    ];
  }

  Widget _fullPicture(List<QuestionPictureShown> pictures, int index) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(pictures[index].label, style: InboxText.rowTitle),
      if (pictures[index].description.isNotEmpty)
        SelectableText(pictures[index].description, style: InboxText.detail),
      ELayout.vSpace.xs,
      _openable(
        pictures,
        index,
        maxHeight: _fullPictureMaxHeight,
        alignment: Alignment.topLeft,
      ),
    ],
  );

  Widget _comparedPicture(
    FeedbackReview review,
    List<QuestionPictureShown> pictures,
    int index,
  ) {
    final QuestionPictureShown picture = pictures[index];
    final bool isPicked =
        review.pickedDesign != null &&
        picture.label.endsWith(' · ${review.pickedDesign}');
    final TextStyle labelStyle = isPicked
        ? InboxText.rowTitle.copyWith(color: EColors.accentGlow)
        : InboxText.rowTitle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _openable(pictures, index, maxHeight: _comparedPictureMaxHeight),
        ELayout.vSpace.xs,
        Text(
          isPicked ? '✓ ${picture.label}' : picture.label,
          textAlign: TextAlign.center,
          style: labelStyle,
        ),
        Text(picture.description, style: InboxText.meta),
      ],
    );
  }

  Widget _openable(
    List<QuestionPictureShown> pictures,
    int index, {
    required double maxHeight,
    AlignmentGeometry alignment = Alignment.topCenter,
  }) => InkWell(
    onTap: () => showDialog<void>(
      context: context,
      builder: (_) =>
          QuestionPictureViewer(pictures: pictures, startingAt: index),
    ),
    child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: QuestionPictureImage(
        picture: pictures[index],
        alignment: alignment,
      ),
    ),
  );

  Widget _answer(String answer) => Align(
    alignment: Alignment.centerRight,
    child: Container(
      padding: const EdgeInsets.symmetric(
        horizontal: ELayout.spaceMd,
        vertical: ELayout.spaceSm,
      ),
      decoration: const BoxDecoration(
        color: EColors.accentSoft,
        borderRadius: BorderRadius.all(Radius.circular(8)),
      ),
      child: SelectableText.rich(
        TextSpan(
          text: 'You  ',
          style: InboxText.rowTitle,
          children: [TextSpan(text: answer, style: InboxText.detail)],
        ),
      ),
    ),
  );
}
