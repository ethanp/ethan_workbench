import 'dart:convert';
import 'dart:io';

import 'package:ethan_utils/ethan_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as path;
import 'package:shelf/shelf.dart' as shelf;
import 'package:workbench/agents/agent_change_log.dart';
import 'package:workbench/agents/agents_at_work.dart';
import 'package:workbench/agents/change_hook_check.dart';
import 'package:workbench/agents/deploy_requests.dart';
import 'package:workbench/agents/open_agent_sessions.dart';
import 'package:workbench/commit/repo_working_tree.dart';
import 'package:workbench/commit/uncommitted_changes.dart';
import 'package:workbench/commit/uncommitted_changes_cache.dart';
import 'package:workbench/commit/file_diff.dart';
import 'package:workbench/line_age/line_age_cache.dart';
import 'package:workbench/line_age/line_age_report.dart';
import 'package:workbench/phone/deploy_http_client.dart';
import 'package:workbench/phone/route_to_daemon.dart';
import 'package:workbench/phone/server_request_exception.dart';
import 'package:workbench/phone/remote_source_repos.dart';
import 'package:workbench/phone/remote_working_tree.dart';
import 'package:workbench/projects/source_repos_snapshot.dart';
import 'package:workbench/server/deploy_server.dart';
import 'package:workbench/commit/landed_repo.dart';
import 'package:workbench/server/server_config.dart';
import 'package:workbench/version_skew/workbench_version.dart';

const _password = 'test-password';

