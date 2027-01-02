import 'dart:math';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Cards in as many equal columns as fit at [narrowest] or wider, each column
/// as tall as its own cards.
class const DashboardCardColumns({
  super.key,
  required final List<Widget> cards,
  final double narrowest = 340,
  final int mostColumns = 3,
  final double spacing = ELayout.spaceSm,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final int columns = max(
          1,
          min(mostColumns, constraints.maxWidth ~/ narrowest),
        );
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: spacing,
          children: [
            for (var column = 0; column < columns; column++)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: ELayout.spaceSm,
                  children: [
                    for (
                      var index = column;
                      index < cards.length;
                      index += columns
                    )
                      cards[index],
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
