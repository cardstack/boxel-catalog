// What a sign costs: the filament it takes, times three, rounded up to the
// next dollar. Filament is the plate, the raised parts on top of it, and the
// waste a multi-color print purges each time the printer changes color.
//
// The numbers are the shop's, in one place:
//   Bambu Lab PLA Matte, about $25 a kilogram with shipping
//   PLA weighs 1.24 g per cubic centimeter
//   each extra color purges about 4 g (flush and prime on the AMS)

import type { SignLayout } from './layout';
import type { SignValues } from './templates';
import { STRIPE_PRICES } from './stripe-prices';

export const FILAMENT_PER_KG = 25;
export const DENSITY = 1.24;
export const PURGE_GRAMS_PER_EXTRA_COLOR = 4;
export const MARKUP = 3;
const PLATE_MM = 3.2;
const IN = 25.4;

export interface SignPrice {
  grams: number;
  colors: number;
  materialCost: number;
  priceCents: number;
}

function price(grams: number, colors: number): SignPrice {
  let total = grams + Math.max(0, colors - 1) * PURGE_GRAMS_PER_EXTRA_COLOR;
  let materialCost = (total / 1000) * FILAMENT_PER_KG;
  return {
    grams: Math.round(total),
    colors,
    materialCost: Math.round(materialCost * 100) / 100,
    priceCents: Math.max(1, Math.ceil(materialCost * MARKUP)) * 100,
  };
}

// The colors a built sign really prints with.
export function colorsUsed(values: SignValues, layout: SignLayout) {
  let used = new Set<string>([values.backingColor.toLowerCase()]);
  let raised =
    layout.tactile.glyphs.length ||
    layout.braille.dots.length ||
    layout.pictogram ||
    layout.border;
  if (raised) used.add(values.raisedColor.toLowerCase());
  if (layout.visual.glyphs.length || layout.accents.length)
    used.add(values.inlayColor.toLowerCase());
  if (layout.logo)
    used.add(String(values.logoColor ?? values.inlayColor).toLowerCase());
  return used.size;
}

// Exact enough for a quote: the plate, plus the raised letters, symbol,
// frame and Braille at the depth they stand up.
export function priceForLayout(
  values: SignValues,
  layout: SignLayout,
): SignPrice {
  let plate =
    layout.width * layout.height * (values.plateThicknessMm || PLATE_MM);
  let depth = values.raisedDepthMm || 1;
  let letters =
    layout.tactile.lines.reduce(
      (sum, l) => sum + l.width * layout.tactile.capHeight * 0.35,
      0,
    ) * depth;
  let symbol = layout.pictogram ? layout.pictogram.size ** 2 * 0.3 * depth : 0;
  let frame = layout.border
    ? 2 * (layout.width + layout.height) * layout.border.width * depth
    : 0;
  let dots = layout.braille.dots.length * 1.2;
  let grams = ((plate + letters + symbol + frame + dots) / 1000) * DENSITY;
  return price(grams, colorsUsed(values, layout));
}

// For a catalog tile, before a sign is built: the plate at this size in a
// typical two-color print.
export function estimatePrice(
  widthIn: number,
  heightIn: number,
  colors = 2,
): SignPrice {
  let grams = ((widthIn * IN * heightIn * IN * PLATE_MM) / 1000) * DENSITY;
  return price(grams, colors);
}

export function dollars(cents: number) {
  return `$${(cents / 100).toFixed(cents % 100 ? 2 : 0)}`;
}

// Stripe lookup keys: a sign's is its variant SKU; the add-ons' are these.
export const RUSH_KEY = 'TCT-ADD-RUSH';
export function mountingKey(mounting: string) {
  return `TCT-ADD-MOUNT-${mounting.toUpperCase().replace(/[^A-Z0-9]+/g, '-')}`;
}

// What the shop charges for a lookup key: its Stripe Price once the Stripe
// desk has made one, so every page shows what Stripe charges.
export function shopCents(key: string, fallback: number) {
  return STRIPE_PRICES[key]?.amount ?? fallback;
}

// Add-ons, priced only by their Stripe Price, which the shop owner sets in
// the back office Stripe desk. An add-on with no Price isn't offered.
export const MOUNTINGS = ['Tape', 'Screws', 'Glass tape'];
export const MOUNTING_CENTS: Record<string, number> = Object.fromEntries(
  MOUNTINGS.flatMap((m) => {
    let amount = STRIPE_PRICES[mountingKey(m)]?.amount;
    return amount === undefined ? [] : [[m, amount]];
  }),
);
export const RUSH_CENTS: number | undefined = STRIPE_PRICES[RUSH_KEY]?.amount;
export const RUSH_DAYS = 4;
