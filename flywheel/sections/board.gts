// Board: the zeitgeist gameboard. Pick a conversation from your hand; its series plays out on time
// rings around it. Other people's posts sit inside as the terrain; our moves orbit on the rings, and
// dragging one to another ring reschedules its draft (the PostDraft `schedule` operation).
import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { htmlSafe } from '@ember/template';
import { modifier } from 'ember-modifier';
import { operations } from '@cardstack/base/operations';
import { Button } from '@cardstack/pretui/components/button';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import type { Conversation, PostSample } from '../research';
import type { PostDraft } from '../plan';
import type { Series } from '../craft';
import type { SectionSignature } from './context';
import { HORIZONS, compact, liftText, shortDate, initials } from '../shared';
import { SignalChip } from '../kit/signal-chip';
import * as signal from '../kit/signal';
import type { Signal } from '../kit/signal';

// ── shared with Compose ───────────────────────────────────────────────────
const MOVE_KIND: Record<string, [string, string]> = {
  'Counter-thesis': ['TH', 'Thesis'],
  'I cancelled X': ['PR', 'Proof'],
  'Build challenge': ['CH', 'Challenge'],
  'Show the build': ['DM', 'Demo'],
  'Remix it': ['IN', 'Intro'],
};
const SHAPE_KIND: Record<string, [string, string]> = {
  Quote: ['QT', 'Quote'],
  Reply: ['RE', 'Reply'],
  Poll: ['PL', 'Poll'],
  Thread: ['TR', 'Thread'],
  Video: ['VD', 'Video'],
  Image: ['IM', 'Image'],
  Single: ['PO', 'Post'],
};
/** The two-letter glyph and kind label a move wears on the board. */
export function moveKind(d: PostDraft): { glyph: string; label: string } {
  let k = MOVE_KIND[d.move ?? ''] ??
    SHAPE_KIND[d.shape ?? ''] ?? ['··', d.shape ?? 'Post'];
  return { glyph: k[0], label: k[1] };
}
/** Accounts are told apart by initials, never by color (color means signal). */
export function accountInitials(
  a?: { displayName?: string | null; handle?: string | null } | null,
): string {
  return initials(a?.displayName ?? a?.handle ?? '');
}
/** A move's signal: its format's (lift over posts), else its play's (verdict and evidence). */
export function moveSignal(d: PostDraft): Signal {
  let f = d.format as any;
  let fs = f ? signal.format(f) : null;
  if (fs && fs.level != null) return fs;
  let p = d.play as any;
  if (p) {
    let ps = signal.play({
      verdict: p.verdict,
      evidenceCount:
        ((p.evidence ?? []) as any[]).filter(Boolean).length || p.evidenceCount,
    });
    if (ps.level != null || !fs) return ps;
  }
  return fs ?? { level: null, why: 'No format or play to rate it by' };
}
export const sigClass = (x: Signal | null | undefined) =>
  x?.level == null ? 's-none' : `s${x.level}`;
/** Replies per like, the measure for reply and poll patterns. */
export function replyRatio(p?: PostSample | null): number | null {
  if (!p || !p.likes || p.replies == null) return null;
  return Math.round((p.replies / p.likes) * 100) / 100;
}
/** The number that backs a move: its format's median lift, else its evidence post's. */
export function moveMetric(d: PostDraft): { label: string; value: string } {
  let f = d.format as any;
  if (f?.liftMedian)
    return { label: f.name ?? 'Format', value: liftText(f.liftMedian) };
  let ev = ((d.evidence ?? []) as PostSample[]).filter(Boolean)[0];
  if (ev && ['Reply', 'Poll'].includes(d.shape ?? '')) {
    let r = replyRatio(ev);
    if (r != null)
      return {
        label: f?.name ?? `@${ev.authorHandle}`,
        value: `${r.toFixed(2)} r/l`,
      };
  }
  if (ev?.lift)
    return {
      label: f?.name ?? `@${ev.authorHandle}`,
      value: liftText(ev.lift),
    };
  return { label: f?.name ?? '', value: '' };
}
/** The moves on a conversation: drafts in a series about it, or drafts linked to it directly. */
export function movesFor(
  drafts: PostDraft[],
  conv: Conversation | null | undefined,
): PostDraft[] {
  if (!conv) return [];
  return drafts
    .filter((d) => d.status !== 'Dropped')
    .filter(
      (d) =>
        (d.series as any)?.conversation?.id === conv.id ||
        (d.conversation as any)?.id === conv.id,
    )
    .sort(
      (a, b) =>
        String(a.draftedAt ?? '').localeCompare(String(b.draftedAt ?? '')) ||
        String(a.id).localeCompare(String(b.id)),
    );
}

// ── geometry (board units; the board scales to its box) ───────────────────
const W = 820;
const H = 760;
const CX = 410;
const CY = 380;
const R = [212, 260, 306, 350];
const RING = ['FIRST SLOT', '+3H', '+1 DAY', '+3 DAYS'];
const OFFSET_H = [0, 3, 24, 72];
const CAP = [2, 1, 1, 8];
const SAT_R = 132;
const MAX_SAT = 6;
// Half-width (board units) a move's label needs, and the ring caption's, for spacing.
const LABEL_HALF = 64;
const CAPTION_HALF = 124;
const HOUR = 3600e3;
const STAGGER = 20 * 60e3;

type Target = {
  kind: 'ok' | 'locked' | 'bench';
  ring?: number;
  a?: number;
  why: string;
};
type Slot = { ring: number; at: string };
type Step = { id: string; prevAt: string | null; prevAngle?: number };

// Spread one ring's moves: at least a label's width apart, never inside the caption zone at the top.
function spreadRing(items: { a: number }[], r: number) {
  if (!items.length) return;
  let rad = R[r];
  let sep = (2 * Math.asin(Math.min(1, LABEL_HALF / rad)) * 180) / Math.PI;
  let keep =
    (Math.asin(Math.min(1, (CAPTION_HALF + 22) / rad)) * 180) / Math.PI;
  let lo = -90 + keep;
  let hi = 270 - keep;
  let u = items.map((m) => {
    let a = norm(m.a);
    if (Math.abs(a + 90) < keep) a = a < -90 ? -90 - keep : lo;
    if (a < lo) a += 360;
    return { m, a: Math.min(hi, Math.max(lo, a)) };
  });
  u.sort((x, y) => x.a - y.a);
  if ((u.length - 1) * sep > hi - lo) {
    let step = (hi - lo) / Math.max(1, u.length - 1);
    u.forEach((x, i) => (x.a = lo + step * i));
  } else {
    for (let i = 1; i < u.length; i++)
      u[i].a = Math.max(u[i].a, u[i - 1].a + sep);
    if (u[u.length - 1].a > hi) {
      u[u.length - 1].a = hi;
      for (let i = u.length - 2; i >= 0; i--)
        u[i].a = Math.min(u[i].a, u[i + 1].a - sep);
    }
  }
  for (let x of u) x.m.a = norm(x.a);
}
const pt = (r: number, a: number) => ({
  x: CX + r * Math.cos((a * Math.PI) / 180),
  y: CY + r * Math.sin((a * Math.PI) / 180),
});
const norm = (a: number) => ((((a + 180) % 360) + 360) % 360) - 180;
const at = (x: number, y: number) =>
  htmlSafe(
    `left:${((x / W) * 100).toFixed(2)}%;top:${((y / H) * 100).toFixed(2)}%`,
  );
const etHour = (d: Date) =>
  Number(
    new Intl.DateTimeFormat('en-US', {
      timeZone: 'America/New_York',
      hour: 'numeric',
      hourCycle: 'h23',
    }).format(d),
  );
const whenText = (d: Date) =>
  d.toLocaleString('en-US', {
    timeZone: 'America/New_York',
    weekday: 'short',
    hour: 'numeric',
    minute: '2-digit',
  });

export class BoardSection extends Component<SectionSignature> {
  @tracked selConvId: string | null = null;
  @tracked sel: string | null = null;
  @tracked drag: {
    id: string;
    x: number;
    y: number;
    sx: number;
    sy: number;
    moved: boolean;
  } | null = null;
  @tracked kb: { id: string; ring: number; a: number } | null = null;
  @tracked angles: Record<string, number> = {};
  @tracked pending: Record<string, string | null> = {};
  @tracked history: Step[] = [];
  boardEl: HTMLElement | null = null;
  anchors = new Map<string, number>();

