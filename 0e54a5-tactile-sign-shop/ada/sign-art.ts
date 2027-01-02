// Draws a sign as an SVG picture, to scale. A saved design is drawn from the
// layout the print file uses (layoutSvg), so a cart line, an order and the
// back office show exactly what will be printed. The catalogue tiles and
// Make your own, which have no print layout, use signSvg's simple sketch.
// One inch is K units.

import { pictogramById } from './pictograms';
import {
  SIGN_DEFAULTS,
  LOADING_STYLE,
  allStyles,
  templateById,
  type SignTemplate,
  type SignValues,
  type SignVariant,
} from './templates';
import {
  FONT_RES,
  glyphPath,
  layoutSign,
  logoBox,
  logoFromSvg,
  logoGap,
  type SignLayout,
} from './layout';
import { unicodeToCells } from './braille';
import { BUILD, clamp, logoInk } from './rules';

const K = 24;
const FONT = "'Helvetica Neue', Helvetica, Arial, sans-serif";

export interface SignArt {
  w: number;
  h: number;
  bg: string;
  ink: string;
  accent?: string;
  round?: boolean;
  radius?: number;
  frame?: boolean;
  band?: 'top' | 'bottom' | 'side';
  // the band's depth in inches (0.9 when not given)
  bandSize?: number;
  // a flush line under the words (and Braille)
  rule?: boolean;
  // the words and Braille start at the left edge instead of the middle
  align?: 'center' | 'left';
  picto?: string;
  field?: number;
  lines?: string[];
  cap?: number;
  upper?: boolean;
  tracking?: number;
  braille?: string | string[];
  sub?: string[];
  subCap?: number;
  strip?: string;
  stripH?: number;
  stand?: string;
  // the Make your own extras: a slider track, a hallway flag, an uploaded logo
  slider?: { left: string; right: string; out?: boolean };
  flag?: boolean;
  logo?: string;
  // the one color a traced logo prints in
  logoColor?: string;
  // where myoFit put the logo, in inches
  logoBox?: MyoLogoBox | null;
}

export interface MyoLogoBox {
  place: 'above' | 'beside';
  w: number;
  h: number;
  gap: number;
}

const esc = (t: string) =>
  String(t).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');

function brailleDots(
  text: string,
  cx: number,
  top: number,
  ink: string,
  start = false,
) {
  let cells = Array.from(text);
  let cellW = 0.25 * K;
  let dot = 0.1 * K;
  let r = 0.032 * K;
  // `cx` is the row's middle, or its left edge when `start`
  let x0 = start ? cx : cx - ((cells.length - 1) * cellW + dot) / 2;
  let out = '';
  cells.forEach((ch, i) => {
    let code = ch.charCodeAt(0) - 0x2800;
    if (code <= 0 || code > 0xff) return;
    [
      [0, 0],
      [0, 1],
      [0, 2],
      [1, 0],
      [1, 1],
      [1, 2],
    ].forEach(([c, row], b) => {
      if (code & (1 << b))
        out += `<circle cx="${(x0 + i * cellW + c * dot).toFixed(2)}" cy="${(top + row * dot).toFixed(2)}" r="${r.toFixed(2)}" fill="${ink}"/>`;
    });
  });
  return out;
}

function words(
  lines: string[],
  cx: number,
  top: number,
  cap: number,
  ink: string,
  o: { weight?: number; tracking?: number; upper?: boolean; start?: boolean },
) {
  let size = (cap * K) / 0.72;
  let lead = size * 1.18;
  let out = '';
  lines.forEach((line, i) => {
    let y = top + cap * K + i * lead;
    let text = o.upper === false ? line : line.toUpperCase();
    out += `<text x="${cx}" y="${y.toFixed(2)}" font-family="${FONT}" font-size="${size.toFixed(2)}" font-weight="${o.weight ?? 600}" letter-spacing="${(o.tracking ?? 0.04) * size}" text-anchor="${o.start ? 'start' : 'middle'}" fill="${ink}">${esc(text)}</text>`;
  });
  return { svg: out, bottom: top + cap * K + (lines.length - 1) * lead };
}

function pictogram(
  id: string,
  x: number,
  y: number,
  size: number,
  ink: string,
) {
  let p = pictogramById(id);
  if (!p) return '';
  let inner = p.svg
    .replace(/^<svg[^>]*>/, '')
    .replace(/<\/svg>\s*$/, '')
    .replace(/fill="#000"/g, `fill="${ink}"`);
  let [vx, vy, vw, vh] = p.viewBox;
  let s = size / Math.max(vw, vh);
  return `<g transform="translate(${x} ${y}) scale(${s}) translate(${-vx} ${-vy})">${inner}</g>`;
}

