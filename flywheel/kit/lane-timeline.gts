// LaneTimeline: many short time series, one per row, on one shared time axis.
// Each point is an event at a moment; its height inside the row is a value on a log scale and its
// size is a weight. Built for Flywheel's Pulse (one row per conversation, one dot per sampled post)
// and shaped like a Pretui component so it can go upstream: see lane-timeline.md.
import Component from '@glimmer/component';
import { htmlSafe } from '@ember/template';
import { on } from '@ember/modifier';
import { fn, concat } from '@ember/helper';
import { motion } from 'glimmer-motion';

export interface LanePoint {
  id: string;
  at: Date | string;
  value: number | null;
  /** Size multiplier input; 1 is a plain dot. Log-scaled, so 100 is about 1.75× wider. */
  weight?: number | null;
  /** Shown beside the dot when `@labelAbove` is met. */
  label?: string;
  tip?: string;
}
export interface LaneMark {
  at: Date | string;
  tip?: string;
}
export interface Lane {
  id: string;
  label: string;
  sublabel?: string;
  /** Rows sharing a group get one heading above the first of them. */
  group?: string;
  points: LanePoint[];
  /** Small squares on the baseline: things already scheduled on this row. */
  marks?: LaneMark[];
  /** A dashed rule: this row's deadline. */
  due?: Date | string | null;
}
export interface LaneTick {
  at: Date | string;
  label: string;
}

interface Signature {
  Args: {
    lanes: Lane[];
    start: Date | string;
    end: Date | string;
    now?: Date | string;
    ticks?: LaneTick[];
    /** Log-scale floor and ceiling of the row's value axis. */
    min?: number;
    max?: number;
    /** Points whose weight reaches this get their label printed. */
    labelAbove?: number;
    endLabel?: string;
    selectedLane?: string | null;
    selectedPoint?: string | null;
    onSelectLane?: (laneId: string) => void;
    onSelectPoint?: (laneId: string, pointId: string) => void;
    label?: string;
  };
  Element: HTMLDivElement;
}

const ms = (d: Date | string) =>
  (d instanceof Date ? d : new Date(d)).getTime();
const pct = (n: number) => `${Math.max(0, Math.min(100, n)).toFixed(2)}%`;

export class LaneTimeline extends Component<Signature> {
  get t0() {
    return ms(this.args.start);
  }
  get t1() {
    return ms(this.args.end);
  }
  x = (at: Date | string) => ((ms(at) - this.t0) / (this.t1 - this.t0)) * 100;
  y = (v: number | null) => {
    let lo = Math.log10(this.args.min ?? 1000);
    let hi = Math.log10(this.args.max ?? 4_000_000);
    let lv = Math.log10(Math.max(v ?? 0, this.args.min ?? 1000));
    return Math.max(10, Math.min(90, ((lv - lo) / (hi - lo)) * 100));
  };

  get ticks() {
    let ticks = this.args.ticks;
    if (!ticks) {
      ticks = [];
      let d = new Date(this.t0);
      let first = true;
      while (d.getTime() <= this.t1) {
        ticks.push({
          at: new Date(d),
          label:
            first || d.getDate() <= 7
              ? d
                  .toLocaleDateString('en-US', {
                    month: 'short',
                    day: 'numeric',
                  })
                  .toUpperCase()
              : String(d.getDate()),
        });
        first = false;
        d = new Date(d.getTime() + 7 * 864e5);
      }
    }
    return ticks.map((t, i, all) => {
      let x = this.x(t.at);
      let shift =
        i === 0 ? '0' : i === all.length - 1 && x > 97 ? '-100%' : '-50%';
      return {
        key: String(ms(t.at)),
        label: t.label,
        tagStyle: htmlSafe(`left:${pct(x)};transform:translateX(${shift})`),
        gridStyle: htmlSafe(`left:${pct(x)}`),
      };
    });
  }

  get nowStyle() {
    return this.args.now
      ? htmlSafe(`left:${pct(this.x(this.args.now))}`)
      : null;
  }

