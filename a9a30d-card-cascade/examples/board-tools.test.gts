import { module, test } from 'qunit';

import { relativeLink } from '../copy-board';
import { rankByTitle } from '../catalog-picker';
import { cantAdd, realmChoices } from '../board-notes';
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
