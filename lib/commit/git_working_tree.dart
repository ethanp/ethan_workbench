import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as path;

import '../agents/agent_work.dart';
import 'git_commit_notice.dart';
import 'git_process.dart';
import 'git_user_facing_output.dart';
import 'landed_repo.dart';
import 'repo_working_tree.dart';
import '../code/dart_contract_types.dart';
import 'uncommitted_change_counts.dart';
import 'file_diff.dart';

/// Git checkout at [gitRoot]: uncommitted stats, diffs, commit, and push.
class GitWorkingTree.at(final String gitRoot) {
  static const _maxImageBytes = 8 * 1024 * 1024;
  static const _commitMark = '\x01';

  /// Whole working tree, or only files under [withinFolder] (relative to
  /// [gitRoot]) when given.
  Future<UncommittedChangeCounts> changeCounts({String? withinFolder}) async {
    final List<String> pathspec = _pathspec(withinFolder);
    final porcelain = await _stdout(['status', '--porcelain', ...pathspec]);
    if (porcelain.trim().isEmpty) return UncommittedChangeCounts.clean;

    var added = 0;
    var removed = 0;
    for (final numstatLine in LineSplitter.split(
      await _stdoutAllowFail(['diff', 'HEAD', '--numstat', ...pathspec]),
    )) {
      if (numstatLine.isEmpty) continue;
      added += _numstatCount(numstatLine, 0);
      removed += _numstatCount(numstatLine, 1);
    }
    for (final relativePath in await _untrackedPaths(pathspec)) {
      added += _textLineCount(relativePath);
    }
    return UncommittedChangeCounts(
      added: added,
      removed: removed,
      isClean: false,
    );
  }

  /// The commit HEAD is at, or with [other], the latest both have. Throws
  /// before the repo's first commit.
  Future<String> headCommit({String? sharedWith}) async => (await _stdout(
    sharedWith == null
        ? ['rev-parse', 'HEAD']
        : ['merge-base', 'HEAD', sharedWith],
  )).trim();

  /// How many lines of each file differ from [base], committed or not,
  /// untracked files included.
  Future<List<SessionFileChange>> fileChangesSince(String base) async {
    final List<String> numstat = (await _stdout([
      'diff',
      base,
      '--numstat',
      '--no-renames',
      '-z',
    ])).split('\x00');
    // Asked only when something differs: most repos of a copy have nothing.
    final Set<String> added = numstat.every((row) => row.isEmpty)
        ? const {}
        : (await _stdout([
            'diff',
            base,
            '--name-only',
            '--diff-filter=A',
            '--no-renames',
            '-z',
          ])).split('\x00').toSet();
    return [
      for (final row in numstat)
        if (row.split('\t') case [_, _, final relativePath])
          SessionFileChange(
            path: relativePath,
            added: _numstatCount(row, 0),
            removed: _numstatCount(row, 1),
            isNew: added.contains(relativePath),
          ),
      for (final relativePath in await _untrackedPaths(const []))
        SessionFileChange(
          path: relativePath,
          added: _textLineCount(relativePath),
          removed: 0,
          isNew: true,
        ),
    ]..sort((left, right) => left.path.compareTo(right.path));
  }

  /// Every changed, deleted or untracked file, relative to [gitRoot].
  Future<List<String>> uncommittedPaths() async => [
    for (final relativePath in [
      ...(await _stdoutAllowFail(['diff', 'HEAD', '--name-only', '-z']))
          .split('\x00'),
      ...(await _stdout(['ls-files', '--others', '--exclude-standard', '-z']))
          .split('\x00'),
    ])
      if (relativePath.isNotEmpty) relativePath,
  ];

