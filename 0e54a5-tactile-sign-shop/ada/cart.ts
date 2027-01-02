// The shopper's cart, kept the way guest carts are kept in any shop: this
// browser holds the cart and a random cart token in localStorage, and the
// cart is saved to the submissions realm as a SignCart card, which only a
// request carrying that token can update. Nobody else can read it.

import { tracked } from '@glimmer/tracking';
import { APP_ROOT, realmRoot } from './realm-root';
import { variantFor, type SignValues } from './templates';
import { account, rememberCart } from './account';
import { lineKey, isDesignKey } from './design-prices';
import { MOUNTINGS } from './pricing';
import { designPicture } from './sign-art';
import { pngOf } from './sign-png';

const STORAGE_KEY = 'tactile:cart';
export const SUBMISSIONS_REALM = APP_ROOT;
const OPS_TYPE =
  'application/vnd.api+json;ext="https://boxel.ai/ext/operations"';
const SAVE_DELAY_MS = 900;
// SignCart.linkDesigns' answer for a design the cart already links
const ALREADY_LINKED = 'already linked';

export const UNIT_CENTS = 100;
// SignCart's saveCart refusal once its Order exists (tactile-submissions/sign-cart.gts)
const ORDERED_REFUSAL = 'This cart is now an order';
export { MOUNTINGS };
// the most of one sign per cart line, on every page that edits quantity
export const QTY_MAX = 99;

export interface CartLine {
  id: string;
  // identity: the design, the style it came from, the variant it is sold as
  designId: string;
  sku: string;
  skuRevision: number;
  variantSku: string;
  variantLabel: string;
  priceCents: number;
  // the back-office record of the design, and the revision this line holds
  designUrl?: string;
  designRevision?: number;
  designSku?: string;
  buildHash?: string;
  title: string;
  templateLabel: string;
  template: string | null;
  tactile: string[];
  visual: string[];
  pictogram: string | null;
  widthIn: number;
  heightIn: number;
  backingColor: string;
  raisedColor: string;
  inlayColor: string;
  braille: string;
  adaReady: boolean;
  // everything needed to open it in the editor again, or make its file
  source: string;
  paramValues: string;
  logoSvg: string | null;
  logoMode: string | null;
  logoSize: string | null;
  logoColor: string | null;
  // the sizes and spacing it was built with, so its picture is laid out like its print file
  layoutValues?: Partial<SignValues>;
  // the name of the brand the design wears, as it was when it was added
  brand?: string;
  // the brand's id, so the cart knows which lines already wear a brand
  brandId?: string;
  qty: number;
  location: string;
  mounting: string;
  addedAt: string;
}

const inchesOf = (mm: number) => Math.round((mm / 25.4) * 4) / 4;

export interface SignLogoChoice {
  svg: string | null;
  mode: string | null;
  size: string | null;
  color: string | null;
}

// A built design as a cart line: everything but the line's own id, count,
// place and mounting. The one place a design becomes something we sell.
// a logo choice as the sign engine draws it (layout.ts, so the back office shares it)
export { logoExtrasFrom } from './layout';

export function designLine(o: {
  design: any;
  source: string;
  params: Record<string, unknown>;
  designId: string;
  sku: string;
  skuRevision: number;
  title: string;
  templateLabel: string;
  template: string | null;
  logo?: SignLogoChoice;
  brand?: string;
  brandId?: string;
}): Omit<CartLine, 'id' | 'qty' | 'location' | 'mounting' | 'addedAt'> {
  let design = o.design;
  let layout = design.layout;
  let v = design.values;
  let logo = o.logo ?? { svg: null, mode: null, size: null, color: null };
  let variant = variantFor(o.sku, layout.width, layout.height);
  let lines = (text: string | undefined) =>
    (text ?? '')
      .split('\n')
      .map((l) => l.trim())
      .filter(Boolean);
  return {
    designId: o.designId,
    sku: o.sku,
    skuRevision: o.skuRevision,
    variantSku: variant.sku,
    variantLabel: variant.label,
    priceCents: variant.priceCents,
    designSku: designSkuOf(variant.sku, o.designId),
    buildHash: buildHash([
      o.source,
      o.params,
      v.backingColor,
      v.raisedColor,
      v.inlayColor,
      logo.svg,
      logo.mode,
      logo.size,
      logo.color,
    ]),
    title: o.title,
    templateLabel: o.templateLabel,
    template: o.template,
    tactile: lines(v.tactileText),
    visual: lines(v.visualText),
    pictogram: v.pictogram || null,
    widthIn: inchesOf(layout.width),
    heightIn: inchesOf(layout.height),
    backingColor: v.backingColor,
    raisedColor: v.raisedColor,
    inlayColor: v.inlayColor,
    braille: design.braille.unicode,
    adaReady: design.ready,
    source: o.source,
    paramValues: JSON.stringify(o.params),
    logoSvg: logo.svg,
    ...(o.brand
      ? { brand: o.brand, ...(o.brandId ? { brandId: o.brandId } : {}) }
      : {}),
    logoMode: logo.mode,
    logoSize: logo.size,
    logoColor: logo.color,
    layoutValues: pick(v, LAYOUT_KEYS),
  };
}

const LAYOUT_KEYS = [
  'kind',
  'widthMm',
  'minHeightMm',
  'capHeightMm',
  'letterGapMm',
  'lineSpacing',
  'align',
  'border',
  'cornerRadiusMm',
  'visualCaps',
  'accents',
] as const;
const pick = (v: any, keys: readonly string[]) =>
  Object.fromEntries(
    keys.filter((k) => v[k] !== undefined).map((k) => [k, v[k]]),
  );

export type CartSync = 'idle' | 'saving' | 'saved' | 'offline';

