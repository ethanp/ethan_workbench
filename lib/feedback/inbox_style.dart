import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../projects/project_app_icon_tile.dart';

/// The Feedback tab's dense type and controls, so the list and what it opens
/// read as one screen.
abstract final class InboxText() {
  static TextStyle get rowTitle =>
      EText.label.medium.copyWith(fontSize: ELayout.typeSize(13), height: 1.3);

  static TextStyle get detail => EText.body.small.copyWith(
    fontSize: ELayout.typeSize(12.5),
    height: 1.35,
    letterSpacing: 0,
  );

  static TextStyle get meta => detail.muted;

  static TextStyle get sectionLabel => EText.label.small.muted.copyWith(
    fontSize: ELayout.typeSize(10),
    fontWeight: FontWeight.w700,
    letterSpacing: 1.1,
  );

  static TextStyle get asked => EText.label.large.copyWith(height: 1.3);
}

/// The rounded, bordered surface the Deploy table also sits on.
class const InboxPanel({
  super.key,
  required final Widget child,
  final EdgeInsetsGeometry padding = EdgeInsets.zero,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Material(
    color: EColors.backgroundLift.withValues(alpha: 0.6),
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: ELayout.borderRadiusSm,
      side: const BorderSide(color: EColors.border),
    ),
    child: Padding(padding: padding, child: child),
  );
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
      Text(title, style: EText.sectionTitle),
      Text(subtitle, style: InboxText.meta),
    ],
  );

  Widget _actionButtons() => Wrap(
    spacing: ELayout.spaceSm,
    runSpacing: ELayout.spaceSm,
    children: actions,
  );
}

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
