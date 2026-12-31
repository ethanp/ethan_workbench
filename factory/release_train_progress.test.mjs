import assert from 'node:assert/strict';
import { test } from 'node:test';
import { rangeAtLoad } from './release_train_progress.mjs';

const runs = (count, seconds, load) => Array.from({ length: count }, (_, index) => ({ seconds: seconds + index, load }));

test('under five past runs give no range', () => {
  assert.ok(!rangeAtLoad(runs(4, 10, 2), 2));
});

test('the range follows the past runs at a load like this one', () => {
  const samples = [...runs(20, 10, 2), ...runs(20, 100, 30)];
  assert.ok(rangeAtLoad(samples, 2).high < 40);
  assert.ok(rangeAtLoad(samples, 30).low > 90);
});
