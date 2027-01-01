import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'inbox_style.dart';
import 'joint_work.dart';
import 'session_progress.dart';

/// A session's plan and what it has used, one above the other.
class const SessionSections({
  super.key,
  required final FeedbackProgress progress,

  /// When it ended its turn without finishing.
  final bool isStopped = false,

  /// Set when the plan is of several items worked as one.
  final JointWork? jointWork,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    const divider = Divider(height: ELayout.spaceXl, color: EColors.border);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (progress.plan.isNotEmpty)
          SessionPlanSection(
            plan: progress.plan,
            beganAt: progress.spans.firstOrNull?.startedAt,
            isStopped: isStopped,
            jointWork: jointWork,
          ),
        if (progress.tokens case final tokens?) ...[
          if (progress.plan.isNotEmpty) divider,
          SessionSpendSection(tokens: tokens),
        ],
      ],
    );
  }
}

/// The session's own plan, its done steps ticked with how long each took.
class const SessionPlanSection({
  super.key,
  required final List<PlanStep> plan,

  /// When work on the first step began, if known.
  required final DateTime? beganAt,
  required final bool isStopped,
  final JointWork? jointWork,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final PlanStep? currentStep = plan
        .where((planStep) => planStep.doneAt == null)
        .firstOrNull;
    final int doneCount = plan
        .where((planStep) => planStep.doneAt != null)
        .length;
    DateTime? stepBegan = beganAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${jointWork == null ? "Claude's plan" : 'One plan'}  ·  '
          '$doneCount of ${plan.length} done',
          style: InboxText.sectionLabel,
        ),
        for (final planStep in plan)
          if (planStep.doneAt case final DateTime doneAt)
            _CheckRow(
              mark: _CheckMark.done,
              label: planStep.title,
              itemColor: _itemColor(planStep),
              trailing: stepBegan == null
                  ? null
                  : _minutesBetween(stepBegan, stepBegan = doneAt),
            )
          else if (planStep == currentStep)
            _CheckRow(
              mark: _CheckMark.current,
              label: planStep.title,
              itemColor: _itemColor(planStep),
              trailing: isStopped ? 'stopped' : 'now',
            )
          else
            _CheckRow(
              mark: _CheckMark.pending,
              label: planStep.title,
              itemColor: _itemColor(planStep),
            ),
      ],
    );
  }

  Color? _itemColor(PlanStep planStep) =>
      planStep.item == null ? null : jointWork?.colorOf(planStep.item!);

  String _minutesBetween(DateTime start, DateTime end) {
    final int minutes = end.difference(start).inMinutes;
    return minutes < 1 ? '<1 min' : '$minutes min';
  }
}

/// The tokens a session has used so far. Where its time went is in
/// `HowItWentPanel`.
class const SessionSpendSection({super.key, required final TokenCounts tokens})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Tokens', style: InboxText.sectionLabel),
      ELayout.vSpace.xs,
      Text(tokens.caption, style: InboxText.meta),
    ],
  );
}

enum _CheckMark({required final IconData icon, required final Color color}) {
  done(icon: Icons.check_circle, color: EColors.success),
  current(icon: Icons.radio_button_checked, color: EColors.accentGlow),
  pending(icon: Icons.radio_button_unchecked, color: EColors.textMuted),
}

/// One line of the plan.
class const _CheckRow({
  required final _CheckMark mark,
  required final String label,
  final String? trailing,

  /// Marks which of the joint items the step serves.
  final Color? itemColor,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: ELayout.spaceSm),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(mark.icon, size: ELayout.typeSize(16), color: mark.color),
        ELayout.hSpace.sm,
        Expanded(
          child: Text(
            label,
            style: mark == _CheckMark.pending
                ? InboxText.meta
                : InboxText.rowTitle,
          ),
        ),
        if (trailing != null) ...[
          ELayout.hSpace.sm,
          Text(trailing!, style: InboxText.meta),
        ],
        if (itemColor != null) ...[
          ELayout.hSpace.sm,
          Padding(
            // Level with the middle of the mark at the other end.
            padding: EdgeInsets.only(top: ELayout.typeSize(3)),
            child: Icon(
              Icons.circle,
              size: ELayout.typeSize(10),
              color: itemColor,
            ),
          ),
        ],
      ],
    ),
  );
}
