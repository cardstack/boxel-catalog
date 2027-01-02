// LanePlot: many short time series on one shared time axis, drawn with Observable Plot.
// One row per lane; each point is an event at a moment, its height a value on a log scale and its
// size a weight. Nothing is labelled inline: hovering (or focusing) a point opens a popover with
// its detail, clicking it selects it. Shaped like a Pretui component; see lane-plot.md.
import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { htmlSafe } from '@ember/template';
import { on } from '@ember/modifier';
import { fn, concat } from '@ember/helper';
import { modifier } from 'ember-modifier';
import { motion } from 'glimmer-motion';
import { signalPalette, paletteKey, type Level } from './signal';
import * as Plot from './plot/index';

export interface LanePointDetail {
  title: string;
  body?: string;
  stats?: { k: string; v: string }[];
  foot?: string;
}
export interface LanePoint {
  id: string;
  at: Date | string;
  value: number | null;
  /** Size input, log-scaled: 1 is a plain dot, 100 about 1.75× as wide. */
  weight?: number | null;
  /** Signal level (kit/signal.ts). When any point in a lane has one, dots are colored by signal; the only color in the chart. */
  level?: Level | null;
  detail?: LanePointDetail;
}
export interface LaneMark {
  at: Date | string;
  label?: string;
}
export interface Lane {
  id: string;
  label: string;
  sublabel?: string;
  group?: string;
  points: LanePoint[];
  marks?: LaneMark[];
  due?: Date | string | null;
}

interface Signature {
  Args: {
    lanes: Lane[];
    start: Date | string;
    end: Date | string;
    now?: Date | string;
    min?: number;
    max?: number;
    /** Points at or above this weight are drawn solid; the rest are softened. */
    emphasizeAbove?: number;
    endLabel?: string;
    rowHeight?: number;
    /** Hide the label column (a single-lane plot inside a card). */
    bare?: boolean;
    selectedLane?: string | null;
    selectedPoint?: string | null;
    onSelectLane?: (laneId: string) => void;
    onSelectPoint?: (laneId: string, pointId: string) => void;
    label?: string;
  };
  Element: HTMLDivElement;
}

const toDate = (d: Date | string) => (d instanceof Date ? d : new Date(d));
const INK = 'var(--fw-ink, #131416)';
const PANEL = 'var(--fw-panel, #fff)';
const SOFT = 'var(--fw-line-soft, #eae9e4)';
const STRONG = 'var(--fw-line-strong, #c9c8c1)';
const RING = 'var(--fw-ring, #131416)';
const MUTED = 'var(--fw-muted, #5f5d57)';
const STYLE =
  'background: transparent; overflow: visible; color: var(--fw-ink, #131416); font: 10px var(--fw-mono, monospace);';

interface Hover {
  lane: Lane;
  point: LanePoint;
  left: number;
  top: number;
  below: boolean;
}
type RowSpec = {
  lane: Lane;
  start: Date;
  end: Date;
  now?: Date;
  min: number;
  max: number;
  height: number;
  emphasize: number;
  selected: string | null;
  ticks: Date[];
  showEnd: boolean;
};

