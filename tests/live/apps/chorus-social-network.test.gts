import { click, fillIn, settled, waitUntil } from '@ember/test-helpers';
import { getService } from '@universal-ember/test-support';
import { module, test } from 'qunit';

import { realmURL as realmSymbol } from '@cardstack/base/card-api';

import {
  setupLocalIndexing,
  setupOnSave,
  setupAuthEndpoints,
  setupUserSubscription,
  setupAcceptanceTestRealm,
  SYSTEM_CARD_FIXTURE_CONTENTS,
  visitOperatorMode,
} from '@cardstack/host/tests/helpers';
import { setupBaseRealm } from '@cardstack/host/tests/helpers/base-realm';
import { renderCard } from '@cardstack/host/tests/helpers/render-component';
import { setupMockMatrix } from '@cardstack/host/tests/helpers/mock-matrix';
import {
  setupApplicationTest,
  setupRenderingTest,
} from '@cardstack/host/tests/helpers/setup';

import {
  Award,
  Bounty,
  Person,
  Post,
  Profile,
  Reaction,
} from '../../../5f9d11-chorus-social-network/social';

// @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
const catalogRealmURL: string = new URL('../../../', import.meta.url).href;
const realmURL = 'http://test-realm/chorus/';
const social = `${catalogRealmURL}5f9d11-chorus-social-network/social`;
const USER = '@testuser:localhost';
const NETWORK = 'test';

const DAY = '2026-11-02';
const entry = (actor: string, kind: string, minute: number) => ({
  actor,
  actorName: actor,
  actorHue: 1,
  kind,
  at: `${DAY}T10:${String(minute).padStart(2, '0')}:00Z`,
});
const said = (actor: string, text: string, minute: number) => ({
  actor,
  actorName: actor,
  actorHue: 1,
  text,
  at: `${DAY}T11:${String(minute).padStart(2, '0')}:00Z`,
});

function instance(
  name: string,
  attributes: Record<string, unknown>,
  relationships: Record<string, unknown> = {},
) {
  return {
    data: {
      type: 'card',
      attributes: { network: NETWORK, ...attributes },
      relationships,
      meta: { adoptsFrom: { module: social, name } },
    },
  };
}

const post = (
  postId: string,
  authorHandle: string,
  attributes: Record<string, unknown> = {},
) =>
  instance('Post', {
    postId,
    authorHandle,
    authorName: authorHandle,
    body: `Post ${postId}`,
    createdAt: `${DAY}T09:00:00Z`,
    ...attributes,
  });

const home = (feed: string) =>
  instance(
    'SocialHome',
    { viewerHandle: feed },
    { feed: { links: { self: `../Feed/${feed}` } } },
  );
const feed = (viewerHandle: string) =>
  instance('Feed', { viewerHandle, followingHandles: ['ada'] });

// A profile links its posts, so it shows one post without any query.
const profileOfOne = instance(
  'Profile',
  {},
  { 'posts.0': { links: { self: '../Post/one' } } },
);

