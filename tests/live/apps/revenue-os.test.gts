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
const realmURL = 'http://test-realm/revenue-os/';
const appModule = `${catalogRealmURL}cards/revenue-os/revenue-os`;
const opportunityModule = `${catalogRealmURL}cards/crm/opportunity`;
const dealModule = `${catalogRealmURL}cards/commerce/deal`;
const accountModule = `${catalogRealmURL}cards/crm/account`;
const subscriptionModule = `${catalogRealmURL}cards/commerce/subscription`;

function app() {
  return {
    data: {
      type: 'card',
      attributes: {
        orgName: 'Example Revenue Co',
        cardInfo: { name: 'Revenue OS' },
      },
      meta: { adoptsFrom: { module: appModule, name: 'RevenueOs' } },
    },
  };
}

function opportunity(
  name: string,
  stage: string,
  attributes: Record<string, unknown> = {},
  relationships: Record<string, unknown> = {},
) {
  return {
    data: {
      type: 'card',
      attributes: { name, stage, ...attributes },
      relationships,
      meta: { adoptsFrom: { module: opportunityModule, name: 'Opportunity' } },
    },
  };
}

const ACCOUNT_LINK = {
  account: { links: { self: `${realmURL}Account/globex` } },
};

function account() {
  return {
    data: {
      type: 'card',
      attributes: { name: 'Globex' },
      meta: { adoptsFrom: { module: accountModule, name: 'Account' } },
    },
  };
}

function money(amount: number, code: string) {
  return { amount, currency: { code } };
}

const APP = '[data-test-app="revenue-os"]';

function appText(): string {
  return document.querySelector(APP)?.textContent ?? '';
}

function dealCard(name: string): HTMLElement | undefined {
  return [
    ...document.querySelectorAll<HTMLElement>(
      `${APP} [data-test-kanban-board] [data-card-index]`,
    ),
  ].find((el) => el.textContent?.includes(name));
}

function stageOf(name: string): string | undefined {
  return (
    dealCard(name)?.closest<HTMLElement>('[data-kanban-column]')?.dataset
      .kanbanColumn ?? undefined
  );
}

function statusMessage(): string {
  return (
    document
      .querySelector('[data-test-status-message]')
      ?.textContent?.replace(/\s+/g, ' ')
      .trim() ?? ''
  );
}

// The board's own keyboard drag. Empty stages are hidden, so one step right is
// the next stage that has a deal in it.
async function moveToNextShownStage(name: string) {
  for (let key of ['Enter', 'ArrowRight', 'Enter']) {
    await triggerKeyEvent(dealCard(name)!, 'keydown', key);
  }
}

