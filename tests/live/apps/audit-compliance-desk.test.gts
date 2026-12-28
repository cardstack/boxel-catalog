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
const realmURL = 'http://test-realm/audit-compliance-desk/';
const appModule = `${catalogRealmURL}cards/audit-compliance-desk/audit-compliance-desk`;
const documentModule = `${catalogRealmURL}cards/audit/document`;

function desk() {
  return {
    data: {
      type: 'card',
      attributes: { organisation: 'Northbridge Industries' },
      meta: { adoptsFrom: { module: appModule, name: 'AuditComplianceDesk' } },
    },
  };
}

function documentCard(
  title: string,
  contentHash: string | null,
  kind = 'evidence',
) {
  return {
    data: {
      type: 'card',
      attributes: { title, kind, contentHash },
      meta: { adoptsFrom: { module: documentModule, name: 'Document' } },
    },
  };
}

function deskText(): string {
  return (
    document.querySelector('[data-test-app="audit-compliance-desk"]')
      ?.textContent ?? ''
  );
}

// Pret UI's Stat has no hook on its value, so read the element after its label.
function stat(label: string): string | undefined {
  return document
    .querySelector(`[data-test-stat="${label}"] [data-test-pretui-stat-label]`)
    ?.nextElementSibling?.textContent?.trim();
}

function kindChips(): HTMLInputElement[] {
  return [
    ...document.querySelectorAll<HTMLInputElement>(
      '[data-test-kind-filter] input[type="radio"]',
    ),
  ];
}

function chipLabel(chip: HTMLInputElement): string | undefined {
  return chip.labels?.[0]?.textContent?.trim();
}

export function runTests() {
  module(
    'Acceptance | Catalog | apps - audit compliance desk',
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
            [{ id: `${realmURL}AuditComplianceDesk/main`, format: 'isolated' }],
          ],
        });
        await waitUntil(
          () =>
            Boolean(
              document.querySelector('[data-test-app="audit-compliance-desk"]'),
            ),
          { timeout: 30000 },
        );
      }

      test('it lists the sample documents in the evidence register', async function (assert) {
        await setupAcceptanceTestRealm({
          realmURL,
          mockMatrixUtils,
          contents: {
            ...SYSTEM_CARD_FIXTURE_CONTENTS,
            'AuditComplianceDesk/main.json': desk(),
            'Document/hashed.json': documentCard(
              'Access review Q3',
              'sha256:test0001',
            ),
            'Document/unhashed.json': documentCard(
              'Supplier attestation',
              null,
            ),
          },
        });
        await open();
        await waitUntil(() => deskText().includes('Supplier attestation'), {
          timeout: 30000,
        });

        assert.ok(
          deskText().includes('Access review Q3'),
          'both documents are in the register',
        );
        assert.strictEqual(stat('Documents'), '2', 'the masthead counts them');
        assert.strictEqual(stat('Hashed'), '1', 'one is hashed');
        assert.strictEqual(stat('Not yet hashed'), '1', 'one is not');
      });

      test('the kind filter offers only the kinds the register holds', async function (assert) {
        await setupAcceptanceTestRealm({
          realmURL,
          mockMatrixUtils,
          contents: {
            ...SYSTEM_CARD_FIXTURE_CONTENTS,
            'AuditComplianceDesk/main.json': desk(),
            'Document/evidence.json': documentCard('Access review Q3', null),
            'Document/procedure.json': documentCard(
              'Incident response procedure',
              null,
              'procedure',
            ),
          },
        });
        await open();
        await waitUntil(
          () => document.querySelectorAll('[data-test-document-row]').length,
          { timeout: 30000 },
        );

        assert.deepEqual(
          kindChips().map(chipLabel),
          ['All', 'Procedure', 'Evidence'],
          'a chip for each kind held, and none for an absent kind',
        );

        await click(kindChips().find((c) => chipLabel(c) === 'Procedure')!);
        assert
          .dom('[data-test-document-row]')
          .exists({ count: 1 }, 'the chip filters the register');
        assert
          .dom('[data-test-document-row]')
          .includesText('Incident response procedure');
      });

      test('it renders an empty realm with an empty register', async function (assert) {
        await setupAcceptanceTestRealm({
          realmURL,
          mockMatrixUtils,
          contents: {
            ...SYSTEM_CARD_FIXTURE_CONTENTS,
            'AuditComplianceDesk/main.json': desk(),
          },
        });
        await open();
        await waitUntil(
          () =>
            Boolean(document.querySelector('[data-test-empty="documents"]')),
          { timeout: 30000 },
        );

        assert.strictEqual(stat('Documents'), '0', 'the masthead counts none');
      });
    },
  );
}
