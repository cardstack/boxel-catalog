import { settled, render, find } from '@ember/test-helpers';
import { tracked } from '@glimmer/tracking';
import { module, test } from 'qunit';

import { Choreo } from '@cardstack/choreo';
import {
  orphanCount,
  seekTo,
  setupChoreo,
} from '@cardstack/choreo/test-support';
import { motion } from 'glimmer-motion';

import { setupRenderingTest } from '@cardstack/host/tests/helpers/setup';

import { GridMotion } from '../../../catalog-app/components/grid-motion';

class State {
  @tracked hero = true;
  @tracked tiles = ['a', 'b'];
}

const tile = (id: string) => find(`[data-test-tile="${id}"]`) as HTMLElement;
const opacity = (id: string) => Number(getComputedStyle(tile(id)).opacity);
// Where a tile is painted, from the top of the grid.
const top = (id: string) =>
  Math.round(
    tile(id).getBoundingClientRect().top -
      find('[data-test-grid]')!.getBoundingClientRect().top,
  );

// Holds the clock, so each check reads one moment of the motion.
export function runTests() {
  module('Rendering | Catalog | grid motion', function (hooks) {
    setupRenderingTest(hooks);
    setupChoreo(hooks);

    let state: State;

    hooks.beforeEach(async function () {
      // The test page shows tests at half size, in a corner. Tiles only move
      // when they are in the window, and are measured here in whole pixels.
      let stage = document.querySelector('#ember-testing') as HTMLElement;
      stage.style.cssText =
        'position:fixed;inset:0;width:100%;height:100%;transform:none;zoom:1';

      const current = (state = new State());
      await render(
        <template>
          {{! The host's stack is a Choreo region around every open card. With
              one, positions are read before anything above the grid changes. }}
          <Choreo>
            {{#if current.hero}}<h1>Hero</h1>{{/if}}
            <GridMotion>
              <ul data-test-grid>
                {{#each current.tiles key='@identity' as |id|}}
                  <li
                    {{motion id=id role='tile'}}
                    data-test-tile={{id}}
                  >{{id}}</li>
                {{/each}}
              </ul>
            </GridMotion>
          </Choreo>
        </template>,
      );
    });

    hooks.afterEach(function () {
      document.querySelector('#ember-testing')!.removeAttribute('style');
    });

    test('a new order glides from the old one', async function (assert) {
      let [first, second] = [top('a'), top('b')];
      state.tiles = ['b', 'a'];
      await settled();

      await seekTo(0);
      assert.deepEqual([top('a'), top('b')], [first, second], 'starts there');

      await seekTo(0.05);
      assert.true(top('a') > first && top('a') < second, 'is on its way');

      await seekTo(1);
      assert.deepEqual([top('a'), top('b')], [second, first], 'swaps places');
    });

    test('tiles stay put in the grid when the hero above it goes', async function (assert) {
      let before = [top('a'), top('b')];
      state.hero = false;
      state.tiles = ['a', 'b', 'c'];
      await settled();

      await seekTo(0);
      assert.deepEqual([top('a'), top('b')], before);
    });

    test('a second change carries on a fade that is part-way through', async function (assert) {
      state.tiles = ['a', 'b', 'c'];
      await settled();
      await seekTo(0.05);
      let before = opacity('c');
      assert.true(before > 0.35 && before < 1, 'the new tile is fading in');

      state.tiles = ['c', 'a'];
      await settled();
      await seekTo(0);
      assert.true(
        Math.abs(opacity('c') - before) < 0.05,
        `carries on from ${before}, and is ${opacity('c')}`,
      );
      assert.strictEqual(orphanCount(), 1, 'the tile that left is fading out');

      await seekTo(1);
      assert.strictEqual(opacity('c'), 1, 'ends opaque');
    });
  });
}
