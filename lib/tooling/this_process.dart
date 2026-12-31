import 'dart:ffi';

// What dart:io does not say of processes.

final int Function() _parentPid = DynamicLibrary.process()
    .lookupFunction<Int32 Function(), int Function()>('getppid');

final int Function(int, int) _kill = DynamicLibrary.process()
    .lookupFunction<Int32 Function(Int32, Int32), int Function(int, int)>(
      'kill',
    );

/// The process that has this one as its child now: another once it has died.
int parentProcessId() => _parentPid();

/// Whether a process of this user with that id is running.
bool isProcessAlive(int processId) => _kill(processId, 0) == 0;
