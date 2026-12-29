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

import {
  nextIdentifier,
  type AssetMaintenanceApp,
} from '../../../cards/asset-maintenance/asset-maintenance-app';
import type { MaintenancePlan } from '../../../cards/maintenance/maintenance-plan';
import { addDays, dayKey } from '../../../cards/maintenance/utils/recurrence';
import type { WorkOrder } from '../../../cards/maintenance/work-order';

// @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
const catalogRealmURL: string = new URL('../../../', import.meta.url).href;
const realmURL = 'http://test-realm/asset-maintenance/';
const appModule = `${catalogRealmURL}cards/asset-maintenance/asset-maintenance-app`;
const planModule = `${catalogRealmURL}cards/maintenance/maintenance-plan`;
const assetModule = `${catalogRealmURL}cards/maintenance/asset`;
const year = new Date().getFullYear();

function asset(name: string, identifier: string) {
  return {
    data: {
      type: 'card',
      attributes: { name, identifier: { value: identifier } },
      meta: { adoptsFrom: { module: assetModule, name: 'Asset' } },
    },
  };
}

function app() {
  return {
    data: {
      type: 'card',
      attributes: {
        name: 'Test Plant Desk',
        config: {
          idPattern: 'TST-{yyyy}-{seq4}',
          identifierSeq: 0,
          setupStep: 2,
        },
        workOrderPattern: 'WO-{seq4}',
      },
      meta: { adoptsFrom: { module: appModule, name: 'AssetMaintenanceApp' } },
    },
  };
}

function plan(name: string) {
  return {
    data: {
      type: 'card',
      attributes: { name, active: true },
      meta: { adoptsFrom: { module: planModule, name: 'MaintenancePlan' } },
    },
  };
}

const CHECK = { label: 'Brake test', kind: 'check', required: true };

function record(
  module: string,
  name: string,
  attributes: Record<string, unknown>,
  links: Record<string, string> = {},
) {
  return {
    data: {
      type: 'card',
      attributes,
      relationships: Object.fromEntries(
        Object.entries(links).map(([field, path]) => [
          field,
          { links: { self: `${realmURL}${path}` } },
        ]),
      ),
      meta: {
        adoptsFrom: {
          module: `${catalogRealmURL}cards/maintenance/${module}`,
          name,
        },
      },
    },
  };
}

function workOrder(
  title: string,
  kind: string,
  attributes: Record<string, unknown>,
  links?: Record<string, string>,
) {
  return record(
    'work-order',
    'WorkOrder',
    { title, kind, status: 'in-progress', ...attributes },
    links,
  );
}

function deskText(): string {
  return (
    document.querySelector('[data-test-app="asset-maintenance"]')
      ?.textContent ?? ''
  );
}

async function openTab(id: string) {
  let tab = document.querySelector(
    `[data-test-app="asset-maintenance"] [data-test-tab="${id}"]`,
  );
  if (!tab) {
    throw new Error(`no tab ${id}`);
  }
  await click(tab);
}

