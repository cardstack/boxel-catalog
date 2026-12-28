import {
  CardDef,
  FieldDef,
  Component,
  field,
  contains,
  containsMany,
  linksTo,
  realmURL,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import ColorField from '@cardstack/base/color';
import { FileDef } from '@cardstack/base/file-api';
import ImageDef from '@cardstack/base/image-file-def';
import { chooseFile, identifyCard } from '@cardstack/runtime-common';
import ReadBinaryFileCommand from '@cardstack/boxel-host/tools/read-binary-file';
import WriteBinaryFileCommand from '@cardstack/boxel-host/tools/write-binary-file';
import PatchCardInstanceCommand from '@cardstack/boxel-host/tools/patch-card-instance';
import { Button } from '@cardstack/pretui/components/button';
import { IconButton } from '@cardstack/pretui/components/icon-button';
import { SegmentedControl } from '@cardstack/pretui/components/segmented-control';
import { Slider } from '@cardstack/pretui/components/slider';
import { Switch } from '@cardstack/pretui/components/switch';
import FrameIcon from '@cardstack/boxel-icons/frame';
import ArrowUpIcon from '@cardstack/boxel-icons/arrow-up';
import ArrowDownIcon from '@cardstack/boxel-icons/arrow-down';
import TrashIcon from '@cardstack/boxel-icons/trash-2';
import GlimmerComponent from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { action } from '@ember/object';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { htmlSafe } from '@ember/template';
import { modifier } from 'ember-modifier';

/* @ts-expect-error import.meta is valid ESM */
const here: string = import.meta.url;

// — formats ————————————————————————————————————————————————————————————

// Keys are stored on the card; the four ratio keys predate the named ones.
const FORMATS = {
  '9:16': { name: 'Vertical', ratio: '9:16', w: 1080, h: 1920 },
  '4:5': { name: 'Portrait', ratio: '4:5', w: 1080, h: 1350 },
  '1:1': { name: 'Square', ratio: '1:1', w: 1080, h: 1080 },
  '16:9': { name: 'Widescreen', ratio: '16:9', w: 1920, h: 1080 },
  'ig-post': { name: 'Instagram Post', ratio: '4:5', w: 1080, h: 1350 },
  'ig-square': { name: 'Instagram Square', ratio: '1:1', w: 1080, h: 1080 },
  'ig-story': { name: 'Instagram Story', ratio: '9:16', w: 1080, h: 1920 },
  'ig-reel': { name: 'Instagram Reel', ratio: '9:16', w: 1080, h: 1920 },
  tiktok: { name: 'TikTok', ratio: '9:16', w: 1080, h: 1920 },
  'yt-thumb': { name: 'YouTube Thumbnail', ratio: '16:9', w: 1280, h: 720 },
  'x-post': { name: 'X Post', ratio: '16:9', w: 1600, h: 900 },
  linkedin: { name: 'LinkedIn Post', ratio: '1.91:1', w: 1200, h: 627 },
  og: { name: 'Link Preview', ratio: '1.91:1', w: 1200, h: 630 },
  tile: { name: 'Boxel Card Tile', ratio: '17:25', w: 340, h: 500 },
  poster: { name: 'Poster', ratio: '2:3', w: 1000, h: 1500 },
};
type PresetKey = keyof typeof FORMATS;
type FormatKey = PresetKey | 'custom';
const FORMAT_OPTIONS = [
  ...(Object.keys(FORMATS) as PresetKey[]).map((k) => ({
    value: k,
    label: `${FORMATS[k].name} (${FORMATS[k].ratio})`,
  })),
  { value: 'custom', label: 'Custom' },
];
const formatName = (k?: string) =>
  k === 'custom' ? 'Custom' : (FORMATS[k as PresetKey]?.name ?? k ?? '');
// A custom size is exact pixels; it starts at the common link-preview size
const CUSTOM_DEFAULT = { w: 1200, h: 630 };
const SIZE_MIN = 16;
const SIZE_MAX = 4096;
const px = (v: unknown, d: number) =>
  Math.round(clamp(num(v, d), SIZE_MIN, SIZE_MAX));
const FIT_OPTIONS = [
  { value: 'fill', label: 'Fill' },
  { value: 'fit', label: 'Fit' },
];

const clamp = (v: number, lo: number, hi: number) =>
  Math.min(hi, Math.max(lo, v));
// stored positions keep one decimal: plenty for a 1920px export
const r1 = (v: number) => Math.round(v * 10) / 10;
const num = (v: unknown, d: number) =>
  typeof v === 'number' && Number.isFinite(v) ? v : d;
const slug = (v: string) =>
  v
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '') || 'thumbnail';
const lastSegment = (url: unknown) =>
  String(url ?? '')
    .split('?')[0]
    .replace(/\/$/, '')
    .split('/')
    .pop() ?? '';
// short stable hash so two "photo.jpg"s in different folders get two cut-outs
const hash = (v: string) => {
  let h = 5381;
  for (let i = 0; i < v.length; i++) h = ((h << 5) + h + v.charCodeAt(i)) >>> 0;
  return h.toString(36);
};
const bare = (url: unknown) => String(url ?? '').split('?')[0];

export function settings(m: any) {
  let fallback: FormatKey = '9:16';
  let format: FormatKey =
    m?.format === 'custom' || (m?.format as PresetKey) in FORMATS
      ? m.format
      : fallback;
  let { w, h } =
    format === 'custom'
      ? {
          w: px(m?.customWidth, CUSTOM_DEFAULT.w),
          h: px(m?.customHeight, CUSTOM_DEFAULT.h),
        }
      : FORMATS[format];
  return {
    format,
    w,
    h,
    fit: m?.fit === 'fit' ? 'fit' : 'fill',
    zoom: clamp(num(m?.zoom, 1), 1, 3),
    fx: clamp(num(m?.focusX, 50), 0, 100),
    fy: clamp(num(m?.focusY, 50), 0, 100),
    bg: m?.backdrop || 'black',
  };
}

// `ar` is the canvas's width ÷ height. A `fill` layer is pinned to cover the
// whole canvas: its square box grows to the long edge, at any format.
export function layerGeom(l: any, ar = 1) {
  if (l?.fill) return { x: 50, y: 50, s: Math.max(1, ar) };
  return {
    x: num(l?.x, 50),
    y: num(l?.y, 55),
    s: clamp(num(l?.scale, 0.7), 0.03, 3),
  };
}

// Where a layer sits beyond x/y/scale: applied when composing and on the
// preview span, never part of its pixels (so never in renderKey).
const BLENDS = [
  { value: 'normal', label: 'Normal' },
  { value: 'multiply', label: 'Multiply' },
  { value: 'overlay', label: 'Overlay' },
  { value: 'screen', label: 'Screen' },
];
export function layerPlace(l: any) {
  return {
    rot: l?.fill ? 0 : clamp(num(l?.rotation, 0), -180, 180),
    alpha: clamp(num(l?.opacity, 1), 0, 1),
    blend: BLENDS.some((b) => b.value === l?.blend)
      ? (l.blend as string)
      : 'normal',
  };
}

type CutState = {
  state: 'working' | 'ready' | 'error';
  src?: string;
  note?: string;
};

// What a layer shows: the cut-out when it is on and exists, else the photo.
// `pending` = cut-out wanted but not ready (live views dim the raw photo).
function layerSource(l: any, cut: Record<string, CutState> | undefined) {
  let url: string | undefined = l?.image?.url;
  if (!url) return undefined;
  if (!l.cutout) return { url, src: url, pending: false };
  let c = cut?.[url];
  if (c?.state === 'error') return { url, src: url, pending: false };
  let src =
    c?.src ?? (l.cutoutOf === url && l.cutoutUrl ? l.cutoutUrl : undefined);
  return src ? { url, src, pending: false } : { url, src: url, pending: true };
}

const isText = (l: any) => l?.kind === 'text';
const isShape = (l: any) => l?.kind === 'shape';
// text and shapes are drawn here; image layers come from a file
const isDrawn = (l: any) => isText(l) || isShape(l);
const textColor = (l: any) => l?.color || '#ffffff';
// How a text reads: spacing in em, line height × size, an effect behind or
// around the letters. Soft (the old fixed shadow) stays the default.
const TEXT_EFFECTS = [
  { value: 'none', label: 'None' },
  { value: 'soft', label: 'Soft' },
  { value: 'hard', label: 'Hard' },
  { value: 'neon', label: 'Neon' },
  { value: 'outline', label: 'Outline' },
];
// Lines line up left, centre (the default) or right; one part of the text
// (its first word, last word or last line) can take a second colour.
const TEXT_ALIGNS = [
  { value: 'left', label: 'Left' },
  { value: 'center', label: 'Centre' },
  { value: 'right', label: 'Right' },
];
const ACCENT_ON = [
  { value: 'none', label: 'None' },
  { value: 'first-word', label: 'First word' },
  { value: 'last-word', label: 'Last word' },
  { value: 'last-line', label: 'Last line' },
];
export function textLook(l: any) {
  let effect = TEXT_EFFECTS.some((e) => e.value === l?.textEffect)
    ? l.textEffect
    : 'soft';
  let dflt: Record<string, string> = {
    soft: 'rgba(0,0,0,0.6)',
    hard: '#000000',
    neon: textColor(l),
    outline: '#000000',
    none: '',
  };
  let accentOn = ACCENT_ON.some((a) => a.value === l?.accentOn)
    ? l.accentOn
    : 'none';
  return {
    spacing: clamp(num(l?.letterSpacing, 0), -0.2, 1),
    lineHeight: clamp(num(l?.lineHeight, 1.1), 0.6, 2),
    effect,
    effectColor: l?.effectColor || dflt[effect],
    align: TEXT_ALIGNS.some((a) => a.value === l?.align) ? l.align : 'center',
    accentOn,
    accentColor: accentOn === 'none' ? '' : l?.accentColor || '#facc15',
  };
}
// Eleven faces for thumbnail text, each still legible at tile size and each
// saying something different. A text layer with no font uses the app's own.
const FONTS = [
  {
    value: 'anton',
    label: 'Anton',
    family: 'Anton',
    weight: 400,
    use: 'Loud headline',
  },
  {
    value: 'bebas',
    label: 'Bebas Neue',
    family: 'Bebas Neue',
    weight: 400,
    use: 'Clean all-caps',
  },
  {
    value: 'montserrat',
    label: 'Montserrat',
    family: 'Montserrat',
    weight: 900,
    use: 'Bold all-rounder',
  },
  {
    value: 'archivo',
    label: 'Archivo Black',
    family: 'Archivo Black',
    weight: 400,
    use: 'Heavy and blunt',
  },
  {
    value: 'playfair',
    label: 'Playfair',
    family: 'Playfair Display',
    weight: 900,
    use: 'Editorial, premium',
  },
  {
    value: 'marker',
    label: 'Marker',
    family: 'Permanent Marker',
    weight: 400,
    use: 'Handwritten, personal',
  },
  {
    value: 'fredoka',
    label: 'Fredoka',
    family: 'Fredoka',
    weight: 700,
    use: 'Friendly, rounded',
  },
  {
    value: 'mono',
    label: 'JetBrains Mono',
    family: 'JetBrains Mono',
    weight: 800,
    use: 'Tech, code',
  },
  {
    value: 'imfell',
    label: 'IM Fell',
    family: 'IM Fell English',
    weight: 400,
    use: 'Old print, literary',
  },
  {
    value: 'limelight',
    label: 'Limelight',
    family: 'Limelight',
    weight: 400,
    use: 'Art deco, marquee',
  },
  {
    value: 'blackhan',
    label: 'Black Han Sans',
    family: 'Black Han Sans',
    weight: 400,
    use: 'Dense poster block',
  },
];
const fontDef = (l: any) => FONTS.find((f) => f.value === l?.font);
const fontSample = (f: (typeof FONTS)[number]) =>
  htmlSafe(`font-family: '${f.family}', sans-serif; font-weight: ${f.weight}`);
// The font files live beside this module (all are SIL Open Font License).
// Installing from the catalog copies modules but not fonts/, so a missing file
// loads the same face, pinned, from jsDelivr.
const fontFaces = new Map<string, Promise<void>>();
function loadFont(f: (typeof FONTS)[number]): Promise<void> {
  let p = fontFaces.get(f.value);
  if (!p) {
    let pkg = f.family.toLowerCase().replace(/ /g, '-');
    let load = (src: string) =>
      new FontFace(f.family, `url(${src})`, {
        weight: String(f.weight),
      }).load();
    p = load(new URL(`./fonts/${f.value}.woff2`, here).href)
      .catch(() =>
        load(
          `https://cdn.jsdelivr.net/npm/@fontsource/${pkg}@5.1.0/files/${pkg}-latin-${f.weight}-normal.woff2`,
        ),
      )
      .then((loaded) => {
        document.fonts.add(loaded);
      })
      .catch(() => undefined); // a missing file falls back to sans-serif
    fontFaces.set(f.value, p);
  }
  return p;
}
// Paths in a 100×100 box; the catalog's SVGs and the layer PNGs both draw these.
const SHAPES = [
  { value: 'square', label: 'Square', d: 'M0 0H100V100H0Z' },
  {
    value: 'rounded',
    label: 'Rounded square',
    d: 'M20 0H80A20 20 0 0 1 100 20V80A20 20 0 0 1 80 100H20A20 20 0 0 1 0 80V20A20 20 0 0 1 20 0Z',
  },
  {
    value: 'circle',
    label: 'Circle',
    d: 'M50 0A50 50 0 1 1 50 100A50 50 0 1 1 50 0Z',
  },
  { value: 'triangle', label: 'Triangle', d: 'M50 4L100 96H0Z' },
  { value: 'diamond', label: 'Diamond', d: 'M50 0L100 50L50 100L0 50Z' },
  { value: 'hexagon', label: 'Hexagon', d: 'M25 7H75L100 50L75 93H25L0 50Z' },
  {
    value: 'star',
    label: 'Star',
    d: 'M50 2L61.8 36.5H97.6L68.8 57.9L79.4 92.5L50 71.1L20.6 92.5L31.2 57.9L2.4 36.5H38.2Z',
  },
  {
    value: 'heart',
    label: 'Heart',
    d: 'M50 92C20 70 0 52 0 30C0 14 12 4 27 4C38 4 46 10 50 19C54 10 62 4 73 4C88 4 100 14 100 30C100 52 80 70 50 92Z',
  },
  { value: 'arrow', label: 'Arrow', d: 'M0 35H58V12L100 50L58 88V65H0Z' },
  {
    value: 'bubble',
    label: 'Speech bubble',
    d: 'M10 5H90A10 10 0 0 1 100 15V65A10 10 0 0 1 90 75H42L20 95V75H10A10 10 0 0 1 0 65V15A10 10 0 0 1 10 5Z',
  },
];
// A shape's fill (solid, or a CSS-style gradient from colour to colour 2)
// and its glow (size in % of the shape, so it scales with it).
const FILL_TYPES = [
  { value: 'solid', label: 'Solid' },
  { value: 'linear', label: 'Linear' },
  { value: 'radial', label: 'Radial' },
];
export function shapeLook(l: any) {
  let fillType = FILL_TYPES.some((f) => f.value === l?.fillType)
    ? (l.fillType as string)
    : 'solid';
  let glowSize = l?.fill ? 0 : clamp(num(l?.glowSize, 0), 0, 50);
  return {
    fillType,
    color: textColor(l),
    color2: l?.color2 || '#000000',
    angle: clamp(num(l?.angle, 180), 0, 360),
    glowSize,
    glowColor: l?.glowColor || textColor(l),
  };
}
const same = (a: unknown, b: unknown) => a === b;
export const shapeDef = (l: any) =>
  SHAPES.find((x) => x.value === l?.shape) ?? SHAPES[0];
