import '../deploy/deploy_platform.dart';

/// Why a deploy of a change would build, if it would.
enum ForecastBuild {
  /// The change touches what is built into it.
  ofChange,

  /// It does not, but main already holds something that is not installed, which
  /// this deploy takes unless one queued before it does.
  ofEarlierChange,

  /// The deploy finds nothing changed and is skipped.
  skipped,
}

/// A deploy the factory will queue for a change.
class const ForecastDeploy({
  required final String projectId,
  required final DeployPlatform platform,
  required final ForecastBuild build,
}) {
  factory fromJson(Map<String, dynamic> json) => ForecastDeploy(
    projectId: json['projectId'] as String,
    platform: DeployPlatform.values.byName(json['platform'] as String),
    build: ForecastBuild.values.byName(json['build'] as String),
  );

  Map<String, Object> toJson() => {
    'projectId': projectId,
    'platform': platform.name,
    'build': build.name,
  };
}

/// What the factory will do with the files an unshipped or unlanded change
/// holds now, as the release train, the finisher and the deploys decide it.
class const ChangeForecast({
  /// The first 8 characters of the id of each item whose copy holds it.
  required final List<String> feedbackIds,

  /// A train that carries this change alone. Null with too little history.
  required final Duration? train,

  /// Its migrations and server deploy.
  required final Duration server,
  required final List<ForecastDeploy> deploys,
}) {
  factory fromJson(Map<String, dynamic> json) => ChangeForecast(
    feedbackIds: (json['feedbackIds'] as List<dynamic>).cast<String>(),
    train: json['trainSeconds'] == null
        ? null
        : Duration(seconds: json['trainSeconds'] as int),
    server: Duration(seconds: json['serverSeconds'] as int),
    deploys: [
      for (final deploy in json['deploys'] as List<dynamic>)
        ForecastDeploy.fromJson(deploy as Map<String, dynamic>),
    ],
  );

  Map<String, Object?> toJson() => {
    'feedbackIds': feedbackIds,
    'trainSeconds': train?.inSeconds,
    'serverSeconds': server.inSeconds,
    'deploys': [for (final deploy in deploys) deploy.toJson()],
  };
}
