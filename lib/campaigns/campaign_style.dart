import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback_service/campaign.dart';

extension CampaignStandingColor on Campaign {
  /// Bright only where something waits to be read or is at work.
  Color get standingColor => switch (state) {
    CampaignState.running when workingStep != null => EColors.accentGlow,
    CampaignState.running when isWaitingForUser => EColors.warning,
    CampaignState.paused => EColors.warning,
    CampaignState.done when ending == CampaignEnding.met => EColors.success,
    CampaignState.done when ending != null => EColors.textMuted,
    CampaignState.done when openOpportunities.isNotEmpty => EColors.success,
    _ => EColors.textMuted,
  };
}

extension OpportunityProgressColor on OpportunityProgress {
  Color get color => switch (this) {
    OpportunityProgress.building ||
    OpportunityProgress.evaluating => EColors.accentGlow,
    OpportunityProgress.worked => EColors.success,
    OpportunityProgress.didNotWork => EColors.warning,
    OpportunityProgress.dropped => EColors.textMuted,
  };
}

/// Type for the campaign card and page, as dense as the Factory's.
abstract final class CampaignText() {
  static TextStyle get objective => EText.serifTitle(19);
  static TextStyle get sectionTitle => EText.serifTitle(15);
  static TextStyle get name => _sized(13)
      .copyWith(fontWeight: EText.emphasisWeight, color: EColors.textPrimary);
  static TextStyle get body => _sized(12).copyWith(color: EColors.textPrimary);
  static TextStyle get note => _sized(11).copyWith(color: EColors.textMuted);

  static TextStyle _sized(double size) =>
      EText.body.small.copyWith(fontSize: size, height: 1.3);
}
