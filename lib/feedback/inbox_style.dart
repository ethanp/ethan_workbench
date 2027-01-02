import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../projects/project_app_icon_tile.dart';

/// The Feedback tab's type and controls, so the list and what it opens read as
/// one screen. Everything read is in the serif ([EText.serifTitle]), upright;
/// only code, diffs and commands are monospace. A weight is part of the font's
/// variation axes, so pick a style rather than `copyWith(fontWeight:)`.
abstract final class InboxText() {
  static TextStyle _serif(
    double size, {
    FontWeight weight = FontWeight.w400,
    double height = 1.4,
    Color color = EColors.textPrimary,
  }) => EText.serifTitle(
    ELayout.typeSize(size),
    weight: weight,
  ).copyWith(height: height, color: color);

  /// The name of what a screen is about.
  static TextStyle get heading => _serif(21, height: 1.25);

  /// The question a session waits on.
  static TextStyle get asked => _serif(17, height: 1.35);

  /// The words of one piece of feedback, at the top of its page.
  static TextStyle get message => _serif(15, height: 1.5);

  static TextStyle get rowTitle => _serif(13.5);

  static TextStyle get detail =>
      _serif(12.5, height: 1.45, color: EColors.textSecondary);

  static TextStyle get meta => detail.muted;

  /// The heading above a card, and of a part within one.
  static TextStyle get sectionLabel => _serif(14, color: EColors.textMuted);

  static TextStyle get error => detail.danger;
}

/// The rounded, bordered card everything on the Feedback and Agents tabs sits
/// on, under its [heading] when it has one.
class const InboxPanel({
  super.key,
  required final Widget child,
  final String? heading,

  /// Colors the [heading] and puts a dot of it in front.
  final Color? headingColor,
  final EdgeInsetsGeometry padding = EdgeInsets.zero,
}) extends StatelessWidget {
  static const radius = BorderRadius.all(Radius.circular(12));

  @override
  Widget build(BuildContext context) {
    final Widget card = Material(
      color: EColors.surface,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: EColors.border),
      ),
      child: Padding(padding: padding, child: child),
    );
    if (heading == null) return card;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 6),
          child: headingColor == null
              ? Text(heading!, style: InboxText.sectionLabel)
              : Row(
                  spacing: ELayout.spaceSm,
                  children: [
                    Icon(
                      Icons.circle,
                      size: ELayout.typeSize(8),
                      color: headingColor,
                    ),
                    Text(
                      heading!,
                      style: InboxText.sectionLabel.copyWith(
                        color: headingColor,
                      ),
                    ),
                  ],
                ),
        ),
        card,
      ],
    );
  }
}

/// Rows of one card, separated by hairlines.
class const InboxRows({super.key, required final List<Widget> rows})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, row) in rows.indexed) ...[
        if (index > 0)
          const Divider(height: 1, thickness: 1, color: EColors.border),
        row,
      ],
    ],
  );
}

/// How something stands, as an outlined pill in [color]; filled where it waits
/// for the user.
class const InboxStatusChip({
  super.key,
  required final String label,
  required final Color color,
  final bool isFilled = false,
  final IconData? icon,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final Color textColor = isFilled ? EColors.background : color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      decoration: BoxDecoration(
        color: isFilled ? color : null,
        borderRadius: ELayout.borderRadiusPill,
        border: Border.all(color: color),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: ELayout.spaceXs,
        children: [
          if (icon case final icon?)
            Icon(icon, size: ELayout.typeSize(12), color: textColor),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: InboxText.meta.copyWith(color: textColor),
            ),
          ),
        ],
      ),
    );
  }
}

/// What a detail is about: the app's icon, a name and one line under it.
class const InboxDetailHeading({
  super.key,
  required final Uint8List? appIcon,
  required final String title,
  required final String subtitle,
  final Widget? trailing,

  /// Buttons beside the title, or on a line of their own where that is narrow.
  final List<Widget> actions = const [],
}) extends StatelessWidget {
  static double get _actionsBesideTitleMinWidth => ELayout.typeSize(480);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final bool actionsFitBeside =
          constraints.maxWidth >= _actionsBesideTitleMinWidth;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: ELayout.spaceSm,
        children: [
          Row(
            children: [
              ProjectAppIconTile(
                iconPngBytes: appIcon,
                size: ELayout.typeSize(30),
              ),
              ELayout.hSpace.md,
              if (actions.isNotEmpty && actionsFitBeside) ...[
                // Not flexible, so that the buttons get all the room it leaves.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.3,
                  ),
                  child: _titleAndSubtitle(),
                ),
                ELayout.hSpace.lg,
                Expanded(child: _actionButtons()),
              ] else
                Expanded(child: _titleAndSubtitle()),
              if (trailing != null) ...[ELayout.hSpace.sm, trailing!],
            ],
          ),
          if (actions.isNotEmpty && !actionsFitBeside) _actionButtons(),
        ],
      );
    },
  );

  Widget _titleAndSubtitle() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: InboxText.heading),
      Text(subtitle, style: InboxText.meta),
    ],
  );

  Widget _actionButtons() => Wrap(
    spacing: ELayout.spaceSm,
    runSpacing: ELayout.spaceSm,
    children: actions,
  );
}

/// A button that reads as a link, beside or under what it acts on.
ButtonStyle inboxLinkStyle() => TextButton.styleFrom(
  foregroundColor: EColors.accentGlow,
  textStyle: InboxText.meta,
  minimumSize: Size.zero,
  padding: const EdgeInsets.symmetric(
    horizontal: ELayout.spaceXs,
    vertical: ELayout.spaceXs,
  ),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
);

/// A compact button. [isPrimary] marks the one that sends or is already chosen.
ButtonStyle inboxButtonStyle({bool isPrimary = false}) => TextButton.styleFrom(
  foregroundColor: EColors.textPrimary,
  disabledForegroundColor: EColors.textMuted,
  backgroundColor: isPrimary ? EColors.accentDeep : EColors.surfaceRaised,
  disabledBackgroundColor: EColors.surface,
  textStyle: InboxText.rowTitle,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(8)),
  ),
  minimumSize: Size(ELayout.typeSize(56), ELayout.typeSize(32)),
  padding: const EdgeInsets.symmetric(
    horizontal: ELayout.spaceMd,
    vertical: ELayout.spaceSm,
  ),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
);