export function signSvg(o: SignArt): string {
  let W = o.w * K;
  let H = o.h * K;
  let cx = W / 2;
  let r = o.round ? W / 2 : (o.radius ?? 0.25) * K;
  let plate = o.round
    ? `<circle cx="${cx}" cy="${H / 2}" r="${W / 2}" fill="${o.bg}"/>`
    : o.flag
      ? `<path d="M0 0H${W - r}A${r} ${r} 0 0 1 ${W} ${r}V${H - r}A${r} ${r} 0 0 1 ${W - r} ${H}H0Z" fill="${o.bg}"/>`
      : `<rect width="${W}" height="${H}" rx="${r}" fill="${o.bg}"/>`;
  let frame = '';
  if (o.frame) {
    // the print layout's raised frame (layout.ts): 4 mm in from the edge, 2 mm wide
    let bw = MYO_FRAME.width * K;
    let e = MYO_FRAME.inset * K + bw / 2;
    frame = `<rect x="${e}" y="${e}" width="${W - 2 * e}" height="${H - 2 * e}" rx="${Math.max(0, r - e)}" fill="none" stroke="${o.ink}" stroke-width="${bw}"/>`;
  }
  let bandS = (o.bandSize ?? 0.9) * K;
  if (o.band)
    frame +=
      o.band === 'side'
        ? `<rect width="${bandS}" height="${H}" fill="${o.accent ?? o.ink}" clip-path="url(#p)"/>`
        : `<rect y="${o.band === 'top' ? 0 : H - bandS}" width="${W}" height="${bandS}" fill="${o.accent ?? o.ink}" clip-path="url(#p)"/>`;
  let top = o.band === 'top' ? bandS : 0;
  let left = o.band === 'side' ? bandS : 0;

  // a logo beside the words takes the left of the sign; the words center in the rest
  let lb = o.logo
    ? (o.logoBox ?? { place: 'above', w: 0.7, h: 0.7, gap: 0.28 })
    : null;
  let tx = (W + left + (lb?.place === 'beside' ? (lb.w + lb.gap) * K : 0)) / 2;
  // left-aligned words start where the centered ones' room starts
  let start = o.align === 'left';
  let wx = start
    ? left + 0.55 * K + (lb?.place === 'beside' ? (lb.w + lb.gap) * K : 0)
    : tx;
  let body = '';
  let y = 0;
  if (o.picto) {
    let field = (o.field ?? 5) * K;
    let size = Math.min(field * 0.82, W - 1.0 * K);
    body += pictogram(
      o.picto,
      tx - size / 2,
      y + (field - size) / 2,
      size,
      o.ink,
    );
    y += field + 0.35 * K;
  }
  if (o.lines?.length) {
    let cap = o.cap ?? 0.75;
    let longest = o.lines.reduce((m, l) => Math.max(m, l.length), 0);
    let room = (W - left - 1.1 * K) / K;
    let perChar = o.upper === false ? 0.78 : 0.98;
    while (
      cap > 0.3 &&
      longest * cap * perChar * (1 + (o.tracking ?? 0.04)) > room
    )
      cap -= 0.02;
    let t = words(o.lines, wx, y, cap, o.ink, { ...o, start });
    body += t.svg;
    y = t.bottom;
    let rows = o.braille
      ? ([] as string[]).concat(o.braille).filter(Boolean)
      : [];
    rows.forEach(
      (row, i) =>
        (body += brailleDots(row, wx, y + (0.42 + i * 0.4) * K, o.ink, start)),
    );
    if (rows.length) y += (0.42 + (rows.length - 1) * 0.4) * K + 0.25 * K;
    if (o.rule) {
      // the print layout's rule: 45% of the text column, 1.4 mm thick, 6 mm below
      let rw = (W - left - 1.1 * K) * 0.45;
      body += `<rect x="${(start ? wx : tx - rw / 2).toFixed(2)}" y="${(y + MYO_RULE.gap * K).toFixed(2)}" width="${rw.toFixed(2)}" height="${(MYO_RULE.thickness * K).toFixed(2)}" fill="${o.accent ?? o.ink}"/>`;
      y += (MYO_RULE.gap + MYO_RULE.thickness) * K;
    }
  }
  if (o.sub?.length) {
    let s = words(o.sub, tx, y + 0.18 * K, o.subCap ?? 0.24, o.ink, {
      weight: 500,
      tracking: 0.02,
      upper: o.upper,
    });
    body += s.svg;
    y = s.bottom;
  }
  if (o.slider) {
    let tw = W * 0.75;
    let th = H * 0.3;
    let tx = (W - tw) / 2;
    let ty = y + 0.35 * K;
    let fs = Math.min(
      th * 0.45,
      (tw / 2 / Math.max(1, o.slider.left.length, o.slider.right.length)) * 1.4,
    );
    let label = (t: string, x: number, fill: string) =>
      `<text x="${x.toFixed(2)}" y="${(ty + th / 2 + fs * 0.36).toFixed(2)}" font-family="${FONT}" font-size="${fs.toFixed(2)}" font-weight="700" text-anchor="middle" fill="${fill}">${esc(t.toUpperCase())}</text>`;
    let tabX = o.slider.out ? tx : tx + tw / 2;
    body += `<rect x="${tx}" y="${ty}" width="${tw}" height="${th}" rx="${0.12 * K}" fill="rgba(0,0,0,0.35)"/>`;
    body +=
      label(o.slider.left, tx + tw / 4, o.ink) +
      label(o.slider.right, tx + (3 * tw) / 4, o.ink);
    body +=
      `<rect x="${tabX}" y="${ty}" width="${tw / 2}" height="${th}" rx="${0.08 * K}" fill="${o.ink}"/>` +
      label('· · ·', tabX + tw / 4, o.bg);
    y = ty + th;
  }
  let reserve = o.strip
    ? ((o.stripH ?? 1.4) + 0.6) * K
    : o.band === 'bottom'
      ? bandS
      : 0;
  let shift = top + Math.max(0.4 * K, (H - reserve - top - y) / 2);
  let logo = '';
  if (o.logo && lb) {
    let [lw, lh, gap] = [lb.w * K, lb.h * K, lb.gap * K];
    let lx =
      lb.place === 'above' ? (start ? wx : tx - lw / 2) : left + 0.55 * K;
    let ly: number;
    if (lb.place === 'above') {
      // the logo, the gap and the words centered together
      ly = top + Math.max(0.4 * K, (H - reserve - top - lh - gap - y) / 2);
      shift = ly + lh + gap;
    } else {
      ly = Math.max(0.4 * K, shift + (y - lh) / 2);
    }
    logo = `<image x="${lx.toFixed(2)}" y="${ly.toFixed(2)}" width="${lw.toFixed(2)}" height="${lh.toFixed(2)}" href="${svgUri(logoInColor(o.logo, o.logoColor))}"/>`;
  }
  body = `<g transform="translate(0 ${shift.toFixed(2)})">${body}</g>${logo}`;
  if (o.strip) {
    let sw = W - 1.0 * K;
    let sh = (o.stripH ?? 1.4) * K;
    let sx = 0.5 * K;
    let sy = H - sh - 0.5 * K;
    let fs = (0.34 * K) / 0.72;
    body += `<rect x="${sx - 0.08 * K}" y="${sy - 0.08 * K}" width="${sw + 0.16 * K}" height="${sh + 0.16 * K}" rx="${0.1 * K}" fill="rgba(0,0,0,0.35)"/>`;
    body += `<rect x="${sx}" y="${sy}" width="${sw}" height="${sh}" rx="${0.06 * K}" fill="#FBFAF6"/>`;
    body += `<text x="${cx}" y="${(sy + sh / 2 + fs * 0.36).toFixed(2)}" font-family="${FONT}" font-size="${fs.toFixed(2)}" font-weight="500" text-anchor="middle" fill="#1B1D21">${esc(o.strip)}</text>`;
  }
  let sheen = `<rect width="${W}" height="${H * 0.5}" fill="url(#s)" clip-path="url(#p)"/>`;
  let defs = `<defs><clipPath id="p">${plate.replace(/fill="[^"]*"/, '')}</clipPath><linearGradient id="s" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity="0.07"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></linearGradient></defs>`;
  if (o.stand)
    return standSvg(W, H, K, defs, `${plate}${sheen}${frame}${body}`, o.stand);
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${W} ${H}" width="${W}" height="${H}">${defs}${plate}${sheen}${frame}${body}</svg>`;
}

