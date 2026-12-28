// Studio: the approval desk, the launch morning's run of show, and approving on the go.
// A person approves every post here (the `approve` operation). Nothing posts to X.
import { XPost } from '../kit/x-post';
import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { htmlSafe } from '@ember/template';
import { on } from '@ember/modifier';
import { fn, concat, array } from '@ember/helper';
import { modifier } from 'ember-modifier';
import { motion } from 'glimmer-motion';
import { Choreo } from '@cardstack/choreo';
import { eq } from '@cardstack/boxel-ui/helpers';
import { operations } from '@cardstack/base/operations';
import { Button } from '@cardstack/pretui/components/button';
import { SegmentedControl } from '@cardstack/pretui/components/segmented-control';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import { SignalChip } from '../kit/signal-chip';
import type { Signal } from '../kit/signal';
import * as Plot from '../kit/plot/index';
import type { CardDef } from '@cardstack/base/card-api';
import type { Account, Deal, Creator } from '../network';
import type { PostSample } from '../research';
import type { Play } from '../playbook';
import {
  DraftEditor,
  draftSignal,
  draftState,
  STATE_LABEL,
  accountTone,
  blanksIn,
  fillBlanks,
  previewParts,
  etMinutes,
  longWhen,
  type DraftState,
  type DraftCheck,
  type PostDraft,
} from '../plan';
import {
  dayKey,
  timeOnly,
  shortDate,
  compact,
  liftText,
  initials,
} from '../shared';
import type { SectionSignature } from './context';

// ── Measured data (copied from the sources named here; never edited by hand) ──
// data/source/ReleasePlanner/boxel-forkable-demo-launch.json → cascadeEvidence, table 1:
// 30 author self-quote follow-ups; follow-up views as a share of the anchor post's views.
const CASCADE = [
  {
    label: 'T+0',
    note: 'same minute: link or skill reply',
    n: 5,
    median: 0.21,
    lo: 0.06,
    hi: 0.27,
  },
  {
    label: 'T+2–4H',
    note: 'next detail or fix',
    n: 7,
    median: 0.34,
    lo: 0.19,
    hi: 0.71,
  },
  {
    label: 'T+7–16H',
    note: 'second artifact',
    n: 5,
    median: 0.35,
    lo: 0.2,
    hi: 0.67,
  },
  {
    label: 'T+1 DAY',
    note: '18–36h, recap or next step',
    n: 7,
    median: 0.46,
    lo: 0.14,
    hi: 0.74,
  },
  {
    label: 'T+2–3 DAYS',
    note: 'results or winners, small sample',
    n: 2,
    median: 0.08,
    lo: 0,
    hi: 0.15,
  },
  {
    label: 'T+6–9 DAYS',
    note: 'feature deep-dive quote',
    n: 4,
    median: 0.17,
    lo: 0.07,
    hi: 0.81,
  },
];
// data/source/PostTypeDashboard/product-updates.json → cadenceNotes: update posts from 22 company
// accounts (Oct 12 pull). Lift = median views ÷ account median; posts = how many landed that weekday.
const WEEKDAYS = [
  { day: 'MON', lift: 2.35, posts: 10 },
  { day: 'TUE', lift: 1.58, posts: 22 },
  { day: 'WED', lift: 1.17, posts: 27 },
  { day: 'THU', lift: 1.65, posts: 26 },
  { day: 'FRI', lift: 1.18, posts: 13 },
];

const INK = 'var(--fw-ink, #131416)';
const PANEL = 'var(--fw-panel, #fff)';
const STRONG = 'var(--fw-line-strong, #c9c8c1)';
const LINE = 'var(--fw-line, #deddd7)';
const TRACK = 'var(--fw-line, #deddd7)';
const HOT = 'var(--fw-ink-2, #3e3d39)';
const MUTED = 'var(--fw-muted, #5f5d57)';
const STYLE =
  'background: transparent; overflow: visible; color: var(--fw-ink, #131416); font: 11px var(--fw-mono, monospace);';
const pct = (v: number) => `${Math.round(v * 100)}%`;

const SHORT: Record<string, string> = {
  'T+0': 'T+0',
  'T+2–4H': '2–4H',
  'T+7–16H': '7–16H',
  'T+1 DAY': '1 DAY',
  'T+2–3 DAYS': '2–3D',
  'T+6–9 DAYS': '6–9D',
};

function cascadeChart(width: number) {
  let best = Math.max(...CASCADE.map((d) => d.median));
  let narrow = width < 520;
  let tip = (d: (typeof CASCADE)[number]) =>
    `${d.label} (${d.note}): median ${pct(d.median)}, range ${pct(d.lo)}–${pct(d.hi)}, n=${d.n}`;
  return Plot.plot({
    width,
    height: 270,
    marginTop: 24,
    marginRight: 8,
    marginLeft: 40,
    marginBottom: 46,
    x: { domain: CASCADE.map((d) => d.label), padding: 0.45 },
    y: { domain: [0, 0.85] },
    style: STYLE,
    marks: [
      Plot.gridY({
        ticks: [0.4, 0.8],
        stroke: LINE,
        strokeOpacity: 1,
        strokeDasharray: '2,4',
      }),
      Plot.ruleY([0], { stroke: STRONG }),
      Plot.axisY({
        ticks: [0, 0.4, 0.8],
        tickFormat: (d: number) => (d ? pct(d) : '0'),
        tickSize: 0,
        color: MUTED,
        label: null,
      }),
      Plot.axisX({
        tickSize: 0,
        color: MUTED,
        label: null,
        tickPadding: 10,
        tickFormat: (l: string) => (narrow ? (SHORT[l] ?? l) : l),
      }),
      Plot.barY(
        CASCADE.filter((d) => d.median !== best),
        { x: 'label', y: 'median', fill: STRONG, title: tip },
      ),
      Plot.barY(
        CASCADE.filter((d) => d.median === best),
        { x: 'label', y: 'median', fill: HOT, title: tip },
      ),
      Plot.ruleX(CASCADE, {
        x: 'label',
        y1: 'lo',
        y2: 'hi',
        stroke: MUTED,
        strokeWidth: 2,
      }),
      Plot.text(CASCADE, {
        x: 'label',
        y: 'median',
        dy: -9,
        dx: 5,
        textAnchor: 'start',
        text: (d: any) => pct(d.median),
        fill: INK,
        stroke: PANEL,
        strokeWidth: 3,
        fontSize: narrow ? 11 : 12,
        fontWeight: 600,
      }),
      Plot.text(CASCADE, {
        x: 'label',
        y: 0,
        dy: 34,
        text: (d: any) => `n=${d.n}`,
        fill: MUTED,
        fontSize: 10,
      }),
    ],
  });
}

function rhythmChart(width: number) {
  let best = Math.max(...WEEKDAYS.map((d) => d.lift));
  return Plot.plot({
    width,
    height: WEEKDAYS.length * 34 + 8,
    marginTop: 4,
    marginBottom: 4,
    marginLeft: 44,
    marginRight: 118,
    x: { domain: [0, 2.5], axis: null },
    y: { domain: WEEKDAYS.map((d) => d.day), padding: 0.38 },
    style: STYLE,
    marks: [
      Plot.axisY({ tickSize: 0, color: MUTED, label: null, tickPadding: 12 }),
      Plot.barX(WEEKDAYS, { y: 'day', x: () => 2.5, fill: TRACK }),
      Plot.barX(
        WEEKDAYS.filter((d) => d.lift !== best),
        { y: 'day', x: 'lift', fill: STRONG },
      ),
      Plot.barX(
        WEEKDAYS.filter((d) => d.lift === best),
        { y: 'day', x: 'lift', fill: HOT },
      ),
      Plot.text(WEEKDAYS, {
        y: 'day',
        x: () => 2.5,
        dx: 10,
        textAnchor: 'start',
        text: (d: any) => `${d.lift.toFixed(2)}×`,
        fill: INK,
        fontSize: 12,
      }),
      Plot.text(WEEKDAYS, {
        y: 'day',
        x: () => 2.5,
        dx: 62,
        textAnchor: 'start',
        text: (d: any) => `${d.posts} posts`,
        fill: MUTED,
      }),
    ],
  });
}

