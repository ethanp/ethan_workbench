// Only for sessions that opened while the test runner was still this script, or
// whose rules still name it: it is now `scripts/timed_test`. Delete this file
// once `agent-rules` names that and those sessions have ended.
import { spawn } from 'node:child_process';
import { constants } from 'node:os';
import { fileURLToPath } from 'node:url';

const run = spawn(fileURLToPath(new URL('../scripts/timed_test', import.meta.url)), process.argv.slice(2), { stdio: 'inherit' });
for (const signal of ['SIGHUP', 'SIGINT', 'SIGTERM']) process.on(signal, () => run.kill(signal));
run.on('close', (code, signal) => { process.exitCode = code ?? 128 + constants.signals[signal]; });
