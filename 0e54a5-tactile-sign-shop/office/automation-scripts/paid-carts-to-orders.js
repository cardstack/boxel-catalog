/* global realm */
// Turns carts paid on Stripe into Orders, so staff no longer have to open a
// paid cart first. Each run:
// 1. emails the buyer of every order an earlier run made ("we received your
//    order"), and the shop ("new order"): an order made in this run isn't
//    indexed until the run commits, so its emails can only go in the next run;
// 2. asks Stripe about every cart that went to checkout and has no order yet,
//    and makes the order for each one Stripe says is paid at the total saved
//    at checkout, the same rule as the cart's Check payment button.
// Carts with a custom design (a line Stripe has no catalog Price for), or
// without a saved checkout total, are left for staff.

realm.progress.plan(['Email new orders', 'Check paid carts']);

const base = realm.current.url;
// The shop's folder in the realm, from this automation card's own URL
// (<folder>office/Automation/<name>): installing the shop from the catalog
// puts it in a folder, and every record lives under it.
const app = realm.current.automation.url
  .slice(base.length)
  .replace(/office\/Automation\/[^/]+$/, '');
const jsonFiles = async (dir) => {
  try {
    return (await realm.fs.list(dir)).filter(
      (e) => e.kind === 'file' && e.name.endsWith('.json'),
    );
  } catch {
    return [];
  }
};
const readDoc = async (path) => JSON.parse(await realm.fs.readText(path));
// a run's invoke answers { operation, document }, the document being the vendor's { status, body }
const answerOf = (a) => a?.document ?? a?.callApi ?? a;

realm.progress.milestone('Email new orders');
let emailed = 0;
for (let entry of await jsonFiles(`${app}Order/`)) {
  let doc = await readDoc(entry.path);
  let a = doc.data.attributes;
  if (a.receivedEmailAt !== 'pending') continue;
  let path = entry.path.replace(/\.json$/, '');
  if (!a.buyerEmail) {
    a.receivedEmailAt = 'no email';
  } else {
    let status = answerOf(
      await realm.operations.invoke(path, 'emailReceived', {}),
    )?.status;
    if (status !== 200) {
      realm.progress.task(
        `Order ${a.orderNumber}: Resend answered ${status ?? 'nothing'}, tried again next run`,
      );
      continue;
    }
    a.receivedEmailAt = new Date().toISOString();
    emailed++;
  }
  // the shop's own notice goes once, with the buyer's; a failed one is logged, not resent
  let shop = answerOf(
    await realm.operations.invoke(path, 'emailShopNewOrder', {}),
  )?.status;
  if (shop !== 200)
    realm.progress.task(
      `Order ${a.orderNumber}: the shop's new-order email didn't go (${shop ?? 'no answer'})`,
    );
  await realm.fs.writeText(entry.path, JSON.stringify(doc, null, 2));
}
realm.progress.task(
  `Emailed ${emailed} buyer${emailed === 1 ? '' : 's'} and the shop`,
);

realm.progress.milestone('Check paid carts');
// accountKey → the shopper's account, so the order shows in their account
let accounts = new Map();
for (let entry of await jsonFiles(`${app}ShopperAccount/`)) {
  let key = (await readDoc(entry.path)).data.attributes?.accountKey;
  if (key)
    accounts.set(key, `../ShopperAccount/${entry.name.replace(/\.json$/, '')}`);
}

