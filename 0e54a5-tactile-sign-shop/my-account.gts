import { CardDef, Component, contains, field } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { realmURL } from '@cardstack/runtime-common';
import UserIcon from '@cardstack/boxel-icons/user';
import { Button } from '@cardstack/pretui/components/button';
import { Field } from '@cardstack/pretui/components/field';
import { Input as TextInput } from '@cardstack/pretui/components/input';
import { CopyButton } from '@cardstack/pretui/components/copy-button';
import { fn } from '@ember/helper';
import { eq } from '@cardstack/boxel-ui/helpers';
import { account, designOp, type Row } from './ada/account';
import { designPicture } from './ada/sign-art';
import { AlertDialog } from '@cardstack/pretui/components/alert-dialog';
import {
  cart,
  isPrerender,
  newLineId,
  signOutDevice,
  priceRequestOf,
  paidNotes,
  CART_NOT_SAVED,
  MOUNTINGS,
  type CartLine,
} from './ada/cart';
import { savedBreakdown } from './ada/pay';
import { Toaster, ToastStore } from '@cardstack/pretui/components/toaster';
import { restartableTask } from 'ember-concurrency';
import { Alert } from '@cardstack/pretui/components/alert';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import { LoadFonts } from './ada/fonts';
import { DocumentScroll } from './ada/document-scroll';
import { ShopHeader } from './ada/shop-header';
import { isShopOwner } from './ada/owner';
import { OwnerNotice } from './ada/owner-notice';
import { ShareHead } from './ada/share-head';
import { orderHref, pageHref, signHref } from './ada/routes';
import {
  ORDER_WHO,
  approvedHere,
  keepFresh,
  loadOrder,
  nextFor,
  orderKeyFor,
  orderSteps,
  rememberOrderKey,
  statusIdFor,
  type OrderView,
} from './ada/order-status';
import { PageIntro } from './ada/page-intro';
import { Chip } from '@cardstack/pretui/components/chip';
import { StepList } from '@cardstack/pretui/components/step-list';
import {
  designPrices,
  designPriceKey,
  hasShopPrice,
  priceComparison,
} from './ada/design-prices';
import { priceStateOf } from './ada/price-quote';
import { estimatePrice, dollars } from './ada/pricing';
import { APP_ROOT } from './ada/realm-root';

// a custom design's price at a glance; `cartLine` is set when it is priced and can go in the cart
interface PriceRow {
  label: string;
  tone: 'neutral' | 'info' | 'success' | 'warning';
  detail: string;
  ready: boolean;
  cartLine?: CartLine;
}
interface DesignRow {
  price?: PriceRow;
  key: string;
  name: string;
  kind: string;
  edited: string;
  editHref: string;
  line?: CartLine;
  local?: boolean;
  record?: boolean;
  img?: string;
  url?: string;
  token?: string;
  inCart?: boolean;
}
interface RemovedRow {
  key: string;
  name: string;
  img: string;
  left: string;
  url: string;
  token: string;
}

// removed designs stay restorable this long; the cleanup rule (CS-15425) uses the same number
const TRASH_DAYS = 30;
const DAY_MS = 86_400_000;

// a saved design record as the cart line the editor and the pictures read
const lineOfRecord = (a: Record<string, any>) =>
  ({
    ...a,
    tactile: String(a.tactileText ?? '')
      .split('\n')
      .filter(Boolean),
    visual: String(a.visualText ?? '')
      .split('\n')
      .filter(Boolean),
    template: null,
    addedAt: a.savedAt,
  }) as unknown as CartLine;

// The steps of an order the shop has not made yet: paid, and being prepared.
const ORDER_STEPS = [
  { label: 'Paid' },
  { label: 'Being prepared' },
  { label: 'Printing' },
  { label: 'Out for delivery' },
];
// an order shows this many signs; the rest are counted
const ORDER_SIGNS_SHOWN = 3;

// a cart's saved lines; none when they can't be read
const linesOf = (json: unknown): CartLine[] => {
  try {
    let lines = JSON.parse(String(json || '[]'));
    return Array.isArray(lines) ? lines : [];
  } catch {
    return [];
  }
};

const pictureOf = (line?: CartLine) =>
  line?.backingColor ? designPicture(line) : undefined;
// the drawing Make your own keeps with a draft in this browser
const draftPicture = (id: string): string | undefined => {
  try {
    return (
      JSON.parse(
        globalThis.localStorage?.getItem(`tactile:design:${id}`) ?? 'null',
      )?.picture || undefined
    );
  } catch {
    return undefined;
  }
};

const dayOf = (iso: string | undefined, prefix: string) => {
  let at = new Date(iso ?? '');
  return Number.isNaN(at.getTime())
    ? ''
    : `${prefix} ${at.toLocaleDateString('en-US', { month: 'short', day: 'numeric' })}`;
};

class MyAccountPage extends Component<typeof MyAccount> {
  account = account.load();
  shop = cart.load();
  @tracked carts: Row[] = [];
  @tracked kit: Row | null = null;
  @tracked records: Row[] = [];
  @tracked loadError = '';
  @tracked signInError = '';
  @tracked errorTitle = 'Could not sign in';
  // the design being put in the cart, and why the last one could not be
  // the shop's own record of each paid cart's order, once staff have made it: cart -> its public status
  @tracked followed: Record<string, { id: string; order: OrderView }> = {};
  @tracked reordering = '';
  @tracked reorderError = '';
  @tracked pastedLink = '';
  @tracked busy = false;
  @tracked signingOut = false;
  @tracked signOutError = '';
  // bumped when this browser's designs change, so the list reads them again
  @tracked localRev = 0;
  // this page's own removes, restores and deletes, shown before the account reads them back:
  // design id -> removedAt ('' = restored) and the ids deleted forever
  @tracked marks: Record<string, string> = {};
  @tracked deleted: string[] = [];
  // the design waiting on "in your cart?" and the removed one waiting on "delete forever?"
  @tracked askCart: DesignRow | null = null;
  @tracked askDelete: RemovedRow | null = null;
  toasts = new ToastStore();

