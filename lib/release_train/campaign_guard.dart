import 'package:path/path.dart' as path;

import '../feedback_service/campaign.dart';
import 'git_checkout.dart';
import 'json_lines.dart';
import 'owed_server_steps.dart';
import 'train_queue.dart';

/// What the release train holds a campaign's change to before it lands: the
/// limits a session could otherwise pass over by running the train itself.
class CampaignGuard({
  /// `.feedback_copies/`'s checkout layout: the folder of the copy of a rider.
  required final String copiesRoot,

  /// Every feedback item, as the service serves it.
  required final Future<List<Map<String, dynamic>>> Function() feedbackItems,

  /// The campaign with this id, as the service serves it.
  required final Future<Map<String, dynamic>> Function(String id) campaign,

  /// A copy of the code with Workbench checked out at [revision], for the
  /// screens as they were.
  required final Future<String> Function(String revision) workbenchBefore,

  /// What of resources or looks is over a limit, or worse, in the app folder
  /// [after] than in [before]; empty when nothing is.
  required final Future<List<String>> Function({
    required String before,
    required String after,
    required List<String> changed,
  })
  measuredAgainst,

  /// Where passed measurements are kept, so that none is taken twice.
  required final String passesFile,
}) {
  static const _workbench = 'Flutter/workbench';
  static const _guide = 'docs/product/PRODUCT.md';
  static const _guardedSection = 'What this app is for';

  /// Why [rider] may not land, or null. [itemPrefixes] start the ids of the
  /// items its commits belong to.
  Future<String?> refusal(
    QueuedRider rider, {
    required List<String> itemPrefixes,
  }) async {
    final List<Map<String, dynamic>> campaignItems = [
      for (final item in await feedbackItems())
        if (item['campaignId'] != null &&
            item['status'] != 'resolved' &&
            itemPrefixes.any((item['id'] as String).startsWith))
          item,
    ];
    if (campaignItems.isEmpty) return null;

    final List<String> outside = [
      for (final repo in rider.heads.keys)
        if (!campaignScopeRepos.contains(repo)) repo,
    ];
    if (outside.isNotEmpty) {
      return 'A campaign may change only ${campaignScopeRepos.join(', ')}, '
          'not ${outside.join(', ')}.';
    }
    final RiderCommits? commits = rider.heads[_workbench];
    if (commits == null) return null;
    final String copy = path.join(copiesRoot, rider.name, _workbench);
    final git = GitCheckout(copy);
    final List<String> files = await git.paths([
      'diff',
      '--name-only',
      '--no-renames',
      '-z',
      commits.base,
      commits.head,
    ]);

    for (final item in campaignItems) {
      final CampaignStep step = CampaignStep.of(
        campaignId: item['campaignId'] as String,
        stored: item['campaignStep'],
      )!;
      if (step != CampaignStep.change) {
        return 'A campaign\'s ${step.name} step changes no code.';
      }
      final Map<String, dynamic> served = await campaign(
        item['campaignId'] as String,
      );
      if (served['state'] == CampaignState.stopped.name) {
        return 'Its campaign was stopped.';
      }
      final bool isApprovedBuild =
          item['designFirst'] == true && item['isBuildUnapproved'] != true;
      if (item['isBuildUnapproved'] == true) {
        return 'The user has not approved what was built. Ask with '
            'review_build.';
      }
      if (!isApprovedBuild &&
          _sectionAt(git, commits.base) != _sectionAt(git, commits.head)) {
        return '**$_guardedSection** in $_guide changes only with a build the '
            'user approved.';
      }
      final bool needsAnswer =
          item['asksFirst'] == true ||
          files.any(
            (file) =>
                OwedServerSteps.isMigration('$_workbench/$file') ||
                OwedServerSteps.isServerFile('$_workbench/$file'),
          );
      if (needsAnswer &&
          !isApprovedBuild &&
          item['hasAnsweredQuestion'] != true) {
        return 'A migration or server change, or a change filed as one to ask '
            'about, needs the user\'s answer first: ask with AskUserQuestion.';
      }
    }

    if (!files.any((file) => file.startsWith('lib/'))) return null;
    return _measuredRefusal(commits, copy, files);
  }

  Future<String?> _measuredRefusal(
    RiderCommits commits,
    String after,
    List<String> changed,
  ) async {
    final passes = JsonLines(passesFile);
    final String measured = '${commits.base}..${commits.head}';
    if (passes.read().any((pass) => pass['commits'] == measured)) return null;
    final List<String> worse = await measuredAgainst(
      before: path.join(await workbenchBefore(commits.base), _workbench),
      after: after,
      changed: changed,
    );
    if (worse.isNotEmpty) {
      return 'Over a resource limit, or the screens got worse:\n'
          '${worse.join('\n')}';
    }
    passes.append([
      {'commits': measured},
    ]);
    return null;
  }

  /// The guide's guarded section as [revision] has it, up to the next heading
  /// of its level or above; empty when there is none.
  String _sectionAt(GitCheckout git, String revision) {
    final List<String> lines =
        git.committedText(revision, _guide)?.split('\n') ?? const [];
    final int start = lines.indexWhere(
      (line) => RegExp('^#+ +$_guardedSection\\s*\$').hasMatch(line),
    );
    if (start < 0) return '';
    final int level = lines[start].indexOf(' ');
    final Iterable<String> body = lines
        .skip(start + 1)
        .takeWhile((line) => !RegExp('^#{1,$level} ').hasMatch(line));
    return [lines[start], ...body].join('\n').trim();
  }
}
