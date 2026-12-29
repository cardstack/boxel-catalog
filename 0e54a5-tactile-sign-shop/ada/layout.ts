// Where everything on a sign goes, in millimeters, measured from the plate's
// top-left corner with y running down. Pure: no three.js, so the checks and
// the 2D previews read the same numbers the 3D build uses.

import INTER from '../assets/inter-medium.typeface';
import { ADA, BUILD, clamp } from './rules';
import type { SignLogo, SignValues } from './templates';

const FONT = INTER as any;
const RES: number = FONT.resolution ?? 1000;

interface GlyphBox {
  xMin: number;
  xMax: number;
  yMin: number;
  yMax: number;
  advance: number;
}

const boxCache = new Map<string, GlyphBox | null>();

// The extents of a glyph's outline in font units, from its three.js typeface
// commands (m/l x y, q x y cx cy, b x y c1x c1y c2x c2y).
function glyphBox(char: string): GlyphBox | null {
  if (boxCache.has(char)) return boxCache.get(char)!;
  let glyph = FONT.glyphs?.[char];
  if (!glyph) {
    boxCache.set(char, null);
    return null;
  }
  let tokens: string[] = (glyph.o ?? '').trim().split(/\s+/).filter(Boolean);
  let ys: number[] = [];
  let xs: number[] = [];
  for (let i = 0; i < tokens.length; ) {
    let cmd = tokens[i++];
    let pairs = cmd === 'q' ? 2 : cmd === 'b' ? 3 : 1;
    for (let p = 0; p < pairs; p++) {
      xs.push(Number(tokens[i++]));
      ys.push(Number(tokens[i++]));
    }
  }
  let box: GlyphBox = {
    xMin: xs.length ? Math.min(...xs) : 0,
    xMax: xs.length ? Math.max(...xs) : 0,
    yMin: ys.length ? Math.min(...ys) : 0,
    yMax: ys.length ? Math.max(...ys) : 0,
    advance: Number(glyph.ha ?? 0),
  };
  boxCache.set(char, box);
  return box;
}

// Font metrics the checks need, measured from the outlines themselves.
export function fontMetrics() {
  let i = glyphBox('I')!;
  let o = glyphBox('O')!;
  let capUnits = i.yMax - i.yMin;
  return {
    family: String(FONT.familyName ?? 'Inter Medium'),
    capUnits,
    strokeRatio: (i.xMax - i.xMin) / capUnits,
    oWidthRatio: (o.xMax - o.xMin) / capUnits,
  };
}

// Each glyph's ink profile: for horizontal bands across its height, the
// leftmost and rightmost ink (font units). Used to space tactile letters by
// the distance between their closest points, as 703.2.7 measures it, so T
// and A sit as close as H and I instead of a bounding box apart.
interface Profile {
  ys: number[];
  left: number[];
  right: number[];
}

const PROFILE_BANDS = 48;
const profileCache = new Map<string, Profile | null>();

const pathCache = new Map<string, string>();

// A glyph's outline as an SVG path in font units, y up: draw it with
// translate(x baseline) scale(size / FONT_RES, -size / FONT_RES).
export const FONT_RES = RES;
export function glyphPath(char: string): string {
  let hit = pathCache.get(char);
  if (hit !== undefined) return hit;
  let t: string[] = (FONT.glyphs?.[char]?.o ?? '')
    .trim()
    .split(/\s+/)
    .filter(Boolean);
  let d = '';
  for (let i = 0; i < t.length; ) {
    let c = t[i++];
    if (c === 'm') d += `${d ? 'Z' : ''}M${t[i++]} ${t[i++]}`;
    else if (c === 'l') d += `L${t[i++]} ${t[i++]}`;
    else if (c === 'q') {
      let [x, y, cx, cy] = t.slice(i, (i += 4));
      d += `Q${cx} ${cy} ${x} ${y}`;
    } else if (c === 'b') {
      let [x, y, c1x, c1y, c2x, c2y] = t.slice(i, (i += 6));
      d += `C${c1x} ${c1y} ${c2x} ${c2y} ${x} ${y}`;
    }
  }
  if (d) d += 'Z';
  pathCache.set(char, d);
  return d;
}

