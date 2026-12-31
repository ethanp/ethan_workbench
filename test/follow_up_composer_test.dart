import 'dart:io';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/follow_up_composer.dart';
import 'package:workbench/feedback/received_feedback.dart';

/// Never sent to here.
class _UnusedOutbox() implements FeedbackOutbox {
  @override
  Future<FeedbackDelivery> send(OutgoingFeedback feedback) =>
      throw UnimplementedError();

  @override
  Future<void> deliverWaiting() async {}
}

class _CopiedPicture(final Uint8List _picture) implements PictureClipboard {
  @override
  bool get readsWithoutAsking => true;

  @override
  Future<int?> pictureCopy() async => 1;

  @override
  Future<Uint8List?> readPicture() async => _picture;
}

void main() {
  setUpAll(ETheme.loadAssetsForWidgetTests);

  testWidgets(
    'a follow-up takes a pasted picture, outlasts a click outside and closes '
    'on Esc',
    (tester) async {
      /// Pictures are decoded off the fake clock.
      Future<void> settle() async {
        for (var frame = 0; frame < 5; frame++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await tester.pumpWidget(
        MaterialApp(
          theme: ETheme.material3Dark,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => context.showDraftDialog<void>(
                builder: (_) => FollowUpComposer(
                  feedback: ReceivedFeedback(
                    id: 'follow-up',
                    app: 'workbench',
                    message: 'The panel is ugly.',
                    sentAt: DateTime(2026, 12, 30),
                    platform: 'macOS 1920x1080',
                    status: FeedbackStatus.working,
                    hasScreenshot: false,
                  ),
                  outbox: _UnusedOutbox(),
                  clipboard: _CopiedPicture(
                    File('test/support/pictures/mac.png').readAsBytesSync(),
                  ),
                ),
              ),
              child: const Text('Follow up on it'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Follow up on it'));
      await settle();
      expect(find.text('Picture on the clipboard'), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await settle();
      expect(find.byTooltip('Mark up picture 1'), findsOneWidget);

      await tester.tapAt(const Offset(5, 5));
      await settle();
      expect(find.byType(FollowUpComposer), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle();
      expect(find.byType(FollowUpComposer), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.macOS),
  );
}