  constructor(owner: any, args: any) {
    super(owner, args);
    // a sign-in link carries the account key; take it, then drop it from the address bar
    let url = new URL(globalThis.location?.href ?? 'about:blank');
    let key = url.searchParams.get('account');
    if (key) {
      url.searchParams.delete('account');
      globalThis.history?.replaceState(null, '', url.href);
    }
    // after this render: both change tracked state the template has already read
    // the owner sees a notice, not the account: nothing to load or sign in
    if (isPrerender() || this.owner) return;
    // an order card left open follows its order
    keepFresh(this, this.follow);
    Promise.resolve().then(() =>
      key ? this.run(() => this.account.signIn(key!)) : this.reload(),
    );
  }

  private async run(
    step: () => Promise<void>,
    errorTitle = 'Could not sign in',
  ) {
    if (this.busy) return;
    this.busy = true;
    this.signInError = '';
    this.errorTitle = errorTitle;
    try {
      await step();
    } catch (e: any) {
      this.signInError = String(e?.message ?? e);
    } finally {
      this.busy = false;
    }
    await this.reload();
    // shortcut: carts claimed just now can index after the account does; one later look catches them. Upgrade if a write ever waits for its dependents.
    // Until it has, the lists read as loading, not as empty.
    this.settling = true;
    setTimeout(async () => {
      try {
        await this.reload();
      } finally {
        this.settling = false;
      }
    }, 2500);
  }
  @tracked settling = false;

  // running (or not started, as in the prerendered page) = loading; never "no orders" before it is known
  get loading() {
    return !this.loadTask.last || this.loadTask.isRunning || this.settling;
  }

  loadTask = restartableTask(async () => {
    this.loadError = '';
    try {
      if (!this.account.signedIn) {
        this.carts = [];
        this.kit = null;
        this.records = [];
        return;
      }
      let { carts, designs, kit } = await this.account.contents();
      this.carts = carts;
      this.records = designs;
      this.kit = kit;
      // the account's open cart becomes this browser's cart (on a second device too)
      await this.shop.refresh();
    } catch (e: any) {
      this.loadError = String(e?.message ?? e);
    } finally {
      if (!isPrerender()) {
        this.loadPrices();
        this.follow();
      }
    }
  });

  reload = () => this.loadTask.perform();

  // What the shopper has paid for, newest first: the account's carts that
  // were paid, and the notes this browser kept at payment (all a guest has).
  get orders() {
    let fromAccount = this.carts
      .filter((c) => c.attributes.stripeSession)
      .map((c) => ({
        key: String(c.id),
        paidAt: String(c.attributes.savedAt ?? ''),
        signs: Number(c.attributes.itemCount) || 0,
        cents: savedBreakdown(c.attributes.checkoutJson)?.totalCents,
        checked: c.attributes.paymentCheck === 'ordered',
        lines: linesOf(c.attributes.itemsJson),
        token: String(c.attributes.cartToken ?? ''),
      }));
    let known = new Set(fromAccount.map((o) => o.key));
    let fromHere = paidNotes()
      .filter((n) => !known.has(n.cart))
      .map((n) => ({
        key: n.cart,
        paidAt: n.paidAt,
        signs: n.signs,
        cents: n.paidCents,
        checked: false,
        lines: n.lines ?? [],
        token: n.token ?? '',
      }));
    return [...fromAccount, ...fromHere]
      .sort((a, b) => b.paidAt.localeCompare(a.paidAt))
      .map((o) => ({
        key: o.key,
        token: o.token,
        count: o.signs === 1 ? '1 sign' : `${o.signs} signs`,
        total: o.cents ? dollars(o.cents) : '',
        when: dayOf(o.paidAt, 'Paid'),
        chip: o.checked ? 'Order being prepared' : 'Payment received',
        tone: (o.checked ? 'success' : 'info') as
          | 'success'
          | 'info'
          | 'warning',
        status: o.checked
          ? 'Waiting on us: we’re preparing your order.'
          : 'Waiting on us: we check your payment, then prepare your order.',
        steps: ORDER_STEPS,
        current: 1,
        proofHref: '',
        orderHref: '',
        number: '',
        // once the shop has made the order, the card follows the order itself
        ...this.liveOrder(o.key, o.token),
        items: o.lines.slice(0, ORDER_SIGNS_SHOWN).map((l) => ({
          id: l.id,
          img: pictureOf(l),
          title: l.title || 'Sign',
          detail: `${l.variantLabel ? `${l.variantLabel} · ` : ''}Qty ${Number(l.qty) || 1}`,
        })),
        more: Math.max(0, o.lines.length - ORDER_SIGNS_SHOWN),
      }));
  }

