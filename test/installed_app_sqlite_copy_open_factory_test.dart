import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:powersync/sqlite_async.dart';
import 'package:workbench/sync/installed_app_sqlite_copy_open_factory.dart';

const _installedApp = '/Applications/workbench.app';

/// The files the process has loaded as a SQLite, one entry per loaded copy.
List<String> _loadedSqliteLibraries() {
  final process = DynamicLibrary.process();
  final int Function() imageCount = process
      .lookupFunction<Uint32 Function(), int Function()>('_dyld_image_count');
  final Pointer<Utf8> Function(int) imageName = process
      .lookupFunction<
        Pointer<Utf8> Function(Uint32),
        Pointer<Utf8> Function(int)
      >('_dyld_get_image_name');
  return [
    for (var index = 0; index < imageCount(); index++)
      if (imageName(index).toDartString().endsWith('/CSQLite'))
        imageName(index).toDartString(),
  ];
}

/// Puts new files at the fake app's library paths, as an install does.
void _install(Directory app) {
  if (app.existsSync()) app.renameSync('${app.path}.replaced');
  for (final library in ['CSQLite', 'powersync-sqlite-core']) {
    final framework = 'Contents/Frameworks/$library.framework';
    Directory('${app.path}/$framework').createSync(recursive: true);
    File(
      '$_installedApp/$framework/$library',
    ).copySync('${app.path}/$framework/$library');
  }
}

Future<void> _openInConnectionIsolate(
  InstalledAppSqliteCopyOpenFactory factory,
) => Isolate.run(() {
  factory
      .open(const SqliteOpenOptions(primaryConnection: true, readOnly: false))
      .dispose();
});

void main() {
  test(
    'connections opened after an install load no second SQLite',
    () async {
      final scratch = Directory.systemTemp.createTempSync('sqlite_copy');
      addTearDown(() => scratch.deleteSync(recursive: true));
      final app = Directory('${scratch.path}/workbench.app');
      _install(app);
      final leftByEarlierDaemon = Directory('${scratch.path}/daemon_sqlite/1')
        ..createSync(recursive: true);

      final factory = InstalledAppSqliteCopyOpenFactory(
        path: '${scratch.path}/ledger.db',
        copiesRootPath: '${scratch.path}/daemon_sqlite',
        installedAppPath: app.path,
      );
      await _openInConnectionIsolate(factory);
      _install(app);
      await _openInConnectionIsolate(factory);

      expect(_loadedSqliteLibraries(), hasLength(1));
      expect(leftByEarlierDaemon.existsSync(), isFalse);
    },
    skip: Directory(_installedApp).existsSync()
        ? false
        : 'needs the SQLite libraries of an installed workbench',
  );
}
