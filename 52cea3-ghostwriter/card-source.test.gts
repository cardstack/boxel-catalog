import { module, test } from 'qunit';

import { lookupSource, releaseSource } from './card-source';

// A stand-in for the realm: the card's file names its module, and the
// module's code says which version it is. Counts every read of the module.
function fakeRealm(cardId: string) {
  const state = { version: 1, moduleReads: 0 };
  const realFetch = globalThis.fetch;
  globalThis.fetch = (async (input: RequestInfo | URL) => {
    const url = String(input);
    if (url === `${cardId}.json`) {
      return new Response(
        JSON.stringify({
          data: { meta: { adoptsFrom: { module: './thing', name: 'Thing' } } },
        }),
      );
    }
    if (url.endsWith('/thing.gts')) {
      state.moduleReads++;
      return new Response(`// version ${state.version}`);
    }
    return new Response('', { status: 404 });
  }) as typeof fetch;
  return { state, restore: () => (globalThis.fetch = realFetch) };
}
async function settled(lookup: { settled: boolean }) {
  for (let i = 0; i < 50 && !lookup.settled; i++) {
    await new Promise((r) => setTimeout(r, 0));
  }
}
let n = 0;
const freshId = () => `https://example.test/realm/Thing/card-${++n}`;

export function runTests() {
  module('Unit | Ghostwriter card source', function () {
    test('two views open at once share one read', async function (assert) {
      const id = freshId();
      const realm = fakeRealm(id);
      try {
        const a = lookupSource(id);
        const b = lookupSource(id);
        assert.strictEqual(a, b, 'the same lookup');
        await settled(a);
        assert.strictEqual(
          realm.state.moduleReads,
          1,
          'the module is read once',
        );
        assert.strictEqual(
          a.result.status === 'ready' ? a.result.code : '',
          '// version 1',
        );
        releaseSource(a);
        releaseSource(b);
      } finally {
        realm.restore();
      }
    });

    test('reopening after an edit reads the new code', async function (assert) {
      const id = freshId();
      const realm = fakeRealm(id);
      try {
        const first = lookupSource(id);
        await settled(first);
        releaseSource(first);
        realm.state.version = 2;
        const again = lookupSource(id);
        assert.notStrictEqual(
          again,
          first,
          'a new lookup after every view closed',
        );
        await settled(again);
        assert.strictEqual(
          again.result.status === 'ready' ? again.result.code : '',
          '// version 2',
          'the edited code',
        );
        releaseSource(again);
      } finally {
        realm.restore();
      }
    });

    test('a lookup still held stays shared', async function (assert) {
      const id = freshId();
      const realm = fakeRealm(id);
      try {
        const a = lookupSource(id);
        await settled(a);
        const b = lookupSource(id);
        assert.strictEqual(a, b, 'a view opened later joins the held lookup');
        assert.strictEqual(realm.state.moduleReads, 1);
        releaseSource(a);
        releaseSource(b);
      } finally {
        realm.restore();
      }
    });

    test('a view closed before the read finishes leaves nothing behind', async function (assert) {
      const id = freshId();
      const realm = fakeRealm(id);
      try {
        const a = lookupSource(id);
        releaseSource(a);
        await settled(a);
        const b = lookupSource(id);
        assert.notStrictEqual(b, a, 'the finished lookup was forgotten');
        await settled(b);
        releaseSource(b);
      } finally {
        realm.restore();
      }
    });
  });
}
