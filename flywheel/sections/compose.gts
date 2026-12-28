// Compose: build a post from parts. Pick a proven format, set the voice, then pick a phrase for each
// slot. The preview is the post as it would read on X. Saving revises the move's draft (or proposes a
// new one); it never posts. A person approves in Studio and posts by hand.
import { XPost } from '../kit/x-post';
import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { htmlSafe } from '@ember/template';
import { modifier } from 'ember-modifier';
import { operations } from '@cardstack/base/operations';
import { Button } from '@cardstack/pretui/components/button';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import type { Format, MediaAsset } from '../craft';
import type { Account, Voice } from '../network';
import type { PostDraft } from '../plan';
import type { PostSample } from '../research';
import type { SectionSignature } from './context';
import { liftText, compact, initials, threadParts } from '../shared';
import {
  moveKind,
  accountInitials,
  moveSignal,
  sigClass,
  movesFor,
  replyRatio,
} from './board';
import { SignalChip } from '../kit/signal-chip';
import * as signal from '../kit/signal';

// ── the voice model (Composer.dc.html) ────────────────────────────────────
const AXES = [
  {
    name: 'Bold',
    low: 'Humble',
    high: 'Bold',
    do: [
      'Credit others; admit limits.',
      'Understate; let the product speak.',
      'State the capability plainly.',
      'Claim a category shift.',
      'One future-tense absolute. No qualifiers.',
    ],
  },
  {
    name: 'Playful',
    low: 'Serious',
    high: 'Playful',
    do: [
      'Precise nouns and numbers.',
      'One dry aside in parentheses.',
      'A scale-shift joke on a real point.',
      'Absurd understatement.',
      'Self-deprecation; never explain the joke.',
    ],
  },
  {
    name: 'Raw',
    low: 'Polished',
    high: 'Raw',
    do: [
      'Edited, product phrasing.',
      'Clean first person, no brand-speak.',
      'Show work in progress; credit the tools.',
      'Lowercase and conversational.',
      'Unfiltered reaction and a personal why.',
    ],
  },
  {
    name: 'Long',
    low: 'Brief',
    high: 'Long',
    do: [
      'Under 12 words. One idea.',
      'One claim plus one line of support.',
      'Stanzas: setup, but, it’s time.',
      'A story arc with line breaks.',
      'A letter or thread you defend in replies.',
    ],
  },
];
const PRESET_ORDER = [
  'chris-today',
  'thesis-builder',
  'demo-iterator',
  'storyteller',
  'playful-operator',
];
// "Or start from the moment": the Tone adjuster's context rows (data/source/ToneAdjuster), n = tagged posts.
const CONTEXTS: { name: string; tone: number[]; n: number }[] = [
  { name: 'Launch', tone: [4, 2, 3, 4], n: 8 },
  { name: 'Thesis', tone: [4, 2, 3, 3], n: 16 },
  { name: 'Demo', tone: [3, 2, 2, 2], n: 4 },
  { name: 'Ship note', tone: [3, 1, 3, 2], n: 1 },
  { name: 'Community ask', tone: [2, 2, 4, 2], n: 2 },
  { name: 'Joke', tone: [3, 5, 4, 1], n: 3 },
];
// The register of each proven phrase on the four dials (Composer.dc.html). Phrase.strength on the
// card is the same fit, measured against the "Chris today" voice; this lets the fit follow the dials.
const VEC: Record<string, number[]> = {
  'On the workspace people keep using, not on one-off apps.': [3, 1, 2, 1],
  'You don’t charge for the app. You charge for the place people keep their data and keep coming back to.':
    [4, 1, 2, 3],
  'honestly? the app is free. the workspace you live in isn’t.': [3, 3, 5, 2],
  'That’s the bet we’re making with Boxel.': [3, 1, 2, 1],
  '(we’ll find out)': [2, 4, 4, 1],
  'Do you actually use the apps you vibe-coded?': [3, 1, 2, 1],
  'Honest question: do you still use the last app you vibe-coded?': [
    2, 2, 3, 2,
  ],
  'be honest. did you open your vibe-coded app this week?': [3, 3, 5, 1],
  '· Daily\n· Sometimes\n· Never\n· I only demo them': [2, 2, 3, 1],
  '· Every day\n· Once\n· What app?': [3, 4, 4, 1],
  'I cancelled [subscription] last week.': [3, 1, 2, 1],
  'My [subscription] renewal came up. I didn’t renew.': [3, 2, 3, 2],
  'cancelled [subscription] today lol': [3, 3, 5, 1],
  'Every month I paid for [subscription]. Not anymore.': [4, 1, 2, 2],
  'Rebuilt it in Boxel in an afternoon.': [3, 1, 2, 1],
  'I asked my agent to rebuild the parts I actually use. It did, in Boxel.': [
    3, 2, 3, 3,
  ],
  'so I made my own in boxel. took one afternoon.': [3, 2, 5, 2],
  'Rebuilt the 20% I use as a Boxel app I own.': [4, 1, 2, 2],
  'Same data, my own fields.': [3, 1, 2, 1],
  'My data came with it, and every row is now a card I can edit.': [3, 1, 2, 3],
  'One screenshot, unedited ↓': [2, 1, 4, 1],
  '(it even kept my ugly column names)': [2, 4, 4, 2],
  'No monthly bill.': [4, 1, 2, 1],
  'Software isn’t dead. Software nobody uses is.': [5, 1, 2, 2],
  'What would you cancel first?': [2, 3, 3, 1],
  'I built a [incumbent]-like [tool] in Boxel.': [3, 1, 2, 1],
  'I wanted a [tool] that fits how we work, so I built one.': [3, 2, 4, 2],
  'built a [tool] this morning. here it is ↓': [3, 2, 5, 1],
  'This [tool] took [N] minutes. It’s a real app, not a mockup.': [4, 1, 2, 2],
  'Real fields, real data, and the code is right there when I want to change it.':
    [3, 1, 2, 3],
  'It’s a card: UI, data and logic in one file.': [3, 1, 2, 2],
  'no mockup. it saves. i can edit the code.': [3, 2, 5, 2],
  'Free to fork. Link in the first reply.': [2, 1, 2, 1],
  'Remix it into yours ↓': [2, 2, 3, 1],
  'steal it ↓': [3, 3, 5, 1],
  'Software isn’t dead. Software nobody uses is dead.': [5, 1, 2, 1],
  'Generated apps aren’t toys. Apps that forget their data are.': [4, 1, 2, 2],
  'Everyone’s building apps. Almost nobody is using them.': [4, 2, 3, 1],
  'hot take: the app isn’t the product, the data is': [4, 2, 5, 1],
  'Build it, then actually use it.': [3, 1, 2, 1],
  '(we’re building the boring part)': [2, 4, 3, 1],
  'Introducing [feature].': [3, 1, 1, 1],
  'New in Boxel: [feature].': [2, 1, 2, 1],
  'shipped [feature] today': [3, 2, 5, 1],
  'Your agent can now [job].': [3, 1, 2, 1],
  'For when you need to [job] without [pain].': [2, 2, 3, 2],
  'Drop in a spreadsheet; every row becomes a card.': [3, 1, 2, 2],
  'Demo ↓': [2, 1, 3, 1],
  'Try it in your workspace today.': [2, 1, 1, 1],
  'go break it ↓': [3, 3, 5, 1],
};
// How a slot joins the next one. Default: a blank line.
const JOIN_SPACE = new Set([
  'Answer the doubter/The answer',
  'Cancel it, build your own/The opener',
  'Cancel it, build your own/The proof',
]);
const MEDIA_WORDS = /screenshot|recording|clip|video|demo|media/i;

