import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'campaign_style.dart';

/// A compact action of the campaign pages: [CampaignButton.main] is the one to
/// reach for, [CampaignButton.soft] stands beside it and [CampaignButton.link]
/// sits in a line of text.
class const CampaignButton._({
  super.key,
  required final String label,
  required final VoidCallback? onPressed,
  required final Color _background,
  required final Color _foreground,
  required final double _inset,
}) extends StatelessWidget {
  const new main({
    Key? key,
    required String label,
    required VoidCallback? onPressed,
  }) : this._(
         key: key,
         label: label,
         onPressed: onPressed,
         background: EColors.accent,
         foreground: Colors.white,
         inset: 12,
       );

  const new soft({
    Key? key,
    required String label,
    required VoidCallback? onPressed,
  }) : this._(
         key: key,
         label: label,
         onPressed: onPressed,
         background: EColors.accentSoft,
         foreground: EColors.accentGlow,
         inset: 12,
       );

  const new link({
    Key? key,
    required String label,
    required VoidCallback? onPressed,
  }) : this._(
         key: key,
         label: label,
         onPressed: onPressed,
         background: Colors.transparent,
         foreground: EColors.accentGlow,
         inset: 6,
       );

  @override
  Widget build(BuildContext context) => TextButton(
    style: TextButton.styleFrom(
      backgroundColor: _background,
      foregroundColor: _foreground,
      disabledBackgroundColor: _background.withValues(
        alpha: _background.a * 0.45,
      ),
      disabledForegroundColor: EColors.textMuted,
      textStyle: CampaignText.name,
      padding: EdgeInsets.symmetric(horizontal: _inset),
      minimumSize: const Size(0, 30),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(9)),
      ),
    ),
    onPressed: onPressed,
    child: Text(label),
  );
}
