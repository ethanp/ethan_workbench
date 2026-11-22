enum DeployPlatform({
  required final String label,

  /// Where a deploy installs the app, as the Deploy line names it.
  required final String deployTargetLabel,
}) {
  ios(label: 'iOS', deployTargetLabel: 'iPhone'),
  macos(label: 'macOS', deployTargetLabel: 'Mac');

  static DeployPlatform fromName(String name) {
    return DeployPlatform.values.firstWhere(
      (platform) => platform.name == name,
      orElse: () => DeployPlatform.ios,
    );
  }

  /// Argument passed to `deploy.rb`.
  String get scriptArgument => name;
}
