#!/usr/bin/env node
// What testing cost each session, from what timed_test_run.mjs kept: how long
// its runs waited for a test slot, how long they ran, and on which files.
//   node agent_work/test_time_report.mjs [--hours 24]
import { readdir, readFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import { join } from 'node:path';

const listedFiles = 3;
const listedOverall = 10;
const hoursAt = process.argv.indexOf('--hours');
const hours = hoursAt === -1 ? 24 : Number(process.argv[hoursAt + 1]);
const folder = join(homedir(), '.claude', 'test-times');
const since = Date.now() - hours * 60 * 60 * 1000;

const names = await readdir(folder).catch((error) => {
  if (error.code !== 'ENOENT') throw error;
  return [];
});
const runs = (await Promise.all(names.filter((name) => name.endsWith('.json')).map(async (name) => {
  // Another run may forget an old one between the listing and the read.
  const text = await readFile(join(folder, name), 'utf8').catch(() => null);
  return text === null ? null : JSON.parse(text);
}))).filter((run) => run && run.endedAt > since);

const minutes = (ms) => `${(ms / 60000).toFixed(1)} min`;
const sum = (amounts) => amounts.reduce((total, amount) => total + amount, 0);

/** What [group] waited and ran. Runs kept before waits were recorded count as no wait. */
const totals = (group) => `${group.length} runs, waited ${minutes(sum(group.map((run) => run.waitedMs ?? 0)))}, `
  + `ran ${minutes(sum(group.map((run) => run.endedAt - run.startedAt)))}`
  + (group.some((run) => run.outcome === 'stopped')
    ? `, ${group.filter((run) => run.outcome === 'stopped').length} stopped` : '')
  + (group.some((run) => run.isWholeSuite) ? `, ${group.filter((run) => run.isWholeSuite).length} whole suites` : '');

function costliestFiles(group, count) {
  const byFile = new Map();
  for (const run of group) {
    for (const { file, ms } of run.files) {
      const key = `${run.project}/${file}`;
      const cost = byFile.get(key) ?? { ms: 0, times: 0 };
      byFile.set(key, { ms: cost.ms + ms, times: cost.times + 1 });
    }
  }
  return [...byFile].sort(([, a], [, b]) => b.ms - a.ms).slice(0, count)
    .map(([file, cost]) => `    ${minutes(cost.ms)} in ${cost.times} runs  ${file}`);
}

const sessionOf = (run) => {
  if (run.isForTrain) return 'release train';
  if (run.session === undefined) return 'session not recorded';
  const items = run.feedbackIds.map((id) => id.slice(0, 8)).join(', ');
  return `${run.session?.slice(0, 8) ?? 'outside Claude'}${items ? ` (feedback ${items})` : ''}`;
};

console.log(`Past ${hours} hours: ${totals(runs)}`);
console.log(costliestFiles(runs, listedOverall).join('\n'));
const bySession = Map.groupBy(runs, sessionOf);
const cost = (group) => sum(group.map((run) => (run.waitedMs ?? 0) + run.endedAt - run.startedAt));
for (const [session, group] of [...bySession].sort(([, a], [, b]) => cost(b) - cost(a))) {
  console.log(`\n${session}: ${totals(group)}`);
  console.log(costliestFiles(group, listedFiles).join('\n'));
}
