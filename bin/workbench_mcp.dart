import 'package:ethan_workbench/cli/workbench_mcp_server.dart';

/// MCP server (stdio) for the workbench daemon. Imports only `lib/cli/`
/// files, which stay free of Flutter so this runs under plain `dart run`.
Future<void> main() => WorkbenchMcpServer.forThisCheckout().serveStdio();