  /// When each file was last committed, for files committed after [since], by
  /// path relative to [gitRoot].
  Future<Map<String, DateTime>> lastCommitTimes({
    required DateTime since,
  }) async {
    final String history = await _stdoutAllowFail([
      'log',
      '--since=${since.millisecondsSinceEpoch ~/ 1000}',
      '--name-only',
      '-z',
      '--format=$_commitMark%ct',
    ]);
    final committedAt = <String, DateTime>{};
    for (final commit in history.split(_commitMark).skip(1)) {
      final List<String> fields = commit.split(RegExp(r'[\x00\n]'));
      final committed = DateTime.fromMillisecondsSinceEpoch(
        int.parse(fields.first) * 1000,
      );
      for (final relativePath in fields.skip(1)) {
        if (relativePath.isEmpty) continue;
        // Newest first.
        committedAt.putIfAbsent(relativePath, () => committed);
      }
    }
    return committedAt;
  }

  /// Whole working tree, or only files under [withinFolder] (relative to
  /// [gitRoot]) when given. Paths stay relative to [gitRoot].
  /// With [base], everything since that commit instead of since HEAD.
  Future<List<FileDiff>> fileDiffs({
    String? withinFolder,
    String base = 'HEAD',
  }) async {
    final List<String> pathspec = _pathspec(withinFolder);
    final parsed = [
      ...GitPatch.fromGitDiff(
        await _stdoutAllowFail(['diff', base, '--no-color', ...pathspec]),
      ),
      for (final relativePath in await _untrackedPaths(pathspec))
        _untrackedDiff(relativePath),
    ];
    final files = <FileDiff>[];
    for (final file in parsed) {
      files.add(await _withImagePreview(file, base));
    }
    files.sort((left, right) => left.path.compareTo(right.path));
    return files;
  }

  /// Read from the working tree, untracked files included.
  Future<DartContractTypes> get dartContractTypes async =>
      DartContractTypes.fromDeclarations(
        const LineSplitter().convert(
          await _stdoutAllowFail([
            'grep',
            '--untracked',
            '-h',
            '-E',
            DartContractTypes.declarationPattern,
            '--',
            '*.dart',
          ]),
        ),
      );

  /// Newest first; empty before the repo's first commit.
  Future<List<String>> recentCommitSubjects() async => const LineSplitter()
      .convert(await _stdoutAllowFail(['log', '-8', '--pretty=%s']));

  /// The commits of [run], newest first; empty when this checkout no longer
  /// has them or [run] does not name commits.
  Future<List<LandedCommit>> commitsOf(CommitRun run) async {
    if (!run.namesCommits) return const [];
    final String log = await _stdoutAllowFail([
      'log',
      '--format=%H%x09%s',
      '${run.base}..${run.head}',
    ]);
    return [
      for (final line in const LineSplitter().convert(log))
        if (line.indexOf('\t') case final tab && > 0)
          LandedCommit(
            sha: line.substring(0, tab),
            subject: line.substring(tab + 1),
          ),
    ];
  }

  /// The repo's page on GitHub; null when it is pushed elsewhere or nowhere.
  Future<Uri?> get gitHubPage async {
    final String? remote = await pushRemoteName;
    if (remote == null) return null;
    return LandedRepo.gitHubPageOfRemote(
      (await _stdout(['remote', 'get-url', remote])).trim(),
    );
  }

  Future<bool> get hasPushRemote async => await pushRemoteName != null;

  Future<String?> get pushRemoteName async {
    final names = [
      for (final name in LineSplitter.split(await _stdout(['remote'])))
        if (name.trim().isNotEmpty) name.trim(),
    ];
    if (names.isEmpty) return null;
    if (names.contains('origin')) return 'origin';
    return names.first;
  }

  /// Identifies what [commitAll] would commit right now, and onto which
  /// commit: it changes with any edit to a file git does not ignore, and with
  /// any new commit. Leaves the repo untouched, index and objects included.
  Future<String> get commitFingerprint async {
    final Directory scratch = Directory.systemTemp.createTempSync(
      'workbench_commit_fingerprint_',
    );
    try {
      final index = File(path.join(scratch.path, 'index'));
      final repoIndex = File(await _pathInGitDirectory('index'));
      // Copied so git re-hashes only files that changed since it was written.
      if (repoIndex.existsSync()) await repoIndex.copy(index.path);
      final objects = Directory(path.join(scratch.path, 'objects'))
        ..createSync();
      final scratchEnvironment = {
        'GIT_INDEX_FILE': index.path,
        'GIT_OBJECT_DIRECTORY': objects.path,
        'GIT_ALTERNATE_OBJECT_DIRECTORIES': await _pathInGitDirectory(
          'objects',
        ),
      };
      await _stdout(['add', '.'], environment: scratchEnvironment);
      final String tree = await _stdout([
        'write-tree',
      ], environment: scratchEnvironment);
      return await _fingerprintOf(tree);
    } finally {
      scratch.deleteSync(recursive: true);
    }
  }

