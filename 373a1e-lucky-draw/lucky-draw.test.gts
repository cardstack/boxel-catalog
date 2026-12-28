import { module, test } from 'qunit';

import {
  commit,
  pickWinner,
  revealedWinners,
  type DrawState as Draw,
} from './lucky-draw';

const rejected = () => Promise.reject(new Error('save rejected'));

// Every key the next spin could land on.
function pool(draw: Draw): string[] {
  let left = new Set<string>();
  for (let i = 0; i < 200; i++) {
    try {
      left.add(pickWinner(draw.keys, draw.winners, draw.voided));
    } catch {
      break;
    }
  }
  return [...left].sort();
}

export function runTests() {
  module('Unit | lucky-draw | rejected saves', function () {
    test('a rejected close leaves the draw open', async function (assert) {
      let draw: Draw = { keys: [], winners: [], voided: [] };

      await assert.rejects(
        commit(
          draw,
          { keys: ['a', 'b'], entriesFound: 3, closedAt: new Date() },
          rejected,
        ),
      );

      assert.deepEqual(draw.keys, []);
      assert.strictEqual(draw.entriesFound, undefined);
      assert.strictEqual(draw.closedAt, undefined, 'the draw is still open');
    });

    test('a rejected spin shows no winner and keeps the pool', async function (assert) {
      let draw: Draw = { keys: ['a', 'b', 'c'], winners: ['a'], voided: [] };

      await assert.rejects(
        commit(
          draw,
          { winners: ['a', 'b'], voided: [], pending: 'b' },
          rejected,
        ),
      );

      assert.deepEqual(draw.winners, ['a']);
      assert.strictEqual(draw.pending, undefined);
      assert.deepEqual(revealedWinners(draw), ['a'], 'nothing new is called');
      assert.deepEqual(pool(draw), ['b', 'c']);
    });

    test('a rejected redraw keeps the original winner and voids nobody', async function (assert) {
      let draw: Draw = { keys: ['a', 'b', 'c'], winners: ['a'], voided: [] };

      await assert.rejects(
        commit(draw, { winners: ['c'], voided: ['a'], pending: 'c' }, rejected),
      );

      assert.deepEqual(draw.winners, ['a']);
      assert.deepEqual(draw.voided, []);
      assert.deepEqual(revealedWinners(draw), ['a']);
      assert.deepEqual(pool(draw), ['b', 'c']);
    });

    test('a saved pick stays out of the called list until it is revealed', async function (assert) {
      let draw: Draw = { keys: ['a', 'b', 'c'], winners: ['a'], voided: [] };

      await commit(
        draw,
        { winners: ['a', 'b'], voided: [], pending: 'b' },
        () => Promise.resolve(),
      );

      assert.deepEqual(draw.winners, ['a', 'b'], 'the pick is saved');
      assert.deepEqual(revealedWinners(draw), ['a'], 'but not shown yet');
      assert.deepEqual(pool(draw), ['c'], 'and cannot be picked again');

      draw.pending = undefined;
      assert.deepEqual(revealedWinners(draw), ['a', 'b']);
    });
  });
}