// A desk plate leaning back in a wooden base; `unit` is one inch in W/H units.
function standSvg(
  W: number,
  H: number,
  unit: number,
  defs: string,
  face: string,
  stand: string,
) {
  let lean = 0.8;
  let e = 0.16 * unit;
  let over = 0.3 * unit;
  let faceH = H * lean;
  let fb = e + faceH;
  let top = 0.38 * unit;
  let front = 0.62 * unit;
  let total = fb + top + front;
  return (
    `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${-over} 0 ${W + 2 * over} ${total}" width="${((W + 2 * over) * K) / unit}" height="${(total * K) / unit}">${defs}` +
    `<path d="M${0.12 * unit} 0 L${W - 0.12 * unit} 0 L${W} ${e} L0 ${e} Z" fill="#55585C"/>` +
    `<g transform="translate(0 ${e}) scale(1 ${lean})">${face}</g>` +
    `<path d="M${-over + 0.2 * unit} ${fb - 0.05 * unit} L${W + over - 0.2 * unit} ${fb - 0.05 * unit} L${W + over} ${fb + top} L${-over} ${fb + top} Z" fill="#9A6B47"/>` +
    `<rect x="0" y="${fb - 0.05 * unit}" width="${W}" height="${0.1 * unit}" fill="#000" opacity="0.28"/>` +
    `<rect x="${-over}" y="${fb + top}" width="${W + 2 * over}" height="${front}" fill="${stand}"/></svg>`
  );
}

