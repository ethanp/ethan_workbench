import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<Directory> appDocumentsDirectory() => getApplicationDocumentsDirectory();

Future<Directory> appSupportDirectory() => getApplicationSupportDirectory();
