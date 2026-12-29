import { module, test } from 'qunit';

import { WebRequest } from './web-request';

// swaps the page's fetch for the length of one run
async function withFetch(
  fake: typeof fetch,
  run: () => Promise<unknown>,
): Promise<unknown> {
  const real = globalThis.fetch;
  globalThis.fetch = fake;
  try {
    return await run();
  } finally {
    globalThis.fetch = real;
  }
}

export function runTests() {
  module('Unit | Card Cascade | Web Request', function () {
    test('a failed request after a good one leaves nothing of the good one', async function (assert) {
      const req = new WebRequest({
        url: 'https://example.test/first',
        path: 'answer',
      });
      await withFetch(
        async () =>
          new Response(JSON.stringify({ answer: 'forty-two' }), {
            status: 200,
          }),
        () => req.cascadeRun({} as any),
      );
      assert.strictEqual(req.status, 200);
      assert.strictEqual(req.value, 'forty-two');

      req.url = 'https://example.test/second';
      let failed = false;
      await withFetch(
        async () => {
          throw new TypeError('Failed to fetch');
        },
        () => req.cascadeRun({} as any),
      ).catch(() => (failed = true));
      assert.true(failed, 'the run fails');
      assert.notOk(req.status, 'no status from the earlier request');
      assert.strictEqual(req.answer, '', 'no answer from the earlier request');
      assert.strictEqual(req.value, '', 'no value from the earlier request');
    });
  });
}
