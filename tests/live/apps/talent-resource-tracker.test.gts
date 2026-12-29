import { click, triggerKeyEvent, waitUntil } from '@ember/test-helpers';
import { getService } from '@universal-ember/test-support';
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

function card(
  module: string,
  name: string,
  attributes: object,
  links: Record<string, string> = {},
) {
  return {
    data: {
      type: 'card',
      attributes,
      relationships: Object.fromEntries(
        Object.entries(links).map(([field, id]) => [
          field,
          { links: { self: `${realmURL}${id}` } },
        ]),
      ),
      meta: { adoptsFrom: { module, name } },
    },
  };
}

function app() {
  return card(appModule, 'TalentResourceTracker', {
    cardInfo: { name: 'Talent & Resource Tracker' },
  });
}

function trackerText(): string {
  return (
    document.querySelector('[data-test-app="talent-resource-tracker"]')
      ?.textContent ?? ''
  );
}

function candidate(
  name: string,
  status: string,
  boardOrder: number,
  attributes: object = {},
  links: Record<string, string> = {},
) {
  return card(
    `${hr}candidate`,
    'Candidate',
    { name, status, boardOrder, cardInfo: { name }, ...attributes },
    links,
  );
}

function boardCard(name: string): HTMLElement | undefined {
  return [
    ...document.querySelectorAll<HTMLElement>(
      '[data-test-kanban-board] [data-card-index]',
    ),
  ].find((el) => el.textContent?.includes(name));
}

function stageOf(name: string): string | undefined {
  return boardCard(name)?.closest<HTMLElement>('[data-kanban-column]')?.dataset
    .kanbanColumn;
}

// The board's own keyboard drag: grab, step across the columns, drop.
async function drag(name: string, toStage: string) {
  let stages = [
    ...document.querySelectorAll<HTMLElement>(
      '[data-test-kanban-board] [data-kanban-column]',
    ),
  ].map((el) => el.dataset.kanbanColumn);
  let steps = stages.indexOf(toStage) - stages.indexOf(stageOf(name)!);
  let arrow = steps < 0 ? 'ArrowLeft' : 'ArrowRight';
  await triggerKeyEvent(boardCard(name)!, 'keydown', 'Enter');
  for (let i = 0; i < Math.abs(steps); i++) {
    await triggerKeyEvent(boardCard(name)!, 'keydown', arrow as any);
  }
  await triggerKeyEvent(boardCard(name)!, 'keydown', 'Enter');
}

function saved(id: string): any {
  return getService('store').peek(`${realmURL}${id}`);
}

