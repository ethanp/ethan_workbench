import 'dart:async';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:ethan_ui/ethan_ui.dart';
import 'package:ethan_utils/ethan_utils.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../commit/landed_repo.dart';
import '../line_age/line_age_analysis_cancelled.dart';
import '../line_age/line_age_report.dart';
import '../line_age/line_age_screen.dart';
import '../projects/source_repos.dart';
import '../projects/workbench_project.dart';
import '../ui/workbench_action_accents.dart';
import 'inbox_style.dart';
import 'month_sparklines.dart';

const _log = ELogger('LandedRepoPanel');

/// How a repo stands: its size over the months, when it was last deployed and
/// whether it has uncommitted changes, with the way to GitHub and Line age.
class const LandedRepoPanel({
  super.key,
  required final String repoName,
  required final Future<LandedRepo> repoRead,
  required final SourceRepos sourceRepos,
  required final Future<List<WorkbenchProject>> Function() listProjects,
}) extends StatefulWidget {
  @override
  State<LandedRepoPanel> createState() => _LandedRepoPanelState();
}

class _LandedRepoPanelState() extends State<LandedRepoPanel> {
  static const _monthsCharted = 12;

  LandedRepo? _repo;
  LineAgeReport? _report;
  String? _failure;

  /// Null for a shared package, which nothing deploys by itself.
  String? _deployedCaption;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  Future<void> _read() async {
    final LandedRepo repo;
    try {
      repo = await widget.repoRead;
    } catch (error, stackTrace) {
      _log.warn('Could not read ${widget.repoName}', error, stackTrace);
      if (mounted) setState(() => _failure = 'The Mac could not be asked.');
      return;
    }
    if (!mounted) return;
    setState(() => _repo = repo);
    await Future.wait([_readLastDeploy(repo), _measureLineAge(repo)]);
  }

  Future<void> _readLastDeploy(LandedRepo repo) async {
    final List<WorkbenchProject> projects;
    try {
      projects = await widget.listProjects();
    } catch (error, stackTrace) {
      _log.warn('Could not list the projects', error, stackTrace);
      return;
    }
    final inRepo = projects.where(
      (project) => widget.sourceRepos.gitRootOf(project.path) == repo.gitRoot,
    );
    if (!mounted || inRepo.isEmpty) return;
    final Iterable<DateTime> deploys = inRepo
        .expand((project) => project.lastDeployedAt.values)
        .nonNulls;
    setState(
      () => _deployedCaption = deploys.isEmpty
          ? 'Never'
          : deploys
                .reduce((left, right) => left.isAfter(right) ? left : right)
                .relativeTimeAgo(),
    );
  }

  Future<void> _measureLineAge(LandedRepo repo) async {
    void show(LineAgeReport report) {
      if (mounted) setState(() => _report = report);
    }

    try {
      show(
        await widget.sourceRepos
            .lineAgeOf(repo.gitRoot)
            .analyzeOrCached(onPartialReport: show),
      );
    } on LineAgeAnalysisCancelled {
      return;
    } catch (error, stackTrace) {
      _log.warn('Line age of ${widget.repoName} failed', error, stackTrace);
      if (mounted) setState(() => _failure = 'Line age could not be measured.');
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: ELayout.spaceSm,
    children: [
      _heading(),
      if (_repo case final repo?) _figures(repo),
      if (_report case final report?) ..._charts(report),
      if (_failure case final failure?)
        Text(failure, style: InboxText.meta)
      else if (_report == null)
        Text(
          _repo == null ? 'Reading…' : 'Measuring lines…',
          style: InboxText.meta,
        ),
      if (_repo case final repo?) _openLineAge(repo),
    ],
  );

  Widget _heading() => Row(
    spacing: ELayout.spaceSm,
    children: [
      Expanded(child: Text(widget.repoName, style: EText.sectionTitle)),
      if (_repo?.gitHubPage case final page?)
        TextButton.icon(
          style: inboxButtonStyle(),
          onPressed: () => unawaited(launchUrl(page)),
          icon: Icon(Icons.open_in_new, size: ELayout.typeSize(13)),
          label: const Text('GitHub'),
        ),
    ],
  );

  Widget _figures(LandedRepo repo) {
    final List<int> sizes = _report == null ? const [] : _monthEndSizes();
    return Wrap(
      spacing: ELayout.spaceLg,
      runSpacing: ELayout.spaceSm,
      children: [
        if (_report case final report?)
          _figure(report.totalLines.asCompactCount, 'lines'),
        if (sizes.length > 1) _figure(_growth(sizes), 'this month'),
        if (_deployedCaption case final caption?) _figure(caption, 'deployed'),
        if (repo.uncommitted case final counts?)
          _figure(counts.isClean ? 'Clean' : counts.caption, 'working tree'),
      ],
    );
  }

  Widget _figure(String figure, String caption) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(figure, style: EText.sectionTitle),
      Text(caption, style: InboxText.meta),
    ],
  );

  /// Lines the project grew by since last month's end.
  String _growth(List<int> sizes) {
    final int grown = sizes.last - sizes[sizes.length - 2];
    return '${grown < 0 ? '-' : '+'}${grown.abs().asCompactCount}';
  }

  /// Project size at each charted month-end, as of today for this month.
  List<int> _monthEndSizes() {
    final String thisMonth = clock.now().yearMonthKey;
    final List<int> sizes = [
      for (final month in _report!.timelineMonths)
        if (month.month.compareTo(thisMonth) <= 0)
          ?_report!.projectSizeByMonth.at(month.month),
    ];
    return sizes.sublist(math.max(0, sizes.length - _monthsCharted));
  }

  List<Widget> _charts(LineAgeReport report) {
    final List<int> sizes = _monthEndSizes();
    final months = report.timelineMonths;
    return [
      if (sizes.length > 1) ...[
        Text('Project size at month-end', style: InboxText.meta),
        SizedBox(
          height: ELayout.typeSize(56),
          child: CustomPaint(
            painter: AreaThroughMonthEnds(
              sizes: sizes,
              color: WorkbenchActionAccents.lineAge,
            ),
          ),
        ),
      ],
      if (months.isNotEmpty) ...[
        Text('Last-touched project source, by month', style: InboxText.meta),
        SizedBox(
          height: ELayout.typeSize(46),
          child: CustomPaint(
            painter: LastTouchedMonthSparkbars(
              lineCounts: [
                for (final month in months.skip(
                  math.max(0, months.length - _monthsCharted),
                ))
                  month.totalLines,
              ],
              color: WorkbenchActionAccents.lineAge,
            ),
          ),
        ),
      ],
    ];
  }

  Widget _openLineAge(LandedRepo repo) => Align(
    alignment: Alignment.centerRight,
    child: TextButton.icon(
      style: inboxButtonStyle(),
      onPressed: () => unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => LineAgeScreen(
              analysis: widget.sourceRepos.lineAgeOf(repo.gitRoot),
            ),
          ),
        ),
      ),
      icon: Icon(Icons.bar_chart, size: ELayout.typeSize(14)),
      label: const Text('Open Line age'),
    ),
  );
}