// Draws a Plot chart into the element and redraws on width changes. `plot()` needs the DOM,
// so it only ever runs here.
const plotInto = modifier(
  (el: HTMLElement, [build]: [(width: number) => Element]) => {
    let draw = () => {
      let w = el.clientWidth;
      if (!w) return;
      try {
        el.replaceChildren(build(w));
      } catch (e: any) {
        el.textContent = `Chart unavailable: ${e?.message ?? e}`;
      }
    };
    draw();
    let last = el.clientWidth;
    let ro = new ResizeObserver(() => {
      if (el.clientWidth !== last) {
        last = el.clientWidth;
        draw();
      }
    });
    ro.observe(el);
    return () => ro.disconnect();
  },
);

const queueSpring = { stiffness: 320, damping: 34 };
const RANK: Record<DraftState, number> = {
  needs: 0,
  stale: 0,
  drafting: 1,
  back: 2,
  approved: 9,
  posted: 9,
  dropped: 9,
};
const OWNED_ROLES = ['Founder anchor', 'Company'];
const ms = (d: unknown) => (d ? new Date(d as any).getTime() : NaN);
const NY = 'America/New_York';

function dayCaps(d: unknown): string {
  if (!d) return 'UNSCHEDULED';
  return new Date(d as any)
    .toLocaleDateString('en-US', {
      timeZone: NY,
      weekday: 'short',
      month: 'short',
      day: 'numeric',
    })
    .replace(/,/g, '')
    .toUpperCase();
}
function clockTime(d: Date, inWindow: boolean) {
  let t = timeOnly(d);
  return inWindow ? t.replace(/\s?[AP]M$/, '') : t.replace(':00', '');
}
function shortLabel(d: PostDraft): string {
  let t = String(d.title ?? d.cardTitle ?? '').trim();
  let head = t.includes(':') ? (t.split(':')[0] ?? t).trim() : t;
  return head.length > 30 ? `${head.slice(0, 29)}…` : head;
}
function evidenceRows(d: PostDraft): PostSample[] {
  let own = ((d.evidence ?? []) as PostSample[]).filter(Boolean);
  if (own.length) return own;
  return (
    ((d.play as Play | undefined)?.evidence ?? []) as PostSample[]
  ).filter(Boolean);
}

type Glyph = 'idea' | 'drafting' | 'needs' | 'approved';
interface MorningItem {
  id: string;
  card: CardDef;
  at: Date;
  time: string;
  label: string;
  glyph: Glyph;
  tone: string;
  laneKey: string;
  whoKey: string;
  quote: boolean;
  amount: number;
  tip: string;
  /** Drafts are rated by their evidence; creator slots are not rated. */
  signal: Signal | null;
}

export class StudioSection extends Component<SectionSignature> {
  @tracked view = 'desk';
  @tracked narrow = false;
  @tracked filter = 'all';
  @tracked selId: string | null = null;
  @tracked goActed: string[] = [];
  @tracked goFills: Record<string, string> = {};
  @tracked goSending = false;
  @tracked goNote = '';
  sessionStart = Date.now() - 5000;

  get fw() {
    return this.args.fw;
  }

  // ── layout: below 620px the desk becomes the one-at-a-time stepper ──
  measure = modifier((el: HTMLElement) => {
    let ro = new ResizeObserver(() => {
      let n = el.clientWidth > 0 && el.clientWidth < 620;
      if (n !== this.narrow) this.narrow = n;
    });
    ro.observe(el);
    return () => ro.disconnect();
  });
  get viewOptions() {
    return [
      { value: 'desk', label: 'Approval desk' },
      { value: 'show', label: 'Run of show' },
      { value: 'go', label: 'On the go' },
    ];
  }
  setView = (v: string) => {
    this.view = v;
  };
  get showStepper() {
    return this.view === 'go' || (this.view === 'desk' && this.narrow);
  }
  get showDesk() {
    return this.view === 'desk' && !this.narrow;
  }
  openCard = (c: CardDef) => this.fw.open(c);

  // ── grouping ──
  get creatorHandles() {
    return new Set(
      this.fw.creators
        .map((c) => String(c.handle ?? '').toLowerCase())
        .filter(Boolean),
    );
  }
  get ownedAccounts(): Account[] {
    return this.fw.accounts
      .filter((a) => OWNED_ROLES.includes(a.role ?? ''))
      .sort(
        (a, b) =>
          OWNED_ROLES.indexOf(a.role ?? '') -
            OWNED_ROLES.indexOf(b.role ?? '') ||
          String(a.handle).localeCompare(String(b.handle)),
      );
  }
  groupOf = (d: PostDraft): string => {
    let a = d.account as Account | undefined;
    let h = String(a?.handle ?? '').toLowerCase();
    if (h && this.creatorHandles.has(h)) return 'creators';
    if (a && OWNED_ROLES.includes(a.role ?? '')) return `acct:${a.id}`;
    return 'team';
  };

