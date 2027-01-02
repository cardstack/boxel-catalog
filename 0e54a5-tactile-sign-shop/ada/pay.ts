// Paying for a cart through Stripe Checkout, one flow for every page that
// sells: the product page's cart and the checkout page. Each page hands in
// how it calls AdaSign's `startCheckout` / `confirmCheckout` operations.

import { OperationsError } from '@cardstack/base/operations';
import type { cart } from './cart';
import {
  MOUNTING_CENTS,
  RUSH_CENTS,
  RUSH_KEY,
  mountingKey,
  dollars,
} from './pricing';
import { STRIPE_PRICES } from './stripe-prices';
import {
  designPrices,
  linePrice,
  lineKey,
  isDesignKey,
  type Prices,
} from './design-prices';
import { checkStillSold } from './templates';

type Cart = typeof cart;

export type PayState =
  | 'idle'
  | 'starting'
  | 'confirming'
  | 'paid'
  | 'unpaid'
  | 'failed';
export type CallOperation = (
  name: string,
  payload: Record<string, unknown>,
) => Promise<any>;

type PricedLine = {
  qty?: number;
  variantSku?: string;
  mounting?: string;
  priceCents?: number;
  designId?: string;
  designRevision?: number;
};

// What an order costs, the way checkout totals it and Stripe charges it: the
// signs, plus mounting, plus rush. Signs are at their
// Stripe Price (a custom design's from `custom`) unless `signsCents` is
// passed in (the back office's own pricing). The cart saves this at checkout
// so a paid order keeps it.
export function checkoutBreakdown(
  lines: PricedLine[],
  rush = false,
  signsCents?: number,
  custom: Prices = designPrices.prices,
) {
  let count = lines.reduce((n, l) => n + (Number(l.qty) || 0), 0);
  let signs =
    signsCents ??
    lines.reduce(
      (n, l) =>
        n +
        (Number(l.qty) || 0) *
          (linePrice(l, custom).price?.amount ?? (Number(l.priceCents) || 0)),
      0,
    );
  let byType = new Map<string, number>();
  for (let l of lines) {
    if (MOUNTING_CENTS[l.mounting ?? ''] !== undefined)
      byType.set(
        l.mounting!,
        (byType.get(l.mounting!) ?? 0) + (Number(l.qty) || 0),
      );
  }
  let mounting = [...byType].map(([type, qty]) => ({
    type,
    qty,
    cents: qty * MOUNTING_CENTS[type],
  }));
  let mountingCents = mounting.reduce((n, m) => n + m.cents, 0);
  let rushCents = rush ? (RUSH_CENTS ?? 0) : 0;
  return {
    count,
    signsCents: signs,
    mounting,
    mountingCents,
    rush,
    rushCents,
    totalCents: signs + mountingCents + rushCents,
  };
}
export type CheckoutBreakdown = ReturnType<typeof checkoutBreakdown> & {
  session?: string;
  savedAt?: string;
};

export function orderCents(
  signsCents: number,
  lines: PricedLine[],
  rush = false,
) {
  return checkoutBreakdown(lines, rush, signsCents).totalCents;
}

// A saved breakdown (SignCart / Order `checkoutJson`), or null for a cart
// paid before checkout saved one.
export function savedBreakdown(
  json: string | null | undefined,
): CheckoutBreakdown | null {
  try {
    let b = JSON.parse(json || 'null');
    return b && typeof b.totalCents === 'number' ? b : null;
  } catch {
    return null;
  }
}

// A cart's breakdown: the one saved at checkout, or, on a cart without one,
// what its saved lines come to (signs, mounting) with rush unknown.
export function cartBreakdown(
  itemsJson: string | null | undefined,
  checkoutJson: string | null | undefined,
  custom?: Prices,
) {
  let saved = savedBreakdown(checkoutJson);
  if (saved) return { breakdown: saved, recorded: true };
  let lines: PricedLine[] = [];
  try {
    let parsed = JSON.parse(itemsJson || '[]');
    if (Array.isArray(parsed)) lines = parsed;
  } catch {
    // unreadable lines: nothing to total
  }
  return {
    breakdown: checkoutBreakdown(
      lines,
      false,
      undefined,
      custom,
    ) as CheckoutBreakdown,
    recorded: false,
  };
}

// The breakdown as the back office lists it; `recorded` false when rush wasn't saved.

export function breakdownFacts(b: CheckoutBreakdown, recorded = true) {
  return [
    {
      key: 'Signs',
      value: `${b.count === 1 ? '1 sign' : `${b.count} signs`} · ${dollars(b.signsCents)}`,
    },
    ...b.mounting.map((m) => ({
      key: 'Mounting',
      value: `${m.type} × ${m.qty} · ${dollars(m.cents)}`,
    })),
    {
      key: 'Rush',
      value: !recorded
        ? 'Not recorded'
        : b.rush
          ? `Yes · ${dollars(b.rushCents)}`
          : 'No',
    },
    {
      key: 'Total due',
      value: recorded
        ? dollars(b.totalCents)
        : `${dollars(b.totalCents)} before any rush`,
    },
  ];
}