// Draws one row. Re-runs whenever the spec changes or the row is resized.
const plotRow = modifier(
  (
    el: HTMLElement,
    [spec, onHover, onPick]: [
      RowSpec,
      (p: LanePoint | null, c?: Element) => void,
      (p: LanePoint) => void,
    ],
  ) => {
    let draw = () => {
      let width = el.clientWidth;
      if (!width) return;
      let pts = spec.lane.points
        .filter((p) => p.at && p.value != null)
        .map((p) => {
          let k = p.weight
            ? 0.85 + 0.45 * Math.log10(Math.max(1, p.weight))
            : 1;
          return {
            p,
            at: toDate(p.at),
            value: Math.max(p.value ?? spec.min, spec.min),
            r: 4 * k,
            strong: (p.weight ?? 0) >= spec.emphasize,
          };
        });
      let sel = pts.filter((d) => d.p.id === spec.selected);
      let pal = signalPalette(el);
      let marks: any[] = [
        Plot.ruleX(spec.ticks, { stroke: SOFT }),
        Plot.ruleY([spec.min], { stroke: SOFT }),
      ];
      if (spec.now)
        marks.push(
          Plot.ruleX([spec.now], { stroke: STRONG, strokeWidth: 1.5 }),
        );
      if (spec.showEnd)
        marks.push(
          Plot.ruleX([spec.end], { stroke: INK, strokeWidth: 5, dx: -2.5 }),
        );
      if (spec.lane.due)
        marks.push(
          Plot.ruleX([toDate(spec.lane.due)], {
            stroke: INK,
            strokeWidth: 1.5,
            strokeDasharray: '3,3',
            insetTop: 6,
            insetBottom: 6,
          }),
        );
      marks.push(
        Plot.dot(pts, {
          x: 'at',
          y: 'value',
          r: 'r',
          fill: (d: any) =>
            d.p.level === undefined ? INK : pal[paletteKey(d.p.level)],
          fillOpacity: (d: any) =>
            d.p.level !== undefined || d.strong ? 1 : 0.72,
          stroke: PANEL,
          strokeWidth: 1.5,
          sort: null,
        }),
        Plot.dot(sel, {
          x: 'at',
          y: 'value',
          r: (d: any) => d.r + 4,
          fill: 'none',
          stroke: RING,
          strokeWidth: 2.5,
        }),
        Plot.dot(
          (spec.lane.marks ?? []).map((m) => ({ at: toDate(m.at) })),
          {
            x: 'at',
            y: () => spec.min,
            symbol: 'square',
            r: 4.5,
            fill: PANEL,
            stroke: INK,
            strokeWidth: 1.5,
            dy: -3,
          },
        ),
      );
      let svg = Plot.plot({
        width,
        height: spec.height,
        marginTop: 7,
        marginBottom: 7,
        marginLeft: 8,
        marginRight: 8,
        x: { type: 'utc', domain: [spec.start, spec.end], axis: null },
        y: { type: 'log', domain: [spec.min, spec.max], axis: null },
        r: { type: 'identity' },
        style: STYLE,
        marks,
      });
      el.replaceChildren(svg);
      (
        svg.querySelector('g[aria-label="dot"]')?.querySelectorAll('circle') ??
        []
      ).forEach((c, i) => {
        let d = pts[i];
        if (!d) return;
        let label = d.p.detail
          ? `${d.p.detail.title}. ${(d.p.detail.stats ?? []).map((s) => `${s.v} ${s.k}`).join(', ')}`
          : d.p.id;
        c.setAttribute('tabindex', '0');
        c.setAttribute('role', 'button');
        c.setAttribute('aria-label', label);
        (c as SVGElement).style.cursor = 'pointer';
        (c as SVGElement).style.outline = 'none';
        c.addEventListener('mouseenter', () => onHover(d.p, c));
        c.addEventListener('focus', () => onHover(d.p, c));
        c.addEventListener('mouseleave', () => onHover(null));
        c.addEventListener('blur', () => onHover(null));
        c.addEventListener('click', (e) => {
          e.stopPropagation();
          onPick(d.p);
        });
        c.addEventListener('keydown', (e) => {
          if (
            (e as KeyboardEvent).key === 'Enter' ||
            (e as KeyboardEvent).key === ' '
          ) {
            e.preventDefault();
            onPick(d.p);
          }
        });
      });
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

// The shared time axis: week ticks, plus TODAY and the end label.
const plotAxis = modifier(
  (
    el: HTMLElement,
    [start, end, now, ticks, endLabel]: [
      Date,
      Date,
      Date | undefined,
      Date[],
      string | undefined,
    ],
  ) => {
    let draw = () => {
      let width = el.clientWidth;
      if (!width) return;
      let near = (d: Date, t?: Date) =>
        !!t && Math.abs(d.getTime() - t.getTime()) < 2.2 * 864e5;
      let shown = ticks.filter(
        (d) => !near(d, now) && !near(d, endLabel ? end : undefined),
      );
      let marks: any[] = [
        Plot.text(shown, {
          x: (d: Date) => d,
          text: (d: Date) =>
            d.getTime() === ticks[0]?.getTime() || d.getUTCDate() <= 7
              ? d
                  .toLocaleDateString('en-US', {
                    month: 'short',
                    day: 'numeric',
                    timeZone: 'UTC',
                  })
                  .toUpperCase()
              : String(d.getUTCDate()),
          frameAnchor: 'middle',
          fill: MUTED,
          textAnchor: 'middle',
        }),
      ];
      if (now)
        marks.push(
          Plot.text([now], {
            x: (d: Date) => d,
            text: () => 'TODAY',
            frameAnchor: 'bottom',
            dy: -1,
            fill: INK,
            fontWeight: 600,
          }),
        );
      if (endLabel)
        marks.push(
          Plot.text([end], {
            x: (d: Date) => d,
            text: () => endLabel,
            frameAnchor: 'bottom',
            textAnchor: 'end',
            dy: -1,
            fill: RING,
            fontWeight: 600,
          }),
        );
      el.replaceChildren(
        Plot.plot({
          width,
          height: 30,
          marginTop: 4,
          marginBottom: 4,
          marginLeft: 8,
          marginRight: 8,
          x: { type: 'utc', domain: [start, end], axis: null },
          style: STYLE,
          marks,
        }),
      );
    };
    draw();
    let ro = new ResizeObserver(draw);
    ro.observe(el);
    return () => ro.disconnect();
  },
);

export class LanePlot extends Component<Signature> {
  @tracked hover: Hover | null = null;
  wrapper: HTMLElement | null = null;

  get start() {
    return toDate(this.args.start);
  }
  get end() {
    return toDate(this.args.end);
  }
  get now() {
    return this.args.now ? toDate(this.args.now) : undefined;
  }
  get rowHeight() {
    return this.args.rowHeight ?? 46;
  }
  get ticks() {
    let out: Date[] = [];
    let d = new Date(this.start);
    while (d <= this.end) {
      out.push(new Date(d));
      d = new Date(d.getTime() + 7 * 864e5);
    }
    return out;
  }
  get groups() {
    let groups: {
      name: string;
      rows: {
        lane: Lane;
        spec: RowSpec;
        selected: boolean;
        rowLabel: string;
      }[];
    }[] = [];
    for (let lane of this.args.lanes) {
      let name = lane.group ?? '';
      let g = groups[groups.length - 1];
      if (!g || g.name !== name) groups.push((g = { name, rows: [] }));
      g.rows.push({
        lane,
        selected: lane.id === this.args.selectedLane,
        rowLabel: `${lane.label}${lane.sublabel ? `, ${lane.sublabel}` : ''}`,
        spec: {
          lane,
          start: this.start,
          end: this.end,
          now: this.now,
          min: this.args.min ?? 1000,
          max: this.args.max ?? 4_000_000,
          height: this.rowHeight,
          emphasize: this.args.emphasizeAbove ?? 20,
          selected: this.args.selectedPoint ?? null,
          ticks: this.ticks,
          showEnd: !!this.args.endLabel,
        },
      });
    }
    return groups;
  }
  get rowStyle() {
    return htmlSafe(`height:${this.rowHeight}px`);
  }
  get popStyle() {
    let h = this.hover;
    if (!h) return htmlSafe('display:none');
    return htmlSafe(
      `left:${h.left}px;top:${h.top}px;transform:translate(-50%, ${h.below ? '14px' : 'calc(-100% - 14px)'})`,
    );
  }

  captureWrapper = modifier((el: HTMLElement) => {
    this.wrapper = el;
    return () => (this.wrapper = null);
  });

  handlers = new Map<
    string,
    {
      hover: (p: LanePoint | null, c?: Element) => void;
      pick: (p: LanePoint) => void;
    }
  >();
  hoverFor = (lane: Lane) => this.handlerFor(lane).hover;
  pickFor = (lane: Lane) => this.handlerFor(lane).pick;
  handlerFor = (lane: Lane) => {
    let h = this.handlers.get(lane.id);
    if (!h) {
      h = {
        hover: (p, c) => this.onHover(lane, p, c),
        pick: (p) => this.args.onSelectPoint?.(lane.id, p.id),
      };
      this.handlers.set(lane.id, h);
    }
    return h;
  };
  onHover = (lane: Lane, p: LanePoint | null, c?: Element) => {
    if (!p || !c || !this.wrapper) {
      this.hover = null;
      return;
    }
    let wr = this.wrapper.getBoundingClientRect();
    let cr = c.getBoundingClientRect();
    let left = Math.max(
      150,
      Math.min(wr.width - 150, cr.left + cr.width / 2 - wr.left),
    );
    let top = cr.top - wr.top + (cr.top - wr.top < 190 ? cr.height : 0);
    this.hover = { lane, point: p, left, top, below: cr.top - wr.top < 190 };
  };
  selectLane = (id: string) => this.args.onSelectLane?.(id);

  <template>
    <div
      class='lane-plot {{if @bare "is-bare"}}'
      role='group'
      aria-label={{if @label @label 'Timeline'}}
      {{this.captureWrapper}}
      ...attributes
    >
      <div class='row axis-row'>
        {{#unless @bare}}<span></span>{{/unless}}
        <div
          class='axis'
          aria-hidden='true'
          {{plotAxis this.start this.end this.now this.ticks @endLabel}}
        ></div>
      </div>
      {{#each this.groups key='name' as |g|}}
        {{#if g.name}}<span class='group'>{{g.name}}</span>{{/if}}
        {{#each g.rows key='lane.id' as |r|}}
          <div
            class='row {{if r.selected "is-selected"}}'
            {{motion id=(concat 'lane-' r.lane.id) role='lane'}}
          >
            {{#unless @bare}}
              <button
                type='button'
                class='lane-label'
                aria-pressed={{if r.selected 'true' 'false'}}
                aria-label={{r.rowLabel}}
                {{on 'click' (fn this.selectLane r.lane.id)}}
              >
                <b>{{r.lane.label}}</b>
                {{#if r.lane.sublabel}}<span>{{r.lane.sublabel}}</span>{{/if}}
              </button>
            {{/unless}}
            <div
              class='plot'
              style={{this.rowStyle}}
              {{plotRow r.spec (this.hoverFor r.lane) (this.pickFor r.lane)}}
            ></div>
          </div>
        {{/each}}
      {{/each}}
      {{#if this.hover}}
        <div class='pop' role='tooltip' style={{this.popStyle}}>
          {{#if this.hover.point.detail}}
            <b class='t'>{{this.hover.point.detail.title}}</b>
            {{#if this.hover.point.detail.body}}<p
              >{{this.hover.point.detail.body}}</p>{{/if}}
            {{#if this.hover.point.detail.stats}}
              <dl>{{#each this.hover.point.detail.stats as |s|}}<div><dt
                    >{{s.k}}</dt><dd>{{s.v}}</dd></div>{{/each}}</dl>
            {{/if}}
            {{#if this.hover.point.detail.foot}}<span
                class='f'
              >{{this.hover.point.detail.foot}}</span>{{/if}}
          {{else}}
            <b class='t'>{{this.hover.point.id}}</b>
          {{/if}}
        </div>
      {{/if}}
    </div>
    <style scoped>
      .lane-plot {
        position: relative;
        font-family: var(--fw-sans, sans-serif);
        color: var(--fw-ink, #131416);
      }
      .row {
        display: grid;
        grid-template-columns: minmax(140px, 230px) minmax(0, 1fr);
        column-gap: 16px;
        border-bottom: 1px solid var(--fw-line-soft, #eae9e4);
      }
      .is-bare .row {
        grid-template-columns: minmax(0, 1fr);
      }
      .axis-row {
        border-bottom: 0;
      }
      .row.is-selected {
        background: var(--fw-mark, #efeeea);
      }
      .plot,
      .axis {
        min-width: 0;
        overflow: visible;
      }
      .group {
        display: block;
        padding: 14px 0 6px;
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
        border-bottom: 1px solid var(--fw-ink, #131416);
      }
      .lane-label {
        all: unset;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        justify-content: center;
        gap: 1px;
        min-width: 0;
        padding: 0 10px;
        cursor: pointer;
      }
      .row.is-selected .lane-label {
        box-shadow: inset 3px 0 0 var(--fw-ink, #131416);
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
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .lane-label:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
        outline-offset: -2px;
      }
      .pop {
        position: absolute;
        z-index: 5;
        width: 280px;
        display: flex;
        flex-direction: column;
        gap: 6px;
        padding: 12px 14px;
        border-radius: 12px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        box-shadow: 0 12px 32px rgb(19 20 22 / 0.16);
        pointer-events: none;
      }
      .pop .t {
        font-size: 13px;
      }
      .pop p {
        margin: 0;
        font-size: 13px;
        line-height: 1.4;
        color: var(--fw-ink-2, #3e3d39);
        display: -webkit-box;
        -webkit-line-clamp: 4;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .pop dl {
        margin: 0;
        display: flex;
        gap: 14px;
      }
      .pop dt {
        font: 9px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .pop dd {
        margin: 0;
        font: 600 15px var(--fw-display, sans-serif);
      }
      .pop .f {
        font: 10px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      @container (max-width: 560px) {
        .row {
          grid-template-columns: minmax(96px, 120px) minmax(0, 1fr);
          column-gap: 8px;
        }
      }
    </style>
  </template>
}
