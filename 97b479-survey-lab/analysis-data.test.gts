import { module, test } from 'qunit';

import {
  rowsOf,
  duelsResponseIds,
  duelsEmptyNote,
  duelsPrompt,
  poolDuels,
  DuelsPicks,
} from './analysis-data';
import { resolveUrl } from './tool-kit';

const IV = 'https://example.test/lab/Interview/abc';
const protocol = { measures: [] } as any;

function interview(
  tool: Record<string, unknown>,
  id = IV,
  participant = 'Sample participant',
) {
  return {
    id,
    participant,
    status: 'done',
    startedAt: '2026-11-10T05:00:00.000Z',
    turns: JSON.stringify([
      { who: 'tool', text: '', at: '2026-11-10T05:01:00.000Z', tool },
    ]),
  };
}

// a response card with three screens, Screen 2 winning both its picks
const PICKS = {
  data: JSON.stringify({
    items: ['Screen 1', 'Screen 2', 'Screen 3'],
    picks: [
      { a: 'Screen 1', b: 'Screen 2', won: 'b' },
      { a: 'Screen 2', b: 'Screen 3', won: 'a' },
      { a: 'Screen 1', b: 'Screen 3', won: 'a' },
    ],
  }),
};

// a store whose loads finish when the test says so
function deferredStore() {
  const calls: string[] = [];
  const pending: ((card: unknown) => void)[] = [];
  return {
    calls,
    get: (id: string) => {
      calls.push(id);
      return new Promise((resolve) => pending.push(resolve));
    },
    resolveAll: (card: unknown) => pending.splice(0).forEach((r) => r(card)),
  };
}

// what the view shows: the ranking tile's note and the analyst's line
function shown(rows: ReturnType<typeof rowsOf>, picks: DuelsPicks) {
  const pooled = poolDuels(picks.duels, []);
  return {
    ranking: pooled?.ranking.map((x) => x.name) ?? [],
    note: pooled ? '' : duelsEmptyNote(rows, picks.loading),
    prompt: duelsPrompt(pooled),
  };
}

export function runTests() {
  module('Unit | Survey Lab | analysis data', function () {
    test('the gallery asks for the same bundled picture as the chat', function (assert) {
      const image = '../Pictures/sketch.png';
      const [row] = rowsOf(
        [interview({ kind: 'picture', status: 'done', image })],
        protocol,
      );
      // the chat shows resolveUrl(tool.image, interview id)
      assert.strictEqual(row.tools[0].image, resolveUrl(image, IV));
      assert.strictEqual(
        row.tools[0].image,
        'https://example.test/lab/Pictures/sketch.png',
      );
    });

    test('an absolute picture stays as it is', function (assert) {
      const image = 'https://images.example.test/a.png';
      const [row] = rowsOf(
        [interview({ kind: 'picture', status: 'done', image })],
        protocol,
      );
      assert.strictEqual(row.tools[0].image, image);
    });

    test('a bundled This-or-that round loads its picks from the listing', function (assert) {
      const rows = rowsOf(
        [
          interview({
            kind: 'duels',
            status: 'done',
            responseId: '../DuelsResponse/r1',
          }),
        ],
        protocol,
      );
      assert.deepEqual(duelsResponseIds(rows), [
        'https://example.test/lab/DuelsResponse/r1',
      ]);
    });

    test('the ranking tile tells an empty study from picks that could not load', function (assert) {
      assert.strictEqual(
        duelsEmptyNote([], false),
        'No This-or-that rounds yet.',
        'empty study',
      );
      const rows = rowsOf(
        [interview({ kind: 'duels', status: 'done' })],
        protocol,
      );
      assert.deepEqual(duelsResponseIds(rows), [], 'no picks were saved');
      assert.strictEqual(
        duelsEmptyNote(rows, false),
        '1 This-or-that round finished, but the picks couldn’t be loaded.',
        'a finished round without its picks',
      );
      assert.strictEqual(
        duelsEmptyNote(rows, true),
        'Loading the This-or-that picks…',
        'still loading',
      );
    });

    test('a round that finishes while the analysis is open loads its picks once', async function (assert) {
      const store = deferredStore();
      const picks = new DuelsPicks();
      const iv = interview({ kind: 'duels', status: 'open' });
      let rows = rowsOf([iv], protocol);
      picks.load(duelsResponseIds(rows), store.get);
      assert.deepEqual(store.calls, [], 'an open round has nothing to load');

      // the interview finishes the round in place: same interview, same count
      iv.turns = JSON.stringify([
        {
          who: 'tool',
          text: '',
          at: '2026-11-10T05:01:00.000Z',
          tool: { kind: 'duels', status: 'done', responseId: '../R/r1' },
        },
      ]);
      rows = rowsOf([iv], protocol);
      const done = picks.load(duelsResponseIds(rows), store.get);
      picks.load(duelsResponseIds(rows), store.get); // a re-render
      assert.deepEqual(store.calls, ['https://example.test/lab/R/r1']);
      assert.strictEqual(
        shown(rows, picks).note,
        'Loading the This-or-that picks…',
      );

      store.resolveAll(PICKS);
      await done;
      assert.strictEqual(store.calls.length, 1, 'one fetch');
      assert.deepEqual(shown(rows, picks).ranking, [
        'Screen 2',
        'Screen 1',
        'Screen 3',
      ]);
      assert.ok(shown(rows, picks).prompt.includes('1 people, 3 picks'));
    });

    test('switching off test runs drops a tester’s picks, loaded or not', async function (assert) {
      const all = rowsOf(
        [
          interview(
            { kind: 'duels', status: 'done', responseId: '../R/t1' },
            'https://example.test/lab/Interview/t',
            'Tester',
          ),
          interview({ kind: 'picture', status: 'done', image: 'a.png' }),
        ],
        protocol,
      );
      const real = all.filter((r) => !r.test);
      const expected = {
        ranking: [],
        note: 'No This-or-that rounds yet.',
        prompt: '',
      };

      // before the tester's picks arrive
      let store = deferredStore();
      let picks = new DuelsPicks();
      const stale = picks.load(duelsResponseIds(all), store.get);
      assert.true(picks.loading);
      picks.load(duelsResponseIds(real), store.get);
      assert.deepEqual(shown(real, picks), expected, 'cleared at once');
      store.resolveAll(PICKS);
      await stale;
      assert.deepEqual(shown(real, picks), expected, 'the late picks stay out');
      assert.false(picks.loading);

      // after they arrived
      store = deferredStore();
      picks = new DuelsPicks();
      const loaded = picks.load(duelsResponseIds(all), store.get);
      store.resolveAll(PICKS);
      await loaded;
      assert.strictEqual(shown(all, picks).ranking.length, 3, 'tester shown');
      picks.load(duelsResponseIds(real), store.get);
      assert.deepEqual(shown(real, picks), expected, 'tester dropped');
    });
  });
}
