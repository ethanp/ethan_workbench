import 'dart:async';
import 'dart:convert';

import 'package:ethan_utils/headless.dart';
import 'package:path/path.dart' as path;
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../agents/agent_work.dart';
import '../code/dart_contract_types.dart';
import '../commit/git_commit_notice.dart';
import '../commit/git_working_tree.dart';
import '../commit/landed_repo.dart';
import '../commit/repo_commit_submissions.dart';
import '../commit/repo_working_tree.dart';
import '../commit/uncommitted_change_counts.dart';
import '../commit/uncommitted_changes.dart';
import '../commit/file_diff.dart';
import '../line_age/line_age_analysis.dart';
import '../line_age/line_age_analysis_cancelled.dart';
import '../line_age/line_age_report.dart';
import '../line_age/line_age_update.dart';
import 'deploy_http_sse.dart';
import 'json_http.dart';
import 'known_repos.dart';

const _log = ELogger('RepoHttpRoutes');

/// Commit, Diff and Line age for the phone, on [KnownRepos] only.
class RepoHttpRoutes({
  required final KnownRepos knownRepos,
  required final RepoCommitSubmissions submissions,
  required final Future<OpenAgents> Function() readOpenAgents,
}) {
  /// The longest diff sent for one file, when the phone asks for all of it.
  static const _maxWholeFileLines = 5000;

  void mount(Router router) {
    router
      ..get('/repos', _listRepos)
      ..post('/repos/recount', _recount)
      ..get('/repos/changes', _readChanges)
      ..get('/repos/changes/file', _readWholeFile)
      ..post('/repos/draft-message', _draftMessage)
      ..post('/repos/commit', _submitCommit)
      ..post('/repos/push', _submitPush)
      ..get('/repos/submissions/<submissionId>', _submissionStatus)
      ..post('/repos/landed', _readLandedRepo)
      ..post('/repos/landed/image', _readLandedImage)
      ..post('/repos/line-age/measure', _measureLineAge)
      ..get('/repos/line-age', _streamLineAge);
  }

  /// Answers at once, with counts as they were last read.
  Future<Response> _listRepos(Request request) => _answering(() async {
    await knownRepos.sourceRepos.loadBeforeProjects();
    await knownRepos.refresh();
    return jsonOk(knownRepos.snapshot.toJson());
  });

  Future<Response> _recount(Request request) => _answering(() async {
    await knownRepos.sourceRepos.loadBeforeProjects();
    await knownRepos.refresh();
    await knownRepos.sourceRepos.refreshCounts(knownRepos.projects);
    return jsonOk(knownRepos.snapshot.toJson());
  });

  Future<Response> _readChanges(Request request) => _answering(() async {
    final UncommittedDiff diff = await _diffNamedIn(
      request.url.queryParameters,
    );
    return jsonOk((await diff.readChanges()).excerptForPhone().toJson());
  });

  Future<Response> _readWholeFile(Request request) => _answering(() async {
    final Map<String, String> query = request.url.queryParameters;
    final UncommittedDiff diff = await _diffNamedIn(query);
    final FileDiff file = await diff.readWholeFile(_required(query, 'path'));
    return jsonOk(
      file.excerpt(maxLines: _maxWholeFileLines, withImage: true).toJson(),
    );
  });

  Future<Response> _draftMessage(Request request) => _answering(() async {
    final String gitRoot = await _repoNamedIn(await _jsonBody(request));
    return jsonOk({
      'message': await knownRepos.sourceRepos
          .workingTreeOf(gitRoot)
          .draftMessage(),
    });
  });

  Future<Response> _submitCommit(Request request) => _answering(() async {
    final Map<String, dynamic> body = await _jsonBody(request);
    final String gitRoot = await _repoNamedIn(body);
    final String message = _required(body, 'message');
    final String fingerprint = _required(body, 'fingerprint');
    final Object? push = body['push'];
    if (push is! bool) {
      throw const _Refused('push must be true or false', status: 400);
    }
    return _submit(
      body,
      (onNotice) => GitWorkingTree.at(gitRoot).commitAll(
        message: message,
        push: push,
        reviewedFingerprint: fingerprint,
        onNotice: onNotice,
      ),
    );
  });

  Future<Response> _submitPush(Request request) => _answering(() async {
    final Map<String, dynamic> body = await _jsonBody(request);
    final String gitRoot = await _repoNamedIn(body);
    return _submit(
      body,
      (onNotice) =>
          GitWorkingTree.at(gitRoot).pushCommitted(onNotice: onNotice),
    );
  });

  Response _submit(
    Map<String, dynamic> body,
    Future<void> Function(void Function(GitCommitNotice notice) onNotice)
    commitOrPush,
  ) {
    final String submissionId = _required(body, 'submissionId');
    try {
      return jsonOk(
        submissions
            .submit(
              submissionId: submissionId,
              repoId: _required(body, 'repoId'),
              commitOrPush: commitOrPush,
            )
            .toJson(),
      );
    } on RepoCommitFailed catch (error) {
      throw _Refused(error.message, status: 409);
    }
  }

  Response _submissionStatus(Request request, String submissionId) {
    final RepoCommitSubmission? submission = submissions.find(submissionId);
    if (submission == null) {
      return jsonError('No such commit on this Mac', status: 404);
    }
    return jsonOk(submission.toJson());
  }

  /// What this Mac's checkout says of the commits feedback put on main.
  Future<Response> _readLandedRepo(Request request) => _answering(() async {
    final Map<String, dynamic> body = await _jsonBody(request);
    final Object? runs = body['runs'];
    if (runs is! List<dynamic>) {
      throw const _Refused('runs must be a list', status: 400);
    }
    final LandedRepo repo = await knownRepos.sourceRepos.landedRepo(
      _required(body, 'repo'),
      [for (final run in runs) CommitRun.fromJson(run as Map<String, dynamic>)],
    );
    return jsonOk(repo.toJson());
  });

  /// A picture of a feedback's diff, which arrives at the phone as text.
  Future<Response> _readLandedImage(Request request) => _answering(() async {
    final Map<String, dynamic> body = await _jsonBody(request);
    final DiffImagePreview image = await knownRepos.sourceRepos.landedImage(
      _required(body, 'repo'),
      DiffBlobs(
        before: body['before'] as String?,
        after: body['after'] as String?,
      ),
    );
    return jsonOk(image.toJson());
  });

  /// Answers at once; sizes show up in later answers to [_recount].
  Future<Response> _measureLineAge(Request request) => _answering(() async {
    await knownRepos.refresh();
    unawaited(knownRepos.sourceRepos.measureLineAge(knownRepos.projects));
    return jsonOk({'ok': true});
  });

  /// Streams [LineAgeUpdate]s up to the final report. A phone that leaves does
  /// not stop the measuring, whose result is stored for next time.
  Future<Response> _streamLineAge(Request request) => _answering(() async {
    final Map<String, String> query = request.url.queryParameters;
    final LineAgeAnalysis analysis = query['fleet'] == 'true'
        ? knownRepos.sourceRepos.fleetLineAge()
        : knownRepos.sourceRepos.lineAgeOf(switch (query['checkout']) {
            // A shared package, which the project list does not show.
            final String repoPath => (await knownRepos.sourceRepos.landedRepo(
              repoPath,
              const [],
            )).gitRoot,
            null => await _repoNamedIn(query),
          });
    return Response.ok(
      _lineAgeUpdates(analysis).map(
        (update) => utf8.encode('data: ${jsonEncode(update.toJson())}\n\n'),
      ),
      headers: DeployHttpSse.headers,
      context: DeployHttpSse.context,
    );
  });

  Stream<LineAgeUpdate> _lineAgeUpdates(LineAgeAnalysis analysis) {
    final updates = StreamController<LineAgeUpdate>();
    final sinceProgress = Stopwatch()..start();
    final sincePartial = Stopwatch();
    void send(LineAgeUpdate update) {
      // Nobody listens once the phone has left.
      if (updates.hasListener) updates.add(update);
    }

    LineAgeReported reported(LineAgeReport report, {required bool isFinal}) =>
        LineAgeReported(
          report: report,
          isFinal: isFinal,
          extraCaption: analysis.extraCaption(report),
          domainByFile: analysis.domainByFile(report),
        );

    Future<void> measure() async {
      try {
        final LineAgeReport report = await analysis.analyzeOrCached(
          onProgress: (progress) {
            if (sinceProgress.elapsedMilliseconds < 150) return;
            sinceProgress.reset();
            send(LineAgeMeasuring(progress));
          },
          // The fleet's report grows repo by repo, and each one is large.
          onPartialReport: (partial) {
            if (sincePartial.isRunning &&
                sincePartial.elapsedMilliseconds < 2000) {
              return;
            }
            sincePartial
              ..reset()
              ..start();
            send(reported(partial, isFinal: false));
          },
        );
        send(reported(report, isFinal: true));
      } on LineAgeAnalysisCancelled {
        send(const LineAgeFailed('Measuring was cancelled on the Mac.'));
      } catch (error, stackTrace) {
        _log.warn('Line age of ${analysis.title} failed', error, stackTrace);
        send(LineAgeFailed(error.toString()));
      }
      unawaited(updates.close());
    }

    updates.onListen = () => unawaited(measure());
    return updates.stream;
  }

  Future<UncommittedDiff> _diffNamedIn(Map<String, String> query) async {
    if (query['sessionId'] case final sessionId?) {
      return _sessionDiff(sessionId, gitRoot: _required(query, 'gitRoot'));
    }
    final String? projectId = query['projectId'];
    if (projectId == null) {
      return knownRepos.sourceRepos.workingTreeOf(await _repoNamedIn(query));
    }
    final project = await knownRepos.projectOf(projectId);
    if (project == null) {
      throw const _Refused('No such project in a repo', status: 404);
    }
    return knownRepos.sourceRepos.folderDiffOf(project);
  }

  /// Looked up among the open sessions, so a request names no folder of its own.
  Future<UncommittedDiff> _sessionDiff(
    String sessionId, {
    required String gitRoot,
  }) async {
    for (final agent in (await readOpenAgents()).agents) {
      if (agent.sessionId != sessionId) continue;
      for (final repoDiff in agent.repoDiffs) {
        if (repoDiff.gitRoot == gitRoot) {
          return knownRepos.sourceRepos.sessionDiffOf(agent, repoDiff);
        }
      }
      // Committed since the phone listed it.
      return _CommittedSessionDiff(name: path.basename(gitRoot));
    }
    throw const _Refused('That session has closed', status: 404);
  }

  Future<String> _repoNamedIn(Map<String, dynamic> fields) async {
    final String? gitRoot = await knownRepos.gitRootOf(
      _required(fields, 'repoId'),
    );
    if (gitRoot == null) throw const _Refused('No such repo', status: 404);
    return gitRoot;
  }

  static String _required(Map<String, dynamic> fields, String name) {
    final Object? field = fields[name];
    if (field is String && field.isNotEmpty) return field;
    throw _Refused('$name is required', status: 400);
  }

  static Future<Map<String, dynamic>> _jsonBody(Request request) async {
    try {
      final Object? body = jsonDecode(await request.readAsString());
      if (body is Map<String, dynamic>) return body;
    } on FormatException {
      // Refused below, like any other body that is not an object.
    }
    throw const _Refused('The request body must be JSON', status: 400);
  }

  Future<Response> _answering(Future<Response> Function() answer) async {
    try {
      return await answer();
    } on _Refused catch (refusal) {
      return jsonError(refusal.message, status: refusal.status);
    } catch (error) {
      return jsonError(error.toString(), status: 500);
    }
  }
}

class const _Refused(final String message, {required final int status})
    implements Exception;

/// What an open session has left to read in a repo once it has all been
/// committed.
class const _CommittedSessionDiff({@override required final String name})
    implements UncommittedDiff {
  @override
  Future<UncommittedChanges> readChanges() async => const UncommittedChanges(
    files: [],
    counts: UncommittedChangeCounts(added: 0, removed: 0, isClean: true),
    hasPushRemote: false,
    fingerprint: null,
    contractTypes: DartContractTypes(),
  );

  @override
  Future<FileDiff> readWholeFile(String filePath) async =>
      throw const _Refused('That file has been committed', status: 404);
}
