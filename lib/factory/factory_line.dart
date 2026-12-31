import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../projects/project_app_icon_tile.dart';
import 'factory_floor.dart';
import 'factory_pipeline.dart';
import 'factory_style.dart';

/// The pipeline as one line down a narrow screen: the stages in order, each
/// change under the stage it is at, and each stage that stops changes boxed.
class const FactoryLine({
  super.key,
  required final FactoryPipeline pipeline,
  required final int bayLimit,
  required final VoidCallback onDeploysSelected,
}) extends StatelessWidget {
  static const _nodeSize = 28.0;
  static const _lineWidth = 4.0;
  static const _gapAfterNode = 10.0;
  static const _boxPadding = 10.0;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final stage in PipelineStage.values) _stageStop(stage),
        if (pipeline.yourCards.isNotEmpty) _yourShelf(),
      ],
    );
  }

  Widget _stageStop(PipelineStage stage) {
    // Apps in turn, but deploys go in the order the queue takes them, which the
    // pipeline already gives, and the running train's changes come first.
    final List<PipelineCard> stageCards = [...pipeline.cardsAt(stage)];
    if (stage == PipelineStage.merging) {
      stageCards.sort(
        (left, right) =>
            left.mergeTrain!.index.compareTo(right.mergeTrain!.index),
      );
    }
    final List<_StageChange> changes = [
      for (final card in stageCards)
        for (final (index, title) in card.titles.indexed)
          _StageChange(
            title: title,
            iconPngBytes: card.iconPngBytes,
            // Changes travelling together share one deploy's words.
            card: index == 0 ? card : null,
            mergeTrain: card.mergeTrain,
          ),
    ];
    final PipelineHoldup? holdup = pipeline.holdupAt(stage);
    final Widget stop = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _node(stage, changes.length, isFilled: holdup != null),
        const SizedBox(width: _gapAfterNode),
        Expanded(
          child: holdup != null
              ? _holdupBox(stage, changes)
              : Padding(
                  padding: const EdgeInsets.only(bottom: ELayout.spaceMd),
                  child: _stageBody(stage, changes),
                ),
        ),
      ],
    );
    if (stage == PipelineStage.values.last) return stop;
    // A caption heading the next stage sits inside this stop, so that the line
    // down to that stage runs past it unbroken.
    return Stack(
      children: [
        Positioned(
          left: (_nodeSize - _lineWidth) / 2,
          top: _nodeSize,
          bottom: 0,
          width: _lineWidth,
          child: ColoredBox(color: stage.color.withValues(alpha: 0.5)),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            stop,
            ?switch (PipelineStage.values[stage.index + 1]) {
              PipelineStage.working => _groupCaption(
                'Sessions · ${pipeline.bayCount} of $bayLimit bays',
                PipelineStage.working.color,
              ),
              PipelineStage.merging => _groupCaption(
                'Factory · no session',
                PipelineStage.deploying.color,
              ),
              _ => null,
            },
          ],
        ),
      ],
    );
  }

  Widget _groupCaption(String caption, Color color) {
    return Padding(
      padding: const EdgeInsets.only(
        left: _nodeSize + _gapAfterNode,
        bottom: ELayout.spaceXs,
      ),
      child: Text(caption, style: FactoryText.lineBrief.copyWith(color: color)),
    );
  }

  Widget _yourShelf() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Waits for you',
          style: FactoryText.lineStage.copyWith(color: needsUserColor),
        ),
        for (final card in pipeline.yourCards)
          for (final (index, title) in card.titles.indexed)
            _changeRow(
              _StageChange(
                title: title,
                iconPngBytes: card.iconPngBytes,
                card: index == 0 ? card : null,
                mergeTrain: null,
              ),
            ),
      ],
    );
  }

  Widget _node(PipelineStage stage, int changeCount, {required bool isFilled}) {
    return Container(
      width: _nodeSize,
      height: _nodeSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isFilled ? stage.color : null,
        border: Border.all(color: stage.color, width: 2.5),
      ),
      child: Text(
        '$changeCount',
        style: FactoryText.control.copyWith(
          fontWeight: FontWeight.w700,
          color: isFilled ? EColors.surface : stage.color,
        ),
      ),
    );
  }

  Widget _holdupBox(PipelineStage stage, List<_StageChange> changes) {
    return Padding(
      padding: const EdgeInsets.only(bottom: ELayout.spaceMd),
      child: Container(
        decoration: BoxDecoration(
          color: stage.color.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(ELayout.radiusSm * 1.5),
          border: Border.all(color: stage.color.withValues(alpha: 0.7)),
        ),
        padding: const EdgeInsets.fromLTRB(
          _boxPadding,
          0,
          _boxPadding,
          _boxPadding,
        ),
        child: _stageBody(stage, changes),
      ),
    );
  }

  Widget _stageBody(PipelineStage stage, List<_StageChange> changes) {
    final PipelineHoldup? holdup = pipeline.holdupAt(stage);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: ELayout.spaceSm,
          children: [
            Text(stage.title, style: FactoryText.lineStage),
            if (holdup != null)
              Text(
                holdup.caption,
                style: FactoryText.lineBrief.copyWith(color: stage.color),
              ),
            if (stage == PipelineStage.deploying) _deploysLink(),
          ],
        ),
        for (final (index, change) in changes.indexed) ...[
          if (change.mergeTrain != null &&
              (index == 0 ||
                  changes[index - 1].mergeTrain != change.mergeTrain))
            _trainHeading(change.mergeTrain!, change.card!),
          _changeRow(change),
        ],
      ],
    );
  }

  /// The queue and past deploys, from the stage they are about.
  Widget _deploysLink() {
    return TextButton(
      style: TextButton.styleFrom(
        textStyle: FactoryText.control,
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: onDeploysSelected,
      child: const Text('Deploys ›'),
    );
  }

  /// Heads the changes of one train; the running one says how long it has been.
  Widget _trainHeading(MergeTrain train, PipelineCard card) {
    final Duration? length = pipeline.runningTrainLength;
    final Duration? usual = pipeline.usualTrainLength;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        [
          if (train == MergeTrain.running && length != null) ...[
            '${train.heading} · ${FactoryPipeline.lengthCaption(length)}',
            if (usual != null) 'usual ${FactoryPipeline.lengthCaption(usual)}',
          ] else
            train.heading,
        ].join(', '),
        style: FactoryText.lineBrief.copyWith(
          color: card.isSlow ? EColors.danger : null,
        ),
      ),
    );
  }

  Widget _changeRow(_StageChange change) {
    final PipelineCard? card = change.card;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          ProjectAppIconTile(iconPngBytes: change.iconPngBytes, size: 22),
          const SizedBox(width: ELayout.spaceSm),
          Expanded(child: _titleAndBrief(change.title, card)),
        ],
      ),
    );
  }

  Widget _titleAndBrief(String title, PipelineCard? card) {
    final Widget titleRow = Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      spacing: ELayout.spaceSm,
      children: [
        Expanded(
          child: Text(
            title,
            style: FactoryText.lineTitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (card != null && card.brief.isNotEmpty)
          Text(
            card.brief,
            textAlign: TextAlign.end,
            style: FactoryText.lineBrief.copyWith(
              color: card.needsUser
                  ? needsUserColor
                  : card.isSlow
                  ? EColors.danger
                  : null,
            ),
          ),
      ],
    );
    final ClaudeAction? claudeAction = card?.claudeAction;
    if (claudeAction == null) return titleRow;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        titleRow,
        ClaudeActionLine(action: claudeAction, style: FactoryText.lineBrief),
      ],
    );
  }
}

/// One row of a stage.
class const _StageChange({
  required final String title,
  required final Uint8List? iconPngBytes,

  /// Null on the later changes of a card, which say nothing of their own.
  required final PipelineCard? card,
  required final MergeTrain? mergeTrain,
});
