import { click, waitUntil } from '@ember/test-helpers';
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

import type { Rfq } from '../../../cards/procurement/rfq';

// @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
const catalogRealmURL: string = new URL('../../../', import.meta.url).href;
const realmURL = 'http://test-realm/rfq-to-payment/';
const appModule = `${catalogRealmURL}cards/rfq-to-payment/rfq-to-payment-app`;
const procurement = `${catalogRealmURL}cards/procurement/`;
const budgetModule = `${procurement}procurement-budget`;

function app() {
  return {
    data: {
      type: 'card',
      attributes: { cardInfo: { name: 'RFQ to Payment' } },
      meta: { adoptsFrom: { module: appModule, name: 'RfqToPaymentApp' } },
    },
  };
}

function record(
  module: string,
  name: string,
  attributes: Record<string, unknown>,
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
      meta: { adoptsFrom: { module: `${procurement}${module}`, name } },
    },
  };
}

function vendorAndProfile(id: string, name: string, insuranceExpiry: string) {
  return {
    [`Vendor/${id}.json`]: record('vendor', 'Vendor', { name }),
    [`VendorProfile/${id}.json`]: record(
      'vendor-profile',
      'VendorProfile',
      { companyName: name, status: 'onboarded', insuranceExpiry },
      { linkedVendor: `Vendor/${id}` },
    ),
  };
}

function quote(
  amount: number,
  links: { vendor?: string; vendorProfile: string },
  validUntil = '2099-01-01',
) {
  return record(
    'vendor-quote',
    'VendorQuote',
    {
      validUntil,
      lineItems: [
        {
          description: 'Laptop',
          quantity: 1,
          unitPrice: { amount, currency: { code: 'USD' } },
        },
      ],
    },
    { rfq: 'Rfq/laptops', ...links },
  );
}

function budget(
  department: string,
  used: { committed?: number; actual?: number } = {},
) {
  return {
    data: {
      type: 'card',
      attributes: {
        department,
        period: 'FY2026',
        budgetAmount: 50000,
        ...used,
      },
      meta: {
        adoptsFrom: { module: budgetModule, name: 'ProcurementBudget' },
      },
    },
  };
}

const APP = '[data-test-app="rfq-to-payment"]';

function appText(): string {
  return document.querySelector(APP)?.textContent ?? '';
}

export function runTests() {
  module('Acceptance | Catalog | apps - rfq to payment', function (hooks) {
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
          [{ id: `${realmURL}RfqToPaymentApp/main`, format: 'isolated' }],
        ],
      });
      await waitUntil(() => Boolean(document.querySelector(APP)), {
        timeout: 30000,
      });
    }

    test('it opens on the dashboard with the sample budget', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'RfqToPaymentApp/main.json': app(),
          'ProcurementBudget/design.json': budget('Design'),
        },
      });
      await open();
      await waitUntil(
        () =>
          document
            .querySelector('[data-test-budgets]')
            ?.textContent?.includes('Design'),
        { timeout: 30000 },
      );

      assert.ok(
        appText().includes('Budgets: committed vs actual'),
        'the dashboard is the opening view',
      );
      assert.notOk(
        appText().includes('No budgets here'),
        'the budget list is not empty',
      );
      assert.notOk(
        appText().includes('Loading budgets'),
        'the budget query has settled',
      );
    });

    test('it renders an empty realm with an empty budget list', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'RfqToPaymentApp/main.json': app(),
        },
      });
      await open();
      // The loading state reads "Loading budgets…", so this waits for the
      // query to settle, not just for the list to be empty.
      await waitUntil(() => appText().includes('No budgets here'), {
        timeout: 30000,
      });

      assert.strictEqual(
        document.querySelector('[data-test-heading]')?.textContent?.trim(),
        'Dashboard',
        'the console header renders',
      );
    });

    async function openBudget(used: { committed: number; actual: number }) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'RfqToPaymentApp/main.json': app(),
          'ProcurementBudget/design.json': budget('Design', used),
        },
      });
      await open();
      await waitUntil(
        () => Boolean(document.querySelector('[data-test-remaining]')),
        { timeout: 30000 },
      );
    }

    test('a budget row takes both committed and actual off what remains', async function (assert) {
      await openBudget({ committed: 10000, actual: 5000 });

      assert.dom('[data-test-remaining]').hasText('$35,000');
      assert
        .dom('[data-test-budget-bar]')
        .hasAria('label', '10% actual, 20% committed');
      assert
        .dom('[data-test-committed-segment]')
        .hasAttribute('style', /inline-size: 20%/);
    });

    test('an overspent budget clamps the bar but not its label', async function (assert) {
      await openBudget({ committed: 30000, actual: 30000 });

      assert.dom('[data-test-remaining]').hasText('-$10,000');
      assert
        .dom('[data-test-budget-bar]')
        .hasAria('label', '60% actual, 60% committed');
      assert
        .dom('[data-test-committed-segment]')
        .hasAttribute('style', /inline-size: 40%/);
    });

    test('Award sends the lowest quote the award gates admit', async function (assert) {
      let good = { vendor: 'Vendor/good', vendorProfile: 'VendorProfile/good' };
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          ...vendorAndProfile('good', 'Good Vendor', '2099-01-01'),
          ...vendorAndProfile('lapsed', 'Lapsed Vendor', '2020-01-01'),
          ...vendorAndProfile('other', 'Other Vendor', '2099-01-01'),
          'VendorQuote/lapsed.json': quote(1000, {
            vendor: 'Vendor/lapsed',
            vendorProfile: 'VendorProfile/lapsed',
          }),
          'VendorQuote/wrong-profile.json': quote(1100, {
            vendor: 'Vendor/other',
            vendorProfile: 'VendorProfile/good',
          }),
          'VendorQuote/no-vendor.json': quote(1200, {
            vendorProfile: 'VendorProfile/good',
          }),
          'VendorQuote/stale.json': quote(1300, good, '2020-01-01'),
          'VendorQuote/good.json': quote(1400, good),
          'VendorQuote/dearer.json': quote(1500, good),
          'Rfq/laptops.json': record(
            'rfq',
            'Rfq',
            { status: 'comparing', cardInfo: { name: 'Laptops' } },
            {
              'quotes.0': 'VendorQuote/lapsed',
              'quotes.1': 'VendorQuote/wrong-profile',
              'quotes.2': 'VendorQuote/no-vendor',
              'quotes.3': 'VendorQuote/stale',
              'quotes.4': 'VendorQuote/dearer',
              'quotes.5': 'VendorQuote/good',
            },
          ),
        },
      });
      await visitOperatorMode({
        stacks: [[{ id: `${realmURL}Rfq/laptops`, format: 'isolated' }]],
      });
      await waitUntil(
        () =>
          document
            .querySelector('[data-test-award]')
            ?.textContent?.includes('Good Vendor'),
        { timeout: 30000, timeoutMessage: 'Award names the compliant vendor' },
      );
      await click('[data-test-award]');

      let rfq = (await getService('store').get(
        `${realmURL}Rfq/laptops`,
      )) as unknown as Rfq;
      await waitUntil(() => rfq.status === 'awarded', {
        timeout: 30000,
        timeoutMessage: 'the RFQ is awarded',
      });
      assert.strictEqual(
        rfq.awardedQuote?.id,
        `${realmURL}VendorQuote/good`,
        'the lowest awardable quote wins, not the lowest',
      );
    });
  });
}
