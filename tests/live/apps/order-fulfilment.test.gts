import { click, fillIn, triggerKeyEvent, waitUntil } from '@ember/test-helpers';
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

import {
  billableWeightFor,
  type Carrier,
} from '../../../cards/fulfilment/carrier';
import type { FulfilmentOrder } from '../../../cards/fulfilment/fulfilment-order';
import type { Shipment } from '../../../cards/fulfilment/shipment';

// @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
const catalogRealmURL: string = new URL('../../../', import.meta.url).href;
const realmURL = 'http://test-realm/order-fulfilment/';
const appModule = `${catalogRealmURL}cards/order-fulfilment/order-fulfilment-app`;
const orderModule = `${catalogRealmURL}cards/fulfilment/fulfilment-order`;

function app() {
  return {
    data: {
      type: 'card',
      attributes: { operationName: 'Example Goods' },
      meta: { adoptsFrom: { module: appModule, name: 'OrderFulfilmentApp' } },
    },
  };
}

function order(orderNumber: string, customerName: string, status: string) {
  return {
    data: {
      type: 'card',
      attributes: { orderNumber, customerName, status, priority: 'normal' },
      meta: { adoptsFrom: { module: orderModule, name: 'FulfilmentOrder' } },
    },
  };
}

const gbp = (amount: number) => ({ amount, currency: { code: 'GBP' } });

function carrier() {
  return {
    data: {
      type: 'card',
      attributes: {
        code: 'TST',
        carrierName: 'Test Carrier',
        isActive: true,
        dimDivisor: 5000,
        services: [
          { code: 'SLOW', serviceName: 'Slow', baseRate: gbp(4), perKgRate: 1 },
          {
            code: 'FAST',
            serviceName: 'Fast',
            baseRate: gbp(10),
            perKgRate: 2,
          },
          { serviceName: 'Uncoded', baseRate: gbp(20), perKgRate: 1 },
        ],
      },
      meta: {
        adoptsFrom: {
          module: `${catalogRealmURL}cards/fulfilment/carrier`,
          name: 'Carrier',
        },
      },
    },
  };
}

// 40 x 30 x 25 cm over a divisor of 5000 bills as 6 kg, not the 2 kg it weighs.
function shipment(
  shipmentNumber: string,
  orderPath: string,
  attributes: Record<string, unknown> = {},
) {
  return {
    data: {
      type: 'card',
      attributes: {
        shipmentNumber,
        status: 'label_created',
        parcel: { length: 40, width: 30, height: 25, weight: 2 },
        customerPaid: gbp(30),
        ...attributes,
      },
      relationships: { order: { links: { self: `../${orderPath}` } } },
      meta: {
        adoptsFrom: {
          module: `${catalogRealmURL}cards/fulfilment/shipment`,
          name: 'Shipment',
        },
      },
    },
  };
}

const APP = '[data-test-app="order-fulfilment"]';

function appText(): string {
  return document.querySelector(APP)?.textContent ?? '';
}

// The live card, as the desk sees it.
function card<T>(path: string): T {
  return getService('store').peek(`${realmURL}${path}`) as unknown as T;
}

function errorText(): string {
  return document.querySelector('[data-test-ship-error]')?.textContent ?? '';
}

async function shown(selector: string) {
  await waitUntil(() => Boolean(document.querySelector(selector)), {
    timeout: 30000,
  });
}

async function openTab(key: string) {
  await click(`${APP} [data-test-tab="${key}"]`);
}

