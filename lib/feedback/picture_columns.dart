import 'dart:math';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Pictures side by side in equal columns, as many to a row as keep each at
/// least `widths.least` wide.
class const PictureColumns({
  super.key,
  required final ({double least, double most}) widths,
  required final List<Widget> children,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = ELayout.spaceSm;
      final int fitting = max(
        1,
        ((constraints.maxWidth + gap) / (widths.least + gap)).floor(),
      );
      final int perRow = min(fitting, children.length);
      final double width = min(
        widths.most,
        (constraints.maxWidth - gap * (perRow - 1)) / perRow,
      );
      return Wrap(
        spacing: gap,
        runSpacing: ELayout.spaceMd,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
}
