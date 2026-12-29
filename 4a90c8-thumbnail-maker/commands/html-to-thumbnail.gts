import { Command } from '@cardstack/runtime-common';
import { CardDef, contains, field } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import ReadBinaryFileCommand from '@cardstack/boxel-host/tools/read-binary-file';
import WriteBinaryFileCommand from '@cardstack/boxel-host/tools/write-binary-file';

/* @ts-expect-error import.meta is valid ESM */
const here: string = import.meta.url;

export class HtmlToThumbnailInput extends CardDef {
  // The thumbnail HTML: a realm file URL (or any URL), or the source itself.
  @field htmlUrl = contains(StringField);
  @field html = contains(StringField);
  // Canvas size in px; read from the page's <body> when empty.
  @field width = contains(NumberField);
  @field height = contains(NumberField);
  @field format = contains(StringField); // a Studio format key; custom W×H when empty
  @field name = contains(StringField); // slug: ThumbnailEditor/import-<name>.json
  @field folder = contains(StringField); // where the layer PNGs go; imports/<name>/
  @field realm = contains(StringField); // required: the workspace to write the card and its PNGs to
}

export class HtmlToThumbnailResult extends CardDef {
  @field cardId = contains(StringField);
  @field output = contains(StringField);
  @field layerCount = contains(NumberField);
  @field roles = contains(StringField); // the imported layers, bottom first
  @field width = contains(NumberField);
  @field height = contains(NumberField);
}

const TEXT_ROLES = ['headline', 'kicker', 'tagline'];
// The Editor's FONTS keys by family, so an imported text re-renders in its own face once edited.
const FONT_KEYS: Record<string, string> = {
  anton: 'anton',
  'bebas neue': 'bebas',
  montserrat: 'montserrat',
  'archivo black': 'archivo',
  'playfair display': 'playfair',
  'permanent marker': 'marker',
  fredoka: 'fredoka',
  'jetbrains mono': 'mono',
  'im fell english': 'imfell',
  limelight: 'limelight',
  'black han sans': 'blackhan',
};
const slug = (v: string) =>
  v
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '') || 'thumbnail';
const hex = (rgb: string) => {
  let m = rgb.match(/[\d.]+/g) ?? ['255', '255', '255'];
  return (
    '#' +
    m
      .slice(0, 3)
      .map((n) => Number(n).toString(16).padStart(2, '0'))
      .join('')
      .toUpperCase()
  );
};
const r3 = (v: number) => Math.round(v * 1000) / 1000;
// Studio formats by exact size; anything else imports as custom W×H
const FORMAT_BY_SIZE: Record<string, string> = {
  '1000x1500': 'poster',
  '1280x720': 'yt-thumb',
};
// the Editor's own blend modes; any other mix-blend-mode is baked into the layers beneath
const BLENDS = ['multiply', 'overlay', 'screen'];
const GRAIN = new URL('../textures/grain.png', here).href;
const COLOR = /rgba?\([^)]*\)/g;
const alphaOf = (c: string) => Number(c.match(/[\d.]+/g)?.[3] ?? 1);

// Copies of the Editor's textLook and text renderKey (thumbnail-editor.gts):
// importing them pins this command to whichever Studio module the prerender
// has cached. ponytail: keep in step if the Editor's text key changes.
const EFFECTS = ['none', 'soft', 'hard', 'neon', 'outline'];
const ALIGNS = ['left', 'center', 'right'];
const ACCENTS = ['first-word', 'last-word', 'last-line'];
const clamp = (v: number, lo: number, hi: number) =>
  Math.min(hi, Math.max(lo, v));
const numOr = (v: unknown, d: number) =>
  typeof v === 'number' && Number.isFinite(v) ? v : d;
