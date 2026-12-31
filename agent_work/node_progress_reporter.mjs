// A `node --test` reporter that says when each test file starts and ends, as
// lines appended while the run goes:
//   {"file": "shelf.test.mjs", "state": "running", "startedAt": ms}
//   {"file": "shelf.test.mjs", "state": "passed", "startedAt": ms, "ms": 900}
// The last line of a file is how it stands, so that a rerun only adds lines.
// lib/checks/timed_test.dart writes the same for `flutter test`.
import { relative, resolve } from 'node:path';

export default async function* nodeProgress(events) {
  const startedAt = new Map();
  for await (const { type, data } of events) {
    if (type !== 'test:dequeue' && type !== 'test:complete') continue;
    // A file stands as a test of its own around those in it, named by its path.
    if (data.nesting !== 0 || !data.file || resolve(data.name) !== data.file) continue;
    const file = relative(process.cwd(), data.file);
    if (type === 'test:dequeue') {
      startedAt.set(file, Date.now());
      yield `${JSON.stringify({ file, state: 'running', startedAt: startedAt.get(file) })}\n`;
    } else {
      yield `${JSON.stringify({
        file,
        state: data.details.passed ? 'passed' : 'failed',
        startedAt: startedAt.get(file),
        ms: Math.round(data.details.duration_ms),
      })}\n`;
    }
  }
}
