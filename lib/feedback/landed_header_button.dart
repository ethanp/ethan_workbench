import 'dart:math' as math;

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'inbox_style.dart';

/// A button in the heading of a feedback's changes that opens [panel] under it.
class const LandedHeaderButton({
  super.key,
  required final IconData icon,
  required final String label,
  required final double panelWidth,
  required final Widget panel,
}) extends StatelessWidget {
  /// Kept clear of the window's edges. The menu only keeps itself inside the
  /// window, so it is invisible and this much wider on each side than [panel].
  static const _windowMargin = ELayout.spaceSm;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    alignmentOffset: const Offset(-_windowMargin, ELayout.spaceXs),
    // A press outside only closes the panel, and not also the changes.
    consumeOutsideTap: true,
    style: const MenuStyle(
      backgroundColor: WidgetStatePropertyAll(Colors.transparent),
      shadowColor: WidgetStatePropertyAll(Colors.transparent),
      elevation: WidgetStatePropertyAll(0),
      padding: WidgetStatePropertyAll(EdgeInsets.zero),
    ),
    menuChildren: [
      SizedBox(
        width: math.min(
          ELayout.typeSize(panelWidth) + _windowMargin * 2,
          MediaQuery.sizeOf(context).width,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: _windowMargin),
          child: _framedPanel(),
        ),
      ),
    ],
    builder: (context, menu, _) => TextButton(
      style: inboxButtonStyle().copyWith(
        backgroundColor: WidgetStatePropertyAll(
          menu.isOpen ? EColors.accentSoft : EColors.surfaceRaised,
        ),
        side: WidgetStatePropertyAll(
          BorderSide(color: menu.isOpen ? EColors.accentGlow : EColors.border),
        ),
      ),
      onPressed: menu.isOpen ? menu.close : menu.open,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: ELayout.spaceXs + 2,
        children: [
          Icon(icon, size: ELayout.typeSize(14), color: EColors.accentGlow),
          Text(label),
          Icon(
            Icons.expand_more,
            size: ELayout.typeSize(14),
            color: EColors.textMuted,
          ),
        ],
      ),
    ),
  );

  Widget _framedPanel() => Material(
    color: EColors.surfaceRaised,
    elevation: 8,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: ELayout.borderRadiusSm,
      side: const BorderSide(color: EColors.accentGlow),
    ),
    child: ESelectionArea(
      child: Padding(
        padding: const EdgeInsets.all(ELayout.spaceMd),
        child: panel,
      ),
    ),
  );
}