export function runTests() {
  module('Unit | Catalog | apps - asset maintenance identifiers', function () {
    test('nextIdentifier mints after the counter and skips taken values', function (assert) {
      let now = new Date(2026, 9, 14);
      let first = nextIdentifier('TST-{yyyy}-{seq4}', 0, [], now);
      assert.deepEqual(first, { value: 'TST-2026-0001', seq: 1 });

      let skipped = nextIdentifier(
        'TST-{yyyy}-{seq4}',
        0,
        ['TST-2026-0001', 'TST-2026-0002', undefined],
        now,
      );
      assert.deepEqual(skipped, { value: 'TST-2026-0003', seq: 3 });

      let second = nextIdentifier('WO-{seq4}', first!.seq, [], now);
      assert.deepEqual(second, { value: 'WO-0002', seq: 2 });

      assert.strictEqual(
        nextIdentifier('AST-{yyyy}', 0, ['AST-2026'], now),
        undefined,
        'a pattern with no sequence slot mints nothing',
      );
    });
  });

  module('Acceptance | Catalog | apps - asset maintenance', function (hooks) {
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
              id: `${realmURL}AssetMaintenanceApp/main`,
              format: 'isolated',
            },
          ],
        ],
      });
      await waitUntil(
        () =>
          Boolean(
            document.querySelector('[data-test-app="asset-maintenance"]'),
          ),
        { timeout: 30000 },
      );
    }

    test('it lists the sample maintenance plans', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'AssetMaintenanceApp/main.json': app(),
          'MaintenancePlan/quarterly.json': plan('Quarterly compressor check'),
        },
      });
      await open();
      assert.ok(
        deskText().includes('Test Plant Desk'),
        'the desk shows its name',
      );

      await openTab('plans');
      await waitUntil(() => deskText().includes('Quarterly compressor check'), {
        timeout: 30000,
      });
      assert.ok(
        deskText().includes('Plans · 1'),
        'the collection switch counts the plan',
      );
    });

    test('adding assets mints distinct identifiers from the desk pattern', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'AssetMaintenanceApp/main.json': app(),
          'Asset/existing.json': asset('Existing pump', `TST-${year}-0001`),
        },
      });
      await open();
      await openTab('assets');
      await waitUntil(() => deskText().includes('Existing pump'), {
        timeout: 30000,
      });

      let addButton = () =>
        document.querySelector(
          '[data-test-app="asset-maintenance"] [data-test-add-asset]',
        ) as HTMLElement;
      await click(addButton());
      await click(addButton());

      let store = getService('store');
      let desk = () =>
        store.peek(`${realmURL}AssetMaintenanceApp/main`) as unknown as
          | AssetMaintenanceApp
          | undefined;
      await waitUntil(() => desk()?.config?.identifierSeq === 3, {
        timeout: 30000,
      });
      assert.strictEqual(
        desk()?.config?.identifierSeq,
        3,
        'two adds skip the taken TST-0001 and advance the counter twice',
      );

      // An Asset's tag reads its identifier, and the register lists tags,
      // so the minted ids show once the new Assets index.
      await openTab('assets');
      await waitUntil(
        () =>
          deskText().includes(`TST-${year}-0002`) &&
          deskText().includes(`TST-${year}-0003`),
        { timeout: 30000 },
      );
      assert.ok(
        deskText().includes(`TST-${year}-0002`),
        'the first added Asset carries TST-0002',
      );
      assert.ok(
        deskText().includes(`TST-${year}-0003`),
        'the second added Asset carries TST-0003',
      );
    });

    test('it renders an empty realm with a prompt to add a plan', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'AssetMaintenanceApp/main.json': app(),
        },
      });
      await open();
      await openTab('plans');
      await waitUntil(
        () => Boolean(document.querySelector('[data-test-empty="plans"]')),
        { timeout: 30000 },
      );
      assert.ok(deskText().includes('Plans · 0'), 'no plans are counted');
    });

    module('work board and due lines', function (hooks) {
      hooks.beforeEach(async function () {
        let asDay = (offset: number) => dayKey(addDays(new Date(), offset));
        let meterPlan = (
          name: string,
          assetPath: string,
          lastCompletedMeter: number,
        ) =>
          record(
            'maintenance-plan',
            'MaintenancePlan',
            {
              name,
              active: true,
              trigger: { meterThreshold: 500, meterUnit: 'h' },
              lastCompletedMeter,
            },
            { asset: assetPath },
          );
        let datedPlan = (name: string, assetPath: string) =>
          record(
            'maintenance-plan',
            'MaintenancePlan',
            {
              name,
              active: true,
              trigger: {
                calendar: {
                  pattern: 'daily',
                  interval: 10,
                  startDate: asDay(-5),
                },
              },
              lastCompletedAt: asDay(-5),
            },
            { asset: assetPath },
          );
        let truck = (name: string) =>
          record('asset', 'Asset', {
            name,
            primaryMeterValue: 4600,
            primaryMeterUnit: 'h',
            nextDueLabel: 'saved long ago',
          });
        await setupAcceptanceTestRealm({
          realmURL,
          mockMatrixUtils,
          contents: {
            ...SYSTEM_CARD_FIXTURE_CONTENTS,
            'AssetMaintenanceApp/main.json': app(),
            'Asset/meter-only.json': truck('Meter only'),
            'Asset/over-meter.json': truck('Over its meter'),
            'Asset/under-meter.json': truck('Under its meter'),
            'Asset/no-plan.json': truck('No plan'),
            'MaintenancePlan/a.json': meterPlan('a', 'Asset/meter-only', 4300),
            'MaintenancePlan/b.json': datedPlan('b', 'Asset/over-meter'),
            'MaintenancePlan/c.json': meterPlan('c', 'Asset/over-meter', 4000),
            'MaintenancePlan/d.json': meterPlan('d', 'Asset/under-meter', 4300),
            'MaintenancePlan/e.json': datedPlan('e', 'Asset/under-meter'),
            // `daySequence` orders the column, so each order has a known place.
            'WorkOrder/unchecked.json': workOrder('Unchecked', 'corrective', {
              daySequence: 1,
              checklist: { items: [{ ...CHECK, result: 'pending' }] },
              labour: [{ hours: 2 }],
            }),
            'WorkOrder/no-labor.json': workOrder('No labor', 'corrective', {
              daySequence: 2,
              checklist: { items: [{ ...CHECK, result: 'pass' }] },
            }),
            'WorkOrder/ready.json': workOrder(
              'Ready',
              'preventive',
              {
                daySequence: 3,
                checklist: { items: [{ ...CHECK, result: 'pass' }] },
                labour: [{ hours: 2 }],
              },
              { plan: 'MaintenancePlan/e', subjectAsset: 'Asset/under-meter' },
            ),
          },
        });
        await open();
      });

      const BOARD = '[data-test-app="asset-maintenance"] [data-kanban-column]';

      function onBoard(title: string): HTMLElement | undefined {
        return [
          ...document.querySelectorAll<HTMLElement>(
            `${BOARD} [data-card-index]`,
          ),
        ].find((el) => el.textContent?.includes(title));
      }

      function columnOf(title: string) {
        return onBoard(title)
          ?.closest('[data-kanban-column]')
          ?.getAttribute('data-kanban-column');
      }

      async function openBoard() {
        await openTab('work');
        await click('[data-test-pretui-segmented-option="board"]');
        await waitUntil(() => onBoard('Ready'), { timeout: 30000 });
      }

      // The board's keyboard drag: grab, two columns right (past On hold),
      // drop.
      async function dropOnCompleted(title: string) {
        for (let key of [' ', 'ArrowRight', 'ArrowRight', ' ']) {
          await triggerKeyEvent(onBoard(title)!, 'keydown', key);
        }
      }

      function saved<T>(path: string): T {
        return getService('store').peek(`${realmURL}${path}`) as unknown as T;
      }

      test('a drop on Completed is refused while the checklist or labor is missing', async function (assert) {
        await openBoard();

        await dropOnCompleted('Unchecked');
        await waitUntil(() => document.querySelector('[data-test-desk-error]'));
        assert
          .dom('[data-test-desk-error]')
          .includesText(
            '1 required checklist item is not resolved. Resolve the checklist on the work order',
          );
        assert.strictEqual(
          saved<WorkOrder>('WorkOrder/unchecked').status,
          'in-progress',
        );
        assert.strictEqual(columnOf('Unchecked'), 'in-progress');

        await dropOnCompleted('No labor');
        await waitUntil(() =>
          document
            .querySelector('[data-test-desk-error]')
            ?.textContent?.includes(
              'No labor is logged. Log labor on the work order',
            ),
        );
        assert.strictEqual(
          saved<WorkOrder>('WorkOrder/no-labor').status,
          'in-progress',
        );
        assert.strictEqual(columnOf('No labor'), 'in-progress');
      });

      test('a drop on Completed completes a ready order and advances its plan', async function (assert) {
        await openBoard();
        await dropOnCompleted('Ready');
        await waitUntil(() => columnOf('Ready') === 'completed', {
          timeout: 30000,
        });
        assert.dom('[data-test-desk-error]').doesNotExist();
        assert.ok(saved<WorkOrder>('WorkOrder/ready').completedAt);

        let today = dayKey(new Date());
        let planDay = () => {
          let day = saved<MaintenancePlan>('MaintenancePlan/e').lastCompletedAt;
          return day ? dayKey(new Date(day)) : undefined;
        };
        await waitUntil(() => planDay() === today, { timeout: 30000 });
        assert.strictEqual(planDay(), today, 'the plan starts over from today');
      });

      test('the kind filter applies to the board', async function (assert) {
        await openBoard();
        assert.ok(onBoard('Unchecked'), 'every kind shows at first');

        await click('[data-test-pretui-segmented-option="preventive"]');
        assert.ok(onBoard('Ready'), 'the preventive order stays');
        assert.notOk(
          onBoard('Unchecked'),
          'the corrective one is filtered out',
        );
      });

      test('an asset takes its next due line from a meter plan too', async function (assert) {
        await openTab('assets');
        let due = (name: string) =>
          document.querySelector(`[data-test-next-due="${name}"]`)
            ?.textContent ?? '';
        await waitUntil(() => due('Meter only').includes('200 h left'), {
          timeout: 30000,
        });

        assert.true(due('Meter only').includes('200 h left'), 'its only plan');
        assert.true(
          due('Over its meter').includes('100 h over'),
          'a plan over its meter comes before a later date',
        );
        assert.true(
          due('Under its meter').includes('due in 5 d'),
          'a dated plan comes before a meter that has hours left',
        );
        assert.true(
          due('No plan').includes('saved long ago'),
          'no plan leaves the saved line',
        );
      });
    });
  });
}
