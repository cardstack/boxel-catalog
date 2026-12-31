// Flywheel: the app. One card that lays out everything the realm knows, as a day's work:
// what needs you, what X is talking about, what the agents are researching, and the plan.
//
// Every write goes through a card operation (the same ones agents call from the CLI), and the
// four "new …" operations live here so anything created from the app lands in this realm.
import {
  CardDef,
  Component,
  field,
  contains,
  getComponent,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import TextAreaField from '@cardstack/base/text-area';
import DateTimeField from '@cardstack/base/datetime';
import {
  operation,
  operations,
  params,
  actor,
  linkTo,
  bxl,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import { realmURL, codeRef } from '@cardstack/runtime-common';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { Button } from '@cardstack/pretui/components/button';
import { Callout } from '@cardstack/pretui/components/callout';
import {
  PostSample,
  Conversation,
  ResearchRequest,
  Interpretation,
  PostReading,
  Engager,
} from './research';
import { Play } from './playbook';
import { Account, Creator, Voice, Deal } from './network';
import { Idea, PostDraft } from './plan';
import { Format, Series, MediaAsset } from './craft';
import { Shipped, Launch, MorningShow, Ramble } from './launch';
import { PromoChannel } from './channels';
import { Todo } from './todo';
import type { FwData, SectionId } from './sections/context';
import { DailySection } from './sections/daily';
import { BoardSection } from './sections/board';
import { ComposeSection } from './sections/compose';
import { MediaSection } from './sections/media';
import { RambleSection } from './sections/ramble';
import { StudioSection } from './sections/studio';
import { PulseSection } from './sections/pulse';
import { PlaybooksSection } from './sections/playbooks';
import { NetworkSection } from './sections/network';
import { ChannelsSection } from './sections/channels';
import { PostsSection } from './sections/posts';
import { TodaySection } from './sections/today';
import { IdeasSection } from './sections/ideas';
import { OutcomesSection } from './sections/outcomes';
import { SinceStrip } from './kit/since-strip';
import { RubricSection } from './sections/rubric';
import { SignalChip } from './kit/signal-chip';
import { EvidenceSection } from './sections/evidence';
import { OverviewSection } from './sections/overview';
import { FlywheelMark, SandboxPill } from './shared';

// @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
const here = import.meta.url;
const NOW_ISO = bxl`. + { at: TEXT(NOW(); "yyyy-mm-dd") + "T" + TEXT(NOW(); "hh:mm:ss") + "Z" }`;

// The app is organized by the four daily jobs, plus a morning screen:
// Today · Trends (learn what X is arguing about) · Performance (how our posts did) ·
// Plan (turn trends into posts) · Ship (what Boxel shipped, as content).
type Group = 'today' | 'trends' | 'performance' | 'plan' | 'ship';
const GROUPS: {
  id: Group;
  label: string;
  views: { id: SectionId; label: string }[];
}[] = [
  {
    id: 'today',
    label: 'Today',
    views: [
      { id: 'today', label: 'Today' },
      { id: 'rubric', label: 'How to read the color' },
    ],
  },
  {
    id: 'trends',
    label: 'Trends',
    views: [
      { id: 'pulse', label: 'Conversations' },
      { id: 'evidence', label: 'Reads' },
      { id: 'playbooks', label: 'What works' },
    ],
  },
  {
    id: 'performance',
    label: 'Performance',
    views: [
      { id: 'posts', label: 'Our posts' },
      { id: 'outcomes', label: 'Outcomes' },
      { id: 'overview', label: 'Campaign' },
    ],
  },
  {
    id: 'plan',
    label: 'Plan',
    views: [
      { id: 'ideas', label: 'Ideas' },
      { id: 'board', label: 'Board' },
      { id: 'compose', label: 'Compose' },
      { id: 'studio', label: 'Approve' },
      { id: 'network', label: 'Network' },
      { id: 'channels', label: 'Channels' },
    ],
  },
  {
    id: 'ship',
    label: 'Ship',
    views: [
      { id: 'daily', label: 'Shipped & launches' },
      { id: 'media', label: 'Media' },
      { id: 'ramble', label: 'Ramble' },
    ],
  },
];
const groupOf = (s: SectionId): Group =>
  GROUPS.find((g) => g.views.some((v) => v.id === s))?.id ?? 'today';
const SECTION_IDS = GROUPS.flatMap((g) => g.views.map((v) => v.id));
function initialSection(): SectionId {
  try {
    let v = window.localStorage.getItem('flywheel.section') as SectionId | null;
    if (v && SECTION_IDS.includes(v)) return v;
  } catch {
    // no storage: fall through
  }
  return 'today';
}
/** The view each group last showed, so a group tab returns to it. */
function lastViews(): Partial<Record<Group, SectionId>> {
  try {
    return JSON.parse(window.localStorage.getItem('flywheel.views') ?? '{}');
  } catch {
    return {};
  }
}

const ref = (path: string, name: string) => codeRef(here, path, name);
/** The most cards a search answers at once. */
const PAGE = 100;
const countOf = (search: any): number => search?.meta?.page?.total ?? 0;
const all = (
  path: string,
  name: string,
  sortBy?: string,
  direction: 'asc' | 'desc' = 'asc',
  number = 0,
) =>
  ({
    filter: { type: ref(path, name) },
    ...(sortBy
      ? { sort: [{ on: ref(path, name), by: sortBy, direction }] }
      : {}),
    page: { size: PAGE, number },
  }) as any;

class AppIsolated extends Component<typeof FlywheelApp> implements FwData {
  @tracked section: SectionId = initialSection();
  @tracked busy = '';
  @tracked error = '';
  @tracked notice = '';

  get realms() {
    let r = (this.args.model as any)?.[realmURL]?.href;
    return r ? [r] : [];
  }
  /** A live search over this realm. An undefined query searches nothing until there is one. */
  search = (query: () => any) =>
    this.args.context?.getCards(this, query, () => this.realms, {
      isLive: true,
    });
  load = (
    path: string,
    name: string,
    sortBy?: string,
    direction: 'asc' | 'desc' = 'asc',
  ) => this.search(() => all(path, name, sortBy, direction));
  /**
   * A search answers at most a page of cards: collections that outgrow that load several. The pages
   * after the first wait for its count, so a small campaign runs one search here.
   */
  loadPaged = (
    path: string,
    name: string,
    sortBy: string,
    direction: 'asc' | 'desc',
    pages: number,
  ) => {
    let first = this.load(path, name, sortBy, direction);
    let rest = Array.from({ length: pages - 1 }, (_v, i) =>
      this.search(() =>
        countOf(first) > (i + 1) * PAGE
          ? all(path, name, sortBy, direction, i + 1)
          : undefined,
      ),
    );
    return [first, ...rest];
  };
  /**
   * One page of a collection, and when there is more than a page, the cards still in an `open`
   * state as well: finished work never pushes something waiting out of sight.
   * ponytail: one page of open cards; use loadPaged's pages here if a campaign holds over 100 open.
   */
  loadOpen = (
    path: string,
    name: string,
    sortBy: string,
    direction: 'asc' | 'desc',
    open: string[],
  ) => {
    let first = this.load(path, name, sortBy, direction);
    let waiting = this.search(() =>
      countOf(first) > PAGE
        ? {
            ...all(path, name, sortBy, direction),
            filter: { on: ref(path, name), in: { status: open } },
          }
        : undefined,
    );
    return [first, waiting];
  };

  convData = this.load('./research', 'Conversation', 'rank');
  requestData = this.loadOpen(
    './research',
    'ResearchRequest',
    'requestedAt',
    'desc',
    ['Draft', 'Ready', 'Claimed', 'Needs clarification', 'Delivered'],
  );
  sampleData = this.loadPaged(
    './research',
    'PostSample',
    'postedAt',
    'desc',
    6,
  );
  readingData = this.loadPaged(
    './research',
    'PostReading',
    'capturedAt',
    'asc',
    4,
  );
  engagerData = this.loadPaged('./research', 'Engager', 'followers', 'desc', 8);
  readData = this.load('./research', 'Interpretation', 'interpretedAt', 'desc');
  draftData = this.loadOpen('./plan', 'PostDraft', 'scheduledFor', 'asc', [
    'Drafting',
    'Needs review',
    'Changes requested',
    'Approved',
  ]);
  // The Ideas page has a tab for every status, so the decided ones load too.
  ideaData = this.loadPaged('./plan', 'Idea', 'heardAt', 'desc', 6);
  playData = this.load('./playbook', 'Play', 'code');
  accountData = this.load('./network', 'Account', 'handle');
  creatorData = this.load('./network', 'Creator', 'name');
  voiceData = this.load('./network', 'Voice', 'name');
  dealData = this.load('./network', 'Deal', 'slotAt');
  formatData = this.load('./craft', 'Format', 'rank', 'desc');
  seriesData = this.load('./craft', 'Series', 'name');
  mediaData = this.load('./craft', 'MediaAsset', 'title');
  shippedData = this.load('./launch', 'Shipped', 'shippedOn', 'desc');
  launchData = this.load('./launch', 'Launch', 'day');
  showData = this.load('./launch', 'MorningShow', 'day', 'desc');
  rambleData = this.load('./launch', 'Ramble', 'recordedAt', 'desc');
  channelData = this.load('./channels', 'PromoChannel', 'name');
  todoData = this.load('./todo', 'Todo', 'step');

  list<T>(r: any): T[] {
    if (Array.isArray(r)) {
      let seen = new Set<string>();
      return r
        .flatMap((x) => (x?.instances ?? []) as T[])
        .filter((c: any) => c && !seen.has(c.id) && (seen.add(c.id), true));
    }
    return ((r?.instances ?? []) as T[]).filter(Boolean);
  }
  get convs() {
    return this.list<Conversation>(this.convData);
  }
  get requests() {
    return this.list<ResearchRequest>(this.requestData);
  }
  get samples() {
    return this.list<PostSample>(this.sampleData);
  }
  /** The triage inbox: research rows only. Our own posts (captureLabel "owned") are tracked on Our posts. */
  get newSamples() {
    return this.samples.filter(
      (p) => (p.triage ?? 'New') === 'New' && p.captureLabel !== 'owned',
    );
  }
  get readings() {
    return this.list<PostReading>(this.readingData);
  }
  get engagers() {
    return this.list<Engager>(this.engagerData);
  }
  get reads() {
    return this.list<Interpretation>(this.readData);
  }
  get drafts() {
    return this.list<PostDraft>(this.draftData);
  }
  get ideas() {
    return this.list<Idea>(this.ideaData);
  }
  get plays() {
    return this.list<Play>(this.playData);
  }
  get accounts() {
    return this.list<Account>(this.accountData);
  }
  get creators() {
    return this.list<Creator>(this.creatorData);
  }
  get voices() {
    return this.list<Voice>(this.voiceData);
  }
  get deals() {
    return this.list<Deal>(this.dealData);
  }
  get formats() {
    return this.list<Format>(this.formatData);
  }
  get series() {
    return this.list<Series>(this.seriesData);
  }
  get media() {
    return this.list<MediaAsset>(this.mediaData);
  }
  get shipped() {
    return this.list<Shipped>(this.shippedData);
  }
  get launches() {
    return this.list<Launch>(this.launchData);
  }
  get shows() {
    return this.list<MorningShow>(this.showData);
  }
  get rambles() {
    return this.list<Ramble>(this.rambleData);
  }
  get channels() {
    return this.list<PromoChannel>(this.channelData);
  }
  get todos() {
    return this.list<Todo>(this.todoData);
  }
  get loading() {
    return [this.convData, ...this.draftData, ...this.requestData].some(
      (r) => r?.isLoading,
    );
  }

  get app() {
    return this.args.model as any;
  }
  get now() {
    return new Date();
  }
  get launch() {
    return this.args.model.launchAt
      ? new Date(this.args.model.launchAt as any)
      : null;
  }
  get daysToLaunch() {
    return this.launch
      ? Math.max(
          0,
          Math.ceil((this.launch.getTime() - this.now.getTime()) / 864e5),
        )
      : 0;
  }

  cmp = (c: CardDef) => getComponent(c);
  open = (c: CardDef, e?: Event) => {
    e?.stopPropagation?.();
    (this.args as any).viewCard?.(c, 'isolated');
  };
  go = (s: SectionId) => {
    this.section = s;
    this.error = '';
    this.notice = '';
    try {
      window.localStorage.setItem('flywheel.section', s);
      window.localStorage.setItem(
        'flywheel.views',
        JSON.stringify({ ...lastViews(), [groupOf(s)]: s }),
      );
    } catch {
      // storage is a convenience only
    }
  };
  goGroup = (g: Group) => {
    let group = GROUPS.find((x) => x.id === g)!;
    let last = lastViews()[g];
    this.go(
      last && group.views.some((v) => v.id === last) ? last : group.views[0].id,
    );
  };
  run = async (key: string, fn: () => Promise<unknown>, done?: string) => {
    this.busy = key;
    this.error = '';
    this.notice = '';
    try {
      await fn();
      if (done) this.notice = done;
    } catch (e: any) {
      this.error = e?.message ?? String(e);
    } finally {
      this.busy = '';
    }
  };
  isBusy = (key: string) => this.busy === key;
  getCard = async (id: string) => {
    let c = await (this.args.context as any)?.store?.get(id);
    if (!c || c instanceof Error || c?.isCardError)
      throw new Error(`Couldn't load ${id}`);
    return c;
  };
  notify = (m: string) => {
    this.notice = m;
  };
  dismiss = () => {
    this.error = '';
    this.notice = '';
  };
  get appOps() {
    return operations(this.args.model) as any;
  }

  // ── navigation ───────────────────────────────────────────────────────────
  get needsReview() {
    return this.drafts.filter(
      (d) =>
        !d.isApproved &&
        ['Needs review', 'Changes requested'].includes(d.status ?? ''),
    );
  }
  get group(): Group {
    return groupOf(this.section);
  }
  get groupNav() {
    return GROUPS.map((g) => ({
      id: g.id,
      label: g.label,
      on: g.id === this.group,
      badge: g.id === 'today' ? this.needsYou || null : null,
    }));
  }
  get subNav() {
    let g = GROUPS.find((x) => x.id === this.group);
    return g && g.views.length > 1
      ? g.views.map((v) => ({ ...v, on: v.id === this.section }))
      : [];
  }
  /** One count for everything waiting on a person: drafts to approve, ideas to decide, Grok's questions. */
  get needsYou() {
    return (
      this.needsReview.length +
      this.ideas.filter((i) => (i.status ?? 'Heard') === 'Heard').length +
      this.requests.filter((r) => r.status === 'Needs clarification').length
    );
  }
  keySig = { level: 1 as const, why: '' };
  keySig2 = { level: 2 as const, why: '' };
  keySig3 = { level: 3 as const, why: '' };
  keySig4 = { level: 4 as const, why: '' };
  get isTrends() {
    return this.group === 'trends';
  }
  is = (s: SectionId) => this.section === s;

  <template>
    <div class='fw'>
      <header class='mast'>
        <button
          type='button'
          class='brand'
          {{on 'click' (fn this.go 'today')}}
        ><FlywheelMark @size={{28}} /><span
            class='word'
          >flywheel</span></button>
        <span class='campaign'>{{if
            @model.campaign
            @model.campaign
            'Campaign'
          }}</span>
        <nav class='nav' aria-label='Flywheel'>
          {{#each this.groupNav as |g|}}
            <button
              type='button'
              class='tab {{if g.on "on"}}'
              aria-current={{if g.on 'page'}}
              {{on 'click' (fn this.goGroup g.id)}}
            >{{g.label}}{{#if g.badge}}<span
                  class='badge'
                  data-test-needs-you
                >{{g.badge}}</span>{{/if}}</button>
          {{/each}}
        </nav>
        <span class='right'>
          <button
            type='button'
            class='keylink'
            title='Color means signal: how to read it'
            {{on 'click' (fn this.go 'rubric')}}
          ><SignalChip @signal={{this.keySig}} @size='dot' /><SignalChip
              @signal={{this.keySig2}}
              @size='dot'
            /><SignalChip @signal={{this.keySig3}} @size='dot' /><SignalChip
              @signal={{this.keySig4}}
              @size='dot'
            />Signal key</button>
          <SandboxPill />
        </span>
        {{#if this.subNav.length}}
          <nav class='subnav' aria-label='{{this.group}} views'>
            {{#each this.subNav as |v|}}
              <button
                type='button'
                class='sub {{if v.on "on"}}'
                aria-current={{if v.on 'page'}}
                {{on 'click' (fn this.go v.id)}}
              >{{v.label}}</button>
            {{/each}}
          </nav>
        {{/if}}
      </header>

      <main class='main'>
        {{#if this.error}}
          <div class='banner'><Callout
              @tone='danger'
            >{{this.error}}</Callout><Button
              @size='xs'
              @appearance='plain'
              {{on 'click' this.dismiss}}
            >Dismiss</Button></div>
        {{/if}}
        {{#if this.notice}}
          <div class='banner'><Callout
              @tone='success'
            >{{this.notice}}</Callout><Button
              @size='xs'
              @appearance='plain'
              {{on 'click' this.dismiss}}
            >Dismiss</Button></div>
        {{/if}}
        {{#if this.isTrends}}<div class='since-wrap'><SinceStrip
              @fw={{this}}
            /></div>{{/if}}
        {{#if (this.is 'today')}}<TodaySection @fw={{this}} />{{/if}}
        {{#if (this.is 'rubric')}}<RubricSection @fw={{this}} />{{/if}}
        {{#if (this.is 'ideas')}}<IdeasSection @fw={{this}} />{{/if}}
        {{#if (this.is 'outcomes')}}<OutcomesSection @fw={{this}} />{{/if}}
        {{#if (this.is 'daily')}}<DailySection @fw={{this}} />{{/if}}
        {{#if (this.is 'board')}}<BoardSection @fw={{this}} />{{/if}}
        {{#if (this.is 'compose')}}<ComposeSection @fw={{this}} />{{/if}}
        {{#if (this.is 'media')}}<MediaSection @fw={{this}} />{{/if}}
        {{#if (this.is 'ramble')}}<RambleSection @fw={{this}} />{{/if}}
        {{#if (this.is 'studio')}}<StudioSection @fw={{this}} />{{/if}}
        {{#if (this.is 'pulse')}}<PulseSection @fw={{this}} />{{/if}}
        {{#if (this.is 'playbooks')}}<PlaybooksSection @fw={{this}} />{{/if}}
        {{#if (this.is 'network')}}<NetworkSection @fw={{this}} />{{/if}}
        {{#if (this.is 'channels')}}<ChannelsSection @fw={{this}} />{{/if}}
        {{#if (this.is 'posts')}}<PostsSection @fw={{this}} />{{/if}}
        {{#if (this.is 'evidence')}}<EvidenceSection @fw={{this}} />{{/if}}
        {{#if (this.is 'overview')}}<OverviewSection @fw={{this}} />{{/if}}
      </main>
      <footer class='foot'>
        <span>Powered by Boxel · open source · creator-powered</span>
        <span>Every number on this page is a card · click it to open the source</span>
      </footer>
    </div>
    <style scoped>
      .fw {
        container-type: inline-size;
        min-height: 100%;
        background: var(--fw-paper, #f4f4f1);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
        font-size: 15px;
        line-height: 1.5;
      }
      .mast {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 10px 22px;
        padding: 12px 28px;
        border-bottom: 1px solid var(--fw-line, #deddd7);
        background: var(--fw-paper, #f4f4f1);
        position: sticky;
        top: 0;
        z-index: 4;
      }
      .brand {
        all: unset;
        display: flex;
        align-items: center;
        gap: 10px;
        cursor: pointer;
      }
      .brand:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
        outline-offset: 4px;
      }
      .word {
        font: 600 18px var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
      }
      .campaign {
        height: 34px;
        display: inline-flex;
        align-items: center;
        padding: 0 12px;
        border-radius: 8px;
        border: 1px solid var(--fw-line, #deddd7);
        background: var(--fw-panel, #fff);
        font-weight: 500;
        font-size: 14px;
      }
      .nav {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 2px;
      }
      .sep {
        width: 1px;
        height: 20px;
        margin: 0 8px;
        background: var(--fw-line-strong, #c9c8c1);
      }
      .tab {
        display: inline-flex;
        align-items: center;
        gap: 6px;
        height: 34px;
        padding: 0 11px;
        border: 0;
        border-radius: 8px;
        background: transparent;
        color: var(--fw-muted, #5f5d57);
        font: 500 14px var(--fw-sans, sans-serif);
        cursor: pointer;
      }
      .tab:hover {
        color: var(--fw-ink, #131416);
      }
      .tab {
        font-size: 15px;
        font-weight: 600;
      }
      .subnav {
        flex: 1 0 100%;
        display: flex;
        flex-wrap: wrap;
        gap: 2px 4px;
        margin: -2px 0 -4px;
      }
      .sub {
        height: 30px;
        padding: 0 10px;
        border: 0;
        border-bottom: 2px solid transparent;
        background: transparent;
        color: var(--fw-muted, #5f5d57);
        font: 500 13px var(--fw-sans, sans-serif);
        cursor: pointer;
      }
      .sub:hover {
        color: var(--fw-ink, #131416);
      }
      .sub.on {
        color: var(--fw-ink, #131416);
        border-bottom-color: var(--fw-ink, #131416);
      }
      .sub:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
        outline-offset: 2px;
      }
      .keylink {
        all: unset;
        cursor: pointer;
        display: inline-flex;
        align-items: center;
        gap: 3px;
        margin-right: 10px;
        font: 500 12px var(--fw-sans, sans-serif);
        color: var(--fw-muted, #5f5d57);
      }
      .keylink:hover {
        color: var(--fw-ink, #131416);
      }
      .keylink:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
        outline-offset: 2px;
      }
      .since-wrap {
        margin-bottom: 20px;
      }
      .tab.on {
        background: var(--fw-panel-2, #efeeea);
        color: var(--fw-ink, #131416);
      }
      .tab:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
      }
      .badge {
        min-width: 18px;
        height: 18px;
        padding: 0 5px;
        border-radius: 9px;
        background: var(--fw-accent, #131416);
        color: var(--fw-accent-ink, #131416);
        font: 600 11px/18px var(--fw-mono, monospace);
        text-align: center;
      }
      .right {
        margin-left: auto;
        display: inline-flex;
        align-items: center;
      }
      .main {
        max-width: 1360px;
        margin: 0 auto;
        padding: 32px 28px 56px;
        display: flex;
        flex-direction: column;
        gap: 28px;
      }
      .banner {
        display: flex;
        gap: 8px;
        align-items: flex-start;
      }
      .banner > :first-child {
        flex: 1;
      }
      .foot {
        max-width: 1360px;
        margin: 0 auto;
        padding: 16px 28px 28px;
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        gap: 8px;
        border-top: 1px solid var(--fw-line, #deddd7);
        font: 11px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      @container (max-width: 620px) {
        .mast,
        .main {
          padding-left: 16px;
          padding-right: 16px;
        }
        .right {
          margin-left: 0;
        }
        /* One swipeable row of tabs instead of four wrapped rows above the content. */
        .nav {
          flex-wrap: nowrap;
          overflow-x: auto;
          scrollbar-width: none;
          margin: 0 -16px;
          padding: 0 16px;
          width: calc(100% + 32px);
        }
        .nav::-webkit-scrollbar {
          display: none;
        }
        .tab {
          flex: none;
        }
        .subnav {
          flex-wrap: nowrap;
          overflow-x: auto;
          scrollbar-width: none;
          margin: 0 -16px;
          padding: 0 16px;
          width: calc(100% + 32px);
        }
        .sub {
          flex: none;
        }
      }
    </style>
  </template>
}

class AppEmbedded extends Component<typeof FlywheelApp> {
  get days() {
    let l = this.args.model.launchAt
      ? new Date(this.args.model.launchAt as any).getTime()
      : 0;
    return l ? Math.max(0, Math.ceil((l - Date.now()) / 864e5)) : null;
  }
  <template>
    <div class='emb'>
      <FlywheelMark @size={{40}} />
      <div class='t'>
        <b>{{@model.title}}</b>
        <span>{{@model.campaign}}{{#if this.days}}
            ·
            {{this.days}}
            days to launch{{/if}}</span>
      </div>
    </div>
    <style scoped>
      .emb {
        display: flex;
        align-items: center;
        gap: 14px;
        padding: 18px 20px;
        background: var(--fw-paper, #f4f4f1);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .t {
        display: flex;
        flex-direction: column;
      }
      b {
        font: 600 20px var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
      }
      span {
        font: 12px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
    </style>
  </template>
}

class AppFitted extends AppEmbedded {
  <template>
    <div class='fit'>
      <FlywheelMark @size={{34}} />
      <b class='w'>flywheel</b>
      <span class='c'>{{@model.campaign}}</span>
      {{#if this.days}}<span class='d'><b>{{this.days}}</b>
          days to launch</span>{{/if}}
    </div>
    <style scoped>
      .fit {
        width: 100%;
        height: 100%;
        display: grid;
        grid-template-rows: auto auto minmax(0, 1fr) auto;
        gap: 4px;
        padding: 14px 16px;
        overflow: hidden;
        background: var(--fw-paper, #f4f4f1);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .w {
        font: 600 20px var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
      }
      .c {
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .d {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
        align-self: end;
      }
      .d b {
        font: 600 18px var(--fw-display, sans-serif);
        color: var(--fw-ink, #131416);
      }
      @container fitted-card (height < 100px) {
        .fit {
          grid-template-columns: auto minmax(0, 1fr);
          grid-template-rows: auto auto;
          align-items: center;
          column-gap: 10px;
        }
        .fit > :first-child {
          grid-row: span 2;
        }
        .c,
        .d {
          display: none;
        }
      }
    </style>
  </template>
}

export class FlywheelApp extends CardDef {
  static displayName = 'Flywheel';
  static prefersWideFormat = true;

  @field title = contains(StringField);
  /** The campaign this realm is running, shown in the masthead. */
  @field campaign = contains(StringField);
  @field lede = contains(TextAreaField);
  @field launchAt = contains(DateTimeField);
  /** Where the Pulse timeline starts. */
  @field horizonStart = contains(DateTimeField);
  @field sweepNote = contains(StringField);
  @field version = contains(NumberField);
  // Campaign targets, read by the Overview. Actuals come from metric sweeps.
  @field targetImpressions = contains(NumberField);
  @field targetReplies = contains(NumberField);
  @field targetBookmarks = contains(NumberField);
  @field targetSignups = contains(NumberField);
  @field budget = contains(NumberField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: FlywheelApp) {
      return this.title ?? 'Flywheel';
    },
  });

  // ── Creates. Anchored on the app card so they land in its realm. ─────────
  @operation static newRequest = {
    base: 'create',
    of: ResearchRequest,
    params: {
      title: StringField,
      question: StringField,
      priority: StringField,
      kind: StringField,
      brief: StringField,
      at: StringField,
    },
    input: NOW_ISO,
    fill: {
      title: params('title'),
      question: params('question'),
      priority: params('priority'),
      kind: params('kind'),
      brief: params('brief'),
      status: 'Draft',
      requestedBy: actor(),
      requestedAt: params('at'),
      callsUsed: 0,
    },
  } satisfies OperationDeclaration;

  @operation static addIdea = {
    base: 'create',
    of: Idea,
    params: {
      quote: StringField,
      proposal: StringField,
      source: StringField,
      heardFrom: StringField,
      target: StringField,
      at: StringField,
    },
    input: NOW_ISO,
    fill: {
      quote: params('quote'),
      proposal: params('proposal'),
      source: params('source'),
      heardFrom: params('heardFrom'),
      target: params('target'),
      status: 'Heard',
      heardAt: params('at'),
    },
  } satisfies OperationDeclaration;

  /**
   * Claude's draft. Lands as Needs review; only a person approves it. Link params can't be null,
   * so only the account is linked here: PostDraft's link operations and `addEvidence` add the rest
   * in a second batch, since a batch can't target a card it is minting (`fw draft` does this).
   */
  @operation static proposeDraft = {
    base: 'create',
    of: PostDraft,
    params: {
      title: StringField,
      text: StringField,
      shape: StringField,
      scheduledFor: StringField,
      mediaNote: StringField,
      move: StringField,
      rationale: StringField,
      account: linkTo(Account),
      at: StringField,
    },
    input: NOW_ISO,
    fill: {
      title: params('title'),
      text: params('text'),
      shape: params('shape'),
      scheduledFor: params('scheduledFor'),
      mediaNote: params('mediaNote'),
      move: params('move'),
      rationale: params('rationale'),
      account: params('account'),
      status: 'Needs review',
      draftedBy: actor(),
      draftedAt: params('at'),
    },
  } satisfies OperationDeclaration;

  /** Ramble's Apply, for an idea that adds a post: a Drafting draft with a blank Claude fills. */
  @operation static draftFromIdea = {
    base: 'create',
    of: PostDraft,
    params: {
      idea: linkTo(Idea),
      account: linkTo(Account),
      title: StringField,
      rationale: StringField,
    },
    fill: {
      title: params('title'),
      text: '[[fill: Claude drafts this from the idea]]',
      rationale: params('rationale'),
      idea: params('idea'),
      account: params('account'),
      status: 'Drafting',
    },
  } satisfies OperationDeclaration;

  /** The Ship feed: something that shipped (a merged PR, a skill, a realm experiment) becomes a Candidate; Claude or a person triages it to Ready or Skipped. */
  @operation static addShipped = {
    base: 'create',
    of: Shipped,
    params: {
      title: StringField,
      ref: StringField,
      refUrl: StringField,
      shippedOn: StringField,
      kind: StringField,
      tier: NumberField,
      summary: StringField,
    },
    fill: {
      title: params('title'),
      ref: params('ref'),
      refUrl: params('refUrl'),
      shippedOn: params('shippedOn'),
      kind: params('kind'),
      tier: params('tier'),
      summary: params('summary'),
      status: 'Candidate',
    },
  } satisfies OperationDeclaration;

  /** Daily: a shipped item dropped on a day becomes that day's launch. */
  @operation static launchShipped = {
    base: 'create',
    of: Launch,
    params: {
      shipped: linkTo(Shipped),
      day: StringField,
      title: StringField,
      kind: StringField,
      tier: NumberField,
    },
    fill: {
      shipped: params('shipped'),
      day: params('day'),
      title: params('title'),
      kind: params('kind'),
      tier: params('tier'),
      status: 'Planned',
    },
  } satisfies OperationDeclaration;

  @operation static newConversation = {
    base: 'create',
    of: Conversation,
    params: {
      name: StringField,
      horizon: StringField,
      kind: StringField,
      rank: NumberField,
      stage: StringField,
      summary: StringField,
      ourAngle: StringField,
      at: StringField,
    },
    input: NOW_ISO,
    fill: {
      name: params('name'),
      horizon: params('horizon'),
      kind: params('kind'),
      rank: params('rank'),
      stage: params('stage'),
      summary: params('summary'),
      ourAngle: params('ourAngle'),
      firstSeen: params('at'),
    },
  } satisfies OperationDeclaration;

  static isolated = AppIsolated;
  static embedded = AppEmbedded;
  static fitted = AppFitted;
}
