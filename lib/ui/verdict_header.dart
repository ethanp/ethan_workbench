import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The answer a screen leads with: a colored mark, the verdict in a few words,
/// and a caption under it.
class const VerdictHeader({
  super.key,
  required final IconData icon,
  required final EStatusTone tone,
  required final String verdict,
  required final String caption,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final double markSize = ELayout.typeSize(36);
    return Row(
      children: [
        Container(
          width: markSize,
          height: markSize,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: tone.background,
            border: Border.all(color: tone.foreground.withValues(alpha: 0.38)),
          ),
          child: Icon(icon, size: markSize * 0.55, color: tone.foreground),
        ),
        ELayout.hSpace.md,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                verdict,
                style: EText.headline.medium.copyWith(height: 1.15),
              ),
              Text(caption, style: EText.caption),
            ],
          ),
        ),
      ],
    );
  }
}
