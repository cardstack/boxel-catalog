// Daily: launch something every day. Today's morning show, the clips cut from it, the week of
// launches (drag a launch onto another day to swap them), what shipped and hasn't been said yet,
// and where each kind of launch goes.
import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { htmlSafe } from '@ember/template';
import { modifier } from 'ember-modifier';
import { operations } from '@cardstack/base/operations';
import { Button } from '@cardstack/pretui/components/button';
import { SegmentedControl } from '@cardstack/pretui/components/segmented-control';
import { FilterChips } from '@cardstack/pretui/components/filter-chips';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import { motion, LayoutGroup, spring } from 'glimmer-motion';
import * as Plot from '../kit/plot/index';
import {
  LaunchTile,
  dayParts,
  type Launch,
  type Shipped,
  type MorningShow,
  type ShowClip,
} from '../launch';
import type { Account } from '../network';
import type { PostDraft } from '../plan';
import type { SectionSignature } from './context';
import { dayKey } from '../shared';

const DAY_NAMES = [
  'Sunday',
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
];
const SHORT_DOW = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const SEG_TAG: Record<string, string> = {
  X: 'X',
  Shipped: 'SHIPPED',
  Mind: 'MIND',
};
const UNDO_LIMIT = 50;
const SETTLE_MS = 8000;

function scrollParent(el: Element | null): Element | null {
  for (let p = el?.parentElement; p; p = p.parentElement) {
    let o = getComputedStyle(p).overflowY;
    if ((o === 'auto' || o === 'scroll') && p.scrollHeight > p.clientHeight)
      return p;
  }
  return document.scrollingElement;
}

/** 'YYYY-MM-DD' ± n days, as a calendar day. */
function addDays(key: string, n: number) {
  let [y, m, d] = key.split('-').map(Number);
  return new Date(Date.UTC(y, m - 1, d + n)).toISOString().slice(0, 10);
}
function weekday(key: string) {
  let [y, m, d] = key.split('-').map(Number);
  return new Date(Date.UTC(y, m - 1, d)).getUTCDay();
}
function mondayOf(key: string) {
  return addDays(key, -((weekday(key) + 6) % 7));
}
/** "Wed Oct 14" */
function dayLabel(key: string) {
  let p = dayParts(key);
  if (!p.dom) return key;
  return `${SHORT_DOW[weekday(key)]} ${p.mon.charAt(0)}${p.mon.slice(1).toLowerCase()} ${p.dom}`;
}
/** The realm a card lives in, from its id: …/flywheel-dev/MorningShow/x → …/flywheel-dev/ */
function realmOf(id: string | undefined) {
  let s = String(id ?? '');
  let i = s.lastIndexOf('/', s.lastIndexOf('/') - 1);
  return i > 0 ? s.slice(0, i + 1) : '';
}

const INK = 'var(--fw-ink, #131416)';
const STRONG = 'var(--fw-line-strong, #c9c8c1)';
const PLOT_STYLE =
  'background: transparent; overflow: visible; color: var(--fw-muted, #5f5d57); font: 11px var(--fw-mono, monospace);';