  get fw() {
    return this.args.fw;
  }
  get now() {
    return this.fw.now;
  }

  // ── your hand ───────────────────────────────────────────────────────────
  get hand(): Conversation[] {
    let live = this.fw.convs.filter((c) => c.stage !== 'Gone');
    let picked: Conversation[] = [];
    for (let h of HORIZONS) {
      let top = live
        .filter((c) => c.horizon === h)
        .sort((a, b) => (a.rank ?? 9) - (b.rank ?? 9))[0];
      if (top && top.stage !== 'Fading') picked.push(top);
    }
    for (let s of this.fw.series) {
      let c = s.conversation as any as Conversation | undefined;
      if (c && !picked.find((p) => p.id === c!.id)) picked.unshift(c);
    }
    return picked.slice(0, 4);
  }
  get handTiles() {
    return this.hand.map((c) => {
      let posts = ((c.evidence ?? []) as PostSample[]).filter(
        (p) => p?.postedAt,
      );
      let start = this.now.getTime() - 30 * 24 * HOUR;
      let due = c.batchDeadline
        ? new Date(c.batchDeadline as any).getTime()
        : this.now.getTime() + 14 * 24 * HOUR;
      let end = Math.max(due, this.now.getTime() + HOUR);
      let xOf = (t: number) => 8 + ((t - start) / (end - start)) * 124;
      let yOf = (v: number) =>
        62 -
        ((Math.log10(Math.max(v, 5e3)) - Math.log10(5e3)) /
          (Math.log10(3e6) - Math.log10(5e3))) *
          50;
      let hours = c.batchDeadline
        ? (new Date(c.batchDeadline as any).getTime() - this.now.getTime()) /
          HOUR
        : null;
      return {
        c,
        on: c.id === this.conv?.id,
        stage: c.stage ?? 'Watch',
        n: posts.length,
        dots: posts.map((p) => ({
          cx: xOf(new Date(p.postedAt as any).getTime()).toFixed(1),
          cy: yOf(p.impressions ?? 5e3).toFixed(1),
          r: p.lift && p.lift > 20 ? 3.4 : 2.4,
        })),
        nowX: xOf(this.now.getTime()).toFixed(1),
        clock:
          hours == null
            ? 'no batch'
            : hours < 0
              ? 'batch passed'
              : hours < 1.5
                ? 'due within the hour'
                : hours < 48
                  ? `due in ${Math.round(hours)} hours`
                  : `due in ${Math.round(hours / 24)} days`,
        urgent: hours != null && hours < 5 * 24,
        sig: signal.conversation({
          stage: c.stage,
          rank: c.rank,
          evidenceCount: ((c.evidence ?? []) as any[]).filter(Boolean).length,
        }),
        label: `${c.name}, ${c.stage ?? 'Watch'}, ${posts.length} posts`,
      };
    });
  }
  get bench() {
    let inHand = new Set(this.hand.map((c) => c.id));
    return this.fw.convs
      .filter(
        (c) =>
          !inHand.has(c.id) &&
          ['Emerging', 'Fading', 'Watch'].includes(c.stage ?? ''),
      )
      .slice(0, 4)
      .map((c) => ({
        c,
        text: `${c.name} · ${String(c.stage).toLowerCase()}${c.batchDeadline ? '' : ', no batch'}`,
      }));
  }
  pickConv = (c: Conversation) => {
    this.selConvId = c.id;
    this.sel = null;
    this.drag = null;
    this.kb = null;
  };

  // ── the selected conversation and its series ──────────────────────────
  get conv(): Conversation | null {
    return (
      this.fw.convs.find((c) => c.id === this.selConvId) ?? this.hand[0] ?? null
    );
  }
  get series(): Series | null {
    return (
      this.fw.series.find(
        (s) => (s.conversation as any)?.id === this.conv?.id,
      ) ?? null
    );
  }
  get headline() {
    let c = this.conv;
    if (!c) return '';
    return [
      c.horizon ? `${c.horizon} #${c.rank ?? '?'}` : null,
      c.kind,
      c.volume,
    ]
      .filter(Boolean)
      .join(' · ')
      .toUpperCase();
  }
  get convSignal(): Signal | null {
    let c = this.conv;
    return c
      ? signal.conversation({
          stage: c.stage,
          rank: c.rank,
          evidenceCount: ((c.evidence ?? []) as any[]).filter(Boolean).length,
        })
      : null;
  }
  get coreClass() {
    return sigClass(this.convSignal);
  }
  get plan() {
    return this.series?.thesis ?? this.conv?.ourAngle ?? '';
  }
  get deadline(): number | null {
    return this.conv?.batchDeadline
      ? new Date(this.conv.batchDeadline as any).getTime()
      : null;
  }
  get drafts(): PostDraft[] {
    return movesFor(this.fw.drafts, this.conv);
  }
  timeOf = (d: PostDraft): string | null => {
    let v = d.id in this.pending ? this.pending[d.id] : (d.scheduledFor as any);
    if (!v) return null;
    let t = v instanceof Date ? v : new Date(v);
    return Number.isNaN(t.getTime()) ? null : t.toISOString();
  };

  // The rings hang off the series' first slot: the earliest placed move still ahead, on the hour,
  // or the next 10:00 ET. Fixed per conversation for this visit so the rings don't jump mid-drag.
  anchor = (): number => {
    let key = this.conv?.id ?? '';
    let cached = this.anchors.get(key);
    if (cached) return cached;
    let now = this.now.getTime();
    let ahead = this.drafts
      .map((d) => this.timeOf(d))
      .filter(Boolean)
      .map((v) => new Date(v as string).getTime())
      .filter((t) => t > now);
    let a: number;
    if (ahead.length) {
      a = Math.floor(Math.min(...ahead) / HOUR) * HOUR;
    } else {
      a = Math.ceil(now / HOUR) * HOUR;
      for (let i = 0; i < 48 && etHour(new Date(a)) !== 10; i++) a += HOUR;
    }
    if (!this.fw.loading && this.drafts.length) this.anchors.set(key, a);
    return a;
  };
  ringTime = (r: number) => this.anchor() + OFFSET_H[r] * HOUR;
  ringOf = (iso: string) => {
    let h = (new Date(iso).getTime() - this.anchor()) / HOUR;
    return h < 1.5 ? 0 : h < 12 ? 1 : h < 48 ? 2 : 3;
  };
  lockedWhy = (r: number): string | null => {
    let t = this.ringTime(r);
    if (this.deadline && t > this.deadline)
      return `${RING[r]} is locked: this conversation’s batch is due ${shortDate(new Date(this.deadline))}, before then.`;
    if (t < this.now.getTime()) return `${RING[r]} is in the past.`;
    return null;
  };
  ringWhen = (r: number) => whenText(new Date(this.ringTime(r)));
  // The first free 20-minute slot on a ring, ignoring one move (the one being moved).
  slotOn = (
    r: number,
    exceptId: string | null,
    taken: string[] = [],
  ): string => {
    let used = new Set([
      ...this.drafts
        .filter((d) => d.id !== exceptId)
        .map((d) => this.timeOf(d))
        .filter(Boolean),
      ...taken,
    ]);
    let t = this.ringTime(r);
    while (used.has(new Date(t).toISOString())) t += STAGGER;
    return new Date(t).toISOString();
  };
  // Where Place puts a move: the earliest open ring with room, then the outer ring.
  nextFree = (
    exceptId: string | null,
    taken: { ring: number; at: string }[] = [],
  ): Slot | null => {
    let counts = [0, 1, 2, 3].map(
      (r) =>
        this.drafts.filter(
          (d) =>
            d.id !== exceptId &&
            this.timeOf(d) &&
            this.ringOf(this.timeOf(d) as string) === r,
        ).length + taken.filter((x) => x.ring === r).length,
    );
    let open = [0, 1, 2, 3].filter((r) => !this.lockedWhy(r));
    let r = open.find((x) => counts[x] < CAP[x]) ?? open[open.length - 1];
    if (r == null) return null;
    return {
      ring: r,
      at: this.slotOn(
        r,
        exceptId,
        taken.map((x) => x.at),
      ),
    };
  };