function contourPolygons(char: string): number[][][] {
  let glyph = FONT.glyphs?.[char];
  if (!glyph?.o) return [];
  let t: string[] = glyph.o.trim().split(/\s+/);
  let out: number[][][] = [];
  let cur: number[][] = [];
  let px = 0;
  let py = 0;
  let push = (x: number, y: number) => {
    cur.push([x, y]);
    px = x;
    py = y;
  };
  for (let i = 0; i < t.length; ) {
    let c = t[i++];
    if (c === 'm') {
      if (cur.length > 2) out.push(cur);
      cur = [];
      push(+t[i++], +t[i++]);
    } else if (c === 'l') {
      push(+t[i++], +t[i++]);
    } else if (c === 'q') {
      let x = +t[i++],
        y = +t[i++],
        cx = +t[i++],
        cy = +t[i++];
      let x0 = px,
        y0 = py;
      for (let s = 1; s <= 6; s++) {
        let u = s / 6,
          v = 1 - u;
        push(
          v * v * x0 + 2 * v * u * cx + u * u * x,
          v * v * y0 + 2 * v * u * cy + u * u * y,
        );
      }
    } else if (c === 'b') {
      let x = +t[i++],
        y = +t[i++],
        c1x = +t[i++],
        c1y = +t[i++],
        c2x = +t[i++],
        c2y = +t[i++];
      let x0 = px,
        y0 = py;
      for (let s = 1; s <= 6; s++) {
        let u = s / 6,
          v = 1 - u;
        push(
          v * v * v * x0 +
            3 * v * v * u * c1x +
            3 * v * u * u * c2x +
            u * u * u * x,
          v * v * v * y0 +
            3 * v * v * u * c1y +
            3 * v * u * u * c2y +
            u * u * u * y,
        );
      }
    }
  }
  if (cur.length > 2) out.push(cur);
  return out;
}

function profile(char: string): Profile | null {
  if (profileCache.has(char)) return profileCache.get(char)!;
  let box = glyphBox(char);
  let polys = contourPolygons(char);
  if (!box || !polys.length) {
    profileCache.set(char, null);
    return null;
  }
  let p: Profile = { ys: [], left: [], right: [] };
  for (let b = 0; b <= PROFILE_BANDS; b++) {
    let y =
      box.yMin + ((box.yMax - box.yMin) * (b + 0.5)) / (PROFILE_BANDS + 1);
    let lo = Infinity;
    let hi = -Infinity;
    for (let poly of polys) {
      for (let i = 0; i < poly.length; i++) {
        let [x1, y1] = poly[i];
        let [x2, y2] = poly[(i + 1) % poly.length];
        if ((y1 <= y && y2 > y) || (y2 <= y && y1 > y)) {
          let x = x1 + ((y - y1) / (y2 - y1)) * (x2 - x1);
          lo = Math.min(lo, x);
          hi = Math.max(hi, x);
        }
      }
    }
    if (Number.isFinite(lo)) {
      p.ys.push(y);
      p.left.push(lo);
      p.right.push(hi);
    }
  }
  profileCache.set(char, p);
  return p;
}

// The closest distance between glyph a and glyph b drawn `dx` font units to
// its right.
function closest(a: Profile, b: Profile, dx: number) {
  let step = Math.abs(a.ys[1] - a.ys[0]) || 1;
  let best = Infinity;
  for (let i = 0; i < a.ys.length; i++) {
    for (let j = 0; j < b.ys.length; j++) {
      let x = b.left[j] + dx - a.right[i];
      let y = b.ys[j] - a.ys[i];
      // ink overlapping in the same band is touching
      let d = x < 0 && Math.abs(y) < step ? 0 : Math.hypot(Math.max(0, x), y);
      if (d < best) best = d;
    }
  }
  return best;
}

const pairCache = new Map<string, number>();

// The origin-to-origin distance (font units) that puts b's nearest ink
// exactly `gapUnits` from a's.
function pairOffset(a: string, b: string, gapUnits: number) {
  let key = `${a}|${b}|${Math.round(gapUnits)}`;
  let hit = pairCache.get(key);
  if (hit !== undefined) return hit;
  let pa = profile(a);
  let pb = profile(b);
  let ba = glyphBox(a)!;
  let bb = glyphBox(b)!;
  let result: number;
  if (!pa || !pb) {
    result = ba.xMax + gapUnits - bb.xMin;
  } else {
    // bounding boxes a gap apart is the closest the pair can ever need
    let lo =
      ba.xMax + gapUnits - bb.xMin - (ba.xMax - ba.xMin + bb.xMax - bb.xMin);
    let hi = ba.xMax + gapUnits - bb.xMin;
    for (let i = 0; i < 24; i++) {
      let mid = (lo + hi) / 2;
      if (closest(pa, pb, mid) >= gapUnits) hi = mid;
      else lo = mid;
    }
    result = hi;
  }
  pairCache.set(key, result);
  return result;
}

