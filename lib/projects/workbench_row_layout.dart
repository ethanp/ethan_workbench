import 'dart:math' as math;

import 'package:ethan_ui/theme/e_layout.dart';

/// Preferred maxima for identity, then Line age + Commit, then clusters.
abstract final class WorkbenchRowLayout() {
  /// Wide enough for a stacked cell's title, subtitle, status chip, and stop
  /// control beside a labeled rail.
  static const clusterWidth = 240.0;
  static const clusterGap = 10.0;
  static const compactClusterGap = 6.0;

  /// Icon beside `Commit` over `+104 / -502`, wide enough to keep titles.
  static double get lineAgeAndCommitWidth =>
      (8.0 * 2 + 15.0 + ELayout.spaceXs + 80.0 * ELayout.typeScale)
          .ceilToDouble();

  /// Icon-above-title column — sized for typical project names on 1–2 lines.
  static const identityMaxWidth = 140.0;
  static const compactIdentityMaxWidth = 112.0;

  /// Identity keeps at least this much before Line age may claim its width;
  /// the row must always say which app it is.
  static const identityMinWidth = 76.0;

  /// Clusters may shrink to this before identity is reduced further.
  static const clusterAbsoluteFloor = 72.0;

  static const rowPadH = 14.0;
  static const compactRowPadH = 8.0;
  static const rowPadV = 12.0;
}

/// Identity first (up to max), then Line age + Commit, then clusters.
class const WorkbenchRowSlotWidths({
  required final double identity,
  required final double lineAgeAndCommit,
  required final double cluster,
}) {
  /// Gap before the visible slot at [slotIndex] (0 is the first visible slot).
  /// After identity the gap is [ELayout.spaceMd]; every later gap is [clusterGap].
  static double _gapBeforeSlot({
    required int slotIndex,
    required bool identityVisible,
    required double clusterGap,
  }) {
    if (slotIndex <= 0) return 0;
    if (slotIndex == 1 && identityVisible) return ELayout.spaceMd;
    return clusterGap;
  }

  /// Line age + Commit hides rather than squeeze identity below
  /// [WorkbenchRowLayout.identityMinWidth]; clusters never steal
  /// identity to satisfy a large minimum.
  factory allocate({
    required double maxWidth,
    required int platformCount,
    required bool compact,
    required bool showLineAgeOrCommit,
  }) {
    if (!maxWidth.isFinite || maxWidth <= 0) {
      return const WorkbenchRowSlotWidths(
        identity: 0,
        lineAgeAndCommit: 0,
        cluster: 0,
      );
    }

    final clusterGap = compact
        ? WorkbenchRowLayout.compactClusterGap
        : WorkbenchRowLayout.clusterGap;
    final identityMax = compact
        ? WorkbenchRowLayout.compactIdentityMaxWidth
        : WorkbenchRowLayout.identityMaxWidth;
    final clusterCount = math.max(0, platformCount);
    final double lineAgeAndCommit = _lineAgeAndCommitLeavingIdentityFloor(
      maxWidth: maxWidth,
      platformCount: clusterCount,
      clusterGap: clusterGap,
      wanted: showLineAgeOrCommit
          ? WorkbenchRowLayout.lineAgeAndCommitWidth
          : 0,
    );
    final occupiedWithoutIdentity = WorkbenchRowSlotWidths(
      identity: 0,
      lineAgeAndCommit: lineAgeAndCommit,
      cluster: clusterCount > 0 ? WorkbenchRowLayout.clusterAbsoluteFloor : 0,
    ).occupied(clusterGap: clusterGap, platformCount: clusterCount);
    final identityBudget =
        maxWidth -
        occupiedWithoutIdentity -
        (occupiedWithoutIdentity > 0 ? ELayout.spaceMd : 0.0);
    if (identityBudget <= 0) {
      return _clustersSharingFullWidth(
        maxWidth: maxWidth,
        clusterCount: clusterCount,
        clusterGap: clusterGap,
      );
    }

    return _identityThenClusters(
      identityBudget: identityBudget,
      identityMax: identityMax,
      clusterCount: clusterCount,
      lineAgeAndCommit: lineAgeAndCommit,
    );
  }

  static WorkbenchRowSlotWidths _clustersSharingFullWidth({
    required double maxWidth,
    required int clusterCount,
    required double clusterGap,
  }) {
    final clusterGaps = math.max(0, clusterCount - 1) * clusterGap;
    return WorkbenchRowSlotWidths(
      identity: 0,
      lineAgeAndCommit: 0,
      cluster: clusterCount == 0
          ? 0.0
          : ((maxWidth - clusterGaps) / clusterCount).floorToDouble().clamp(
              0.0,
              WorkbenchRowLayout.clusterWidth,
            ),
    );
  }

  static WorkbenchRowSlotWidths _identityThenClusters({
    required double identityBudget,
    required double identityMax,
    required int clusterCount,
    required double lineAgeAndCommit,
  }) {
    final identity = math.min(identityMax, identityBudget);
    final identitySurplus = identityBudget - identity;
    final clusterFloorTotal =
        clusterCount * WorkbenchRowLayout.clusterAbsoluteFloor;
    return WorkbenchRowSlotWidths(
      identity: identity,
      lineAgeAndCommit: lineAgeAndCommit,
      cluster: clusterCount == 0
          ? 0.0
          : ((clusterFloorTotal + identitySurplus) / clusterCount)
                .floorToDouble()
                .clamp(0.0, WorkbenchRowLayout.clusterWidth),
    );
  }

  static double _lineAgeAndCommitLeavingIdentityFloor({
    required double maxWidth,
    required int platformCount,
    required double clusterGap,
    required double wanted,
  }) {
    if (wanted == 0) return 0;
    final atIdentityFloor = WorkbenchRowSlotWidths(
      identity: WorkbenchRowLayout.identityMinWidth,
      lineAgeAndCommit: wanted,
      cluster: platformCount > 0 ? WorkbenchRowLayout.clusterAbsoluteFloor : 0,
    );
    if (atIdentityFloor.occupied(
          clusterGap: clusterGap,
          platformCount: platformCount,
        ) <=
        maxWidth) {
      return wanted;
    }
    return 0;
  }

  double occupied({required double clusterGap, required int platformCount}) {
    var slotIndex = 0;
    var width = 0.0;
    void addSlot(double slotWidth) {
      if (slotWidth <= 0) return;
      width += _gapBeforeSlot(
        slotIndex: slotIndex,
        identityVisible: identity > 0,
        clusterGap: clusterGap,
      );
      width += slotWidth;
      slotIndex++;
    }

    addSlot(identity);
    addSlot(lineAgeAndCommit);
    for (var index = 0; index < platformCount; index++) {
      addSlot(cluster);
    }
    return width;
  }
}
