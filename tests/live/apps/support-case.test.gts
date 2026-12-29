import { click, triggerKeyEvent, waitUntil } from '@ember/test-helpers';
import { getService } from '@universal-ember/test-support';
import { module, test } from 'qunit';

import {
  setupLocalIndexing,
  setupOnSave,
  setupAuthEndpoints,
  setupUserSubscription,
  setupRealmServerEndpoints,
  setupAcceptanceTestRealm,
  SYSTEM_CARD_FIXTURE_CONTENTS,
  visitOperatorMode,
} from '@cardstack/host/tests/helpers';
import { setupMockMatrix } from '@cardstack/host/tests/helpers/mock-matrix';
import { setupApplicationTest } from '@cardstack/host/tests/helpers/setup';

import type { Case } from '../../../cards/service-desk/case';
import type { Escalation } from '../../../cards/service-desk/escalation';

// @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
const catalogRealmURL: string = new URL('../../../', import.meta.url).href;
const realmURL = 'http://test-realm/support-case/';
const appModule = `${catalogRealmURL}cards/support-case/support-case-app`;
const caseModule = `${catalogRealmURL}cards/service-desk/case`;

function app() {
  return {
    data: {
      type: 'card',
      attributes: {
        appName: 'Support Ops',
        cardInfo: { name: 'Support Ops Desk' },
      },
      meta: { adoptsFrom: { module: appModule, name: 'SupportCaseApp' } },
    },
  };
}

function supportCase(subject: string, status: string) {
  return {
    data: {
      type: 'card',
      attributes: { subject, status, severity: 'high' },
      meta: { adoptsFrom: { module: caseModule, name: 'Case' } },
    },
  };
}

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
        adoptsFrom: { module: `${catalogRealmURL}cards/${module}`, name },
      },
    },
  };
}

// Pret UI's Stat has no hook on its value, so read the element after its label.
function openCasesTile(count: number): boolean {
  let value = document
    .querySelector(
      '[data-test-app="support-case"] [data-test-stat="Open cases"] [data-test-pretui-stat-label]',
    )
    ?.nextElementSibling?.textContent?.trim();
  return value === String(count);
}

