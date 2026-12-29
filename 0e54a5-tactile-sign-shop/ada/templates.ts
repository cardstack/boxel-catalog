// The standard signs a buyer starts from. Each is a set of field values; a
// sign keeps its own values after the template is applied, so changing a
// template never rewrites signs already made from it.

import { tracked } from '@glimmer/tracking';
import { APP_ROOT, realmRoot } from './realm-root';
import { estimatePrice, shopCents } from './pricing';
import { STRIPE_PRICES } from './stripe-prices';

// Flush inlay decoration, in the inlay color. Never raised, so it can't
// read as a tactile element or crowd the braille (703.3.2).
export type Accent =
  // a strip along one edge of the plate; content moves clear of it
  | { kind: 'band'; edge: 'top' | 'bottom' | 'left' | 'right'; size: number }
  // a line under the braille (or the text), as a fraction of the content width
  | { kind: 'rule'; thickness?: number; length?: number }
  // any filled SVG path, placed in a box in plate millimeters from the top-left
  | {
      kind: 'path';
      d: string;
      x: number;
      y: number;
      w: number;
      h: number;
      viewBox?: [number, number, number, number];
    }
  // a framed window along the bottom that holds the printed (visual) text,
  // like the name strip on a room sign; height in millimeters
  | { kind: 'window'; height: number };

export interface SignValues {
  // ada: raised letters and Braille. plate: a printed name or notice plate
  // (occupant names and notices don't need raised letters, 703.1).
  kind?: 'ada' | 'plate';
  tactileText: string;
  visualText: string;
  // printed letter size per visual line, in millimeters (the last repeats)
  visualCaps?: number[];
  pictogram: string;
  widthMm: number;
  minHeightMm: number;
  capHeightMm: number;
  raisedDepthMm: number;
  plateThicknessMm: number;
  cornerRadiusMm: number;
  letterGapMm: number;
  lineSpacing: number;
  align: 'center' | 'left';
  border: boolean;
  backingColor: string;
  raisedColor: string;
  inlayColor: string;
  accents?: Accent[];
  // the customer's logo, traced to one SVG path, in its own color
  logo?: SignLogo | null;
  logoColor?: string;
}

export interface SignLogo {
  d: string;
  viewBox: [number, number, number, number];
  // flush: inlaid level with the face; raised: on top, like the lettering
  mode: 'flush' | 'raised';
  size: 's' | 'm' | 'l';
  // above or beside the words; left out, the layout picks (Auto)
  place?: 'above' | 'beside';
}

export type SignGroup =
  | 'Rooms'
  | 'Restrooms'
  | 'Exits & stairs'
  | 'Offices'
  | 'Notices';

// A variant is a sellable SKU of a style: one size (and build). The design's
// words, colors and logo never change the SKU.
export interface SignVariant {
  sku: string;
  label: string;
  widthIn: number;
  heightIn: number;
  priceCents: number;
  // hidden from the shop; only catalogFromCards(cards, { withHidden: true }) lists one
  hidden?: boolean;
}

export interface SignTemplate {
  id: string;
  label: string;
  group: SignGroup;
  summary: string;
  // the style's SKU stem, e.g. RST-WMN; each variant adds its size
  code: string;
  variants: SignVariant[];
  values: Partial<SignValues>;
  // Takes a room name: the starter-program setting a team order fills with
  // each pasted room. Only styles whose main text is the room's name have one.
  roomParam?: string;
}

export const SIGN_DEFAULTS: SignValues = {
  tactileText: 'Conference\nRoom',
  visualText: '',
  pictogram: '',
  widthMm: 203.2,
  minHeightMm: 76.2,
  capHeightMm: 16,
  raisedDepthMm: 1,
  plateThicknessMm: 3.2,
  cornerRadiusMm: 4,
  letterGapMm: 3.4,
  lineSpacing: 1.4,
  align: 'center',
  border: false,
  backingColor: '#1f2328',
  raisedColor: '#f4f1ea',
  inlayColor: '#c9c2b4',
};

const IN = 25.4;

