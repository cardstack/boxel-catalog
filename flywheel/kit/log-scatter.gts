// LogScatter: points on two log axes, drawn with Observable Plot. Each point belongs to one of a
// few named groups (its colour), may be hollow (set aside, drawn as a dashed ring) and may carry an
// inline label. Diagonal guides mark y = k·x (views per follower). Hovering or focusing a point
// opens a popover with its detail; clicking it calls @onSelect. See log-scatter.md.
import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { htmlSafe } from '@ember/template';
import { modifier } from 'ember-modifier';
import * as Plot from './plot/index';
import { signalPalette, paletteKey, type Level } from './signal';

export interface ScatterDetail {
  title: string;
  body?: string;
  stats?: { k: string; v: string }[];
  foot?: string;
}
export interface ScatterPoint {
  id: string;
  x: number;
  y: number;
  group: string;
  hollow?: boolean;
  /** Signal level (kit/signal.ts); the dot's color. Null or absent is unrated, drawn grey. */
  level?: Level | null;
  /** Bigger dot for emphasis (1 is the plain size). */
  size?: number;
  label?: string;
  sublabel?: string;
  detail?: ScatterDetail;
}
/** A category, drawn as a shape (never a hue: color is reserved for signal). */
export interface ScatterGroup {
  id: string;
  label: string;
  /** A Plot symbol name: circle, square, triangle, diamond, star, cross, wye. */
  symbol: string;
}
export interface ScatterGuide {
  /** The guide is y = k·x. */
  k: number;
  label: string;
  strong?: boolean;
}

interface Signature {
  Args: {
    points: ScatterPoint[];
    groups: ScatterGroup[];
    guides?: ScatterGuide[];
    xLabel?: string;
    yLabel?: string;
    selected?: string | null;
    onSelect?: (id: string) => void;
    label?: string;
  };
  Element: HTMLDivElement;
}

const INK = 'var(--fw-ink, #131416)';
const PANEL = 'var(--fw-panel, #fff)';
const LINE = 'var(--fw-line, #deddd7)';
const STRONG = 'var(--fw-line-strong, #c9c8c1)';
const MUTED = 'var(--fw-muted, #5f5d57)';
const RING = INK;
const STYLE =
  'background: transparent; overflow: visible; color: var(--fw-ink, #131416); font: 11px var(--fw-mono, monospace);';

const fmt = (v: number) =>
  v >= 1e6 ? `${v / 1e6}M` : v >= 1e3 ? `${v / 1e3}K` : String(v);
const decades = (lo: number, hi: number) => {
  let out: number[] = [];
  for (let v = lo; v <= hi * 1.0001; v *= 10) out.push(v);
  return out;
};
// The data's own range padded by a little under half a decade each side, so no point sits on
// the frame and no decade of empty space is drawn.
const domainOf = (vals: number[]): [number, number] => {
  let ok = vals.filter((v) => v > 0);
  if (!ok.length) return [1, 10];
  let lo = Math.min(...ok) / 2.2;
  let hi = Math.max(...ok) * 2.2;
  return [lo, Math.max(hi, lo * 10)];
};
const decadesIn = (lo: number, hi: number) =>
  decades(10 ** Math.ceil(Math.log10(lo)), 10 ** Math.floor(Math.log10(hi)));

interface Spec {
  points: ScatterPoint[];
  groups: ScatterGroup[];
  guides: ScatterGuide[];
  xLabel: string;
  yLabel: string;
  selected: string | null;
}
type Hover = { p: ScatterPoint; left: number; top: number; below: boolean };

