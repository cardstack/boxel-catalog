import { module, test } from 'qunit';

import { cardActions } from '../card-actions';
import { Ledger, newSales } from './ledger';

// a shop on the page, as the Ledger sees it through the card registry
function shopOnPage(id: string, earned: number) {
  const shop = { earned };
  const leave = cardActions.register({
    id,
    title: id,
    kind: 'shop',
    state: () => ({ earned: shop.earned }),
    actions: [],
  });
  return { shop, leave };
}

export function runTests() {
  module('Unit | Card Cascade | Ledger', function () {
    test('a shop seen for the first time only sets its starting point', function (assert) {
      const seen = new Map<string, number>();
      assert.strictEqual(newSales(seen, new Map([['a', 200]])), 0);
      assert.strictEqual(newSales(seen, new Map([['a', 210]])), 10);
      assert.strictEqual(
        newSales(seen, new Map()),
        0,
        'a shop leaving takes nothing back',
      );
    });

    test('a shop opened mid-day counts only the sales made today', function (assert) {
      const ledger = new Ledger({ goal: 100, daySeconds: 180 });
      ledger.cascadeTick(1);
      const { shop, leave } = shopOnPage('test-shop/mid-day', 200);
      try {
        ledger.cascadeTick(1);
        assert.strictEqual(ledger.coinsToday, 0, 'old takings are not today');
        assert.false(ledger.metToday, 'no goal from old takings');
        shop.earned = 215;
        ledger.cascadeTick(1);
        assert.strictEqual(ledger.coinsToday, 15, 'the one sale counts');
      } finally {
        leave();
      }
      ledger.cascadeTick(1);
      assert.strictEqual(
        ledger.coinsToday,
        15,
        'closing the shop keeps the sale',
      );
    });

    test('a day saved before takings were kept carries on instead of restarting', function (assert) {
      // saved mid-day by an older version: elapsed time, no takings
      const ledger = new Ledger({ goal: 100, daySeconds: 180, day: 3 });
      ledger.elapsed = 41;
      ledger.cascadeTick(1);
      assert.strictEqual(ledger.elapsed, 42, 'the clock keeps going');
      assert.strictEqual(ledger.day, 3, 'still the same day');
      assert.strictEqual(ledger.coinsToday, 0, 'takings start from 0');
    });

    test('a brand-new ledger starts its first day', function (assert) {
      const ledger = new Ledger({ goal: 100, daySeconds: 180 });
      ledger.cascadeTick(1);
      assert.strictEqual(ledger.day, 1);
      assert.strictEqual(ledger.elapsed, 1);
      assert.strictEqual(ledger.takings, 0);
    });
  });
}