  // ── the queue: needs-you first, then soonest first ──
  get queue(): PostDraft[] {
    let t = (d: PostDraft) => (d.scheduledFor ? ms(d.scheduledFor) : Infinity);
    return this.fw.drafts
      .filter((d) => RANK[draftState(d)] < 9)
      .sort((a, b) => RANK[draftState(a)] - RANK[draftState(b)] || t(a) - t(b));
  }
  isNeeds = (d: PostDraft) => {
    let s = draftState(d);
    return s === 'needs' || s === 'stale';
  };
  get waiting() {
    return this.queue.filter(this.isNeeds).length;
  }
  get approvedSession() {
    return this.fw.drafts.filter(
      (d) =>
        d.isApproved && d.approvedAt && ms(d.approvedAt) >= this.sessionStart,
    ).length;
  }
  get filterDefs() {
    let q = this.queue;
    let out = [{ key: 'all', label: 'All', count: q.length }];
    for (let a of this.ownedAccounts) {
      let k = `acct:${a.id}`;
      let n = q.filter((d) => this.groupOf(d) === k).length;
      if (n) out.push({ key: k, label: `@${a.handle}`, count: n });
    }
    let cr = q.filter((d) => this.groupOf(d) === 'creators').length;
    if (cr) out.push({ key: 'creators', label: 'Creators', count: cr });
    let team = q.filter((d) => this.groupOf(d) === 'team').length;
    if (team) out.push({ key: 'team', label: 'Team & friends', count: team });
    return out;
  }
  get activeFilter() {
    return this.filterDefs.some((f) => f.key === this.filter)
      ? this.filter
      : 'all';
  }
  get filters() {
    return this.filterDefs.map((f, i) => ({
      ...f,
      on: f.key === this.activeFilter,
      inputId: `studio-filter-${i}`,
    }));
  }
  setFilter = (key: string) => {
    this.filter = key;
  };
  get shown() {
    let f = this.activeFilter;
    return f === 'all'
      ? this.queue
      : this.queue.filter((d) => this.groupOf(d) === f);
  }
  get current(): PostDraft | null {
    return this.shown.find((d) => d.id === this.selId) ?? this.shown[0] ?? null;
  }
  pick = (id: string) => {
    this.selId = id;
  };
  bylineFor(d: PostDraft, st: DraftState) {
    let play = d.play as Play | undefined;
    if (st === 'stale') return `Edited after ${d.approvedBy ?? 'an'} approval`;
    if (st === 'drafting') return 'Claude is still drafting';
    if (st === 'back') {
      let n = String(d.reviewNotes ?? '').trim();
      return n
        ? `Sent back: ${n.length > 70 ? `${n.slice(0, 69)}…` : n}`
        : 'Sent back to Claude';
    }
    return `Drafted by ${d.draftedBy ?? 'Claude'}${play?.code ? ` · ${play.code}` : ''}`;
  }
  get items() {
    let cur = this.current?.id;
    return this.shown.map((d) => {
      let st = draftState(d);
      let a = d.account as Account | undefined;
      return {
        id: d.id,
        state: st,
        needs: st === 'needs' || st === 'stale',
        selected: d.id === cur,
        label: STATE_LABEL[st],
        handle: a?.handle ? `@${a.handle}` : 'No account',
        when: dayCaps(d.scheduledFor),
        title: d.title ?? d.cardTitle,
        byline: this.bylineFor(d, st),
        signal: draftSignal(d),
        toneStyle: htmlSafe(`--tone: ${accountTone(a)}`),
      };
    });
  }
  /** T04 for the open draft: a quote post on launch morning needs 10 minutes either side. */
  get currentChecks(): DraftCheck[] {
    let d = this.current;
    if (
      !d ||
      d.shape !== 'Quote' ||
      !this.launch ||
      dayKey(d.scheduledFor) !== dayKey(this.launch)
    )
      return [];
    let id = d.id;
    let t = ms(d.scheduledFor);
    let others = this.morningItems
      .filter((i) => i.quote && i.id !== id)
      .map((i) => Math.abs(i.at.getTime() - t) / 60000);
    if (!others.length)
      return [
        { ok: true, label: 'The only quote post on the morning so far (T04)' },
      ];
    let gap = Math.round(Math.min(...others));
    return [
      {
        ok: gap >= 10,
        label: `Nearest other quote post is ${gap} min away (T04: at least 10)`,
      },
    ];
  }

  // ── run of show: launch morning, 9 AM–1 PM ET ──
  get launch() {
    return this.fw.launch;
  }
  get windowStart(): Date | null {
    let l = this.launch;
    if (!l) return null;
    let m = etMinutes(l) ?? 9 * 60;
    return new Date(l.getTime() - (m - 9 * 60) * 60000);
  }
  get axis() {
    let ws = this.windowStart?.getTime() ?? 0;
    return {
      a0: ws - 30 * 60000,
      a1: ws + 4.5 * 3600000,
      ws,
      we: ws + 4 * 3600000,
    };
  }
  pos = (t: number) =>
    ((t - this.axis.a0) / (this.axis.a1 - this.axis.a0)) * 100;
  get launchTitle() {
    let l = this.launch;
    if (!l) return 'Launch morning';
    let day = l
      .toLocaleDateString('en-US', {
        timeZone: NY,
        weekday: 'short',
        month: 'short',
        day: 'numeric',
      })
      .replace(',', '');
    return `Launch morning, ${day}`;
  }
  get morningItems(): MorningItem[] {
    let l = this.launch;
    if (!l) return [];
    let day = dayKey(l);
    let { ws, we } = this.axis;
    let inWin = (t: number) => t >= ws && t <= we;
    let out: MorningItem[] = [];
    for (let d of this.fw.drafts) {
      if (!d.scheduledFor || dayKey(d.scheduledFor) !== day) continue;
      let st = draftState(d);
      if (st === 'dropped') continue;
      let at = new Date(d.scheduledFor as any);
      let a = d.account as Account | undefined;
      let glyph: Glyph =
        st === 'approved' || st === 'posted'
          ? 'approved'
          : st === 'needs' || st === 'stale'
            ? 'needs'
            : 'drafting';
      out.push({
        id: d.id,
        card: d,
        at,
        time: clockTime(at, inWin(at.getTime())),
        label: shortLabel(d),
        glyph,
        tone: accountTone(a),
        laneKey: this.groupOf(d),
        whoKey: a?.id ?? 'none',
        quote: d.shape === 'Quote',
        amount: 0,
        tip: `${timeOnly(at)} · ${a?.handle ? `@${a.handle}` : 'no account'} · ${d.title ?? d.cardTitle} · ${STATE_LABEL[st]}`,
        signal: draftSignal(d),
      });
    }
    for (let x of this.fw.deals as Deal[]) {
      if (!x.slotAt || dayKey(x.slotAt) !== day || x.status === 'Cancelled')
        continue;
      let at = new Date(x.slotAt as any);
      let c = x.creator as Creator | undefined;
      let s = x.status ?? 'Proposed';
      let glyph: Glyph =
        s === 'Live' || s === 'Done'
          ? 'approved'
          : s === 'Proposed'
            ? 'idea'
            : 'drafting';
      let amount = Number(x.amount ?? 0);
      out.push({
        id: x.id,
        card: x,
        at,
        time: clockTime(at, inWin(at.getTime())),
        label: c?.handle ? `@${c.handle}` : (x.cardTitle ?? 'Creator slot'),
        glyph,
        tone: 'var(--fw-muted, #5f5d57)',
        laneKey: 'creators',
        whoKey: c?.id ?? x.id,
        quote: true,
        amount,
        tip: `${timeOnly(at)} · ${c?.handle ? `@${c.handle}` : 'creator'} · ${amount ? `$${amount.toLocaleString('en-US')}` : 'no fee recorded'} · deal ${s}`,
        signal: null,
      });
    }
    return out.sort((a, b) => a.at.getTime() - b.at.getTime());
  }
  get stats() {
    let items = this.morningItems;
    let paid = items.reduce((n, i) => n + i.amount, 0);
    return {
      posts: items.length,
      accounts: new Set(items.map((i) => i.whoKey)).size,
      paid: `$${paid.toLocaleString('en-US')}`,
    };
  }
  get ticks() {
    let { ws } = this.axis;
    return ['9 AM', '10', '11', '12 PM', '1 PM'].map((label, k) => ({
      label,
      style: htmlSafe(`left:${this.pos(ws + k * 3600000).toFixed(2)}%`),
    }));
  }
  get bandStyle() {
    let { ws, we } = this.axis;
    return htmlSafe(
      `left:${this.pos(ws).toFixed(2)}%;width:${(this.pos(we) - this.pos(ws)).toFixed(2)}%`,
    );
  }
  get firstHourStyle() {
    let { ws } = this.axis;
    return htmlSafe(
      `left:${this.pos(ws).toFixed(2)}%;width:${(this.pos(ws + 3600000) - this.pos(ws)).toFixed(2)}%`,
    );
  }
  get lanes() {
    let items = this.morningItems;
    let defs: { key: string; label: string; kind: string; tone: string }[] = [
      ...this.ownedAccounts.map((a) => ({
        key: `acct:${a.id}`,
        label: `@${a.handle}`,
        kind: 'acct',
        tone: accountTone(a),
      })),
      {
        key: 'creators',
        label: 'Creators · paid',
        kind: 'paid',
        tone: 'var(--fw-muted, #5f5d57)',
      },
      {
        key: 'team',
        label: 'Team & friends',
        kind: 'team',
        tone: 'var(--fw-muted, #5f5d57)',
      },
    ];
    return defs.map((l) => {
      let last: number[] = [];
      let marks = items
        .filter((i) => i.laneKey === l.key)
        .map((i) => {
          let raw = this.pos(i.at.getTime());
          let after = raw > 100;
          let before = raw < 0;
          let p = Math.max(0, Math.min(100, raw));
          let tier = last.findIndex((x) => p - x >= 16);
          if (tier < 0) {
            tier = last.length;
            last.push(p);
          } else last[tier] = p;
          let top = 12 + tier * 40;
          let place = after ? 'right:10px' : `left:${p.toFixed(2)}%`;
          return {
            ...i,
            after,
            prefix: after ? '→ ' : before ? '← ' : '',
            style: htmlSafe(`${place};top:${top}px;--tone:${i.tone}`),
          };
        });
      let h = Math.max(64, 12 + Math.max(1, last.length) * 40 + 8);
      return {
        ...l,
        marks,
        rowStyle: htmlSafe(`height:${h}px`),
        swatch: htmlSafe(`--tone:${l.tone}`),
        empty:
          l.kind === 'paid'
            ? 'No paid slots on the morning yet. Deals come from Network.'
            : l.kind === 'team'
              ? 'Nothing from the team or friends yet.'
              : 'Nothing scheduled this morning.',
      };
    });
  }
  get agenda() {
    let labels: Record<string, string> = {};
    for (let a of this.ownedAccounts) labels[`acct:${a.id}`] = `@${a.handle}`;
    return this.morningItems.map((i) => ({
      ...i,
      lane:
        i.laneKey === 'creators'
          ? 'Creator · paid'
          : (labels[i.laneKey] ?? 'Team & friends'),
      style: htmlSafe(`--tone:${i.tone}`),
    }));
  }
  get spacing() {
    let qs = this.morningItems.filter((i) => i.quote);
    if (qs.length < 2)
      return {
        warn: false,
        text: 'Fewer than two quote posts are on the morning so far, so there is nothing to space yet (T04).',
      };
    let pairs = qs.slice(1).map((b, i) => {
      let a = qs[i] as MorningItem;
      return {
        a,
        b,
        gap: Math.round((b.at.getTime() - a.at.getTime()) / 60000),
      };
    });
    let bad = pairs.filter((p) => p.gap < 10);
    if (bad.length) {
      return {
        warn: true,
        text: `${bad.map((p) => `${p.a.time} and ${p.b.time} are ${p.gap} min apart`).join('; ')}. T04 wants at least 10 minutes between quote posts.`,
      };
    }
    let close = pairs.reduce((m, p) => (p.gap < m.gap ? p : m));
    return {
      warn: false,
      text: `No two quote posts closer than 10 minutes (T04). Closest pair: ${close.a.time} and ${close.b.time}, ${close.gap === 10 ? 'exactly 10' : `${close.gap} minutes apart`}.`,
    };
  }
  get frontLoad() {
    let l = this.launch;
    if (!l) return null;
    let day = dayKey(l);
    let active = this.fw.drafts.filter(
      (d) => d.scheduledFor && draftState(d) !== 'dropped',
    );
    let onDay = active.filter((d) => dayKey(d.scheduledFor) === day).length;
    let best = CASCADE.reduce((m, d) => (d.median > m.median ? d : m));
    let next = new Date(l.getTime() + 864e5)
      .toLocaleDateString('en-US', {
        timeZone: NY,
        weekday: 'short',
        month: 'short',
        day: 'numeric',
      })
      .replace(',', '');
    let warn = active.length > 0 && onDay / active.length >= 0.4;
    return {
      warn,
      lead: warn ? '⚠ The plan is front-loaded.' : 'Follow-ups.',
      text: `${onDay} of ${active.length} scheduled drafts fall on ${shortDate(l)}, but a follow-up a day later keeps the most attention: ${pct(best.median)} of the anchor’s views (median of ${best.n}).${warn ? ` A recap on ${next} is worth more than one more post that morning.` : ''}`,
    };
  }
  buildCascade = (w: number) => cascadeChart(w);
  buildRhythm = (w: number) => rhythmChart(w);

