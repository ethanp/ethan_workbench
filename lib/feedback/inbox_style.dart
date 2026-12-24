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
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Row(
    children: [
      ProjectAppIconTile(iconPngBytes: appIcon, size: ELayout.typeSize(30)),
      ELayout.hSpace.md,
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: EText.sectionTitle),
            Text(subtitle, style: InboxText.meta),
          ],
        ),
      ),
      if (trailing != null) ...[ELayout.hSpace.sm, trailing!],
    ],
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