// A variant's price is its Stripe Price, made from the filament formula for a
// plate that size in a two-color print. Checkout charges the Price, never a
// number from the browser.
// A size's SKU: TCT-<code>-<WWHH>, a half inch as H (7.5 → 7H5).
export function variantSku(code: string, w: number, h: number): string {
  let two = (n: number) =>
    Number.isInteger(n)
      ? String(n).padStart(2, '0')
      : String(n).replace('.', 'H');
  return `TCT-${code}-${two(w)}${two(h)}`;
}

function variants(code: string, sizes: [number, number][]): SignVariant[] {
  return sizes.map(([w, h]) => {
    let sku = variantSku(code, w, h);
    return {
      sku,
      label: `${w} × ${h} in`,
      widthIn: w,
      heightIn: h,
      priceCents: shopCents(sku, estimatePrice(w, h).priceCents),
    };
  });
}

export function style(
  id: string,
  label: string,
  group: SignGroup,
  code: string,
  summary: string,
  sizes: [number, number][],
  values: Partial<SignValues>,
  roomParam?: string,
): SignTemplate {
  let v = variants(code, sizes);
  return {
    id,
    label,
    group,
    summary,
    code,
    variants: v,
    values: {
      widthMm: v[0].widthIn * IN,
      minHeightMm: v[0].heightIn * IN,
      ...values,
    },
    roomParam,
  };
}

// The shop's products are its AdaSign style cards (name, group, summary,
// SKU code, sizes and the style's default words and colors): no product
// lives in code. The catalog reads them once from the published shop and
// every page shares it; it is empty until they arrive, so a page shows its
// loading state, never a guessed product.
const CATALOG_REALM = APP_ROOT;
export const VALUE_KEYS = [
  'kind',
  'tactileText',
  'visualText',
  'pictogram',
  'capHeightMm',
  'raisedDepthMm',
  'plateThicknessMm',
  'cornerRadiusMm',
  'letterGapMm',
  'lineSpacing',
  'align',
  'border',
  'backingColor',
  'raisedColor',
  'inlayColor',
] as const;

// AdaSign style cards (as getCards gives them, or the search's attributes plus id) as products, in list order.
// Retired styles are left out, and so are retired sizes and sizes with no Stripe Price, unless withHidden asks for
// every size (retired ones marked hidden). A style left with no size isn't listed.
// Before the owner makes any Stripe Price (a fresh install) the shop is a preview: every unretired size shows,
// and checkout still refuses lines with no Price.
const PREVIEW = Object.keys(STRIPE_PRICES).length === 0;
export function catalogFromCards(
  cards: any[],
  { withHidden = false, preview = PREVIEW } = {},
): SignTemplate[] {
  return cards
    .filter(
      (c) =>
        c?.role === 'style' &&
        !c.retired &&
        c.skuCode &&
        (c.sizes?.length ?? 0) > 0,
    )
    .map((c) => {
      let id =
        String(c.id ?? '')
          .replace(/\.json$/, '')
          .split('/')
          .pop() ?? '';
      let own: Partial<SignValues> = {};
      for (let k of VALUE_KEYS)
        if (c[k] != null && c[k] !== '') (own as any)[k] = c[k];
      let w = (z: any) => Number(z?.widthIn);
      let h = (z: any) => Number(z?.heightIn);
      let kept = (c.sizes as any[]).filter(
        (z) =>
          w(z) > 0 &&
          h(z) > 0 &&
          (withHidden ||
            (!z?.retired &&
              (preview || STRIPE_PRICES[variantSku(c.skuCode, w(z), h(z))]))),
      );
      let sizes = kept.map(
        (z) => [Number(z.widthIn), Number(z.heightIn)] as [number, number],
      );
      let t = sizes.length
        ? style(
            id,
            c.productName || id,
            (c.productGroup || 'Rooms') as SignGroup,
            c.skuCode,
            c.summary ?? '',
            sizes,
            own,
            c.roomParam || undefined,
          )
        : null;
      if (t && withHidden)
        t.variants.forEach((v, i) => (v.hidden = Boolean(kept[i].retired)));
      return { order: Number(c.listOrder) || 999, t };
    })
    .filter((x): x is { order: number; t: SignTemplate } => Boolean(x.t))
    .sort((a, b) => a.order - b.order)
    .map((x) => x.t);
}

