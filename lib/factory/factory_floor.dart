import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../projects/project_app_icon_tile.dart';
import 'factory_pipeline.dart';
import 'factory_report.dart';
import 'factory_style.dart';

/// The pipeline as a floor plan: a station per stage with its changes and its
/// free capacity, the stations sessions hold bays in marked off from those the
/// factory works alone, and what waits for the user below.
class const FactoryFloor({
  super.key,
  required final FactoryPipeline pipeline,
  required final FactoryReport report,
  required final VoidCallback onDeploysSelected,
}) extends StatelessWidget {
  static const _gap = 12.0;
  static const _groupHeadingHeight = 40.0;
  static const _shortestStation = 220.0;
  static const _yourCardWidth = 260.0;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: _gap,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: _gap,
            children: [
              Expanded(flex: 10, child: _group(null, [PipelineStage.waiting])),
              Expanded(
                flex: 23,
                child: _group(
                  _groupHeading(
                    'Sessions',
                    '${pipeline.bayCount} of ${report.feedbackSessionLimit} '
                        'bays · a card here is a bay',
                    PipelineStage.working.color,
                  ),
                  [PipelineStage.working, PipelineStage.testing],
                ),
              ),
              Expanded(
                flex: 20,
                child: _group(
                  _groupHeading(
                    'Factory',
                    'lands, installs and resolves · no session',
                    PipelineStage.deploying.color,
                  ),
                  [PipelineStage.merging, PipelineStage.deploying],
                ),
              ),
            ],
          ),
        ),
        if (pipeline.yourCards.isNotEmpty) _yourShelf(),
      ],
    );
  }

  Widget _group(Widget? heading, List<PipelineStage> stages) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: _groupHeadingHeight, child: heading),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: _gap,
            children: [
              for (final stage in stages)
                Expanded(
                  // Working holds the most, so it gets the most room.
                  flex: stage == PipelineStage.working ? 13 : 10,
                  child: _station(stage),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// A title over a bracket that spans the stations it is about.
  Widget _groupHeading(String title, String caption, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          spacing: ELayout.spaceSm,
          children: [
            Text(title, style: FactoryText.sectionTitle),
            Expanded(
              child: Text(
                caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: FactoryText.note.copyWith(color: color),
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Container(
          height: 6,
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: color, width: 2),
              left: BorderSide(color: color, width: 2),
              right: BorderSide(color: color, width: 2),
            ),
          ),
        ),
      ],
    );
  }

  Widget _yourShelf() {
    return _box(
      border: needsUserColor.withValues(alpha: 0.6),
      minHeight: 0,
      child: Wrap(
        spacing: _gap,
        runSpacing: _gap,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('Waits for you', style: FactoryText.sectionTitle),
          for (final card in pipeline.yourCards)
            SizedBox(
              width: _yourCardWidth,
              child: _ChangeCard(card: card),
            ),
          Text('Nothing here holds a bay.', style: FactoryText.note),
        ],
      ),
    );
  }

  Widget _box({
    required Widget child,
    required Color border,
    double width = 1,
    double minHeight = _shortestStation,
  }) {
    return Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: EColors.surface.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(ELayout.radiusSm * 1.5),
        border: Border.all(color: border, width: width),
      ),
      child: child,
    );
  }

  Widget _station(PipelineStage stage) {
    final List<PipelineCard> cards = [...pipeline.cardsAt(stage)];
    if (stage == PipelineStage.merging) {
      cards.sort(
        (left, right) =>
            left.mergeTrain!.index.compareTo(right.mergeTrain!.index),
      );
    }
    final bool isStopping = pipeline.holdupAt(stage) != null;
    return _box(
      border: stage.color.withValues(alpha: isStopping ? 1 : 0.45),
      width: isStopping ? 2 : 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: ELayout.spaceXs,
        children: [
          _stationHeading(stage),
          for (final card in cards) _ChangeCard(card: card),
          ..._freeCapacity(stage, cards),
        ],
      ),
    );
  }

  Widget _stationHeading(PipelineStage stage) {
    final Widget heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(stage.title, style: FactoryText.sectionTitle),
        Text(
          pipeline.stageCaptions[stage]!,
          style: FactoryText.note.copyWith(color: stage.color),
        ),
      ],
    );
    if (stage != PipelineStage.working) return heading;
    return Tooltip(
      message:
          'A session holds a bay until it ships, asks you something or stops. '
          'New work starts while fewer than ${report.feedbackSessionLimit} '
          'are held; what you answer goes on at once. '
          'One session can hold several changes.',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: heading),
          const Icon(Icons.help_outline, size: 13, color: EColors.textMuted),
        ],
      ),
    );
  }

  List<Widget> _freeCapacity(PipelineStage stage, List<PipelineCard> cards) {
    final int freeBays = report.feedbackSessionLimit - pipeline.bayCount;
    final int freeSlots = report.testSlotCount - report.takenTestSlotCount;
    return switch (stage) {
      PipelineStage.working when freeBays > 0 => [
        _emptyBay(
          '${freeBays == 1 ? 'free bay' : '$freeBays free bays'}'
          '${report.holdReason == null && !report.isPaused ? ' · takes the next' : ''}',
        ),
      ],
      PipelineStage.testing when freeSlots > 0 => [
        _emptyBay(freeSlots == 1 ? 'free slot' : '$freeSlots free slots'),
      ],
      PipelineStage.deploying => [
        if (cards.isEmpty) _emptyBay('idle'),
        TextButton(
          style: TextButton.styleFrom(textStyle: FactoryText.control),
          onPressed: onDeploysSelected,
          child: const Text('Deploy queue ›'),
        ),
      ],
      _ => const [],
    };
  }

  Widget _emptyBay(String caption) {
    return Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: EColors.borderStrong),
      ),
      child: Text(
        caption,
        textAlign: TextAlign.center,
        style: FactoryText.note,
      ),
    );
  }
}

