import 'package:ethan_workbench/run/run_log_noise_filter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const meSimBuildOutput =
      'Running Xcode build...                                          \n'
      '-[WFIsolatedShortcutRunner init] Taking sandbox extensions for execution\n'
      '-[WFIsolatedShortcutRunner init]_block_invoke Sandbox extensions acquired\n'
      'Indexing for request: <WFToolKitIndexingRequest: 0x106d8c320>, '
      'changeset: .partial(updatedCount: 1 removedCount: 4)\n'
      'Indexed: 0\n'
      'Errored: 0\n'
      'Skipped: [:]\n'
      'Finished in 0.898751s\n'
      '-[WFIsolatedShortcutRunner unaliveProcess] Releasing sandbox extensions\n'
      'Xcode build done.                                           12.3s\n';

  const appWarningWithStackTrace =
      'Reloaded 3 of 1200 libraries in 650ms.\n'
      'flutter: [18:32:17.56|WARN|ActiveDeployWatch] refresh failed\n'
      'flutter:   error: ClientException: Connection reset by peer, '
      'uri=http://127.0.0.1:8787/jobs/active\n'
      'flutter:   #0      IOClient.send (package:http/src/io_client.dart:229:7)\n'
      'flutter: <asynchronous suspension>\n'
      'flutter: #1      DeployServerClient.fetchActiveJob '
      '(package:ethan_workbench/phone/deploy_http_client.dart:182:22)\n'
      'flutter: <asynchronous suspension>\n'
      'flutter: \n';

  const macosRunStartAndReload =
      'Launching lib/main.dart on macOS in debug mode...\n'
      'Building macOS application...                                   \n'
      '\u2713 Built build/macos/Build/Products/Debug/spend_trends.app\n'
      '[IMPORTANT:flutter/shell/platform/embedder/'
      'embedder_surface_metal_impeller.mm(53)] Using the Impeller rendering '
      'backend (MetalSDF).\n'
      'Syncing files to device macOS...                                   118ms\n'
      '\n'
      'Flutter run key commands.\n'
      'r Hot reload. \u{1F525}\u{1F525}\u{1F525}\n'
      'R Hot restart.\n'
      'h List all available interactive commands.\n'
      'd Detach (terminate "flutter run" but leave application running).\n'
      'c Clear the screen\n'
      'q Quit (terminate the application on the device).\n'
      '\n'
      'A Dart VM Service on macOS is available at: '
      'http://127.0.0.1:53671/9K-yK_2kflQ=/\n'
      'The Flutter DevTools debugger and profiler on macOS is available at: '
      'http://127.0.0.1:53671/9K-yK_2kflQ=/devtools/'
      '?uri=ws://127.0.0.1:53671/9K-yK_2kflQ=/ws\n'
      'flutter: [09:12:01.10|WARN|Sync] upload failed\n'
      'flutter: \n'
      'Performing hot reload...\n'
      'Syncing files to device macOS...                                   90ms\n'
      'Reloaded 3 of 1200 libraries in 650ms.\n';

  group('RunLogNoiseFilter', () {
    test('keeps the build result, reloads, and app logs of a run', () {
      const shownRun =
          'Building macOS application...                                   \n'
          '\u2713 Built build/macos/Build/Products/Debug/spend_trends.app\n'
          '[09:12:01.10|WARN|Sync] upload failed\n'
          '\n'
          'Performing hot reload...\n'
          'Reloaded 3 of 1200 libraries in 650ms.\n';
      expect(
        RunLogNoiseFilter().meaningfulText(macosRunStartAndReload),
        shownRun,
      );
      for (var split = 1; split < macosRunStartAndReload.length; split++) {
        final filter = RunLogNoiseFilter();
        expect(
          filter.meaningfulText(macosRunStartAndReload.substring(0, split)) +
              filter.meaningfulText(macosRunStartAndReload.substring(split)),
          shownRun,
        );
      }
    });

    test('reads an app warning as one block with frames under it', () {
      expect(
        RunLogNoiseFilter().meaningfulText(appWarningWithStackTrace),
        'Reloaded 3 of 1200 libraries in 650ms.\n'
        '[18:32:17.56|WARN|ActiveDeployWatch] refresh failed\n'
        '  error: ClientException: Connection reset by peer, '
        'uri=http://127.0.0.1:8787/jobs/active\n'
        '  #0 IOClient.send (package:http/src/io_client.dart:229:7)\n'
        '  #1 DeployServerClient.fetchActiveJob '
        '(package:ethan_workbench/phone/deploy_http_client.dart:182:22)\n'
        '\n',
      );
    });

    test('tidies an app warning split across chunks at any byte', () {
      for (var split = 1; split < appWarningWithStackTrace.length; split++) {
        final filter = RunLogNoiseFilter();
        final shown =
            filter.meaningfulText(
              appWarningWithStackTrace.substring(0, split),
            ) +
            filter.meaningfulText(appWarningWithStackTrace.substring(split));
        expect(
          shown,
          RunLogNoiseFilter().meaningfulText(appWarningWithStackTrace),
        );
      }
    });

    test('drops Shortcuts sandbox and clean App Intents indexing lines', () {
      expect(
        RunLogNoiseFilter().meaningfulText(meSimBuildOutput),
        'Running Xcode build...                                          \n'
        'Xcode build done.                                           12.3s\n',
      );
    });

    test('drops the simulator frame-time clamping warning at any split', () {
      const frameTimeWarnings =
          'Reloaded 1 of 900 libraries in 400ms.\n'
          '[ERROR:flutter/lib/ui/window/platform_configuration.cc(475)] '
          'Reported frame time is older than the last one; clamping. '
          '102973516313 < 102973518913 ~= 2600\n'
          '[ERROR:flutter/lib/ui/window/platform_configuration.cc(475)] '
          'Reported frame time is older than the last one; clamping. '
          '102976416313 < 102976417489 ~= 1176\n';
      const shown = 'Reloaded 1 of 900 libraries in 400ms.\n';
      for (var split = 0; split <= frameTimeWarnings.length; split++) {
        final filter = RunLogNoiseFilter();
        expect(
          filter.meaningfulText(frameTimeWarnings.substring(0, split)) +
              filter.meaningfulText(frameTimeWarnings.substring(split)),
          shown,
        );
      }
    });

    test('drops noise split across chunks at any byte', () {
      for (var split = 1; split < meSimBuildOutput.length; split++) {
        final filter = RunLogNoiseFilter();
        final shown =
            filter.meaningfulText(meSimBuildOutput.substring(0, split)) +
            filter.meaningfulText(meSimBuildOutput.substring(split));
        expect(shown, RunLogNoiseFilter().meaningfulText(meSimBuildOutput));
      }
    });

    test('summarizes App Intents indexing that errored', () {
      expect(
        RunLogNoiseFilter().meaningfulText(
          'Indexing for request: <WFToolKitIndexingRequest: 0x1>\n'
          'Indexed: 3\n'
          'Errored: 2\n'
          'Skipped: [:]\n'
          'Finished in 1.5s\n',
        ),
        'App Intents indexing: 2 errored (1.5s)\n',
      );
    });

    test('shows a prompt without waiting for its newline', () {
      expect(
        RunLogNoiseFilter().meaningfulText('Running Xcode build...'),
        'Running Xcode build...',
      );
    });
  });
}