// "1 sign", "3 signs": the cart's count everywhere it is shown
export function signCount(n: number) {
  return n === 1 ? '1 sign' : `${n} signs`;
}

export function money(cents: number) {
  return `$${(cents / 100).toFixed(cents % 100 ? 2 : 0)}`;
}

function newToken() {
  let bytes = new Uint8Array(24);
  globalThis.crypto.getRandomValues(bytes);
  return Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');
}

export function newLineId() {
  return `line-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 7)}`;
}

// Where the signs ship (US only for now). Saved on the cart, copied onto the order.
export interface ShipTo {
  name: string;
  line1: string;
  line2: string;
  city: string;
  state: string;
  zip: string;
}
export const EMPTY_SHIP: ShipTo = {
  name: '',
  line1: '',
  line2: '',
  city: '',
  state: '',
  zip: '',
};
const shipFrom = (v: any): ShipTo => ({
  ...EMPTY_SHIP,
  ...(v && typeof v === 'object' ? v : {}),
});
const shipFromCart = (a: any): ShipTo => ({
  name: a?.shipName ?? '',
  line1: a?.shipTo?.addressLine1 ?? '',
  line2: a?.shipTo?.addressLine2 ?? '',
  city: a?.shipTo?.city ?? '',
  state: a?.shipTo?.state ?? '',
  zip: a?.shipTo?.postalCode ?? '',
});
const shipEmpty = (v: ShipTo) => Object.values(v).every((x) => !x);

class Cart {
  @tracked lines: CartLine[] = [];
  @tracked shipTo: ShipTo = EMPTY_SHIP;
  @tracked email = '';
  @tracked company = '';
  @tracked neededBy = '';
  @tracked notes = '';
  @tracked paidSession = '';
  @tracked sync: CartSync = 'idle';
  // the header's cart drawer, one per page; Add to cart opens it so the shopper sees what was added
  @tracked drawerOpen = false;
  // the signed-in account's cart could not be fetched; this browser's own cart still shows
  @tracked accountError = '';
  token = '';
  url = '';
  private loaded = false;
  private timer: ReturnType<typeof setTimeout> | undefined;
  private saving: Promise<void> | null = null;
  private again = false;
  private readying: Promise<void> | null = null;
  // a change not yet saved: the server's copy is older than this browser's
  private dirty = false;

  load() {
    if (this.loaded) return this;
    this.loaded = true;
    try {
      let saved = JSON.parse(
        globalThis.localStorage?.getItem(STORAGE_KEY) ?? 'null',
      );
      if (saved && typeof saved === 'object') {
        this.token = String(saved.token ?? '');
        this.url = String(saved.url ?? '');
        this.lines = Array.isArray(saved.lines) ? saved.lines : [];
        this.email = saved.email ?? '';
        this.company = saved.company ?? '';
        this.neededBy = saved.neededBy ?? '';
        this.notes = saved.notes ?? '';
        this.shipTo = shipFrom(saved.shipTo);
        this.paidSession = saved.paidSession ?? '';
      }
    } catch {
      // private window or blocked storage: the cart lasts as long as the page
    }
    if (!this.token) this.token = newToken();
    return this;
  }

  // Resolves once this browser's cart is final: the guest cart from storage,
  // or, when an account is signed in, the account's open cart (fetched once).
  ready(): Promise<void> {
    this.load();
    return (this.readying ??= this.leaveOrderedCart()
      .then(() => this.adoptAccountCart())
      .catch((e) => {
        this.readying = null; // a failed load can be tried again
        throw e;
      }));
  }

  // A paid cart the shop has made into an order refuses saves: start a fresh
  // cart in this browser. The shopper can't read carts, so a save of the
  // unchanged cart is the question.
  private async leaveOrderedCart() {
    if (!this.paid || !this.url) return;
    try {
      let response = await globalThis.fetch(`${await realmRoot()}_operations`, {
        method: 'POST',
        headers: { 'Content-Type': OPS_TYPE, Accept: OPS_TYPE },
        body: JSON.stringify({
          'boxel:operations': [
            {
              op: 'invoke',
              'boxel:name': 'saveCart',
              href: this.url,
              data: this.payload(),
            },
          ],
        }),
      });
      if (!response.ok && (await response.text()).includes(ORDERED_REFUSAL))
        this.startNew();
    } catch {
      // offline: keep the cart; the next load asks again
    }
  }

  // Loads the account's cart again (after a sign-in, say).
  refresh() {
    this.readying = null;
    return this.ready();
  }

