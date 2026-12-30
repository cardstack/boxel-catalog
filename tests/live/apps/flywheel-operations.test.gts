import { getService } from '@universal-ember/test-support';
import { module, test } from 'qunit';

import {
  settleRealmRenders,
  setupCardLogs,
  setupIntegrationTestRealm,
  setupLocalIndexing,
  setupRealmCacheTeardown,
  withCachedRealmSetup,
} from '@cardstack/host/tests/helpers';
import { setupMockMatrix } from '@cardstack/host/tests/helpers/mock-matrix';
import { setupRenderingTest } from '@cardstack/host/tests/helpers/setup';

// @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
const catalogRealmURL: string = new URL('../../../', import.meta.url).href;
const realmURL = 'http://test-realm/flywheel-operations/';
const flywheel = `${catalogRealmURL}flywheel/`;
const USER = '@testuser:localhost';

function instance(
  module: string,
  name: string,
  attributes: Record<string, unknown>,
) {
  return {
    data: {
      type: 'card',
      attributes,
      meta: { adoptsFrom: { module: `${flywheel}${module}`, name } },
    },
  };
}

export function runTests() {
  module(
    'Integration | Catalog | apps - flywheel operations',
    function (hooks) {
      setupRenderingTest(hooks);
      setupLocalIndexing(hooks);
      setupRealmCacheTeardown(hooks);

      let mockMatrixUtils = setupMockMatrix(hooks, {
        loggedInAs: USER,
        activeRealms: [realmURL],
        autostart: true,
      });

      let operations: any;
      let adapter: any;
      let hostTransport: unknown;

      setupCardLogs(hooks, async () =>
        getService('loader-service').loader.import('@cardstack/base/card-api'),
      );

      hooks.beforeEach(async function () {
        hostTransport = (globalThis as any)._CARDSTACK_OPERATIONS_TRANSPORT;
        ({ adapter } = await withCachedRealmSetup(() =>
          setupIntegrationTestRealm({
            mockMatrixUtils,
            realmURL,
            // The realm knows who is calling, which `approve` records.
            enforcePermissions: true,
            permissions: { [USER]: ['read', 'write', 'realm-owner'] },
            contents: {
              'PostDraft/one.json': instance('plan', 'PostDraft', {
                text: 'A',
                status: 'Needs review',
              }),
              'Play/hook.json': instance('playbook', 'Play', { name: 'Hook' }),
              'Conversation/talk.json': instance('research', 'Conversation', {
                name: 'Talk',
                rank: 5,
                stage: 'Peak',
              }),
            },
          }),
        ));
        ({ operations } = await getService('loader-service').loader.import<any>(
          '@cardstack/base/operations',
        ));
        await getService('realm').login(realmURL);
        getService('operations');
      });

      hooks.afterEach(function () {
        (globalThis as any)._CARDSTACK_OPERATIONS_TRANSPORT = hostTransport;
      });

      // Each write is followed by the realm's render of what it wrote; the next one waits for it.
      async function invoke(path: string, name: string, payload: unknown) {
        let card = await getService('store').get(`${realmURL}${path}`);
        let result = await operations(card)[name](payload);
        await settleRealmRenders();
        return result;
      }

      async function stored(path: string) {
        let file = await adapter.openFile(`${path}.json`);
        return JSON.parse(file.content as string).data;
      }

      test('an approval of copy that has since changed is refused', async function (assert) {
        await invoke('PostDraft/one', 'revise', { text: 'C', note: null });

        await assert.rejects(
          invoke('PostDraft/one', 'approve', { text: 'A', seen: 'A' }),
          /changed since you read it/,
        );
        let { attributes } = await stored('PostDraft/one');
        assert.strictEqual(attributes.status, 'Needs review');
        assert.strictEqual(attributes.text, 'C', "the newer copy isn't lost");
        assert.notOk(attributes.approvedBy);

        await invoke('PostDraft/one', 'approve', { text: 'C!', seen: 'C' });
        ({ attributes } = await stored('PostDraft/one'));
        assert.strictEqual(attributes.status, 'Approved');
        assert.strictEqual(attributes.text, 'C!', 'with the edit they signed');
        assert.strictEqual(attributes.approvedText, 'C!');
        assert.strictEqual(attributes.approvedBy, USER);
      });

      test('copy edited away from an approval and back needs a new one', async function (assert) {
        await invoke('PostDraft/one', 'approve', { text: 'A', seen: 'A' });
        await invoke('PostDraft/one', 'revise', { text: 'B', note: null });
        await invoke('PostDraft/one', 'revise', { text: 'A', note: null });

        let { PostDraft } = await getService(
          'loader-service',
        ).loader.import<any>(`${flywheel}plan`);
        let { attributes } = await stored('PostDraft/one');
        let { text, status, approvedText, approvedBy } = attributes;
        assert.strictEqual(
          approvedText,
          text,
          'the old approval matches again',
        );
        assert.false(
          new PostDraft({ text, status, approvedText, approvedBy }).isApproved,
          'and still does not count',
        );

        let posted = { url: 'https://x.com/a/status/1' };
        await assert.rejects(invoke('PostDraft/one', 'markPosted', posted));
        await invoke('PostDraft/one', 'approve', { text: 'A', seen: 'A' });
        await invoke('PostDraft/one', 'markPosted', posted);
        ({ attributes } = await stored('PostDraft/one'));
        assert.strictEqual(attributes.status, 'Posted');
      });

      test('a draft is linked by operation', async function (assert) {
        await invoke('PostDraft/one', 'linkPlay', {
          play: `${realmURL}Play/hook`,
        });
        let { relationships } = await stored('PostDraft/one');
        assert.true(relationships.play.links.self.endsWith('Play/hook'));
      });

      test('a revision with no rank or stage keeps the stored ones', async function (assert) {
        await invoke('Conversation/talk', 'revise', {
          rank: null,
          stage: null,
          note: 'Quieter',
        });
        let { attributes } = await stored('Conversation/talk');
        assert.strictEqual(attributes.rank, 5);
        assert.strictEqual(attributes.stage, 'Peak');
        let [revision] = attributes.revisions;
        assert.deepEqual(
          [revision.rank, revision.stage, revision.note],
          [5, 'Peak', 'Quieter'],
        );
      });
    },
  );
}