  // What the order card shows once the shop's order exists: its real step, who
  // acts next, and the way to the final preview when one waits on the shopper.
  private liveOrder(cart: string, token: string) {
    let live = this.followed[cart];
    // before the first look has answered, the card says so and does not show a guessed step
    if (!live)
      return this.followPending && token
        ? {
            chip: 'Checking your order…',
            tone: 'info' as const,
            status: 'Checking where your order is…',
          }
        : {};
    let { status, proof } = live.order;
    // approved in this browser: the shop's public record catches up when staff open the order
    if (status === 'proof ready' && approvedHere(live.order.id))
      status = 'approved';
    let ready = status === 'proof ready';
    let chip = ready
      ? 'Final preview ready'
      : status === 'paid'
        ? proof.needed
          ? 'Final preview being made'
          : 'Going to print'
        : status === 'approved'
          ? 'Approved'
          : status === 'printing'
            ? 'Printing'
            : 'Out for delivery';
    return {
      chip,
      tone: (ready ? 'warning' : status === 'shipped' ? 'success' : 'info') as
        | 'success'
        | 'info'
        | 'warning',
      status: `${ORDER_WHO[status] ?? 'Waiting on us'}: ${nextFor(status, proof.needed, live.order.deliveryBy)}`,
      ...orderSteps(status, proof.needed, 'shopper'),
      proofHref: ready ? orderHref(this.realm, 'proof', live.id) : '',
      orderHref: orderHref(this.realm, 'order', live.id),
      number: live.order.orderNumber,
    };
  }
  // Looks for each paid cart's order. The cart's own token gives the order key
  // and the address of its public status, so nobody has to send a link.
  // true until the first look at the shop's orders has finished
  @tracked followPending = true;
  follow = async () => {
    await Promise.all(
      this.orders
        .filter((o) => o.token)
        .map(async (o) => {
          try {
            let key = await orderKeyFor(o.token);
            let id = await statusIdFor(key);
            let order = await loadOrder(id);
            if (!order) return;
            rememberOrderKey(id, key);
            this.followed = { ...this.followed, [o.key]: { id, order } };
          } catch {
            // not reachable now: the card keeps its last known state
          }
        }),
    );
    this.followPending = false;
  };

  // A signed-in browser's saved designs were all claimed by the account, so one the
  // account no longer lists is gone from the shop. A guest can't tell: the shop answers
  // 401 for a missing design and an existing one alike.
  private staleIds(): string[] {
    if (!this.account.signedIn) return [];
    let saved: Record<string, unknown> = {};
    try {
      saved =
        JSON.parse(
          globalThis.localStorage?.getItem('tactile:design-records') ?? '{}',
        ) ?? {};
    } catch {
      return [];
    }
    let held = new Set(this.records.map((r) => r.attributes.designId));
    return Object.keys(saved).filter((id) => !held.has(id));
  }

  createAccount = () =>
    this.run(() => this.account.create(), 'Could not make your account');
  signInWithLink = (e: Event) => {
    e.preventDefault();
    let key = '';
    try {
      key = new URL(this.pastedLink.trim()).searchParams.get('account') ?? '';
    } catch {
      // not a link: checked below
    }
    this.run(() => this.account.signIn(key));
  };
  setPasted = (v: string) => (this.pastedLink = v);
  // Saves the cart and designs to the account, then clears this browser and starts it fresh.
  signOut = async () => {
    if (this.signingOut) return;
    this.signingOut = true;
    this.signOutError = '';
    try {
      await signOutDevice();
      globalThis.location.reload();
    } catch (e: any) {
      this.signOutError = String(e?.message ?? e);
      this.signingOut = false;
    }
  };

  // A guest's design held only by this browser: gone from here, with Undo.
  removeLocal = (d: DesignRow, putBack?: () => void) => {
    let ls = globalThis.localStorage;
    let keys = [
      `tactile:design:${d.key}`,
      'tactile:designs',
      'tactile:design-records',
    ];
    let before = keys.map((k) => ls?.getItem(k) ?? null);
    try {
      ls?.removeItem(keys[0]);
      let index = JSON.parse(before[1] ?? '[]').filter(
        (x: any) => x?.id !== d.key,
      );
      ls?.setItem(keys[1], JSON.stringify(index));
      let recs = JSON.parse(before[2] ?? '{}');
      delete recs[d.key];
      ls?.setItem(keys[2], JSON.stringify(recs));
    } catch {
      putBack?.();
      return;
    }
    this.localRev++;
    this.toasts.show({
      id: 'removed',
      title: `Removed ${d.name} from this device`,
      duration: 6,
      actionLabel: 'Undo',
      onAction: () => {
        keys.forEach((k, i) =>
          before[i] == null ? ls?.removeItem(k) : ls?.setItem(k, before[i]!),
        );
        putBack?.();
        this.localRev++;
      },
    });
  };

  get signInLink() {
    return this.account.linkFor(pageHref(this.realm, 'account'));
  }

  private linesOf(row: Row): CartLine[] {
    try {
      let lines = JSON.parse(row.attributes.itemsJson ?? '[]');
      return Array.isArray(lines) ? lines : [];
    } catch {
      return [];
    }
  }

  private editorHref(sku: string, designId: string) {
    let url = new URL(
      sku === 'make-your-own'
        ? pageHref(this.realm, 'make')
        : signHref(this.realm, sku),
    );
    url.searchParams.set('design', designId);
    return url.href;
  }

  // the account's designs (newest line per design across its carts), then any only this browser has
  // this browser's saved design records: id -> { url, token }
  private get localRecords(): Record<
    string,
    { url?: string; token?: string; revision?: number }
  > {
    this.localRev;
    try {
      return (
        JSON.parse(
          globalThis.localStorage?.getItem('tactile:design-records') ?? '{}',
        ) ?? {}
      );
    } catch {
      return {};
    }
  }

  private get recordById() {
    return new Map(
      this.records
        .filter((r) => r.attributes.designId)
        .map((r) => [r.attributes.designId as string, r]),
    );
  }

  // when a design went in the trash ('' = not removed), this page's own changes first
  private removedAtOf(id: string) {
    if (id in this.marks) return this.marks[id];
    return String(this.recordById.get(id)?.attributes.removedAt ?? '');
  }
  private isGone(id: string) {
    return (
      this.deleted.includes(id) ||
      Boolean(this.recordById.get(id)?.attributes.deleteNow)
    );
  }

  // where the design's record is and the token that proves it is this shopper's
  private recordOf(id: string, line?: CartLine) {
    let row = this.recordById.get(id);
    let local = this.localRecords[id] ?? {};
    return {
      url: row?.id ?? line?.designUrl ?? local.url,
      token: row?.attributes.designToken || local.token,
    };
  }