  // Uses the account's newest open cart in this browser, with this browser's
  // own lines merged in, so the cart follows the shopper to any device.
  private async adoptAccountCart() {
    this.accountError = '';
    if (!account.signedIn) return;
    let carts;
    try {
      ({ carts } = await account.contents());
    } catch (e: any) {
      this.accountError = String(e?.message ?? e);
      return;
    }
    let own = carts.find((c) => c.id === this.url);
    // another device changed this same cart: show its lines and contact details
    if (own && !own.attributes.stripeSession && !this.dirty) {
      let a = own.attributes;
      let theirs = {
        email: a.contactEmail ?? '',
        company: a.company ?? '',
        neededBy: a.neededBy ?? '',
        notes: a.notes ?? '',
      };
      let theirShip = shipFromCart(a);
      let stale =
        a.itemsJson !== JSON.stringify(this.lines) ||
        (Object.keys(theirs) as (keyof typeof theirs)[]).some(
          (k) => this[k] !== theirs[k],
        ) ||
        JSON.stringify(theirShip) !== JSON.stringify(this.shipTo);
      if (stale) {
        this.lines = parseLines(a.itemsJson);
        Object.assign(this, theirs);
        this.shipTo = theirShip;
        this.persist();
      }
    }
    let open = carts.find(
      (c) =>
        !c.attributes.stripeSession &&
        c.attributes.cartToken &&
        c.id !== this.url &&
        parseLines(c.attributes.itemsJson).length,
    );
    if (!open) return;
    let theirs = parseLines(open.attributes.itemsJson);
    let mine = this.paid ? [] : this.lines;
    let same = (a: CartLine, b: CartLine) =>
      a.id === b.id ||
      (Boolean(a.buildHash) &&
        a.designId === b.designId &&
        a.buildHash === b.buildHash);
    let extra = mine.filter((l) => !theirs.some((t) => same(t, l)));
    let oldUrl = this.url;
    let oldToken = this.token;
    let a = open.attributes;
    this.url = open.id;
    this.token = String(a.cartToken);
    this.lines = [...theirs, ...extra];
    this.email = this.email || a.contactEmail || '';
    this.company = this.company || a.company || '';
    this.neededBy = this.neededBy || a.neededBy || '';
    this.notes = this.notes || a.notes || '';
    if (shipEmpty(this.shipTo)) this.shipTo = shipFromCart(a);
    this.paidSession = '';
    this.changed(extra.length ? 0 : SAVE_DELAY_MS);
    // the guest cart's lines live on in the account cart: empty it so the account shows one open order
    if (oldUrl && mine.length) await saveEmpty(oldUrl, oldToken);
  }

  private persist() {
    try {
      globalThis.localStorage?.setItem(
        STORAGE_KEY,
        JSON.stringify({
          token: this.token,
          url: this.url,
          lines: this.lines,
          email: this.email,
          company: this.company,
          neededBy: this.neededBy,
          notes: this.notes,
          shipTo: this.shipTo,
          paidSession: this.paidSession,
        }),
      );
    } catch {
      // storage unavailable
    }
  }

  get count() {
    return this.lines.reduce((n, l) => n + (Number(l.qty) || 0), 0);
  }

  get subtotalCents() {
    return this.lines.reduce(
      (n, l) => n + (Number(l.qty) || 0) * (Number(l.priceCents) || UNIT_CENTS),
      0,
    );
  }

  get subtotal() {
    return money(this.subtotalCents);
  }

  get paid() {
    return Boolean(this.paidSession);
  }

  // What the shopper still has to buy. A paid cart is an order now, so every
  // page shows the cart empty; the paid lines stay only for the order notes.
  get openLines() {
    return this.paid ? [] : this.lines;
  }
  get openCount() {
    return this.paid ? 0 : this.count;
  }
  get openSubtotal() {
    return this.paid ? money(0) : this.subtotal;
  }

  // what Stripe's checkout is matched against when the shopper comes back
  get reference() {
    return this.url || `cart-${this.token.slice(0, 16)}`;
  }

  line(id: string) {
    return this.lines.find((l) => l.id === id);
  }

  add(line: CartLine) {
    // a paid cart is an order; anything new starts the next one
    if (this.paid) this.startNew();
    this.lines = [...this.lines, line];
    this.changed();
  }

  update(id: string, patch: Partial<CartLine>) {
    this.lines = this.lines.map((l) => (l.id === id ? { ...l, ...patch } : l));
    this.changed();
  }

  remove(id: string) {
    this.lines = this.lines.filter((l) => l.id !== id);
    this.changed();
  }

  // Quantity and mounting edits go through here from every page (drawer, checkout),
  // so the header count, totals and other devices all see the same cart.
  setQty(id: string, qty: number) {
    if (this.paid) return;
    this.update(id, {
      qty: Math.max(1, Math.min(QTY_MAX, Math.round(qty) || 1)),
    });
  }

  setMounting(id: string, mounting: string) {
    if (this.paid || !MOUNTINGS.includes(mounting)) return;
    this.update(id, { mounting });
  }

  setAllMountings(mounting: string) {
    if (this.paid || !MOUNTINGS.includes(mounting)) return;
    this.lines = this.lines.map((l) => ({ ...l, mounting }));
    this.changed();
  }

  setDetail(key: 'email' | 'company' | 'neededBy' | 'notes', value: string) {
    this[key] = value;
    this.changed();
  }

  setShip(key: keyof ShipTo, value: string) {
    if (this.paid) return;
    this.shipTo = { ...this.shipTo, [key]: value };
    this.changed();
  }

  markPaid(sessionId: string, paidCents?: number) {
    this.paidSession = sessionId;
    // kept in this browser, so a shopper without an account still sees what they ordered
    if (this.url)
      store<PaidNote>(PAID_KEY, this.url, {
        cart: this.url,
        paidAt: new Date().toISOString(),
        signs: this.count,
        paidCents,
        lines: this.lines.slice(0, 40),
        token: this.token,
      });
    this.changed(0);
  }

  // Saves what checkout sends to Stripe (signs, mounting, rush, total) once, on the saved cart, so a paid order keeps it.
  async recordCheckout(breakdown: object) {
    if (!this.url) throw new Error('cart not saved');
    let response = await globalThis.fetch(`${await realmRoot()}_operations`, {
      method: 'POST',
      headers: { 'Content-Type': OPS_TYPE, Accept: OPS_TYPE },
      body: JSON.stringify({
        'boxel:operations': [
          {
            op: 'invoke',
            'boxel:name': 'recordCheckout',
            href: this.url,
            data: {
              cartToken: this.token,
              checkoutJson: JSON.stringify(breakdown),
            },
          },
        ],
      }),
    });
    if (!response.ok)
      throw new Error(`checkout not recorded (${response.status})`);
  }

