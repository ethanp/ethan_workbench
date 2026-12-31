/// Folders only a Flutter plugin can name. A plain Dart program runs on the
/// Mac, which finds its own from `HOME`.
library;

export 'platform_folders_without_plugins.dart'
    if (dart.library.ui) 'platform_folders_from_plugins.dart';