  get designs(): DesignRow[] {
    let seen = new Map<string, DesignRow>();
    let out = (id: string) =>
      seen.has(id) || this.isGone(id) || Boolean(this.removedAtOf(id));
    for (let row of this.carts) {
      for (let line of this.linesOf(row)) {
        if (!line?.designId || out(line.designId)) continue;
        seen.set(line.designId, {
          key: line.designId,
          name: line.title || 'Design',
          kind: line.templateLabel || line.sku,
          edited: dayOf(line.addedAt, 'Added'),
          editHref: this.editorHref(line.sku, line.designId),
          line,
          img: pictureOf(line),
          ...this.recordOf(line.designId, line),
        });
      }
    }
    // saved design records, for designs no cart of the account holds
    for (let { attributes: a } of this.records) {
      if (!a.designId || !a.sku || out(a.designId)) continue;
      let line = lineOfRecord(a);
      seen.set(a.designId, {
        key: a.designId,
        name: a.title || 'Design',
        kind: a.sku === 'make-your-own' ? 'Made your own' : a.sku,
        edited: dayOf(a.savedAt, 'Saved'),
        editHref: this.editorHref(a.sku, a.designId),
        line,
        record: true,
        img: pictureOf(line),
        ...this.recordOf(a.designId, line),
      });
    }
    let local: any[] = [];
    this.localRev;
    let stale = this.loading ? [] : this.staleIds();
    try {
      local = JSON.parse(
        globalThis.localStorage?.getItem('tactile:designs') ?? '[]',
      );
    } catch {
      // storage unavailable: no designs from this browser
    }
    for (let d of Array.isArray(local) ? local : []) {
      if (!d?.id || !d?.sku || out(d.id) || stale.includes(d.id)) continue;
      let inCart = this.shop.openLines.find((l) => l.designId === d.id);
      // the editor keeps a draft of every design opened and changed; only one saved to the shop (it has a record) or in the cart is the shopper's
      if (!this.localRecords[d.id] && !inCart) continue;
      seen.set(d.id, {
        key: d.id,
        name: d.title || 'Design',
        kind: d.sku === 'make-your-own' ? 'Made your own' : d.sku,
        edited: dayOf(d.at, 'Saved'),
        editHref: this.editorHref(d.sku, d.id),
        local: true,
        img: pictureOf(inCart) ?? draftPicture(d.id),
      });
    }
    // a design already in the cart shows the cart: adding it again would make a second line
    let inCart = new Set(this.shop.openLines.map((l) => l.designId));
    return [...seen.values()].map((d) => ({
      ...d,
      price: this.priceOf(d),
      inCart: inCart.has(d.key),
    }));
  }

  // the revision a design is at, and the one a price was asked for: the account's record first, then this browser's
  private revisionsOf(d: DesignRow) {
    let a = this.recordById.get(d.key)?.attributes;
    let rev =
      Number(a?.revision) ||
      this.localRecords[d.key]?.revision ||
      d.line?.designRevision ||
      undefined;
    let asked =
      Number(a?.priceRequestedRevision) || priceRequestOf(d.key) || undefined;
    return { rev, asked };
  }

  // a made-to-order design's price state; a catalog size has none
  private priceOf(d: DesignRow): PriceRow | undefined {
    let custom = d.line
      ? !hasShopPrice(d.line.variantSku)
      : d.kind === 'Made your own';
    if (!custom) return undefined;
    let { rev, asked } = this.revisionsOf(d);
    let prices = designPrices.prices;
    let price = rev ? prices[designPriceKey(d.key, rev)] : undefined;
    let earlier =
      asked && asked !== rev ? prices[designPriceKey(d.key, asked)] : undefined;
    let estimateCents = d.line?.widthIn
      ? estimatePrice(d.line.widthIn, d.line.heightIn, d.line.logoSvg ? 3 : 2)
          .priceCents
      : undefined;
    let estimate = estimateCents ? `About ${dollars(estimateCents)}` : '';
    switch (priceStateOf(rev, asked, !!price)) {
      case 'priced': {
        let cartLine =
          d.line && d.url
            ? ({
                ...d.line,
                designId: d.key,
                designUrl: d.url,
                designRevision: rev,
                priceCents: price!.amount,
                mounting: d.line.mounting || MOUNTINGS[0],
                location: d.line.location ?? '',
              } as CartLine)
            : undefined;
        let { line, reason } = priceComparison(
          price!.amount,
          estimateCents,
          price!.reason,
        );
        return {
          label: `Price ready · ${dollars(price!.amount)}`,
          tone: 'success',
          detail: reason ? `${line} ${reason}` : line,
          ready: true,
          cartLine,
        };
      }
      case 'requested':
        return {
          label: 'Waiting for our price',
          tone: 'info',
          detail: estimate
            ? `${estimate}. We’re confirming it.`
            : 'We’re confirming it.',
          ready: false,
        };
      case 'changed':
        return {
          label: earlier ? 'Changed since priced' : 'Changed since you asked',
          tone: 'warning',
          detail: 'Open it and ask us to confirm the new price.',
          ready: false,
        };
      default:
        return {
          label: 'Estimate only',
          tone: 'neutral',
          detail: estimate
            ? `${estimate}. Open it to ask us to confirm the price.`
            : 'Open it to ask us to confirm the price.',
          ready: false,
        };
    }
  }

  // reads the confirmed prices of the designs listed (and of the revision asked about, for "changed since priced")
  private loadPrices() {
    let keys = this.designs.flatMap((d) => {
      let { rev, asked } = this.revisionsOf(d);
      // the shop prices only a design someone asked about; reading a price that doesn't exist answers 401
      if (!asked) return [];
      return [rev, asked]
        .filter((r): r is number => !!r)
        .map((r) => designPriceKey(d.key, r));
    });
    for (let k of new Set(keys)) designPrices.load(k).catch(() => undefined);
  }

