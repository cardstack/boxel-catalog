// Custom designs' prices. A sign whose size has no Stripe Price is priced by
// the shop's staff, one Stripe Price per design revision; the back office
// publishes each one as a DesignPrice card that anyone may read, and nobody
// but staff may write. The shop reads it from here; the back office reads
// the price saved on its SignDesign instead.

import { tracked } from '@glimmer/tracking';
import { STRIPE_PRICES } from './stripe-prices';
import { dollars } from './pricing';
import { APP_ROOT } from './realm-root';

const SUBMISSIONS_REALM = APP_ROOT;
const DESIGN_KEY_PREFIX = 'TCT-DSG-';

export type Prices = Record<string, { id: string; amount: number }>;
export interface DesignPrice {
  id: string;
  amount: number;
  reason: string;
}
interface KeyedLine {
  variantSku?: string;
  designId?: string;
  designRevision?: number;
}

// A custom design's Stripe lookup key: one Price per design revision.
export function designPriceKey(designId: string, revision: number | string) {
  let id = String(designId)
    .replace(/^d-/i, '')
    .replace(/[^a-z0-9]/gi, '')
    .toUpperCase();
  return `${DESIGN_KEY_PREFIX}${id}-R${revision}`;
}

export function isDesignKey(key: string) {
  return key.startsWith(DESIGN_KEY_PREFIX);
}

// Whether the shop sells this size at a catalog Price; otherwise staff price each design.
// A shop style's Stripe Price, in cents, for its variant SKU; null when the shop has none (a made-to-order design)
export function shopPriceCents(variantSku: string | undefined): number | null {
  return STRIPE_PRICES[variantSku ?? '']?.amount ?? null;
}

export function hasShopPrice(variantSku: string | undefined) {
  return Boolean(STRIPE_PRICES[variantSku ?? '']);
}

// The lookup key a cart line sells under: its variant SKU when the shop has a
// Price for it, otherwise its design's revision.
export function lineKey(l: KeyedLine) {
  let sku = l.variantSku ?? '';
  if (hasShopPrice(sku) || !l.designId || !l.designRevision) return sku;
  return designPriceKey(l.designId, l.designRevision);
}

// The one answer to "what does this line cost in Stripe": the catalog Price
// for its key, or the design price passed in (the shop's own reads by default).
export function linePrice(l: KeyedLine, custom: Prices = designPrices.prices) {
  let key = lineKey(l);
  return { key, price: STRIPE_PRICES[key] ?? custom[key] };
}

// A cart line and the saved SignDesign record it was made from, as far as
// pricing reads them. Every field that changes the sign that gets made.
export interface PricedDesignLine extends KeyedLine {
  title?: string;
  tactile?: string[];
  visual?: string[];
  pictogram?: string | null;
  widthIn?: number;
  heightIn?: number;
  backingColor?: string;
  raisedColor?: string;
  inlayColor?: string;
  source?: string;
  paramValues?: string;
  logoSvg?: string | null;
  logoMode?: string | null;
  logoSize?: string | null;
  logoColor?: string | null;
}
export interface DesignRecord {
  designId?: string;
  revision?: number;
  priceRevision?: number;
  priceId?: string;
  priceCents?: number;
  tactileText?: string;
  visualText?: string;
  pictogram?: string | null;
  widthIn?: number;
  heightIn?: number;
  backingColor?: string;
  raisedColor?: string;
  inlayColor?: string;
  source?: string;
  paramValues?: string;
  logoSvg?: string | null;
  logoMode?: string | null;
  logoSize?: string | null;
  logoColor?: string | null;
}

const text = (v: unknown) => (v == null ? '' : String(v));

// Whether a cart line is the design as saved: the sign the shop makes from
// the line is the one staff priced.
function sameDesign(l: PricedDesignLine, d: DesignRecord) {
  return (
    l.widthIn === d.widthIn &&
    l.heightIn === d.heightIn &&
    (l.tactile ?? []).join('\n') === text(d.tactileText) &&
    (l.visual ?? []).join('\n') === text(d.visualText) &&
    (
      [
        'pictogram',
        'backingColor',
        'raisedColor',
        'inlayColor',
        'source',
        'paramValues',
        'logoSvg',
        'logoMode',
        'logoSize',
        'logoColor',
      ] as const
    ).every((k) => text(l[k]) === text(d[k]))
  );
}

