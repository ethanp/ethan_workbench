import 'dart:io';

import 'package:path/path.dart' as path;

import '../deploy/deploy_platform.dart';
import 'project_app_icon.dart';
import '../backups/mac_backups_folder.dart';
import 'workbench_project.dart';

/// Discovers pubspec projects under configured Flutter roots, plus the
/// workspace repos beside each root (see [_addWorkspaceRepos]).
class const ProjectCatalog({
  required final List<String> flutterRoots,

  required final MacBackupsFolder macBackupsFolder,
}) {
  static const _skipDirectoryNames = {
    '.',
    '..',
    '.git',
    '.dart_tool',
    'build',
    'ios',
    'macos',
    'android',
    'linux',
    'windows',
    'web',
    'node_modules',
    'Pods',
    '.idea',
    '.vscode',
  };

  Future<List<WorkbenchProject>> listProjects() async {
    final discoveredProjects = <WorkbenchProject>[];
    final seenPaths = <String>{};

    for (final flutterRoot in flutterRoots) {
      final rootDirectory = Directory(flutterRoot);
      if (!await rootDirectory.exists()) continue;
      await _scanDirectory(
        directory: rootDirectory,
        flutterRoot: rootDirectory.absolute.path,
        depth: 0,
        discoveredProjects: discoveredProjects,
        seenPaths: seenPaths,
      );
      await _addWorkspaceRepos(
        flutterRoot: rootDirectory.absolute.path,
        discoveredProjects: discoveredProjects,
        seenPaths: seenPaths,
      );
    }

    discoveredProjects.sort(
      (left, right) =>
          left.name.toLowerCase().compareTo(right.name.toLowerCase()),
    );
    return discoveredProjects;
  }

  Future<void> _scanDirectory({
    required Directory directory,
    required String flutterRoot,
    required int depth,
    required List<WorkbenchProject> discoveredProjects,
    required Set<String> seenPaths,
  }) async {
    if (depth > 5) return;

    final directoryName = path.basename(directory.path);
    if (depth > 0 && _skipDirectoryNames.contains(directoryName)) return;

    final pubspecFile = File(path.join(directory.path, 'pubspec.yaml'));
    if (await pubspecFile.exists()) {
      final platforms = <DeployPlatform>{};
      if (await Directory(path.join(directory.path, 'ios')).exists()) {
        platforms.add(DeployPlatform.ios);
      }
      if (await Directory(path.join(directory.path, 'macos')).exists()) {
        platforms.add(DeployPlatform.macos);
      }
      final absolutePath = directory.absolute.path;
      if (seenPaths.add(absolutePath)) {
        final relativePath = path.relative(absolutePath, from: flutterRoot);
        final projectId = relativePath.split(path.separator).join('/');
        discoveredProjects.add(
          WorkbenchProject(
            projectId: projectId,
            name: directoryName,
            path: absolutePath,
            platforms: platforms,
            lastDeployedAt: await _lastDeployedAt(
              projectPath: absolutePath,
              platforms: platforms,
            ),
            iconPngBytes: await ProjectAppIcon.loadPngBytes(absolutePath),
            // Every project under a sync app's folder shares its database, so
            // `viant/apps/viant_ios` and `viant/apps/viant_macos` both show
            // `viant`.
            syncDatabaseBackup: await macBackupsFolder.backupOfSyncApp(
              projectId.split('/').first,
              flutterRoot: flutterRoot,
            ),
          ),
        );
      }
      return;
    }

    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! Directory) continue;
      await _scanDirectory(
        directory: entity,
        flutterRoot: flutterRoot,
        depth: depth + 1,
        discoveredProjects: discoveredProjects,
        seenPaths: seenPaths,
      );
    }
  }

  /// Every git checkout directly in the Flutter root's parent (the workspace:
  /// `infra/`, `agent-rules/`, ...) becomes a source-only project with no
  /// platforms, even one holding a pubspec, so Workbench shows its SOURCE
  /// column but never deploys or runs it. Its id is the folder name.
  Future<void> _addWorkspaceRepos({
    required String flutterRoot,
    required List<WorkbenchProject> discoveredProjects,
    required Set<String> seenPaths,
  }) async {
    final workspaceDirectory = Directory(path.dirname(flutterRoot));
    await for (final entity in workspaceDirectory.list(followLinks: false)) {
      if (entity is! Directory) continue;
      final String repoName = path.basename(entity.path);
      if (repoName.startsWith('.')) continue;
      final String repoPath = path.normalize(entity.absolute.path);
      if (path.equals(repoPath, flutterRoot)) continue;
      final gitMarker = path.join(repoPath, '.git');
      if (!await Directory(gitMarker).exists() &&
          !await File(gitMarker).exists()) {
        continue;
      }
      if (!seenPaths.add(repoPath)) continue;
      discoveredProjects.add(
        WorkbenchProject(
          projectId: repoName,
          name: repoName,
          path: repoPath,
          platforms: const {},
        ),
      );
    }
  }

  Future<Map<DeployPlatform, DateTime?>> _lastDeployedAt({
    required String projectPath,
    required Set<DeployPlatform> platforms,
  }) async {
    final lastDeployedAt = <DeployPlatform, DateTime?>{};
    for (final platform in platforms) {
      final hashFile = File(
        path.join(projectPath, '.deploy_${platform.name}_hash'),
      );
      if (!await hashFile.exists()) {
        lastDeployedAt[platform] = null;
        continue;
      }
      lastDeployedAt[platform] = await hashFile.lastModified();
    }
    return lastDeployedAt;
  }
}
