import 'package:ethan_workbench/run/run_log_noise_filter.dart';
import 'package:ethan_workbench/tooling/build_log_chatter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const macosBuildOutput =
      'Resolving dependencies...\n'
      'Downloading packages...\n'
      '  cli_util 0.4.2 (0.6.1 available)\n'
      '  jni_flutter 1.0.4+1 (1.1.0 available)\n'
      '! powersync 1.16.2 (overridden) (2.6.2 available)\n'
      '  powersync_flutter_libs 0.4.15+1 (0.5.0+eol available)\n'
      '> http 1.5.0 (was 1.4.0)\n'
      'Got dependencies!\n'
      '17 packages have newer versions incompatible with dependency constraints.\n'
      'Try `flutter pub outdated` for more information.\n'
      'Building macOS application...                                   \n'
      'warning: invalid character in Bundle Identifier. This string must be a '
      'uniform type identifier (UTI) that contains only alphanumeric '
      '(A-Z,a-z,0-9), hyphen (-), and period (.) characters. (in target '
      "'Runner' from project 'Runner')\n"
      '/Users/Ethan/code/stock_compare/macos/Runner.xcodeproj: Runner: ld: '
      'warning: address=0x4EBB points before section(22) start and the target '
      "atom is ambiguous, candidates: 'anon-668' (/Users/Ethan/code/"
      'stock_compare/build/macos/Build/Products/Profile/connectivity_plus.o)\n'
      '2026-11-23 00:04:48.407 xcodebuild[65116:1518231] [MT] '
      'IDESchemeActionsInvocationRecord: Device <IDEOSXSupportCore.'
      'IDEMacPlaceholder: 0x76c3a01400 (Any Mac | undefined_arch)> is missing '
      'operatingSystemVersion, operatingSystemVersionWithBuildNumber.\n'
      'lib/main.dart:12:3: Error: Expected a declaration.\n';

  const shownBuildOutput =
      '> http 1.5.0 (was 1.4.0)\n'
      'Got dependencies!\n'
      'Building macOS application...                                   \n'
      'lib/main.dart:12:3: Error: Expected a declaration.\n';

  test('deploy log keeps dependency changes and errors, drops chatter', () {
    final shownLines = macosBuildOutput
        .split('\n')
        .where((line) => line.isNotEmpty && !BuildLogChatter.covers(line))
        .map((line) => '$line\n')
        .join();
    expect(shownLines, shownBuildOutput);
  });

  test('run log drops the same chatter, split across chunks at any byte', () {
    for (var split = 1; split < macosBuildOutput.length; split++) {
      final filter = RunLogNoiseFilter();
      final shown =
          filter.meaningfulText(macosBuildOutput.substring(0, split)) +
          filter.meaningfulText(macosBuildOutput.substring(split));
      expect(shown, shownBuildOutput);
    }
  });
}
