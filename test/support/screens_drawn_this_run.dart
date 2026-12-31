import 'package:ethan_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Screens a test repeats over, listed with the phone first.
extension ScreensDrawnThisRun on List<(String, EScreenFixture)> {
  /// Every screen when pictures are being written (`--update-goldens`),
  /// otherwise only the phone.
  List<(String, EScreenFixture)> get drawnThisRun =>
      autoUpdateGoldenFiles ? this : sublist(0, 1);
}