  // ── on the go: one needs-you draft at a time ──
  get goQueue() {
    return this.queue.filter(this.isNeeds);
  }
  get goCurrent(): PostDraft | null {
    return this.goQueue[0] ?? null;
  }
  get goDone() {
    let live = new Set(this.goQueue.map((d) => String(d.id)));
    return this.goActed.filter((id) => !live.has(id));
  }
  get goTotal() {
    return this.goDone.length + this.goQueue.length;
  }
  get goCounter() {
    return this.goCurrent
      ? `${this.goDone.length + 1} of ${this.goTotal} to approve`
      : 'All done';
  }
  get goDots() {
    let at = this.goDone.length;
    return Array.from({ length: this.goTotal }, (_, i) => ({
      cls: i < at ? 'done' : i === at ? 'now' : '',
    }));
  }
  get goFillValues(): Record<number, string> {
    let d = this.goCurrent;
    let out: Record<number, string> = {};
    if (!d) return out;
    let pre = `${d.id}#`;
    for (let [k, v] of Object.entries(this.goFills))
      if (k.startsWith(pre)) out[Number(k.slice(pre.length))] = v;
    return out;
  }
  get goText() {
    return fillBlanks(this.goCurrent?.text, this.goFillValues);
  }
  get goBlocked() {
    return blanksIn(this.goText).length > 0 || !this.goText.trim();
  }
  get goView() {
    let d = this.goCurrent;
    if (!d) return null;
    let id = d.id;
    let a = d.account as Account | undefined;
    let ev = evidenceRows(d)[0];
    let fills = this.goFillValues;
    return {
      handle: a?.handle ? `@${a.handle}` : 'No account',
      xName: a?.displayName ?? a?.handle ?? 'No account',
      xHandle: a?.handle ?? '',
      xVerified: a?.role === 'Company',
      xTime: d.scheduledFor ? shortDate(d.scheduledFor as any) : 'now',
      quoteOf: d.quoteOfUrl ?? null,
      initials: initials(a?.displayName ?? a?.handle),
      tone: htmlSafe(`--tone: ${accountTone(a)}`),
      when: longWhen(d.scheduledFor),
      shape: String(d.shape ?? 'Single').toUpperCase(),
      parts: previewParts(d.text, fills),
      blanks: blanksIn(d.text).map((prompt, index) => ({
        prompt,
        index,
        value: fills[index] ?? '',
        inputId: `go-fill-${index}-${id}`,
      })),
      why: d.rationale ?? '',
      evWho: ev
        ? `@${ev.authorHandle ?? '?'}${ev.authorFollowers ? `, ${compact(ev.authorFollowers)} followers` : ''}`
        : '',
      evLift: ev
        ? ev.lift != null
          ? liftText(ev.lift)
          : `${compact(ev.impressions)} views`
        : '',
      signal: draftSignal(d),
    };
  }
  get goApproveLabel() {
    return this.goBlocked ? 'Fill the blank first' : 'Approve';
  }
  get goResult() {
    let byId = new Map(this.fw.drafts.map((d) => [String(d.id), d] as const));
    let approved = this.goActed.filter((id) => byId.get(id)?.isApproved).length;
    let back = this.goActed.filter(
      (id) => byId.get(id)?.status === 'Changes requested',
    ).length;
    return `${approved} approved, ${back} sent back to Claude. Approved posts wait in the run of show; nothing leaves the sandbox.`;
  }
  get goBusy() {
    let d = this.goCurrent;
    return d ? this.fw.isBusy(`go-${d.id}`) : false;
  }
  setGoFill = (index: number, e: Event) => {
    let d = this.goCurrent;
    if (!d) return;
    this.goFills = {
      ...this.goFills,
      [`${d.id}#${index}`]: (e.target as HTMLInputElement).value,
    };
  };
  goApprove = async () => {
    let d = this.goCurrent;
    if (!d || this.goBlocked) return;
    let draft = d;
    let text = this.goText;
    let edited = text !== (draft.text ?? '');
    this.goActed = [...this.goActed.filter((x) => x !== draft.id), draft.id];
    await this.fw.run(
      `go-${draft.id}`,
      async () => {
        let ops = operations(draft) as any;
        if (edited) await ops.revise({ text, note: draft.reviewNotes ?? null });
        await ops.approve({});
      },
      'Approved. Post it by hand when its time comes.',
    );
    this.clearGoFills(String(draft.id));
  };
  clearGoFills = (id: string) => {
    this.goFills = Object.fromEntries(
      Object.entries(this.goFills).filter(([k]) => !k.startsWith(`${id}#`)),
    );
  };
  toggleGoSend = () => {
    this.goSending = !this.goSending;
  };
  setGoNote = (e: Event) => {
    this.goNote = (e.target as HTMLTextAreaElement).value;
  };
  goSendBack = async () => {
    let d = this.goCurrent;
    if (!d) return;
    let draft = d;
    let note = this.goNote.trim() || null;
    this.goActed = [...this.goActed.filter((x) => x !== draft.id), draft.id];
    await this.fw.run(
      `go-${draft.id}`,
      () => (operations(draft) as any).requestChanges({ note }),
      'Sent back to Claude.',
    );
    this.goNote = '';
    this.goSending = false;
  };
  goRestart = () => {
    this.goActed = [];
  };
  seeShow = () => {
    this.view = 'show';
  };