// Why a size can't go back in the shop, or '' when it can: the shop sells a size only at its Stripe Price.
// prices: the Stripe Prices known here; Pricing passes the ones it read from Stripe, which a new Price reaches before a publish.
export function showBlocked(
  sku: string,
  prices: Record<string, unknown> = STRIPE_PRICES,
): string {
  return prices[sku] ? '' : 'Needs a Stripe Price first';
}

// Hides one size of a style card from the shop, or shows it again; the edit view and the
// Stripe desk both write the hide flag only through here. Returns why it didn't, or ''.
export function setSizeHidden(
  card: any,
  sku: string,
  hidden: boolean,
  prices: Record<string, unknown> = STRIPE_PRICES,
): string {
  let z = ((card?.sizes ?? []) as any[]).find(
    (s) =>
      variantSku(
        String(card.skuCode ?? ''),
        Number(s?.widthIn),
        Number(s?.heightIn),
      ) === sku,
  );
  if (!z) return 'This size is no longer on the style.';
  if (!hidden && showBlocked(sku, prices)) return showBlocked(sku, prices);
  z.retired = hidden;
  return '';
}

// The AdaSign style cards of a shop realm, for getCards.
// realm is unused: the style module is the app's own, wherever the app sits
export const styleQuery = (_realm: string) => ({
  filter: {
    type: { module: new URL('ada-sign', APP_ROOT).href, name: 'AdaSign' },
  },
});

// The published shop's AdaSign style cards, read fresh: the search's attributes plus id.
async function readStyleCards(): Promise<any[]> {
  let response = await globalThis.fetch(`${await realmRoot()}_search`, {
    method: 'QUERY',
    headers: {
      'Content-Type': 'application/json',
      Accept: 'application/vnd.card+json',
    },
    body: JSON.stringify({
      filter: {
        'item.on': { module: `${CATALOG_REALM}ada-sign`, name: 'AdaSign' },
        eq: { 'item.role': 'style' },
      },
      fields: { entry: ['item'] },
    }),
  });
  if (!response.ok)
    throw new Error(
      `the shop's products could not be read (${response.status})`,
    );
  let doc = await response.json();
  return ((doc?.included ?? []) as any[])
    .filter((r) => r?.type === 'card')
    .map((r) => ({ id: r.id, ...(r.attributes ?? {}) }));
}

async function fetchStyles(): Promise<SignTemplate[]> {
  return catalogFromCards(await readStyleCards());
}

type SoldLine = { variantSku?: string; title?: string; variantLabel?: string };
// A style size's SKU (TCT-<code>-<size>); custom signs (MYO-, TCT-NONE), add-ons and design fees aren't sizes.
const isStyleSize = (sku = '') =>
  sku.startsWith('TCT-') &&
  sku !== 'TCT-NONE' &&
  !sku.startsWith('TCT-ADD-') &&
  !sku.startsWith('TCT-DSG-');

// Why checkout refuses these lines, or '': a style size the shop no longer
// sells, because the size or its whole style is hidden, it has no Stripe Price, or it is gone.
export function unsoldText(
  lines: SoldLine[],
  cards: any[],
  prices: Record<string, unknown> = STRIPE_PRICES,
): string {
  let sold = new Set<string>();
  for (let c of cards) {
    if (c?.role !== 'style' || c.retired) continue;
    for (let z of (c.sizes ?? []) as any[]) {
      let sku = variantSku(
        String(c.skuCode ?? ''),
        Number(z?.widthIn),
        Number(z?.heightIn),
      );
      if (!z?.retired && prices[sku]) sold.add(sku);
    }
  }
  let gone = lines.filter(
    (l) => isStyleSize(l.variantSku) && !sold.has(l.variantSku!),
  );
  if (!gone.length) return '';
  let name = `“${gone[0].title || gone[0].variantSku}”${gone[0].variantLabel ? ` (${gone[0].variantLabel})` : ''}`;
  let more =
    gone.length > 1
      ? ` and ${gone.length - 1} more ${gone.length === 2 ? 'sign' : 'signs'}`
      : '';
  return `${name}${more} ${gone.length > 1 ? 'are' : 'is'} no longer available in ${gone.length > 1 ? 'those sizes' : 'that size'}. Remove ${gone.length > 1 ? 'them' : 'it'} from your cart or pick another size.`;
}

