/* global realm */
// Once a day, removes what the back office's Clean up page would name
// (cleanup-rule.ts): carts empty for a day, carts unpaid and unchanged for
// CLEANUP_DAYS, and designs nothing holds any more. On top of the page's rule,
// a cart that went to Stripe checkout and sat CLEANUP_DAYS is removed when
// Stripe says that checkout expired unpaid. Never removed: paid, checked or
// ordered carts, designs in an account, ordered designs, and designs with a
// Stripe Price (staff remove those on the Clean up page and archive the Price).

realm.progress.plan([
  'Read records',
  'Ask Stripe about old checkouts',
  'Remove',
]);

const CLEANUP_DAYS = 14;
const DAY_MS = 24 * 60 * 60 * 1000;
// stay under the card's caps; what's left goes in tomorrow's run
const MAX_STRIPE_CHECKS = 30;
const MAX_REMOVALS = 150;

const base = realm.current.url;
// The shop's folder in the realm, from this automation card's own URL
// (<folder>office/Automation/<name>): installing the shop from the catalog
// puts it in a folder, and every record lives under it.
const app = realm.current.automation.url
  .slice(base.length)
  .replace(/office\/Automation\/[^/]+$/, '');
const now = Date.now();
const answerOf = (a) => a?.document ?? a?.callApi ?? a;
const records = async (dir) => {
  let entries;
  try {
    entries = (await realm.fs.list(dir)).filter(
      (e) => e.kind === 'file' && e.name.endsWith('.json'),
    );
  } catch {
    return [];
  }
  let out = [];
  for (let e of entries) {
    try {
      let a = JSON.parse(await realm.fs.readText(e.path)).data.attributes ?? {};
      out.push({
        ...a,
        id: `${base}${e.path.replace(/\.json$/, '')}`,
        path: e.path,
      });
    } catch {
      // an unreadable record is left alone
    }
  }
  return out;
};

realm.progress.milestone('Read records');
let carts = await records(`${app}SignCart/`);
let designs = await records(`${app}SignDesign/`);
let orders = await records(`${app}Order/`);
let prices = await records(`${app}DesignPrice/`);
realm.progress.task(
  `${carts.length} carts, ${designs.length} designs, ${orders.length} orders`,
);

realm.progress.milestone('Ask Stripe about old checkouts');
let orderSessions = new Set(
  orders.map((o) => String(o.stripeSession ?? '')).filter(Boolean),
);
let expired = new Set();
let asked = 0;
for (let c of carts) {
  if (!c.stripeSession || c.paymentCheck || orderSessions.has(c.stripeSession))
    continue;
  let changed = time(c.savedAt || c.createdAt);
  if (changed === undefined || now - changed < CLEANUP_DAYS * DAY_MS) continue;
  if (asked++ >= MAX_STRIPE_CHECKS) break;
  let response = answerOf(
    await realm.operations.invoke(
      { module: `${base}${app}office/stripe-desk`, name: 'StripeDesk' },
      'getSession',
      { sessionId: c.stripeSession },
    ),
  );
  if (response?.status !== 200) {
    realm.progress.task(
      `Cart ${c.id.split('/').pop().slice(0, 8)}: Stripe answered ${response?.status ?? 'nothing'}, kept`,
    );
    continue;
  }
  let s = response.body ?? {};
  if (s.status === 'expired' && s.payment_status !== 'paid')
    expired.add(c.stripeSession);
}
realm.progress.task(
  `${expired.size} checkout${expired.size === 1 ? '' : 's'} expired unpaid`,
);

realm.progress.milestone('Remove');
let plan = cleanupPlan({ carts, designs, orders, prices }, now, expired);
let removed = 0;
for (let m of [...plan.carts, ...plan.designs]) {
  if (removed >= MAX_REMOVALS) break;
  await realm.fs.delete(`${m.id.slice(base.length)}.json`);
  removed++;
  realm.progress.task(`${m.id.slice(base.length)}: ${m.reason}`);
}
realm.progress.task(
  `Removed ${removed}; ${plan.priced} priced design${plan.priced === 1 ? '' : 's'} left for staff`,
);

// ---- copy of cleanup-rule.ts cleanupPlan (a script can't import realm modules),
// plus expired checkouts and priced designs left for staff ----

function time(iso) {
  let t = iso ? Date.parse(iso) : NaN;
  return Number.isNaN(t) ? undefined : t;
}

function cleanupPlan(input, now, expiredSessions) {
  let limit = CLEANUP_DAYS * DAY_MS;
  let lastChangeOf = (r) => r.savedAt || r.createdAt || '';
  let bare = (url) => String(url ?? '').replace(/\.json$/, '');
  let items = (c) => {
    try {
      let list = JSON.parse(c.itemsJson || '[]');
      return Array.isArray(list) ? list : [];
    } catch {
      return [{}];
    }
  };
  let orderSessions = new Set(
    input.orders.map((o) => String(o.stripeSession ?? '')).filter(Boolean),
  );
  let ordered = new Set(
    input.orders
      .flatMap((o) => (o.lines ?? []).map((l) => bare(l.designUrl)))
      .filter(Boolean),
  );
  let isPaid = (c) =>
    (Boolean(c.stripeSession) && !expiredSessions.has(c.stripeSession)) ||
    Boolean(c.paymentCheck) ||
    orderSessions.has(String(c.stripeSession ?? ''));

  let carts = [];
  let kept = [];
  for (let c of input.carts) {
    let empty = !items(c).length && !Number(c.itemCount);
    let changed = time(lastChangeOf(c));
    let created = time(c.createdAt) ?? changed;
    let reason = '';
    if (!isPaid(c)) {
      if (empty && created !== undefined && now - created >= DAY_MS)
        reason = 'Empty for over a day';
      else if (changed !== undefined && now - changed >= limit)
        reason = c.stripeSession
          ? `Checkout expired unpaid, not changed for ${CLEANUP_DAYS} days`
          : `Unpaid, not changed for ${CLEANUP_DAYS} days`;
    }
    if (reason) carts.push({ id: c.id, reason });
    else kept.push(c);
  }
  let ids = (list) =>
    new Set(
      list
        .flatMap((c) => items(c).map((i) => String(i.designId ?? '')))
        .filter(Boolean),
    );
  let inKeptCart = ids(kept);
  let inAnyCart = ids(input.carts);
  let pricedIds = new Set(
    input.prices.map((p) => String(p.designId ?? '')).filter(Boolean),
  );

  let designs = [];
  let priced = 0;
  for (let d of input.designs) {
    let key = String(d.designId ?? '');
    if (ordered.has(bare(d.id))) continue;
    if (key && (inKeptCart.has(key) || (d.priceId && inAnyCart.has(key))))
      continue;
    if (d.accountKey) continue;
    let changed = time(lastChangeOf(d));
    let removedAt = time(d.removedAt);
    let reason = '';
    if (d.deleteNow) reason = 'Shopper chose Delete forever';
    else if (removedAt !== undefined)
      reason =
        now - removedAt >= limit
          ? `In Recently removed for ${CLEANUP_DAYS} days`
          : '';
    else if (changed !== undefined && now - changed >= limit)
      reason = `In no open cart or order, not changed for ${CLEANUP_DAYS} days`;
    if (!reason) continue;
    if (d.priceId || (key && pricedIds.has(key))) {
      priced++;
      continue;
    }
    designs.push({ id: d.id, reason });
  }
  return { carts, designs, priced };
}