export function runTests() {
  module('Acceptance | Catalog | apps - support case', function (hooks) {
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
          [{ id: `${realmURL}SupportCaseApp/main`, format: 'isolated' }],
        ],
      });
      await waitUntil(
        () => Boolean(document.querySelector('[data-test-app="support-case"]')),
        {
          timeout: 30000,
        },
      );
    }

    test('it counts the sample cases on the command center wall', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'SupportCaseApp/main.json': app(),
          'Case/login.json': supportCase('Login page times out', 'open'),
          'Case/export.json': supportCase(
            'Export drops the last row',
            'resolved',
          ),
        },
      });
      await open();
      await waitUntil(() => Boolean(openCasesTile(1)), { timeout: 30000 });

      assert.ok(openCasesTile(1), 'only the unresolved case counts as open');
      assert.ok(
        document
          .querySelector('[data-test-setup-banner]')
          ?.textContent?.includes('Setup is not finished'),
        'a desk with no completed setup says so',
      );
    });

    test('it renders an empty realm with a zero wall', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'SupportCaseApp/main.json': app(),
        },
      });
      await open();
      await waitUntil(() => Boolean(openCasesTile(0)), { timeout: 30000 });

      assert.ok(openCasesTile(0), 'the wall counts no open cases');
    });

    module('operator actions', function (hooks) {
      // What the copilot sent out, one entry per request.
      let sent: string[] = [];

      setupRealmServerEndpoints(hooks, [
        {
          route: '_request-forward',
          getResponse: async (req: Request) => {
            sent.push(await req.text());
            return new Response(
              JSON.stringify({
                choices: [
                  { message: { content: 'We are on it.\nCITATIONS: none' } },
                ],
              }),
              { headers: { 'Content-Type': 'application/json' } },
            );
          },
        },
      ]);

      hooks.beforeEach(async function () {
        sent = [];
        let now = Date.now();
        await setupAcceptanceTestRealm({
          realmURL,
          mockMatrixUtils,
          contents: {
            ...SYSTEM_CARD_FIXTURE_CONTENTS,
            'SupportCaseApp/main.json': record(
              'support-case/support-case-app',
              'SupportCaseApp',
              { appName: 'Support Ops' },
              { operator: 'Employee/olive', defaultWorkflow: 'Workflow/flow' },
            ),
            'Employee/olive.json': record('hr/employee', 'Employee', {
              name: 'Olive Operator',
            }),
            'Employee/omar.json': record('hr/employee', 'Employee', {
              name: 'Omar Offduty',
            }),
            'Role/lead.json': record(
              'service-desk/role',
              'Role',
              { name: 'Ops Lead' },
              {
                'members.0': 'Employee/olive',
                'members.1': 'Employee/omar',
                onDuty: 'Employee/olive',
              },
            ),
            'Workflow/flow.json': record('service-desk/workflow', 'Workflow', {
              name: 'Flow',
              states: [
                { key: 'audit', label: 'Audit', kind: 'working' },
                { key: 'working', label: 'Working', kind: 'working' },
                { key: 'resolved', label: 'Resolved', kind: 'terminal' },
              ],
              transitions: [
                {
                  from: 'working',
                  to: 'audit',
                  guard: 'requires-role',
                  guardRoleName: 'Auditor',
                },
                {
                  from: 'working',
                  to: 'resolved',
                  guard: 'requires-role',
                  guardRoleName: 'Ops Lead',
                },
              ],
            }),
            'Case/login.json': record('service-desk/case', 'Case', {
              subject: 'Login page times out',
              problemStatement: 'Sign-in hangs after the password step',
              status: 'open',
              severity: 'high',
              workflowState: { key: 'working', label: 'Working' },
            }),
            'Sla/login.json': record(
              'service-desk/sla',
              'Sla',
              {
                timers: [
                  {
                    kind: 'resolution',
                    targetMinutes: 60,
                    startedAt: new Date(now - 1_800_000).toISOString(),
                    deadlineAt: new Date(now + 1_800_000).toISOString(),
                  },
                ],
              },
              { subject: 'Case/login' },
            ),
            'CustomerReply/in.json': record(
              'service-desk/customer-reply',
              'CustomerReply',
              {
                direction: 'inbound',
                channel: 'email',
                fromAddress: 'pat@customer.example',
                body: 'It still times out',
                sentAt: new Date(now - 900_000).toISOString(),
              },
              { case: 'Case/login' },
            ),
            'CustomerReply/out.json': record(
              'service-desk/customer-reply',
              'CustomerReply',
              {
                direction: 'outbound',
                channel: 'email',
                body: 'We are reading the logs',
                sentAt: new Date(now - 600_000).toISOString(),
              },
              { case: 'Case/login', author: 'Employee/omar' },
            ),
            'Escalation/login.json': record(
              'service-desk/escalation',
              'Escalation',
              {
                fromLevel: { key: 'L1' },
                toLevel: { key: 'L2', ackTargetMinutes: 15 },
                reason: 'sla-risk',
                raisedAt: new Date(now).toISOString(),
                status: 'open',
              },
              { subject: 'Case/login' },
            ),
          },
        });
        await open();
      });

      const ACKNOWLEDGE = `[data-test-acknowledge="${realmURL}Escalation/login"]`;

      function text(selector: string): string {
        return document.querySelector(selector)?.textContent ?? '';
      }

      async function shown(selector: string) {
        await waitUntil(() => Boolean(document.querySelector(selector)), {
          timeout: 30000,
        });
        return document.querySelector(selector) as HTMLElement;
      }

      function saved<T>(path: string): T {
        return getService('store').peek(`${realmURL}${path}`) as unknown as T;
      }

      test('the wall counts the people on duty, not everyone in a role', async function (assert) {
        await waitUntil(
          () => text('[data-test-desk-subtitle]').includes('on duty'),
          { timeout: 30000 },
        );
        await shown(ACKNOWLEDGE);
        assert
          .dom('[data-test-desk-subtitle]')
          .includesText('1 agent on duty', 'two members, one on duty');
      });

      test("the operator's roles decide a guarded board move", async function (assert) {
        await click('[data-test-app="support-case"] [data-test-tab="board"]');
        let card = '[data-kanban-column="working"] [data-card-index="0"]';
        let state = () => saved<Case>('Case/login').workflowState?.key;
        // The board's keyboard drag: grab, one column over, drop.
        let move = async (arrow: string) => {
          let el = await shown(card);
          for (let key of [' ', arrow, ' ']) {
            await triggerKeyEvent(el, 'keydown', key);
          }
        };

        await move('ArrowLeft');
        await waitUntil(
          () =>
            [...document.querySelectorAll('[data-test-pretui-alert]')].some(
              (el) => el.textContent?.includes('requires the Auditor role'),
            ),
          { timeout: 30000 },
        );
        assert.strictEqual(state(), 'working', 'a role they lack refuses it');

        await move('ArrowRight');
        await waitUntil(() => state() === 'resolved', { timeout: 30000 });
        assert.strictEqual(state(), 'resolved', 'a role they hold allows it');
      });

      test('acknowledging an escalation someone already took leaves their name on it', async function (assert) {
        let button = await shown(ACKNOWLEDGE);
        let escalation = saved<Escalation>('Escalation/login');
        // Someone else's acknowledgement lands while the row is still drawn.
        (escalation as any).status = 'acknowledged';
        escalation.acknowledgedByName = 'Omar Offduty';
        button.click();
        await waitUntil(() =>
          text('[data-test-desk-note]').includes('already acknowledged'),
        );
        assert.strictEqual(escalation.acknowledgedByName, 'Omar Offduty');
        assert.notOk(escalation.acknowledgedAt, 'the time is not restamped');
      });

      test('an acknowledgement that fails to save is taken back', async function (assert) {
        await shown(ACKNOWLEDGE);
        let escalation = saved<Escalation>('Escalation/login');
        let { virtualNetwork } = getService('network');
        let refuseWrite = async (request: Request) =>
          request.method === 'PATCH' &&
          request.url === `${realmURL}Escalation/login`
            ? new Response(
                JSON.stringify({ errors: [{ detail: 'write refused' }] }),
                { status: 500 },
              )
            : null;
        virtualNetwork.mount(refuseWrite, { prepend: true });
        try {
          await click(ACKNOWLEDGE);
          await waitUntil(() => text('[data-test-desk-note]').trim());
          assert
            .dom('[data-test-desk-note]')
            .doesNotIncludeText('acknowledged by');
          assert.strictEqual(escalation.status, 'open');
          assert.notOk(escalation.acknowledgedByName);
          assert.notOk(escalation.acknowledgedAt);
        } finally {
          virtualNetwork.unmount(refuseWrite);
        }

        await shown(ACKNOWLEDGE);
        await click(ACKNOWLEDGE);
        await waitUntil(() => escalation.status === 'acknowledged');
        assert.strictEqual(escalation.acknowledgedByName, 'Olive Operator');
      });

      test('the copilot sends the thread without the customer address or an agent name', async function (assert) {
        await click('[data-test-app="support-case"] [data-test-tab="cases"]');
        let draft = `[data-test-draft-for="${realmURL}Case/login"]`;
        await shown(draft);
        await click(draft);
        await shown('[data-test-copilot-draft]');

        assert.dom('[data-test-copilot-draft]').hasText('We are on it.');
        assert.strictEqual(sent.length, 1, 'one request leaves');
        for (let expected of [
          'Sign-in hangs after the password step',
          'It still times out',
          'We are reading the logs',
        ]) {
          assert.true(sent[0]!.includes(expected), `sends "${expected}"`);
        }
        for (let withheld of [
          'pat@customer.example',
          'Omar Offduty',
          'Olive Operator',
        ]) {
          assert.false(sent[0]!.includes(withheld), `withholds "${withheld}"`);
        }
      });
    });
  });
}
