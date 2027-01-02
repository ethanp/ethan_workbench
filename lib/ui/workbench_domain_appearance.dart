import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy_job.dart';
import '../deploy/deploy_platform.dart';
import '../deploy/deploy_run_record.dart';
import '../projects/workbench_project.dart';
import '../run/flutter_run_device.dart';
import '../run/local_run_state.dart';

extension DeployPlatformAppearance on DeployPlatform {
  IconData get icon => switch (this) {
    DeployPlatform.ios => Icons.phone_iphone_rounded,
    DeployPlatform.macos => Icons.desktop_mac_rounded,
  };

  Color get accent => switch (this) {
    DeployPlatform.ios => EColors.platformIos,
    DeployPlatform.macos => EColors.platformMacos,
  };

  Color get accentSoft => switch (this) {
    DeployPlatform.ios => EColors.platformIosSoft,
    DeployPlatform.macos => EColors.platformMacosSoft,
  };

  EStatusTone get badgeTone => switch (this) {
    DeployPlatform.ios => EStatusTone.accent,
    DeployPlatform.macos => EStatusTone.muted,
  };
}

extension DeployJobAppearance on DeployJob {
  /// Stable per-project hue, so one app keeps its tile color in every queue.
  Color get projectColor => HSLColor.fromAHSL(
    1,
    (projectId.stableHash % 360).toDouble(),
    0.45,
    0.5,
  ).toColor();
}

extension FlutterRunDeviceAppearance on FlutterRunDevice {
  /// The simulator is a phone shown on the Mac.
  IconData get icon {
    if (this == FlutterRunDevice.meSim) return Icons.phonelink_rounded;
    if (this == FlutterRunDevice.iphone) return Icons.phone_iphone_rounded;
    return Icons.desktop_mac_rounded;
  }
}

extension DeployJobStatusAppearance on DeployJobStatus {
  EStatusTone get statusTone => switch (this) {
    DeployJobStatus.waiting => EStatusTone.pending,
    DeployJobStatus.queued => EStatusTone.pending,
    DeployJobStatus.running => EStatusTone.accent,
    DeployJobStatus.succeeded => EStatusTone.success,
    DeployJobStatus.notOnPhone => EStatusTone.success,
    DeployJobStatus.failed => EStatusTone.danger,
    DeployJobStatus.cancelled => EStatusTone.muted,
    DeployJobStatus.unknown => EStatusTone.muted,
  };
}

extension DeployOutcomeAppearance on DeployOutcome {
  IconData get icon => switch (this) {
    DeployOutcome.ongoing => Icons.more_horiz_rounded,
    DeployOutcome.succeeded => Icons.check_rounded,
    DeployOutcome.notOnPhone => Icons.mobile_off_rounded,
    DeployOutcome.unchanged => Icons.remove_rounded,
    DeployOutcome.cancelled => Icons.remove_rounded,
    DeployOutcome.failed => Icons.close_rounded,
    DeployOutcome.unknown => Icons.question_mark_rounded,
  };

  EStatusTone get statusTone => switch (this) {
    DeployOutcome.ongoing => EStatusTone.pending,
    DeployOutcome.succeeded => EStatusTone.success,
    DeployOutcome.notOnPhone => EStatusTone.success,
    DeployOutcome.unchanged => EStatusTone.muted,
    DeployOutcome.cancelled => EStatusTone.muted,
    DeployOutcome.failed => EStatusTone.danger,
    DeployOutcome.unknown => EStatusTone.muted,
  };
}

extension LocalRunStatusAppearance on LocalRunStatus {
  EStatusTone get chipTone => switch (this) {
    LocalRunStatus.idle => EStatusTone.muted,
    LocalRunStatus.starting => EStatusTone.accent,
    LocalRunStatus.running => EStatusTone.success,
    LocalRunStatus.stopping => EStatusTone.warning,
    LocalRunStatus.exited => EStatusTone.muted,
    LocalRunStatus.failed => EStatusTone.danger,
    LocalRunStatus.unknown => EStatusTone.muted,
  };
}

extension DeploySourceStatusAppearance on DeploySourceStatus {
  EStatusTone? get chipTone => switch (this) {
    DeploySourceStatus.unevaluated => null,
    DeploySourceStatus.neverDeployed => null,
    DeploySourceStatus.unchanged => EStatusTone.success,
    DeploySourceStatus.changed => EStatusTone.warning,
  };
}