export interface PlacedGlyph {
  char: string;
  // pen origin, mm from the plate's left edge
  x: number;
  // baseline, mm from the plate's top edge
  baseline: number;
  // font size in mm: one font unit is size / resolution mm
  size: number;
}

export interface PlacedLine {
  text: string;
  left: number;
  width: number;
  baseline: number;
}

export interface BrailleDot {
  x: number;
  y: number;
}

export type PlacedAccent =
  | {
      kind: 'rect';
      x: number;
      y: number;
      w: number;
      h: number;
      clipToPlate: boolean;
    }
  | {
      kind: 'path';
      d: string;
      x: number;
      y: number;
      w: number;
      h: number;
      viewBox: [number, number, number, number];
    };

export interface SignLayout {
  width: number;
  height: number;
  contentLeft: number;
  contentRight: number;
  tactile: {
    glyphs: PlacedGlyph[];
    lines: PlacedLine[];
    capHeight: number;
    gap: number;
    lineSpacing: number;
    top: number;
    bottom: number;
  };
  braille: {
    dots: BrailleDot[];
    lineCount: number;
    cellCount: number;
    top: number;
    bottom: number;
    left: number;
    right: number;
  };
  visual: {
    glyphs: PlacedGlyph[];
    lines: PlacedLine[];
    capHeight: number;
    top: number;
    bottom: number;
  };
  // size: the drawn symbol; field: the clear area kept for it (6 in tall)
  pictogram: {
    id: string;
    x: number;
    y: number;
    size: number;
    field: number;
  } | null;
  // place: where the logo went; fits: false when it only fits by growing the plate or crowding the text
  logo: {
    d: string;
    viewBox: [number, number, number, number];
    mode: 'flush' | 'raised';
    place: LogoPlace;
    fits: boolean;
    fitting: LogoFitting;
    x: number;
    y: number;
    w: number;
    h: number;
  } | null;
  border: { inset: number; width: number } | null;
  // flush inlay decoration, in plate millimeters from the top-left
  accents: PlacedAccent[];
  issues: string[];
}

const BORDER_INSET = 4;
const BORDER_WIDTH = 2;
const VISUAL_CAP = 6;
const PICTOGRAM_TEXT_GAP = 8;

function placeLine(
  text: string,
  capHeight: number,
  gap: number | null,
  baseline: number,
): { glyphs: PlacedGlyph[]; width: number } {
  let { capUnits } = fontMetrics();
  let size = (capHeight / capUnits) * RES;
  let unit = size / RES;
  let glyphs: PlacedGlyph[] = [];
  let pen = 0;
  let right = 0;
  let previous: PlacedGlyph | null = null;
  for (let char of text) {
    if (char === ' ') {
      pen =
        right +
        (gap === null
          ? (glyphBox(' ')?.advance ?? 250) * unit
          : capHeight * 0.5);
      previous = null;
      continue;
    }
    let box = glyphBox(char);
    if (!box) continue;
    if (gap !== null) {
      // tactile: the gap between the closest points of neighbours (703.2.7)
      let x: number = previous
        ? previous.x + pairOffset(previous.char, char, gap / unit) * unit
        : pen - box.xMin * unit;
      let placed: PlacedGlyph = { char, x, baseline, size };
      glyphs.push(placed);
      right = Math.max(right, x + box.xMax * unit);
      pen = right;
      previous = placed;
    } else {
      glyphs.push({ char, x: pen, baseline, size });
      right = pen + box.xMax * unit;
      pen += box.advance * unit;
    }
  }
  let first = glyphs[0];
  let inkLeft = first
    ? first.x + (glyphBox(first.char)?.xMin ?? 0) * (first.size / RES)
    : 0;
  for (let g of glyphs) g.x -= inkLeft;
  return { glyphs, width: Math.max(0, right - inkLeft) };
}

export function tactileLines(text: string) {
  return text
    .split('\n')
    .map((l) => l.trim().toUpperCase())
    .filter(Boolean);
}

export type LogoPlace = 'above' | 'beside';
// for each logo size, the placements that fit this sign
export type LogoFitting = Record<SignLogo['size'], LogoPlace[]>;
export const LOGO_SIZES: SignLogo['size'][] = ['s', 'm', 'l'];
export const LOGO_SIZE_NAMES: Record<string, string> = {
  s: 'Small',
  m: 'Medium',
  l: 'Large',
};

// The size Auto gives a logo: the largest of medium and small that fits with
// this placement choice (large only when the shopper picks it); null when
// neither fits, so the size stays and the page says why.
export function autoLogoSize(
  fitting: LogoFitting,
  place: string,
): SignLogo['size'] | null {
  return (
    (['m', 's'] as const).find((s) =>
      place === 'auto'
        ? fitting[s].length > 0
        : fitting[s].includes(place as LogoPlace),
    ) ?? null
  );
}

