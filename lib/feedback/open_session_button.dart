import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'inbox_style.dart';

/// Opens the feedback's Claude Code session in the Claude app of this device.
class const OpenSessionButton({super.key, required final Uri sessionLink})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => TextButton.icon(
    style: inboxButtonStyle(),
    onPressed: () =>
        launchUrl(sessionLink, mode: LaunchMode.externalApplication),
    icon: Icon(Icons.open_in_new, size: ELayout.typeSize(14)),
    label: const Text('Session'),
  );
}
