import 'package:path/path.dart' as path;
import 'package:workbench/agents/agent_change_log.dart';
import 'package:workbench/agents/agents_at_work.dart';
import 'package:workbench/agents/change_hook_check.dart';
import 'package:workbench/agents/deploy_requests.dart';
import 'package:workbench/agents/open_agent_sessions.dart';

/// The sessions noted in [claudeFolder], each taken to be running. Without it a
/// server under test reads the sessions open on this Mac, and its answers
/// change with them.
AgentsAtWork sessionsNotedIn(String claudeFolder) => AgentsAtWork(
  openSessions: OpenAgentSessions(
    claudeFolder: claudeFolder,
    whichAreRunning: (processIds) async => processIds.toSet(),
  ),
  changeLog: AgentChangeLog(folder: path.join(claudeFolder, 'agent-work')),
  changeHookCheck: ChangeHookCheck(claudeFolder: claudeFolder),
  deployRequests: DeployRequests(),
);