  get rows() {
    let prev: string | undefined;
    let above = this.args.labelAbove ?? 100;
    return this.args.lanes.map((lane) => {
      let head = lane.group && lane.group !== prev ? lane.group : null;
      prev = lane.group;
      let selected = lane.id === this.args.selectedLane;
      return {
        lane,
        head,
        selected,
        rowLabel: `${lane.label}${lane.sublabel ? `, ${lane.sublabel}` : ''}`,
        dueStyle: lane.due ? htmlSafe(`left:${pct(this.x(lane.due))}`) : null,
        marks: (lane.marks ?? []).map((m, i) => ({
          key: `${lane.id}-m${i}`,
          tip: m.tip ?? '',
          style: htmlSafe(`left:${pct(this.x(m.at))}`),
        })),
        points: lane.points
          .filter((p) => p.at)
          .map((p) => {
            let k = p.weight
              ? 0.85 + 0.45 * Math.log10(Math.max(1, p.weight))
              : 1;
            let size = 8 * k;
            let x = this.x(p.at);
            let y = this.y(p.value);
            let big = (p.weight ?? 0) >= above;
            let isSel = p.id === this.args.selectedPoint;
            let off = Math.round(4 * k + 6);
            return {
              key: `${lane.id}-${p.id}`,
              id: p.id,
              tip: p.tip ?? p.label ?? '',
              big,
              selected: isSel,
              label: big ? p.label : '',
              style: htmlSafe(
                `left:${pct(x)};bottom:${y.toFixed(1)}%;width:${size.toFixed(1)}px;height:${size.toFixed(1)}px`,
              ),
              labelStyle: htmlSafe(
                `left:${pct(x)};bottom:${y.toFixed(1)}%;transform:translate(${x > 70 ? `calc(-100% - ${off}px)` : `${off}px`},50%)`,
              ),
            };
          }),
      };
    });
  }

  selectLane = (id: string) => this.args.onSelectLane?.(id);
  selectPoint = (laneId: string, pointId: string, e: Event) => {
    e.stopPropagation();
    this.args.onSelectPoint?.(laneId, pointId);
  };

