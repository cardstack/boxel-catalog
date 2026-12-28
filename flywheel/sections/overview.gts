// Overview: momentum. The latest read and what it changed, the flywheel with live counts per stage,
// the next three weeks of launches, and what is waiting on a person right now.
import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { htmlSafe } from '@ember/template';
import { operations } from '@cardstack/base/operations';
import { Button } from '@cardstack/pretui/components/button';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import { motion } from 'glimmer-motion';
import type { CardDef } from '@cardstack/base/card-api';
import type {
  PostSample,
  Conversation,
  ResearchRequest,
  Interpretation,
} from '../research';
import type { PostDraft, Idea } from '../plan';
import type { Play } from '../playbook';
import type { Account, Deal } from '../network';
import type { SectionSignature } from './context';
import {
  HORIZONS,
  HORIZON_LABEL,
  compact,
  shortDate,
  dayTime,
  dayKey,
  timeOnly,
} from '../shared';
import { ownedPosts, metricsOf } from '../kit/owned';
import { SignalChip } from '../kit/signal-chip';
import {
  pace,
  read as readSignal,
  idea as ideaSignal,
  type Signal,
} from '../kit/signal';
import { latestRead, rowsOf, readBlocks, whoName } from './evidence';

const TZ = 'America/New_York';
const upper = (s: string) => s.toUpperCase();
const money = (n: number) => `$${Math.round(n).toLocaleString('en-US')}`;
const plural = (n: number, one: string, many = `${one}s`) =>
  `${n} ${n === 1 ? one : many}`;
const plus22 = (y: number) => y + 22;
const chipStyle = (c: string) => htmlSafe(`--c: ${c}`);
const showAll = (n: number) => `Show all ${n}`;
const showMoreN = (n: number) => `Show ${n} more`;

// The six stages in ring order, clockwise from the top. Arc paths and label positions come from
// the design (a 196px ring centred at 300,300).
const RING = [
  {
    id: 'sense',
    name: 'Sense',
    d: 'M 307.5 104.1 A 196 196 0 0 1 465.9 195.6',
    x: 436,
    y: 58,
    anchor: 'start',
  },
  {
    id: 'plan',
    name: 'Plan',
    d: 'M 473.4 208.6 A 196 196 0 0 1 473.4 391.4',
    x: 548,
    y: 292,
    anchor: 'start',
  },
  {
    id: 'draft',
    name: 'Draft',
    d: 'M 465.9 404.4 A 196 196 0 0 1 307.5 495.9',
    x: 436,
    y: 530,
    anchor: 'start',
  },
  {
    id: 'approve',
    name: 'Approve',
    d: 'M 292.5 495.9 A 196 196 0 0 1 134.1 404.4',
    x: 164,
    y: 530,
    anchor: 'end',
  },
  {
    id: 'distribute',
    name: 'Distribute',
    d: 'M 126.6 391.4 A 196 196 0 0 1 126.6 208.6',
    x: 52,
    y: 292,
    anchor: 'end',
  },
  {
    id: 'learn',
    name: 'Learn',
    d: 'M 134.1 195.6 A 196 196 0 0 1 292.5 104.1',
    x: 164,
    y: 58,
    anchor: 'end',
  },
];

type Glyph = 'idea' | 'agent' | 'you' | 'done';
const GLYPH_LABEL: Record<Glyph, string> = {
  idea: 'Idea',
  agent: 'Agent drafting',
  you: 'Needs your approval',
  done: 'Approved · scheduled',
};
const draftGlyph = (d: PostDraft): Glyph | null => {
  let s = d.status ?? 'Drafting';
  if (s === 'Dropped') return null;
  if (s === 'Approved' || s === 'Posted') return 'done';
  if (s === 'Needs review') return 'you';
  return String(d.text ?? '').trim() ? 'agent' : 'idea';
};
const dealGlyph = (d: Deal): Glyph | null => {
  let s = d.status ?? 'Proposed';
  if (s === 'Cancelled') return null;
  if (s === 'Proposed') return 'idea';
  if (s === 'Agreed') return 'agent';
  return 'done';
};

export class OverviewSection extends Component<SectionSignature> {
  @tracked allChanges = false;
  @tracked allApprovals = false;

  get fw() {
    return this.args.fw;
  }
  open = (c: CardDef | null | undefined) => {
    if (c) this.fw.open(c);
  };

  // ── The read ──────────────────────────────────────────────────────────────
  get read(): Interpretation | null {
    return latestRead(this.fw);
  }
  get readRows() {
    return rowsOf(this.fw, this.read);
  }
  get eyebrow() {
    let r = this.read;
    if (!r) return '';
    let by = whoName(r.interpretedBy);
    let req = this.fw.requests.find((q) => q.id === (r?.request as any)?.id);
    let src = req?.deliveredBy ? whoName(req.deliveredBy, '') : null;
    let n = this.readRows.length;
    return upper(
      `The read · week of ${shortDate(r.interpretedAt)} · written by ${by} from ${n}${src ? ` ${src}` : ''} rows`,
    );
  }
  get headParts() {
    let h = String(this.read?.headline ?? '').trim();
    let m = h.match(/^(.+?[.;])\s+(.+)$/);
    if (!m) return { head: h, lede: '' };
    let rest = m[2];
    return {
      head: m[1].replace(/;$/, '.'),
      lede: `${rest.charAt(0).toUpperCase()}${rest.slice(1)}${/[.!?]$/.test(rest) ? '' : '.'}`,
    };
  }
  get readIdeas(): Idea[] {
    let id = this.read?.id;
    return id
      ? this.fw.ideas.filter((i) => (i.interpretation as any)?.id === id)
      : [];
  }
  get proposeLine() {
    let all = this.readIdeas;
    if (!all.length) return '';
    let open = all.filter((i) => (i.status ?? 'Heard') === 'Heard').length;
    return `The read proposes ${plural(all.length, 'change')} to the plan; ${open ? `${open} wait for your call` : 'all decided'}.`;
  }
  get setAside() {
    return new Set(
      readBlocks(this.read?.findings)
        .filter((b) => /paid|autoplay|set aside|exclude/i.test(b.title))
        .flatMap((b) => b.handles),
    );
  }
  /** Hero 1: the cited post with the biggest lift, leaving out what the read set aside. */
  get topPost(): PostSample | null {
    let cited = ((this.read?.evidence ?? []) as PostSample[]).filter(Boolean);
    let pool = (cited.length ? cited : this.readRows).filter(
      (p) =>
        p.lift &&
        !this.setAside.has(String(p.authorHandle ?? '').toLowerCase()),
    );
    return [...pool].sort((a, b) => (b.lift ?? 0) - (a.lift ?? 0))[0] ?? null;
  }
  get topPostIdea(): Idea | null {
    let h = this.topPost?.authorHandle;
    if (!h) return null;
    let re = new RegExp(`@${h}\\b`, 'i');
    return (
      this.readIdeas.find((i) =>
        re.test(`${i.quote ?? ''} ${i.proposal ?? ''}`),
      ) ?? null
    );
  }
  /** Hero 2: the #1 conversation on the longest horizon that has one. */
  get topConv(): Conversation | null {
    for (let h of HORIZONS) {
      let c = this.fw.convs
        .filter((x) => x.horizon === h && x.stage !== 'Gone' && x.rank)
        .sort((a, b) => (a.rank ?? 9) - (b.rank ?? 9))[0];
      if (c) return c;
    }
    return null;
  }
  get topConvLine() {
    let c = this.topConv;
    return c
      ? `Pulse #${c.rank} ${String(HORIZON_LABEL[c.horizon ?? ''] ?? '').toLowerCase()} →`
      : '';
  }
  /** Hero 3: a challenged play, the one the read names if it names one. */
  get challenged(): Play | null {
    let plays = this.fw.plays.filter((p) => p.verdict === 'Challenged');
    let text = `${this.read?.findings ?? ''} ${this.read?.recommendations ?? ''}`;
    return (
      plays.find((p) => p.code && new RegExp(`\\b${p.code}\\b`).test(text)) ??
      plays[0] ??
      null
    );
  }
  get challengedIdea(): Idea | null {
    let code = this.challenged?.code;
    if (!code) return null;
    let re = new RegExp(`\\b${code}\\b`);
    return (
      this.readIdeas.find((i) =>
        re.test(`${i.quote ?? ''} ${i.proposal ?? ''}`),
      ) ?? null
    );
  }
  ideaLink = (i: Idea | null) =>
    i
      ? `${i.status === 'Accepted' ? 'Accepted' : i.status === 'Skipped' ? 'Skipped' : 'Proposed'}: ${i.quote} →`
      : '';
  goPulse = () => this.fw.go('pulse');
  goPlaybooks = () => this.fw.go('playbooks');
  goEvidence = () => this.fw.go('evidence');
  goStudio = () => this.fw.go('studio');

