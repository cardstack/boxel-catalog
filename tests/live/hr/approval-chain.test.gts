import { waitUntil } from '@ember/test-helpers';
import { getService } from '@universal-ember/test-support';
import { module, test } from 'qunit';

import { realmURL as realmSymbol } from '@cardstack/base/card-api';
import { operations } from '@cardstack/base/operations';

import {
  setupLocalIndexing,
  setupIntegrationTestRealm,
  realmConfigCardJSON,
} from '@cardstack/host/tests/helpers';
import { setupMockMatrix } from '@cardstack/host/tests/helpers/mock-matrix';
import { setupRenderingTest } from '@cardstack/host/tests/helpers/setup';

import * as approveChainStep from '../../../cards/hr/commands/approve-chain-step-command';
import { Position } from '../../../cards/hr/position';

// @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
const catalogRealmURL: string = new URL('../../../', import.meta.url).href;

const TEST_USER = '@testuser:localhost';
const OTHER = '@other-approver:localhost';
const OWNER = '@hr-owner:localhost';
const OPENED = '2026-01-02T09:00:00.000Z';
const POLICY_SOURCE = `${catalogRealmURL}cards/hr/RealmPolicy/approvers.json`;

export function runTests() {
  module(
    'Catalog | hr - approval chain decided by its approvers',
    function (hooks) {
      setupRenderingTest(hooks);
      setupLocalIndexing(hooks);

      const realmURL = 'http://test-realm/hr-approvals/';
      const hr = (f: string) => `${catalogRealmURL}cards/hr/${f}`;
      let mockMatrixUtils = setupMockMatrix(hooks, {
        loggedInAs: TEST_USER,
        activeRealms: [realmURL],
        autostart: true,
      });

      // The catalog's own example policy, with its relative type modules read
      // from where it ships.
      async function approversPolicy() {
        let response = await getService('network').fetch(POLICY_SOURCE, {
          headers: { Accept: 'application/vnd.card+source' },
        });
        let doc = await response.json();
        for (let rule of doc.data.attributes.rules) {
          rule.targetType.module = new URL(
            rule.targetType.module,
            POLICY_SOURCE,
          ).href;
        }
        doc.data.meta.adoptsFrom = {
          module: `${catalogRealmURL}realm-policy/realm-policy`,
          name: 'RealmPolicy',
        };
        return doc;
      }

      const employee = (userId: string, name: string) => ({
        data: {
          type: 'card',
          attributes: { userId, name },
          meta: { adoptsFrom: { module: hr('employee'), name: 'Employee' } },
        },
      });
      // Each step's approver, with the steps before `decided` already approved.
      const chainCard = (
        file: string,
        name: string,
        approvers: string[],
        decided = 0,
        extra: Record<string, unknown> = {},
        opened: string[] = [],
      ) => ({
        data: {
          type: 'card',
          attributes: {
            ...extra,
            approvalChain: {
              steps: approvers.map((_, i) => ({
                decision: i < decided ? 'approved' : 'pending',
                ...(opened[i] ? { openedAt: opened[i] } : {}),
              })),
            },
          },
          relationships: Object.fromEntries(
            approvers.map((approver, i) => [
              `approvalChain.steps.${i}.approver`,
              { links: { self: `../Employee/${approver}` } },
            ]),
          ),
          meta: { adoptsFrom: { module: hr(file), name } },
        },
      });
      const position = (approvers: string[], decided = 0) =>
        chainCard('position', 'Position', approvers, decided, {
          jobTitle: 'Engineer',
        });

      // Other's step, delegated to me, with a comment already on it.
      const delegated = () => {
        let doc = position(['other']);
        doc.data.attributes.approvalChain.steps[0] = {
          decision: 'pending',
          comment: 'Please cover for me',
        } as any;
        (doc.data.relationships as any)['approvalChain.steps.0.delegatedTo'] = {
          links: { self: '../Employee/me' },
        };
        return doc;
      };

      async function realm() {
        let { adapter } = await setupIntegrationTestRealm({
          mockMatrixUtils,
          realmURL,
          enforcePermissions: true,
          permissions: {
            [TEST_USER]: ['read'],
            [OTHER]: ['read'],
            [OWNER]: ['read', 'write', 'realm-owner'],
          },
          contents: {
            'realm.json': realmConfigCardJSON({
              name: 'HR',
              policy: `${realmURL}RealmPolicy/approvers`,
            }),
            'RealmPolicy/approvers.json': await approversPolicy(),
            'Employee/me.json': employee(TEST_USER, 'Me'),
            'Employee/other.json': employee(OTHER, 'Other'),
            'Position/mine-first.json': position(['me', 'other']),
            'Position/theirs.json': position(['other']),
            // Stored with my step already decided: a card a role user just wrote
            // can fail to reindex in this in-browser realm, which would leave
            // its operations unresolvable.
            'Position/mine-done.json': position(['me', 'other'], 1),
            'Position/delegated.json': delegated(),
            'Offer/mine-first.json': chainCard('offer', 'Offer', [
              'me',
              'other',
            ]),
            'PtoRequest/mine-first.json': chainCard(
              'pto-request',
              'PtoRequest',
              ['me', 'other'],
            ),
            'Position/mine-last.json': position(['me']),
            'Position/mine-reject.json': position(['me', 'other']),
            // Step 1 already open, as a chain stamped whole when created has it.
            'Position/mine-open-next.json': chainCard(
              'position',
              'Position',
              ['me', 'other'],
              0,
              { jobTitle: 'Engineer' },
              [OPENED, OPENED],
            ),
            // As Award RFQ builds a PO chain: only step 0 is open.
            'Position/mine-awarded.json': chainCard(
              'position',
              'Position',
              ['me', 'other'],
              0,
              { jobTitle: 'Engineer' },
              [OPENED],
            ),
          },
        });
        await getService('realm').login(realmURL);
        getService('operations');
        return adapter;
      }

      const ops = (path: string) => {
        let card = new Position({ id: `${realmURL}${path}` });
        Object.defineProperty(card, realmSymbol, { value: new URL(realmURL) });
        return operations(card) as any;
      };
      const steps = async (adapter: any, path: string) =>
        JSON.parse(String((await adapter.openFile(`${path}.json`))?.content))
          .data.attributes.approvalChain.steps;

      // A first call can meet the realm before it has read the card's
      // definition, which answers unknown-operation and writes nothing.
      async function refused(
        assert: Assert,
        call: () => Promise<unknown>,
        what: string,
        code?: string,
      ) {
        let error: any;
        for (let i = 0; i < 5; i++) {
          error = undefined;
          try {
            await call();
          } catch (e) {
            error = e;
          }
          if (error?.code !== 'unknown-operation') break;
          await new Promise((r) => setTimeout(r, 1000));
        }
        assert.ok(error, `${what} is refused`);
        let detail = `${what}: ${error?.code ?? ''} ${error?.detail ?? error?.message ?? ''}`;
        if (code) {
          assert.strictEqual(error?.code, code, detail);
        } else {
          assert.strictEqual(error?.status, 403, detail);
        }
      }

      // What ApproveChainStepCommand sends: the approval and, when there is a
      // closed next step, its opening, landing together or not at all.
      const approveAndOpen = async (
        adapter: any,
        path: string,
        stepIndex: number,
      ) => {
        let stored = await steps(adapter, path);
        return ops(path).atomic((b: any) => {
          b.decideStep({ stepIndex, decision: 'approved' });
          if (approveChainStep.opensNextStep(stored, stepIndex, 'approved')) {
            b.openNextStep({ stepIndex });
          }
        });
      };

      test('approving a step opens the next one on every card that shares the chain', async function (assert) {
        let adapter = await realm();

        for (let path of [
          'Position/mine-first',
          'Offer/mine-first',
          'PtoRequest/mine-first',
        ]) {
          await refused(
            assert,
            () => ops(path).decideStep({ stepIndex: 1, decision: 'approved' }),
            `${path}: deciding step 1 first`,
            'assertion-failed',
          );
          let before = await steps(adapter, path);
          assert.notOk(before[1].openedAt, `${path}: step 1 is not open yet`);

          await approveAndOpen(adapter, path, 0);
          let [first, next] = await steps(adapter, path);
          assert.ok(first.decidedAt, `${path}: step 0 is stamped`);
          assert.strictEqual(first.decision, 'approved', `${path}: approved`);
          assert.ok(next.openedAt, `${path}: step 1 is open`);
          assert.notOk(next.decidedAt, `${path}: step 1 is still undecided`);
        }
      });

      test('nothing opens after the last approval or after a rejection', async function (assert) {
        let adapter = await realm();

        // With no step to open, openNextStep refuses the batch whole, so the
        // step stays pending and no step is added.
        await refused(
          assert,
          () =>
            ops('Position/mine-last').atomic((b: any) => {
              b.decideStep({ stepIndex: 0, decision: 'approved' });
              b.openNextStep({ stepIndex: 0 });
            }),
          'opening a step after the last one',
          'assertion-failed',
        );
        assert.strictEqual(
          (await steps(adapter, 'Position/mine-last'))[0].decision,
          'pending',
          'the refused batch wrote nothing',
        );
        // The command never sends it there, so the last approval goes through.
        await approveAndOpen(adapter, 'Position/mine-last', 0);
        let last = await steps(adapter, 'Position/mine-last');
        assert.strictEqual(last.length, 1, 'no step is added past the last');
        assert.strictEqual(last[0].decision, 'approved');

        // A step that is not approved opens nothing, and a rejection stamps
        // nothing on the next step.
        await refused(
          assert,
          () => ops('Position/mine-reject').openNextStep({ stepIndex: 0 }),
          'opening after a step that is still pending',
          'assertion-failed',
        );
        await ops('Position/mine-reject').decideStep({
          stepIndex: 0,
          decision: 'rejected',
        });
        let rejected = await steps(adapter, 'Position/mine-reject');
        assert.strictEqual(rejected[0].decision, 'rejected');
        assert.notOk(rejected[1].openedAt, 'a rejection opens nothing');
      });

      test('approving still works when the next step is already open', async function (assert) {
        let adapter = await realm();

        await approveAndOpen(adapter, 'Position/mine-open-next', 0);
        let [first, next] = await steps(adapter, 'Position/mine-open-next');
        assert.strictEqual(first.decision, 'approved', 'the approval lands');
        assert.strictEqual(next.openedAt, OPENED, 'its clock is not restarted');
      });

      test('a chain with only its first step open opens the second on approval', async function (assert) {
        let adapter = await realm();

        let before = await steps(adapter, 'Position/mine-awarded');
        assert.strictEqual(before[0].openedAt, OPENED, 'step 0 starts open');
        assert.notOk(before[1].openedAt, 'step 1 is not open yet');

        await approveAndOpen(adapter, 'Position/mine-awarded', 0);
        let [first, next] = await steps(adapter, 'Position/mine-awarded');
        assert.strictEqual(first.decision, 'approved');
        assert.ok(next.openedAt, 'step 1 opens when step 0 is approved');
        assert.notStrictEqual(
          next.openedAt,
          OPENED,
          'at the approval, not before',
        );
      });

      test("only the current step's approver decides it", async function (assert) {
        let adapter = await realm();

        await refused(
          assert,
          () =>
            ops('Position/theirs').decideStep({
              stepIndex: 0,
              decision: 'approved',
            }),
          "approving someone else's step",
        );
        assert.strictEqual(
          (await steps(adapter, 'Position/theirs'))[0].decision,
          'pending',
          "the other approver's step is still pending",
        );

        let capabilities = getService('capabilities' as never) as any;
        let theirs = `${realmURL}Position/theirs`;
        await waitUntil(
          () => capabilities.canInvoke('decideStep', theirs) !== undefined,
          { timeout: 10000 },
        );
        assert.false(
          capabilities.canInvoke('decideStep', theirs),
          'the decide buttons hide on the same answer',
        );

        let mine = `${realmURL}Position/mine-first`;
        await waitUntil(
          () => capabilities.canInvoke('decideStep', mine) !== undefined,
          { timeout: 10000 },
        );
        assert.true(
          capabilities.canInvoke('decideStep', mine),
          'the approver of the current step sees the buttons',
        );

        // Admitted as step 0's approver, but the realm writes only the
        // current step, so the next person's step is out of reach.
        await refused(
          assert,
          () =>
            ops('Position/mine-first').decideStep({
              stepIndex: 1,
              decision: 'approved',
            }),
          'deciding a later step through my own',
          'assertion-failed',
        );
        assert.deepEqual(
          (await steps(adapter, 'Position/mine-first')).map(
            (s: any) => s.decision,
          ),
          ['pending', 'pending'],
          'neither step was decided',
        );

        await ops('Position/mine-first').decideStep({
          stepIndex: 0,
          decision: 'approved',
          comment: 'Looks right',
        });
        let decided = await steps(adapter, 'Position/mine-first');
        assert.strictEqual(decided[0].decision, 'approved');
        assert.strictEqual(decided[0].comment, 'Looks right');
        assert.ok(decided[0].decidedAt, 'the realm stamps the time');

        // The person a step is delegated to decides it, and leaving the
        // comment out keeps the one already there.
        await ops('Position/delegated').decideStep({
          stepIndex: 0,
          decision: 'rejected',
        });
        let delegatedStep = (await steps(adapter, 'Position/delegated'))[0];
        assert.strictEqual(delegatedStep.decision, 'rejected');
        assert.strictEqual(delegatedStep.comment, 'Please cover for me');

        await refused(
          assert,
          () =>
            ops('Position/mine-done').decideStep({
              stepIndex: 1,
              decision: 'approved',
            }),
          "approving the next step after mine, which is someone else's",
        );
        assert.strictEqual(
          (await steps(adapter, 'Position/mine-done'))[1].decision,
          'pending',
          'the next step is still pending',
        );
      });
    },
  );
  // `boxel run-command` serializes the command's input and result, and a card
  // class that its module doesn't export has no identity to serialize under.
  module('Catalog | hr - approve-chain-step command', function () {
    test('exports its input and result cards so run-command can serialize them', function (assert) {
      assert.strictEqual(
        typeof approveChainStep.ApproveChainStepInput,
        'function',
        'input card is exported',
      );
      assert.strictEqual(
        typeof approveChainStep.ApproveChainStepResult,
        'function',
        'result card is exported',
      );
    });
  });
}
