import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'factory_change_cards.dart';
import 'factory_pipeline.dart';
import 'factory_report.dart';
import 'factory_step.dart';
import 'factory_style.dart';

/// Every step on one line, each change hanging under the one it is at, so that
/// a queue shows as a stack. Under it: the limits that fill the line, your own
/// sessions, and what waits for a session.
class const FactoryFloor({
  super.key,
  required final FactoryPipeline pipeline,
  required final FactoryReport report,

  /// A narrow screen: the line runs down it.
  required final bool isCompact,
  required final VoidCallback onDeploysSelected,

  /// Called with the item whose page a press asks for.
  required final ValueChanged<String> onFeedbackSelected,
}) extends StatelessWidget {
  static const _gap = 6.0;

  /// Below this, ten stations side by side leave no room for a title.
  static const _narrowestAcross = 880.0;

  /// A station with changes under it is this much wider than an empty one,
  /// which only needs room for its name.
  static const _occupiedFlex = 3;
  static const _emptyFlex = 2;

  @override
  Widget build(BuildContext context) {
    final List<PipelineCard> ownSessions = [
      for (final card in pipeline.cards)
        if (card.step == null && card.stage != PipelineStage.waiting) card,
    ];
    final List<PipelineCard> inLine = [
      ...pipeline.cardsAt(PipelineStage.waiting),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: ELayout.spaceMd,
      children: [
        LayoutBuilder(
          builder: (context, constraints) =>
              isCompact || constraints.maxWidth < _narrowestAcross
              ? _lineDown()
              : _lineAcross(),
        ),
        _limits(),
        if (ownSessions.isNotEmpty) _offLine('Your sessions', ownSessions),
        if (inLine.isNotEmpty) _offLine('In line', inLine),
      ],
    );
  }

  List<PipelineCard> _cardsAt(FactoryStep step) => [
    ...pipeline.cards.where((card) => card.step == step),
  ];

  /// A card of [build] that opens the page of its leading item, and of each
  /// other item from its title. With no feedback behind it, a deploy opens the
  /// queue and your own session nothing.
  Widget _open(
    PipelineCard card,
    Widget Function({
      Key? key,
      required PipelineCard card,
      required DateTime readAt,
      required VoidCallback? onActivated,
      required ValueChanged<String> onFeedbackSelected,
    })
    build,
  ) => build(
    card: card,
    readAt: pipeline.readAt,
    onActivated: _activationOf(card),
    onFeedbackSelected: onFeedbackSelected,
  );

  VoidCallback? _activationOf(PipelineCard card) {
    if (card.feedbackIds.isNotEmpty) {
      return () => onFeedbackSelected(card.feedbackIds.first);
    }
    return card.stage == PipelineStage.deploying ? onDeploysSelected : null;
  }

  int _flexOf(FactoryStep step) =>
      _cardsAt(step).isEmpty ? _emptyFlex : _occupiedFlex;

  Widget _lineAcross() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: ELayout.spaceSm,
      children: [
        Row(
          spacing: _gap,
          children: [
            for (final phase in ChangePhase.values)
              Expanded(
                flex: FactoryStep.values
                    .where((step) => step.phase == phase)
                    .fold(0, (total, step) => total + _flexOf(step)),
                child: _phaseHeading(phase),
              ),
          ],
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: _gap,
          children: [
            for (final step in FactoryStep.values)
              Expanded(flex: _flexOf(step), child: _station(step)),
          ],
        ),
      ],
    );
  }

  Widget _phaseHeading(ChangePhase phase) {
    return Column(
      spacing: 3,
      children: [
        Text(
          phase.title,
          style: FactoryText.sectionTitle.copyWith(color: phase.color),
        ),
        Container(height: 3, color: phase.color),
      ],
    );
  }

  Widget _station(FactoryStep step) {
    final List<PipelineCard> cards = _cardsAt(step);
    return Column(
      key: ValueKey(step),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: ELayout.spaceSm,
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            Container(height: 3, color: EColors.borderStrong),
            _stationDot(step, isOccupied: cards.isNotEmpty),
          ],
        ),
        Text(
          step.title,
          textAlign: TextAlign.center,
          style: cards.isEmpty ? FactoryText.note : FactoryText.changeTitle,
        ),
        for (final card in cards) _open(card, StationToken.new),
      ],
    );
  }

  Widget _stationDot(FactoryStep step, {required bool isOccupied}) {
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isOccupied ? step.phase.color : EColors.background,
        border: Border.all(color: step.phase.color, width: 2),
      ),
    );
  }

  Widget _lineDown() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final step in FactoryStep.values) _stop(step)],
    );
  }

  /// One station of the line that runs down.
  Widget _stop(FactoryStep step) {
    final List<PipelineCard> cards = _cardsAt(step);
    return IntrinsicHeight(
      key: ValueKey(step),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: ELayout.spaceSm,
        children: [
          SizedBox(
            width: 14,
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                Container(
                  width: 3,
                  color: step.phase.color.withValues(alpha: 0.5),
                ),
                _stationDot(step, isOccupied: cards.isNotEmpty),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    step.title,
                    style: cards.isEmpty
                        ? FactoryText.note
                        : FactoryText.control.copyWith(color: step.phase.color),
                  ),
                  for (final card in cards) _open(card, StationRow.new),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// `Train: 1 aboard, 1 waiting · 5m, usual 6m`.
  String get _trainCaption {
    final int aboard = pipeline.titlesOn(.running).length;
    final int waiting = pipeline.titlesOn(.next).length;
    final Duration? length = pipeline.runningTrainLength;
    final Duration? usual = pipeline.usualTrainLength;
    return [
      'Train: $aboard aboard, $waiting waiting',
      if (length != null)
        [
          FactoryPipeline.lengthCaption(length),
          if (usual != null) 'usual ${FactoryPipeline.lengthCaption(usual)}',
        ].join(', '),
    ].join(' · ');
  }

  Widget _limits() {
    final int waitingRuns = report.testRuns
        .where((testRun) => testRun.isWaiting)
        .length;
    final bool isTrainSlow = pipeline.cards.any(
      (card) => card.mergeTrain == MergeTrain.running && card.isSlow,
    );
    return ESurface(
      kind: ESurfaceKind.row,
      borderRadius: ELayout.borderRadius(ELayout.radiusXl),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Wrap(
        spacing: ELayout.spaceLg,
        runSpacing: ELayout.spaceXs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Tooltip(
            message:
                'A session holds a bay until it ships, asks you something or '
                'stops. New work starts while fewer than '
                '${report.feedbackSessionLimit} are in use; a running release '
                'train and a busy deploy queue each count as one. What you '
                'answer and urgent items go on at once. One session can hold '
                'several changes.',
            child: Text(
              'Bays ${pipeline.bayCount} of ${report.feedbackSessionLimit}',
              style: FactoryText.control,
            ),
          ),
          // The last bays are the held ones; one a session is in says nothing.
          for (final (index, hold) in pipeline.bayHolds.indexed)
            if (report.feedbackSessionLimit - index > pipeline.bayCount)
              Text(
                'Bay ${report.feedbackSessionLimit - index} ${hold.caption}',
                style: FactoryText.control.copyWith(color: EColors.textMuted),
              ),
          Text(
            [
              'Test slots ${report.takenTestSlotCount} of '
                  '${report.testSlotCount}',
              if (waitingRuns > 0) '$waitingRuns waiting',
            ].join(' · '),
            style: FactoryText.control.copyWith(color: ChangePhase.test.color),
          ),
          Text(
            _trainCaption,
            style: FactoryText.control.copyWith(
              color: isTrainSlow ? EColors.danger : ChangePhase.ship.color,
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(
              textStyle: FactoryText.control,
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: onDeploysSelected,
            child: Text(
              pipeline.deployCount == 0
                  ? 'Deploy queue ›'
                  : 'Deploy queue ${pipeline.deployCount} ›',
            ),
          ),
        ],
      ),
    );
  }

  Widget _offLine(String heading, List<PipelineCard> cards) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: ELayout.spaceSm,
      children: [
        Text(heading, style: FactoryText.sectionTitle),
        for (final card in cards) _open(card, OffLineRow.new),
      ],
    );
  }
}