const shapeOf = (l: any) => shapeDef(l).value;
// An image layer's crop: inset from each edge, % of the image (left, top, right, bottom)
const CROP_SIDES = ['cropL', 'cropT', 'cropR', 'cropB'] as const;
const cropOf = (l: any) => CROP_SIDES.map((k) => clamp(num(l?.[k], 0), 0, 45));
// An image layer's treatment after crop and cut-out: a tone, a rim light (a
// hard edge in rimColor plus a glow, rimGlow % of its height) and a soft
// edge (the outer softEdge % of it fades out).
const TONES = [
  { value: 'none', label: 'None', filter: 'none' },
  { value: 'grey', label: 'Grey', filter: 'grayscale(1)' },
  {
    value: 'contrast',
    label: 'Contrast',
    filter: 'grayscale(1) contrast(1.5) brightness(1.05)',
  },
];
export function imageLook(l: any) {
  let tone = TONES.find((t) => t.value === l?.tone) ?? TONES[0];
  return {
    tone: tone.value,
    filter: tone.filter,
    rimColor: (l?.rimColor as string) || '',
    rimGlow: clamp(num(l?.rimGlow, 0), 0, 20),
    softEdge: clamp(num(l?.softEdge, 0), 0, 100),
  };
}
const hasImageLook = (k: ReturnType<typeof imageLook>) =>
  k.tone !== 'none' || Boolean(k.rimColor) || k.softEdge > 0;

// A layer that becomes its own PNG (a text, or a cropped image) is keyed by
// everything that shapes the pixels; `fileOf` holds the key of the saved file,
// so a stale file is ignored. undefined = nothing to render.
function renderKey(l: any): string | undefined {
  if (isText(l)) {
    let t = String(l?.text ?? '').trim();
    if (!t) return undefined;
    let key = l?.font
      ? `text|${textColor(l)}|${l.font}|${t}`
      : `text|${textColor(l)}|${t}`;
    // a text with the old default look keeps its old key, so saved PNGs stay valid
    let lk = textLook(l);
    let plain =
      !l?.letterSpacing &&
      l?.lineHeight == null &&
      lk.effect === 'soft' &&
      !l?.effectColor;
    if (!plain)
      key += `|${lk.spacing},${lk.lineHeight},${lk.effect},${lk.effectColor}`;
    // centred with no accent keeps the key it had before these existed
    return lk.align === 'center' && !lk.accentColor
      ? key
      : `${key}|${lk.align},${lk.accentOn},${lk.accentColor}`;
  }
  if (isShape(l)) {
    let k = shapeLook(l);
    let key = `shape|${shapeOf(l)}|${k.color}`;
    // a flat shape keeps its old key, so saved PNGs stay valid
    if (k.fillType !== 'solid') key += `|${k.fillType},${k.color2},${k.angle}`;
    return k.glowSize ? `${key}|glow,${k.glowColor},${k.glowSize}` : key;
  }
  let url = l?.image?.url;
  let c = cropOf(l);
  let k = imageLook(l);
  // an untouched image has no PNG of its own; a crop keeps its old key
  let look = hasImageLook(k)
    ? `|${k.tone},${k.rimColor},${k.rimGlow},${k.softEdge}`
    : '';
  if (!url || (c.every((v) => !v) && !look)) return undefined;
  return `crop|${url}|${l.cutout ? 1 : 0}|${c.join(',')}${look}`;
}

// What a layer finally shows: its rendered PNG when it has one, else its
// photo or cut-out. `ren` holds this page's renders by key.
export function finalSource(
  l: any,
  cut: Record<string, CutState> | undefined,
  ren: Record<string, CutState> | undefined,
) {
  let key = renderKey(l);
  let base = isDrawn(l) ? undefined : layerSource(l, cut);
  if (!key) return base;
  if (base?.pending) return base; // crop waits for the cut-out
  let r = ren?.[key];
  // a PNG saved from the editor (fileUrl) is newer than the one the card came with (file)
  let src =
    r?.state === 'ready'
      ? r.src
      : l.fileOf === key
        ? l.fileUrl || l.file?.url
        : undefined;
  if (src) return { url: key, src, pending: false };
  if (isDrawn(l))
    return r?.state === 'error'
      ? undefined
      : { url: key, src: '', pending: true };
  return r?.state === 'error' ? base : base && { ...base, pending: true };
}

// A text layer as a PNG, one line per line break, in its look (see
// textLook). Height includes the padding, so size = this box.
async function textPng(
  text: string,
  color: string,
  family: string,
  weight = 800,
  look: ReturnType<typeof textLook> = textLook({}),
): Promise<Blob> {
  let size = 160;
  let lh = size * look.lineHeight;
  // a neon glow spreads about an em; keep it inside the PNG
  let pad = size * (look.effect === 'neon' ? 0.9 : 0.35);
  let font = `${weight} ${size}px ${family || 'sans-serif'}`;
  // a font still loading draws in a fallback face, so wait for this one
  await document.fonts?.load(font).catch(() => undefined);
  let c = document.createElement('canvas');
  let g = c.getContext('2d')!;
  let setup = () => {
    g.font = font;
    (g as any).letterSpacing = `${look.spacing * size}px`;
  };
  setup();
  let lines = text.split('\n');
  let w = Math.max(1, ...lines.map((l) => g.measureText(l).width));
  c.width = Math.ceil(w + pad * 2);
  c.height = Math.ceil(lines.length * lh + pad * 2);
  setup(); // resizing the canvas resets the context
  g.textBaseline = 'middle';
  let at = (i: number) => pad + lh * (i + 0.5);
  // each line as runs of [text, x, colour]: aligned in the block, the accent split off
  let runs = lines.map((l, i) => {
    let lw = g.measureText(l).width;
    let x =
      pad +
      (look.align === 'left'
        ? 0
        : look.align === 'right'
          ? w - lw
          : (w - lw) / 2);
    let cut = -1; // where the accent starts in this line, -1 = none
    if (
      look.accentOn === 'last-line' &&
      i === lines.length - 1 &&
      lines.length > 1
    )
      cut = 0;
    else if (look.accentOn === 'last-word' && i === lines.length - 1)
      cut = l.lastIndexOf(' ') + 1;
    else if (look.accentOn === 'first-word' && i === 0)
      cut = l.includes(' ') ? l.indexOf(' ') : l.length;
    if (cut < 0) return [[l, x, color]];
    let [a, b] = [l.slice(0, cut), l.slice(cut)];
    let ax = x + g.measureText(a).width;
    return look.accentOn === 'first-word'
      ? [
          [a, x, look.accentColor],
          [b, ax, color],
        ]
      : [
          [a, x, color],
          [b, ax, look.accentColor],
        ];
  });
  let each = (draw: (t: string, x: number, y: number) => void) =>
    runs.forEach((r, i) =>
      r.forEach(
        ([t, x, col]) =>
          t &&
          ((g.fillStyle = col as string),
          draw(t as string, x as number, at(i))),
      ),
    );
  // one pass of every line with a given shadow (blur and offset in em)
  let pass = (shadow: string, blur: number, dy = 0) => {
    g.shadowColor = shadow;
    g.shadowBlur = blur * size;
    g.shadowOffsetY = dy * size;
    each((t, x, y) => g.fillText(t, x, y));
  };
  let ec = look.effectColor;
  if (look.effect === 'soft') pass(ec, 0.3, 0.05);
  else if (look.effect === 'hard') {
    pass('rgba(0,0,0,0.6)', 0.25); // ambient dark behind the block shadow
    pass(ec, 0, 0.06);
  } else if (look.effect === 'neon') {
    // white-hot core, then wider coloured halos (the poster's text-shadow stack)
    pass('#ffffff', 0.08);
    pass(ec, 0.25);
    pass(ec, 0.55);
    pass(ec, 1);
  } else if (look.effect === 'outline') {
    g.strokeStyle = ec;
    g.lineWidth = size * 0.08; // half of it shows outside the letter
    g.lineJoin = 'round';
    each((t, x, y) => g.strokeText(t, x, y));
    pass('transparent', 0);
  } else pass('transparent', 0);
  return toBlob(c, 'image/png');
}

// A shape as a PNG, square canvas, so its scale sizes it like any layer.
// A glow pads the canvas so it is never clipped at the layer's edge.
async function shapePng(
  d: string,
  look: ReturnType<typeof shapeLook>,
): Promise<Blob> {
  let n = 512;
  let m = look.glowSize * 1.5; // margin, in the path's 100-unit box
  let c = document.createElement('canvas');
  c.width = c.height = Math.ceil((n * (100 + 2 * m)) / 100);
  let g = c.getContext('2d')!;
  g.scale(n / 100, n / 100);
  g.translate(m, m);
  let fill: string | CanvasGradient = look.color;
  if (look.fillType === 'linear') {
    // CSS angles: 0deg points up, 180deg (the default) runs top to bottom
    let t = (look.angle * Math.PI) / 180;
    let dx = Math.sin(t);
    let dy = -Math.cos(t);
    let half = 50 * (Math.abs(dx) + Math.abs(dy));
    fill = g.createLinearGradient(
      50 - dx * half,
      50 - dy * half,
      50 + dx * half,
      50 + dy * half,
    );
  } else if (look.fillType === 'radial') {
    fill = g.createRadialGradient(50, 50, 0, 50, 50, 50 * Math.SQRT2); // farthest corner
  }
  if (typeof fill !== 'string') {
    fill.addColorStop(0, look.color);
    fill.addColorStop(1, look.color2);
  }
  g.fillStyle = fill;
  let path = new Path2D(d);
  if (look.glowSize) {
    g.shadowColor = look.glowColor;
    g.shadowBlur = (look.glowSize * n) / 100; // shadowBlur ignores the scale
    g.fill(path);
    g.fill(path); // twice: a glow that reads at tile size
    g.shadowColor = 'transparent';
  }
  g.fill(path);
  return toBlob(c, 'image/png');
}

// An image in its look (see imageLook). A rim pads the canvas so the glow is
// never clipped at the layer's edge.
async function imageLookPng(
  blob: Blob,
  k: ReturnType<typeof imageLook>,
): Promise<Blob> {
  let b = await createImageBitmap(blob);
  let { width: w, height: h } = b;
  let c = document.createElement('canvas');
  c.width = w;
  c.height = h;
  let g = c.getContext('2d')!;
  g.filter = k.filter;
  g.drawImage(b, 0, 0);
  g.filter = 'none';
  if (k.softEdge) {
    // an elliptical mask: solid in the middle, fading over the outer softEdge %
    g.globalCompositeOperation = 'destination-in';
    g.translate(w / 2, h / 2);
    g.scale(w / 2, h / 2);
    let fade = g.createRadialGradient(0, 0, 0, 0, 0, 1);
    fade.addColorStop(1 - k.softEdge / 100, '#000');
    fade.addColorStop(1, 'rgba(0,0,0,0)');
    g.fillStyle = fade;
    g.fillRect(-1, -1, 2, 2);
    g.setTransform(1, 0, 0, 1, 0, 0);
    g.globalCompositeOperation = 'source-over';
  }
  if (!k.rimColor) return toBlob(c, 'image/png');
  // the references' drop-shadow(-6px -4px 0 rim) drop-shadow(0 0 50px rim/0.6) on a ~620px person
  let off = h * 0.01;
  let blur = (h * k.rimGlow) / 100;
  let pad = Math.ceil(off + blur * 1.5);
  let o = document.createElement('canvas');
  o.width = w + pad * 2;
  o.height = h + pad * 2;
  let og = o.getContext('2d')!;
  og.shadowColor = k.rimColor;
  if (blur) {
    og.globalAlpha = 0.6;
    og.shadowBlur = blur;
    og.drawImage(c, pad, pad);
    og.globalAlpha = 1;
    og.shadowBlur = 0;
  }
  og.shadowOffsetX = -off;
  og.shadowOffsetY = -off * 0.66;
  og.drawImage(c, pad, pad);
  og.shadowColor = 'transparent';
  og.drawImage(c, pad, pad);
  return toBlob(o, 'image/png');
}

// Where `object-fit` + `object-position` + `scale()` about the focus point put
// the media inside a W×H frame. One function so the preview drag and the
// canvas export agree on the geometry.
function mediaRect(
  iw: number,
  ih: number,
  W: number,
  H: number,
  s: ReturnType<typeof settings>,
) {
  let k = s.fit === 'fit' ? Math.min(W / iw, H / ih) : Math.max(W / iw, H / ih);
  let dw = iw * k * s.zoom;
  let dh = ih * k * s.zoom;
  // origin at focus% of the frame; left edge = p * (W - dw)
  return {
    x: (s.fx / 100) * (W - dw),
    y: (s.fy / 100) * (H - dh),
    w: dw,
    h: dh,
  };
}

// — browser-side helpers (live formats only) ——————————————————————————————

function b64ToBlob(b64: string, type: string) {
  let bin = atob(b64);
  let bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return new Blob([bytes], { type });
}

async function blobToB64(blob: Blob) {
  let bytes = new Uint8Array(await blob.arrayBuffer());
  let out = '';
  for (let i = 0; i < bytes.length; i += 0x8000) {
    out += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  }
  return btoa(out);
}

// Realm files are private: read them through the host's authed fetch so the
// canvas gets same-origin blob bytes and never taints.
const BLOBS = new Map<string, Promise<Blob>>();
function readBlob(url: string, toolCtx: any): Promise<Blob> {
  let hit = BLOBS.get(url);
  if (hit) return hit;
  let p = (async () => {
    if (toolCtx) {
      let r: any = await new ReadBinaryFileCommand(toolCtx).execute({
        fileIdentifier: url,
      } as any);
      return b64ToBlob(r.base64Content, r.contentType || '');
    }
    let res = await fetch(url, { credentials: 'include' });
    if (!res.ok) throw new Error(`${res.status} reading ${url}`);
    return res.blob();
  })();
  p.catch(() => BLOBS.delete(url));
  BLOBS.set(url, p);
  return p;
}

// Person segmentation: MediaPipe Image Segmenter, pinned, loaded once.
const MP_VERSION = '1.2.0';
const MP_BASE = `https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@${MP_VERSION}`;
const MP_MODEL =
  'https://storage.googleapis.com/mediapipe-models/image_segmenter/selfie_multiclass_256x256/float32/latest/selfie_multiclass_256x256.tflite';
// A real dynamic import of a CDN URL, out of reach of the realm loader's
// import rewriting.
const importUrl = new Function('u', 'return import(u)') as (
  u: string,
) => Promise<any>;
let segmenterP: Promise<any> | undefined;
function segmenter() {
  segmenterP ??= (async () => {
    let mp = await importUrl(`${MP_BASE}/vision_bundle.mjs`);
    let files = await mp.FilesetResolver.forVisionTasks(`${MP_BASE}/wasm`);
    return mp.ImageSegmenter.createFromOptions(files, {
      baseOptions: { modelAssetPath: MP_MODEL, delegate: 'CPU' },
      runningMode: 'IMAGE',
      outputConfidenceMasks: true,
      outputCategoryMask: false,
    });
  })();
  segmenterP.catch(() => (segmenterP = undefined));
  return segmenterP;
}