let made = 0;
let left = 0;
for (let entry of await jsonFiles(`${app}SignCart/`)) {
  let cart = (await readDoc(entry.path)).data.attributes;
  if (!cart.stripeSession || cart.paymentCheck === 'ordered') continue;
  let name = entry.name.replace(/\.json$/, '');
  let cartId = `${base}${app}SignCart/${name}`;
  let saved = savedBreakdown(cart.checkoutJson);
  if (!saved) {
    left++;
    continue;
  }
  // one order per cart, at an id made from the cart, so a run never makes a
  // second one (a cart staff made into an order is already "ordered", above)
  let orderPath = `${app}Order/auto-${sha256(`tactile-auto-order:${cartId}`).slice(0, 24)}.json`;
  if (await realm.fs.exists(orderPath)) continue;

  let response = answerOf(
    await realm.operations.invoke(
      { module: `${base}${app}office/stripe-desk`, name: 'StripeDesk' },
      'getSession',
      { sessionId: cart.stripeSession },
    ),
  );
  if (response?.status !== 200) {
    realm.progress.task(
      `Cart ${name.slice(0, 8)}: Stripe answered ${response?.status ?? 'nothing'}`,
    );
    continue;
  }
  let session = response.body ?? {};
  let charged = Number(session.amount_total) || 0;
  if (session.payment_status !== 'paid') continue;
  if (session.client_reference_id !== cartId) {
    realm.progress.task(
      `Cart ${name.slice(0, 8)}: Stripe's payment is for another cart, left for staff`,
    );
    left++;
    continue;
  }
  if (charged !== saved.totalCents) {
    realm.progress.task(
      `Cart ${name.slice(0, 8)}: Stripe charged ${charged}, checkout saved ${saved.totalCents}, left for staff`,
    );
    left++;
    continue;
  }
  // each line at the catalog Price Stripe charged for its SKU; a line with none is a custom design
  let prices = new Map(
    (session.line_items?.data ?? [])
      .filter((li) => li?.price?.lookup_key)
      .map((li) => [li.price.lookup_key, li.price]),
  );
  let items = parseLines(cart.itemsJson);
  if (!items.length || items.some((l) => !prices.has(l.variantSku ?? ''))) {
    left++;
    continue;
  }

  let pngs = await Promise.all(items.map(designPng));
  let paid = {
    session: String(session.id ?? cart.stripeSession),
    chargedCents: charged,
    currency: String(session.currency ?? 'usd'),
  };
  let orderKey = cart.cartToken
    ? sha256(`tactile-order-key:${cart.cartToken}`)
    : sha256(`tactile-auto-order-key:${cartId}:${Date.now()}`);
  // the customer's status page, at the address order-status.ts statusIdFor works
  // out from the order key, so the received email can link to it
  let statusPath = `${app}OrderStatus/${sha256(`tactile-order-status:${orderKey}`).slice(0, 40)}.json`;
  let doc = {
    data: {
      type: 'card',
      attributes: {
        ...orderFieldsFrom(
          { ...cart, id: cartId },
          paid,
          saved,
          new Date(),
          orderKey,
        ),
        lines: items.map((l, i) => {
          let price = prices.get(l.variantSku);
          return {
            ...orderLineFrom(
              { ...l, priceCents: price.unit_amount ?? l.priceCents },
              '',
              price.id ?? '',
            ),
            picturePng: pngs[i],
          };
        }),
        receivedEmailAt: 'pending',
      },
      relationships: {
        account: {
          links: {
            self: (cart.accountKey && accounts.get(cart.accountKey)) || null,
          },
        },
        orderStatus: {
          links: {
            self: `../${statusPath.slice(app.length).replace(/\.json$/, '')}`,
          },
        },
      },
      meta: { adoptsFrom: { module: '../office/order', name: 'Order' } },
    },
  };
  // the order and the cart's "ordered" mark land together when the run commits;
  // markOrdered refuses a cart that already has an order
  await realm.operations.invoke(`${app}SignCart/${name}`, 'markOrdered', {});
  await realm.fs.writeText(orderPath, JSON.stringify(doc, null, 2));
  await realm.fs.writeText(
    statusPath,
    JSON.stringify(
      statusDoc(
        doc.data.attributes,
        `${base}${orderPath.replace(/\.json$/, '')}`,
      ),
      null,
      2,
    ),
  );
  made++;
  realm.progress.task(
    `Order ${doc.data.attributes.orderNumber} made from a paid cart`,
  );
}
realm.progress.task(
  `Made ${made} order${made === 1 ? '' : 's'}; ${left} paid or checked-out cart${left === 1 ? '' : 's'} left for staff`,
);

// ---- copies of the realm's helpers (a script can't import realm modules) ----

