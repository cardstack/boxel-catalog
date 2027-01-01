import { module, test } from 'qunit';
import { click, settled } from '@ember/test-helpers';
import { tracked } from '@glimmer/tracking';

import { renderComponent } from '@cardstack/host/tests/helpers/render-component';
import { setupBaseRealm } from '@cardstack/host/tests/helpers/base-realm';
import { setupRenderingTest } from '@cardstack/host/tests/helpers/setup';

import type { CardContext } from '@cardstack/base/card-api';
import type { KeyReadiness } from '@cardstack/runtime-common';

import {
  blockers,
  BufferChannel,
  BufferPost,
  BufferPostView,
  BufferRefusal,
  deliver,
  mediaKind,
  readAnswer,
  type Call,
} from './buffer-post';

const CLIP = 'https://example.com/media/clip.mp4';

function channel(service: string, more: Record<string, string> = {}) {
  return new BufferChannel({
    channelId: service,
    organizationId: 'org',
    name: service,
    service,
    channelType: 'business',
    ...more,
  });
}

interface Sent {
  operation: string;
  payload: Record<string, any>;
}

// Buffer, answering each operation as the test says, or as it does when all is
// well.
function buffer(answers: Partial<Record<string, (payload: any) => any>> = {}) {
  let sent: Sent[] = [];
  let call: Call = async (operation, payload = {}) => {
    sent.push({ operation, payload });
    let answer = answers[operation];
    if (answer) {
      return answer(payload);
    }
    if (operation === 'uploadMedia') {
      return { id: 'asset', type: 'video', status: 'ready' };
    }
    return {
      createPost: {
        post: {
          id: `post-${payload.channelId}`,
          status: operation === 'saveDraft' ? 'draft' : 'scheduled',
          dueAt: null,
        },
      },
    };
  };
  return {
    call,
    sent,
    of: (operation: string) => sent.filter((s) => s.operation === operation),
  };
}

const noWait = async () => {};

class Keys {
  @tracked own: KeyReadiness = 'needs-connect';
  @tracked queue: KeyReadiness | undefined;
  context = {
    canInvoke: () => true,
    keyReadiness: (operation: string) =>
      operation === 'queuePost' ? (this.queue ?? this.own) : this.own,
  } as unknown as CardContext;
}