const SHEEN =
  '<linearGradient id="s" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity="0.07"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></linearGradient>';

// A laid-out sign as a picture, in plate millimeters: the plate, its flush
// accents, the raised letters as their own outlines, the Braille dots, the
// symbol and the logo, each where the print file puts it.
export function layoutSvg(
  layout: SignLayout,
  v: SignValues,
  o: { stand?: string } = {},
) {
  let { width: W, height: H } = layout;
  let n = (x: number) => x.toFixed(2);
  let r = clamp(v.cornerRadiusMm, 0, Math.min(W, H) / 2);
  let plate = `<rect width="${n(W)}" height="${n(H)}" rx="${n(r)}" fill="${v.backingColor}"/>`;
  let defs = `<defs><clipPath id="p"><rect width="${n(W)}" height="${n(H)}" rx="${n(r)}"/></clipPath>${SHEEN}</defs>`;
  let sheen = `<rect width="${n(W)}" height="${n(H / 2)}" fill="url(#s)" clip-path="url(#p)"/>`;
  let face = '';
  for (let a of layout.accents) {
    face +=
      a.kind === 'rect'
        ? `<rect x="${n(a.x)}" y="${n(a.y)}" width="${n(a.w)}" height="${n(a.h)}" fill="${v.inlayColor}"${a.clipToPlate ? ' clip-path="url(#p)"' : ''}/>`
        : `<svg x="${n(a.x)}" y="${n(a.y)}" width="${n(a.w)}" height="${n(a.h)}" viewBox="${a.viewBox.join(' ')}" preserveAspectRatio="none"><path d="${esc(a.d)}" fill="${v.inlayColor}"/></svg>`;
  }
  if (layout.border) {
    let { inset, width: bw } = layout.border;
    let e = inset + bw / 2;
    face += `<rect x="${n(e)}" y="${n(e)}" width="${n(W - 2 * e)}" height="${n(H - 2 * e)}" rx="${n(Math.max(0, r - e))}" fill="none" stroke="${v.raisedColor}" stroke-width="${n(bw)}"/>`;
  }
  if (layout.pictogram)
    face += pictogram(
      layout.pictogram.id,
      layout.pictogram.x,
      layout.pictogram.y,
      layout.pictogram.size,
      v.raisedColor,
    );
  let glyphs = (list: SignLayout['tactile']['glyphs'], fill: string) =>
    list.length
      ? `<g fill="${fill}">${list.map((g) => `<path transform="translate(${n(g.x)} ${n(g.baseline)}) scale(${(g.size / FONT_RES).toFixed(5)} ${(-g.size / FONT_RES).toFixed(5)})" d="${glyphPath(g.char)}"/>`).join('')}</g>`
      : '';
  face +=
    glyphs(layout.visual.glyphs, v.inlayColor) +
    glyphs(layout.tactile.glyphs, v.raisedColor);
  let dot = n(BUILD.dotBase / 2);
  if (layout.braille.dots.length)
    face += `<g fill="${v.raisedColor}">${layout.braille.dots.map((d) => `<circle cx="${n(d.x)}" cy="${n(d.y)}" r="${dot}"/>`).join('')}</g>`;
  if (layout.logo?.fits) {
    let l = layout.logo;
    face += `<svg x="${n(l.x)}" y="${n(l.y)}" width="${n(l.w)}" height="${n(l.h)}" viewBox="${l.viewBox.join(' ')}"><path d="${esc(l.d)}" fill="${logoInk(v)}"/></svg>`;
  }
  if (o.stand) return standSvg(W, H, 25.4, defs, plate + sheen + face, o.stand);
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${n(W)} ${n(H)}" width="${n((W / 25.4) * K)}" height="${n((H / 25.4) * K)}">${defs}${plate}${sheen}${face}</svg>`;
}

