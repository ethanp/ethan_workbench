import '../deploy/deploy_platform.dart';
import '../version_skew/known_names.dart';

class const FeedbackDeployRequest({
  required final String id,
  required final String app,
  required final Map<String, String> inputs,
}) {
  factory fromJson(Map<String, dynamic> json) => FeedbackDeployRequest(
    id: json['id'] as String,
    app: json['app'] as String,
    inputs: (json['inputs'] as Map<String, dynamic>).cast<String, String>(),
  );

  Map<String, dynamic> toJson() => {'id': id, 'app': app, 'inputs': inputs};

  bool matches(Map<String, dynamic> manifest) =>
      inputs.isNotEmpty &&
      inputs.entries.every((input) => manifest[input.key] == input.value);
}

enum FeedbackDeployStage({required final String label}) {
  installing(label: 'Installing'),
  installed(label: 'Installed'),
  installFailed(label: 'Install failed'),
  cancelled(label: 'Install cancelled'),
  deviceUnavailable(label: 'Device unavailable'),

  /// What another version wrote and this one does not know.
  unknown(label: 'Install state unknown'),
}

class const FeedbackDeployEvidence({
  required final String feedbackId,
  required final String projectName,
  required final DeployPlatform platform,
  required final FeedbackDeployStage stage,
  final String? jobId,
}) {
  factory fromJson(Map<String, dynamic> json) => FeedbackDeployEvidence(
    feedbackId: json['feedbackId'] as String,
    projectName: json['projectName'] as String,
    platform: DeployPlatform.values.named(json['platform']),
    stage: FeedbackDeployStage.values.namedOr(json['stage'], .unknown),
    jobId: json['jobId'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'feedbackId': feedbackId,
    'projectName': projectName,
    'platform': platform.name,
    'stage': stage.name,
    'jobId': ?jobId,
  };
}