type Opt = { text: string; idx: number; dist: number; strength: number };

const shortWhen = (v: Date | string) =>
  new Date(v)
    .toLocaleString('en-US', {
      timeZone: 'America/New_York',
      weekday: 'short',
      hour: 'numeric',
      minute: '2-digit',
    })
    .toUpperCase();
const KIND_LABEL: Record<string, string> = {
  Capture: 'Capture',
  Film: 'Choreo film',
  Clip: 'Show clip',
  Still: 'Still',
};
const distOf = (v: number[] | null, tone: number[]) =>
  v ? v.reduce((s, x, i) => s + Math.abs(x - tone[i]), 0) : 3;
const scoreOf = (d: number) => Math.max(0, 5 - Math.round(d / 1.6));

export class ComposeSection extends Component<SectionSignature> {
  @tracked moveId: string | null = null;
  @tracked fmtId: string | null = null;
  @tracked tone: number[] | null = null;
  @tracked voiceId: string | null = null;
  @tracked contextName: string | null = null;
  @tracked picks: Record<string, number> = {};
  @tracked slotIdx = 0;
  @tracked acctId: string | null = null;
  @tracked fills: Record<string, string> = {};
  @tracked mediaPick: Record<string, string> = {};
  @tracked drag: {
    i: number;
    sx: number;
    sy: number;
    dx: number;
    dy: number;
    moved: boolean;
    over: string | null;
  } | null = null;
  @tracked kb: { i: number } | null = null;
  @tracked saved: string | null = null;

  get fw() {
    return this.args.fw;
  }