export function runTests() {
  module('Unit | buffer post', function () {
    test('a post goes to each channel once, with the file uploaded once', async function (assert) {
      let post = new BufferPost({
        caption: 'Hello',
        mediaUrl: CLIP,
        channels: [channel('twitter'), channel('linkedin')],
      });
      let { call, of } = buffer();
      await deliver(post, 'queuePost', call, noWait);
      await deliver(post, 'queuePost', call, noWait);

      assert.strictEqual(of('uploadMedia').length, 1);
      assert.strictEqual(of('uploadMedia')[0].payload.filename, 'clip.mp4');
      assert.deepEqual(
        of('queuePost').map((s) => s.payload.channelId),
        ['twitter', 'linkedin'],
      );
      assert.deepEqual(of('queuePost')[0].payload, {
        channelId: 'twitter',
        text: 'Hello',
        assets: [{ video: { id: 'asset' } }],
        metadata: null,
        schedulingType: 'automatic',
        mode: 'addToQueue',
        dueAt: null,
      });
      assert.deepEqual(
        post.channels.map((c) => [c.postId, c.postStatus]),
        [
          ['post-twitter', 'scheduled'],
          ['post-linkedin', 'scheduled'],
        ],
      );
    });

    test('a channel Buffer refuses can be sent again, and the others still go', async function (assert) {
      let post = new BufferPost({
        caption: 'Hello',
        channels: [channel('twitter'), channel('linkedin')],
      });
      let refuse = true;
      let { call, of } = buffer({
        saveDraft: ({ channelId }) =>
          refuse && channelId === 'twitter'
            ? { createPost: { message: 'Too long' } }
            : { createPost: { post: { id: channelId, status: 'draft' } } },
      });
      await deliver(post, 'saveDraft', call, noWait);
      assert.strictEqual(post.channels[0].problem, 'Too long');
      assert.notOk(post.channels[0].postStatus);
      assert.strictEqual(post.channels[1].postStatus, 'draft');

      refuse = false;
      await deliver(post, 'saveDraft', call, noWait);
      assert.strictEqual(post.channels[0].postStatus, 'draft');
      assert.notOk(post.channels[0].problem);
      assert.strictEqual(of('saveDraft').length, 3);
    });

    test('a post that may have been made is never sent again by itself', async function (assert) {
      for (let failure of [
        new Error('The connection dropped'),
        new BufferRefusal('Buffer answered with an error (502).', false),
      ]) {
        let post = new BufferPost({
          caption: 'Hello',
          channels: [channel('twitter')],
        });
        let { call, of } = buffer({
          queuePost: () => {
            throw failure;
          },
        });
        await deliver(post, 'queuePost', call, noWait).catch(() => {});
        assert.strictEqual(post.channels[0].postStatus, 'unconfirmed');
        await deliver(post, 'queuePost', call, noWait).catch(() => {});
        assert.strictEqual(of('queuePost').length, 1);
      }
    });

    test('a file that never arrives sends no post', async function (assert) {
      let post = new BufferPost({
        caption: 'Hello',
        mediaUrl: CLIP,
        channels: [channel('twitter')],
      });
      let waits: number[] = [];
      let { call, of } = buffer({
        uploadMedia: () => ({ id: 'a', type: 'video', status: 'processing' }),
        checkMedia: () => ({
          assets: {
            edges: [{ node: { id: 'a', type: 'video', status: 'processing' } }],
          },
        }),
      });
      await deliver(post, 'queuePost', call, async (ms) => {
        waits.push(ms);
      });
      assert.deepEqual(waits, [5000, 10000, 20000, 40000]);
      assert.strictEqual(of('queuePost').length, 0);
      assert.true(post.channels[0].problem.includes('still downloading'));
      assert.notOk(post.channels[0].postStatus);
    });

    test('each network gets the settings it asks for', async function (assert) {
      let post = new BufferPost({
        caption: 'First line\nSecond line',
        mediaUrl: CLIP,
        dueAt: new Date('2030-01-02T03:04:00Z'),
        channels: [
          channel('instagram', { channelType: 'profile' }),
          channel('facebook'),
          channel('youtube'),
        ],
      });
      let { call, of } = buffer({
        uploadMedia: () => ({
          id: 'a',
          type: 'video',
          status: 'ready',
          video: { width: 1080, height: 1920, durationMs: 15000 },
        }),
      });
      await deliver(post, 'queuePost', call, noWait);
      let [instagram, facebook, youtube] = of('queuePost').map(
        (s) => s.payload,
      );
      assert.strictEqual(instagram.schedulingType, 'notification');
      assert.deepEqual(instagram.metadata, {
        instagram: { type: 'reel', shouldShareToFeed: true },
      });
      assert.strictEqual(facebook.schedulingType, 'automatic');
      assert.deepEqual(facebook.metadata, { facebook: { type: 'post' } });
      assert.deepEqual(youtube.metadata, {
        youtube: { title: 'First line', categoryId: '22', type: 'short' },
      });
      assert.strictEqual(youtube.mode, 'customScheduled');
      assert.strictEqual(youtube.dueAt, '2030-01-02T03:04:00.000Z');
    });

    test('what stops a post is said before it is sent', function (assert) {
      assert.strictEqual(blockers(new BufferPost({})).length, 2);
      assert.deepEqual(
        blockers(
          new BufferPost({
            caption: 'Hello',
            dueAt: new Date('2020-01-01'),
            channels: [
              channel('twitter'),
              channel('instagram'),
              channel('youtube'),
            ],
          }),
        ),
        [
          'Pick a time that is still to come.',
          'Instagram needs an image or a video.',
          'YouTube needs a video.',
        ],
      );
      assert.strictEqual(mediaKind('http://example.com/a.png'), undefined);
      assert.strictEqual(mediaKind('https://example.com/share/a'), undefined);
      assert.strictEqual(mediaKind('https://example.com/a.PNG?x=1'), 'image');
    });

    test('an error inside a 200 answer is an error', function (assert) {
      let settledWith = (answer: { status: number; body: unknown }) => {
        try {
          readAnswer(answer as any);
        } catch (err) {
          return (err as BufferRefusal).settled;
        }
        return 'no error';
      };
      let withCode = (code: string) => ({
        status: 200,
        body: { data: null, errors: [{ message: 'No', extensions: { code } }] },
      });
      assert.true(settledWith(withCode('FORBIDDEN')));
      assert.false(settledWith(withCode('UNEXPECTED')));
      assert.true(settledWith({ status: 422, body: { error: 'Refused' } }));
      assert.false(settledWith({ status: 502, body: 'Bad gateway' }));
      assert.deepEqual(readAnswer({ status: 200, body: { data: { a: 1 } } }), {
        a: 1,
      });
    });
  });

  module('Rendering | buffer post', function (hooks) {
    setupRenderingTest(hooks);
    setupBaseRealm(hooks);

    async function render(keys: Keys, post: BufferPost, call: Call) {
      class HeldView extends BufferPostView {
        call = call;
      }
      await renderComponent(
        <template>
          <HeldView
            @model={{post}}
            @context={{keys.context}}
            @canEdit={{true}}
          />
        </template>,
      );
      await settled();
    }

    test('sample channels give way to the reader’s own once a key is connected', async function (assert) {
      let keys = new Keys();
      let post = new BufferPost({ caption: 'Hello' });
      let { call, sent, of } = buffer({
        listOrganizations: () => ({
          account: { organizations: [{ id: 'org', name: 'My Shop' }] },
        }),
        listChannels: () => ({
          channels: [
            { id: 'x1', name: 'myshop', service: 'twitter', type: 'profile' },
            { id: 'p1', name: 'pins', service: 'pinterest', type: 'business' },
          ],
        }),
      });
      await render(keys, post, call);
      assert.dom('[data-test-buffer-sample]').exists();
      assert.dom('[data-test-buffer-key-prompt]').exists();
      assert.dom('[data-test-buffer-queue]').isDisabled();
      assert.strictEqual(sent.length, 0);

      keys.own = 'ready';
      await settled();
      assert.dom('[data-test-buffer-sample]').doesNotExist();
      assert.dom('[data-test-buffer-key-prompt]').doesNotExist();

      await click('[data-test-buffer-load-channels]');
      assert
        .dom('[data-test-pretui-choice-card="p1"] input')
        .isDisabled('Pinterest needs a board this card can’t pick');
      await click('[data-test-pretui-choice-card="x1"] input');
      assert.strictEqual(post.channels[0].organizationId, 'org');

      await click('[data-test-buffer-draft]');
      assert.strictEqual(of('saveDraft').length, 1);
      assert.strictEqual(of('queuePost').length, 0);
      assert
        .dom('[data-test-buffer-result="x1"]')
        .includesText('Draft in Buffer');
      assert.dom('[data-test-buffer-draft]').doesNotExist('nothing is left');
    });

    test('a key approved for drafts alone queues nothing', async function (assert) {
      let keys = new Keys();
      keys.own = 'ready';
      keys.queue = 'needs-approval';
      let post = new BufferPost({
        caption: 'Hello',
        channels: [channel('twitter')],
      });
      let { call, sent } = buffer();
      await render(keys, post, call);
      await click('[data-test-buffer-queue]');
      assert.strictEqual(sent.length, 0);
    });

    test('an unconfirmed post is sent again only once the reader clears it', async function (assert) {
      let keys = new Keys();
      keys.own = 'ready';
      let post = new BufferPost({
        caption: 'Hello',
        channels: [channel('twitter', { postStatus: 'unconfirmed' })],
      });
      let { call, of } = buffer();
      await render(keys, post, call);
      assert.dom('[data-test-buffer-queue]').doesNotExist();
      await click('[data-test-buffer-clear]');
      await click('[data-test-buffer-queue]');
      assert.strictEqual(of('queuePost').length, 1);
    });
  });
}
