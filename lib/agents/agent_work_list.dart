import 'dart:typed_data';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;

import '../feedback/inbox_style.dart';
import '../projects/project_app_icon_tile.dart';
import '../projects/workbench_project.dart';
import 'agent_work.dart';

enum _Section({required final String heading}) {
  needsYou(heading: 'Needs you'),
  working(heading: 'Working'),
  waitingToShip(heading: 'Waiting to ship'),
  finished(heading: 'Finished');

  /// One that needs an answer goes there even while its earlier work waits. Any
  /// other wait outranks the session's own state, which is finished or working
  /// depending only on how it waits.
  static _Section of(AgentWork agent) => switch (agent.state) {
    AgentState.waitingForAnswer => needsYou,
    _ when agent.isWaitingToShip => waitingToShip,
    AgentState.working => working,
    AgentState.finished => finished,
  };
}

/// Open sessions by what they are doing, each with the apps it is changing.
/// Selecting one shows or hides its files.
class const AgentWorkList({
  super.key,
  required final List<AgentWork> agents,

  /// Names and icons for the folders sessions change.
  required final List<WorkbenchProject> projects,
  required final String? Function(String projectPath) gitRootOf,
  required final Set<String> expandedSessionIds,
  required final ValueChanged<String> onSessionSelected,
  required final VoidCallback onAnswerSelected,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return InboxPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final section in _Section.values) ..._sessionsIn(section),
        ],
      ),
    );
  }

  List<Widget> _sessionsIn(_Section section) {
    final List<AgentWork> inSection = agents.whereL(
      (agent) => _Section.of(agent) == section,
    );
    if (inSection.isEmpty) return const [];
    // The latest change first; one without a time goes last.
    inSection.sort(
      (left, right) => (right.stateSince?.millisecondsSinceEpoch ?? 0)
          .compareTo(left.stateSince?.millisecondsSinceEpoch ?? 0),
    );
    return [
      Container(
        padding: const EdgeInsets.symmetric(
          horizontal: ELayout.spaceMd,
          vertical: 6,
        ),
        decoration: const BoxDecoration(
          color: EColors.surface,
          border: Border(bottom: BorderSide(color: EColors.border)),
        ),
        child: Text(
          section.heading.toUpperCase(),
          style: InboxText.sectionLabel,
        ),
      ),
      for (final agent in inSection) _row(agent),
    ];
  }

  Widget _row(AgentWork agent) {
    return InkWell(
      onTap: agent.changedFiles.isEmpty
          ? null
          : () => onSessionSelected(agent.sessionId),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: ELayout.spaceMd,
          vertical: ELayout.spaceSm,
        ),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: EColors.border)),
        ),
        child: Row(
          children: [
            Expanded(child: _nameAndChanges(agent)),
            if (agent.state == AgentState.waitingForAnswer) ...[
              ELayout.hSpace.sm,
              TextButton(
                style: inboxButtonStyle(isPrimary: true),
                onPressed: onAnswerSelected,
                child: const Text('Answer'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _nameAndChanges(AgentWork agent) {
    final bool isExpanded = expandedSessionIds.contains(agent.sessionId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(agent.name, style: InboxText.rowTitle)),
            if (agent.stateSince case final since?) ...[
              ELayout.hSpace.sm,
              Text(
                '${_verbFor(agent.state)} ${since.relativeTimeAgo()}',
                style: InboxText.meta,
              ),
            ],
          ],
        ),
        for (final wait in agent.waits)
          Text(
            wait.caption,
            style: InboxText.detail.copyWith(color: EColors.accentGlow),
          ),
        if (agent.changedFiles.isEmpty)
          Text(agent.changesCaption.capitalize, style: InboxText.meta)
        else
          for (final change in _changesByProject(agent)) ...[
            const SizedBox(height: 3),
            _projectLine(change),
            if (isExpanded)
              for (final file in change.files)
                Padding(
                  padding: EdgeInsets.only(left: ELayout.typeSize(22)),
                  child: Text(file, style: InboxText.meta),
                ),
          ],
      ],
    );
  }

  Widget _projectLine(_ProjectChange change) => Row(
    children: [
      ProjectAppIconTile(
        iconPngBytes: change.iconPngBytes,
        size: ELayout.typeSize(16),
      ),
      SizedBox(width: ELayout.typeSize(6)),
      Flexible(
        child: Text.rich(
          TextSpan(
            text: change.projectName,
            children: [
              TextSpan(
                text: change.files.length == 1
                    ? '  1 file'
                    : '  ${change.files.length} files',
                style: InboxText.meta,
              ),
            ],
          ),
          style: InboxText.detail,
        ),
      ),
    ],
  );

  static String _verbFor(AgentState state) => switch (state) {
    AgentState.waitingForAnswer => 'asked',
    AgentState.working => 'began',
    AgentState.finished => 'ended',
  };

  /// By the innermost project holding each file, or the repo's name for a file
  /// that is in none of its projects.
  List<_ProjectChange> _changesByProject(AgentWork agent) {
    final projectByFolder = <String, WorkbenchProject?>{
      for (final project in projects) ?gitRootOf(project.path): null,
      for (final project in projects) project.path: project,
    };
    final filesByFolder = <String, List<String>>{};
    for (final file in agent.changedFiles) {
      var folder = path.dirname(file);
      for (final candidate in projectByFolder.keys) {
        if (!path.isWithin(candidate, file)) continue;
        if (!projectByFolder.containsKey(folder) ||
            candidate.length > folder.length) {
          folder = candidate;
        }
      }
      filesByFolder
          .putIfAbsent(folder, () => [])
          .add(path.relative(file, from: folder));
    }
    return [
      for (final MapEntry(key: folder, value: files) in filesByFolder.entries)
        _ProjectChange(
          projectName: projectByFolder[folder]?.name ?? path.basename(folder),
          iconPngBytes: projectByFolder[folder]?.iconPngBytes,
          files: files,
        ),
    ];
  }
}

/// What one session changed in one project.
class const _ProjectChange({
  required final String projectName,
  required final Uint8List? iconPngBytes,

  /// Relative to the project.
  required final List<String> files,
});
