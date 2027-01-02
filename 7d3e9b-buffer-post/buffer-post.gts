import {
  CardDef,
  Component,
  FieldDef,
  contains,
  containsMany,
  field,
  type CardContext,
} from '@cardstack/base/card-api';
import DatetimeField from '@cardstack/base/datetime';
import { JsonField } from '@cardstack/base/json-field';
import {
  bxl,
  operation,
  operations,
  OperationsError,
  params,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import StringField from '@cardstack/base/string';
import TextAreaField from '@cardstack/base/text-area';
import type { KeyReadiness } from '@cardstack/runtime-common';
import { FittedCard } from '@cardstack/boxel-ui/components';
import { Alert } from '@cardstack/pretui/components/alert';
import { Button } from '@cardstack/pretui/components/button';
import { CheckboxCard } from '@cardstack/pretui/components/checkbox-card';
import { Chip } from '@cardstack/pretui/components/chip';
import { DateTimePicker } from '@cardstack/pretui/components/date-time-picker';
import { Field } from '@cardstack/pretui/components/field';
import { Input } from '@cardstack/pretui/components/input';
import { Textarea } from '@cardstack/pretui/components/textarea';
import OpenSecureWindowTool from '@cardstack/boxel-host/tools/open-secure-window';
import SendIcon from '@cardstack/boxel-icons/send';
import { registerDestructor } from '@ember/destroyable';
import { fn } from '@ember/helper';
import { on } from '@ember/modifier';
import type Owner from '@ember/owner';
import GlimmerComponent from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { dropTask } from 'ember-concurrency';

// One post, sent to the Buffer channels its author picks, as drafts or on
// each channel's queue.
//
// Every request sends the caller's own key (`{{userKey}}`), never one shared
// into the workspace: a Buffer key reaches every channel on its account, so a
// shared one would let anyone who can edit the workspace post as its owner.
//
// Buffer has no way to recognise a repeated request, and a repeat here is a
// second public post. So before a post is asked for, `claim` writes a delivery
// for its channel, which the realm refuses if there already is one. Only an
// answer, or a refusal that is known to come before the post is made, settles
// or removes it. Until then the channel can't be sent to again, unless the
// reader looks in Buffer and clears it, which the realm refuses while the send
// may still be under way.
//
// Deliveries are kept apart from the channels picked, and only operations
// write them: a field the reader has just edited keeps the reader's version
// over the realm's, which would lose a claim made in between.

const API = 'https://api.buffer.com/';
const AUTH = { authorization: 'Bearer {{userKey}}' };

const ORGANIZATIONS = `query BoxelOrganizations {
  account { organizations { id name } }
}`;

const CHANNELS = `query BoxelChannels($organizationId: OrganizationId!) {
  channels(input: { organizationId: $organizationId, filter: { isLocked: false } }) {
    id name displayName service type isDisconnected isQueuePaused
  }
}`;

const ASSETS = `query BoxelAssets($organizationId: OrganizationId!, $ids: [AssetId!]!) {
  assets(input: { organizationId: $organizationId, ids: $ids }) {
    edges { node { id status type ... on VideoAsset { video { width height durationMs } } } }
  }
}`;

const CREATE_POST = `mutation BoxelCreatePost($input: CreatePostInput!) {
  createPost(input: $input) {
    ... on PostActionSuccess { post { id status dueAt } }
    ... on MutationError { message }
  }
}`;

const POST = `query BoxelPost($id: PostId!) {
  post(input: { id: $id }) { id status dueAt externalLink error { message } }
}`;

// A delivery's status before Buffer has given it one: asked for, and asked for
// with no clear answer.
const CLAIMED = 'claimed';
const UNCONFIRMED = 'unconfirmed';
// How long a send can be under way. One whose tab was closed stays claimed, and
// can be cleared after this. A write has no clock of its own, so these are the
// senders' clocks, and this allows for them to differ by minutes.
const ABANDONED_AFTER = 10 * 60_000;

export class BufferChannel extends FieldDef {
  static displayName = 'Buffer Channel';
  @field channelId = contains(StringField);
  @field organizationId = contains(StringField);
  @field name = contains(StringField);
  @field service = contains(StringField);
  @field channelType = contains(StringField);

  static embedded = class Embedded extends Component<typeof this> {
    <template>{{serviceName @model.service}} · {{@model.name}}</template>
  };
}

// What came of sending the post to one channel.
export class BufferDelivery extends FieldDef {
  static displayName = 'Buffer Delivery';
  @field channelId = contains(StringField);
  @field name = contains(StringField);
  @field service = contains(StringField);
  // Which send this is, so that only it can settle or remove its own claim.
  @field token = contains(StringField);
  @field claimedAt = contains(DatetimeField);
  // Buffer's own status for the post, or one of the two above.
  @field status = contains(StringField);
  @field postId = contains(StringField);
  @field dueAt = contains(DatetimeField);
  @field link = contains(StringField);
  @field problem = contains(StringField);

  static embedded = class Embedded extends Component<typeof this> {
    <template>{{@model.name}} · {{@model.status}}</template>
  };
}

export class BufferPost extends CardDef {
  static displayName = 'Buffer Post';
  static icon = SendIcon;

  @field caption = contains(TextAreaField);
  // Buffer downloads the file itself, so this is a link anyone can open.
  @field mediaUrl = contains(StringField);
  @field mediaAlt = contains(StringField);
  // Empty: the next free slot on each channel's queue.
  @field dueAt = contains(DatetimeField);
  @field channels = containsMany(BufferChannel);
  @field deliveries = containsMany(BufferDelivery);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: BufferPost) {
      return (
        this.cardInfo?.name?.trim() ||
        firstLine(this.caption) ||
        'Untitled Buffer post'
      );
    },
  });

  @operation static listOrganizations = {
    base: 'callApi',
    label: 'List your Buffer organizations',
    url: API,
    headers: AUTH,
    graphql: { document: ORGANIZATIONS },
  } satisfies OperationDeclaration;

  @operation static listChannels = {
    base: 'callApi',
    label: 'List the channels connected to a Buffer organization',
    params: { organizationId: StringField },
    url: API,
    headers: AUTH,
    graphql: {
      document: CHANNELS,
      variables: { organizationId: params('organizationId') },
    },
  } satisfies OperationDeclaration;

  @operation static uploadMedia = {
    base: 'callApi',
    label: 'Have Buffer download this post’s image or video from its link',
    params: {
      url: StringField,
      filename: StringField,
      organizationId: StringField,
    },
    url: 'https://uploads.buffer.com/uploads/url',
    headers: { authorization: 'Bearer {{userKey}}', prefer: 'wait=30' },
    json: {
      url: params('url'),
      metadata: {
        filename: params('filename'),
        organizationId: params('organizationId'),
      },
    },
  } satisfies OperationDeclaration;

  @operation static checkMedia = {
    base: 'callApi',
    label: 'Check whether Buffer has finished downloading the file',
    params: { organizationId: StringField, assetId: StringField },
    url: API,
    headers: AUTH,
    graphql: {
      document: ASSETS,
      variables: {
        organizationId: params('organizationId'),
        ids: [params('assetId')],
      },
    },
  } satisfies OperationDeclaration;

  // Two operations rather than one with a flag, so a person can approve their
  // key for drafts alone, and a policy can grant drafts alone.
  @operation static saveDraft = {
    base: 'callApi',
    label: 'Save this post in Buffer as a draft, which never publishes itself',
    params: {
      channelId: StringField,
      text: StringField,
      assets: JsonField,
      metadata: JsonField,
      schedulingType: StringField,
      mode: StringField,
      dueAt: StringField,
    },
    url: API,
    headers: AUTH,
    graphql: {
      document: CREATE_POST,
      variables: {
        input: {
          channelId: params('channelId'),
          text: params('text'),
          assets: params('assets'),
          metadata: params('metadata'),
          schedulingType: params('schedulingType'),
          mode: params('mode'),
          dueAt: params('dueAt'),
          saveToDraft: true,
        },
      },
    },
  } satisfies OperationDeclaration;

  @operation static queuePost = {
    base: 'callApi',
    label: 'Schedule this post in Buffer, which publishes it on your channel',
    params: {
      channelId: StringField,
      text: StringField,
      assets: JsonField,
      metadata: JsonField,
      schedulingType: StringField,
      mode: StringField,
      dueAt: StringField,
    },
    url: API,
    headers: AUTH,
    graphql: {
      document: CREATE_POST,
      variables: {
        input: {
          channelId: params('channelId'),
          text: params('text'),
          assets: params('assets'),
          metadata: params('metadata'),
          schedulingType: params('schedulingType'),
          mode: params('mode'),
          dueAt: params('dueAt'),
          saveToDraft: false,
        },
      },
    },
  } satisfies OperationDeclaration;

  @operation static checkPost = {
    base: 'callApi',
    label: 'Check where this post is in Buffer',
    params: { id: StringField },
    url: API,
    headers: AUTH,
    graphql: { document: POST, variables: { id: params('id') } },
  } satisfies OperationDeclaration;

  // ponytail: a card's own save sends every field, so someone else's edit
  // saved in the moment before they see this delivery can still erase it. A
  // card per delivery would close that, if posts come to be edited together.
  @operation static claim = {
    base: 'transform',
    label: 'Record that this post is being sent to a channel',
    params: {
      channelId: StringField,
      name: StringField,
      service: StringField,
      token: StringField,
      claimedAt: StringField,
    },
    transformations: bxl`
      assert(([(.deliveries // [])[] | select(.channelId == params("channelId"))] | length) == 0; "This post was already sent to that channel, or is being sent now.");
      append(.deliveries; { channelId: params("channelId"), name: params("name"), service: params("service"), token: params("token"), claimedAt: params("claimedAt"), status: "claimed" });
    `,
  } satisfies OperationDeclaration;

  @operation static settle = {
    base: 'transform',
    label: 'Record what Buffer says became of this post on a channel',
    params: {
      token: StringField,
      postId: StringField,
      status: StringField,
      dueAt: StringField,
      link: StringField,
      problem: StringField,
    },
    transformations: bxl`
      assert(([(.deliveries // [])[] | select(.token == params("token"))] | length) == 1; "Buffer has this post, but its record here was removed. Look in Buffer before you send it again.");
      (.deliveries[] | select(.token == params("token")) | .postId) = params("postId");
      (.deliveries[] | select(.token == params("token")) | .status) = params("status");
      (.deliveries[] | select(.token == params("token")) | .dueAt) = params("dueAt");
      (.deliveries[] | select(.token == params("token")) | .link) = params("link");
      (.deliveries[] | select(.token == params("token")) | .problem) = params("problem");
    `,
  } satisfies OperationDeclaration;

  // For the send that made the claim, once it knows that no post was made.
  @operation static release = {
    base: 'transform',
    label: 'Record that this post was not made on a channel',
    params: { token: StringField },
    transformations: bxl`
      assert(([(.deliveries // [])[] | select(.token == params("token") and .status == "claimed")] | length) == 1; "This channel’s record has changed since you opened the post. Reload to see it.");
      del(.deliveries[] | select(.token == params("token")));
    `,
  } satisfies OperationDeclaration;

  // For a reader who has looked in Buffer.
  @operation static clear = {
    base: 'transform',
    label: 'Record that this post isn’t in Buffer, so it can be sent again',
    params: { token: StringField, abandonedBefore: StringField },
    transformations: bxl`
      assert(([(.deliveries // [])[] | select(.token == params("token") and (.status == "unconfirmed" or (.status == "claimed" and .claimedAt < params("abandonedBefore"))))] | length) == 1; "This post is still being sent, or its record has changed. Reload to see it.");
      del(.deliveries[] | select(.token == params("token")));
    `,
  } satisfies OperationDeclaration;

  static isolated = class Isolated extends Component<typeof this> {
    get post() {
      return this.args.model as BufferPost;
    }
    <template>
      <BufferPostView
        @model={{this.post}}
        @context={{@context}}
        @canEdit={{@canEdit}}
      />
    </template>
  };

  static edit = class Edit extends Component<typeof this> {
    get post() {
      return this.args.model as BufferPost;
    }
    <template>
      <BufferPostView
        @model={{this.post}}
        @context={{@context}}
        @canEdit={{true}}
      />
    </template>
  };

  static embedded = class Embedded extends Component<typeof this> {
    get state() {
      return stateOf(this.args.model as BufferPost);
    }
    <template>
      <article class='embedded'>
        <header>
          <h3><@fields.cardTitle /></h3>
          <Chip @label={{this.state}} />
        </header>
        <p class='caption'>{{@model.caption}}</p>
      </article>
      <style scoped>
        .embedded {
          display: grid;
          gap: var(--boxel-sp-xs);
          padding: var(--boxel-sp);
        }
        header {
          display: flex;
          flex-wrap: wrap;
          align-items: center;
          justify-content: space-between;
          gap: var(--boxel-sp-xs);
        }
        h3 {
          min-width: 0;
          overflow-wrap: break-word;
        }
        .caption {
          display: -webkit-box;
          -webkit-box-orient: vertical;
          -webkit-line-clamp: 3;
          overflow: hidden;
          white-space: pre-line;
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof this> {
    get post() {
      return this.args.model as BufferPost;
    }
    get imageUrl() {
      return mediaKind(this.post.mediaUrl) === 'image'
        ? this.post.mediaUrl
        : undefined;
    }
    get state() {
      return stateOf(this.post);
    }
    <template>
      <FittedCard
        @imageUrl={{this.imageUrl}}
        @imageAlt={{@model.mediaAlt}}
        @titleTag='h3'
      >
        <:placeholder><SendIcon
            width='24'
            height='24'
            aria-hidden='true'
          /></:placeholder>
        <:title><@fields.cardTitle /></:title>
        <:subtitle>{{@model.caption}}</:subtitle>
        <:footer>{{this.state}}</:footer>
      </FittedCard>
    </template>
  };
}

// ---------------------------------------------------------------------------
// What each network takes
// ---------------------------------------------------------------------------

type MediaKind = 'image' | 'video' | 'document';

interface Service {
  name: string;
  needs?: 'media' | 'video';
  noVideo?: true;
  missing?: string;
  // The longest caption. X's depends on the account and Mastodon's on the
  // server, so those are left to Buffer.
  limit?: number;
}

const SERVICES: Record<string, Service> = {
  bluesky: { name: 'Bluesky', limit: 300 },
  facebook: { name: 'Facebook', limit: 5_000 },
  googlebusiness: { name: 'Google Business', noVideo: true, limit: 1_500 },
  instagram: { name: 'Instagram', needs: 'media', limit: 2_200 },
  linkedin: { name: 'LinkedIn', limit: 3_000 },
  mastodon: { name: 'Mastodon' },
  pinterest: { name: 'Pinterest', missing: 'Needs a board. Post it in Buffer' },
  startPage: { name: 'Start Page', missing: 'Post it in Buffer' },
  substack: { name: 'Substack', limit: 10_000 },
  threads: { name: 'Threads', limit: 500 },
  tiktok: { name: 'TikTok', needs: 'media', limit: 4_000 },
  twitter: { name: 'X' },
  youtube: { name: 'YouTube', needs: 'video', limit: 5_000 },
};

function serviceName(service: string | undefined): string {
  return SERVICES[service ?? '']?.name ?? service ?? '';
}

// The formats Buffer's upload service takes, which it reads from the name.
const FORMATS: Record<MediaKind, RegExp> = {
  image: /\.(jpe?g|jfif|png|webp|hei[cf]|hif|avif|gif)$/i,
  video: /\.(mp4|mov|m4v|avi|webm)$/i,
  document: /\.pdf$/i,
};

function filenameOf(link: string | undefined): string | undefined {
  try {
    let url = new URL(link ?? '');
    return url.protocol === 'https:'
      ? decodeURIComponent(url.pathname.split('/').pop() ?? '')
      : undefined;
  } catch {
    return undefined;
  }
}

export function mediaKind(link: string | undefined): MediaKind | undefined {
  let filename = filenameOf(link);
  return (Object.keys(FORMATS) as MediaKind[]).find(
    (kind) => filename && FORMATS[kind].test(filename),
  );
}

function firstLine(text: string | undefined): string | undefined {
  // YouTube's limit for a title, the strictest use of this.
  return text?.trim().split('\n')[0].slice(0, 100).trim() || undefined;
}

// Channels Buffer can only remind someone to post to by hand.
function remindsOnly(channel: BufferChannel): boolean {
  return (
    (channel.service === 'instagram' && channel.channelType === 'profile') ||
    (channel.service === 'facebook' && channel.channelType === 'group')
  );
}

// What a post says, as it stood when the reader sent it.
type Content = Pick<
  BufferPost,
  'caption' | 'mediaUrl' | 'mediaAlt' | 'dueAt' | 'cardTitle'
>;

interface Asset {
  id: string;
  type: MediaKind;
  status: 'ready' | 'processing' | 'failed';
  video?: { width: number; height: number; durationMs: number };
}

// A vertical or square video of up to three minutes is a Short.
function isShort({ video }: Asset): boolean {
  return Boolean(
    video && video.height >= video.width && video.durationMs <= 180_000,
  );
}

// The settings a network won't take a post without.
function metadataFor(post: Content, channel: BufferChannel, asset?: Asset) {
  switch (channel.service) {
    case 'facebook':
      return { facebook: { type: 'post' } };
    case 'googlebusiness':
      return { google: { type: 'whats_new' } };
    case 'instagram':
      return {
        instagram: {
          type: asset?.type === 'video' ? 'reel' : 'post',
          shouldShareToFeed: true,
        },
      };
    case 'youtube':
      return {
        youtube: {
          title: post.cardTitle.slice(0, 100),
          // People & Blogs, YouTube's own default.
          categoryId: '22',
          type: asset && isShort(asset) ? 'short' : 'regularVideo',
        },
      };
    default:
      return null;
  }
}

function assetInput(post: Content, { id, type }: Asset) {
  switch (type) {
    case 'video':
      return { video: { id } };
    case 'document':
      return { document: { id, title: post.cardTitle } };
    default:
      return {
        image: {
          id,
          ...(post.mediaAlt ? { metadata: { altText: post.mediaAlt } } : {}),
        },
      };
  }
}

// How long a network takes a caption to be. Each counts links and emoji its own
// way, so this is the least any of them makes it: one that Buffer would take is
// never stopped here, and Buffer refuses the rest. It doesn't check YouTube's,
// which would fail only when it publishes, so that one is counted in full.
function lengthOf(caption: string, service: string): number {
  return service === 'youtube'
    ? [...caption].length
    : [
        ...new Intl.Segmenter().segment(
          caption.replace(/https?:\/\/\S+/g, (link) => link.slice(0, 20)),
        ),
      ].length;
}

function unsentChannels(post: BufferPost): BufferChannel[] {
  let sent = new Set(post.deliveries.map((d) => d.channelId));
  return post.channels.filter((c) => !sent.has(c.channelId));
}

// What has to change before the post can be sent, one line each.
export function blockers(post: BufferPost, now = new Date()): string[] {
  let found: string[] = [];
  let kind = mediaKind(post.mediaUrl);
  if (!post.channels.length) {
    found.push('Choose at least one channel.');
  }
  if (!post.caption?.trim() && !post.mediaUrl) {
    found.push('Write a caption or add a link to an image or video.');
  }
  if (post.mediaUrl && !kind) {
    found.push(
      'The media link must start with https:// and end in a file name such as clip.mp4 or photo.jpg.',
    );
  }
  if (post.dueAt && post.dueAt <= now) {
    found.push('Pick a time that is still to come.');
  }
  for (let { service } of unsentChannels(post)) {
    let { name, needs, noVideo, limit } = SERVICES[service] ?? {};
    if (service === 'tiktok' && kind === 'video') {
      limit = 2_200;
    }
    if (limit && lengthOf(post.caption ?? '', service) > limit) {
      found.push(
        `${name} takes a caption of up to ${limit.toLocaleString('en-US')} characters.`,
      );
    }
    if (service === 'youtube') {
      if (/[<>]/.test(post.caption ?? '')) {
        found.push('YouTube doesn’t take < or > in the caption.');
      }
      // Without a name, the title is the caption's first line.
      if (/[<>]/.test(post.cardInfo?.name ?? '')) {
        found.push(
          'YouTube doesn’t take < or > in the title, which is this card’s name.',
        );
      }
    }
    if (needs === 'video' && kind !== 'video') {
      found.push(`${name} needs a video.`);
    } else if (needs === 'media' && !post.mediaUrl) {
      found.push(`${name} needs an image or a video.`);
    } else if (name && kind === 'document' && service !== 'linkedin') {
      found.push(`${name} doesn’t take PDFs.`);
    } else if (noVideo && kind === 'video') {
      found.push(`${name} doesn’t take videos.`);
    }
  }
  return [...new Set(found)];
}

// ---------------------------------------------------------------------------
// Talking to Buffer
// ---------------------------------------------------------------------------

type OperationName =
  | 'listOrganizations'
  | 'listChannels'
  | 'uploadMedia'
  | 'checkMedia'
  | 'saveDraft'
  | 'queuePost'
  | 'checkPost'
  | 'claim'
  | 'settle'
  | 'release'
  | 'clear';

type SendName = 'saveDraft' | 'queuePost';

export type Call = (
  operation: OperationName,
  payload?: Record<string, unknown>,
) => Promise<any>;

// An answer from Buffer that says no. `settled` when it also says that
// nothing was made, and `keyRefusedFor` the operation whose key it turned down.
export class BufferRefusal extends Error {
  readonly settled: boolean;
  readonly keyRefusedFor?: OperationName;

  constructor(
    message: string,
    settled: boolean,
    keyRefusedFor?: OperationName,
  ) {
    super(message);
    this.settled = settled;
    this.keyRefusedFor = keyRefusedFor;
  }
}

// Whether the rest of what is being done can go on.
function isPassing(err: unknown): err is BufferRefusal {
  return err instanceof BufferRefusal && !err.keyRefusedFor;
}

// Buffer can turn a key down inside a 200 answer, which Boxel, going by the
// answer's status, takes for a key that works.
const KEY_ERRORS = new Set(['UNAUTHENTICATED', 'UNAUTHORIZED']);

// GraphQL errors Buffer raises before it does anything.
const SETTLED_ERRORS = new Set([
  ...KEY_ERRORS,
  'FORBIDDEN',
  'NOT_FOUND',
  'RATE_LIMIT_EXCEEDED',
  'BAD_USER_INPUT',
  'GRAPHQL_VALIDATION_FAILED',
]);

// Refusals the realm makes without the request having reached Buffer, or that
// say Buffer turned the key down. Any other, such as a timeout, leaves open
// whether Buffer acted.
const SETTLED_REFUSALS = new Set([
  'actor-required',
  'binding-not-approved',
  'binding-needs-reapproval',
  'interactive-use-not-approved',
  'credential-rejected',
  'rate-limited',
  'over-budget',
  'guard-refused',
  'invalid-operation',
  'invalid-params',
  'not-during-render',
  'operation-not-permitted',
]);

function isSettled(err: unknown): boolean {
  return err instanceof BufferRefusal
    ? err.settled
    : err instanceof OperationsError && SETTLED_REFUSALS.has(err.code ?? '');
}

export function readAnswer(
  operation: OperationName,
  { status, body }: { status: number; body: any },
) {
  if (status === 429) {
    throw new BufferRefusal(
      'You’ve used up your Buffer plan’s requests for now. Try again later.',
      true,
    );
  }
  let error = body?.errors?.[0];
  if (error) {
    let code = error.extensions?.code;
    throw new BufferRefusal(
      `Buffer: ${error.message}`,
      SETTLED_ERRORS.has(code),
      KEY_ERRORS.has(code) ? operation : undefined,
    );
  }
  if (status < 200 || status >= 300) {
    throw new BufferRefusal(
      typeof body?.error === 'string'
        ? `Buffer: ${body.error}`
        : `Buffer answered with an error (${status}).`,
      status < 500,
    );
  }
  return body?.data ?? body;
}

const pause = (ms: number) => new Promise<void>((r) => setTimeout(r, ms));

// Has Buffer download the post's file, and waits until it has it. `uploads`
// remembers each file by organization and link, so trying again goes on waiting
// for the same download rather than starting another.
async function upload(
  post: Content,
  organizationId: string,
  call: Call,
  uploads: Map<string, Asset>,
  wait: typeof pause,
): Promise<Asset> {
  let key = `${organizationId} ${post.mediaUrl}`;
  // Buffer asks for 5 seconds before the first look and double after each.
  let waits = [5_000, 10_000, 20_000, 40_000];
  let asset = uploads.get(key);
  if (asset) {
    waits.unshift(0);
  } else {
    asset = (await call('uploadMedia', {
      url: post.mediaUrl,
      filename: filenameOf(post.mediaUrl),
      organizationId,
    })) as Asset;
    uploads.set(key, asset);
  }
  for (let ms of waits) {
    if (asset.status !== 'processing') {
      break;
    }
    await wait(ms);
    let { assets } = await call('checkMedia', {
      organizationId,
      assetId: asset.id,
    });
    asset = (assets.edges[0]?.node ?? { ...asset, status: 'failed' }) as Asset;
    uploads.set(key, asset);
  }
  if (asset.status === 'processing') {
    throw new BufferRefusal(
      'Buffer is still downloading the file. Try again in a few minutes.',
      true,
    );
  }
  if (asset.status !== 'ready') {
    uploads.delete(key);
    throw new BufferRefusal(
      'Buffer couldn’t read the file at the media link.',
      true,
    );
  }
  return asset;
}

interface DeliverOptions {
  uploads?: Map<string, Asset>;
  // Told why a channel wasn't sent to, and '' when it is tried again.
  report?: (channelId: string, problem: string) => void;
  wait?: typeof pause;
}

// Sends the post to each of its channels that it hasn't gone to, one at a
// time. What is sent is what the post says now: an edit made while a file
// uploads, here or in another window, isn't what this reader agreed to post
// with their key. A problem with the key or the realm, which would stop the rest too, is
// thrown.
export async function deliver(
  model: BufferPost,
  operation: SendName,
  call: Call,
  { uploads = new Map(), report = () => {}, wait = pause }: DeliverOptions = {},
): Promise<void> {
  let { caption, mediaUrl, mediaAlt, dueAt, cardTitle } = model;
  let post: Content = { caption, mediaUrl, mediaAlt, dueAt, cardTitle };
  // An asset belongs to one organization, whose channels share how it went.
  let assets = new Map<string, Promise<Asset>>();
  for (let channel of unsentChannels(model)) {
    let { channelId, organizationId, name, service } = channel;
    report(channelId, '');
    let asset: Asset | undefined;
    if (post.mediaUrl) {
      let uploading =
        assets.get(organizationId) ??
        upload(post, organizationId, call, uploads, wait);
      assets.set(organizationId, uploading);
      try {
        asset = await uploading;
      } catch (err) {
        if (!isPassing(err)) {
          throw err;
        }
        report(channelId, err.message);
        continue;
      }
    }
    let input = {
      channelId,
      text: post.caption ?? '',
      assets: asset ? [assetInput(post, asset)] : [],
      metadata: metadataFor(post, channel, asset),
      schedulingType: remindsOnly(channel) ? 'notification' : 'automatic',
      mode: post.dueAt ? 'customScheduled' : 'addToQueue',
      dueAt: post.dueAt?.toISOString() ?? null,
    };
    let token = crypto.randomUUID();
    let claimedAt = Date.now();
    try {
      await call('claim', {
        channelId,
        name,
        service,
        token,
        claimedAt: new Date(claimedAt).toISOString(),
      });
    } catch (err) {
      // Another send has this channel. Its own row says how that went.
      if (err instanceof OperationsError && err.code === 'assertion-failed') {
        continue;
      }
      throw err;
    }
    // A tab can be suspended while it waits, long enough for someone else to
    // clear the claim and send. Half the time leaves the rest for the request.
    if (Date.now() - claimedAt > ABANDONED_AFTER / 2) {
      await call('release', { token }).then(
        () => report(channelId, 'This took too long to start. Send it again.'),
        // The claim was cleared already, and the channel may have been sent to.
        () => {},
      );
      continue;
    }
    let made: PostAnswer | undefined;
    try {
      let { createPost } = await call(operation, input);
      made = createPost?.post;
      if (!made) {
        throw new BufferRefusal(
          createPost?.message ?? 'Buffer didn’t say whether it made this post.',
          Boolean(createPost?.message),
        );
      }
    } catch (err) {
      if (isSettled(err)) {
        await call('release', { token });
      } else {
        // If this can't be saved either, the claim stands until it's abandoned.
        await call(
          'settle',
          settlement(token, { id: null, status: UNCONFIRMED }),
        ).catch(() => {});
      }
      if (!isPassing(err)) {
        throw err;
      }
      report(channelId, err.message);
    }
    if (made) {
      await call('settle', settlement(token, made));
    }
  }
}

interface PostAnswer {
  id: string | null;
  status: string;
  dueAt?: string | null;
  externalLink?: string | null;
  error?: { message: string } | null;
}

function settlement(token: string, post: PostAnswer) {
  return {
    token,
    postId: post.id,
    status: post.status,
    dueAt: post.dueAt ?? null,
    link: post.externalLink ?? null,
    problem: post.error?.message ?? null,
  };
}

// ---------------------------------------------------------------------------
// The view
// ---------------------------------------------------------------------------

const STATUS: Record<
  string,
  { label: string; tone: 'neutral' | 'info' | 'success' | 'warning' | 'danger' }
> = {
  draft: { label: 'Draft in Buffer', tone: 'neutral' },
  needs_approval: { label: 'Waiting for approval', tone: 'warning' },
  scheduled: { label: 'Scheduled', tone: 'info' },
  sending: { label: 'Publishing', tone: 'info' },
  sent: { label: 'Published', tone: 'success' },
  error: { label: 'Couldn’t publish', tone: 'danger' },
  [CLAIMED]: { label: 'Being sent', tone: 'info' },
  [UNCONFIRMED]: { label: 'Not confirmed', tone: 'warning' },
};

function statusOf({ status }: BufferDelivery) {
  return (
    STATUS[status] ?? {
      label: status,
      tone: 'neutral' as const,
    }
  );
}

function stateOf(post: BufferPost): string {
  let sent = post.deliveries ?? [];
  if (!sent.length) {
    return 'Not sent';
  }
  let labels = [...new Set(sent.map((d) => statusOf(d).label))];
  let total = sent.length + unsentChannels(post).length;
  return labels.length === 1
    ? `${labels[0]} · ${sent.length} of ${total}`
    : `In Buffer · ${sent.length} of ${total}`;
}

function abandonedBefore(now = Date.now()): Date {
  return new Date(now - ABANDONED_AFTER);
}

function when(date: Date | undefined): string | undefined {
  return date?.toLocaleString([], { dateStyle: 'medium', timeStyle: 'short' });
}

// A date as the picker holds one: the reader's own clock, with no zone.
function wallClock(date: Date | undefined): string | undefined {
  return date
    ? new Date(date.getTime() - date.getTimezoneOffset() * 60_000)
        .toISOString()
        .slice(0, 16)
    : undefined;
}

// What the reader's key needs before an operation can be called, or
// `not-allowed` where the workspace's policy doesn't let them call it.
type Need = KeyReadiness | 'not-allowed';

// The first of an action's operations that can't be called, and why. One the
// policy refuses comes before any that the reader could put right.
interface Gate {
  need: Need;
  operation: OperationName;
}

// What every send writes to this card.
const RECORDING: OperationName[] = ['claim', 'settle', 'release'];

// These send no key, so only a policy can refuse them.
const KEYLESS: OperationName[] = [...RECORDING, 'clear'];

// What the Boxel popup can put right.
const FIXABLE: Need[] = [
  'needs-connect',
  'needs-approval',
  'needs-reapproval',
  'credential-rejected',
];

const KEY_USE =
  'Buffer Post uses this key to list your channels, save your post as a draft or put it on your queue, and check whether it was published.';

// Shown in place of the reader's own channels before a key is connected.
const SAMPLE_CHANNELS = [
  { value: 'x', title: '@yourshop', description: 'X' },
  { value: 'instagram', title: 'yourshop', description: 'Instagram' },
  { value: 'linkedin', title: 'Your Shop', description: 'LinkedIn' },
];

interface FoundChannel {
  id: string;
  organizationId: string;
  organizationName: string;
  name: string;
  displayName?: string | null;
  service: string;
  type: string;
  isDisconnected: boolean;
  isQueuePaused: boolean;
}

interface Row {
  channelId: string;
  name: string;
  service: string;
  status?: ReturnType<typeof statusOf>;
  when?: string;
  link?: string;
  problem?: string;
  // Being sent by another window, or by one that was closed.
  underWay?: boolean;
  clearable?: BufferDelivery;
}

interface ViewSignature {
  Args: { model: BufferPost; context?: CardContext; canEdit?: boolean };
}

export class BufferPostView extends GlimmerComponent<ViewSignature> {
  @tracked found: FoundChannel[] | undefined;
  @tracked problem: string | undefined;
  // Why each channel the last send left out was left out.
  @tracked refusals: Record<string, string> = {};
  @tracked keyRefusedFor: OperationName | undefined;
  // For a send that is abandoned while the card is open.
  @tracked now = Date.now();
  #uploads = new Map<string, Asset>();

  constructor(owner: Owner, args: ViewSignature['Args']) {
    super(owner, args);
    let timer = setInterval(() => (this.now = Date.now()), 30_000);
    registerDestructor(this, () => clearInterval(timer));
  }

  get post() {
    return this.args.model;
  }

  need(name: OperationName): Need | undefined {
    let { context, model } = this.args;
    if (context?.canInvoke?.(name, model) === false) {
      return 'not-allowed';
    }
    return KEYLESS.includes(name)
      ? 'ready'
      : context?.keyReadiness?.(name, model);
  }

  // Undefined while that is still being asked, and outside a live app.
  gate(names: OperationName[]): Gate | undefined {
    let answers = names.map((operation) => ({
      operation,
      need: this.need(operation),
    }));
    if (answers.some((a) => !a.need)) {
      return undefined;
    }
    return (answers.find((a) => a.need === 'not-allowed') ??
      answers.find((a) => a.need !== 'ready') ??
      answers[0]) as Gate;
  }

  // Each way of sending asks only for what it uses, so that a key approved, or
  // a policy written, for one of them is enough.
  sending(name: SendName) {
    return this.gate([
      name,
      ...RECORDING,
      ...(this.post.mediaUrl ? (['uploadMedia', 'checkMedia'] as const) : []),
    ]);
  }

  get drafting() {
    return this.sending('saveDraft');
  }

  get queueing() {
    return this.sending('queuePost');
  }

  get listing() {
    return this.gate(['listOrganizations', 'listChannels']);
  }

  // What to put to the reader: that they can't send at all, or can't see the
  // channels to pick from. One way of sending is enough to work with, and the
  // other asks for what it needs when it is chosen.
  get blocked(): Gate | undefined {
    let { drafting, queueing, listing, keyRefusedFor } = this;
    if (keyRefusedFor) {
      return { need: 'credential-rejected', operation: keyRefusedFor };
    }
    if (!drafting || !queueing || !listing) {
      return undefined;
    }
    if (!this.canSendSomehow) {
      return drafting.need === 'not-allowed' ? queueing : drafting;
    }
    return ['ready', 'not-allowed'].includes(listing.need)
      ? undefined
      : listing;
  }

  // What stands between the reader and Buffer, and the window that fixes it
  // where one does.
  get keyPrompt():
    | { title: string; text: string; action?: string }
    | undefined {
    switch (this.blocked?.need) {
      case undefined:
        return undefined;
      case 'needs-connect':
      case 'needs-approval':
        return {
          title: 'Connect Buffer to send this',
          text: 'Make a key in Buffer under Settings → API, with access to your account, posts and uploaded media. You enter it in the Boxel popup, and it is never saved in this card.',
          action: 'Connect Buffer',
        };
      case 'needs-reapproval':
        return {
          title: 'This card’s calls to Buffer changed',
          text: 'Review what it sends with your key.',
          action: 'Review the changes',
        };
      case 'credential-rejected':
        return {
          title: 'Buffer turned your key down',
          text: 'Replace it with a new one from Settings → API in Buffer.',
          action: 'Replace the key',
        };
      case 'needs-sign-in':
        return {
          title: 'Sign in to send this',
          text: 'Posts are sent with your own Buffer key.',
        };
      case 'rate-limited':
      case 'over-budget':
        return {
          title: 'Your key has reached its limit',
          text: 'Try again later, or raise the limit on the key’s page.',
        };
      default:
        return {
          title: 'You can’t send posts from this workspace',
          text: 'Ask its owner to let you.',
        };
    }
  }

  get showsSample() {
    return Boolean(this.blocked) && !this.post.channels.length;
  }

  // The channels Buffer listed, and any already chosen that it didn't.
  get channelOptions() {
    let listed = (this.found ?? []).map((c) => {
      let notes = [serviceName(c.service), c.organizationName];
      let { missing } = SERVICES[c.service] ?? { missing: 'Post it in Buffer' };
      if (c.isDisconnected) {
        notes.push('Disconnected. Reconnect it in Buffer');
      } else if (missing) {
        notes.push(missing);
      } else if (remindsOnly(asField(c))) {
        notes.push('Buffer reminds you to post it by hand');
      } else if (c.isQueuePaused) {
        notes.push('Queue paused');
      }
      return {
        value: c.id,
        title: c.displayName || c.name,
        description: notes.join(' · '),
        // One already chosen can always be unticked.
        disabled:
          this.sentIds.has(c.id) ||
          ((c.isDisconnected || Boolean(missing)) &&
            !this.chosenIds.includes(c.id)),
      };
    });
    let ids = new Set(listed.map((o) => o.value));
    return [
      ...this.post.channels
        .filter((c) => !ids.has(c.channelId))
        .map((c) => ({
          value: c.channelId,
          title: c.name,
          description: serviceName(c.service),
          disabled: this.sentIds.has(c.channelId),
        })),
      ...listed,
    ];
  }

  get sentIds() {
    return new Set(this.sent.map((c) => c.channelId));
  }

  get chosenIds() {
    return this.post.channels.map((c) => c.channelId);
  }

  get sent() {
    return this.post.deliveries;
  }

  get rows(): Row[] {
    return [
      ...this.sent.map((delivery) => {
        let { status, claimedAt } = delivery;
        let clearable =
          !this.send.isRunning &&
          (status === UNCONFIRMED ||
            (status === CLAIMED && claimedAt < abandonedBefore(this.now)));
        return {
          ...rowOf(delivery),
          status: statusOf(delivery),
          when: when(delivery.dueAt),
          link: delivery.link,
          problem: this.refusals[delivery.channelId] || delivery.problem,
          underWay: status === CLAIMED && !clearable && !this.send.isRunning,
          clearable: clearable ? delivery : undefined,
        };
      }),
      ...unsentChannels(this.post)
        .filter((c) => this.refusals[c.channelId])
        .map((channel) => ({
          ...rowOf(channel),
          problem: this.refusals[channel.channelId],
        })),
    ];
  }

  get allSent() {
    return this.sent.length > 0 && !unsentChannels(this.post).length;
  }

  get blockers() {
    let disconnected = new Set(
      this.found?.filter((c) => c.isDisconnected).map((c) => c.id),
    );
    return [
      ...blockers(this.post),
      ...unsentChannels(this.post)
        .filter((c) => disconnected.has(c.channelId))
        .map(
          ({ name, service }) =>
            `${name} on ${serviceName(service)} is disconnected. Reconnect it in Buffer, or untick it here.`,
        ),
    ];
  }

  get canSendSomehow() {
    return [this.drafting, this.queueing].some((g) => g?.need === 'ready');
  }

  cannotSend(gate: Gate | undefined) {
    return (
      !this.args.canEdit ||
      !gate ||
      !this.canSendSomehow ||
      !['ready', ...FIXABLE].includes(gate.need) ||
      this.blockers.length > 0 ||
      this.send.isRunning
    );
  }

  get cannotDraft() {
    return this.cannotSend(this.drafting);
  }

  get cannotQueue() {
    return this.cannotSend(this.queueing);
  }

  get isFixed() {
    return !this.args.canEdit || this.allSent || this.send.isRunning;
  }

  // Whether this workspace's policy lets the reader send each way at all.
  get mayDraft() {
    return this.drafting?.need !== 'not-allowed';
  }

  get mayQueue() {
    return this.queueing?.need !== 'not-allowed';
  }

  get cannotLoad() {
    return this.listing?.need !== 'ready' || this.loadChannels.isRunning;
  }

  get checking() {
    return this.gate(['checkPost', 'settle']);
  }

  get cannotRefresh() {
    let { checking } = this;
    return (
      !checking ||
      !['ready', ...FIXABLE].includes(checking.need) ||
      this.refresh.isRunning
    );
  }

  get mayClear() {
    return this.args.canEdit && this.need('clear') === 'ready';
  }

  get channelsFixed() {
    return !this.args.canEdit || this.send.isRunning;
  }

  get kind() {
    return mediaKind(this.post.mediaUrl);
  }

  get dueAt() {
    return wallClock(this.post.dueAt);
  }

  call: Call = async (name, payload = {}) => {
    let bucket = operations(this.post) as unknown as Record<
      string,
      (payload: Record<string, unknown>) => Promise<any>
    >;
    if (KEYLESS.includes(name)) {
      return await bucket[name](payload);
    }
    let answer = await bucket[name](payload);
    return readAnswer(name, answer.callApi ?? answer);
  };

  // Runs something that calls Buffer, and says what stopped it.
  async attempt(run: () => Promise<void>) {
    this.problem = undefined;
    try {
      await run();
      this.keyRefusedFor = undefined;
    } catch (err) {
      if (err instanceof BufferRefusal && err.keyRefusedFor) {
        this.keyRefusedFor = err.keyRefusedFor;
        return;
      }
      this.problem =
        err instanceof OperationsError
          ? (err.detail ?? err.title ?? err.message)
          : err instanceof Error
            ? err.message
            : String(err);
    }
  }

  loadChannels = dropTask(async () => {
    await this.attempt(async () => {
      let { account } = await this.call('listOrganizations');
      let lists = await Promise.all(
        account.organizations.map(async (o: { id: string; name: string }) => {
          let { channels } = await this.call('listChannels', {
            organizationId: o.id,
          });
          return channels.map((c: FoundChannel) => ({
            ...c,
            organizationId: o.id,
            organizationName: o.name,
          }));
        }),
      );
      this.found = lists.flat();
    });
  });

  // `deliver` is one call awaited here, not steps of this task, so closing
  // the card part way through still records every post Buffer made.
  send = dropTask(async (operation: SendName) => {
    await this.attempt(() =>
      deliver(this.post, operation, this.call, {
        uploads: this.#uploads,
        report: this.report,
      }),
    );
  });

  report = (channelId: string, problem: string) => {
    this.refusals = { ...this.refusals, [channelId]: problem };
  };

  refresh = dropTask(async () => {
    await this.attempt(async () => {
      for (let { channelId, postId, token } of this.sent.filter(
        (d) => d.postId,
      )) {
        this.report(channelId, '');
        try {
          let { post } = await this.call('checkPost', { id: postId });
          await this.call('settle', settlement(token, post));
        } catch (err) {
          // One post deleted in Buffer shouldn't hide how the others are.
          if (!isPassing(err)) {
            throw err;
          }
          this.report(channelId, err.message);
        }
      }
    });
  });

  load = () => this.loadChannels.perform();

  check = () => this.doOrFix(this.checking, () => this.refresh.perform());

  saveDraft = () =>
    this.doOrFix(this.drafting, () => this.send.perform('saveDraft'));

  queue = () =>
    this.doOrFix(this.queueing, () => this.send.perform('queuePost'));

  // A key approved for some of what this card does is asked for the rest when
  // it is wanted.
  doOrFix(gate: Gate | undefined, run: () => unknown) {
    if (gate?.need === 'ready') {
      run();
    } else if (gate) {
      this.fix(gate);
    }
  }

  choose = (ids: string[]) => {
    let kept = this.post.channels.filter(
      (c) => this.sentIds.has(c.channelId) || ids.includes(c.channelId),
    );
    let have = new Set(kept.map((c) => c.channelId));
    let added = (this.found ?? [])
      .filter((c) => ids.includes(c.id) && !have.has(c.id))
      .map(asField);
    this.post.channels = [...kept, ...added];
  };

  // The reader looked in Buffer, and the post isn't there.
  clear = ({ token }: BufferDelivery) =>
    this.attempt(() =>
      this.call('clear', {
        token,
        abandonedBefore: abandonedBefore().toISOString(),
      }),
    );

  setCaption = (value: string) => {
    this.post.caption = value;
  };

  setMediaUrl = (value: string) => {
    this.post.mediaUrl = value.trim();
  };

  setMediaAlt = (value: string) => {
    this.post.mediaAlt = value;
  };

  setDueAt = (value: string | undefined) => {
    // No zone in the string, so it is read on the reader's own clock.
    this.post.dueAt = (value ? new Date(value) : undefined) as Date;
  };

  clearDueAt = () => this.setDueAt(undefined);

  fixKey = () => this.fix(this.blocked!);

  fix({ need, operation }: Gate) {
    switch (need) {
      case 'needs-reapproval':
        return this.openWindow('review-changes', operation);
      case 'credential-rejected':
        return this.openWindow('replace-key', operation);
      default:
        return this.openWindow('approve', operation);
    }
  }

  openWindow(
    mode: 'approve' | 'review-changes' | 'replace-key',
    name: OperationName,
  ) {
    let toolContext = this.args.context?.toolContext;
    if (!toolContext) {
      return;
    }
    return this.attempt(async () => {
      await new OpenSecureWindowTool(toolContext).execute({
        mode,
        operation: name,
        cardId: this.post.id,
        reason: KEY_USE,
      });
    });
  }

  <template>
    <div class='buffer-post'>
      <header class='head'>
        <h1>{{@model.cardTitle}}</h1>
        {{#if @model.cardDescription}}<p
            class='quiet'
          >{{@model.cardDescription}}</p>{{/if}}
      </header>

      {{#if this.keyPrompt}}
        <Alert
          @tone='info'
          @title={{this.keyPrompt.title}}
          data-test-buffer-key-prompt
        >
          <:default>{{this.keyPrompt.text}}</:default>
          <:action>
            {{#if this.keyPrompt.action}}
              <Button
                @tone='primary'
                @appearance='accent'
                @size='s'
                {{on 'click' this.fixKey}}
                data-test-buffer-fix-key
              >{{this.keyPrompt.action}}</Button>
            {{/if}}
          </:action>
        </Alert>
      {{/if}}

      {{#if this.problem}}
        <Alert
          @tone='danger'
          @title='That didn’t work'
          role='alert'
          data-test-buffer-problem
        >{{this.problem}}</Alert>
      {{/if}}

      <section class='part' aria-label='The post'>
        <Field @label='Caption' @reserveMessage={{false}} as |controlId|>
          <Textarea
            class='caption'
            @controlId={{controlId}}
            @value={{@model.caption}}
            @placeholder='What do you want to say?'
            @readonly={{this.isFixed}}
            @onInput={{this.setCaption}}
            data-test-buffer-caption
          />
        </Field>
        <Field
          @label='Link to an image or video'
          @hint='Buffer downloads the file, so the link must open without signing in. Files in a Boxel workspace may be refused.'
          as |controlId messageId|
        >
          <Input
            @type='url'
            @controlId={{controlId}}
            @describedBy={{messageId}}
            @value={{@model.mediaUrl}}
            @placeholder='https://example.com/clip.mp4'
            @readonly={{this.isFixed}}
            @onInput={{this.setMediaUrl}}
            data-test-buffer-media
          />
        </Field>
        {{#if (isKind this.kind 'image')}}
          <img
            class='media'
            src={{@model.mediaUrl}}
            alt='{{@model.mediaAlt}}'
          />
          <Field
            @label='Describe the image'
            @hint='Read out to people who can’t see it.'
            as |controlId messageId|
          >
            <Input
              @controlId={{controlId}}
              @describedBy={{messageId}}
              @value={{@model.mediaAlt}}
              @readonly={{this.isFixed}}
              @onInput={{this.setMediaAlt}}
            />
          </Field>
        {{else if (isKind this.kind 'video')}}
          {{! template-lint-disable require-media-caption }}
          <video
            class='media'
            src={{@model.mediaUrl}}
            controls
            preload='metadata'
            aria-label='The video in this post'
          ></video>
        {{/if}}
      </section>

      <section class='part'>
        <div class='part-head'>
          <h2>Channels</h2>
          {{#if this.showsSample}}
            <Chip @label='Sample channels' data-test-buffer-sample />
          {{else if @canEdit}}
            <Button
              @size='s'
              @appearance='outlined'
              @disabled={{this.cannotLoad}}
              @busy={{this.loadChannels.isRunning}}
              {{on 'click' this.load}}
              data-test-buffer-load-channels
            >{{if this.found 'Refresh' 'Show my channels'}}</Button>
          {{/if}}
        </div>
        {{#if this.showsSample}}
          <CheckboxCard
            @label='Sample channels'
            @orientation='horizontal'
            @options={{SAMPLE_CHANNELS}}
            @value={{NONE}}
            @disabled={{true}}
          />
        {{else if this.channelOptions.length}}
          <CheckboxCard
            @label='Channels to post to'
            @orientation='horizontal'
            @options={{this.channelOptions}}
            @value={{this.chosenIds}}
            @disabled={{this.channelsFixed}}
            @onValueChange={{this.choose}}
            data-test-buffer-channels
          />
        {{else if this.found}}
          <p class='quiet'>Buffer has no channels on this account yet. Connect
            one in Buffer, then refresh.</p>
        {{else}}
          <p class='quiet'>No channels chosen yet.</p>
        {{/if}}
      </section>

      <section class='part'>
        <h2>When</h2>
        <div class='row'>
          <DateTimePicker
            @label='Publish at'
            @placeholder='Next free slot'
            @value={{this.dueAt}}
            @disabled={{this.isFixed}}
            @onChange={{this.setDueAt}}
          />
          {{#if @model.dueAt}}
            {{#unless this.isFixed}}
              <Button
                @size='s'
                @appearance='plain'
                {{on 'click' this.clearDueAt}}
              >Use the next free slot</Button>
            {{/unless}}
          {{/if}}
        </div>
      </section>

      {{#if this.rows.length}}
        <section class='part'>
          <div class='part-head'>
            <h2>In Buffer</h2>
            <Button
              @size='s'
              @appearance='outlined'
              @disabled={{this.cannotRefresh}}
              @busy={{this.refresh.isRunning}}
              {{on 'click' this.check}}
              data-test-buffer-refresh
            >Check again</Button>
          </div>
          <ul class='results'>
            {{#each this.rows key='channelId' as |row|}}
              <li data-test-buffer-result={{row.channelId}}>
                <div class='row'>
                  <strong>{{row.name}}</strong>
                  <span class='quiet'>{{row.service}}</span>
                  {{#if row.status}}
                    <Chip
                      @label={{row.status.label}}
                      @tone={{row.status.tone}}
                    />
                  {{/if}}
                  {{#if row.when}}<span class='quiet'>{{row.when}}</span>{{/if}}
                  {{#if row.link}}
                    <Button
                      @size='s'
                      @appearance='link'
                      @href={{row.link}}
                      target='_blank'
                      rel='noopener noreferrer'
                    >See the post</Button>
                  {{/if}}
                </div>
                {{#if row.problem}}
                  <p class='problem'>{{row.problem}}</p>
                {{/if}}
                {{#if row.underWay}}
                  <p class='quiet' data-test-buffer-under-way>Another window is
                    sending this. If that window was closed, come back in 10
                    minutes to clear it.</p>
                {{/if}}
                {{#if row.clearable}}
                  <p>Buffer may or may not have this post. Look there first:
                    sending it again could publish it twice.</p>
                  {{#if this.mayClear}}
                    <Button
                      @size='s'
                      @appearance='outlined'
                      {{on 'click' (fn this.clear row.clearable)}}
                      data-test-buffer-clear
                    >It isn’t in Buffer</Button>
                  {{/if}}
                {{/if}}
              </li>
            {{/each}}
          </ul>
        </section>
      {{/if}}

      {{#if @canEdit}}
        {{#unless this.allSent}}
          <footer class='part'>
            {{#if this.blockers.length}}
              <ul class='quiet' data-test-buffer-blockers>
                {{#each this.blockers as |blocker|}}<li
                  >{{blocker}}</li>{{/each}}
              </ul>
            {{/if}}
            <div class='row'>
              {{#if this.mayQueue}}
                <Button
                  @tone='primary'
                  @appearance='accent'
                  @disabled={{this.cannotQueue}}
                  @busy={{this.send.isRunning}}
                  {{on 'click' this.queue}}
                  data-test-buffer-queue
                >Queue on Buffer</Button>
              {{/if}}
              {{#if this.mayDraft}}
                <Button
                  @appearance='outlined'
                  @disabled={{this.cannotDraft}}
                  {{on 'click' this.saveDraft}}
                  data-test-buffer-draft
                >Save as draft</Button>
              {{/if}}
            </div>
            <p class='quiet'>Queued posts publish by themselves at their time.
              Drafts wait in Buffer until you schedule them there.</p>
          </footer>
        {{/unless}}
      {{/if}}
    </div>
    <style scoped>
      .buffer-post {
        --_bp-measure: 44rem;
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-xl);
        height: 100%;
        overflow-y: auto;
        padding: var(--boxel-sp-xl) var(--boxel-sp-lg);
      }
      .buffer-post > * {
        flex-shrink: 0;
        width: 100%;
        max-width: var(--_bp-measure);
        margin-inline: auto;
      }
      .head,
      .part {
        display: grid;
        gap: var(--boxel-sp-sm);
      }
      h1,
      .results p {
        overflow-wrap: break-word;
      }
      .part-head,
      .row {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .part-head {
        justify-content: space-between;
      }
      .caption {
        min-height: 8rem;
      }
      .media {
        max-width: 100%;
        max-height: 24rem;
        border-radius: var(--boxel-border-radius);
      }
      .quiet {
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-sm);
      }
      .problem {
        color: var(--destructive-ink);
      }
      .results {
        display: grid;
        gap: var(--boxel-sp);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .results li {
        display: grid;
        justify-items: start;
        gap: var(--boxel-sp-2xs);
      }
      footer ul {
        margin: 0;
        padding-left: var(--boxel-sp);
      }
    </style>
  </template>
}

const NONE: string[] = [];

function isKind(kind: MediaKind | undefined, is: MediaKind): boolean {
  return kind === is;
}

// Who a row is for, as both a channel and a delivery name it.
function rowOf({
  channelId,
  name,
  service,
}: BufferChannel | BufferDelivery): Row {
  return { channelId, name, service: serviceName(service) };
}

function asField(channel: FoundChannel): BufferChannel {
  return new BufferChannel({
    channelId: channel.id,
    organizationId: channel.organizationId,
    name: channel.displayName || channel.name,
    service: channel.service,
    channelType: channel.type,
  });
}
