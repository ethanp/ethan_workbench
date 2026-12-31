import 'package:workbench/cli/workbench_mcp_server.dart';

/// MCP server (stdio) for the workbench daemon. Imports only `lib/cli/`
/// files, which stay free of Flutter so `scripts/workbench_mcp` can compile this.
Future<void> main() => WorkbenchMcpServer.forThisCheckout().serveStdio();
