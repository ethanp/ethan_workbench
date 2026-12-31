// The failing tests of a run, each as `{ name, file, error, stack, printed }`,
// read from what `flutter test` and `node --test` report. `file` is relative to
// the folder the run was in, and missing when the report names none.
import { relative } from 'node:path';

/** What a test printed is kept up to this many characters. */
const keptPrintedLength = 20_000;

const exceptionBanner = '══╡ EXCEPTION';

/**
 * A widget test's error only says to see what was printed, where its exception
 * is, so from that on; without one, the end.
 */
function keptPrinted(messages) {
  const printed = messages.join('\n');
  const exception = printed.indexOf(exceptionBanner);
  return exception < 0 ? printed.slice(-keptPrintedLength) : printed.slice(exception, exception + keptPrintedLength);
}

/**
 * From the lines of Flutter's JSON reporter. `unfinishedError`, when the run was
 * stopped, is what to say of the tests whose ids are in `unfinishedIds`.
 */
export function flutterTestFailures(report, folder, { unfinishedIds = [], unfinishedError } = {}) {
  const suiteFiles = new Map();
  const tests = new Map();
  for (const line of report.split('\n')) {
    // The last line of a stopped run may be half written.
    if (!line.startsWith('{') || !line.endsWith('}')) continue;
    const event = JSON.parse(line);
    if (event.type === 'suite') suiteFiles.set(event.suite.id, relative(folder, event.suite.path));
    if (event.type === 'testStart') {
      tests.set(event.test.id, { name: event.test.name, suiteId: event.test.suiteID, errors: [], stacks: [], printed: [] });
    }
    if (event.type === 'print') tests.get(event.testID)?.printed.push(event.message);
    if (event.type === 'error') {
      tests.get(event.testID)?.errors.push(event.error);
      tests.get(event.testID)?.stacks.push(event.stackTrace);
    }
  }
  for (const id of unfinishedIds) tests.get(id)?.errors.push(unfinishedError);
  return [...tests.values()].filter(({ errors }) => errors.length > 0).map(({ name, suiteId, errors, stacks, printed }) => {
    const file = suiteFiles.get(suiteId);
    return {
      // A file that does not compile fails as the test of loading it.
      name: name.startsWith('loading ') ? `loading ${file}` : name,
      file,
      error: errors.join('\n'),
      stack: stacks.filter(Boolean).join('\n'),
      printed: keptPrinted(printed),
    };
  });
}

/** From the "failing tests" that end the output of `node --test`. */
export function nodeTestFailures(output) {
  const [, ...blocks] = output.split(/^test at /m);
  return blocks.map((block) => {
    const [place, title = '', ...error] = block.trimEnd().split('\n');
    return {
      name: title.replace(/^✖ /, '').replace(/ \([\d.]+ms\)$/, ''),
      file: place.match(/^(.+?):\d+:\d+$/)?.[1],
      error: error.join('\n'),
      stack: '',
      printed: '',
    };
  });
}

/** For reading: each test's name and file, then its error. */
export function describeFailures(failures, { mostTests = Infinity, mostLines = Infinity } = {}) {
  const described = failures.slice(0, mostTests).map(({ name, file, error, stack, printed }) => {
    const exception = printed.startsWith(exceptionBanner) ? printed : '';
    const lines = [error, stack, exception].filter(Boolean).join('\n').trimEnd().split('\n');
    const cut = lines.length > mostLines ? [...lines.slice(0, mostLines), '...'] : lines;
    return [`${name} (${file ?? 'file not named'})`, ...cut.map((line) => `  ${line}`)].join('\n');
  });
  if (failures.length > mostTests) described.push(`and ${failures.length - mostTests} more`);
  return described.join('\n');
}
