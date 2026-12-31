// What a finished command proves, read from the command and its output. Used by
// record_change_hook.mjs for every session on this Mac and by
// feedback_service/progress_hook.mjs for those that work on feedback.

// Where a program's name is the command being run, not an argument to another.
const commandStart = String.raw`(?:^|[;&|({]|\b(?:then|do)\b)[ \t]*(?:(?:\w+=\S*|env|time|nohup|timeout \S+)\s+)*`;
export const commandMatching = (program) => new RegExp(commandStart + program, 'm');

const testCommand = commandMatching(String.raw`(?:\S*flutter\s+test|node\s+--test|\S*scripts/timed_test|node\s+\S*timed_test_run\.mjs)(?![\w-])`);
const commitCommand = commandMatching(String.raw`git(?:\s+-[Cc]\s+\S+)*\s+commit(?![\w-])`);
const deployResultCommand = commandMatching(String.raw`\S*workbench\s+(?:deploy|job)(?![\w-])`);
export const deployTools = ['mcp__workbench__deploy', 'mcp__workbench__job'];

/** `script` without heredoc bodies, quoted text and comments, which only mention programs. */
export const commandsIn = (script) => script
  .replace(/<<-?\s*(['"]?)(\w+)\1(.*)\n[\s\S]*?\n\s*\2(?=\s|$)/g, '$3')
  .replace(/'[^']*'|"(?:\\.|[^"\\])*"|(?<![^\s;])#.*/g, 'Q');

/** Whether the command's output is piped on, which hides whether it succeeded. */
export const isPiped = (commands, program) =>
  new RegExp(program.source + String.raw`[^\n;]*(?<!\|)\|(?!\|)`, program.flags).test(commands);

/** The text a tool gave back, whichever shape its response has. */
export const outputOf = (response) => {
  if (typeof response === 'string') return response;
  if (response?.stdout !== undefined) return `${response.stdout}\n${response.stderr ?? ''}`;
  return [response?.content ?? response ?? []].flat().map((block) => block.text ?? '').join('\n');
};

export const isTestCommand = (command) => testCommand.test(commandsIn(command));

/** The test run a command's output shows, or undefined when it shows none. */
export function testRunOf(command, output) {
  if (!isTestCommand(command)) return undefined;
  const hasFailed = /Some tests failed|^(?:#|ℹ) fail [1-9]/m.test(output);
  const hasPassed = /All tests passed!|^(?:#|ℹ) fail 0$/m.test(output);
  // A filter may have cut the verdict off; then nothing is proven either way.
  if (!hasFailed && !hasPassed) return undefined;
  // One command may run several suites, some of them parts of another.
  const counts = [...output.matchAll(/^(?:#|ℹ) pass (\d+)|\+(\d+)(?: ~\d+)?: All tests passed!/gm)]
    .map(([, nodeCount, flutterCount]) => Number(nodeCount ?? flutterCount));
  return {
    passed: !hasFailed,
    command: command.match(/flutter\s+test|node\s+--test|timed_test(?:_run\.mjs)?/)[0],
    ...(!hasFailed && counts.length > 0 ? { count: Math.max(...counts) } : {}),
  };
}

/**
 * The installs the output of a deploy shows to have finished, whatever the call
 * asked for: a job names its app and platform when queued or looked up, and
 * only its own `succeeded` line proves it.
 */
export function installsShownBy(tool, commands, output) {
  if (!deployTools.includes(tool) && !deployResultCommand.test(commands)) return [];
  const jobs = new Map([...output.matchAll(/^(\S+)\t(\S+)\t(ios|macos)\t\w+$/gm)]
    .map(([, jobId, apps, platform]) => [jobId, { apps, onPhone: platform === 'ios' }]));
  const succeededIds = output.matchAll(/^(\S+)\t(?:\S+\t(?:ios|macos)\t)?succeeded$/gm);
  return [...new Set([...succeededIds].map(([, jobId]) => jobId))].flatMap((jobId) => jobs.get(jobId) ?? []);
}

export const hasCommitted = (commands) => commitCommand.test(commands) && !isPiped(commands, commitCommand);