// Checkout's last look at the published shop before Stripe: refuses a cart holding a size the shop no longer sells,
// and refuses when the shop can't be read rather than letting a line through unchecked.
export async function checkStillSold(lines: SoldLine[]): Promise<string> {
  if (!lines.some((l) => isStyleSize(l.variantSku))) return '';
  try {
    return unsoldText(lines, await readStyleCards());
  } catch {
    return 'We couldn’t check that your signs are still for sale. Try again in a moment.';
  }
}

// self-check: hidden size, unpriced size, hidden style, removed size and custom signs
{
  let card = {
    role: 'style',
    skuCode: 'RM',
    sizes: [
      { widthIn: 8, heightIn: 8 },
      { widthIn: 6, heightIn: 6, retired: true },
      { widthIn: 4, heightIn: 4 },
    ],
  };
  let on = variantSku('RM', 8, 8);
  let off = variantSku('RM', 6, 6);
  let unpriced = variantSku('RM', 4, 4);
  let prices = { [on]: 1, [off]: 1 };
  console.assert(
    unsoldText(
      [
        { variantSku: on },
        { variantSku: 'MYO-8X4-RECT' },
        { variantSku: 'TCT-NONE' },
      ],
      [card],
      prices,
    ) === '',
    'unsoldText: sold and custom pass',
  );
  console.assert(
    unsoldText([{ variantSku: off, title: 'Exit' }], [card], prices).startsWith(
      '“Exit”',
    ),
    'unsoldText: hidden size refused',
  );
  console.assert(
    unsoldText([{ variantSku: unpriced }], [card], prices) !== '',
    'unsoldText: unpriced size refused',
  );
  console.assert(
    unsoldText([{ variantSku: on }], [{ ...card, retired: true }], prices) !==
      '',
    'unsoldText: hidden style refused',
  );
  console.assert(
    unsoldText([{ variantSku: on }], [], prices) !== '',
    'unsoldText: unknown style refused',
  );
}

class Catalog {
  @tracked styles: SignTemplate[] = [];
  @tracked failed = '';
  private loading: Promise<void> | null = null;
  // asked from any getter that needs a product: the first ask fetches, the answer re-renders every reader
  load(): Promise<void> {
    return (this.loading ??= fetchStyles()
      .then((styles) => {
        this.styles = styles;
        this.failed = '';
      })
      .catch((e) => {
        this.failed = String(e?.message ?? e);
        this.loading = null;
      }));
  }
}
export const catalog = new Catalog();

// what a page draws while the catalog loads: one plain size, no words
export const LOADING_STYLE = style(
  'loading',
  'Sign',
  'Rooms',
  'SIGN',
  '',
  [[8, 4]],
  {},
);

// every product, in list order (empty until the catalog has loaded)
export function allStyles(): SignTemplate[] {
  catalog.load();
  return catalog.styles;
}

// The shop's aisles, in shelf order: each sign group's display name, blurb and cover picture.
export const AISLES: {
  group: SignGroup;
  name: string;
  blurb: string;
  picture: string;
}[] = [
  {
    group: 'Rooms',
    name: 'Rooms & doors',
    blurb:
      'Room names and numbers with raised letters and Braille, and a name strip that’s easy to change.',
    picture: 'room-strip',
  },
  {
    group: 'Restrooms',
    name: 'Restrooms',
    blurb: 'Symbol up top, words and Braille below, in sets that match.',
    picture: 'restroom-all-gender',
  },
  {
    group: 'Exits & stairs',
    name: 'Exits & stairs',
    blurb: 'The signs code asks for at every exit and stair door.',
    picture: 'exit-stair',
  },
  {
    group: 'Offices',
    name: 'Desk & door',
    blurb: 'Nameplates for doors and desks, with names and titles.',
    picture: 'desk-nameplate',
  },
  {
    group: 'Notices',
    name: 'Notices',
    blurb: 'Employees only, no smoking and the rest of the small print.',
    picture: 'no-smoking',
  },
];

