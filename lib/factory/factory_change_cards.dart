import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../phone/mac_presence.dart';
import '../projects/project_app_icon_tile.dart';
import 'factory_pipeline.dart';
import 'factory_style.dart';

/// The shapes a [PipelineCard] takes on the floor. Each opens something when
/// pressed: its leading item's page, and from another title that item's.
abstract class const _FloorCard({
  super.key,
  required final PipelineCard card,
  required final DateTime readAt,
  required final VoidCallback? onActivated,
  required final ValueChanged<String> onFeedbackSelected,
}) extends StatelessWidget {
  String get appAndAge => [
    card.app,
    if (card.sentAt case final sentAt?)
      FactoryPipeline.lengthCaption(readAt.difference(sentAt)),
  ].join(' · ');

  Color get tone => card.needsUser
      ? needsUserColor
      : card.step?.phase.color ?? card.stage.color;

  Color? get warningTone => card.isSlow ? EColors.warning : null;

  Color get detailColor => card.isSlow ? EColors.warning : tone;

  /// The titles past the first, each opening its own item.
  Iterable<Widget> joinedTitles() => [
    for (final (index, title) in card.titles.indexed.skip(1))
      InkWell(
        onTap: index < card.feedbackIds.length
            ? () => onFeedbackSelected(card.feedbackIds[index])
            : null,
        child: Text(
          '+ $title',
          style: FactoryText.note.copyWith(color: EColors.textSecondary),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ),
  ];

  /// When it should be resolved, and the first time given once that slipped.
  /// Empty while the Mac is away, as it may have stopped or gone on since.
  Widget estimate(BuildContext context) => Text.rich(
    MacPresence.isAway(context)
        ? const TextSpan()
        : TextSpan(
            children: [
              if (card.wasDueBy case final wasDueBy?)
                TextSpan(
                  text: 'was ${FactoryPipeline.clock(wasDueBy)}  ',
                  style: const TextStyle(color: EColors.warning),
                ),
              if (card.resolvedBy case final resolvedBy?)
                TextSpan(text: '~${FactoryPipeline.clock(resolvedBy)}'),
            ],
          ),
    style: FactoryText.note,
  );

  Widget? claudeAction(TextStyle style) {
    final ClaudeAction? action = card.claudeAction;
    return action == null
        ? null
        : ClaudeActionLine(action: action, style: style);
  }

  Widget surface({
    required Widget child,
    Color? border,
    EdgeInsets padding = const EdgeInsets.all(8),
  }) {
    final BorderRadius radius = ELayout.borderRadius(ELayout.radiusXl);
    return Container(
      foregroundDecoration: border == null
          ? null
          : BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: border),
            ),
      child: ESurface(
        kind: ESurfaceKind.row,
        borderRadius: radius,
        padding: padding,
        onActivated: onActivated,
        child: child,
      ),
    );
  }
}

/// A change hanging under its station, on a wide window.
class const StationToken({
  super.key,
  required super.card,
  required super.readAt,
  required super.onActivated,
  required super.onFeedbackSelected,
}) extends _FloorCard {
  @override
  Widget build(BuildContext context) {
    return surface(
      border: tone.withValues(alpha: card.needsUser ? 1 : 0.6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          Row(
            spacing: 5,
            children: [
              ProjectAppIconTile(iconPngBytes: card.iconPngBytes, size: 16),
              Expanded(child: Text(appAndAge, style: FactoryText.note)),
            ],
          ),
          Text(
            card.titles.first,
            style: FactoryText.changeTitle,
            maxLines: 5,
            overflow: TextOverflow.ellipsis,
          ),
          ...joinedTitles(),
          if (card.detail.isNotEmpty)
            Text(
              card.detail,
              style: FactoryText.note.copyWith(color: detailColor),
            ),
          if (card.claudeAction case final action?)
            ClaudeActionLine(
              action: action,
              style: FactoryText.note.copyWith(color: EColors.textSecondary),
              isNarrow: true,
            ),
          if (card.resolvedBy != null) estimate(context),
        ],
      ),
    );
  }
}

/// A [StationToken] on the line that runs down a narrow screen: its title, when
/// it should be resolved and what Claude is doing, with the reason only where
/// something holds it.
class const StationRow({
  super.key,
  required super.card,
  required super.readAt,
  required super.onActivated,
  required super.onFeedbackSelected,
}) extends _FloorCard {
  @override
  Widget build(BuildContext context) {
    final bool isHeld = card.needsUser || card.isStopped || card.isSlow;
    return InkWell(
      onTap: onActivated,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                ProjectAppIconTile(iconPngBytes: card.iconPngBytes, size: 16),
                Expanded(
                  child: Text(card.titles.first, style: FactoryText.cardTitle),
                ),
                if (card.needsUser)
                  Text(
                    'you',
                    style: FactoryText.note.copyWith(color: needsUserColor),
                  )
                else
                  estimate(context),
              ],
            ),
            ...joinedTitles(),
            if (isHeld && card.detail.isNotEmpty)
              Text(
                card.detail,
                style: FactoryText.note.copyWith(color: detailColor),
              ),
            ?claudeAction(FactoryText.note),
          ],
        ),
      ),
    );
  }
}

/// A change off the station line, in one line of title and one of state: one
/// waiting for a session, or a session you opened yourself.
class const OffLineRow({
  super.key,
  required super.card,
  required super.readAt,
  required super.onActivated,
  required super.onFeedbackSelected,
}) extends _FloorCard {
  @override
  Widget build(BuildContext context) {
    return surface(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: ELayout.spaceSm,
            children: [
              ProjectAppIconTile(iconPngBytes: card.iconPngBytes, size: 18),
              Expanded(
                child: Text(
                  card.titles.first,
                  style: FactoryText.cardTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                card.brief,
                textAlign: TextAlign.end,
                style: FactoryText.note.copyWith(color: warningTone ?? tone),
              ),
            ],
          ),
          ...joinedTitles(),
          ?claudeAction(FactoryText.note),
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

  /// Too narrow for the duration beside the step, so it goes under it.
  final bool isNarrow = false,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final TextStyle actionStyle = action.isLikelyStuck
        ? style.copyWith(color: EColors.warning)
        : style;
    final Widget step = Text(
      action.step,
      style: actionStyle,
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
    );
    final Widget duration = Text(action.duration, style: actionStyle);
    if (isNarrow) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [step, duration],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      spacing: ELayout.spaceSm,
      children: [
        Expanded(child: step),
        duration,
      ],
    );
  }
}
