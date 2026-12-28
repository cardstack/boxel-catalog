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
const realmURL = 'http://test-realm/service-desk/';
const appModule = `${catalogRealmURL}cards/service-desk-app/service-desk`;
const ticketModule = `${catalogRealmURL}cards/service-desk/ticket`;

function app() {
  return {
    data: {
      type: 'card',
      attributes: { name: 'Test Desk' },
      meta: { adoptsFrom: { module: appModule, name: 'ServiceDesk' } },
    },
  };
}

function deskCard(
  module: string,
  name: string,
  attributes: Record<string, unknown>,
) {
  return {
    data: {
      type: 'card',
      attributes,
      meta: {
        adoptsFrom: {
          module: `${catalogRealmURL}cards/service-desk/${module}`,
          name,
        },
      },
    },
  };
}

function ticket(
  reference: string,
  subject: string,
  links: Record<string, string> = {},
) {
  return {
    data: {
      type: 'card',
      relationships: Object.fromEntries(
        Object.entries(links).map(([field, path]) => [
          field,
          { links: { self: `${realmURL}${path}` } },
        ]),
      ),
      attributes: {
        reference,
        subject,
        status: 'Open',
        priority: 'P2',
        openedAt: '2026-08-12T03:00:00.000Z',
      },
      meta: { adoptsFrom: { module: ticketModule, name: 'Ticket' } },
    },
  };
}

function consoleText(): string {
  return (
    document.querySelector('[data-test-app="service-desk"]')?.textContent ?? ''
  );
}

export function runTests() {
  module('Acceptance | Catalog | apps - service desk', function (hooks) {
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
        stacks: [[{ id: `${realmURL}ServiceDesk/main`, format: 'isolated' }]],
      });
      await waitUntil(
        () => Boolean(document.querySelector('[data-test-app="service-desk"]')),
        {
          timeout: 30000,
        },
      );
    }

    test('it lists the sample tickets in the queue', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'ServiceDesk/main.json': app(),
          'Ticket/a.json': ticket('#1', 'Invoice download fails silently'),
          'Ticket/b.json': ticket('#2', 'Report export garbles accents'),
        },
      });
      await open();
      await waitUntil(
        () => consoleText().includes('Invoice download fails silently'),
        { timeout: 30000 },
      );

      assert.ok(
        consoleText().includes('Report export garbles accents'),
        'both tickets are in the queue',
      );
      assert.ok(
        document
          .querySelector('[data-test-app="service-desk"] [data-test-desk-name]')
          ?.textContent?.includes('Test Desk'),
        'the masthead names the desk',
      );
    });

    test('it renders an empty realm with an empty queue', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'ServiceDesk/main.json': app(),
        },
      });
      await open();
      await waitUntil(
        () => Boolean(document.querySelector('[data-test-queue-empty]')),
        { timeout: 30000 },
      );

      assert.ok(
        document.querySelector('[data-test-pick-empty]'),
        'the detail pane invites a pick',
      );
    });

    module('ticket lists on the record pages', function (hooks) {
      hooks.beforeEach(async function () {
        let all = {
          queue: 'Queue/billing',
          assignee: 'SupportAgent/ana',
          customer: 'SupportContact/bo',
        };
        await setupAcceptanceTestRealm({
          realmURL,
          mockMatrixUtils,
          contents: {
            ...SYSTEM_CARD_FIXTURE_CONTENTS,
            'ServiceDesk/main.json': app(),
            'Queue/billing.json': deskCard('queue', 'Queue', {
              name: 'Billing',
            }),
            'SupportAgent/ana.json': deskCard('support-agent', 'SupportAgent', {
              name: 'Ana Agent',
            }),
            'SupportContact/bo.json': deskCard(
              'support-contact',
              'SupportContact',
              { name: 'Bo Customer' },
            ),
            'Ticket/a.json': ticket('#1', 'Invoice download fails', all),
            'Ticket/b.json': ticket('#2', 'Nobody has this one'),
          },
        });
      });

      async function visit(path: string) {
        await visitOperatorMode({
          stacks: [[{ id: `${realmURL}${path}`, format: 'isolated' }]],
        });
      }

      test('a queue counts the tickets that carry its name', async function (assert) {
        await visit('Queue/billing');
        let open = () =>
          document.querySelector('[data-test-open-tickets]')?.textContent ?? '';
        await waitUntil(() => /\b1\b/.test(open()), { timeout: 30000 });
        assert.true(/\b1\b/.test(open()), 'its one ticket, not the other');
      });

      for (let [who, path] of [
        ['an agent', 'SupportAgent/ana'],
        ['a customer', 'SupportContact/bo'],
      ]) {
        test(`${who}'s page lists their tickets`, async function (assert) {
          await visit(path);
          await waitUntil(
            () => Boolean(document.querySelector('[data-test-ticket="#1"]')),
            { timeout: 30000 },
          );
          assert
            .dom('[data-test-ticket="#1"]')
            .hasText('Invoice download fails');
          assert.dom('[data-test-ticket]').exists({ count: 1 });
        });
      }
    });

    test('a catalogue counts every match when it lists only the first page', async function (assert) {
      // A card's search returns at most 100 rows a page.
      let categories = Object.fromEntries(
        Array.from({ length: 101 }, (_, i) => [
          `TicketCategory/c${i}.json`,
          deskCard('ticket-category', 'TicketCategory', {
            name: `Category ${i}`,
          }),
        ]),
      );
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'ServiceDesk/main.json': app(),
          ...categories,
        },
      });
      await open();
      let tab = () =>
        document.querySelector<HTMLElement>('[data-test-tab="categories"]');
      await waitUntil(() => tab()?.textContent?.includes('101'), {
        timeout: 60000,
      });
      assert.true(tab()?.textContent?.includes('101'), 'the tab badge');

      await click(tab()!);
      let count = () =>
        document
          .querySelector('[data-test-catalogue-count]')
          ?.textContent?.trim();
      await waitUntil(() => count() === '100 of 101 rows', { timeout: 30000 });
      assert.strictEqual(count(), '100 of 101 rows', 'the header says both');
    });
  });
}
