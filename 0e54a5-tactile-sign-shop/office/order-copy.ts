// The Order's copy of a paid cart: plain values only, so a later change to
// the cart, a design or a price never changes the order. No imports, so the
// self-check runs it outside the realm.

export interface PaidCheckout {
  session: string;
  chargedCents: number;
  currency: string;
}

const textOf = (v: unknown) => (Array.isArray(v) ? v.join('\n') : '');

// One cart line as the order keeps it, with a picture that renders without the design.
export function orderLineFrom(l: any, picture: string, stripePriceId = '') {
  return {
    lineId: String(l.id ?? ''),
    sign: l.title ?? '',
    sku: l.designSku || l.variantSku || l.sku || '',
    designUrl: l.designUrl ?? '',
    designRevision: l.designRevision ?? null,
    qty: Number(l.qty) || 0,
    unitCents: Number(l.priceCents) || 100,
    sizeLabel:
      l.variantLabel || (l.widthIn ? `${l.widthIn} × ${l.heightIn} in` : ''),
    widthIn: l.widthIn ?? null,
    heightIn: l.heightIn ?? null,
    backingColor: l.backingColor ?? '',
    raisedColor: l.raisedColor ?? '',
    inlayColor: l.inlayColor ?? '',
    pictogram: l.pictogram ?? '',
    mounting: l.mounting ?? '',
    location: l.location ?? '',
    tactileText: textOf(l.tactile),
    visualText: textOf(l.visual),
    braille: l.braille ?? '',
    paramValues: l.paramValues ?? '',
    logoSvg: l.logoSvg ?? '',
    addOns: JSON.stringify({
      mounting: l.mounting ?? null,
      location: l.location ?? null,
      logoMode: l.logoMode ?? null,
      logoSize: l.logoSize ?? null,
      logoColor: l.logoColor ?? null,
      layout: l.layoutValues ?? null,
    }),
    stripePriceId,
    picture,
    verdict: '',
    comment: '',
  };
}

// The order's own values (lines and the account link are added by the caller).
export function orderFieldsFrom(
  cart: any,
  paid: PaidCheckout,
  breakdown: object,
  now: Date,
  orderKey: string,
) {
  let stamp = now.toISOString();
  let tail = String(cart.id ?? '')
    .split('/')
    .pop()!
    .slice(0, 4)
    .toUpperCase();
  return {
    orderNumber: `T-${stamp.slice(2, 10).replace(/-/g, '')}-${tail}`,
    createdAt: stamp,
    cartId: cart.id,
    stripeSession: paid.session,
    amountPaidCents: paid.chargedCents,
    currency: paid.currency || 'usd',
    checkoutJson: JSON.stringify(breakdown),
    buyerEmail: cart.contactEmail ?? '',
    company: cart.company ?? '',
    neededBy: cart.neededBy ?? '',
    notes: cart.notes ?? '',
    address: shipToText(cart),
    status: 'paid',
    orderKey,
  };
}

// The cart's ship-to as the order and the back office print it: recipient, street lines, then "City, ST 12345".
export function shipToText(cart: any) {
  let a = cart?.shipTo ?? {};
  let place = [a.city, [a.state, a.postalCode].filter(Boolean).join(' ')]
    .filter(Boolean)
    .join(', ');
  return [cart?.shipName, a.addressLine1, a.addressLine2, place]
    .map((x) => String(x ?? '').trim())
    .filter(Boolean)
    .join('\n');
}

// Whether Stripe's own line items carry the rush fee (for a cart that never saved its breakdown).
export function stripeHasRush(
  session: any,
  rushPriceId: string,
  rushKey: string,
) {
  return ((session?.line_items?.data ?? []) as any[]).some(
    (li) => li?.price?.id === rushPriceId || li?.price?.lookup_key === rushKey,
  );
}
