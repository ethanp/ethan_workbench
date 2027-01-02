import 'dart:async';
import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback/inbox_style.dart';
import '../phone/mac_presence.dart';
import 'held_checkout.dart';

/// What holds the release train in one checkout, and handing it over.
class const HeldCheckoutDetail({
  super.key,
  required final HeldCheckout checkout,
  required final Uint8List? appIcon,

  /// Completes once the files are on a branch and filed; throws why not.
  required final Future<void> Function(HeldCheckout checkout) onHandOver,
}) extends StatefulWidget {
  @override
  State<HeldCheckoutDetail> createState() => _HeldCheckoutDetailState();
}

class _HeldCheckoutDetailState() extends State<HeldCheckoutDetail> {
  bool _isHandingOver = false;
  String? _failure;

  Future<void> _handOver() async {
    // Taken before asking: what is handed over is what was read.
    final HeldCheckout checkout = widget.checkout;
    if (checkout.isBeingWritten && !await _confirmsWhileBeingWritten()) return;
    if (!mounted) return;
    setState(() {
      _isHandingOver = true;
      _failure = null;
    });
    try {
      await widget.onHandOver(checkout);
    } catch (error) {
      if (mounted) setState(() => _failure = '$error');
    } finally {
      if (mounted) setState(() => _isHandingOver = false);
    }
  }

  Future<bool> _confirmsWhileBeingWritten() async =>
      await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('A session is still working'),
          content: const Text(
            'A session that wrote these files has not finished. Handing them '
            'over now may take a half-made change.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Wait'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Hand over anyway'),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final HeldCheckout checkout = widget.checkout;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InboxDetailHeading(
          appIcon: widget.appIcon,
          title: checkout.title,
          subtitle:
              '${checkout.repo} · queued '
              '${checkout.waitingSince.relativeTimeAgo()}',
        ),
        ELayout.vSpace.lg,
        for (final file in checkout.files) _file(file),
        ELayout.vSpace.md,
        if (checkout.isBeingWritten) ...[
          Text(
            'A session that wrote these is still working. Handing over in the '
            'middle of its edit takes half a change.',
            style: InboxText.detail.copyWith(color: EColors.warning),
          ),
          ELayout.vSpace.sm,
        ],
        Text(
          'Handing over moves these changes to a branch and files them for the '
          'train, which installs them on the Mac and the iPhone. Main is '
          'without them until it lands.',
          style: InboxText.meta,
        ),
        ELayout.vSpace.md,
        Align(
          alignment: Alignment.centerLeft,
          child: NeedsMac(
            child: TextButton(
              onPressed: _isHandingOver ? null : () => unawaited(_handOver()),
              style: inboxButtonStyle(isPrimary: true),
              child: Text(
                _isHandingOver ? 'Handing over…' : 'Hand over to the train',
              ),
            ),
          ),
        ),
        if (_failure != null) ...[
          ELayout.vSpace.sm,
          Text(_failure!, style: EText.error),
        ],
      ],
    );
  }

  Widget _file(HeldFile file) => Container(
    padding: const EdgeInsets.symmetric(vertical: ELayout.spaceXs),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: EColors.border)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(file.file, style: InboxText.detail),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: file.writer ?? 'Unknown writer'),
              if (file.isBeingWritten)
                const TextSpan(
                  text: ' · still working',
                  style: TextStyle(color: EColors.warning),
                ),
              if (!file.blocksTrain)
                const TextSpan(text: ' · goes along, by the same writer'),
            ],
          ),
          style: InboxText.meta,
        ),
      ],
    ),
  );
}
