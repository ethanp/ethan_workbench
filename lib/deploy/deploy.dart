import 'deploy_checklist.dart';
import 'deploy_platform.dart';
import 'install.dart';
import '../version_skew/known_names.dart';

/// One run of a project on a platform.
///
/// [installStep] is performed by [install].
class const Deploy({
  required final DeployPlatform platform,
  required final bool force,
  required final InstallStep installStep,
  final String? batchId,
  final String? stagedFromJobId,
  final String? desiredSourceHash,
}) {
  factory full({
    required DeployPlatform platform,
    bool force = false,
    String? batchId,
    String? desiredSourceHash,
  }) {
    return Deploy(
      platform: platform,
      force: force,
      installStep: InstallStep.pending(platform),
      batchId: batchId,
      desiredSourceHash: desiredSourceHash,
    );
  }

  /// A deploy whose install step runs against the build already on disk.
  factory retryingInstall({
    required DeployPlatform platform,
    bool force = false,
    String? batchId,
    String? stagedFromJobId,
  }) {
    return Deploy(
      platform: platform,
      force: force,
      installStep: InstallStep.retrying(platform),
      batchId: batchId,
      stagedFromJobId: stagedFromJobId,
    );
  }

  factory fromJson(Map<String, dynamic> json) {
    final platform = DeployPlatform.values.named(json['platform']);
    final force = json['force'] as bool? ?? false;
    final stepJson = json['installStep'] as Map<String, dynamic>?;
    final existingBuild = stepJson?['existingBuild'] as bool? ?? false;
    return Deploy(
      platform: platform,
      force: force,
      batchId: json['batchId'] as String?,
      stagedFromJobId: json['stagedFromJobId'] as String?,
      desiredSourceHash: json['desiredSourceHash'] as String?,
      installStep: existingBuild
          ? InstallStep.retrying(platform)
          : InstallStep.pending(platform),
    );
  }

  /// Whether it is asked for with others and nobody waits for it in
  /// particular, so a single request may pass it. Installing an existing build
  /// again is one person's request.
  bool get isBackground => batchId != null && !installStep.existingBuild;

  /// Performs [installStep].
  Install get install => installStep.install;

  String get modeLabel {
    if (installStep.existingBuild) return 'Retry install';
    if (force) return 'Force rebuild';
    return 'Incremental deploy';
  }

  List<DeployChecklistItem> plannedChecklist() {
    if (installStep.existingBuild) {
      return [installStep.toChecklistItem(), DeployChecklist.recording];
    }
    return DeployChecklist.planned(platform: platform, force: force);
  }

  Map<String, dynamic> toJson() => {
    'platform': platform.name,
    'force': force,
    'batchId': ?batchId,
    'stagedFromJobId': ?stagedFromJobId,
    'desiredSourceHash': ?desiredSourceHash,
    'installStep': installStep.toJson(),
  };
}
