import 'package:workbench/code/dart_contract_types.dart';
import 'package:workbench/commit/commit_message_writer.dart';
import 'package:ethan_sync/ethan_sync.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:workbench/commit/repo_working_tree.dart';
import 'package:workbench/commit/uncommitted_changes.dart';
import 'package:workbench/commit/uncommitted_change_counts.dart';
import 'package:workbench/commit/uncommitted_file_diff.dart';

/// Changes already read whole: [wholeFiles] answers for the ones that are
/// excerpts.
class const SampleDiff({
  final List<UncommittedFileDiff> files = const [],
  final List<UncommittedFileDiff> wholeFiles = const [],
}) implements UncommittedDiff {
  @override
  String get name => 'sample';

  @override
  Future<UncommittedChanges> readChanges() async => UncommittedChanges(
    files: files,
    counts: UncommittedChangeCounts.clean,
    hasPushRemote: false,
    contractTypes: const DartContractTypes(),
    fingerprint: null,
  );

  @override
  Future<UncommittedFileDiff> readWholeFile(String filePath) async =>
      wholeFiles.firstWhere(
        (file) => file.path == filePath,
        orElse: () => throw RepoCommitFailed('$filePath has no changes now.'),
      );
}

/// Drafts nothing: its LLM always answers 500.
CommitMessageWriter unavailableMessageWriter() => CommitMessageWriter(
  llmProxy: LlmProxy(
    resolveBaseUrl: () async => 'http://proxy.test',
    appName: 'workbench',
    appSecret: 'secret',
    httpClient: MockClient((request) async => http.Response('', 500)),
  ),
);