  <template>
    <div
      class='lane-timeline'
      role='group'
      aria-label={{if @label @label 'Timeline'}}
      ...attributes
    >
      <span></span>
      <div class='axis' aria-hidden='true'>
        {{#each this.ticks key='key' as |t|}}
          <span class='tick' style={{t.tagStyle}}>{{t.label}}</span>
        {{/each}}
        {{#if this.nowStyle}}<span
            class='now-tag'
            style={{this.nowStyle}}
          >TODAY</span>{{/if}}
        {{#if @endLabel}}<span class='end-tag'>{{@endLabel}}</span>{{/if}}
      </div>
      {{#each this.rows key='lane.id' as |r|}}
        {{#if r.head}}<span class='group'>{{r.head}}</span>{{/if}}
        <button
          type='button'
          class='lane-label {{if r.selected "is-selected"}}'
          aria-pressed={{if r.selected 'true' 'false'}}
          aria-label={{r.rowLabel}}
          {{on 'click' (fn this.selectLane r.lane.id)}}
          {{motion id=(concat 'lane-label-' r.lane.id) role='lane'}}
        >
          <b>{{r.lane.label}}</b>
          {{#if r.lane.sublabel}}<span>{{r.lane.sublabel}}</span>{{/if}}
        </button>
        <div
          class='lane {{if r.selected "is-selected"}}'
          {{motion id=(concat 'lane-' r.lane.id) role='lane'}}
        >
          {{#each this.ticks key='key' as |t|}}
            <span class='grid' style={{t.gridStyle}}></span>
          {{/each}}
          {{#if this.nowStyle}}<span
              class='now'
              style={{this.nowStyle}}
            ></span>{{/if}}
          {{#if @endLabel}}<span class='end'></span>{{/if}}
          {{#if r.dueStyle}}<span
              class='due'
              style={{r.dueStyle}}
            ></span>{{/if}}
          {{#each r.points key='key' as |p|}}
            <button
              type='button'
              class='pt {{if p.big "is-big"}} {{if p.selected "is-selected"}}'
              style={{p.style}}
              title={{p.tip}}
              aria-label={{p.tip}}
              {{on 'click' (fn this.selectPoint r.lane.id p.id)}}
            ></button>
            {{#if p.label}}<span
                class='pt-label'
                style={{p.labelStyle}}
              >{{p.label}}</span>{{/if}}
          {{/each}}
          {{#each r.marks key='key' as |m|}}
            <span class='mark' style={{m.style}} title={{m.tip}}></span>
          {{/each}}
        </div>
      {{/each}}
    </div>
    <style scoped>
      .lane-timeline {
        --lt-ink: var(--fw-ink, var(--foreground, #131416));
        --lt-panel: var(--fw-panel, var(--card, #fff));
        --lt-soft: var(--fw-line-soft, #eae9e4);
        --lt-strong: var(--fw-line-strong, #c9c8c1);
        --lt-muted: var(--fw-muted, var(--muted-foreground, #5f5d57));
        --lt-mark: var(--fw-mark, #f4f8e0);
        --lt-accent: var(--fw-accent, var(--attention, #d4f25a));
        --lt-ring: var(--fw-ring, #6b8f00);
        --lt-row: 46px;
        display: grid;
        grid-template-columns: minmax(150px, 230px) minmax(0, 1fr);
        column-gap: 16px;
        font-family: var(--fw-sans, var(--font-sans, sans-serif));
        color: var(--lt-ink);
      }
      .axis {
        position: relative;
        height: 22px;
        font: 10px var(--fw-mono, monospace);
        color: var(--lt-muted);
      }
      .tick {
        position: absolute;
        top: 4px;
        white-space: nowrap;
      }
      .now-tag,
      .end-tag {
        position: absolute;
        bottom: -2px;
        padding: 1px 5px;
        border-radius: 4px;
        font-weight: 600;
      }
      .now-tag {
        transform: translateX(-50%);
        background: var(--lt-ink);
        color: var(--lt-panel);
      }
      .end-tag {
        right: 0;
        background: var(--lt-accent);
        color: var(--fw-accent-ink, #131416);
      }
      .group {
        grid-column: 1 / -1;
        padding: 14px 0 6px;
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--lt-muted);
        border-bottom: 1px solid var(--lt-ink);
      }
      .lane-label {
        all: unset;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        justify-content: center;
        gap: 1px;
        min-width: 0;
        height: var(--lt-row);
        padding: 0 10px;
        border-bottom: 1px solid var(--lt-soft);
        cursor: pointer;
      }
      .lane-label b {
        font-size: 13px;
        font-weight: 600;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .lane-label span {
        font: 10px var(--fw-mono, monospace);
        letter-spacing: 0.04em;
        color: var(--lt-muted);
        text-transform: uppercase;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .lane-label:focus-visible {
        outline: 2px solid var(--lt-ring);
        outline-offset: -2px;
      }
      .lane-label.is-selected {
        background: var(--lt-mark);
        box-shadow: inset 3px 0 0 var(--lt-ink);
      }
      .lane {
        position: relative;
        height: var(--lt-row);
        border-bottom: 1px solid var(--lt-soft);
      }
      .lane.is-selected {
        background: var(--lt-mark);
      }
      .grid {
        position: absolute;
        top: 0;
        bottom: 0;
        border-left: 1px solid var(--lt-soft);
      }
      .now {
        position: absolute;
        top: 0;
        bottom: 0;
        border-left: 1.5px solid var(--lt-strong);
      }
      .end {
        position: absolute;
        right: 0;
        top: 0;
        bottom: 0;
        width: 4px;
        background: var(--lt-accent);
      }
      .due {
        position: absolute;
        top: 6px;
        bottom: 6px;
        border-left: 1.5px dashed var(--lt-ink);
      }
      .pt {
        all: unset;
        position: absolute;
        transform: translate(-50%, 50%);
        border-radius: 50%;
        background: var(--lt-ink);
        box-shadow: 0 0 0 1.5px var(--lt-panel);
        opacity: 0.8;
        cursor: pointer;
      }
      .pt.is-big {
        opacity: 1;
      }
      .pt:hover,
      .pt:focus-visible {
        opacity: 1;
        box-shadow:
          0 0 0 1.5px var(--lt-panel),
          0 0 0 3px var(--lt-ring);
      }
      .pt.is-selected {
        opacity: 1;
        box-shadow:
          0 0 0 1.5px var(--lt-panel),
          0 0 0 4px var(--lt-accent),
          0 0 0 5px var(--lt-ring);
      }
      .pt-label {
        position: absolute;
        font: 600 10px var(--fw-mono, monospace);
        white-space: nowrap;
        pointer-events: none;
      }
      .mark {
        position: absolute;
        bottom: 4px;
        width: 9px;
        height: 9px;
        transform: translateX(-50%);
        border-radius: 2px;
        background: var(--lt-accent);
        box-shadow: 0 0 0 1px var(--lt-ring);
      }
      @container (max-width: 560px) {
        .lane-timeline {
          grid-template-columns: minmax(96px, 120px) minmax(0, 1fr);
          column-gap: 8px;
        }
      }
    </style>
  </template>
}