export function payErrorText(err: any) {
  return err instanceof OperationsError
    ? (err.detail ?? err.message)
    : String(err?.message ?? err);
}

// shortcut: guesses test keys from the host (staging or a local server), not from Stripe; read `livemode` once a production site takes payments.
export function onTestKeys() {
  let host = globalThis.location?.hostname ?? '';
  return host.includes('staging') || host.includes('localhost');
}

// The Stripe session this page was sent back with, if any.
export function returnedSession() {
  return new URLSearchParams(globalThis.location?.search ?? '').get('checkout');
}

// Stripe's own limit on line items in one checkout session (sign SKUs,
// mounting and rush, each its own line).
export const STRIPE_LINES_MAX = 100;

// The cart as Stripe lines: each lookup key with its quantity.
export function checkoutLines(lines: PricedLine[], rush = false) {
  let qty = new Map<string, number>();
  let add = (key: string, n: number) =>
    n > 0 && qty.set(key, (qty.get(key) ?? 0) + n);
  for (let l of lines) {
    let n = Number(l.qty) || 0;
    add(lineKey(l), n);
    if (MOUNTING_CENTS[l.mounting ?? ''] !== undefined)
      add(mountingKey(l.mounting!), n);
  }
  if (rush && RUSH_CENTS !== undefined) add(RUSH_KEY, 1);
  return [...qty].map(([key, n]) => ({ key, qty: n }));
}

// A custom design the shop can't sell yet: staff haven't priced it, or it changed since they did.
const CUSTOM_UNPRICED = (n: number) =>
  `Ask us to price ${n === 1 ? 'this design' : 'these designs'} first. ${n === 1 ? 'One sign in your cart is' : `${n} signs in your cart are`} custom: open ${n === 1 ? 'it' : 'each one'} and press “Ask us to confirm the price”, or remove ${n === 1 ? 'it' : 'them'}.`;

export const TOO_MANY_FOR_STRIPE = `This order has more than ${STRIPE_LINES_MAX} different items, more than online checkout takes. Split it into two orders, or ask us for an invoice.`;

// Stripe's reason a checkout didn't start, when it's one a shopper can act
// on; any other answer gets a general line, so nothing about the shop's
// account or key reaches the page.
function stripeReason(
  error: { type?: string; code?: string; message?: string } | undefined,
) {
  let shopperFacing = ['amount_too_small', 'amount_too_large'];
  if (
    error?.message &&
    error.type === 'invalid_request_error' &&
    shopperFacing.includes(error.code ?? '')
  ) {
    return `Stripe couldn’t start the checkout: ${error.message}`;
  }
  return 'Checkout couldn’t start. Try again in a moment, or ask us to send an invoice.';
}

// The lookup keys this cart needs that have no Stripe Price yet.
export function missingPrices(
  lines: PricedLine[],
  rush = false,
  custom: Prices = designPrices.prices,
) {
  return checkoutLines(lines, rush)
    .map((l) => l.key)
    .filter((k) => !(STRIPE_PRICES[k] ?? custom[k]));
}

// What SignCart's startCheckout sends Stripe, built where the cart is
// indexed: each lookup key at the shop's Price, a custom design at the price
// staff saved on its record (`custom`, from savedDesignPrices). No line items at all when a key has no Price or there are too
// many, so Stripe refuses the checkout rather than charging part of it.
export function stripeCheckout(
  lines: PricedLine[],
  rush = false,
  custom: Prices = {},
) {
  let keyed = checkoutLines(lines, rush);
  let priceOf = (key: string) => STRIPE_PRICES[key] ?? custom[key];
  let ok =
    keyed.length > 0 &&
    keyed.length <= STRIPE_LINES_MAX &&
    keyed.every((l) => priceOf(l.key));
  return {
    lines: ok
      ? keyed.map((l) => ({ price: priceOf(l.key).id, quantity: l.qty }))
      : [],
  };
}

// self-check: priced lines; an unpriced custom line or an empty cart sends nothing
{
  // fixture prices: a fresh install has no Stripe Prices yet
  let sku = 'TCT-SELF-CHECK';
  let price = { id: 'price_self_check', amount: 1000 };
  let shop: Prices = { [sku]: price };
  let ok = stripeCheckout([{ variantSku: sku, qty: 25 }], false, shop);
  console.assert(
    ok.lines.length === 1 &&
      ok.lines[0].price === price.id &&
      ok.lines[0].quantity === 25,
    'stripeCheckout: priced line',
  );
  let custom = {
    variantSku: 'TCT-NONE',
    designId: 'd-x',
    designRevision: 9,
    qty: 1,
  };
  console.assert(
    stripeCheckout([{ variantSku: sku, qty: 1 }, custom], false, shop).lines
      .length === 0,
    'stripeCheckout: unpriced design refused',
  );
  let priced = stripeCheckout([custom], false, {
    [lineKey(custom)]: { id: 'price_x', amount: 900 },
  });
  console.assert(
    priced.lines[0]?.price === 'price_x',
    'stripeCheckout: staff price',
  );
  console.assert(
    stripeCheckout([]).lines.length === 0,
    'stripeCheckout: empty cart',
  );
  let twelve = Array.from({ length: 12 }, (_, i) => `${sku}-${i}`);
  let twelvePrices: Prices = Object.fromEntries(twelve.map((k) => [k, price]));
  console.assert(
    stripeCheckout(
      twelve.map((k) => ({ variantSku: k, qty: 1 })),
      false,
      twelvePrices,
    ).lines.length === twelve.length,
    "stripeCheckout: no cap below Stripe's",
  );
}