// The shopper's placement choices, in the order the controls show them.
export const LOGO_PLACES = [
  { value: 'auto', label: 'Auto' },
  { value: 'above', label: 'Above the text' },
  { value: 'beside', label: 'Beside the text' },
];

// A saved logo size and its placement: "m", "m above" or "m beside" (no
// placement is Auto). A size the shopper picked ends in "!" ("l!", "s! beside");
// any other size is Auto's to change.
export function logoChoice(saved: string | null | undefined) {
  let [raw, place] = String(saved || 'm').split(' ');
  let size = raw.replace('!', '');
  return {
    size: ['s', 'm', 'l'].includes(size) ? size : 'm',
    place: place === 'above' || place === 'beside' ? place : 'auto',
    picked: raw.endsWith('!'),
  };
}

// logoChoice's inverse
export const saveLogoChoice = (size: string, place: string, picked: boolean) =>
  `${size}${picked ? '!' : ''}${place === 'auto' ? '' : ` ${place}`}`;

// A saved logo choice as the layout reads it: one traced path and its box.
// The placement travels inside the saved size (logoChoice), so every saved
// design keeps it without a field of its own.
// A logo choice as the sign engine draws it: one traced path and its box.
export function logoExtrasFrom(
  svg: string | null | undefined,
  mode: string | null | undefined,
  size: string | null | undefined,
  color: string | null | undefined,
) {
  let logo = logoFromSvg(svg, mode, size);
  return logo ? { logo, logoColor: color ?? undefined } : {};
}

export function logoFromSvg(
  svg: string | null | undefined,
  mode: string | null | undefined,
  size: string | null | undefined,
): SignLogo | null {
  if (!svg || !mode || mode === 'off') return null;
  let vb = /viewBox="([\d.\s-]+)"/
    .exec(svg)?.[1]
    ?.trim()
    .split(/\s+/)
    .map(Number);
  let d = /\sd="([^"]+)"/.exec(svg)?.[1];
  if (!d || !vb || vb.length !== 4) return null;
  let choice = logoChoice(size);
  return {
    d,
    viewBox: vb as SignLogo['viewBox'],
    mode: mode as SignLogo['mode'],
    size: choice.size as SignLogo['size'],
    ...(choice.place !== 'auto' ? { place: choice.place as LogoPlace } : {}),
  };
}

// A logo's box at its chosen size (12/18/26 mm tall), its own shape kept,
// never wider than `maxW`.
export function logoBox(
  viewBox: number[],
  size: string | undefined,
  maxW: number,
) {
  let [, , vw, vh] = viewBox;
  let aspect = vw > 0 && vh > 0 ? vw / vh : 1;
  let h =
    ({ s: 12, m: 18, l: 26 } as Record<string, number>)[size ?? 'm'] ?? 18;
  let w = h * aspect;
  if (w > maxW) [w, h] = [maxW, maxW / aspect];
  return { w, h };
}

// Clear space between the logo and the words: a raised logo keeps the
// distance Braille keeps from raised parts; a flat one 7 mm.
export const logoGap = (mode: string | undefined) =>
  mode === 'raised' ? BUILD.brailleSeparation : 7;

// The logo goes above the words, or beside them on the left; never behind
// them. Auto takes above when the words still fit below at their size,
// else beside when they fit to its right. A placement fits when it neither
// grows the plate nor crowds a line (more issues than with no logo).
export function layoutSign(
  values: SignValues,
  brailleCells: number[][],
): SignLayout {
  let bare = composeSign(values, brailleCells, null);
  if (!values.logo?.d) return bare.layout;
  let logo = values.logo;
  let room = Math.max(values.minHeightMm, bare.contentHeight) + 0.01;
  let composed = new Map<string, Composed>();
  let at = (size: SignLogo['size'], place: LogoPlace) => {
    let key = `${size} ${place}`;
    if (!composed.has(key))
      composed.set(
        key,
        composeSign(
          { ...values, logo: { ...logo, size } },
          brailleCells,
          place,
        ),
      );
    return composed.get(key)!;
  };
  // words that already run long still count: a logo may not push them further
  let crowds = (c: Composed) =>
    c.layout.issues.length > bare.layout.issues.length ||
    c.excess > bare.excess + 0.01;
  // every size and placement that fits, so the page can offer only those
  // 703.6: a pictogram keeps its field; the logo may only sit above it
  let fitting = Object.fromEntries(
    LOGO_SIZES.map((size) => [
      size,
      (['above', 'beside'] as LogoPlace[]).filter(
        (p) =>
          !(p === 'beside' && values.pictogram) &&
          at(size, p).contentHeight <= room &&
          !crowds(at(size, p)),
      ),
    ]),
  ) as LogoFitting;
  let can = fitting[logo.size];
  let want = logo.place ?? 'auto';
  let place: LogoPlace =
    want !== 'auto'
      ? (want as LogoPlace)
      : can.includes('beside') && !can.includes('above')
        ? 'beside'
        : 'above';
  // a placement that can't be drawn without crowding the words is drawn above instead: never an overlap
  if (
    place === 'beside' &&
    (values.pictogram || crowds(at(logo.size, 'beside')))
  )
    place = 'above';
  let pick = at(logo.size, place);
  let fits = want === 'auto' ? can.length > 0 : can.includes(want as LogoPlace);
  pick.layout.logo!.fits = fits;
  pick.layout.logo!.fitting = fitting;
  if (fits) return pick.layout;
  // no room: the words are laid out as if there were no logo, and the logo
  // keeps only its facts (fits, fitting) so no picture or print draws it
  return { ...bare.layout, logo: pick.layout.logo };
}