export function runTests() {
  module('Integration | Catalog | apps - chorus formulas', function (hooks) {
    setupRenderingTest(hooks);
    setupBaseRealm(hooks);

    test("a person's current reaction is their last click", function (assert) {
      let card = new Post({
        authorHandle: 'ada',
        reactions: [
          entry('robin', 'like', 1),
          entry('bob', 'like', 2),
          entry('robin', 'love', 3),
          entry('cal', 'wow', 4),
          entry('cal', '', 5),
        ].map((r) => new Reaction(r)),
      } as any);

      assert.strictEqual(card.reactionCount, 2, 'one each for robin and bob');
      assert.strictEqual(card.likeCount, 1, "robin's like was replaced");
      assert.strictEqual(card.loveCount, 1);
      assert.strictEqual(card.wowCount, 0, "cal's wow was taken back");
      assert.strictEqual(card.engagement, 2);
      assert.deepEqual([...(card.engagedBy as any)], ['bob', 'robin']);
    });

    test('dates typed in other forms are left out of the hours, not fatal', function (assert) {
      let posts = [
        '2026-11-02T18:20:00Z',
        '2026-11-02T18:45:10.123Z',
        '2026-11-02',
        '2026-11-02T18:20:00+01:00',
        'yesterday',
        '',
        undefined,
      ].map(
        (at) =>
          new Post({
            createdAt: at,
            reactions: [
              new Reaction({ actor: 'bob', kind: 'like', at } as any),
            ],
          } as any),
      );
      let profile = new Profile({
        person: new Person({ handle: 'ada', name: 'Ada' } as any),
        posts,
      } as any);

      let busy = (profile.hours as any[]).filter((h) => h.posts || h.reactions);
      assert.deepEqual(
        busy.map((h) => [h.hour, h.posts, h.reactions]),
        [[18, 2, 2]],
        'the two UTC date-times count and the rest are skipped',
      );
      assert.strictEqual(profile.postCount, 7, 'every post still counts');
    });

    test('a click gives way once the card holds it, whatever comes after', async function (assert) {
      let sent: any[] = [];
      let transport = (globalThis as any)._CARDSTACK_OPERATIONS_TRANSPORT;
      (globalThis as any)._CARDSTACK_OPERATIONS_TRANSPORT = {
        defaultWritableRealm: () => undefined,
        // The realm has not answered yet.
        send: (...args: unknown[]) => {
          sent.push(args);
          return new Promise(() => {});
        },
      };
      try {
        let card = new Post({ id: `${realmURL}Post/one` } as any) as any;
        Object.defineProperty(card, realmSymbol, { value: new URL(realmURL) });
        await renderCard(
          getService('loader-service').loader,
          card,
          'embedded' as any,
        );
        let like = '[data-test-react="like"]';
        let love = '[data-test-react="love"]';
        await click(like);
        assert.dom(like).hasAttribute('aria-label', 'Like, 1');
        assert.dom(like).hasAttribute('aria-pressed', 'true');
        await waitUntil(() => sent.length, { timeout: 5000 });
        let at = JSON.stringify(sent).match(/"at":"([^"]+)"/)![1];

        // The click lands, and the same person has since reacted elsewhere.
        card.reactions = [
          new Reaction({ actor: 'robin', kind: 'like', at } as any),
          new Reaction({ actor: 'robin', kind: 'love', at: 'later' } as any),
        ];
        await settled();
        assert.dom(like).hasAttribute('aria-label', 'Like, 0');
        assert.dom(like).hasAttribute('aria-pressed', 'false');
        assert.dom(love).hasAttribute('aria-label', 'Love, 1');
        assert.dom(love).hasAttribute('aria-pressed', 'true');
      } finally {
        (globalThis as any)._CARDSTACK_OPERATIONS_TRANSPORT = transport;
      }
    });

    test('an award names one answer, not everything its author wrote', function (assert) {
      let card = new Bounty({
        awards: [new Award({ winner: 'bob', answerAt: 'second' } as any)],
      } as any);
      assert.strictEqual(card.winner, 'bob');
      assert.strictEqual(card.winnerAnswerAt, 'second');
      assert.strictEqual(card.status, 'awarded');
    });
  });

  module('Acceptance | Catalog | apps - chorus', function (hooks) {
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
    });

    async function open(id: string, contents: Record<string, unknown>) {
      let { adapter } = await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: { ...SYSTEM_CARD_FIXTURE_CONTENTS, ...contents } as any,
      });
      await visitOperatorMode({
        stacks: [[{ id: `${realmURL}${id}`, format: 'isolated' }]],
      });
      return async (path: string) =>
        JSON.parse((await adapter.openFile(`${path}.json`))!.content as string)
          .data.attributes;
    }

    const find = (selector: string) =>
      document.querySelector<HTMLElement>(selector);
    const until = (check: () => unknown, timeoutMessage: string) =>
      waitUntil(() => Boolean(check()), { timeout: 20000, timeoutMessage });
    const button = (id: string, kind: string) =>
      `[data-test-post="${id}"] [data-test-react="${kind}"]`;
    const reads = (id: string, kind: string, label: string, mine: boolean) =>
      until(() => {
        let el = find(button(id, kind));
        return (
          el?.getAttribute('aria-label') === label &&
          el.getAttribute('aria-pressed') === String(mine)
        );
      }, `${id}: expected "${label}", pressed ${mine}`);

    test('reacting, switching and taking it back', async function (assert) {
      let stored = await open('Profile/ada', {
        'Profile/ada.json': profileOfOne,
        'Post/one.json': post('one', 'ada', {
          reactions: [entry('bob', 'like', 1)],
        }),
      });
      await reads('one', 'like', 'Like, 1', false);

      await click(button('one', 'like'));
      await reads('one', 'like', 'Like, 2', true);
      await click(button('one', 'love'));
      await reads('one', 'love', 'Love, 1', true);
      await reads('one', 'like', 'Like, 1', false);
      await click(button('one', 'love'));
      await reads('one', 'love', 'Love, 0', false);

      await settled();
      assert.deepEqual(
        (await stored('Post/one')).reactions.map((r: any) => [r.actor, r.kind]),
        [
          ['bob', 'like'],
          ['robin', 'like'],
          ['robin', 'love'],
          ['robin', ''],
        ],
        'each click is one entry in the log',
      );
      await reads('one', 'like', 'Like, 1', false);
    });

    test('a refused comment gives the text back', async function (assert) {
      await open('Profile/ada', {
        'Profile/ada.json': profileOfOne,
        'Post/one.json': post('one', 'ada'),
      });
      getService('network').mount(
        async (request: Request) =>
          request.url.includes('_operations')
            ? new Response('offline', { status: 503 })
            : null,
        { prepend: true },
      );
      let one = '[data-test-post="one"]';
      await until(() => find(`${one} [data-test-reply-input]`), 'the post');
      await fillIn(`${one} [data-test-reply-input]`, 'Worth keeping');
      await click(`${one} [data-test-reply-send]`);
      await until(() => find(`${one} [data-test-refusal]`), 'the refusal');

      assert
        .dom(`${one} [data-test-reply-input]`)
        .hasValue('Worth keeping', 'what was typed is back in the field');
      assert.dom(`${one} [data-test-sending]`).doesNotExist();
      assert
        .dom(`${one} [data-test-comment-count]`)
        .hasAttribute('aria-label', 'Comments, 0. Open the post');
    });

    test('tabs count every match and say when a list is cut to a page', async function (assert) {
      let crowd = Object.fromEntries(
        Array.from({ length: 13 }, (_, i) => [
          `Post/hot-${i}.json`,
          post(`hot-${i}`, 'zed', {
            comments: [said('bob', 'One', 1), said('cal', 'Two', 2)],
          }),
        ]),
      );
      await open('SocialHome/robin', {
        'SocialHome/robin.json': home('robin'),
        'Feed/robin.json': feed('robin'),
        ...crowd,
      });
      await until(
        () => find('[data-test-total="discover"]')?.textContent === '13',
        'the tab shows all 13 matches',
      );
      assert.dom('[data-test-total="following"]').hasText('0');
      assert
        .dom('[data-test-list-empty]')
        .hasText('No posts yet from the people this feed follows.');

      await click('[data-test-tab="discover"]');
      await until(
        () => find('[data-test-list-partial]'),
        'the list says it is one page',
      );
      assert.dom('[data-test-list-partial]').hasText('Showing 12 of 13.');

      await click('[data-test-tab="bounties"]');
      assert.dom('[data-test-list-empty]').hasText('No bounties yet.');
    });

    test("activity is the feed's own viewer's, not the demo person's", async function (assert) {
      await open('SocialHome/bob', {
        'SocialHome/bob.json': home('bob'),
        'Feed/bob.json': feed('bob'),
        'Post/one.json': post('one', 'ada', {
          reactions: [entry('robin', 'love', 1), entry('bob', 'laugh', 2)],
        }),
      });
      await until(
        () => find('[data-test-total="engaged"]')?.textContent === '1',
        'bob engaged with one post',
      );
      await click('[data-test-tab="mine"]');
      await until(
        () => find('[data-test-kind="laugh"]')?.textContent?.includes('1'),
        "bob's laugh is counted",
      );
      assert
        .dom('[data-test-kind="love"]')
        .hasText(/0/, "robin's love is not bob's activity");
    });

    test('an award is confirmed first and goes to one answer', async function (assert) {
      let first = said('bob', 'First thought', 1);
      let second = said('bob', 'Better thought', 2);
      let stored = await open('Bounty/one', {
        'Bounty/one.json': instance('Bounty', {
          authorHandle: 'robin',
          authorName: 'Robin Vale',
          body: 'How?',
          reward: 30,
          createdAt: `${DAY}T09:00:00Z`,
          answers: [first, second],
        }),
      });
      let answer = (a: { at: string }) => `[data-test-answer="${a.at}"]`;
      await until(() => find(`${answer(second)} [data-test-award]`), 'Award');

      await click(`${answer(second)} [data-test-award]`);
      await click(`${answer(second)} [data-test-award-cancel]`);
      await click(`${answer(second)} [data-test-award]`);
      assert.notOk(
        (await stored('Bounty/one')).awards?.length,
        'nothing is written before it is confirmed',
      );
      await click(`${answer(second)} [data-test-award-confirm]`);
      await until(
        () => find(`${answer(second)} [data-test-winner]`),
        'the chosen answer wins',
      );
      await settled();

      assert.dom(`${answer(first)} [data-test-winner]`).doesNotExist();
      let [award] = (await stored('Bounty/one')).awards;
      assert.strictEqual(award.winner, 'bob');
      assert.strictEqual(award.answerAt, second.at);
    });
  });
}
