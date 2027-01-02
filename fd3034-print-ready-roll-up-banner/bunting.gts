import {
  CardDef,
  Component,
  contains,
  field,
  linksTo,
} from '@cardstack/base/card-api';
import SvgDef from '@cardstack/base/svg-image-def';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import FlagIcon from '@cardstack/boxel-icons/flag';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import GlimmerComponent from '@glimmer/component';
import { modifier } from 'ember-modifier';
import { LengthField, exactInUnit, lengthMm, showSize, unitOf } from './length';

// Chrome's canvas limits: 32,767 px a side and about 268M px in all. The area
// is kept a little under that, since the PNG encoder needs memory on top.
const MAX_SIDE = 32767;
const MAX_AREA = 200_000_000;
const BASE_MM = 90; // roll-up cassette height; the bottom of the print sits inside it
const FILE_BLEED_MM = 5; // every print file carries 5 mm bleed on each edge

// People for scale: plain silhouettes, head to sole = the labelled height.
const PEOPLE = [
  { label: '6 ft · 183 cm', h: 1828.8, kind: 'man' },
  { label: '5 ft 3 in · 160 cm', h: 1600.2, kind: 'woman' },
] as const;

type Pt = [number, number];
// Right half of each body outline, neck to feet, in units of height (y down, x from centre).
const BODY: Record<'man' | 'woman', Pt[]> = {
  man: [
    [0.028, 0.118],
    [0.03, 0.14],
    [0.075, 0.152],
    [0.115, 0.165],
    [0.128, 0.19],
    [0.135, 0.25],
    [0.14, 0.33],
    [0.14, 0.42],
    [0.135, 0.47],
    [0.128, 0.5],
    [0.112, 0.502],
    [0.105, 0.47],
    [0.108, 0.4],
    [0.103, 0.3],
    [0.096, 0.235],
    [0.092, 0.3],
    [0.088, 0.4],
    [0.092, 0.48],
    [0.09, 0.6],
    [0.08, 0.75],
    [0.072, 0.92],
    [0.07, 0.965],
    [0.092, 0.985],
    [0.09, 1],
    [0.03, 1],
    [0.028, 0.965],
    [0.025, 0.9],
    [0.02, 0.72],
    [0.012, 0.55],
    [0, 0.53],
  ],
  woman: [
    [0.024, 0.12],
    [0.026, 0.14],
    [0.06, 0.153],
    [0.092, 0.165],
    [0.104, 0.185],
    [0.11, 0.25],
    [0.112, 0.33],
    [0.11, 0.42],
    [0.106, 0.47],
    [0.1, 0.5],
    [0.086, 0.5],
    [0.082, 0.47],
    [0.085, 0.4],
    [0.082, 0.3],
    [0.078, 0.235],
    [0.068, 0.36],
    [0.092, 0.47],
    [0.094, 0.52],
    [0.08, 0.7],
    [0.065, 0.9],
    [0.06, 0.965],
    [0.078, 0.985],
    [0.076, 1],
    [0.025, 1],
    [0.024, 0.965],
    [0.02, 0.9],
    [0.016, 0.72],
    [0.01, 0.56],
    [0, 0.54],
  ],
};

// Outline path (body mirrored, plus head, plus long hair for the woman) at
// height H with feet on the ground at (cx, ground).
function silhouette(
  kind: 'man' | 'woman',
  cx: number,
  ground: number,
  H: number,
) {
  let right = BODY[kind];
  let left = [...right].reverse().map(([x, y]) => [-x, y] as Pt);
  let pts = [...right, ...left];
  let p = ([x, y]: Pt) =>
    `${(cx + x * H).toFixed(1)} ${(ground - H + y * H).toFixed(1)}`;
  let body = `M${pts.map(p).join('L')}Z`;
  let ellipse = (cy: number, rx: number, ry: number) => {
    let top = ground - H + cy * H;
    return `M${(cx - rx * H).toFixed(1)} ${top.toFixed(1)}a${(rx * H).toFixed(1)} ${(ry * H).toFixed(1)} 0 1 0 ${(2 * rx * H).toFixed(1)} 0a${(rx * H).toFixed(1)} ${(ry * H).toFixed(1)} 0 1 0 ${(-2 * rx * H).toFixed(1)} 0Z`;
  };
  let head =
    kind === 'man' ? ellipse(0.062, 0.052, 0.062) : ellipse(0.062, 0.048, 0.06);
  let hair = kind === 'woman' ? ellipse(0.1, 0.062, 0.095) : '';
  return body + head + hair;
}

