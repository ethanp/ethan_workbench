import 'dart:io';

import 'package:path/path.dart' as path;

import '../agents/agent_change_log.dart';
import '../agents/noted_tool_calls.dart';
import '../feedback_service/feedback_service_client.dart';
import '../feedback_service/random_id.dart';
import '../release_train/exclusive_file_lock.dart';
import '../release_train/feedback_copies.dart';
import '../release_train/git_checkout.dart';

/// Why nothing was handed over. Main is as it was.
class const CannotHandOver(final String message) implements Exception {
  @override
  String toString() => message;
}

/// One file with uncommitted changes, as it was when it was taken.
class _TakenFile({
  required final String repo,

  /// By path in [repo].
  required final String file,
  required final String absolutePath,

  /// Null for a deleted file.
  required final List<int>? bytes,
  required final bool isExecutable,
}) {
  String get literalPath => ':(literal)$file';

  static Future<List<int>?> bytesOf(String absolutePath) async =>
      await File(absolutePath).exists()
      ? await File(absolutePath).readAsBytes()
      : null;

  Future<bool> get isUnchanged async {
    final List<int>? now = await bytesOf(absolutePath);
    if (now == null || bytes == null) return now == bytes;
    if (now.length != bytes!.length) return false;
    for (var index = 0; index < now.length; index++) {
      if (now[index] != bytes![index]) return false;
    }
    return true;
  }
}