// Where the back office's Stripe desk leaves the SKU it opened a style for.
export const PRESELECT_KEY = 'tactile:open-sku';

// The SKU for a design: the variant whose size it is, or a custom size.
export function variantFor(
  templateId: string,
  widthMm: number,
  heightMm: number,
): SignVariant {
  let t = templateById(templateId);
  let w = Math.round((widthMm / 25.4) * 4) / 4;
  let h = Math.round((heightMm / 25.4) * 4) / 4;
  let exact = t?.variants.find(
    (v) => Math.abs(v.widthIn - w) < 0.13 && Math.abs(v.heightIn - h) < 0.13,
  );
  return (
    exact ?? {
      sku: `TCT-${t?.code ?? 'SIGN'}-CUSTOM`,
      label: `${w} × ${h} in, custom`,
      widthIn: w,
      heightIn: h,
      priceCents: estimatePrice(w, h).priceCents,
    }
  );
}

// The styles a team order can make one-per-room.
export function roomStyles() {
  return allStyles().filter((t) => t.roomParam);
}

export function templateById(id: string) {
  return allStyles().find((t) => t.id === id);
}

export interface Palette {
  id: string;
  label: string;
  backingColor: string;
  raisedColor: string;
  inlayColor: string;
}

// Bambu Lab PLA Matte, the filament line we print with: matte, so every
// face is non-glare (703.5.1), and easy to buy. Colors are approximate.
export const FILAMENTS: Record<string, string> = {
  'Ivory White': '#FFFFFF',
  'Bone White': '#CBC6B8',
  'Desert Tan': '#E8DBB7',
  'Latte Brown': '#D3B7A7',
  Caramel: '#AE835B',
  Terracotta: '#B15533',
  'Dark Brown': '#7D6556',
  'Dark Chocolate': '#4D3324',
  'Dark Red': '#BB3D43',
  'Scarlet Red': '#DE4343',
  'Mandarin Orange': '#F99963',
  'Lemon Yellow': '#F7D959',
  'Sakura Pink': '#E8AFCF',
  'Lilac Purple': '#AE96D4',
  Plum: '#950051',
  'Ice Blue': '#A3D8E1',
  'Sky Blue': '#56B7E6',
  'Marine Blue': '#0078BF',
  'Dark Blue': '#042F56',
  'Apple Green': '#C2E189',
  'Grass Green': '#61C680',
  'Dark Green': '#68724D',
  'Ash Gray': '#9B9EA0',
  'Nardo Gray': '#757575',
  Charcoal: '#000000',
};

// The filament nearest a color (plain RGB distance), so a brand color, or an
// older design that saved one, is named and printed as one we stock.
export function colorName(hex: string) {
  if (!/^#[0-9a-f]{6}$/i.test(hex ?? '')) return hex;
  let rgb = (h: string) =>
    [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16));
  let [r, g, b] = rgb(hex);
  let d = (h: string) =>
    rgb(h).reduce((sum, v, i) => sum + (v - [r, g, b][i]) ** 2, 0);
  return Object.entries(FILAMENTS).sort(([, a], [, c]) => d(a) - d(c))[0][0];
}
export const filament = (hex: string) => FILAMENTS[colorName(hex)] ?? hex;

function pal(sign: string, letters: string, accent: string): Palette {
  return {
    id: `${sign} ${letters}`.toLowerCase().replace(/[^a-z]+/g, '-'),
    label: `${sign} / ${letters}`,
    backingColor: FILAMENTS[sign],
    raisedColor: FILAMENTS[letters],
    inlayColor: FILAMENTS[accent],
  };
}

