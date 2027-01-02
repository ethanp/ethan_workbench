import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;

import '../commit/folder_diff_screen.dart';
import '../feedback/inbox_style.dart';
import '../phone/mac_presence.dart';
import '../projects/source_repos.dart';
import 'agent_work.dart';

/// What a session has changed so far, by repo and folder, to see where its
/// work is landing. A file opens its diff.
class const SessionChanges({
  super.key,
  required final AgentWork agent,
  required final SourceRepos sourceRepos,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => InboxPanel(
    padding: const EdgeInsets.all(ELayout.spaceMd),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Changes so far', style: InboxText.sectionLabel),
        if (agent.repoDiffs.isEmpty)
          Text(agent.changesCaption.capitalize, style: InboxText.meta),
        for (final repoDiff in agent.repoDiffs) ...[
          ELayout.vSpace.sm,
          _repoHeading(context, repoDiff),
          ..._folders(context, repoDiff),
        ],
      ],
    ),
  );

  Widget _repoHeading(BuildContext context, SessionRepoDiff repoDiff) => Row(
    children: [
      Expanded(
        child: Text.rich(
          TextSpan(
            text: repoDiff.repoName,
            children: [
              TextSpan(
                text: repoDiff.isInCopy
                    ? '  in its own copy'
                    : '  uncommitted on the Mac',
                style: InboxText.meta,
              ),
            ],
          ),
          style: InboxText.rowTitle,
        ),
      ),
      NeedsMac(
        child: TextButton(
          style: inboxButtonStyle(),
          onPressed: () => _showDiffScreen(context, repoDiff),
          child: const Text('Browse diff'),
        ),
      ),
    ],
  );

  List<Widget> _folders(BuildContext context, SessionRepoDiff repoDiff) {
    final filesByFolder = <String, List<SessionFileChange>>{};
    for (final file in repoDiff.files) {
      filesByFolder.putIfAbsent(path.dirname(file.path), () => []).add(file);
    }
    return [
      for (final MapEntry(key: folder, value: files)
          in filesByFolder.entries) ...[
        Padding(
          padding: const EdgeInsets.only(top: ELayout.spaceXs),
          child: Text(
            folder == '.' ? 'at the top' : '$folder/',
            style: InboxText.meta,
          ),
        ),
        for (final file in files) _fileRow(context, repoDiff, file),
      ],
    ];
  }

  Widget _fileRow(
    BuildContext context,
    SessionRepoDiff repoDiff,
    SessionFileChange file,
  ) => InkWell(
    onTap: MacPresence.askingMac(
      context,
      () => _showDiffScreen(context, repoDiff, openedFilePath: file.path),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(ELayout.spaceMd, 2, 0, 2),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                text: path.basename(file.path),
                children: [
                  if (file.isNew)
                    TextSpan(
                      text: '  new',
                      style: InboxText.meta.copyWith(color: EColors.accentGlow),
                    ),
                ],
              ),
              style: InboxText.detail,
            ),
          ),
          Text(
            '+${file.added}',
            style: InboxText.detail.copyWith(color: EColors.success),
          ),
          ELayout.hSpace.sm,
          Text(
            '−${file.removed}',
            style: InboxText.detail.copyWith(color: EColors.danger),
          ),
        ],
      ),
    ),
  );

  Future<void> _showDiffScreen(
    BuildContext context,
    SessionRepoDiff repoDiff, {
    String? openedFilePath,
  }) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => FolderDiffScreen(
        folderDiff: sourceRepos.sessionDiffOf(agent, repoDiff),
        openedFilePath: openedFilePath,
      ),
    ),
  );
}
