import { waitUntil } from '@ember/test-helpers';
import { module, test } from 'qunit';

import { setupBaseRealm } from '@cardstack/host/tests/helpers/base-realm';
import { renderCard } from '@cardstack/host/tests/helpers/render-component';
import { setupRenderingTest } from '@cardstack/host/tests/helpers/setup';
import { CardDef } from '@cardstack/base/card-api';

import { readSourceWith } from './card-source';
import { Ghostwriter } from './ghostwriter';

import { getLoader } from '../tests/helpers/field-test-helpers';

const CODE = Array.from(
  { length: 12 },
  (_, i) => `export const line${i} = ${i};`,
).join('\n');

// A stand-in for the realm whose read of the card's file waits until the
// test settles it; the module read behind it answers straight away.
function heldRealm(cardId: string) {
  let settle: { resolve: () => void; reject: (e: Error) => void } = {
    resolve: () => {},
    reject: () => {},
  };
  const held = new Promise<Response>((resolve, reject) => {
    settle = {
      resolve: () =>
        resolve(
          new Response(
            JSON.stringify({
              data: {
                meta: { adoptsFrom: { module: './thing', name: 'Thing' } },
              },
            }),
          ),
        ),
      reject,
    };
  });
  const restore = readSourceWith((async (input: RequestInfo | URL) => {
    const url = String(input);
    if (url === `${cardId}.json`) return held;
    if (url.endsWith('/thing.gts')) return new Response(CODE);
    return new Response('', { status: 404 });
  }) as typeof fetch);
  return { settle, restore };
}
const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));
let n = 0;
const freshId = () => `https://example.test/realm/Thing/held-${++n}`;

// one second of typing, then the linked card: the clock built before the
// code arrives would end well inside the time the read is held
function linkedReplay(id: string) {
  return new Ghostwriter({
    typingSeconds: 1,
    showCardAtEnd: true,
    preview: new CardDef({ id }),
  });
}

export function runTests() {
  module('Rendering | Ghostwriter playback', function (hooks) {
    setupRenderingTest(hooks);
    setupBaseRealm(hooks);

    test('a slow read plays the code from the start once it arrives', async function (assert) {
      const id = freshId();
      const realm = heldRealm(id);
      try {
        await renderCard(getLoader(), linkedReplay(id), 'isolated');
        await wait(1500);

        assert
          .dom('[data-ots-waiting]')
          .exists('still waiting for the code past the first timeline');
        assert
          .dom('[data-ots-preview]')
          .doesNotExist('the card is not shown before any code played');
        assert.dom('[data-ots-play]').isDisabled('nothing to play yet');

        realm.settle.resolve();
        await waitUntil(() => document.querySelector('.ots-code'), {
          timeout: 2000,
        });
        const shown = document.querySelector('.ots-code')?.textContent ?? '';
        assert.ok(
          shown.length < CODE.length,
          'the code is being typed, not already finished',
        );
        assert.dom('[data-ots-play]').hasAttribute('aria-label', 'Pause');
        assert
          .dom('[data-ots-preview]')
          .doesNotExist('the replay plays in view, not behind the card');

        await waitUntil(() => document.querySelector('[data-ots-preview]'), {
          timeout: 4000,
        });
        assert
          .dom('[data-ots-preview]')
          .exists('the card follows once the code is written');
      } finally {
        realm.restore();
      }
    });

    test('a failed read keeps its error in view', async function (assert) {
      const id = freshId();
      const realm = heldRealm(id);
      try {
        await renderCard(getLoader(), linkedReplay(id), 'isolated');
        await wait(1200);
        realm.settle.reject(new Error('The realm is unreachable.'));
        await waitUntil(
          () =>
            document
              .querySelector('[data-ots-waiting]')
              ?.textContent?.includes('unreachable'),
          { timeout: 2000 },
        );
        await wait(1500);

        assert
          .dom('[data-ots-waiting]')
          .containsText('The realm is unreachable.', 'the error stays');
        assert
          .dom('[data-ots-preview]')
          .doesNotExist('the card does not cover the error');
        assert.dom('[data-ots-play]').isDisabled('nothing to play');
      } finally {
        realm.restore();
      }
    });
  });
}
