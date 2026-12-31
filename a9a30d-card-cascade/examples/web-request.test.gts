import { module, test } from 'qunit';

import { WebRequest } from './web-request';

// swaps the card's fetch for the length of one run
async function withFetch(
  fake: typeof fetch,
  run: () => Promise<unknown>,
): Promise<unknown> {
  WebRequest.fetchWith = fake;
  try {
    return await run();
  } finally {
    WebRequest.fetchWith = undefined;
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

    test('a site that never answers fails the step instead of holding the run', async function (assert) {
      const req = new WebRequest({ url: 'https://example.test/slow' });
      const before = WebRequest.timeoutMs;
      WebRequest.timeoutMs = 50;
      let error = '';
      try {
        await withFetch(
          (_url, init) =>
            new Promise<Response>((_resolve, reject) =>
              init?.signal?.addEventListener('abort', () =>
                reject(new DOMException('aborted', 'AbortError')),
              ),
            ),
          () => req.cascadeRun({} as any),
        );
      } catch (e: any) {
        error = String(e?.message ?? e);
      } finally {
        WebRequest.timeoutMs = before;
      }
      assert.true(error.includes('didn’t answer'), error);
      assert.notOk(req.status, 'no status is left behind');
    });
  });
}
