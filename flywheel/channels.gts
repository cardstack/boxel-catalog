// Channels: every place we could promote Boxel or engage, with whether self-promotion is allowed
// and the community's rule. Seeded on 2026-10-19 from the promotion-channel research (18 Oct).
import {
  CardDef,
  FieldDef,
  Component,
  field,
  contains,
  containsMany,
  linksTo,
  getComponent,
  type CardContext,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import TextAreaField from '@cardstack/base/text-area';
import BooleanField from '@cardstack/base/boolean';
import MarkdownField from '@cardstack/base/markdown';
import UrlField from '@cardstack/base/url';
import {
  operation,
  operations,
  params,
  linkTo,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import { realmURL, codeRef } from '@cardstack/runtime-common';
import { tracked } from '@glimmer/tracking';
import { Button } from '@cardstack/pretui/components/button';
import { Input } from '@cardstack/pretui/components/input';
import { SearchInput } from '@cardstack/pretui/components/search-input';
import { FilterChips } from '@cardstack/pretui/components/filter-chips';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';

class ChannelEmbedded extends Component<typeof PromoChannel> {
  <template>
    <div class='ch'>
      <div class='top'>
        <span class='name'>{{@model.name}}</span>
        {{#if @model.audience}}<span class='m'>{{@model.audience}}</span>{{/if}}
        <span class='badge {{if @model.allowSelfPromotion "yes"}}'>
          {{if @model.allowSelfPromotion 'Self-promo OK' 'No self-promo'}}
        </span>
      </div>
      <span class='m'>{{@model.platform}}
        ·
        {{@model.region}}{{#if @model.promoWhen}}
          ·
          {{@model.promoWhen}}{{/if}}</span>
      {{#if @model.rules}}<p class='rules'>{{@model.rules}}</p>{{/if}}
    </div>
    <style scoped>
      .ch {
        display: grid;
        gap: 4px;
        padding: 10px 12px;
      }
      .top {
        display: flex;
        flex-wrap: wrap;
        align-items: baseline;
        gap: 4px 10px;
      }
      .name {
        font-weight: 600;
        font-size: 15px;
      }
      .m {
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .badge {
        margin-left: auto;
        padding: 1px 8px;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 999px;
        font: 600 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .badge.yes {
        background: var(--fw-accent, #131416);
        border-color: var(--fw-accent, #131416);
        color: var(--fw-accent-ink, #fff);
      }
      .rules {
        margin: 0;
        font-size: 14px;
      }
    </style>
  </template>
}

export class PromoChannel extends CardDef {
  static displayName = 'Channel';

  @field name = contains(StringField);
  @field url = contains(StringField);
  /** Where its people are, e.g. "Global" or a city. Channels are grouped by it. */
  @field region = contains(StringField);
  /** Reddit, Launch platform, Content platform, Community, Discord, Event. */
  @field platform = contains(StringField);
  /** Approximate size, e.g. "~868k". */
  @field audience = contains(StringField);
  @field allowSelfPromotion = contains(BooleanField);
  /** When self-promo is allowed: "Any time", "One post only", "Promo threads or days only"; empty when it isn't. */
  @field promoWhen = contains(StringField);
  /** The community's rule, in a line or two. Check it before posting; rules change. */
  @field rules = contains(TextAreaField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: PromoChannel) {
      return this.name ?? 'Channel';
    },
  });

  static embedded = ChannelEmbedded;
}

// ── Filter ────────────────────────────────────────────────────────────────
// One filter for both lists of channels: the Channels section and the Channel finder.
export type ChannelShow = 'all' | 'promo' | 'engage';
export const CHANNEL_SHOW: { value: ChannelShow; label: string }[] = [
  { value: 'all', label: 'All' },
  { value: 'promo', label: 'Self-promo OK' },
  { value: 'engage', label: 'Engage only' },
];
export function filterChannels(
  channels: PromoChannel[],
  show: ChannelShow,
  search: string,
): PromoChannel[] {
  let q = search.trim().toLowerCase();
  return channels.filter(
    (c) =>
      (show === 'all' || (show === 'promo') === !!c.allowSelfPromotion) &&
      (!q ||
        [c.name, c.platform, c.region, c.rules, c.promoWhen].some((v) =>
          (v ?? '').toLowerCase().includes(q),
        )),
  );
}

// ── Posts ─────────────────────────────────────────────────────────────────
// A post for one channel, written in markdown, with links to its attachments. Nothing posts from
// here: copy it, post it by hand in the channel, then record the link.

export class Attachment extends FieldDef {
  static displayName = 'Attachment';
  @field label = contains(StringField);
  @field url = contains(UrlField);
}

const status = (m: { status?: string | null }) => m.status ?? 'Draft';

class PostEmbedded extends Component<typeof ChannelPost> {
  <template>
    <div class='p'>
      <span class='t'>{{if @model.title @model.title 'Untitled post'}}</span>
      <span class='m'>{{status @model}}{{#if @model.channel}}
          ·
          {{@model.channel.name}}{{/if}}</span>
    </div>
    <style scoped>
      .p {
        display: grid;
        gap: 2px;
        padding: 10px 12px;
      }
      .t {
        font-weight: 600;
        font-size: 15px;
      }
      .m {
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
    </style>
  </template>
}

class PostIsolated extends Component<typeof ChannelPost> {
  @tracked link = '';
  @tracked copied = false;

  get text() {
    let m = this.args.model;
    let files = (m.attachments ?? [])
      .filter((a) => a?.url)
      .map((a) => `- ${a.label ? `${a.label}: ` : ''}${a.url}`);
    return [m.body ?? '', files.length ? `\n${files.join('\n')}` : '']
      .join('')
      .trim();
  }
  get posted() {
    return status(this.args.model) === 'Posted';
  }
  copy = async () => {
    await navigator.clipboard.writeText(this.text);
    this.copied = true;
  };
  setLink = (v: string) => (this.link = v);
  markPosted = () => {
    let m = this.args.model as ChannelPost;
    let link = this.link.trim();
    if (link) m.postedUrl = link;
    m.status = 'Posted';
  };

  <template>
    <article class='page'>
      <span class='eyebrow'>Channel post · {{status @model}}</span>
      <h1>{{if @model.title @model.title 'Untitled post'}}</h1>

      {{#if @model.channel}}
        <div class='channel'><@fields.channel @format='embedded' /></div>
      {{else}}
        <p class='m'>No channel yet. Edit the card to pick one.</p>
      {{/if}}

      <section class='body' aria-label='Post'>
        {{#if @model.body}}<@fields.body />{{else}}<p class='m'>Empty. Edit the
            card to write the post in markdown.</p>{{/if}}
      </section>

      {{#if @model.attachments.length}}
        <section aria-label='Attachments'>
          <h2>Attachments</h2>
          <ul class='files'>
            {{#each @model.attachments as |file|}}
              <li><a
                  href={{file.url}}
                  target='_blank'
                  rel='noopener noreferrer'
                >{{if file.label file.label file.url}}</a></li>
            {{/each}}
          </ul>
        </section>
      {{/if}}

      <div class='actions'>
        <Button @appearance='outlined' {{on 'click' this.copy}}>{{if
            this.copied
            'Copied'
            'Copy post and links'
          }}</Button>
        {{#if @model.channel.url}}
          <Button
            @appearance='outlined'
            @href={{@model.channel.url}}
            target='_blank'
            rel='noopener noreferrer'
          >Open the channel</Button>
        {{/if}}
      </div>

      {{#if this.posted}}
        <p class='m'>Posted{{#if @model.postedUrl}}:
            <a
              href={{@model.postedUrl}}
              target='_blank'
              rel='noopener noreferrer'
            >{{@model.postedUrl}}</a>{{/if}}</p>
      {{else}}
        <div class='posted'>
          <div class='link'><Input
              @type='url'
              @placeholder='Link to the live post'
              @value={{this.link}}
              @onInput={{this.setLink}}
              aria-label='Link to the live post'
            /></div>
          <Button @appearance='accent' {{on 'click' this.markPosted}}>Mark
            posted</Button>
        </div>
      {{/if}}
    </article>
    <style scoped>
      .page {
        display: grid;
        gap: 14px;
        max-width: 760px;
        padding: 24px 16px;
        margin: 0 auto;
      }
      .eyebrow {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      h1 {
        margin: 0;
        font: 500 30px/1.15 var(--fw-display, sans-serif);
      }
      h2 {
        margin: 0 0 6px;
        font: 500 18px var(--fw-display, sans-serif);
      }
      .channel,
      .body {
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 12px;
        background: var(--fw-panel, #fff);
        overflow: hidden;
      }
      .body {
        padding: 4px 16px;
      }
      .files {
        margin: 0;
        padding-left: 18px;
      }
      .m {
        margin: 0;
        font-size: 14px;
        color: var(--fw-muted, #5f5d57);
      }
      .actions,
      .posted {
        display: flex;
        flex-wrap: wrap;
        gap: 8px;
      }
      .link {
        flex: 1 1 15rem;
      }
    </style>
  </template>
}

export class ChannelPost extends CardDef {
  static displayName = 'Channel post';

  @field title = contains(StringField);
  @field channel = linksTo(PromoChannel);
  /** The post itself, in markdown. */
  @field body = contains(MarkdownField);
  /** Links to images, videos or files that go with the post. */
  @field attachments = containsMany(Attachment);
  /** "Draft" or "Posted". */
  @field status = contains(StringField);
  @field postedUrl = contains(UrlField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: ChannelPost) {
      return this.title ?? 'Channel post';
    },
  });

  static embedded = PostEmbedded;
  static isolated = PostIsolated;
}

// ── Finder ────────────────────────────────────────────────────────────────
// One card to find a channel to engage in, and start a post for it.

// @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
const here = import.meta.url;
const query = (name: string, sortBy: string) =>
  ({
    filter: { type: codeRef(here, './channels', name) },
    sort: [{ on: codeRef(here, './channels', name), by: sortBy }],
    page: { size: 100 },
  }) as never;

class FinderIsolated extends Component<typeof ChannelFinder> {
  @tracked q = '';
  @tracked show: ChannelShow = 'engage';
  @tracked error = '';

  get realms() {
    let r = (this.args.model as any)?.[realmURL]?.href;
    return r ? [r] : [];
  }
  channelData = this.args.context?.getCards(
    this,
    () => query('PromoChannel', 'name'),
    () => this.realms,
    { isLive: true },
  );
  postData = this.args.context?.getCards(
    this,
    () => query('ChannelPost', 'title'),
    () => this.realms,
    { isLive: true },
  );

  get channels() {
    return filterChannels(
      (this.channelData?.instances ?? []) as PromoChannel[],
      this.show,
      this.q,
    );
  }
  get posts() {
    return ((this.postData?.instances ?? []) as ChannelPost[]).filter(
      (p) => status(p) !== 'Posted',
    );
  }
  search = (v: string) => (this.q = v);
  setShow = (s: string) => (this.show = s as ChannelShow);
  showOptions = CHANNEL_SHOW;
  open = (c: CardDef, format = 'isolated') =>
    (this.args as any).viewCard?.(c, format);
  write = async (c: PromoChannel) => {
    this.error = '';
    try {
      let r: any = await (operations(this.args.model) as any).writePost({
        channel: c.id,
        title: `Post for ${c.name}`,
      });
      let made = Array.isArray(r)
        ? r[0]
        : (r?.['atomic:results']?.[0] ?? r?.results?.[0] ?? r);
      let id = made?.id ?? made?.data?.id ?? made?.url;
      if (!id)
        throw new Error(
          'The post was created but could not be opened. Find it under Posts in progress.',
        );
      let card = await (
        this.args.context as CardContext | undefined
      )?.store?.get(id);
      if (card && !(card instanceof Error)) this.open(card as CardDef, 'edit');
    } catch (e: any) {
      this.error = e?.message ?? String(e);
    }
  };

  <template>
    <article class='page'>
      <h1>{{if @model.title @model.title 'Find a channel'}}</h1>
      <p class='lede'>Search the channels, then write a post for one.
        Engage-only channels take replies and answers, not promotion.</p>

      {{#if this.posts.length}}
        <section aria-label='Posts in progress'>
          <h2>Posts in progress · {{this.posts.length}}</h2>
          <div class='list'>
            {{#each this.posts key='id' as |p|}}
              <button
                type='button'
                class='row'
                {{on 'click' (fn this.open p 'isolated')}}
              >{{#let (this.cmp p) as |C|}}<C
                    @format='embedded'
                    @displayContainer={{false}}
                  />{{/let}}</button>
            {{/each}}
          </div>
        </section>
      {{/if}}

      <SearchInput
        @placeholder='Search: reddit, discord, malaysia, claude, karma…'
        @value={{this.q}}
        @onInput={{this.search}}
        aria-label='Search channels'
        data-test-channel-search
      />
      <FilterChips
        @options={{this.showOptions}}
        @value={{this.show}}
        @onValueChange={{this.setShow}}
        @label='Show'
      />
      {{#if this.error}}<p class='err' role='alert'>{{this.error}}</p>{{/if}}

      <p class='m'>{{this.channels.length}} channels</p>
      <div class='list'>
        {{#each this.channels key='id' as |c|}}
          <div class='row ch' data-test-channel={{c.name}}>
            <button
              type='button'
              class='open'
              {{on 'click' (fn this.open c 'isolated')}}
            >
              {{#let (this.cmp c) as |C|}}<C
                  @format='embedded'
                  @displayContainer={{false}}
                />{{/let}}
            </button>
            <Button
              class='write'
              @size='s'
              @appearance='outlined'
              {{on 'click' (fn this.write c)}}
            >Write post</Button>
          </div>
        {{else}}
          <p class='m pad'>No channel matches.</p>
        {{/each}}
      </div>
    </article>
    <style scoped>
      .page {
        display: grid;
        gap: 12px;
        max-width: 860px;
        padding: 24px 16px;
        margin: 0 auto;
      }
      h1 {
        margin: 0;
        font: 500 32px/1.1 var(--fw-display, sans-serif);
      }
      h2 {
        margin: 0 0 6px;
        font: 500 18px var(--fw-display, sans-serif);
      }
      .lede,
      .m {
        margin: 0;
        font-size: 14px;
        color: var(--fw-muted, #5f5d57);
      }
      .pad {
        padding: 12px;
      }
      .err {
        margin: 0;
        font-size: 14px;
        font-weight: 600;
      }
      .write {
        margin-right: 0.75rem;
      }
      .list {
        display: grid;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 14px;
        background: var(--fw-panel, #fff);
        overflow: hidden;
      }
      .row {
        all: unset;
        box-sizing: border-box;
        width: 100%;
        cursor: pointer;
        border-top: 1px solid var(--fw-line-soft, #eae9e4);
      }
      .row:first-child {
        border-top: 0;
      }
      .ch {
        display: flex;
        align-items: center;
        cursor: default;
      }
      .open {
        all: unset;
        flex: 1;
        min-width: 0;
        cursor: pointer;
      }
      .row:hover,
      .open:hover {
        background: var(--fw-sunk, #fafaf8);
      }
      .row:focus-visible,
      .open:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
        outline-offset: 2px;
      }
    </style>
  </template>

  cmp = (c: CardDef) => getComponent(c);
}

export class ChannelFinder extends CardDef {
  static displayName = 'Channel finder';
  @field title = contains(StringField);

  /** "Write post" on a channel: a Draft post linked to it, opened for editing. */
  @operation static writePost = {
    base: 'create',
    of: ChannelPost,
    params: { channel: linkTo(PromoChannel), title: StringField },
    fill: {
      channel: params('channel'),
      title: params('title'),
      status: 'Draft',
    },
  } satisfies OperationDeclaration;

  static isolated = FinderIsolated;
}
