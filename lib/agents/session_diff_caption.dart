import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../feedback/inbox_style.dart';
import 'agent_work.dart';

/// `+182 −41 · 7 files in its own copy`, or why there is nothing to count.
class const SessionDiffCaption({super.key, required final AgentWork agent})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    if (agent.repoDiffs.isEmpty) {
      return Text(agent.changesCaption.capitalize, style: InboxText.meta);
    }
    final int fileCount = agent.diffFileCount;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '+${agent.addedLineCount}',
            style: const TextStyle(color: EColors.success),
          ),
          TextSpan(
            text: ' −${agent.removedLineCount}',
            style: const TextStyle(color: EColors.danger),
          ),
          TextSpan(
            text: [
              ' · $fileCount ${fileCount == 1 ? 'file' : 'files'}',
              if (agent.repoDiffs.every((repoDiff) => repoDiff.isInCopy))
                ' in its own copy',
            ].join(),
          ),
        ],
      ),
      style: InboxText.detail,
    );
  }
}