/// Takes finished changes that are not committed out of the checkouts under
/// `Active/` and hands them to the release train as feedback that is already
/// built. A file leaves main only once a branch is verified to hold it.
class const HandOver(
  final FeedbackCopies copies, {
  required final FeedbackServiceClient feedbackService,
  required final AgentChangeLog changeLog,
  required final void Function(String line) writeLine,
}) {
  static const maxSummaryLength = 90;

  /// [files] are absolute. [summary] is the commit message and the one sentence
  /// the feedback is listed by. With a [sessionId], that session hands over
  /// what it wrote itself, and a file anyone else wrote is refused. Without
  /// one the user hands over, who decides whose files go.
  Future<void> handOver(
    List<String> files, {
    required String summary,
    required String? sessionId,
    List<String> apps = const [],
  }) async {
    if (summary.trim().isEmpty || summary.trim().length > maxSummaryLength) {
      throw const CannotHandOver(
        'Say what changed in one sentence of at most $maxSummaryLength characters.',
      );
    }
    if (files.isEmpty) {
      throw const CannotHandOver('Name the files you changed.');
    }
    // Also one hand-over at a time: a second one, such as the button pressed
    // on the Mac and the phone, must find the files gone, not file them again.
    final ExclusiveFileLock lock = await copies.takeHandOverLock();
    try {
      await _handOverAlone(
        files,
        summary: summary.trim(),
        sessionId: sessionId,
        apps: apps,
      );
    } finally {
      await lock.release();
    }
  }

  Future<void> _handOverAlone(
    List<String> files, {
    required String summary,
    required String? sessionId,
    required List<String> apps,
  }) async {
    final List<_TakenFile> taken = await _take(
      {for (final file in files) path.normalize(file)}.toList(),
    );
    if (sessionId != null) await _refuseOthersWork(taken, sessionId);

    final String id = randomId();
    writeLine('Making a copy of the code for the train');
    final String copy = await copies.make(id);
    final String branch = FeedbackCopies.handOverBranchOf(path.basename(copy));
    final Set<String> repos = {for (final each in taken) each.repo};
    try {
      for (final repo in repos) {
        await _commitOnBranch(
          path.join(copy, repo),
          [
            for (final each in taken)
              if (each.repo == repo) each,
          ],
          branch: branch,
          summary: summary,
        );
      }
      await _file(id, taken, summary, branch: branch, apps: apps);
    } on Exception {
      for (final repo in repos) {
        await _deleteBranch(repo, branch);
      }
      rethrow;
    }
    writeLine('Filed as feedback ${id.substring(0, 8)}, on branch $branch');
    await _removeFromMain(taken);
  }

  String _repoOf(String file) {
    final List<String> holding = [
      for (final repo in copies.repos())
        if (path.isWithin(path.join(copies.codeRoot, repo), file)) repo,
    ]..sort((left, right) => right.length.compareTo(left.length));
    if (holding.isEmpty) {
      throw CannotHandOver(
        '$file is in no repo the train carries, so it cannot be handed over.',
      );
    }
    return holding.first;
  }

  Future<List<_TakenFile>> _take(List<String> files) async {
    final Map<String, Set<String>> pendingByRepo = {};
    final List<_TakenFile> taken = [];
    for (final absolutePath in files) {
      final String repo = _repoOf(absolutePath);
      final String checkout = path.join(copies.codeRoot, repo);
      if (!pendingByRepo.containsKey(repo)) {
        final git = GitCheckout(checkout);
        final String branch = await git.run(['branch', '--show-current']);
        if (branch != 'main' && branch != 'master') {
          throw CannotHandOver('$checkout is not on its main branch.');
        }
        pendingByRepo[repo] = {...await git.pendingFiles()};
      }
      final String file = path.relative(absolutePath, from: checkout);
      if (!pendingByRepo[repo]!.contains(file)) {
        throw CannotHandOver(
          '$absolutePath has no uncommitted changes. Name each changed file, '
          'not its folder.',
        );
      }
      final FileSystemEntityType type = await FileSystemEntity.type(
        absolutePath,
        followLinks: false,
      );
      if (type != FileSystemEntityType.file &&
          type != FileSystemEntityType.notFound) {
        throw CannotHandOver('$absolutePath is not a plain file.');
      }
      taken.add(
        _TakenFile(
          repo: repo,
          file: file,
          absolutePath: absolutePath,
          bytes: await _TakenFile.bytesOf(absolutePath),
          isExecutable: (await FileStat.stat(absolutePath)).mode & 0x40 != 0,
        ),
      );
    }
    return taken;
  }

  /// A file is taken whole, so one that may hold another's unfinished changes
  /// is refused.
  Future<void> _refuseOthersWork(
    List<_TakenFile> taken,
    String sessionId,
  ) async {
    final NotedToolCalls<String> notes = await NotedToolCalls.read(changeLog);
    final List<String> refusals = [];
    for (final each in taken) {
      final FileWriters writers = await notes.writersOf(each.absolutePath);
      final List<String> others = [
        for (final writer in writers.everyWriter)
          if (writer != sessionId) writer.split('-').first,
      ];
      if (others.isNotEmpty) {
        refusals.add(
          '${each.absolutePath}: session ${others.join(' and ')} wrote to it too',
        );
      } else if (writers.possibleWriters.any((each) => each != sessionId)) {
        final String unclear = [
          for (final writer in writers.possibleWriters)
            if (writer != sessionId) writer.split('-').first,
        ].join(' and ');
        refusals.add(
          '${each.absolutePath}: cannot tell whether session $unclear wrote to '
          'it too, because some notes of what it changed cannot be read',
        );
      } else if (each.bytes != null && writers.lastWriter != sessionId) {
        refusals.add(
          '${each.absolutePath}: cannot tell that you made its latest change',
        );
      }
    }
    if (refusals.isEmpty) return;
    throw CannotHandOver(
      'Nothing was handed over. Each of these may hold changes that are not '
      'yours, and a file cannot be split for certain:\n${refusals.join('\n')}',
    );
  }

  /// Commits [files] in the copy of one repo, puts [branch] there and reads
  /// each file back from it.
  Future<void> _commitOnBranch(
    String copy,
    List<_TakenFile> files, {
    required String branch,
    required String summary,
  }) async {
    for (final each in files) {
      final String target = path.join(copy, each.file);
      if (each.bytes == null) {
        if (await File(target).exists()) await File(target).delete();
        continue;
      }
      await Directory(path.dirname(target)).create(recursive: true);
      // A copy, not a write, to keep the mode.
      await File(each.absolutePath).copy(target);
    }
    final git = GitCheckout(copy);
    await git.run([
      'add',
      '-A',
      '--',
      for (final each in files) each.literalPath,
    ]);
    await git.run(['commit', '--quiet', '-m', summary]);
    await git.run(['branch', branch]);
    for (final each in files) {
      final List<int>? committed = await git.bytesAt(branch, each.file);
      final String entry = await git.run([
        'ls-tree',
        branch,
        '--',
        each.literalPath,
      ]);
      final bool isHeld = each.bytes == null
          ? entry.isEmpty
          : committed != null &&
                _isSame(committed, each.bytes!) &&
                entry.startsWith('100755') == each.isExecutable;
      if (!isHeld) {
        throw CannotHandOver(
          'The commit does not hold ${each.absolutePath} as it is, so nothing '
          'was taken out of main.',
        );
      }
    }
  }

  static bool _isSame(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) return false;
    }
    return true;
  }

  /// The project ids whose own code [taken] changes.
  List<String> _appsOf(List<_TakenFile> taken) {
    final String flutter = path.join(copies.codeRoot, 'Flutter');
    final Set<String> apps = {};
    for (final each in taken) {
      var folder = path.dirname(each.absolutePath);
      while (path.isWithin(flutter, folder)) {
        if (File(path.join(folder, 'pubspec.yaml')).existsSync()) {
          if (['ios', 'macos'].any(
            (platform) => Directory(path.join(folder, platform)).existsSync(),
          )) {
            apps.add(path.relative(folder, from: flutter));
          }
          break;
        }
        folder = path.dirname(folder);
      }
    }
    return apps.toList()..sort();
  }

  Future<void> _file(
    String id,
    List<_TakenFile> taken,
    String summary, {
    required String branch,
    required List<String> apps,
  }) => feedbackService.post('/feedback/$id/hand-over', {
    'app': path.basename(taken.first.repo),
    'message': [
      'Handed over from main, already built: $summary',
      '',
      'Its commits are in this item\'s copy of the code, and on branch $branch. '
          'If the train sends it back, fix what it names on top of them and '
          'ship again. Do not build it from scratch.',
      '',
      'Files:',
      for (final each in taken)
        '  ${path.join(each.repo, each.file)}${each.bytes == null ? ' (deleted)' : ''}',
    ].join('\n'),
    'apps': {..._appsOf(taken), ...apps}.toList(),
    'resolution': summary,
    'changeSummary': summary,
  });

  Future<void> _deleteBranch(String repo, String branch) async {
    try {
      await GitCheckout(path.join(copies.codeRoot, repo))
          .run(['branch', '-D', branch]);
    } on GitFailure {
      // It was not made.
    }
  }

  Future<void> _removeFromMain(List<_TakenFile> taken) async {
    final List<String> left = [];
    for (final each in taken) {
      // Changed since it was committed: what is there now is in no branch.
      if (!await each.isUnchanged) {
        left.add(each.absolutePath);
        continue;
      }
      final git = GitCheckout(path.join(copies.codeRoot, each.repo));
      await git.run(['reset', '--quiet', 'HEAD', '--', each.literalPath]);
      if ((await git.run(['ls-tree', 'HEAD', '--', each.literalPath]))
          .isNotEmpty) {
        await git.run(['checkout', '--quiet', 'HEAD', '--', each.literalPath]);
      } else if (each.bytes != null) {
        await File(each.absolutePath).delete();
      }
    }
    writeLine(
      'Main no longer has the change until the train lands it: what runs from '
      'the checkout (daemon, CLI, launchers) is without it until then.',
    );
    if (left.isNotEmpty) {
      writeLine(
        'Left in place, as they changed during the hand-over. The train waits '
        'on them:\n${left.join('\n')}',
      );
    }
  }
}