// Why a cart can't be paid yet, for the keys missingPrices found; the shop's
// lookup keys stay off the page.
export function missingPriceText(missing: string[]) {
  let custom = missing.filter(
    (k) => !STRIPE_PRICES[k] && !k.startsWith('TCT-ADD-'),
  ).length;
  if (custom) return CUSTOM_UNPRICED(custom);
  return 'Mounting or rush isn’t on sale online yet. Pick another option, or ask us for a quote.';
}

// Refuses a size the published shop no longer sells (checkStillSold), then
// saves the cart, links it to its custom designs' records and saves the
// breakdown (which carries rush), then asks the shop to open a Stripe
// checkout for it: the shop builds the lines from the saved
// cart (stripeCheckout), never from this browser. Stripe sends the shopper
// back with `?checkout=<session>`.
export async function startPayment(shop: Cart, rush = false) {
  let unsold = await checkStillSold(shop.lines);
  if (unsold) throw new Error(unsold);
  await designPrices.ensure(shop.lines);
  let lines = checkoutLines(shop.lines, rush);
  let missing = missingPrices(shop.lines, rush);
  if (missing.length) throw new Error(missingPriceText(missing));
  if (lines.length > STRIPE_LINES_MAX) throw new Error(TOO_MANY_FOR_STRIPE);
  await shop.flush();
  let breakdown = checkoutBreakdown(shop.lines, rush);
  try {
    await shop.linkDesigns();
    await shop.recordCheckout({
      ...breakdown,
      savedAt: new Date().toISOString(),
    });
  } catch {
    throw new Error(stripeReason(undefined));
  }
  // the shop prices the cart as it last indexed it, and the breakdown saved a
  // moment ago (rush) may not be indexed yet: ask again for a few seconds
  let response: any;
  for (let tries = 0; tries < 4; tries++) {
    if (tries) await new Promise((r) => setTimeout(r, 1500));
    response = await shop.startCheckout();
    if (
      response?.status !== 200 ||
      Number(response.body?.amount_total) === breakdown.totalCents
    )
      break;
  }
  let url = response?.body?.url;
  if (response?.status !== 200 || typeof url !== 'string') {
    // the shop sent no lines: a custom design its record doesn't price (the other reasons were checked above)
    let noLines =
      response?.body?.error?.type === 'invalid_request_error' &&
      String(response.body.error.message ?? '').includes('line_items');
    let unpriced = noLines ? lines.filter((l) => isDesignKey(l.key)).length : 0;
    throw new Error(
      unpriced
        ? CUSTOM_UNPRICED(unpriced)
        : stripeReason(response?.body?.error),
    );
  }
  // the shop charges the cart as it last indexed it; one still saving comes to a different total, so don't send the shopper to it
  if (Number(response.body.amount_total) !== breakdown.totalCents) {
    throw new Error(
      'We’re still updating your total. Try again in a few seconds.',
    );
  }
  // the back office checks Stripe's charge against this; a failed save leaves the cart on the older check, never blocks paying
  await shop
    .recordCheckout({
      ...breakdown,
      session: String(response.body.id ?? ''),
      savedAt: new Date().toISOString(),
    })
    .catch(() => {});
  globalThis.location.assign(url);
}

// Back from Stripe: asks Stripe whether this checkout, for this cart, was
// paid with at least `minCents`, and marks the cart paid if it was.
export async function confirmPayment(
  call: CallOperation,
  shop: Cart,
  sessionId: string,
  minCents: number,
): Promise<{ state: PayState; error: string }> {
  try {
    let response = await call('confirmCheckout', { sessionId });
    let session = response?.body ?? {};
    let paid = response?.status === 200 && session.payment_status === 'paid';
    let ours =
      session.client_reference_id &&
      session.client_reference_id === shop.reference;
    let covers = Number(session.amount_total) >= minCents;
    if (paid && ours && covers) {
      shop.markPaid(sessionId, Number(session.amount_total) || undefined);
      return { state: 'paid', error: '' };
    }
    if (!paid) return { state: 'unpaid', error: '' };
    return {
      state: 'failed',
      error: ours
        ? 'That payment didn’t cover every sign in your cart.'
        : 'That payment was for a different cart.',
    };
  } catch (err: any) {
    return { state: 'failed', error: payErrorText(err) };
  } finally {
    try {
      let url = new URL(globalThis.location.href);
      url.searchParams.delete('checkout');
      globalThis.history?.replaceState(globalThis.history.state, '', url.href);
    } catch {
      // leave the address as it is
    }
  }
}