function textLook(l: any) {
  let effect = EFFECTS.includes(l?.textEffect) ? l.textEffect : 'soft';
  let dflt: Record<string, string> = {
    soft: 'rgba(0,0,0,0.6)',
    hard: '#000000',
    neon: l?.color || '#ffffff',
    outline: '#000000',
    none: '',
  };
  let accentOn = ACCENTS.includes(l?.accentOn) ? l.accentOn : 'none';
  return {
    spacing: clamp(numOr(l?.letterSpacing, 0), -0.2, 1),
    lineHeight: clamp(numOr(l?.lineHeight, 1.1), 0.6, 2),
    effect,
    effectColor: l?.effectColor || dflt[effect],
    align: ALIGNS.includes(l?.align) ? l.align : 'center',
    accentOn,
    accentColor: accentOn === 'none' ? '' : l?.accentColor || '#facc15',
  };
}
// The Editor's text layer key (its renderKey for text): a saved PNG shows
// only while fileOf matches it.
function textKey(l: any) {
  let c = l.color || '#ffffff';
  let key = l.font ? `text|${c}|${l.font}|${l.text}` : `text|${c}|${l.text}`;
  let lk = textLook(l);
  let plain =
    !l.letterSpacing &&
    l.lineHeight == null &&
    lk.effect === 'soft' &&
    !l.effectColor;
  if (!plain)
    key += `|${lk.spacing},${lk.lineHeight},${lk.effect},${lk.effectColor}`;
  return lk.align === 'center' && !lk.accentColor
    ? key
    : `${key}|${lk.align},${lk.accentOn},${lk.accentColor}`;
}

// The headline part in a second colour (its accent word or line), as the
// Studio's accentOn: the words of the element whose colour differs from the
// main one, found at the end of the last line, the end, or the start.
function accentOf(el: Element, main: Element, lines: string[]) {
  let win = el.ownerDocument.defaultView!;
  let color = hex(win.getComputedStyle(main).color);
  let walk = el.ownerDocument.createTreeWalker(el, NodeFilter.SHOW_TEXT);
  for (let t = walk.nextNode(); t; t = walk.nextNode()) {
    let c = hex(win.getComputedStyle(t.parentElement!).color);
    let words = (t.textContent ?? '').trim().toLowerCase();
    if (c === color || !words) continue;
    let all = lines.join(' ').toLowerCase();
    let last = lines[lines.length - 1].toLowerCase();
    let accentOn =
      lines.length > 1 && words === last
        ? 'last-line'
        : !words.includes(' ') && all.endsWith(words)
          ? 'last-word'
          : !words.includes(' ') && all.startsWith(words)
            ? 'first-word'
            : '';
    return accentOn ? { accentOn, accentColor: c } : {};
  }
  return {};
}

// text-shadow / -webkit-text-stroke -> the Editor's textEffect. A zero-offset
// coloured glow reads as neon, a sharp offset copy as hard, any other shadow soft.
function textEffectOf(cs: CSSStyleDeclaration) {
  if (parseFloat(cs.getPropertyValue('-webkit-text-stroke-width')) > 0)
    return {
      textEffect: 'outline',
      effectColor: hex(cs.getPropertyValue('-webkit-text-stroke-color')),
    };
  if (cs.textShadow === 'none') return { textEffect: 'none' };
  let shadows = cs.textShadow.split(/,(?![^(]*\))/).map((s) => {
    let [x, y, blur] = s
      .replace(COLOR, '')
      .match(/-?[\d.]+/g)
      ?.map(Number) ?? [0, 0, 0];
    return {
      color: s.match(COLOR)?.[0] ?? 'rgb(0,0,0)',
      x,
      y,
      blur: blur ?? 0,
    };
  });
  let dark = (c: string) =>
    (c.match(/[\d.]+/g) ?? []).slice(0, 3).reduce((a, n) => a + Number(n), 0) <
    90;
  let glow = shadows.find((s) => !s.x && !s.y && s.blur && !dark(s.color));
  if (glow) return { textEffect: 'neon', effectColor: hex(glow.color) };
  let hard = shadows.find((s) => !s.blur && (s.x || s.y));
  if (hard) return { textEffect: 'hard', effectColor: hex(hard.color) };
  let soft = shadows[0];
  return dark(soft.color)
    ? { textEffect: 'soft' }
    : { textEffect: 'soft', effectColor: hex(soft.color) };
}