  // Links the saved cart to the records of its custom designs, which hold the
  // price staff saved, so the shop prices those lines from the records and
  // never from this browser. One design per request; one already linked is done.
  async linkDesigns() {
    if (!this.url) throw new Error('cart not saved');
    let urls = [
      ...new Set(
        this.lines
          .filter((l) => isDesignKey(lineKey(l)))
          .map((l) => l.designUrl)
          .filter(Boolean),
      ),
    ] as string[];
    for (let design of urls) {
      let response = await globalThis.fetch(`${await realmRoot()}_operations`, {
        method: 'POST',
        headers: { 'Content-Type': OPS_TYPE, Accept: OPS_TYPE },
        body: JSON.stringify({
          'boxel:operations': [
            {
              op: 'invoke',
              'boxel:name': 'linkDesigns',
              href: this.url,
              data: { cartToken: this.token, design },
            },
          ],
        }),
      });
      if (response.ok) continue;
      let detail = String(
        (await response.json().catch(() => null))?.errors?.[0]?.detail ?? '',
      );
      if (!detail.includes(ALREADY_LINKED))
        throw new Error(`design not linked (${response.status})`);
    }
  }

  // Asks the shop to open a Stripe checkout for this saved cart: it sends
  // Stripe the lines it built from the cart (pay.ts
  // stripeCheckout), so nothing about the price goes from here. Answers
  // Stripe's response, `{ status, body }`.
  async startCheckout(): Promise<{ status?: number; body?: any } | undefined> {
    if (!this.url) throw new Error('cart not saved');
    let response = await globalThis.fetch(`${await realmRoot()}_operations`, {
      method: 'POST',
      headers: { 'Content-Type': OPS_TYPE, Accept: OPS_TYPE },
      body: JSON.stringify({
        'boxel:operations': [
          { op: 'invoke', 'boxel:name': 'startCheckout', href: this.url },
        ],
      }),
    });
    if (!response.ok) return undefined;
    let result = (await response.json().catch(() => null))?.[
      'atomic:results'
    ]?.[0];
    return result?.callApi ?? result;
  }

  startNew() {
    this.lines = [];
    this.paidSession = '';
    this.notes = '';
    this.neededBy = '';
    this.token = newToken();
    this.url = '';
    this.sync = 'idle';
    this.persist();
  }

  // Saves now (before Stripe takes the shopper away) or after a pause.
  changed(delay = SAVE_DELAY_MS) {
    this.dirty = true;
    this.persist();
    clearTimeout(this.timer);
    this.timer = setTimeout(() => this.save(), delay);
  }

  async flush() {
    clearTimeout(this.timer);
    await this.save();
  }

  private async save(): Promise<void> {
    if (this.saving) {
      this.again = true;
      return this.saving;
    }
    if (!this.lines.length && !this.url) return;
    this.saving = this.write().finally(() => {
      this.saving = null;
    });
    await this.saving;
    if (this.again) {
      this.again = false;
      await this.save();
    }
  }

  private payload() {
    return {
      cartToken: this.token,
      itemsJson: JSON.stringify(this.lines),
      itemCount: this.count,
      subtotal: this.subtotal,
      contactEmail: this.email.trim(),
      company: this.company.trim(),
      neededBy: this.neededBy,
      notes: this.notes.trim(),
      shipName: this.shipTo.name.trim(),
      shipLine1: this.shipTo.line1.trim(),
      shipLine2: this.shipTo.line2.trim(),
      shipCity: this.shipTo.city.trim(),
      shipState: this.shipTo.state.trim(),
      shipZip: this.shipTo.zip.trim(),
      stripeSession: this.paidSession,
      savedAt: new Date().toISOString(),
    };
  }

  private async write() {
    this.sync = 'saving';
    try {
      if (!this.url) {
        await this.create();
      } else {
        let response = await globalThis.fetch(
          `${await realmRoot()}_operations`,
          {
            method: 'POST',
            headers: { 'Content-Type': OPS_TYPE, Accept: OPS_TYPE },
            body: JSON.stringify({
              'boxel:operations': [
                {
                  op: 'invoke',
                  'boxel:name': 'saveCart',
                  href: this.url,
                  data: this.payload(),
                },
              ],
            }),
          },
        );
        // the stored cart is gone (cleared by the shop): start it again. To a
        // visitor the shop answers 401 for a record that isn't there, as it does for one they may not touch.
        if (response.status === 404 || response.status === 401) {
          this.url = '';
          await this.create();
        } else if (!response.ok) {
          throw new Error(`cart not saved (${response.status})`);
        }
      }
      this.persist();
      this.dirty = false;
      this.sync = 'saved';
    } catch {
      // the cart is still safe in this browser; the next change tries again
      this.sync = 'offline';
    }
  }

  private async create() {
    let now = new Date().toISOString();
    let response = await globalThis.fetch(SUBMISSIONS_REALM, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/vnd.card+json',
        Accept: 'application/vnd.card+json',
      },
      body: JSON.stringify({
        data: {
          type: 'card',
          attributes: {
            ...this.payload(),
            createdAt: now,
            accountKey: account.load().key || null,
          },
          meta: {
            adoptsFrom: {
              module: `${SUBMISSIONS_REALM}office/sign-cart`,
              name: 'SignCart',
            },
          },
        },
      }),
    });
    if (!response.ok) throw new Error(`cart not created (${response.status})`);
    let body = await response.json();
    let id = body?.data?.id;
    if (typeof id !== 'string')
      throw new Error('cart created without an address');
    this.url = id;
    rememberCart(id, this.token);
  }
}

