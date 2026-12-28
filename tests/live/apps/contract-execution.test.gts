import { click, fillIn, waitUntil } from '@ember/test-helpers';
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

import { termEnded } from '../../../cards/contract-execution/contract-execution-data';

// @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
const catalogRealmURL: string = new URL('../../../', import.meta.url).href;
const realmURL = 'http://test-realm/contract-execution/';
const appModule = `${catalogRealmURL}cards/contract-execution/contract-execution-app`;
const contractModule = `${catalogRealmURL}cards/legal/contract`;
const employeeModule = `${catalogRealmURL}cards/hr/employee`;
const signatoryModule = `${catalogRealmURL}cards/legal/signatory`;
const hr = `${catalogRealmURL}cards/hr/`;

function app() {
  return {
    data: {
      type: 'card',
      attributes: { practiceName: 'Example Legal' },
      meta: { adoptsFrom: { module: appModule, name: 'ContractExecutionApp' } },
    },
  };
}

function employee(name: string) {
  return {
    data: {
      type: 'card',
      attributes: { name },
      meta: { adoptsFrom: { module: employeeModule, name: 'Employee' } },
    },
  };
}

function contract(
  title: string,
  status: string,
  steps: { decision: string; approver?: string; opened?: boolean }[] = [],
) {
  let relationships: Record<string, unknown> = {};
  steps.forEach((step, i) => {
    if (step.approver) {
      relationships[`approvalChain.steps.${i}.approver`] = {
        links: { self: `${realmURL}${step.approver}` },
      };
    }
  });
  return {
    data: {
      type: 'card',
      attributes: {
        title,
        status,
        contractNumber: 'TEST-0001',
        startDate: '2026-01-01',
        endDate: '2027-01-01',
        approvalChain: steps.length
          ? {
              startedAt: '2026-01-02T09:00:00.000Z',
              steps: steps.map((step) => ({
                decision: step.decision,
                openedAt:
                  step.opened === false ? null : '2026-01-02T09:00:00.000Z',
              })),
            }
          : null,
      },
      relationships,
      meta: { adoptsFrom: { module: contractModule, name: 'Contract' } },
    },
  };
}

function appText(): string {
  return (
    document.querySelector('[data-test-app="contract-execution"]')
      ?.textContent ?? ''
  );
}

async function openTab(id: string) {
  let tab = document.querySelector(
    `[data-test-app="contract-execution"] [data-test-tab="${id}"]`,
  );
  if (!tab) {
    throw new Error(`no ${id} tab`);
  }
  await click(tab);
}

function buttonNamed(text: string): HTMLButtonElement | undefined {
  return [
    ...document.querySelectorAll<HTMLButtonElement>(
      '[data-test-app="contract-execution"] button',
    ),
  ].find((b) => b.textContent?.trim() === text);
}

// A calendar day relative to today, as a DateField holds it: local midnight.
function day(offset: number): Date {
  let now = new Date();
  return new Date(now.getFullYear(), now.getMonth(), now.getDate() + offset);
}

