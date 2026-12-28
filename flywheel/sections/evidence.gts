// Evidence: the weekly read. Grok fetches raw posts inside a call budget; Claude reads them and
// writes the conclusions. Every claim on this page links back to the rows behind it.
import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { htmlSafe } from '@ember/template';
import { eq } from '@cardstack/boxel-ui/helpers';
import { operations } from '@cardstack/base/operations';
import { Button } from '@cardstack/pretui/components/button';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import { motion } from 'glimmer-motion';
import {
  LogScatter,
  type ScatterPoint,
  type ScatterGroup,
  type ScatterGuide,
} from '../kit/log-scatter';
import type { PostSample, Interpretation, ResearchRequest } from '../research';
import type { Idea } from '../plan';
import type { Play } from '../playbook';
import type { SectionSignature, FwData } from './context';
import {
  compact,
  liftText,
  shortDate,
  PRIORITIES,
  REQUEST_KINDS,
} from '../shared';
import { SignalChip } from '../kit/signal-chip';
import { ownedPosts, metricsOf, accountMedians } from '../kit/owned';
import {
  researchPost,
  ourPost,
  read as readSignal,
  idea as ideaSignal,
  levelName,
  type Level,
  type Signal,
} from '../kit/signal';

// ── Reading a read ──────────────────────────────────────────────────────────
// Claude writes findings as markdown: bold-led paragraphs, usually numbered ("**1. Title.** body").
// These helpers turn that into structure the boards can lay out. Nothing is invented: a block's
// title and summary are the read's own words.

export interface ReadBlock {
  n: number | null;
  title: string;
  summary: string;
  raw: string;
  handles: string[];
}

