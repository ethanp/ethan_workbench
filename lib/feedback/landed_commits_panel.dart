import 'dart:async';

import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../commit/landed_repo.dart';
import 'inbox_style.dart';

/// The commits a piece of feedback put on main, by repo, each opening on
/// GitHub when its repo is pushed there.
class const LandedCommitsPanel({
  super.key,
  required final Map<String, Future<LandedRepo>> reposByName,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: ELayout.spaceXs,
    children: [
      for (final MapEntry(key: repoName, value: fetch)
          in reposByName.entries) ...[
        Text(repoName.toUpperCase(), style: InboxText.sectionLabel),
        FutureBuilder(
          future: fetch,
          builder: (context, snapshot) => _commitsOf(snapshot),
        ),
      ],
    ],
  );

  Widget _commitsOf(AsyncSnapshot<LandedRepo> snapshot) {
    if (snapshot.hasError) {
      return Text('The Mac could not be asked.', style: InboxText.meta);
    }
    final LandedRepo? repo = snapshot.data;
    if (repo == null) return Text('Reading…', style: InboxText.meta);
    if (repo.commits.isEmpty) {
      return Text(
        'The Mac no longer has these commits.',
        style: InboxText.meta,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final commit in repo.commits)
          _commitRow(commit, page: repo.pageOf(commit)),
      ],
    );
  }

  Widget _commitRow(LandedCommit commit, {required Uri? page}) => InkWell(
    onTap: page == null ? null : () => unawaited(launchUrl(page)),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: ELayout.spaceXs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: ELayout.spaceSm,
        children: [
          Text(
            commit.shortSha,
            style: InboxText.meta.copyWith(
              fontFamily: 'SeriousShanns Nerd Font Mono',
            ),
          ),
          Expanded(child: Text(commit.subject, style: InboxText.rowTitle)),
          if (page != null)
            Icon(
              Icons.open_in_new,
              size: ELayout.typeSize(13),
              color: EColors.accentGlow,
            ),
        ],
      ),
    ),
  );
}