// Cut the person out of `blob`: alpha = 1 - background confidence, eased to a
// firmer edge, then cropped to the person's bounding box.
async function cutOut(blob: Blob): Promise<Blob> {
  let seg = await segmenter();
  let bmp = await createImageBitmap(blob);
  let { width: w, height: h } = bmp;
  let c = document.createElement('canvas');
  c.width = w;
  c.height = h;
  let g = c.getContext('2d', { willReadFrequently: true })!;
  g.drawImage(bmp, 0, 0);
  let result = seg.segment(c);
  let mask = result.confidenceMasks[0]; // class 0 = background
  let bg: Float32Array = mask.getAsFloat32Array();
  let mw = mask.width;
  let mh = mask.height;
  let n = w * h;
  let alpha = new Uint8ClampedArray(n);
  for (let y = 0; y < h; y++) {
    let my = Math.min(mh - 1, Math.floor((y * mh) / h));
    for (let x = 0; x < w; x++) {
      let mx = Math.min(mw - 1, Math.floor((x * mw) / w));
      let a = clamp((1 - bg[my * mw + mx] - 0.25) / 0.5, 0, 1);
      alpha[y * w + x] = Math.round(a * a * (3 - 2 * a) * 255);
    }
  }
  result.close?.();
  // Keep only the largest solid blob: shadows and props the model half-claims
  // come out as islands.
  let label = new Int32Array(n);
  let stack = new Int32Array(n);
  let best = 0,
    bestSize = 0,
    next = 0;
  for (let i = 0; i < n; i++) {
    if (alpha[i] < 128 || label[i]) continue;
    let id = ++next,
      size = 0,
      top = 0;
    stack[top++] = i;
    label[i] = id;
    while (top) {
      let p = stack[--top];
      size++;
      let x = p % w;
      for (let q of [
        p - w,
        p + w,
        x > 0 ? p - 1 : -1,
        x < w - 1 ? p + 1 : -1,
      ]) {
        if (q >= 0 && q < n && !label[q] && alpha[q] >= 128) {
          label[q] = id;
          stack[top++] = q;
        }
      }
    }
    if (size > bestSize) [best, bestSize] = [id, size];
  }
  if (!best) throw new Error('No person found in that photo');
  let img = g.getImageData(0, 0, w, h);
  let d = img.data;
  let minX = w,
    minY = h,
    maxX = -1,
    maxY = -1;
  for (let i = 0; i < n; i++) {
    let keep = label[i] === best || (!label[i] && alpha[i] > 0);
    d[i * 4 + 3] = keep ? alpha[i] : 0;
    if (label[i] === best) {
      let x = i % w,
        y = (i - x) / w;
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
    }
  }
  g.putImageData(img, 0, 0);
  let pad = Math.round(Math.max(w, h) * 0.01);
  minX = Math.max(0, minX - pad);
  minY = Math.max(0, minY - pad);
  maxX = Math.min(w - 1, maxX + pad);
  maxY = Math.min(h - 1, maxY + pad);
  let cw = maxX - minX + 1;
  let ch = maxY - minY + 1;
  let out = document.createElement('canvas');
  out.width = cw;
  out.height = ch;
  out.getContext('2d')!.drawImage(c, minX, minY, cw, ch, 0, 0, cw, ch);
  return new Promise((res, rej) =>
    out.toBlob(
      (b) => (b ? res(b) : rej(new Error('PNG encode failed'))),
      'image/png',
    ),
  );
}

// In-memory cut-outs, one per person URL, for the life of the page.
const CUTOUTS = new Map<string, Promise<string>>();

// The overlay's insets: how far the layer runs past the stage, plus a
// margin so a handle on the stage edge is not half clipped.
const keepHandlesInView = modifier((el: HTMLElement, [_style]: unknown[]) => {
  // the stage around the canvas, so handles may sit in its margin
  let frame = el.closest('[data-ta-pasteboard]') ?? el.parentElement;
  if (!frame) return;
  let fit = () => {
    let f = frame!.getBoundingClientRect();
    let b = el.getBoundingClientRect();
    let m = 10;
    let px = (v: number) => `${Math.max(0, v)}px`;
    el.style.setProperty('--ol', px(f.left + m - b.left));
    el.style.setProperty('--ot', px(f.top + m - b.top));
    el.style.setProperty('--or', px(b.right - (f.right - m)));
    el.style.setProperty('--ob', px(b.bottom - (f.bottom - m)));
  };
  fit();
  let img = el.querySelector('img');
  img?.addEventListener('load', fit);
  let ro = new ResizeObserver(fit);
  ro.observe(frame);
  return () => {
    img?.removeEventListener('load', fit);
    ro.disconnect();
  };
});

// — compose: the studio's buttons and the compose-thumbnail command share this ——

const srcBlob = async (src: string, toolCtx: any): Promise<Blob> =>
  src.startsWith('blob:')
    ? (await fetch(src)).blob()
    : readBlob(bare(src), toolCtx);

// A layer's own pixels: a text, a shape, or its image (cut out first when
// asked, then cropped). A cut-out no one has saved yet is made here.
async function drawLayer(
  l: any,
  toolCtx: any,
  cut?: Record<string, CutState>,
): Promise<Blob> {
  if (isShape(l)) return shapePng(shapeDef(l).d, shapeLook(l));
  if (isText(l)) {
    let f = fontDef(l);
    if (f) await loadFont(f);
    let family = f
      ? `'${f.family}', sans-serif`
      : getComputedStyle(document.body).fontFamily;
    return textPng(
      String(l.text ?? '').trim(),
      textColor(l),
      family,
      f?.weight,
      textLook(l),
    );
  }
  let base = layerSource(l, cut);
  if (!base) throw new Error('an image layer has no image');
  let blob = base.pending
    ? await cutOut(await readBlob(base.url, toolCtx))
    : await srcBlob(base.src, toolCtx);
  let [L, T, R, B] = cropOf(l);
  let look = imageLook(l);
  if (!L && !T && !R && !B)
    return hasImageLook(look) ? imageLookPng(blob, look) : blob;
  let b = await createImageBitmap(blob);
  let sw = Math.max(1, Math.round((b.width * (100 - L - R)) / 100));
  let sh = Math.max(1, Math.round((b.height * (100 - T - B)) / 100));
  let c = document.createElement('canvas');
  c.width = sw;
  c.height = sh;
  c.getContext('2d')!.drawImage(
    b,
    (b.width * L) / 100,
    (b.height * T) / 100,
    sw,
    sh,
    0,
    0,
    sw,
    sh,
  );
  let cropped = await toBlob(c, 'image/png');
  return hasImageLook(look) ? imageLookPng(cropped, look) : cropped;
}

// The studio at its format's exact size. `cut`/`ren` are the page's own
// cut-outs and renders; without them (a command) every layer comes from its
// saved PNG, or is drawn here when it has none.
// ponytail: a command re-segments an unsaved cut-out on every run; opening the studio once saves it
async function composeStudio(
  m: any,
  toolCtx: any,
  cut?: Record<string, CutState>,
  ren?: Record<string, CutState>,
): Promise<HTMLCanvasElement> {
  let s = settings(m);
  let { w: W, h: H } = s;
  let c = document.createElement('canvas');
  c.width = W;
  c.height = H;
  let g = c.getContext('2d')!;
  g.fillStyle = s.bg;
  g.fillRect(0, 0, W, H);
  let media = m.media;
  if (media?.url) {
    let b = await createImageBitmap(await readBlob(media.url, toolCtx));
    let r = mediaRect(b.width, b.height, W, H, s);
    g.drawImage(b, r.x, r.y, r.w, r.h);
  }
  for (let l of m.layers ?? []) {
    let shown = finalSource(l, cut, ren);
    if (!shown) continue;
    let blob =
      shown.src && !shown.pending
        ? await srcBlob(shown.src, toolCtx)
        : await drawLayer(l, toolCtx, cut);
    let b = await createImageBitmap(blob);
    let geo = layerGeom(l, W / H);
    let ph = H * geo.s;
    let pw = (ph * b.width) / b.height;
    let pl = layerPlace(l);
    g.save();
    g.translate((W * geo.x) / 100, (H * geo.y) / 100);
    g.rotate((pl.rot * Math.PI) / 180);
    g.globalAlpha = pl.alpha;
    g.globalCompositeOperation = (
      pl.blend === 'normal' ? 'source-over' : pl.blend
    ) as GlobalCompositeOperation;
    g.drawImage(b, -pw / 2, -ph / 2, pw, ph);
    g.restore();
  }
  return c;
}

const realmOfCard = (m: any): string =>
  (m[realmURL] as URL | undefined)?.href ?? new URL('./', here).href;
const studioSlug = (m: any) =>
  slug(lastSegment(m.id) || m.cardTitle || 'thumbnail');

async function writeRealmFile(
  toolCtx: any,
  path: string,
  blob: Blob,
  contentType: string,
  realm: string,
) {
  let r: any = await new WriteBinaryFileCommand(toolCtx).execute({
    path,
    realm,
    base64Content: await blobToB64(blob),
    contentType,
    useNonConflictingFilename: false,
  } as any);
  let url: string = r?.fileIdentifier ?? `${realm}${path}`;
  BLOBS.set(url, Promise.resolve(blob));
  return url;
}
// The same route the host's own thumbnail tool takes: a store patch, so a
// linksTo can point at a file without a FileDef instance in hand.
async function patchCardWith(toolCtx: any, id: string, patch: any) {
  await new PatchCardInstanceCommand(toolCtx, {
    cardType: CardDef,
  } as any).execute({ cardId: id, patch } as any);
}

// Points a card's cardInfo.cardThumbnail at `url`. Only that link changes: the
// card's file is read fresh and written back with it swapped, so an edit the
// app hasn't loaded yet survives (a store patch saves the app's whole copy).
export async function setCardThumbnail(toolCtx: any, card: any, url: string) {
  let realm: string | undefined = card?.[realmURL]?.href;
  if (!card?.id || !realm) throw new Error('the target card has no realm');
  let file: any = await new ReadBinaryFileCommand(toolCtx).execute({
    fileIdentifier: `${card.id}.json`,
  } as any);
  let bin = atob(file.base64Content);
  let doc = JSON.parse(
    new TextDecoder().decode(Uint8Array.from(bin, (ch) => ch.charCodeAt(0))),
  );
  doc.data.relationships = {
    ...doc.data.relationships,
    'cardInfo.cardThumbnail': { links: { self: url } },
  };
  let json = new Blob([JSON.stringify(doc, null, 2)], {
    type: 'application/vnd.card+json',
  });
  await new WriteBinaryFileCommand(toolCtx).execute({
    path: `${card.id.slice(realm.length)}.json`,
    realm,
    base64Content: await blobToB64(json),
    contentType: 'application/vnd.card+json',
    useNonConflictingFilename: false,
  } as any);
}

// Compose the studio into thumbnails/<card>.png in its own workspace. Same
// path every time, so composing again overwrites it. `link` also points the
// card's `output` at it; only safe when `m` is the live, current instance.
// With a target (the Thumbnail Generator passes its source card), the PNG is also written
// beside the target as <its folder>/thumbnails/<slug>-<run>.png (a new name
// every time: viewers cache by URL) and becomes its cardInfo.cardThumbnail.
export async function composeThumbnail(
  m: any,
  toolCtx: any,
  {
    cut,
    ren,
    link = false,
    target,
  }: {
    cut?: Record<string, CutState>;
    ren?: Record<string, CutState>;
    link?: boolean;
    target?: any;
  } = {},
) {
  let c = await composeStudio(m, toolCtx, cut, ren);
  let png = await toBlob(c, 'image/png');
  let path = `thumbnails/${studioSlug(m)}.png`;
  let url = await writeRealmFile(
    toolCtx,
    path,
    png,
    'image/png',
    realmOfCard(m),
  );
  if (link && bare(m.output?.url ?? m.output?.id) !== url) {
    await patchCardWith(toolCtx, m.id, {
      relationships: { output: { links: { self: url } } },
    });
  }
  let targetUrl: string | undefined;
  if (target?.id) {
    let realm: string | undefined = target[realmURL]?.href;
    if (!realm) throw new Error('the target card has no realm');
    let rel = target.id.slice(realm.length);
    let dir = rel.slice(0, rel.lastIndexOf('/') + 1);
    let run = Date.now().toString(36);
    targetUrl = await writeRealmFile(
      toolCtx,
      `${dir}thumbnails/${slug(lastSegment(target.id))}-${run}.png`,
      png,
      'image/png',
      realm,
    );
    await setCardThumbnail(toolCtx, target, targetUrl);
  }
  return { url, path, width: c.width, height: c.height, targetUrl };
}

// — the frame (every format renders this) ——————————————————————————————

interface FrameSig {
  Args: {
    model: any;
    live?: boolean;
    cut?: Record<string, CutState>;
    ren?: Record<string, CutState>;
    selected?: number;
    onMediaEl?: (el: HTMLImageElement | null) => void;
  };
}

const report = modifier(
  (el: HTMLImageElement, [cb]: [((e: any) => void) | undefined]) => {
    cb?.(el);
    return () => cb?.(null);
  },
);

