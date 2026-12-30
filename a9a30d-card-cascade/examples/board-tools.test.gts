import { module, test } from 'qunit';

import {
  dropRunHistory,
  followLinks,
  isCardDoc,
  relativeLink,
} from '../copy-board';
import { rankByTitle } from '../catalog-picker';
import { agentRun, cantAdd, realmChoices } from '../board-notes';
import { openBoards } from '../board-stage';

export function runTests() {
  module('Unit | Card Cascade | board tools', function () {
    test('Use this board writes links between copied cards relative', function (assert) {
      assert.strictEqual(
        relativeLink('CardCascade/fruit-run', 'WireSkin/country-lane'),
        '../WireSkin/country-lane',
      );
      assert.strictEqual(
        relativeLink('samples/fruit/CardCascade/run', 'samples/fruit/Shop/a'),
        '../Shop/a',
      );
      assert.strictEqual(
        relativeLink('CardCascade/run', 'CardCascade/other'),
        './other',
      );
      assert.strictEqual(relativeLink('index', 'Theme/dark'), './Theme/dark');
      assert.strictEqual(
        relativeLink('a/b/Card/x', 'Shop/y'),
        '../../../Shop/y',
      );
    });

    test('Use this board without results leaves the run history behind', async function (assert) {
      const from = 'https://realm.test/me/w/';
      const card = (module: string, rels: Record<string, string> = {}) =>
        JSON.stringify({
          data: {
            type: 'card',
            meta: { adoptsFrom: { module, name: 'X' } },
            relationships: Object.fromEntries(
              Object.entries(rels).map(([k, v]) => [k, { links: { self: v } }]),
            ),
          },
        });
      const files: Record<string, string> = {
        'Run/two.json': card('../run-record', {
          previous: './one',
          'steps.0.madeFiles.0': '../out/new.png',
        }),
        'Run/one.json': card('../run-record', {
          'steps.0.madeCards.0': '../Post/made',
        }),
        'Post/made.json': card('../post'),
      };
      const reads: string[] = [];
      const read = async (p: string) => {
        reads.push(p);
        if (!(p in files)) throw new Error('404');
        return files[p];
      };
      const board = JSON.parse(
        card('../card-cascade', { lastRun: '../Run/two' }),
      );
      dropRunHistory(board);
      const docs = new Map<string, any>([['CardCascade/b', board]]);
      const binaries = await followLinks(docs, { from, read });
      assert.deepEqual(
        [...docs.keys()],
        ['CardCascade/b'],
        'no run cards copied',
      );
      assert.deepEqual(
        reads,
        [],
        'run records and their outputs are never read',
      );
      assert.strictEqual(binaries.size, 0, 'no made files copied');
    });

    test('Use this board reads a missing card once and copies plain JSON as a file', async function (assert) {
      const from = 'https://realm.test/me/w/';
      const reads: string[] = [];
      const read = async (p: string) => {
        reads.push(p);
        if (p === 'outputs/data.json') return '{"rows":[1,2,3]}';
        if (p === 'Person/ana.json')
          return JSON.stringify({
            data: {
              type: 'card',
              meta: { adoptsFrom: { module: '../person', name: 'Person' } },
            },
          });
        throw new Error('404');
      };
      const linking = (rels: Record<string, string>) => ({
        data: {
          type: 'card',
          meta: { adoptsFrom: { module: '../post', name: 'Post' } },
          relationships: Object.fromEntries(
            Object.entries(rels).map(([k, v]) => [k, { links: { self: v } }]),
          ),
        },
      });
      const docs = new Map<string, any>([
        [
          'Post/a',
          linking({
            author: '../Person/gone',
            data: '../outputs/data.json',
            by: '../Person/ana',
          }),
        ],
        ['Post/b', linking({ author: '../Person/gone' })],
        ['Post/c', linking({ author: '../Person/gone' })],
      ]);
      const binaries = await followLinks(docs, { from, read });
      assert.strictEqual(
        reads.filter((p) => p === 'Person/gone.json').length,
        1,
        'a missing author is asked for once',
      );
      assert.true(
        binaries.has('outputs/data.json'),
        'plain JSON is a file, kept with its extension',
      );
      assert.false(
        docs.has('outputs/data'),
        'plain JSON is not treated as a card',
      );
      assert.true(docs.has('Person/ana'), 'a real card is still followed');
      assert.false(isCardDoc({ rows: [1] }));
      assert.true(isCardDoc(JSON.parse(await read('Person/ana.json'))));
    });

    test('Run board never starts a second run without anyway', async function (assert) {
      let starts = 0;
      const board = (anyway: boolean) =>
        agentRun({
          anyway,
          here: false,
          elsewhere: 3,
          start: async () => {
            starts++;
          },
          onWait: () => undefined,
          lineId: () => 0,
          lines: () => ['ok: Step 1'],
          status: () => '',
        });
      const first = await board(false);
      await board(false);
      assert.strictEqual(starts, 0, 'two quick ordinary calls start nothing');
      assert.true(first.includes('anyway: true'), 'it says how to run anyway');
      assert.strictEqual(await board(true), 'ok: Step 1');
      assert.strictEqual(starts, 1, 'only the explicit call runs');
    });

    test('Run board reports a Checkpoint pause, then a request for changes', async function (assert) {
      let waitCb: ((why: string) => void) | undefined;
      let finish = () => {};
      const log = ['ok: Draft'];
      const paused = await agentRun({
        anyway: false,
        here: false,
        elsewhere: 0,
        start: () =>
          new Promise<void>((done) => {
            finish = done;
            setTimeout(() => waitCb?.('Review: Waiting for ana to decide'));
          }),
        onWait: (cb) => (waitCb = cb),
        lineId: () => 0,
        lines: () => log,
        status: () => '',
      });
      assert.true(
        paused.includes('waiting: Review: Waiting for ana to decide'),
      );
      assert.true(
        paused.includes('carries on by itself'),
        'the run is not reported as over',
      );
      finish();
      const held = await agentRun({
        anyway: false,
        here: false,
        elsewhere: 0,
        start: async () => {
          log.push('held: Review  ⏸ ana asked for changes: “shorter intro”');
        },
        onWait: () => undefined,
        lineId: () => 0,
        lines: () => log,
        status: () => '',
      });
      assert.true(
        held.includes('asked for changes: “shorter intro”'),
        'the reason comes back',
      );
      assert.false(
        held.includes('waiting:'),
        'a decision is not reported as pending',
      );
    });

    test('catalog search puts a matching title first', function (assert) {
      const found = [
        { title: 'Journal Month' },
        { title: 'Blog Post Editor' },
        { title: 'Post' },
        { title: 'Entry List' },
      ];
      assert.deepEqual(
        rankByTitle(found, 'Post').map((e) => e.title),
        ['Post', 'Blog Post Editor', 'Journal Month', 'Entry List'],
      );
      assert.deepEqual(
        rankByTitle(found, '').map((e) => e.title),
        found.map((e) => e.title),
        'nothing typed: the search order stays',
      );
    });

    test('a card that will not load says why in plain words', function (assert) {
      assert.true(
        cantAdd(
          "field validation error: tried set LuckyDraw as field 'draw' but it is not an instance of LuckyDraw",
        ).includes('different type'),
      );
      assert.true(cantAdd('404 not found').startsWith('Couldn’t add that'));
    });

    test('Use this board lists lately used workspaces first and narrows by name', function (assert) {
      const realms = [
        { url: 'https://x/zed/', name: 'Zed' },
        { url: 'https://x/apple/', name: 'Apple' },
        { url: 'https://x/mango/', name: 'Mango' },
      ];
      assert.deepEqual(
        realmChoices(realms, '', '', ['https://x/mango/']).map((r) => r.name),
        ['Mango', 'Apple', 'Zed'],
      );
      assert.deepEqual(
        realmChoices(realms, 'ap', 'https://x/zed/', []).map((r) => r.name),
        ['Apple', 'Zed'],
        'the chosen one stays in the list',
      );
    });

    test('every copy of the board code shares one list of open boards', function (assert) {
      const shared = (globalThis as any)[
        Symbol.for('card-cascade:open-boards')
      ];
      assert.strictEqual(openBoards, shared);
    });
  });
}
