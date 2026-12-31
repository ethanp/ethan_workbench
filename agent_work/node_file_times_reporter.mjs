// A `node --test` reporter that timed_test_run.mjs reads each file's time from.
import { relative } from 'node:path';

export default async function* reportTopLevelTests(events) {
  for await (const { type, data } of events) {
    if ((type !== 'test:pass' && type !== 'test:fail') || data.nesting !== 0 || !data.file) continue;
    yield `${JSON.stringify({ file: data.file, name: data.name, ms: data.details.duration_ms })}\n`;
  }
}

/** The report as timed files: the tests of one file run one after another, so their times add up. */
export function nodeFileTimes(report, packageFolder) {
  const byFile = new Map();
  for (const line of report.split('\n').filter(Boolean)) {
    const test = JSON.parse(line);
    const file = relative(packageFolder, test.file);
    const times = byFile.get(file) ?? { file, ms: 0, slowestTestMs: -1 };
    const ms = Math.round(test.ms);
    times.ms += ms;
    if (ms > times.slowestTestMs) Object.assign(times, { slowestTest: test.name, slowestTestMs: ms });
    byFile.set(file, times);
  }
  return [...byFile.values()];
}
