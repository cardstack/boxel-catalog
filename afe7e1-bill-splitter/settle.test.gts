import { module, test } from 'qunit';

import { setupBaseRealm } from '@cardstack/host/tests/helpers/base-realm';
import { renderCard } from '@cardstack/host/tests/helpers/render-component';
import { setupRenderingTest } from '@cardstack/host/tests/helpers/setup';

import { BillSplitter, Expense } from './bill-splitter';
import { computeBalances, digitsFor, formatCents, settleUp } from './settle';

import { getLoader } from '../tests/helpers/field-test-helpers';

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

    test('amounts are split in the currency\'s own smallest unit', function (assert) {
      assert.deepEqual(
        ['USD', 'JPY', 'KWD', 'nope!', null].map(digitsFor),
        [2, 0, 3, 2, 2],
      );
      let yen = computeBalances(
        ['A', 'B', 'C'],
        [{ amount: 100, paidBy: 'A', splitAmong: [] }],
        digitsFor('JPY'),
      );
      assert.deepEqual(
        yen.map((b) => b.share),
        [34, 33, 33],
      );
      assert.deepEqual(
        settleUp(yen).map((t) => t.amount),
        [33, 33],
      );
      let fils = computeBalances(
        ['A', 'B'],
        [{ amount: 0.001, paidBy: 'A', splitAmong: ['B'] }],
        digitsFor('KWD'),
      );
      assert.deepEqual(settleUp(fils), [{ from: 'B', to: 'A', amount: 1 }]);
    });

    test('a negative amount is a refund', function (assert) {
      let balances = computeBalances(
        ['A', 'B'],
        [
          { amount: 100, paidBy: 'A', splitAmong: [] },
          { amount: -40, paidBy: 'A', splitAmong: [] },
        ],
      );
      assert.deepEqual(settleUp(balances), [
        { from: 'B', to: 'A', amount: 3000 },
      ]);
    });
  });

  module('Rendering | bill-splitter', function (hooks) {
    setupRenderingTest(hooks);
    setupBaseRealm(hooks);

    function splitter(currency: string, expenses: Expense[]) {
      return new BillSplitter({
        name: 'Trip',
        currency,
        people: ['A', 'B', 'C'],
        expenses,
      });
    }

    test('shows the total, the payments and each balance', async function (assert) {
      let card = splitter('USD', [
        new Expense({ description: 'Dinner', amount: 90, paidBy: 'A' }),
      ]);
      await renderCard(getLoader(), card, 'isolated');
      assert.dom('[data-test-overview]').includesText('3 people · 1 expense');
      assert.dom('[data-test-overview]').includesText('90');
      assert.dom('[data-test-settle]').includesText('B pays A');
      assert.dom('[data-test-settle]').includesText('C pays A');
      assert.dom('[data-test-balances]').includesText('gets back');
      assert.dom('[data-test-balances]').includesText('60');
      assert.dom('[data-test-balances]').includesText('owes');
      assert.dom('[data-test-expenses]').includesText('Paid by A');
      assert.dom('[data-test-left-out]').doesNotExist();
    });

    test('expense rows use the group\'s currency and its decimals', async function (assert) {
      let card = splitter('JPY', [
        new Expense({ description: 'Ramen', amount: 100, paidBy: 'A' }),
      ]);
      await renderCard(getLoader(), card, 'isolated');
      assert.dom('[data-test-expenses]').includesText('100');
      assert.dom('[data-test-expenses]').doesNotIncludeText('100.00');
      assert.dom('[data-test-settle]').includesText('33');
    });

    test('says all square when nobody owes anything', async function (assert) {
      let card = splitter('USD', [
        new Expense({ amount: 30, paidBy: 'A', splitAmong: ['A'] }),
      ]);
      await renderCard(getLoader(), card, 'isolated');
      assert.dom('[data-test-settle]').includesText('All square');
    });

    test('an empty group has nothing to settle', async function (assert) {
      await renderCard(getLoader(), splitter('USD', []), 'isolated');
      assert.dom('[data-test-settle]').includesText('Nothing to settle yet');
      assert.dom('[data-test-expenses]').doesNotExist();
    });

    test('an expense with no payer is flagged, not called all square', async function (assert) {
      let card = splitter('USD', [new Expense({ amount: 100 })]);
      await renderCard(getLoader(), card, 'isolated');
      assert
        .dom('[data-test-left-out]')
        .hasText('1 expense has no payer and is left out.');
      assert.dom('[data-test-settle]').doesNotIncludeText('All square');
      assert.dom('[data-test-expenses]').includesText('No payer, left out');
    });
  });
}
