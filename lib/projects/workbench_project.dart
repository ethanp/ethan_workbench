import 'dart:convert';
import 'dart:typed_data';

import '../deploy/deploy_platform.dart';
import '../backups/sync_database_backup.dart';

enum DeploySourceStatus({required final String? chipLabel}) {
  unevaluated(chipLabel: null),
  neverDeployed(chipLabel: null),
  unchanged(chipLabel: 'Current'),
  changed(chipLabel: 'Changed');

  static DeploySourceStatus fromName(String name) {
    return DeploySourceStatus.values.firstWhere(
      (status) => status.name == name,
      orElse: () => DeploySourceStatus.unevaluated,
    );
  }

  bool get isEvaluated => this != DeploySourceStatus.unevaluated;
}

class const WorkbenchProject({
  required final String projectId,
  required final String name,
  required final String path,
  required final Set<DeployPlatform> platforms,
  final Map<DeployPlatform, DateTime?> lastDeployedAt = const {},
  final Map<DeployPlatform, DeploySourceStatus> sourceStatus = const {},

  /// Where the last deploy that got a result failed.
  final Set<DeployPlatform> failedDeploys = const {},
  final Uint8List? iconPngBytes,
  final SyncDatabaseBackup? syncDatabaseBackup,
}) {
  /// The app [name] is a target of: `viant_ios` and `viant_macos` are `viant`.
  String get appName => name.replaceFirst(RegExp(r'_(macos|ios)$'), '');

  bool get isDeployable => platforms.isNotEmpty;

  /// False for a project with no database to back up.
  bool get isBackupOverdue => syncDatabaseBackup?.isOverdue ?? false;

  bool supports(DeployPlatform platform) => platforms.contains(platform);

  DateTime? lastDeployedAtFor(DeployPlatform platform) =>
      lastDeployedAt[platform];

  DeploySourceStatus sourceStatusFor(DeployPlatform platform) =>
      sourceStatus[platform] ?? DeploySourceStatus.unevaluated;

  bool get hasChangedSources => changedPlatforms.isNotEmpty;

  Iterable<DeployPlatform> get changedPlatforms => platforms.where(
    (platform) => sourceStatusFor(platform) == DeploySourceStatus.changed,
  );

  WorkbenchProject withSuccessfulDeploy({
    required DeployPlatform platform,
    required DateTime deployedAt,
  }) {
    return copyWith(
      lastDeployedAt: {...lastDeployedAt, platform: deployedAt},
      sourceStatus: {...sourceStatus, platform: DeploySourceStatus.unchanged},
      failedDeploys: failedDeploys.difference({platform}),
    );
  }

  WorkbenchProject copyWith({
    Map<DeployPlatform, DateTime?>? lastDeployedAt,
    Map<DeployPlatform, DeploySourceStatus>? sourceStatus,
    Set<DeployPlatform>? failedDeploys,
    Uint8List? iconPngBytes,
  }) {
    return WorkbenchProject(
      projectId: projectId,
      name: name,
      path: path,
      platforms: platforms,
      lastDeployedAt: lastDeployedAt ?? this.lastDeployedAt,
      sourceStatus: sourceStatus ?? this.sourceStatus,
      failedDeploys: failedDeploys ?? this.failedDeploys,
      iconPngBytes: iconPngBytes ?? this.iconPngBytes,
      syncDatabaseBackup: syncDatabaseBackup,
    );
  }

  factory fromJson(Map<String, dynamic> json) {
    final platformNames = json['platforms'] as List<dynamic>?;
    final platforms = platformNames == null
        ? {DeployPlatform.ios}
        : platformNames
              .map((name) => DeployPlatform.fromName(name as String))
              .toSet();
    final lastDeployedJson =
        json['lastDeployedAt'] as Map<String, dynamic>? ?? const {};
    final lastDeployedAt = <DeployPlatform, DateTime?>{
      for (final platform in platforms)
        platform: _parseOptionalDateTime(lastDeployedJson[platform.name]),
    };
    final sourceStatusJson =
        json['sourceStatus'] as Map<String, dynamic>? ?? const {};
    final sourceStatus = <DeployPlatform, DeploySourceStatus>{
      for (final platform in platforms)
        if (sourceStatusJson[platform.name] is String)
          platform: DeploySourceStatus.fromName(
            sourceStatusJson[platform.name] as String,
          ),
    };
    final iconBase64 = json['iconPngBase64'] as String?;
    final syncDatabaseBackupJson =
        json['syncDatabaseBackup'] as Map<String, dynamic>?;
    return WorkbenchProject(
      projectId: json['projectId'] as String,
      name: json['name'] as String,
      path: json['path'] as String,
      platforms: platforms,
      lastDeployedAt: lastDeployedAt,
      sourceStatus: sourceStatus,
      failedDeploys: {
        for (final name in json['failedDeploys'] as List<dynamic>? ?? const [])
          DeployPlatform.fromName(name as String),
      },
      iconPngBytes: iconBase64 == null || iconBase64.isEmpty
          ? null
          : base64Decode(iconBase64),
      syncDatabaseBackup: syncDatabaseBackupJson == null
          ? null
          : SyncDatabaseBackup.fromJson(syncDatabaseBackupJson),
    );
  }

  Map<String, dynamic> toJson() => {
    'projectId': projectId,
    'name': name,
    'path': path,
    'platforms': platforms.map((platform) => platform.name).toList(),
    'lastDeployedAt': {
      for (final entry in lastDeployedAt.entries)
        if (entry.value != null) entry.key.name: entry.value!.toIso8601String(),
    },
    'sourceStatus': {
      for (final entry in sourceStatus.entries)
        if (entry.value.isEvaluated) entry.key.name: entry.value.name,
    },
    if (failedDeploys.isNotEmpty)
      'failedDeploys': [for (final platform in failedDeploys) platform.name],
    if (iconPngBytes != null) 'iconPngBase64': base64Encode(iconPngBytes!),
    if (syncDatabaseBackup != null)
      'syncDatabaseBackup': syncDatabaseBackup!.toJson(),
  };

  static DateTime? _parseOptionalDateTime(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return DateTime.tryParse(value);
  }
}

extension SyncAppIcons on Iterable<WorkbenchProject> {
  /// Launcher icons by sync app, which is also its database's name; null for an
  /// app without one. Projects that share a database, such as the Viant apps,
  /// share the last one's icon.
  Map<String, Uint8List?> get iconsBySyncApp {
    final icons = <String, Uint8List?>{};
    for (final project in this) {
      final String? syncApp = project.syncDatabaseBackup?.databaseName;
      if (syncApp == null) continue;
      icons[syncApp] = project.iconPngBytes ?? icons[syncApp];
    }
    return icons;
  }
}
