import 'dart:io';

Future<Directory> appDocumentsDirectory() async =>
    throw UnsupportedError('Only the app can ask for its Documents folder');

Future<Directory> appSupportDirectory() async => throw UnsupportedError(
  'Only the app can ask for its Application Support folder',
);