class const _ChangeCard({required final PipelineCard card})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final Color tone = card.needsUser ? needsUserColor : card.stage.color;
    return Container(
      decoration: BoxDecoration(
        color: tone.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
        border: Border(left: BorderSide(color: tone, width: 3)),
      ),
      padding: const EdgeInsets.fromLTRB(7, 5, 5, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 5,
            children: [
              Column(
                spacing: 2,
                children: [
                  ProjectAppIconTile(iconPngBytes: card.iconPngBytes, size: 14),
                  if (card.isJointWork)
                    const Icon(
                      Icons.link_rounded,
                      size: 14,
                      color: EColors.accentGlow,
                    ),
                ],
              ),
              Expanded(
                child: Text(
                  card.titles.join('\n'),
                  style: FactoryText.changeTitle,
                  maxLines: card.isJointWork ? 5 : 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          if (card.detail.isNotEmpty)
            Text(
              card.detail,
              style: FactoryText.note.copyWith(
                color: card.isSlow ? EColors.danger : null,
              ),
            ),
          if (card.claudeAction case final claudeAction?)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: ClaudeActionLine(
                action: claudeAction,
                style: FactoryText.note.copyWith(color: EColors.textSecondary),
              ),
            ),
          if (card.resolvedBy != null)
            Text(
              'resolved ~${FactoryPipeline.clock(card.resolvedBy!)}',
              style: FactoryText.note,
            ),
          if (card.wasDueBy != null)
            Text(
              'was ${FactoryPipeline.clock(card.wasDueBy!)}',
              style: FactoryText.note.copyWith(color: EColors.warning),
            ),
        ],
      ),
    );
  }
}

/// The step, cut short when it is long, with its duration always in view. Both
/// turn to the warning color once the session may be stuck on it.
class const ClaudeActionLine({
  super.key,
  required final ClaudeAction action,
  required final TextStyle style,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final TextStyle actionStyle = action.isLikelyStuck
        ? style.copyWith(color: EColors.warning)
        : style;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      spacing: ELayout.spaceSm,
      children: [
        Expanded(
          child: Text(
            action.step,
            style: actionStyle,
            // A station of the floor leaves the step few words to a line.
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Text(action.duration, style: actionStyle),
      ],
    );
  }
}
