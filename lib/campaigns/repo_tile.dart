import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../projects/project_app_icon_tile.dart';
import 'campaign_style.dart';

/// A repo by its app's icon. One with no app, or whose icon is not known, has a
/// glyph or the start of its name.
class const RepoTile({
  super.key,
  required final String repo,
  required final Uint8List? iconPngBytes,
  final double size = 22,
}) extends StatelessWidget {
  static const _glyphs = {
    'agent-rules': Icons.gavel_rounded,
    'chrome-extensions': Icons.extension_outlined,
    'ethan_sync': Icons.sync_rounded,
    'ethan_ui': Icons.palette_outlined,
    'ethan_utils': Icons.build_outlined,
    'infra': Icons.dns_outlined,
  };

  @override
  Widget build(BuildContext context) {
    if (iconPngBytes != null) {
      return ProjectAppIconTile(iconPngBytes: iconPngBytes, size: size);
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: EColors.surfaceRaised,
        borderRadius: BorderRadius.circular(
          ProjectAppIconTile.iosCornerRadius(size),
        ),
      ),
      child: switch (_glyphs[repo]) {
        final glyph? => Icon(
          glyph,
          size: size * .66,
          color: EColors.textTertiary,
        ),
        null => Text(
          repo.characters.take(2).toString(),
          textScaler: TextScaler.noScaling,
          style: CampaignText.body.copyWith(
            fontSize: size * .48,
            height: 1,
            color: EColors.textTertiary,
          ),
        ),
      },
    );
  }
}