  <template>
    <div class='studio' {{this.measure}}>
      <div class='views'>
        <SegmentedControl
          @options={{this.viewOptions}}
          @value={{this.view}}
          @onValueChange={{this.setView}}
          @label='Studio view'
        />
      </div>

      {{#if this.showDesk}}
        <section class='desk'>
          <div class='desk-head'>
            <h1>Approval desk</h1>
            <div class='chips' role='radiogroup' aria-label='Filter by account'>
              {{#each this.filters as |f|}}
                <label class='fchip {{if f.on "on"}}' for={{f.inputId}}>
                  <input
                    id={{f.inputId}}
                    type='radio'
                    name='studio-filter'
                    value={{f.key}}
                    checked={{f.on}}
                    {{on 'change' (fn this.setFilter f.key)}}
                  />
                  {{f.label}}
                  <span class='n'>{{f.count}}</span>
                </label>
              {{/each}}
            </div>
            <span class='tally'>{{this.waiting}}
              waiting ·
              {{this.approvedSession}}
              approved this session</span>
          </div>
          <div class='desk-body'>
            <aside class='queue' aria-label='Queue'>
              <Choreo as |c|>
                {{#each this.items key='id' as |it|}}
                  <button
                    type='button'
                    class='q
                      {{if it.selected "sel"}}
                      {{if it.needs "needs"}}
                      st-{{it.state}}'
                    aria-pressed={{if it.selected 'true' 'false'}}
                    {{on 'click' (fn this.pick it.id)}}
                    {{motion id=(concat 'studio-q-' it.id) role='queue'}}
                  >
                    <span class='q-top' style={{it.toneStyle}}><span
                        class='sq'
                      ></span><span class='q-who'>{{it.handle}}
                        ·
                        {{it.when}}</span><span
                        class='q-st'
                      >{{it.label}}</span></span>
                    <span class='q-title'>{{it.title}}</span>
                    <span class='q-sig'><SignalChip
                        @signal={{it.signal}}
                      /></span>
                    <span class='q-by'>{{it.byline}}</span>
                  </button>
                {{else}}
                  <EmptyState
                    @size='s'
                    @title='Nothing waiting'
                    @message='Every draft is approved, posted or dropped. Claude adds new drafts here.'
                  />
                {{/each}}
                <c.Parallel>
                  <c.Move @of={{c.moved 'queue'}} @spring={{queueSpring}} />
                  <c.Tween
                    @of={{c.inserted 'queue'}}
                    @opacity={{array 0 1}}
                    @y={{array 8 0}}
                    @duration={{0.22}}
                  />
                  <c.Tween
                    @of={{c.removed 'queue'}}
                    @opacity={{array 1 0}}
                    @x={{array 0 48}}
                    @duration={{0.28}}
                  />
                </c.Parallel>
              </Choreo>
            </aside>
            <div class='editor'>
              {{#if this.current}}
                <DraftEditor
                  @draft={{this.current}}
                  @launch={{this.launch}}
                  @run={{this.fw.run}}
                  @isBusy={{this.fw.isBusy}}
                  @open={{this.openCard}}
                  @extraChecks={{this.currentChecks}}
                />
              {{else}}
                <EmptyState
                  @title='Queue clear'
                  @message='Nothing needs you right now. Approved posts wait in the run of show.'
                />
              {{/if}}
            </div>
          </div>
        </section>
      {{/if}}

      {{#if this.showStepper}}
        <section class='go' aria-label='Approve on the go'>
          <div class='go-head'>
            <span class='go-count'>{{this.goCounter}}</span>
          </div>
          <div class='dots' aria-hidden='true'>{{#each this.goDots as |d|}}<span
                class='pdot {{d.cls}}'
              ></span>{{/each}}</div>
          {{#if this.goView}}
            <article class='go-card'>
              <div class='go-who' style={{this.goView.tone}}>
                <span
                  class='av'
                  aria-hidden='true'
                >{{this.goView.initials}}</span>
                <span class='go-names'><b>{{this.goView.handle}}</b><span
                  >{{this.goView.when}}</span></span>
                <span class='pill'>{{this.goView.shape}}</span>
              </div>
              <XPost
                @name={{this.goView.xName}}
                @handle={{this.goView.xHandle}}
                @verified={{this.goView.xVerified}}
                @time={{this.goView.xTime}}
                @parts={{this.goView.parts}}
                @quoteOf={{this.goView.quoteOf}}
              />
              {{#each this.goView.blanks as |b|}}
                <div class='go-fill'>
                  <label for={{b.inputId}}>Fill the blank: {{b.prompt}}</label>
                  <input
                    id={{b.inputId}}
                    type='text'
                    value={{b.value}}
                    placeholder='The real detail'
                    {{on 'input' (fn this.setGoFill b.index)}}
                  />
                </div>
              {{/each}}
              <div class='go-why'>
                <span class='eyebrow'>Why Claude wrote this</span>
                <span class='go-sig'><SignalChip
                    @signal={{this.goView.signal}}
                    @show='why'
                  /></span>
                <span class='go-rat'>{{if
                    this.goView.why
                    this.goView.why
                    'Claude left no reasoning on this draft.'
                  }}</span>
                {{#if this.goView.evWho}}
                  <span class='go-ev'><span>{{this.goView.evWho}}</span><b
                    >{{this.goView.evLift}}</b></span>
                {{/if}}
              </div>
            </article>
            {{#if this.goSending}}
              <div class='go-note'>
                <label for='studio-go-note'>What should Claude change?
                  (optional)</label>
                <textarea
                  id='studio-go-note'
                  rows='3'
                  value={{this.goNote}}
                  {{on 'input' this.setGoNote}}
                ></textarea>
                <div class='go-acts'>
                  <Button
                    @size='l'
                    @appearance='outlined'
                    {{on 'click' this.toggleGoSend}}
                  >Cancel</Button>
                  <Button
                    @size='l'
                    @appearance='accent'
                    @tone='primary'
                    @busy={{this.goBusy}}
                    {{on 'click' this.goSendBack}}
                  >Send back to Claude</Button>
                </div>
              </div>
            {{else}}
              <div class='go-acts'>
                <Button
                  @size='l'
                  @appearance='outlined'
                  {{on 'click' this.toggleGoSend}}
                >Send back</Button>
                <Button
                  @size='l'
                  @appearance='accent'
                  @tone='primary'
                  @disabled={{this.goBlocked}}
                  @busy={{this.goBusy}}
                  {{on 'click' this.goApprove}}
                >{{this.goApproveLabel}}</Button>
              </div>
            {{/if}}
          {{else}}
            <div class='go-clear'>
              <span class='big'>Queue clear.</span>
              <span>{{this.goResult}}</span>
              <div class='go-acts'>
                <Button
                  @size='l'
                  @appearance='outlined'
                  {{on 'click' this.goRestart}}
                >Start over</Button>
                <Button
                  @size='l'
                  @appearance='accent'
                  @tone='primary'
                  {{on 'click' this.seeShow}}
                >See the run of show</Button>
              </div>
            </div>
          {{/if}}
        </section>
      {{/if}}

      {{#if (eq this.view 'show')}}
        <section class='show'>
          <div class='show-head'>
            <div class='show-lede'>
              <span class='eyebrow'>Studio · run of show</span>
              <h1>{{this.launchTitle}}</h1>
              <p>One compressed window, 9 AM to 1 PM ET. The founder anchors,
                the company supports, and quote posts land at least ten minutes
                apart so the same buyers see Boxel four times before lunch.</p>
            </div>
            <dl class='stats'>
              <div><dt>Posts</dt><dd>{{this.stats.posts}}</dd></div>
              <div><dt>Accounts</dt><dd>{{this.stats.accounts}}</dd></div>
              <div><dt>Paid</dt><dd>{{this.stats.paid}}</dd></div>
            </dl>
          </div>

          {{#if this.launch}}
            <div class='morning'>
              <div class='m-head'>
                <h2>The morning, by account</h2>
                <ul class='legend'>
                  <li><span class='g idea'></span>Idea · proposed</li>
                  <li><span class='g drafting'></span>Drafting</li>
                  <li><span class='g needs'></span>Needs approval</li>
                  <li><span class='g approved'></span>Approved</li>
                </ul>
              </div>
              <div class='lanes-wrap'>
                <div class='lanes'>
                  <div class='lane-label head'></div>
                  <div class='track head'>
                    <span class='band' style={{this.bandStyle}}></span>
                    <span class='first' style={{this.firstHourStyle}}></span>
                    {{#each this.ticks as |t|}}<span
                        class='tick'
                        style={{t.style}}
                      >{{t.label}}</span>{{/each}}
                  </div>
                  {{#each this.lanes as |l|}}
                    <div class='lane-label'><span
                        class='sw {{l.kind}}'
                        style={{l.swatch}}
                      ></span>{{l.label}}</div>
                    <div class='track' style={{l.rowStyle}}>
                      <span class='band soft' style={{this.bandStyle}}></span>
                      {{#each l.marks as |m|}}
                        <button
                          type='button'
                          class='mk {{m.glyph}} {{if m.after "after"}}'
                          style={{m.style}}
                          title={{m.tip}}
                          aria-label={{m.tip}}
                          {{on 'click' (fn this.openCard m.card)}}
                        >
                          <span class='g' aria-hidden='true'></span>
                          <span class='ml'>{{#if m.signal}}<SignalChip
                                @signal={{m.signal}}
                                @size='dot'
                              />
                            {{/if}}{{m.prefix}}<b>{{m.time}}</b>
                            {{m.label}}</span>
                        </button>
                      {{else}}
                        <span class='lane-empty'>{{l.empty}}</span>
                      {{/each}}
                    </div>
                  {{/each}}
                </div>
              </div>
              <ol class='agenda'>
                {{#each this.agenda as |a|}}
                  <li>
                    <button
                      type='button'
                      class='ag {{a.glyph}}'
                      style={{a.style}}
                      aria-label={{a.tip}}
                      {{on 'click' (fn this.openCard a.card)}}
                    >
                      <b>{{a.time}}</b><span
                        class='g'
                        aria-hidden='true'
                      ></span><span class='ag-t'><span class='ag-l'>{{#if
                            a.signal
                          }}<SignalChip @signal={{a.signal}} @size='dot' />
                          {{/if}}{{a.label}}</span><span
                        >{{a.lane}}</span></span>
                    </button>
                  </li>
                {{else}}
                  <li class='quiet'>Nothing is scheduled for launch day yet.</li>
                {{/each}}
              </ol>
              <div class='notes'>
                <span><b>First hour (highlighted).</b>
                  The team answers every reply; reply chains widen reach (T06).</span>
                <span class='{{if this.spacing.warn "warn"}}'><b>{{if
                      this.spacing.warn
                      '⚠ '
                    }}Spacing.</b>
                  {{this.spacing.text}}</span>
              </div>
            </div>
          {{else}}
            <EmptyState
              @title='No launch date'
              @message='Set the launch date on the app card to lay out the morning.'
            />
          {{/if}}

          <div class='charts'>
            <div class='panel'>
              <h2>After the anchor: how much attention a follow-up keeps</h2>
              <p class='sub'>Follow-up views as a share of the anchor’s, median
                and range, from 30 measured self-quote follow-ups.</p>
              <div
                class='plot'
                role='img'
                aria-label='Follow-up retention by offset: T+0 21%, T+2–4h 34%, T+7–16h 35%, T+1 day 46%, T+2–3 days 8%, T+6–9 days 17%.'
                {{plotInto this.buildCascade}}
              ></div>
              {{#if this.frontLoad}}
                <p class='call {{if this.frontLoad.warn "warn"}}'><b
                  >{{this.frontLoad.lead}}</b>
                  {{this.frontLoad.text}}</p>
              {{/if}}
              <p class='src'>Source: release planner cascade evidence, 30
                follow-ups from about 60 accounts. T+2–3 days is a small sample
                (n=2).</p>
            </div>
            <div class='panel'>
              <h2>The weekly rhythm after launch</h2>
              <p class='sub'>Update posts from 22 company accounts: median lift
                by weekday, and how many posts landed that day.</p>
              <div
                class='plot'
                role='img'
                aria-label='Median lift by weekday: Monday 2.35×, Tuesday 1.58×, Wednesday 1.17×, Thursday 1.65×, Friday 1.18×.'
                {{plotInto this.buildRhythm}}
              ></div>
              <p class='sub'>75 of 100 update posts land Tue–Thu, yet Monday
                lifts most. Monday and Thursday updates beat the crowded
                Wednesday slot.</p>
              <p class='src'>Source: product-update dashboard cadence notes, Oct
                12 pull. The weekend had 2 posts, too few to chart.</p>
            </div>
          </div>
        </section>
      {{/if}}
    </div>
    <style scoped>
      .studio {
        container: studio / inline-size;
        display: flex;
        flex-direction: column;
        gap: 18px;
        min-width: 0;
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .views {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        justify-content: flex-end;
        gap: 10px;
      }
      .eyebrow {
        font: 500 11px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      h1 {
        margin: 0;
        font: 500 26px/1.15 var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
      }
      h2 {
        margin: 0;
        font-size: 17px;
        font-weight: 600;
      }
      .quiet {
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }

      /* ── desk ── */
      .desk {
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 16px;
        background: var(--fw-paper, #f4f4f1);
        overflow: hidden;
      }
      .desk-head {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 12px 24px;
        padding: 18px 24px;
        border-bottom: 1px solid var(--fw-line, #deddd7);
      }
      .chips {
        display: flex;
        flex-wrap: wrap;
        gap: 6px;
      }
      .fchip {
        position: relative;
        display: inline-flex;
        align-items: center;
        gap: 6px;
        height: 34px;
        padding: 0 12px;
        border-radius: 999px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        font: 500 13px var(--fw-sans, sans-serif);
        cursor: pointer;
      }
      .fchip input {
        position: absolute;
        opacity: 0;
        width: 1px;
        height: 1px;
        pointer-events: none;
      }
      .fchip:has(input:focus-visible) {
        outline: 2px solid var(--fw-ink, #131416);
        outline-offset: 2px;
      }
      .fchip.on {
        background: var(--fw-ink, #131416);
        border-color: var(--fw-ink, #131416);
        color: var(--fw-paper, #f4f4f1);
      }
      .n {
        font: 12px var(--fw-mono, monospace);
        opacity: 0.75;
      }
      .tally {
        margin-left: auto;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .desk-body {
        display: flex;
        flex-wrap: wrap;
        align-items: stretch;
      }
      .queue {
        flex: 0 0 320px;
        box-sizing: border-box;
        max-height: 1120px;
        overflow-y: auto;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 18px;
        border-right: 1px solid var(--fw-line, #deddd7);
      }
      .editor {
        flex: 999 1 560px;
        min-width: 0;
        display: flex;
        flex-direction: column;
        background: var(--fw-panel, #fff);
      }
      .q {
        all: unset;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        gap: 6px;
        width: 100%;
        padding: 12px 14px;
        border-radius: 12px;
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
        cursor: pointer;
      }
      .q.needs {
        border-style: solid;
        border-color: var(--fw-line, #deddd7);
      }
      .q.sel {
        background: var(--fw-panel, #fff);
        border: 1.5px solid var(--fw-ink, #131416);
      }
      .q:hover {
        background: var(--fw-panel, #fff);
      }
      .q:focus-visible {
        outline: 2px solid var(--fw-ink, #131416);
        outline-offset: 2px;
      }
      .q-top {
        display: flex;
        align-items: center;
        gap: 8px;
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
        min-width: 0;
      }
      .q-who {
        min-width: 0;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .sq {
        flex: none;
        width: 8px;
        height: 8px;
        border-radius: 2px;
        background: var(--tone);
      }
      .q-st {
        margin-left: auto;
        flex: none;
        padding: 1px 8px;
        border-radius: 999px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        font-size: 10px;
        text-transform: uppercase;
      }
      .needs .q-st {
        border-color: var(--fw-ink, #131416);
        background: var(--fw-ink, #131416);
        color: var(--fw-paper, #f4f4f1);
      }
      .st-stale .q-st {
        border-color: var(--fw-line-strong, #c9c8c1);
        background: var(--fw-panel-2, #efeeea);
        color: var(--fw-ink, #131416);
      }
      .q-title {
        font-size: 14px;
        line-height: 1.4;
      }
      .q-sig {
        display: flex;
      }
      .q-by {
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }

      /* ── on the go ── */
      .go {
        align-self: center;
        width: 100%;
        max-width: 420px;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        gap: 14px;
      }
      .go-head {
        display: flex;
        justify-content: flex-end;
      }
      .go-count {
        font: 500 12px var(--fw-mono, monospace);
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .dots {
        display: flex;
        gap: 4px;
      }
      .pdot {
        flex: 1;
        height: 4px;
        border-radius: 2px;
        background: var(--fw-line, #deddd7);
      }
      .pdot.done {
        background: var(--fw-muted, #5f5d57);
      }
      .pdot.now {
        background: var(--fw-ink, #131416);
      }
      .go-card {
        display: flex;
        flex-direction: column;
        gap: 14px;
        padding: 18px;
        border-radius: 20px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .go-who {
        display: flex;
        align-items: center;
        gap: 10px;
      }
      .av {
        flex: none;
        width: 38px;
        height: 38px;
        border-radius: 50%;
        display: grid;
        place-items: center;
        background: var(--tone);
        color: #fff;
        font: 600 13px var(--fw-sans, sans-serif);
      }
      .go-names {
        display: flex;
        flex-direction: column;
        line-height: 1.3;
        min-width: 0;
      }
      .go-names b {
        font-size: 14px;
      }
      .go-names span {
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .pill {
        margin-left: auto;
        padding: 3px 8px;
        border-radius: 999px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        font: 10px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .go-text {
        margin: 0;
        white-space: pre-line;
        font-size: 16px;
        line-height: 1.5;
        overflow-wrap: anywhere;
      }
      mark {
        padding: 0 3px;
        border-radius: 4px;
        background: var(--fw-panel-2, #efeeea);
        color: var(--fw-ink, #131416);
        outline: 1px dashed var(--fw-line-strong, #c9c8c1);
      }
      mark.filled {
        background: var(--fw-panel-2, #efeeea);
        color: var(--fw-ink, #131416);
        outline: 1px solid var(--fw-line-strong, #c9c8c1);
      }
      .poll {
        margin: 0;
        padding: 0;
        list-style: none;
        display: flex;
        flex-direction: column;
        gap: 6px;
      }
      .poll li {
        padding: 6px 12px;
        border-radius: 999px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        font-size: 14px;
      }
      .go-fill,
      .go-note {
        display: flex;
        flex-direction: column;
        gap: 6px;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .go-fill input,
      .go-note textarea {
        box-sizing: border-box;
        width: 100%;
        min-height: 44px;
        padding: 10px 12px;
        border-radius: 10px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        background: var(--fw-sunk, #fafaf8);
        color: var(--fw-ink, #131416);
        font: 15px var(--fw-sans, sans-serif);
      }
      .go-fill input:focus,
      .go-note textarea:focus {
        outline: 2px solid var(--fw-ink, #131416);
        outline-offset: 2px;
      }
      .go-why {
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 12px;
        border-radius: 12px;
        background: var(--fw-sunk, #fafaf8);
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
      }
      .go-sig {
        display: block;
        line-height: 1.6;
      }
      .go-rat {
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
        white-space: pre-line;
      }
      .go-ev {
        display: flex;
        justify-content: space-between;
        gap: 10px;
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .go-ev b {
        font-family: var(--fw-mono, monospace);
        color: var(--fw-ink, #131416);
      }
      .go-acts {
        display: grid;
        grid-template-columns: 1fr 1.4fr;
        gap: 10px;
      }
      .go-clear {
        display: flex;
        flex-direction: column;
        gap: 14px;
        padding: 24px 0;
        font-size: 15px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .big {
        font: 500 30px/1.15 var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
        color: var(--fw-ink, #131416);
      }

      /* ── run of show ── */
      .show {
        display: flex;
        flex-direction: column;
        gap: 36px;
      }
      .show-head {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        align-items: flex-end;
        gap: 20px;
      }
      .show-lede {
        display: flex;
        flex-direction: column;
        gap: 10px;
        max-width: 760px;
      }
      .show-lede h1 {
        font-size: 34px;
        letter-spacing: -0.025em;
      }
      .show-lede p {
        margin: 0;
        font-size: 17px;
        color: var(--fw-ink-2, #3e3d39);
        text-wrap: pretty;
      }
      .stats {
        margin: 0;
        display: flex;
        gap: 28px;
        padding: 16px 20px;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 14px;
        background: var(--fw-panel, #fff);
      }
      .stats div {
        display: flex;
        flex-direction: column;
        gap: 4px;
      }
      dt {
        font: 11px var(--fw-mono, monospace);
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      dd {
        margin: 0;
        font: 400 26px/1 var(--fw-display, sans-serif);
      }
      .morning {
        display: flex;
        flex-direction: column;
        gap: 14px;
      }
      .m-head {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        align-items: baseline;
        gap: 12px;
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
        --tone: var(--fw-muted, #5f5d57);
      }
      .legend li {
        display: flex;
        align-items: center;
        gap: 6px;
      }
      .g {
        flex: none;
        width: 14px;
        height: 14px;
        box-sizing: border-box;
        border-radius: 50%;
        border: 2px solid var(--tone);
        background: transparent;
      }
      .drafting > .g,
      .g.drafting {
        background: linear-gradient(90deg, var(--tone) 50%, transparent 50%);
      }
      .needs > .g,
      .g.needs {
        background: var(--tone);
        box-shadow:
          0 0 0 2px var(--fw-panel, #fff),
          0 0 0 4px var(--fw-ink, #131416);
      }
      .approved > .g,
      .g.approved {
        background: var(--tone);
        border-color: var(--fw-ink, #131416);
      }
      .lanes-wrap {
        overflow-x: auto;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 16px;
        background: var(--fw-panel, #fff);
      }
      .lanes {
        min-width: 880px;
        display: grid;
        grid-template-columns: 170px minmax(0, 1fr);
      }
      .lane-label {
        display: flex;
        align-items: center;
        gap: 8px;
        padding: 0 16px;
        border-bottom: 1px solid var(--fw-line-soft, #eae9e4);
        font-size: 14px;
        font-weight: 500;
      }
      .lane-label.head {
        border-bottom-color: var(--fw-line, #deddd7);
      }
      .sw {
        width: 10px;
        height: 10px;
        border-radius: 3px;
        background: var(--tone);
      }
      .sw.paid {
        box-sizing: border-box;
        border: 1px solid var(--tone);
        background: repeating-linear-gradient(
          45deg,
          var(--tone) 0 2px,
          transparent 2px 4px
        );
      }
      .track {
        position: relative;
        border-bottom: 1px solid var(--fw-line-soft, #eae9e4);
      }
      .track.head {
        height: 40px;
        border-bottom-color: var(--fw-line, #deddd7);
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .lanes > :nth-last-child(-n + 2) {
        border-bottom: 0;
      }
      .band {
        position: absolute;
        top: 0;
        bottom: 0;
        background: var(--fw-panel-2, #efeeea);
      }
      .band.soft {
        opacity: 0.6;
      }
      .first {
        position: absolute;
        top: 0;
        bottom: 0;
        background: color-mix(
          in srgb,
          var(--fw-ink-2, #3e3d39) 9%,
          transparent
        );
      }
      .tick {
        position: absolute;
        top: 12px;
        transform: translateX(-50%);
        white-space: nowrap;
      }
      .mk {
        all: unset;
        position: absolute;
        display: flex;
        flex-direction: column;
        align-items: flex-start;
        gap: 4px;
        transform: translateX(-7px);
        cursor: pointer;
        max-width: 190px;
      }
      .mk.after {
        align-items: flex-end;
        transform: none;
      }
      .mk:focus-visible {
        outline: 2px solid var(--fw-ink, #131416);
        outline-offset: 3px;
        border-radius: 4px;
      }
      .ml {
        font-size: 12px;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
        max-width: 100%;
      }
      .ml b {
        font-weight: 600;
      }
      .mk:hover .ml {
        text-decoration: underline;
      }
      .after .ml {
        color: var(--fw-muted, #5f5d57);
      }
      .lane-empty {
        position: absolute;
        left: 12%;
        top: 50%;
        transform: translateY(-50%);
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .agenda {
        display: none;
        margin: 0;
        padding: 0;
        list-style: none;
        flex-direction: column;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 14px;
        background: var(--fw-panel, #fff);
        overflow: hidden;
      }
      .agenda li {
        border-bottom: 1px solid var(--fw-line-soft, #eae9e4);
      }
      .agenda li:last-child {
        border-bottom: 0;
      }
      .agenda li.quiet {
        padding: 12px 14px;
      }
      .ag {
        all: unset;
        box-sizing: border-box;
        width: 100%;
        display: grid;
        grid-template-columns: 64px 14px minmax(0, 1fr);
        gap: 10px;
        align-items: center;
        padding: 10px 14px;
        cursor: pointer;
        font-size: 14px;
      }
      .ag b {
        font: 600 13px var(--fw-mono, monospace);
      }
      .ag-t {
        display: flex;
        flex-direction: column;
        min-width: 0;
      }
      .ag-t .ag-l {
        font-size: 14px;
        color: var(--fw-ink, #131416);
      }
      .ag-t span {
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .ag:focus-visible {
        outline: 2px solid var(--fw-ink, #131416);
        outline-offset: -2px;
      }
      .notes {
        display: flex;
        flex-wrap: wrap;
        gap: 10px 24px;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .notes b {
        color: var(--fw-ink, #131416);
        font-weight: 600;
      }
      .notes .warn {
        padding: 4px 10px;
        border-radius: 8px;
        background: var(--fw-panel-2, #efeeea);
        color: var(--fw-ink, #131416);
      }
      .notes .warn b {
        color: inherit;
      }
      .charts {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(480px, 100%), 1fr));
        gap: 24px;
      }
      .panel {
        display: flex;
        flex-direction: column;
        gap: 12px;
        min-width: 0;
        padding: 22px;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 16px;
        background: var(--fw-panel, #fff);
      }
      .sub,
      .src {
        margin: 0;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .src {
        font: 11px var(--fw-mono, monospace);
      }
      .plot {
        width: 100%;
        min-height: 120px;
      }
      .call {
        margin: 0;
        padding: 12px 14px;
        border-radius: 10px;
        border: 1px solid var(--fw-line, #deddd7);
        font-size: 14px;
      }
      .call.warn {
        border-color: var(--fw-line-strong, #c9c8c1);
        background: var(--fw-panel-2, #efeeea);
        color: var(--fw-ink, #131416);
      }

      @container studio (max-width: 900px) {
        .queue {
          flex: 1 1 100%;
          max-height: 420px;
          border-right: 0;
          border-bottom: 1px solid var(--fw-line, #deddd7);
        }
      }
      @container studio (max-width: 620px) {
        .lanes-wrap {
          display: none;
        }
        .agenda {
          display: flex;
        }
        .show-lede h1 {
          font-size: 26px;
        }
        .show-lede p {
          font-size: 15px;
        }
        .stats {
          width: 100%;
          box-sizing: border-box;
          justify-content: space-between;
          gap: 12px;
        }
        dd {
          font-size: 22px;
        }
        .panel {
          padding: 16px;
        }
      }
    </style>
  </template>
}
