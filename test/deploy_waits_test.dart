import 'package:flutter_test/flutter_test.dart';
import 'package:workbench/agents/agent_work.dart';
import 'package:workbench/agents/deploy_waits.dart';
import 'package:workbench/deploy/deploy_platform.dart';
import 'package:workbench/projects/workbench_project.dart';

void main() {
  const books = WorkbenchProject(
    projectId: 'books',
    name: 'books',
    path: '/code/books',
    platforms: {DeployPlatform.macos},
  );
  late DateTime now;
  late DeployWaits waits;
  setUp(() {
    now = DateTime(2026);
    waits = DeployWaits(now: () => now);
  });

  AgentWork agent(String id, AgentState state, List<String> files) =>
      AgentWork(sessionId: id, name: id, state: state, changedFiles: files);

  List<String> captions(List<AgentWork> agents) => [
    for (final agent in waits.addTo(agents))
      for (final wait in agent.waits) '${agent.name}: ${wait.caption}',
  ];

  void shipperAsks() => waits.stillWaiting(
    'shipper',
    project: books,
    builtFolders: ['/code/books', '/code/ethan_ui'],
  );

  test('names the unfinished sessions in what the deploy builds', () {
    shipperAsks();
    expect(
      captions([
        agent('shipper', AgentState.working, ['/code/books/lib/a.dart']),
        agent('shared', AgentState.working, ['/code/ethan_ui/lib/a.dart']),
        agent('elsewhere', AgentState.working, ['/code/health/lib/a.dart']),
        agent('done', AgentState.finished, ['/code/books/lib/b.dart']),
      ]),
      ['shipper: books waits for “shared”'],
    );
  });

  test('ends once the last blocker finishes', () {
    shipperAsks();
    expect(
      captions([
        agent('shipper', AgentState.finished, []),
        agent('shared', AgentState.finished, ['/code/ethan_ui/lib/a.dart']),
      ]),
      isEmpty,
    );
  });

  test('ends when the session stops asking', () {
    final agents = [
      agent('shipper', AgentState.finished, const []),
      agent('shared', AgentState.working, const ['/code/ethan_ui/lib/a.dart']),
    ];
    shipperAsks();
    now = now.add(const Duration(seconds: 40));
    expect(captions(agents), hasLength(1));
    shipperAsks();
    now = now.add(const Duration(seconds: 40));
    expect(captions(agents), hasLength(1));
    now = now.add(const Duration(seconds: 10));
    expect(captions(agents), isEmpty);
  });
}