  // ── layout: satellites and moves ────────────────────────────────────────
  get satellites() {
    let cited: PostSample[] = [];
    for (let d of this.drafts)
      for (let p of ((d.evidence ?? []) as PostSample[]).filter(Boolean))
        if (!cited.find((x) => x.id === p.id)) cited.push(p);
    let convEv = ((this.conv?.evidence ?? []) as PostSample[])
      .filter(Boolean)
      .sort((a, b) => (b.impressions ?? 0) - (a.impressions ?? 0));
    let list = [...cited];
    for (let p of convEv) if (!list.find((x) => x.id === p.id)) list.push(p);
    list = list.slice(0, MAX_SAT);
    let n = Math.max(list.length, 1);
    return list.map((p, i) => {
      // A hexagon turned 30° off vertical: boxes never stack on top of each other, and the top stays
      // clear for the ring captions.
      let a = -60 + (360 / Math.max(n, 6)) * i;
      let q = pt(SAT_R, a);
      let views = compact(p.impressions);
      return {
        p,
        a,
        x: q.x,
        y: q.y,
        sig: signal.researchPost(p),
        style: at(q.x, q.y),
        handle: `@${p.authorHandle}`,
        views,
        title: `@${p.authorHandle} · ${views} views${p.replies ? ` · ${p.replies} replies` : ''}: ${String(p.text ?? '').slice(0, 120)}`,
      };
    });
  }
  get layout() {
    let sats = this.satellites;
    let satA = new Map(sats.map((s) => [s.p.id, s.a]));
    let gaps = sats.length
      ? sats.map((s) => s.a + 180 / sats.length)
      : [-60, 30, 120, 210];
    let free = 0;
    let virtual: { ring: number; at: string }[] = [];
    let items = this.drafts.map((d) => {
      let t = this.timeOf(d);
      let placed = !!t;
      let ring: number;
      let when: string;
      if (t) {
        ring = this.ringOf(t);
        when = whenText(new Date(t));
      } else {
        let s = this.nextFree(d.id, virtual);
        ring = s?.ring ?? 3;
        if (s) virtual.push(s);
        when = s ? `${whenText(new Date(s.at))}?` : 'no open ring';
      }
      let ev = ((d.evidence ?? []) as PostSample[]).filter(Boolean);
      let a =
        this.angles[d.id] ??
        ev.map((p) => satA.get(p.id)).find((x) => x != null) ??
        gaps[(free++ * 3) % gaps.length];
      return { d, t, placed, ring, a: norm(a), when };
    });
    // Neighbours on a ring make room for each other, and nobody sits under the ring captions.
    for (let r = 0; r < 4; r++)
      spreadRing(
        items.filter((m) => m.ring === r),
        r,
      );
    return items;
  }

  // ── drag / keyboard targeting ───────────────────────────────────────────
  targetAt = (x: number, y: number): Target => {
    let r = Math.hypot(x - CX, y - CY);
    let a = Math.round((Math.atan2(y - CY, x - CX) * 180) / Math.PI / 10) * 10;
    if (r < 170)
      return {
        kind: 'locked',
        why: 'The middle is the conversation itself. Moves go on the rings.',
      };
    if (r > 378)
      return {
        kind: 'bench',
        why: 'Release to bench it: unscheduled, kept as a draft.',
      };
    let ring = 0;
    R.forEach((rr, i) => {
      if (Math.abs(r - rr) < Math.abs(r - R[ring])) ring = i;
    });
    let lock = this.lockedWhy(ring);
    if (lock) return { kind: 'locked', ring, a, why: lock };
    return {
      kind: 'ok',
      ring,
      a,
      why: `Release to move it to ${RING[ring]} · ${this.ringWhen(ring)}`,
    };
  };
  get ghost(): Target | null {
    if (this.drag?.moved) return this.targetAt(this.drag.x, this.drag.y);
    if (this.kb) {
      let lock = this.lockedWhy(this.kb.ring);
      return lock
        ? { kind: 'locked', ring: this.kb.ring, a: this.kb.a, why: lock }
        : {
            kind: 'ok',
            ring: this.kb.ring,
            a: this.kb.a,
            why: `Enter to move it to ${RING[this.kb.ring]} · ${this.ringWhen(this.kb.ring)}. Esc to cancel.`,
          };
    }
    return null;
  }
  get activeId() {
    return this.drag?.moved ? this.drag.id : (this.kb?.id ?? null);
  }

  // ── what the template draws ─────────────────────────────────────────────
  get nodes() {
    let g = this.ghost;
    let active = this.activeId;
    return this.layout.map((m) => {
      let a = m.a;
      if (
        g?.kind === 'ok' &&
        m.d.id !== active &&
        m.ring === g.ring &&
        g.a != null
      ) {
        let d = norm(a - g.a);
        if (Math.abs(d) < 24) a = g.a + (d >= 0 ? 26 : -26);
      }
      let p =
        this.drag?.moved && this.drag.id === m.d.id
          ? { x: this.drag.x, y: this.drag.y }
          : pt(R[m.ring], a);
      let k = moveKind(m.d);
      let handle = (m.d.account as any)?.handle ?? '';
      let sig = moveSignal(m.d);
      let below = p.y > CY - 40;
      let status = m.d.status ?? 'Drafting';
      return {
        ...m,
        x: p.x,
        y: p.y,
        glyph: k.glyph,
        kind: k.label,
        short: m.d.move ?? m.d.title ?? 'Move',
        handle,
        lifted: m.d.id === active,
        selected: m.d.id === this.sel,
        review: ['Needs review', 'Changes requested', 'Approved'].includes(
          status,
        ),
        status,
        sigCls: sigClass(sig),
        who: accountInitials(m.d.account as any),
        style: htmlSafe(
          `left:${((p.x / W) * 100).toFixed(2)}%;top:${((p.y / H) * 100).toFixed(2)}%`,
        ),
        below,
        labelStyle: htmlSafe(
          `left:${((p.x / W) * 100).toFixed(2)}%;top:${((p.y / H) * 100).toFixed(2)}%`,
        ),
        aria: `${m.d.move ?? m.d.title}, @${handle}, signal ${signal.levelName(sig.level)}, ${m.placed ? `placed ${m.when}` : 'suggested, not placed'}, ${RING[m.ring]}. Drag to another ring, or press Space to pick up.`,
      };
    });
  }
  get edges() {
    let pos = new Map<string, { x: number; y: number }>();
    for (let s of this.satellites) pos.set(s.p.id, s);
    let solid = '';
    let dashed = '';
    for (let n of this.nodes) {
      for (let p of ((n.d.evidence ?? []) as PostSample[]).filter(Boolean)) {
        let q = pos.get(p.id);
        if (!q) continue;
        let seg = `M ${n.x.toFixed(1)} ${n.y.toFixed(1)} L ${q.x.toFixed(1)} ${q.y.toFixed(1)} `;
        if (n.placed) solid += seg;
        else dashed += seg;
      }
    }
    return { solid: solid || 'M 0 0', dashed: dashed || 'M 0 0' };
  }
  get rings() {
    let g = this.ghost;
    let active = !!this.activeId;
    return R.map((r, i) => {
      let lock = !!this.lockedWhy(i);
      let hot = g?.kind === 'ok' && g.ring === i;
      return {
        r,
        cls: `ring${lock ? ' locked' : ''}${active ? ' live' : ''}${hot ? ' hot' : ''}`,
        dash: i === 0 ? '4 4' : '2 7',
        label: `${RING[i]} · ${this.ringWhen(i).toUpperCase()}${lock ? ' · LOCKED' : ''}`,
        ly: CY - r - 6,
        lock,
      };
    });
  }
  get ghostMark() {
    let g = this.ghost;
    if (!g || g.kind === 'bench' || g.ring == null || g.a == null) return null;
    let p = pt(R[g.ring], g.a);
    return {
      ok: g.kind === 'ok',
      style: at(p.x, p.y),
      chipStyle: htmlSafe(
        `left:${(((p.x + 28) / W) * 100).toFixed(2)}%;top:${(((p.y - 12) / H) * 100).toFixed(2)}%`,
      ),
      chip:
        g.kind === 'ok'
          ? `${RING[g.ring]} · ${this.ringWhen(g.ring)}`
          : 'LOCKED',
    };
  }
  get benchHot() {
    return this.ghost?.kind === 'bench';
  }
  get hint() {
    return (
      this.ghost?.why ??
      'Drag any move to another ring to reschedule it. Neighbours make room; locked rings refuse. Keyboard: Tab to a move, Space to pick up, arrows to move, Enter to drop.'
    );
  }
  get hintTone() {
    let g = this.ghost;
    return !g ? '' : g.kind === 'locked' ? 'warn' : 'go';
  }
  get coreStyle() {
    return at(CX, CY);
  }
  get stageShort() {
    return String(this.conv?.stage ?? 'Watch').toUpperCase();
  }
  get coreName() {
    return String(this.conv?.name ?? '').replace(/^["“]|["”]$/g, '');
  }
  key4: Signal = { level: 4, why: 'Strong' };
  key3: Signal = { level: 3, why: 'Good' };
  key2: Signal = { level: 2, why: 'Some' };
  key1: Signal = { level: 1, why: 'Weak' };
  get counts() {
    let n = this.drafts.length;
    let placed = this.layout.filter((m) => m.placed).length;
    let review = this.drafts.filter((d) =>
      ['Needs review', 'Changes requested'].includes(d.status ?? ''),
    ).length;
    return `${placed} of ${n} moves placed · ${review} in review`;
  }

