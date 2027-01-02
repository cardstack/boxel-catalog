// The cleanup rule for abandoned carts and unused designs. Pure: it reads the
// records it is given and a "now", and says which ones match and why. The
// Clean up page (cleanup.gts) shows its answer and removes only what it names.

export const CLEANUP_DAYS = 14;
const DAY_MS = 24 * 60 * 60 * 1000;

export interface RuleCart {
  id: string;
  itemsJson?: string | null;
  itemCount?: number | null;
  stripeSession?: string | null;
  paymentCheck?: string | null;
  createdAt?: string | null;
  savedAt?: string | null;
}
export interface RuleDesign {
  id: string;
  designId?: string | null;
  revision?: number | null;
  accountKey?: string | null;
  priceId?: string | null;
  priceCents?: number | null;
  removedAt?: string | null;
  deleteNow?: string | null;
  createdAt?: string | null;
  savedAt?: string | null;
}
export interface RuleOrder {
  stripeSession?: string | null;
  lines?: { designUrl?: string | null }[] | null;
}
export interface RulePrice {
  lookupKey?: string | null;
  designId?: string | null;
}
export interface Match {
  id: string;
  lastChange: string;
  reason: string;
}
export interface CleanupPlan {
  carts: Match[];
  designs: (Match & { priceKeys: string[] })[];
}

const time = (iso?: string | null) => {
  let t = iso ? Date.parse(iso) : NaN;
  return Number.isNaN(t) ? undefined : t;
};
const lastChangeOf = (r: {
  savedAt?: string | null;
  createdAt?: string | null;
}) => r.savedAt || r.createdAt || '';
const bare = (url?: string | null) => String(url ?? '').replace(/\.json$/, '');

function items(c: RuleCart): { designId?: string; priceCents?: number }[] {
  try {
    let list = JSON.parse(c.itemsJson || '[]');
    return Array.isArray(list) ? list : [];
  } catch {
    // shortcut: unreadable lines count as a full cart, so it is never taken for empty
    return [{}];
  }
}

// paid, checked by staff, or made into an order: never removed
const isPaid = (c: RuleCart, orderSessions: Set<string>) =>
  Boolean(c.stripeSession) ||
  Boolean(c.paymentCheck) ||
  orderSessions.has(String(c.stripeSession ?? ''));

export function cleanupPlan(
  input: {
    carts: RuleCart[];
    designs: RuleDesign[];
    orders: RuleOrder[];
    prices?: RulePrice[];
  },
  now: number,
): CleanupPlan {
  let limit = CLEANUP_DAYS * DAY_MS;
  let orderSessions = new Set(
    input.orders.map((o) => String(o.stripeSession ?? '')).filter(Boolean),
  );
  let ordered = new Set(
    input.orders
      .flatMap((o) => (o.lines ?? []).map((l) => bare(l.designUrl)))
      .filter(Boolean),
  );

  let carts: Match[] = [];
  let kept: RuleCart[] = [];
  for (let c of input.carts) {
    let list = items(c);
    let empty = !list.length && !Number(c.itemCount);
    let changed = time(lastChangeOf(c));
    let created = time(c.createdAt) ?? changed;
    let reason = '';
    if (!isPaid(c, orderSessions)) {
      if (empty && created !== undefined && now - created >= DAY_MS)
        reason = 'Empty for over a day';
      else if (changed !== undefined && now - changed >= limit)
        reason = `Unpaid, not changed for ${CLEANUP_DAYS} days`;
    }
    if (reason) carts.push({ id: c.id, lastChange: lastChangeOf(c), reason });
    else kept.push(c);
  }
  // designs in a cart that stays (open or paid); a design with its own price is kept while any cart holds it
  let ids = (list: RuleCart[]) =>
    new Set(
      list
        .flatMap((c) => items(c).map((i) => String(i.designId ?? '')))
        .filter(Boolean),
    );
  let inKeptCart = ids(kept);
  let inAnyCart = ids(input.carts);

  let designs: CleanupPlan['designs'] = [];
  for (let d of input.designs) {
    let key = String(d.designId ?? '');
    if (ordered.has(bare(d.id))) continue;
    if (key && (inKeptCart.has(key) || (d.priceId && inAnyCart.has(key))))
      continue;
    if (d.accountKey) continue;
    let changed = time(lastChangeOf(d));
    let removed = time(d.removedAt);
    let reason = '';
    if (d.deleteNow) reason = 'Shopper chose Delete forever';
    else if (removed !== undefined)
      reason =
        now - removed >= limit
          ? `In Recently removed for ${CLEANUP_DAYS} days`
          : '';
    else if (changed !== undefined && now - changed >= limit)
      reason = `In no open cart or order, not changed for ${CLEANUP_DAYS} days`;
    if (!reason) continue;
    let priceKeys = (input.prices ?? [])
      .filter((p) => key && p.designId === key && p.lookupKey)
      .map((p) => String(p.lookupKey));
    designs.push({ id: d.id, lastChange: lastChangeOf(d), reason, priceKeys });
  }
  return { carts, designs };
}

