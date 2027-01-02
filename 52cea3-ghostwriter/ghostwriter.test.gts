import { click, fillIn, waitUntil } from '@ember/test-helpers';
import { module, test } from 'qunit';

import { setupBaseRealm } from '@cardstack/host/tests/helpers/base-realm';
import { renderCard } from '@cardstack/host/tests/helpers/render-component';
import { setupRenderingTest } from '@cardstack/host/tests/helpers/setup';
import { CardDef } from '@cardstack/base/card-api';

import { readSourceWith } from './card-source';
import { Ghostwriter } from './ghostwriter';
import { compileWith } from './live-card';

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
// the replay plays only for people who haven't asked for less motion, so
// each test says which it is rather than taking the machine's setting
const noop = () => undefined;
function motionPreference(reduce: boolean) {
  const original = window.matchMedia;
  window.matchMedia = ((query: string) =>
    query.includes('prefers-reduced-motion')
      ? ({
          matches: reduce,
          media: query,
          onchange: null,
          addListener: noop,
          removeListener: noop,
          addEventListener: noop,
          removeEventListener: noop,
          dispatchEvent: () => false,
        } as MediaQueryList)
      : original.call(window, query)) as typeof window.matchMedia;
  return () => {
    window.matchMedia = original;
  };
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
      const restoreMotion = motionPreference(false);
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
        restoreMotion();
        realm.restore();
      }
    });

    test('with reduced motion a slow read shows the finished code once it arrives', async function (assert) {
      const id = freshId();
      const realm = heldRealm(id);
      const restoreMotion = motionPreference(true);
      try {
        await renderCard(getLoader(), linkedReplay(id), 'isolated');
        await wait(300);
        assert
          .dom('[data-ots-waiting]')
          .exists('waiting for the code, with nothing played');

        realm.settle.resolve();
        await waitUntil(() => document.querySelector('[data-ots-still]'), {
          timeout: 2000,
        });
        assert
          .dom('[data-ots-still]')
          .containsText('line11 = 11', 'the whole code, still');
        assert.dom('.ots-code').doesNotExist('nothing is typed out');
        assert
          .dom('[data-ots-preview]')
          .doesNotExist('the finished code stays in view');
      } finally {
        restoreMotion();
        realm.restore();
      }
    });

    test('side by side runs the code, then lets it be edited', async function (assert) {
      const restore = compileWith(() => '');
      const restoreMotion = motionPreference(false);
      try {
        const card = new Ghostwriter({
          code: CODE,
          typingSeconds: 2,
          showCardAtEnd: true,
          preview: new CardDef({ id: freshId() }),
        });
        await renderCard(getLoader(), card, 'isolated');
        await click('[data-ots-show] input[value="both"]');
        assert.dom('.ots-code').exists('the code is still being typed');
        assert.dom('[data-ots-live]').exists('the live card is beside it');
        assert.dom('[data-ots-editor]').doesNotExist('no editing mid-replay');

        await waitUntil(() => document.querySelector('[data-ots-editor]'), {
          timeout: 5000,
        });
        assert
          .dom('[data-ots-live]')
          .exists('the end doesn’t flip away from side by side');

        await click('[data-ots-replay]');
        assert.dom('[data-ots-live]').exists('replaying stays side by side');
        assert.dom('[data-ots-play]').hasAttribute('aria-label', 'Pause');
      } finally {
        restoreMotion();
        restore();
      }
    });

    test('scrubbing to the end finishes the replay', async function (assert) {
      const card = new Ghostwriter({
        code: CODE,
        // the slider rounds this down to 7.77
        typingSeconds: 7.7777,
      });
      await renderCard(getLoader(), card, 'isolated');
      const slider = document.querySelector(
        '[data-ots-scrub] input',
      ) as HTMLInputElement;
      await fillIn(slider, slider.max);

      assert.dom('[data-ots-still]').exists('the code is finished');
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
