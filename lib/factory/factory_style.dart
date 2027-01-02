import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'factory_pipeline.dart';
import 'factory_report.dart';
import 'factory_step.dart';
import 'release_train.dart';

extension PipelineStageColor on PipelineStage {
  Color get color => switch (this) {
    PipelineStage.waiting => EColors.textMuted,
    PipelineStage.working => EColors.accentGlow,
    PipelineStage.waitingToTest ||
    PipelineStage.testing => const Color(0xFF4DC4DD),
    PipelineStage.merging => EColors.warning,
    PipelineStage.deploying => EColors.success,
  };
}

extension ChangePhaseColor on ChangePhase {
  Color get color => switch (this) {
    ChangePhase.design => const Color(0xFFE88BB8),
    ChangePhase.implement => PipelineStage.working.color,
    ChangePhase.test => PipelineStage.testing.color,
    ChangePhase.ship => PipelineStage.merging.color,
  };
}

extension TrainTestStateColor on TrainTestState {
  Color get color => switch (this) {
    TrainTestState.waiting ||
    TrainTestState.unknown => EColors.textMuted.withValues(alpha: 0.3),
    TrainTestState.running => EColors.warning,
    TrainTestState.rerunning => EColors.warning,
    TrainTestState.passed => EColors.success,
    TrainTestState.flaky => const Color(0xFFB5C95A),
    TrainTestState.failed => EColors.danger,
  };
}

extension UtilizationZoneColor on UtilizationZone {
  Color get color => switch (this) {
    UtilizationZone.spare => const Color(0xFF4DC4DD),
    UtilizationZone.target => EColors.success,
    UtilizationZone.overloaded => EColors.danger,
  };
}

/// A change nothing moves until the user does something.
const needsUserColor = Color(0xFFE88BB8);

/// The Factory tab's type, at the sizes of its approved design and denser than
/// the shared scale: Fraunces for the headline and section titles, Source Sans
/// for names, figures and details.
abstract final class FactoryText() {
  static TextStyle get headline => EText.serifTitle(24);
  static TextStyle get sectionTitle => EText.serifTitle(15);
  static TextStyle get vitalFigure => EText.serifTitle(17);
  static TextStyle get control => _emphasized(13);
  static TextStyle get changeTitle => _emphasized(12);
  static TextStyle get cardTitle => _emphasized(13);
  static TextStyle get tileTitle => EText.serifTitle(16.5);
  static TextStyle get summary => _detail(13);
  static TextStyle get note => _detail(11.5);
  static TextStyle get trainTime =>
      _detail(12.5).copyWith(color: EColors.warning);

  static TextStyle get lineHeadline => EText.serifTitle(23.5);
  static TextStyle get lineSummary => _detail(13);

  static TextStyle _emphasized(double size) => EText.body.small.copyWith(
    fontSize: size,
    fontWeight: EText.emphasisWeight,
    color: EColors.textPrimary,
    height: 1.25,
  );

  static TextStyle _detail(double size) =>
      EText.body.small.muted.copyWith(fontSize: size, height: 1.25);
}
