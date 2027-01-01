import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'dashboard_style.dart';

/// A line on the Dashboard or one of its grains that opens another screen.
class const DashboardScreenLink({
  super.key,
  required final String label,
  required final Widget Function() screen,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        style: TextButton.styleFrom(textStyle: DashboardText.name),
        onPressed: () => unawaited(
          Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => screen())),
        ),
        child: Text('$label ›'),
      ),
    );
  }
}
