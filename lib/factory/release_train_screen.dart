import 'package:ethan_ui/ethan_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../app_identity.dart';
import '../mac_status/mac_status_kind.dart';
import '../mac_status/status_updates.dart';
import '../phone/mac_presence.dart';
import 'release_train.dart';
import 'factory_style.dart';
import 'release_train_view.dart';

/// The release train on a screen of its own, opened from its card on a
/// phone's Factory and from a shipped feedback item.
class const ReleaseTrainScreen({
  super.key,
  required final ValueListenable<TrainBoard?> boards,

  /// Of whoever keeps [boards] current.
  required final StatusUpdates statusUpdates,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return ShowsMacStatus(
      statusUpdates: statusUpdates,
      kinds: const {MacStatusKind.releaseTrain},
      child: _screen(),
    );
  }

  Widget _screen() {
    return ValueListenableBuilder<TrainBoard?>(
      valueListenable: boards,
      builder: (context, board, _) => EScaffoldShell(
        appBar: EAppHeader(
          eyebrow: AppIdentity.displayName,
          title: 'Release train',
        ),
        body: EPageScrollView(
          child: !board!.releaseTrain.isUnderWay
              ? Text(
                  'No train is running and no change waits for one.',
                  style: FactoryText.lineSummary,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(board.caption, style: FactoryText.trainTime),
                    ELayout.vSpace.xs,
                    ReleaseTrainView(board: board, isCompact: true),
                  ],
                ),
        ),
      ),
    );
  }
}