interface WeekBar {
  label: string;
  n: number;
  top: boolean;
  current: boolean;
}
// Weekly bars with the count above each, all grey: a count of what shipped isn't a signal rating.
// This (unfinished) week is dimmed.
const weekBars = modifier((el: HTMLElement, [rows]: [WeekBar[]]) => {
  let draw = () => {
    let width = el.clientWidth;
    if (!width) return;
    let max = Math.max(1, ...rows.map((r) => r.n));
    el.replaceChildren(
      Plot.plot({
        width,
        height: 180,
        marginTop: 22,
        marginBottom: 26,
        marginLeft: 0,
        marginRight: 0,
        x: {
          domain: rows.map((r) => r.label),
          padding: 0.12,
          label: null,
          tickSize: 0,
          tickPadding: 10,
        },
        y: { domain: [0, max], axis: null },
        style: PLOT_STYLE,
        marks: [
          // Constant fills per group: a CSS variable can't go through Plot's colour scale.
          ...[true, false].map((current) =>
            Plot.barY(
              rows.filter((r) => r.current === current),
              {
                x: 'label',
                y: 'n',
                fill: STRONG,
                fillOpacity: current ? 0.55 : 1,
                rx: 4,
              },
            ),
          ),
          Plot.text(rows, {
            x: 'label',
            y: 'n',
            text: (d: WeekBar) => String(d.n),
            dy: -9,
            fill: INK,
            fontSize: 12,
          }),
        ],
      }),
    );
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
});

// Pointer drag needs the press, not the release, so it binds pointerdown itself.
const onPress = modifier((el: HTMLElement, [handler]: [(e: Event) => void]) => {
  el.addEventListener('pointerdown', handler);
  return () => el.removeEventListener('pointerdown', handler);
});

// Puts focus back on a launch after a swap re-creates its tile in the new slot.
const focusIf = modifier((el: HTMLElement, [yes]: [boolean]) => {
  if (yes) el.focus({ preventScroll: true });
});

interface Drag {
  day: string;
  sx: number;
  sy: number;
  dx: number;
  dy: number;
  moved: boolean;
  over: string | null;
}
interface Move {
  a: string;
  b: string | null;
  from: string;
  to: string;
}

export class DailySection extends Component<SectionSignature> {
  @tracked selDay: string | null = null;
  @tracked dayOverride: Record<string, string> = {};
  @tracked history: Move[] = [];
  @tracked drag: Drag | null = null;
  @tracked kb: { from: string; over: string } | null = null;
  @tracked focusId: string | null = null;
  @tracked filter = 'All';
  @tracked drafted: Record<string, boolean> = {};
  @tracked visOverride: string | null = null;
  /** A shipped item being dragged (pointer) or carried (keyboard) onto a day. */
  @tracked invDrag: {
    s: Shipped;
    sx: number;
    sy: number;
    dx: number;
    dy: number;
    moved: boolean;
    over: string | null;
  } | null = null;
  @tracked invKb: { s: Shipped; over: string } | null = null;
  @tracked launching: Record<string, boolean> = {};
  suppressClick = false;

  get fw() {
    return this.args.fw;
  }

  // ── time ─────────────────────────────────────────────────────────────────
  get today() {
    return dayKey(this.fw.now);
  }
  get todayLabel() {
    let p = dayParts(this.today);
    return `${DAY_NAMES[weekday(this.today)].toUpperCase()} · ${p.mon} ${p.dom}`;
  }
  get days() {
    let mon = mondayOf(this.today);
    return [0, 1, 2, 3, 4, 5, 6].map((i) => addDays(mon, i));
  }
  isLocked = (day: string) => day < this.today;

  // ── hero ─────────────────────────────────────────────────────────────────
  get stats() {
    let s = this.triaged;
    let said = s.filter((x) => x.status === 'Said').length;
    return {
      since: s.filter((x) => (x.shippedOn ?? '') >= '2026-09-01').length,
      ready: s.filter((x) => (x.status ?? 'Ready') === 'Ready').length,
      said,
      saidNone: said === 0,
    };
  }

  // ── today's rundown ─────────────────────────────────────────────────────
  get show(): MorningShow | null {
    return (
      this.fw.shows.find((s) => s.day === this.today) ??
      this.fw.shows[0] ??
      null
    );
  }
  // Without a show for today the latest one is on screen, and says which day it is.
  get showTitle() {
    let day = this.show?.day;
    if (day === this.today) return 'Today’s rundown';
    if (!day) return 'Latest rundown';
    let p = dayParts(day);
    return `Rundown for ${p.mon.charAt(0)}${p.mon.slice(1).toLowerCase()} ${p.dom}`;
  }
  get showHead() {
    return [
      'The morning show',
      this.show?.slot ?? '',
      'YouTube, private by default',
    ]
      .filter(Boolean)
      .join(' · ');
  }
  get segments() {
    let segs = (this.show?.segments ?? []).filter(Boolean);
    return segs.map((s, i) => {
      let src = String(s.source ?? '');
      let goes = /pulse/i.test(src)
        ? 'pulse'
        : /ramble/i.test(src)
          ? 'ramble'
          : null;
      return {
        s,
        head: `${i + 1}/${segs.length} · ${s.span ?? ''}`,
        src,
        goes,
        open: /ramble|open floor/i.test(src),
      };
    });
  }
  get visibility() {
    return this.visOverride ?? this.show?.visibility ?? 'Private';
  }
  visOptions = [
    { value: 'Private', label: 'Private' },
    { value: 'Public', label: 'Public' },
  ];
  setVis = (v: string) => {
    let s = this.show;
    if (!s || v === this.visibility) return;
    let prev = this.visOverride;
    this.visOverride = v;
    this.fw.run(
      'show-vis',
      async () => {
        try {
          await operations(s).setVisibility({ visibility: v });
          setTimeout(() => {
            if (this.visOverride === v) this.visOverride = null;
          }, SETTLE_MS);
        } catch (e) {
          this.visOverride = prev;
          throw e;
        }
      },
      v === 'Public'
        ? 'The show is set to go out public on YouTube.'
        : 'The show stays private on YouTube.',
    );
  };
  record = () => {
    this.fw.notify(
      'Nothing records from Flywheel: there is no video capture here. Record the show on YouTube; the clips below are a sample of what a transcribed show yields.',
    );
  };

  // ── clips → posts ───────────────────────────────────────────────────────
  clipKey = (c: ShowClip) =>
    `Clip ${c.start}–${c.end} · ${this.show?.title ?? 'Morning show'}`;
  get clips() {
    return ((this.show?.clips ?? []) as ShowClip[])
      .filter(Boolean)
      .map((c, i) => {
        let key = this.clipKey(c);
        let draft: PostDraft | null =
          this.fw.drafts.find((d) => d.mediaNote === key) ??
          ((c.draft as PostDraft | undefined) || null);
        return {
          c,
          i,
          tag:
            SEG_TAG[c.segment ?? ''] ?? String(c.segment ?? '').toUpperCase(),
          tagClass: `tag-${String(c.segment ?? 'x').toLowerCase()}`,
          ts: `${c.start}–${c.end}`,
          chips: (c.channels ?? []).filter(Boolean),
          draft,
          drafting: !!draft || !!this.drafted[key],
          busyKey: `clip-${i}`,
        };
      });
  }
  accountFor = (target: string | null | undefined) => {
    let handles = [...String(target ?? '').matchAll(/@(\w+)/g)].map((m) =>
      m[1].toLowerCase(),
    );
    for (let h of handles) {
      let a = this.fw.accounts.find(
        (x: Account) => String(x.handle ?? '').toLowerCase() === h,
      );
      if (a) return a.id;
    }
    return `${realmOf(this.show?.id)}Account/christse`;
  };
  draftClip = (i: number) => {
    let s = this.show;
    let c = ((s?.clips ?? []) as ShowClip[])[i];
    if (!s || !c) return;
    let key = this.clipKey(c);
    let single = c.segment === 'Mind' || (c.channels ?? []).includes('Roundup');
    let payload = {
      title: `Clip ${c.start}: ${c.target ?? c.quote}`,
      text: `“${c.quote}”\n\n[[fill: ${single ? 'the post around this line' : 'attach the clip'}, ${c.start}–${c.end} of ${s.title}]]`,
      shape: single ? 'Single' : 'Video',
      scheduledFor: null,
      mediaNote: key,
      move: null,
      rationale: `Cut from ${s.title}, ${c.start}–${c.end} (${SEG_TAG[c.segment ?? ''] ?? c.segment} third). Plan: ${c.target}. Channels: ${(c.channels ?? []).join(', ')}.`,
      account: this.accountFor(c.target),
      at: null,
    };
    this.drafted = { ...this.drafted, [key]: true };
    this.fw.run(
      `clip-${i}`,
      async () => {
        try {
          await this.fw.appOps.atomic((b: any) => [b.proposeDraft(payload)]);
        } catch (e) {
          let d = { ...this.drafted };
          delete d[key];
          this.drafted = d;
          throw e;
        }
      },
      'Drafted. It waits in Studio for a person to approve it; nothing posts from here.',
    );
  };

  // ── the week ────────────────────────────────────────────────────────────
  dayOf = (l: Launch) => this.dayOverride[l.id] ?? l.day ?? '';
  launchOn = (day: string): Launch | null =>
    this.fw.launches.find((l) => this.dayOf(l) === day) ?? null;
  get current() {
    return this.selDay ?? this.today;
  }
  get liftedFrom() {
    return this.drag?.moved ? this.drag.day : (this.kb?.from ?? null);
  }
  get hoverDay() {
    return this.drag?.moved ? this.drag.over : (this.kb?.over ?? null);
  }
  get invLifted() {
    return this.invDrag?.moved ? this.invDrag.s : (this.invKb?.s ?? null);
  }
  get invOver() {
    return this.invDrag?.moved ? this.invDrag.over : (this.invKb?.over ?? null);
  }
  get week() {
    let inv = !!this.invLifted;
    let src = inv ? null : this.liftedFrom;
    let over = inv ? this.invOver : this.hoverDay;
    let d = this.drag;
    return this.days.map((day) => {
      let launch = this.launchOn(day);
      let locked = this.isLocked(day);
      let isSrc = src === day;
      let isOver = (!!src || inv) && over === day && !locked && !isSrc;
      let lifting = (!!src || inv) && !isSrc;
      let badge = '';
      let badgeKind = 'warn';
      if (isOver) {
        badge = inv ? '↓ DROP HERE' : launch ? '⇄ SWAP' : '↓ MOVE HERE';
        badgeKind = 'drop';
      } else if ((src || inv) && locked) badge = '⚠ LOCKED';
      else if (launch?.needsClip && launch.status !== 'Launched')
        badge = '⚠ NEEDS A CLIP';
      let dragging = !!d?.moved && d.day === day;
      let p = dayParts(day);
      return {
        day,
        key: `${day}:${launch?.id ?? 'empty'}`,
        launch,
        locked,
        cls: [
          'tile-btn',
          this.current === day && !src && !inv ? 'is-sel' : '',
          isSrc ? 'is-src' : '',
          isOver ? 'is-over' : '',
          lifting && !locked && !isOver ? 'is-target' : '',
          lifting && locked ? 'is-locked' : '',
          dragging ? 'is-dragging' : '',
        ].join(' '),
        style: htmlSafe(
          dragging && d
            ? `transform: translate(${d.dx}px, ${d.dy}px) scale(1.04)`
            : '',
        ),
        badge,
        badgeKind,
        aria: launch
          ? `${dayLabel(day)}: ${launch.title}.${locked ? ' Already out; locked.' : ' Drag to another day, or press Space to pick up.'}`
          : `${dayLabel(day)}: nothing planned.`,
        empty: `${p.dow} ${p.dom}`,
        focus: !!launch && launch.id === this.focusId,
      };
    });
  }
  get selLaunch() {
    return this.launchOn(this.current) ?? this.launchOn(this.today);
  }
  get hint() {
    let s = this.invLifted;
    if (s) {
      let over = this.invOver;
      if (!over)
        return {
          text: `Pick a day for “${s.title}”. Days light up where it can land.`,
          cls: 'ok',
        };
      if (this.isLocked(over))
        return {
          text: `⚠ ${dayLabel(over)} already went out. Pick a day from today on.`,
          cls: 'locked',
        };
      let tgt = this.launchOn(over);
      return {
        text: `Drop on ${dayLabel(over)}${tgt ? ` · “${tgt.title}” goes back to Shipped` : ''}`,
        cls: 'ok',
      };
    }
    let src = this.liftedFrom;
    let over = this.hoverDay;
    if (src) {
      if (!over)
        return {
          text: 'Pick a day. Days light up where it can land.',
          cls: 'ok',
        };
      if (this.isLocked(over))
        return {
          text: `⚠ ${dayLabel(over)} already went out. Pick a day from today on.`,
          cls: 'locked',
        };
      if (over === src)
        return {
          text: 'That’s where it already is. ← → choose a day, Esc cancels.',
          cls: 'rest',
        };
      let tgt = this.launchOn(over);
      return {
        text: `Drop on ${dayLabel(over)}${tgt ? ` · swaps with “${tgt.title}”` : ''}`,
        cls: 'ok',
      };
    }
    return {
      text: 'Drag a launch to another day to swap them, or drag anything from Shipped onto a day. Keyboard: Space picks up, ← → choose a day, Enter drops.',
      cls: 'rest',
    };
  }
  get moves() {
    return this.history.length;
  }
  get cantUndo() {
    return this.history.length === 0 || this.fw.isBusy('swap');
  }
  swapSpring = spring({ stiffness: 360, damping: 34 });

  swap = (from: string, to: string) => {
    let a = this.launchOn(from);
    if (!a || from === to || this.isLocked(to) || this.isLocked(from)) return;
    this.apply(a, this.launchOn(to), from, to, true);
  };
  apply(
    a: Launch,
    b: Launch | null,
    from: string,
    to: string,
    record: boolean,
  ) {
    let prev = this.dayOverride;
    let prevHistory = this.history;
    let next: Record<string, string> = { ...prev, [a.id]: to };
    if (b) next[b.id] = from;
    this.dayOverride = next;
    if (record)
      this.history = [
        ...prevHistory,
        { a: a.id, b: b?.id ?? null, from, to },
      ].slice(-UNDO_LIMIT);
    this.selDay = to;
    this.focusId = a.id;
    let done = b
      ? `Swapped: “${a.title}” goes out ${dayLabel(to)}, “${b.title}” ${dayLabel(from)}.`
      : `Moved “${a.title}” to ${dayLabel(to)}.`;
    this.fw.run(
      'swap',
      async () => {
        try {
          await operations(a).atomic((bb: any) =>
            b
              ? [bb.moveTo({ day: to }), bb.on(b).moveTo({ day: from })]
              : [bb.moveTo({ day: to })],
          );
          setTimeout(() => this.settle(next), SETTLE_MS);
        } catch (e) {
          this.dayOverride = prev;
          if (record) this.history = prevHistory;
          throw e;
        }
      },
      done,
    );
  }
  /** Drop the optimistic days once the live data has had time to catch up with them. */
  settle(set: Record<string, string>) {
    let o = { ...this.dayOverride };
    let changed = false;
    for (let [id, day] of Object.entries(set)) {
      if (o[id] === day) {
        delete o[id];
        changed = true;
      }
    }
    if (changed) this.dayOverride = o;
  }
  undo = () => {
    let h = this.history[this.history.length - 1];
    if (!h) return;
    let a = this.fw.launches.find((l) => l.id === h.a);
    if (!a) return;
    let b = h.b ? (this.fw.launches.find((l) => l.id === h.b) ?? null) : null;
    this.history = this.history.slice(0, -1);
    this.apply(a, b, h.to, h.from, false);
  };

  // pointer
  down = (day: string, ev: Event) => {
    let e = ev as PointerEvent;
    this.suppressClick = false;
    if (e.button !== 0 || this.isLocked(day) || !this.launchOn(day)) return;
    try {
      (e.currentTarget as Element).setPointerCapture(e.pointerId);
    } catch {
      // capture is a nicety
    }
    this.kb = null;
    this.drag = {
      day,
      sx: e.clientX,
      sy: e.clientY,
      dx: 0,
      dy: 0,
      moved: false,
      over: null,
    };
  };
  move = (ev: Event) => {
    let e = ev as PointerEvent;
    let d = this.drag;
    if (!d) return;
    let dx = e.clientX - d.sx;
    let dy = e.clientY - d.sy;
    let moved = d.moved || Math.hypot(dx, dy) > 4;
    if (!moved) return;
    // The lifted tile is under the pointer itself, so look through it for a day.
    let over: string | null = null;
    for (let el of document.elementsFromPoint(e.clientX, e.clientY)) {
      let day = el.closest?.('[data-drop]')?.getAttribute('data-drop');
      if (day && day !== d.day) {
        over = day;
        break;
      }
    }
    this.drag = { ...d, dx, dy, moved, over };
  };
  up = () => {
    let d = this.drag;
    if (!d) return;
    this.drag = null;
    if (!d.moved) return;
    this.suppressClick = true;
    if (d.over && d.over !== d.day) this.swap(d.day, d.over);
  };
  cancelDrag = () => {
    this.drag = null;
  };
  pick = (day: string) => {
    if (this.suppressClick) {
      this.suppressClick = false;
      return;
    }
    if (this.kb) return;
    this.selDay = day;
  };
  // keyboard: Space/Enter picks up and drops, arrows choose a day, Esc cancels
  key = (day: string, ev: Event) => {
    let e = ev as KeyboardEvent;
    let k = this.kb;
    if (e.key === ' ' || e.key === 'Enter') {
      e.preventDefault();
      if (!k) {
        this.selDay = day;
        if (!this.isLocked(day) && this.launchOn(day))
          this.kb = { from: day, over: day };
        return;
      }
      this.kb = null;
      if (k.over !== k.from) this.swap(k.from, k.over);
      return;
    }
    if (!k) return;
    if (e.key === 'Escape') {
      e.preventDefault();
      e.stopPropagation();
      this.kb = null;
      return;
    }
    if (e.key === 'ArrowLeft' || e.key === 'ArrowRight') {
      e.preventDefault();
      let i = this.days.indexOf(k.over);
      let j = Math.max(
        0,
        Math.min(this.days.length - 1, i + (e.key === 'ArrowLeft' ? -1 : 1)),
      );
      this.kb = { ...k, over: this.days[j] };
    }
  };

  // ── shipped onto a day ──────────────────────────────────────────────────
  /** Drop a shipped item on a day: it becomes that day's launch; the launch already there goes back to Shipped. */
  launchShipped = (s: Shipped, day: string) => {
    if (this.isLocked(day)) return;
    let bumped = this.launchOn(day);
    this.launching = { ...this.launching, [s.id]: true };
    this.selDay = day;
    this.fw.run(
      'launch-shipped',
      async () => {
        try {
          await this.fw.appOps.atomic((b: any) => {
            let ops: any[] = [];
            if (bumped) ops.push(b.on(bumped).bench({}));
            ops.push(
              b.launchShipped({
                shipped: s.id,
                day,
                title: s.title ?? 'Launch',
                kind: s.kind ?? null,
                tier: s.tier ?? null,
              }),
            );
            return ops;
          });
        } finally {
          setTimeout(() => {
            let o = { ...this.launching };
            delete o[s.id];
            this.launching = o;
          }, SETTLE_MS);
        }
      },
      `“${s.title}” launches ${dayLabel(day)}.${bumped ? ` “${bumped.title}” went back to Shipped.` : ''}`,
    );
  };
  invDown = (s: Shipped, ev: Event) => {
    let e = ev as PointerEvent;
    this.suppressClick = false;
    if (e.button !== 0) return;
    try {
      (e.currentTarget as Element).setPointerCapture(e.pointerId);
    } catch {
      // capture is a nicety
    }
    this.invKb = null;
    this.invDrag = {
      s,
      sx: e.clientX,
      sy: e.clientY,
      dx: 0,
      dy: 0,
      moved: false,
      over: null,
    };
    this.lastPt = { x: e.clientX, y: e.clientY };
    this.scroller = scrollParent(e.currentTarget as Element);
    this.scrollStart = this.scroller?.scrollTop ?? 0;
  };
  // The week sits above the fold of the Shipped list: scroll while the pointer rests near an edge.
  lastPt = { x: 0, y: 0 };
  scroller: Element | null = null;
  scrollStart = 0;
  autoScroll: number | null = null;
  startAutoScroll() {
    if (this.autoScroll != null) return;
    let tick = () => {
      let el = this.scroller;
      if (!this.invDrag || !el) {
        this.autoScroll = null;
        return;
      }
      let r = el.getBoundingClientRect();
      let edge = 90;
      let v =
        this.lastPt.y < r.top + edge
          ? -(r.top + edge - this.lastPt.y) / 4
          : this.lastPt.y > r.bottom - edge
            ? (this.lastPt.y - (r.bottom - edge)) / 4
            : 0;
      if (v) {
        el.scrollTop += v;
        this.trackInv(this.lastPt.x, this.lastPt.y);
      }

      this.autoScroll = requestAnimationFrame(tick);
    };

    this.autoScroll = requestAnimationFrame(tick);
  }
  trackInv(x: number, y: number) {
    let d = this.invDrag;
    if (!d) return;
    // Scrolling moves the row with the page; keep it under the pointer.
    let scrolled = (this.scroller?.scrollTop ?? 0) - this.scrollStart;
    let dx = x - d.sx;
    let dy = y - d.sy + scrolled;
    let moved = d.moved || Math.hypot(dx, dy) > 4;
    if (!moved) return;
    let over: string | null = null;
    for (let el of document.elementsFromPoint(x, y)) {
      let day = el.closest?.('[data-drop]')?.getAttribute('data-drop');
      if (day) {
        over = day;
        break;
      }
    }
    this.invDrag = { ...d, dx, dy, moved, over };
    if (moved) this.startAutoScroll();
  }
  invMove = (ev: Event) => {
    let e = ev as PointerEvent;
    if (!this.invDrag) return;
    this.lastPt = { x: e.clientX, y: e.clientY };
    this.trackInv(e.clientX, e.clientY);
  };
  invUp = () => {
    let d = this.invDrag;
    if (!d) return;
    this.invDrag = null;
    if (!d.moved) return;
    this.suppressClick = true;
    if (d.over) this.launchShipped(d.s, d.over);
  };
  invCancel = () => {
    this.invDrag = null;
  };
  invClick = (s: Shipped, e: Event) => {
    if (this.suppressClick) {
      this.suppressClick = false;
      return;
    }
    if (this.invKb) return;
    this.fw.open(s, e);
  };
  invKey = (s: Shipped, ev: Event) => {
    let e = ev as KeyboardEvent;
    let k = this.invKb;
    if (e.key === ' ' || (e.key === 'Enter' && k)) {
      e.preventDefault();
      if (!k) {
        this.invKb = {
          s,
          over: this.days.find((d) => !this.isLocked(d)) ?? this.days[0],
        };
        return;
      }
      this.invKb = null;
      this.launchShipped(k.s, k.over);
      return;
    }
    if (!k) return;
    if (e.key === 'Escape') {
      e.preventDefault();
      e.stopPropagation();
      this.invKb = null;
      return;
    }
    if (e.key === 'ArrowLeft' || e.key === 'ArrowRight') {
      e.preventDefault();
      let i = this.days.indexOf(k.over);
      let j = Math.max(
        0,
        Math.min(this.days.length - 1, i + (e.key === 'ArrowLeft' ? -1 : 1)),
      );
      this.invKb = { ...k, over: this.days[j] };
    }
  };
  invStyle = (s: Shipped) => {
    let d = this.invDrag;
    return htmlSafe(
      d?.moved && d.s.id === s.id
        ? `transform: translate(${d.dx}px, ${d.dy}px) scale(1.03)`
        : '',
    );
  };
  invCls = (s: Shipped) => {
    let d = this.invDrag;
    let k = this.invKb;
    return `inv-row${(d?.moved && d.s.id === s.id) || k?.s.id === s.id ? ' is-lifted' : ''}`;
  };
  invAria = (s: Shipped) =>
    `${s.title}. Drag onto a day to launch it, or press Space, choose a day with the arrow keys, and Enter. Enter alone opens it.`;

  // ── shipped, not yet said ───────────────────────────────────────────────
  /** Shipped items a person or Claude has triaged in: the feed's candidates and skipped items stay out. */
  get triaged(): Shipped[] {
    return this.fw.shipped.filter(
      (s) => s.status !== 'Candidate' && s.status !== 'Skipped',
    );
  }
  get candidates() {
    return this.fw.shipped
      .filter((s) => s.status === 'Candidate')
      .sort((a, b) =>
        String(b.shippedOn ?? '').localeCompare(String(a.shippedOn ?? '')),
      );
  }
  triage = (s: Shipped, status: 'Ready' | 'Skipped') =>
    this.fw.run(
      `ship-${s.id}`,
      () => (operations(s) as any).setStatus({ status }),
      status === 'Ready' ? `“${s.title}” is in the shipped list.` : 'Skipped.',
    );
  lt = (a: number, b: number) => a < b;
  shipKey = (s: Shipped) => `ship-${s.id}`;
  get pool(): Shipped[] {
    let taken = new Set<string>();
    for (let l of this.fw.launches) {
      let s = l.shipped as Shipped | undefined;
      if (s?.id && l.day && l.status !== 'Skipped') taken.add(s.id);
    }
    return this.triaged
      .filter(
        (s) => s.status !== 'Said' && !taken.has(s.id) && !this.launching[s.id],
      )
      .sort((a, b) =>
        String(b.shippedOn ?? '').localeCompare(String(a.shippedOn ?? '')),
      );
  }
  get kindOptions() {
    let counts = new Map<string, number>();
    for (let s of this.pool)
      counts.set(s.kind ?? 'Other', (counts.get(s.kind ?? 'Other') ?? 0) + 1);
    return [
      { value: 'All', label: 'All', count: this.pool.length },
      ...[...counts].map(([k, n]) => ({ value: k, label: k, count: n })),
    ];
  }
  setFilter = (v: string) => {
    this.filter = v;
  };
  get inventory() {
    return this.pool.filter(
      (s) => this.filter === 'All' || s.kind === this.filter,
    );
  }
  get bars(): WeekBar[] {
    let cur = mondayOf(this.today);
    let dated = this.triaged.filter(
      (s) =>
        /^\d{4}-\d{2}-\d{2}/.test(s.shippedOn ?? '') &&
        (this.filter === 'All' || s.kind === this.filter),
    );
    let start = addDays(cur, -35);
    for (let s of dated) {
      let m = mondayOf(String(s.shippedOn).slice(0, 10));
      if (m < start) start = m;
    }
    let rows: WeekBar[] = [];
    for (let w = start; w <= cur; w = addDays(w, 7)) {
      let end = addDays(w, 7);
      let p = dayParts(w);
      rows.push({
        label: `${p.mon} ${p.dom}`,
        n: dated.filter(
          (s) => String(s.shippedOn) >= w && String(s.shippedOn) < end,
        ).length,
        top: false,
        current: w === cur,
      });
    }
    let max = Math.max(0, ...rows.map((r) => r.n));
    for (let r of rows) r.top = max > 0 && r.n === max;
    return rows;
  }
  get barsSummary() {
    return `Shipped items per week: ${this.bars.map((b) => `${b.label} ${b.n}`).join(', ')}.`;
  }
  get undated() {
    return this.triaged.filter(
      (s) => !s.shippedOn && (this.filter === 'All' || s.kind === this.filter),
    ).length;
  }

  <template>
    <section class='hero'>
      <div class='hero-l'>
        <span class='eyebrow'>{{this.todayLabel}}</span>
        <h1>Launch something today.</h1>
        <p class='lede'>Every morning starts with one long video: what’s
          happening on X, what shipped in Boxel, what’s on your mind. The day’s
          posts are cut from it.</p>
      </div>
      <dl class='stats'>
        <div><dt>Shipped since Sep 1</dt><dd>{{this.stats.since}}</dd></div>
        <div><dt>Ready to say</dt><dd>{{this.stats.ready}}</dd></div>
        <div><dt>Said via Flywheel</dt><dd
            class={{if this.stats.saidNone 'warn'}}
          >{{this.stats.said}}</dd></div>
      </dl>
    </section>

    {{#if this.show}}
      <section class='rundown'>
        <div class='rd-head'>
          <div class='rd-title'>
            <span class='eyebrow'>{{this.showHead}}</span>
            <h2>{{this.showTitle}}</h2>
          </div>
          <button
            type='button'
            class='show-strip'
            aria-label='Open the morning show'
            {{on 'click' (fn this.fw.open this.show)}}
          >
            {{#let (this.fw.cmp this.show) as |C|}}<C
                @format='embedded'
                @displayContainer={{false}}
              />{{/let}}
          </button>
          <span class='rd-actions'>
            <SegmentedControl
              @options={{this.visOptions}}
              @value={{this.visibility}}
              @onValueChange={{this.setVis}}
              @label='Show visibility'
            />
            <button type='button' class='rec' {{on 'click' this.record}}><span
                class='rec-dot'
                aria-hidden='true'
              ></span>Start recording</button>
          </span>
        </div>
        <div class='segs'>
          {{#each this.segments as |g|}}
            <div class='seg {{if g.open "is-open"}}'>
              <div class='seg-top'>
                <span>{{g.head}}</span>
                {{#if g.goes}}
                  <button
                    type='button'
                    class='src-link'
                    {{on 'click' (fn this.fw.go g.goes)}}
                  >{{g.src}}</button>
                {{else}}
                  <span>{{g.src}}</span>
                {{/if}}
              </div>
              <b>{{g.s.label}}</b>
              {{#if g.open}}
                <ul>{{#each g.s.items as |it|}}<li>{{it}}</li>{{/each}}</ul>
              {{else}}
                <ol>{{#each g.s.items as |it|}}<li>{{it}}</li>{{/each}}</ol>
              {{/if}}
            </div>
          {{/each}}
        </div>
      </section>

      <section class='clips-sec'>
        <div class='sec-head'>
          <h2>From the video to the day’s posts</h2>
          <span class='aside'>Claude reads the transcript, proposes clips, and
            drafts each post with its timestamp as the source.</span>
        </div>
        <ol class='pipe'>
          <li class='solid'><b>Video</b><span>YouTube, private or public</span></li>
          <li class='agent'><b>Transcript + chapters</b><span>three thirds,
              timestamped</span></li>
          <li class='agent'><b>Clips</b><span>20–60 s, one idea each</span></li>
          <li class='agent'><b>Posts</b><span>drafted, sourced to the second</span></li>
          <li class='you'><b>You approve</b><span>nothing posts before that</span></li>
        </ol>
        <div class='clips'>
          {{#each this.clips as |r|}}
            <div class='clip'>
              <span class='tag {{r.tagClass}}'>{{r.tag}}</span>
              <span class='ts'>{{r.ts}}</span>
              <span class='q'><span class='quote'>“{{r.c.quote}}”</span><b>→
                  {{r.c.target}}</b></span>
              <span class='chs'>{{#each r.chips as |h|}}<span
                  >{{h}}</span>{{/each}}</span>
              <span class='act'>
                {{#if r.drafting}}
                  {{#if r.draft}}
                    <button
                      type='button'
                      class='drafting'
                      {{on 'click' (fn this.fw.open r.draft)}}
                    >Drafting ✓</button>
                  {{else}}
                    <span class='drafting'>Drafting ✓</span>
                  {{/if}}
                {{else}}
                  <Button
                    @size='s'
                    @appearance='accent'
                    @tone='primary'
                    @busy={{this.fw.isBusy r.busyKey}}
                    {{on 'click' (fn this.draftClip r.i)}}
                  >Draft it</Button>
                {{/if}}
              </span>
            </div>
          {{else}}
            <p class='quiet pad'>No clips yet. They appear once a recording is
              transcribed.</p>
          {{/each}}
        </div>
        <span class='fine'>Sample rundown output. Clips appear once a recording
          is transcribed. “Draft it” makes a draft for review; nothing posts
          from here.</span>
      </section>
    {{else}}
      <EmptyState
        @title='No morning show today'
        @message='Today’s rundown appears once there is a MorningShow card for today.'
      />
    {{/if}}

    <section class='week-sec'>
      <div class='sec-head'>
        <h2>This week, one launch a day</h2>
        <span class='aside'>Filled from what shipped. The tier decides the
          channels.</span>
      </div>
      <div class='bar'>
        <span
          class='hint {{this.hint.cls}}'
          aria-live='polite'
        >{{this.hint.text}}</span>
        <span class='moves'>{{this.moves}} MOVES</span>
        <Button
          @size='s'
          @appearance='outlined'
          @disabled={{this.cantUndo}}
          {{on 'click' this.undo}}
        >Undo</Button>
      </div>
      <LayoutGroup>
        <div class='week'>
          {{#each this.week key='key' as |d|}}
            <div class='slot' data-drop={{d.day}}>
              {{#if d.launch}}
                <div
                  class='mover'
                  {{motion layoutId=d.launch.id transition=this.swapSpring}}
                >
                  <button
                    type='button'
                    class={{d.cls}}
                    style={{d.style}}
                    aria-label={{d.aria}}
                    {{focusIf d.focus}}
                    {{onPress (fn this.down d.day)}}
                    {{on 'pointermove' this.move}}
                    {{on 'pointerup' this.up}}
                    {{on 'pointercancel' this.cancelDrag}}
                    {{on 'click' (fn this.pick d.day)}}
                    {{on 'keydown' (fn this.key d.day)}}
                  ><LaunchTile @launch={{d.launch}} @day={{d.day}} /></button>
                </div>
              {{else}}
                <div class='empty-day {{if d.locked "is-past"}}'><b
                  >{{d.empty}}</b><span>Nothing planned</span></div>
              {{/if}}
              {{#if d.badge}}<span
                  class='badge b-{{d.badgeKind}}'
                >{{d.badge}}</span>{{/if}}
            </div>
          {{/each}}
        </div>
      </LayoutGroup>
      {{#if this.selLaunch}}
        <div class='detail'>
          <div class='detail-card'>{{#let
              (this.fw.cmp this.selLaunch)
              as |C|
            }}<C @format='embedded' @displayContainer={{false}} />{{/let}}</div>
          <Button
            @size='s'
            @appearance='outlined'
            {{on 'click' (fn this.fw.open this.selLaunch)}}
          >Open the launch</Button>
        </div>
      {{/if}}
    </section>

    {{#if this.candidates.length}}
      <section class='panel feed' aria-label='New from GitHub'>
        <div class='p-head'>
          <h2 class='h3'>New from GitHub ·
            {{this.candidates.length}}
            to triage</h2>
          <p>Merged PRs from the Boxel repos. Keep what someone outside would
            care about; skip internal work. Claude triages these each morning
            too.</p>
        </div>
        <ul class='cands'>
          {{#each this.candidates key='id' as |s index|}}
            {{#if (this.lt index 12)}}
              <li class='cand'>
                <span class='c-meta'>{{s.shippedOn}} · {{s.ref}}</span>
                <a
                  class='c-title'
                  href={{s.refUrl}}
                  target='_blank'
                  rel='noopener noreferrer'
                >{{s.title}}</a>
                <span class='c-acts'>
                  <Button
                    @size='xs'
                    @appearance='outlined'
                    @busy={{this.fw.isBusy (this.shipKey s)}}
                    {{on 'click' (fn this.triage s 'Ready')}}
                  >Keep</Button>
                  <Button
                    @size='xs'
                    @appearance='plain'
                    @busy={{this.fw.isBusy (this.shipKey s)}}
                    {{on 'click' (fn this.triage s 'Skipped')}}
                  >Skip</Button>
                </span>
              </li>
            {{/if}}
          {{/each}}
        </ul>
      </section>
    {{/if}}

    <section class='lower'>
      <div class='panel'>
        <div class='p-head'>
          <h2 class='h3'>Shipped, not yet said</h2>
          <p>Launchable items found per week: merged PRs, skills, catalog, realm
            experiments.</p>
        </div>
        <div
          class='chart'
          role='img'
          aria-label={{this.barsSummary}}
          {{weekBars this.bars}}
        ></div>
        {{#if this.undated}}<span class='fine'>{{this.undated}}
            undated items aren’t in the chart.</span>{{/if}}
        <FilterChips
          @options={{this.kindOptions}}
          @value={{this.filter}}
          @onValueChange={{this.setFilter}}
          @label='Filter shipped items by kind'
        />
        <div class='inv'>
          {{#each this.inventory key='id' as |s|}}
            <button
              type='button'
              class={{this.invCls s}}
              style={{this.invStyle s}}
              title='Drag onto a day to launch it'
              aria-label={{this.invAria s}}
              {{onPress (fn this.invDown s)}}
              {{on 'pointermove' this.invMove}}
              {{on 'pointerup' this.invUp}}
              {{on 'pointercancel' this.invCancel}}
              {{on 'keydown' (fn this.invKey s)}}
              {{on 'click' (fn this.invClick s)}}
            >
              {{#let (this.fw.cmp s) as |C|}}<C
                  @format='embedded'
                  @displayContainer={{false}}
                />{{/let}}
            </button>
          {{else}}
            <p class='quiet pad'>Everything that shipped has a day or has been
              said.</p>
          {{/each}}
        </div>
      </div>

      <div class='panel'>
        <div class='p-head'>
          <h2 class='h3'>Where each kind of launch goes</h2>
          <p>X every day. Everything else is earned.</p>
        </div>
        <div class='matrix'>
          <table>
            <thead><tr><th scope='col'><span class='sr'>Kind</span></th><th
                  scope='col'
                >X</th><th scope='col'>Show HN</th><th scope='col'>Ask HN</th><th
                  scope='col'
                >PH</th><th scope='col'>LinkedIn</th><th
                  scope='col'
                >Discord</th><th scope='col'>YouTube</th></tr></thead>
            <tbody>
              <tr><th scope='row'>Tier 1 feature</th><td>●</td><td>if they can
                  try it</td><td></td><td>next day</td><td>●</td><td>●</td><td
                >walkthrough</td></tr>
              <tr><th scope='row'>Small feature</th><td>roundup</td><td></td><td
                ></td><td></td><td></td><td>●</td><td>morning show</td></tr>
              <tr><th scope='row'>Clone or demo</th><td>founder</td><td>if
                  forkable</td><td></td><td></td><td></td><td>●</td><td>live
                  build</td></tr>
              <tr><th scope='row'>Experiment or eval</th><td>●</td><td>as a
                  write-up</td><td></td><td></td><td>●</td><td></td><td
                ></td></tr>
              <tr><th scope='row'>Technique</th><td>thread</td><td>as a write-up</td><td
                ></td><td></td><td>●</td><td></td><td>tutorial</td></tr>
              <tr><th scope='row'>Open question</th><td>●</td><td></td><td>if
                  genuine</td><td></td><td></td><td>●</td><td></td></tr>
              <tr><th scope='row'>Thought</th><td>founder</td><td></td><td
                ></td><td></td><td>●</td><td></td><td>morning show</td></tr>
            </tbody>
          </table>
        </div>
        <div class='rules'>
          <span><b>Tier every launch.</b>
            Lovable runs four tiers: monthly headline launches down to fixes
            bundled into the weekly changelog, which it updates about 5 times a
            week.</span>
          <span><b>Headline 2–3 times a week.</b>
            Cursor posts 3.1 updates a week on X, the most of 22 accounts
            measured; the rest go in roll-ups.</span>
          <span><b>HN is earned.</b>
            Show HN only for something people can try. Never ask for votes,
            never delete and repost.</span>
          <span><b>Restart the channel.</b>
            @cardstackproject: 2.98K subscribers, 125 videos, last upload Oct
            13, 2025.</span>
        </div>
      </div>
    </section>

    <style scoped>
      section {
        display: flex;
        flex-direction: column;
        gap: 14px;
      }
      .eyebrow {
        font: 500 12px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        color: var(--fw-muted, #5f5d57);
        text-transform: uppercase;
      }
      h1 {
        margin: 0;
        font: 500 36px/1.1 var(--fw-display, sans-serif);
        letter-spacing: -0.025em;
      }
      h2 {
        margin: 0;
        font: 500 22px var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
      }
      h2.h3 {
        font: 600 17px var(--fw-sans, sans-serif);
        letter-spacing: 0;
      }
      .lede {
        margin: 0;
        font-size: 17px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .fine,
      .quiet {
        margin: 0;
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .pad {
        padding: 16px 18px;
      }
      .sr {
        position: absolute;
        width: 1px;
        height: 1px;
        overflow: hidden;
        clip: rect(0 0 0 0);
        white-space: nowrap;
      }

      /* hero */
      .hero {
        flex-direction: row;
        flex-wrap: wrap;
        justify-content: space-between;
        align-items: flex-end;
        gap: 20px;
      }
      .hero-l {
        display: flex;
        flex-direction: column;
        gap: 8px;
        max-width: 760px;
      }
      .stats {
        margin: 0;
        display: grid;
        grid-template-columns: repeat(3, auto);
        gap: 2px 28px;
        padding: 16px 20px;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 14px;
        background: var(--fw-panel, #fff);
      }
      .stats dt {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
        text-transform: uppercase;
      }
      .stats dd {
        margin: 0;
        font: 400 26px var(--fw-display, sans-serif);
      }
      .stats dd.warn {
        color: var(--fw-ink, #131416);
      }

      /* rundown */
      .rundown {
        gap: 16px;
        padding: 24px;
        border-radius: 20px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .rd-head {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 10px 20px;
      }
      .rd-title {
        display: flex;
        flex-direction: column;
        gap: 2px;
      }
      .rd-title .eyebrow {
        font-size: 11px;
        letter-spacing: 0.06em;
      }
      .show-strip {
        all: unset;
        box-sizing: border-box;
        width: 300px;
        max-width: 100%;
        height: 64px;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 10px;
        overflow: hidden;
        cursor: pointer;
      }
      .show-strip:focus-visible,
      .src-link:focus-visible,
      .rec:focus-visible,
      .drafting:focus-visible,
      .inv-row:focus-visible {
        outline: 2px solid var(--fw-ink, #131416);
        outline-offset: 2px;
      }
      .rd-actions {
        margin-left: auto;
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 12px;
      }
      .rec {
        height: 44px;
        padding: 0 18px;
        border: 0;
        border-radius: 10px;
        background: var(--fw-ink, #131416);
        color: #fff;
        font: 600 14px var(--fw-sans, sans-serif);
        display: inline-flex;
        align-items: center;
        gap: 8px;
        cursor: pointer;
      }
      .rec-dot {
        width: 10px;
        height: 10px;
        border-radius: 50%;
        background: #fff;
      }
      .segs {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(300px, 100%), 1fr));
        gap: 12px;
      }
      .seg {
        display: flex;
        flex-direction: column;
        gap: 10px;
        padding: 16px;
        border-radius: 14px;
        background: var(--fw-sunk, #fafaf8);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .seg.is-open {
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
      }
      .seg-top {
        display: flex;
        justify-content: space-between;
        gap: 8px;
        font: 500 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
        text-transform: uppercase;
      }
      .src-link {
        all: unset;
        cursor: pointer;
        color: var(--fw-ink, #131416);
      }
      .seg b {
        font-size: 17px;
        font-weight: 600;
      }
      .seg ol,
      .seg ul {
        margin: 0;
        padding-left: 18px;
        display: flex;
        flex-direction: column;
        gap: 6px;
        font-size: 14px;
        color: var(--fw-ink-2, #3e3d39);
      }

      /* clips */
      .sec-head {
        display: flex;
        flex-wrap: wrap;
        align-items: baseline;
        gap: 8px 16px;
      }
      .aside {
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .pipe {
        margin: 0;
        padding: 0;
        list-style: none;
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(180px, 100%), 1fr));
        gap: 8px;
        font-size: 13px;
      }
      .pipe li {
        display: flex;
        flex-direction: column;
        gap: 4px;
        padding: 12px 14px;
        border-radius: 12px;
      }
      .pipe b {
        font-weight: 600;
      }
      .pipe span {
        color: var(--fw-muted, #5f5d57);
      }
      .pipe .solid {
        background: var(--fw-ink, #131416);
        color: var(--fw-paper, #f4f4f1);
      }
      .pipe .solid span {
        color: inherit;
        opacity: 0.75;
      }
      .pipe .agent {
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
      }
      .pipe .you {
        border: 1px solid var(--fw-ink, #131416);
      }
      .clips {
        display: flex;
        flex-direction: column;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 16px;
        background: var(--fw-panel, #fff);
        overflow: hidden;
      }
      .clip {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 12px 20px;
        padding: 14px 18px;
        border-bottom: 1px solid var(--fw-line-soft, #eae9e4);
      }
      .clip:last-child {
        border-bottom: 0;
      }
      .tag {
        flex: none;
        width: 72px;
        padding: 3px 0;
        border-radius: 6px;
        text-align: center;
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.05em;
        box-sizing: border-box;
        color: var(--fw-panel, #fff);
        background: var(--fw-ink, #131416);
        border: 1.5px solid var(--fw-ink, #131416);
      }
      /* The three thirds read by shape, not hue: X solid, Shipped outlined, Mind dashed. */
      .tag-shipped {
        background: transparent;
        color: var(--fw-ink, #131416);
      }
      .tag-mind {
        background: transparent;
        color: var(--fw-ink, #131416);
        border-style: dashed;
      }
      .ts {
        width: 104px;
        font: 500 13px var(--fw-mono, monospace);
      }
      .q {
        flex: 1 1 280px;
        min-width: 0;
        display: flex;
        flex-direction: column;
        font-size: 14px;
      }
      .quote {
        color: var(--fw-muted, #5f5d57);
      }
      .q b {
        font-weight: 600;
      }
      .chs {
        flex: 0 1 260px;
        display: flex;
        flex-wrap: wrap;
        gap: 4px;
      }
      .chs span {
        padding: 2px 8px;
        border-radius: 999px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        font: 11px var(--fw-mono, monospace);
        text-transform: uppercase;
      }
      .act {
        flex: none;
        margin-left: auto;
      }
      .drafting {
        display: inline-flex;
        align-items: center;
        height: 36px;
        padding: 0 14px;
        box-sizing: border-box;
        border-radius: 8px;
        border: 1px solid var(--fw-ink, #131416);
        background: transparent;
        color: var(--fw-ink, #131416);
        font: 500 13px var(--fw-sans, sans-serif);
      }
      button.drafting {
        cursor: pointer;
      }

      /* week */
      .bar {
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
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .hint.ok {
        color: var(--fw-ink, #131416);
        font-weight: 600;
      }
      .hint.locked {
        color: var(--fw-ink, #131416);
        font-weight: 600;
      }
      .moves {
        margin-left: auto;
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .week {
        display: grid;
        grid-template-columns: repeat(7, minmax(0, 1fr));
        gap: 22px 10px;
        padding-top: 14px;
      }
      .slot {
        position: relative;
        min-width: 0;
        min-height: 180px;
        display: flex;
      }
      .mover {
        flex: 1;
        min-width: 0;
        display: flex;
      }
      .tile-btn {
        flex: 1;
        min-width: 0;
        display: flex;
        padding: 0;
        margin: 0;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 10px;
        overflow: hidden;
        background: var(--fw-panel, #fff);
        font: inherit;
        color: inherit;
        cursor: grab;
        touch-action: none;
        user-select: none;
        transition:
          transform 0.15s ease,
          box-shadow 0.18s ease;
      }
      .tile-btn:hover {
        transform: translateY(-2px);
      }
      .tile-btn:focus-visible {
        outline: 2px solid var(--fw-ink, #131416);
        outline-offset: 3px;
      }
      .tile-btn.is-sel {
        outline: 2px solid var(--fw-ink, #131416);
        outline-offset: 3px;
      }
      .tile-btn.is-target {
        outline: 1.5px dashed var(--fw-ink, #131416);
        outline-offset: 3px;
        transform: translateY(-6px);
      }
      .tile-btn.is-over {
        outline: 2px dashed var(--fw-ink, #131416);
        outline-offset: 3px;
        transform: translateY(-14px);
      }
      .tile-btn.is-locked {
        opacity: 0.45;
        outline: 2px dashed var(--fw-line-strong, #c9c8c1);
        cursor: not-allowed;
      }
      .tile-btn.is-src {
        box-shadow:
          0 18px 40px rgba(0, 0, 0, 0.3),
          0 0 0 2px var(--fw-ink, #131416);
        transform: scale(1.04);
      }
      .tile-btn.is-dragging {
        position: relative;
        z-index: 10;
        transition: none;
        cursor: grabbing;
        box-shadow:
          0 24px 50px rgba(0, 0, 0, 0.35),
          0 0 0 2px var(--fw-ink, #131416);
      }
      .empty-day {
        flex: 1;
        display: flex;
        flex-direction: column;
        justify-content: center;
        align-items: center;
        gap: 4px;
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
        border-radius: 10px;
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .empty-day b {
        font: 600 11px var(--fw-mono, monospace);
      }
      .empty-day.is-past {
        opacity: 0.5;
      }
      .badge {
        position: absolute;
        left: 50%;
        bottom: -10px;
        transform: translateX(-50%);
        z-index: 2;
        white-space: nowrap;
        padding: 2px 8px;
        border-radius: 999px;
        font: 600 10px var(--fw-mono, monospace);
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        pointer-events: none;
      }
      .badge.b-drop {
        background: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
        border-color: var(--fw-ink, #131416);
      }
      .detail {
        display: flex;
        flex-direction: column;
        align-items: flex-start;
        gap: 6px;
        max-width: 760px;
      }
      .detail-card {
        align-self: stretch;
        min-width: 0;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 10px;
        overflow: hidden;
      }

      /* lower */
      .lower {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(560px, 100%), 1fr));
        gap: 24px;
        align-items: start;
      }
      .panel {
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 14px;
        padding: 22px;
        border-radius: 16px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .p-head {
        display: flex;
        flex-direction: column;
        gap: 4px;
      }
      .p-head p {
        margin: 0;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .chart {
        min-height: 180px;
      }
      .inv {
        display: flex;
        flex-direction: column;
      }
      .inv-row {
        all: unset;
        box-sizing: border-box;
        display: block;
        border-bottom: 1px solid var(--fw-line-soft, #eae9e4);
        border-radius: 8px;
        cursor: pointer;
      }
      .inv-row:hover {
        background: var(--fw-sunk, #fafaf8);
      }
      .inv-row {
        cursor: grab;
        touch-action: none;
        user-select: none;
        position: relative;
      }
      .inv-row.is-lifted {
        z-index: 10;
        cursor: grabbing;
        background: var(--fw-panel, #fff);
        box-shadow:
          0 24px 50px rgba(0, 0, 0, 0.3),
          0 0 0 2px var(--fw-ink, #131416);
      }
      .matrix {
        overflow-x: auto;
      }
      table {
        width: 100%;
        min-width: 560px;
        border-collapse: collapse;
        font-size: 13px;
        text-align: center;
      }
      thead th {
        padding: 8px 6px;
        font: 500 10px var(--fw-mono, monospace);
        letter-spacing: 0.04em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      tbody tr {
        border-top: 1px solid var(--fw-line-soft, #eae9e4);
      }
      tbody th {
        text-align: left;
        padding: 9px 6px;
        font-weight: 600;
        white-space: nowrap;
      }
      td {
        padding: 8px 5px;
        font-size: 12px;
      }
      .rules {
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding-top: 6px;
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .rules b {
        font-weight: 600;
        color: var(--fw-ink, #131416);
      }

      @container (max-width: 1100px) {
        .week {
          grid-template-columns: repeat(4, minmax(0, 1fr));
        }
      }
      @container (max-width: 620px) {
        h1 {
          font-size: 30px;
        }
        .rundown {
          padding: 16px;
        }
        .stats {
          gap: 2px 16px;
          padding: 12px 14px;
        }
        .rd-actions,
        .act {
          margin-left: 0;
        }
        .week {
          grid-template-columns: repeat(2, minmax(0, 1fr));
        }
        .clip {
          gap: 8px 12px;
          padding: 14px;
        }
        .pipe {
          grid-template-columns: repeat(2, minmax(0, 1fr));
        }
        .pipe .you {
          grid-column: 1 / -1;
        }
        .ts {
          width: auto;
        }
        .panel {
          padding: 16px;
        }
      }
      @media (prefers-reduced-motion: reduce) {
        .tile-btn,
        .tile-btn:hover,
        .tile-btn.is-target,
        .tile-btn.is-over {
          transition: none;
          transform: none;
        }
      }
      .feed {
        margin-bottom: 18px;
      }
      .cands {
        margin: 0;
        padding: 0;
        list-style: none;
        display: grid;
      }
      .cand {
        display: grid;
        grid-template-columns: 170px minmax(0, 1fr) auto;
        align-items: center;
        gap: 4px 12px;
        padding: 8px 4px;
        border-top: 1px solid var(--fw-line-soft, #eae9e4);
      }
      .c-meta {
        font: 500 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .c-title {
        color: var(--fw-ink, #131416);
        font-size: 14px;
        text-decoration: none;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .c-title:hover {
        text-decoration: underline;
      }
      .c-acts {
        display: flex;
        gap: 4px;
      }
      @container (max-width: 620px) {
        .cand {
          grid-template-columns: minmax(0, 1fr) auto;
        }
        .c-meta {
          grid-column: 1 / -1;
        }
      }
    </style>
  </template>
}