  // the account's trash, newest first; past 30 days a design leaves it by itself
  get removed(): RemovedRow[] {
    let now = Date.now();
    let rows: (RemovedRow & { at: number })[] = [];
    for (let r of this.records) {
      let a = r.attributes;
      if (!a.designId || this.isGone(a.designId)) continue;
      let at = new Date(this.removedAtOf(a.designId)).getTime();
      let left = Math.ceil((at + TRASH_DAYS * DAY_MS - now) / DAY_MS);
      if (Number.isNaN(at) || left <= 0) continue;
      let { url, token } = this.recordOf(a.designId);
      if (!url || !token) continue;
      rows.push({
        key: a.designId,
        name: a.title || 'Design',
        img: pictureOf(lineOfRecord(a)) ?? '',
        left: `${Math.min(left, TRASH_DAYS)} ${left === 1 ? 'day' : 'days'} left`,
        url,
        token,
        at,
      });
    }
    return rows.sort((x, y) => y.at - x.at);
  }

  private mark(id: string, removedAt: string) {
    this.marks = { ...this.marks, [id]: removedAt };
  }
  private failed(title: string, e: any) {
    this.toasts.show({
      title,
      message: String(e?.message ?? e),
      tone: 'danger',
      duration: 8,
    });
  }

  // Remove: a saved design goes to the trash (with Undo); one this browser alone holds is forgotten here.
  remove = (d: DesignRow) => {
    if (this.shop.openLines.some((l) => l.designId === d.key)) {
      this.askCart = d;
      return;
    }
    this.removeNow(d);
  };
  closeAskCart = (open: boolean) => {
    if (!open) this.askCart = null;
  };
  // "Remove it from the cart too": the cart lines come out, and Undo puts them back
  removeWithCart = () => {
    let d = this.askCart;
    this.askCart = null;
    if (!d) return;
    let lines = this.shop.lines.filter((l) => l.designId === d!.key);
    lines.forEach((l) => this.shop.remove(l.id));
    this.removeNow(d, () => lines.forEach((l) => this.shop.add(l)));
  };

  private removeNow(d: DesignRow, putBack?: () => void) {
    if (!this.account.signedIn || !d.url || !d.token) {
      this.removeLocal(d, putBack);
      return;
    }
    let { url, token } = d;
    let at = new Date().toISOString();
    this.mark(d.key, at);
    designOp('remove', url, { designToken: token, removedAt: at }).then(
      () =>
        this.toasts.show({
          id: 'removed',
          title: `Removed ${d.name}`,
          duration: 6,
          actionLabel: 'Undo',
          onAction: () => this.restore({ key: d.key, url, token }, putBack),
        }),
      (e) => {
        this.mark(d.key, '');
        putBack?.();
        this.failed(`Could not remove ${d.name}`, e);
      },
    );
  }

  restore = (
    r: { key: string; url: string; token: string },
    putBack?: () => void,
  ) => {
    let was = this.removedAtOf(r.key);
    this.mark(r.key, '');
    putBack?.();
    designOp('restore', r.url, { designToken: r.token }).catch((e) => {
      this.mark(r.key, was);
      this.failed('Could not restore the design', e);
    });
  };
  restoreRow = (r: RemovedRow) => this.restore(r);

  askDeleteForever = (r: RemovedRow) => (this.askDelete = r);
  closeAskDelete = (open: boolean) => {
    if (!open) this.askDelete = null;
  };
  // marked for deletion now; the cleanup rule deletes the record on its next run
  deleteForever = () => {
    let r = this.askDelete;
    this.askDelete = null;
    if (!r) return;
    this.deleted = [...this.deleted, r.key];
    designOp('deleteForever', r.url, {
      designToken: r.token,
      deleteNow: new Date().toISOString(),
    }).catch((e) => {
      this.deleted = this.deleted.filter((k) => k !== r!.key);
      this.failed(`Could not delete ${r!.name}`, e);
    });
  };

  // Opens a design from the account in its editor: the editor reads this browser's copy, so write it first.
  edit = (d: DesignRow) => {
    let line = d.line;
    if (line) {
      try {
        let copy =
          line.sku === 'make-your-own'
            ? {
                sku: 'make-your-own',
                designId: line.designId,
                title: line.title.replace(/ sign$/, ''),
                state: JSON.parse(line.paramValues || '{}'),
              }
            : {
                template: line.template,
                source: line.source,
                paramValues: line.paramValues,
                backingColor: line.backingColor,
                raisedColor: line.raisedColor,
                inlayColor: line.inlayColor,
                logoSvg: line.logoSvg,
                logoMode: line.logoMode,
                logoSize: line.logoSize,
                logoColor: line.logoColor,
                versions: [
                  {
                    v: 1,
                    minor: 0,
                    at: line.addedAt,
                    note: 'Opened from your account',
                    values: line.paramValues,
                  },
                ],
                sku: line.sku,
                skuRevision: line.skuRevision,
                designId: line.designId,
                title: line.title,
              };
        if (
          !globalThis.localStorage?.getItem(`tactile:design:${line.designId}`)
        ) {
          globalThis.localStorage?.setItem(
            `tactile:design:${line.designId}`,
            JSON.stringify(copy),
          );
        }
      } catch {
        // storage unavailable: the editor opens on its defaults
      }
    }
    globalThis.location.assign(d.editHref);
  };

  // Puts a copy of the design in the cart and goes to checkout; if the cart can't be saved, the copy comes out again.
  // a priced design goes in the cart at its confirmed price
  openCart = () => (this.shop.drawerOpen = true);
  addPriced = (d: DesignRow) =>
    this.reorderDesign({ ...d, line: d.price?.cartLine });