function parseLines(json) {
  try {
    let parsed = JSON.parse(json ?? '[]');
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

// tactile/ada/pay.ts savedBreakdown
function savedBreakdown(json) {
  try {
    let b = JSON.parse(json || 'null');
    return b && typeof b.totalCents === 'number' ? b : null;
  } catch {
    return null;
  }
}

// The PNG the shopper's browser saved on the line's design (SignDesign.setPicture), for the order
// emails; '' when there is none, and the emails then go without the picture.
async function designPng(l) {
  let url = String(l.designUrl ?? '');
  if (!url.startsWith(base)) return '';
  try {
    return String(
      (await readDoc(`${url.slice(base.length).replace(/\.json$/, '')}.json`))
        .data.attributes?.picturePng ?? '',
    );
  } catch {
    return '';
  }
}

// order-copy.ts orderLineFrom, orderFieldsFrom and shipToText
function orderLineFrom(l, picture, stripePriceId = '') {
  let textOf = (v) => (Array.isArray(v) ? v.join('\n') : '');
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

function orderFieldsFrom(cart, paid, breakdown, now, orderKey) {
  let stamp = now.toISOString();
  let tail = String(cart.id ?? '')
    .split('/')
    .pop()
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

// order-proof.gts makeStatus: what the customer's pages read
function statusDoc(o, orderId) {
  const ART = [
    'sku',
    'paramValues',
    'widthIn',
    'heightIn',
    'backingColor',
    'raisedColor',
    'inlayColor',
    'pictogram',
    'tactileText',
    'visualText',
    'braille',
    'logoSvg',
  ];
  let lines = o.lines.map((l) => {
    let art = {};
    if (l.widthIn) for (let k of ART) art[k] = l[k] ?? null;
    return {
      ...art,
      sku: art.sku ?? l.sku ?? null,
      lineId: l.lineId,
      sign: l.sign,
      qty: l.qty,
      verdict: '',
      comment: '',
      staffNote: '',
    };
  });
  return {
    data: {
      type: 'card',
      attributes: {
        orderNumber: o.orderNumber,
        status: o.status,
        createdAt: o.createdAt,
        orderId,
        proofOverride: '',
        lines,
      },
      meta: {
        adoptsFrom: { module: '../office/order-status', name: 'OrderStatus' },
      },
    },
  };
}

function shipToText(cart) {
  let a = cart?.shipTo ?? {};
  let place = [a.city, [a.state, a.postalCode].filter(Boolean).join(' ')]
    .filter(Boolean)
    .join(', ');
  return [cart?.shipName, a.addressLine1, a.addressLine2, place]
    .map((x) => String(x ?? '').trim())
    .filter(Boolean)
    .join('\n');
}

// SHA-256 of a UTF-8 string as hex (QuickJS has no crypto.subtle). Same as
// tactile/ada/order-status.ts digest(), so orderKey matches the shopper's.
function sha256(text) {
  let bytes = [...unescape(encodeURIComponent(text))].map((c) =>
    c.charCodeAt(0),
  );
  let K = [];
  let H = [];
  for (let n = 2, found = 0; found < 64; n++) {
    let prime = true;
    for (let d = 2; d * d <= n; d++) if (n % d === 0) prime = false;
    if (!prime) continue;
    if (found < 8) H[found] = (Math.pow(n, 1 / 2) * 2 ** 32) | 0;
    K[found++] = (Math.pow(n, 1 / 3) * 2 ** 32) | 0;
  }
  let bitLen = bytes.length * 8;
  bytes.push(0x80);
  while (bytes.length % 64 !== 56) bytes.push(0);
  for (let i = 7; i >= 0; i--)
    bytes.push(i >= 4 ? 0 : (bitLen >>> (i * 8)) & 0xff);
  let rotr = (x, n) => (x >>> n) | (x << (32 - n));
  for (let off = 0; off < bytes.length; off += 64) {
    let w = [];
    for (let i = 0; i < 16; i++)
      w[i] =
        (bytes[off + i * 4] << 24) |
        (bytes[off + i * 4 + 1] << 16) |
        (bytes[off + i * 4 + 2] << 8) |
        bytes[off + i * 4 + 3];
    for (let i = 16; i < 64; i++) {
      let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
      let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) | 0;
    }
    let [a, b, c, d, e, f, g, h] = H;
    for (let i = 0; i < 64; i++) {
      let t1 =
        (h +
          (rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)) +
          ((e & f) ^ (~e & g)) +
          K[i] +
          w[i]) |
        0;
      let t2 =
        ((rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)) +
          ((a & b) ^ (a & c) ^ (b & c))) |
        0;
      [h, g, f, e, d, c, b, a] = [
        g,
        f,
        e,
        (d + t1) | 0,
        c,
        b,
        a,
        (t1 + t2) | 0,
      ];
    }
    H = H.map((x, i) => (x + [a, b, c, d, e, f, g, h][i]) | 0);
  }
  return H.map((x) => (x >>> 0).toString(16).padStart(8, '0')).join('');
}
