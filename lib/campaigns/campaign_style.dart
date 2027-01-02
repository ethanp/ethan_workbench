import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback_service/campaign.dart';

extension FiledWinStateColor on FiledWinState {
  Color get color => switch (this) {
    FiledWinState.open => EColors.accentGlow,
    FiledWinState.shipped => EColors.success,
    FiledWinState.dropped => EColors.textMuted,
  };
}

/// Type for the campaign card and pages, as dense as the Factory's.
abstract final class CampaignText() {
  static TextStyle get pageTitle => EText.serifTitle(18);
  static TextStyle get sectionTitle => EText.serifTitle(15);
  static TextStyle get name => _sized(13)
      .copyWith(fontWeight: EText.emphasisWeight, color: EColors.textPrimary);
  static TextStyle get action => name.copyWith(color: EColors.accentGlow);
  static TextStyle get body => _sized(12).copyWith(color: EColors.textPrimary);
  static TextStyle get reading =>
      _sized(13).copyWith(color: EColors.textPrimary, height: 1.45);
  static TextStyle get note => _sized(11).copyWith(color: EColors.textMuted);
  static TextStyle get code =>
      EText.mono.copyWith(fontSize: 10.5, height: 1.45, color: EColors.mono);

  static TextStyle _sized(double size) =>
      EText.body.small.copyWith(fontSize: size, height: 1.3);
}