interface Composed {
  layout: SignLayout;
  contentHeight: number;
  excess: number;
}

function composeSign(
  values: SignValues,
  brailleCells: number[][],
  place: LogoPlace | null,
): Composed {
  let issues: string[] = [];
  // how far the lines run past their column, so a logo that pushes them further never counts as fitting
  let excess = 0;
  let metrics = fontMetrics();
  let width = clamp(values.widthMm, 76.2, 610);
  let capHeight = clamp(values.capHeightMm, ADA.capHeightMin, ADA.capHeightMax);
  let stroke = metrics.strokeRatio * capHeight;
  let gap = clamp(
    values.letterGapMm,
    ADA.charGapMin,
    ADA.charGapMaxStrokes * stroke,
  );
  let lineSpacing = clamp(
    values.lineSpacing,
    ADA.lineSpacingMin,
    ADA.lineSpacingMax,
  );

  let border = values.border
    ? { inset: BORDER_INSET, width: BORDER_WIDTH }
    : null;
  let margin = border
    ? BORDER_INSET + BORDER_WIDTH + BUILD.borderClearance
    : BUILD.edgeMargin;
  let accents: PlacedAccent[] = [];
  let band = { top: 0, bottom: 0, left: 0, right: 0 };
  let windowAccent = (values.accents ?? []).find((a) => a.kind === 'window') as
    | { kind: 'window'; height: number }
    | undefined;
  let windowH = windowAccent
    ? clamp(Number(windowAccent.height) || 30, 15, 80)
    : 0;
  for (let a of values.accents ?? []) {
    if (a.kind === 'band') {
      let size = clamp(Number(a.size) || 0, 2, width / 3);
      if (a.edge in band) band[a.edge] = Math.max(band[a.edge], size);
    }
  }
  let contentLeft = margin + band.left;
  let contentRight = width - margin - band.right;
  let inner = contentRight - contentLeft;
  let y = margin + band.top;

  // the customer's logo: above, centered; or beside, on the left, with the
  // words left-aligned in the column to its right
  let logo: SignLayout['logo'] = null;
  let textLeft = contentLeft;
  if (place && values.logo?.d) {
    let { w: lw, h: lh } = logoBox(
      values.logo.viewBox,
      values.logo.size,
      inner,
    );
    let gap = logoGap(values.logo.mode);
    logo = {
      d: values.logo.d,
      viewBox: values.logo.viewBox,
      mode: values.logo.mode,
      place,
      fits: true,
      fitting: { s: [], m: [], l: [] },
      x: contentLeft,
      y,
      w: lw,
      h: lh,
    };
    if (place === 'above') {
      logo.x = contentLeft + (inner - lw) / 2;
      y += lh + gap;
    } else {
      textLeft = contentLeft + lw + gap;
    }
  }
  let column = contentRight - textLeft;
  let alignX = (lineWidth: number) =>
    values.align === 'left' || textLeft > contentLeft
      ? textLeft
      : textLeft + (column - lineWidth) / 2;

  // 703.6: the pictogram's field, text and braille below it
  let pictogram: SignLayout['pictogram'] = null;
  if (values.pictogram) {
    // 703.6.1: a field at least 6 in tall; the symbol is drawn as large as
    // the width allows inside it
    // a printed notice's symbol needs no tactile field: 3 in is plenty
    let field =
      values.kind === 'plate' ? Math.min(inner, 76.2) : ADA.pictogramFieldMin;
    let size = Math.min(inner, field);
    if (size < field * 0.7)
      issues.push('Make the sign at least 5 inches wide to fit the symbol.');
    pictogram = {
      id: values.pictogram,
      x: contentLeft + (inner - size) / 2,
      y: y + (field - size) / 2,
      size,
      field,
    };
    y += field + PICTOGRAM_TEXT_GAP;
  }

  // tactile characters
  let tGlyphs: PlacedGlyph[] = [];
  let tLines: PlacedLine[] = [];
  let tactileTop = y;
  let lines = tactileLines(values.tactileText);
  lines.forEach((text, index) => {
    let baseline = y + capHeight + index * capHeight * lineSpacing;
    let placed = placeLine(text, capHeight, gap, baseline);
    let left = alignX(placed.width);
    excess += Math.max(0, placed.width - column);
    if (placed.width > column + 0.01)
      issues.push(`“${text}” doesn’t fit. Try two lines or a wider sign.`);
    for (let g of placed.glyphs) tGlyphs.push({ ...g, x: g.x + left });
    tLines.push({ text, left, width: placed.width, baseline });
  });
  let tactileBottom = tLines.length ? tLines[tLines.length - 1].baseline : y;
  y = tactileBottom;

  // braille, wrapped on its spaces to the content width
  let r = BUILD.dotBase / 2;
  let cellsPerLine = Math.max(
    1,
    Math.floor((column - BUILD.dotSpacing) / BUILD.cellSpacing) + 1,
  );
  let words: number[][][] = [[]];
  for (let cell of brailleCells) {
    if (cell.length === 0) words.push([]);
    else words[words.length - 1].push(cell);
  }
  let brailleLines: number[][][] = [];
  let current: number[][] = [];
  for (let word of words.filter((w) => w.length)) {
    let next = current.length ? [...current, [], ...word] : [...word];
    if (next.length > cellsPerLine && current.length) {
      brailleLines.push(current);
      current = [...word];
    } else {
      current = next;
    }
    if (current.length > cellsPerLine)
      issues.push(
        'One of the words is too long for this width. Try a wider sign.',
      );
  }
  if (current.length) brailleLines.push(current);

  let dots: BrailleDot[] = [];
  let brailleTop = tactileBottom + BUILD.brailleSeparation;
  let bLeft = Infinity;
  let bRight = -Infinity;
  brailleLines.forEach((cells, lineIndex) => {
    let lineWidth =
      (cells.length - 1) * BUILD.cellSpacing + BUILD.dotSpacing + 2 * r;
    let left = alignX(lineWidth) + r;
    let rowTop = brailleTop + r + lineIndex * BUILD.brailleLine;
    cells.forEach((cell, cellIndex) => {
      for (let dot of cell) {
        let col = dot >= 4 ? 1 : 0;
        let row = (dot - 1) % 3;
        let x = left + cellIndex * BUILD.cellSpacing + col * BUILD.dotSpacing;
        dots.push({ x, y: rowTop + row * BUILD.dotSpacing });
      }
    });
    bLeft = Math.min(bLeft, left - r);
    bRight = Math.max(bRight, left - r + lineWidth);
  });
  let brailleBottom = brailleLines.length
    ? brailleTop +
      (brailleLines.length - 1) * BUILD.brailleLine +
      2 * BUILD.dotSpacing +
      2 * r
    : tactileBottom;
  y = brailleBottom;

  // a rule under the braille, flush
  let rules: { x: number; y: number; w: number; h: number }[] = [];
  for (let a of values.accents ?? []) {
    if (a.kind !== 'rule') continue;
    let h = clamp(Number(a.thickness) || 1.2, 0.8, 6);
    let w = column * clamp(Number(a.length) || 0.5, 0.1, 1);
    let top = y + 6;
    rules.push({ x: alignX(w), y: top, w, h });
    y = top + h;
  }

  // visual-only text, printed flush (not tactile)
  let vGlyphs: PlacedGlyph[] = [];
  let vLines: PlacedLine[] = [];
  let visualTop = y;
  let visualTexts = (values.visualText ?? '')
    .split('\n')
    .map((l) => l.trim())
    .filter(Boolean);
  let caps = values.visualCaps?.length
    ? values.visualCaps.map((c) => clamp(c, 3, 60))
    : [VISUAL_CAP];
  let capOf = (i: number) => caps[Math.min(i, caps.length - 1)];
  let setVisual = (
    top: number,
    align: (w: number) => number,
    room = column,
  ) => {
    let baseline = top;
    visualTexts.forEach((text, index) => {
      baseline +=
        index === 0 ? capOf(0) : capOf(index - 1) * 0.55 + capOf(index);
      let placed = placeLine(text, capOf(index), null, baseline);
      let left = align(placed.width);
      excess += Math.max(0, placed.width - room);
      if (placed.width > room + 0.01)
        issues.push(
          `“${text}” doesn’t fit. Try a shorter line or a wider sign.`,
        );
      for (let g of placed.glyphs) vGlyphs.push({ ...g, x: g.x + left });
      vLines.push({ text, left, width: placed.width, baseline });
    });
    return baseline;
  };
  let visualBlock = visualTexts.reduce(
    (h, _t, i) => h + (i === 0 ? capOf(0) : capOf(i - 1) * 0.55 + capOf(i)),
    0,
  );
  if (visualTexts.length && !windowH) {
    visualTop = y + (lines.length || pictogram ? 7 : 0);
    let last = setVisual(visualTop, alignX);
    y = last + capOf(visualTexts.length - 1) * 0.3;
  }

  // beside: the logo centered on the column's words, Braille and printed
  // lines; a taller logo centers the column on itself instead
  if (logo && place === 'beside') {
    let block = y - tactileTop;
    let pad = Math.max(0, (logo.h - block) / 2);
    for (let g of [...tGlyphs, ...(windowH ? [] : vGlyphs)]) g.baseline += pad;
    for (let l of [...tLines, ...(windowH ? [] : vLines)]) l.baseline += pad;
    for (let d of dots) d.y += pad;
    for (let r of rules) r.y += pad;
    logo.y = tactileTop + pad + (block - logo.h) / 2;
    tactileTop += pad;
    tactileBottom += pad;
    brailleTop += pad;
    brailleBottom += pad;
    if (!windowH) visualTop += pad;
    y = Math.max(y + pad, logo.y + logo.h);
  }

  let contentHeight = y + margin + band.bottom + (windowH ? windowH + 8 : 0);
  let height = Math.max(values.minHeightMm, contentHeight);
  // center the content when the plate is taller than it needs to be
  let shift = (height - contentHeight) / 2;
  if (shift > 0) {
    for (let g of tGlyphs) g.baseline += shift;
    for (let l of tLines) l.baseline += shift;
    for (let d of dots) d.y += shift;
    for (let g of vGlyphs) g.baseline += shift;
    for (let l of vLines) l.baseline += shift;
    if (pictogram) pictogram.y += shift;
    if (logo) logo.y += shift;
    for (let r of rules) r.y += shift;
  }
  // the name strip: a framed window along the bottom, its text inside
  if (windowH) {
    let frame = 1.6;
    let wx = contentLeft,
      ww = inner,
      wy = height - margin - band.bottom - windowH;
    for (let r of [
      { x: wx, y: wy, w: ww, h: frame },
      { x: wx, y: wy + windowH - frame, w: ww, h: frame },
      { x: wx, y: wy, w: frame, h: windowH },
      { x: wx + ww - frame, y: wy, w: frame, h: windowH },
    ])
      accents.push({ kind: 'rect', ...r, clipToPlate: false });
    if (visualTexts.length) {
      visualTop = wy + (windowH - visualBlock) / 2;
      setVisual(visualTop, (w) => wx + (ww - w) / 2, ww);
    }
  }
  for (let r of rules) accents.push({ kind: 'rect', ...r, clipToPlate: false });
  for (let a of values.accents ?? []) {
    if (a.kind === 'band') {
      let s = band[a.edge];
      let rect =
        a.edge === 'top'
          ? { x: 0, y: 0, w: width, h: s }
          : a.edge === 'bottom'
            ? { x: 0, y: height - s, w: width, h: s }
            : a.edge === 'left'
              ? { x: 0, y: 0, w: s, h: height }
              : { x: width - s, y: 0, w: s, h: height };
      accents.push({ kind: 'rect', ...rect, clipToPlate: true });
    } else if (
      a.kind === 'path' &&
      typeof a.d === 'string' &&
      a.d.length < 20000
    ) {
      let vb =
        Array.isArray(a.viewBox) && a.viewBox.length === 4
          ? a.viewBox
          : ([0, 0, 100, 100] as [number, number, number, number]);
      accents.push({
        kind: 'path',
        d: a.d,
        x: clamp(Number(a.x) || 0, 0, width),
        y: clamp(Number(a.y) || 0, 0, height),
        w: clamp(Number(a.w) || 10, 1, width),
        h: clamp(Number(a.h) || 10, 1, height),
        viewBox: vb,
      });
    }
  }

  let layout: SignLayout = {
    width,
    height,
    contentLeft,
    contentRight,
    tactile: {
      glyphs: tGlyphs,
      lines: tLines,
      capHeight,
      gap,
      lineSpacing,
      top: tactileTop + shift,
      bottom: tactileBottom + shift,
    },
    braille: {
      dots,
      lineCount: brailleLines.length,
      cellCount: brailleCells.length,
      top: brailleTop + shift,
      bottom: brailleBottom + shift,
      left: Number.isFinite(bLeft) ? bLeft : contentLeft,
      right: Number.isFinite(bRight) ? bRight : contentLeft,
    },
    visual: {
      glyphs: vGlyphs,
      lines: vLines,
      capHeight: capOf(0),
      top: windowH ? visualTop : visualTop + shift,
      bottom: windowH ? height - margin : y + shift,
    },
    pictogram,
    logo,
    border,
    accents,
    issues,
  };
  return { layout, contentHeight, excess };
}