// The words as the browser broke them: a word whose top sits below the middle
// of the word before starts a new line (block breaks and wrapping alike).
function textLines(el: HTMLElement) {
  let d = el.ownerDocument;
  let walk = d.createTreeWalker(el, NodeFilter.SHOW_TEXT);
  let range = d.createRange();
  let lines: string[][] = [];
  let mid = -Infinity;
  for (let n = walk.nextNode(); n; n = walk.nextNode()) {
    let tt = d.defaultView!.getComputedStyle(n.parentElement!).textTransform;
    for (let m of (n.textContent ?? '').matchAll(/\S+/g)) {
      range.setStart(n, m.index!);
      range.setEnd(n, m.index! + m[0].length);
      let r = range.getClientRects()[0];
      if (!r) continue;
      if (r.top > mid || !lines.length) lines.push([]);
      mid = (r.top + r.bottom) / 2;
      lines[lines.length - 1].push(
        tt === 'uppercase'
          ? m[0].toUpperCase()
          : tt === 'lowercase'
            ? m[0].toLowerCase()
            : m[0],
      );
    }
  }
  return lines.map((l) => l.join(' ')).join('\n');
}

// A full-canvas bg with no content and a flat or plain two-colour gradient
// fill becomes a Studio shape; anything richer stays a baked image.
function bgShape(
  el: HTMLElement,
  cs: CSSStyleDeclaration,
  W: number,
  H: number,
) {
  let r = el.getBoundingClientRect();
  if (
    el.children.length ||
    el.textContent?.trim() ||
    r.left > 1 ||
    r.top > 1 ||
    r.right < W - 1 ||
    r.bottom < H - 1
  )
    return;
  if (
    cs.borderRadius !== '0px' ||
    cs.boxShadow !== 'none' ||
    cs.filter !== 'none' ||
    cs.getPropertyValue('mask-image') !== 'none'
  )
    return;
  let shape = {
    kind: 'shape',
    shape: 'square',
    fill: true,
    x: 50,
    y: 50,
    scale: 1,
  };
  let img = cs.backgroundImage;
  if (img === 'none')
    return alphaOf(cs.backgroundColor) === 1
      ? { ...shape, fillType: 'solid', color: hex(cs.backgroundColor) }
      : undefined;
  let m = img.match(/^(linear|radial)-gradient\((.*)\)$/);
  let stops = img.match(COLOR) ?? [];
  if (!m || stops.length !== 2 || stops.some((c) => alphaOf(c) !== 1)) return;
  let args = m[2]
    .replace(COLOR, '')
    .split(',')
    .map((s) => s.trim());
  // only the bare forms: an angle (linear) and no stop positions, sizes or centre
  let angle =
    m[1] === 'linear' && /^-?[\d.]+deg$/.test(args[0])
      ? parseFloat(args.shift()!)
      : 180;
  if (args.some(Boolean)) return;
  return {
    ...shape,
    fillType: m[1],
    color: hex(stops[0]),
    color2: hex(stops[1]),
    angle,
  };
}

async function blobToB64(blob: Blob) {
  let bytes = new Uint8Array(await blob.arrayBuffer());
  let out = '';
  for (let i = 0; i < bytes.length; i += 0x8000)
    out += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(out);
}
const toBlob = (c: HTMLCanvasElement): Promise<Blob> =>
  new Promise((res, rej) =>
    c.toBlob(
      (b) => (b ? res(b) : rej(new Error('canvas gave no PNG'))),
      'image/png',
    ),
  );

// Realm files go through the host's authed read; anything else is a plain fetch.
async function fetchBytes(
  url: string,
  ctx: any,
): Promise<{ b64: string; type: string }> {
  try {
    let r: any = await new ReadBinaryFileCommand(ctx).execute({
      fileIdentifier: url,
    } as any);
    if (r?.base64Content)
      return { b64: r.base64Content, type: r.contentType || '' };
  } catch {
    // not a realm file
  }
  let res = await fetch(url);
  if (!res.ok) throw new Error(`${res.status} reading ${url}`);
  let blob = await res.blob();
  return { b64: await blobToB64(blob), type: blob.type };
}
const dataUrl = async (url: string, ctx: any) => {
  let { b64, type } = await fetchBytes(url, ctx);
  return `data:${type || 'application/octet-stream'};base64,${b64}`;
};