  // ── The flywheel ──────────────────────────────────────────────────────────
  get counts() {
    let fw = this.fw;
    let now = fw.now.getTime();
    let drafting = fw.drafts.filter((d) =>
      ['Drafting', 'Changes requested'].includes(d.status ?? 'Drafting'),
    ).length;
    let waiting = fw.drafts.filter(
      (d) => d.status === 'Needs review' && !d.isApproved,
    ).length;
    let scheduled = fw.drafts.filter(
      (d) =>
        d.status === 'Approved' &&
        d.scheduledFor &&
        new Date(d.scheduledFor as any).getTime() >= now,
    ).length;
    let live = fw.drafts.filter((d) => d.status === 'Posted').length;
    let feed = fw.samples.filter((p) => !p.request).length;
    let sweeps = fw.requests.filter(
      (r) =>
        r.kind === 'Sweep' &&
        ['Delivered', 'Interpreted'].includes(r.status ?? ''),
    ).length;
    let unread = fw.requests.filter((r) => r.status === 'Delivered').length;
    let heard = fw.ideas.filter(
      (i) => (i.status ?? 'Heard') === 'Heard',
    ).length;
    return {
      sense: {
        n: fw.samples.length,
        line: `${plural(fw.samples.length, 'sample')} · ${feed} from feeds`,
      },
      learn: {
        n: fw.reads.length + sweeps,
        line: `${plural(fw.reads.length, 'read')} · ${plural(sweeps, 'sweep')}`,
      },
      plan: {
        n: fw.plays.length + fw.formats.length,
        line: `${plural(fw.plays.length, 'play')} · ${plural(fw.formats.length, 'format')}`,
      },
      draft: {
        n: drafting + heard,
        line: `${drafting} drafting · ${plural(heard, 'idea')}`,
      },
      approve: { n: waiting, line: `${waiting} waiting on you` },
      distribute: {
        n: scheduled + live,
        line: `${scheduled} scheduled · ${live} live`,
      },
      raw: {
        drafting,
        waiting,
        scheduled,
        live,
        unread,
        newRows: fw.newSamples.length,
        heard,
      },
    };
  }
  get stall(): { id: string; name: string; why: string } | null {
    let r = this.counts.raw;
    if (r.waiting)
      return {
        id: 'approve',
        name: 'Approve',
        why: `${plural(r.drafting, 'draft is', 'drafts are')} queued behind ${plural(r.waiting, 'review')}.`,
      };
    if (r.unread)
      return {
        id: 'learn',
        name: 'Learn',
        why: `${plural(r.unread, 'delivery waits', 'deliveries wait')} for a read.`,
      };
    if (r.newRows)
      return {
        id: 'sense',
        name: 'Sense',
        why: `${plural(r.newRows, 'new row waits', 'new rows wait')} for triage.`,
      };
    if (r.drafting && !r.scheduled)
      return {
        id: 'draft',
        name: 'Draft',
        why: `${plural(r.drafting, 'draft is', 'drafts are')} still with the agents.`,
      };
    return null;
  }
  get ring() {
    let c = this.counts as any;
    let stall = this.stall?.id;
    return RING.map((s) => {
      let n = c[s.id].n as number;
      let tone =
        s.id === stall
          ? 'hot'
          : n === 0
            ? 'idle'
            : s.id === 'sense' && this.fw.newSamples.length
              ? 'fresh'
              : 'on';
      return {
        ...s,
        tone,
        line: c[s.id].line as string,
        needs: s.id === 'approve' && n > 0,
      };
    });
  }
  get ringLabel() {
    let parts = this.ring.map((s) => `${s.name}: ${s.line}`).join('. ');
    return `The flywheel. ${parts}.${this.stall ? ` It stalls at ${this.stall.name}.` : ''}`;
  }
  get nextUp() {
    let now = this.fw.now.getTime();
    let d = this.fw.drafts
      .filter(
        (x) =>
          x.scheduledFor &&
          x.status !== 'Dropped' &&
          new Date(x.scheduledFor as any).getTime() >= now,
      )
      .sort(
        (a, b) =>
          new Date(a.scheduledFor as any).getTime() -
          new Date(b.scheduledFor as any).getTime(),
      )[0];
    if (!d) return 'NOTHING SCHEDULED';
    let v = new Date(d.scheduledFor as any);
    return upper(
      `Next · ${v.toLocaleDateString('en-US', { timeZone: TZ, weekday: 'short' })} ${timeOnly(v)}`,
    );
  }