class Frame extends GlimmerComponent<FrameSig> {
  get s() {
    return settings(this.args.model);
  }
  get mediaUrl(): string | undefined {
    return this.args.model?.media?.url;
  }
  get frameClass() {
    let s = this.s;
    return `frame${s.fit === 'fit' ? ' is-fit' : ''}`;
  }
  // The shape comes from the exact pixel size, so a custom size previews as
  // it exports.
  get blank() {
    return this.args.live && !this.args.model?.layers?.length;
  }
  get frameStyle() {
    let s = this.s;
    let short = (Math.min(s.w, s.h) / s.w) * 100;
    return htmlSafe(
      `--ta-fx:${s.fx}%;--ta-fy:${s.fy}%;--ta-z:${s.zoom};--ta-bg:${s.bg};` +
        `--ta-arw:${s.w};--ta-arh:${s.h};--ta-short:${short}cqw`,
    );
  }
  get layers() {
    let list: any[] = this.args.model?.layers ?? [];
    let out = [];
    for (let i = 0; i < list.length; i++) {
      let src = finalSource(list[i], this.args.cut, this.args.ren);
      // a prerendered tile never shows a photo that is meant to be cut out
      // or cropped, nor a text that is not rendered yet
      if (!src?.src || (src.pending && !this.args.live)) continue;
      let g = layerGeom(list[i], this.s.w / this.s.h);
      let pl = layerPlace(list[i]);
      let place = `--ta-lx:${g.x}%;--ta-ly:${g.y}%;--ta-ls:${g.s * 100}%;--ta-lr:${pl.rot}deg`;
      out.push({
        i,
        src: src.src,
        pending: src.pending,
        fill: Boolean(list[i]?.fill),
        selected: this.args.selected === i,
        cls:
          'layer' +
          (src.pending ? ' is-pending' : '') +
          (list[i]?.fill ? ' is-fill' : ''),
        // the handles share the rotation; only the drawn layer fades and blends
        style: htmlSafe(place),
        look: htmlSafe(
          `${place};opacity:${pl.alpha};mix-blend-mode:${pl.blend}`,
        ),
      });
    }
    return out;
  }
  get selectedLayer() {
    return this.args.live
      ? this.layers.find((L) => L.selected && !L.fill)
      : undefined;
  }
  <template>
    <div class={{this.frameClass}} style={{this.frameStyle}} data-ta-frame>
      <div class='clip'>
        {{#if this.mediaUrl}}
          <img
            class='media'
            src={{this.mediaUrl}}
            alt=''
            draggable='false'
            {{report @onMediaEl}}
          />
        {{else if this.blank}}
          <p class='empty'>Add a background or a layer to start</p>
        {{/if}}
        {{#each this.layers key='i' as |L|}}
          <span class={{L.cls}} style={{L.look}} data-ta-layer={{L.i}}>
            <img class='layer-img' src={{L.src}} alt='' draggable='false' />
          </span>
          {{#if L.pending}}
            <span class='busy' style={{L.style}}>Working…</span>
          {{/if}}
        {{/each}}
      </div>
      {{! the selected layer's outline and handles, drawn above every layer
          so a layer on top never hides them; a hidden copy of the image sizes it }}
      {{#if this.selectedLayer}}
        <span
          class='layer handles'
          style={{this.selectedLayer.style}}
          data-ta-layer={{this.selectedLayer.i}}
          {{keepHandlesInView this.selectedLayer.style}}
        >
          <img
            class='layer-img ghost'
            src={{this.selectedLayer.src}}
            alt=''
            draggable='false'
          />
          <span class='resize nw' data-ta-resize aria-hidden='true'></span>
          <span class='resize ne' data-ta-resize aria-hidden='true'></span>
          <span class='resize sw' data-ta-resize aria-hidden='true'></span>
          <span class='resize se' data-ta-resize aria-hidden='true'></span>
        </span>
      {{/if}}
    </div>
    <style scoped>
      .frame {
        --ta-short: 100cqw;
        position: relative;
        container-type: inline-size;
        width: var(--ta-frame-w, 100%);
        aspect-ratio: var(--ta-arw) / var(--ta-arh);
        background-color: var(--ta-bg);
        user-select: none;
        touch-action: none;
      }
      /* what is drawn stops at the canvas edge; the selection handles do not */
      .clip {
        position: absolute;
        inset: 0;
        overflow: hidden;
      }
      .media {
        position: absolute;
        inset: 0;
        width: 100%;
        height: 100%;
        max-width: none;
        object-fit: cover;
        object-position: var(--ta-fx) var(--ta-fy);
        transform: scale(var(--ta-z));
        transform-origin: var(--ta-fx) var(--ta-fy);
        pointer-events: none;
      }
      .is-fit .media {
        object-fit: contain;
      }
      .layer {
        position: absolute;
        left: var(--ta-lx);
        top: var(--ta-ly);
        height: var(--ta-ls);
        transform: translate(-50%, -50%) rotate(var(--ta-lr, 0deg));
      }
      .layer-img {
        display: block;
        height: 100%;
        width: auto;
        max-width: none;
      }
      /* drag any corner to size the layer about its centre */
      .resize {
        position: absolute;
        width: 1rem;
        height: 1rem;
        border: 2px solid var(--background);
        border-radius: 50%;
        background-color: var(--ring);
        cursor: nwse-resize;
      }
      /* --ot/--or/--ob/--ol: how far the layer runs past the canvas,
         so a layer bigger than the canvas keeps its handles in reach */
      .resize.nw,
      .resize.ne {
        top: calc(var(--ot, 0px) - 0.5rem);
      }
      .resize.sw,
      .resize.se {
        bottom: calc(var(--ob, 0px) - 0.5rem);
      }
      .resize.nw,
      .resize.sw {
        left: calc(var(--ol, 0px) - 0.5rem);
      }
      .resize.ne,
      .resize.se {
        right: calc(var(--or, 0px) - 0.5rem);
      }
      .resize.ne,
      .resize.sw {
        cursor: nesw-resize;
      }
      /* a background stays put: clicks pass through to pan the photo */
      .layer.is-fill {
        pointer-events: none;
      }
      .layer.is-pending {
        opacity: 0.45 !important;
      }
      .handles {
        pointer-events: none;
      }
      .handles::before {
        content: '';
        position: absolute;
        inset: var(--ot, 0px) var(--or, 0px) var(--ob, 0px) var(--ol, 0px);
        outline: 2px dashed var(--ring);
        outline-offset: 2px;
      }
      .ghost {
        visibility: hidden;
      }
      .handles .resize {
        pointer-events: auto;
      }
      .busy {
        position: absolute;
        left: var(--ta-lx);
        top: var(--ta-ly);
        transform: translate(-50%, -50%);
        padding: var(--boxel-sp-5xs) var(--boxel-sp-xs);
        border-radius: var(--boxel-border-radius-sm);
        background-color: var(--popover);
        color: var(--popover-foreground);
        font-size: var(--boxel-font-size-xs);
        white-space: nowrap;
        pointer-events: none;
      }
      .empty {
        position: absolute;
        inset: 0;
        display: grid;
        place-items: center;
        padding: var(--boxel-sp);
        color: white;
        font-size: max(0.7rem, calc(0.05 * var(--ta-short)));
        text-align: center;
        opacity: 0.75;
      }
      @container (max-width: 6rem) {
        .empty,
        .busy {
          display: none;
        }
      }
    </style>
  </template>
}

// — the studio (isolated + edit) ——————————————————————————————————————————

const eqCustom = (v: string) => v === 'custom';
const eq = (a: unknown, b: unknown) => a === b;
// the Boxel colour field's own editor (palette, recent colours), for a layer's colour
const ColorEdit = (ColorField as any).edit;

class Studio extends Component<typeof ThumbnailEditor> {
  @tracked cut: Record<string, CutState> = {};
  @tracked ren: Record<string, CutState> = {};
  @tracked selected = -1; // -1 = the background media
  @tracked busy: '' | 'generate' | 'export' = '';
  @tracked outputNote = '';
  mediaEl: HTMLImageElement | null = null;
  drag?: {
    kind: 'media' | 'layer' | 'resize';
    i: number;
    x: number;
    y: number;
    ox: number;
    oy: number;
    W: number;
    H: number;
  };
  // Crop mode shows the whole photo with a box over it. The box is another
  // way to set zoom and pan, so the export needs no crop of its own.
  @tracked cropping = false;
  @tracked cropNat: { w: number; h: number } | undefined;
  cropDrag?: {
    handle: string;
    x: number;
    y: number;
    box: { x: number; y: number; w: number; h: number };
    BW: number;
    BH: number;
  };

  get m(): any {
    return this.args.model;
  }
  get s() {
    return settings(this.m);
  }
  get layers(): any[] {
    return this.m?.layers ?? [];
  }
  get toolCtx(): any {
    let c = this.args.context as any;
    return c?.toolContext ?? c?.commandContext;
  }
  get canEdit() {
    return this.args.canEdit !== false;
  }
  get readOnly() {
    return !this.canEdit;
  }
  get zoomLabel() {
    return `${this.s.zoom.toFixed(2)}×`;
  }
  get exportSize() {
    return `${this.s.w}×${this.s.h}`;
  }
  get liveState() {
    let s = this.s;
    let n = this.layers.length;
    return `${formatName(s.format)} · ${s.fit} · ${n} layer${n === 1 ? '' : 's'}`;
  }
  get layerRows() {
    let n = this.layers.length;
    return this.layers.map((l, i) => {
      let src = layerSource(l, this.cut);
      let c = src ? this.cut[src.url] : undefined;
      let key = renderKey(l);
      let shown = finalSource(l, this.cut, this.ren);
      let saved = Boolean(key) && l.fileOf === key;
      let status = isShape(l)
        ? saved
          ? 'Shape, saved'
          : 'Shape, saving…'
        : isText(l)
          ? !key
            ? 'Empty text'
            : saved
              ? 'Text, saved'
              : 'Text, saving…'
          : !src
            ? 'No image'
            : src.pending
              ? 'Removing background…'
              : (l.cutout
                  ? c?.state === 'error'
                    ? 'Cut-out failed, showing the photo'
                    : 'Cut-out'
                  : 'Photo') +
                (key ? (saved ? ', drawn, saved' : ', drawing…') : '');
      return {
        i,
        n: i + 1,
        thumb: shown?.src || undefined,
        name: isShape(l)
          ? `${l.fill ? 'Background' : shapeDef(l).label} ${textColor(l)}`
          : isText(l)
            ? String(l.text ?? '')
                .trim()
                .split('\n')[0] || 'Text'
            : lastSegment(l?.image?.url) || `Layer ${i + 1}`,
        status,
        selected: this.selected === i,
        first: i === 0,
        last: i === n - 1,
      };
    });
  }
  get sel(): any {
    return this.selected >= 0 ? this.layers[this.selected] : undefined;
  }
  get selNote() {
    let key = renderKey(this.sel);
    let note = key ? this.ren[key]?.note : undefined;
    if (note) return note;
    let src = layerSource(this.sel, this.cut);
    return src ? this.cut[src.url]?.note : undefined;
  }
  get selIsText() {
    return isText(this.sel);
  }
  get selIsShape() {
    return isShape(this.sel);
  }
  get selIsImage() {
    return Boolean(this.sel) && !isDrawn(this.sel);
  }
  get selColor() {
    return textColor(this.sel);
  }
  get selFont() {
    return this.sel?.font ?? '';
  }
  get selShape() {
    return shapeLook(this.sel);
  }
  get selAngleLabel() {
    return `${Math.round(this.selShape.angle)}°`;
  }
  get selGlowLabel() {
    return `${Math.round(this.selShape.glowSize)}`;
  }
  get selImage() {
    let k = imageLook(this.sel);
    return {
      ...k,
      glowLabel: `${Math.round(k.rimGlow)}`,
      edgeLabel: `${Math.round(k.softEdge)}`,
    };
  }
  get selPlace() {
    let p = layerPlace(this.sel);
    return {
      ...p,
      rotLabel: `${Math.round(p.rot)}°`,
      alphaLabel: `${Math.round(p.alpha * 100)}%`,
    };
  }
  get selLook() {
    return textLook(this.sel);
  }
  get selSpacing() {
    return this.selLook.spacing.toFixed(2);
  }
  get selLineHeight() {
    return this.selLook.lineHeight.toFixed(2);
  }
  get selCrop() {
    let [l, t, r, b] = cropOf(this.sel);
    return { l, t, r, b };
  }
  get pendingCut() {
    return this.layers.some((l) => finalSource(l, this.cut, this.ren)?.pending);
  }
  // the colour around a photo shown whole; a plain colour background is a layer
  get showBackdrop() {
    return Boolean(this.m?.media) && this.s.fit === 'fit';
  }
  get outputPath() {
    return bare(this.m?.output?.url).replace(this.ownRealm, '');
  }
  get hasContent() {
    return (
      Boolean(this.m?.media?.url) ||
      this.layers.some((l) => l?.image?.url || renderKey(l))
    );
  }

  // — persistence ——————————————————————————————————————————————————————

  // The host saves by id (it also autosaves); every write ends here.
  save() {
    if (!this.canEdit) return;
    (this.args.context as any)?.actions?.saveCard?.(this.m.id);
  }
  // Re-assign the list so the owning card sees a contained change.
  touchLayers() {
    this.m.layers = [...this.layers];
    this.save();
  }
  setAndSave(key: string, value: unknown) {
    if (!this.canEdit) return;
    this.m[key] = value;
    this.save();
  }
  // Custom starts from the current shape's size, so the inputs are never blank
  setFormat = (v: string) => {
    if (!this.canEdit) return;
    if (v === 'custom') {
      this.m.customWidth ??= this.s.w;
      this.m.customHeight ??= this.s.h;
    }
    this.setAndSave('format', v);
  };
  pickFormat = (e: Event) =>
    this.setFormat((e.target as HTMLSelectElement).value);
  setFit = (v: string) => this.setAndSave('fit', v);
  setZoom = (v: number) => this.canEdit && (this.m.zoom = v);
  // range inputs fire `change` once, on release: that is when to save
  @action commit() {
    this.touchLayers();
  }

  writeFile(path: string, blob: Blob, contentType: string, realm: string) {
    return writeRealmFile(this.toolCtx, path, blob, contentType, realm);
  }
  patchCard(id: string, patch: any) {
    return patchCardWith(this.toolCtx, id, patch);
  }
  get ownRealm(): string {
    return realmOfCard(this.m);
  }

  // — choosing files and cards —————————————————————————————————————————

  @action async chooseMedia() {
    if (!this.canEdit) return;
    let file: any = await chooseFile();
    if (!file?.url) return;
    let ok =
      /^image\//.test(file.contentType ?? '') ||
      /\.(jpe?g|png|webp|gif|avif)$/i.test(file.url);
    if (!ok) {
      this.outputNote = `${lastSegment(file.url)} is not a photo.`;
      return;
    }
    this.m.media = file;
    this.save();
  }
  @action clearMedia() {
    if (!this.canEdit) return;
    this.m.media = undefined;
    this.save();
  }
  async pickImage(): Promise<any> {
    let ref = identifyCard(ImageDef);
    return chooseFile(
      ref ? ({ fileType: ref, fileTypeName: 'Image' } as any) : undefined,
    );
  }
  // ticked: the next image added is cut out (the person kept, the rest removed)
  @tracked addCutout = false;
  @action toggleAddCutout(e: Event) {
    this.addCutout = (e.target as HTMLInputElement).checked;
  }
  @action async addLayer() {
    if (!this.canEdit) return;
    this.closeShapes();
    let file = await this.pickImage();
    if (!file?.url) return;
    let layer = new LayerField({
      cutout: this.addCutout,
      x: 50,
      y: 55,
      scale: 0.7,
    });
    (layer as any).image = file;
    this.m.layers = [...this.layers, layer];
    this.selected = this.layers.length - 1;
    this.save();
  }
  @action addTextLayer() {
    if (!this.canEdit) return;
    this.closeShapes();
    let layer = new LayerField({
      kind: 'text',
      text: 'Your text',
      font: 'montserrat',
      color: '#ffffff',
      x: 50,
      y: 20,
      scale: 0.14,
    });
    this.m.layers = [...this.layers, layer];
    this.selected = this.layers.length - 1;
    this.save();
  }
  // the catalog only picks a shape; its own Add button puts it on the canvas
  @tracked shapesOpen = false;
  @tracked pendingShape: string | undefined;
  @action toggleShapes() {
    this.shapesOpen = !this.shapesOpen;
    this.pendingShape = undefined;
  }
  @action closeShapes() {
    this.shapesOpen = false;
    this.pendingShape = undefined;
  }
  @action pickShape(shape: string) {
    this.pendingShape = shape;
  }
  get addShapeText() {
    let label = SHAPES.find((s) => s.value === this.pendingShape)?.label;
    return label ? `Add ${label.toLowerCase()}` : 'Pick a shape';
  }
  @action addShapeLayer() {
    let shape = this.pendingShape;
    if (!this.canEdit || !shape) return;
    this.closeShapes();
    let layer = new LayerField({
      kind: 'shape',
      shape,
      color: '#ffffff',
      x: 50,
      y: 50,
      scale: 0.3,
    });
    this.m.layers = [...this.layers, layer];
    this.selected = this.layers.length - 1;
    this.save();
  }
  // a colour behind every other layer, covering the canvas at any format
  @action addBackground() {
    if (!this.canEdit) return;
    this.closeShapes();
    let layer = new LayerField({
      kind: 'shape',
      shape: 'square',
      color: '#1e293b',
      fill: true,
    });
    this.m.layers = [layer, ...this.layers];
    this.selected = 0;
    this.save();
  }
  @action setFill(on: boolean) {
    if (!this.sel || !this.canEdit) return;
    this.sel.fill = on;
    if (!on) Object.assign(this.sel, { x: 50, y: 50, scale: 0.6 });
    this.touchLayers();
  }
  // typing re-renders the PNG in the browser at once; saving it waits for a pause
  @action setText(e: Event) {
    if (this.sel && this.canEdit)
      this.sel.text = (e.target as HTMLTextAreaElement).value;
  }
  @action setFont(v: string) {
    if (!this.sel || !this.canEdit) return;
    this.sel.font = v;
    this.touchLayers();
  }
  // the picker shows each face in itself, so all of them load with it
  loadFonts = modifier(() => {
    FONTS.forEach((f) => loadFont(f));
  });
  setLayerColor = (v: string | null) => {
    if (!this.sel || !this.canEdit) return;
    this.sel.color = v || '#ffffff';
    this.touchLayers();
  };
  // a slider sets a field as it moves (the row's change commits it);
  // a pick or a colour saves at once
  setSel = (k: string, v: unknown) => {
    if (this.sel && this.canEdit) this.sel[k] = v;
  };
  setSelSave = (k: string, v: unknown) => {
    if (!this.sel || !this.canEdit) return;
    this.sel[k] = v;
    this.touchLayers();
  };
  setCrop = (side: (typeof CROP_SIDES)[number], v: number) => {
    if (this.sel && this.canEdit) this.sel[side] = Math.round(v);
  };
  @action async replaceImage() {
    let l = this.sel;
    if (!l || !this.canEdit) return;
    let file = await this.pickImage();
    if (!file?.url) return;
    l.image = file; // a new image means a new cut-out (keyed by image URL)
    this.touchLayers();
  }
  @action removeLayer(i: number) {
    if (!this.canEdit) return;
    this.m.layers = this.layers.filter((_, j) => j !== i);
    this.selected = -1;
    this.save();
  }
  @action moveLayer(i: number, by: number) {
    this.moveLayerTo(i, i + by);
  }
  moveLayerTo(i: number, j: number) {
    if (!this.canEdit || i === j || j < 0 || j >= this.layers.length) return;
    let next = [...this.layers];
    next.splice(j, 0, ...next.splice(i, 1));
    this.m.layers = next;
    this.selected = j;
    this.save();
  }
  // drag a row onto another to put the layer in that row's place
  @tracked rowDrag = -1;
  @tracked rowOver = -1;
  @action rowDragStart(i: number, e: Event) {
    this.rowDrag = i;
    (e as DragEvent).dataTransfer?.setData('text/plain', String(i)); // Firefox starts no drag without data
  }
  @action rowDragOver(i: number, e: Event) {
    if (this.rowDrag < 0) return;
    e.preventDefault();
    this.rowOver = i;
  }
  @action rowDrop(i: number, e: Event) {
    e.preventDefault();
    this.moveLayerTo(this.rowDrag, i);
    this.rowDragEnd();
  }
  @action rowDragEnd() {
    this.rowDrag = this.rowOver = -1;
  }
  @action select(i: number) {
    this.selected = this.selected === i ? -1 : i;
  }
  @action onMediaEl(el: HTMLImageElement | null) {
    this.mediaEl = el;
  }

  // — crop: a box with handles over the whole photo ————————————————————

  get cropSrc(): string | undefined {
    return this.m?.media?.url;
  }
  get cropHint(): string | undefined {
    if (this.readOnly || !this.m?.media?.url) return undefined;
    if (this.s.fit === 'fit') return 'Switch Fit to Fill to crop.';
    return undefined;
  }
  get cropDisabled() {
    return (
      !this.cropping &&
      (this.readOnly || Boolean(this.cropHint) || !this.cropSrc)
    );
  }
  // The box at zoom 1, as fractions of the photo: the frame's shape, as big
  // as the photo allows
  cropBase() {
    let { w: W, h: H } = this.s;
    let n = this.cropNat!;
    let k = Math.max(W / n.w, H / n.h);
    return { cw: W / (n.w * k), ch: H / (n.h * k) };
  }
  // Read off zoom and pan the way mediaRect places the photo
  get cropBox() {
    if (!this.cropNat) return undefined;
    let s = this.s;
    let { cw, ch } = this.cropBase();
    let w = cw / s.zoom;
    let h = ch / s.zoom;
    return { x: (s.fx / 100) * (1 - w), y: (s.fy / 100) * (1 - h), w, h };
  }
  get cropBoxStyle() {
    let b = this.cropBox;
    return htmlSafe(
      b
        ? `left:${b.x * 100}%;top:${b.y * 100}%;width:${b.w * 100}%;height:${b.h * 100}%`
        : 'display:none',
    );
  }
  get cropStyle() {
    let n = this.cropNat;
    return htmlSafe(n ? `--ta-crop-ar:${n.w}/${n.h}` : '');
  }
  // Write a box back as zoom and pan; zoom's 1–3 range bounds the box size
  applyCrop(x: number, y: number, w: number) {
    let { cw, ch } = this.cropBase();
    let z = clamp(cw / w, 1, 3);
    let bw = cw / z;
    let bh = ch / z;
    x = clamp(x, 0, 1 - bw);
    y = clamp(y, 0, 1 - bh);
    this.m.zoom = Math.round(z * 100) / 100;
    this.m.focusX = bw < 0.999 ? r1((x / (1 - bw)) * 100) : 50;
    this.m.focusY = bh < 0.999 ? r1((y / (1 - bh)) * 100) : 50;
  }
  toggleCrop = () => {
    this.cropping = !this.cropping;
  };
  onCropLoad = (e: Event) => {
    let img = e.target as HTMLImageElement;
    this.cropNat = { w: img.naturalWidth, h: img.naturalHeight };
  };
  @action cropDown(ev: Event) {
    let e = ev as PointerEvent;
    let b = this.cropBox;
    if (!this.canEdit || !b || (e.pointerType === 'mouse' && e.button !== 0))
      return;
    let t = e.target as HTMLElement;
    let handle = (t.closest('[data-crop-handle]') as HTMLElement | null)
      ?.dataset.cropHandle;
    if (!handle && !t.closest('[data-crop-box]')) return;
    let r = (e.currentTarget as HTMLElement).getBoundingClientRect();
    this.cropDrag = {
      handle: handle ?? 'move',
      x: e.clientX,
      y: e.clientY,
      box: { ...b },
      BW: r.width,
      BH: r.height,
    };
    (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId);
    e.preventDefault();
    e.stopPropagation();
  }
  @action cropMove(ev: Event) {
    let e = ev as PointerEvent;
    let d = this.cropDrag;
    if (!d) return;
    let dx = (e.clientX - d.x) / d.BW;
    let dy = (e.clientY - d.y) / d.BH;
    let b = d.box;
    if (d.handle === 'move') {
      this.applyCrop(b.x + dx, b.y + dy, b.w);
      return;
    }
    // A corner resizes about the opposite corner, keeping the frame's shape;
    // whichever axis moved further decides the new width
    let east = d.handle.includes('e');
    let south = d.handle.includes('s');
    let ax = east ? b.x : b.x + b.w;
    let ay = south ? b.y : b.y + b.h;
    let r = b.h / b.w;
    let wx = b.w + (east ? dx : -dx);
    let wy = (b.h + (south ? dy : -dy)) / r;
    let w = Math.abs(wx - b.w) > Math.abs(wy - b.w) ? wx : wy;
    let room = Math.min(east ? 1 - ax : ax, (south ? 1 - ay : ay) / r);
    let { cw } = this.cropBase();
    w = clamp(w, cw / 3, Math.min(cw, room));
    this.applyCrop(east ? ax : ax - w, south ? ay : ay - w * r, w);
  }
  @action cropUp() {
    if (!this.cropDrag) return;
    this.cropDrag = undefined;
    this.save();
  }

  // — drag: pan the media, or move a layer (mouse, pen and touch alike) ——

  @action down(ev: Event) {
    let e = ev as PointerEvent;
    if (this.cropping) return;
    if (!this.canEdit || (e.pointerType === 'mouse' && e.button !== 0)) return;
    let frame = (e.currentTarget as HTMLElement).querySelector(
      '[data-ta-frame]',
    ) as HTMLElement | null;
    if (!frame) return;
    let r = frame.getBoundingClientRect();
    let hit = (e.target as HTMLElement).closest(
      '[data-ta-layer]',
    ) as HTMLElement | null;
    let i = hit ? Number(hit.dataset.taLayer) : -1;
    this.selected = i;
    let s = this.s;
    let g = layerGeom(this.layers[i]);
    if (hit && (e.target as HTMLElement).closest('[data-ta-resize]')) {
      // size follows the pointer's distance from the layer's centre
      let c = hit.getBoundingClientRect();
      let cx = c.left + c.width / 2;
      let cy = c.top + c.height / 2;
      this.drag = {
        kind: 'resize',
        i,
        x: cx,
        y: cy,
        ox: g.s,
        oy: Math.max(4, Math.hypot(e.clientX - cx, e.clientY - cy)),
        W: r.width,
        H: r.height,
      };
      (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId);
      e.preventDefault();
      return;
    }
    this.drag = {
      kind: i >= 0 ? 'layer' : 'media',
      i,
      x: e.clientX,
      y: e.clientY,
      ox: i >= 0 ? g.x : s.fx,
      oy: i >= 0 ? g.y : s.fy,
      W: r.width,
      H: r.height,
    };
    (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId);
    e.preventDefault();
  }
  @action move(ev: Event) {
    let e = ev as PointerEvent;
    let d = this.drag;
    if (d?.kind === 'resize') {
      let l = this.layers[d.i];
      if (l)
        l.scale =
          Math.round(
            clamp(
              (d.ox * Math.hypot(e.clientX - d.x, e.clientY - d.y)) / d.oy,
              0.03,
              3,
            ) * 1000,
          ) / 1000;
    } else if (d) this.nudge(d, e.clientX - d.x, e.clientY - d.y);
  }
  @action up() {
    if (!this.drag) return;
    this.drag = undefined;
    this.touchLayers();
  }
  nudge(d: NonNullable<Studio['drag']>, dx: number, dy: number) {
    if (d.kind === 'layer') {
      let l = this.layers[d.i];
      if (!l) return;
      l.x = r1(clamp(d.ox + (dx / d.W) * 100, -25, 125));
      l.y = r1(clamp(d.oy + (dy / d.H) * 100, -25, 125));
      return;
    }
    let el = this.mediaEl;
    let iw = el?.naturalWidth;
    let ih = el?.naturalHeight;
    if (!iw || !ih) return;
    let rect = mediaRect(iw, ih, d.W, d.H, this.s);
    // left edge = p * (W - w): dragging right by dx moves p by -dx / (w - W)
    let rx = rect.w - d.W;
    let ry = rect.h - d.H;
    if (rx > 0.5) this.m.focusX = r1(clamp(d.ox - (dx / rx) * 100, 0, 100));
    if (ry > 0.5) this.m.focusY = r1(clamp(d.oy - (dy / ry) * 100, 0, 100));
  }
  @action key(ev: Event) {
    let e = ev as KeyboardEvent;
    if (this.sel?.fill) return;
    if (['+', '=', '-'].includes(e.key) && this.sel && this.canEdit) {
      e.preventDefault();
      this.sel.scale =
        Math.round(
          clamp(
            layerGeom(this.sel).s * (e.key === '-' ? 0.95 : 1.05),
            0.03,
            3,
          ) * 1000,
        ) / 1000;
      this.touchLayers();
      return;
    }
    let step = e.shiftKey ? 40 : 8;
    let v = (
      {
        ArrowLeft: [-step, 0],
        ArrowRight: [step, 0],
        ArrowUp: [0, -step],
        ArrowDown: [0, step],
      } as Record<string, number[]>
    )[e.key];
    if (!v || !this.canEdit) return;
    e.preventDefault();
    let frame = (e.currentTarget as HTMLElement).querySelector(
      '[data-ta-frame]',
    );
    if (!frame) return;
    let r = frame.getBoundingClientRect();
    let i = this.sel ? this.selected : -1;
    let g = layerGeom(this.layers[i]);
    let s = this.s;
    this.nudge(
      {
        kind: i >= 0 ? 'layer' : 'media',
        i,
        x: 0,
        y: 0,
        ox: i >= 0 ? g.x : s.fx,
        oy: i >= 0 ? g.y : s.fy,
        W: r.width,
        H: r.height,
      },
      v[0],
      v[1],
    );
    this.touchLayers();
  }

  // — cut-outs: one per image URL, cached in memory and saved to the realm —

  get cutSignature() {
    // the base source is in it so a crop re-runs once its cut-out is ready
    return this.layers
      .map(
        (l) =>
          `${l?.image?.url ?? ''}|${l?.cutout ? 1 : 0}|${renderKey(l) ?? ''}|${layerSource(l, this.cut)?.src ?? ''}`,
      )
      .join(',');
  }
  watchLayers = modifier((_el: HTMLElement, [_sig]: [string]) => {
    this.syncCutouts();
    this.syncRenders();
  });
  setCut(url: string, c: CutState) {
    this.cut = { ...this.cut, [url]: c };
  }
  async syncCutouts() {
    await Promise.resolve(); // never write tracked state inside the render
    for (let l of this.layers) {
      let url: string | undefined = l?.image?.url;
      if (!url || !l.cutout || this.cut[url]) continue;
      this.ensureCutout(url);
    }
  }
  async ensureCutout(url: string) {
    let saved = this.layers.find((l) => l?.cutoutOf === url && l?.cutoutUrl);
    let cached = CUTOUTS.get(url);
    if (!cached && saved) {
      // already cut and saved for this image: no need to segment again
      cached = Promise.resolve(saved.cutoutUrl as string);
      CUTOUTS.set(url, cached);
    }
    let fresh = !cached;
    if (!cached) {
      cached = (async () =>
        URL.createObjectURL(await cutOut(await readBlob(url, this.toolCtx))))();
      cached.catch(() => CUTOUTS.delete(url));
      CUTOUTS.set(url, cached);
    }
    this.setCut(url, { state: 'working', note: 'Removing background…' });
    try {
      let src = await cached;
      this.setCut(url, {
        state: 'ready',
        src,
        note: fresh ? 'Background removed in your browser' : 'Cut-out ready',
      });
      if (fresh || !saved) await this.persistCutout(url, src);
    } catch (e: any) {
      this.setCut(url, {
        state: 'error',
        note: `Couldn't remove the background: ${e?.message ?? e}`,
      });
    }
  }
  async persistCutout(url: string, src: string) {
    let stamp = (path?: string) => {
      for (let l of this.layers) {
        if (l?.image?.url === url) {
          l.cutoutUrl = path;
          l.cutoutOf = url;
        }
      }
      this.touchLayers();
    };
    if (!this.canEdit || !this.toolCtx) return;
    if (!src.startsWith('blob:')) return stamp(src); // already a realm file
    try {
      let blob = await (await fetch(src)).blob();
      let base = slug(lastSegment(url).replace(/\.[^.]+$/, ''));
      let saved = await this.writeFile(
        `cutouts/${base}-${hash(url)}.png`,
        blob,
        'image/png',
        this.ownRealm,
      );
      stamp(saved);
      this.setCut(url, {
        state: 'ready',
        src,
        note: 'Background removed in your browser and saved',
      });
    } catch (e: any) {
      this.setCut(url, {
        state: 'ready',
        src,
        note: `Cut out, but saving the PNG failed: ${e?.message ?? e}`,
      });
    }
  }

  // — layer renders: a text or a cropped image becomes a PNG in this realm —

  get isEditFormat() {
    return (this.args as { format?: string }).format === 'edit';
  }
  // This editor's own previews, by render key; each holds a blob URL until dropped.
  renders = new Map<string, Promise<string>>();
  // The delay lets a save or compose that already holds the URL finish reading it.
  dropRender(key: string) {
    this.renders.get(key)?.then(
      (url) => setTimeout(() => URL.revokeObjectURL(url), 60_000),
      () => undefined,
    );
    this.renders.delete(key);
  }
  // Previews of looks no layer has any more
  pruneRenders() {
    let live = new Set(this.layers.map((l) => renderKey(l)));
    let gone = [...this.renders.keys()].filter((key) => !live.has(key));
    if (!gone.length) return;
    gone.forEach((key) => this.dropRender(key));
    this.ren = Object.fromEntries(
      Object.entries(this.ren).filter(([key]) => live.has(key)),
    );
  }
  willDestroy() {
    super.willDestroy();
    [...this.renders.keys()].forEach((key) => this.dropRender(key));
  }
  setRen(key: string, c: CutState) {
    this.ren = { ...this.ren, [key]: c };
  }
  async syncRenders() {
    await Promise.resolve(); // never write tracked state inside the render
    if (this.isDestroying) return;
    this.pruneRenders();
    for (let l of this.layers) {
      let key = renderKey(l);
      if (!key || this.ren[key] || l.fileOf === key) continue;
      if (!isDrawn(l) && layerSource(l, this.cut)?.pending) continue; // crop the cut-out, not the photo
      this.ensureRender(l, key);
    }
  }
  async ensureRender(l: any, key: string) {
    let cached = this.renders.get(key);
    if (!cached) {
      cached = (async () => URL.createObjectURL(await this.renderLayer(l)))();
      this.renders.set(key, cached);
    }
    this.setRen(key, { state: 'working', note: 'Drawing…' });
    try {
      let src = await cached;
      if (this.renders.get(key) !== cached) return; // dropped while drawing
      this.setRen(key, { state: 'ready', src });
      this.schedulePersist();
    } catch (e: any) {
      if (this.renders.get(key) !== cached) return; // a newer draw took over
      this.renders.delete(key);
      this.setRen(key, {
        state: 'error',
        note: `Couldn't draw this layer: ${e?.message ?? e}`,
      });
    }
  }
  renderLayer(l: any): Promise<Blob> {
    return drawLayer(l, this.toolCtx, this.cut);
  }
  // ponytail: one page-wide debounce; a per-layer timer only if two people type at once
  persistTimer?: ReturnType<typeof setTimeout>;
  schedulePersist() {
    clearTimeout(this.persistTimer);
    this.persistTimer = setTimeout(() => this.persistRenders(), 900);
  }
  async persistRenders() {
    if (!this.canEdit || !this.toolCtx) return;
    let wrote = false;
    for (let l of this.layers) {
      let key = renderKey(l);
      let r = key ? this.ren[key] : undefined;
      if (!key || r?.state !== 'ready' || !r.src || l.fileOf === key) continue;
      try {
        let blob = await (await fetch(r.src)).blob();
        let name = isShape(l)
          ? `shape-${shapeOf(l)}`
          : isText(l)
            ? `text-${slug(String(l.text)).slice(0, 32)}`
            : `${slug(lastSegment(l.image?.url).replace(/\.[^.]+$/, ''))}-crop`;
        let url = await this.writeFile(
          `layers/${name}-${hash(key)}.png`,
          blob,
          'image/png',
          this.ownRealm,
        );
        if (renderKey(l) !== key) continue; // edited again while saving
        l.fileUrl = url;
        l.fileOf = key;
        wrote = true;
        this.setRen(key, { ...r, note: `Saved as layers/${lastSegment(url)}` });
      } catch (e: any) {
        this.setRen(key, {
          ...r,
          note: `Drawn, but saving the PNG failed: ${e?.message ?? e}`,
        });
      }
    }
    if (wrote) this.touchLayers();
  }

  // — compose, generate, download, set as thumbnail ——————————————————————

  async compose(): Promise<HTMLCanvasElement> {
    if (this.pendingCut)
      throw new Error(
        'A layer is still being prepared; try again in a moment.',
      );
    return composeStudio(this.m, this.toolCtx, this.cut, this.ren);
  }
  get fileSlug() {
    return studioSlug(this.m);
  }

  @action async download() {
    this.busy = 'export';
    try {
      let png = await toBlob(await this.compose(), 'image/png');
      let a = document.createElement('a');
      a.download = `${this.fileSlug}-${this.s.w}x${this.s.h}.png`;
      a.href = URL.createObjectURL(png);
      a.click();
      setTimeout(() => URL.revokeObjectURL(a.href), 10_000);
      this.outputNote = `Downloaded ${a.download} (${this.exportSize}).`;
    } catch (err: any) {
      this.outputNote = `Download failed: ${err?.message ?? err}`;
    } finally {
      this.busy = '';
    }
  }

  @action async generate() {
    if (!this.canEdit || !this.toolCtx) return;
    if (this.pendingCut) {
      this.outputNote =
        'A layer is still being prepared; try again in a moment.';
      return;
    }
    this.busy = 'generate';
    try {
      let out = await composeThumbnail(this.m, this.toolCtx, {
        cut: this.cut,
        ren: this.ren,
        link: true,
      });
      this.outputNote = `Saved ${out.path} (${this.exportSize}) at ${new Date().toLocaleTimeString()}.`;
    } catch (err: any) {
      this.outputNote = `Generate failed: ${err?.message ?? err}`;
    } finally {
      this.busy = '';
    }
  }

  <template>
    <article
      class='ta-root'
      data-ta-adjuster
      {{this.watchLayers this.cutSignature}}
    >
      <div class='adjuster'>
        <header class='head'>
          <h1>{{if @model.cardTitle @model.cardTitle 'Thumbnail Editor'}}</h1>
          <output class='state' aria-live='polite'>{{this.liveState}}</output>
        </header>
        {{#if this.readOnly}}
          <p class='banner'>View only: you can look and download, but you can't
            change or save this thumbnail.</p>
        {{/if}}

        <div class='canvas-col'>
          {{! template-lint-disable no-pointer-down-event-binding }}
          {{! a drag starts on pointerdown; there is no click to bind instead }}
          <div
            class='stage'
            data-ta-pasteboard
            role='application'
            tabindex='0'
            aria-label='Canvas. Drag a layer to move it, or the background to pan it. Drag any of the round corner handles of the selected layer to resize it. Arrow keys nudge the selected layer, or the background when none is selected; hold Shift for bigger steps. Plus and minus resize the selected layer.'
            {{on 'pointerdown' this.down}}
            {{on 'pointermove' this.move}}
            {{on 'pointerup' this.up}}
            {{on 'pointercancel' this.up}}
            {{on 'keydown' this.key}}
          >
            {{#if this.cropping}}
              <div
                class='crop'
                style={{this.cropStyle}}
                aria-label='Crop. Drag the box to move it, or a corner to resize it.'
                {{on 'pointerdown' this.cropDown}}
                {{on 'pointermove' this.cropMove}}
                {{on 'pointerup' this.cropUp}}
                {{on 'pointercancel' this.cropUp}}
              >
                <img
                  class='crop-img'
                  src={{this.cropSrc}}
                  alt=''
                  draggable='false'
                  {{on 'load' this.onCropLoad}}
                />
                <div class='crop-box' style={{this.cropBoxStyle}} data-crop-box>
                  <span class='crop-handle nw' data-crop-handle='nw'></span>
                  <span class='crop-handle ne' data-crop-handle='ne'></span>
                  <span class='crop-handle sw' data-crop-handle='sw'></span>
                  <span class='crop-handle se' data-crop-handle='se'></span>
                </div>
              </div>
            {{else}}
              <Frame
                @model={{@model}}
                @live={{true}}
                @cut={{this.cut}}
                @ren={{this.ren}}
                @selected={{this.selected}}
                @onMediaEl={{this.onMediaEl}}
              />
            {{/if}}
          </div>
        </div>

        <section class='controls' aria-label='Editor controls'>
          <section class='group' aria-labelledby='ta-h-canvas'>
            <h2 id='ta-h-canvas'>Canvas</h2>
            <div class='row'>
              <span class='label'>Format</span>
              <select
                class='format-select'
                aria-label='Format'
                disabled={{this.readOnly}}
                {{on 'change' this.pickFormat}}
              >
                {{#each FORMAT_OPTIONS as |o|}}
                  <option
                    value={{o.value}}
                    selected={{eq o.value this.s.format}}
                  >{{o.label}}</option>
                {{/each}}
              </select>
            </div>
            {{#if (eqCustom this.s.format)}}
              <div class='row' {{on 'change' this.commit}}>
                <span class='label'>Size in pixels
                  <output>{{this.exportSize}}</output></span>
                <div class='size'>
                  <label>
                    <span>Width</span>
                    <@fields.customWidth @format='edit' />
                  </label>
                  <label>
                    <span>Height</span>
                    <@fields.customHeight @format='edit' />
                  </label>
                </div>
              </div>
            {{/if}}
            {{! older cards have a photo behind the layers; new ones use a background layer }}
            {{#if @model.media}}
              <div class='row'>
                <span class='label'>Background photo</span>
                <div class='inline'>
                  <span class='file'>{{lastSegment @model.media.url}}</span>
                  <Button
                    @size='s'
                    @appearance='outlined'
                    @disabled={{this.readOnly}}
                    {{on 'click' this.chooseMedia}}
                  >Change…</Button>
                  <Button
                    @size='s'
                    @appearance='outlined'
                    @disabled={{this.readOnly}}
                    {{on 'click' this.clearMedia}}
                  >Remove</Button>
                </div>
              </div>
              {{#if this.showBackdrop}}
                <div class='row' {{on 'change' this.commit}}>
                  <span class='label'>Colour around the photo</span>
                  <@fields.backdrop @format='edit' />
                </div>
              {{/if}}
              <div class='row'>
                <span class='label'>Fit</span>
                <SegmentedControl
                  @label='Fill or fit'
                  @options={{FIT_OPTIONS}}
                  @value={{this.s.fit}}
                  @onValueChange={{this.setFit}}
                  @disabled={{this.readOnly}}
                />
              </div>
              <div class='row' {{on 'change' this.commit}}>
                <span class='label'>Crop</span>
                <div class='inline'>
                  <Button
                    @size='s'
                    @appearance={{if this.cropping 'accent' 'outlined'}}
                    @disabled={{this.cropDisabled}}
                    {{on 'click' this.toggleCrop}}
                  >{{if
                      this.cropping
                      'Done cropping'
                      'Crop with handles'
                    }}</Button>
                </div>
                {{#if this.cropHint}}
                  <p class='hint'>{{this.cropHint}}</p>
                {{/if}}
              </div>
              <div class='row' {{on 'change' this.commit}}>
                <span class='label'>Zoom
                  <output>{{this.zoomLabel}}</output></span>
                <Slider
                  @label='Zoom'
                  @min={{1}}
                  @max={{3}}
                  @step={{0.01}}
                  @value={{this.s.zoom}}
                  @onValueChange={{this.setZoom}}
                />
              </div>
            {{/if}}
          </section>

          <section class='group' aria-labelledby='ta-h-layers'>
            <h2 id='ta-h-layers'>Layers</h2>
            {{#if this.layerRows.length}}
              <ol class='layers' aria-label='Layers, bottom to top'>
                {{#each this.layerRows key='i' as |row|}}
                  <li
                    class='layer-row
                      {{if row.selected "is-selected"}}
                      {{if (eq row.i this.rowOver) "is-drop"}}
                      {{if (eq row.i this.rowDrag) "is-dragging"}}'
                    draggable={{if this.readOnly 'false' 'true'}}
                    {{on 'dragstart' (fn this.rowDragStart row.i)}}
                    {{on 'dragover' (fn this.rowDragOver row.i)}}
                    {{on 'drop' (fn this.rowDrop row.i)}}
                    {{on 'dragend' this.rowDragEnd}}
                  >
                    {{#if row.thumb}}
                      <img class='thumb' src={{row.thumb}} alt='' />
                    {{else}}
                      <span class='thumb'></span>
                    {{/if}}
                    <Button
                      class='pick'
                      @appearance={{if row.selected 'filled' 'plain'}}
                      @size='s'
                      aria-pressed={{if row.selected 'true' 'false'}}
                      {{on 'click' (fn this.select row.i)}}
                    >{{row.n}}. {{row.name}}</Button>
                    <IconButton
                      @label='Move layer {{row.n}} down'
                      @icon={{ArrowDownIcon}}
                      @size='s'
                      @appearance='plain'
                      @disabled={{if this.readOnly true row.first}}
                      {{on 'click' (fn this.moveLayer row.i -1)}}
                    />
                    <IconButton
                      @label='Move layer {{row.n}} up'
                      @icon={{ArrowUpIcon}}
                      @size='s'
                      @appearance='plain'
                      @disabled={{if this.readOnly true row.last}}
                      {{on 'click' (fn this.moveLayer row.i 1)}}
                    />
                    <IconButton
                      @label='Remove layer {{row.n}}'
                      @icon={{TrashIcon}}
                      @size='s'
                      @appearance='plain'
                      @tone='danger'
                      @disabled={{this.readOnly}}
                      {{on 'click' (fn this.removeLayer row.i)}}
                    />
                    <span class='pick-status'>{{row.status}}</span>
                  </li>
                {{/each}}
              </ol>
            {{else}}
              <p class='hint'>No layers yet. Tick Cut out person before adding a
                photo to keep just the person. Cut-outs, texts, shapes and
                cropped images are saved to this workspace.</p>
            {{/if}}
            <div class='inline wrap'>
              <span class='add-image'>
                <Button
                  @size='s'
                  @appearance='outlined'
                  @disabled={{this.readOnly}}
                  {{on 'click' this.addLayer}}
                >Add image…</Button>
                <label class='check'>
                  <input
                    type='checkbox'
                    checked={{this.addCutout}}
                    disabled={{this.readOnly}}
                    {{on 'change' this.toggleAddCutout}}
                  />
                  Cut out person
                </label>
              </span>
              <Button
                @size='s'
                @appearance='outlined'
                @disabled={{this.readOnly}}
                {{on 'click' this.addTextLayer}}
              >Add text</Button>
              <Button
                @size='s'
                @appearance={{if this.shapesOpen 'accent' 'outlined'}}
                @disabled={{this.readOnly}}
                aria-expanded={{if this.shapesOpen 'true' 'false'}}
                aria-controls='ta-shape-catalog'
                {{on 'click' this.toggleShapes}}
              >Add shape</Button>
              <Button
                @size='s'
                @appearance='outlined'
                @disabled={{this.readOnly}}
                {{on 'click' this.addBackground}}
              >Add background</Button>
            </div>
            {{#if this.shapesOpen}}
              <div id='ta-shape-catalog' class='shape-panel'>
                <ul class='shape-catalog' aria-label='Shapes'>
                  {{#each SHAPES as |sh|}}
                    <li>
                      <button
                        type='button'
                        class='shape-pick'
                        title={{sh.label}}
                        aria-pressed={{if
                          (same sh.value this.pendingShape)
                          'true'
                          'false'
                        }}
                        {{on 'click' (fn this.pickShape sh.value)}}
                        {{on 'dblclick' this.addShapeLayer}}
                      >
                        <svg viewBox='0 0 100 100' aria-hidden='true'><path
                            d={{sh.d}}
                          /></svg>
                        <span class='shape-name'>{{sh.label}}</span>
                      </button>
                    </li>
                  {{/each}}
                </ul>
                <div class='shape-actions'>
                  <Button
                    @size='s'
                    @appearance='outlined'
                    {{on 'click' this.closeShapes}}
                  >Cancel</Button>
                  <Button
                    @size='s'
                    @appearance='accent'
                    @disabled={{if this.pendingShape this.readOnly true}}
                    {{on 'click' this.addShapeLayer}}
                  >{{this.addShapeText}}</Button>
                </div>
              </div>
            {{/if}}

            {{#if this.sel}}
              <div class='selected' aria-label='Selected layer'>
                {{#if this.selIsText}}
                  <label class='row'>
                    <span class='label'>Text</span>
                    <textarea
                      class='text-input'
                      rows='2'
                      value={{this.sel.text}}
                      disabled={{this.readOnly}}
                      {{on 'input' this.setText}}
                      {{on 'change' this.commit}}
                    ></textarea>
                  </label>
                  <div class='row' {{this.loadFonts}}>
                    <span class='label'>Font</span>
                    <ul class='font-grid' aria-label='Fonts'>
                      {{#each FONTS as |f|}}
                        <li>
                          <button
                            type='button'
                            class='font-pick'
                            aria-pressed={{if
                              (eq this.selFont f.value)
                              'true'
                              'false'
                            }}
                            title={{f.use}}
                            disabled={{this.readOnly}}
                            {{on 'click' (fn this.setFont f.value)}}
                          >
                            <span
                              class='font-sample'
                              style={{fontSample f}}
                            >Aa</span>
                            <span class='shape-name'>{{f.label}}</span>
                          </button>
                        </li>
                      {{/each}}
                    </ul>
                  </div>
                  <div class='row'>
                    <span class='label'>Colour</span>
                    <ColorEdit
                      @model={{this.selColor}}
                      @set={{this.setLayerColor}}
                      @canEdit={{this.canEdit}}
                    />
                  </div>
                  <div class='row' {{on 'change' this.commit}}>
                    <div class='crop-grid'>
                      <span class='crop-side'>Spacing
                        <output>{{this.selSpacing}}em</output></span>
                      <Slider
                        @label='Letter spacing'
                        @min={{-0.1}}
                        @max={{0.6}}
                        @step={{0.01}}
                        @value={{this.selLook.spacing}}
                        @onValueChange={{fn this.setSel 'letterSpacing'}}
                      />
                      <span class='crop-side'>Line height
                        <output>{{this.selLineHeight}}</output></span>
                      <Slider
                        @label='Line height'
                        @min={{0.7}}
                        @max={{1.6}}
                        @step={{0.01}}
                        @value={{this.selLook.lineHeight}}
                        @onValueChange={{fn this.setSel 'lineHeight'}}
                      />
                    </div>
                  </div>
                  <div class='row'>
                    <span class='label'>Effect</span>
                    <SegmentedControl
                      @label='Text effect'
                      @options={{TEXT_EFFECTS}}
                      @value={{this.selLook.effect}}
                      @onValueChange={{fn this.setSelSave 'textEffect'}}
                      @disabled={{this.readOnly}}
                    />
                  </div>
                  <div class='row'>
                    <span class='label'>Align</span>
                    <SegmentedControl
                      @label='Text align'
                      @options={{TEXT_ALIGNS}}
                      @value={{this.selLook.align}}
                      @onValueChange={{fn this.setSelSave 'align'}}
                      @disabled={{this.readOnly}}
                    />
                  </div>
                  <div class='row'>
                    <span class='label'>Accent</span>
                    <SegmentedControl
                      @label='Accent words'
                      @options={{ACCENT_ON}}
                      @value={{this.selLook.accentOn}}
                      @onValueChange={{fn this.setSelSave 'accentOn'}}
                      @disabled={{this.readOnly}}
                    />
                  </div>
                  {{#unless (eq this.selLook.accentOn 'none')}}
                    <div class='row'>
                      <span class='label'>Accent colour</span>
                      <ColorEdit
                        @model={{this.selLook.accentColor}}
                        @set={{fn this.setSelSave 'accentColor'}}
                        @canEdit={{this.canEdit}}
                      />
                    </div>
                  {{/unless}}
                  {{#unless (eq this.selLook.effect 'none')}}
                    <div class='row'>
                      <span class='label'>Effect colour</span>
                      <ColorEdit
                        @model={{this.selLook.effectColor}}
                        @set={{fn this.setSelSave 'effectColor'}}
                        @canEdit={{this.canEdit}}
                      />
                    </div>
                  {{/unless}}
                {{else if this.selIsShape}}
                  <div class='row'>
                    <span class='label'>Fill</span>
                    <SegmentedControl
                      @label='Fill type'
                      @options={{FILL_TYPES}}
                      @value={{this.selShape.fillType}}
                      @onValueChange={{fn this.setSelSave 'fillType'}}
                      @disabled={{this.readOnly}}
                    />
                  </div>
                  <div class='row'>
                    <span class='label'>Colour</span>
                    <ColorEdit
                      @model={{this.selColor}}
                      @set={{this.setLayerColor}}
                      @canEdit={{this.canEdit}}
                    />
                  </div>
                  {{#unless (eq this.selShape.fillType 'solid')}}
                    <div class='row'>
                      <span class='label'>Colour 2</span>
                      <ColorEdit
                        @model={{this.selShape.color2}}
                        @set={{fn this.setSelSave 'color2'}}
                        @canEdit={{this.canEdit}}
                      />
                    </div>
                  {{/unless}}
                  {{#if (eq this.selShape.fillType 'linear')}}
                    <div class='row' {{on 'change' this.commit}}>
                      <div class='crop-grid'>
                        <span class='crop-side'>Angle
                          <output>{{this.selAngleLabel}}</output></span>
                        <Slider
                          @label='Gradient angle'
                          @min={{0}}
                          @max={{360}}
                          @step={{1}}
                          @value={{this.selShape.angle}}
                          @onValueChange={{fn this.setSel 'angle'}}
                        />
                      </div>
                    </div>
                  {{/if}}
                  {{#unless this.sel.fill}}
                    <div class='row' {{on 'change' this.commit}}>
                      <div class='crop-grid'>
                        <span class='crop-side'>Glow
                          <output>{{this.selGlowLabel}}</output></span>
                        <Slider
                          @label='Glow size'
                          @min={{0}}
                          @max={{50}}
                          @step={{1}}
                          @value={{this.selShape.glowSize}}
                          @onValueChange={{fn this.setSel 'glowSize'}}
                        />
                      </div>
                    </div>
                    {{#if this.selShape.glowSize}}
                      <div class='row'>
                        <span class='label'>Glow colour</span>
                        <ColorEdit
                          @model={{this.selShape.glowColor}}
                          @set={{fn this.setSelSave 'glowColor'}}
                          @canEdit={{this.canEdit}}
                        />
                      </div>
                    {{/if}}
                  {{/unless}}
                  <div class='inline'>
                    <span class='label'>Fill the canvas</span>
                    <Switch
                      aria-label='Fill the canvas'
                      @checked={{this.sel.fill}}
                      @onCheckedChange={{this.setFill}}
                      @disabled={{this.readOnly}}
                    />
                  </div>
                {{else}}
                  <div class='row' {{on 'change' this.commit}}>
                    <span class='label'>Crop, % off each edge</span>
                    <div class='crop-grid'>
                      <span class='crop-side'>Left
                        <output>{{this.selCrop.l}}</output></span>
                      <Slider
                        @label='Crop left'
                        @min={{0}}
                        @max={{45}}
                        @step={{1}}
                        @value={{this.selCrop.l}}
                        @onValueChange={{fn this.setCrop 'cropL'}}
                      />
                      <span class='crop-side'>Top
                        <output>{{this.selCrop.t}}</output></span>
                      <Slider
                        @label='Crop top'
                        @min={{0}}
                        @max={{45}}
                        @step={{1}}
                        @value={{this.selCrop.t}}
                        @onValueChange={{fn this.setCrop 'cropT'}}
                      />
                      <span class='crop-side'>Right
                        <output>{{this.selCrop.r}}</output></span>
                      <Slider
                        @label='Crop right'
                        @min={{0}}
                        @max={{45}}
                        @step={{1}}
                        @value={{this.selCrop.r}}
                        @onValueChange={{fn this.setCrop 'cropR'}}
                      />
                      <span class='crop-side'>Bottom
                        <output>{{this.selCrop.b}}</output></span>
                      <Slider
                        @label='Crop bottom'
                        @min={{0}}
                        @max={{45}}
                        @step={{1}}
                        @value={{this.selCrop.b}}
                        @onValueChange={{fn this.setCrop 'cropB'}}
                      />
                    </div>
                  </div>
                  <div class='row'>
                    <span class='label'>Tone</span>
                    <SegmentedControl
                      @label='Tone'
                      @options={{TONES}}
                      @value={{this.selImage.tone}}
                      @onValueChange={{fn this.setSelSave 'tone'}}
                      @disabled={{this.readOnly}}
                    />
                  </div>
                  <div class='row'>
                    <span class='label'>Rim light</span>
                    <ColorEdit
                      @model={{this.selImage.rimColor}}
                      @set={{fn this.setSelSave 'rimColor'}}
                      @canEdit={{this.canEdit}}
                    />
                  </div>
                  <div class='row' {{on 'change' this.commit}}>
                    <div class='crop-grid'>
                      {{#if this.selImage.rimColor}}
                        <span class='crop-side'>Rim glow
                          <output>{{this.selImage.glowLabel}}</output></span>
                        <Slider
                          @label='Rim glow'
                          @min={{0}}
                          @max={{20}}
                          @step={{1}}
                          @value={{this.selImage.rimGlow}}
                          @onValueChange={{fn this.setSel 'rimGlow'}}
                        />
                      {{/if}}
                      <span class='crop-side'>Soft edge
                        <output>{{this.selImage.edgeLabel}}</output></span>
                      <Slider
                        @label='Soft edge'
                        @min={{0}}
                        @max={{100}}
                        @step={{1}}
                        @value={{this.selImage.softEdge}}
                        @onValueChange={{fn this.setSel 'softEdge'}}
                      />
                    </div>
                  </div>
                {{/if}}
                <div class='row' {{on 'change' this.commit}}>
                  <div class='crop-grid'>
                    {{#unless this.sel.fill}}
                      <span class='crop-side'>Rotate
                        <output>{{this.selPlace.rotLabel}}</output></span>
                      <Slider
                        @label='Rotate'
                        @min={{-180}}
                        @max={{180}}
                        @step={{1}}
                        @value={{this.selPlace.rot}}
                        @onValueChange={{fn this.setSel 'rotation'}}
                      />
                    {{/unless}}
                    <span class='crop-side'>Opacity
                      <output>{{this.selPlace.alphaLabel}}</output></span>
                    <Slider
                      @label='Opacity'
                      @min={{0}}
                      @max={{1}}
                      @step={{0.01}}
                      @value={{this.selPlace.alpha}}
                      @onValueChange={{fn this.setSel 'opacity'}}
                    />
                  </div>
                </div>
                <div class='row'>
                  <span class='label'>Blend</span>
                  <SegmentedControl
                    @label='Blend mode'
                    @options={{BLENDS}}
                    @value={{this.selPlace.blend}}
                    @onValueChange={{fn this.setSelSave 'blend'}}
                    @disabled={{this.readOnly}}
                  />
                </div>
                {{#if this.selNote}}
                  <p class='hint'>{{this.selNote}}</p>
                {{/if}}
                {{#if this.sel.fill}}
                  <p class='hint'>Covers the whole canvas behind everything
                    above it. Turn off Fill the canvas to move and resize it.</p>
                {{else}}
                  <p class='hint'>Drag any corner handle to resize, or press +
                    or −.</p>
                {{/if}}
                {{#if this.selIsImage}}
                  <Button
                    @size='s'
                    @appearance='outlined'
                    @disabled={{this.readOnly}}
                    {{on 'click' this.replaceImage}}
                  >Replace image…</Button>
                {{/if}}
              </div>
            {{/if}}
          </section>

          <section class='group' aria-labelledby='ta-h-out'>
            <h2 id='ta-h-out'>Thumbnail</h2>
            {{#if @model.output}}
              <p class='hint'>Saved as
                <span class='file'>{{this.outputPath}}</span>. Compose again to
                overwrite it.</p>
            {{/if}}
            <div class='inline wrap'>
              <Button
                @tone='primary'
                @appearance='accent'
                @busy={{eq this.busy 'generate'}}
                @busyLabel='Composing…'
                @disabled={{if
                  this.readOnly
                  true
                  (if this.hasContent false true)
                }}
                {{on 'click' this.generate}}
              >Compose thumbnail</Button>
              <Button
                @appearance='outlined'
                @busy={{eq this.busy 'export'}}
                @busyLabel='Preparing…'
                @disabled={{if this.hasContent false true}}
                {{on 'click' this.download}}
              >Download PNG · {{this.exportSize}}</Button>
            </div>
            {{#if this.outputNote}}
              <output class='hint'>{{this.outputNote}}</output>
            {{/if}}
          </section>

          <section class='group' aria-labelledby='ta-h-tile'>
            <h2 id='ta-h-tile'>As a card tile</h2>
            <figure class='tile-fig'>
              <div class='tile-mock' aria-hidden='true'>
                <div class='tm-thumb'>
                  <Frame
                    @model={{@model}}
                    @live={{true}}
                    @cut={{this.cut}}
                    @ren={{this.ren}}
                  />
                </div>
                <span class='tm-title'>{{@model.cardTitle}}</span>
              </div>
              <figcaption>How it crops in a 170×250 card tile</figcaption>
            </figure>
          </section>

          {{#if this.isEditFormat}}
            <section class='group'>
              <h2>Links</h2>
              <@fields.media @format='edit' />
            </section>
          {{/if}}
        </section>
      </div>
    </article>
    <style scoped>
      .ta-root {
        --ta-stage-h: min(40rem, 110cqw);
        --ta-panel-w: 23rem;
        --ta-tile-w: 10.625rem; /* the 170px CardsGrid tile */
        --ta-tile-h: 15.625rem; /* 250px */
        --ta-thumb: 2.25rem;
        container-type: inline-size;
        height: 100%;
        overflow-y: auto;
        background-color: var(--background);
        color: var(--foreground);
      }
      .adjuster {
        display: grid;
        grid-template-columns: minmax(0, 1fr);
        align-content: start;
        gap: var(--boxel-sp);
        padding: var(--boxel-sp-lg);
      }
      .head {
        display: flex;
        flex-wrap: wrap;
        align-items: baseline;
        justify-content: space-between;
        gap: var(--boxel-sp-xs);
        min-width: 0;
      }
      .state,
      .file {
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
        overflow-wrap: break-word;
        min-width: 0;
      }
      .banner {
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
        border-radius: var(--boxel-border-radius);
        background-color: var(--muted);
        color: var(--foreground);
        font-size: var(--boxel-font-size-sm);
      }
      .canvas-col {
        display: grid;
        gap: var(--boxel-sp-xs);
        justify-items: center;
        align-content: start;
        min-width: 0;
      }
      .stage {
        container-type: size;
        display: grid;
        place-items: center;
        width: 100%;
        height: var(--ta-stage-h);
        border-radius: var(--boxel-border-radius-lg);
        background-color: var(--muted);
        cursor: grab;
        touch-action: none;
      }
      .stage:active {
        cursor: grabbing;
      }
      .stage:focus-visible {
        outline: 2px solid var(--ring);
        outline-offset: 2px;
      }
      /* the canvas sits inside a margin, so handles past its edge stay in view */
      .stage > :deep(.frame) {
        --ta-pad: 4rem;
        --ta-frame-w: min(
          calc(100cqw - 2 * var(--ta-pad)),
          calc((100cqh - 2 * var(--ta-pad)) * var(--ta-arw) / var(--ta-arh))
        );
      }
      /* the whole photo, as large as the stage allows */
      .crop {
        position: relative;
        width: min(100cqw, calc(100cqh * var(--ta-crop-ar, 1)));
        aspect-ratio: var(--ta-crop-ar, auto);
        overflow: hidden;
        touch-action: none;
        user-select: none;
      }
      .crop-img {
        display: block;
        width: 100%;
        height: 100%;
        pointer-events: none;
      }
      /* everything outside the box is dimmed by the box's own shadow */
      .crop-box {
        position: absolute;
        box-shadow: 0 0 0 100vmax color-mix(in srgb, black 55%, transparent);
        outline: 1px solid var(--card);
        cursor: move;
      }
      .crop-handle {
        --ta-handle: 0.875rem;
        position: absolute;
        width: var(--ta-handle);
        height: var(--ta-handle);
        background: var(--card);
        border: 1px solid var(--foreground);
        border-radius: var(--boxel-border-radius-xs);
      }
      .crop-handle.nw,
      .crop-handle.ne {
        top: calc(var(--ta-handle) / -2);
      }
      .crop-handle.sw,
      .crop-handle.se {
        bottom: calc(var(--ta-handle) / -2);
      }
      .crop-handle.nw,
      .crop-handle.sw {
        left: calc(var(--ta-handle) / -2);
      }
      .crop-handle.ne,
      .crop-handle.se {
        right: calc(var(--ta-handle) / -2);
      }
      .crop-handle.nw,
      .crop-handle.se {
        cursor: nwse-resize;
      }
      .crop-handle.ne,
      .crop-handle.sw {
        cursor: nesw-resize;
      }
      .controls {
        display: grid;
        align-content: start;
        gap: var(--boxel-sp-lg);
        min-width: 0;
      }
      .group {
        display: grid;
        gap: var(--boxel-sp-sm);
        min-width: 0;
      }
      h2 {
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
      }
      .row {
        display: grid;
        gap: var(--boxel-sp-4xs);
        min-width: 0;
      }
      .inline {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: var(--boxel-sp-xs);
        min-width: 0;
      }
      .inline.wrap {
        flex-wrap: wrap;
        justify-content: flex-start;
      }
      .size {
        display: grid;
        grid-template-columns: 1fr 1fr;
        gap: var(--boxel-sp-xs);
        min-width: 0;
      }
      .size label {
        display: grid;
        gap: var(--boxel-sp-5xs);
        min-width: 0;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .label {
        display: flex;
        justify-content: space-between;
        gap: var(--boxel-sp-xs);
        font-size: var(--boxel-font-size-xs);
        font-weight: 600;
        color: var(--muted-foreground);
      }
      .label output {
        font-family: var(--font-mono);
        font-weight: 400;
      }
      .hint {
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .layers {
        display: grid;
        gap: var(--boxel-sp-5xs);
        padding: 0;
        list-style: none;
      }
      .layer-row[draggable='true'] {
        cursor: grab;
      }
      .layer-row.is-dragging {
        opacity: 0.4;
      }
      .layer-row.is-drop {
        box-shadow: 0 -2px 0 var(--ring);
      }
      .layer-row {
        display: grid;
        grid-template-columns: var(--ta-thumb) minmax(0, 1fr) auto auto auto;
        align-items: center;
        column-gap: var(--boxel-sp-5xs);
        min-width: 0;
      }
      .pick {
        justify-content: flex-start;
        min-width: 0;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .thumb {
        grid-row: span 2;
        width: var(--ta-thumb);
        height: var(--ta-thumb);
        object-fit: contain;
        border-radius: var(--boxel-border-radius-xs);
        background-color: var(--muted);
      }
      .pick-status {
        grid-column: 2 / -1;
        padding-inline: var(--boxel-sp-xs);
        font-size: var(--boxel-font-size-2xs);
        color: var(--muted-foreground);
      }
      .selected {
        display: grid;
        gap: var(--boxel-sp-xs);
        padding: var(--boxel-sp-sm);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius);
        justify-items: start;
      }
      .selected > .row,
      .selected > .inline {
        width: 100%;
      }
      .crop-grid {
        display: grid;
        grid-template-columns: auto minmax(0, 1fr);
        align-items: center;
        gap: var(--boxel-sp-xs) var(--boxel-sp-sm);
      }
      .crop-side {
        display: flex;
        justify-content: space-between;
        gap: var(--boxel-sp-4xs);
        min-width: 4.5rem;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .crop-side output {
        font-family: var(--font-mono);
      }
      .text-input,
      .format-select {
        width: 100%;
        padding: var(--boxel-sp-4xs) var(--boxel-sp-xs);
        border: 1px solid var(--input, var(--border));
        border-radius: var(--boxel-border-radius-sm);
        background-color: var(--background);
        color: var(--foreground);
        font: inherit;
        font-size: var(--boxel-font-size-sm);
        resize: vertical;
      }
      .text-input:focus-visible,
      .format-select:focus-visible,
      .shape-pick:focus-visible {
        outline: 2px solid var(--ring);
        outline-offset: 1px;
      }
      .add-image {
        display: inline-flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .check {
        display: inline-flex;
        align-items: center;
        gap: var(--boxel-sp-5xs);
        font-size: var(--boxel-font-size-xs);
        color: var(--foreground);
        cursor: pointer;
      }
      .check input {
        accent-color: var(--primary);
      }
      .check input:focus-visible {
        outline: 2px solid var(--ring);
        outline-offset: 1px;
      }
      .shape-panel {
        display: grid;
        gap: var(--boxel-sp-xs);
        padding: var(--boxel-sp-xs);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius);
      }
      .shape-catalog {
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(4.5rem, 1fr));
        gap: var(--boxel-sp-4xs);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .shape-actions {
        display: flex;
        justify-content: flex-end;
        gap: var(--boxel-sp-xs);
      }
      .shape-pick {
        display: grid;
        justify-items: center;
        gap: var(--boxel-sp-5xs);
        width: 100%;
        padding: var(--boxel-sp-xs) var(--boxel-sp-5xs);
        border: 0;
        border-radius: var(--boxel-border-radius-sm);
        background-color: transparent;
        color: var(--foreground);
        font: inherit;
        cursor: pointer;
      }
      .shape-pick:hover {
        background-color: var(--muted);
      }
      .shape-pick[aria-pressed='true'] {
        background-color: var(--accent);
        color: var(--accent-foreground);
        box-shadow: inset 0 0 0 2px var(--primary);
      }
      .shape-pick[aria-pressed='true'] .shape-name {
        color: inherit;
      }
      .shape-pick:focus-visible {
        outline: 2px solid var(--ring);
        outline-offset: 1px;
      }
      .shape-pick svg {
        width: 2rem;
        height: 2rem;
        fill: currentColor;
      }
      .shape-name {
        font-size: var(--boxel-font-size-2xs);
        color: var(--muted-foreground);
        text-align: center;
      }
      .font-grid {
        display: grid;
        grid-template-columns: repeat(4, minmax(0, 1fr));
        gap: var(--boxel-sp-4xs);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .font-pick {
        display: grid;
        justify-items: center;
        gap: var(--boxel-sp-5xs);
        width: 100%;
        padding: var(--boxel-sp-xs) var(--boxel-sp-5xs);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius-sm);
        background-color: transparent;
        color: var(--foreground);
        font: inherit;
        cursor: pointer;
      }
      .font-pick:hover {
        background-color: var(--muted);
      }
      .font-pick[aria-pressed='true'] {
        border-color: var(--primary);
        box-shadow: inset 0 0 0 1px var(--primary);
      }
      .font-pick:focus-visible {
        outline: 2px solid var(--ring);
        outline-offset: 2px;
      }
      .font-pick:disabled {
        cursor: default;
        opacity: 0.6;
      }
      .font-sample {
        font-size: var(--boxel-font-size-lg);
        line-height: 1;
      }
      .font-pick .shape-name {
        max-width: 100%;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .tile-fig {
        display: grid;
        gap: var(--boxel-sp-4xs);
        margin: 0;
        justify-items: start;
      }
      figcaption {
        font-size: var(--boxel-font-size-2xs);
        color: var(--muted-foreground);
      }
      /* exactly 170×250, the size BasicFitted keys its tile layout on */
      .tile-mock {
        width: var(--ta-tile-w);
        height: var(--ta-tile-h);
      }
      .tile-mock {
        overflow: hidden;
        box-shadow: 0 0 0 1px var(--border);
        border-radius: var(--boxel-border-radius);
        background-color: var(--card);
        color: var(--card-foreground);
        display: grid;
        align-content: start;
        gap: var(--boxel-sp-xs);
        padding: var(--boxel-sp-xs);
      }
      /* BasicFitted at 170×250 shows the thumbnail as a centred 1:1 cover */
      .tm-thumb {
        container-type: size;
        display: grid;
        place-items: center;
        aspect-ratio: 1;
        overflow: hidden;
        border-radius: var(--boxel-border-radius-sm);
      }
      .tm-thumb > :deep(.frame) {
        --ta-frame-w: max(100cqw, calc(100cqh * var(--ta-arw) / var(--ta-arh)));
      }
      .tm-title {
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
        line-height: 1.25;
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      @container (min-width: 50rem) {
        .adjuster {
          grid-template-columns: minmax(0, 1fr) var(--ta-panel-w);
        }
        .head,
        .banner {
          grid-column: 1 / -1;
        }
        .canvas-col {
          position: sticky;
          top: 0;
          align-self: start;
        }
        .stage {
          height: min(48rem, 80cqw);
        }
      }
    </style>
  </template>
}

const toBlob = (
  c: HTMLCanvasElement,
  type: string,
  q?: number,
): Promise<Blob> =>
  new Promise((res, rej) =>
    c.toBlob(
      (b) => (b ? res(b) : rej(new Error(`${type} encode failed`))),
      type,
      q,
    ),
  );

// — tiles ————————————————————————————————————————————————————————————————

class Fitted extends Component<typeof ThumbnailEditor> {
  <template>
    <div class='tile'>
      <Frame @model={{@model}} />
      <div class='meta'>
        <span class='name'>{{@model.cardTitle}}</span>
        <span class='fmt'>{{formatName @model.format}}
          ·
          {{@model.layers.length}}
          layers</span>
      </div>
    </div>
    <style scoped>
      .tile {
        display: flex;
        align-items: center;
        justify-content: center;
        gap: var(--boxel-sp-xs);
        width: 100%;
        height: 100%;
        overflow: hidden;
        background-color: var(--muted);
        color: var(--foreground);
      }
      .tile > :deep(.frame) {
        flex: none;
        --ta-frame-w: min(100cqw, calc(100cqh * var(--ta-arw) / var(--ta-arh)));
      }
      .meta {
        display: none;
        min-width: 0;
        padding-right: var(--boxel-sp-xs);
      }
      .name {
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
        overflow: hidden;
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
        line-height: 1.2;
        overflow-wrap: break-word;
      }
      .fmt {
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-2xs);
        color: var(--muted-foreground);
      }
      /* wide tiles: the thumbnail on the left, what it is on the right */
      @container fitted-card (min-aspect-ratio: 7 / 5) and (min-width: 180px) {
        .tile {
          justify-content: flex-start;
        }
        .tile > :deep(.frame) {
          --ta-frame-w: min(
            55cqw,
            calc(100cqh * var(--ta-arw) / var(--ta-arh))
          );
        }
        .meta {
          display: grid;
          gap: var(--boxel-sp-5xs);
        }
      }
      @container fitted-card (max-height: 50px) {
        .fmt {
          display: none;
        }
        .name {
          -webkit-line-clamp: 1;
        }
      }
    </style>
  </template>
}

class Embedded extends Component<typeof ThumbnailEditor> {
  <template>
    <figure class='embed'>
      <Frame @model={{@model}} />
      <figcaption>{{@model.cardTitle}}
        <span class='meta'>{{formatName @model.format}}
          ·
          {{@model.fit}}</span></figcaption>
    </figure>
    <style scoped>
      .embed {
        --ta-embed-h: 24rem;
        display: grid;
        justify-items: center;
        gap: var(--boxel-sp-xs);
        margin: 0;
        padding: var(--boxel-sp);
      }
      .embed > :deep(.frame) {
        --ta-frame-w: min(
          100%,
          calc(var(--ta-embed-h) * var(--ta-arw) / var(--ta-arh))
        );
      }
      figcaption {
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
        text-align: center;
      }
      .meta {
        display: block;
        font-size: var(--boxel-font-size-xs);
        font-weight: 400;
        color: var(--muted-foreground);
      }
    </style>
  </template>
}

// — schema ————————————————————————————————————————————————————————————————

// One thing on the canvas: an image or a text. Draw order is list order:
// later layers are on top.
export class LayerField extends FieldDef {
  static displayName = 'Layer';
  @field kind = contains(StringField); // image (default) | text | shape
  @field shape = contains(StringField); // square (default) | circle
  @field x = contains(NumberField); // centre, % of frame width
  @field y = contains(NumberField); // centre, % of frame height
  @field scale = contains(NumberField); // height as a share of the frame
  // image
  @field image = linksTo(ImageDef);
  @field cutout = contains(BooleanField); // remove the background in the browser
  // The saved cut-out PNG and the image URL it was cut from (stale = ignored).
  @field cutoutUrl = contains(StringField);
  @field cutoutOf = contains(StringField);
  @field cropL = contains(NumberField); // crop insets, % of the image, 0–45
  @field cropT = contains(NumberField);
  @field cropR = contains(NumberField);
  @field cropB = contains(NumberField);
  @field tone = contains(StringField); // none (default) | grey | contrast
  @field rimColor = contains(ColorField); // empty = no rim light
  @field rimGlow = contains(NumberField); // the rim's glow, % of the image height, 0–20
  @field softEdge = contains(NumberField); // % of the image that fades at its edge, 0–100
  // text
  @field text = contains(StringField);
  @field font = contains(StringField); // a FONTS key; empty = the app's font
  @field color = contains(ColorField); // hex, default white
  @field letterSpacing = contains(NumberField); // em, 0 default
  @field lineHeight = contains(NumberField); // × font size, 1.1 default
  @field textEffect = contains(StringField); // none | soft (default) | hard | neon | outline
  @field effectColor = contains(ColorField); // the effect's colour; empty = its default
  @field align = contains(StringField); // left | center (default) | right
  @field accentOn = contains(StringField); // none (default) | first-word | last-word | last-line
  @field accentColor = contains(ColorField); // the accent's colour; empty = yellow
  @field fill = contains(BooleanField); // pinned to cover the whole canvas (a background)
  // shape look
  @field fillType = contains(StringField); // solid (default) | linear | radial
  @field color2 = contains(ColorField); // a gradient's end colour
  @field angle = contains(NumberField); // a linear gradient's CSS angle, 180 default
  @field glowColor = contains(ColorField); // empty = the shape's colour
  @field glowSize = contains(NumberField); // % of the shape, 0 = no glow
  // placement, applied when composing (not part of the layer's PNG)
  @field rotation = contains(NumberField); // degrees, -180–180, 0 default
  @field opacity = contains(NumberField); // 0–1, 1 default
  @field blend = contains(StringField); // normal (default) | multiply | overlay | screen
  // A text or a cropped image, saved as a PNG in this realm, and the render
  // key it was drawn from (stale = ignored, drawn again).
  @field file = linksTo(ImageDef); // the render the layer was imported with; a link, so it installs with the card
  @field fileUrl = contains(StringField);
  @field fileOf = contains(StringField);
}

// Class and module keep their v1 names so existing instances keep adopting.
export class ThumbnailEditor extends CardDef {
  static displayName = 'Thumbnail Editor';
  static prefersWideFormat = true; // opens full width, for room around the canvas
  static icon = FrameIcon;

  // A background photo under the layers (older cards; new ones use a background layer)
  @field media = linksTo(FileDef);
  @field format = contains(StringField); // a FORMATS key or custom
  // Exact export size in pixels when format is custom (16–4096 each)
  @field customWidth = contains(NumberField);
  @field customHeight = contains(NumberField);
  @field fit = contains(StringField); // fill | fit
  @field backdrop = contains(ColorField); // behind the media when fit
  @field zoom = contains(NumberField); // 1–3
  @field focusX = contains(NumberField); // 0–100 %
  @field focusY = contains(NumberField); // 0–100 %
  @field layers = containsMany(LayerField);
  // The generated composite, overwritten in place on every Generate.
  @field output = linksTo(ImageDef);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: ThumbnailEditor) {
      return this.cardInfo?.name || 'Untitled thumbnail';
    },
  });

  static isolated = Studio;
  static edit = Studio;
  static fitted = Fitted;
  static embedded = Embedded;
}