// An SVG image can load nothing from the network, so every font and image
// the page uses becomes a data: URL first.
async function inlineResources(doc: Document, ctx: any) {
  let cache = new Map<string, Promise<string>>();
  let inline = (u: string) => {
    if (!cache.has(u)) cache.set(u, dataUrl(u, ctx));
    return cache.get(u)!;
  };
  let inlineCss = async (css: string) => {
    let urls = [
      ...css.matchAll(/url\(\s*['"]?(https?:[^'")\s]+)['"]?\s*\)/g),
    ].map((m) => m[1]);
    for (let u of new Set(urls)) css = css.split(u).join(await inline(u));
    return css;
  };
  for (let link of [...doc.querySelectorAll('link[rel="stylesheet"][href]')]) {
    let res = await fetch(link.getAttribute('href')!);
    let style = doc.createElement('style');
    style.textContent = await inlineCss(await res.text());
    link.replaceWith(style);
  }
  for (let s of [...doc.querySelectorAll('style')])
    s.textContent = await inlineCss(s.textContent ?? '');
  for (let el of [...doc.querySelectorAll('[style]')])
    el.setAttribute('style', await inlineCss(el.getAttribute('style')!));
  for (let img of [...doc.querySelectorAll('img[src]')]) {
    let src = img.getAttribute('src')!;
    if (/^https?:/.test(src)) img.setAttribute('src', await inline(src));
  }
  for (let im of [...doc.querySelectorAll('image')]) {
    let src = im.getAttribute('href') ?? im.getAttribute('xlink:href');
    if (src && /^https?:/.test(src)) im.setAttribute('href', await inline(src));
  }
}

// The page laid out for real in a hidden frame: its size, and each layer's
// computed blend, colour and font.
async function mount(html: string): Promise<HTMLIFrameElement> {
  let frame = document.createElement('iframe');
  frame.setAttribute(
    'style',
    'position:fixed;left:-10000px;top:0;width:4096px;height:4096px;border:0',
  );
  frame.srcdoc = html;
  let loaded = new Promise((r) =>
    frame.addEventListener('load', r, { once: true }),
  );
  document.body.appendChild(frame);
  await loaded;
  await frame.contentDocument!.fonts.ready;
  return frame;
}

// Leave out every tagged part but the shown ones. opacity, not visibility: a
// part with mix-blend-mode still paints under visibility:hidden in an SVG image.
const REST = '[data-layer]:not([data-show]){opacity:0!important}';
// A page background set on html or body paints the canvas even when body is
// hidden, so a part rendered alone would come back as an opaque full-canvas
// layer covering everything under it. Only base 0 keeps the page background.
const NO_PAGE_BG = 'html,body{background:transparent!important}';
const HIDE = `${NO_PAGE_BG}body{visibility:hidden!important}[data-show]{visibility:visible!important}${REST}`;

// The page drawn the way the browser draws it: XHTML in an SVG foreignObject,
// onto a canvas. `css` hides what this render leaves out.
async function renderPage(
  doc: Document,
  W: number,
  H: number,
  css = '',
  show: Element[] = [],
) {
  let root = doc.documentElement.cloneNode(true) as HTMLElement;
  for (let el of show)
    root
      .querySelector(`[data-part="${el.getAttribute('data-part')}"]`)
      ?.setAttribute('data-show', '');
  if (css) {
    let s = doc.createElement('style');
    s.textContent = css;
    (root.querySelector('head') ?? root).appendChild(s);
  }
  let xhtml = new XMLSerializer().serializeToString(root);
  let svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${W}" height="${H}"><foreignObject x="0" y="0" width="${W}" height="${H}">${xhtml}</foreignObject></svg>`;
  let img = new Image();
  img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg);
  await img.decode();
  await new Promise((r) => setTimeout(r, 50)); // let data: fonts settle before drawing
  let c = document.createElement('canvas');
  c.width = W;
  c.height = H;
  c.getContext('2d')!.drawImage(img, 0, 0, W, H);
  return c;
}