// Sign / letters / printed accent, safe to bold. Every pair passes the
// contrast check for letters and for printed words.
export const PALETTES: Palette[] = [
  pal('Charcoal', 'Ivory White', 'Ash Gray'),
  pal('Ivory White', 'Charcoal', 'Nardo Gray'),
  pal('Dark Blue', 'Ivory White', 'Sky Blue'),
  pal('Nardo Gray', 'Ivory White', 'Charcoal'),
  pal('Bone White', 'Charcoal', 'Dark Brown'),
  pal('Dark Green', 'Ivory White', 'Apple Green'),
  pal('Dark Chocolate', 'Desert Tan', 'Caramel'),
  pal('Desert Tan', 'Dark Chocolate', 'Terracotta'),
  pal('Dark Brown', 'Ivory White', 'Desert Tan'),
  pal('Dark Red', 'Ivory White', 'Bone White'),
  pal('Marine Blue', 'Ivory White', 'Ice Blue'),
  pal('Plum', 'Ivory White', 'Sakura Pink'),
  pal('Terracotta', 'Ivory White', 'Desert Tan'),
  pal('Caramel', 'Ivory White', 'Dark Chocolate'),
  pal('Scarlet Red', 'Ivory White', 'Charcoal'),
  pal('Mandarin Orange', 'Charcoal', 'Dark Chocolate'),
  pal('Lemon Yellow', 'Charcoal', 'Dark Blue'),
  pal('Apple Green', 'Charcoal', 'Dark Green'),
  pal('Grass Green', 'Charcoal', 'Charcoal'),
  pal('Sky Blue', 'Dark Blue', 'Charcoal'),
  pal('Ice Blue', 'Dark Blue', 'Marine Blue'),
  pal('Sakura Pink', 'Charcoal', 'Plum'),
  pal('Lilac Purple', 'Charcoal', 'Plum'),
  pal('Latte Brown', 'Dark Chocolate', 'Dark Chocolate'),
];

// Signs that go together: the rest of a set, in the same colors.
export const SET_MATES: Record<string, string[]> = {
  'restroom-women': [
    'restroom-men',
    'restroom-all-gender',
    'restroom-family',
    'no-smoking',
  ],
  'restroom-men': [
    'restroom-women',
    'restroom-all-gender',
    'restroom-family',
    'no-smoking',
  ],
  'restroom-all-gender': [
    'restroom-women',
    'restroom-men',
    'restroom-family',
    'exit',
  ],
  'restroom-family': [
    'restroom-women',
    'restroom-men',
    'restroom-all-gender',
    'mothers-room',
  ],
  'room-name': ['room-number', 'restroom-all-gender', 'exit', 'notice-plate'],
  'room-number': ['room-strip', 'room-name', 'exit', 'stairs'],
  'room-strip': [
    'room-number',
    'door-nameplate',
    'desk-nameplate',
    'room-name',
  ],
  'mothers-room': [
    'restroom-family',
    'room-name',
    'restroom-all-gender',
    'notice-plate',
  ],
  'office-name': [
    'door-nameplate',
    'desk-nameplate',
    'room-strip',
    'notice-plate',
  ],
  'door-nameplate': [
    'desk-nameplate',
    'office-name',
    'room-strip',
    'notice-plate',
  ],
  'desk-nameplate': [
    'door-nameplate',
    'office-name',
    'room-strip',
    'notice-plate',
  ],
  exit: ['exit-stair', 'stairs', 'fire-stairs', 'notice-plate'],
  'exit-stair': ['exit', 'stairs', 'fire-stairs', 'room-number'],
  stairs: ['exit-stair', 'fire-stairs', 'exit', 'room-number'],
  'fire-stairs': ['stairs', 'exit-stair', 'exit', 'no-smoking'],
  'notice-plate': ['no-smoking', 'room-name', 'door-nameplate', 'exit'],
  'no-smoking': ['notice-plate', 'restroom-all-gender', 'exit', 'room-name'],
};