// self-check: Auto puts the logo above on a tall sign and beside on a short
// wide one; a choice that can't fit says so and is laid out without the logo;
// a logo never overlaps the words or the Braille, nor pushes long words
// further off the sign; a size the shopper picked survives a save.
{
  let sign = (
    w: number,
    h: number,
    text: string,
    size: SignLogo['size'] | null,
    place?: SignLogo['place'],
    viewBox: SignLogo['viewBox'] = [0, 0, 10, 10],
  ) =>
    layoutSign(
      {
        tactileText: text,
        visualText: '',
        pictogram: '',
        widthMm: w * 25.4,
        minHeightMm: h * 25.4,
        capHeightMm: 16,
        raisedDepthMm: 1,
        plateThicknessMm: 3.2,
        cornerRadiusMm: 4,
        letterGapMm: 3.4,
        lineSpacing: 1.4,
        align: 'center',
        border: false,
        backingColor: '#000000',
        raisedColor: '#ffffff',
        inlayColor: '#cccccc',
        logo: size
          ? { d: 'M0 0H10V10H0Z', viewBox, mode: 'flush', size, place }
          : undefined,
      },
      [[1, 3, 4], [1, 3, 5], [], [1, 2, 4, 5]],
    );
  let clear = (l: SignLayout) => {
    let g = l.logo!;
    let gap = logoGap(g.mode) - 0.01;
    let left = Math.min(l.braille.left, ...l.tactile.lines.map((t) => t.left));
    return g.place === 'above'
      ? g.y + g.h + gap <= l.tactile.top
      : g.x + g.w + gap <= left;
  };
  let same = (a: SignLayout, b: SignLayout) =>
    JSON.stringify(a.tactile) === JSON.stringify(b.tactile) &&
    a.height === b.height;
  let tall = sign(6, 8, 'ROOM', 'm');
  let wide = sign(8, 2.5, 'ROOM', 'm');
  let forced = sign(8, 2.5, 'ROOM', 'l', 'above');
  console.assert(
    tall.logo?.place === 'above' && tall.logo.fits && clear(tall),
    'layoutSign: logo above on a tall sign',
  );
  console.assert(
    wide.logo?.place === 'beside' && wide.logo.fits && clear(wide),
    'layoutSign: logo beside on a wide sign',
  );
  console.assert(
    forced.logo &&
      !forced.logo.fits &&
      same(forced, sign(8, 2.5, 'ROOM', null)),
    'layoutSign: a choice that does not fit is laid out without the logo',
  );
  // 8x4, one line that already runs long, a wide logo: Beside would push it off the sign
  let long = 'WELLNESS ROOM';
  let wideLogo: SignLogo['viewBox'] = [0, 0, 260, 100];
  let beside = sign(8, 4, long, 'm', 'beside', wideLogo);
  let auto = sign(8, 4, long, 'm', undefined, wideLogo);
  console.assert(
    !beside.logo!.fitting.m.includes('beside') &&
      !beside.logo!.fits &&
      same(beside, sign(8, 4, long, null)),
    'layoutSign: Beside that pushes long words further is not a fit, and is drawn without the logo',
  );
  console.assert(
    auto.logo!.fits &&
      auto.logo!.place === 'above' &&
      autoLogoSize(auto.logo!.fitting, 'auto') === 'm',
    'layoutSign: Auto takes Above for long words',
  );
  let picked = logoChoice(saveLogoChoice('l', 'beside', true));
  console.assert(
    picked.size === 'l' &&
      picked.place === 'beside' &&
      picked.picked &&
      !logoChoice('m').picked &&
      saveLogoChoice('s', 'auto', false) === 's',
    'logoChoice: a picked size is kept apart from Auto',
  );
}