// A traced logo is one unpainted path: give it the color it prints in. A
// file with its own fills (an older, untraced upload) is drawn as it is.
export function logoInColor(svg: string, color?: string) {
  return color && !/\sfill=/.test(svg)
    ? svg.replace(/<path /g, `<path fill="${color}" `)
    : svg;
}

export function svgUri(svg: string) {
  return `data:image/svg+xml;utf8,${encodeURIComponent(svg)}`;
}

// A style's picture in a palette, at its first (or given) variant.
export function styleArt(
  style: SignTemplate | string,
  colors: { backingColor: string; raisedColor: string; inlayColor?: string },
  opts: { variant?: SignVariant; braille?: string } = {},
): SignArt {
  let t =
    typeof style === 'string' ? (templateById(style) ?? LOADING_STYLE) : style;
  let v = opts.variant ?? t.variants[0];
  let values = t.values;
  let plate = values.kind === 'plate';
  let visual = (values.visualText ?? '').split('\n').filter(Boolean);
  let tactile = (values.tactileText ?? '').split('\n').filter(Boolean);
  let art: SignArt = {
    w: v.widthIn,
    h: v.heightIn,
    bg: colors.backingColor,
    ink: colors.raisedColor,
    accent: colors.inlayColor,
  };
  if (values.pictogram) {
    art.picto = values.pictogram;
    art.field = plate
      ? Math.min(3, v.widthIn - 1.5)
      : Math.min(6, v.heightIn * 0.6);
  }
  if (plate) {
    art.lines = visual.slice(0, 1);
    art.sub = visual.slice(1);
    art.upper = /only|smoking/i.test(visual[0] ?? '') ? true : false;
    art.cap = v.heightIn <= 2 ? 0.42 : 0.5;
    art.tracking = art.upper ? 0.06 : 0;
    art.radius = 0.08;
    if (t.id === 'desk-nameplate') art.stand = '#7A5235';
  } else {
    art.lines = tactile;
    art.cap = t.values.capHeightMm && t.values.capHeightMm > 22 ? 1 : 0.7;
    art.braille = opts.braille;
    if (t.id === 'room-strip') {
      art.strip = visual[0];
      art.stripH = 1.4;
    } else if (visual.length) {
      art.sub = visual;
      art.subCap = 0.2;
    }
    if (t.id === 'stairs' || t.id === 'fire-stairs') art.band = 'bottom';
  }
  return art;
}

// ---- Make your own: its shapes, colourways and the one drawing of a design ----

// Sign colourways are data (printed plastic), so they are literal colours.
export const LIGHT_INK = '#F4F1EA';
export const DARK_INK = '#1B1B1B';
export const COLOURWAYS = [
  { name: 'Paper', bg: '#F3F2EE', ink: 'dark' },
  { name: 'Graphite', bg: '#24272D', ink: 'light' },
  { name: 'Navy', bg: '#1E2A44', ink: 'light' },
  { name: 'Forest', bg: '#1F3B2F', ink: 'light' },
  { name: 'Cobalt', bg: '#2F4BE0', ink: 'light' },
  { name: 'Tangerine', bg: '#FF6A3D', ink: 'dark' },
  { name: 'Lime', bg: '#C8F06A', ink: 'dark' },
  { name: 'Lilac', bg: '#C9B8FF', ink: 'dark' },
];
// radius in inches; -1 is a pill (half the height), round is a circle
export const SHAPES = [
  { value: 'square', title: 'Square edge', radius: 0.08 },
  { value: 'rounded', title: 'Rounded', radius: 0.35 },
  { value: 'pill', title: 'Pill', radius: -1 },
  { value: 'round', title: 'Round', radius: 0 },
  { value: 'slider', title: 'In / out slider', radius: 0.08 },
  { value: 'flag', title: 'Hallway flag', radius: 0.08 },
];

// The largest cap height (inches) the words fit at on a w × h sign.
// `gap` is the letter spacing's extra gap per letter, in inches.
export function largestCap(
  lines: string[],
  w: number,
  h: number,
  braille: boolean,
  gap = 0,
) {
  let longest = lines.reduce((m, l) => Math.max(m, l.trim().length), 0);
  if (!longest) return 2;
  // raised sans capitals average about 0.7 of their height in width
  let byWidth = (w - 1.1 - longest * gap) / (longest * 0.7);
  let rows = lines.length * 1.64 + (braille ? 0.9 : 0);
  let byHeight = (h - 0.8) / rows;
  return Math.min(2, byWidth, byHeight);
}