  // ── the turn track ──────────────────────────────────────────────────────
  get track() {
    let now = this.now.getTime();
    let placed = this.layout.filter((m) => m.placed);
    let last = Math.max(
      now + 24 * HOUR,
      ...placed.map((m) => new Date(m.t as string).getTime() + 12 * HOUR),
    );
    let end = Math.max(this.deadline ?? now + 14 * 24 * HOUR, last);
    let pct = (t: number) =>
      Math.max(0, Math.min(100, ((t - now) / (end - now)) * 100));
    let c = this.conv;
    let review = c?.reviewBy ? new Date(c.reviewBy as any).getTime() : null;
    let fadeFrom =
      review &&
      review > now &&
      review < end &&
      ['Peak', 'Fading'].includes(c?.stage ?? '')
        ? pct(review)
        : null;
    return {
      left: `TURN TRACK · NOW, ${whenText(this.now).toUpperCase()}`,
      right: this.deadline
        ? `BATCH DUE ${shortDate(new Date(this.deadline)).toUpperCase()}`
        : 'NO BATCH DEADLINE',
      fade: fadeFrom != null ? htmlSafe(`left:${fadeFrom.toFixed(1)}%`) : null,
      dots: placed.map((m) => {
        let handle = (m.d.account as any)?.handle ?? '';
        return {
          title: `${whenText(new Date(m.t as string))} · @${handle} · ${m.d.move ?? m.d.title}`,
          style: htmlSafe(
            `left:${pct(new Date(m.t as string).getTime()).toFixed(1)}%`,
          ),
          sigCls: sigClass(moveSignal(m.d)),
          review: ['Needs review', 'Changes requested', 'Approved'].includes(
            m.d.status ?? '',
          ),
        };
      }),
      note: placed.length
        ? 'Placed moves, by when they go out. They slide when you move a node.'
        : 'Place a move to put it on the track.',
      fadeNote: c?.reviewBy
        ? `${c.stage ?? 'Watch'}: Claude re-ranks it by ${shortDate(c.reviewBy as any)}${fadeFrom != null ? '; hatched after that' : ''}`
        : `${c?.stage ?? 'Watch'}`,
    };
  }

  // ── Claude suggests ─────────────────────────────────────────────────────
  get cards() {
    return this.layout.map((m) => {
      let handle = (m.d.account as any)?.handle ?? '';
      let k = moveKind(m.d);
      let metric = moveMetric(m.d);
      let status = m.d.status ?? 'Drafting';
      return {
        d: m.d,
        placed: m.placed,
        selected: m.d.id === this.sel,
        meta: `@${handle} · ${k.label} · ${m.placed ? m.when : 'not placed'}`,
        title: m.d.title ?? m.d.move ?? '',
        metricLabel: metric.label,
        metric: metric.value,
        inReview: ['Needs review', 'Changes requested', 'Approved'].includes(
          status,
        ),
        stateLabel:
          status === 'Approved'
            ? 'Approved ✓'
            : status === 'Changes requested'
              ? 'Changes asked'
              : 'In review',
        who: accountInitials(m.d.account as any),
        sig: moveSignal(m.d),
        placeLabel: `Place ${m.d.move ?? 'this move'} at ${m.when.replace('?', '')}`,
      };
    });
  }
  get unplaced() {
    return this.layout.filter((m) => !m.placed);
  }
  get toSend() {
    return this.layout.filter(
      (m) => m.placed && (m.d.status ?? 'Drafting') === 'Drafting',
    );
  }
  get sendLabel() {
    return `Send ${this.toSend.length} placed to review`;
  }

  // ── writes ──────────────────────────────────────────────────────────────
  schedule = async (
    d: PostDraft,
    iso: string | null,
    notice: string,
    record = true,
    angle?: number,
  ) => {
    let prev = this.timeOf(d);
    let prevAngle = this.angles[d.id];
    if (record)
      this.history = [
        ...this.history,
        { id: d.id, prevAt: prev, prevAngle },
      ].slice(-20);
    if (angle != null) this.angles = { ...this.angles, [d.id]: angle };
    this.pending = { ...this.pending, [d.id]: iso };
    let ok = false;
    await this.fw.run(
      `board-${d.id}`,
      async () => {
        await (operations(d) as any).schedule({ at: iso });
        ok = true;
      },
      notice,
    );
    if (!ok) {
      let p = { ...this.pending };
      delete p[d.id];
      this.pending = p;
      if (record) this.history = this.history.slice(0, -1);
    }
  };
  commit = (id: string, t: Target | null) => {
    this.drag = null;
    this.kb = null;
    this.sel = id;
    let d = this.drafts.find((x) => x.id === id);
    if (!d || !t || t.kind === 'locked') return;
    if (t.kind === 'bench') {
      if (!this.timeOf(d)) return;
      this.schedule(
        d,
        null,
        `${d.move ?? 'Move'} benched: unscheduled, still a draft.`,
      );
      return;
    }
    let cur = this.timeOf(d);
    if (cur && this.ringOf(cur) === t.ring) {
      this.angles = { ...this.angles, [id]: t.a as number };
      return;
    }
    let iso = this.slotOn(t.ring as number, id);
    this.schedule(
      d,
      iso,
      `${d.move ?? 'Move'} moved to ${whenText(new Date(iso))} ET.`,
      true,
      t.a,
    );
  };
  place = (d: PostDraft) => {
    let s = this.nextFree(d.id);
    if (!s)
      return this.fw.notify(
        'Every ring is past this conversation’s batch deadline.',
      );
    this.sel = d.id;
    return this.schedule(
      d,
      s.at,
      `${d.move ?? 'Move'} placed: ${whenText(new Date(s.at))} ET.`,
    );
  };
  placeAll = async () => {
    let taken: Slot[] = [];
    for (let m of this.unplaced) {
      let s = this.nextFree(m.d.id, taken);
      if (!s) break;
      taken.push(s);
      await this.schedule(m.d, s.at, `${taken.length} moves placed.`);
    }
  };
  sendPlaced = () =>
    this.fw.run(
      'board-send',
      async () => {
        for (let m of this.toSend)
          await (operations(m.d) as any).revise({
            text: m.d.text ?? '',
            note: 'Placed on the board; ready for review.',
          });
      },
      'Sent to the approval desk. Nothing posts until you approve it in Studio.',
    );
  undo = () => {
    let last = this.history[this.history.length - 1];
    if (!last) return;
    this.history = this.history.slice(0, -1);
    let d = this.drafts.find((x) => x.id === last.id);
    if (!d) return;
    let a = { ...this.angles };
    if (last.prevAngle == null) delete a[last.id];
    else a[last.id] = last.prevAngle;
    this.angles = a;
    this.schedule(
      d,
      last.prevAt,
      `Undone: ${d.move ?? 'move'} is back.`,
      false,
    );
  };
  get cantUndo() {
    return this.history.length === 0;
  }
  busyKey = (d: PostDraft) => `board-${d.id}`;
  select = (d: PostDraft) => {
    this.sel = d.id;
  };

