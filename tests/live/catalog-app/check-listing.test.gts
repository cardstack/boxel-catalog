import { getService } from '@universal-ember/test-support';
import { module, test } from 'qunit';

import CheckListingCommand, {
  exportsName,
  importsOf,
} from '../../../bb0195-listing-ready/commands/check-listing';

import {
  setupLocalIndexing,
  testRealmURL,
  setupAuthEndpoints,
  setupUserSubscription,
  setupAcceptanceTestRealm,
  SYSTEM_CARD_FIXTURE_CONTENTS,
  visitOperatorMode,
  setupRealmCacheTeardown,
  withCachedRealmSetup,
} from '@cardstack/host/tests/helpers';
import { setupMockMatrix } from '@cardstack/host/tests/helpers/mock-matrix';
import { setupApplicationTest } from '@cardstack/host/tests/helpers/setup';

// The test file is served from the catalog realm, so its own URL tells us
// where the realm is without needing an env var.
// @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
const catalogRealmURL: string = new URL('../../../', import.meta.url).href;

const link = (self: string) => ({ links: { self } });

const listing = (
  kind: string,
  attributes: Record<string, unknown>,
  relationships: Record<string, unknown>,
) => ({
  data: {
    type: 'card',
    attributes,
    relationships,
    meta: {
      adoptsFrom: {
        module: `${catalogRealmURL}catalog-app/listing/listing`,
        name: kind,
      },
    },
  },
});

const spec = (module: string, name: string, specType: string) => ({
  data: {
    type: 'card',
    attributes: {
      ref: { module, name },
      specType,
      cardDescription: 'What it is for',
      readMe: 'How to use it',
    },
    meta: {
      adoptsFrom: { module: 'https://cardstack.com/base/spec', name: 'Spec' },
    },
  },
});

const tool = (module: string) => ({
  codeRef: { module, name: 'default' },
  requiresApproval: false,
});

const helper = `export const shout = (s?: string) => (s ?? '').toUpperCase();`;

const contents = {
  'helper.gts': helper,
  'trip.gts': `
    import { CardDef, contains, field } from 'https://cardstack.com/base/card-api';
    import StringField from 'https://cardstack.com/base/string';
    import { shout } from './helper';

    export class Trip extends CardDef {
      static displayName = 'Trip';
      @field place = contains(StringField);
      get loud() {
        return shout(this.place);
      }
    }
  `,
  'commands/plan-trip.gts': `
    import { shout } from '../helper';
    export default class PlanTrip {
      run() {
        return shout('go');
      }
    }
  `,
  'Trip/lisbon.json': {
    data: {
      type: 'card',
      attributes: { place: 'Lisbon' },
      meta: { adoptsFrom: { module: '../trip', name: 'Trip' } },
    },
  },
  'Trip/porto.json': {
    data: {
      type: 'card',
      attributes: { place: 'Porto' },
      meta: { adoptsFrom: { module: '../trip', name: 'Trip' } },
    },
  },
  'Skill/planner.json': {
    data: {
      type: 'card',
      attributes: {
        cardTitle: 'Planner',
        instructions: 'Plan a trip.',
        commands: [
          tool('../commands/plan-trip'),
          tool('@cardstack/boxel-host/tools/view-visually'),
          tool('@cardstack/catalog/commands/listing-install'),
        ],
      },
      meta: {
        adoptsFrom: {
          module: 'https://cardstack.com/base/skill',
          name: 'Skill',
        },
      },
    },
  },
  'Spec/trip.json': spec('../trip', 'Trip', 'card'),
  'Spec/helper.json': spec('../helper', 'shout', 'util'),
  'Spec/plan-trip.json': spec('../commands/plan-trip', 'default', 'command'),
  'Spec/misnamed.json': spec('../trip', 'Voyage', 'card'),
  'CardListing/whole.json': listing(
    'CardListing',
    { name: 'Trip Planner', summary: 'Plan a trip.' },
    {
      'specs.0': link('../Spec/trip'),
      'specs.1': link('../Spec/helper'),
      'examples.0': link('../Trip/lisbon'),
      'examples.1': link('../Trip/porto'),
    },
  ),
  'CardListing/broken.json': listing(
    'CardListing',
    { name: 'Trip Planner' },
    {
      'specs.0': link('../Spec/misnamed'),
      'examples.0': link('../Trip/lisbon'),
      'examples.1': link('../Trip/atlantis'),
    },
  ),
  'SkillListing/whole.json': listing(
    'SkillListing',
    { name: 'Planner', summary: 'Plan a trip.' },
    {
      'specs.0': link('../Spec/plan-trip'),
      'specs.1': link('../Spec/helper'),
      'skills.0': link('../Skill/planner'),
    },
  ),
  'SkillListing/no-tool.json': listing(
    'SkillListing',
    { name: 'Planner', summary: 'Plan a trip.' },
    { 'skills.0': link('../Skill/planner') },
  ),
};