const viewBoxOf = (svg: string) =>
  /viewBox="([\d.\s-]+)"/.exec(svg)?.[1]?.trim().split(/\s+/).map(Number) ?? [
    0, 0, 1, 1,
  ];

// Make your own's letter size with its logo on the sign: the logo at its
// medium size, above the words or beside them on the left, with the same
// sizes and gap the print layout uses (layout.ts). Its letters grow to fill
// the sign, so Auto takes above while the letters stay at least `min` tall
// there, else beside; `fits` is false when neither leaves them that big.
// The letter and finish choices (`s`, the editor state) take their room first: the frame, a
// band and the rule. A chosen letter size is the size, when it fits.
export function myoFit(
  lines: string[],
  w0: number,
  h0: number,
  braille: boolean,
  min: number,
  logo?: string | null,
  place?: string,
  s: Record<string, any> = {},
) {
  let o = myoOptions(s);
  let w = w0 - o.trimW;
  let h = h0 - o.trimH;
  let fixed = (cap: number) =>
    o.cap
      ? { cap: o.cap, fits: cap >= o.cap && o.cap >= min }
      : { cap, fits: cap >= min };
  let bare = largestCap(lines, w, h, braille, o.gapIn);
  if (!logo) return { ...fixed(bare), box: null as MyoLogoBox | null };
  let b = logoBox(viewBoxOf(logo), 'm', (w - 1.1) * 25.4);
  let gap = logoGap('flush') / 25.4;
  let [lw, lh] = [b.w / 25.4, b.h / 25.4];
  let above = largestCap(lines, w, h - lh - gap, braille, o.gapIn);
  let beside = largestCap(lines, w - lw - gap, h, braille, o.gapIn);
  let need = o.cap ?? min;
  let pick: MyoLogoBox['place'] =
    place === 'above' || place === 'beside'
      ? place
      : above >= need || above >= beside
        ? 'above'
        : 'beside';
  return {
    ...fixed(pick === 'above' ? above : beside),
    box: { place: pick, w: lw, h: lh, gap },
  };
}

// ---- Make your own's letter and finish choices: the sign pages' own (Signs/*/program.sign.js), in inches ----
const MM = 1 / 25.4;
export const LETTER_SIZES: Record<string, number> = {
  Small: 16 * MM,
  Standard: 19 * MM,
  Large: 25.4 * MM,
  'Extra large': 38 * MM,
};
export const SPACINGS: Record<string, number> = {
  Snug: 3.2 * MM,
  Standard: 3.6 * MM,
  Airy: 5 * MM,
};
export const TOUCHES = [
  { value: 'none', label: 'None' },
  { value: 'rule', label: 'Underline' },
  { value: 'top band', label: 'Color band, top' },
  { value: 'bottom band', label: 'Color band, bottom' },
  { value: 'side band', label: 'Color band, side' },
];
// the letter and finish choices fit a flat plate; its corners are the shape (square edge, rounded, pill)
export const MYO_OPTION_SHAPES = ['square', 'rounded', 'pill'];
const MYO_FRAME = { inset: 4 * MM, width: 2 * MM };
const MYO_RULE = { gap: 6 * MM, thickness: 1.4 * MM };
// the print layout keeps the words 16 mm in from a frame instead of 9.5 mm (rules.ts)
const FRAME_TRIM = 2 * (16 - 9.5) * MM;

// What a state's letter and finish choices mean for the drawing and the fit.
// Every default draws the sign as it was before them, so older designs keep their look.
export function myoOptions(s: Record<string, any>) {
  let band = /^(top|bottom|side) band$/.exec(String(s.touch ?? ''))?.[1] as
    | 'top'
    | 'bottom'
    | 'side'
    | undefined;
  let bandSize = band === 'side' ? 14 * MM : 12 * MM;
  let rule = s.touch === 'rule';
  return {
    // a named size, or the height the shopper dragged to (Custom)
    cap: (LETTER_SIZES[s.letterSize] ??
      (s.letterSize === 'Custom' && Number(s.letterHeight) > 0
        ? Number(s.letterHeight)
        : undefined)) as number | undefined,
    // the sketch's Standard spacing is the sign pages' Standard: others add or take the difference
    gapIn: (SPACINGS[s.spacing] ?? SPACINGS.Standard) - SPACINGS.Standard,
    frame: Boolean(s.frame),
    band,
    bandSize,
    rule,
    align: s.align === 'left' ? ('left' as const) : ('center' as const),
    trimW: (s.frame ? FRAME_TRIM : 0) + (band === 'side' ? bandSize : 0),
    trimH:
      (s.frame ? FRAME_TRIM : 0) +
      (band === 'top' || band === 'bottom' ? bandSize : 0) +
      (rule ? MYO_RULE.gap + MYO_RULE.thickness : 0),
  };
}