function parseLines(json: unknown): CartLine[] {
  try {
    let parsed = JSON.parse(String(json ?? '[]'));
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

async function saveEmpty(url: string, token: string) {
  await globalThis.fetch(`${await realmRoot()}_operations`, {
    method: 'POST',
    headers: { 'Content-Type': OPS_TYPE, Accept: OPS_TYPE },
    body: JSON.stringify({
      'boxel:operations': [
        {
          op: 'invoke',
          'boxel:name': 'saveCart',
          href: url,
          data: {
            cartToken: token,
            itemsJson: '[]',
            itemCount: 0,
            subtotal: '$0',
            contactEmail: '',
            company: '',
            neededBy: '',
            notes: '',
            stripeSession: '',
            savedAt: new Date().toISOString(),
          },
        },
      ],
    }),
  });
}

// The published page is prerendered at /render/…, where no shopper's cart
// exists: pages keep showing the loading state there instead of an empty cart.
export function isPrerender() {
  return Boolean(globalThis.location?.pathname?.startsWith('/render/'));
}

const RECORDS_KEY = 'tactile:design-records';

// A fingerprint of everything production needs to make the sign: the same
// fingerprint always gives the same print file.
export function buildHash(parts: unknown[]) {
  let text = JSON.stringify(parts);
  let h1 = 0x811c9dc5;
  let h2 = 5381;
  for (let i = 0; i < text.length; i++) {
    let c = text.charCodeAt(i);
    h1 = Math.imul(h1 ^ c, 0x01000193);
    h2 = ((h2 << 5) + h2 + c) | 0;
  }
  return `B-${(h1 >>> 0).toString(36).toUpperCase()}${(h2 >>> 0).toString(36).toUpperCase()}`;
}

export function designSkuOf(variantSku: string, designId: string) {
  let id = designId
    .replace(/^d-/i, '')
    .replace(/[^a-z0-9]/gi, '')
    .toUpperCase();
  return `${variantSku}-D${id}`;
}

interface DesignRecord {
  url: string;
  token: string;
  revision: number;
  buildHash: string;
  // set once the shop's record counts revisions by PRICE_RULE; older records lack it
  priceHash?: string;
}

// A made-to-order price is for the sign's size and style and its program: the
// plate is nearly all the filament. Its words, colors and logo don't change the
// price, so changing them keeps the revision and its price. SignDesign.saveDesign
// moves the revision by the same rule and stamps records with this name (priceRule).
export const PRICE_RULE = 'size, style and program';
export function priceHash(
  line: Pick<CartLine, 'variantSku' | 'widthIn' | 'heightIn' | 'source'>,
) {
  return buildHash([
    line.variantSku ?? '',
    Number(line.widthIn) || 0,
    Number(line.heightIn) || 0,
    line.source ?? '',
  ]);
}
// The hash this browser saved under the older rule, which also counted the logo.
function olderPriceHash(
  line: Pick<
    CartLine,
    'variantSku' | 'widthIn' | 'heightIn' | 'source' | 'logoSvg'
  >,
) {
  return buildHash([
    line.variantSku ?? '',
    Number(line.widthIn) || 0,
    Number(line.heightIn) || 0,
    line.source ?? '',
    line.logoSvg ?? '',
  ]);
}
// Whether a design this browser saved is still at the same price: its hash by
// this rule, or by the older one for a record saved before it.
// shortcut: a browser that saved a design under the older rule and then changes only its logo counts a new revision the shop doesn't; upgrade by reading the saved revision back from saveDesign if records from before 2026-12-09 matter.
function samePriceAs(
  saved: string | undefined,
  line: Pick<
    CartLine,
    'variantSku' | 'widthIn' | 'heightIn' | 'source' | 'logoSvg'
  >,
) {
  return (
    Boolean(saved) &&
    (saved === priceHash(line) || saved === olderPriceHash(line))
  );
}
console.assert(
  priceHash({
    variantSku: 'MYO-12X4-PILL',
    widthIn: 12,
    heightIn: 4,
    source: '',
  }) ===
    priceHash({
      variantSku: 'MYO-12X4-PILL',
      widthIn: 12,
      heightIn: 4,
      source: undefined as unknown as string,
    }) &&
    priceHash({
      variantSku: 'MYO-12X4-PILL',
      widthIn: 12,
      heightIn: 4,
      source: '',
    }) !==
      priceHash({
        variantSku: 'MYO-12X4-PILL',
        widthIn: 12,
        heightIn: 6,
        source: '',
      }) &&
    samePriceAs(
      olderPriceHash({
        variantSku: 'MYO-12X4-PILL',
        widthIn: 12,
        heightIn: 4,
        source: '',
        logoSvg: '',
      }),
      {
        variantSku: 'MYO-12X4-PILL',
        widthIn: 12,
        heightIn: 4,
        source: '',
        logoSvg: '',
      },
    ),
  'priceHash: words, colors and logo are not in it, size is; an older saved hash still matches',
);

function records(): Record<string, DesignRecord> {
  try {
    return (
      JSON.parse(globalThis.localStorage?.getItem(RECORDS_KEY) ?? '{}') ?? {}
    );
  } catch {
    return {};
  }
}

// Saves a design to the back office as its own record (one per design id),
// with a new revision only when what production would make has changed.
// A slow back office must not leave a Save spinning: give up after 20 seconds, in words a shopper can read.
const QUICK_MS = 20_000;
// A price request is sent in the background while the page already shows it as
// requested, so it waits for a busy shop instead of giving up.
export const REQUEST_LIMIT_MS = 10 * 60_000;

async function timedFetch(url: string, init: RequestInit, ms = QUICK_MS) {
  try {
    return await globalThis.fetch(url, {
      ...init,
      signal: AbortSignal.timeout(ms),
    });
  } catch (e: any) {
    if (e?.name === 'TimeoutError') {
      throw new Error(
        ms > QUICK_MS
          ? 'The shop is busy and hasn’t answered yet. Try again in a few minutes.'
          : 'The shop took too long to answer. Try again in a moment.',
      );
    }
    throw e;
  }
}

// Small per-design notes kept in this browser, one JSON object per key.
function stored<T>(key: string): Record<string, T> {
  try {
    return JSON.parse(globalThis.localStorage?.getItem(key) ?? '{}') ?? {};
  } catch {
    return {};
  }
}
function store<T>(key: string, id: string, value: T | undefined) {
  let all = stored<T>(key);
  if (value === undefined) delete all[id];
  else all[id] = value;
  try {
    globalThis.localStorage?.setItem(key, JSON.stringify(all));
  } catch {
    // storage unavailable
  }
}

// What this browser paid for, one note per cart, shown under Your orders.
const PAID_KEY = 'tactile:paid';
export interface PaidNote {
  cart: string;
  paidAt: string;
  signs: number;
  paidCents?: number;
  // the signs paid for, so the order shows their pictures
  lines?: CartLine[];
  // the cart's own token: it finds the order made from this cart, with no link
  token?: string;
}
export function paidNotes(): PaidNote[] {
  return Object.values(stored<PaidNote>(PAID_KEY));
}

// A design record being created: the id and token it was sent with. A create
// that never answered is tried again under the same id, so the shop keeps one
// record for the design however often it is sent.
const CREATING_KEY = 'tactile:design-creating';
interface Creating {
  lid: string;
  token: string;
  revision: number;
  buildHash: string;
}
const designUrl = (lid: string) => `${SUBMISSIONS_REALM}SignDesign/${lid}`;

// the build hash of the design's last back-office record in this browser, or '' when it has none
export function recordedHash(designId: string): string {
  return records()[designId]?.buildHash ?? '';
}

export async function saveDesignRecord(
  line: CartLine,
  history: { rev: string; note: string; at?: string }[],
  ms = QUICK_MS,
) {
  let all = records();
  let known = all[line.designId];
  let hash = line.buildHash ?? '';
  let price = priceHash(line);
  if (known && known.buildHash === hash && known.url)
    return { url: known.url, revision: known.revision };
  // a create of this same design that was sent before and never answered
  let creating: Creating | undefined =
    stored<Creating>(CREATING_KEY)[line.designId];
  if (creating?.buildHash !== hash) creating = undefined;
  // the shop moves the revision itself when what sets the price changes (saveDesign, PRICE_RULE);
  // this browser counts the same way. A record from before the rule moves once, as the shop's does.
  let samePrice = samePriceAs(known?.priceHash, line);
  let revision =
    creating?.revision ?? (known ? known.revision + (samePrice ? 0 : 1) : 1);
  let payload = {
    variantSku: line.variantSku,
    title: line.title,
    tactileText: (line.tactile ?? []).join('\n'),
    visualText: (line.visual ?? []).join('\n'),
    pictogram: line.pictogram ?? '',
    widthIn: line.widthIn,
    heightIn: line.heightIn,
    backingColor: line.backingColor,
    raisedColor: line.raisedColor,
    inlayColor: line.inlayColor,
    braille: line.braille,
    adaReady: line.adaReady,
    source: line.source,
    paramValues: line.paramValues,
    logoSvg: line.logoSvg ?? '',
    logoMode: line.logoMode ?? '',
    logoSize: line.logoSize ?? '',
    logoColor: line.logoColor ?? '',
    historyJson: JSON.stringify(history.slice(-40)),
    buildHash: hash,
    savedAt: new Date().toISOString(),
  };
  let token = known?.token || creating?.token || newToken();
  let lid = creating?.lid ?? globalThis.crypto.randomUUID();
  // the earlier create may have landed: saving to its address finds out
  let url = known?.url ?? (creating ? designUrl(lid) : '');
  if (url) {
    let response = await timedFetch(
      `${await realmRoot()}_operations`,
      {
        method: 'POST',
        headers: { 'Content-Type': OPS_TYPE, Accept: OPS_TYPE },
        body: JSON.stringify({
          'boxel:operations': [
            {
              op: 'invoke',
              'boxel:name': 'saveDesign',
              href: url,
              data: { designToken: token, ...payload },
            },
          ],
        }),
      },
      ms,
    );
    // no record at that address: create it. To a visitor the shop answers 401
    // for a record that isn't there; an address only guessed at may be refused any way.
    if (
      response.status === 404 ||
      response.status === 401 ||
      (!known?.url && !response.ok)
    )
      url = '';
    else if (!response.ok)
      throw new Error(`design not saved (${response.status})`);
  }
  if (!url) {
    store<Creating>(CREATING_KEY, line.designId, {
      lid,
      token,
      revision,
      buildHash: hash,
    });
    let response = await timedFetch(
      SUBMISSIONS_REALM,
      {
        method: 'POST',
        headers: {
          'Content-Type': 'application/vnd.card+json',
          Accept: 'application/vnd.card+json',
        },
        body: JSON.stringify({
          data: {
            type: 'card',
            lid,
            attributes: {
              ...payload,
              revision,
              designId: line.designId,
              designToken: token,
              sku: line.sku,
              skuRevision: line.skuRevision,
              createdAt: payload.savedAt,
              priceRule: PRICE_RULE,
              accountKey: account.load().key || null,
            },
            meta: {
              adoptsFrom: {
                module: `${SUBMISSIONS_REALM}office/sign-design`,
                name: 'SignDesign',
              },
            },
          },
        }),
      },
      ms,
    );
    // 409: the record is already there under this id, from the create that never answered
    if (response.status === 409) url = designUrl(lid);
    else if (!response.ok)
      throw new Error(`design not created (${response.status})`);
    else url = (await response.json())?.data?.id ?? '';
  }
  store<Creating>(CREATING_KEY, line.designId, undefined);
  // read again: saves running in parallel (Team order's "Add all") each wrote while this one waited
  let latest = records();
  latest[line.designId] = {
    url,
    token,
    revision,
    buildHash: hash,
    priceHash: price,
  };
  try {
    globalThis.localStorage?.setItem(RECORDS_KEY, JSON.stringify(latest));
  } catch {
    // storage unavailable
  }
  // the order emails show this picture; not awaited, so a slow draw never holds up the save
  if (url) void savePicture(url, token ?? '', line);
  return { url, revision };
}

// The revision this browser last saved the design at, when what is on screen
// is still that revision: the same build, or only its words, colors or logo changed
// (PRICE_RULE). Otherwise undefined.
// Another device has no record of the design: a cart line of it (the cart
// follows the account) at the same size, style and program says which revision it is.
export function recordedRevision(
  line: CartLine,
  lines: CartLine[] = cart.lines,
): number | undefined {
  let known = records()[line.designId];
  if (
    known?.url &&
    (known.buildHash === (line.buildHash ?? '') ||
      samePriceAs(known.priceHash, line))
  )
    return known.revision;
  let price = priceHash(line);
  let inCart = lines.find(
    (l) =>
      l.designId === line.designId &&
      Number(l.designRevision) > 0 &&
      priceHash(l) === price,
  );
  return inCart ? Number(inCart.designRevision) : undefined;
}

const PRICE_REQUESTS_KEY = 'tactile:price-requests';

// The design revision this browser last asked a price for, if any.
export function priceRequestOf(designId: string): number | undefined {
  let asked = stored<unknown>(PRICE_REQUESTS_KEY)[designId];
  return typeof asked === 'number' ? asked : undefined;
}

// A design opened from its price email on a device that never saved it: the
// email carries its record's address (rec) and its key. A visitor may read a
// design a price was asked for by its address; the page shows it only when the
// key is the design's own. Once read, this browser keeps the design's record
// and its asked revision as the one that made it does. Answers the record's attributes, or null.
const REC_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export async function openDesignByKey(
  designId: string,
  rec: string,
  token: string,
): Promise<Record<string, any> | null> {
  if (!designId || !REC_RE.test(rec) || token.length < 8) return null;
  let response = await timedFetch(designUrl(rec), {
    headers: { Accept: 'application/vnd.card+json' },
  });
  if (!response.ok) return null;
  let row = (await response.json().catch(() => null))?.data;
  if (
    row?.attributes?.designId !== designId ||
    row.attributes.designToken !== token
  )
    return null;
  let a = row?.attributes;
  if (!a || !row.id || !(Number(a.revision) > 0)) return null;
  let latest = records();
  latest[designId] = {
    url: row.id,
    token,
    revision: Number(a.revision),
    buildHash: a.buildHash ?? '',
    priceHash: priceHash(a),
  };
  try {
    globalThis.localStorage?.setItem(RECORDS_KEY, JSON.stringify(latest));
  } catch {
    // storage unavailable: the page still shows it, this once
  }
  if (Number(a.priceRequestedRevision) > 0)
    store<number>(
      PRICE_REQUESTS_KEY,
      designId,
      Number(a.priceRequestedRevision),
    );
  return a;
}

// A price request this browser is still sending: the page shows it as
// requested at once, and nothing sends it a second time meanwhile.
const SENDING_KEY = 'tactile:price-sending';
interface Sending {
  buildHash: string;
  at: number;
}
export function priceSendingOf(designId: string, hash: string | undefined) {
  let s = stored<Sending>(SENDING_KEY)[designId];
  return Boolean(
    s && s.buildHash === (hash ?? '') && Date.now() - s.at < REQUEST_LIMIT_MS,
  );
}
const sending = new Map<
  string,
  Promise<{ url: string; revision: number; emailed?: boolean }>
>();

// "Ask us to confirm the price": saves the design (a new revision only if it
// changed) and asks the shop's staff to price that revision. Sends no amount;
// staff set it. One request per design version at a time: asking again while
// one is on its way answers with that one.
// email: where we tell the shopper about the price; '' sends no email
export function requestDesignPrice(
  line: CartLine,
  history: { rev: string; note: string; at?: string }[],
  email = '',
) {
  let hash = line.buildHash ?? '';
  let key = `${line.designId}|${hash}`;
  let running = sending.get(key);
  if (!running) {
    store<Sending>(SENDING_KEY, line.designId, {
      buildHash: hash,
      at: Date.now(),
    });
    running = sendPriceRequest(line, history, email).finally(() => {
      sending.delete(key);
      store<Sending>(SENDING_KEY, line.designId, undefined);
    });
    sending.set(key, running);
  }
  return running;
}

async function sendPriceRequest(
  line: CartLine,
  history: { rev: string; note: string; at?: string }[],
  email: string,
) {
  let saved = await saveDesignRecord(line, history, REQUEST_LIMIT_MS);
  let token = records()[line.designId]?.token;
  let response = await timedFetch(
    `${await realmRoot()}_operations`,
    {
      method: 'POST',
      headers: { 'Content-Type': OPS_TYPE, Accept: OPS_TYPE },
      body: JSON.stringify({
        'boxel:operations': [
          {
            op: 'invoke',
            'boxel:name': 'requestPrice',
            href: saved.url,
            data: {
              designToken: token,
              revision: saved.revision,
              requestedAt: new Date().toISOString(),
            },
          },
          ...(email
            ? [
                {
                  op: 'invoke',
                  'boxel:name': 'setContactEmail',
                  href: saved.url,
                  data: { designToken: token, contactEmail: email },
                },
              ]
            : []),
        ],
      }),
    },
    REQUEST_LIMIT_MS,
  );
  if (!response.ok)
    throw new Error(
      'The shop didn’t accept the request. Try again in a few minutes.',
    );
  store<number>(PRICE_REQUESTS_KEY, line.designId, saved.revision);
  // awaited here: the price emails go next and show it
  if (email) await savePicture(saved.url, token ?? '', line);
  let emailed = email ? await emailPriceAsk(saved.url, token ?? '') : false;
  return { ...saved, emailed };
}

// The sign's picture for the price emails, drawn here and kept on the design
// (setPicture). On its own request, and any failure is dropped: the emails then go without it.
async function savePicture(url: string, token: string, line: CartLine) {
  try {
    let picturePng = await pngOf(designPicture(line as any));
    if (!picturePng) return;
    await timedFetch(`${await realmRoot()}_operations`, {
      method: 'POST',
      headers: { 'Content-Type': OPS_TYPE, Accept: OPS_TYPE },
      body: JSON.stringify({
        'boxel:operations': [
          {
            op: 'invoke',
            'boxel:name': 'setPicture',
            href: url,
            data: { designToken: token, picturePng },
          },
        ],
      }),
    });
  } catch {
    // no picture this time
  }
}

// A callApi answers the vendor's own status inside a 200; true only for a 2xx from Resend.
const vendorOk = (body: any): boolean => {
  let result = body?.['atomic:results']?.[0];
  let status = Number((result?.callApi ?? result)?.status);
  return status >= 200 && status < 300;
};

// Emails the shopper ("we got your price request") and the shop, then notes the
// revision as emailed, so they go once per revision (the realm's policy refuses
// a second). Each callApi travels alone. Answers whether the shopper's email
// went; a failed email never undoes the request.
async function emailPriceAsk(url: string, token: string): Promise<boolean> {
  let invoke = async (name: string, data: Record<string, unknown> = {}) => {
    try {
      let r = await timedFetch(`${await realmRoot()}_operations`, {
        method: 'POST',
        headers: { 'Content-Type': OPS_TYPE, Accept: OPS_TYPE },
        body: JSON.stringify({
          'boxel:operations': [
            { op: 'invoke', 'boxel:name': name, href: url, data },
          ],
        }),
      });
      let body = await r.json().catch(() => null);
      return r.ok && (name.startsWith('email') ? vendorOk(body) : true);
    } catch {
      return false;
    }
  };
  let shopper = await invoke('emailPriceAsked');
  let shop = await invoke('emailPriceAlert');
  if (!shopper || !shop)
    console.warn('price request email not sent', { shopper, shop });
  await invoke('markPriceAskEmailed', { designToken: token });
  return shopper;
}

// One cart for the whole site, whichever sign page the shopper is on.
export const cart = new Cart();

// Saves every design this browser holds but the back office doesn't yet, so it
// joins the account. A draft keeps what its editor needs to reopen it.
async function saveDraftRecords() {
  let saved = records();
  let index: any[] = [];
  try {
    index = JSON.parse(
      globalThis.localStorage?.getItem('tactile:designs') ?? '[]',
    );
  } catch {
    return;
  }
  // a design opened from the account on another device has no record here, but the account already holds it
  let held = new Set<string>();
  try {
    let { designs } = await account.contents();
    for (let d of designs)
      if (d.attributes.designId) held.add(d.attributes.designId);
  } catch {
    // account unreadable: save them all rather than lose one
  }
  for (let e of Array.isArray(index) ? index : []) {
    if (!e?.id || saved[e.id] || held.has(e.id)) continue;
    let doc: any = {};
    try {
      doc =
        JSON.parse(
          globalThis.localStorage?.getItem(`tactile:design:${e.id}`) ?? '{}',
        ) ?? {};
    } catch {
      // unreadable draft: saved from its index entry alone
    }
    let sku = doc.sku ?? e.sku;
    let paramValues =
      sku === 'make-your-own'
        ? JSON.stringify(doc.state ?? {})
        : String(doc.paramValues ?? '{}');
    let parts = [
      doc.source,
      paramValues,
      doc.backingColor,
      doc.raisedColor,
      doc.inlayColor,
      doc.logoSvg,
      doc.logoMode,
      doc.logoSize,
      doc.logoColor,
    ];
    let line = {
      ...doc,
      designId: e.id,
      sku,
      skuRevision: doc.skuRevision ?? 0,
      variantSku: '',
      title: doc.title || e.title || 'Design',
      source: doc.source ?? '',
      paramValues,
      buildHash: buildHash(['draft', ...parts]),
    } as unknown as CartLine;
    await saveDesignRecord(line, [
      {
        rev: 'draft',
        note: 'Saved when signing out',
        at: new Date().toISOString(),
      },
    ]);
  }
}

// What a shopper reads when the shop didn't take the cart: whose side it is on,
// that nothing was lost, and that trying again is safe.
export const CART_NOT_SAVED =
  'We couldn’t save your cart to the shop just now. It is still in this browser, so nothing is lost. Try again in a moment.';

// Everything Tactile keeps in this browser about the shopper.
const DEVICE_KEYS = [
  'tactile:account',
  'tactile:cart',
  'tactile:carts',
  'tactile:designs',
  RECORDS_KEY,
  CREATING_KEY,
  SENDING_KEY,
  PRICE_REQUESTS_KEY,
  PAID_KEY,
];

// Signs this browser out leaving nothing personal on it: the cart and every
// design are saved to the account first, and storage is cleared only once
// that worked. Throws (clearing nothing) when the save fails.
export async function signOutDevice() {
  await cart.flush();
  if (cart.sync === 'offline') throw new Error(CART_NOT_SAVED);
  await saveDraftRecords();
  await account.claimAll();
  try {
    let all = globalThis.localStorage;
    let designKeys = Object.keys(all ?? {}).filter((k) =>
      k.startsWith('tactile:design:'),
    );
    for (let k of [...DEVICE_KEYS, ...designKeys]) all?.removeItem(k);
  } catch {
    // storage unavailable: nothing was kept
  }
  account.signOut();
}