/// The phone's own client against the service's real handler, over real git
/// repos in a temp folder. Only the network in between is simulated.
void main() {
  late Directory workspace;
  late Directory books;
  late shelf.Handler service;
  late DeployServer server;

  DeployServer startService() => DeployServer(
    config: ServerConfig(
      port: 18793,
      flutterRoots: [path.join(workspace.path, 'Flutter')],
      deployRbPath: '',
    ),
  );

  setUp(() {
    dotenv.loadFromString(envString: 'SERVER_PASSWORD=$_password');
    UncommittedChangesCache.instance.resetForTest();
    LineAgeCache.instance.resetForTest();
    workspace = Directory.systemTemp.createTempSync('repo_routes_');
    books = _committedRepo(workspace, 'Flutter/books');
    server = startService();
    service = server.buildHandler();
  });
  tearDown(() async {
    await server.dispose();
    workspace.deleteSync(recursive: true);
  });

  DeployServerClient clientOver(
    Future<http.Response> Function(http.Request request) network,
  ) => DeployServerClient(
    requestedBy: 'test',
    route: RouteOnThisMac(baseUrl: 'http://mac.test', password: _password),
    httpClient: MockClient(network),
  );

  RemoteSourceRepos reposOver(DeployServerClient client) => RemoteSourceRepos(
    server: client,
    readRepos: () => client.postJson(
      '/repos/recount',
      const {},
      SourceReposSnapshot.fromJson,
    ),
  );

  Future<http.Response> reachService(http.Request request) async {
    final shelf.Response response = await service(
      shelf.Request(
        request.method,
        request.url,
        headers: request.headers,
        body: request.bodyBytes,
      ),
    );
    return http.Response.bytes(
      await response.read().expand((bytes) => bytes).toList(),
      response.statusCode,
      headers: {...response.headers}..remove('content-length'),
    );
  }

  RemoteWorkingTree phoneTree(
    Future<http.Response> Function(http.Request request) network,
  ) => RemoteWorkingTree(
    server: clientOver(network),
    repoId: 'Flutter/books',
    name: 'books',
    askAgainAfter: const Duration(milliseconds: 20),
    retryAfter: const Duration(milliseconds: 20),
  );

  test('every answer states the version, a refusal too', () async {
    addTearDown(() => WorkbenchVersion.running = null);
    WorkbenchVersion.running = WorkbenchVersion.tryParse('1798800000');
    for (final password in [_password, 'wrong']) {
      final shelf.Response response = await service(
        shelf.Request(
          'GET',
          Uri.parse('http://mac.test/plans'),
          headers: {'Authorization': 'Bearer $password'},
        ),
      );
      expect(response.headers[WorkbenchVersion.headerName], '1798800000');
    }
  });

  test('a session whose changes were committed since they were listed has '
      'nothing left to read', () async {
    final String claudeFolder = path.join(workspace.path, 'claude');
    File(path.join(claudeFolder, 'sessions', '1.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode({
          'pid': 1,
          'sessionId': 'resolved',
          'name': 'Feedback',
          'status': 'idle',
        }),
      );
    await server.dispose();
    server = DeployServer(
      config: ServerConfig(
        port: 18793,
        flutterRoots: [path.join(workspace.path, 'Flutter')],
        deployRbPath: '',
      ),
      agentsAtWork: AgentsAtWork(
        openSessions: OpenAgentSessions(
          claudeFolder: claudeFolder,
          whichAreRunning: (processIds) async => processIds.toSet(),
        ),
        changeLog: AgentChangeLog(
          folder: path.join(claudeFolder, 'agent-work'),
        ),
        changeHookCheck: ChangeHookCheck(claudeFolder: claudeFolder),
        deployRequests: DeployRequests(),
      ),
    );
    service = server.buildHandler();
    RemoteDiff sessionDiff(String sessionId) => RemoteDiff(
      server: clientOver(reachService),
      query: {'sessionId': sessionId, 'gitRoot': books.path},
      name: 'books',
    );

    final UncommittedChanges changes = await sessionDiff('resolved')
        .readChanges();

    expect(changes.files, isEmpty);
    await expectLater(sessionDiff('closed').readChanges(), throwsA(anything));
  });

  group('refuses', () {
    for (final (String method, String target) in [
      ('GET', '/repos'),
      ('POST', '/repos/recount'),
      ('GET', '/repos/changes?repoId=Flutter/books'),
      ('GET', '/repos/changes/file?repoId=Flutter/books&path=lib/a.dart'),
      ('POST', '/repos/draft-message'),
      ('POST', '/repos/commit'),
      ('POST', '/repos/push'),
      ('GET', '/repos/submissions/any'),
      ('POST', '/repos/line-age/measure'),
      ('GET', '/repos/line-age?repoId=Flutter/books'),
    ]) {
      test('$method $target without or with a wrong password', () async {
        for (final Map<String, String> headers in [
          const {},
          const {'Authorization': 'Bearer wrong'},
        ]) {
          final shelf.Response response = await service(
            shelf.Request(
              method,
              Uri.parse('http://mac.test$target'),
              headers: headers,
              body: method == 'POST' ? '{}' : null,
            ),
          );
          expect(response.statusCode, 401);
          expect(await response.readAsString(), isNot(contains('class')));
        }
      });
    }

    test('any repo or path the project list does not show', () async {
      final Directory outside = _committedRepo(workspace, 'elsewhere/secret');
      _edit(outside);
      _edit(books);
      final client = clientOver(reachService);
      for (final repoId in [
        'elsewhere/secret',
        outside.path,
        books.path,
        'Flutter/books/../../elsewhere/secret',
        'Flutter/../Flutter/books',
        '..',
        '/',
      ]) {
        await expectLater(
          client.getJson(
            '/repos/changes',
            (json) => json,
            query: {'repoId': repoId},
          ),
          throwsA(_httpStatus(404)),
          reason: repoId,
        );
        await expectLater(
          client.postJson('/repos/commit', {
            'repoId': repoId,
            'submissionId': 'one',
            'message': 'No',
            'fingerprint': 'any',
            'push': true,
          }, (json) => json),
          throwsA(_httpStatus(404)),
          reason: repoId,
        );
      }
      await expectLater(
        client.getJson(
          '/repos/changes/file',
          (json) => json,
          query: {
            'repoId': 'Flutter/books',
            'path': '../../elsewhere/secret/lib/a.dart',
          },
        ),
        throwsA(isA<ServerRequestException>()),
      );
      expect(_commitCount(outside), 1);
      expect(_commitCount(books), 1);
    });
  });

  test('lists repo groups, source-only repos and their counts', () async {
    final Directory monorepo = _committedRepo(
      workspace,
      'Flutter/viewer',
      pubspec: false,
    );
    for (final app in ['apps/one', 'apps/two']) {
      File(path.join(monorepo.path, app, 'pubspec.yaml'))
        ..createSync(recursive: true)
        ..writeAsStringSync('name: x\n');
    }
    _edit(books);
    final repos = reposOver(clientOver(reachService));
    await repos.refreshCounts(const []);

    final List projects = await clientOver(reachService).listProjects();
    expect(projects, hasLength(3));
    final booksRoot = repos.gitRootOf(
      path.join(workspace.path, 'Flutter', 'books'),
    )!;
    expect(repos.repoCounts(booksRoot)!.added, 1);
    expect(
      repos.gitRootOf(path.join(monorepo.path, 'apps', 'one')),
      repos.gitRootOf(path.join(monorepo.path, 'apps', 'two')),
    );
    repos.dispose();
  });

  test('what feedback landed reads back with its commits and GitHub page, '
      'from a package the list does not show too', () async {
    final Directory shared = _committedRepo(
      workspace,
      'Flutter/shared_ui',
      pubspec: false,
    );
    String git(List<String> args) =>
        (Process.runSync('git', args, workingDirectory: shared.path).stdout
                as String)
            .trim();
    final String base = git(['rev-parse', 'HEAD']);
    for (final subject in ['Widen the padding', 'Tighten the rows']) {
      git([
        '-c',
        'user.name=Test',
        '-c',
        'user.email=test@example.com',
        'commit',
        '--allow-empty',
        '-m',
        subject,
      ]);
    }
    final String head = git(['rev-parse', 'HEAD']);
    git(['remote', 'add', 'origin', 'git@github.com:someone/shared_ui.git']);
    final repos = reposOver(clientOver(reachService));

    final LandedRepo landed = await repos.landedRepo('Flutter/shared_ui', [
      CommitRun(base: base, head: head),
    ]);

    expect(landed.commits.map((commit) => commit.subject), [
      'Tighten the rows',
      'Widen the padding',
    ]);
    expect(
      '${landed.pageOf(landed.commits.first)}',
      'https://github.com/someone/shared_ui/commit/$head',
    );
    expect(landed.uncommitted!.isClean, isTrue);
    for (final outside in ['..', 'Flutter/../..', 'Flutter/missing']) {
      await expectLater(
        repos.landedRepo(outside, const []),
        throwsA(anything),
        reason: outside,
      );
    }
    repos.dispose();
  });

  test(
    "reads the two versions a feedback's diff names for a picture",
    () async {
      String git(List<String> args) =>
          (Process.runSync('git', args, workingDirectory: books.path).stdout
                  as String)
              .trim();
      final picture = File(path.join(books.path, 'shot.png'));
      picture.writeAsBytesSync([137, 80, 78, 71, 0, 1]);
      git(['add', 'shot.png']);
      final String before = git(['rev-parse', '--short', ':shot.png']);
      // Not committed: a feedback session's snapshot stores such a version.
      picture.writeAsBytesSync([137, 80, 78, 71, 0, 2]);
      final String after = git(['hash-object', '-w', 'shot.png'])
          .substring(0, 7);
      final repos = reposOver(clientOver(reachService));

      final DiffImagePreview image = await repos.landedImage(
        'Flutter/books',
        DiffBlobs(before: before, after: after),
      );

      expect(image.before, [137, 80, 78, 71, 0, 1]);
      expect(image.after, [137, 80, 78, 71, 0, 2]);
      for (final unreadable in ['HEAD:shot.png', '--all', 'ffffffff']) {
        await expectLater(
          repos.landedImage(
            'Flutter/books',
            DiffBlobs(before: unreadable, after: null),
          ),
          throwsA(anything),
          reason: unreadable,
        );
      }
      repos.dispose();
    },
  );

  test('commits what was reviewed and pushes it', () async {
    final Directory remote = _bareRemote(workspace, books);
    _edit(books);
    final RemoteWorkingTree tree = phoneTree(reachService);
    final notices = <String>[];
    await tree.commitAll(
      message: 'Add class B',
      reviewed: await tree.readChanges(),
      onNotice: (notice) => notices.add(notice.text),
    );
    expect(_headSubject(books), 'Add class B');
    expect(
      _git(workspace, ['--git-dir=${remote.path}', 'log', '-1', '--pretty=%s']),
      'Add class B',
    );
    expect(notices, contains(startsWith('Committed')));
  });

  test('a repo changed after the review is not committed', () async {
    _edit(books);
    final RemoteWorkingTree tree = phoneTree(reachService);
    final UncommittedChanges reviewed = await tree.readChanges();
    File(path.join(books.path, 'lib', 'late.dart')).writeAsStringSync('late\n');
    await expectLater(
      tree.commitAll(message: 'No', reviewed: reviewed, onNotice: (_) {}),
      throwsA(_failure(RepoCommitFailureKind.reviewOutdated)),
    );
    expect(_commitCount(books), 1);
    expect(_git(books, ['diff', '--cached', '--name-only']), isEmpty);
  });

  test('a failed push is told apart, and can be pushed again', () async {
    final remotePath = path.join(workspace.path, 'late.git');
    _git(books, ['remote', 'add', 'origin', remotePath]);
    _edit(books);
    final RemoteWorkingTree tree = phoneTree(reachService);
    await expectLater(
      tree.commitAll(
        message: 'Add class B',
        reviewed: await tree.readChanges(),
        onNotice: (_) {},
      ),
      throwsA(_failure(RepoCommitFailureKind.committedNotPushed)),
    );
    expect(_headSubject(books), 'Add class B');
    _git(workspace, ['init', '--bare', remotePath]);
    await tree.pushCommitted(onNotice: (_) {});
    expect(_commitCount(books), 2);
    expect(_git(books, ['status', '-sb']), isNot(contains('ahead')));
  });

  test('a lost answer is asked for again and commits once', () async {
    _edit(books);
    var lostAnswers = 0;
    final submissionIds = <String>{};
    final RemoteWorkingTree tree = phoneTree((request) async {
      final http.Response response = await reachService(request);
      if (request.url.path == '/repos/commit') {
        submissionIds.add(
          (jsonDecode(request.body) as Map<String, dynamic>)['submissionId']
              as String,
        );
        if (lostAnswers++ < 3) throw http.ClientException('Connection reset');
      }
      return response;
    });
    final notices = <String>[];
    await tree.commitAll(
      message: 'Add class B',
      reviewed: await tree.readChanges(),
      onNotice: (notice) => notices.add(notice.text),
    );
    expect(lostAnswers, 4);
    expect(submissionIds, hasLength(1));
    expect(_commitCount(books), 2);
    expect(notices, contains(contains("it won't commit twice")));
  });

  test('a Mac out of reach from the start commits nothing', () async {
    _edit(books);
    final UncommittedChanges reviewed = await phoneTree(reachService)
        .readChanges();
    await expectLater(
      phoneTree(
        (request) async => throw http.ClientException('Connection refused'),
      ).commitAll(message: 'No', reviewed: reviewed, onNotice: (_) {}),
      throwsA(_failure(RepoCommitFailureKind.nothingCommitted)),
    );
  });

  test('a Mac that never answers again is never reported as success', () async {
    _edit(books);
    final RemoteWorkingTree tree = phoneTree(reachService);
    final UncommittedChanges reviewed = await tree.readChanges();
    await expectLater(
      phoneTree(
        (request) async {
          await reachService(request);
          throw http.ClientException('Connection reset');
        },
      ).commitAll(message: 'Add class B', reviewed: reviewed, onNotice: (_) {}),
      throwsA(_failure(RepoCommitFailureKind.outcomeUnknown)),
    );
    await _until(() => _commitCount(books) == 2);
  });

  test('a service restarted mid-commit does not commit twice', () async {
    _edit(books);
    final DeployServer first = server;
    addTearDown(first.dispose);
    var restarted = false;
    final RemoteWorkingTree tree = phoneTree((request) async {
      if (request.url.path != '/repos/commit' || restarted) {
        return reachService(request);
      }
      await reachService(request);
      await _until(() => _commitCount(books) == 2);
      server = startService();
      service = server.buildHandler();
      restarted = true;
      throw http.ClientException('Connection reset');
    });
    await expectLater(
      tree.commitAll(
        message: 'Add class B',
        reviewed: await tree.readChanges(),
        onNotice: (_) {},
      ),
      throwsA(_failure(RepoCommitFailureKind.outcomeUnknown)),
    );
    expect(_commitCount(books), 2);
  });

  test('two different submissions for one repo do not both run', () async {
    final heldCommit = _HeldCommit.of(books);
    _edit(books);
    final RemoteWorkingTree tree = phoneTree(reachService);
    final UncommittedChanges reviewed = await tree.readChanges();
    final Future<void> first = tree.commitAll(
      message: 'First',
      reviewed: reviewed,
      onNotice: (_) {},
    );
    await heldCommit.started;
    await expectLater(
      tree.commitAll(message: 'Second', reviewed: reviewed, onNotice: (_) {}),
      throwsA(_failure(RepoCommitFailureKind.nothingCommitted)),
    );
    heldCommit.release();
    await first;
    expect(_headSubject(books), 'First');
    expect(_commitCount(books), 2);
  });

  test('a commit under way holds back a scheduled restart', () async {
    var restarts = 0;
    final restarting = DeployServer(
      config: server.config,
      onExitRequested: () => restarts++,
      daemonCompileProblem: () async => null,
    );
    addTearDown(restarting.dispose);
    service = restarting.buildHandler();
    final heldCommit = _HeldCommit.of(books);
    _edit(books);
    final RemoteWorkingTree tree = phoneTree(reachService);
    final Future<void> commit = tree.commitAll(
      message: 'Add class B',
      reviewed: await tree.readChanges(),
      onNotice: (_) {},
    );
    await heldCommit.started;
    expect((await restarting.enqueueRestartAfterQueue()).isRestarting, isFalse);
    heldCommit.release();
    await commit;
    await _until(() => restarts == 1);
    expect(_commitCount(books), 2);
  });

  test('a long diff comes in parts, and secrets stay on the Mac', () async {
    File(
      path.join(books.path, 'lib', 'long.dart'),
    ).writeAsStringSync([for (var i = 0; i < 1000; i++) 'line $i'].join('\n'));
    File(path.join(books.path, '.env')).writeAsStringSync('TOKEN=hush\n');
    File(path.join(books.path, 'blob.bin')).writeAsBytesSync([0, 1, 2, 0]);
    final RemoteWorkingTree tree = phoneTree((request) async {
      final http.Response response = await reachService(request);
      expect(response.body, isNot(contains('hush')));
      return response;
    });
    final UncommittedChanges changes = await tree.readChanges();
    FileDiff named(String filePath) =>
        changes.files.singleWhere((file) => file.path == filePath);

    final FileDiff long = named('lib/long.dart');
    expect(long.added, 1000);
    expect(long.lines, hasLength(400));
    expect(long.omittedLineCount, 601);
    final FileDiff whole = await tree.readWholeFile(long.path);
    expect(whole.omittedLineCount, 0);
    expect(whole.lines.last.text, contains('line 999'));

    expect(named('.env').contentsStayOnMac, isTrue);
    expect((await tree.readWholeFile('.env')).lines, isEmpty);
    expect(named('blob.bin').isBinary, isTrue);
    expect(named('blob.bin').isUntracked, isTrue);
  });

  test('Line age arrives with the grouping only the Mac can read', () async {
    File(path.join(books.path, 'line_age.yaml'))
        .writeAsStringSync('user_code:\n  Reading: lib\n');
    final List<Map<String, dynamic>> updates = [
      for (final line in (await (await service(
        shelf.Request(
          'GET',
          Uri.parse('http://mac.test/repos/line-age?repoId=Flutter/books'),
          headers: const {'Authorization': 'Bearer $_password'},
        ),
      )).readAsString()).split('\n'))
        if (line.startsWith('data: '))
          jsonDecode(line.substring(6)) as Map<String, dynamic>,
    ];
    expect(updates.last['type'], 'report');
    expect(updates.last['isFinal'], isTrue);
    final report = LineAgeReport.fromJson(
      updates.last['report'] as Map<String, dynamic>,
    );
    expect(report.totalLines, greaterThan(0));
    expect(updates.last['domainByFile'], {'lib/a.dart': 'Reading'});
  });
}

