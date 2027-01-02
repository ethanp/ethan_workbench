import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ethan_utils/headless.dart';
import 'package:path/path.dart' as path;

import 'claude_plan_limits.dart';

const _log = ELogger('ClaudeLimits');

/// Claude's plan limits as last read, kept in [stateFile]. The daemon's one
/// instance owns that file.
class ClaudeLimitsReader({
  required final File stateFile,

  /// What `claude -p /usage` prints.
  required final Future<String> Function() readUsage,
}) {
  /// A reading holds this long before the limits are read again.
  static const _holdsFor = Duration(minutes: 15);

  /// A read takes some seconds; past this it hangs.
  static const _readsWithin = Duration(seconds: 60);

  factory onThisMac({required String folder}) => ClaudeLimitsReader(
    stateFile: File(path.join(folder, 'claude_limits.json')),
    readUsage: () => _askClaude(folder),
  );

  late ClaudePlanLimits? _latest = stateFile.existsSync()
      ? ClaudePlanLimits.fromJson(
          jsonDecode(stateFile.readAsStringSync()) as Map<String, dynamic>,
        )
      : null;
  Future<void>? _reading;

  /// Null until they were first read.
  ClaudePlanLimits? get latest => _latest;

  /// Reads them again unless the last reading is recent. Keeps the old one when
  /// they cannot be read. Calls made meanwhile share the read.
  Future<void> refresh(DateTime now) {
    final DateTime? readAt = _latest?.readAt;
    if (readAt != null && now.difference(readAt) < _holdsFor) {
      return Future.value();
    }
    return _reading ??= _read(now).whenComplete(() => _reading = null);
  }

  Future<void> _read(DateTime now) async {
    try {
      final ClaudePlanLimits? limits = ClaudePlanLimits.parse(
        await readUsage(),
        now: now,
      );
      if (limits == null) {
        _log.warn('Claude did not state its plan limits');
        return;
      }
      _latest = limits;
      stateFile.parent.createSync(recursive: true);
      stateFile.writeAsStringSync(jsonEncode(limits.toJson()));
    } on Exception catch (error, stackTrace) {
      _log.warn('Could not read the plan limits', error, stackTrace);
    }
  }

  /// Why the limits, as last read, leave no room for work the factory starts
  /// itself; null when they do.
  String? holdReason(DateTime now) {
    final ClaudePlanLimits? limits = _latest;
    if (limits == null || now.difference(limits.readAt) >= _holdsFor) {
      return "Claude's plan limits could not be read.";
    }
    return limits.reasonToWait(now);
  }

  /// `/usage` is answered by the CLI itself, so it costs no tokens. It saves no
  /// session and loads no settings, hooks or MCP servers.
  static Future<String> _askClaude(String folder) async {
    final installed = File(
      path.join(Platform.environment['HOME']!, '.local', 'bin', 'claude'),
    );
    final Process claude = await Process.start(
      installed.existsSync() ? installed.path : 'claude',
      [
        '-p',
        '/usage',
        '--output-format',
        'json',
        '--no-session-persistence',
        '--strict-mcp-config',
        '--setting-sources',
        '',
      ],
      workingDirectory: folder,
    );
    await claude.stdin.close();
    final Future<String> printed = claude.stdout.transform(utf8.decoder).join();
    unawaited(claude.stderr.drain<void>());
    final int exitCode = await claude.exitCode.timeout(
      _readsWithin,
      onTimeout: () {
        claude.kill();
        return claude.exitCode;
      },
    );
    if (exitCode != 0) {
      throw ProcessException('claude', ['/usage'], await printed, exitCode);
    }
    return (jsonDecode(await printed) as Map<String, dynamic>)['result']
        as String;
  }
}