// The custom designs' prices as staff saved them, by each line's lookup key:
// a price applies only while the design is still at the revision staff priced
// (saveDesign moves the revision on any change) and the line is that design
// as saved. Returns the prices, and the first line that has none. The one
// pricing rule for custom designs: checkout (SignCart's computed Stripe
// lines) and the back office both read it.
export function savedDesignPrices(
  items: PricedDesignLine[],
  designs: (DesignRecord | null | undefined)[],
): { prices: Prices; problem: string } {
  let prices: Prices = {};
  let problem = '';
  for (let l of items) {
    let key = lineKey(l);
    if (!isDesignKey(key)) continue;
    let d = designs.find(
      (x) =>
        x?.designId === l.designId &&
        x!.priceRevision != null &&
        x!.priceRevision === x!.revision &&
        x!.priceId &&
        Number(x!.priceCents) > 0 &&
        sameDesign(l, x!),
    );
    if (d) prices[key] = { id: d.priceId!, amount: Number(d.priceCents) };
    else problem ||= `“${l.title ?? 'A sign'}” needs a price from us first.`;
  }
  return { prices, problem };
}

// self-check: priced as saved; edited after pricing; line differs from the record; no record
{
  let line: PricedDesignLine = {
    designId: 'd-t',
    designRevision: 2,
    variantSku: 'TCT-NONE',
    widthIn: 6,
    heightIn: 6,
    tactile: ['ROOM'],
    source: 's',
  };
  let rec: DesignRecord = {
    designId: 'd-t',
    revision: 2,
    priceRevision: 2,
    priceId: 'price_t',
    priceCents: 900,
    widthIn: 6,
    heightIn: 6,
    tactileText: 'ROOM',
    source: 's',
  };
  let key = lineKey(line);
  console.assert(
    savedDesignPrices([line], [rec]).prices[key]?.id === 'price_t',
    'savedDesignPrices: priced',
  );
  console.assert(
    !savedDesignPrices([line], [{ ...rec, revision: 3 }]).prices[key],
    'savedDesignPrices: edited after pricing',
  );
  console.assert(
    !savedDesignPrices([{ ...line, widthIn: 12 }], [rec]).prices[key],
    'savedDesignPrices: line differs',
  );
  console.assert(
    savedDesignPrices([line], []).problem !== '',
    'savedDesignPrices: no record',
  );
}

class DesignPrices {
  @tracked prices: Record<string, DesignPrice> = {};

  // A priced design is kept; one not priced yet is asked again on the next call.
  async load(key: string): Promise<DesignPrice | undefined> {
    if (this.prices[key]) return this.prices[key];
    let response = await globalThis.fetch(
      `${SUBMISSIONS_REALM}DesignPrice/${encodeURIComponent(key)}`,
      {
        headers: { Accept: 'application/vnd.card+json' },
      },
    );
    if (!response.ok) return undefined;
    let a = (await response.json())?.data?.attributes ?? {};
    let amount = Number(a.amountCents);
    if (
      a.lookupKey !== key ||
      typeof a.priceId !== 'string' ||
      !a.priceId ||
      !(amount > 0)
    )
      return undefined;
    let price = { id: a.priceId, amount, reason: String(a.reason ?? '') };
    this.prices = { ...this.prices, [key]: price };
    return price;
  }

  // Reads the price of every custom line in a cart; an unreadable one stays unpriced.
  async ensure(lines: KeyedLine[]) {
    let keys = [...new Set(lines.map(lineKey).filter(isDesignKey))];
    await Promise.all(keys.map((k) => this.load(k).catch(() => undefined)));
  }
}

export const designPrices = new DesignPrices();

// Older prices saved this generic line in place of a reason; it explains nothing, so it is never shown.
const NO_REASON = 'Priced by our team for this size and design.';

// How a confirmed price compares with the estimate, in the shopper's words:
// `line` states the difference (or that there is none), `reason` is the
// staff's reason when one was saved and the price differs.
export function priceComparison(
  confirmedCents: number,
  estimateCents: number | undefined,
  savedReason = '',
) {
  let reason = savedReason.trim() === NO_REASON ? '' : savedReason.trim();
  if (!estimateCents) return { line: 'Set by our team.', reason };
  let gap = confirmedCents - estimateCents;
  if (gap === 0) return { line: 'Same as our estimate.', reason: '' };
  let how = gap > 0 ? 'more' : 'less';
  return {
    line: `${dollars(Math.abs(gap))} ${how} than our estimate of ${dollars(estimateCents)}.`,
    reason,
  };
}

// self-check: equal, higher with reason, higher without (older record), lower
{
  let eq = priceComparison(1500, 1500, 'anything');
  console.assert(
    eq.line === 'Same as our estimate.' && eq.reason === '',
    'priceComparison: equal',
  );
  let up = priceComparison(
    2000,
    1500,
    'The logo adds a third colour and extra print time.',
  );
  console.assert(
    up.line === '$5 more than our estimate of $15.' &&
      up.reason.startsWith('The logo'),
    'priceComparison: higher with reason',
  );
  let old = priceComparison(2000, 1500, NO_REASON);
  console.assert(
    old.line === '$5 more than our estimate of $15.' && old.reason === '',
    'priceComparison: higher, older record',
  );
  let down = priceComparison(1200, 1500, '');
  console.assert(
    down.line === '$3 less than our estimate of $15.' && down.reason === '',
    'priceComparison: lower',
  );
}