export function runTests() {
  module('Acceptance | Catalog | apps - revenue os', function (hooks) {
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
        stacks: [[{ id: `${realmURL}RevenueOs/main`, format: 'isolated' }]],
      });
      await waitUntil(() => appText().includes('Pipeline'), {
        timeout: 30000,
      });
    }

    test('it puts the sample deals on the pipeline board', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'RevenueOs/main.json': app(),
          'Opportunity/northwind.json': opportunity(
            'Northwind renewal',
            'qualified',
          ),
          'Opportunity/acme.json': opportunity('Acme expansion', 'proposal'),
        },
      });
      await open();
      await waitUntil(() => appText().includes('Northwind renewal'), {
        timeout: 30000,
      });

      assert.ok(
        appText().includes('Acme expansion'),
        'both deals are on the board',
      );
    });

    test('it opens on an empty realm without breaking', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'RevenueOs/main.json': app(),
        },
      });
      await open();
      await waitUntil(() => !appText().includes('Loading pipeline'), {
        timeout: 30000,
      });

      assert.ok(
        document
          .querySelector('[data-test-heading]')
          ?.textContent?.includes('Pipeline'),
        'the app renders its pipeline heading with no records',
      );
      assert.notOk(
        appText().includes('Loading pipeline'),
        'the pipeline finished loading',
      );
    });

    async function openBoard(contents: Record<string, unknown>) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'RevenueOs/main.json': app(),
          ...contents,
        } as any,
      });
      await open();
    }

    // The saved document of each card written while the test runs, by type.
    function recordSaves(context: any): Record<string, any[]> {
      let saves: Record<string, any[]> = {};
      context.onSave((_url: URL, doc: any) => {
        (saves[doc.data.meta.adoptsFrom.name] ??= []).push(doc.data);
      });
      return saves;
    }

    test('it refuses a move that skips a stage', async function (assert) {
      await openBoard({
        'Opportunity/northwind.json': opportunity(
          'Northwind renewal',
          'qualified',
        ),
        'Opportunity/acme.json': opportunity('Acme expansion', 'proposal'),
      });
      await waitUntil(() => stageOf('Northwind renewal'), { timeout: 30000 });
      let saves = recordSaves(this);

      await moveToNextShownStage('Northwind renewal');
      await waitUntil(() => statusMessage(), { timeout: 30000 });

      assert.true(
        statusMessage().includes(
          'A "qualified" deal can move to discovery or closed lost, not to proposal',
        ),
        `the board says where the deal may go: ${statusMessage()}`,
      );
      assert.strictEqual(
        stageOf('Northwind renewal'),
        'qualified',
        'the deal goes back to its column',
      );
      assert.deepEqual(saves, {}, 'nothing is saved');
    });

    test('it closes a negotiation deal won and drafts its records', async function (assert) {
      await openBoard({
        'Account/globex.json': account(),
        'Opportunity/globex.json': opportunity(
          'Globex rollout',
          'negotiation',
          { value: money(12000, 'USD') },
          ACCOUNT_LINK,
        ),
        'Opportunity/done.json': opportunity('Finished deal', 'closed won'),
      });
      await waitUntil(() => stageOf('Globex rollout'), { timeout: 30000 });
      let saves = recordSaves(this);

      await moveToNextShownStage('Globex rollout');
      await waitUntil(() => statusMessage(), { timeout: 30000 });

      assert.true(
        statusMessage().includes('Globex rollout closed won:'),
        `the close went through: ${statusMessage()}`,
      );
      assert.strictEqual(stageOf('Globex rollout'), 'closed won');
      assert.strictEqual(
        saves['Opportunity']?.at(-1)?.attributes.stage,
        'closed won',
        'the won stage is saved',
      );
      for (let type of ['Contract', 'Subscription', 'Invoice']) {
        assert.ok(saves[type]?.length, `a ${type} is created`);
      }
    });

    test('it returns a deal whose close is refused', async function (assert) {
      await openBoard({
        // No account to bill, so the command refuses it.
        'Opportunity/globex.json': opportunity(
          'Globex rollout',
          'negotiation',
          { value: money(12000, 'USD') },
        ),
        'Opportunity/done.json': opportunity('Finished deal', 'closed won'),
      });
      await waitUntil(() => stageOf('Globex rollout'), { timeout: 30000 });

      await moveToNextShownStage('Globex rollout');
      await waitUntil(() => statusMessage(), { timeout: 30000 });

      assert.true(
        statusMessage().includes('needs an account'),
        `the reason is shown: ${statusMessage()}`,
      );
      await waitUntil(() => stageOf('Globex rollout') === 'negotiation', {
        timeout: 5000,
      });
      assert.strictEqual(
        stageOf('Globex rollout'),
        'negotiation',
        'the deal goes back to negotiation',
      );
    });

    test('it can retry a close whose last save failed', async function (assert) {
      await openBoard({
        'Account/globex.json': account(),
        'Opportunity/globex.json': opportunity(
          'Globex rollout',
          'negotiation',
          { value: money(12000, 'USD') },
          ACCOUNT_LINK,
        ),
        'Opportunity/done.json': opportunity('Finished deal', 'closed won'),
      });
      await waitUntil(() => stageOf('Globex rollout'), { timeout: 30000 });
      let saves = recordSaves(this);

      // The realm refuses writes to the deal, which the command saves last.
      let { virtualNetwork } = getService('network');
      let refuseDeal = async (request: Request) =>
        request.method === 'PATCH' &&
        request.url === `${realmURL}Opportunity/globex`
          ? new Response(
              JSON.stringify({ errors: [{ detail: 'write refused' }] }),
              { status: 500 },
            )
          : null;
      virtualNetwork.mount(refuseDeal, { prepend: true });
      try {
        await moveToNextShownStage('Globex rollout');
        await waitUntil(() => statusMessage(), { timeout: 30000 });
        assert.true(
          statusMessage().includes('Failed to save card'),
          `the last save failed: ${statusMessage()}`,
        );
        await waitUntil(() => stageOf('Globex rollout') === 'negotiation', {
          timeout: 5000,
        });
      } finally {
        virtualNetwork.unmount(refuseDeal);
      }

      await moveToNextShownStage('Globex rollout');
      await waitUntil(() => statusMessage().includes('closed won:'), {
        timeout: 30000,
      });
      assert.strictEqual(stageOf('Globex rollout'), 'closed won');
      for (let type of ['Contract', 'Subscription', 'Invoice']) {
        assert.strictEqual(
          new Set(saves[type]?.map((card) => card.id)).size,
          1,
          `the retry reuses the first run's ${type}`,
        );
      }
    });

    test('the Accounts tab shows amounts whose currency code is empty or malformed', async function (assert) {
      await openBoard({
        'Account/globex.json': account(),
        'Opportunity/empty.json': opportunity(
          'Empty code deal',
          'proposal',
          { value: money(1200, '') },
          ACCOUNT_LINK,
        ),
        'Opportunity/malformed.json': opportunity(
          'Malformed code deal',
          'proposal',
          { value: money(3400, 'US dollars') },
          ACCOUNT_LINK,
        ),
        'Subscription/globex.json': {
          data: {
            type: 'card',
            attributes: {
              planName: 'Globex plan',
              billingCycle: 'yearly',
              status: 'active',
              price: money(5600, 'US dollars'),
            },
            relationships: ACCOUNT_LINK,
            meta: {
              adoptsFrom: { module: subscriptionModule, name: 'Subscription' },
            },
          },
        },
      });
      await click('[data-test-tab="accounts"]');
      let row = (name: string) =>
        [...document.querySelectorAll('[data-test-related-row]')]
          .find((el) => el.textContent?.includes(name))
          ?.textContent?.replace(/\s+/g, ' ') ?? '';
      await waitUntil(() => row('Malformed code deal'), { timeout: 30000 });

      assert.true(
        row('Empty code deal').includes('$1,200'),
        `no code reads as dollars: ${row('Empty code deal')}`,
      );
      assert.true(
        row('Malformed code deal').includes('3,400'),
        `an unreadable code keeps the number: ${row('Malformed code deal')}`,
      );
      assert.true(
        row('Globex plan').includes('5,600/yr'),
        `so does a subscription's: ${row('Globex plan')}`,
      );
    });

    test('an opened deal with no stage shows its probability once', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'Deal/unstaged.json': {
            data: {
              type: 'card',
              attributes: {
                name: 'Unstaged deal',
                probability: 30,
                value: money(1000, 'USD'),
              },
              meta: { adoptsFrom: { module: dealModule, name: 'Deal' } },
            },
          },
        },
      });
      await visitOperatorMode({
        stacks: [[{ id: `${realmURL}Deal/unstaged`, format: 'isolated' }]],
      });
      let title = () => document.querySelector('[data-test-deal-title]');
      await waitUntil(() => title(), { timeout: 30000 });

      assert.strictEqual(
        title()?.textContent?.trim(),
        'Unstaged deal',
        'no chip stands in for the missing stage',
      );
      assert.true(
        title()
          ?.closest('article')
          ?.textContent?.includes('at 30%, set by hand'),
        'the probability is under Weighted',
      );
    });
  });
}