  Future<String> _pathInGitDirectory(String name) async => path.join(
    gitRoot,
    (await _stdout(['rev-parse', '--git-path', name])).trim(),
  );

  Future<String> _fingerprintOf(String tree) async {
    final String head = await _stdoutAllowFail([
      'rev-parse',
      '--verify',
      '--quiet',
      'HEAD',
    ]);
    return '${head.trim()}:${tree.trim()}';
  }

  /// Commits the whole working tree, refusing when it no longer has the
  /// [reviewedFingerprint] ([commitFingerprint] when it was reviewed).
  Future<void> commitAll({
    required String message,
    required bool push,
    required String reviewedFingerprint,
    required void Function(GitCommitNotice notice) onNotice,
  }) async {
    final trimmed = message.trim();
    if (trimmed.isEmpty) {
      throw const RepoCommitFailed('Write a commit message.');
    }
    // Staging a conflicted file marks it resolved, conflict markers and all.
    if ((await _stdout(['ls-files', '--unmerged'])).isNotEmpty) {
      throw const RepoCommitFailed('Resolve the merge conflicts first.');
    }
    const reviewOutdated = RepoCommitFailed(
      'This repo changed after you opened it, so nothing was committed. '
      'Look over the changes again, then commit.',
      kind: RepoCommitFailureKind.reviewOutdated,
    );
    // Checked before staging, so a refusal leaves the index alone, and again
    // on what was really staged, in case a file changed in between.
    if (await commitFingerprint != reviewedFingerprint) throw reviewOutdated;
    onNotice(GitCommitNotice.info('Staging working tree'));
    await _stdout(['add', '.']);
    if (await _fingerprintOf(await _stdout(['write-tree'])) !=
        reviewedFingerprint) {
      throw reviewOutdated;
    }
    final stagedPaths = [
      for (final relativePath in LineSplitter.split(
        await _stdout(['diff', '--cached', '--name-only']),
      ))
        if (relativePath.trim().isNotEmpty) relativePath,
    ];
    if (stagedPaths.isEmpty) {
      throw const RepoCommitFailed('Nothing to commit.');
    }
    onNotice(
      GitCommitNotice.info(
        stagedPaths.length == 1
            ? 'Staged 1 file'
            : 'Staged ${stagedPaths.length} files',
      ),
    );
    onNotice(GitCommitNotice.info('Creating commit'));
    final commitStdout = await _commitWithMessage(trimmed);
    onNotice(GitCommitNotice.success(_committedCaption(commitStdout, trimmed)));
    final filesChanged = _filesChangedCaption(commitStdout);
    if (filesChanged != null) {
      onNotice(GitCommitNotice.info(filesChanged));
    }
    if (!push) return;
    await pushCommitted(onNotice: onNotice);
  }

  /// Pushes commits already made. Every failure is
  /// [RepoCommitFailureKind.committedNotPushed].
  Future<void> pushCommitted({
    required void Function(GitCommitNotice notice) onNotice,
  }) async {
    try {
      await _push(onNotice);
    } catch (error) {
      throw RepoCommitFailed(
        error.toString(),
        kind: RepoCommitFailureKind.committedNotPushed,
      );
    }
  }