Matcher _httpStatus(int statusCode) => isA<ServerRequestException>().having(
  (error) => error.statusCode,
  'statusCode',
  statusCode,
);

Matcher _failure(RepoCommitFailureKind kind) =>
    isA<RepoCommitFailed>().having((failure) => failure.kind, 'kind', kind);

/// A repo whose next commit waits in its pre-commit hook until [release], so a
/// test acts while it is under way without sleeping. The hook gives up after
/// 10 s, so a failed test leaves no process behind.
class _HeldCommit._(final File _startedMarker, final File _releaseMarker) {
  factory of(Directory repo) {
    final hooks = path.join(repo.path, '.git/hooks');
    final held = _HeldCommit._(
      File(path.join(hooks, 'commit-started')),
      File(path.join(hooks, 'commit-released')),
    );
    final hook = File(path.join(hooks, 'pre-commit'))
      ..createSync(recursive: true)
      ..writeAsStringSync(
        '#!/bin/sh\n'
        'touch "${held._startedMarker.path}"\n'
        'for wait in \$(seq 500); do\n'
        '  [ -e "${held._releaseMarker.path}" ] && exit 0\n'
        '  sleep 0.02\n'
        'done\n'
        'exit 1\n',
      );
    Process.runSync('chmod', ['+x', hook.path]);
    return held;
  }