  // ── the series strip ────────────────────────────────────────────────────
  get series() {
    let m = this.fw.drafts.find((d) => d.id === this.moveId);
    return ((m?.series as any) ?? this.fw.series[0] ?? null) as any;
  }
  get moves(): PostDraft[] {
    let conv = this.series?.conversation;
    return movesFor(this.fw.drafts, conv).filter((d) => !!d.series);
  }
  get move(): PostDraft | null {
    if (this.moveId === 'free') return null;
    let all = this.moves;
    return (
      all.find((d) => d.id === this.moveId) ??
      all.find(
        (d) =>
          (d.status ?? 'Drafting') === 'Drafting' &&
          ((d.format as any)?.slots ?? []).length,
      ) ??
      all[0] ??
      null
    );
  }
  get drafted() {
    return this.moves.filter((d) => (d.status ?? 'Drafting') !== 'Drafting')
      .length;
  }
  get strip() {
    return this.moves.map((d) => {
      let k = moveKind(d);
      let ev = ((d.evidence ?? []) as PostSample[]).filter(Boolean)[0];
      let quoted =
        !ev && d.quoteOfUrl
          ? String(d.quoteOfUrl).match(/x\.com\/([^/]+)\//)?.[1]
          : null;
      let rel =
        d.shape === 'Reply'
          ? 'REPLIES'
          : d.shape === 'Quote'
            ? 'QUOTES'
            : 'RIFFS ON';
      let on = d.id === this.move?.id;
      let drafted = (d.status ?? 'Drafting') !== 'Drafting';
      return {
        d,
        on,
        drafted,
        glyph: k.glyph,
        label: d.move ?? d.title ?? '',
        when: d.scheduledFor ? shortWhen(d.scheduledFor as any) : 'NOT PLACED',
        target: ev
          ? {
              handle: `@${ev.authorHandle}`,
              sub:
                ev.replies && ev.replies > 50
                  ? `${compact(ev.impressions)} · ${ev.replies} replies`
                  : compact(ev.impressions),
              rel,
            }
          : quoted
            ? { handle: `@${quoted}`, sub: 'quoted post', rel }
            : null,
        sigCls: sigClass(moveSignal(d)),
        who: accountInitials(d.account as any),
        aria: `${d.move ?? d.title}${drafted ? ', drafted' : ''}. Compose it.`,
      };
    });
  }
  pickMove = (d: PostDraft) => {
    this.moveId = d.id;
    this.fmtId = null;
    this.acctId = null;
    this.slotIdx = 0;
    this.saved = null;
  };

  // ── formats ─────────────────────────────────────────────────────────────
  get composable(): Format[] {
    let order = new Map(this.moves.map((d, i) => [(d.format as any)?.id, i]));
    return this.fw.formats
      .filter((f) => (f.slots ?? []).length)
      .sort(
        (a, b) =>
          (order.get(a.id) ?? 99) - (order.get(b.id) ?? 99) ||
          String(a.name).localeCompare(String(b.name)),
      );
  }
  metricOf = (f: Format) => {
    if (f.liftMedian) return liftText(f.liftMedian);
    let d = this.fw.drafts.find(
      (x) => (x.format as any)?.id === f.id && (x.evidence ?? []).length,
    );
    let r = replyRatio(((d?.evidence ?? []) as PostSample[])[0]);
    return r != null ? `${r.toFixed(2)} r/l` : '';
  };
  get chips() {
    return this.composable.map((f) => ({
      f,
      on: f.id === this.fmt?.id,
      metric: this.metricOf(f),
      sig: signal.format(f),
    }));
  }
  get fmt(): Format | null {
    let byPick = this.composable.find((f) => f.id === this.fmtId);
    let byMove = this.composable.find(
      (f) => f.id === (this.move?.format as any)?.id,
    );
    return (
      byPick ?? byMove ?? (this.move ? null : (this.composable[0] ?? null))
    );
  }
  pickFormat = (f: Format) => {
    this.fmtId = f.id;
    this.slotIdx = 0;
    this.saved = null;
  };
  get fmtSignal() {
    return this.fmt ? signal.format(this.fmt) : null;
  }
  get eyebrow() {
    let f = this.fmt;
    let m = this.move;
    if (!f) return '';
    let ev = ((m?.evidence ?? []) as PostSample[]).filter(Boolean)[0];
    let conv = m?.conversation as any;
    let parts = [f.name];
    if (ev)
      parts.push(
        `${m?.shape === 'Reply' ? 'reply to' : m?.shape === 'Quote' ? 'quotes' : 'riffs on'} @${ev.authorHandle}`,
      );
    if (conv?.horizon) parts.push(`pulse ${conv.horizon} #${conv.rank ?? '?'}`);
    if (f.rank) parts.push(`rank ${f.rank}/25`);
    if (f.postsN) parts.push(`${f.postsN} post${f.postsN === 1 ? '' : 's'}`);
    return parts.join(' · ');
  }

  // ── voice ───────────────────────────────────────────────────────────────
  get voices(): Voice[] {
    let rank = (v: Voice) => {
      let i = PRESET_ORDER.findIndex((s) => String(v.id).endsWith(`/${s}`));
      return i < 0 ? 99 : i;
    };
    return [...this.fw.voices].sort((a, b) => rank(a) - rank(b));
  }
  toneOfVoice = (v?: Voice | null) => {
    let ds = (v?.dials ?? []).filter(Boolean);
    return ds.length === 4
      ? ds.map((d) => Math.max(1, Math.min(5, Math.round(d.value ?? 3))))
      : [4, 2, 2, 3];
  };
  get voice(): Voice | null {
    if (this.contextName || (this.tone && !this.voiceId)) return null;
    return (
      this.voices.find((v) => v.id === this.voiceId) ??
      (this.move?.voice as any) ??
      this.voices[0] ??
      null
    );
  }
  get dials(): number[] {
    return this.tone ?? this.toneOfVoice(this.voice);
  }
  get presets() {
    return this.voices.map((v) => ({ v, on: v.id === this.voice?.id }));
  }
  get contexts() {
    return CONTEXTS.map((c) => ({
      ...c,
      on: c.name === this.contextName,
      title: `${c.n} tagged post${c.n === 1 ? '' : 's'} in the Tone adjuster`,
    }));
  }
  pickVoice = (v: Voice) => {
    this.voiceId = v.id;
    this.contextName = null;
    this.tone = null;
    this.saved = null;
  };
  pickContext = (c: { name: string; tone: number[] }) => {
    this.contextName = c.name;
    this.voiceId = null;
    this.tone = c.tone.slice();
    this.saved = null;
  };
  setDial = (axis: number, n: number) => {
    let t = this.dials.slice();
    t[axis] = n;
    this.tone = t;
    this.voiceId = null;
    this.contextName = null;
    this.saved = null;
  };
  get axes() {
    let t = this.dials;
    return AXES.map((a, i) => ({
      i,
      name: a.name,
      low: a.low,
      high: a.high,
      value: t[i],
      do: a.do[t[i] - 1],
      steps: [1, 2, 3, 4, 5].map((n) => ({
        n,
        on: t[i] === n,
        below: n < t[i],
        aria: `${a.name} ${n}`,
      })),
    }));
  }
  get basis() {
    if (this.voice?.basis) return this.voice.basis;
    if (this.contextName) {
      let c = CONTEXTS.find((x) => x.name === this.contextName);
      return `From the Tone adjuster’s “${this.contextName}” row: ${c?.n} tagged post${c?.n === 1 ? '' : 's'}. Correlation, not causation; low confidence.`;
    }
    return 'Set by hand. The ring on each meter is this setting.';
  }

  // ── the phrase builder ──────────────────────────────────────────────────
  get slots() {
    return (this.fmt?.slots ?? []).filter(Boolean);
  }
  optionsFor = (si: number): Opt[] => {
    let s = this.slots[si];
    return (s?.phrases ?? []).filter(Boolean).map((p, idx) => ({
      text: p.text ?? '',
      idx,
      dist: distOf(VEC[p.text ?? ''] ?? (p.text ? null : null), this.dials),
      strength: p.strength ?? 0,
    }));
  };
  pickKey = (si: number) => `${this.fmt?.id}::${si}`;
  pickIdx = (si: number) => {
    let k = this.picks[this.pickKey(si)];
    if (k !== undefined) return k;
    let best = 0;
    let bd = 99;
    for (let o of this.optionsFor(si)) {
      let d = VEC[o.text] || !o.text ? o.dist : 5 - o.strength;
      if (d < bd) {
        bd = d;
        best = o.idx;
      }
    }
    return best;
  };
  get active() {
    return Math.min(this.slotIdx, Math.max(0, this.slots.length - 1));
  }
  get activeSlot() {
    return this.slots[this.active] ?? null;
  }
  get lifting() {
    return !!(this.drag?.moved || this.kb);
  }
  get liftIdx() {
    return this.drag ? this.drag.i : this.kb ? this.kb.i : null;
  }
  get overActive() {
    return !!(
      (this.drag?.moved && this.drag.over === String(this.active)) ||
      this.kb
    );
  }
  get chosen() {
    return this.slots.map((s, si) => {
      let ghost = this.overActive && si === this.active && this.liftIdx != null;
      let idx = ghost ? (this.liftIdx as number) : this.pickIdx(si);
      let text = (s.phrases ?? [])[idx]?.text ?? '';
      return {
        s,
        si,
        text,
        ghost,
        join: JOIN_SPACE.has(`${this.fmt?.name}/${s.name}`) ? ' ' : '\n\n',
      };
    });
  }
  get raw() {
    let parts = this.chosen.filter((c) => c.text);
    return parts
      .map((c, i) => c.text + (i < parts.length - 1 ? c.join : ''))
      .join('');
  }
  get tokens(): string[] {
    let out: string[] = [];
    for (let t of this.raw.match(/\[[^\]]+\]/g) ?? [])
      if (!out.includes(t)) out.push(t);
    return out;
  }
  get post() {
    let s = this.raw;
    for (let t of this.tokens) {
      let v = (this.fills[t] ?? '').trim();
      if (v) s = s.split(t).join(v);
    }
    return s;
  }
  get finalText() {
    let s = this.post;
    for (let t of this.tokens)
      if (!(this.fills[t] ?? '').trim())
        s = s.split(t).join(`[[fill: ${t.slice(1, -1)}]]`);
    return s;
  }
  get blanksLeft() {
    return this.tokens.filter((t) => !(this.fills[t] ?? '').trim());
  }
  get blanks() {
    return this.tokens.map((t) => ({
      t,
      label: t.slice(1, -1),
      value: this.fills[t] ?? '',
      placeholder: `the real ${t.slice(1, -1)}`,
    }));
  }
  setFill = (t: string, e: Event) => {
    this.fills = { ...this.fills, [t]: (e.target as HTMLInputElement).value };
    this.saved = null;
  };
  get sentence() {
    return this.chosen.map((c) => ({
      si: c.si,
      drop: String(c.si),
      on: c.si === this.active,
      ghost: c.ghost,
      empty: !c.text,
      text: c.text || `+ ${String(c.s.name ?? '').toLowerCase()}`,
      other: this.lifting && c.si !== this.active,
    }));
  }
  pickSlot = (si: number) => {
    this.slotIdx = si;
  };
  get options() {
    let si = this.active;
    let cur = this.pickIdx(si);
    return this.optionsFor(si)
      .sort((a, b) => a.dist - b.dist)
      .map((o) => {
        let score = VEC[o.text] || !o.text ? scoreOf(o.dist) : o.strength;
        let dragging = this.drag?.moved && this.drag.i === o.idx;
        return {
          ...o,
          label: o.text || 'Leave it out',
          on: cur === o.idx,
          lifted: dragging || this.kb?.i === o.idx,
          dim: this.lifting && !dragging && this.kb?.i !== o.idx,
          bars: [0, 1, 2, 3, 4].map((k) => k < score),
          fit: `Voice fit ${score} of 5`,
          style: dragging
            ? htmlSafe(
                `transform:translate(${this.drag!.dx}px,${this.drag!.dy}px) scale(1.04)`,
              )
            : null,
          aria: `${o.text || 'Leave it out'}. Drag into ${this.activeSlot?.name}, or press Space to lift.`,
        };
      });
  }
  choose = (idx: number) => {
    this.picks = { ...this.picks, [this.pickKey(this.active)]: idx };
    this.saved = null;
  };
  bestFit = () => {
    let p = { ...this.picks };
    this.slots.forEach((_s, si) => delete p[this.pickKey(si)]);
    this.picks = p;
    this.saved = null;
  };
  get dragHint() {
    if (this.overActive)
      return {
        tone: 'go',
        text: `Release to use it as “${this.activeSlot?.name}”. The preview already shows it.`,
      };
    if (
      this.drag?.moved &&
      this.drag.over &&
      this.drag.over !== String(this.active)
    )
      return {
        tone: 'warn',
        text: 'That part takes a different kind of phrase.',
      };
    if (this.lifting)
      return {
        tone: 'go',
        text: 'Drop it on the highlighted part of the sentence.',
      };
    return {
      tone: '',
      text: 'Drag a phrase into the highlighted part, or tap it. Keyboard: Space lifts a phrase, Space or Enter drops it.',
    };
  }

