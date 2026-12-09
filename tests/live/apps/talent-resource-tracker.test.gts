import { click, waitUntil } from '@ember/test-helpers';
import { module, test } from 'qunit';

import {
  setupLocalIndexing,
  setupOnSave,
  setupAuthEndpoints,
  setupUserSubscription,
  setupAcceptanceTestRealm,
  SYSTEM_CARD_FIXTURE_CONTENTS,
  visitOperatorMode,
} from '@cardstack/host/tests/helpers';
import { setupMockMatrix } from '@cardstack/host/tests/helpers/mock-matrix';
import { setupApplicationTest } from '@cardstack/host/tests/helpers/setup';

// @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
const catalogRealmURL: string = new URL('../../../', import.meta.url).href;
const realmURL = 'http://test-realm/talent-resource-tracker/';
const appModule = `${catalogRealmURL}cards/talent-resource-tracker/talent-resource-tracker`;
const hr = `${catalogRealmURL}cards/hr/`;

function card(module: string, name: string, attributes: object) {
  return {
    data: {
      type: 'card',
      attributes,
      meta: { adoptsFrom: { module, name } },
    },
  };
}

function app() {
  return card(appModule, 'TalentResourceTracker', {
    name: 'Talent & Resource Tracker',
    cardInfo: { name: 'Talent & Resource Tracker' },
  });
}

function trackerText(): string {
  return (
    document.querySelector('[data-test-app="talent-resource-tracker"]')
      ?.textContent ?? ''
  );
}

export function runTests() {
  module(
    'Acceptance | Catalog | apps - talent resource tracker',
    function (hooks) {
      setupApplicationTest(hooks);
      setupLocalIndexing(hooks);
      setupOnSave(hooks);

      let mockMatrixUtils = setupMockMatrix(hooks, {
        loggedInAs: '@testuser:localhost',
        activeRealms: [realmURL],
      });

      hooks.beforeEach(function () {
        mockMatrixUtils.createAndJoinRoom({
          sender: '@testuser:localhost',
          name: 'room-test',
        });
        setupUserSubscription();
        setupAuthEndpoints();
      });

      async function open() {
        await visitOperatorMode({
          stacks: [
            [
              {
                id: `${realmURL}TalentResourceTracker/main`,
                format: 'isolated',
              },
            ],
          ],
        });
        await waitUntil(
          () =>
            Boolean(
              document.querySelector(
                '[data-test-app="talent-resource-tracker"]',
              ),
            ),
          { timeout: 30000 },
        );
      }

      test('it lists the sample positions and people', async function (assert) {
        await setupAcceptanceTestRealm({
          realmURL,
          mockMatrixUtils,
          contents: {
            ...SYSTEM_CARD_FIXTURE_CONTENTS,
            'TalentResourceTracker/main.json': app(),
            'Position/example-engineer.json': card(
              `${hr}position`,
              'Position',
              {
                jobTitle: 'Example Engineer',
                cardInfo: { name: 'Example Engineer' },
                department: 'Engineering',
                status: 'open',
                headcount: 1,
              },
            ),
            'Employee/example-person.json': card(`${hr}employee`, 'Employee', {
              name: 'Example Person',
              department: 'Engineering',
              status: 'active',
            }),
          },
        });
        await open();
        await waitUntil(
          () => Boolean(document.querySelector('[data-test-tab="Positions"]')),
          { timeout: 30000 },
        );
        await click('[data-test-tab="Positions"]');
        await waitUntil(
          () =>
            [...document.querySelectorAll('[data-test-rail-position]')].some(
              (el) => el.textContent?.includes('Example Engineer'),
            ),
          { timeout: 30000 },
        );

        assert.ok(
          trackerText().includes('Example Engineer'),
          'the open position is listed in the rail',
        );
        assert.ok(
          document
            .querySelector('[data-test-brand]')
            ?.textContent?.includes('Personnel registry'),
          'the rail renders',
        );
      });

      test('it renders an empty realm once its queries load', async function (assert) {
        await setupAcceptanceTestRealm({
          realmURL,
          mockMatrixUtils,
          contents: {
            ...SYSTEM_CARD_FIXTURE_CONTENTS,
            'TalentResourceTracker/main.json': app(),
          },
        });
        await open();
        let subtitle = () =>
          (
            document.querySelector('[data-test-subtitle]')?.textContent ?? ''
          ).replace(/\s+/g, ' ');
        await waitUntil(() => /\b0 people\b/.test(subtitle()), {
          timeout: 30000,
        });

        assert.ok(
          /\b0 people\b/.test(subtitle()),
          'the headcount reads 0 once loaded, not a dash',
        );
      });
    },
  );
}