// The print as drawn on a scene or on its own: the artwork fitted (never
// stretched) into a w × h banner, the 5 mm bleed around it when shown, the trim
// line, and the safe area inset from the edges. All in mm.
class BannerPrint extends GlimmerComponent<{
  Args: {
    src: string;
    x: number;
    y: number;
    w: number;
    h: number;
    artW: number; // the size the artwork is laid out for, before bleed
    artH: number;
    bleed: number; // mm on each edge
    bg: string; // fills any bleed wider than the file's own
    safeLabel: string;
    safeSide: number;
    safeBottom: number;
  };
}> {
  get b() {
    return this.args.bleed;
  }
  get outer() {
    let b = this.b;
    return {
      x: this.args.x - b,
      y: this.args.y - b,
      w: this.args.w + 2 * b,
      h: this.args.h + 2 * b,
    };
  }
  get fullW() {
    return this.args.artW + 2 * FILE_BLEED_MM;
  }
  get fullH() {
    return this.args.artH + 2 * FILE_BLEED_MM;
  }
  get viewBox() {
    let { artW, artH, bleed } = this.args;
    let o = FILE_BLEED_MM - bleed;
    return `${o} ${o} ${artW + 2 * bleed} ${artH + 2 * bleed}`;
  }
  get safe() {
    let { x, y, w, h, safeSide, safeBottom } = this.args;
    let sw = Math.max(w - 2 * safeSide, 0);
    let sh = Math.max(h - safeSide - safeBottom, 0);
    return {
      x: x + safeSide,
      y: y + safeSide,
      w: sw,
      h: sh,
      label: `Safe area ${this.args.safeLabel}`,
    };
  }
  get fontSize() {
    return Math.max(this.args.w * 0.035, 14);
  }

  <template>
    <rect
      class='paper'
      fill={{@bg}}
      x={{this.outer.x}}
      y={{this.outer.y}}
      width={{this.outer.w}}
      height={{this.outer.h}}
    />
    <svg
      x={{this.outer.x}}
      y={{this.outer.y}}
      width={{this.outer.w}}
      height={{this.outer.h}}
      viewBox={{this.viewBox}}
      preserveAspectRatio='xMidYMid meet'
    >
      <image
        href={{@src}}
        width={{this.fullW}}
        height={{this.fullH}}
        preserveAspectRatio='none'
      />
    </svg>
    {{#if @bleed}}
      <rect class='trim' x={{@x}} y={{@y}} width={{@w}} height={{@h}} />
    {{/if}}
    <rect
      class='safe'
      x={{this.safe.x}}
      y={{this.safe.y}}
      width={{this.safe.w}}
      height={{this.safe.h}}
    />
    <text
      class='safe-label'
      x={{this.safe.x}}
      y={{this.safe.y}}
      dx='6'
      dy={{this.fontSize}}
      font-size={{this.fontSize}}
    >{{this.safe.label}}</text>
    <style scoped>
      .paper {
        filter: drop-shadow(0 6px 10px rgb(0 0 0 / 25%));
      }
      .trim {
        fill: none;
        stroke: var(--destructive);
        stroke-width: 2;
        vector-effect: non-scaling-stroke;
        stroke-dasharray: 6 4;
      }
      .safe {
        fill: none;
        stroke: var(--primary);
        stroke-width: 2;
        vector-effect: non-scaling-stroke;
        stroke-dasharray: 3 3;
      }
      .safe-label {
        fill: var(--primary);
        paint-order: stroke;
        stroke: var(--background);
        stroke-width: 0.25em;
        stroke-linejoin: round;
        font-family: var(--boxel-font-family-mono, monospace);
      }
    </style>
  </template>
}

type PrintArgs = {
  src: string;
  w: number;
  h: number;
  artW: number;
  artH: number;
  bleed: number;
  bg: string;
  safeLabel: string;
  safeSide: number;
  safeBottom: number;
};

// The banner on its stand at real size between two people, with a cm / ft ruler.
// Drag the banner's top corner to resize it: across changes the width, up and
// down the height. Hold Shift to keep the proportions.
class BuntingScene extends GlimmerComponent<{
  Args: PrintArgs & {
    sizeLabel: string;
    onResize: (wMm: number, hMm: number) => void;
  };
}> {
  ground = 0;
  bannerX = 1150;
  drag: { start: DOMPoint; w: number; h: number } | null = null;
  @tracked selected = false;
  // Held still while dragging: if the scene rescaled under the pointer, every
  // move would map to a bigger size and the drag would run away.
  @tracked heldViewBox: string | null = null;

  get bannerY() {
    return this.ground - this.args.h;
  }
  get bannerRight() {
    return this.bannerX + this.args.w;
  }
  get tallest() {
    return Math.max(this.args.h, PEOPLE[0]!.h);
  }
  get viewBox() {
    if (this.heldViewBox) return this.heldViewBox;
    let top = -this.tallest - 200;
    let width = this.bannerRight + 1160 + 420;
    return `-420 ${top} ${width} ${-top + 340}`;
  }
  get people() {
    let xs = [650, this.bannerRight + 560];
    return PEOPLE.map((p, i) => ({
      ...p,
      d: silhouette(p.kind, xs[i]!, this.ground, p.h),
      labelX: xs[i]!,
      lineY: this.ground - p.h,
    }));
  }
  get lineEnd() {
    return this.bannerRight + 960;
  }
  get ticks() {
    let out = [];
    let max = Math.ceil(this.tallest / 100) * 100 + 100;
    for (let mm = 0; mm <= max; mm += 100) {
      let major = mm % 500 === 0;
      out.push({
        y: -mm,
        x1: major ? -80 : -50,
        label: major ? `${mm / 10} cm` : null,
      });
    }
    return out;
  }
  get feet() {
    let out = [];
    for (let ft = 1; ft * 304.8 <= this.tallest + 100; ft++) {
      out.push({ y: -ft * 304.8, label: `${ft} ft` });
    }
    return out;
  }
  get rulerTop() {
    return -(Math.ceil(this.tallest / 100) * 100 + 100);
  }
  get base() {
    return {
      x: this.bannerX - 30,
      y: -BASE_MM,
      w: this.args.w + 60,
      h: BASE_MM,
    };
  }
  get handle() {
    return { x: this.bannerRight, y: this.bannerY };
  }
  get sizeLabel() {
    return this.args.sizeLabel;
  }
  get sizeCenter() {
    return this.bannerX + this.args.w / 2;
  }
  labelY = 170;

  down = (e: PointerEvent) => {
    let target = e.target as Element;
    if (!target.closest('[data-banner]')) {
      this.selected = false;
      return;
    }
    this.selected = true;
    if (!target.closest('[data-resize-handle]')) return;
    e.preventDefault();
    (e.currentTarget as Element).setPointerCapture(e.pointerId);
    this.heldViewBox = this.viewBox;
    this.drag = { start: svgPoint(e), w: this.args.w, h: this.args.h };
  };
  move = (ev: Event) => {
    let d = this.drag;
    if (!d) return;
    let e = ev as PointerEvent;
    let p = svgPoint(e);
    // anchored at the bottom-left, where the banner stands on the floor
    let w = d.w + (p.x - d.start.x);
    let h = d.h - (p.y - d.start.y);
    if (e.shiftKey) {
      let k = Math.max(w / d.w, h / d.h);
      w = d.w * k;
      h = d.h * k;
    }
    this.args.onResize(w, h);
  };
  end = () => {
    this.drag = null;
    this.heldViewBox = null;
  };
  key = (ev: Event) => {
    let e = ev as KeyboardEvent;
    let step = e.shiftKey ? 100 : 10; // 10 cm / 1 cm
    let { w, h } = this.args;
    if (e.key === '+' || e.key === '=')
      this.args.onResize(w + step, h + (step * h) / w);
    else if (e.key === '-') this.args.onResize(w - step, h - (step * h) / w);
    else if (e.key === 'ArrowUp') this.args.onResize(w, h + step);
    else if (e.key === 'ArrowDown') this.args.onResize(w, h - step);
    else if (e.key === 'ArrowRight') this.args.onResize(w + step, h);
    else if (e.key === 'ArrowLeft') this.args.onResize(w - step, h);
    else return;
    e.preventDefault();
  };
  select = () => {
    this.selected = true;
  };

  <template>
    <svg
      class='scene'
      viewBox={{this.viewBox}}
      role='group'
      aria-label='The banner at real size between a 6 ft silhouette and a 5 ft 3 in silhouette. Drag the banner corner to resize it.'
      {{onPointerDown this.down}}
      {{on 'pointermove' this.move}}
      {{on 'pointerup' this.end}}
      {{on 'pointercancel' this.end}}
    >
      {{! ruler: cm on the left, ft on the right }}
      <line class='rule' x1='0' x2='0' y1='0' y2={{this.rulerTop}} />
      {{#each this.ticks as |t|}}
        <line class='rule' x1={{t.x1}} x2='0' y1={{t.y}} y2={{t.y}} />
        {{#if t.label}}
          <text class='label end' x='-95' y={{t.y}} dy='24'>{{t.label}}</text>
        {{/if}}
      {{/each}}
      {{#each this.feet as |f|}}
        <line class='rule' x1='0' x2='40' y1={{f.y}} y2={{f.y}} />
        <text class='label' x='55' y={{f.y}} dy='24'>{{f.label}}</text>
      {{/each}}

      {{#each this.people as |p|}}
        <line
          class='height-line'
          x1='0'
          x2={{this.lineEnd}}
          y1={{p.lineY}}
          y2={{p.lineY}}
        />
        <path class='person' d={{p.d}} aria-hidden='true' />
        <text
          class='label middle'
          x={{p.labelX}}
          y={{this.labelY}}
        >{{p.label}}</text>
      {{/each}}

      <g data-banner>
        <BannerPrint
          @src={{@src}}
          @x={{this.bannerX}}
          @y={{this.bannerY}}
          @w={{@w}}
          @h={{@h}}
          @artW={{@artW}}
          @artH={{@artH}}
          @bleed={{@bleed}}
          @bg={{@bg}}
          @safeLabel={{@safeLabel}}
          @safeSide={{@safeSide}}
          @safeBottom={{@safeBottom}}
        />
      </g>
      <g
        class='banner {{if this.selected "selected"}}'
        data-banner
        tabindex='0'
        role='button'
        aria-label='Banner, {{this.sizeLabel}}. Plus and minus resize; arrow keys change width and height.'
        {{on 'focus' this.select}}
        {{on 'keydown' this.key}}
      >
        <rect
          class='base'
          x={{this.base.x}}
          y={{this.base.y}}
          width={{this.base.w}}
          height={{this.base.h}}
          rx='12'
          role='presentation'
        />
        {{#if this.selected}}
          <rect
            class='frame'
            x={{this.bannerX}}
            y={{this.bannerY}}
            width={{@w}}
            height={{@h}}
            role='presentation'
          />
        {{/if}}
        <circle
          class='handle'
          cx={{this.handle.x}}
          cy={{this.handle.y}}
          r='45'
          data-resize-handle
          role='presentation'
        />
      </g>
      <text
        class='label middle strong'
        x={{this.sizeCenter}}
        y={{this.labelY}}
      >{{this.sizeLabel}}</text>
      <line class='ground' x1='-420' x2={{this.lineEnd}} y1='0' y2='0' />
    </svg>
    <style scoped>
      .scene {
        display: block;
        width: 100%;
        height: 100%;
        touch-action: none;
        user-select: none;
      }
      .rule {
        stroke: var(--muted-foreground);
        stroke-width: 4;
      }
      .height-line {
        stroke: var(--muted-foreground);
        stroke-width: 3;
        stroke-dasharray: 18 14;
        opacity: 0.6;
      }
      .person {
        fill: var(--foreground);
        fill-opacity: 0.78;
        stroke: var(--foreground);
        stroke-opacity: 0.78;
        stroke-width: 10;
        stroke-linejoin: round;
      }
      .label {
        fill: var(--muted-foreground);
        font-family: var(--boxel-font-family-mono, monospace);
        font-size: 72px;
      }
      .label.end {
        text-anchor: end;
      }
      .label.middle {
        text-anchor: middle;
      }
      .label.strong {
        fill: var(--foreground);
        font-weight: 600;
      }
      .banner {
        outline: none;
      }
      .base {
        fill: var(--foreground);
      }
      .frame {
        fill: none;
        stroke: var(--ring, var(--primary));
        stroke-width: 8;
        stroke-dasharray: 24 16;
        pointer-events: none;
      }
      .banner:focus-visible .frame {
        stroke-width: 14;
      }
      .handle {
        fill: var(--primary);
        stroke: var(--primary-foreground);
        stroke-width: 8;
        cursor: move;
      }
      .ground {
        stroke: var(--border);
        stroke-width: 6;
      }
    </style>
  </template>
}

// The banner on its own, filling the stage.
class BannerAlone extends GlimmerComponent<{ Args: PrintArgs }> {
  get viewBox() {
    let pad = this.args.bleed + 10;
    return `${-pad} ${-pad} ${this.args.w + 2 * pad} ${this.args.h + 2 * pad}`;
  }
  <template>
    <svg
      class='alone'
      viewBox={{this.viewBox}}
      role='img'
      aria-label='The banner on its own, with its safe area marked'
    >
      <BannerPrint
        @src={{@src}}
        @x={{0}}
        @y={{0}}
        @w={{@w}}
        @h={{@h}}
        @artW={{@artW}}
        @artH={{@artH}}
        @bleed={{@bleed}}
        @bg={{@bg}}
        @safeLabel={{@safeLabel}}
        @safeSide={{@safeSide}}
        @safeBottom={{@safeBottom}}
      />
    </svg>
    <style scoped>
      .alone {
        display: block;
        height: min(80vh, 60rem);
        max-width: 100%;
      }
    </style>
  </template>
}

// Common roll-up sizes, finished (before bleed), in mm.
const TEMPLATES = [
  { label: '2 × 6 ft', w: 609.6, h: 1828.8 },
  { label: '60 × 160 cm', w: 600, h: 1600 },
  { label: '80 × 200 cm', w: 800, h: 2000 },
  { label: '85 × 200 cm', w: 850, h: 2000 },
  { label: '100 × 200 cm', w: 1000, h: 2000 },
];

// Runs again whenever the linked artwork loads or is swapped for another file.
const onArtwork = modifier(
  (_el: Element, [url, read]: [string, () => void]) => {
    if (url) read();
  },
);

const SVG_NS = 'http://www.w3.org/2000/svg';

// The artwork's own file fitted into the print, as the preview fits it: an SVG
// of the real size, bleed included, filled with the background colour, holding
// the artwork re-cut to the bleed asked for. All in mm.
export function printSvg(
  artwork: string,
  print: {
    outW: number;
    outH: number;
    artW: number;
    artH: number;
    bleed: number;
    bg: string;
  },
): string {
  let { outW, outH, artW, artH, bleed, bg } = print;
  let doc = new DOMParser().parseFromString(artwork, 'image/svg+xml');
  let art = doc.documentElement;
  let box = (art.getAttribute('viewBox') ?? '')
    .trim()
    .split(/[\s,]+/)
    .map(Number);
  let [x, y, vw, vh] = box as [number, number, number, number];
  if (box.length !== 4 || !box.every(Number.isFinite) || vw <= 0 || vh <= 0)
    throw new Error('The artwork has no viewBox to re-cut.');
  let u = vw / (artW + 2 * FILE_BLEED_MM); // file units per mm
  let o = (FILE_BLEED_MM - bleed) * u;
  let size = { width: round3(outW), height: round3(outH) };
  // The cut is made around the artwork, whose own viewBox stays as it was:
  // lengths in it given as percentages are measured against that.
  setAttributes(art, { x, y, width: vw, height: vh });
  let cut = doc.createElementNS(SVG_NS, 'svg');
  setAttributes(cut, {
    ...size,
    viewBox: `${x + o} ${y + o} ${(artW + 2 * bleed) * u} ${(artH + 2 * bleed) * u}`,
    preserveAspectRatio: 'xMidYMid meet',
  });
  let page = doc.createElementNS(SVG_NS, 'svg');
  setAttributes(page, {
    width: `${size.width}mm`,
    height: `${size.height}mm`,
    viewBox: `0 0 ${size.width} ${size.height}`,
  });
  let paper = doc.createElementNS(SVG_NS, 'rect');
  setAttributes(paper, { ...size, fill: bg });
  doc.replaceChild(page, art);
  cut.append(art);
  page.append(paper, cut);
  return new XMLSerializer().serializeToString(doc);
}

// The artwork's background as a colour both an SVG and a canvas can fill with:
// a canvas ignores `none`, or a gradient, and fills with black instead.
export function paperColour(fill: string | null | undefined): string {
  if (fill === 'none') return 'transparent';
  return fill && CSS.supports('color', fill) ? fill : '#ffffff';
}

function setAttributes(el: Element, attributes: Record<string, unknown>) {
  for (let [name, value] of Object.entries(attributes)) {
    el.setAttribute(name, String(value));
  }
}

// A canvas PNG doesn't say how big it prints, so this adds the pHYs chunk that
// does. It goes right after the header chunk, which always ends at byte 33.
export function withPngDpi(png: Uint8Array, dpi: number) {
  let chunk = new Uint8Array(21);
  let view = new DataView(chunk.buffer);
  let perMetre = Math.round(dpi / 0.0254);
  view.setUint32(0, 9); // data length
  chunk.set(new TextEncoder().encode('pHYs'), 4);
  view.setUint32(8, perMetre);
  view.setUint32(12, perMetre);
  chunk[16] = 1; // the unit is the metre
  view.setUint32(17, crc32(chunk.subarray(4, 17)));
  let out = new Uint8Array(png.length + chunk.length);
  out.set(png.subarray(0, 33));
  out.set(chunk, 33);
  out.set(png.subarray(33), 33 + chunk.length);
  return out;
}

function crc32(bytes: Uint8Array) {
  let crc = ~0;
  for (let byte of bytes) {
    crc ^= byte;
    for (let i = 0; i < 8; i++) {
      crc = (crc >>> 1) ^ (crc & 1 ? 0xedb88320 : 0);
    }
  }
  return ~crc >>> 0;
}

class Isolated extends Component<typeof Bunting> {
  @tracked artBg = '#ffffff';
  @tracked pngDpi = 50; // PNG pixels per real-life inch
  @tracked busy = false;
  @tracked error = '';
  @tracked bannerOnly = false;

  showScene = () => (this.bannerOnly = false);
  showBanner = () => (this.bannerOnly = true);

  async readArtText() {
    let res = await fetch(artUrl(this.args.model));
    if (!res.ok) throw new Error(`Could not read the artwork (${res.status}).`);
    return res.text();
  }
  // The colour of the artwork's full-bleed background (its first rect), used to
  // extend the edge when the bleed asked for is wider than the file's own.
  readArtBg = async () => {
    try {
      let doc = new DOMParser().parseFromString(
        await this.readArtText(),
        'image/svg+xml',
      );
      this.artBg = paperColour(
        doc.documentElement.querySelector('rect')?.getAttribute('fill'),
      );
    } catch {
      this.artBg = paperColour(null);
    }
  };

  // the size the artwork is laid out for, before bleed
  get artW() {
    return (this.args.model.widthCm ?? 0) * 10;
  }
  get artH() {
    return (this.args.model.heightCm ?? 0) * 10;
  }
  // Each length is a LengthField on the card, in its own unit; these read it in
  // mm, falling back to the artwork's size and the usual margins when unset.
  get w() {
    return clamp(lengthMm(this.args.model.printWidth) ?? this.artW, 100, 5000);
  }
  get h() {
    return clamp(lengthMm(this.args.model.printHeight) ?? this.artH, 100, 5000);
  }
  get bleedMm() {
    return clamp(lengthMm(this.args.model.bleed) ?? FILE_BLEED_MM, 0, 100);
  }
  get safeSideMm() {
    return clamp(lengthMm(this.args.model.safeSide) ?? 40, 0, 500);
  }
  // never less than the stand's cassette, which hides the bottom of the print
  get safeBottomMm() {
    return clamp(lengthMm(this.args.model.safeBottom) ?? 110, BASE_MM, 1000);
  }
  get uW() {
    return unitOf(this.args.model.printWidth);
  }
  get uH() {
    return unitOf(this.args.model.printHeight);
  }
  get size() {
    return showSize(this.w, this.uW, this.h, this.uH);
  }
  get wCm() {
    return round1(this.w / 10);
  }
  get hCm() {
    return round1(this.h / 10);
  }
  get templates() {
    return TEMPLATES.map((t) => ({
      ...t,
      active: Math.abs(t.w - this.w) < 5 && Math.abs(t.h - this.h) < 5, // 61 × 183 cm counts as 2 × 6 ft
      pick: () => this.resizeTo(t.w, t.h),
    }));
  }
  get mismatch() {
    return (
      this.artW > 0 && Math.abs(this.w / this.h - this.artW / this.artH) > 0.01
    );
  }
  get artSize() {
    return showSize(this.artW, this.uW, this.artH, this.uH);
  }
  // the real-life print, bleed included: what the PNG is in proportion to
  get outW() {
    return this.w + 2 * this.bleedMm;
  }
  get outH() {
    return this.h + 2 * this.bleedMm;
  }
  // The PNG is the real print scaled down: every mm becomes pngDpi / 25.4 px,
  // so a bigger banner gives a bigger PNG in the same proportion.
  get pngWidth() {
    return Math.round((this.outW / 25.4) * this.pngDpi);
  }
  get pngHeight() {
    return Math.round((this.outH / 25.4) * this.pngDpi);
  }
  // the highest dpi a browser can draw at this print size
  get maxDpi() {
    let wIn = this.outW / 25.4;
    let hIn = this.outH / 25.4;
    return Math.floor(
      Math.min(
        MAX_SIDE / Math.max(wIn, hIn),
        Math.sqrt(MAX_AREA / (wIn * hIn)),
      ),
    );
  }
  get overLimit() {
    return this.pngDpi > this.maxDpi;
  }
  get safeSize() {
    let sw = Math.max(this.w - 2 * this.safeSideMm, 0);
    let sh = Math.max(this.h - this.safeSideMm - this.safeBottomMm, 0);
    let u = unitOf(this.args.model.safeSide);
    return showSize(sw, u, sh, u);
  }
  get fileName() {
    let bleed = this.bleedMm ? `-bleed-${this.bleedMm}mm` : '-no-bleed';
    return `${slug(this.args.model.cardTitle ?? 'bunting')}-${this.wCm}x${this.hCm}cm${bleed}`;
  }

  // Drag and the size pills write the card's width and height, each kept in
  // the unit it already uses.
  resizeTo = (wMm: number, hMm: number) => {
    let m = this.args.model;
    m.printWidth = new LengthField({
      value: exactInUnit(clamp(wMm, 100, 5000), unitOf(m.printWidth)),
      unit: unitOf(m.printWidth),
    });
    m.printHeight = new LengthField({
      value: exactInUnit(clamp(hMm, 100, 5000), unitOf(m.printHeight)),
      unit: unitOf(m.printHeight),
    });
  };
  setPngDpi = (e: Event) => {
    let v = parseFloat((e.target as HTMLInputElement).value);
    if (Number.isFinite(v) && v > 0) this.pngDpi = clamp(v, 5, 1200);
  };

  // The print as it is right now. A download reads this once, before it waits
  // for the artwork, so an edit made meanwhile can't change half of it.
  get print() {
    return {
      outW: this.outW,
      outH: this.outH,
      artW: this.artW,
      artH: this.artH,
      bleed: this.bleedMm,
      bg: this.artBg,
    };
  }

  downloadSvg = async () => {
    this.error = '';
    try {
      let { print, fileName } = this;
      let svg = printSvg(await this.readArtText(), print);
      save(new Blob([svg], { type: 'image/svg+xml' }), `${fileName}.svg`);
    } catch (e) {
      this.error = e instanceof Error ? e.message : String(e);
    }
  };
  // The PNG is the real-life print: width × height plus bleed, the artwork
  // fitted in it the same way as on screen.
  downloadPng = async () => {
    this.busy = true;
    this.error = '';
    try {
      if (this.overLimit) {
        throw new Error(
          `${this.pngWidth} × ${this.pngHeight} px is more than a browser can draw. Use ${this.maxDpi} dpi or less, or the SVG.`,
        );
      }
      let { pngWidth: pw, pngHeight: ph, pngDpi, fileName } = this;
      let { artW, artH, bleed: b, bg } = this.print;
      let img = await loadImage(artUrl(this.args.model));
      let { canvas, ctx } = makeCanvas(pw, ph);
      ctx.fillStyle = bg;
      ctx.fillRect(0, 0, pw, ph);
      // the visible artwork (trim plus bleed) fitted into the print, px per artwork mm
      let k = Math.min(pw / (artW + 2 * b), ph / (artH + 2 * b));
      let x = (pw - (artW + 2 * b) * k) / 2 - (FILE_BLEED_MM - b) * k;
      let y = (ph - (artH + 2 * b) * k) / 2 - (FILE_BLEED_MM - b) * k;
      ctx.drawImage(
        img,
        x,
        y,
        (artW + 2 * FILE_BLEED_MM) * k,
        (artH + 2 * FILE_BLEED_MM) * k,
      );
      let png = new Uint8Array(await (await toBlob(canvas)).arrayBuffer());
      save(
        new Blob([withPngDpi(png, pngDpi)], { type: 'image/png' }),
        `${fileName}.png`,
      );
    } catch (e) {
      this.error = e instanceof Error ? e.message : String(e);
    } finally {
      this.busy = false;
    }
  };

  <template>
    <article class='bunting' {{onArtwork (artUrl @model) this.readArtBg}}>
      <div class='stage-col'>
        <div class='view-toggle' role='group' aria-label='View'>
          <button
            type='button'
            aria-pressed={{if this.bannerOnly 'false' 'true'}}
            {{on 'click' this.showScene}}
          >With people</button>
          <button
            type='button'
            aria-pressed={{if this.bannerOnly 'true' 'false'}}
            {{on 'click' this.showBanner}}
          >Banner only</button>
        </div>
        <div class='stage {{if this.bannerOnly "banner-only"}}'>
          {{#if @model.artwork}}
            {{#if this.bannerOnly}}
              <BannerAlone
                @src={{artUrl @model}}
                @w={{this.w}}
                @h={{this.h}}
                @artW={{this.artW}}
                @artH={{this.artH}}
                @bleed={{this.bleedMm}}
                @bg={{this.artBg}}
                @safeLabel={{this.safeSize}}
                @safeSide={{this.safeSideMm}}
                @safeBottom={{this.safeBottomMm}}
              />
            {{else}}
              <BuntingScene
                @src={{artUrl @model}}
                @w={{this.w}}
                @h={{this.h}}
                @artW={{this.artW}}
                @artH={{this.artH}}
                @bleed={{this.bleedMm}}
                @bg={{this.artBg}}
                @safeLabel={{this.safeSize}}
                @safeSide={{this.safeSideMm}}
                @safeBottom={{this.safeBottomMm}}
                @sizeLabel={{this.size}}
                @onResize={{this.resizeTo}}
              />
            {{/if}}
          {{else}}
            <p class='hint'>Edit this card to link your SVG artwork and set the
              size it was drawn for.</p>
          {{/if}}
        </div>
      </div>
      <div class='info'>
        <h1><@fields.cardTitle /></h1>

        <div class='pills' role='group' aria-label='Common sizes'>
          {{#each this.templates as |t|}}
            <button
              type='button'
              aria-pressed={{if t.active 'true' 'false'}}
              {{on 'click' t.pick}}
            >{{t.label}}</button>
          {{/each}}
        </div>
        <label class='field'>
          <span>Width</span>
          <@fields.printWidth @format='edit' />
        </label>
        <label class='field'>
          <span>Height</span>
          <@fields.printHeight @format='edit' />
        </label>
        {{#unless this.bannerOnly}}
          <p class='hint'>Or drag the top corner. Shift keeps the shape.</p>
        {{/unless}}
        {{#if this.mismatch}}
          <p class='warn' role='status'>The artwork is made for
            {{this.artSize}}, so this size leaves empty space.</p>
        {{/if}}

        <h2>Safe area</h2>
        <label class='field'>
          <span>Top &amp; sides</span>
          <@fields.safeSide @format='edit' />
        </label>
        <label class='field'>
          <span>Bottom</span>
          <@fields.safeBottom @format='edit' />
        </label>
        <p class='hint'>Keep text and logos inside the dotted box.</p>

        <h2>Bleed</h2>
        <label class='field'>
          <span>Each edge</span>
          <@fields.bleed @format='edit' />
        </label>
        <p class='hint'>Extra edge the printer trims off. Ask them how much,
          usually 3–5 mm.</p>

        {{#if @model.artwork}}
          <div class='actions'>
            <button
              type='button'
              class='download'
              {{on 'click' this.downloadSvg}}
            >Download SVG</button>
            <button
              type='button'
              class='download secondary'
              disabled={{this.busy}}
              {{on 'click' this.downloadPng}}
            >{{if this.busy 'Rendering…' 'Download PNG'}}</button>
          </div>
          <label class='field'>
            <span>PNG dpi</span>
            <input
              type='number'
              min='5'
              max='1200'
              step='5'
              value={{this.pngDpi}}
              {{on 'change' this.setPngDpi}}
            />
            <span>{{this.pngWidth}} × {{this.pngHeight}} px</span>
          </label>
          {{#if this.overLimit}}
            <p class='warn' role='status'>Too big for the browser. Use
              {{this.maxDpi}}
              dpi or less, or send the SVG.</p>
          {{/if}}
          <p class='hint'>50 dpi to preview, 100–150 to print. The SVG is sharp
            at any size.</p>
          {{#if this.error}}
            <p class='error' role='alert'>Export failed: {{this.error}}</p>
          {{/if}}
        {{/if}}
        {{#if @model.cardInfo.notes}}
          <p class='notes'><@fields.cardInfo.notes /></p>
        {{/if}}
      </div>
    </article>
    <style scoped>
      .bunting {
        display: grid;
        grid-template-columns: minmax(0, 3fr) minmax(18rem, 2fr);
        align-items: start;
        gap: var(--boxel-sp-xl);
        padding: var(--boxel-sp-xl);
        min-height: 100%;
        background: var(--background);
        color: var(--foreground);
      }
      .stage-col {
        display: grid;
        gap: var(--boxel-sp-xs);
      }
      .view-toggle {
        display: inline-flex;
        justify-self: start;
        width: max-content;
        padding: var(--boxel-sp-5xs);
        border-radius: var(--boxel-border-radius);
        background: var(--muted);
      }
      .view-toggle button {
        padding: var(--boxel-sp-5xs) var(--boxel-sp-sm);
        border: none;
        border-radius: var(--boxel-border-radius-sm);
        background: none;
        color: var(--muted-foreground);
        font: inherit;
        font-size: var(--boxel-font-size-sm);
        cursor: pointer;
      }
      .view-toggle button[aria-pressed='true'] {
        background: var(--background);
        color: var(--foreground);
        font-weight: 600;
        box-shadow: var(--boxel-box-shadow);
      }
      .stage {
        height: 38rem;
        padding: var(--boxel-sp);
        border-radius: var(--boxel-border-radius-lg);
        background: var(--muted);
      }
      .stage.banner-only {
        display: flex;
        justify-content: center;
        height: auto;
      }
      h1 {
        margin: 0 0 var(--boxel-sp);
        font-size: var(--boxel-font-size-xl);
      }
      h2 {
        margin: var(--boxel-sp-lg) 0 0;
        font-size: var(--boxel-font-size-sm);
      }
      .pills {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xxs);
      }
      .pills button {
        padding: var(--boxel-sp-5xs) var(--boxel-sp-sm);
        border: 1px solid var(--border);
        border-radius: 999px;
        background: var(--background);
        color: var(--foreground);
        font: inherit;
        font-size: var(--boxel-font-size-xs);
        cursor: pointer;
      }
      .pills button[aria-pressed='true'] {
        border-color: var(--primary);
        background: var(--primary);
        color: var(--primary-foreground);
        font-weight: 600;
      }
      .field {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
        margin-top: var(--boxel-sp-sm);
        font-size: var(--boxel-font-size-sm);
      }
      .field > span:first-child {
        width: 5.5rem;
        color: var(--muted-foreground);
      }
      .field input {
        width: 5.5rem;
        padding: var(--boxel-sp-xxxs) var(--boxel-sp-xs);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius-sm);
        background: var(--background);
        color: var(--foreground);
        font: inherit;
      }
      .hint,
      .warn,
      .error,
      .notes {
        margin: var(--boxel-sp-xs) 0 0;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .warn {
        color: var(--foreground);
        padding: var(--boxel-sp-xxs) var(--boxel-sp-xs);
        border-left: 3px solid var(--accent);
        background: var(--muted);
      }
      .error {
        color: var(--destructive);
      }
      .actions {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xs);
        margin-top: var(--boxel-sp-lg);
      }
      .download {
        display: inline-block;
        padding: var(--boxel-sp-xs) var(--boxel-sp);
        border: 1px solid var(--primary);
        border-radius: var(--boxel-border-radius);
        background: var(--primary);
        color: var(--primary-foreground);
        font: inherit;
        font-weight: 600;
        text-decoration: none;
        cursor: pointer;
      }
      .download.secondary {
        background: none;
        border-color: var(--border);
        color: var(--foreground);
      }
      .download:disabled {
        opacity: 0.5;
        cursor: progress;
      }
      @container (max-width: 40rem) {
        .bunting {
          grid-template-columns: 1fr;
        }
      }
    </style>
  </template>
}

// A standing roll-up banner ("bunting"): one linked SVG print file, drawn with 5 mm bleed on every edge.
export class Bunting extends CardDef {
  static displayName = 'Roll-Up Banner';
  static icon = FlagIcon;
  @field artwork = linksTo(SvgDef); // a link, so the file installs with the card
  @field widthCm = contains(NumberField); // the size the artwork is laid out for, before bleed
  @field heightCm = contains(NumberField);
  @field stand = contains(StringField); // e.g. "Roll-up stand, 85 × 200 cm"
  // The size to show and export, and the print margins: each a length in its
  // own unit. Unset ones fall back to the artwork's size, 4 cm, 11 cm and 5 mm.
  @field printWidth = contains(LengthField);
  @field printHeight = contains(LengthField);
  @field safeSide = contains(LengthField); // safe area inset from the top and sides
  @field safeBottom = contains(LengthField); // safe area inset from the bottom (stand)
  @field bleed = contains(LengthField); // on each edge

  static isolated = Isolated;

  static embedded = class Embedded extends Component<typeof Bunting> {
    <template>
      <div class='row'>
        {{#if @model.artwork}}
          <img src={{artUrl @model}} alt='' />
        {{/if}}
        <div>
          <strong><@fields.cardTitle /></strong>
          <span>{{@model.widthCm}}
            ×
            {{@model.heightCm}}
            cm ·
            <@fields.stand /></span>
        </div>
      </div>
      <style scoped>
        .row {
          display: flex;
          align-items: center;
          gap: var(--boxel-sp);
          padding: var(--boxel-sp);
        }
        img {
          height: 5rem;
          width: auto;
          flex-shrink: 0;
        }
        span {
          display: block;
          font-size: var(--boxel-font-size-xs);
          color: var(--muted-foreground);
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof Bunting> {
    <template>
      <div class='tile'>
        {{#if @model.artwork}}
          <img src={{artUrl @model}} alt='' />
        {{/if}}
        <strong><@fields.cardTitle /></strong>
      </div>
      <style scoped>
        .tile {
          display: flex;
          flex-direction: column;
          align-items: center;
          gap: var(--boxel-sp-xxs);
          height: 100%;
          padding: var(--boxel-sp-xs);
          background: var(--muted);
          overflow: hidden;
        }
        img {
          flex: 1;
          min-height: 0;
          width: 100%;
          object-fit: contain;
        }
        strong {
          font-size: var(--boxel-font-size-xs);
          text-align: center;
          overflow: hidden;
          text-overflow: ellipsis;
          white-space: nowrap;
          max-width: 100%;
        }
        @container (max-height: 4rem) {
          .tile {
            flex-direction: row;
          }
          img {
            width: auto;
            height: 100%;
          }
        }
      </style>
    </template>
  };
}

// Small drawing and download helpers. The sticker card has the same ones: each
// card keeps its own copy so it can be installed without the other.
function artUrl(model: { artwork?: { url?: string | null } | null }) {
  return model.artwork?.url ?? '';
}

const round1 = (n: number) => Math.round(n * 10) / 10;
const round3 = (n: number) => Math.round(n * 1000) / 1000;
const clamp = (n: number, lo: number, hi: number) =>
  Math.min(Math.max(n, lo), hi);
const slug = (s: string) =>
  s
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '');

// Loads the SVG the same way the card's <img> does (signed in). Same-origin as
// the host, so the canvas isn't tainted.
async function loadImage(src: string) {
  let img = new Image();
  img.src = src;
  await img.decode().catch(() => {
    throw new Error('Could not load the artwork.');
  });
  return img;
}

function makeCanvas(w: number, h: number) {
  let canvas = document.createElement('canvas');
  canvas.width = w;
  canvas.height = h;
  return { canvas, ctx: canvas.getContext('2d')! };
}

function toBlob(canvas: HTMLCanvasElement) {
  return new Promise<Blob>((resolve, reject) =>
    canvas.toBlob(
      (b) => (b ? resolve(b) : reject(new Error('Canvas export failed.'))),
      'image/png',
    ),
  );
}

function svgPoint(e: PointerEvent) {
  let svg = (e.currentTarget as Element).closest('svg')!;
  return new DOMPoint(e.clientX, e.clientY).matrixTransform(
    svg.getScreenCTM()!.inverse(),
  );
}

// Dragging has to start on pointerdown, so it's wired here rather than with {{on}}.
const onPointerDown = modifier(
  (el: Element, [handler]: [(e: PointerEvent) => void]) => {
    let listener = (e: Event) => handler(e as PointerEvent);
    el.addEventListener('pointerdown', listener);
    return () => el.removeEventListener('pointerdown', listener);
  },
);

function save(blob: Blob, name: string) {
  let a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = name;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 1000);
}