// Assert-style self-check: protected records never match, abandoned ones do.
export function cleanupSelfCheck(): true {
  let now = Date.parse('2026-11-20T00:00:00Z');
  let old = new Date(now - (CLEANUP_DAYS + 1) * DAY_MS).toISOString();
  let twoDays = new Date(now - 2 * DAY_MS).toISOString();
  let fresh = new Date(now - 60 * 1000).toISOString();
  let line = (designId: string) => JSON.stringify([{ designId }]);
  let plan = cleanupPlan(
    {
      carts: [
        {
          id: 'c-stale',
          itemsJson: line('d-in-stale'),
          itemCount: 1,
          savedAt: old,
        },
        {
          id: 'c-empty',
          itemsJson: '[]',
          itemCount: 0,
          createdAt: twoDays,
          savedAt: twoDays,
        },
        { id: 'c-empty-new', itemsJson: '[]', itemCount: 0, createdAt: fresh },
        {
          id: 'c-open',
          itemsJson: line('d-in-open'),
          itemCount: 1,
          savedAt: fresh,
        },
        {
          id: 'c-paid',
          itemsJson: line('d-in-paid'),
          itemCount: 1,
          stripeSession: 'cs_x',
          savedAt: old,
        },
        {
          id: 'c-ordered',
          itemsJson: '[]',
          itemCount: 0,
          paymentCheck: 'ordered',
          createdAt: old,
        },
        {
          id: 'c-priced',
          itemsJson: line('d-priced'),
          itemCount: 1,
          savedAt: old,
        },
      ],
      designs: [
        { id: 'r/SignDesign/a', designId: 'd-abandoned', savedAt: old },
        { id: 'r/SignDesign/b', designId: 'd-in-stale', savedAt: old },
        { id: 'r/SignDesign/c', designId: 'd-in-open', savedAt: old },
        { id: 'r/SignDesign/d', designId: 'd-in-paid', savedAt: old },
        { id: 'r/SignDesign/e', designId: 'd-ordered', savedAt: old },
        {
          id: 'r/SignDesign/f',
          designId: 'd-account',
          accountKey: 'k',
          savedAt: old,
        },
        {
          id: 'r/SignDesign/g',
          designId: 'd-trash-new',
          removedAt: fresh,
          savedAt: old,
        },
        {
          id: 'r/SignDesign/h',
          designId: 'd-trash-old',
          removedAt: old,
          savedAt: old,
        },
        {
          id: 'r/SignDesign/i',
          designId: 'd-forever',
          deleteNow: fresh,
          savedAt: fresh,
        },
        { id: 'r/SignDesign/j', designId: 'd-fresh', savedAt: fresh },
        {
          id: 'r/SignDesign/k',
          designId: 'd-priced',
          priceId: 'price_x',
          savedAt: old,
        },
        {
          id: 'r/SignDesign/l',
          designId: 'd-account-forever',
          accountKey: 'k',
          deleteNow: fresh,
        },
      ],
      orders: [
        {
          stripeSession: 'cs_x',
          lines: [{ designUrl: 'r/SignDesign/e.json' }],
        },
      ],
      prices: [{ lookupKey: 'design-d-abandoned-r1', designId: 'd-abandoned' }],
    },
    now,
  );
  let matched = (l: Match[]) =>
    l
      .map((m) => m.id)
      .sort()
      .join(',');
  let expect = (actual: string, wanted: string, what: string) => {
    if (actual !== wanted)
      throw new Error(
        `cleanup self-check: ${what} were ${actual}, expected ${wanted}`,
      );
  };
  expect(matched(plan.carts), 'c-empty,c-priced,c-stale', 'carts');
  expect(
    matched(plan.designs),
    'r/SignDesign/a,r/SignDesign/b,r/SignDesign/h,r/SignDesign/i',
    'designs',
  );
  expect(
    plan.designs.find((d) => d.id === 'r/SignDesign/a')!.priceKeys.join(),
    'design-d-abandoned-r1',
    'price keys',
  );
  // orders, account records and brand kits are not inputs, so the rule cannot name them
  return true;
}