  // ── pointer and keyboard ────────────────────────────────────────────────
  // Pointer-down starts a drag; bound through a modifier so the node keeps its click and key paths.
  grab = modifier((el: HTMLElement, [d]: [PostDraft]) => {
    let h = (e: Event) => this.down(d, e);
    el.addEventListener('pointerdown', h);
    return () => el.removeEventListener('pointerdown', h);
  });
  registerBoard = modifier((el: HTMLElement) => {
    this.boardEl = el;
    return () => {
      if (this.boardEl === el) this.boardEl = null;
    };
  });
  boardPoint = (e: PointerEvent) => {
    let r = this.boardEl!.getBoundingClientRect();
    return {
      x: ((e.clientX - r.left) / r.width) * W,
      y: ((e.clientY - r.top) / r.height) * H,
    };
  };
  down = (d: PostDraft, ev: Event) => {
    let e = ev as PointerEvent;
    if ((e.button ?? 0) !== 0 || !this.boardEl) return;
    try {
      this.boardEl.setPointerCapture(e.pointerId);
    } catch {
      // capture is best-effort
    }
    let b = this.boardPoint(e);
    this.drag = { id: d.id, x: b.x, y: b.y, sx: b.x, sy: b.y, moved: false };
    this.kb = null;
    this.sel = d.id;
  };
  move = (ev: Event) => {
    let e = ev as PointerEvent;
    if (!this.drag || !this.boardEl) return;
    let b = this.boardPoint(e);
    let moved =
      this.drag.moved || Math.hypot(b.x - this.drag.sx, b.y - this.drag.sy) > 4;
    this.drag = { ...this.drag, x: b.x, y: b.y, moved };
  };
  up = () => {
    let d = this.drag;
    if (!d) return;
    if (!d.moved) {
      this.drag = null;
      return;
    }
    this.commit(d.id, this.targetAt(d.x, d.y));
  };
  key = (d: PostDraft, ev: Event) => {
    let e = ev as KeyboardEvent;
    let cur = this.kb?.id === d.id ? this.kb : null;
    if (e.key === ' ' || e.key === 'Enter') {
      e.preventDefault();
      if (!cur) {
        let m = this.layout.find((x) => x.d.id === d.id);
        this.kb = {
          id: d.id,
          ring: m?.ring ?? 0,
          a: Math.round((m?.a ?? 0) / 10) * 10,
        };
        this.sel = d.id;
        return;
      }
      this.commit(d.id, this.ghost);
      return;
    }
    if (!cur) return;
    if (e.key === 'Escape') {
      e.preventDefault();
      this.kb = null;
      return;
    }
    let step: Record<string, [number, number]> = {
      ArrowUp: [1, 0],
      ArrowDown: [-1, 0],
      ArrowLeft: [0, -10],
      ArrowRight: [0, 10],
    };
    let k = step[e.key];
    if (!k) return;
    e.preventDefault();
    this.kb = {
      id: d.id,
      ring: Math.max(0, Math.min(3, cur.ring + k[0])),
      a: norm(cur.a + k[1]),
    };
  };