export function runTests() {
  module('Unit | Catalog | apps - order fulfilment weight', function () {
    test('billableWeightFor bills the greater of real and volumetric weight', function (assert) {
      let bulky = { length: 40, width: 30, height: 25, weight: 2 };
      assert.strictEqual(billableWeightFor(bulky, 5000), 6, 'volume wins');
      assert.strictEqual(
        billableWeightFor({ ...bulky, weight: 9 }, 5000),
        9,
        'weight wins',
      );
      assert.strictEqual(
        billableWeightFor({ ...bulky, dimDivisor: 6000 }, undefined),
        5,
        "the parcel's divisor stands in for a carrier without one",
      );
      assert.strictEqual(
        billableWeightFor({ ...bulky, dimDivisor: 6000 }, 5000),
        6,
        "the carrier's divisor comes first",
      );
      assert.strictEqual(
        billableWeightFor(bulky, undefined),
        2,
        'no divisor bills the real weight',
      );
      assert.strictEqual(billableWeightFor(undefined, 5000), 0);
    });
  });

  module('Acceptance | Catalog | apps - order fulfilment', function (hooks) {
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
          [{ id: `${realmURL}OrderFulfilmentApp/main`, format: 'isolated' }],
        ],
      });
      await waitUntil(() => Boolean(document.querySelector(APP)), {
        timeout: 30000,
      });
    }

    test('it puts the sample orders on the fulfilment board', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'OrderFulfilmentApp/main.json': app(),
          'FulfilmentOrder/one.json': order(
            'ORD-TEST-0001',
            'Example Customer',
            'pending',
          ),
          'FulfilmentOrder/two.json': order(
            'ORD-TEST-0002',
            'Sample Buyer',
            'packing',
          ),
        },
      });
      await open();
      await waitUntil(() => appText().includes('ORD-TEST-0001'), {
        timeout: 30000,
      });

      assert.ok(
        appText().includes('ORD-TEST-0002'),
        'both open orders are on the board',
      );
      assert.ok(
        appText().includes('Example Goods'),
        'the masthead names the operation',
      );
    });

    test('it renders an empty realm with an empty board', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'OrderFulfilmentApp/main.json': app(),
        },
      });
      await open();
      await waitUntil(() => appText().includes('No orders in the pipeline'), {
        timeout: 30000,
      });

      assert.ok(
        appText().includes('Example Goods'),
        'the app renders with no fulfilment data',
      );
    });

    module('shipping', function (hooks) {
      hooks.beforeEach(async function () {
        await setupAcceptanceTestRealm({
          realmURL,
          mockMatrixUtils,
          contents: {
            ...SYSTEM_CARD_FIXTURE_CONTENTS,
            'OrderFulfilmentApp/main.json': app(),
            'Carrier/test.json': carrier(),
            'FulfilmentOrder/a.json': order('ORD-A', 'Buyer A', 'packing'),
            'FulfilmentOrder/b.json': order('ORD-B', 'Buyer B', 'packing'),
            'FulfilmentOrder/c.json': order('ORD-C', 'Buyer C', 'cancelled'),
            'Shipment/a.json': shipment('SHP-A', 'FulfilmentOrder/a'),
            'Shipment/b.json': shipment('SHP-B', 'FulfilmentOrder/b'),
            'Shipment/c.json': shipment('SHP-C', 'FulfilmentOrder/c', {
              status: 'in_transit',
              shippedAt: '2026-08-01T10:00:00.000Z',
            }),
          },
        });
        await open();
      });

      const INPUT = '[data-test-tracking-input]';
      const FAST = '[data-test-dispatch="Fast"]';

      async function openShipDesk() {
        await openTab('ship');
        await shown('[data-test-pick-shipment="SHP-B"]');
        await shown(FAST);
      }

      test('a tracking number stays with the parcel it was typed for', async function (assert) {
        await openShipDesk();
        await click('[data-test-pick-shipment="SHP-A"]');
        await fillIn(INPUT, 'TRACK-A');
        assert.dom(FAST).isEnabled('SHP-A has its number');

        await click('[data-test-pick-shipment="SHP-B"]');
        assert.dom(INPUT).hasValue('', 'SHP-B is not offered the number');
        assert.dom(FAST).isDisabled('SHP-B cannot be dispatched with it');

        await click('[data-test-pick-shipment="SHP-A"]');
        assert.dom(INPUT).hasValue('TRACK-A', 'SHP-A still has it');
      });

      test('dispatching a rate ships the parcel and its order, and marking it delivered completes both', async function (assert) {
        await openShipDesk();
        await click('[data-test-pick-shipment="SHP-A"]');
        await fillIn(INPUT, 'TRACK-A');
        await click(FAST);
        await waitUntil(
          () => card<FulfilmentOrder>('FulfilmentOrder/a').status === 'shipped',
          { timeout: 30000 },
        );

        let parcel = card<Shipment>('Shipment/a');
        assert.strictEqual(parcel.status, 'in_transit');
        assert.strictEqual(parcel.carrier?.id, `${realmURL}Carrier/test`);
        assert.strictEqual(parcel.trackingNumber?.number, 'TRACK-A');
        assert.strictEqual(parcel.serviceLevel, 'Fast');
        assert.strictEqual(
          parcel.shippingCost?.amount,
          22,
          'the cost is the clicked rate at the billable 6 kg',
        );
        assert.strictEqual(
          card<Shipment>('Shipment/b').status,
          'label_created',
          'the other parcel is untouched',
        );

        await openTab('transit');
        await shown('[data-test-mark-delivered="SHP-A"]');
        await click('[data-test-mark-delivered="SHP-A"]');
        await waitUntil(
          () =>
            card<FulfilmentOrder>('FulfilmentOrder/a').status === 'delivered',
          { timeout: 30000 },
        );
        assert.strictEqual(card<Shipment>('Shipment/a').status, 'delivered');
        assert.ok(
          card<FulfilmentOrder>('FulfilmentOrder/a').fulfilledAt,
          'the order carries its fulfilment date',
        );
      });

      test('a dispatch refused after the carrier is saved can be retried', async function (assert) {
        await openShipDesk();
        await click('[data-test-pick-shipment="SHP-A"]');
        await fillIn(INPUT, 'TRACK-A');

        // The carrier drops the service once the choice of carrier is saved
        // and before the dispatch reads its rates.
        let testCarrier = card<Carrier>('Carrier/test');
        let services = [...testCarrier.services];
        let dropped = false;
        (this as any).onSave((url: URL) => {
          if (!dropped && url.href === `${realmURL}Shipment/a`) {
            dropped = true;
            testCarrier.services = services.filter((s) => s.code !== 'FAST');
          }
        });
        await click(FAST);
        await waitUntil(() => errorText(), { timeout: 30000 });
        (this as any).unregisterOnSave();

        assert.true(
          errorText().includes('SHP-A'),
          'the error names the parcel',
        );
        assert.true(
          errorText().includes('no longer offers the service FAST'),
          'the error says why',
        );
        let parcel = card<Shipment>('Shipment/a');
        assert.strictEqual(
          parcel.carrier?.id,
          `${realmURL}Carrier/test`,
          'the carrier choice was saved',
        );
        assert.strictEqual(parcel.status, 'label_created', 'nothing shipped');
        assert.strictEqual(
          card<FulfilmentOrder>('FulfilmentOrder/a').status,
          'packing',
          'the order did not move',
        );
        assert
          .dom('[data-test-pick-shipment="SHP-A"]')
          .hasAttribute('aria-pressed', 'true', 'the parcel is still selected');
        assert.dom(INPUT).hasValue('TRACK-A', 'the number is still there');

        testCarrier.services = services;
        await shown(FAST);
        await click(FAST);
        await waitUntil(
          () => card<FulfilmentOrder>('FulfilmentOrder/a').status === 'shipped',
          { timeout: 30000 },
        );
        assert.dom('[data-test-ship-error]').doesNotExist();
        assert.strictEqual(card<Shipment>('Shipment/a').serviceLevel, 'Fast');
        assert.strictEqual(
          card<Shipment>('Shipment/a').trackingNumber?.number,
          'TRACK-A',
        );
      });

      test('a service without a code cannot be dispatched', async function (assert) {
        await openShipDesk();
        await fillIn(INPUT, 'TRACK-A');
        assert.dom(FAST).isEnabled();
        assert.dom('[data-test-dispatch="Uncoded"]').isDisabled();
      });

      test('a parcel landing for a cancelled order leaves the order cancelled', async function (assert) {
        await openTab('transit');
        await shown('[data-test-mark-delivered="SHP-C"]');
        await click('[data-test-mark-delivered="SHP-C"]');
        await waitUntil(
          () => card<Shipment>('Shipment/c').status === 'delivered',
          { timeout: 30000 },
        );
        await waitUntil(
          () => !document.querySelector('[data-test-mark-delivered="SHP-C"]'),
        );
        let cancelled = card<FulfilmentOrder>('FulfilmentOrder/c');
        assert.strictEqual(cancelled.status, 'cancelled');
        assert.notOk(cancelled.fulfilledAt, 'no fulfilment date is stamped');
      });

      test('an order without a dispatched parcel cannot be moved to Shipped', async function (assert) {
        let inColumn = (key: string) =>
          document.querySelector(
            `${APP} [data-kanban-column="${key}"] [data-card-index="0"]`,
          );
        await waitUntil(() => inColumn('packing'), { timeout: 30000 });
        // The board's keyboard drag: grab, one column right, drop.
        await triggerKeyEvent(inColumn('packing')!, 'keydown', ' ');
        await triggerKeyEvent(inColumn('packing')!, 'keydown', 'ArrowRight');
        await triggerKeyEvent(inColumn('packing')!, 'keydown', ' ');
        await shown('[data-test-board-notice]');

        assert
          .dom('[data-test-board-notice]')
          .includesText('has no dispatched parcel yet');
        assert.ok(inColumn('packing'), 'the order is back in Packing');
        assert.notOk(inColumn('shipped'), 'nothing is in Shipped');
        assert.deepEqual(
          ['a', 'b'].map(
            (id) => card<FulfilmentOrder>(`FulfilmentOrder/${id}`).status,
          ),
          ['packing', 'packing'],
        );
      });
    });
  });
}