  Future<void> get started => _until(_startedMarker.existsSync);

  void release() => _releaseMarker.createSync();
}

Future<void> _until(bool Function() isReached) async {
  for (var attempt = 0; attempt < 250; attempt++) {
    if (isReached()) return;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  fail('Not reached within 5 seconds.');
}

Directory _committedRepo(
  Directory workspace,
  String relativePath, {
  bool pubspec = true,
}) {
  final repo = Directory(path.join(workspace.path, relativePath))
    ..createSync(recursive: true);
  _git(repo, ['init', '-b', 'main']);
  _git(repo, ['config', 'user.email', 'test@example.com']);
  _git(repo, ['config', 'user.name', 'Test']);
  if (pubspec) {
    File(path.join(repo.path, 'pubspec.yaml')).writeAsStringSync('name: x\n');
  }
  File(path.join(repo.path, 'lib', 'a.dart'))
    ..createSync(recursive: true)
    ..writeAsStringSync('class A {}\n');
  _git(repo, ['add', '.']);
  _git(repo, ['commit', '-m', 'Initial']);
  return repo;
}

void _edit(Directory repo) =>
    File(path.join(repo.path, 'lib', 'a.dart'))
        .writeAsStringSync('class A {}\nclass B {}\n');

Directory _bareRemote(Directory workspace, Directory repo) {
  final remote = Directory(path.join(workspace.path, 'remote.git'));
  _git(workspace, ['init', '--bare', remote.path]);
  _git(repo, ['remote', 'add', 'origin', remote.path]);
  return remote;
}

String _headSubject(Directory repo) => _git(repo, ['log', '-1', '--pretty=%s']);

int _commitCount(Directory repo) =>
    int.parse(_git(repo, ['rev-list', '--count', 'HEAD']));

String _git(Directory directory, List<String> args) {
  final ProcessResult process = Process.runSync(
    'git',
    args,
    workingDirectory: directory.path,
  );
  if (process.exitCode != 0) fail('git ${args.join(' ')}: ${process.stderr}');
  return (process.stdout as String).trim();
}