  reorderDesign = async (d: DesignRow) => {
    if (!d.line || this.reordering) return;
    this.reordering = d.key;
    this.reorderError = '';
    let id = newLineId();
    this.shop.add({ ...d.line, qty: 1, id, addedAt: new Date().toISOString() });
    try {
      // save before leaving: the cart's own save waits for a pause the navigation would cut off
      await this.shop.flush();
      if (this.shop.sync === 'offline') throw new Error(CART_NOT_SAVED);
      globalThis.location.assign(pageHref(this.realm, 'checkout'));
    } catch (e: any) {
      this.shop.remove(id);
      this.reorderError = String(e?.message ?? e);
      this.reordering = '';
    }
  };

  get kitName() {
    return this.kit?.attributes.brandName || 'Your brand';
  }

  // the shop owner (may edit this card) sees the owner view, never a shopper's cart
  get owner() {
    return isShopOwner(this.args.model, this.args.context);
  }
  get realm(): string {
    return (this.args.model as any)[realmURL]?.href ?? APP_ROOT;
  }
  get shopHref() {
    return pageHref(this.realm, 'shop');
  }
  get makeHref() {
    return pageHref(this.realm, 'make');
  }
  get brandKitHref() {
    return pageHref(this.realm, 'brand');
  }

  <template>
    <div class='acct' {{LoadFonts}} {{DocumentScroll}}>
      <ShopHeader
        @realm={{this.realm}}
        @current='account'
        @owner={{this.owner}}
      />

