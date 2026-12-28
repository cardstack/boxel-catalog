import { module, test } from 'qunit';

import { computeBalances, formatCents, settleUp } from './settle';

export function runTests() {
  module('Unit | bill-splitter settle', function () {
    test('splits expenses and settles the group', function (assert) {
      let balances = computeBalances(
        ['Ana', 'Ben', 'Caro'],
        [
          { amount: 90, paidBy: 'Ana', splitAmong: [] },
          { amount: 30, paidBy: 'Ben', splitAmong: ['Ben', 'Caro'] },
        ],
      );
      assert.deepEqual(
        balances.map((b) => [b.name, b.net]),
        [
          ['Ana', 6000],
          ['Ben', -1500],
          ['Caro', -4500],
        ],
      );
      assert.deepEqual(settleUp(balances), [
        { from: 'Caro', to: 'Ana', amount: 4500 },
        { from: 'Ben', to: 'Ana', amount: 1500 },
      ]);
    });

    test('shares add back up to the cent', function (assert) {
      let balances = computeBalances(
        ['A', 'B', 'C'],
        [{ amount: 100, paidBy: 'A', splitAmong: [] }],
      );
      assert.deepEqual(
        balances.map((b) => b.share),
        [3334, 3333, 3333],
      );
    });

    test('an unlisted payer joins the group and empty rows are ignored', function (assert) {
      let balances = computeBalances(
        ['A'],
        [
          { amount: 10, paidBy: ' Zed ', splitAmong: [] },
          { amount: 0, paidBy: 'A', splitAmong: [] },
          { amount: 5, paidBy: '', splitAmong: [] },
        ],
      );
      assert.deepEqual(
        balances.map((b) => [b.name, b.net]),
        [
          ['A', -500],
          ['Zed', 500],
        ],
      );
      assert.deepEqual(settleUp(computeBalances([], [])), []);
    });

    test('an unknown currency code falls back to plain text', function (assert) {
      assert.strictEqual(formatCents(1234, 'nope!'), '12.34 nope!');
    });
  });
}
