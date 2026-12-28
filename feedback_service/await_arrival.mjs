#!/usr/bin/env node
// Returns as soon as the user sends something a session should start on, and
// after a minute regardless, for what no arrival announces: see the README.
//
//   await_arrival.mjs [count]    prints the count to pass next time; with none,
//                                returns at once
import { fileURLToPath } from 'node:url';
import { feedbackClient, requireEnv } from './feedback_client.mjs';

/** How often a session that ended silently, or a freed queue, is looked for. */
const atMostMs = 60_000;

/** Resolves to the service's count of arrivals, once it is not `seen` or `waitMs` have passed. */
export async function awaitArrival(request, seen, { waitMs = atMostMs } = {}) {
  const deadline = Date.now() + waitMs;
  let count;
  do {
    const { arrivals } = await (await request('GET', `/arrivals?after=${encodeURIComponent(seen)}`)).json();
    count = String(arrivals);
  } while (count === seen && Date.now() < deadline);
  return count;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const request = feedbackClient({
    urls: requireEnv('FEEDBACK_URLS'),
    password: requireEnv('FEEDBACK_PASSWORD'),
  });
  try {
    console.log(await awaitArrival(request, process.argv[2] ?? ''));
  } catch (error) {
    console.error(`${new Date().toISOString()} ${error.message}`);
    process.exitCode = 1;
  }
}
