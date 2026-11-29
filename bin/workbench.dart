import 'package:ethan_workbench/cli/workbench_cli.dart';

/// Standalone CLI. Imports only `lib/cli/` files, which stay free of Flutter
/// so this runs under plain `dart run`.
Future<void> main(List<String> arguments) =>
    WorkbenchCli.forThisCheckout().run(arguments);
