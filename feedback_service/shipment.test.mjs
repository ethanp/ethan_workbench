import assert from 'node:assert/strict';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { after, before, test } from 'node:test';
import { FeedbackStore } from './feedback_store.mjs';
import { createFeedbackServer } from './server.mjs';

let server;
let folder;
let baseUrl;

/** Throws what the service answered when it refused. */
async function request(method, path, body) {
  const response = await fetch(baseUrl + path, {
    method,
    headers: { Authorization: 'Bearer secret' },
    body: body && JSON.stringify(body),
  });
  if (!response.ok) throw new Error((await response.json()).error);
  return response;
}

before(async () => {
  folder = await mkdtemp(join(tmpdir(), 'feedback-shipment-'));
  server = createFeedbackServer({ store: new FeedbackStore(folder), password: 'secret' });
  await new Promise((done) => server.listen(0, '127.0.0.1', done));
  baseUrl = `http://127.0.0.1:${server.address().port}`;
});

after(async () => {
  server.close();
  await rm(folder, { recursive: true, force: true });
});

const served = async (id) => (await request('GET', `/feedback/${id}`)).json();

async function startedItem(id) {
  await request('PUT', `/feedback/${id}`, { app: 'workbench', message: 'Fix it', platform: 'macOS', sentAt: new Date().toISOString() });
  await request('POST', `/feedback/${id}/start`, { claudeSession: `s-${id.slice(0, 4)}`, isIsolated: true });
}

const shipment = { apps: ['workbench'], resolution: 'Fixed it.', changeSummary: 'Fixed it.' };

test('shipping frees the bay and leaves the item to the factory until it resolves', async () => {
  const id = '11111111-1111-4111-8111-111111111111';
  await startedItem(id);
  assert.equal((await served(id)).holdsBay, true);

  await request('POST', `/feedback/${id}/ship`, shipment);
  const shipped = await served(id);
  assert.equal(shipped.status, 'working');
  assert.equal(shipped.holdsBay, undefined);
  assert.equal(shipped.claudeSession, undefined);
  assert.deepEqual(shipped.shipment.apps, ['workbench']);
  assert.equal((await (await request('GET', '/next')).json()).feedback, null);

  await request('POST', `/feedback/${id}/landed`, { outcome: { isShipped: true, message: 'On main', jobIds: ['job'] } });
  assert.deepEqual((await served(id)).shipment.landed.jobIds, ['job']);

  await request('POST', `/feedback/${id}/resolve`, { resolution: shipment.resolution, changeSummary: shipment.changeSummary });
  const resolved = await served(id);
  assert.equal(resolved.status, 'resolved');
  assert.equal(resolved.shipment, undefined);
});

test('what the factory cannot finish waits for another session, with the reason', async () => {
  const id = '22222222-2222-4222-8222-222222222222';
  await startedItem(id);
  await request('POST', `/feedback/${id}/ship`, shipment);

  await request('POST', `/feedback/${id}/send-back`, { reason: 'Not shipped: the tests fail.' });
  const sentBack = await served(id);
  assert.equal(sentBack.status, 'waiting');
  assert.equal(sentBack.shipment, undefined);
  assert.equal(sentBack.conversation.at(-1).text, 'Not shipped: the tests fail.');
  assert.equal((await (await request('GET', '/next')).json()).feedback.id, id);
  await assert.rejects(request('POST', `/feedback/${id}/send-back`, { reason: 'again' }), /does not have it/);
});
