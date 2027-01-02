import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'exclusive_file_lock.dart';

/// The migrations and server deploys that landed changes still need, each with
/// the apps that may not deploy until it has succeeded. Kept on disk, a file a
/// landing, so that the release train, finishers and the daemon read the same,
/// also after a restart.
///
/// A step is a migration, by its path under [codeRoot], [serverDeploy] or
/// [bankPullDeploy]. No app waits for the last, which only a daily job uses. A
/// migration is owed only while its file is in the checkout: before it lands
/// there is nothing to wait for, and one taken out again never will be applied.
/// One that has run is not run again until it lands again, whichever change it
/// ran for, as applying a migration twice can fail.
class OwedServerSteps(
  /// `Active/`.
  final String codeRoot,
) {
  static const serverDeploy = 'server';
  static const bankPullDeploy = 'bank pull';

  /// What the bank pull's deploy script sends to the home server, less what it
  /// leaves out and what the job cannot use. Everything else counts:
  /// shipping once too often is harmless, and a file wrongly left out would keep
  /// the job on old code.
  static final _bankPullSource = RegExp(
    r'^Flutter/(finances|ethan_sync|ethan_ui|ethan_utils)/'
    r'(?!(test|docs|db|ios|macos|screenshots|amazon_order_reader)/)'
    r'(?!.*\.md$)',
  );

  /// What the home server's feedback service is built from, in Workbench. A test
  /// holds it to what the service imports.
  static const _serverSources = [
    'bin/feedback_service.dart',
    'feedback_service/Dockerfile',
    'feedback_service/build-server.sh',
    'lib/backups/backup_problem_labels.dart',
    'lib/claude_limits/claude_plan_limits.dart',
    'lib/dashboard/dashboard_report.dart',
    'lib/feedback/design_first_step.dart',
    'lib/feedback/feedback_review.dart',
    'lib/feedback/feedback_status.dart',
    'lib/feedback/session_progress.dart',
    'lib/feedback/update_turn.dart',
    'lib/feedback_service/campaign.dart',
    'lib/feedback_service/random_id.dart',
    'lib/feedback_service/server/',
    'lib/feedback_service/session_contract.dart',
    'lib/feedback_service/uml_diagram.dart',
    'lib/feedback_service/win_design.dart',
    'lib/mac_link/mac_link_frame.dart',
    'lib/mac_link/mac_link_outlet.dart',
    'lib/mac_link/mac_link_socket.dart',
    'lib/mac_link/mac_relay.dart',
    'lib/session_bays/',
    'lib/version_skew/known_names.dart',
    'lib/version_skew/workbench_version.dart',
    'scripts/source-version',
  ];
  static final _migration = RegExp(r'^Flutter/([^/]+)/db/migrations/.+\.sql$');

  String get _folder =>
      path.join(codeRoot, '.feedback_copies/.release_train/owed_server_steps');

  /// What [files] need of the home server: migrations in the order of their
  /// numbers, then the server deploy, then the bank pull's.
  static List<String> _neededFor(Iterable<String> files) => [
    ...files.where(isMigration).toList()..sort(),
    if (files.any(isServerFile)) serverDeploy,
    if (files.any(isBankPullFile)) bankPullDeploy,
  ];

  static bool isMigration(String file) => _migration.hasMatch(file);

  /// What runs in the home server's containers.
  static bool isServerFile(String file) =>
      file.startsWith('infra/') ||
      _serverSources.any(
        (source) => source.endsWith('/')
            ? file.startsWith('Flutter/workbench/$source')
            : file == 'Flutter/workbench/$source',
      );

  /// What the home server's daily bank pull is built from.
  static bool isBankPullFile(String file) => _bankPullSource.hasMatch(file);

  /// Notes what a landing of [files] will owe, holding [apps] until it is done.
  /// Call it before landing, so that main never has a change without its hold.
  /// Null when nothing is owed; otherwise what [forget] takes.
  String? record({
    required Iterable<String> files,
    required Iterable<String> apps,
  }) {
    final List<String> steps = _neededFor(files);
    if (steps.isEmpty) return null;
    Directory(_folder).createSync(recursive: true);
    for (final migration in steps.where(isMigration)) {
      final marker = _appliedMarker(migration);
      if (marker.existsSync()) marker.deleteSync();
    }
    final String recordFile = path.join(
      _folder,
      '${DateTime.now().microsecondsSinceEpoch}-$pid.json',
    );
    _write(recordFile, steps: steps, apps: {...apps});
    return recordFile;
  }

  /// For a landing that did not happen.
  void forget(String recordFile) {
    final file = File(recordFile);
    if (file.existsSync()) file.deleteSync();
  }

  /// The step the app must wait for before it deploys, or null.
  String? holding(String appId) => _records()
      .where((record) => record.holds(appId))
      .expand((record) => record.steps)
      .where((step) => step != bankPullDeploy && _isStillOwed(step))
      .firstOrNull;

  /// How a step reads after "Waiting for".
  static String described(String step) => step == serverDeploy
      ? 'the server deploy to succeed'
      : 'the migration $step to succeed';

  /// Runs what [files] need and what is still owed that holds any of [apps] or
  /// an app whose code is among [files], migrations first. A step stays owed until
  /// it has succeeded, so what
  /// [migrate], [deployServer] or [deployBankPull] throws is thrown on with it
  /// and the rest still owed. One caller at a time: another waits, and runs what
  /// it still needs, so every step must be safe to repeat.
  Future<void> settle({
    required Iterable<String> files,
    required Iterable<String> apps,
    required Future<void> Function(String migrationPath) migrate,
    required Future<void> Function() deployServer,
    required Future<void> Function() deployBankPull,
  }) async {
    Directory(_folder).createSync(recursive: true);
    final lock = await ExclusiveFileLock.take(path.join(_folder, 'lock'));
    try {
      final Set<String> needed = {
        ..._neededFor(files),
        for (final record in _records())
          if (apps.any(record.holds) ||
              record.apps.any(
                (app) => files.any((file) => file.startsWith('Flutter/$app/')),
              ))
            ...record.steps,
      };
      final List<String> inOrder = [
        ...needed.where(isMigration).toList()..sort(),
        if (needed.contains(serverDeploy)) serverDeploy,
        if (needed.contains(bankPullDeploy)) bankPullDeploy,
      ];
      for (final step in inOrder.where(_isStillOwed)) {
        // Those there before it ran: it may not cover what lands meanwhile.
        final List<_Record> covered = [
          for (final record in _records())
            if (record.steps.contains(step)) record,
        ];
        await switch (step) {
          serverDeploy => deployServer(),
          bankPullDeploy => deployBankPull(),
          _ => migrate(step),
        };
        if (isMigration(step)) {
          _appliedMarker(step).createSync(recursive: true);
        }
        for (final record in covered) {
          final List<String> left = [
            for (final each in record.steps)
              if (each != step) each,
          ];
          if (left.isEmpty) {
            forget(record.file);
          } else {
            _write(record.file, steps: left, apps: record.apps);
          }
        }
      }
    } finally {
      await lock.release();
    }
  }

  File _appliedMarker(String migrationPath) =>
      File(path.join(_folder, 'applied', migrationPath.replaceAll('/', '__')));

  bool _isStillOwed(String step) =>
      !isMigration(step) ||
      File(path.join(codeRoot, step)).existsSync() &&
          !_appliedMarker(step).existsSync();

  List<_Record> _records() {
    final folder = Directory(_folder);
    if (!folder.existsSync()) return const [];
    return [
      for (final file
          in folder.listSync().whereType<File>().toList()
            ..sort((first, second) => first.path.compareTo(second.path)))
        if (file.path.endsWith('.json')) ?_Record.read(file.path),
    ];
  }

  /// Whole or not at all, so that a reader never finds half a record.
  static void _write(
    String recordFile, {
    required List<String> steps,
    required Set<String> apps,
  }) {
    File('$recordFile.writing')
      ..writeAsStringSync(
        jsonEncode({
          'steps': steps,
          'apps': [...apps],
        }),
      )
      ..renameSync(recordFile);
  }
}

class const _Record({
  required final String file,
  required final List<String> steps,
  required final Set<String> apps,
}) {
  /// Null when it was removed since it was listed.
  static _Record? read(String file) {
    try {
      final json =
          jsonDecode(File(file).readAsStringSync()) as Map<String, dynamic>;
      return _Record(
        file: file,
        steps: (json['steps'] as List<dynamic>).cast<String>(),
        apps: (json['apps'] as List<dynamic>).cast<String>().toSet(),
      );
    } on PathNotFoundException {
      return null;
    }
  }

  /// Whether the app depends on these steps: the landing reaches it, or one of
  /// the migrations is for its database.
  bool holds(String appId) =>
      apps.contains(appId) ||
      steps.any((step) {
        final String? folder = OwedServerSteps._migration
            .firstMatch(step)
            ?.group(1);
        return folder != null &&
            (appId == folder || appId.startsWith('$folder/'));
      });
}