  // ── The next three weeks ──────────────────────────────────────────────────
  get days() {
    let today = dayKey(this.fw.now);
    let start = new Date(`${today}T12:00:00Z`).getTime();
    let launch = this.fw.launch ? dayKey(this.fw.launch) : '';
    let all = Array.from({ length: 21 }, (_, i) =>
      new Date(start + i * 864e5).toISOString().slice(0, 10),
    );
    let used = new Set([
      ...this.fw.drafts
        .filter((d) => d.scheduledFor)
        .map((d) => dayKey(d.scheduledFor)),
      ...this.fw.deals.filter((d) => d.slotAt).map((d) => dayKey(d.slotAt)),
    ]);
    let first = all.findIndex((k) => used.has(k));
    let shown = first > 0 ? all.slice(first) : all;
    return shown.map((k, i) => {
      let v = new Date(`${k}T12:00:00Z`);
      let dow = v.toLocaleDateString('en-US', {
        timeZone: 'UTC',
        weekday: 'short',
      });
      let mon = v.toLocaleDateString('en-US', {
        timeZone: 'UTC',
        month: 'short',
      });
      let n = v.getUTCDate();
      let isLaunch = k === launch;
      let label = isLaunch
        ? `${dow} ${n} · big day`
        : i === 0
          ? `${dow} ${n}`
          : n === 1
            ? `${mon} ${n}`
            : dow === 'Sat'
              ? `${dow} ${n}`
              : String(n);
      return {
        key: k,
        label: upper(label),
        isLaunch,
        long: v.toLocaleDateString('en-US', {
          timeZone: 'UTC',
          weekday: 'short',
          month: 'short',
          day: 'numeric',
        }),
      };
    });
  }
  get skippedDays() {
    let today = dayKey(this.fw.now);
    let first = this.days[0]?.key;
    return first && first !== today
      ? `Nothing is scheduled before ${this.days[0].long}.`
      : '';
  }
  get gridStyle() {
    let cols = this.days
      .map((d) => (d.isLaunch ? 'minmax(96px, 2.6fr)' : 'minmax(30px, 1fr)'))
      .join(' ');
    return htmlSafe(`grid-template-columns: minmax(130px, 168px) ${cols}`);
  }
  get lanes() {
    let accounts = [...this.fw.accounts];
    let solo = accounts.filter(
      (a) => a.role === 'Founder anchor' || a.role === 'Company',
    );
    solo.sort((a, b) =>
      a.role === 'Founder anchor'
        ? -1
        : b.role === 'Founder anchor'
          ? 1
          : String(a.handle).localeCompare(String(b.handle)),
    );
    let colors = [
      'var(--fw-ink, #131416)',
      'var(--fw-ink, #131416)',
      'var(--fw-ink, #131416)',
    ];
    let lanes: {
      id: string;
      name: string;
      account: Account | null;
      color: string;
      kind: string;
      ids: Set<string>;
    }[] = solo.map((a, i) => ({
      id: a.id,
      name: `@${a.handle ?? a.displayName}`,
      account: a,
      color: colors[i] ?? 'var(--fw-muted, #5f5d57)',
      kind: 'account',
      ids: new Set([a.id]),
    }));
    let team = accounts.filter((a) => !solo.includes(a));
    let days = this.days;
    let inWindow = new Set(days.map((d) => d.key));
    let rows = lanes.map((l) => ({
      ...l,
      drafts: this.fw.drafts.filter((d) => l.ids.has((d.account as any)?.id)),
    }));
    let deals = this.fw.deals.filter(
      (d) => d.slotAt && inWindow.has(dayKey(d.slotAt)),
    );
    let out = rows.map((r) => ({
      id: r.id,
      name: r.name,
      account: r.account,
      kind: 'account',
      color: r.color,
      cells: this.cellsFor(r.drafts, [], r.color),
    }));
    if (deals.length) {
      out.push({
        id: 'creators',
        name: 'Creators · paid',
        account: null,
        kind: 'paid',
        color: 'var(--fw-muted, #5f5d57)',
        cells: this.cellsFor([], deals, 'var(--fw-muted, #5f5d57)'),
      });
    }
    if (team.length) {
      let ids = new Set(team.map((a) => a.id));
      let drafts = this.fw.drafts.filter((d) =>
        ids.has((d.account as any)?.id),
      );
      out.push({
        id: 'team',
        name: 'Team & friends',
        account: null,
        kind: 'team',
        color: 'var(--fw-muted, #5f5d57)',
        cells: this.cellsFor(drafts, [], 'var(--fw-muted, #5f5d57)'),
      });
    }
    return out;
  }
  cellsFor = (drafts: PostDraft[], deals: Deal[], color: string) => {
    let style = htmlSafe(`--c: ${color}`);
    return this.days.map((day) => {
      let ds = drafts
        .filter((d) => d.scheduledFor && dayKey(d.scheduledFor) === day.key)
        .sort(
          (a, b) =>
            new Date(a.scheduledFor as any).getTime() -
            new Date(b.scheduledFor as any).getTime(),
        )
        .map((d) => ({
          card: d as CardDef,
          glyph: draftGlyph(d),
          title: `${day.long} · ${timeOnly(d.scheduledFor)} · ${d.title ?? d.cardTitle ?? 'Draft'} · ${d.status ?? 'Drafting'}`,
        }))
        .filter((x) => x.glyph);
      let ls = deals
        .filter((d) => dayKey(d.slotAt) === day.key)
        .map((d) => ({
          card: d as CardDef,
          glyph: dealGlyph(d),
          title: `${day.long} · ${timeOnly(d.slotAt)} · ${(d.creator as any)?.handle ? `@${(d.creator as any).handle}` : 'Creator'} · ${d.deliverable ?? ''} · ${money(d.amount ?? 0)} · ${d.status ?? 'Proposed'}`,
        }))
        .filter((x) => x.glyph);
      let spend = deals
        .filter((d) => dayKey(d.slotAt) === day.key && d.status !== 'Cancelled')
        .reduce((s, d) => s + (d.amount ?? 0), 0);
      return {
        key: day.key,
        isLaunch: day.isLaunch,
        style,
        items: [...ds, ...ls],
        spend: spend ? money(spend) : '',
      };
    });
  };
  get legend() {
    return (['idea', 'agent', 'you', 'done'] as Glyph[]).map((g) => ({
      g,
      label: GLYPH_LABEL[g],
    }));
  }
  get stackNote() {
    let keys = new Set(this.days.map((d) => d.key));
    let inWin = this.fw.drafts.filter(
      (d) =>
        d.scheduledFor &&
        d.status !== 'Dropped' &&
        keys.has(dayKey(d.scheduledFor)),
    );
    if (!inWin.length)
      return 'No drafts are scheduled in the next three weeks.';
    let launch = this.days.find((d) => d.isLaunch);
    let byDay = new Map<string, number>();
    for (let d of inWin)
      byDay.set(
        dayKey(d.scheduledFor),
        (byDay.get(dayKey(d.scheduledFor)) ?? 0) + 1,
      );
    let empty = this.days
      .filter((d) => !byDay.get(d.key))
      .map((d) => d.long.replace(/^\w+, /, ''));
    let parts: string[] = [];
    if (launch)
      parts.push(
        `${byDay.get(launch.key) ?? 0} of ${inWin.length} posts are stacked on ${launch.long.replace(/^\w+, /, '')}`,
      );
    else parts.push(`${inWin.length} posts are scheduled`);
    if (empty.length)
      parts.push(
        `while ${empty.length === 1 ? empty[0] : `days like ${empty.slice(0, 2).join(' and ')}`} ${empty.length === 1 ? 'has' : 'have'} nothing`,
      );
    return `${parts.join(', ')}.`;
  }

  // ── Targets ───────────────────────────────────────────────────────────────
  get sweepsRun() {
    return this.fw.requests.filter(
      (r) =>
        r.kind === 'Metric capture' &&
        ['Delivered', 'Interpreted'].includes(r.status ?? ''),
    ).length;
  }
  /** How much of the campaign has gone: horizon start to launch. */
  get elapsed() {
    let a = this.fw.app;
    let s = a.horizonStart ? new Date(a.horizonStart as any).getTime() : NaN;
    let e = a.launchAt ? new Date(a.launchAt as any).getTime() : NaN;
    if (Number.isNaN(s) || Number.isNaN(e) || e <= s) return 0;
    return Math.max(0, Math.min(1, (this.fw.now.getTime() - s) / (e - s)));
  }
  get readSig() {
    return this.read ? readSignal(this.read) : null;
  }
  ideaSig = (i: Idea) => ideaSignal(i);
  get targets() {
    let a = this.fw.app;
    // Actuals: our own posts since the campaign started, at their latest reading.
    let start = a.horizonStart ? new Date(a.horizonStart as any).getTime() : 0;
    let ms = ownedPosts(this.fw)
      .filter((p) => new Date(p.postedAt as any).getTime() >= start)
      .map((p) => metricsOf(this.fw, p));
    let sum = (k: 'views' | 'replies' | 'saves') =>
      ms.reduce((n, m) => n + ((m[k] as number) ?? 0), 0);
    let actual: Record<string, number | null> = {
      Impressions: sum('views'),
      Replies: sum('replies'),
      Bookmarks: sum('saves'),
      Signups: null,
    };
    let rows = [
      { k: 'Impressions', t: a.targetImpressions },
      { k: 'Replies', t: a.targetReplies },
      { k: 'Bookmarks', t: a.targetBookmarks },
      { k: 'Signups', t: a.targetSignups },
    ]
      .filter((r) => r.t)
      .map((r) => {
        let v = actual[r.k] ?? 0;
        let fmt = (x: number) =>
          r.k === 'Impressions' ? compact(x) : x.toLocaleString('en-US');
        let sig: Signal | null =
          actual[r.k] == null
            ? { level: null, why: `No ${r.k.toLowerCase()} data yet` }
            : pace(v, r.t as number, this.elapsed);
        return {
          k: r.k,
          text: `${fmt(v)} / ${fmt(r.t as number)}`,
          style: htmlSafe(
            `width:${Math.min(100, (v / (r.t as number)) * 100).toFixed(1)}%`,
          ),
          paid: false,
          sig: sig as Signal | null,
          cls: sig.level == null ? 'sig-none' : `sig-${sig.level}`,
        };
      });
    if (a.budget) {
      let spent = this.fw.deals
        .filter((d) => d.status !== 'Cancelled')
        .reduce((s, d) => s + (d.amount ?? 0), 0);
      rows.push({
        k: 'Spend committed',
        text: `${money(spent)} / ${money(a.budget)}`,
        style: htmlSafe(
          `width:${Math.min(100, (spent / a.budget) * 100).toFixed(1)}%`,
        ),
        paid: true,
        sig: null,
        cls: '',
      });
    }
    return rows;
  }
  get targetNote() {
    let n = ownedPosts(this.fw).length;
    return n
      ? `Actuals are our ${n} posts from @${this.fw.accounts
          .filter((x) => x.role === 'Company')
          .map((x) => x.handle)
          .join(
            ' and @',
          )} since the campaign started, at their latest weekly reading. Signups have no source yet, so that bar stays empty.`
      : 'Actuals fill from our own posts once Grok pulls them (Performance › Our posts). Signups have no source yet.';
  }