export function runTests() {
  module('Unit | Catalog | check listing - reading code', function () {
    test('finds what runs, and leaves out types and comments', function (assert) {
      assert.deepEqual(
        importsOf(`
          import a, { b } from './one';
          import {
            c,
            type D,
          } from './two';
          import './three';
          export * from './four';
          import type { E } from './types';
          import { type F, type G } from './more-types';
          // import h from './commented';
          /* import i from './blocked'; */
          const text = 'nothing from here';
          const lazy = () => import('./five');
          const file = new URL('./six.png', import.meta.url);
        `),
        ['./one', './two', './three', './four', './five', './six.png'],
      );
    });

    test('knows what a module exports', function (assert) {
      let source = `
        export class Trip {}
        class Plan {}
        class Hidden {}
        export { Plan as Itinerary, Hidden as default };
        // export class Commented {}
      `;
      assert.true(exportsName(source, 'Trip'));
      assert.true(exportsName(source, 'Itinerary'));
      assert.true(exportsName(source, 'default'));
      assert.false(exportsName(source, 'Tri'));
      assert.false(exportsName(source, 'Plan'));
      assert.false(exportsName(source, 'Commented'));
    });
  });

  module('Acceptance | Catalog | check listing', function (hooks) {
    setupApplicationTest(hooks);
    setupLocalIndexing(hooks);
    setupRealmCacheTeardown(hooks);

    let mockMatrixUtils = setupMockMatrix(hooks, {
      loggedInAs: '@testuser:localhost',
      activeRealms: [testRealmURL],
    });

    hooks.beforeEach(async function () {
      mockMatrixUtils.createAndJoinRoom({
        sender: '@testuser:localhost',
        name: 'room-test',
      });
      setupUserSubscription();
      setupAuthEndpoints();
      await withCachedRealmSetup(async () =>
        setupAcceptanceTestRealm({
          realmURL: testRealmURL,
          mockMatrixUtils,
          contents: { ...SYSTEM_CARD_FIXTURE_CONTENTS, ...contents },
        }),
      );
      await visitOperatorMode({ stacks: [[]] });
    });

    let check = (path: string) =>
      new CheckListingCommand(
        getService('tool-service').commandContext,
      ).execute({ listingId: `${testRealmURL}${path}` });

    test('a listing that packages everything has no problems', async function (assert) {
      let result = await check('CardListing/whole');
      assert.deepEqual([...result.problems], []);
      assert.deepEqual(
        [...result.installs],
        ['Trip/lisbon', 'Trip/porto', 'helper', 'trip'],
      );
    });

    test('it reports what a card listing leaves behind', async function (assert) {
      let { problems } = await check('CardListing/broken');
      let has = (text: string) =>
        assert.true(
          problems.some((problem) => problem.includes(text)),
          `"${text}" in ${JSON.stringify(problems)}`,
        );
      has('has no summary');
      has('trip imports helper, which does not install');
      has('Trip/atlantis, which does not open');
      has('Spec/misnamed is for Voyage, which trip does not export');
      assert.strictEqual(problems.length, 4);
    });

    test("a skill's own tool has to be packaged with it", async function (assert) {
      let whole = await check('SkillListing/whole');
      assert.deepEqual([...whole.problems], []);

      let { problems } = await check('SkillListing/no-tool');
      assert.deepEqual(
        [...problems],
        [
          'Skill/planner uses the tool commands/plan-trip, which does not install. Link a spec for it',
        ],
      );
    });
  });
}
