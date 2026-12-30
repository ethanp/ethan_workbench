import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ethan_utils/ethan_utils.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

const _log = ELogger('RememberedSyncApps');

/// The synced apps and their icons as the Mac last listed them, kept on this
/// device so that the phone can show those icons while the Mac is asleep.
class const RememberedSyncApps({
  final Future<Directory> Function() _directory =
      getApplicationSupportDirectory,
}) {
  Future<File> _file() async =>
      File(path.join((await _directory()).path, 'synced_apps.json'));

  /// Icons by app, null for an app without one. Empty before the first
  /// [remember], and when what was kept cannot be read.
  Future<Map<String, Uint8List?>> recall() async {
    try {
      final File file = await _file();
      if (!await file.exists()) return const {};
      final json = jsonDecode(await file.readAsString());
      return {
        for (final MapEntry(key: app, value: icon)
            in (json as Map<String, dynamic>).entries)
          app: icon == null ? null : base64Decode(icon as String),
      };
    } catch (error, stackTrace) {
      _log.warn('Could not read the synced apps', error, stackTrace);
      return const {};
    }
  }

  /// Replaces what was kept. Best effort: the Mac lists them again next time.
  Future<void> remember(Map<String, Uint8List?> iconsByApp) async {
    try {
      final File file = await _file();
      await file.parent.create(recursive: true);
      // Renamed into place, so that closing the app midway leaves the old list.
      final unfinished = File('${file.path}.tmp');
      await unfinished.writeAsString(
        jsonEncode({
          for (final MapEntry(key: app, value: icon) in iconsByApp.entries)
            app: icon == null ? null : base64Encode(icon),
        }),
        flush: true,
      );
      await unfinished.rename(file.path);
    } catch (error, stackTrace) {
      _log.warn('Could not keep the synced apps', error, stackTrace);
    }
  }
}
