import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

/// One failure under a screen's verdict: what it happened to, what failed in
/// red, and why.
class const FailureCard({
  super.key,
  required final Widget icon,

  /// Drawn before [whatFailed] in bold. Null when the failure is not about one
  /// app.
  final String? appName,

  /// Between the name and [whatFailed], such as the platform.
  final String? qualifier,
  required final String whatFailed,
  final String? why,
  final String? note,

  /// A button that does something about it.
  final Widget? action,
  final VoidCallback? onSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Material(
      color: EColors.dangerSoft,
      shape: RoundedRectangleBorder(
        borderRadius: ELayout.borderRadiusSm,
        side: BorderSide(color: EColors.danger.withValues(alpha: 0.5)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onSelected,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              icon,
              ELayout.hSpace.sm,
              Expanded(child: _whatFailedAndWhy()),
              if (action != null) ...[ELayout.hSpace.sm, action!],
            ],
          ),
        ),
      ),
    );
  }

  Widget _whatFailedAndWhy() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            style: EText.body.small.copyWith(height: 1.3),
            children: [
              if (appName != null)
                TextSpan(
                  text: '$appName ',
                  style: const TextStyle(
                    fontWeight: EText.emphasisWeight,
                    color: EColors.textPrimary,
                  ),
                ),
              if (qualifier != null) TextSpan(text: '$qualifier '),
              TextSpan(
                // Wraps as a unit, never between "Install" and "failed".
                text: whatFailed.replaceAll(' ', '\u00A0'),
                style: const TextStyle(
                  fontWeight: EText.emphasisWeight,
                  color: EColors.danger,
                ),
              ),
            ],
          ),
        ),
        if (why != null)
          Text(
            why!,
            style: EText.caption.copyWith(height: 1.3),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        if (note != null)
          Text(note!, style: EText.caption.muted.copyWith(height: 1.3)),
      ],
    );
  }
}
