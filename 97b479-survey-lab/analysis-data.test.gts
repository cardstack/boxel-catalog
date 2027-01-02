import { module, test } from 'qunit';

import {
  rowsOf,
  duelsRounds,
  duelsEmptyNote,
  duelsPrompt,
  duelsPartialNote,
  poolDuels,
  duelsCount,
  DuelsPicks,
  duelsMissing,
  AnalystTurns,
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

// a store whose loads each settle on their own, in any order
function controlledStore() {
  const loads: {
    id: string;
    resolve: (card: unknown) => void;
    reject: (e: unknown) => void;
  }[] = [];
  return {
    loads,
    get: (id: string) =>
      new Promise((resolve, reject) => loads.push({ id, resolve, reject })),
  };
}

// what the view shows: the ranking tile's note and the analyst's line
function shown(rows: ReturnType<typeof rowsOf>, picks: DuelsPicks) {
  const pooled = poolDuels(picks.duels, []);
  return {
    ranking: pooled?.ranking.map((x) => x.name) ?? [],
    note: pooled ? '' : duelsEmptyNote(rows, picks.loading),
    prompt: duelsPrompt(pooled, duelsMissing(rows, picks.missing)),
    partial: duelsPartialNote(duelsMissing(rows, picks.missing)),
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
      assert.deepEqual(duelsRounds(rows), [
        { id: 'https://example.test/lab/DuelsResponse/r1', interview: IV },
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
      assert.deepEqual(duelsRounds(rows), [], 'no picks were saved');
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
      picks.load(duelsRounds(rows), store.get);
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
      const done = picks.load(duelsRounds(rows), store.get);
      picks.load(duelsRounds(rows), store.get); // a re-render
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
      assert.ok(shown(rows, picks).prompt.includes('1 person, 3 picks'));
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
        partial: '',
      };

      // before the tester's picks arrive
      let store = deferredStore();
      let picks = new DuelsPicks();
      const stale = picks.load(duelsRounds(all), store.get);
      assert.true(picks.loading);
      picks.load(duelsRounds(real), store.get);
      assert.deepEqual(shown(real, picks), expected, 'cleared at once');
      store.resolveAll(PICKS);
      await stale;
      assert.deepEqual(shown(real, picks), expected, 'the late picks stay out');
      assert.false(picks.loading);

      // after they arrived
      store = deferredStore();
      picks = new DuelsPicks();
      const loaded = picks.load(duelsRounds(all), store.get);
      store.resolveAll(PICKS);
      await loaded;
      assert.strictEqual(shown(all, picks).ranking.length, 3, 'tester shown');
      picks.load(duelsRounds(real), store.get);
      assert.deepEqual(shown(real, picks), expected, 'tester dropped');
    });
    test('an older load of the same rounds can’t erase a newer ranking', async function (assert) {
      const all = rowsOf(
        [
          interview(
            { kind: 'duels', status: 'done', responseId: '../R/t1' },
            'https://example.test/lab/Interview/t',
            'Tester',
          ),
        ],
        protocol,
      );
      const real = all.filter((r) => !r.test);
      const store = controlledStore();
      const picks = new DuelsPicks();

      // load with test runs, switch them off, then on again: same rounds twice
      const first = picks.load(duelsRounds(all), store.get);
      picks.load(duelsRounds(real), store.get);
      const second = picks.load(duelsRounds(all), store.get);
      assert.strictEqual(store.loads.length, 2, 'two loads in flight');

      // the newer load succeeds, then the older one fails
      store.loads[1].resolve(PICKS);
      await second;
      assert.deepEqual(shown(all, picks).ranking, [
        'Screen 2',
        'Screen 1',
        'Screen 3',
      ]);
      store.loads[0].reject(new Error('gone'));
      await first;
      assert.deepEqual(
        shown(all, picks).ranking,
        ['Screen 2', 'Screen 1', 'Screen 3'],
        'the ranking stays',
      );
      assert.ok(shown(all, picks).prompt.includes('3 picks'), 'analyst too');
      assert.false(picks.loading);
    });

    test('a stale load settling can’t end the newer load’s loading state', async function (assert) {
      const all = rowsOf(
        [
          interview(
            { kind: 'duels', status: 'done', responseId: '../R/t1' },
            'https://example.test/lab/Interview/t',
            'Tester',
          ),
        ],
        protocol,
      );
      const store = controlledStore();
      const picks = new DuelsPicks();
      const first = picks.load(duelsRounds(all), store.get);
      picks.load([], store.get); // cleared
      picks.load(duelsRounds(all), store.get);
      store.loads[0].resolve(PICKS);
      await first;
      assert.true(picks.loading, 'still waiting on the newer load');
      assert.deepEqual(picks.duels, [], 'the stale picks stay out');
    });

    test('two rounds in one interview count as one person', async function (assert) {
      const iv = interview({ kind: 'duels', status: 'done' });
      iv.turns = JSON.stringify(
        ['r1', 'r2'].map((r) => ({
          who: 'tool',
          text: '',
          at: '2026-11-10T05:01:00.000Z',
          tool: { kind: 'duels', status: 'done', responseId: `../R/${r}` },
        })),
      );
      const rows = rowsOf([iv], protocol);
      assert.deepEqual(
        duelsRounds(rows).map((r) => r.interview),
        [IV, IV],
      );
      const store = deferredStore();
      const picks = new DuelsPicks();
      const done = picks.load(duelsRounds(rows), store.get);
      store.resolveAll(PICKS);
      await done;
      const pooled = poolDuels(picks.duels, []);
      assert.strictEqual(pooled?.people, 1);
      assert.strictEqual(pooled?.rounds, 2);
      assert.strictEqual(duelsCount(pooled!), '1 person, 2 rounds');
      assert.ok(
        duelsPrompt(pooled).startsWith(
          'This or that: 1 person, 2 rounds, 6 picks.',
        ),
      );

      // and two people with a round each are two people
      const two = poolDuels(
        [
          { ...JSON.parse(PICKS.data), interview: 'a' },
          { ...JSON.parse(PICKS.data), interview: 'b' },
        ],
        [],
      );
      assert.strictEqual(duelsCount(two!), '2 people');
    });
    test('a finished round whose picks were never saved is left out, and said so', async function (assert) {
      const iv = interview({ kind: 'duels', status: 'done' });
      const saved = {
        who: 'tool',
        text: '',
        at: '2026-11-10T05:01:00.000Z',
        tool: { kind: 'duels', status: 'done', responseId: '../R/r1' },
      };
      iv.turns = JSON.stringify([saved]);
      let rows = rowsOf([iv], protocol);
      const store = deferredStore();
      const picks = new DuelsPicks();
      const done = picks.load(duelsRounds(rows), store.get);
      store.resolveAll(PICKS);
      await done;
      assert.strictEqual(shown(rows, picks).partial, '', 'all rounds in');

      // a second round finishes, but saving its picks failed: no response ID
      iv.turns = JSON.stringify([
        saved,
        { ...saved, tool: { kind: 'duels', status: 'done' } },
      ]);
      rows = rowsOf([iv], protocol);
      picks.load(duelsRounds(rows), store.get);
      assert.strictEqual(store.calls.length, 1, 'nothing new to read');
      assert.false(picks.failed, 'no read failed, so no retry');
      assert.strictEqual(
        shown(rows, picks).partial,
        duelsPartialNote(1),
        'the tile says one round is left out',
      );
      assert.ok(
        shown(rows, picks).prompt.includes('1 finished round'),
        'and so does the analyst’s prompt',
      );
    });

    test('Start over drops the reply to a question asked before it', async function (assert) {
      const turns = new AnalystTurns();
      let reply!: (v: string) => void;
      const chat: string[] = [];
      // the analysis view: ask, wait for the reply, show it if still live
      const asking = (async () => {
        const current = turns.start();
        const answer = await new Promise<string>((r) => (reply = r));
        if (current()) chat.push(answer);
      })();
      turns.end(); // Start over, before the reply arrives
      reply('Screen 2 wins');
      await asking;
      assert.deepEqual(chat, [], 'the cleared chat stays empty');

      const current = turns.start();
      assert.true(current(), 'a question asked after Start over is live');
    });

    test('a round that fails to load is named, and loading the same rounds again reads it', async function (assert) {
      const iv = interview({ kind: 'duels', status: 'done' });
      iv.turns = JSON.stringify(
        ['r1', 'r2'].map((r) => ({
          who: 'tool',
          text: '',
          at: '2026-11-10T05:01:00.000Z',
          tool: { kind: 'duels', status: 'done', responseId: `../R/${r}` },
        })),
      );
      const rows = rowsOf([iv], protocol);
      const store = controlledStore();
      const picks = new DuelsPicks();

      // one round loads, the other fails
      const first = picks.load(duelsRounds(rows), store.get);
      store.loads[0].resolve(PICKS);
      store.loads[1].reject(new Error('offline'));
      await first;
      let view = shown(rows, picks);
      assert.strictEqual(poolDuels(picks.duels, [])?.rounds, 1);
      assert.strictEqual(
        view.partial,
        '1 finished round couldn’t be loaded, so it isn’t in this ranking.',
        'the tile says the ranking is partial',
      );
      assert.ok(
        view.prompt.includes('PARTIAL: 1 finished round couldn’t be loaded'),
        'so does the analyst’s data',
      );
      assert.true(picks.failed, 'a retry is offered');

      // the same IDs again (a re-render) read both rounds again
      const second = picks.load(duelsRounds(rows), store.get);
      assert.strictEqual(store.loads.length, 4, 'both rounds read again');
      picks.load(duelsRounds(rows), store.get);
      assert.strictEqual(store.loads.length, 4, 'once, while it loads');
      assert.strictEqual(
        poolDuels(picks.duels, [])?.rounds,
        1,
        'the partial ranking stays on show meanwhile',
      );
      store.loads[2].resolve(PICKS);
      store.loads[3].resolve(PICKS);
      await second;
      view = shown(rows, picks);
      assert.strictEqual(poolDuels(picks.duels, [])?.rounds, 2, 'both count');
      assert.strictEqual(view.partial, '', 'the warning clears');
      assert.false(view.prompt.includes('PARTIAL'), 'for the analyst too');
      assert.ok(view.prompt.startsWith('This or that: 1 person, 2 rounds'));
      assert.false(picks.failed);

      // and with nothing failed, the same IDs don't read again
      picks.load(duelsRounds(rows), store.get);
      assert.strictEqual(store.loads.length, 4);
    });

    test('Try again reads a failed round without new IDs', async function (assert) {
      const rows = rowsOf(
        [
          interview({
            kind: 'duels',
            status: 'done',
            responseId: '../R/r1',
          }),
        ],
        protocol,
      );
      const store = controlledStore();
      const picks = new DuelsPicks();
      const first = picks.load(duelsRounds(rows), store.get);
      store.loads[0].reject(new Error('offline'));
      await first;
      assert.strictEqual(
        shown(rows, picks).note,
        '1 This-or-that round finished, but the picks couldn’t be loaded.',
      );
      assert.true(picks.failed);
      const again = picks.retry();
      assert.strictEqual(store.loads.length, 2);
      assert.false(picks.failed, 'no second Try again while it loads');
      assert.strictEqual(
        shown(rows, picks).note,
        'Loading the This-or-that picks…',
      );
      store.loads[1].resolve(PICKS);
      await again;
      assert.strictEqual(shown(rows, picks).ranking.length, 3);
      assert.strictEqual(picks.missing, 0);
    });
  });
}