  // Drag a phrase: pointer events on the document while it is held.
  grab = modifier((el: HTMLElement, [idx]: [number]) => {
    let down = (ev: Event) => {
      let e = ev as PointerEvent;
      if ((e.button ?? 0) !== 0) return;
      let sx = e.clientX;
      let sy = e.clientY;
      this.drag = { i: idx, sx, sy, dx: 0, dy: 0, moved: false, over: null };
      this.kb = null;
      let move = (mv: PointerEvent) => {
        if (!this.drag) return;
        let dx = mv.clientX - sx;
        let dy = mv.clientY - sy;
        let hit = document.elementFromPoint(
          mv.clientX,
          mv.clientY,
        ) as HTMLElement | null;
        let zone = hit?.closest?.('[data-drop]');
        this.drag = {
          ...this.drag,
          dx,
          dy,
          moved: this.drag.moved || Math.hypot(dx, dy) > 4,
          over: zone ? zone.getAttribute('data-drop') : null,
        };
      };
      let up = () => {
        document.removeEventListener('pointermove', move);
        document.removeEventListener('pointerup', up);
        document.removeEventListener('pointercancel', up);
        let d = this.drag;
        this.drag = null;
        if (d?.moved && d.over === String(this.active)) this.choose(d.i);
      };
      document.addEventListener('pointermove', move);
      document.addEventListener('pointerup', up);
      document.addEventListener('pointercancel', up);
    };
    el.addEventListener('pointerdown', down);
    return () => el.removeEventListener('pointerdown', down);
  });
  // A drag that moved already chose (or refused); only a plain click picks.
  clickOption = (idx: number) => {
    if (this.drag?.moved) return;
    this.choose(idx);
  };
  keyOption = (idx: number, ev: Event) => {
    let e = ev as KeyboardEvent;
    let cur = this.kb?.i === idx;
    if (e.key === ' ') {
      e.preventDefault();
      if (!cur) this.kb = { i: idx };
      else {
        this.kb = null;
        this.choose(idx);
      }
    } else if (cur && e.key === 'Enter') {
      e.preventDefault();
      this.kb = null;
      this.choose(idx);
    } else if (cur && e.key === 'Escape') {
      e.preventDefault();
      this.kb = null;
    }
  };

  // ── account and preview ─────────────────────────────────────────────────
  get hasMedia() {
    return !!this.media;
  }
  get xVerified() {
    return (this.acct as any)?.role === 'Company';
  }
  get accounts(): Account[] {
    let rank: Record<string, number> = {
      christse: 0,
      boxel_ai: 1,
      cardstack: 2,
    };
    return this.fw.accounts
      .filter((a) => ['Founder anchor', 'Company'].includes(a.role ?? ''))
      .sort(
        (a, b) => (rank[a.handle ?? ''] ?? 9) - (rank[b.handle ?? ''] ?? 9),
      );
  }
  get acct(): Account | null {
    return (
      this.accounts.find((a) => a.id === this.acctId) ??
      (this.move?.account as any) ??
      this.accounts[0] ??
      null
    );
  }
  get acctOpts() {
    return this.accounts.map((a) => ({ a, on: a.id === this.acct?.id }));
  }
  pickAcct = (a: Account) => {
    this.acctId = a.id;
    this.saved = null;
  };
  get avatar() {
    return { text: initials(this.acct?.displayName ?? this.acct?.handle) };
  }
  // One choice per kind of visual (the canvas offers Capture, Show clip, Text only): the move's own
  // asset for its kind, else the first usable asset of that kind.
  get mediaChoices(): MediaAsset[] {
    let usable = this.fw.media.filter((m) => m.status !== 'Retired');
    let own = this.move?.media as any as MediaAsset | undefined;
    let out: MediaAsset[] = [];
    for (let kind of Object.keys(KIND_LABEL)) {
      let pick =
        (own && own.kind === kind ? own : null) ??
        usable.find((m) => m.kind === kind && m.status === 'Ready') ??
        usable.find((m) => m.kind === kind);
      if (pick) out.push(pick);
    }
    let cur = this.media;
    if (cur && !out.find((m) => m.id === cur!.id))
      out = out.map((m) => (m.kind === cur!.kind ? cur! : m));
    return out;
  }
  get mediaOpts() {
    let cur = this.media;
    return [
      ...this.mediaChoices.map((m) => ({
        id: m.id,
        label: KIND_LABEL[m.kind ?? ''] ?? m.kind ?? 'Media',
        on: cur?.id === m.id,
      })),
      { id: 'none', label: 'Text only', on: !cur },
    ];
  }
  get media(): MediaAsset | null {
    let key = this.fmt?.id ?? 'free';
    let pick = this.mediaPick[key];
    if (pick === 'none') return null;
    if (pick) return this.fw.media.find((m) => m.id === pick) ?? null;
    let fromMove = this.move?.media as any;
    return fromMove && (this.move?.format as any)?.id === this.fmt?.id
      ? fromMove
      : null;
  }
  pickMedia = (id: string) => {
    this.mediaPick = { ...this.mediaPick, [this.fmt?.id ?? 'free']: id };
    this.saved = null;
  };
  get needsMedia() {
    return (
      MEDIA_WORDS.test(String(this.fmt?.skeleton ?? '')) ||
      MEDIA_WORDS.test(String(this.fmt?.name ?? ''))
    );
  }
  get mediaNote() {
    let m = this.media;
    if (m)
      return {
        spec: [m.title, m.spec].filter(Boolean).join(' · '),
        note: m.bestFor ?? m.recipe ?? '',
      };
    return {
      spec: 'No visual attached',
      note: this.needsMedia
        ? 'This format shows the product: it works best with a visual.'
        : 'One-liners and replies can stay text.',
    };
  }
  get meters() {
    let vs = this.chosen.map((c) => VEC[c.text]).filter(Boolean);
    return AXES.map((a, i) => {
      let target = this.dials[i];
      let actual = vs.length
        ? vs.reduce((s, v) => s + v[i], 0) / vs.length
        : target;
      return {
        name: a.name,
        actual: actual.toFixed(1),
        near: Math.abs(actual - target) <= 1,
        ring: htmlSafe(`left:${((target - 1) * 25).toFixed(1)}%`),
        dot: htmlSafe(`left:${((actual - 1) * 25).toFixed(1)}%`),
      };
    });
  }
  get checks() {
    let first = threadParts(this.post)[0] ?? '';
    let hook = first.split('\n')[0] ?? '';
    let founderOnly =
      this.fmt?.family === 'Founder' &&
      this.acct &&
      this.acct.role !== 'Founder anchor';
    return [
      {
        ok: hook.length <= 90,
        label: `Hook is ${hook.length} characters (under 90)`,
      },
      { ok: first.length <= 280, label: `${first.length} of 280 characters` },
      {
        ok: !this.blanksLeft.length,
        label: this.blanksLeft.length
          ? `${this.blanksLeft.length} blank${this.blanksLeft.length > 1 ? 's' : ''} to fill (saved as [[fill]], which blocks approval)`
          : 'No blanks left',
      },
      {
        ok: !(this.needsMedia && !this.media),
        label:
          this.needsMedia && !this.media
            ? 'No visual: this format shows the product'
            : this.media
              ? 'Shows the product'
              : 'Text is fine for this format',
      },
      {
        ok: !founderOnly,
        label: founderOnly
          ? 'Founder formats land best from the founder (T02)'
          : 'Right account for this format',
      },
    ];
  }