  // ── Needs you ─────────────────────────────────────────────────────────────
  get approvals(): PostDraft[] {
    return this.fw.drafts
      .filter((d) => d.status === 'Needs review' && !d.isApproved)
      .sort(
        (a, b) =>
          new Date((a.scheduledFor as any) ?? 0).getTime() -
          new Date((b.scheduledFor as any) ?? 0).getTime(),
      );
  }
  hasFill = (d: PostDraft) => String(d.text ?? '').includes('[[fill');
  get accountColors() {
    let solo = this.fw.accounts.filter(
      (x) => x.role === 'Founder anchor' || x.role === 'Company',
    );
    solo.sort((x, y) =>
      x.role === 'Founder anchor'
        ? -1
        : y.role === 'Founder anchor'
          ? 1
          : String(x.handle).localeCompare(String(y.handle)),
    );
    let colors = [
      'var(--fw-ink, #131416)',
      'var(--fw-ink, #131416)',
      'var(--fw-ink, #131416)',
    ];
    return new Map<any, string>(
      solo.map((x, i) => [x.id, colors[i] ?? 'var(--fw-muted, #5f5d57)']),
    );
  }
  get approvalRows() {
    let rows = this.approvals.map((d) => {
      let acct = d.account as Account | undefined;
      let name = acct?.displayName || acct?.handle || 'Unassigned';
      let first = String(d.text ?? '')
        .split(/\n\s*---\s*\n/)[0]
        .replace(/\s+/g, ' ')
        .trim();
      let parts = String(d.text ?? '').split(/\n\s*---\s*\n/).length;
      return {
        id: d.id,
        d,
        title: d.title ?? 'draft',
        name,
        handle: acct?.handle ? `@${acct.handle}` : '',
        when: d.scheduledFor ? dayTime(d.scheduledFor) : 'not scheduled',
        ini: name
          .split(/[\s_]+/)
          .filter(Boolean)
          .slice(0, 2)
          .map((w) => w[0]?.toUpperCase())
          .join(''),
        avStyle: htmlSafe(
          `background: ${this.accountColors.get((acct?.id ?? '') as any) ?? 'var(--fw-muted, #5f5d57)'}`,
        ),
        text: first,
        meta: [
          d.shape,
          parts > 1 ? `${parts} posts in the thread` : null,
          d.draftedBy ? `drafted by ${d.draftedBy}` : null,
        ]
          .filter(Boolean)
          .join(' · '),
        fill: this.hasFill(d),
      };
    });
    return {
      shown: this.allApprovals ? rows : rows.slice(0, 3),
      more: Math.max(0, rows.length - 3),
    };
  }
  toggleApprovals = () => {
    this.allApprovals = !this.allApprovals;
  };
  approve = (d: PostDraft) =>
    this.fw.run(
      `approve-${d.id}`,
      () => (operations(d) as any).approve({ at: null }),
      'Approved. Post it by hand when its slot comes.',
    );
  approving = (d: PostDraft) => this.fw.isBusy(`approve-${d.id}`);
  /** A conflict: the playbook marks a play challenged, but open drafts in the plan still use it. */
  get conflicts() {
    return this.fw.plays
      .filter((p) => p.verdict === 'Challenged')
      .map((p) => ({
        play: p,
        drafts: this.fw.drafts.filter(
          (d) =>
            (d.play as any)?.id === p.id &&
            !['Dropped', 'Posted'].includes(d.status ?? ''),
        ),
      }))
      .filter((c) => c.drafts.length)
      .map((c) => ({
        ...c,
        line: `${plural(c.drafts.length, 'draft')} in the plan still ${c.drafts.length === 1 ? 'uses' : 'use'} it.`,
      }));
  }
  get needsCount() {
    return upper(
      `${plural(this.approvals.length, 'approval')} · ${plural(this.conflicts.length, 'decision')}`,
    );
  }

  // ── Pulse right now ───────────────────────────────────────────────────────
  get pulse() {
    return HORIZONS.map((h) => ({
      h: upper(HORIZON_LABEL[h] ?? h),
      conv:
        this.fw.convs
          .filter((c) => c.horizon === h && c.stage !== 'Gone' && c.rank)
          .sort((a, b) => (a.rank ?? 9) - (b.rank ?? 9))[0] ?? null,
    })).filter((x) => x.conv);
  }
  get liveConvs() {
    return this.fw.convs.filter((c) => c.stage !== 'Gone').length;
  }
  get weekNote() {
    let w = this.pulse.find((p) => p.h === upper(HORIZON_LABEL.Week));
    if (!w?.conv) return '';
    let c = w.conv;
    let n = this.fw.drafts.filter(
      (d) => (d.conversation as any)?.id === c.id && d.status !== 'Dropped',
    ).length;
    let due = c.batchDeadline
      ? ` by ${dayTime(c.batchDeadline).replace(/,\s*\d+:\d+\s*[AP]M$/, '')}`
      : '';
    return `The week’s #1 is “${c.name}”. ${n ? `${plural(n, 'post is', 'posts are')} due against it${due}.` : `No posts are drafted against it yet${due ? `; its batch is due${due}` : ''}.`}`;
  }