  Future<void> _push(void Function(GitCommitNotice notice) onNotice) async {
    final remote = await pushRemoteName;
    if (remote == null) throw const RepoCommitFailed('No remote to push to.');
    final url = (await _stdout(['remote', 'get-url', remote])).trim();
    onNotice(GitCommitNotice.info('Pushing to ${_shortRemote(url)}'));
    final args = await _hasUpstream ? ['push'] : ['push', '-u', remote, 'HEAD'];
    for (final line in GitUserFacingOutput.pushLines(await _stdout(args))) {
      onNotice(GitCommitNotice.info(line));
    }
    final branch = (await _stdout(['rev-parse', '--abbrev-ref', 'HEAD']))
        .trim();
    onNotice(GitCommitNotice.success('Pushed $branch'));
  }

  Future<FileDiff> _withImagePreview(FileDiff file, String base) async {
    if (!file.isRasterImage) return file;
    final before = file.isUntracked
        ? null
        : await _bytesAt(base, file.pathAtHead ?? file.path);
    final after = _bytesOnDisk(file.path);
    if (before == null && after == null) return file;
    return file.showingImage(DiffImagePreview(before: before, after: after));
  }

  /// The two versions of a picture in a diff already made, by the ids git
  /// gave their contents. Throws when this checkout no longer has one, or it
  /// is too large to preview.
  Future<DiffImagePreview> imageOfBlobs(DiffBlobs blobs) async {
    Future<Uint8List?> read(String? id) async {
      if (id == null) return null;
      // Anything else could be read by git as a path or an option.
      if (!_blobId.hasMatch(id)) throw StateError('Not a blob id: $id');
      return await _bytesOf(['cat-file', 'blob', id]) ??
          (throw StateError('This picture cannot be read from the Mac'));
    }

    return DiffImagePreview(
      before: await read(blobs.before),
      after: await read(blobs.after),
    );
  }

  static final _blobId = RegExp(r'^[0-9a-f]{4,64}$');

  Future<Uint8List?> _bytesAt(String commit, String relativePath) =>
      _bytesOf(['show', '$commit:$relativePath']);

  /// Null when git has no such object, or it is empty or too large to preview.
  Future<Uint8List?> _bytesOf(List<String> arguments) async {
    final process = await GitProcess.run(
      arguments,
      workingDirectory: gitRoot,
      stdoutEncoding: null,
      stderrEncoding: utf8,
    );
    if (process.exitCode != 0) return null;
    final stdout = process.stdout;
    if (stdout is! Uint8List || stdout.isEmpty) return null;
    if (stdout.length > _maxImageBytes) return null;
    return stdout;
  }

  Uint8List? _bytesOnDisk(String relativePath) {
    final file = File(path.join(gitRoot, relativePath));
    try {
      if (!file.existsSync()) return null;
      final length = file.lengthSync();
      if (length == 0 || length > _maxImageBytes) return null;
      return file.readAsBytesSync();
    } on FileSystemException {
      return null;
    }
  }

  FileDiff _untrackedDiff(String relativePath) {
    final file = File(path.join(gitRoot, relativePath));
    final bytes = _readPrefix(file);
    if (bytes != null && _containsNul(bytes)) {
      return FileDiff.untracked(
        relativePath: relativePath,
        contentLines: const [],
        isBinary: true,
      );
    }
    return FileDiff.untracked(
      relativePath: relativePath,
      contentLines: _textLines(file),
      isBinary: false,
    );
  }

  List<String> _pathspec(String? withinFolder) =>
      withinFolder == null ? const [] : ['--', withinFolder];

  Future<List<String>> _untrackedPaths(List<String> pathspec) async {
    return [
      for (final relativePath in LineSplitter.split(
        await _stdout([
          'ls-files',
          '--others',
          '--exclude-standard',
          ...pathspec,
        ]),
      ))
        if (relativePath.trim().isNotEmpty) relativePath,
    ];
  }

  int _textLineCount(String relativePath) {
    final file = File(path.join(gitRoot, relativePath));
    final bytes = _readPrefix(file);
    if (bytes == null) return 0;
    if (_containsNul(bytes)) return 0;
    return _textLines(file).length;
  }

  List<String> _textLines(File file) {
    try {
      return file.readAsLinesSync();
    } on FileSystemException {
      return const [];
    }
  }

