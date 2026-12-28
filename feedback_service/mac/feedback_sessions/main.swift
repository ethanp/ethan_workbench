import Foundation

// macOS Local Network privacy grants access to an app, not to a script under
// launchd. This app only runs the script it is given, so the grant covers it.
let script = Process()
script.executableURL = URL(fileURLWithPath: "/bin/bash")
script.arguments = Array(CommandLine.arguments.dropFirst())
try script.run()
script.waitUntilExit()
exit(script.terminationStatus)