function actionError(): string {
  return (
    document.querySelector('[data-test-action-error]')?.textContent?.trim() ??
    ''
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

      async function openPipeline(contents: Record<string, unknown>) {
        await setupAcceptanceTestRealm({
          realmURL,
          mockMatrixUtils,
          contents: {
            ...SYSTEM_CARD_FIXTURE_CONTENTS,
            'TalentResourceTracker/main.json': app(),
            ...contents,
          } as any,
        });
        await open();
        await waitUntil(
          () => document.querySelector('[data-test-tab="Pipeline"]'),
          { timeout: 30000 },
        );
        await click('[data-test-tab="Pipeline"]');
        await waitUntil(() => boardCard('Example Mover'), { timeout: 30000 });
      }

      test('cancelling a reject leaves the board as it was', async function (assert) {
        await openPipeline({
          'Candidate/mover.json': candidate('Example Mover', 'interviewing', 5),
          'Candidate/neighbour.json': candidate(
            'Example Neighbour',
            'interviewing',
            6,
          ),
        });

        await drag('Example Mover', 'rejected');
        await waitUntil(
          () => document.querySelector('[data-test-reject-cancel]'),
          { timeout: 5000 },
        );
        await click('[data-test-reject-cancel]');

        assert.strictEqual(stageOf('Example Mover'), 'interviewing');
        assert.strictEqual(
          saved('Candidate/mover').boardOrder,
          5,
          'the candidate keeps its position',
        );
        assert.strictEqual(
          saved('Candidate/neighbour').boardOrder,
          6,
          'so does the card below it',
        );
      });

      test('dragging a candidate with an accepted offer backwards is refused', async function (assert) {
        await openPipeline({
          'Candidate/mover.json': candidate('Example Mover', 'offer', 5, {
            offerState: 'accepted',
          }),
          'Candidate/neighbour.json': candidate(
            'Example Neighbour',
            'offer',
            6,
          ),
        });

        await drag('Example Mover', 'screening');

        assert.true(
          actionError().includes('already accepted the offer'),
          `the board says why: ${actionError()}`,
        );
        assert.strictEqual(stageOf('Example Mover'), 'offer');
        assert.strictEqual(
          saved('Candidate/mover').boardOrder,
          5,
          'the candidate keeps its position',
        );
        assert.strictEqual(
          saved('Candidate/neighbour').boardOrder,
          6,
          'so does the card below it',
        );
      });

      test('a move whose save fails goes back to its position', async function (assert) {
        await openPipeline({
          'Candidate/mover.json': candidate('Example Mover', 'screening', 5),
          'Candidate/advancer.json': candidate(
            'Example Advancer',
            'interviewing',
            7,
          ),
        });
        let { virtualNetwork } = getService('network');
        let refuseWrites = async (request: Request) =>
          ['POST', 'PATCH'].includes(request.method) &&
          request.url.startsWith(realmURL) &&
          !request.url.includes('/_')
            ? new Response(
                JSON.stringify({ errors: [{ detail: 'write refused' }] }),
                { status: 500 },
              )
            : null;
        virtualNetwork.mount(refuseWrites, { prepend: true });
        try {
          // Interviewing to Offer runs Advance to Offer; the other is a plain
          // stage save.
          for (let [name, id, from, to, order] of [
            ['Example Advancer', 'advancer', 'interviewing', 'offer', 7],
            ['Example Mover', 'mover', 'screening', 'applied', 5],
          ] as const) {
            await drag(name, to);
            await waitUntil(() => stageOf(name) === from, { timeout: 30000 });
            assert.true(
              actionError().includes('Failed to save card'),
              `${name}: the failure is shown: ${actionError()}`,
            );
            assert.strictEqual(
              saved(`Candidate/${id}`).boardOrder,
              order,
              `${name} keeps its position`,
            );
          }
        } finally {
          virtualNetwork.unmount(refuseWrites);
        }
      });

      test('a candidate with an accepted offer reads as ready to hire, and can be hired', async function (assert) {
        await openPipeline({
          'Candidate/mover.json': candidate(
            'Example Mover',
            'offer',
            1,
            { offerState: 'accepted', appliedRole: 'Example Engineer' },
            { offer: 'Offer/mover' },
          ),
          'Offer/mover.json': card(
            `${hr}offer`,
            'Offer',
            { status: 'accepted', offeredTitle: 'Example Engineer' },
            { candidate: 'Candidate/mover' },
          ),
        });
        await click('[data-test-tab="Dashboard"]');
        await waitUntil(
          () => document.querySelector('[data-test-next-step="Example Mover"]'),
          { timeout: 30000 },
        );
        assert
          .dom('[data-test-next-step="Example Mover"]')
          .hasText('Ready to hire');

        await click('[data-test-tab="Pipeline"]');
        await waitUntil(() => boardCard('Example Mover'), { timeout: 30000 });
        let hires: any[] = [];
        (this as any).onSave((_url: URL, doc: any) => {
          if (doc.data.meta.adoptsFrom.name === 'Employee') {
            hires.push(doc.data.attributes);
          }
        });
        await drag('Example Mover', 'hired');
        await waitUntil(
          () => actionError() || saved('Candidate/mover').status === 'hired',
          { timeout: 30000 },
        );

        assert.strictEqual(actionError(), '', 'the hire is not refused');
        assert.strictEqual(saved('Candidate/mover').status, 'hired');
        assert.strictEqual(hires[0]?.name, 'Example Mover');
      });
    },
  );
}
