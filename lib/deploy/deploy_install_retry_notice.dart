import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'deploy_install_retry.dart';
import 'deploy_job.dart';

/// Tells the user an iPhone install failed once and was retried, with the
/// failed attempt's own output a tap away. Shown whatever the retry's
/// outcome, so a deploy that "worked" still says it was flaky.
class const DeployInstallRetryNotice({
  super.key,
  required final DeployInstallRetry retry,
  required final DeployJobStatus jobStatus,
}) extends StatefulWidget {
  @override
  State<DeployInstallRetryNotice> createState() =>
      _DeployInstallRetryNoticeState();
}

class _DeployInstallRetryNoticeState() extends State<DeployInstallRetryNotice> {
  static const _maxOutputHeight = 180.0;

  bool _showingOutput = false;

  String get _outcomeSentence => switch (widget.jobStatus) {
    DeployJobStatus.succeeded => 'The second attempt worked.',
    DeployJobStatus.notOnPhone => 'The iPhone then left the home network.',
    DeployJobStatus.failed => 'The second attempt failed too.',
    DeployJobStatus.cancelled => 'The deploy was then cancelled.',
    _ => 'Trying again.',
  };

  @override
  Widget build(BuildContext context) {
    return ESurface(
      kind: ESurfaceKind.tinted,
      accent: EColors.warning,
      padding: const EdgeInsets.all(ELayout.spaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: ELayout.spaceXs,
        children: [
          Row(
            children: [
              const Icon(
                Icons.wifi_find_rounded,
                size: 16,
                color: EColors.warning,
              ),
              ELayout.hSpace.sm,
              Expanded(
                child: Text(
                  'Install needed a retry. $_outcomeSentence',
                  style: EText.label.medium,
                ),
              ),
            ],
          ),
          Text(
            'First attempt: ${widget.retry.reason}',
            style: EText.caption,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          TextButton(
            onPressed: () => setState(() => _showingOutput = !_showingOutput),
            child: Text(
              _showingOutput
                  ? 'Hide first attempt output'
                  : 'Show first attempt output',
            ),
          ),
          if (_showingOutput) _attemptOutput(),
        ],
      ),
    );
  }

  Widget _attemptOutput() {
    return ESurface(
      kind: ESurfaceKind.inset,
      padding: const EdgeInsets.all(ELayout.spaceSm),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: _maxOutputHeight),
        child: SingleChildScrollView(
          child: SelectableText(
            widget.retry.attemptOutput.isEmpty
                ? '(no output)'
                : widget.retry.attemptOutput,
            style: EText.mono.copyWith(fontSize: 12),
          ),
        ),
      ),
    );
  }
}
