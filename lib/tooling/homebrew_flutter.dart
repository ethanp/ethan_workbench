/// The Homebrew Flutter SDK (`brew install --cask flutter`).
class HomebrewFlutter() {
  static const binDirectory = '/opt/homebrew/share/flutter/bin';

  /// Start Flutter by this path, never as `flutter`. Dart looks a bare name up
  /// on this process's own PATH, not the one passed to the child, and an app
  /// opened from Finder or the Dock has no Homebrew on its PATH.
  static const executable = '$binDirectory/flutter';
}
