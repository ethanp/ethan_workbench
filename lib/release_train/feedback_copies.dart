import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;

import 'exclusive_file_lock.dart';
import 'git_checkout.dart';
import 'owed_landings.dart';
import 'train_queue.dart';

/// Something the session has to deal with, said so that it can.
class const CannotLand(final String message) implements Exception {
  @override
  String toString() => message;
}

/// Commits a repo has had from a copy: those after [base] up to [head].
class const CommitRange({
  required final String repo,
  required final String base,
  required final String head,
}) {
  factory fromJson(Map<String, dynamic> json) => CommitRange(
    repo: json['repo'] as String,
    base: json['base'] as String,
    head: json['head'] as String,
  );

  Map<String, String> toJson() => {'repo': repo, 'base': base, 'head': head};
}

/// The files a copy holds that main does not, by their path under the code
/// root, and a fingerprint of what is in them that a commit leaves unchanged.
class const UnlandedChanges({
  required final List<String> files,
  required final String fingerprint,
}) {
  Map<String, Object> toJson() => {'files': files, 'fingerprint': fingerprint};
}

/// A repo of a copy that holds something its main does not.
class const _UnlandedRepo({
  required final String repo,
  required final String copy,
  required final String original,
  required final GitCheckout git,
  required final bool hasUncommitted,
  required final int commitCount,
  required final String main,
});

