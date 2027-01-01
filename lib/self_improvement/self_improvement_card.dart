import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../dashboard/dashboard_style.dart';
import 'self_improvement_status.dart';

/// The **Improve itself** switch, Claude's plan use beside it, why it holds
/// back, and what the newest passes did.
class const SelfImprovementCard({
  super.key,
  required final SelfImprovementStatus status,
  required final DateTime now,

  /// Null where the switch cannot be reached, as while the Mac sleeps.
  required final ValueChanged<bool>? onSwitched,
  required final ValueChanged<String> onFeedbackSelected,
}) extends StatelessWidget {
  static const _passesShown = 3;

  @override
  Widget build(BuildContext context) {
    return ECard(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 3,
        children: [
          _switchRow(),
          Text(_limitsCaption, style: DashboardText.note),
          Text(_stateCaption, style: DashboardText.detail),
          for (final pass in status.passes.take(_passesShown)) _pass(pass),
        ],
      ),
    );
  }

  Widget _switchRow() {
    return Row(
      children: [
        Expanded(
          child: Text('Improve itself', style: DashboardText.sectionTitle),
        ),
        Text(status.isOn ? 'On' : 'Off', style: DashboardText.note),
        ELayout.hSpace.sm,
        SizedBox(
          height: 26,
          child: FittedBox(
            child: Switch(value: status.isOn, onChanged: onSwitched),
          ),
        ),
      ],
    );
  }

  String get _limitsCaption {
    final ClaudePlanLimits? limits = status.limits;
    if (limits == null) return "Claude's plan use has not been read yet.";
    final String age = now.difference(limits.readAt) < const Duration(hours: 1)
        ? ''
        : ' · read ${limits.readAt.relativeTimeAgo()}';
    return 'Claude: week ${limits.weeklyUsed.round()}% used, '
        '${limits.weekGone(now).round()}% gone · '
        '5-hour ${limits.sessionUsed.round()}% used$age';
  }

  String get _stateCaption {
    if (status.holdingBack case final reason?) return reason;
    if (status.isOn) return 'Ready for the next pass.';
    return 'Turning it on lets it file one small improvement at a time. '
        'Each asks you before it ships.';
  }

  Widget _pass(ImprovementPass pass) {
    final String unit = pass.unit.isEmpty ? '' : ' ${pass.unit}';
    String figure(double value) =>
        value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1);
    final String change = switch (pass.after) {
      final after? => '${figure(pass.before)} → ${figure(after)}$unit',
      null => '${figure(pass.before)}$unit before',
    };
    final String outcome = switch (pass) {
      _ when pass.isUnderWay => 'under way',
      _ when !pass.hasShipped => 'nothing shipped',
      _ => 'shipped',
    };
    final String tokens = switch (pass.tokens) {
      final count? => ' · ${(count / 1e6).toStringAsFixed(1)}M tokens',
      null => '',
    };
    return InkWell(
      onTap: () => onFeedbackSelected(pass.feedbackId),
      child: Padding(
        padding: const EdgeInsets.only(top: ELayout.spaceSm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${pass.area.title} in ${pass.subject}',
              style: DashboardText.name,
            ),
            if (pass.changeSummary case final summary?)
              Text(summary, style: DashboardText.detail),
            Text(
              '${pass.measure}: $change · $outcome$tokens',
              style: DashboardText.note,
            ),
          ],
        ),
      ),
    );
  }
}