  Uint8List? _readPrefix(File file) {
    try {
      final opened = file.openSync();
      try {
        final length = opened.lengthSync().clamp(0, 8192);
        return opened.readSync(length);
      } finally {
        opened.closeSync();
      }
    } on FileSystemException {
      return null;
    }
  }

  bool _containsNul(Uint8List bytes) {
    for (final byte in bytes) {
      if (byte == 0) return true;
    }
    return false;
  }

  int _numstatCount(String row, int fieldIndex) {
    final tabs = row.split('\t');
    if (tabs.length <= fieldIndex) return 0;
    if (tabs[fieldIndex] == '-') return 0;
    return int.tryParse(tabs[fieldIndex]) ?? 0;
  }

  Future<bool> get _hasUpstream async {
    final process = await GitProcess.run([
      'rev-parse',
      '--abbrev-ref',
      '--symbolic-full-name',
      '@{u}',
    ], workingDirectory: gitRoot);
    return process.exitCode == 0;
  }

  String _committedCaption(String stdout, String message) {
    final subject = const LineSplitter().convert(message).first.trim();
    final header = _firstNonEmpty(stdout);
    final hashMatch = RegExp(r'\[.+?\s([0-9a-f]{7,})\]').firstMatch(header);
    if (hashMatch == null) return 'Committed — $subject';
    return 'Committed ${hashMatch.group(1)} — $subject';
  }

  String? _filesChangedCaption(String stdout) {
    for (final line in LineSplitter.split(stdout)) {
      final trimmed = line.trim();
      if (trimmed.contains('file changed') ||
          trimmed.contains('files changed')) {
        return trimmed;
      }
    }
    return null;
  }

  String _firstNonEmpty(String stdout) {
    for (final line in LineSplitter.split(stdout)) {
      if (line.trim().isNotEmpty) return line.trim();
    }
    return '';
  }

  String _shortRemote(String url) {
    var display = url.trim();
    if (display.endsWith('.git')) {
      display = display.substring(0, display.length - 4);
    }
    const sshPrefix = 'git@';
    if (display.startsWith(sshPrefix)) {
      return display.substring(sshPrefix.length).replaceFirst(':', '/');
    }
    const httpsPrefix = 'https://';
    if (display.startsWith(httpsPrefix)) {
      return display.substring(httpsPrefix.length);
    }
    const httpPrefix = 'http://';
    if (display.startsWith(httpPrefix)) {
      return display.substring(httpPrefix.length);
    }
    return display;
  }

  Future<String> _commitWithMessage(String message) async {
    final process = await GitProcess.run(
      ['commit', '-F', '-'],
      workingDirectory: gitRoot,
      input: message.endsWith('\n') ? message : '$message\n',
    );
    final stdoutText = process.stdout as String;
    final stderrText = process.stderr as String;
    if (process.exitCode != 0) {
      throw RepoCommitFailed(
        GitUserFacingOutput.failureMessage(
          stderrText.trim().isNotEmpty ? stderrText : stdoutText,
        ),
      );
    }
    return stdoutText;
  }

  Future<String> _stdout(
    List<String> args, {
    Map<String, String>? environment,
  }) async {
    final process = await GitProcess.run(
      args,
      workingDirectory: gitRoot,
      environment: environment,
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    if (process.exitCode != 0) {
      throw RepoCommitFailed(
        GitUserFacingOutput.failureMessage(_commandFailureBody(process, args)),
      );
    }
    return process.stdout as String;
  }

  Future<String> _stdoutAllowFail(List<String> args) async {
    try {
      return await _stdout(args);
    } on RepoCommitFailed {
      return '';
    }
  }

  String _commandFailureBody(ProcessResult process, List<String> args) {
    final stderr = (process.stderr as String).trim();
    if (stderr.isNotEmpty) return stderr;
    final stdout = (process.stdout as String).trim();
    if (stdout.isNotEmpty) return stdout;
    return 'git ${args.join(' ')} failed (exit ${process.exitCode}).';
  }
}
