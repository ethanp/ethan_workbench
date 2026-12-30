import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';

import 'agent_work.dart';

/// On a project or repo: that a Claude session is not done changing it. One
/// that has finished needs no note, since its work can go out.
class const UnfinishedAgentsNote._({
  /// Never empty, all unfinished.
  required final List<AgentWork> _unfinished,
}) extends StatelessWidget {
  static double get _iconSize => ELayout.typeSize(11);
  static double get _iconGap => ELayout.typeSize(3);

  static TextStyle get _captionStyle =>
      EText.label.small.copyWith(color: EColors.accentGlow, height: 1.15);

  /// Null when none of [agents] is unfinished inside [folder].
  static UnfinishedAgentsNote? of(
    List<AgentWork> agents, {
    required String folder,
  }) {
    final List<AgentWork> unfinished = agents.unfinishedIn(folder);
    return unfinished.isEmpty
        ? null
        : UnfinishedAgentsNote._(unfinished: unfinished);
  }

  /// `Claude working`, `Claude waiting`, or `2 Claudes working`: working wins,
  /// since those files are still moving.
  String get _caption {
    final String subject = _unfinished.length == 1
        ? 'Claude'
        : '${_unfinished.length} Claudes';
    final bool anyWorking = _unfinished.any(
      (agent) => agent.state == AgentState.working,
    );
    return '$subject ${anyWorking ? 'working' : 'waiting'}';
  }

  double widthNeeded(TextScaler textScaler) =>
      (_iconSize +
              _iconGap +
              _caption.laidOutWidth(_captionStyle, textScaler: textScaler))
          .ceilToDouble();

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: [
        for (final agent in _unfinished)
          '${agent.name} · ${agent.state.label} · ${agent.fileCountCaption}',
      ].join('\n'),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.edit_rounded, size: _iconSize, color: _captionStyle.color),
          SizedBox(width: _iconGap),
          Flexible(
            child: Text(
              _caption,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _captionStyle,
            ),
          ),
        ],
      ),
    );
  }
}

/// Before a commit: which unfinished sessions' changes would go in with it.
class const UnfinishedAgentsWarning({
  required final List<AgentWork> unfinishedAgents,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Text(
      [
        for (final agent in unfinishedAgents)
          '“${agent.name}” is still ${agent.state.label}: '
              '${agent.fileCountCaption} here',
      ].join('\n'),
      style: EText.body.small.copyWith(color: EColors.warning),
    );
  }
}
