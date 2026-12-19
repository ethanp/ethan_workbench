import '../deploy/deploy_platform.dart';

/// What one build lock protects: a project's build directory for a platform.
///
/// Two builds of the same project and platform write the same
/// `build/<platform>` folder, so they must not overlap. An iPhone run and a
/// meSim run are both [DeployPlatform.ios] builds and share a lock.
class const BuildLockKey({
  required final String projectId,
  required final DeployPlatform platform,
}) {
  String get label => '$projectId ${platform.label}';

  @override
  bool operator ==(Object other) =>
      other is BuildLockKey &&
      other.projectId == projectId &&
      other.platform == platform;

  @override
  int get hashCode => Object.hash(projectId, platform);
}
