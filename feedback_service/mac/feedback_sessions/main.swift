import Foundation

// macOS Local Network privacy grants access to an app, not to a script under
// launchd. This app only runs the script it is given, so the grant covers it.
let command = ["/bin/bash"] + CommandLine.arguments.dropFirst()
var argv: [UnsafeMutablePointer<CChar>?] = command.map { strdup($0) } + [nil]

// Spawned into this app's process group, which launchd ends with the app. A
// Foundation `Process` gets a group of its own, and its loop outlives a bootout.
var scriptPid = pid_t()
let spawnError = posix_spawn(&scriptPid, command[0], nil, nil, &argv, environ)
guard spawnError == 0 else {
    fputs("Could not run \(command[0]): \(String(cString: strerror(spawnError)))\n", stderr)
    exit(1)
}

var waitStatus: Int32 = 0
while waitpid(scriptPid, &waitStatus, 0) == -1 && errno == EINTR {}
let endingSignal = waitStatus & 0x7f
exit(endingSignal == 0 ? (waitStatus >> 8) & 0xff : 128 + endingSignal)
