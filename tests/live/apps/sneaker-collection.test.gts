import { click, waitUntil } from '@ember/test-helpers';
import { module, test } from 'qunit';

import {
  setupLocalIndexing,
  setupOnSave,
  setupAuthEndpoints,
  setupUserSubscription,
  setupAcceptanceTestRealm,
  SYSTEM_CARD_FIXTURE_CONTENTS,
  visitOperatorMode,
} from '@cardstack/host/tests/helpers';
import { setupMockMatrix } from '@cardstack/host/tests/helpers/mock-matrix';
import { setupApplicationTest } from '@cardstack/host/tests/helpers/setup';

// @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
const catalogRealmURL: string = new URL('../../../', import.meta.url).href;
const realmURL = 'http://test-realm/sneaker-collection/';
const appModule = `${catalogRealmURL}cards/sneaker-collection/sneaker-collection-app`;
const sneakers = `${catalogRealmURL}cards/sneakers/`;

function card(
  module: string,
  name: string,
  attributes: Record<string, unknown> = {},
  links: Record<string, string> = {},
) {
  return {
    data: {
      type: 'card',
      attributes,
      relationships: Object.fromEntries(
        Object.entries(links).map(([field, id]) => [
          field,
          { links: { self: `${realmURL}${id}` } },
        ]),
      ),
      meta: { adoptsFrom: { module, name } },
    },
  };
}

function app() {
  return card(appModule, 'SneakerCollectionApp', {
    cardInfo: { name: 'Sneaker Collection' },
  });
}

function item(name: string, attributes: Record<string, unknown> = {}) {
  return card(`${sneakers}collection-item`, 'CollectionItem', {
    cardInfo: { name },
    ...attributes,
  });
}

function listing(itemId: string, listingStatus: string) {
  return card(
    `${sneakers}listing`,
    'Listing',
    { listingStatus },
    { collectionItem: itemId },
  );
}

const LISTED = 'Example Listed Pair';
const PENDING = 'Example Pending Pair';
const PLAIN = 'Example Plain Pair';

function text(selector: string): string {
  return (document.querySelector(selector)?.textContent ?? '')
    .replace(/\s+/g, ' ')
    .trim();
}

function pairText(name: string): string {
  return text(`[data-test-pair="${name}"]`);
}

// What a screen reader hears: the rolling digits are aria-hidden.
function statText(name: string): string {
  let stat = document
    .querySelector(`[data-test-stat="${name}"]`)
    ?.cloneNode(true) as Element | undefined;
  stat?.querySelectorAll('[aria-hidden="true"]').forEach((el) => el.remove());
  return (stat?.textContent ?? '').replace(/\s+/g, ' ').trim();
}

export function runTests() {
  module('Acceptance | Catalog | apps - sneaker collection', function (hooks) {
    setupApplicationTest(hooks);
    setupLocalIndexing(hooks);
    setupOnSave(hooks);

    let mockMatrixUtils = setupMockMatrix(hooks, {
      loggedInAs: '@testuser:localhost',
      activeRealms: [realmURL],
    });

    hooks.beforeEach(function () {
      mockMatrixUtils.createAndJoinRoom({
        sender: '@testuser:localhost',
        name: 'room-test',
      });
      setupUserSubscription();
      setupAuthEndpoints();
    });

    async function setup(contents: Record<string, unknown>) {
      return await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'SneakerCollectionApp/main.json': app(),
          ...contents,
        } as any,
      });
    }

    async function open(id: string) {
      await visitOperatorMode({
        stacks: [[{ id: `${realmURL}${id}`, format: 'isolated' }]],
      });
    }

    async function waitFor(selector: string) {
      await waitUntil(() => Boolean(document.querySelector(selector)), {
        timeout: 30000,
      });
    }

    test('it marks a pair from its listing and its authentication record', async function (assert) {
      await setup({
        'CollectionItem/listed.json': item(LISTED),
        'CollectionItem/pending.json': item(PENDING),
        // Carries a sale date, but its only listing has ended.
        'CollectionItem/plain.json': item(PLAIN, { listedAt: '2026-01-05' }),
        'Listing/listed.json': listing('CollectionItem/listed', 'active'),
        'Listing/plain.json': listing('CollectionItem/plain', 'cancelled'),
        'AuthenticationRecord/pending.json': card(
          `${sneakers}authentication-record`,
          'AuthenticationRecord',
          { outcome: 'pending' },
          { item: 'CollectionItem/pending' },
        ),
      });
      await open('SneakerCollectionApp/main');
      await waitFor(`[data-test-pair="${LISTED}"]`);

      assert.true(
        pairText(LISTED).includes('For sale'),
        'an active listing marks its pair for sale, with no listedAt on it',
      );
      assert.true(
        pairText(LISTED).includes('Not verified'),
        'a pair with no authentication record is not verified',
      );
      assert.true(
        pairText(PENDING).includes('Authenticating'),
        'a pending record marks its pair as authenticating',
      );
      assert.false(
        pairText(PENDING).includes('For sale'),
        'a pair with no listing is not for sale',
      );
      assert.true(
        pairText(PLAIN).includes('Not verified'),
        'the third pair is not verified',
      );
      assert.false(
        pairText(PLAIN).includes('For sale'),
        'a cancelled listing does not mark its pair for sale',
      );
      assert.strictEqual(
        statText('for-sale'),
        'For sale 1 pairs with an active listing',
        'one pair is counted as for sale',
      );
    });

    test('New listing creates an active listing', async function (assert) {
      await setup({ 'CollectionItem/plain.json': item(PLAIN) });
      await open('SneakerCollectionApp/main');
      await waitFor('[data-test-tab="market"]');
      await waitFor(`[data-test-pair="${PLAIN}"]`);
      let saved: any;
      (this as any).onSave((_url: URL, doc: any) => (saved = doc));
      await click('[data-test-tab="market"]');
      await click('[data-test-new-listing]');
      await waitUntil(() => saved, { timeout: 30000 });

      assert.strictEqual(saved.data.meta.adoptsFrom.name, 'Listing');
      assert.strictEqual(
        saved.data.attributes.listingStatus,
        'active',
        'the new listing counts as active without another edit',
      );
    });

    test("a pair's own page takes for sale from its listing", async function (assert) {
      await setup({
        'CollectionItem/listed.json': item(LISTED),
        'CollectionItem/plain.json': item(PLAIN, { listedAt: '2026-01-05' }),
        // The ended listing comes back first, so the page has to look past it.
        'Listing/a-ended.json': listing('CollectionItem/listed', 'cancelled'),
        'Listing/b-listed.json': listing('CollectionItem/listed', 'active'),
        'Listing/plain.json': listing('CollectionItem/plain', 'cancelled'),
      });
      await open('CollectionItem/listed');
      await waitFor('[data-test-for-sale]');
      assert.dom('[data-test-for-sale]').hasText('for sale');

      await open('CollectionItem/plain');
      await waitFor('[data-test-listing-status]');
      assert.dom('[data-test-listing-status]').hasText('cancelled');
      assert
        .dom('[data-test-for-sale]')
        .doesNotExist('a cancelled listing leaves the pair off sale');
    });
  });
}