      {{#if this.owner}}
        <OwnerNotice @page='account' />
      {{else}}
        <main class='body'>
          <PageIntro
            @title='Your designs and orders'
            @lede='Make an account and your designs, orders and brand kit follow you to any device.'
          />

          <div class='cols'>
            <aside class='side'>
              {{#if this.account.signedIn}}
                <section class='panel stack' aria-labelledby='acct-signin'>
                  <h2 id='acct-signin'>Your sign-in link</h2>
                  <p class='hint' id='acct-link-hint'>Open this link on another
                    device to sign in there. Keep it private: anyone with it can
                    see your designs and orders.</p>
                  <div class='row nowrap'>
                    <div class='grow'><TextInput
                        @value={{this.signInLink}}
                        @readonly={{true}}
                        @describedBy='acct-link-hint'
                        aria-label='Your sign-in link'
                      /></div>
                    <CopyButton
                      @text={{this.signInLink}}
                      @label='Copy your sign-in link'
                    />
                  </div>
                  <p class='hint' id='acct-signout-hint'>Signing out forgets
                    your account, cart and designs on this device only. They
                    stay saved in your account with the shop: open your sign-in
                    link to get them back, so copy it first.</p>
                  <div class='row'>
                    <Button
                      @appearance='outlined'
                      @busy={{this.signingOut}}
                      @busyLabel='Signing out'
                      aria-describedby='acct-signout-hint'
                      {{on 'click' this.signOut}}
                    >Sign out on this device</Button>
                  </div>
                  {{#if this.signOutError}}
                    <Alert @tone='danger' @title='Could not sign out'>
                      <:default>{{this.signOutError}}
                        Nothing was removed from this device.</:default>
                      <:action><Button
                          @appearance='outlined'
                          {{on 'click' this.signOut}}
                        >Try again</Button></:action>
                    </Alert>
                  {{/if}}
                </section>
              {{else}}
                <section class='panel stack' aria-labelledby='acct-signin'>
                  <h2 id='acct-signin'>Make an account</h2>
                  <p class='hint'>No email or password needed. You get a private
                    link that signs you in on any device, and the carts from
                    this browser move into the account.</p>
                  <Button
                    @appearance='accent'
                    @busy={{this.busy}}
                    @busyLabel='Making your account'
                    {{on 'click' this.createAccount}}
                  >Make my account</Button>
                </section>
                <form
                  class='panel stack'
                  aria-labelledby='acct-have'
                  {{on 'submit' this.signInWithLink}}
                >
                  <h2 id='acct-have'>Already have one?</h2>
                  <Field
                    @label='Your sign-in link'
                    @reserveMessage={{false}}
                    as |id|
                  >
                    <TextInput
                      @controlId={{id}}
                      @value={{this.pastedLink}}
                      @onInput={{this.setPasted}}
                      @placeholder='Paste the link here'
                    />
                  </Field>
                  <Button
                    @appearance='outlined'
                    @busy={{this.busy}}
                    @busyLabel='Signing in'
                    type='submit'
                  >Sign in</Button>
                </form>
              {{/if}}
              {{#if this.signInError}}
                <Alert
                  @tone='danger'
                  @title={{this.errorTitle}}
                >{{this.signInError}}</Alert>
              {{/if}}

              <section class='panel stack' aria-labelledby='acct-brand'>
                <h2 id='acct-brand'>Brand kit</h2>
                {{#if this.kit}}
                  <p><span class='strong'>{{this.kitName}}</span>
                    <span
                      class='hint'
                    >{{this.kit.attributes.website}}</span></p>
                {{else}}
                  <p class='hint'>Your logo, colors and fonts, ready for every
                    sign. A kit you save while signed in shows here.</p>
                {{/if}}
                <a class='link' href={{this.brandKitHref}}>Open your brand kit</a>
              </section>
            </aside>

            <div class='main stack'>
              {{#if this.loadError}}
                <Alert @tone='danger' @title='We could not load your account'>
                  <:default>{{this.loadError}}</:default>
                  <:action><Button
                      @appearance='outlined'
                      @busy={{this.loading}}
                      @busyLabel='Loading'
                      {{on 'click' this.reload}}
                    >Try again</Button></:action>
                </Alert>
              {{/if}}

              <section class='stack' aria-labelledby='acct-orders'>
                <h2 id='acct-orders'>Your orders</h2>
                {{#if this.orders.length}}
                  <ul class='list'>
                    {{#each this.orders key='key' as |o|}}
                      <li class='order'>
                        <header class='order-head'>
                          <Chip @label={{o.chip}} @tone={{o.tone}} />
                          <span class='hint'>{{#if o.number}}<a
                                class='link'
                                href={{o.orderHref}}
                              >{{o.number}}</a>
                              ·
                            {{/if}}{{o.when}}</span>
                        </header>
                        {{#if o.items.length}}
                          <ul class='order-signs'>
                            {{#each o.items key='id' as |i|}}
                              <li class='order-sign'>
                                <span class='thumb'>{{#if i.img}}<img
                                      src={{i.img}}
                                      alt=''
                                    />{{/if}}</span>
                                <div class='what'>
                                  <span class='strong'>{{i.title}}</span>
                                  <span class='hint'>{{i.detail}}</span>
                                </div>
                              </li>
                            {{/each}}
                          </ul>
                          {{#if o.more}}<p class='hint'>and
                              {{o.more}}
                              more</p>{{/if}}
                        {{/if}}
                        {{! before the shop has made the order: paid, and preparing it is next }}
                        <StepList
                          @steps={{o.steps}}
                          @current={{o.current}}
                          @label='Where this order is'
                        />
                        {{#if o.proofHref}}
                          <div><Button
                              @appearance='accent'
                              @href={{o.proofHref}}
                            >Review your final preview</Button></div>
                        {{else if o.orderHref}}
                          <div><Button
                              @appearance='outlined'
                              @href={{o.orderHref}}
                            >See your order</Button></div>
                        {{/if}}
                        <footer class='order-foot'>
                          <span class='hint'>{{o.status}}</span>
                          <span class='order-total'><span
                              class='hint'
                            >{{o.count}}{{#if o.total}}
                                · Order total{{/if}}</span>{{#if
                              o.total
                            }}<strong
                                class='strong'
                              >{{o.total}}</strong>{{/if}}</span>
                        </footer>
                      </li>
                    {{/each}}
                  </ul>
                  <p class='hint'>When an order needs your approval, we email
                    you its final preview, usually within one business day. It
                    also shows here on the order.{{#unless
                      this.account.signedIn
                    }}
                      This list is kept in this browser only: make an account to
                      see it on any device.{{/unless}}</p>
                {{else}}
                  <EmptyState
                    @title='No orders yet'
                    @message={{if
                      this.account.signedIn
                      'Orders you place show here with their status.'
                      'Orders you place show here. Make an account to see them on any device.'
                    }}
                  >
                    <:action><Button
                        @appearance='outlined'
                        @href={{this.shopHref}}
                      >Browse signs</Button></:action>
                  </EmptyState>
                {{/if}}
              </section>
              <section
                class='stack'
                aria-labelledby='acct-designs'
                aria-busy={{if this.loading 'true' 'false'}}
              >
                <h2 id='acct-designs'>Your designs</h2>
                {{#if this.reorderError}}
                  <Alert
                    @tone='danger'
                    @title='Could not add the design to your cart'
                  >{{this.reorderError}} Your cart was not changed.</Alert>
                {{/if}}
                {{#if this.designs.length}}
                  <ul class='list'>
                    {{#each this.designs key='key' as |d|}}
                      <li class='item'>
                        <span class='thumb'>{{#if d.img}}<img
                              src={{d.img}}
                              alt=''
                            />{{/if}}</span>
                        <div class='what'>
                          <span class='strong'>{{d.name}}</span>
                          <span class='hint'>{{d.kind}}{{#if d.edited}}
                              ·
                              {{d.edited}}{{/if}}{{#if d.local}}
                              · On this device only{{/if}}</span>
                          {{#if d.price}}
                            <span class='price-state'><Chip
                                @label={{d.price.label}}
                                @tone={{d.price.tone}}
                              />{{#if d.price.detail}}<span
                                  class='hint'
                                >{{d.price.detail}}</span>{{/if}}</span>
                          {{/if}}
                        </div>
                        <div class='row'>
                          {{#if d.inCart}}
                            <Button
                              @appearance='outlined'
                              aria-label='{{d.name}} is in your cart. View cart'
                              {{on 'click' this.openCart}}
                            >In your cart · View cart</Button>
                          {{else if d.price.ready}}
                            {{#if d.price.cartLine}}
                              <Button
                                @appearance='accent'
                                @busy={{eq this.reordering d.key}}
                                @busyLabel='Adding to cart'
                                aria-label='Add {{d.name}} to cart'
                                {{on 'click' (fn this.addPriced d)}}
                              >Add to cart</Button>
                            {{else}}
                              <Button
                                @appearance='accent'
                                @href={{d.editHref}}
                                aria-label='Open {{d.name}} to add it to your cart'
                              >Open to add to cart</Button>
                            {{/if}}
                          {{/if}}
                          <Button
                            @appearance='outlined'
                            aria-label='Edit {{d.name}}'
                            {{on 'click' (fn this.edit d)}}
                          >Edit</Button>
                          {{#if d.line}}{{#unless d.record}}{{#unless
                                d.price.ready
                              }}{{#unless d.inCart}}
                                  <Button
                                    @appearance='outlined'
                                    @busy={{eq this.reordering d.key}}
                                    @busyLabel='Adding to cart'
                                    aria-label='Reorder {{d.name}}'
                                    {{on 'click' (fn this.reorderDesign d)}}
                                  >Reorder</Button>
                                {{/unless}}{{/unless}}{{/unless}}{{/if}}
                          <Button
                            @appearance='outlined'
                            aria-label='Remove {{d.name}}'
                            {{on 'click' (fn this.remove d)}}
                          >Remove</Button>
                        </div>
                      </li>
                    {{/each}}
                  </ul>
                {{else if this.loading}}
                  <p class='hint'>Loading your designs…</p>
                {{else}}
                  <EmptyState
                    @title='No designs yet'
                    @message='Start a sign and it is saved here.'
                  >
                    <:action><Button
                        @appearance='outlined'
                        @href={{this.makeHref}}
                      >Make your own</Button></:action>
                  </EmptyState>
                {{/if}}
              </section>

              {{#if this.removed.length}}
                <section class='stack' aria-labelledby='acct-removed'>
                  <h2 id='acct-removed' class='quiet'>Recently removed</h2>
                  <p class='hint'>Removed designs stay here for 30 days, then
                    they are deleted.</p>
                  <ul class='list'>
                    {{#each this.removed key='key' as |r|}}
                      <li class='item'>
                        <span class='thumb'><img src={{r.img}} alt='' /></span>
                        <div class='what'>
                          <span class='strong'>{{r.name}}</span>
                          <span class='hint'>{{r.left}}</span>
                        </div>
                        <div class='row'>
                          <Button
                            @appearance='outlined'
                            aria-label='Restore {{r.name}}'
                            {{on 'click' (fn this.restoreRow r)}}
                          >Restore</Button>
                          <Button
                            @appearance='outlined'
                            @tone='danger'
                            aria-label='Delete {{r.name}} forever'
                            {{on 'click' (fn this.askDeleteForever r)}}
                          >Delete forever</Button>
                        </div>
                      </li>
                    {{/each}}
                  </ul>
                </section>
              {{/if}}
            </div>
          </div>
        </main>
      {{/if}}
      <AlertDialog
        @open={{if this.askCart true false}}
        @onOpenChange={{this.closeAskCart}}
        @title='This design is in your cart. Remove it from the cart too?'
        @description='It leaves your designs and your cart. You can undo this for a few seconds.'
        @confirmLabel='Remove from cart too'
        @cancelLabel='Keep it'
        @onConfirm={{this.removeWithCart}}
      />
      <AlertDialog
        @open={{if this.askDelete true false}}
        @onOpenChange={{this.closeAskDelete}}
        @title='Delete {{this.askDelete.name}} forever?'
        @description="It can't be undone. The design is gone from your account for good."
        @confirmLabel='Delete forever'
        @onConfirm={{this.deleteForever}}
      />
      <Toaster @store={{this.toasts}} @placement='bottom-end' />
    </div>

    <style scoped>
      .acct {
        container-type: inline-size;
        min-height: 100%;
        background: var(--background);
        color: var(--foreground);
        font-family: var(--font-sans);
        font-size: 0.9375rem;
        line-height: 1.55;
      }
      .body {
        max-width: 80rem;
        margin-inline: auto;
        padding: var(--boxel-sp-2xl) var(--boxel-sp-xl);
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-xl);
      }
      .stack,
      .side,
      .what {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-xs);
        min-width: 0;
      }
      .side,
      .main {
        gap: var(--boxel-sp-xl);
      }
      .cols h2 {
        font-size: 1.0625rem;
        font-weight: 600;
      }
      .cols {
        display: grid;
        grid-template-columns: 24rem minmax(0, 1fr);
        gap: var(--boxel-sp-2xl);
        align-items: start;
      }
      .panel {
        background: var(--muted);
        border-radius: var(--boxel-border-radius-lg);
        padding: var(--boxel-sp-lg);
      }
      .strong {
        font-weight: 600;
      }
      .hint {
        font-size: 0.8125rem;
        color: var(--muted-foreground);
      }
      .price-state {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-4xs) var(--boxel-sp-xs);
      }
      .row {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xs);
        align-items: center;
      }
      .nowrap {
        flex-wrap: nowrap;
      }
      .grow {
        flex: 1;
        min-width: 0;
      }
      .link {
        color: var(--foreground);
        font-weight: 600;
        text-underline-offset: 0.2em;
      }
      .list {
        list-style: none;
        margin: 0;
        padding: 0;
      }
      .item {
        display: grid;
        grid-template-columns: 3.25rem minmax(0, 1fr) auto;
        align-items: center;
        gap: var(--boxel-sp-xs) var(--boxel-sp);
        padding-block: var(--boxel-sp-sm);
        border-bottom: 1px solid var(--border);
      }
      .order {
        display: grid;
        gap: var(--boxel-sp-sm);
        padding: var(--boxel-sp);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius);
      }
      .order + .order {
        margin-top: var(--boxel-sp-sm);
      }
      .order-head,
      .order-foot {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        justify-content: space-between;
        gap: var(--boxel-sp-xs) var(--boxel-sp);
      }
      .order-signs {
        display: grid;
        gap: var(--boxel-sp-xs);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .order-sign {
        display: grid;
        grid-template-columns: 5rem minmax(0, 1fr);
        align-items: center;
        gap: var(--boxel-sp);
      }
      /* an order shows its signs larger than the designs list does */
      .order-sign .thumb {
        height: 4rem;
      }
      .order-sign .thumb img {
        max-width: 4.25rem;
        max-height: 3.5rem;
      }
      .order-total {
        display: inline-flex;
        align-items: baseline;
        gap: var(--boxel-sp-xs);
        font-variant-numeric: tabular-nums;
      }
      .item .what .strong {
        overflow-wrap: break-word;
      }
      .thumb {
        display: grid;
        place-items: center;
        height: 3.25rem;
        border-radius: var(--boxel-border-radius-sm);
        background: var(--muted);
      }
      .thumb img {
        max-width: 2.375rem;
        max-height: 2.75rem;
      }
      .quiet {
        color: var(--muted-foreground);
      }
      @container (max-width: 30rem) {
        .item {
          grid-template-columns: 3.25rem minmax(0, 1fr);
        }
        .item > .row {
          grid-column: 2;
        }
      }
      @container (max-width: 56rem) {
        .cols {
          grid-template-columns: minmax(0, 1fr);
        }
        .body {
          padding-inline: var(--boxel-sp);
        }
      }
    </style>
  </template>
}

export class MyAccount extends CardDef {
  static displayName = 'Your account';
  static icon = UserIcon;
  static prefersWideFormat = true;

  @field name = contains(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: MyAccount) {
      return this.name ?? 'Your account';
    },
  });

  static isolated = MyAccountPage;
  static head = ShareHead;
}
