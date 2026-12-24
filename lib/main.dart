import 'dart:io';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'app_identity.dart';
import 'phone/phone_home.dart';
import 'server/macos_companion_screen.dart';

/// The app never syncs at launch: the deploy ledger belongs to whichever
/// process runs the deploy server (see `SyncedDeployLedger`).
void main() {
  const AppErrorCapture(appName: AppIdentity.displayName).launch(() async {
    await DotEnvSyncBootstrap.loadEnv();
    final feedbackService = FeedbackService.fromEnv(
      app: AppIdentity.syncAppName,
    );
    runApp(
      EAppWithFeedback(
        displayName: AppIdentity.displayName,
        feedbackService: feedbackService,
        home: Platform.isMacOS
            ? MacosCompanionScreen(feedbackService: feedbackService)
            : PhoneHome(feedbackService: feedbackService),
      ),
    );
  });
}