// A blend part (grain, tint, halftone) applied to one layer the way CSS would
// over that layer's own colour: alpha is forced opaque for the blend, then put
// back, so thin pixels (fades, glows) don't pick up the blend's own colour.
function blendOnto(c: HTMLCanvasElement, top: HTMLCanvasElement, mode: string) {
  let g = c.getContext('2d')!;
  let img = g.getImageData(0, 0, c.width, c.height);
  let d = img.data;
  let alpha = new Uint8ClampedArray(d.length / 4);
  for (let i = 0; i < alpha.length; i++) {
    alpha[i] = d[i * 4 + 3];
    if (alpha[i]) d[i * 4 + 3] = 255;
  }
  g.putImageData(img, 0, 0);
  g.globalCompositeOperation = mode as GlobalCompositeOperation;
  g.drawImage(top, 0, 0);
  g.globalCompositeOperation = 'source-over';
  img = g.getImageData(0, 0, c.width, c.height);
  for (let i = 0; i < alpha.length; i++) img.data[i * 4 + 3] = alpha[i];
  g.putImageData(img, 0, 0);
}

// The layer's box (non-transparent pixels), cropped out as its own canvas, at
// least `minH` px tall (default 3% of the canvas, the Editor's smallest scale).
// With `at`, the box is centred there (a text's or a rotation's centre).
function cropToContent(
  c: HTMLCanvasElement,
  minH = Math.ceil(c.height * 0.03),
  at?: { x: number; y: number },
) {
  let { width: W, height: H } = c;
  let d = c.getContext('2d')!.getImageData(0, 0, W, H).data;
  let x0 = W,
    y0 = H,
    x1 = -1,
    y1 = -1;
  for (let y = 0; y < H; y++)
    for (let x = 0; x < W; x++)
      if (d[(y * W + x) * 4 + 3]) {
        if (x < x0) x0 = x;
        if (x > x1) x1 = x;
        if (y < y0) y0 = y;
        if (y > y1) y1 = y;
      }
  if (x1 < 0) return undefined;
  let cx = at ? at.x : (x0 + x1 + 1) / 2;
  let cy = at ? at.y : (y0 + y1 + 1) / 2;
  let w = Math.ceil(2 * Math.max(cx - x0, x1 + 1 - cx));
  let h = Math.ceil(Math.max(minH, 2 * Math.max(cy - y0, y1 + 1 - cy)));
  let out = document.createElement('canvas');
  out.width = w;
  out.height = h;
  out.getContext('2d')!.drawImage(c, cx - w / 2, cy - h / 2, w, h, 0, 0, w, h);
  return {
    canvas: out,
    x: r3((cx / W) * 100),
    y: r3((cy / H) * 100),
    scale: r3(h / H),
  };
}

// STABLE API (lane E imports it; keep the signature): the whole page rendered
// as the browser draws it, flattened onto white, as an opaque PNG.
export async function renderHtml(
  html: string,
  width: number,
  height: number,
  toolCtx: any,
): Promise<Blob> {
  let doc = new DOMParser().parseFromString(html, 'text/html');
  await inlineResources(doc, toolCtx);
  let page = await renderPage(doc, width, height);
  let out = document.createElement('canvas');
  out.width = width;
  out.height = height;
  let g = out.getContext('2d')!;
  g.fillStyle = '#FFFFFF';
  g.fillRect(0, 0, width, height);
  g.drawImage(page, 0, 0);
  return toBlob(out);
}

// Thumbnail HTML -> a Thumbnail Editor card, one layer per data-layer part.
export default class HtmlToThumbnailCommand extends Command<
  typeof HtmlToThumbnailInput,
  typeof HtmlToThumbnailResult
