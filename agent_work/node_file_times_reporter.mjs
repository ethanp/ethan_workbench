// A `node --test` reporter that lib/checks/timed_test.dart reads each file's time from.
export default async function* reportTopLevelTests(events) {
  for await (const { type, data } of events) {
    if ((type !== 'test:pass' && type !== 'test:fail') || data.nesting !== 0 || !data.file) continue;
    yield `${JSON.stringify({ file: data.file, name: data.name, ms: data.details.duration_ms })}\n`;
  }
}