  <template>
    <div class='board-page'>
      <aside class='hand' aria-label='Your hand'>
        <div class='hand-head'><h2>Your hand</h2><Button
            @size='xs'
            @appearance='link'
            {{on 'click' (fn this.fw.go 'pulse')}}
          >Pulse →</Button></div>
        {{#each this.handTiles key='c.id' as |t|}}
          <button
            type='button'
            class='tile {{if t.on "on"}}'
            aria-pressed={{if t.on 'true' 'false'}}
            aria-label={{t.label}}
            {{on 'click' (fn this.pickConv t.c)}}
          >
            <span class='tile-top'><span>{{t.stage}}</span><span>{{t.n}}
                posts</span></span>
            <b class='tile-name'>{{t.c.name}}</b>
            <span class='tsig'><SignalChip @signal={{t.sig}} /></span>
            <svg class='spark' viewBox='0 0 140 70' aria-hidden='true'>
              <line
                x1={{t.nowX}}
                x2={{t.nowX}}
                y1='6'
                y2='66'
                class='nowline'
              />
              {{#each t.dots as |d|}}<circle
                  cx={{d.cx}}
                  cy={{d.cy}}
                  r={{d.r}}
                />{{/each}}
            </svg>
            <span class='clock {{if t.urgent "urgent"}}'>{{t.clock}}</span>
          </button>
        {{else}}
          <EmptyState
            @title='No live conversations'
            @message='Request a sweep on Pulse.'
            @size='s'
          />
        {{/each}}
        {{#if this.bench.length}}
          <div class='benchlist'>
            <span class='eyebrow'>On the bench</span>
            {{#each this.bench as |b|}}<button
                type='button'
                class='bench-item'
                {{on 'click' (fn this.pickConv b.c)}}
              >{{b.text}}</button>{{/each}}
          </div>
        {{/if}}
      </aside>

      <section class='main' aria-label='Board'>
        {{#if this.conv}}
          <div class='title'>
            <div>
              <span class='eyebrow'>{{this.headline}}</span>
              <span class='convsig'><SignalChip
                  @signal={{this.convSignal}}
                  @show='why'
                /></span>
              <h1>{{this.conv.name}}</h1>
            </div>
            <span class='counts'>{{this.counts}}</span>
          </div>
          <div class='hintbar'>
            <span
              class='hint {{this.hintTone}}'
              aria-live='polite'
            >{{this.hint}}</span>
            <span class='hist'>{{this.history.length}} MOVES IN HISTORY</span>
            <Button
              @size='s'
              @appearance='outlined'
              @disabled={{this.cantUndo}}
              {{on 'click' this.undo}}
            >Undo</Button>
          </div>
          <div class='board-wrap'>
            <div
              class='board {{if this.activeId "is-dragging"}}'
              {{this.registerBoard}}
              {{on 'pointermove' this.move}}
              {{on 'pointerup' this.up}}
              {{on 'pointercancel' this.up}}
            >
              <svg class='lines' viewBox='0 0 820 760' aria-hidden='true'>
                {{#each this.rings as |r|}}
                  <circle
                    cx='410'
                    cy='380'
                    r={{r.r}}
                    stroke-dasharray={{r.dash}}
                    class={{r.cls}}
                  />
                  <text
                    x='410'
                    y={{r.ly}}
                    text-anchor='middle'
                    class='rlabel {{if r.lock "locked"}}'
                  >{{r.label}}</text>
                {{/each}}
                <circle cx='410' cy='380' r='160' class='terrain' />
                <path d={{this.edges.dashed}} class='edge sugg' />
                <path d={{this.edges.solid}} class='edge placed' />
              </svg>
              {{#if this.activeId}}<span
                  class='core-lock'
                  style={{this.coreStyle}}
                  aria-hidden='true'
                ></span>{{/if}}
              <span class='core {{this.coreClass}}' style={{this.coreStyle}}>
                <span class='core-k'>ZEITGEIST</span>
                <b>{{this.coreName}}</b>
                <span class='core-s'>{{this.stageShort}}</span>
              </span>
              {{#each this.satellites key='p.id' as |s|}}
                <button
                  type='button'
                  class='sat {{if this.activeId "dim"}}'
                  style={{s.style}}
                  title={{s.title}}
                  {{on 'click' (fn this.fw.open s.p)}}
                >
                  <b><SignalChip @signal={{s.sig}} @size='dot' />
                    {{s.handle}}</b><span>{{s.views}}</span>
                </button>
              {{/each}}
              {{#if this.ghostMark}}
                <span
                  class='ghost {{if this.ghostMark.ok "ok" "no"}}'
                  style={{this.ghostMark.style}}
                  aria-hidden='true'
                ></span>
                <span
                  class='ghost-chip {{if this.ghostMark.ok "ok" "no"}}'
                  style={{this.ghostMark.chipStyle}}
                  aria-hidden='true'
                >{{this.ghostMark.chip}}</span>
              {{/if}}
              {{#each this.nodes key='d.id' as |n|}}
                <button
                  type='button'
                  class='mv
                    {{n.sigCls}}
                    {{if n.placed "placed" "sugg"}}
                    {{if n.review "review"}}
                    {{if n.lifted "lifted"}}
                    {{if n.selected "selected"}}
                    {{if this.activeId "others"}}'
                  style={{n.style}}
                  aria-label={{n.aria}}
                  {{this.grab n.d}}
                  {{on 'keydown' (fn this.key n.d)}}
                ><span class='grip' aria-hidden='true'></span>{{n.glyph}}<span
                    class='who'
                    aria-hidden='true'
                  >{{n.who}}</span></button>
                <span
                  class='mv-label
                    {{if n.placed "placed"}}
                    {{if n.lifted "gone"}}
                    {{if n.below "below" "above"}}'
                  style={{n.labelStyle}}
                >{{n.short}}</span>
              {{/each}}
              {{#if this.benchHot}}<span class='bench-hot'>BENCH · UNSCHEDULE</span>{{/if}}
            </div>
          </div>
          <ul class='legend'>
            <li><span class='k conv'></span>The conversation: fixed, flat</li>
            <li><span class='k raised'></span>Filled = placed; raised = you can
              drag it</li>
            <li><span class='k sugg'></span>Dashed = suggested, not placed</li>
            <li class='sigkey'>Color = signal of the move’s format or play:
              <SignalChip @signal={{this.key4}} @size='dot' /><SignalChip
                @signal={{this.key3}}
                @size='dot'
              /><SignalChip @signal={{this.key2}} @size='dot' /><SignalChip
                @signal={{this.key1}}
                @size='dot'
              />
              strong to weak, grey unrated. Initials name the account.</li>
            <li><span class='k land'></span>Where it will land</li>
            <li><span class='k lock'></span>Locked: past the batch deadline</li>
            <li><span class='k rev'></span>In review</li>
          </ul>
          <div class='track'>
            <div class='track-head'><span>{{this.track.left}}</span><span
              >{{this.track.right}}</span></div>
            <div class='lane'>
              {{#if this.track.fade}}<span
                  class='fade'
                  style={{this.track.fade}}
                ></span>{{/if}}
              {{#each this.track.dots as |k|}}<span
                  class='tdot {{k.sigCls}} {{if k.review "review"}}'
                  style={{k.style}}
                  title={{k.title}}
                ></span>{{/each}}
            </div>
            <div class='track-foot'><span>{{this.track.note}}</span><span
              >{{this.track.fadeNote}}</span></div>
          </div>
        {{else}}
          <EmptyState
            @title='No conversation picked'
            @message='Conversations arrive from Pulse sweeps.'
          />
        {{/if}}
      </section>

      <aside class='suggest' aria-label='Suggested moves'>
        <div class='sg-head'>
          <span class='eyebrow'>Claude suggests · from playbooks + the weekly
            read</span>
          {{#if this.plan}}<h2>{{this.plan}}</h2>{{/if}}
        </div>
        {{#each this.cards key='d.id' as |c|}}
          <div
            class='mcard
              {{if c.placed "placed" "sugg"}}
              {{if c.selected "selected"}}'
          >
            <div class='mmeta'><span
                class='who-pill {{if c.placed "placed"}}'
                aria-hidden='true'
              >{{c.who}}</span><span>{{c.meta}}</span><SignalChip
                @signal={{c.sig}}
              /></div>
            <button
              type='button'
              class='mtitle'
              {{on 'click' (fn this.fw.open c.d)}}
            >{{c.title}}</button>
            <div class='mfoot'>
              <span class='metric'>{{c.metricLabel}}
                {{#if c.metric}}<b>{{c.metric}}</b>{{/if}}</span>
              {{#if c.placed}}
                {{#if c.inReview}}
                  <span class='state review'>{{c.stateLabel}}</span>
                {{else}}
                  <span class='state'>Placed ✓</span>
                {{/if}}
              {{else}}
                <Button
                  @size='s'
                  @appearance='accent'
                  @tone='primary'
                  aria-label={{c.placeLabel}}
                  @busy={{this.fw.isBusy (this.busyKey c.d)}}
                  {{on 'click' (fn this.place c.d)}}
                >Place</Button>
              {{/if}}
            </div>
          </div>
        {{else}}
          {{#if this.conv}}<EmptyState
              @title='No moves yet'
              @message='Claude drafts a series for a conversation once it makes a top 3.'
              @size='s'
            />{{/if}}
        {{/each}}
        {{#if this.cards.length}}
          <div class='sg-actions'>
            <Button
              @appearance='outlined'
              @disabled={{if this.unplaced.length false true}}
              {{on 'click' this.placeAll}}
            >Place all</Button>
            {{#if this.toSend.length}}
              <Button
                @appearance='accent'
                @tone='attention'
                @busy={{this.fw.isBusy 'board-send'}}
                {{on 'click' this.sendPlaced}}
              >{{this.sendLabel}}</Button>
            {{else}}
              <Button
                @appearance='plain'
                {{on 'click' (fn this.fw.go 'studio')}}
              >Open Studio →</Button>
            {{/if}}
          </div>
          <p class='fine'>Placing schedules the draft. Sending puts it on the
            approval desk; nothing posts until a person approves it and posts it
            by hand.</p>
        {{/if}}
      </aside>
    </div>

    <style scoped>
      .board-page {
        display: flex;
        flex-wrap: wrap;
        gap: 20px;
        align-items: flex-start;
      }
      .eyebrow {
        font: 500 10px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .hand {
        flex: 1 1 200px;
        max-width: 100%;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 14px;
      }
      .hand-head {
        display: flex;
        justify-content: space-between;
        align-items: baseline;
      }
      .hand-head h2 {
        margin: 0;
        font-size: 13px;
        font-weight: 600;
      }
      .tile {
        position: relative;
        display: flex;
        flex-direction: column;
        gap: 6px;
        width: 100%;
        max-width: 220px;
        box-sizing: border-box;
        padding: 12px 14px 16px;
        border-radius: 20px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
        color: var(--fw-ink, #131416);
        font: inherit;
        text-align: left;
        cursor: pointer;
        opacity: 0.88;
      }
      .tile.on {
        opacity: 1;
        outline: 2px solid var(--fw-ring, #131416);
        outline-offset: 3px;
        box-shadow: 0 8px 20px rgb(0 0 0 / 0.1);
      }
      .tile:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
        outline-offset: 3px;
      }
      .tile-top {
        display: flex;
        justify-content: space-between;
        font: 500 10px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--fw-ink-2, #3e3d39);
      }
      .tsig {
        display: flex;
      }
      .tile-name {
        font-size: 14px;
        line-height: 1.3;
      }
      .spark {
        width: 100%;
        height: 64px;
      }
      .spark circle {
        fill: var(--fw-ink, #131416);
      }
      .nowline {
        stroke: var(--fw-ink, #131416);
        stroke-dasharray: 3 3;
      }
      .clock {
        position: absolute;
        right: 12px;
        bottom: -10px;
        padding: 1px 8px;
        border-radius: 999px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
        font: 600 10px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .clock.urgent {
        border-color: var(--fw-warn-line, #c9c8c1);
        color: var(--fw-warn-text, #3e3d39);
      }
      .benchlist {
        display: flex;
        flex-direction: column;
        gap: 6px;
        padding: 12px;
        border-radius: 12px;
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
      }
      .bench-item {
        padding: 0;
        border: 0;
        background: none;
        font: 12px var(--fw-sans, sans-serif);
        color: var(--fw-muted, #5f5d57);
        text-align: left;
        cursor: pointer;
      }
      .bench-item:hover {
        color: var(--fw-ink, #131416);
      }
      .main {
        flex: 999 1 640px;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 12px;
      }
      .title {
        display: flex;
        flex-wrap: wrap;
        align-items: flex-end;
        gap: 6px 20px;
      }
      .title > div {
        display: flex;
        flex-direction: column;
        gap: 2px;
      }
      h1 {
        margin: 0;
        font: 500 26px/1.15 var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
      }
      .counts {
        margin-left: auto;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .hintbar {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 8px 14px;
        padding: 10px 14px;
        border-radius: 12px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .hint {
        flex: 1 1 280px;
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .hint.go {
        color: var(--fw-accent-text, #131416);
        font-weight: 600;
      }
      .hint.warn {
        color: var(--fw-warn-text, #3e3d39);
        font-weight: 600;
      }
      .hist {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .board-wrap {
        overflow-x: auto;
        border-radius: 20px;
        border: 1px solid var(--fw-line, #deddd7);
        background-color: var(--fw-panel-2, #efeeea);
        background-image: radial-gradient(
          var(--fw-line, #deddd7) 1px,
          transparent 1.2px
        );
        background-size: 22px 22px;
      }
      .board {
        position: relative;
        container: board / inline-size;
        width: 100%;
        max-width: 640px;
        aspect-ratio: 820 / 760;
        margin: 0 auto;
        touch-action: none;
        user-select: none;
        -webkit-user-select: none;
      }
      .board.is-dragging {
        cursor: grabbing;
      }
      .lines {
        position: absolute;
        inset: 0;
        width: 100%;
        height: 100%;
        pointer-events: none;
      }
      .ring {
        fill: none;
        stroke: var(--fw-line-strong, #c9c8c1);
        stroke-width: 1;
      }
      .ring.locked {
        stroke: var(--fw-warn-dot, #8a877f);
        opacity: 0.7;
      }
      .ring.live {
        stroke: var(--fw-ring, #131416);
        stroke-width: 1.5;
        opacity: 0.55;
      }
      .ring.live.locked {
        stroke: var(--fw-warn-dot, #8a877f);
        stroke-width: 2;
        opacity: 0.9;
      }
      .ring.hot {
        stroke-width: 3;
        opacity: 1;
      }
      .rlabel {
        font: 10px var(--fw-mono, monospace);
        letter-spacing: 1px;
        fill: var(--fw-muted, #5f5d57);
      }
      .rlabel.locked {
        fill: var(--fw-warn-text, #3e3d39);
      }
      .terrain {
        fill: var(--fw-sunk, #fafaf8);
        stroke: var(--fw-line, #deddd7);
        opacity: 0.85;
      }
      .edge {
        fill: none;
      }
      .edge.sugg {
        stroke: var(--fw-muted, #5f5d57);
        stroke-width: 1.5;
        stroke-dasharray: 4 5;
      }
      .edge.placed {
        stroke: var(--fw-ink, #131416);
        stroke-width: 2.5;
        stroke-linecap: round;
      }
      .core,
      .core-lock,
      .sat,
      .mv,
      .mv-label,
      .ghost {
        position: absolute;
        transform: translate(-50%, -50%);
      }
      .core {
        width: 116px;
        height: 116px;
        box-sizing: border-box;
        padding: 12px;
        border-radius: 50%;
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        gap: 2px;
        text-align: center;
        background: var(--fw-ink, #131416);
        color: var(--fw-paper, #f4f4f1);
        pointer-events: none;
      }
      .core b {
        font-size: 13px;
        line-height: 1.2;
      }
      .core-k,
      .core-s {
        font: 500 9px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        opacity: 0.7;
      }
      .core-s {
        opacity: 1;
      }
      .core-lock {
        width: 40%;
        aspect-ratio: 1;
        border-radius: 50%;
        background: repeating-linear-gradient(
          45deg,
          color-mix(in srgb, var(--fw-warn-dot, #8a877f) 22%, transparent) 0 3px,
          transparent 3px 9px
        );
        pointer-events: none;
      }
      .sat {
        width: 14cqw;
        height: 5.2cqw;
        min-height: 30px;
        box-sizing: border-box;
        padding: 2px 4px;
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        border-radius: 10px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
        color: var(--fw-ink, #131416);
        font: inherit;
        line-height: 1.25;
        cursor: pointer;
        transition: opacity 0.2s;
      }
      .sat b {
        max-width: 100%;
        overflow: hidden;
        text-overflow: ellipsis;
        font-size: 11px;
        font-weight: 600;
        white-space: nowrap;
      }
      .sat span {
        font: 10px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
        white-space: nowrap;
      }
      .sat.dim {
        opacity: 0.55;
      }
      .mv {
        width: 40px;
        height: 40px;
        box-sizing: border-box;
        padding: 0;
        border-radius: 50%;
        display: flex;
        align-items: center;
        justify-content: center;
        font: 600 11px var(--fw-mono, monospace);
        cursor: grab;
        touch-action: none;
        transition:
          left 0.42s cubic-bezier(0.2, 0.8, 0.2, 1),
          top 0.42s cubic-bezier(0.2, 0.8, 0.2, 1),
          box-shadow 0.18s ease,
          opacity 0.2s;
      }
      .mv.placed {
        background: var(--fw-panel-2, #efeeea);
        color: var(--fw-ink, #131416);
        border: 2px solid var(--fw-panel-2, #efeeea);
        box-shadow: 0 3px 8px rgb(0 0 0 / 0.18);
      }
      .mv.sugg {
        background: var(--fw-panel, #fff);
        color: var(--fw-ink-2, #3e3d39);
        border: 1.5px dashed var(--fw-muted, #5f5d57);
      }
      .mv.review {
        box-shadow:
          0 0 0 3px var(--fw-panel-2, #efeeea),
          0 0 0 5px var(--fw-ring, #131416);
      }
      .mv.selected {
        width: 44px;
        height: 44px;
      }
      .mv.others {
        opacity: 0.75;
      }
      .mv.lifted {
        z-index: 5;
        width: 46px;
        height: 46px;
        opacity: 1;
        cursor: grabbing;
        transition: none;
        box-shadow:
          0 18px 40px rgb(0 0 0 / 0.35),
          0 0 0 2px var(--fw-ring, #131416);
      }
      .mv:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
        outline-offset: 4px;
      }
      .grip {
        position: absolute;
        top: -9px;
        left: 50%;
        width: 14px;
        height: 5px;
        margin-left: -7px;
        background: radial-gradient(
            circle,
            var(--fw-muted, #5f5d57) 1.2px,
            transparent 1.4px
          )
          0 0 / 5px 5px;
        opacity: 0;
        transition: opacity 0.15s;
        pointer-events: none;
      }
      .mv:hover .grip,
      .mv:focus-visible .grip {
        opacity: 1;
      }
      .mv-label {
        width: 120px;
        transform: translate(-50%, calc(-100% - 24px));
        text-align: center;
        font-size: 11px;
        line-height: 14px;
        color: var(--fw-muted, #5f5d57);
        pointer-events: none;
        transition:
          left 0.42s cubic-bezier(0.2, 0.8, 0.2, 1),
          top 0.42s cubic-bezier(0.2, 0.8, 0.2, 1);
      }
      .mv-label.below {
        transform: translate(-50%, 24px);
      }
      .mv-label.placed {
        font-weight: 600;
        color: var(--fw-ink, #131416);
      }
      .mv-label.gone {
        opacity: 0;
      }
      .ghost {
        width: 44px;
        height: 44px;
        box-sizing: border-box;
        border-radius: 50%;
        pointer-events: none;
        transition:
          left 0.18s cubic-bezier(0.2, 0.8, 0.2, 1),
          top 0.18s cubic-bezier(0.2, 0.8, 0.2, 1);
      }
      .ghost.ok {
        border: 2px dashed var(--fw-ring, #131416);
        background: color-mix(
          in srgb,
          var(--fw-accent, #131416) 22%,
          transparent
        );
      }
      .ghost.no {
        border: 2px dashed var(--fw-warn-dot, #8a877f);
        background: repeating-linear-gradient(
          45deg,
          color-mix(in srgb, var(--fw-warn-dot, #8a877f) 35%, transparent) 0 3px,
          transparent 3px 7px
        );
      }
      .ghost-chip {
        position: absolute;
        padding: 3px 9px;
        border-radius: 999px;
        white-space: nowrap;
        font: 600 11px var(--fw-mono, monospace);
        pointer-events: none;
      }
      .ghost-chip.ok {
        background: var(--fw-accent, #131416);
        color: var(--fw-accent-ink, #131416);
      }
      .ghost-chip.no {
        background: var(--fw-warn-bg, #efeeea);
        color: var(--fw-warn-text, #3e3d39);
        border: 1px solid var(--fw-warn-line, #c9c8c1);
      }
      .bench-hot {
        position: absolute;
        right: 18px;
        bottom: 16px;
        padding: 4px 10px;
        border-radius: 999px;
        background: var(--fw-ink, #131416);
        color: var(--fw-paper, #f4f4f1);
        font: 600 11px var(--fw-mono, monospace);
      }
      .legend {
        margin: 0;
        padding: 0;
        list-style: none;
        display: flex;
        flex-wrap: wrap;
        gap: 6px 14px;
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .legend li {
        display: inline-flex;
        align-items: center;
        gap: 6px;
      }
      .k {
        display: inline-block;
        width: 14px;
        height: 14px;
        box-sizing: border-box;
        border-radius: 50%;
      }
      .k.conv {
        width: 22px;
        border-radius: 4px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .k.raised {
        background: var(--fw-ink-2, #3e3d39);
        box-shadow: 0 3px 8px rgb(0 0 0 / 0.25);
      }
      .k.sugg {
        border: 1.5px dashed var(--fw-muted, #5f5d57);
      }
      .k.land {
        border: 2px dashed var(--fw-ring, #131416);
        background: color-mix(
          in srgb,
          var(--fw-accent, #131416) 22%,
          transparent
        );
      }
      .k.lock {
        background: repeating-linear-gradient(
          45deg,
          var(--fw-warn-dot, #8a877f) 0 2px,
          transparent 2px 5px
        );
      }
      .k.rev {
        background: var(--fw-ink-2, #3e3d39);
        box-shadow:
          0 0 0 2px var(--fw-paper, #f4f4f1),
          0 0 0 4px var(--fw-ring, #131416);
      }
      .track {
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 16px 18px;
        border-radius: 16px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .track-head,
      .track-foot {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        gap: 4px 12px;
      }
      .track-head {
        font: 500 11px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        color: var(--fw-muted, #5f5d57);
      }
      .track-foot {
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .lane {
        position: relative;
        height: 44px;
        border-radius: 8px;
        background: var(--fw-track, #e6e5e0);
        overflow: hidden;
      }
      .fade {
        position: absolute;
        top: 0;
        bottom: 0;
        right: 0;
        background: repeating-linear-gradient(
          135deg,
          var(--fw-warn-line, #c9c8c1) 0 2px,
          transparent 2px 8px
        );
        opacity: 0.8;
      }
      .tdot {
        position: absolute;
        top: 11px;
        width: 22px;
        height: 22px;
        margin-left: -11px;
        box-sizing: border-box;
        border-radius: 50%;
        border: 2px solid var(--fw-panel, #fff);
        background: var(--fw-line-strong, #c9c8c1);
        transition: left 0.42s cubic-bezier(0.2, 0.8, 0.2, 1);
      }
      .tdot.review {
        box-shadow: 0 0 0 2px var(--fw-ring, #131416);
      }
      .suggest {
        flex: 1 1 300px;
        max-width: 100%;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 10px;
      }
      .sg-head {
        display: flex;
        flex-direction: column;
        gap: 4px;
      }
      .sg-head h2 {
        margin: 0;
        font-size: 17px;
        font-weight: 600;
        line-height: 1.3;
      }
      .mcard {
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 12px 14px;
        border-radius: 12px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
      }
      .mcard.placed {
        background: var(--fw-panel, #fff);
      }
      .mcard.sugg {
        border-style: dashed;
      }
      .mcard.selected {
        border-color: var(--fw-ink, #131416);
      }
      .mmeta {
        display: flex;
        align-items: center;
        gap: 8px;
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .mtitle {
        padding: 0;
        border: 0;
        background: none;
        color: var(--fw-ink, #131416);
        font: 14px/1.4 var(--fw-sans, sans-serif);
        text-align: left;
        cursor: pointer;
      }
      .mtitle:hover {
        text-decoration: underline;
      }
      .mfoot {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 8px;
      }
      .metric {
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .metric b {
        font-family: var(--fw-mono, monospace);
        color: var(--fw-accent-text, #131416);
      }
      .state {
        flex: none;
        display: inline-flex;
        align-items: center;
        height: 32px;
        padding: 0 12px;
        box-sizing: border-box;
        border-radius: 8px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        font: 500 12px var(--fw-sans, sans-serif);
        color: var(--fw-ink, #131416);
      }
      .state.review {
        border-color: var(--fw-ring, #131416);
        color: var(--fw-accent-text, #131416);
      }
      .sg-actions {
        display: flex;
        flex-wrap: wrap;
        gap: 8px;
        padding-top: 4px;
      }
      .fine {
        margin: 0;
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }

      /* Signal colors: the only hue on the board. s-none and s0 stay grey. */
      .mv.placed.s4,
      .tdot.s4,
      .core.s4 {
        background: var(--sig-4, #1b4a10);
        color: var(--sig-4-ink, #fff);
      }
      .mv.placed.s3,
      .tdot.s3,
      .core.s3 {
        background: var(--sig-3, #386f1b);
        color: var(--sig-3-ink, #fff);
      }
      .mv.placed.s2,
      .tdot.s2,
      .core.s2 {
        background: var(--sig-2, #5a9322);
        color: var(--sig-2-ink, #131416);
      }
      .mv.placed.s1,
      .tdot.s1,
      .core.s1 {
        background: var(--sig-1, #86b52a);
        color: var(--sig-1-ink, #131416);
      }
      .mv.sugg.s4 {
        border-color: var(--sig-4, #1b4a10);
      }
      .mv.sugg.s3 {
        border-color: var(--sig-3, #386f1b);
      }
      .mv.sugg.s2 {
        border-color: var(--sig-2, #5a9322);
      }
      .mv.sugg.s1 {
        border-color: var(--sig-1, #86b52a);
      }
      .mv.placed.s-none,
      .mv.placed.s0 {
        border: 2px solid var(--fw-ink-2, #3e3d39);
      }
      .who {
        position: absolute;
        right: -10px;
        bottom: -6px;
        padding: 0 3px;
        border-radius: 4px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        color: var(--fw-ink, #131416);
        font: 600 8px/12px var(--fw-mono, monospace);
        pointer-events: none;
      }
      .who-pill {
        flex: none;
        min-width: 18px;
        padding: 0 4px;
        box-sizing: border-box;
        border-radius: 4px;
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
        color: var(--fw-ink, #131416);
        font: 600 9px/16px var(--fw-mono, monospace);
        text-align: center;
      }
      .who-pill.placed {
        border-style: solid;
        border-color: var(--fw-ink, #131416);
      }
      .mmeta > :last-child {
        margin-left: auto;
      }
      .convsig {
        display: inline-flex;
        align-items: center;
        gap: 6px;
        font-size: 12px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .sigkey {
        flex-basis: 100%;
      }
      @media (prefers-reduced-motion: reduce) {
        .mv,
        .mv-label,
        .ghost,
        .tdot {
          transition: opacity 0.12s;
        }
      }
      /* A phone-width board: everything scales with the rings; names move to the list beside it. */
      @container board (max-width: 520px) {
        .mv {
          width: 7cqw;
          height: 7cqw;
          font-size: 9px;
          border-width: 1.5px;
        }
        .mv.selected,
        .mv.lifted {
          width: 8cqw;
          height: 8cqw;
        }
        .mv-label,
        .who,
        .sat span,
        .core-k {
          display: none;
        }
        .sat {
          width: 15cqw;
          height: 6cqw;
          min-height: 0;
          padding: 0 2px;
          border-radius: 6px;
        }
        .sat b {
          font-size: 9px;
          overflow: hidden;
          text-overflow: ellipsis;
          max-width: 100%;
        }
        .core {
          width: 16cqw;
          height: 16cqw;
          padding: 2px;
        }
        .core b {
          font-size: 8px;
        }
        .core-s {
          display: none;
        }
        .rlabel {
          font-size: 14px;
          letter-spacing: 0;
        }
        .ghost {
          width: 8cqw;
          height: 8cqw;
        }
      }
      @container (max-width: 700px) {
        .hand {
          flex-direction: row;
          flex-wrap: wrap;
        }
        .hand-head,
        .benchlist {
          flex-basis: 100%;
        }
        .tile {
          flex: 1 1 160px;
        }
      }
    </style>
  </template>
}