export function runTests() {
  module('Catalog | contract execution - termEnded', function () {
    test('a term ends the day after its end date', function (assert) {
      assert.true(termEnded({ endDate: day(-1) }), 'ended yesterday');
      assert.false(termEnded({ endDate: day(0) }), 'today is the last day');
      assert.false(termEnded({ endDate: day(1) }), 'ends tomorrow');
      assert.false(termEnded({}), 'no end date');
    });

    test('an auto-renewing term does not end', function (assert) {
      assert.false(termEnded({ endDate: day(-1), autoRenews: true }));
      assert.false(
        termEnded({ effectivePeriod: { endDate: day(-1), autoRenews: true } }),
      );
    });

    test('the effective period is read before the flat end date', function (assert) {
      assert.true(termEnded({ effectivePeriod: { endDate: day(-1) } }));
      assert.false(
        termEnded({
          endDate: day(-1),
          effectivePeriod: { endDate: day(1), autoRenews: false },
        }),
      );
    });
  });

  module('Acceptance | Catalog | apps - contract execution', function (hooks) {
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
          [{ id: `${realmURL}ContractExecutionApp/main`, format: 'isolated' }],
        ],
      });
      await waitUntil(
        () =>
          Boolean(
            document.querySelector(
              '[data-test-app="contract-execution"] [data-test-tab]',
            ),
          ),
        { timeout: 30000 },
      );
    }

    test('it lists the sample contracts in the workspace picker', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'ContractExecutionApp/main.json': app(),
          'Contract/example-msa.json': contract(
            'Example Co — Master Services Agreement',
            'draft',
          ),
        },
      });
      await open();

      await openTab('workspace');
      await waitUntil(() => document.querySelector('[data-test-pick-row]'), {
        timeout: 30000,
      });
      let rows = [...document.querySelectorAll('[data-test-pick-row]')];
      assert.strictEqual(rows.length, 1, 'the picker lists the one contract');
      assert.ok(
        rows[0]?.textContent?.includes(
          'Example Co — Master Services Agreement',
        ),
        'the row names the sample contract',
      );
    });

    test('it renders an empty realm without contracts', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'ContractExecutionApp/main.json': app(),
        },
      });
      await open();
      await openTab('workspace');
      await waitUntil(
        () => document.querySelector('[data-test-empty="workspace"]'),
        { timeout: 30000 },
      );

      assert.strictEqual(
        document.querySelectorAll('[data-test-pick-row]').length,
        0,
        'the picker shows its empty state once the query has answered',
      );
    });

    test('approving the open step moves the chain and approves the contract', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'ContractExecutionApp/main.json': app(),
          'Employee/approver.json': employee('Example Approver'),
          'Contract/needs-approval.json': contract(
            'Example Co — Order Form',
            'in review',
            [{ decision: 'pending', approver: 'Employee/approver' }],
          ),
        },
      });
      await open();
      await openTab('approvals');
      await waitUntil(() => document.querySelector('[data-test-acting]'), {
        timeout: 30000,
      });
      await fillIn('[data-test-acting]', `${realmURL}Employee/approver`);
      let approve = buttonNamed('Approve');
      assert.ok(approve, 'the decision tray offers Approve');
      await click(approve!);

      let store = getService('store') as any;
      let id = `${realmURL}Contract/needs-approval`;
      await waitUntil(
        async () => (await store.get(id))?.status === 'approved',
        { timeout: 30000 },
      );
      let saved = await store.get(id);
      assert.strictEqual(
        saved.approvalChain.steps[0].decision,
        'approved',
        'the open step is decided',
      );
      assert.strictEqual(
        saved.approvalChain.steps[0].approver?.id,
        `${realmURL}Employee/approver`,
        'the step keeps its approver',
      );
    });

    test('a fully approved contract is signed in the workspace', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'ContractExecutionApp/main.json': app(),
          'Employee/approver.json': employee('Example Approver'),
          'Contract/approved.json': contract(
            'Example Co — Renewal',
            'approved',
            [{ decision: 'approved', approver: 'Employee/approver' }],
          ),
        },
      });
      await open();
      await openTab('repository');
      await waitUntil(() => buttonNamed('Sign in workspace'), {
        timeout: 30000,
      });
      assert.notOk(
        buttonNamed('Mark as signed'),
        'the repository has no direct way to mark a contract signed',
      );
      await click(buttonNamed('Sign in workspace')!);
      await waitUntil(() => buttonNamed('Execute contract'), {
        timeout: 30000,
      });
      assert.ok(
        appText().includes('Example Co — Renewal'),
        'the workspace opens on the contract, where Execute Contract signs it',
      );
    });

    test('a second submission is refused and keeps the chain', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'ContractExecutionApp/main.json': app(),
          'Contract/draft.json': contract('Example Co — Pilot', 'draft'),
        },
      });
      await open();
      await openTab('repository');
      await waitUntil(
        () => buttonNamed('Submit for approval')?.disabled === false,
        { timeout: 30000 },
      );

      // Someone else's submission lands between this row's render and the
      // click, so the button still shows but the contract has a chain.
      let { ApprovalStepField } = (await getService(
        'loader-service',
      ).loader.import(`${hr}approval-step-field`)) as any;
      let saved = (await (getService('store') as any).get(
        `${realmURL}Contract/draft`,
      )) as any;
      let submit = buttonNamed('Submit for approval')!;
      saved.approvalChain.steps = [
        new ApprovalStepField({ decision: 'approved', comment: 'Theirs' }),
      ];
      submit.click(); // not the async helper, which lets the row re-render

      await waitUntil(
        () => document.querySelector('[data-test-submit-problem]'),
        { timeout: 30000, timeoutMessage: 'the refusal is shown' },
      );
      assert
        .dom('[data-test-submit-problem]')
        .includesText('already has an approval chain');
      assert.strictEqual(saved.approvalChain.steps[0].comment, 'Theirs');
    });

    test("a signature line's authority comes from its linked signatory", async function (assert) {
      let signatory = (signingTitle: string, amount: number) => ({
        data: {
          type: 'card',
          attributes: {
            signingTitle,
            isActive: true,
            signatureAuthority: { amount, currency: { code: 'USD' } },
            cardInfo: { name: signingTitle },
          },
          meta: { adoptsFrom: { module: signatoryModule, name: 'Signatory' } },
        },
      });
      let doc = contract('Example Co — Order Form', 'approved');
      Object.assign(doc.data.attributes, {
        value: { amount: 1000, currency: { code: 'USD' } },
        signatureBlocks: [
          {
            signerName: 'Finance Lead',
            signingOrder: 1,
            lineStatus: 'pending',
          },
        ],
      });
      doc.data.relationships['signatureBlocks.0.signatory'] = {
        links: { self: `${realmURL}Signatory/linked` },
      };
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'ContractExecutionApp/main.json': app(),
          'Contract/order.json': doc,
          'Signatory/linked.json': signatory('General Counsel', 5000),
          // Carries the name the line was typed with, but is not its link.
          'Signatory/same-name.json': signatory('Finance Lead', 10),
        },
      });
      await open();
      await openTab('workspace');
      await waitUntil(() => document.querySelector('[data-test-pick-row]'), {
        timeout: 30000,
      });
      await click('[data-test-pick-row] button');
      let authority = () =>
        document
          .querySelector('[data-test-cell="Authority"]')
          ?.textContent?.trim() ?? '';
      await waitUntil(() => authority().includes('5,000'), {
        timeout: 30000,
        timeoutMessage: `authority reads "${authority()}"`,
      });

      assert.ok(authority().includes('5,000'), authority());
      assert.ok(authority().includes('covers'), 'the link covers the value');
    });

    test('the shared approval command decides a contract in order and approves it last', async function (assert) {
      let { adapter } = await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'Employee/approver.json': employee('Example Approver'),
          'Contract/two-steps.json': contract(
            'Example Co — Order Form',
            'in review',
            [
              { decision: 'pending', approver: 'Employee/approver' },
              {
                decision: 'pending',
                approver: 'Employee/approver',
                opened: false,
              },
            ],
          ),
          'Contract/last-step.json': contract(
            'Example Co — Renewal',
            'in review',
            [
              { decision: 'approved', approver: 'Employee/approver' },
              { decision: 'pending', approver: 'Employee/approver' },
            ],
          ),
          'Contract/refused.json': contract('Example Co — Pilot', 'in review', [
            { decision: 'pending', approver: 'Employee/approver' },
          ]),
        },
      });
      await visitOperatorMode({ stacks: [[]] });
      let { ApproveChainStepCommand } = (await getService(
        'loader-service',
      ).loader.import(`${hr}commands/approve-chain-step-command`)) as any;
      let store = getService('store') as any;
      let get = (id: string) => store.get(`${realmURL}Contract/${id}`);
      let decide = async (id: string, stepIndex: number, decision: string) =>
        new ApproveChainStepCommand(
          getService('tool-service').commandContext,
        ).execute({ target: await get(id), stepIndex, decision });
      let stored = async (id: string) =>
        JSON.parse(
          String((await adapter.openFile(`Contract/${id}.json`))?.content),
        ).data.attributes;

      await decide('two-steps', 0, 'approved');
      let halfway = await stored('two-steps');
      assert.strictEqual(halfway.approvalChain.steps[0].decision, 'approved');
      assert.strictEqual(halfway.status, 'in review', 'one approval to go');
      assert.ok(
        halfway.approvalChain.steps[1].openedAt,
        'the next step is opened',
      );

      await decide('last-step', 1, 'approved');
      assert.strictEqual(
        (await stored('last-step')).status,
        'approved',
        'the last approval approves the contract',
      );

      await decide('refused', 0, 'rejected');
      let rejected = await stored('refused');
      assert.strictEqual(rejected.approvalChain.steps[0].decision, 'rejected');
      assert.strictEqual(
        rejected.status,
        'in review',
        'a rejection approves nothing',
      );
    });
  });
}
