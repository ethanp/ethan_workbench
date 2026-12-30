import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'inbox_style.dart';

/// A button that cuts off what a session runs, so it stands out from sending or
/// waiting.
class const CutOffButton({
  super.key,
  required final String label,
  required final IconData icon,

  /// Null disables it.
  required final VoidCallback? onPressed,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onPressed,
    style: inboxButtonStyle().copyWith(
      backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? EColors.textMuted
            : EColors.danger,
      ),
      side: WidgetStateProperty.resolveWith(
        (states) => BorderSide(
          color: states.contains(WidgetState.disabled)
              ? EColors.border
              : EColors.danger.withValues(alpha: 0.5),
        ),
      ),
    ),
    icon: Icon(icon, size: ELayout.typeSize(16)),
    label: Text(label),
  );
}
