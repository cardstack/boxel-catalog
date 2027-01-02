import {
  click,
  fillIn,
  settled,
  triggerEvent,
  waitUntil,
} from '@ember/test-helpers';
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
const realmURL = 'http://test-realm/flywheel/';
const flywheel = `${catalogRealmURL}flywheel/`;
const USER = '@testuser:localhost';

function instance(
  module: string,
  name: string,
  attributes: Record<string, unknown> = {},
) {
  return {
    data: {
      type: 'card',
      attributes,
      meta: { adoptsFrom: { module: `${flywheel}${module}`, name } },
    },
  };
}
const home = {
  'FlywheelApp/home.json': instance('app', 'FlywheelApp', { title: 'Test' }),
};

export function runTests() {
  module('Acceptance | Catalog | apps - flywheel', function (hooks) {
    setupApplicationTest(hooks);
    setupLocalIndexing(hooks);
    setupOnSave(hooks);

    let mockMatrixUtils = setupMockMatrix(hooks, {
      loggedInAs: USER,
      activeRealms: [realmURL],
    });

    hooks.beforeEach(function () {
      mockMatrixUtils.createAndJoinRoom({ sender: USER, name: 'room-test' });
      setupUserSubscription();
      setupAuthEndpoints();
      // The app opens on the section it last showed.
      window.localStorage.setItem('flywheel.section', 'channels');
    });
    hooks.afterEach(function () {
      window.localStorage.removeItem('flywheel.section');
      window.localStorage.removeItem('flywheel.views');
    });

    let adapter: any;
    async function setupRealm(contents: Record<string, unknown>) {
      ({ adapter } = await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: { ...SYSTEM_CARD_FIXTURE_CONTENTS, ...contents } as any,
      }));
    }
    const open = (id: string) =>
      visitOperatorMode({
        stacks: [[{ id: `${realmURL}${id}`, format: 'isolated' }]],
      });
    const stored = async (path: string) =>
      JSON.parse((await adapter.openFile(`${path}.json`)).content as string)
        .data.attributes;

    const find = (selector: string) =>
      document.querySelector<HTMLElement>(selector);
    const until = (check: () => unknown, timeoutMessage: string) =>
      waitUntil(() => Boolean(check()), { timeout: 20000, timeoutMessage });

    /** Sees each request body to `path`; may answer it in the realm's place. */
    function intercept(
      path: string,
      answer: (body: string) => Response | null | void,
    ) {
      getService('network').mount(
        async (request: Request) =>
          request.url.includes(path)
            ? (answer(await request.clone().text()) ?? null)
            : null,
        { prepend: true },
      );
    }

    test('a blank keeps its input while it is typed in, then saves', async function (assert) {
      await setupRealm({
        'PostDraft/one.json': instance('plan', 'PostDraft', {
          text: 'Made in [[fill: how long]] flat.',
          status: 'Drafting',
        }),
      });
      await open('PostDraft/one');
      let blank = '[data-test-draft-blank="0"]';
      await until(() => find(blank), 'the blank');
      let input = find(blank) as HTMLInputElement;
      input.focus();
      for (let typed of ['3', '3 days']) {
        input.value = typed;
        await triggerEvent(input, 'input');
        assert.strictEqual(find(blank), input, 'the same input is on the page');
        assert.strictEqual(document.activeElement, input, 'and has focus');
      }
      await triggerEvent(input, 'change');

      assert.strictEqual(
        (await stored('PostDraft/one')).text,
        'Made in 3 days flat.',
      );
    });

    test('Approve sends the copy on the page, in one request', async function (assert) {
      await setupRealm({
        'PostDraft/one.json': instance('plan', 'PostDraft', {
          text: 'Ship it.',
          status: 'Needs review',
        }),
      });
      await open('PostDraft/one');
      // An acceptance test's realm can't tell who is calling, which `approve` records, so the
      // request is answered here. flywheel-operations.test.gts covers what the realm does with it.
      let sent: any[] = [];
      intercept('_operations', (body) => {
        sent.push(...JSON.parse(body)['boxel:operations']);
        return new Response(
          JSON.stringify({
            errors: [{ status: 403, title: 'Refused', detail: 'Refused' }],
          }),
          {
            status: 403,
            headers: { 'content-type': 'application/vnd.api+json' },
          },
        );
      });
      await until(() => find('[data-test-draft-approve]'), 'Approve');
      await click('[data-test-draft-approve]');

      assert.deepEqual(
        sent.map((e) => [e['boxel:name'], e.data.text, e.data.seen]),
        [['approve', 'Ship it.', 'Ship it.']],
      );
    });

    test("a note alone does not undo someone's newer rank", async function (assert) {
      await setupRealm({
        'Conversation/talk.json': instance('research', 'Conversation', {
          name: 'Talk',
          rank: 1,
          stage: 'Peak',
        }),
      });
      await open('Conversation/talk');
      let rank = () => find('[data-test-revise-rank]') as HTMLInputElement;
      await until(rank, 'the form');
      await fillIn('[data-test-revise-rank]', '3');
      await click('[data-test-revise-save]');

      assert.strictEqual((await stored('Conversation/talk')).rank, 3);

      // Someone else moves it while this card is open.
      let { operations } = await getService(
        'loader-service',
      ).loader.import<any>('@cardstack/base/operations');
      let card = await getService('store').get(`${realmURL}Conversation/talk`);
      await operations(card).revise({ rank: 5, stage: 'Fading', note: '' });
      await until(() => rank().value === '5', 'the form follows the card');

      await fillIn('[data-test-revise-note]', 'Quieter');
      await click('[data-test-revise-save]');

      let { rank: now, stage, revisions } = await stored('Conversation/talk');
      assert.deepEqual([now, stage], [5, 'Fading']);
      assert.strictEqual(revisions[revisions.length - 1].note, 'Quieter');
    });

    const channels = {
      'PromoChannel/a.json': instance('channels', 'PromoChannel', {
        name: 'Quays',
        region: 'Singapore',
      }),
      'PromoChannel/b.json': instance('channels', 'PromoChannel', {
        name: 'Commons',
        region: 'Global',
      }),
      'PromoChannel/c.json': instance('channels', 'PromoChannel', {
        name: 'Nowhere',
      }),
    };
    const shown = () =>
      [...document.querySelectorAll('[data-test-channel]')]
        .map((el) => el.getAttribute('data-test-channel'))
        .sort();

    test('Channels lists every channel under its own region', async function (assert) {
      await setupRealm({ ...home, ...channels });
      await open('FlywheelApp/home');
      await until(() => shown().length === 3, 'all three channels');
      assert.deepEqual(
        [...document.querySelectorAll('[data-test-channel-group]')].map((el) =>
          el.getAttribute('data-test-channel-group'),
        ),
        ['Global', 'Singapore', 'No region set'],
      );
      await fillIn('[data-test-channel-search]', 'singapore');
      await until(() => shown().length === 1, 'one match');
      assert.deepEqual(shown(), ['Quays']);
    });

    test('the Channel finder answers the same search alike', async function (assert) {
      await setupRealm({
        'ChannelFinder/home.json': instance('channels', 'ChannelFinder'),
        ...channels,
      });
      await open('ChannelFinder/home');
      await until(() => shown().length === 3, 'all three channels');
      await fillIn('[data-test-channel-search]', 'singapore');
      await until(() => shown().length === 1, 'one match');
      assert.deepEqual(shown(), ['Quays']);
    });

    test('a small campaign searches each long collection once', async function (assert) {
      // Our posts reads all six, once an account of ours has a post.
      window.localStorage.setItem('flywheel.section', 'posts');
      await setupRealm({
        ...home,
        'Account/ours.json': instance('network', 'Account', {
          handle: 'ours',
          role: 'Company',
        }),
        'PostSample/one.json': instance('research', 'PostSample', {
          authorHandle: 'ours',
          text: 'Hello',
        }),
      });
      let searched: Record<string, Set<string>> = {
        PostSample: new Set(),
        PostReading: new Set(),
        Engager: new Set(),
        ResearchRequest: new Set(),
        PostDraft: new Set(),
        Idea: new Set(),
      };
      intercept('_federated-search', (body) => {
        // A post finds its own readings with a search of its own, by its id.
        if (body.includes('post.id')) return;
        for (let [type, bodies] of Object.entries(searched))
          if (body.includes(`"${type}"`)) bodies.add(body);
      });
      await open('FlywheelApp/home');
      await until(
        () => Object.values(searched).every((bodies) => bodies.size),
        'each collection is searched',
      );
      await settled();
      for (let [type, bodies] of Object.entries(searched))
        assert.strictEqual(bodies.size, 1, type);
    });

    test('what waits behind a full first page is still counted', async function (assert) {
      await setupRealm({
        ...home,
        'PostDraft/late.json': instance('plan', 'PostDraft', {
          text: 'Late',
          status: 'Needs review',
        }),
        'ResearchRequest/late.json': instance('research', 'ResearchRequest', {
          title: 'Late',
          status: 'Needs clarification',
        }),
        'Idea/late.json': instance('plan', 'Idea', {
          quote: 'Late',
          status: 'Heard',
        }),
      });
      // Stands in for 101 cards, none of the first page's needing anyone: the unfiltered search
      // of each type says there are more than it returned.
      intercept('_federated-search', (body) => {
        let waiting = ['PostDraft', 'ResearchRequest', 'Idea'];
        let unfiltered = !body.includes('"in"');
        if (unfiltered && waiting.some((type) => body.includes(`"${type}"`)))
          return new Response(
            JSON.stringify({ data: [], meta: { page: { total: 101 } } }),
            { headers: { 'content-type': 'application/vnd.card+json' } },
          );
        return null;
      });
      await open('FlywheelApp/home');
      await until(
        () => find('[data-test-needs-you]')?.textContent?.trim() === '3',
        'the draft, the question and the idea are counted',
      );
      assert.dom('[data-test-needs-you]').hasText('3');
    });
  });
}
