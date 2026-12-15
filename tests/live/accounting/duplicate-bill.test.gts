import { waitUntil } from '@ember/test-helpers';
import { getService } from '@universal-ember/test-support';
import { module, test } from 'qunit';

import type { CardDef } from '@cardstack/base/card-api';

import {
  setupLocalIndexing,
  setupIntegrationTestRealm,
  realmConfigCardJSON,
} from '@cardstack/host/tests/helpers';
import { setupMockMatrix } from '@cardstack/host/tests/helpers/mock-matrix';
import { renderComponent } from '@cardstack/host/tests/helpers/render-component';
import { setupRenderingTest } from '@cardstack/host/tests/helpers/setup';

import { Bill } from '../../../cards/accounting/ledger-cards';

// @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
const catalogRealmURL: string = new URL('../../../', import.meta.url).href;
const realmURL = 'http://test-realm/duplicate-bill/';
const TEST_USER = '@testuser:localhost';

const billJSON = (
  billNo: string,
  vendorId: string,
  status: string,
  extra: Record<string, unknown> = {},
) => ({
  data: {
    type: 'card',
    attributes: {
      billNo,
      vendorId,
      status,
      date: '2027-02-01',
      lines: [{ account: '6100', amountMinor: 1000 }],
      ...extra,
    },
    meta: {
      adoptsFrom: {
        module: `${catalogRealmURL}cards/accounting/ledger-cards`,
        name: 'Bill',
      },
    },
  },
});

export function runTests() {
  module(
    'Rendering | Catalog | accounting - duplicate bill no.',
    function (hooks) {
      setupRenderingTest(hooks);
      setupLocalIndexing(hooks);

      let mockMatrixUtils = setupMockMatrix(hooks, {
        loggedInAs: TEST_USER,
        activeRealms: [realmURL],
        autostart: true,
      });

      hooks.beforeEach(async function () {
        await setupIntegrationTestRealm({
          mockMatrixUtils,
          realmURL,
          permissions: { [TEST_USER]: ['read', 'write', 'realm-owner'] },
          contents: {
            'realm.json': realmConfigCardJSON({ name: 'Books' }),
            'Bill/posted.json': billJSON('INV-001', 'roastery', 'posted'),
            'Bill/voided.json': billJSON('INV-002', 'roastery', 'posted', {
              voidDate: '2027-02-02',
            }),
            'Bill/other-vendor.json': billJSON('INV-003', 'mill', 'posted'),
            'Bill/dup.json': billJSON('INV-001', 'roastery', 'draft'),
            'Bill/dup-void.json': billJSON('INV-002', 'roastery', 'draft'),
            'Bill/dup-vendor.json': billJSON('INV-003', 'roastery', 'draft'),
            'Bill/unique.json': billJSON('INV-009', 'roastery', 'draft'),
            'Bill/draft-twin.json': billJSON('INV-010', 'roastery', 'draft'),
            'Bill/draft-twin-2.json': billJSON('INV-010', 'roastery', 'draft'),
          },
        });
        await getService('realm').login(realmURL);
      });

      const context = () => {
        let store = getService('store');
        let currentRealm = () => realmURL;
        return {
          store: store.cardFacingStore(currentRealm),
          getCards: (
            parent: object,
            getQuery: () => any,
            getRealms?: () => string[] | undefined,
            opts?: { isLive?: true },
          ) =>
            store.getSearchResource(parent, getQuery, getRealms, {
              ...opts,
              cardInitiated: true,
              getDefaultRealm: currentRealm,
            }),
        } as any;
      };

      async function show(name: string) {
        const model = (await getService('store').get(
          `${realmURL}Bill/${name}`,
        )) as CardDef;
        const ctx = context();
        const Isolated = Bill.isolated as any;
        await renderComponent(
          <template><Isolated @model={{model}} @context={{ctx}} /></template>,
        );
        // The search answers after the first render; give it time before asserting an absence.
        await waitUntil(
          () => document.querySelector('[data-test-bill], section, article'),
          {
            timeout: 20000,
          },
        );
        await new Promise((r) => setTimeout(r, 1500));
        return document.body.textContent ?? '';
      }

      test('a bill whose number a posted bill of the same vendor already has shows a warning', async function (assert) {
        let text = await show('dup');
        assert.true(text.includes('Duplicate bill number'), 'the banner shows');
        assert.true(text.includes('INV-001'), 'it names the bill no.');
      });

      test('a voided bill, a bill of another vendor and a draft with the same number do not warn', async function (assert) {
        assert.false(
          (await show('dup-void')).includes('Duplicate bill number'),
          'void',
        );
        assert.false(
          (await show('dup-vendor')).includes('Duplicate bill number'),
          'other vendor',
        );
        assert.false(
          (await show('draft-twin')).includes('Duplicate bill number'),
          'draft twin',
        );
      });

      test('a bill with a number nobody else has shows no warning, and a posted bill does not warn about itself', async function (assert) {
        assert.false((await show('unique')).includes('Duplicate bill number'));
        assert.false((await show('posted')).includes('Duplicate bill number'));
      });
    },
  );
}