// self-check: defaults change nothing; a chosen letter size too big for the sign doesn't fit
{
  let plain = myoFit(['Wellness Room'], 8, 4, true, 0.625);
  let same = myoFit(['Wellness Room'], 8, 4, true, 0.625, null, undefined, {
    letterSize: 'Auto',
    spacing: 'Standard',
    touch: 'none',
    frame: false,
  });
  console.assert(
    plain.cap === same.cap && plain.fits === same.fits,
    'myoFit: the default choices change the fit',
  );
  console.assert(
    !myoFit(['Wellness Room'], 8, 4, true, 0.625, null, undefined, {
      letterSize: 'Extra large',
    }).fits,
    'myoFit: Extra large fits on 8 × 4',
  );
  console.assert(
    myoFit(['Wellness Room'], 8, 4, true, 0.625, null, undefined, {
      letterSize: 'Small',
      frame: true,
      touch: 'top band',
    }).fits,
    'myoFit: Small with a frame and band doesn’t fit on 8 × 4',
  );
}

// A colour saved as a value (#hex or a CSS name) or by colourway name
// ('Forest', or 'light'/'dark' for the raised ink).
export function paint(c: string | null | undefined, fallback: string): string {
  let v = String(c ?? '').trim();
  if (/^#[0-9a-f]{3,8}$/i.test(v)) return v;
  if (v === 'light') return LIGHT_INK;
  if (v === 'dark') return DARK_INK;
  let way = COLOURWAYS.find((x) => x.name.toLowerCase() === v.toLowerCase());
  if (way) return way.bg;
  return /^[a-z]+$/i.test(v) ? v : fallback;
}

// A Make your own editor state (the saved `paramValues`) as a picture.
export function myoArt(
  s: Record<string, any>,
  o: {
    w: number;
    h: number;
    bg: string;
    ink: string;
    lines?: string[];
    braille?: string;
    logo?: string | null;
    logoColor?: string;
  },
): SignArt {
  let shape = SHAPES.find((x) => x.value === s.shape) ?? SHAPES[0];
  let words =
    o.lines ??
    ((s.lines ?? []) as string[]).map((l) => String(l).trim()).filter(Boolean);
  let upper = Boolean(s.marksRoom);
  let opts = MYO_OPTION_SHAPES.includes(shape.value) ? s : {};
  let more = myoOptions(opts);
  let art: SignArt = {
    w: o.w,
    h: shape.value === 'round' ? o.w : o.h,
    bg: o.bg,
    ink: o.ink,
    round: shape.value === 'round',
    radius: shape.radius < 0 ? o.h / 2 : shape.radius,
    upper,
    logo: o.logo || undefined,
    logoColor: o.logoColor ?? o.ink,
    frame: more.frame,
    band: more.band,
    bandSize: more.bandSize,
    rule: more.rule,
    align: more.align,
  };
  if (shape.value === 'slider') {
    let name = String(s.sliderName ?? '').trim();
    art.lines = name ? [name] : [];
    art.cap = 0.5;
    art.slider = {
      left: String(s.sliderLeft ?? ''),
      right: String(s.sliderRight ?? ''),
      out: false,
    };
    return art;
  }
  if (shape.value === 'flag') {
    let arrow = s.arrow === 'left' ? '← ' : '';
    let tail = s.arrow === 'right' ? ' →' : '';
    art.flag = true;
    art.upper = true;
    art.lines = [`${arrow}${words.join(' ') || 'Your words go here'}${tail}`];
    return art;
  }
  art.lines = words;
  // a sign that marks a room keeps ADA's 5/8 in letters (make-your-own.gts asks the same)
  let fit = myoFit(
    words,
    o.w,
    art.h,
    upper,
    upper ? 0.625 : 0.3,
    o.logo,
    s.logoPlace,
    opts,
  );
  art.logoBox = fit.box;
  // a chosen letter size is drawn at that size; Auto fills the sign up to 1.2 in
  art.cap = more.cap ?? Math.max(0.3, Math.min(fit.cap, 1.2));
  // the extra letter gap as a share of the font size (signSvg's default is 0.04)
  art.tracking = 0.04 + (more.gapIn * 0.72) / art.cap;
  art.braille = upper ? o.braille || undefined : undefined;
  return art;
}

type SavedDesign = {
  sku?: string | null;
  template?: string | null;
  paramValues?: string | null;
  widthIn?: number | null;
  heightIn?: number | null;
  backingColor?: string | null;
  raisedColor?: string | null;
  inlayColor?: string | null;
  pictogram?: string | null;
  tactile?: string[];
  visual?: string[];
  tactileText?: string | null;
  visualText?: string | null;
  braille?: string | null;
  logoSvg?: string | null;
  logoMode?: string | null;
  logoSize?: string | null;
  logoColor?: string | null;
  // the sizes and spacing the design was built with (cart lines carry them)
  layoutValues?: Partial<SignValues> | null;
  // an Order line keeps its logo choice and sizes here, as JSON
  addOns?: string | null;
};

// A design's style: by its id, or by the variant SKU an order line keeps.
const styleOf = (d: SavedDesign) => {
  let sku = String(d.sku ?? '');
  return (
    templateById(d.template || sku) ??
    allStyles().find((t) =>
      t.variants.some((v) => sku === v.sku || sku.startsWith(`${v.sku}-D`)),
    )
  );
};

const rows = (list?: string[], text?: string | null) =>
  list?.length
    ? list
    : String(text ?? '')
        .split('\n')
        .filter(Boolean);

// A saved design's values for the print layout: its style's sizes (or the
// ones it was built with, when the line kept them), its words, colors and logo.
export function savedValues(d: SavedDesign): SignValues {
  let extra: Record<string, any> = {};
  try {
    extra = JSON.parse(d.addOns || '{}') ?? {};
  } catch {
    // unreadable add-ons: the style's sizes
  }
  let sizes = d.layoutValues ?? extra.layout ?? {};
  let base: SignValues = {
    ...SIGN_DEFAULTS,
    ...(styleOf(d)?.values ?? {}),
    ...sizes,
  };
  let plate = base.kind === 'plate';
  let raised = paint(d.raisedColor, LIGHT_INK);
  return {
    ...base,
    tactileText: plate ? '' : rows(d.tactile, d.tactileText).join('\n'),
    visualText: rows(d.visual, d.visualText).join('\n'),
    pictogram: d.pictogram ?? base.pictogram ?? '',
    widthMm: sizes.widthMm ?? (d.widthIn || 6) * 25.4,
    minHeightMm: sizes.minHeightMm ?? (d.heightIn || 6) * 25.4,
    backingColor: paint(d.backingColor, '#1f2328'),
    raisedColor: raised,
    inlayColor: plate ? raised : paint(d.inlayColor, base.inlayColor),
    // a record that kept the logo but not its choice (the shopper's order page) shows it flat, medium, Auto
    logo: logoFromSvg(
      d.logoSvg,
      d.logoMode ?? extra.logoMode ?? 'flush',
      d.logoSize ?? extra.logoSize,
    ),
    logoColor: d.logoColor || extra.logoColor || undefined,
  };
}

// The picture of a saved design (a cart line or a SignDesign record), ready
// for an <img src>: the one way the cart drawer, checkout, My account, the
// order page and the back office draw a sign. A catalogue design is drawn
// from the print layout; Make your own from its own sketch.
export function designPicture(d: SavedDesign) {
  if (d.sku === 'make-your-own') {
    let state: Record<string, any> = {};
    try {
      state = JSON.parse(d.paramValues || '{}') ?? {};
    } catch {
      // unreadable editor state: the sketch's defaults
    }
    let way = COLOURWAYS.find((c) => c.name === state.colour) ?? COLOURWAYS[3];
    let tactile = rows(d.tactile, d.tactileText);
    return svgUri(
      signSvg(
        myoArt(state, {
          w: d.widthIn || 6,
          h: d.heightIn || 6,
          bg: paint(d.backingColor, way.bg),
          ink: paint(
            d.raisedColor,
            state.ink === 'dark' ? DARK_INK : LIGHT_INK,
          ),
          lines: tactile.length ? tactile : rows(d.visual, d.visualText),
          braille: d.braille ?? undefined,
          logo: d.logoSvg,
          logoColor: d.logoColor ?? undefined,
        }),
      ),
    );
  }
  let v = savedValues(d);
  let layout = layoutSign(
    v,
    v.kind === 'plate' ? [] : unicodeToCells(d.braille ?? ''),
  );
  let t = styleOf(d);
  return svgUri(
    layoutSvg(layout, v, {
      stand: t?.id === 'desk-nameplate' ? '#7A5235' : undefined,
    }),
  );
}