  // ── save ────────────────────────────────────────────────────────────────
  get revising() {
    let m = this.move;
    return (
      !!m &&
      (m.account as any)?.id === this.acct?.id &&
      !['Posted', 'Dropped'].includes(m.status ?? '')
    );
  }
  get saveLabel() {
    return this.revising
      ? `Revise “${this.move?.move ?? 'this move'}”`
      : 'Save as draft';
  }
  get cantSave() {
    return !this.post.trim() || !this.acct;
  }
  get onFile() {
    let m = this.move;
    return m?.text && m.text !== this.finalText ? m.text : null;
  }
  save = () => {
    let text = this.finalText;
    let fmt = this.fmt;
    let voice = this.voice;
    let media = this.media;
    let move = this.move;
    let note = `Composed from parts: ${fmt?.name ?? 'free'}${voice ? `, voice ${voice.name}` : ''}.`;
    if (this.revising && move) {
      return this.fw.run(
        'compose-save',
        async () => {
          await (operations(move) as any).revise({ text, note });
          let card = await this.fw.getCard(move.id);
          if (fmt && (card.format as any)?.id !== fmt.id) card.format = fmt;
          if (voice && (card.voice as any)?.id !== voice.id) card.voice = voice;
          if ((card.media as any)?.id !== media?.id) card.media = media ?? null;
          this.saved = move.id;
        },
        `“${move.move ?? move.title}” revised and back on the approval desk. Nothing posts until you approve it.`,
      );
    }
    let acct = this.acct as Account;
    let first = (threadParts(text)[0] ?? '').split('\n')[0];
    return this.fw.run(
      'compose-save',
      async () => {
        let r = await this.fw.appOps.atomic((b: any) => [
          b.proposeDraft({
            title: `${fmt?.name ?? 'Draft'}: ${first.length > 60 ? `${first.slice(0, 57)}…` : first}`,
            text,
            shape:
              move?.shape ??
              (/poll/i.test(fmt?.name ?? '') ? 'Poll' : 'Single'),
            scheduledFor: null,
            mediaNote: media
              ? `${media.title}${media.spec ? ` · ${media.spec}` : ''}`
              : null,
            rationale: `${note}${move ? ` A variant of “${move.move}” for @${acct.handle}.` : ''}`,
            account: acct.id,
            at: null,
          }),
        ]);
        let made = Array.isArray(r) ? r[0] : (r?.results?.[0] ?? r);
        let id = made?.id ?? made?.data?.id ?? made?.url;
        if (!id) {
          console.warn('proposeDraft result', r);
          throw new Error(
            'The draft was created, but its links could not be set. Open it in Studio to link the conversation.',
          );
        }
        let card = await this.fw.getCard(id);
        let conv = move?.conversation ?? this.series?.conversation;
        if (conv) card.conversation = conv;
        let play = move?.play ?? ((fmt?.plays ?? []) as any[])[0];
        if (play) card.play = play;
        if (fmt) card.format = fmt;
        if (voice) card.voice = voice;
        if (media) card.media = media;
        this.saved = id;
      },
      'Saved as a draft on the approval desk. Nothing posts until you approve it.',
    );
  };
  goStudio = () => this.fw.go('studio');
  openMove = () => {
    if (this.move) this.fw.open(this.move);
  };
  goBoard = () => this.fw.go('board');

