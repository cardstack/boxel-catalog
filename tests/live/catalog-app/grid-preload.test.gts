import type { TOC } from '@ember/component/template-only';
import { array, hash } from '@ember/helper';
import { find, render, triggerEvent } from '@ember/test-helpers';
import { module, test } from 'qunit';

import { setupRenderingTest } from '@cardstack/host/tests/helpers/setup';

import { CardsGrid } from '../../../catalog-app/components/grid';

const Tile: TOC<{
  Element: HTMLElement;
  Blocks: { default: [] };
}> = <template>
  <div ...attributes>{{yield}}</div>
</template>;

// Stands in for the host's search: one listing that rendered and one that
// failed.
const SearchResults = <template>
  {{yield
    (hash
      isLoading=false
      entries=(array
        (hash id='healthy' isError=false component=Tile)
        (hash id='broken' isError=true component=Tile)
      )
    )
  }}
</template>;

export function runTests() {
  module('Rendering | Catalog | grid preload', function (hooks) {
    setupRenderingTest(hooks);

    test('only a listing that rendered is loaded when the pointer enters it', async function (assert) {
      let loaded: string[] = [];
      const context = {
        searchResultsComponent: SearchResults,
        store: { get: async (id: string) => void loaded.push(id) },
      } as any;
      const query = {};
      const realms: string[] = [];
      await render(
        <template>
          <CardsGrid
            @query={{query}}
            @realms={{realms}}
            @selectedView='grid'
            @context={{context}}
          />
        </template>,
      );
      let tiles = ['healthy', 'broken'].map((id) =>
        find(`[data-test-cards-grid-item="${id}"]`),
      );
      for (let id of ['healthy', 'broken']) {
        await triggerEvent(`[data-test-card-url="${id}"]`, 'mouseenter');
      }
      assert.deepEqual(loaded, ['healthy']);
      assert.deepEqual(
        ['healthy', 'broken'].map((id) =>
          find(`[data-test-cards-grid-item="${id}"]`),
        ),
        tiles,
        'both tiles stay the same elements',
      );
    });
  });
}