  // ── Agent desk ────────────────────────────────────────────────────────────
  get callsThisMonth() {
    let m = dayKey(this.fw.now).slice(0, 7);
    return this.fw.requests
      .filter((r) => r.requestedAt && dayKey(r.requestedAt).slice(0, 7) === m)
      .reduce((s, r) => s + (r.callsUsed ?? 0), 0);
  }
  rowsFor = (r: ResearchRequest) =>
    this.fw.samples.filter((p) => (p.request as any)?.id === r.id).length;
  get grokDesk() {
    return this.fw.requests
      .filter((r) =>
        ['Ready', 'Claimed', 'Needs clarification', 'Delivered'].includes(
          r.status ?? '',
        ),
      )
      .map((r) => {
        let s = r.status ?? '';
        let est = r.estimatedCalls ? ` · ≤${r.estimatedCalls} calls` : '';
        let line =
          s === 'Ready'
            ? `Ready${r.dueBy ? ` · ${r.dueBy ? new Date(r.dueBy as any).toLocaleDateString('en-US', { timeZone: TZ, weekday: 'short' }) : ''} ${timeOnly(r.dueBy)}` : ''}${est}`
            : s === 'Claimed'
              ? `Claimed · ${r.callsUsed ?? 0}${r.estimatedCalls ? `/${r.estimatedCalls}` : ''} calls`
              : s === 'Delivered'
                ? `Delivered · ${this.rowsFor(r)} rows`
                : 'Asks you a question';
        return {
          r,
          line: upper(line),
          tone: s === 'Delivered' || s === 'Needs clarification' ? 'need' : '',
        };
      });
  }
  get claudeDesk() {
    let rows: {
      card: CardDef | null;
      what: string;
      line: string;
      go?: string;
    }[] = [];
    for (let r of this.fw.requests.filter((x) => x.status === 'Delivered'))
      rows.push({ card: r, what: `Interpret “${r.title}”`, line: 'NEXT UP' });
    for (let r of this.fw.requests.filter((x) => x.status === 'Draft'))
      rows.push({ card: r, what: `Scope “${r.title}”`, line: 'DRAFT' });
    let drafting = this.fw.drafts.filter((d) =>
      ['Drafting', 'Changes requested'].includes(d.status ?? 'Drafting'),
    );
    let accts = new Set(
      drafting.map((d) => (d.account as any)?.id).filter(Boolean),
    );
    rows.push({
      card: null,
      what: 'Drafts in progress',
      line: upper(`${drafting.length} across ${plural(accts.size, 'account')}`),
      go: 'studio',
    });
    return rows;
  }

  // ── What the evidence changed ─────────────────────────────────────────────
  get changes() {
    let reads = new Map(this.fw.reads.map((r) => [r.id, r]));
    let rows = this.fw.ideas
      .filter((i) => reads.has((i.interpretation as any)?.id))
      .map((i) => {
        let r = reads.get((i.interpretation as any)?.id) as Interpretation;
        let st = i.status ?? 'Heard';
        return {
          idea: i,
          at: new Date((r.interpretedAt as any) ?? 0).getTime(),
          from: `${shortDate(r.interpretedAt)} read · ${String(r.confidence ?? '').toLowerCase()} confidence`,
          proposal: i.proposal || '',
          state: st === 'Heard' ? 'Needs you' : st,
          needs: st === 'Heard',
        };
      })
      .sort(
        (a, b) =>
          b.at - a.at ||
          String(a.idea.id).localeCompare(String(b.idea.id), undefined, {
            numeric: true,
          }),
      );
    return {
      total: rows.length,
      shown: this.allChanges ? rows : rows.slice(0, 8),
      more: Math.max(0, rows.length - 8),
    };
  }
  toggleChanges = () => {
    this.allChanges = !this.allChanges;
  };