const drawScatter = modifier(
  (
    el: HTMLElement,
    [spec, onHover, onPick]: [
      Spec,
      (p: ScatterPoint | null, c?: Element) => void,
      (p: ScatterPoint) => void,
    ],
  ) => {
    let draw = () => {
      let width = el.clientWidth;
      if (!width) return;
      let height = Math.round(Math.max(300, Math.min(460, width * 0.52)));
      let shape = new Map(spec.groups.map((g) => [g.id, g.symbol]));
      let pal = signalPalette(el);
      let pts = spec.points.filter((p) => p.x > 0 && p.y > 0);
      let [x0, x1] = domainOf(pts.map((p) => p.x));
      let [y0, y1] = domainOf(pts.map((p) => p.y));
      let lx = (v: number) =>
        (Math.log10(v) - Math.log10(x0)) / (Math.log10(x1) - Math.log10(x0));
      let solid = pts
        .filter((p) => !p.hollow)
        .map((p) => ({
          p,
          x: p.x,
          y: p.y,
          fill: pal[paletteKey(p.level)],
          symbol: shape.get(p.group) ?? 'circle',
          r: 6 * (p.size ?? 1),
        }));
      let hollow = pts
        .filter((p) => p.hollow)
        .map((p) => ({ p, x: p.x, y: p.y }));
      let sel = pts.filter((p) => p.id === spec.selected);
      let labelled = pts
        .filter((p) => p.label)
        .map((p) => ({ p, x: p.x, y: p.y, right: lx(p.x) < 0.62 }));
      let guideLabels = spec.guides
        .map((g) => {
          // where the guide leaves the frame: the right edge, or the top
          let atRight = g.k * x1 <= y1;
          return {
            g,
            x: atRight ? x1 : y1 / g.k,
            y: atRight ? g.k * x1 : y1,
            atRight,
          };
        })
        // a guide that never crosses the frame (or only clips its corner) gets no label
        .filter((d) => (d.atRight ? d.y > y0 * 1.5 : d.x > x0 * 3));
      let marks: any[] = [
        Plot.ruleY(decadesIn(y0, y1), { stroke: LINE, strokeDasharray: '2,5' }),
        Plot.ruleX([x0], { stroke: STRONG }),
        Plot.ruleY([y0], { stroke: STRONG }),
        ...spec.guides.map((g) =>
          Plot.line(
            [
              [x0, g.k * x0],
              [x1, g.k * x1],
            ],
            {
              x: (d: number[]) => d[0],
              y: (d: number[]) => d[1],
              stroke: g.strong ? MUTED : STRONG,
              strokeWidth: g.strong ? 1.5 : 1,
              strokeDasharray: g.strong ? '6,5' : '3,6',
              clip: true,
            },
          ),
        ),
        Plot.text(
          guideLabels.filter((d) => d.atRight),
          {
            x: 'x',
            y: 'y',
            text: (d: any) => d.g.label,
            textAnchor: 'start',
            dx: 6,
            fill: MUTED,
            fontSize: 10,
          },
        ),
        Plot.text(
          guideLabels.filter((d) => !d.atRight),
          {
            x: 'x',
            y: 'y',
            text: (d: any) => d.g.label,
            textAnchor: 'end',
            dx: -6,
            dy: 10,
            fill: MUTED,
            fontSize: 10,
          },
        ),
        Plot.axisX(decadesIn(x0, x1), {
          tickFormat: fmt,
          tickSize: 0,
          color: MUTED,
          label: spec.xLabel,
          labelAnchor: 'center',
          labelArrow: 'none',
          fontSize: 11,
        }),
        Plot.axisY(decadesIn(y0, y1), {
          tickFormat: fmt,
          tickSize: 0,
          color: MUTED,
          label: null,
          fontSize: 11,
        }),
        Plot.text([spec.yLabel], {
          frameAnchor: 'top-left',
          dx: 8,
          dy: 4,
          fill: MUTED,
          fontSize: 12,
          fontFamily: 'var(--fw-sans, sans-serif)',
        }),
        Plot.dot(hollow, {
          x: 'x',
          y: 'y',
          r: 6,
          fill: 'none',
          stroke: MUTED,
          strokeWidth: 1.5,
          strokeDasharray: '2,2',
          sort: null,
        }),
        Plot.dot(solid, {
          x: 'x',
          y: 'y',
          r: 'r',
          fill: 'fill',
          symbol: 'symbol',
          stroke: PANEL,
          strokeWidth: 1.5,
          sort: null,
        }),
        Plot.dot(sel, {
          x: 'x',
          y: 'y',
          r: 11,
          fill: 'none',
          stroke: RING,
          strokeWidth: 2.5,
        }),
      ];
      // Labels: try right of the dot, then left, then nudged up or down, and take the first spot
      // that doesn't overlap a label already placed. Positions are estimated in pixels.
      let fw = width - 48 - 56,
        fh = height - 26 - 44;
      let ly = (v: number) =>
        (Math.log10(y1) - Math.log10(v)) / (Math.log10(y1) - Math.log10(y0));
      let boxes: { l: number; r: number; t: number; b: number }[] = [];
      let hit = (bx: { l: number; r: number; t: number; b: number }) =>
        boxes.some((o) => bx.l < o.r && bx.r > o.l && bx.t < o.b && bx.b > o.t);
      for (let d of [...labelled].sort((a, b) => b.y - a.y)) {
        let px = lx(d.x) * fw,
          py = ly(d.y) * fh;
        let w =
          Math.max(
            String(d.p.label).length,
            String(d.p.sublabel ?? '').length,
          ) *
            6.6 +
          4;
        let h = d.p.sublabel ? 30 : 16;
        let tries = [d.right, !d.right].flatMap((right) =>
          [0, -18, 18, -32, 32].map((dy) => ({ right, dy })),
        );
        let pick = tries.find((t) => {
          let l = t.right ? px + 12 : px - 12 - w;
          let bx = { l, r: l + w, t: py + t.dy - h / 2, b: py + t.dy + h / 2 };
          return l >= -40 && l + w <= fw + 50 && !hit(bx);
        }) ?? { right: d.right, dy: 0 };
        let l = pick.right ? px + 12 : px - 12 - w;
        boxes.push({
          l,
          r: l + w,
          t: py + pick.dy - h / 2,
          b: py + pick.dy + h / 2,
        });
        let anchor = pick.right ? 'start' : 'end';
        let dx = pick.right ? 12 : -12;
        let font = {
          textAnchor: anchor,
          dx,
          fontSize: 12,
          fontWeight: 600,
          fill: INK,
          fontFamily: 'var(--fw-sans, sans-serif)',
        };
        marks.push(
          Plot.text([d], {
            x: 'x',
            y: 'y',
            text: (r: any) => r.p.label,
            dy: pick.dy + (d.p.sublabel ? -7 : 0),
            ...font,
          }),
        );
        if (d.p.sublabel) {
          marks.push(
            Plot.text([d], {
              x: 'x',
              y: 'y',
              text: (r: any) => r.p.sublabel,
              textAnchor: anchor,
              dx,
              dy: pick.dy + 8,
              fill: MUTED,
              fontSize: 11,
              fontFamily: 'var(--fw-sans, sans-serif)',
            }),
          );
        }
      }
      let svg = Plot.plot({
        width,
        height,
        marginTop: 26,
        marginRight: 56,
        marginBottom: 44,
        marginLeft: 48,
        x: { type: 'log', domain: [x0, x1] },
        y: { type: 'log', domain: [y0, y1] },
        r: { type: 'identity' },
        color: { type: 'identity' },
        symbol: { type: 'identity' },
        style: STYLE,
        marks,
      });
      el.replaceChildren(svg);
      // Dot groups come in mark order (hollow, solid, selection ring); match each by its count so
      // an empty group Plot leaves out can't shift the wiring.
      let groups = [...svg.querySelectorAll('g[aria-label="dot"]')];
      let count = (g: Element) => g.querySelectorAll('circle, path').length;
      let hi = hollow.length
        ? groups.findIndex((g) => count(g) === hollow.length)
        : -1;
      let si = groups.findIndex((g, i) => i > hi && count(g) === solid.length);
      let wire = (g: Element | undefined, rows: { p: ScatterPoint }[]) =>
        (g?.querySelectorAll('circle, path') ?? []).forEach((c, i) => {
          let d = rows[i];
          if (!d) return;
          c.setAttribute('tabindex', '0');
          c.setAttribute('role', 'button');
          c.setAttribute(
            'aria-label',
            d.p.detail
              ? `${d.p.detail.title}. ${(d.p.detail.stats ?? []).map((s) => `${s.v} ${s.k}`).join(', ')}`
              : d.p.id,
          );
          (c as SVGElement).style.cursor = 'pointer';
          (c as SVGElement).style.outline = 'none';
          c.addEventListener('mouseenter', () => onHover(d.p, c));
          c.addEventListener('focus', () => onHover(d.p, c));
          c.addEventListener('mouseleave', () => onHover(null));
          c.addEventListener('blur', () => onHover(null));
          c.addEventListener('click', () => onPick(d.p));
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
      if (hi >= 0) wire(groups[hi], hollow);
      if (si >= 0) wire(groups[si], solid);
    };
    let last = -1;
    let ro = new ResizeObserver(() => {
      let w = Math.round(el.clientWidth);
      if (w !== last) {
        last = w;
        try {
          draw();
        } catch (e) {
          el.textContent = `Chart unavailable: ${(e as Error).message}`;
        }
      }
    });
    ro.observe(el);
    return () => ro.disconnect();
  },
);

export class LogScatter extends Component<Signature> {
  @tracked hover: Hover | null = null;
  wrapper: HTMLElement | null = null;

  get spec(): Spec {
    return {
      points: this.args.points ?? [],
      groups: this.args.groups ?? [],
      guides: this.args.guides ?? [],
      xLabel: this.args.xLabel ?? '',
      yLabel: this.args.yLabel ?? '',
      selected: this.args.selected ?? null,
    };
  }
  get popStyle() {
    let h = this.hover;
    if (!h) return htmlSafe('display:none');
    return htmlSafe(
      `left:${h.left}px;top:${h.top}px;transform:translate(-50%, ${h.below ? '16px' : 'calc(-100% - 16px)'})`,
    );
  }
  captureWrapper = modifier((el: HTMLElement) => {
    this.wrapper = el;
    return () => (this.wrapper = null);
  });
  onHover = (p: ScatterPoint | null, c?: Element) => {
    if (!p || !c || !this.wrapper) {
      this.hover = null;
      return;
    }
    let wr = this.wrapper.getBoundingClientRect();
    let cr = c.getBoundingClientRect();
    let half = Math.min(150, wr.width / 2);
    let left = Math.max(
      half,
      Math.min(wr.width - half, cr.left + cr.width / 2 - wr.left),
    );
    let below = cr.top - wr.top < 200;
    let top = cr.top - wr.top + (below ? cr.height : 0);
    this.hover = { p, left, top, below };
  };
  onPick = (p: ScatterPoint) => this.args.onSelect?.(p.id);

  <template>
    <div
      class='log-scatter'
      role='group'
      aria-label={{if @label @label 'Scatter plot'}}
      {{this.captureWrapper}}
      ...attributes
    >
      <div
        class='plot'
        {{drawScatter this.spec this.onHover this.onPick}}
      ></div>
      {{#if this.hover}}
        <div class='pop' role='tooltip' style={{this.popStyle}}>
          {{#if this.hover.p.detail}}
            <b class='t'>{{this.hover.p.detail.title}}</b>
            {{#if this.hover.p.detail.body}}<p
              >{{this.hover.p.detail.body}}</p>{{/if}}
            {{#if this.hover.p.detail.stats}}
              <dl>{{#each this.hover.p.detail.stats as |s|}}<div><dt
                    >{{s.k}}</dt><dd>{{s.v}}</dd></div>{{/each}}</dl>
            {{/if}}
            {{#if this.hover.p.detail.foot}}<span
                class='f'
              >{{this.hover.p.detail.foot}}</span>{{/if}}
          {{else}}
            <b class='t'>{{this.hover.p.id}}</b>
          {{/if}}
        </div>
      {{/if}}
    </div>
    <style scoped>
      .log-scatter {
        position: relative;
        font-family: var(--fw-sans, sans-serif);
        color: var(--fw-ink, #131416);
      }
      .plot {
        min-width: 0;
        min-height: 300px;
      }
      .pop {
        position: absolute;
        z-index: 5;
        width: min(280px, 100%);
        box-sizing: border-box;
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
        flex-wrap: wrap;
        gap: 4px 14px;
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
    </style>
  </template>
}