  <template>
    <section class='top'>
      <h1>Compose</h1>
      <span class='lede'>Pick a proven pattern, set the voice, then build the
        post from parts.</span>
      <div class='chips' role='group' aria-label='Format'>
        {{#each this.chips key='f.id' as |c|}}
          <button
            type='button'
            class='pill {{if c.on "on"}}'
            aria-pressed={{if c.on 'true' 'false'}}
            {{on 'click' (fn this.pickFormat c.f)}}
          ><span class='sigwrap'><SignalChip
                @signal={{c.sig}}
                @size='dot'
              /></span>{{c.f.name}}
            {{#if c.metric}}<span class='m'>{{c.metric}}</span>{{/if}}</button>
        {{/each}}
      </div>
    </section>

    {{#if this.strip.length}}
      <section class='strip' aria-label='The series'>
        <div class='strip-head'>
          <span class='eyebrow'>The series ·
            {{this.series.name}}
            · from the board</span>
          <span class='quiet'>Pick a post in the network to compose it.
            {{this.drafted}}
            of
            {{this.strip.length}}
            drafted.</span>
          <Button @size='xs' @appearance='link' {{on 'click' this.goBoard}}>Open
            the board →</Button>
        </div>
        <ol class='net'>
          {{#each this.strip key='d.id' as |n|}}
            <li class='col'>
              {{#if n.target}}
                <span class='tgt'><b>{{n.target.handle}}</b><span
                  >{{n.target.sub}}</span></span>
                <span class='rel'>{{n.target.rel}}</span>
              {{else}}
                <span class='tgt none' aria-hidden='true'></span>
                <span class='rel'></span>
              {{/if}}
              <button
                type='button'
                class='node
                  {{n.sigCls}}
                  {{if n.drafted "drafted"}}
                  {{if n.on "on"}}'
                aria-pressed={{if n.on 'true' 'false'}}
                aria-label={{n.aria}}
                {{on 'click' (fn this.pickMove n.d)}}
              >{{n.glyph}}</button>
              <span class='nlabel {{if n.on "on"}}'>{{n.label}}</span>
              <span class='nwhen'>{{n.who}} · {{n.when}}</span>
            </li>
          {{/each}}
        </ol>
      </section>
    {{/if}}

    <div class='work'>
      <aside class='voice' aria-label='Voice'>
        <div class='group'>
          <span class='eyebrow'>Voice presets</span>
          <div class='pills'>
            {{#each this.presets key='v.id' as |x|}}
              <button
                type='button'
                class='pill {{if x.on "on"}}'
                aria-pressed={{if x.on 'true' 'false'}}
                {{on 'click' (fn this.pickVoice x.v)}}
              >{{x.v.name}}</button>
            {{/each}}
          </div>
        </div>
        <div class='group'>
          <span class='eyebrow'>Or start from the moment</span>
          <div class='pills'>
            {{#each this.contexts as |x|}}
              <button
                type='button'
                class='pill {{if x.on "on"}}'
                title={{x.title}}
                aria-pressed={{if x.on 'true' 'false'}}
                {{on 'click' (fn this.pickContext x)}}
              >{{x.name}}</button>
            {{/each}}
          </div>
        </div>
        {{#each this.axes as |x|}}
          <div class='axis'>
            <div class='axis-head'><span>{{x.low}}</span><b>{{x.name}}
                {{x.value}}</b><span>{{x.high}}</span></div>
            <div class='steps' role='group' aria-label={{x.name}}>
              {{#each x.steps as |st|}}
                <button
                  type='button'
                  class='step {{if st.on "on"}} {{if st.below "below"}}'
                  aria-label={{st.aria}}
                  aria-pressed={{if st.on 'true' 'false'}}
                  {{on 'click' (fn this.setDial x.i st.n)}}
                >{{st.n}}</button>
              {{/each}}
            </div>
            <span class='do'><b>Do:</b> {{x.do}}</span>
          </div>
        {{/each}}
        <p class='basis'>{{this.basis}}</p>
      </aside>

      <section class='parts' aria-label='Parts'>
        {{#if this.slots.length}}
          <div class='sent-wrap'>
            <span class='eyebrow'>{{this.eyebrow}}</span>
            <span class='fmtsig'><SignalChip
                @signal={{this.fmtSignal}}
                @show='why'
              /></span>
            <p class='sentence'>
              {{#each this.sentence as |k|}}
                <button
                  type='button'
                  data-drop={{k.drop}}
                  class='part
                    {{if k.on "on"}}
                    {{if k.ghost "ghost"}}
                    {{if k.empty "empty"}}
                    {{if k.other "other"}}
                    {{if this.lifting "lifting"}}'
                  {{on 'click' (fn this.pickSlot k.si)}}
                >{{k.text}}</button>
              {{/each}}
            </p>
            <span
              class='hint {{this.dragHint.tone}}'
              aria-live='polite'
            >{{this.dragHint.text}}</span>
          </div>
          <div class='opts'>
            <div class='opts-head'><b>{{this.activeSlot.name}}</b><span
              >{{this.activeSlot.hint}}</span></div>
            {{#each this.options key='idx' as |o|}}
              <button
                type='button'
                class='opt
                  {{if o.on "on"}}
                  {{if o.lifted "lifted"}}
                  {{if o.dim "dim"}}'
                style={{o.style}}
                aria-pressed={{if o.on 'true' 'false'}}
                aria-label={{o.aria}}
                {{this.grab o.idx}}
                {{on 'click' (fn this.clickOption o.idx)}}
                {{on 'keydown' (fn this.keyOption o.idx)}}
              >
                <span class='grip' aria-hidden='true'></span>
                <span class='otext {{if o.text "" "leave"}}'>{{o.label}}</span>
                <span class='bars' title={{o.fit}}>{{#each o.bars as |full|}}<i
                      class={{if full 'full'}}
                    ></i>{{/each}}</span>
              </button>
            {{/each}}
          </div>
          {{#if this.blanks.length}}
            <div class='blanks'>
              <b>⚠ Fill the blanks</b>
              <div class='blank-grid'>
                {{#each this.blanks as |k|}}
                  <label>{{k.label}}
                    <input
                      type='text'
                      value={{k.value}}
                      placeholder={{k.placeholder}}
                      {{on 'input' (fn this.setFill k.t)}}
                    />
                  </label>
                {{/each}}
              </div>
            </div>
          {{/if}}
        {{else}}
          <EmptyState
            @title='No proven parts for this format yet'
            @message='Parts come from measured posts. Pick a format above to compose from parts, or open the draft to edit its copy.'
          />
          {{#if this.move}}<Button
              @appearance='outlined'
              {{on 'click' this.openMove}}
            >Open the draft</Button>{{/if}}
        {{/if}}
      </section>

      <aside class='preview' aria-label='Preview'>
        <div class='pills' role='group' aria-label='Post as'>
          {{#each this.acctOpts key='a.id' as |x|}}
            <button
              type='button'
              class='pill {{if x.on "on"}}'
              aria-pressed={{if x.on 'true' 'false'}}
              {{on 'click' (fn this.pickAcct x.a)}}
            >@{{x.a.handle}}</button>
          {{/each}}
        </div>
        <XPost
          @name={{this.acct.displayName}}
          @handle={{this.acct.handle}}
          @verified={{this.xVerified}}
          @showMedia={{this.hasMedia}}
          @text={{if this.post this.post 'Pick parts to build the post.'}}
        >
          <:media>
            {{#if this.media}}{{#let (this.fw.cmp this.media) as |M|}}<M
                  @format='embedded'
                  @displayContainer={{false}}
                />{{/let}}{{/if}}
          </:media>
        </XPost>
        {{#if this.onFile}}
          <details class='onfile'>
            <summary>The draft on file differs</summary>
            <span>{{this.onFile}}</span>
          </details>
        {{/if}}

        <div class='box'>
          <div class='box-head'><span class='eyebrow'>Visual · made from Boxel</span><Button
              @size='xs'
              @appearance='link'
              {{on 'click' (fn this.fw.go 'media')}}
            >Media →</Button></div>
          <div class='pills' role='group' aria-label='Visual'>
            {{#each this.mediaOpts key='id' as |m|}}
              <button
                type='button'
                class='pill sm {{if m.on "on"}}'
                aria-pressed={{if m.on 'true' 'false'}}
                {{on 'click' (fn this.pickMedia m.id)}}
              >{{m.label}}</button>
            {{/each}}
          </div>
          <span class='spec'>{{this.mediaNote.spec}}</span>
          {{#if this.mediaNote.note}}<span
              class='quiet'
            >{{this.mediaNote.note}}</span>{{/if}}
        </div>

        <div class='box'>
          <span class='eyebrow'>Voice · target vs this draft</span>
          {{#each this.meters as |m|}}
            <div class='meter'>
              <span class='quiet'>{{m.name}}</span>
              <span class='rail'><i class='line'></i><i
                  class='ring'
                  style={{m.ring}}
                ></i><i
                  class='dot {{if m.near "near"}}'
                  style={{m.dot}}
                ></i></span>
              <span class='num'>{{m.actual}}</span>
            </div>
          {{/each}}
          <span class='quiet'>Ring = the voice you set. Dot = what the chosen
            parts add up to (filled when within one step).</span>
        </div>

        <ul class='checks'>
          {{#each this.checks as |c|}}<li class={{if c.ok 'ok' 'warn'}}><span
                aria-hidden='true'
              >{{if c.ok '✓' '⚠'}}</span>{{c.label}}</li>{{/each}}
        </ul>

        <div class='actions'>
          <Button @appearance='outlined' {{on 'click' this.bestFit}}>Best fit
            for this voice</Button>
          <Button
            @appearance='accent'
            @tone='attention'
            @disabled={{this.cantSave}}
            @busy={{this.fw.isBusy 'compose-save'}}
            {{on 'click' this.save}}
          >{{this.saveLabel}}</Button>
        </div>
        {{#if this.saved}}
          <div class='sent'>On the approval desk as a draft. Nothing posts until
            you approve it.
            <Button
              @size='xs'
              @appearance='link'
              {{on 'click' this.goStudio}}
            >Open Studio →</Button></div>
        {{/if}}
      </aside>
    </div>

    <style scoped>
      .top {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 12px 20px;
      }
      h1 {
        margin: 0;
        font: 500 24px var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
      }
      .lede,
      .quiet {
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .lede {
        font-size: 14px;
      }
      .chips {
        margin-left: auto;
        display: flex;
        flex-wrap: wrap;
        gap: 6px;
      }
      .eyebrow {
        font: 500 11px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .pills {
        display: flex;
        flex-wrap: wrap;
        gap: 6px;
      }
      .pill {
        min-height: 34px;
        padding: 0 12px;
        border-radius: 999px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        background: transparent;
        color: var(--fw-ink, #131416);
        font: 500 13px var(--fw-sans, sans-serif);
        cursor: pointer;
      }
      .pill.sm {
        min-height: 30px;
        font-size: 12px;
      }
      .pill.on {
        background: var(--fw-ink, #131416);
        border-color: var(--fw-ink, #131416);
        color: var(--fw-paper, #f4f4f1);
      }
      .pill:focus-visible,
      .node:focus-visible,
      .part:focus-visible,
      .opt:focus-visible,
      .step:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
        outline-offset: 2px;
      }
      .pill .m {
        font: 12px var(--fw-mono, monospace);
        opacity: 0.8;
      }
      .strip {
        display: flex;
        flex-direction: column;
        gap: 10px;
        padding: 16px 18px;
        border-radius: 16px;
        border: 1px solid var(--fw-line, #deddd7);
        background: var(--fw-sunk, #fafaf8);
      }
      .strip-head {
        display: flex;
        flex-wrap: wrap;
        align-items: baseline;
        gap: 6px 16px;
      }
      .strip-head > :last-child {
        margin-left: auto;
      }
      .net {
        margin: 0;
        padding: 4px 0 0;
        list-style: none;
        display: flex;
        gap: 4px;
        overflow-x: auto;
      }
      .col {
        flex: 1 0 120px;
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 4px;
        min-width: 120px;
      }
      .tgt {
        width: 120px;
        height: 44px;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        border-radius: 10px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        line-height: 1.25;
      }
      .tgt b {
        font-size: 12px;
      }
      .tgt span {
        font: 10px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .tgt.none {
        visibility: hidden;
      }
      .rel {
        height: 26px;
        display: flex;
        align-items: center;
        font: 10px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
        border-left: 2px solid var(--fw-line-strong, #c9c8c1);
        padding-left: 6px;
      }
      .rel:empty {
        border-left-color: transparent;
      }
      .node {
        width: 40px;
        height: 40px;
        box-sizing: border-box;
        padding: 0;
        border-radius: 50%;
        background: var(--fw-sunk, #fafaf8);
        color: var(--fw-ink-2, #3e3d39);
        border: 1.5px dashed var(--fw-muted, #5f5d57);
        font: 600 11px var(--fw-mono, monospace);
        cursor: pointer;
      }
      .node.drafted {
        background: var(--fw-panel-2, #efeeea);
        color: var(--fw-ink, #131416);
        border: 2px solid var(--fw-ink-2, #3e3d39);
      }
      /* Signal: the move's format or play. The only hue in Compose. */
      .node.drafted.s4 {
        background: var(--sig-4, #1b4a10);
        color: var(--sig-4-ink, #fff);
        border-color: var(--fw-sunk, #fafaf8);
      }
      .node.drafted.s3 {
        background: var(--sig-3, #386f1b);
        color: var(--sig-3-ink, #fff);
        border-color: var(--fw-sunk, #fafaf8);
      }
      .node.drafted.s2 {
        background: var(--sig-2, #5a9322);
        color: var(--sig-2-ink, #131416);
        border-color: var(--fw-sunk, #fafaf8);
      }
      .node.drafted.s1 {
        background: var(--sig-1, #86b52a);
        color: var(--sig-1-ink, #131416);
        border-color: var(--fw-sunk, #fafaf8);
      }
      .node.s4:not(.drafted) {
        border-color: var(--sig-4, #1b4a10);
      }
      .node.s3:not(.drafted) {
        border-color: var(--sig-3, #386f1b);
      }
      .node.s2:not(.drafted) {
        border-color: var(--sig-2, #5a9322);
      }
      .node.s1:not(.drafted) {
        border-color: var(--sig-1, #86b52a);
      }
      .sigwrap {
        display: inline-flex;
        align-items: center;
        margin-right: 6px;
        padding: 2px;
        border-radius: 50%;
        background: var(--fw-panel, #fff);
        vertical-align: -2px;
      }
      .fmtsig {
        display: flex;
        align-items: center;
        gap: 6px;
        font-size: 12px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .node.on {
        width: 48px;
        height: 48px;
        box-shadow:
          0 0 0 3px var(--fw-sunk, #fafaf8),
          0 0 0 5px var(--fw-ring, #131416);
      }
      .nlabel {
        font-size: 12px;
        text-align: center;
      }
      .nlabel.on {
        font-weight: 600;
      }
      .nwhen {
        font: 10px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .work {
        display: flex;
        flex-wrap: wrap;
        align-items: flex-start;
        border-top: 1px solid var(--fw-line, #deddd7);
      }
      .voice {
        flex: 1 1 280px;
        max-width: 100%;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 18px;
        padding: 22px 20px;
        box-sizing: border-box;
      }
      .group {
        display: flex;
        flex-direction: column;
        gap: 10px;
      }
      .axis {
        display: flex;
        flex-direction: column;
        gap: 6px;
      }
      .axis-head {
        display: flex;
        justify-content: space-between;
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .axis-head b {
        color: var(--fw-ink, #131416);
      }
      .steps {
        display: grid;
        grid-template-columns: repeat(5, minmax(0, 1fr));
        gap: 4px;
      }
      .step {
        height: 36px;
        border-radius: 8px;
        border: 1px solid var(--fw-line, #deddd7);
        background: transparent;
        color: var(--fw-muted, #5f5d57);
        font: 500 13px var(--fw-mono, monospace);
        cursor: pointer;
      }
      .step.below {
        background: var(--fw-panel-2, #efeeea);
        color: var(--fw-ink-2, #3e3d39);
      }
      .step.on {
        background: var(--fw-ink, #131416);
        border-color: var(--fw-ink, #131416);
        color: var(--fw-paper, #f4f4f1);
      }
      .do {
        font-size: 12px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .basis {
        margin: 0;
        padding: 12px 14px;
        border-radius: 12px;
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .parts {
        flex: 999 1 440px;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 20px;
        padding: 22px 24px;
        box-sizing: border-box;
        border-left: 1px solid var(--fw-line, #deddd7);
        border-right: 1px solid var(--fw-line, #deddd7);
      }
      .sent-wrap {
        display: flex;
        flex-direction: column;
        gap: 6px;
      }
      .sentence {
        margin: 0;
        display: flex;
        flex-direction: column;
        align-items: flex-start;
        gap: 6px;
      }
      .part {
        padding: 2px 6px;
        border-radius: 8px;
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font: 500 21px/1.45 var(--fw-display, sans-serif);
        letter-spacing: -0.01em;
        text-align: left;
        white-space: pre-line;
        cursor: pointer;
      }
      .part.empty {
        color: var(--fw-muted, #5f5d57);
      }
      .part.on {
        background: var(--fw-accent, #131416);
        color: var(--fw-accent-ink, #131416);
        border: 1px solid var(--fw-ring, #131416);
      }
      .part.on.lifting {
        background: transparent;
        outline: 2px dashed var(--fw-ring, #131416);
        outline-offset: 2px;
      }
      .part.ghost {
        background: color-mix(
          in srgb,
          var(--fw-accent, #131416) 35%,
          transparent
        );
      }
      .part.other {
        opacity: 0.7;
        border-color: var(--fw-warn-line, #c9c8c1);
        background: repeating-linear-gradient(
          45deg,
          color-mix(in srgb, var(--fw-warn-dot, #8a877f) 16%, transparent) 0 3px,
          transparent 3px 8px
        );
      }
      .hint {
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .hint.go {
        color: var(--fw-accent-text, #131416);
        font-weight: 600;
      }
      .hint.warn {
        color: var(--fw-warn-text, #3e3d39);
        font-weight: 600;
      }
      .opts {
        display: flex;
        flex-direction: column;
        gap: 10px;
        padding: 18px;
        border-radius: 16px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .opts-head {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        align-items: baseline;
        gap: 4px 12px;
      }
      .opts-head span {
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .opt {
        position: relative;
        display: flex;
        align-items: center;
        gap: 12px;
        width: 100%;
        min-height: 48px;
        padding: 10px 14px;
        border-radius: 12px;
        border: 1px solid var(--fw-line, #deddd7);
        background: transparent;
        color: var(--fw-ink, #131416);
        font: inherit;
        text-align: left;
        cursor: grab;
        touch-action: pan-y;
      }
      .opt.on {
        background: var(--fw-panel-2, #efeeea);
        border-color: var(--fw-ink, #131416);
      }
      .opt.lifted {
        z-index: 10;
        background: var(--fw-panel, #fff);
        cursor: grabbing;
        pointer-events: none;
        box-shadow:
          0 24px 50px rgb(0 0 0 / 0.3),
          0 0 0 2px var(--fw-ring, #131416);
      }
      .opt.dim {
        opacity: 0.55;
      }
      .grip {
        flex: none;
        width: 8px;
        height: 14px;
        background: radial-gradient(
            circle,
            var(--fw-muted, #5f5d57) 1.1px,
            transparent 1.3px
          )
          0 0 / 4px 4px;
        opacity: 0.6;
      }
      .otext {
        flex: 1;
        font-size: 15px;
        white-space: pre-line;
      }
      .otext.leave {
        color: var(--fw-muted, #5f5d57);
        font-style: italic;
      }
      .bars {
        flex: none;
        display: flex;
        gap: 3px;
      }
      .bars i {
        width: 6px;
        height: 14px;
        border-radius: 2px;
        background: var(--fw-track, #e6e5e0);
      }
      .bars i.full {
        background: var(--fw-ink, #131416);
      }
      .blanks {
        display: flex;
        flex-direction: column;
        gap: 10px;
        padding: 18px;
        border-radius: 16px;
        border: 1px solid var(--fw-warn-line, #c9c8c1);
        background: var(--fw-warn-bg, #efeeea);
        color: var(--fw-warn-text, #3e3d39);
      }
      .blank-grid {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(220px, 100%), 1fr));
        gap: 10px;
      }
      .blank-grid label {
        display: flex;
        flex-direction: column;
        gap: 4px;
        font-size: 12px;
      }
      .blank-grid input {
        height: 40px;
        box-sizing: border-box;
        padding: 0 12px;
        border-radius: 10px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font: 15px var(--fw-sans, sans-serif);
      }
      .preview {
        flex: 1 1 340px;
        max-width: 100%;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 16px;
        padding: 22px 20px;
        box-sizing: border-box;
        background: var(--fw-sunk, #fafaf8);
      }
      .xpost {
        display: flex;
        gap: 12px;
        padding: 16px;
        border-radius: 16px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .av {
        flex: none;
        width: 40px;
        height: 40px;
        border-radius: 50%;
        display: flex;
        align-items: center;
        justify-content: center;
        background: var(--fw-ink, #131416);
        color: var(--fw-paper, #f4f4f1);
        font-weight: 600;
        font-size: 14px;
      }
      .xbody {
        flex: 1;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 6px;
      }
      .who {
        font-size: 14px;
      }
      .who span {
        color: var(--fw-muted, #5f5d57);
      }
      .xtext {
        white-space: pre-line;
        font-size: 16px;
        line-height: 1.5;
        overflow-wrap: anywhere;
      }
      .xmedia {
        border-radius: 14px;
        overflow: hidden;
        border: 1px solid var(--fw-line, #deddd7);
      }
      .onfile {
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .onfile span {
        display: block;
        margin-top: 6px;
        white-space: pre-line;
        color: var(--fw-ink-2, #3e3d39);
      }
      .box {
        display: flex;
        flex-direction: column;
        gap: 10px;
        padding: 16px;
        border-radius: 16px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .box-head {
        display: flex;
        justify-content: space-between;
        align-items: baseline;
      }
      .spec {
        font: 12px var(--fw-mono, monospace);
        color: var(--fw-ink-2, #3e3d39);
      }
      .meter {
        display: grid;
        grid-template-columns: 64px 1fr 28px;
        gap: 10px;
        align-items: center;
      }
      .rail {
        position: relative;
        height: 14px;
      }
      .rail i {
        position: absolute;
      }
      .rail .line {
        left: 0;
        right: 0;
        top: 6px;
        height: 2px;
        background: var(--fw-track, #e6e5e0);
      }
      .rail .ring {
        top: 0;
        width: 14px;
        height: 14px;
        margin-left: -7px;
        box-sizing: border-box;
        border-radius: 50%;
        border: 2px solid var(--fw-ink, #131416);
      }
      .rail .dot {
        top: 3px;
        width: 8px;
        height: 8px;
        margin-left: -4px;
        border-radius: 50%;
        box-sizing: border-box;
        background: var(--fw-panel, #fff);
        border: 1.5px solid var(--fw-ink-2, #3e3d39);
      }
      .rail .dot.near {
        background: var(--fw-ink, #131416);
        border-color: var(--fw-ink, #131416);
      }
      .num {
        font: 12px var(--fw-mono, monospace);
        color: var(--fw-ink-2, #3e3d39);
      }
      .checks {
        margin: 0;
        padding: 0;
        list-style: none;
        display: flex;
        flex-direction: column;
        gap: 6px;
        font-size: 13px;
      }
      .checks li {
        display: flex;
        gap: 8px;
      }
      .checks span {
        width: 14px;
        font-weight: 700;
      }
      .checks .ok span {
        color: var(--fw-good, #131416);
      }
      .checks .warn span {
        color: var(--fw-warn-text, #3e3d39);
      }
      .actions {
        display: flex;
        flex-wrap: wrap;
        gap: 8px;
      }
      .sent {
        padding: 12px 14px;
        border-radius: 12px;
        border: 1px solid var(--fw-ring, #131416);
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
      @container (max-width: 900px) {
        .chips {
          margin-left: 0;
        }
        .voice,
        .parts,
        .preview {
          padding: 18px 2px;
        }
        .preview {
          padding: 18px 12px;
        }
        .parts {
          border: 0;
          border-top: 1px solid var(--fw-line, #deddd7);
          border-bottom: 1px solid var(--fw-line, #deddd7);
        }
        .part {
          font-size: 18px;
        }
      }
    </style>
  </template>
}