> {
  static actionVerb = 'Import HTML';
  description =
    'Import thumbnail HTML into a new Thumbnail Editor card: each data-layer part (bg, art, person, headline, kicker, tagline, accent, grain) is rendered alone on a transparent canvas, cropped and placed as its own layer; headline/kicker/tagline become text layers showing the HTML render until edited. Text keeps its font, colour, letter spacing, line height and effect (text-shadow -> soft/hard/neon/outline); rotation, opacity and multiply/overlay/screen blends become layer settings; a flat or two-colour bg becomes a shape; grain becomes the realm grain texture layer; other blend modes are baked into the layers beneath; untagged content becomes "base" layers kept in paint order (under the next tagged part). Writes ThumbnailEditor/import-<name>.json and its PNGs.';

  async getInputType() {
    return HtmlToThumbnailInput;
  }

  protected async run(
    input: HtmlToThumbnailInput,
  ): Promise<HtmlToThumbnailResult> {
    let ctx = this.commandContext as any;
    let realm = input.realm;
    if (!realm)
      throw new Error(
        'pass realm: the workspace to save the Thumbnail Editor card in',
      );
    let html = input.html;
    if (!html && input.htmlUrl) {
      let bin = atob((await fetchBytes(input.htmlUrl, ctx)).b64);
      html = new TextDecoder().decode(
        Uint8Array.from(bin, (ch) => ch.charCodeAt(0)),
      );
    }
    if (!html) throw new Error('give html or htmlUrl');
    let name = slug(
      input.name ||
        (input.htmlUrl ?? '')
          .split('/')
          .pop()
          ?.replace(/\.html?$/, '') ||
        'thumbnail',
    );
    let folder = input.folder || `imports/${name}/`;
    if (!folder.endsWith('/')) folder += '/';

    let doc = new DOMParser().parseFromString(html, 'text/html');
    await inlineResources(doc, ctx);
    // top-level tagged parts in HTML (= paint) order; a nested tag rides with its parent
    let docParts = [...doc.querySelectorAll('[data-layer]')].filter(
      (el) => !el.parentElement?.closest('[data-layer]'),
    );
    docParts.forEach((el, i) => el.setAttribute('data-part', String(i)));
    // untagged content keeps its paint order: each untagged block is in the base
    // layer under the next tagged part (data-seg = the number of parts before it)
    // ponytail: DOM order only; z-index on untagged content is not followed
    let seen = 0;
    let segs = new Set<number>([0]);
    let walkUntagged = (el: Element) => {
      for (let c of [...el.children]) {
        if (c.hasAttribute('data-part')) seen++;
        else if (c.querySelector('[data-layer]')) walkUntagged(c);
        else if (!/^(script|style|link|meta|title)$/i.test(c.tagName)) {
          c.setAttribute('data-seg', String(seen));
          segs.add(seen);
        }
      }
    };
    walkUntagged(doc.body);
    let frame = await mount('<!doctype html>' + doc.documentElement.outerHTML);
    try {
      let live = frame.contentDocument!;
      let W = Math.round(
        input.width || live.body.getBoundingClientRect().width || 1280,
      );
      let H = Math.round(
        input.height || live.body.getBoundingClientRect().height || 720,
      );
      let parts = docParts.map((el, i) => {
        let liveEl = live.querySelector(`[data-part="${i}"]`) as HTMLElement;
        let win = live.defaultView!;
        let cs = win.getComputedStyle(liveEl);
        let role = el.getAttribute('data-layer') || 'layer';
        let m = cs.transform.match(/matrix\(([^,]+),([^,]+)/);
        let rotation = m
          ? Math.round(
              (Math.atan2(Number(m[2]), Number(m[1])) * 1800) / Math.PI,
            ) / 10
          : 0;
        let r = liveEl.getBoundingClientRect();
        let blend = cs.mixBlendMode === 'normal' ? '' : cs.mixBlendMode;
        let p: any = {
          el,
          role,
          // what the Editor applies when composing (so each is rendered here without it)
          place: {
            ...(rotation ? { rotation } : {}),
            ...(Number(cs.opacity) < 1
              ? { opacity: r3(Number(cs.opacity)) }
              : {}),
            ...(BLENDS.includes(blend)
              ? { blend }
              : role === 'grain' && blend
                ? { blend: 'overlay' }
                : {}),
          },
          bake:
            role !== 'grain' && blend && !BLENDS.includes(blend) ? blend : '',
          at: rotation
            ? { x: r.left + r.width / 2, y: r.top + r.height / 2 }
            : undefined,
          css: `[data-show]{opacity:1!important;mix-blend-mode:normal!important${rotation ? `;transform:${cs.transform} rotate(${-rotation}deg)!important` : ''}}`,
          shape: role === 'bg' ? bgShape(liveEl, cs, W, H) : undefined,
        };
        // the text's look, from the element holding most of its letters
        // (a two-colour headline keeps its main colour, not the accent word's)
        let count = new Map<Element, number>();
        let walk = live.createTreeWalker(liveEl, NodeFilter.SHOW_TEXT);
        for (let t = walk.nextNode(); t; t = walk.nextNode())
          count.set(
            t.parentElement!,
            (count.get(t.parentElement!) ?? 0) +
              (t.textContent ?? '').replace(/\s/g, '').length,
          );
        let main = [...count].sort((a, b) => b[1] - a[1])[0];
        if (!TEXT_ROLES.includes(role) || !main?.[1]) return p;
        let ts = win.getComputedStyle(main[0]);
        let size = parseFloat(ts.fontSize);
        let lhRatio =
          ts.lineHeight === 'normal'
            ? undefined
            : r3(parseFloat(ts.lineHeight) / size);
        let text = textLines(liveEl);
        let n = text.split('\n').length;
        let look = {
          text,
          font:
            FONT_KEYS[
              ts.fontFamily
                .split(',')[0]
                .replace(/['"]/g, '')
                .trim()
                .toLowerCase()
            ] ?? null,
          color: hex(ts.color),
          ...(parseFloat(ts.letterSpacing)
            ? { letterSpacing: r3(parseFloat(ts.letterSpacing) / size) }
            : {}),
          ...(lhRatio ? { lineHeight: lhRatio } : {}),
          ...textEffectOf(ts),
          // ponytail: start/end read as left-to-right
          ...(/left|start/.test(cs.textAlign)
            ? { align: 'left' }
            : /right|end/.test(cs.textAlign)
              ? { align: 'right' }
              : {}),
          ...accentOf(liveEl, main[0], text.split('\n')),
        };
        // The Editor draws an edited text in a box of n lines plus a pad of 0.35em
        // (0.9em for neon) each side, and sizes the font from the box. So the box
        // is the one that redraws the font at the HTML's size (several sizes: their
        // average), never under the Editor's 3% minimum: small text grows to that.
        let em = lhRatio ? liveEl.offsetHeight / (n * lhRatio) : size;
        let lh = Math.min(2, Math.max(0.6, lhRatio ?? 1.1));
        let boxH =
          em * (n * lh + 2 * (look.textEffect === 'neon' ? 0.9 : 0.35));
        return {
          ...p,
          look,
          minH: Math.max(Math.ceil(H * 0.03), Math.ceil(boxH)),
          at: { x: r.left + r.width / 2, y: r.top + r.height / 2 },
        };
      });

      let write = async (path: string, c: HTMLCanvasElement) => {
        let r: any = await new WriteBinaryFileCommand(ctx).execute({
          path,
          realm,
          base64Content: await blobToB64(await toBlob(c)),
          contentType: 'image/png',
          useNonConflictingFilename: false,
        } as any);
        return (r?.fileIdentifier as string) ?? `${realm}${path}`;
      };

      // a fresh name per run: readers cache layer PNGs by URL, so re-importing
      // over the same names would show the old pixels
      // ponytail: older runs' PNGs stay in the folder; delete them by hand if they pile up
      let run = Date.now().toString(36);
      let layers: any[] = [];
      let roles: string[] = [];
      let links: Record<string, any> = {};
      let blendRenders = new Map<number, HTMLCanvasElement>();
      // untagged content first, then each part (with the untagged content painted just before it)
      // (base 0 also holds the page's own background; a later base only its blocks)
      let base = (k: number) => ({
        role: 'base',
        show: [],
        css: k
          ? `${NO_PAGE_BG}body{visibility:hidden!important}[data-seg="${k}"]{visibility:visible!important}${REST}`
          : `${REST}[data-seg]:not([data-seg="0"]){opacity:0!important}`,
        place: {},
        idx: k ? k - 0.5 : -1, // blends from part k up are baked into it
      });
      let plan: any[] = [base(0)];
      parts.forEach((p, i) => {
        if (i && segs.has(i)) plan.push(base(i));
        plan.push({ ...p, show: [p.el], css: HIDE + p.css, idx: i });
      });
      if (segs.has(parts.length) && parts.length) plan.push(base(parts.length));
      for (let p of plan) {
        if (p.bake) continue; // a blend the Editor lacks: baked into the layers beneath
        roles.push(`${p.role}${p.idx}`);
        if (p.role === 'grain') {
          // the realm's one grain texture, over the whole canvas, so deleting the layer removes it
          links[`layers.${layers.length}.image`] = { links: { self: GRAIN } };
          layers.push({
            kind: 'image',
            fill: true,
            x: 50,
            y: 50,
            scale: 1,
            ...p.place,
          });
          continue;
        }
        if (p.shape) {
          layers.push({ ...p.shape, ...p.place });
          continue;
        }
        let shot = await renderPage(doc, W, H, p.css, p.show);
        for (let [i, q] of parts.entries()) {
          if (!q.bake || i < p.idx) continue;
          if (!blendRenders.has(i))
            blendRenders.set(i, await renderPage(doc, W, H, HIDE, [q.el]));
          blendOnto(shot, blendRenders.get(i)!, q.bake);
        }
        let box = cropToContent(shot, p.minH, p.at);
        if (!box) {
          roles.pop();
          continue;
        }
        let num = String(layers.length).padStart(2, '0');
        let url = await write(
          `${folder}${run}-${num}-${p.role}.png`,
          box.canvas,
        );
        let geo = { x: box.x, y: box.y, scale: box.scale, ...p.place };
        if (p.look) {
          // a text layer showing the HTML render until its words or look are edited
          let l = { kind: 'text', ...geo, ...p.look, fill: false };
          links[`layers.${layers.length}.file`] = { links: { self: url } };
          layers.push({ ...l, fileOf: textKey(l) });
        } else {
          links[`layers.${layers.length}.image`] = { links: { self: url } };
          layers.push({ kind: 'image', ...geo, fill: false });
        }
      }
      // the full render through the exported renderHtml, so every import exercises it
      let full = await createImageBitmap(await renderHtml(html, W, H, ctx));
      let fc = document.createElement('canvas');
      fc.width = W;
      fc.height = H;
      fc.getContext('2d')!.drawImage(full, 0, 0);
      let output = await write(`${folder}${run}-full.png`, fc);

      let cardPath = `ThumbnailEditor/import-${name}.json`;
      let card = {
        data: {
          type: 'card',
          attributes: {
            format: input.format || FORMAT_BY_SIZE[`${W}x${H}`] || 'custom',
            customWidth: W,
            customHeight: H,
            fit: 'fill',
            zoom: 1,
            focusX: 50,
            focusY: 50,
            layers,
            cardInfo: { name: doc.title || name },
          },
          relationships: { ...links, output: { links: { self: output } } },
          meta: {
            adoptsFrom: {
              module: new URL('../thumbnail-editor', here).href,
              name: 'ThumbnailEditor',
            },
          },
        },
      };
      let saved: any = await new WriteBinaryFileCommand(ctx).execute({
        path: cardPath,
        realm,
        base64Content: btoa(
          unescape(encodeURIComponent(JSON.stringify(card, null, 2))),
        ),
        contentType: 'application/vnd.card+json',
        useNonConflictingFilename: false,
      } as any);
      return new HtmlToThumbnailResult({
        cardId: String(saved?.fileIdentifier ?? `${realm}${cardPath}`).replace(
          /\.json$/,
          '',
        ),
        output,
        layerCount: layers.length,
        roles: roles.join(' '),
        width: W,
        height: H,
      });
    } finally {
      frame.remove();
    }
  }
}
