import 'dart:io';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'app_identity.dart';
import 'feedback/device_picture_clipboard.dart';
import 'phone/mac_notice_strip.dart';
import 'phone/phone_database.dart';
import 'phone/phone_home.dart';
import 'phone/phone_session.dart';
import 'phone/server_request_exception.dart';
import 'server/macos_companion_screen.dart';
import 'version_skew/bundle_version.dart';
import 'version_skew/version_skew_watch.dart';
import 'version_skew/workbench_version.dart';

/// On the Mac the app never syncs: the database belongs to whichever process
/// runs the deploy server (see `SyncedDeployLedger`). On the phone it opens its
/// own copy, which only it reads and nothing there writes.
void main() {
  AppErrorCapture(
    appName: AppIdentity.displayName,
    // The unreachable strip says it, and every request retries or reports itself.
    shouldShowError: (error) => error is! ServerUnreachableException,
  ).launch(() async {
    AppError.moreAboutApp = () => VersionSkewWatch.ofThisApp.reportLines;
    WorkbenchVersion.running = await BundleVersion.read();
    await DotEnvSyncBootstrap.loadEnv();
    final feedbackService = FeedbackService.fromEnv(
      app: AppIdentity.syncAppName,
    );
    if (Platform.isMacOS) {
      runApp(
        MacNoticeStrip(
          child: _workbenchApp(
            feedbackService,
            home: MacosCompanionScreen(feedbackService: feedbackService),
          ),
        ),
      );
      return;
    }
    final phoneSession = PhoneSession(syncedData: await PhoneDatabase.open());
    runApp(
      MacNoticeStrip(
        lastKnownStatus: phoneSession.lastKnownStatus,
        child: _workbenchApp(
          feedbackService,
          home: PhoneHome(
            session: phoneSession,
            feedbackService: feedbackService,
          ),
        ),
      ),
    );
  });
}

Widget _workbenchApp(FeedbackService feedbackService, {required Widget home}) =>
    EAppWithFeedback(
      displayName: AppIdentity.displayName,
      feedbackService: feedbackService,
      home: home,
      clipboard: const DevicePictureClipboard(),
    );
