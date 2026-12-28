import { waitUntil } from '@ember/test-helpers';
import { getService } from '@universal-ember/test-support';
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

import type PublishListingCommand from '../../../cards/real-estate/commands/publish-listing-command';
import type { PropertyListing } from '../../../cards/real-estate/property-listing';

// @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
const catalogRealmURL: string = new URL('../../../', import.meta.url).href;
const realmURL = 'http://test-realm/property-marketplace/';
const publishModule = `${catalogRealmURL}cards/real-estate/commands/publish-listing-command`;
const appModule = `${catalogRealmURL}cards/property-marketplace/property-marketplace-app`;
const listingModule = `${catalogRealmURL}cards/real-estate/property-listing`;

function app() {
  return {
    data: {
      type: 'card',
      attributes: { cardInfo: { name: 'Property Marketplace' } },
      meta: {
        adoptsFrom: { module: appModule, name: 'PropertyMarketplaceApp' },
      },
    },
  };
}

function listing(
  headline: string,
  status: string,
  amount: number | null,
  publishedAt: string | null,
  extra: Record<string, unknown> = {},
) {
  return {
    data: {
      type: 'card',
      attributes: {
        headline,
        status,
        publishedAt,
        askingPrice:
          amount == null ? null : { amount, currency: { code: 'USD' } },
        ...extra,
      },
      meta: { adoptsFrom: { module: listingModule, name: 'PropertyListing' } },
    },
  };
}

const APP = '[data-test-app="property-marketplace"]';

// Pret UI's Stat has no hook on its value, so read the element after its label.
function valueOnMarket(): string | undefined {
  return document
    .querySelector(
      `${APP} [data-test-stat="value-on-market"] [data-test-pretui-stat-label]`,
    )
    ?.nextElementSibling?.textContent?.trim();
}

function appText(): string {
  return document.querySelector(APP)?.textContent ?? '';
}

function daysAgo(days: number): string {
  return new Date(Date.now() - days * 24 * 60 * 60 * 1000).toISOString();
}

export function runTests() {
  module(
    'Acceptance | Catalog | apps - property marketplace',
    function (hooks) {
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

      async function open() {
        await visitOperatorMode({
          stacks: [
            [
              {
                id: `${realmURL}PropertyMarketplaceApp/main`,
                format: 'isolated',
              },
            ],
          ],
        });
        await waitUntil(() => Boolean(document.querySelector(APP)), {
          timeout: 30000,
        });
      }

      test('it reads the book: value on the market and what needs attention', async function (assert) {
        await setupAcceptanceTestRealm({
          realmURL,
          mockMatrixUtils,
          contents: {
            ...SYSTEM_CARD_FIXTURE_CONTENTS,
            'PropertyMarketplaceApp/main.json': app(),
            'PropertyListing/test-stale.json': listing(
              'Test Stale House',
              'published',
              400000,
              daysAgo(45),
            ),
            'PropertyListing/test-offer.json': listing(
              'Test Offer Flat',
              'under-offer',
              100000,
              daysAgo(5),
            ),
            'PropertyListing/test-draft.json': listing(
              'Test Draft Cottage',
              'draft',
              null,
              null,
            ),
          },
        });
        await open();
        await waitUntil(() => appText().includes('Test Draft Cottage'), {
          timeout: 30000,
        });

        assert.strictEqual(
          valueOnMarket(),
          '$500,000',
          'the value on the market sums the two live listings',
        );
        let attention =
          document.querySelector('[data-test-attention]')?.textContent ?? '';
        assert.ok(
          attention.includes('Test Stale House'),
          'a live listing past 30 days needs attention',
        );
        assert.ok(
          attention.includes('Test Draft Cottage'),
          'a draft with no price needs attention',
        );
        assert.notOk(
          attention.includes('Test Offer Flat'),
          'a fresh listing does not',
        );
      });

      test('publishing calls the MLS number a sample only when it made one up', async function (assert) {
        let ready = {
          address: { addressLine1: '1 Test Street', city: 'Testville' },
          photos: {
            images: [
              { sourceMode: 'url', url: 'https://example.com/photo.jpg' },
            ],
          },
        };
        await setupAcceptanceTestRealm({
          realmURL,
          mockMatrixUtils,
          contents: {
            ...SYSTEM_CARD_FIXTURE_CONTENTS,
            'PropertyListing/entered.json': listing(
              'Entered',
              'prepared',
              400000,
              null,
              { ...ready, mlsNumber: 'MLS-12345678' },
            ),
            'PropertyListing/none.json': listing(
              'None',
              'prepared',
              400000,
              null,
              ready,
            ),
          },
        });
        await visitOperatorMode({ stacks: [[]] });
        let { default: Command } = (await getService(
          'loader-service',
        ).loader.import(publishModule)) as {
          default: typeof PublishListingCommand;
        };
        let publish = async (id: string) => {
          let card = (await getService('store').get(
            `${realmURL}PropertyListing/${id}`,
          )) as PropertyListing;
          return new Command(getService('tool-service').commandContext).execute(
            { listing: card, channels: [] },
          );
        };

        let entered = await publish('entered');
        assert.strictEqual(entered.mlsNumber, 'MLS-12345678');
        assert.ok(entered.message?.includes('no channel was contacted'));
        assert.notOk(
          entered.message?.includes('sample'),
          "the agent's own number is not called a sample",
        );

        let minted = await publish('none');
        assert.ok(
          minted.message?.includes(`${minted.mlsNumber} is a sample number`),
          'a number the command made up is called a sample',
        );
      });

      test('it renders an empty realm with a prompt to create a listing', async function (assert) {
        await setupAcceptanceTestRealm({
          realmURL,
          mockMatrixUtils,
          contents: {
            ...SYSTEM_CARD_FIXTURE_CONTENTS,
            'PropertyMarketplaceApp/main.json': app(),
          },
        });
        await open();
        await waitUntil(() => appText().includes('No listings yet'), {
          timeout: 30000,
        });

        assert.ok(
          appText().includes('Create the first listing'),
          'the empty realm offers the first listing',
        );
      });
    },
  );
}