  <template>
    {{#if this.read}}
      <section class='top'>
        <div class='lead'>
          <span class='eyebrow'>{{this.eyebrow}}
            <SignalChip @signal={{this.readSig}} /></span>
          <h1>{{this.headParts.head}}</h1>
          <p class='lede'>{{this.headParts.lede}} {{this.proposeLine}}</p>
          <div class='heroes'>
            {{#if this.topPost}}
              <div class='hero'>
                <button
                  type='button'
                  class='tile made'
                  aria-label='Open the post by @{{this.topPost.authorHandle}}'
                  {{on 'click' (fn this.open this.topPost)}}
                >
                  {{#let (this.fw.cmp this.topPost) as |C|}}<C
                      @format='fitted'
                      @displayContainer={{false}}
                    />{{/let}}
                </button>
                {{#if this.topPostIdea}}
                  <button
                    type='button'
                    class='more'
                    {{on 'click' (fn this.open this.topPostIdea)}}
                  >{{this.ideaLink this.topPostIdea}}</button>
                {{else}}
                  <button
                    type='button'
                    class='more'
                    {{on 'click' this.goEvidence}}
                  >Top lift in the read →</button>
                {{/if}}
              </div>
            {{/if}}
            {{#if this.topConv}}
              <div class='hero'>
                <button
                  type='button'
                  class='tile round'
                  aria-label='Open {{this.topConv.name}}'
                  {{on 'click' (fn this.open this.topConv)}}
                >
                  {{#let (this.fw.cmp this.topConv) as |C|}}<C
                      @format='fitted'
                      @displayContainer={{false}}
                    />{{/let}}
                </button>
                <button
                  type='button'
                  class='more'
                  {{on 'click' this.goPulse}}
                >{{this.topConvLine}}</button>
              </div>
            {{/if}}
            {{#if this.challenged}}
              <div class='hero'>
                <button
                  type='button'
                  class='tile'
                  aria-label='Open {{this.challenged.code}} {{this.challenged.name}}'
                  {{on 'click' (fn this.open this.challenged)}}
                >
                  {{#let (this.fw.cmp this.challenged) as |C|}}<C
                      @format='fitted'
                      @displayContainer={{false}}
                    />{{/let}}
                </button>
                {{#if this.challengedIdea}}
                  <button
                    type='button'
                    class='more'
                    {{on 'click' (fn this.open this.challengedIdea)}}
                  >{{this.ideaLink this.challengedIdea}}</button>
                {{else}}
                  <button
                    type='button'
                    class='more'
                    {{on 'click' this.goPlaybooks}}
                  >Challenged in the playbook →</button>
                {{/if}}
              </div>
            {{/if}}
          </div>
        </div>

        <figure class='wheel'>
          <svg
            viewBox='-80 -10 760 620'
            role='img'
            aria-label={{this.ringLabel}}
          >
            <circle
              cx='300'
              cy='300'
              r='148'
              fill='none'
              stroke-width='1'
              stroke-dasharray='2 6'
              class='inner'
            />
            {{#each this.ring as |s|}}<path
                d={{s.d}}
                fill='none'
                stroke-width='40'
                class='arc {{s.tone}}'
              />{{/each}}
            <path
              d='M 300 70 L 312 80 L 300 90'
              fill='none'
              stroke-width='2.5'
              stroke-linecap='round'
              stroke-linejoin='round'
              class='arrow'
            />
            <text
              x='300'
              y='278'
              text-anchor='middle'
              class='today'
            >Today</text>
            <text x='300' y='318' text-anchor='middle' class='sub'>one launch a
              day</text>
            <text
              x='300'
              y='350'
              text-anchor='middle'
              class='next'
            >{{this.nextUp}}</text>
            {{#each this.ring as |s|}}
              <text
                x={{s.x}}
                y={{s.y}}
                text-anchor={{s.anchor}}
                class='lab name {{if s.needs "needs"}}'
              >{{s.name}}</text>
              <text
                x={{s.x}}
                y={{plus22 s.y}}
                text-anchor={{s.anchor}}
                class='lab line {{if s.needs "needs"}}'
              >{{s.line}}</text>
            {{/each}}
          </svg>
          <ul class='stages'>
            {{#each this.ring as |s|}}<li class='{{s.tone}}'><span
                  class='sw'
                ></span><b>{{s.name}}</b><span>{{s.line}}</span></li>{{/each}}
          </ul>
          <figcaption>
            The wheel turns when every stage keeps up.
            {{#if this.stall}}This week it stalls at
              <b>{{this.stall.name}}</b>:
              {{this.stall.why}}{{else}}Nothing is stuck this week.{{/if}}
          </figcaption>
        </figure>
      </section>
    {{else}}
      <EmptyState
        @title='No read yet'
        @message='When Claude reads a Grok delivery, the headline lands here.'
      />
    {{/if}}

    <section class='launches'>
      <div class='sec-head'>
        <h2 class='display'>The next three weeks of launches</h2>
        <ul class='legend'>
          {{#each this.legend as |l|}}<li><span
                class='g {{l.g}}'
              ></span>{{l.label}}</li>{{/each}}
        </ul>
      </div>
      <div class='grid-wrap'>
        <div class='grid' style={{this.gridStyle}}>
          <div class='hd acct'>Account</div>
          {{#each this.days as |d|}}<div
              class='hd {{if d.isLaunch "launch"}}'
            >{{d.label}}</div>{{/each}}
          {{#each this.lanes as |l|}}
            <div class='acct-cell'>
              {{#if l.account}}
                <button
                  type='button'
                  class='acct-chip'
                  style={{chipStyle l.color}}
                  {{on 'click' (fn this.open l.account)}}
                ><span class='dot'></span>{{l.name}}</button>
              {{else}}
                <span class='lane-name'><span
                    class='sq {{l.kind}}'
                  ></span>{{l.name}}</span>
              {{/if}}
            </div>
            {{#each l.cells as |c|}}
              <div class='cell {{if c.isLaunch "launch"}}' style={{c.style}}>
                {{#each c.items as |it|}}
                  <button
                    type='button'
                    class='g {{it.glyph}}'
                    title={{it.title}}
                    aria-label={{it.title}}
                    {{on 'click' (fn this.open it.card)}}
                  ></button>
                {{/each}}
                {{#if c.spend}}<span class='spend'>{{c.spend}}</span>{{/if}}
              </div>
            {{/each}}
          {{/each}}
        </div>
      </div>
      <div class='targets'>
        {{#each this.targets as |t|}}
          <div class='target'>
            <div class='t-head'><span>{{t.k}}</span><span
                class='mono'
              >{{t.text}}</span></div>
            <div class='t-track'><div
                class='t-fill {{if t.paid "paid"}} {{t.cls}}'
                style={{t.style}}
              ></div></div>
            {{#if t.sig}}<SignalChip @signal={{t.sig}} @show='why' />{{/if}}
          </div>
        {{/each}}
      </div>
      <p class='fine'>{{this.stackNote}}
        {{this.skippedDays}}
        {{this.targetNote}}</p>
    </section>

    <section class='three'>
      <div class='panel'>
        <div class='p-head'><h2>Needs you</h2><span
            class='mono'
          >{{this.needsCount}}</span></div>
        {{#each this.approvalRows.shown key='id' as |a|}}
          <div class='approval' {{motion layout=true}}>
            <button
              type='button'
              class='ap-main'
              aria-label='Open the draft: {{a.title}}'
              {{on 'click' (fn this.open a.d)}}
            >
              <span class='av' style={{a.avStyle}}>{{a.ini}}</span>
              <span class='ap-body'>
                <span class='ap-who'><b>{{a.name}}</b><span>{{a.handle}}
                    ·
                    {{a.when}}</span></span>
                <span class='ap-text'>{{a.text}}</span>
                <span class='ap-meta'>{{a.meta}}</span>
              </span>
            </button>
            <div class='ap-acts'>
              <span class='chip'>Needs you</span>
              {{#if a.fill}}
                <Button @size='s' @appearance='outlined' @disabled={{true}}>Fill
                  the [[fill]] first</Button>
              {{else}}
                <Button
                  @size='s'
                  @appearance='accent'
                  @tone='attention'
                  @busy={{this.approving a.d}}
                  {{on 'click' (fn this.approve a.d)}}
                >Approve</Button>
              {{/if}}
            </div>
          </div>
        {{else}}
          <span class='fine'>No drafts are waiting for your approval.</span>
        {{/each}}
        {{#if this.approvalRows.more}}
          <div><Button
              @size='s'
              @appearance='plain'
              {{on 'click' this.toggleApprovals}}
            >{{if
                this.allApprovals
                'Show fewer'
                (showMoreN this.approvalRows.more)
              }}</Button></div>
        {{/if}}
        {{#each this.conflicts as |c|}}
          <div class='conflict'>
            <span class='c-head'>⚠ Decision · conflict between playbook and plan</span>
            <span>The playbook marks
              {{c.play.code}}
              “{{c.play.name}}” challenged:
              {{c.play.verdictNote}}
              {{c.line}}</span>
            <div class='c-acts'>
              <Button
                @size='s'
                @appearance='outlined'
                {{on 'click' (fn this.open c.play)}}
              >Open {{c.play.code}}</Button>
              {{#each c.drafts as |d|}}<Button
                  @size='s'
                  @appearance='plain'
                  {{on 'click' (fn this.open d)}}
                >{{d.title}}</Button>{{/each}}
            </div>
          </div>
        {{/each}}
      </div>

      <div class='panel'>
        <div class='p-head'><h2>Pulse right now</h2><button
            type='button'
            class='more'
            {{on 'click' this.goPulse}}
          >All {{this.liveConvs}} →</button></div>
        <div class='pulse'>
          {{#each this.pulse as |p|}}
            <div class='pulse-row'>
              <span class='h'>{{p.h}}</span>
              <button
                type='button'
                class='strip'
                aria-label='Open {{p.conv.name}}'
                {{on 'click' (fn this.open p.conv)}}
              >
                {{#let (this.fw.cmp p.conv) as |C|}}<C
                    @format='fitted'
                    @displayContainer={{false}}
                  />{{/let}}
              </button>
            </div>
          {{else}}
            <span class='fine'>No conversations ranked yet.</span>
          {{/each}}
        </div>
        {{#if this.weekNote}}<span class='fine'>{{this.weekNote}}</span>{{/if}}
      </div>

      <div class='panel'>
        <div class='p-head'><h2>Agent desk</h2><span
            class='mono'
          >{{this.callsThisMonth}} X CALLS THIS MONTH</span></div>
        <div class='desk'>
          <span class='d-head'>Grok · research · read-only</span>
          {{#each this.grokDesk as |g|}}
            <button
              type='button'
              class='d-row'
              {{on 'click' (fn this.open g.r)}}
            ><span>{{g.r.title}}</span><span
                class='mono {{g.tone}}'
              >{{g.line}}</span></button>
          {{else}}
            <span class='fine'>Nothing queued for Grok.</span>
          {{/each}}
        </div>
        <div class='desk'>
          <span class='d-head'>Claude · analyst &amp; writer</span>
          {{#each this.claudeDesk as |c|}}
            {{#if c.card}}
              <button
                type='button'
                class='d-row'
                {{on 'click' (fn this.open c.card)}}
              ><span>{{c.what}}</span><span
                  class='mono'
                >{{c.line}}</span></button>
            {{else}}
              <button
                type='button'
                class='d-row'
                {{on 'click' this.goStudio}}
              ><span>{{c.what}}</span><span
                  class='mono'
                >{{c.line}}</span></button>
            {{/if}}
          {{/each}}
        </div>
        <span class='fine'>Agents write requests, rows, readings and drafts.
          Approving and posting stay with people; no grant reaches them.</span>
      </div>
    </section>

    {{#if this.changes.total}}
      <section class='changed'>
        <h2 class='display'>What the evidence changed</h2>
        <div class='table'>
          <div class='tr th' aria-hidden='true'>
            <span>Idea</span><span>From</span><span>Change to the plan</span><span
            >State</span>
          </div>
          {{#each this.changes.shown as |c|}}
            <button
              type='button'
              class='tr'
              {{on 'click' (fn this.open c.idea)}}
            >
              <span class='idea'><SignalChip
                  @signal={{this.ideaSig c.idea}}
                  @size='dot'
                />
                {{c.idea.quote}}</span>
              <span class='mono from'>{{c.from}}</span>
              <span class='prop'>{{c.proposal}}</span>
              <span><span
                  class='state {{if c.needs "needs"}}'
                >{{c.state}}</span></span>
            </button>
          {{/each}}
        </div>
        {{#if this.changes.more}}
          <div><Button
              @size='s'
              @appearance='plain'
              {{on 'click' this.toggleChanges}}
            >{{if
                this.allChanges
                'Show fewer'
                (showAll this.changes.total)
              }}</Button></div>
        {{/if}}
      </section>
    {{/if}}

    <style scoped>
      .top {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(520px, 100%), 1fr));
        gap: 40px;
        align-items: center;
      }
      .lead {
        display: flex;
        flex-direction: column;
        gap: 22px;
        min-width: 0;
      }
      .eyebrow {
        font: 500 12px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        color: var(--fw-muted, #5f5d57);
      }
      h1 {
        margin: 0;
        font: 500 38px/1.12 var(--fw-display, sans-serif);
        letter-spacing: -0.025em;
        text-wrap: balance;
      }
      .lede {
        margin: 0;
        max-width: 600px;
        font-size: 17px;
        line-height: 1.55;
        color: var(--fw-ink-2, #3e3d39);
        text-wrap: pretty;
      }
      .heroes {
        display: flex;
        flex-wrap: wrap;
        gap: 14px;
      }
      .hero {
        display: flex;
        flex-direction: column;
        gap: 6px;
        width: 180px;
      }
      .tile,
      .strip,
      .more,
      .acct-chip,
      .g,
      .d-row,
      .tr {
        all: unset;
        box-sizing: border-box;
        cursor: pointer;
      }
      .tile {
        display: block;
        width: 180px;
        height: 180px;
        overflow: hidden;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 12px;
      }
      /* each card type keeps its shape: agent-made posts dashed, conversations round */
      .tile.made {
        border: 1.5px dashed var(--fw-line-strong, #c9c8c1);
        border-radius: 10px;
      }
      .tile.round {
        border-radius: 22px;
      }
      .tile:hover,
      .strip:hover {
        transform: translateY(-1px);
      }
      .more {
        font-size: 12px;
        color: var(--fw-ink, #131416);
      }
      .more:hover {
        color: var(--fw-ink-2, #3e3d39);
      }
      .tile:focus-visible,
      .strip:focus-visible,
      .more:focus-visible,
      .acct-chip:focus-visible,
      .g:focus-visible,
      .d-row:focus-visible,
      .tr:focus-visible {
        outline: 2px solid var(--fw-ink, #131416);
        outline-offset: 2px;
      }
      .wheel {
        margin: 0;
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 8px;
        min-width: 0;
      }
      .wheel svg {
        width: 100%;
        max-width: 620px;
        height: auto;
        overflow: visible;
      }
      .inner {
        stroke: var(--fw-line, #deddd7);
      }
      .arc.on {
        stroke: var(--fw-line-strong, #c9c8c1);
      }
      .arc.idle {
        stroke: var(--fw-track, #e6e5e0);
      }
      .arc.fresh {
        stroke: var(--fw-ink, #131416);
        stroke-opacity: 0.55;
      }
      .arc.hot {
        stroke: var(--fw-ink, #131416);
      }
      .arrow {
        stroke: var(--fw-ink, #131416);
      }
      .today {
        fill: var(--fw-ink, #131416);
        font: 500 64px var(--fw-display, sans-serif);
        letter-spacing: -3px;
      }
      .sub {
        fill: var(--fw-muted, #5f5d57);
        font: 18px var(--fw-sans, sans-serif);
      }
      .next {
        fill: var(--fw-ink, #131416);
        font: 15px var(--fw-mono, monospace);
      }
      .lab.name {
        fill: var(--fw-ink, #131416);
        font: 600 18px var(--fw-sans, sans-serif);
      }
      .lab.line {
        fill: var(--fw-muted, #5f5d57);
        font: 13px var(--fw-mono, monospace);
      }
      .lab.name.needs {
        fill: var(--fw-ink, #131416);
      }
      .lab.line.needs {
        fill: var(--fw-ink, #131416);
      }
      .stages {
        display: none;
        margin: 0;
        padding: 0;
        list-style: none;
        width: 100%;
        flex-direction: column;
        gap: 6px;
        font-size: 13px;
      }
      .stages li {
        display: grid;
        grid-template-columns: 12px 88px minmax(0, 1fr);
        gap: 8px;
        align-items: center;
      }
      .stages span:last-child {
        font: 12px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .stages .sw {
        width: 12px;
        height: 12px;
        border-radius: 3px;
        background: var(--fw-line-strong, #c9c8c1);
      }
      .stages .idle .sw {
        background: var(--fw-track, #e6e5e0);
      }
      .stages .fresh .sw {
        background: var(--fw-ink, #131416);
        opacity: 0.55;
      }
      .stages .hot .sw {
        background: var(--fw-ink, #131416);
      }
      figcaption {
        max-width: 440px;
        text-align: center;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      figcaption b {
        color: var(--fw-ink, #131416);
        font-weight: 600;
      }
      .launches {
        display: flex;
        flex-direction: column;
        gap: 18px;
      }
      .sec-head {
        display: flex;
        flex-wrap: wrap;
        align-items: baseline;
        justify-content: space-between;
        gap: 12px;
      }
      h2 {
        margin: 0;
        font-size: 17px;
        font-weight: 600;
      }
      h2.display {
        font: 500 22px var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
      }
      .legend {
        margin: 0;
        padding: 0;
        list-style: none;
        display: flex;
        flex-wrap: wrap;
        gap: 6px 18px;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
        --c: var(--fw-muted, #5f5d57);
      }
      .legend li {
        display: flex;
        align-items: center;
        gap: 6px;
      }
      .g {
        display: inline-block;
        flex: none;
        width: 14px;
        height: 14px;
        border-radius: 50%;
        box-sizing: border-box;
      }
      .g.idea {
        border: 2px solid var(--c);
      }
      .g.agent {
        border: 2px solid var(--c);
        background: linear-gradient(90deg, var(--c) 50%, transparent 50%);
      }
      .g.you {
        background: var(--c);
        box-shadow:
          0 0 0 2px var(--fw-sunk, #fafaf8),
          0 0 0 4px var(--fw-ink, #131416);
      }
      .g.done {
        background: var(--c);
      }
      .grid-wrap {
        overflow-x: auto;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 16px;
        background: var(--fw-sunk, #fafaf8);
      }
      .grid {
        display: grid;
        min-width: 980px;
        font-size: 13px;
      }
      .hd {
        padding: 12px 6px;
        border-bottom: 1px solid var(--fw-line, #deddd7);
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
        white-space: nowrap;
      }
      .hd.acct {
        padding-left: 16px;
        font-weight: 500;
        letter-spacing: 0.06em;
        text-transform: uppercase;
      }
      .hd.launch {
        padding: 12px 10px;
        background: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
        font-weight: 600;
      }
      .acct-cell {
        padding: 12px 16px;
        display: flex;
        align-items: center;
        border-bottom: 1px solid var(--fw-line-soft, #eae9e4);
      }
      .acct-chip {
        display: inline-flex;
        align-items: center;
        gap: 6px;
        padding: 2px 10px 2px 4px;
        border-radius: 999px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        background: var(--fw-panel, #fff);
        font-weight: 600;
        font-size: 13px;
      }
      .acct-chip .dot {
        width: 14px;
        height: 14px;
        border-radius: 50%;
        background: var(--c);
      }
      .lane-name {
        display: inline-flex;
        align-items: center;
        gap: 8px;
      }
      .sq {
        width: 10px;
        height: 10px;
        border-radius: 3px;
        box-sizing: border-box;
        background: var(--fw-muted, #5f5d57);
      }
      .sq.paid {
        border: 1px solid var(--fw-muted, #5f5d57);
        background: repeating-linear-gradient(
          45deg,
          var(--fw-muted, #5f5d57) 0 2px,
          transparent 2px 4px
        );
      }
      .cell {
        padding: 14px 6px;
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 5px;
        border-bottom: 1px solid var(--fw-line-soft, #eae9e4);
        min-width: 0;
      }
      .cell.launch {
        padding: 14px 10px;
        gap: 6px;
        background: var(--fw-panel-2, #efeeea);
      }
      .cell.launch .g.you {
        box-shadow:
          0 0 0 2px var(--fw-panel-2, #efeeea),
          0 0 0 4px var(--fw-ink, #131416);
      }
      .spend {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .targets {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(200px, 100%), 1fr));
        gap: 12px;
      }
      .target {
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 14px 16px;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 12px;
      }
      .t-head {
        display: flex;
        justify-content: space-between;
        gap: 8px;
        white-space: nowrap;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .t-track {
        height: 6px;
        border-radius: 3px;
        background: var(--fw-track, #e6e5e0);
        display: flex;
      }
      .t-fill {
        border-radius: 3px;
        background: var(--fw-ink, #131416);
      }
      /* pace against target is signal: the bar takes the level's color */
      .t-fill.sig-4 {
        background: var(--sig-4, #1b4a10);
      }
      .t-fill.sig-3 {
        background: var(--sig-3, #386f1b);
      }
      .t-fill.sig-2 {
        background: var(--sig-2, #5a9322);
      }
      .t-fill.sig-1 {
        background: var(--sig-1, #86b52a);
      }
      .t-fill.sig-0,
      .t-fill.sig-none {
        background: var(--fw-line-strong, #c9c8c1);
      }
      .t-fill.paid {
        background: repeating-linear-gradient(
          45deg,
          var(--fw-muted, #5f5d57) 0 2px,
          var(--fw-line-strong, #c9c8c1) 2px 4px
        );
      }
      .mono {
        font: 12px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .fine {
        margin: 0;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .three {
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
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 16px;
        min-width: 0;
      }
      .p-head {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        align-items: baseline;
        gap: 6px 12px;
      }
      .approval {
        display: flex;
        flex-direction: column;
        gap: 10px;
        padding: 14px 16px;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 14px;
        background: var(--fw-panel, #fff);
      }
      .ap-main {
        all: unset;
        box-sizing: border-box;
        cursor: pointer;
        display: grid;
        grid-template-columns: 34px minmax(0, 1fr);
        gap: 12px;
      }
      .ap-main:focus-visible {
        outline: 2px solid var(--fw-ink, #131416);
        outline-offset: 2px;
      }
      .av {
        width: 34px;
        height: 34px;
        border-radius: 50%;
        display: grid;
        place-items: center;
        color: var(--fw-panel, #fff);
        font: 600 12px var(--fw-sans, sans-serif);
      }
      .ap-body {
        display: flex;
        flex-direction: column;
        gap: 4px;
        min-width: 0;
      }
      .ap-who {
        display: flex;
        flex-wrap: wrap;
        align-items: baseline;
        gap: 2px 6px;
        font-size: 14px;
      }
      .ap-who span {
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .ap-text {
        font-size: 15px;
        line-height: 1.4;
        display: -webkit-box;
        -webkit-line-clamp: 3;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .ap-main:hover .ap-text {
        text-decoration: underline;
        text-decoration-color: var(--fw-line-strong, #c9c8c1);
      }
      .ap-meta {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .ap-acts {
        display: flex;
        align-items: center;
        justify-content: flex-end;
        gap: 8px;
        padding-left: 46px;
      }
      .chip {
        margin-right: auto;
        padding: 2px 8px;
        border-radius: 999px;
        background: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.04em;
        text-transform: uppercase;
      }
      .conflict {
        display: flex;
        flex-direction: column;
        gap: 10px;
        padding: 14px;
        border-radius: 12px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        background: var(--fw-sunk, #fafaf8);
        font-size: 14px;
      }
      .c-head {
        font: 500 12px var(--fw-mono, monospace);
        text-transform: uppercase;
        color: var(--fw-ink, #131416);
      }
      .c-acts {
        display: flex;
        flex-wrap: wrap;
        gap: 8px;
      }
      .pulse {
        display: flex;
        flex-direction: column;
        gap: 8px;
      }
      .pulse-row {
        display: flex;
        align-items: center;
        gap: 10px;
      }
      .pulse-row .h {
        flex: none;
        width: 64px;
        font: 10px var(--fw-mono, monospace);
        letter-spacing: 0.04em;
        color: var(--fw-muted, #5f5d57);
      }
      .strip {
        display: block;
        flex: 1;
        min-width: 0;
        height: 64px;
        overflow: hidden;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 999px;
      }
      .desk {
        display: flex;
        flex-direction: column;
        gap: 10px;
        padding: 14px;
        border-radius: 12px;
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
      }
      .d-head {
        font: 500 12px var(--fw-mono, monospace);
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .d-row {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        gap: 4px 12px;
        font-size: 14px;
      }
      .d-row > span:first-child {
        min-width: 0;
        flex: 1 1 160px;
      }
      .d-row:hover > span:first-child {
        text-decoration: underline;
      }
      .mono.need {
        color: var(--fw-ink, #131416);
      }
      .changed {
        display: flex;
        flex-direction: column;
        gap: 16px;
      }
      .table {
        display: flex;
        flex-direction: column;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 16px;
        overflow: hidden;
      }
      .tr {
        display: grid;
        grid-template-columns:
          minmax(0, 1.2fr) minmax(0, 0.9fr) minmax(0, 2fr)
          120px;
        gap: 18px;
        padding: 16px 18px;
        border-top: 1px solid var(--fw-line-soft, #eae9e4);
        font-size: 14px;
        align-items: start;
      }
      .tr.th {
        border-top: 0;
        cursor: default;
        padding: 14px 18px;
        font: 500 11px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
        border-bottom: 1px solid var(--fw-line, #deddd7);
      }
      .tr.th + .tr {
        border-top: 0;
      }
      button.tr:hover {
        background: var(--fw-sunk, #fafaf8);
      }
      .from {
        font-size: 12px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .prop {
        color: var(--fw-ink-2, #3e3d39);
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .state {
        display: inline-block;
        padding: 4px 10px;
        border-radius: 999px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        font: 500 11px var(--fw-mono, monospace);
        text-transform: uppercase;
        color: var(--fw-ink-2, #3e3d39);
        white-space: nowrap;
      }
      .state.needs {
        background: var(--fw-ink, #131416);
        border-color: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
        font-weight: 600;
      }
      @container (max-width: 700px) {
        .tr {
          grid-template-columns: minmax(0, 1fr) auto;
          gap: 6px 12px;
        }
        .tr.th {
          display: none;
        }
        .tr .idea {
          font-weight: 600;
        }
        .tr .from,
        .tr .prop {
          grid-column: 1 / -1;
        }
        .tr > span:last-child {
          grid-row: 1;
          grid-column: 2;
        }
      }
      @container (max-width: 620px) {
        h1 {
          font-size: 30px;
        }
        .lab {
          display: none;
        }
        .wheel svg {
          max-width: 300px;
        }
        .stages {
          display: flex;
        }
        .heroes {
          display: grid;
          grid-template-columns: repeat(auto-fill, minmax(150px, 1fr));
        }
        .hero,
        .tile {
          width: 100%;
        }
      }
    </style>
  </template>
}
