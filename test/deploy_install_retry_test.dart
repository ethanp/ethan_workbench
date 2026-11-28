import 'dart:convert';
import 'dart:io';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_workbench/cursor/workbench_cursor_dirs.dart';
import 'package:ethan_workbench/deploy/deploy_cursor_mirror.dart';
import 'package:ethan_workbench/deploy/deploy_install_retry.dart';
import 'package:ethan_workbench/deploy/deploy_install_retry_notice.dart';
import 'package:ethan_workbench/deploy/deploy_job.dart';
import 'package:ethan_workbench/deploy/deploy_platform.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;

const _retriedThenWorked = '''
Starting iOS deploy for viant_ios
✓ Built build/ios/iphoneos/Runner.app (27.1MB)
Installing on iPhone...
Found device: 00008120-000A43891AF8C01E
── Install attempt 1 ──
Installing page.ethanp.viantIos to iPhone (8)...
Uninstalling old version...
Error: Unable to connect to the device over the network: timed out
✗ Install attempt 1 failed (exit 1); retrying in 3s
── Install attempt 2 ──
Installing page.ethanp.viantIos to iPhone (8)...
✓ Deployed to iPhone
''';

const _workedFirstTime = '''
Installing on iPhone...
── Install attempt 1 ──
Installing page.ethanp.viantIos to iPhone (8)...
✓ Deployed to iPhone
''';

void main() {
  group('DeployInstallRetry.allIn', () {
    test('keeps the failed first attempt and not the retry', () {
      final retries = DeployInstallRetry.allIn(_retriedThenWorked);

      expect(retries, hasLength(1));
      expect(retries.single.failedAttempt, 1);
      expect(retries.single.exitStatus, 1);
      expect(retries.single.attemptOutput, contains('timed out'));
      expect(retries.single.attemptOutput, isNot(contains('Deployed')));
      expect(retries.single.reason, contains('Unable to connect'));
    });

    test('finds nothing when the first attempt worked', () {
      expect(DeployInstallRetry.allIn(_workedFirstTime), isEmpty);
    });

    test('an attempt with no output still reports its exit status', () {
      final retries = DeployInstallRetry.allIn(
        '── Install attempt 1 ──\n'
        '✗ Install attempt 1 failed (exit 255); retrying in 3s\n',
      );
      expect(retries.single.reason, 'No output (exit 255)');
    });
  });

  group('mirror', () {
    late Directory fakePackageRoot;
    late Directory originalWorkingDirectory;

    setUp(() async {
      originalWorkingDirectory = Directory.current;
      fakePackageRoot = await Directory.systemTemp.createTemp('install_retry_');
      File(path.join(fakePackageRoot.path, 'pubspec.yaml'))
          .writeAsStringSync('name: ethan_workbench\n');
      Directory.current = fakePackageRoot;
      WorkbenchCursorDirs.resetForTest();
      DeployCursorMirror.resetForTest();
    });

    tearDown(() async {
      DeployCursorMirror.resetForTest();
      Directory.current = originalWorkingDirectory;
      WorkbenchCursorDirs.resetForTest();
      if (await fakePackageRoot.exists()) {
        await fakePackageRoot.delete(recursive: true);
      }
    });

    test(
      'a deploy that succeeded after a retry still keeps the error',
      () async {
        await DeployCursorMirror.finalize(
          _job(_retriedThenWorked, DeployJobStatus.succeeded),
          projectPath: '/tmp/viant_ios',
        );

        final retryLog = File(
          path.join(
            fakePackageRoot.path,
            '.workbench',
            DeployCursorMirror.lastInstallRetryLogFileName,
          ),
        );
        expect(retryLog.existsSync(), isTrue);
        expect(retryLog.readAsStringSync(), contains('timed out'));

        final status = jsonDecode(
          File(
            path.join(
              fakePackageRoot.path,
              '.workbench',
              DeployCursorMirror.statusFileName,
            ),
          ).readAsStringSync(),
        ) as Map<String, dynamic>;
        expect(status['status'], 'succeeded');
        expect(
          (status['installRetry'] as Map<String, dynamic>)['reason'],
          contains('Unable to connect'),
        );
      },
    );

    test(
      'a deploy with no retry writes no retry file or status entry',
      () async {
        await DeployCursorMirror.finalize(
          _job(_workedFirstTime, DeployJobStatus.succeeded),
          projectPath: '/tmp/viant_ios',
        );

        expect(
          File(
            path.join(
              fakePackageRoot.path,
              '.workbench',
              DeployCursorMirror.lastInstallRetryLogFileName,
            ),
          ).existsSync(),
          isFalse,
        );
      },
    );
  });

  group('notice', () {
    Future<void> pumpNotice(WidgetTester tester, DeployJobStatus status) {
      return tester.pumpWidget(
        MaterialApp(
          theme: ETheme.material3Dark,
          home: Scaffold(
            body: DeployInstallRetryNotice(
              retry: DeployInstallRetry.allIn(_retriedThenWorked).single,
              jobStatus: status,
            ),
          ),
        ),
      );
    }

    testWidgets('says what failed and reveals the first attempt on demand', (
      tester,
    ) async {
      await pumpNotice(tester, DeployJobStatus.succeeded);

      expect(find.textContaining('Install needed a retry'), findsOneWidget);
      expect(find.textContaining('The second attempt worked'), findsOneWidget);
      expect(find.textContaining('Unable to connect'), findsOneWidget);
      expect(find.text('Uninstalling old version...'), findsNothing);

      await tester.tap(find.text('Show first attempt output'));
      await tester.pump();

      expect(find.textContaining('Uninstalling old version'), findsOneWidget);
      expect(find.text('Hide first attempt output'), findsOneWidget);
    });

    testWidgets('a failed deploy says the retry failed too', (tester) async {
      await pumpNotice(tester, DeployJobStatus.failed);
      expect(find.textContaining('failed too'), findsOneWidget);
    });
  });
}

DeployJob _job(String log, DeployJobStatus status) => DeployJob(
  jobId: 'job-1',
  projectId: 'viant/apps/viant_ios',
  projectName: 'viant_ios',
  platform: DeployPlatform.ios,
  force: false,
  status: status,
  log: log,
  createdAt: DateTime(2026, 11, 27, 10),
);
