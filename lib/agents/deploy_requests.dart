import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ethan_utils/ethan_utils.dart';
import 'package:path/path.dart' as path;

import '../workbench_state/workbench_state_folder.dart';

const _log = ELogger('DeployRequests');

/// When each session last asked to ship something.
///
/// Asking says that what it changed there is done, though its turn goes on: it
/// may be waiting for this very deploy. Without this, two sessions that both
/// ask to deploy an app would wait for each other for good.
///
/// Kept on disk, since the daemon restarts whenever Workbench is installed.
class DeployRequests({
  /// Null keeps them in memory only.
  final Future<File> Function()? _file,
  final DateTime Function() _now = DateTime.now,
}) {
  static Future<File> fileOnThisMac() async => File(
    path.join(
      (await WorkbenchStateFolder.directory()).path,
      'deploy_requests.json',
    ),
  );

  static const _keptFor = Duration(days: 14);

  late final Future<List<_DeployRequest>> _requests = _load();
  Future<void> _lastWrite = Future.value();

  /// Notes that [sessionId] asks now to ship what is in [builtFolders], or
  /// with null, everything it changed.
  Future<void> note(String sessionId, {List<String>? builtFolders}) async {
    final List<_DeployRequest> requests = await _requests;
    final request = _DeployRequest(
      sessionId: sessionId,
      builtFolders: builtFolders,
      askedAt: _now(),
    );
    requests
      ..removeWhere((earlier) => earlier.isRepeatedBy(request))
      ..add(request);
    await (_lastWrite = _lastWrite.then((_) => _save(requests)));
  }

  /// Those of [changeBeganAt] that [sessionId] has asked to ship and has not
  /// touched since.
  Future<List<String>> readyFiles(
    String sessionId,
    Map<String, DateTime> changeBeganAt,
  ) async {
    final List<_DeployRequest> requests = (await _requests).whereL(
      (request) => request.sessionId == sessionId,
    );
    return [
      for (final MapEntry(key: file, value: beganAt) in changeBeganAt.entries)
        if (requests.any(
          (request) =>
              request.includes(file) && !beganAt.isAfter(request.askedAt),
        ))
          file,
    ];
  }

  Future<List<_DeployRequest>> _load() async {
    try {
      final File? file = await _file?.call();
      if (file == null || !await file.exists()) return [];
      final DateTime cutoff = _now().subtract(_keptFor);
      return [
        for (final request
            in jsonDecode(await file.readAsString()) as List<dynamic>)
          _DeployRequest.fromJson(request as Map<String, dynamic>),
      ]..removeWhere((request) => request.askedAt.isBefore(cutoff));
    } catch (error, stackTrace) {
      _log.warn('Could not read earlier requests', error, stackTrace);
      return [];
    }
  }

  Future<void> _save(List<_DeployRequest> requests) async {
    try {
      final File? file = await _file?.call();
      if (file == null) return;
      await file.parent.create(recursive: true);
      await file.writeAsString(
        jsonEncode([for (final request in requests) request.toJson()]),
      );
    } catch (error, stackTrace) {
      _log.warn('Could not save requests', error, stackTrace);
    }
  }
}

class const _DeployRequest({
  required final String sessionId,
  required final List<String>? builtFolders,
  required final DateTime askedAt,
}) {
  factory fromJson(Map<String, dynamic> json) => _DeployRequest(
    sessionId: json['sessionId'] as String,
    builtFolders: (json['builtFolders'] as List<dynamic>?)?.cast<String>(),
    askedAt: DateTime.parse(json['askedAt'] as String),
  );

  Map<String, Object?> toJson() => {
    'sessionId': sessionId,
    'builtFolders': builtFolders,
    'askedAt': askedAt.toIso8601String(),
  };

  bool includes(String file) =>
      builtFolders?.any((folder) => path.isWithin(folder, file)) ?? true;

  bool isRepeatedBy(_DeployRequest later) =>
      sessionId == later.sessionId &&
      builtFolders?.join('\n') == later.builtFolders?.join('\n');
}