const plain = (s: string) =>
  s
    .replace(/\*\*/g, '')
    .replace(/`([^`]*)`/g, '$1')
    .replace(/\s+/g, ' ')
    .trim();

function summarize(lines: string[]): string {
  // paragraphs of prose and the list items between them
  let paras: string[] = [];
  let items: string[] = [];
  let cur: string[] = [];
  let flush = () => {
    if (cur.length) paras.push(plain(cur.join(' ')));
    cur = [];
  };
  for (let l of lines) {
    if (/^\s*[-*]\s+/.test(l)) {
      flush();
      items.push(plain(l.replace(/^\s*[-*]\s+/, '')));
    } else if (!l.trim()) flush();
    else cur.push(l);
  }
  flush();
  let lead = paras.find((p) => p && !p.endsWith(':')) ?? '';
  let text = lead || [paras[0], items.join('; ')].filter(Boolean).join(' ');
  if (text.length <= 200) return text;
  let cut = text.slice(0, 200);
  let stop = Math.max(cut.lastIndexOf('. '), cut.lastIndexOf('; '));
  return stop > 80 ? cut.slice(0, stop + 1) : `${cut.slice(0, 197)}…`;
}

export function readBlocks(md: string | null | undefined): ReadBlock[] {
  let out: ReadBlock[] = [];
  let cur: { head: string; lines: string[] } | null = null;
  let close = () => {
    if (!cur) return;
    let m = cur.head.match(/^(\d+)\.\s*(.+)$/);
    let raw = [cur.head, ...cur.lines].join('\n');
    out.push({
      n: m ? Number(m[1]) : null,
      title: plain(m ? m[2] : cur.head).replace(/[:]$/, ''),
      summary: summarize(cur.lines),
      raw,
      handles: [
        ...new Set(
          [...raw.matchAll(/@([A-Za-z0-9_]{2,})/g)].map((x) =>
            x[1].toLowerCase(),
          ),
        ),
      ],
    });
    cur = null;
  };
  for (let line of String(md ?? '').split('\n')) {
    let bold = line.match(/^\*\*(.+?)\*\*[:.]?\s*(.*)$/);
    let caveat = bold ? null : line.match(/^(Caveats?|Gaps)\s*[:.]\s*(.*)$/i);
    if (bold || caveat) {
      close();
      let m = (bold ?? caveat) as RegExpMatchArray;
      cur = { head: m[1], lines: m[2] ? [m[2]] : [] };
    } else if (cur) cur.lines.push(line);
  }
  close();
  return out;
}

const ABOUT = /about the data|caveat|gaps/i;
export const findingsOf = (read: Interpretation | null | undefined) => {
  let all = readBlocks(read?.findings);
  let numbered = all.filter((b) => b.n != null);
  return numbered.length
    ? numbered
    : all.filter(
        (b) => !ABOUT.test(b.title) && !/^examples?\.?$/i.test(b.title),
      );
};
export const aboutOf = (read: Interpretation | null | undefined): string[] => {
  let b = readBlocks(read?.findings).find((x) => ABOUT.test(x.title));
  if (!b) return [];
  let lines = b.raw.split('\n').slice(1);
  let items = lines
    .filter((l) => /^\s*[-*]\s+/.test(l))
    .map((l) => plain(l.replace(/^\s*[-*]\s+/, '')));
  if (items.length) return items;
  return plain(lines.join(' '))
    .split(/(?<=[.!?])\s+(?=[A-Z“"@])/)
    .filter(Boolean)
    .map((x) => x.charAt(0).toUpperCase() + x.slice(1));
};

export interface Recommendation {
  title: string;
  body: string;
  idea: Idea | null;
}
const norm = (s: string | null | undefined) =>
  String(s ?? '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '');
export function recommendationsOf(
  read: Interpretation | null | undefined,
  ideas: Idea[],
): Recommendation[] {
  if (!read) return [];
  let mine = ideas.filter((i) => (i.interpretation as any)?.id === read.id);
  return String(read.recommendations ?? '')
    .split('\n')
    .filter((l) => /^\s*[-*]\s+/.test(l))
    .map((l) => {
      let t = l.replace(/^\s*[-*]\s+/, '');
      let m = t.match(/^\*\*(.+?)\*\*\s*(.*)$/);
      let title = plain(m ? m[1] : t).replace(/[.:]$/, '');
      let body = m ? plain(m[2]) : '';
      let key = norm(title);
      let idea =
        mine.find((i) => {
          let q = norm(i.quote);
          return !!q && (q.startsWith(key) || key.startsWith(q));
        }) ?? null;
      return { title, body, idea };
    });
}

/** A display name for whoever wrote a field: a Matrix id like @sam:example.org becomes "sam". */
export const whoName = (v: unknown, fallback = 'Claude') => {
  let s = String(v ?? '').trim();
  if (!s) return fallback;
  let m = s.match(/^@([^:]+):/);
  return m ? m[1] : s.split(/\s+\(/)[0];
};

/** The newest read: fw.reads is sorted by interpretedAt, newest first. */
export const latestRead = (fw: FwData) => fw.reads[0] ?? null;

/** The rows a read was made from: its request's samples, else the posts it cites. */
export function rowsOf(fw: FwData, read: Interpretation | null): PostSample[] {
  if (!read) return [];
  let rid = (read.request as any)?.id;
  let rows = rid
    ? fw.samples.filter((p) => (p.request as any)?.id === rid)
    : [];
  return rows.length
    ? rows
    : ((read.evidence ?? []) as PostSample[]).filter(Boolean);
}

// ── Categories for the read's chart ─────────────────────────────────────────
// Derived, never assigned by hand: "set aside" and "doubter" from the findings that name those
// handles, "a build or a swap" from that finding plus the cancel-and-build conversation, the take
// from the "software is dead" conversations or the post's own words. Anything else is Other.
export const CATEGORIES: ScatterGroup[] = [
  { id: 'build', label: 'A build or a swap', symbol: 'square' },
  { id: 'take', label: '“Software is dead” take', symbol: 'triangle' },
  { id: 'doubt', label: 'Doubter', symbol: 'diamond' },
  { id: 'other', label: 'Other', symbol: 'circle' },
];
// The legend's shapes, drawn small in ink: category is shape, never hue.
const SHAPE_PATH: Record<string, string> = {
  square: 'M2 2h8v8H2z',
  triangle: 'M6 1.5l5 9H1z',
  diamond: 'M6 1l5 5-5 5-5-5z',
  circle: 'M6 1.5a4.5 4.5 0 1 1 0 9a4.5 4.5 0 1 1 0-9z',
};
const shapePath = (sym: string) => SHAPE_PATH[sym] ?? SHAPE_PATH.circle;
const SIGNAL_KEY = [4, 3, 2, 1].map((level) => ({
  level,
  signal: { level: level as Level, why: '' },
}));

export function categorize(
  fw: FwData,
  read: Interpretation | null,
  rows: PostSample[],
) {
  let blocks = readBlocks(read?.findings);
  let named = (re: RegExp) =>
    new Set(blocks.filter((b) => re.test(b.title)).flatMap((b) => b.handles));
  let setAside = named(/paid|autoplay|set aside|exclude/i);
  let doubters = named(/skeptic|doubt/i);
  let builders = named(/cancel|built my own|swap/i);
  let convNames = new Map<string, string[]>();
  for (let c of fw.convs) {
    for (let p of ((c.evidence ?? []) as PostSample[]).filter(Boolean)) {
      convNames.set(p.id, [
        ...(convNames.get(p.id) ?? []),
        String(c.name ?? ''),
      ]);
    }
  }
  return new Map(
    rows.map((p) => {
      let h = String(p.authorHandle ?? '').toLowerCase();
      let names = (convNames.get(p.id) ?? []).join(' | ');
      let cat = 'other';
      if (setAside.has(h)) cat = 'aside';
      else if (doubters.has(h) || /actually use/i.test(names)) cat = 'doubt';
      else if (builders.has(h) || /cancel|build your own/i.test(names))
        cat = 'build';
      else if (
        /software is dead/i.test(names) ||
        /software is dead/i.test(String(p.text ?? ''))
      )
        cat = 'take';
      return [p.id, cat];
    }),
  );
}

const MEDIA_LABEL: Record<string, string> = {
  none: 'Text only',
  image: 'Image',
  video: 'Video',
  'link-card': 'Link card',
  gif: 'GIF',
  poll: 'Poll',
  mixed: 'Mixed',
};
const median = (xs: number[]) => {
  let s = [...xs].sort((a, b) => a - b);
  let m = Math.floor(s.length / 2);
  return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2;
};
const inc = (i: number) => i + 1;
const sigName = (s: { level: Level | null }) => levelName(s.level);
const showMore = (n: number) => `Show ${n} more`;
const ideaState = (s: string | null | undefined) =>
  `Idea · ${String(s ?? 'Heard').toLowerCase()}`;

export class EvidenceSection extends Component<SectionSignature> {
  @tracked asking = false;
  @tracked title = '';
  @tracked question = '';
  @tracked priority = 'Normal';
  @tracked kind = 'Research';
  @tracked showAllInbox = false;
  @tracked selPost: string | null = null;

  get fw() {
    return this.args.fw;
  }

  // ── New research request ──
  get priorities() {
    return PRIORITIES;
  }
  get kinds() {
    return REQUEST_KINDS.filter((k) => k !== 'Metric capture');
  }
  toggleAsk = () => {
    this.asking = !this.asking;
  };
  setTitle = (e: Event) => {
    this.title = (e.target as HTMLInputElement).value;
  };
  setQuestion = (e: Event) => {
    this.question = (e.target as HTMLTextAreaElement).value;
  };
  setPriority = (e: Event) => {
    this.priority = (e.target as HTMLSelectElement).value;
  };
  setKind = (e: Event) => {
    this.kind = (e.target as HTMLSelectElement).value;
  };
  get cannotAsk() {
    return !this.title.trim() || !this.question.trim();
  }
  submitRequest = async (e: Event) => {
    e.preventDefault();
    if (this.cannotAsk) return;
    let ok = false;
    await this.fw.run(
      'new-request',
      async () => {
        await this.fw.appOps.atomic((b: any) => [
          b.newRequest({
            title: this.title.trim(),
            question: this.question.trim(),
            priority: this.priority,
            kind: this.kind,
            brief: null,
            at: null,
          }),
        ]);
        ok = true;
      },
      'Request saved as a draft. Claude scopes it, then it goes to Grok.',
    );
    if (ok) {
      this.title = '';
      this.question = '';
      this.asking = false;
    }
  };

  // ── Requests ──
  get requests(): ResearchRequest[] {
    let t = (r: ResearchRequest) =>
      new Date((r.requestedAt as any) ?? 0).getTime();
    return this.fw.requests
      .filter((r) => r.status !== 'Cancelled')
      .sort((a, b) => t(a) - t(b));
  }
  get nextToRead(): ResearchRequest | null {
    return this.requests.find((r) => r.status === 'Delivered') ?? null;
  }

  // ── Inbox ──
  get inbox() {
    let all = this.fw.newSamples;
    return {
      total: all.length,
      shown: this.showAllInbox ? all : all.slice(0, 6),
      more: Math.max(0, all.length - 6),
    };
  }
  toggleInbox = () => {
    this.showAllInbox = !this.showAllInbox;
  };
  sampleLine = (p: PostSample) => {
    let bits = [
      p.lift
        ? `${liftText(p.lift)} their usual`
        : `${compact(p.impressions)} views`,
      shortDate(p.postedAt),
    ];
    let r = (p.request as any)?.title;
    if (r) bits.push(r);
    return bits.join(' · ');
  };
  triage = (p: PostSample, name: 'keep' | 'ignore') =>
    this.fw.run(
      `${name}-${p.id}`,
      () => (operations(p) as any)[name]({ note: null }),
      name === 'keep' ? 'Kept as evidence.' : 'Ignored.',
    );
  busyKeep = (p: PostSample) => this.fw.isBusy(`keep-${p.id}`);
  busyIgnore = (p: PostSample) => this.fw.isBusy(`ignore-${p.id}`);

  // ── The read ──
  get read(): Interpretation | null {
    return latestRead(this.fw);
  }
  get readRequest(): ResearchRequest | null {
    let id = (this.read?.request as any)?.id;
    return id ? (this.fw.requests.find((r) => r.id === id) ?? null) : null;
  }
  get rows() {
    return rowsOf(this.fw, this.read);
  }
  get readMeta() {
    let r = this.read;
    if (!r) return [];
    let q = this.readRequest;
    let scope = [`${this.rows.length} posts`];
    if (q?.windowStart && q?.windowEnd)
      scope.push(`${shortDate(q.windowStart)}–${shortDate(q.windowEnd)}`);
    if (q?.minImpressions) scope.push(`≥${compact(q.minImpressions)} views`);
    return [
      `The read · ${shortDate(r.interpretedAt)} · ${whoName(r.interpretedBy)}`,
      scope.join(' · '),
      `Confidence: ${r.confidence ?? '—'}`,
    ].map((s) => s.toUpperCase());
  }
  get cats() {
    return categorize(this.fw, this.read, this.rows);
  }
  get groups() {
    return CATEGORIES;
  }
  get sigKey() {
    return SIGNAL_KEY.map((k) => ({ ...k, name: levelName(k.level as Level) }));
  }
  get readSig() {
    return this.read ? readSignal(this.read) : null;
  }
  get ownedIds() {
    return new Set(ownedPosts(this.fw).map((p) => p.id));
  }
  get medians() {
    return accountMedians(this.fw);
  }
  /** Others' posts on the research rubric; ours against the account's own median (unrated without one). */
  sampleSig = (p: PostSample): Signal => {
    if (!this.ownedIds.has(p.id)) return researchPost(p);
    let m = metricsOf(this.fw, p);
    return ourPost(
      m.views,
      this.medians.get(String(p.authorHandle ?? '').toLowerCase()) ?? null,
      m.saves,
      m.replies,
    );
  };
  ideaSig = (i: Idea) => ideaSignal(i);
  get guides(): ScatterGuide[] {
    return [
      { k: 1, label: '1×', strong: true },
      { k: 10, label: '10×' },
      { k: 100, label: '100× views per follower' },
    ];
  }
  get points(): ScatterPoint[] {
    let cats = this.cats;
    let rows = this.rows.filter(
      (p) => (p.authorFollowers ?? 0) > 0 && (p.impressions ?? 0) > 0,
    );
    let kept = rows.filter((p) => cats.get(p.id) !== 'aside');
    // Label the biggest lifts; a read of posts without baselines labels its most-viewed instead.
    let withLift = kept.filter((p) => p.lift);
    let label = new Set(
      [...withLift]
        .sort((a, b) => (b.lift ?? 0) - (a.lift ?? 0))
        .slice(0, 4)
        .map((p) => p.id),
    );
    let top = [...kept].sort(
      (a, b) => (b.impressions ?? 0) - (a.impressions ?? 0),
    )[0];
    return rows.map((p) => {
      let cat = cats.get(p.id) ?? 'other';
      let lab = label.has(p.id)
        ? `@${p.authorHandle} · ${liftText(p.lift)}`
        : p === top
          ? `@${p.authorHandle} · ${compact(p.impressions)} views`
          : undefined;
      let t = String(p.text ?? '')
        .replace(/\s+/g, ' ')
        .trim();
      return {
        id: p.id,
        x: p.authorFollowers ?? 0,
        y: p.impressions ?? 0,
        group: cat === 'aside' ? 'other' : cat,
        hollow: cat === 'aside',
        level: this.sampleSig(p).level,
        size: label.has(p.id) && cat === 'build' ? 1.3 : 1,
        label: lab,
        sublabel:
          lab && cat === 'doubt' ? `${compact(p.replies)} replies` : undefined,
        detail: {
          title: `@${p.authorHandle ?? '?'} · ${shortDate(p.postedAt)}`,
          body: t.length > 160 ? `${t.slice(0, 157)}…` : t,
          stats: [
            { k: 'views', v: compact(p.impressions) },
            { k: 'followers', v: compact(p.authorFollowers) },
            { k: 'lift', v: p.lift ? liftText(p.lift) : '—' },
            { k: 'signal', v: levelName(this.sampleSig(p).level) },
          ],
          foot:
            cat === 'aside'
              ? 'Set aside in the read · click to open'
              : 'Click to open the post',
        },
      };
    });
  }
  get hollowCount() {
    return this.points.filter((p) => p.hollow).length;
  }
  get unplotted() {
    return this.rows.length - this.points.length;
  }
  pickPoint = (id: string) => {
    this.selPost = id;
    let p = this.rows.find((x) => x.id === id);
    if (p) this.fw.open(p);
  };
  get findings() {
    return findingsOf(this.read);
  }
  get recs() {
    return recommendationsOf(this.read, this.fw.ideas);
  }
  get about() {
    return aboutOf(this.read);
  }
  openRead = () => {
    if (this.read) this.fw.open(this.read);
  };

  // ── Lift by media type ──
  get media() {
    let by = new Map<string, number[]>();
    for (let p of this.fw.samples) {
      if (!p.lift) continue;
      let k = p.mediaType || 'none';
      by.set(k, [...(by.get(k) ?? []), p.lift]);
    }
    let rows = [...by.entries()]
      .map(([k, xs]) => ({
        k,
        label: MEDIA_LABEL[k] ?? k,
        n: xs.length,
        med: median(xs),
      }))
      .sort((a, b) => b.med - a.med);
    let max = rows[0]?.med || 1;
    return rows.map((r, i) => ({
      ...r,
      text: liftText(Math.round(r.med * 10) / 10),
      tone: i === 0 ? 'top' : r.med < max / 3 ? 'warn' : 'mid',
      style: htmlSafe(`width:${Math.max(3, (r.med / max) * 100).toFixed(1)}%`),
    }));
  }
  get liftN() {
    return this.fw.samples.filter((p) => p.lift).length;
  }
  // The play the weakest media type undercuts, when the playbook says so in its own words.
  get mediaPlay(): Play | null {
    let low = this.media[this.media.length - 1];
    if (!low || low.tone !== 'warn') return null;
    let word = low.label.toLowerCase();
    return (
      this.fw.plays.find(
        (p) =>
          p.verdict === 'Challenged' &&
          `${p.name ?? ''} ${p.verdictNote ?? ''}`.toLowerCase().includes(word),
      ) ?? null
    );
  }
  openMediaPlay = () => {
    if (this.mediaPlay) this.fw.open(this.mediaPlay);
  };
  openNext = () => {
    if (this.nextToRead) this.fw.open(this.nextToRead);
  };

  <template>
    <section class='hero'>
      <div class='intro'>
        <h1>Evidence</h1>
        <p class='lede'>Grok fetches raw posts inside a call budget. Claude
          reads them and writes the conclusions. Every claim links back to the
          rows behind it.</p>
      </div>
      <Button
        @appearance='outlined'
        aria-expanded={{if this.asking 'true' 'false'}}
        {{on 'click' this.toggleAsk}}
      >New research request</Button>
    </section>

    {{#if this.asking}}
      <form class='ask' {{on 'submit' this.submitRequest}}>
        <div class='ask-row'>
          <label class='f wide'>
            <span>Title</span>
            <input
              type='text'
              value={{this.title}}
              placeholder='Founders who launched on X this month'
              {{on 'input' this.setTitle}}
            />
          </label>
          <label class='f'>
            <span>Priority</span>
            <select {{on 'change' this.setPriority}}>
              {{#each this.priorities as |pr|}}<option
                  value={{pr}}
                  selected={{eq pr this.priority}}
                >{{pr}}</option>{{/each}}
            </select>
          </label>
          <label class='f'>
            <span>Kind</span>
            <select {{on 'change' this.setKind}}>
              {{#each this.kinds as |k|}}<option
                  value={{k}}
                  selected={{eq k this.kind}}
                >{{k}}</option>{{/each}}
            </select>
          </label>
        </div>
        <label class='f'>
          <span>The one question it must answer</span>
          <textarea
            rows='2'
            placeholder='Which launch posts from founders under 10K followers beat their usual by 10× or more?'
            {{on 'input' this.setQuestion}}
          >{{this.question}}</textarea>
        </label>
        <div class='ask-foot'>
          <span class='fine'>It lands as a draft. Claude scopes the queries,
            window and call budget, then sends it to Grok, read-only.</span>
          <Button
            @appearance='plain'
            type='button'
            {{on 'click' this.toggleAsk}}
          >Cancel</Button>
          <Button
            @appearance='accent'
            @tone='primary'
            @busy={{this.fw.isBusy 'new-request'}}
            @disabled={{this.cannotAsk}}
            type='submit'
          >Save the request</Button>
        </div>
      </form>
    {{/if}}

    <section class='tiles' aria-label='Research requests'>
      {{#each this.requests key='id' as |r|}}
        <button
          type='button'
          class='tile'
          aria-label='Open {{r.title}}'
          {{on 'click' (fn this.fw.open r)}}
        >
          {{#let (this.fw.cmp r) as |C|}}<C
              @format='fitted'
              @displayContainer={{false}}
            />{{/let}}
        </button>
      {{else}}
        <EmptyState
          @title='No research yet'
          @message='Ask a question and Claude scopes it for Grok.'
          @size='s'
        />
      {{/each}}
    </section>

    {{#if this.read}}
      <section class='read'>
        <div class='read-meta'>{{#each this.readMeta as |m|}}<span
            >{{m}}</span>{{/each}}<SignalChip @signal={{this.readSig}} /></div>
        <h2 class='headline'>{{this.read.headline}}</h2>

        <div class='read-body'>
          <figure class='fig'>
            <ul class='legend'>
              {{#each this.groups as |g|}}<li><svg
                    class='shape'
                    width='12'
                    height='12'
                    viewBox='0 0 12 12'
                    aria-hidden='true'
                  ><path
                      d={{shapePath g.symbol}}
                    /></svg>{{g.label}}</li>{{/each}}
              <li><span class='sw hollow'></span>Set aside: paid or autoplay
                reach</li>
            </ul>
            <ul
              class='legend sigkey'
              aria-label='Dot color is the post’s signal'
            >
              <li class='k'>Color: signal (others’ posts: lift over the author’s
                usual; ours: views over the account’s usual)</li>
              {{#each this.sigKey as |s|}}<li><SignalChip
                    @signal={{s.signal}}
                    @size='dot'
                  />{{s.name}}</li>{{/each}}
              <li><SignalChip @signal={{null}} @size='dot' />Unrated</li>
            </ul>
            <LogScatter
              @points={{this.points}}
              @groups={{this.groups}}
              @guides={{this.guides}}
              @xLabel='Author followers'
              @yLabel='Views'
              @selected={{this.selPost}}
              @onSelect={{this.pickPoint}}
              @label='Each post in the read: author followers against views, both on log scales'
            />
            <figcaption>
              Each dot is one of the
              {{this.points.length}}
              posts{{#if this.unplotted}}
                with a follower count ({{this.unplotted}}
                without one are left out){{/if}}. Above the dashed line, a post
              reached more people than its author has followers.
              {{#if this.hollowCount}}The
                {{this.hollowCount}}
                posts the read set aside are hollow.{{/if}}
              Shapes come from the read’s findings and the Pulse conversations
              each post is evidence for; a post that fits neither is Other.
              Color is the post’s signal. Hover a dot for the post; click to
              open it.
            </figcaption>
          </figure>

          <ol class='findings'>
            {{#each this.findings as |f i|}}
              <li><span class='n'>{{if f.n f.n (inc i)}}</span><b
                >{{f.title}}</b><span></span><span
                  class='sum'
                >{{f.summary}}</span></li>
            {{/each}}
          </ol>
        </div>

        {{#if this.recs.length}}
          <div class='recs'>
            <h3>What the read changes</h3>
            <ol>
              {{#each this.recs as |r|}}
                <li>
                  <div class='rec-text'><b>{{r.title}}</b>{{#if r.body}}<span
                      >{{r.body}}</span>{{/if}}</div>
                  {{#if r.idea}}
                    <SignalChip @signal={{this.ideaSig r.idea}} />
                    <button
                      type='button'
                      class='idea {{if (eq r.idea.status "Heard") "needs"}}'
                      {{on 'click' (fn this.fw.open r.idea)}}
                    >
                      {{if
                        (eq r.idea.status 'Heard')
                        'Idea · needs you'
                        (ideaState r.idea.status)
                      }}
                      →
                    </button>
                  {{else}}
                    <span class='idea none'>No idea card</span>
                  {{/if}}
                </li>
              {{/each}}
            </ol>
          </div>
        {{/if}}
        <div><Button
            @size='s'
            @appearance='plain'
            {{on 'click' this.openRead}}
          >Open the whole read →</Button></div>
      </section>
    {{else}}
      <EmptyState
        @title='No read yet'
        @message='When Grok delivers a request, Claude reads it and the conclusions land here.'
      />
    {{/if}}

    {{#if this.inbox.total}}
      <section class='inbox'>
        <div class='bar-head'>
          <h2>New rows to triage
            <span class='count'>{{this.inbox.total}}</span></h2>
          <span class='fine'>Keep a post and it becomes evidence a read can
            cite. Ignore it and it stays out.</span>
        </div>
        <ul class='rows'>
          {{#each this.inbox.shown key='id' as |s|}}
            <li class='row' {{motion layout=true}}>
              <button
                type='button'
                class='row-main'
                {{on 'click' (fn this.fw.open s)}}
              >
                <span class='who'><SignalChip
                    @signal={{this.sampleSig s}}
                    @size='dot'
                  />
                  @{{s.authorHandle}}</span>
                <span class='said'>{{s.text}}</span>
                <span class='meta'>{{this.sampleLine s}}
                  · signal:
                  {{sigName (this.sampleSig s)}}</span>
              </button>
              <div class='row-acts'>
                <Button
                  @size='s'
                  @appearance='outlined'
                  @busy={{this.busyIgnore s}}
                  {{on 'click' (fn this.triage s 'ignore')}}
                >Ignore</Button>
                <Button
                  @size='s'
                  @appearance='accent'
                  @tone='primary'
                  @busy={{this.busyKeep s}}
                  {{on 'click' (fn this.triage s 'keep')}}
                >Keep</Button>
              </div>
            </li>
          {{/each}}
        </ul>
        {{#if this.inbox.more}}
          <div><Button
              @size='s'
              @appearance='plain'
              {{on 'click' this.toggleInbox}}
            >{{if
                this.showAllInbox
                'Show fewer'
                (showMore this.inbox.more)
              }}</Button></div>
        {{/if}}
      </section>
    {{/if}}

    <section class='lower'>
      {{#if this.media.length}}
        <div class='panel'>
          <div class='ph'><h2>Lift by media type</h2><span class='fine'>Median
              lift, all
              {{this.liftN}}
              research samples with an author baseline.</span></div>
          <div class='mbars'>
            {{#each this.media as |m|}}
              <div class='mrow'>
                <span>{{m.label}}</span>
                <div class='track'><div
                    class='fill {{m.tone}}'
                    style={{m.style}}
                  ></div></div>
                <span class='v'>{{m.text}}{{#if (eq m.tone 'warn')}}
                    ⚠{{/if}}</span>
              </div>
            {{/each}}
          </div>
          {{#if this.mediaPlay}}
            <span class='note'>
              This is why
              <button
                type='button'
                class='link'
                {{on 'click' this.openMediaPlay}}
              >{{this.mediaPlay.code}}</button>
              is marked challenged:
              {{this.mediaPlay.verdictNote}}
            </span>
          {{/if}}
        </div>
      {{/if}}

      <div class='next'>
        <span class='eyebrow'>Next to read</span>
        {{#if this.nextToRead}}
          <button
            type='button'
            class='card-box'
            aria-label='Open {{this.nextToRead.title}}'
            {{on 'click' this.openNext}}
          >
            {{#let (this.fw.cmp this.nextToRead) as |C|}}<C
                @format='fitted'
                @displayContainer={{false}}
              />{{/let}}
          </button>
        {{else}}
          <span class='fine'>Nothing delivered is waiting for a read.</span>
        {{/if}}
      </div>

      {{#if this.about.length}}
        <div class='panel about'>
          <h2>About this data</h2>
          <ul>{{#each this.about as |a|}}<li>{{a}}</li>{{/each}}</ul>
        </div>
      {{/if}}
    </section>

    <style scoped>
      .hero {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        align-items: flex-end;
        gap: 16px;
      }
      .intro {
        display: flex;
        flex-direction: column;
        gap: 10px;
        max-width: 760px;
      }
      h1 {
        margin: 0;
        font: 500 36px/1.1 var(--fw-display, sans-serif);
        letter-spacing: -0.025em;
      }
      .lede {
        margin: 0;
        font-size: 17px;
        color: var(--fw-ink-2, #3e3d39);
        text-wrap: pretty;
      }
      .ask {
        display: flex;
        flex-direction: column;
        gap: 12px;
        padding: 18px;
        border-radius: 16px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .ask-row {
        display: flex;
        flex-wrap: wrap;
        gap: 12px;
      }
      .f {
        display: flex;
        flex-direction: column;
        gap: 4px;
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
        flex: 1 1 140px;
      }
      .f.wide {
        flex: 999 1 280px;
      }
      .f input,
      .f select,
      .f textarea {
        box-sizing: border-box;
        width: 100%;
        min-height: 36px;
        padding: 8px 10px;
        border-radius: 8px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font: 14px var(--fw-sans, sans-serif);
      }
      .ask-foot {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 8px;
      }
      .ask-foot .fine {
        flex: 1 1 260px;
      }
      .fine {
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .tiles {
        display: flex;
        flex-wrap: wrap;
        gap: 14px;
        margin-top: -16px;
      }
      .tile,
      .card-box,
      .row-main,
      .link,
      .idea {
        all: unset;
        box-sizing: border-box;
        cursor: pointer;
      }
      /* agent-made: research requests are framed dashed */
      .tile,
      .card-box {
        display: block;
        overflow: hidden;
        background: var(--fw-panel, #fff);
        border: 1.5px dashed var(--fw-line-strong, #c9c8c1);
      }
      .tile {
        width: 180px;
        height: 180px;
        border-radius: 10px;
      }
      .card-box {
        width: min(360px, 100%);
        height: 240px;
        border-radius: 12px;
      }
      .tile:focus-visible,
      .card-box:focus-visible,
      .row-main:focus-visible,
      .link:focus-visible,
      .idea:focus-visible {
        outline: 2px solid var(--fw-ink, #131416);
        outline-offset: 2px;
      }
      .tile:hover,
      .card-box:hover {
        transform: translateY(-1px);
      }
      .inbox {
        display: flex;
        flex-direction: column;
        gap: 12px;
      }
      .bar-head {
        display: flex;
        flex-wrap: wrap;
        align-items: baseline;
        justify-content: space-between;
        gap: 6px 16px;
      }
      h2 {
        margin: 0;
        font-size: 17px;
        font-weight: 600;
      }
      .count {
        margin-left: 6px;
        padding: 1px 8px;
        border-radius: 999px;
        background: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
        font: 600 12px var(--fw-mono, monospace);
      }
      .rows {
        margin: 0;
        padding: 0;
        list-style: none;
        display: flex;
        flex-direction: column;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 14px;
        background: var(--fw-panel, #fff);
        overflow: hidden;
      }
      .row {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 10px 16px;
        padding: 12px 16px;
        border-top: 1px solid var(--fw-line-soft, #eae9e4);
      }
      .row:first-child {
        border-top: 0;
      }
      .row-main {
        flex: 999 1 300px;
        min-width: 0;
        display: grid;
        grid-template-columns: auto minmax(0, 1fr);
        gap: 2px 12px;
      }
      .who {
        font-weight: 600;
        font-size: 13px;
      }
      .said {
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .meta {
        grid-column: 1 / -1;
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .row-acts {
        display: flex;
        gap: 8px;
        flex: none;
      }
      .read {
        display: flex;
        flex-direction: column;
        gap: 20px;
        padding: 28px;
        border-radius: 20px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
        min-width: 0;
      }
      .read-meta {
        display: flex;
        flex-wrap: wrap;
        gap: 8px 16px;
        font: 500 11px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        color: var(--fw-muted, #5f5d57);
      }
      .headline {
        font: 500 28px/1.2 var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
        max-width: 1000px;
        text-wrap: balance;
      }
      .read-body {
        display: flex;
        flex-wrap: wrap;
        gap: 28px;
        align-items: flex-start;
      }
      .fig {
        margin: 0;
        flex: 999 1 560px;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 10px;
      }
      .legend {
        margin: 0;
        padding: 0;
        list-style: none;
        display: flex;
        flex-wrap: wrap;
        gap: 6px 16px;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .legend li {
        display: flex;
        align-items: center;
        gap: 6px;
      }
      .sw {
        width: 10px;
        height: 10px;
        border-radius: 50%;
        box-sizing: border-box;
      }
      .shape {
        fill: var(--fw-ink, #131416);
        flex: none;
      }
      .sigkey .k {
        color: var(--fw-ink-2, #3e3d39);
      }
      .sw.hollow {
        border: 1.5px dashed var(--fw-muted, #5f5d57);
      }
      figcaption {
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .findings {
        flex: 1 1 300px;
        margin: 0;
        padding: 0;
        list-style: none;
        display: flex;
        flex-direction: column;
        gap: 14px;
      }
      .findings li {
        display: grid;
        grid-template-columns: 28px 1fr;
        gap: 4px 10px;
      }
      .findings .n {
        font-family: var(--fw-display, sans-serif);
        color: var(--fw-muted, #5f5d57);
      }
      .findings b {
        font-weight: 600;
      }
      .sum {
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
        display: -webkit-box;
        -webkit-line-clamp: 4;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .recs {
        display: flex;
        flex-direction: column;
        gap: 10px;
        padding-top: 16px;
        border-top: 1px solid var(--fw-line, #deddd7);
      }
      .recs h3 {
        margin: 0;
        font-size: 15px;
        font-weight: 600;
      }
      .recs ol {
        margin: 0;
        padding: 0;
        list-style: none;
        display: flex;
        flex-direction: column;
      }
      .recs li {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 6px 16px;
        padding: 10px 0;
        border-top: 1px solid var(--fw-line-soft, #eae9e4);
      }
      .recs li:first-child {
        border-top: 0;
      }
      .rec-text {
        flex: 999 1 320px;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 2px;
        font-size: 14px;
      }
      .rec-text span {
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .idea {
        flex: none;
        padding: 4px 10px;
        border-radius: 999px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        font: 500 11px var(--fw-mono, monospace);
        text-transform: uppercase;
        color: var(--fw-ink-2, #3e3d39);
      }
      .idea.needs {
        background: var(--fw-ink, #131416);
        border-color: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
        font-weight: 600;
      }
      .idea.none {
        cursor: default;
        border-style: dashed;
        color: var(--fw-muted, #5f5d57);
      }
      .lower {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(360px, 100%), 1fr));
        gap: 20px;
        align-items: start;
      }
      .panel {
        display: flex;
        flex-direction: column;
        gap: 14px;
        padding: 22px;
        border-radius: 16px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .ph {
        display: flex;
        flex-direction: column;
        gap: 4px;
      }
      .mbars {
        display: flex;
        flex-direction: column;
        gap: 10px;
      }
      .mrow {
        display: grid;
        grid-template-columns: 82px 1fr 52px;
        gap: 10px;
        align-items: center;
        font-size: 13px;
      }
      .track {
        height: 16px;
        border-radius: 3px;
        background: var(--fw-track, #e6e5e0);
      }
      .fill {
        height: 100%;
        border-radius: 3px;
        background: var(--fw-line-strong, #c9c8c1);
      }
      .fill.top {
        background: var(--fw-ink, #131416);
      }
      .fill.warn {
        background: var(--fw-ink-2, #3e3d39);
      }
      .v {
        font: 13px var(--fw-mono, monospace);
      }
      .note {
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .link {
        font-weight: 600;
        color: var(--fw-ink, #131416);
        text-decoration: underline;
      }
      .next {
        display: flex;
        flex-direction: column;
        gap: 10px;
      }
      .eyebrow {
        font: 600 11px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .about {
        background: var(--fw-sunk, #fafaf8);
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
        gap: 12px;
      }
      .about ul {
        margin: 0;
        padding-left: 18px;
        display: flex;
        flex-direction: column;
        gap: 8px;
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
      @container (max-width: 620px) {
        h1 {
          font-size: 30px;
        }
        .read {
          padding: 18px;
        }
        .headline {
          font-size: 22px;
        }
        .tiles {
          display: grid;
          grid-template-columns: repeat(auto-fill, minmax(150px, 1fr));
        }
        .tile {
          width: 100%;
        }
        .row-main {
          grid-template-columns: minmax(0, 1fr);
        }
      }
    </style>
  </template>
}
