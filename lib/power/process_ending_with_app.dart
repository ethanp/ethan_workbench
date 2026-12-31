import 'dart:io';

/// Runs the arguments as a command and sends it SIGTERM once stdin closes.
/// A background job's stdin is /dev/null in `sh`, so the watcher reads the
/// pipe through descriptor 3. The watcher writes nowhere, so that it does not
/// hold the command's output open after the command ends.
const _endOnStdinCloseScript = r'''
exec 3<&0
"$@" </dev/null 3<&- &
command_pid=$!
{ cat <&3; kill "$command_pid"; } >/dev/null 2>&1 &
exec 3<&-
wait "$command_pid"
''';

/// Starts [command] so that it cannot outlive this app. The kernel closes the
/// returned process's stdin however the app ends (quit, crash, `kill -9`), so
/// no exit path has to remember to end it. Close `stdin` to end it sooner, or
/// to release the watcher once it has exited by itself.
///
/// The returned process is the shell around [command]: it carries the
/// command's output and exit code.
Future<Process> startProcessEndingWithApp(List<String> command) =>
    Process.start('/bin/sh', ['-c', _endOnStdinCloseScript, 'sh', ...command]);