/// Gives each feedback session a copy of the code to itself, so its unfinished
/// work never sits in the checkouts under `Active/`, and brings it back once it
/// may ship. A copy is a folder in `.feedback_copies/` with a git worktree of
/// every repo but agent-rules, laid out as under `Active/` so that paths between
/// repos hold. Worktrees are detached: no branch is ever made.
///
/// Feedback finds its copy by the link `.feedback_copies/<first 8 of its id>`.
/// Any number of items can link to one copy, since a session at work may be
/// given more.
class FeedbackCopies(
  /// `Active/`.
  final String codeRoot, {
  final String flutter = '/opt/homebrew/share/flutter/bin/flutter',
}) {
  /// The copy the release train stacks and checks what it ships in.
  static const stagingId = '00000000';

  /// The copy of main that whole suites owed after a landing run in.
  static const fullSuiteId = '00000001';

  /// Its hooks point every agent's rules and skills at the checkout they run
  /// in, so a copy of it would take over the live ones. It is edited in place.
  static const _repoWithoutCopy = 'agent-rules';

  /// In a copy: every run of commits it has put on a main, oldest first.
  static const _landedCommitsFile = '.landed_commits.json';
  static const _landedInputsFile = '.landed_inputs.json';

  /// Ends the name of a copy whose removal has begun.
  static const _halfRemoved = '.removing';

  /// In a copy made for an item that left one others still use: a link to it.
  static const earlierCopy = 'earlier_copy';

  /// Committed by mistake or not, their contents are not sent anywhere.
  static final List<String> _secretFiles = [
    for (final name in [
      '.env',
      '.env.*',
      '*.env',
      '*.pem',
      '*.key',
      '*.p8',
      '*.p12',
      '*.mobileprovision',
    ])
      ':(exclude,glob)**/$name',
  ];

  /// A session's temporary files, such as the sides of a merge, are shown but
  /// not counted as its work.
  static const _scratchFiles = ':(exclude,glob)**/zz_*';

  /// What git ignores and a checkout still needs to run its tests. The rest is
  /// builds and editor files.
  static final _neededName = RegExp(
    r'^(.*\.env|\.real_data|\.dart_tool|pubspec\.lock|.*\.(g|freezed)\.dart)$',
  );
  static final _settingsOrRealData = RegExp(r'^(.*\.env|\.real_data)$');

  /// What `build_runner` writes beside its source.
  static final _generatedSuffix = RegExp(r'\.(g|freezed)\.dart$');

  static final _idPattern = RegExp(r'^[0-9a-f]{8}(-|$)');
  static final _idName = RegExp(r'^[0-9a-f]{8}$');

  /// `copy_<the id it was made for>`, numbered when that one had a copy before.
  static final _copyName = RegExp(r'^copy_[0-9a-f]{8}(_\d+)?$');

  String get root => path.join(codeRoot, '.feedback_copies');

  /// Held while a hand-over makes a copy and files its item, and while copies
  /// are pruned: between the two the copy is of no item yet.
  Future<ExclusiveFileLock> takeHandOverLock() async {
    await Directory(root).create(recursive: true);
    return ExclusiveFileLock.take(path.join(root, '.hand_over.lock'));
  }

  /// Where the commits of a change handed over from main stay until a train has
  /// landed them.
  static String handOverBranchOf(String copyName) =>
      'handover/${copyName.substring('copy_'.length, 'copy_12345678'.length)}';

  String folderOf(String id) {
    if (!_idPattern.hasMatch(id)) throw CannotLand('Not a feedback id: $id');
    return path.join(root, id.substring(0, 8));
  }

  bool _isComplete(String copyName) =>
      File(path.join(root, copyName, '.complete')).existsSync();

  bool _isCheckout(String folder) =>
      FileSystemEntity.typeSync(path.join(folder, '.git')) !=
      FileSystemEntityType.notFound;

  /// The name of the copy that [id] works in.
  String copyNameOf(String id) {
    final String? name = _copyLinkedBy(path.basename(folderOf(id)));
    if (name == null || !_isComplete(name)) {
      throw CannotLand('There is no copy of the code for $id.');
    }
    return name;
  }

  /// Every repo there is, the one with the agents' rules included, by its path
  /// under the code root.
  List<String> reposWithRules() {
    Iterable<String> under(String folder) =>
        Directory(path.join(codeRoot, folder))
            .listSync(followLinks: false)
            .whereType<Directory>()
            .map(
              (directory) => path.normalize(
                path.join(folder, path.basename(directory.path)),
              ),
            );
    return [
      for (final repo in [...under('.'), ...under('Flutter')])
        if (_isCheckout(path.join(codeRoot, repo))) repo,
    ]..sort();
  }

  /// Every repo that is copied, by its path under the code root.
  List<String> repos() => [
    for (final repo in reposWithRules())
      if (repo != _repoWithoutCopy) repo,
  ];

  /// The ids, cut to 8, whose feedback works in the copy [name].
  List<String> sharersOf(String name) => [
    if (Directory(root).existsSync())
      for (final entry in Directory(root).listSync(followLinks: false))
        if (_idName.hasMatch(path.basename(entry.path)) &&
            _copyLinkedBy(path.basename(entry.path)) == name)
          path.basename(entry.path),
  ]..sort();

  /// The name of the copy that [idName] links to, or null.
  String? _copyLinkedBy(String idName) {
    final link = Link(path.join(root, idName));
    if (FileSystemEntity.typeSync(link.path, followLinks: false) !=
        FileSystemEntityType.link) {
      return null;
    }
    try {
      return path.basename(link.resolveSymbolicLinksSync());
    } on FileSystemException {
      return null;
    }
  }

  /// Resolves to the folder of its copy. Another round of the same feedback goes
  /// on with what is there, unless others share that: their session may still
  /// work in it.
  Future<String> make(String id) async {
    final String name = path.basename(folderOf(id));
    final String? earlier = _copyLinkedBy(name);
    if (earlier != null && sharersOf(earlier).length == 1) {
      return path.join(root, earlier);
    }
    // A copy that was not finished is made again; any other belongs to someone.
    var own = 'copy_$name';
    for (var number = 2; _isComplete(own); number++) {
      own = 'copy_${name}_$number';
    }
    await _makeCopy(path.join(root, own));
    if (earlier != null) {
      await Link(path.join(root, own, earlierCopy)).create('../$earlier');
    }
    await _link(name, own);
    return path.join(root, own);
  }

  /// Has [id], which no session has worked on yet, work in the copy that [other]
  /// has.
  Future<void> join(String id, String other) async {
    final String? copy = _copyLinkedBy(path.basename(folderOf(other)));
    if (copy == null || !_isComplete(copy)) {
      throw CannotLand('$other has no copy of the code to share.');
    }
    await _link(path.basename(folderOf(id)), copy);
  }

  Future<void> _link(String name, String copy) async {
    await _delete(path.join(root, name));
    await Link(path.join(root, name)).create(copy);
  }

  /// From what is committed: another session's unfinished edits stay out.
  Future<void> _makeCopy(String folder) async {
    await _remove(folder);
    for (final repo in repos()) {
      final String original = path.join(codeRoot, repo);
      final String copy = path.join(folder, repo);
      await Directory(path.dirname(copy)).create(recursive: true);
      final git = GitCheckout(original);
      await git.run(['worktree', 'prune']);
      await git.run(['worktree', 'add', '--detach', '--quiet', copy, 'HEAD']);
      for (final file in await _neededThoughIgnored(original)) {
        // Its source may be new in the checkout and not committed.
        if (_generatedSuffix.hasMatch(file) &&
            !File(path.join(copy, file.replaceFirst(_generatedSuffix, '.dart')))
                .existsSync()) {
          continue;
        }
        await _clone(path.join(original, file), path.join(copy, file));
        if (path.basename(file) == '.dart_tool') {
          await _delete(path.join(copy, file, 'flutter_build'));
        }
      }
      await _regenerate(original, copy);
    }
    await Directory(folder).create(recursive: true);
    final mcpServers = File(path.join(codeRoot, '.mcp.json'));
    if (mcpServers.existsSync()) {
      await mcpServers.copy(path.join(folder, '.mcp.json'));
    }
    await File(path.join(folder, '.complete')).writeAsString('');
  }

  /// Takes the checkout's `.env` files and real-data snapshots again, into a
  /// copy that is used again. They change without a commit, as when a data
  /// migration is followed by a new export.
  Future<void> retakeSettingsAndRealData(String folder) async {
    for (final repo in repos()) {
      final String original = path.join(codeRoot, repo);
      for (final file in await _neededThoughIgnored(original)) {
        if (!_settingsOrRealData.hasMatch(path.basename(file))) continue;
        // Removed first, so that a table no longer exported does not stay.
        await _delete(path.join(folder, repo, file));
        await _clone(path.join(original, file), path.join(folder, repo, file));
      }
    }
  }

  Future<List<String>> _neededThoughIgnored(String checkout) async => [
    for (final file in await GitCheckout(checkout).paths([
      'ls-files',
      '-z',
      '--others',
      '--ignored',
      '--exclude-standard',
      '--directory',
    ]))
      if (_neededName.hasMatch(path.basename(file)) ||
          (path.split(file).contains('assets') &&
              path.basename(file) != '.DS_Store'))
        path.normalize(file),
  ];

  /// A copy-on-write clone where the disk can, so it takes no space.
  Future<void> _clone(String from, String to) async {
    await Directory(path.dirname(to)).create(recursive: true);
    final ProcessResult copied = await Process.run('/bin/cp', [
      '-c',
      '-R',
      '-p',
      from,
      to,
    ]);
    if (copied.exitCode != 0) {
      throw CannotLand('Could not copy $from: ${copied.stderr}');
    }
  }

  /// The generated files copied over were built from the checkout's source.
  /// Where that has edits under way, builds them again from the committed
  /// source. A build that fails leaves them for the session to sort out.
  Future<void> _regenerate(String original, String copy) async {
    final Set<String> packages = {};
    for (final file in await GitCheckout(original).pendingFiles()) {
      if (!file.endsWith('.dart') || _generatedSuffix.hasMatch(file)) continue;
      String folder = path.dirname(file);
      while (folder != '.' &&
          !File(path.join(copy, folder, 'pubspec.yaml')).existsSync()) {
        folder = path.dirname(folder);
      }
      final pubspec = File(path.join(copy, folder, 'pubspec.yaml'));
      if (pubspec.existsSync() &&
          RegExp(
            r'^\s+build_runner:',
            multiLine: true,
          ).hasMatch(pubspec.readAsStringSync())) {
        packages.add(path.normalize(path.join(copy, folder)));
      }
    }
    if (packages.isEmpty) return;
    for (final folder in packages) {
      final ProcessResult build = await Process.run(flutter, [
        'pub',
        'run',
        'build_runner',
        'build',
        '--delete-conflicting-outputs',
      ], workingDirectory: folder);
      if (build.exitCode != 0) {
        stderr.writeln(
          'Generated files in $folder were not rebuilt: ${build.stderr}',
        );
      }
    }
    // A fresh copy holds no work, so whatever the build changed that git sees
    // goes.
    final git = GitCheckout(copy);
    await git.run(['checkout', '--quiet', '--', '.']);
    await git.run(['clean', '-fdq']);
  }

  /// What the copy holds that its repos' main branches do not.
  Future<List<_UnlandedRepo>> _unlanded(String folder) async {
    // At once: a session's every edit and command asks.
    final List<_UnlandedRepo?> found = await Future.wait([
      for (final repo in repos())
        () async {
          final String copy = path.join(folder, repo);
          if (!_isCheckout(copy)) return null;
          final git = GitCheckout(copy);
          final String changes = await git.run(['status', '--porcelain']);
          final String main = await GitCheckout(path.join(codeRoot, repo))
              .run(['rev-parse', 'HEAD']);
          final int commitCount = int.parse(
            await git.run(['rev-list', '--count', '$main..HEAD']),
          );
          if (changes.isEmpty && commitCount == 0) return null;
          return _UnlandedRepo(
            repo: repo,
            copy: copy,
            original: path.join(codeRoot, repo),
            git: git,
            hasUncommitted: changes.isNotEmpty,
            commitCount: commitCount,
            main: main,
          );
        }(),
    ]);
    return found.nonNulls.toList();
  }

  /// The repos the session changed are checked against the others, so those
  /// must be as current as the main it builds on. With nothing of its own, a
  /// repo can simply follow.
  Future<void> _moveUntouchedReposToMain(
    String folder,
    List<_UnlandedRepo> unlanded,
  ) async {
    final Set<String> touched = {for (final each in unlanded) each.repo};
    for (final repo in repos()) {
      final String copy = path.join(folder, repo);
      if (touched.contains(repo) || !_isCheckout(copy)) continue;
      final String main = await GitCheckout(path.join(codeRoot, repo))
          .run(['rev-parse', 'HEAD']);
      await GitCheckout(copy).run(['checkout', '--quiet', '--detach', main]);
    }
  }

  Future<UnlandedChanges> changes(String id) async {
    final List<String> files = [];
    final List<int> fingerprinted = [];
    for (final unlanded in await _unlanded(folderOf(id))) {
      final git = unlanded.git;
      final Set<String> changed = {
        ...await git.paths([
          'diff',
          '--name-only',
          '-z',
          '${unlanded.main}...HEAD',
        ]),
        ...await git.paths(['diff', '--name-only', '-z', 'HEAD']),
        ...await git.paths([
          'ls-files',
          '-z',
          '--others',
          '--exclude-standard',
        ]),
      };
      for (final file in changed.toList()..sort()) {
        files.add(path.join(unlanded.repo, file));
        fingerprinted.addAll(utf8.encode('${unlanded.repo}/$file\x00'));
        final content = File(path.join(unlanded.copy, file));
        // A deleted file reads as empty.
        if (content.existsSync()) {
          fingerprinted.addAll(await content.readAsBytes());
        }
      }
    }
    return UnlandedChanges(
      files: files,
      fingerprint: sha256.convert(fingerprinted).toString(),
    );
  }

  /// Whether the copy has put work on main [since] then, and holds nothing main
  /// does not.
  Future<bool> hasLanded(String id, {required String since}) async =>
      _landedRanges(id, since: since, earlier: const []).isNotEmpty &&
      (await changes(id)).files.isEmpty;

  Object? landedInputs(String id) {
    final file = File(path.join(folderOf(id), _landedInputsFile));
    return file.existsSync() ? jsonDecode(file.readAsStringSync()) : null;
  }

  /// Rejects when the copy holds work that has not landed.
  Future<void> check(String id) async {
    final List<_UnlandedRepo> unlanded = await _unlanded(folderOf(id));
    if (unlanded.isEmpty) return;
    throw CannotLand(
      [
        'This feedback has work that is not on main yet:',
        for (final each in unlanded)
          '  ${each.repo}: ${[if (each.commitCount > 0) '${each.commitCount} commits', if (each.hasUncommitted) 'uncommitted changes'].join(', ')}',
        'Commit it in the copy and land it first.',
      ].join('\n'),
    );
  }

  /// Rejects when the copy holds uncommitted changes, which no train would
  /// carry.
  Future<void> checkCommitted(String id) async =>
      _refuseUncommitted(await _unlanded(folderOf(id)));

  void _refuseUncommitted(List<_UnlandedRepo> unlanded) {
    final List<String> uncommitted = [
      for (final each in unlanded)
        if (each.hasUncommitted) each.copy,
    ];
    if (uncommitted.isEmpty) return;
    throw CannotLand(
      'Commit these in the copy first: ${uncommitted.join(', ')}',
    );
  }

  /// All repos or none: each is checked before any main moves. Resolves to the
  /// repos that landed. Rejects with [CannotLand], having moved no main, when a
  /// step is the session's to take first.
  Future<List<String>> land(String id, {bool keepsBuildOutput = false}) async {
    final String folder = folderOf(id);
    if (!File(path.join(folder, '.complete')).existsSync()) {
      throw CannotLand('There is no copy of the code for $id.');
    }
    final List<_UnlandedRepo> unlanded = await _unlanded(folder);
    _refuseUncommitted(unlanded);
    await _rebaseOntoMovedMains(folder, unlanded);
    for (final each in unlanded) {
      final inOriginal = GitCheckout(each.original);
      final String branch = await inOriginal.run(['branch', '--show-current']);
      if (branch != 'main' && branch != 'master') {
        throw CannotLand(
          '${each.original} is not on its main branch, so nothing can land there.',
        );
      }
      final Set<String> mine = {
        ...await each.git.paths([
          'diff',
          '--name-only',
          '-z',
          each.main,
          'HEAD',
        ]),
      };
      final List<String> inTheWay = [
        for (final file in await inOriginal.pendingFiles())
          if (mine.contains(file)) file,
      ];
      if (inTheWay.isNotEmpty) {
        throw CannotLand(
          '${each.original} has unfinished edits by someone else in files you changed: ${inTheWay.join(', ')}. '
          'Commit the pending work of ${each.repo} there, after checking it for secrets, and land again.',
        );
      }
    }
    final Map<String, String> revisions = {
      for (final each in unlanded)
        each.repo: await each.git.run(['rev-parse', 'HEAD']),
    };
    final Map<String, String>? landedInputs = await _hashesOfLanding(
      unlanded,
      revisions,
    );
    final inputsFile = File(path.join(folder, _landedInputsFile));
    if (unlanded.isNotEmpty) await _delete(inputsFile.path);
    for (final each in unlanded) {
      await GitCheckout(each.original)
          .run(['merge', '--ff-only', '--quiet', revisions[each.repo]!]);
      // At once, since a later step can fail and landing again finds nothing
      // new here.
      await recordLanded(
        folder,
        CommitRange(
          repo: each.repo,
          base: each.main,
          head: revisions[each.repo]!,
        ),
      );
    }
    for (final each in unlanded) {
      final inOriginal = GitCheckout(each.original);
      if ((await inOriginal.run(['remote'])).isEmpty) continue;
      try {
        await inOriginal.run(['push', '--quiet']);
      } on GitFailure catch (failure) {
        throw CannotLand(
          '${each.repo} is on main here but was not pushed. Push it from ${each.original}. Git said: ${failure.stderr}',
        );
      }
    }
    if (landedInputs != null) {
      await inputsFile.writeAsString(jsonEncode(landedInputs));
    }
    if (!keepsBuildOutput) await deleteBuildOutput(folder);
    return [for (final each in unlanded) each.repo];
  }

  Future<void> _rebaseOntoMovedMains(
    String folder,
    List<_UnlandedRepo> unlanded,
  ) async {
    final List<_UnlandedRepo> behind = [
      for (final each in unlanded)
        if (await each.git.run(['merge-base', 'HEAD', each.main]) != each.main)
          each,
    ];
    if (behind.isEmpty) return;
    // Before any rebase, so that one which stops on a conflict leaves them
    // current too.
    await _moveUntouchedReposToMain(folder, unlanded);
    for (final each in behind) {
      try {
        await each.git.run(['rebase', '--quiet', each.main]);
      } on GitFailure {
        throw CannotLand(
          'main has changed the same lines as you in ${each.repo}. A rebase is under way in ${each.copy}: '
          'resolve it there (git add, then GIT_EDITOR=true git rebase --continue), check the result, and land again.',
        );
      }
    }
    throw CannotLand(
      'main had moved on in ${behind.map((each) => each.repo).join(', ')}. Your commits now sit on top of it. '
      'Run the checks again in the copy, since the combination is new, and then land again.',
    );
  }

  /// The SHA-256 of each file about to land, or null when there is none or one
  /// of them is not a plain file.
  Future<Map<String, String>?> _hashesOfLanding(
    List<_UnlandedRepo> unlanded,
    Map<String, String> revisions,
  ) async {
    final Map<String, String> hashes = {};
    var allKnown = true;
    for (final each in unlanded) {
      final String revision = revisions[each.repo]!;
      for (final file in await each.git.paths([
        'diff',
        '--name-only',
        '-z',
        each.main,
        revision,
      ])) {
        final String entry = await each.git.run([
          'ls-tree',
          revision,
          '--',
          ':(literal)$file',
        ]);
        final List<int>? bytes =
            RegExp(r'^100(?:644|755) blob ').hasMatch(entry)
            ? await each.git.bytesAt(revision, file)
            : null;
        if (bytes == null) {
          allKnown = false;
          continue;
        }
        hashes[path.join(each.repo, file)] = sha256.convert(bytes).toString();
      }
    }
    return allKnown && hashes.isNotEmpty ? hashes : null;
  }

  /// Each package's `build/`: hundreds of MB a copy that the next build makes
  /// again. The rest of a copy is mostly clones of the checkout, which take no
  /// space.
  Future<void> deleteBuildOutput(String folder) async {
    for (final repo in repos()) {
      final String copy = path.join(folder, repo);
      if (!_isCheckout(copy)) continue;
      for (final pubspec in await GitCheckout(
        copy,
      ).paths(['ls-files', '-z', '--', ':(glob)**/pubspec.yaml'])) {
        await _delete(path.join(copy, path.dirname(pubspec), 'build'));
      }
    }
  }

  List<Map<String, dynamic>> _landedCommits(String folder) {
    final file = File(path.join(folder, _landedCommitsFile));
    if (!file.existsSync()) return [];
    return (jsonDecode(file.readAsStringSync()) as List<dynamic>)
        .cast<Map<String, dynamic>>();
  }

  Future<void> recordLanded(String folder, CommitRange landed) async {
    await File(path.join(folder, _landedCommitsFile)).writeAsString(
      jsonEncode([
        ..._landedCommits(folder),
        {...landed.toJson(), 'at': DateTime.now().toUtc().toIso8601String()},
      ]),
    );
  }

  /// The code a piece of feedback put on main: [earlier] runs of commits, kept
  /// from when it was resolved before, and those its copy has landed [since]
  /// work on it began. Null when there are none.
  Future<Map<String, Object>?> landedChanges(
    String id, {
    required String since,
    List<CommitRange> earlier = const [],
  }) async {
    final List<CommitRange> commits = _landedRanges(
      id,
      since: since,
      earlier: earlier,
    );
    if (commits.isEmpty) return null;
    return _diffsOf(commits, const []);
  }

  /// [landedChanges] with what its copy holds that has not landed, committed or
  /// not. `commits` and `commitCount` still cover only the landed runs. Null
  /// when there is neither.
  Future<Map<String, Object>?> changesSoFar(
    String id, {
    required String since,
    List<CommitRange> earlier = const [],
  }) async {
    final List<CommitRange> commits = _landedRanges(
      id,
      since: since,
      earlier: earlier,
    );
    final List<_UnlandedRepo> unlanded = await _unlanded(folderOf(id));
    if (commits.isEmpty && unlanded.isEmpty) return null;
    final List<CommitRange> pending = await Future.wait([
      for (final each in unlanded)
        () async {
          return CommitRange(
            repo: each.repo,
            base: await each.git.run(['merge-base', each.main, 'HEAD']),
            head: await _snapshotOf(each.copy),
          );
        }(),
    ]);
    return _diffsOf(commits, pending);
  }

  Future<Map<String, Object>> _diffsOf(
    List<CommitRange> commits,
    List<CommitRange> pending,
  ) async {
    var commitCount = 0;
    for (final range in commits) {
      commitCount += int.parse(
        await GitCheckout(path.join(codeRoot, range.repo))
            .run(['rev-list', '--count', '${range.base}..${range.head}']),
      );
    }
    return {
      'commits': [for (final range in commits) range.toJson()],
      'commitCount': commitCount,
      'repos': await _combinedDiffs([...commits, ...pending]),
    };
  }

  /// A commit of the copy's files as they are, made without touching its index.
  Future<String> _snapshotOf(String copy) async {
    final String index = await GitCheckout(copy)
        .run(['rev-parse', '--path-format=absolute', '--git-path', 'index']);
    final String scratchIndex = '$index.snapshot-$pid';
    try {
      // A copy of the index, so that unchanged files are not read again. It
      // keeps the index's time: git rereads a file no older than its index, and
      // would otherwise miss a same-size edit made just after a checkout.
      await _clone(index, scratchIndex);
      final git = GitCheckout(
        copy,
        environment: {'GIT_INDEX_FILE': scratchIndex},
      );
      await git.run(['add', '--all']);
      return await git.run([
        'commit-tree',
        await git.run(['write-tree']),
        '-p',
        'HEAD',
        '-m',
        'Unlanded, for a feedback diff',
      ]);
    } finally {
      await _delete(scratchIndex);
    }
  }

  List<CommitRange> _landedRanges(
    String id, {
    required String since,
    required List<CommitRange> earlier,
  }) => {
    for (final range in [
      ...earlier,
      for (final landed in _landedCommits(folderOf(id)))
        if ((landed['at'] as String).compareTo(since) >= 0)
          CommitRange.fromJson(landed),
    ])
      '${range.repo} ${range.head}': range,
  }.values.toList();

  /// Each repo's runs are combined into one diff without what others committed
  /// between them. A run that changes lines of such a commit cannot be, and is
  /// diffed on its own after the others.
  Future<List<Map<String, Object>>> _combinedDiffs(
    List<CommitRange> ranges,
  ) async {
    final List<Map<String, Object>> diffsByRepo = [];
    final List<String> repoNames = {
      for (final range in ranges) range.repo,
    }.toList()..sort();
    for (final repo in repoNames) {
      final git = GitCheckout(path.join(codeRoot, repo));
      final List<({String base, String tip})> combined = [];
      for (final range in ranges.where((range) => range.repo == repo)) {
        final String? tip = combined.isEmpty
            ? null
            : combined.last.tip == range.base
            ? range.head
            : await _applied(git, onto: combined.last.tip, range: range);
        if (tip == null) {
          combined.add((base: range.base, tip: range.head));
        } else {
          combined.last = (base: combined.last.base, tip: tip);
        }
      }
      final List<String> diffs = [];
      var added = 0;
      var removed = 0;
      for (final (:base, :tip) in combined) {
        diffs.add(
          await git.run([
            '-c',
            'core.quotePath=false',
            'diff',
            '--no-color',
            '--no-ext-diff',
            '--find-renames',
            '--src-prefix=a/',
            '--dst-prefix=b/',
            base,
            tip,
            '--',
            '.',
            ..._secretFiles,
          ]),
        );
        final String numstat = await git.run([
          'diff',
          '--numstat',
          '--no-ext-diff',
          '--find-renames',
          '--ignore-all-space',
          base,
          tip,
          '--',
          '.',
          ..._secretFiles,
          _scratchFiles,
        ]);
        for (final line in const LineSplitter().convert(numstat)) {
          final List<String> columns = line.split('\t');
          // A binary file has `-` for both.
          added += int.tryParse(columns[0]) ?? 0;
          removed += int.tryParse(columns[1]) ?? 0;
        }
      }
      diffsByRepo.add({
        'repo': repo,
        'diff': diffs.where((diff) => diff.isNotEmpty).join('\n'),
        // What the item is said to have changed: the diff shows more.
        'added': added,
        'removed': removed,
      });
    }
    return diffsByRepo;
  }

  /// A commit holding [onto] with the change of [range] made to it, or null when
  /// they conflict.
  Future<String?> _applied(
    GitCheckout git, {
    required String onto,
    required CommitRange range,
  }) async {
    final String tree;
    try {
      tree = await git.run([
        'merge-tree',
        '--write-tree',
        '--merge-base=${range.base}',
        onto,
        range.head,
      ]);
    } on GitFailure catch (failure) {
      if (failure.exitCode == 1) return null;
      rethrow;
    }
    return git.run([
      'commit-tree',
      tree,
      '-p',
      onto,
      '-m',
      'Combined for a feedback diff',
    ]);
  }

  /// A copy stays while any of its items does. Resolves to the names of the
  /// copies it removed.
  Future<List<String>> prune(List<String> idsToKeep) async {
    if (!Directory(root).existsSync()) return [];
    final Set<String> kept = {
      for (final id in [...idsToKeep, stagingId, fullSuiteId])
        path.basename(folderOf(id)),
    };
    final List<String> names = [
      for (final entry in Directory(root).listSync(followLinks: false))
        path.basename(entry.path),
    ];
    for (final name in names) {
      if (name.endsWith(_halfRemoved)) {
        await _deleteRemoved(path.join(root, name));
      }
      if (_idName.hasMatch(name) && !kept.contains(name)) {
        await Link(path.join(root, name)).delete();
      }
    }
    final List<String> removed = [];
    for (final name in names.where(_copyName.hasMatch)) {
      if (sharersOf(name).isNotEmpty) continue;
      await _saveUnlanded(path.join(root, name), name);
      await _remove(path.join(root, name));
      OwedLandings(TrainQueue(root).folder).forget(name);
      removed.add(name);
    }
    return removed;
  }

  /// A dropped design's code goes with its copy, but can still be had back.
  Future<void> _saveUnlanded(String folder, String name) async {
    for (final each in await _unlanded(folder)) {
      await each.git.run(['add', '--all']);
      final String patch = await each.git.run([
        'diff',
        '--cached',
        '--binary',
        await each.git.run(['merge-base', 'HEAD', each.main]),
      ]);
      final String removed = path.join(root, 'removed');
      await Directory(removed).create(recursive: true);
      await File(
        path.join(removed, '${name}_${each.repo.replaceAll('/', '_')}.patch'),
      ).writeAsString('$patch\n');
    }
  }

  Future<void> _remove(String folder) async {
    if (!Directory(folder).existsSync()) return;
    // Out of the way in one step: a copy with half its files gone would read as
    // one whose session deleted them.
    await Directory(folder).rename('$folder$_halfRemoved');
    await _deleteRemoved('$folder$_halfRemoved');
  }

  /// Something still writing to the folder can fail this; the next prune goes
  /// on.
  Future<void> _deleteRemoved(String folder) async {
    await _delete(folder);
    for (final repo in repos()) {
      await GitCheckout(path.join(codeRoot, repo)).run(['worktree', 'prune']);
    }
  }

  /// Removes a file, link or folder that may not be there, never following a
  /// link.
  Future<void> _delete(String entity) async {
    final FileSystemEntityType type = FileSystemEntity.typeSync(
      entity,
      followLinks: false,
    );
    if (type == FileSystemEntityType.notFound) return;
    if (type == FileSystemEntityType.link) {
      await Link(entity).delete();
    } else if (type == FileSystemEntityType.directory) {
      await Directory(entity).delete(recursive: true);
    } else {
      await File(entity).delete();
    }
  }
}
