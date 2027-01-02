import 'dart:io';

import 'package:ethan_sync/ethan_sync.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workbench/feedback/feedback_status.dart';
import 'package:workbench/feedback/follow_up_composer.dart';
import 'package:workbench/feedback/received_feedback.dart';

import 'support/wait_until.dart';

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
  setUpAll(ETheme.loadFontsForWidgetTests);

  testWidgets(
    'a follow-up takes a pasted picture, outlasts a click outside and closes '
    'on Esc',
    (tester) async {
      Future<void> settle() async {
        for (var frame = 0; frame < 5; frame++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      /// Pictures are read and decoded off the fake clock.
      Future<void> untilShown(Finder awaited) => tester.pumpUntil(
        () => awaited.evaluate().isNotEmpty,
        what: '$awaited',
      );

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
      await untilShown(find.text('Picture on the clipboard'));
      await settle();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await untilShown(find.byTooltip('Mark up picture 1'));
      await settle();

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
