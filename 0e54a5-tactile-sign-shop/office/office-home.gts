import { CardDef, Component, contains, field } from '@cardstack/base/card-api';
import { DrawerHead } from '../ada/drawer-head';
import StringField from '@cardstack/base/string';
import { tracked } from '@glimmer/tracking';
import { htmlSafe } from '@ember/template';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { eq } from '@cardstack/boxel-ui/helpers';
import { realmURL } from '@cardstack/runtime-common';
import LayoutDashboardIcon from '@cardstack/boxel-icons/layout-dashboard';
import ListChecksIcon from '@cardstack/boxel-icons/list-checks';
import PackageIcon from '@cardstack/boxel-icons/package';
import ShoppingCartIcon from '@cardstack/boxel-icons/shopping-cart';
import PaletteIcon from '@cardstack/boxel-icons/palette';
import CreditCardIcon from '@cardstack/boxel-icons/credit-card';
import TrashIcon from '@cardstack/boxel-icons/trash-2';
import TagsIcon from '@cardstack/boxel-icons/tags';
import {
  Sidebar,
  SidebarGroup,
  SidebarItem,
} from '@cardstack/pretui/components/sidebar';
import {
  DataTable,
  type DataColumn,
} from '@cardstack/pretui/components/data-table';
import { SegmentedControl } from '@cardstack/pretui/components/segmented-control';
import { Alert } from '@cardstack/pretui/components/alert';
import { Button } from '@cardstack/pretui/components/button';
import { OfficePage, PageHead, Eyebrow } from './office-ui';
import { designPicture } from '../ada/sign-art';
import { cartBreakdown } from '../ada/pay';
import {
  PriceQueue,
  sizeText,
  priceUnsent,
  waitsForPrice,
} from './price-queue';
import {
  TodayDesk,
  type CustomerWait,
  type DoneItem,
  type MoneyTile,
  type NextItem,
  type OpenCart,
  type PipeStep,
} from './today-desk';
import { Drawer } from '@cardstack/pretui/components/drawer';
import { OrdersList, asksChange, needsProof, stepOfOrder } from './orders-list';
import { ProductsDesk } from './products';
import { dollars, estimatePrice } from '../ada/pricing';
import { hasShopPrice, shopPriceCents } from '../ada/design-prices';
import { APP_ROOT } from '../ada/realm-root';

// a cart's total due: signs, mounting and rush, as saved at checkout or computed from its lines
const totalOf = (c: any) => {
  let { breakdown, recorded } = cartBreakdown(c.itemsJson, c.checkoutJson);
  // Rush marks a paid order; an open cart's choice can still change
  // unknown only on a cart paid before breakdowns were saved; a cart without checkout has no rush yet
  return {
    total: dollars(breakdown.totalCents),
    recorded: recorded || !c.stripeSession,
    rush: recorded && breakdown.rush && Boolean(c.stripeSession),
  };
};

// The Tactile back office's home: carts, designs and the approvals still
// waiting, in the same Tactile look as the shop, built Site Studio's way
// (CS-14601). Every list is a live search, so a shopper's new cart shows up
// while the page is open.

const when = (iso?: string | null) => {
  if (!iso) return '';
  let d = new Date(iso);
  return Number.isNaN(d.getTime())
    ? iso
    : d.toLocaleString('en-US', {
        month: 'short',
        day: 'numeric',
        hour: 'numeric',
        minute: '2-digit',
      });
};

// A staff price beside the formula price, when the two differ: "$9 · formula $7".
const pricedText = (d: any) => {
  let cents = Number(d.priceCents) || 0;
  let formula = estimatePrice(
    d.widthIn || 1,
    d.heightIn || 1,
    d.logoSvg ? 3 : 2,
  ).priceCents;
  return cents === formula
    ? dollars(cents)
    : `${dollars(cents)} · formula ${dollars(formula)}`;
};

// how long something has waited, short: "20 m", "3 h", "2 d"
const ago = (iso?: string | null) => {
  let t = iso ? new Date(iso).getTime() : NaN;
  let m = (Date.now() - t) / 60_000;
  if (!(m >= 0)) return '—';
  if (m < 60) return `${Math.max(1, Math.round(m))} m`;
  return m < 60 * 24
    ? `${Math.round(m / 60)} h`
    : `${Math.round(m / 60 / 24)} d`;
};
// waiting longer than a working day turns its dot red
const late = (iso?: string | null) =>
  Boolean(iso) && Date.now() - new Date(iso!).getTime() > 24 * 3_600_000;
const plural = (n: number, word: string) => `${n} ${word}${n === 1 ? '' : 's'}`;
// a record line's picture: drawn from the sign it holds, else the picture it kept
const linePicture = (l: any) =>
  l?.widthIn && l?.backingColor ? designPicture(l) : l?.picture || '';
const ORDER_STATE: Record<string, string> = {
  paid: 'Paid',
  'proof ready': 'Proof out',
  approved: 'Approved',
  printing: 'Printing',
};
// the next step of an order waiting on staff, as the button that leads to it
const actionOf = (o: any) => {
  let status = o.status || 'paid';
  if (status === 'paid')
    return needsProof(o) ? 'Send the proof' : 'Release to print';
  if (status === 'proof ready')
    return asksChange(o) ? 'Change the sign' : 'Open the order';
  return status === 'approved'
    ? 'Release to print'
    : status === 'printing'
      ? 'Mark out for delivery'
      : 'Open the order';
};

// Every list is paged at this many rows, so none grows without bound.
const PAGE_ROWS = 25;

type Tab = 'today' | 'orders' | 'carts' | 'designs' | 'products';
type DesignFilter = 'all' | 'waiting';
const DESIGN_FILTERS: { value: DesignFilter; label: string }[] = [
  { value: 'all', label: 'All' },
  { value: 'waiting', label: 'Waiting for a price' },
];

const CART_COLUMNS: DataColumn<any>[] = [
  { key: 'who', label: 'Customer' },
  { key: 'signs', label: 'Signs', align: 'end' },
  { key: 'totalCents', label: 'Total', align: 'end' },
  { key: 'state', label: 'State' },
  { key: 'sort', label: 'Saved' },
];
const DESIGN_COLUMNS: DataColumn<any>[] = [
  { key: 'title', label: 'Sign' },
  { key: 'sku', label: 'SKU', mono: true },
  { key: 'from', label: 'From' },
  { key: 'kind', label: 'Kind' },
  { key: 'price', label: 'Price' },
  { key: 'sort', label: 'Saved' },
];
const rowKey = (row: any) => String(row.card?.id ?? row.key ?? '');

class OfficeView extends Component<typeof TactileOffice> {
  // one tab per kind of record, picked in the sidebar
  @tracked tab: Tab = 'today';
  @tracked designFilter: DesignFilter = 'all';
  setTab = (tab: Tab) => {
    this.tab = tab;
  };
  setDesignFilter = (value: string) => {
    this.designFilter = value as DesignFilter;
  };
  cartColumns = CART_COLUMNS;
  designColumns = DESIGN_COLUMNS;
  designFilters = DESIGN_FILTERS;
  pageRows = PAGE_ROWS;
  rowKey = rowKey;
  // a row opens its record in the stack
  openRow = (row: any) => {
    let id = row?.link?.id ?? row?.card?.id;
    if (id) this.viewCard?.(new URL(id), 'isolated');
  };
  openHref = (href: string) => {
    if (href) this.viewCard?.(new URL(href), 'isolated');
  };

  get realm(): string {
    return (this.args.model as any)[realmURL]?.href ?? APP_ROOT;
  }

  private search(name: string, module: string) {
    let context: any = this.args.context;
    return context?.getCards?.(
      this,
      () => ({ filter: { type: { module: `${APP_ROOT}${module}`, name } } }),
      () => [this.realm],
      { isLive: true },
    );
  }

  cartSearch = this.search('SignCart', 'sign-cart');
  designSearch = this.search('SignDesign', 'sign-design');
  // the shop's price copies, to find a price saved but never sent
  priceSearch = this.search('DesignPrice', 'design-price');
  requestSearch = this.search('PermissionRequest', 'permission-request');
  deskSearch = this.search('StripeDesk', 'stripe-desk');
  // Order lives in its own module, so this live query stays light.
  orderSearch = this.search('Order', 'order');

  private loadingOf(s: any) {
    return !s || (s.isLoading && !(s.instances ?? []).length);
  }
  private errorOf(s: any) {
    let errors = s?.errors ?? [];
    return errors.length ? String(errors[0]?.message ?? errors[0]) : '';
  }
  get cartsLoading() {
    return this.loadingOf(this.cartSearch);
  }
  get cartsError() {
    return this.errorOf(this.cartSearch);
  }
  get designsLoading() {
    return this.loadingOf(this.designSearch);
  }
  get designsError() {
    return this.errorOf(this.designSearch);
  }
  get ordersLoading() {
    return this.loadingOf(this.orderSearch);
  }
  get ordersError() {
    return this.errorOf(this.orderSearch);
  }

  // Order records, never the cart's browser-written payment field.
  get orders(): any[] {
    return (this.orderSearch?.instances ?? []) as any[];
  }
  private withStatus = (status: string) =>
    this.orders.filter((o) => (o.status || 'paid') === status);

  get carts() {
    let list: any[] = this.cartSearch?.instances ?? [];
    let orderOf = new Map(this.orders.map((o) => [o.cartId, o]));
    return (
      list
        .map((c) => ({ c, order: orderOf.get(c.id) }))
        .map(({ c, order }) => ({
          card: c,
          // a cart made into an order links to the order and shows the amount on it
          ...(order
            ? { link: order, orderNumber: order.orderNumber || 'Order' }
            : { link: c }),
          who: c.company || c.contactEmail || 'Guest',
          signs: c.itemCount ?? 0,
          ...totalOf(c),
          ...(order
            ? {
                total: dollars(order.amountPaidCents ?? 0),
                recorded: true,
                rush: false,
              }
            : {}),
          totalCents: order
            ? Number(order.amountPaidCents) || 0
            : cartBreakdown(c.itemsJson, c.checkoutJson).breakdown.totalCents,
          state: order
            ? `Order ${order.orderNumber || ''}`.trim()
            : c.stripeSession
              ? 'Paid, to check'
              : 'Open',
          paid: Boolean(c.stripeSession),
          // paid by the shopper, and no order made from it yet
          toCheck:
            Boolean(c.stripeSession) && !order && c.paymentCheck !== 'ordered',
          savedAt: when(c.savedAt),
          sort: String(c.savedAt ?? ''),
        }))
        // unpaid carts first: those are the ones still shopping
        .sort(
          (a, b) =>
            Number(a.paid) - Number(b.paid) || b.sort.localeCompare(a.sort),
        )
    );
  }

  // paid carts with no order yet, oldest first: opening one checks it against Stripe
  get toCheck() {
    return this.carts
      .filter((c) => c.toCheck)
      .sort((a, b) => a.sort.localeCompare(b.sort))
      .map((c) => ({
        ...c,
        count: c.signs === 1 ? '1 sign' : `${c.signs} signs`,
      }));
  }

  // orders not shipped yet, oldest first: each waits on a staff step
  get waiting() {
    return this.orders
      .filter((o) => (o.status || 'paid') !== 'shipped')
      .map((o) => {
        let lines = (o.lines ?? []) as any[];
        let { breakdown, recorded } = cartBreakdown('[]', o.checkoutJson);
        return {
          card: o,
          number: o.orderNumber || 'Order',
          who: o.company || o.buyerEmail || 'Guest',
          signs: lines.reduce((n, l) => n + (Number(l.qty) || 0), 0),
          step: stepOfOrder(o),
          // the proof is with the customer: nothing for staff to do until they answer
          tone: o.status === 'proof ready' && !asksChange(o) ? 'off' : 'warn',
          rush: recorded && breakdown.rush,
          sort: String(o.createdAt ?? ''),
        };
      })
      .sort((a, b) => a.sort.localeCompare(b.sort));
  }

  // null until loaded, so nothing shows as unsent too early
  get publishedPrices(): Set<string> | null {
    let s = this.priceSearch as any;
    if (!s || (s.isLoading && !(s.instances ?? []).length)) return null;
    return new Set(
      ((s.instances ?? []) as any[]).map((p) => String(p.lookupKey)),
    );
  }

  get designs() {
    let list: any[] = this.designSearch?.instances ?? [];
    // a design the shopper removed is in their trash, not an active design
    return list
      .filter((d) => !d.removedAt && !d.deleteNow)
      .map((d) => {
        let unsent =
          this.publishedPrices !== null && priceUnsent(d, this.publishedPrices);
        let waiting = waitsForPrice(d, this.publishedPrices);
        let priced = Boolean(d.priceRevision) && d.priceRevision === d.revision;
        let custom = !hasShopPrice(d.variantSku);
        return {
          card: d,
          img: designPicture(d),
          title: d.title,
          sku: d.designSku,
          rev: d.revision,
          ok: d.adaReady !== false,
          // an account's key signs its owner in, so the list says only that there is one
          account: Boolean(d.accountKey),
          from: d.accountKey ? 'Account' : 'Guest',
          custom,
          kind: custom ? 'Made to order' : 'Shop style',
          waiting,
          unsent,
          price: unsent
            ? 'Priced, not sent to the shop'
            : waiting
              ? 'Waiting for a price'
              : priced
                ? pricedText(d)
                : custom
                  ? 'Not asked'
                  : `${dollars(shopPriceCents(d.variantSku) ?? 0)} · Stripe price`,
          savedAt: when(d.savedAt),
          sort: String(d.savedAt ?? ''),
        };
      })
      .sort((a, b) => b.sort.localeCompare(a.sort));
  }

  get shownDesigns() {
    let f = this.designFilter;
    // who made it and what kind it is are columns to sort by; the filter is the one thing staff act on
    return this.designs.filter((d) => f === 'all' || d.waiting);
  }

  get waitingForPrice() {
    return this.designs.filter((d) => d.waiting).length;
  }
  get todayCount() {
    // the same count the Today page's title gives: orders and prices, not setup items
    return this.nextUp.filter((i) => i.kind !== 'setup').length;
  }
  // a badge only where something waits
  private badge = (n: number) => (n ? n : undefined);
  get tabs() {
    return [
      {
        id: 'today' as Tab,
        label: 'Today',
        icon: ListChecksIcon,
        badge: this.badge(this.todayCount),
      },
      {
        id: 'orders' as Tab,
        label: 'Orders',
        icon: PackageIcon,
        badge: this.badge(this.waiting.filter((o) => o.tone === 'warn').length),
      },
      {
        id: 'carts' as Tab,
        label: 'Carts',
        icon: ShoppingCartIcon,
        badge: this.badge(this.toCheck.length),
      },
      {
        id: 'designs' as Tab,
        label: 'Customer signs',
        icon: PaletteIcon,
        badge: this.badge(this.waitingForPrice),
      },
      { id: 'products' as Tab, label: 'Products', icon: TagsIcon },
    ].map((t) => ({ ...t, active: this.tab === t.id }));
  }
  get tools() {
    return [
      ...(this.desk
        ? [
            {
              label: 'Pricing',
              icon: CreditCardIcon,
              href: String(this.desk.id),
              badge: this.badge(this.waitingForPrice),
            },
          ]
        : []),
      { label: 'Clean up', icon: TrashIcon, href: this.cleanupHref },
    ];
  }

  // Every approval card, with how many of its operations are ready to run now.
  // The answer is the realm's own (the same check the card shows), read live.
  get requests() {
    let ready = (op: string, target: any) =>
      target
        ? (this.args.context as any)?.keyReadiness?.(op, target)
        : undefined;
    return ((this.requestSearch?.instances ?? []) as any[]).map((r) => {
      let ops = ((r.operations ?? []) as string[]).filter(Boolean);
      let states = ops.map((op) => ready(op, r.target));
      let ok = states.filter((st) => st === 'ready').length;
      let known = states.every((st) => st !== undefined);
      let done = known && ops.length > 0 && ok === ops.length;
      return {
        card: r,
        title: r.title,
        waiting: known && !done,
        tone: done ? 'ok' : known ? 'warn' : 'off',
        state: !known
          ? 'Checking…'
          : done
            ? `Approved · ${ops.length} of ${ops.length} operations ready`
            : `Waiting · ${ok} of ${ops.length} operations ready`,
      };
    });
  }
  get requestsWaiting() {
    return this.requests.filter((r) => r.waiting).length;
  }

  get desk() {
    return ((this.deskSearch?.instances ?? []) as any[])[0];
  }

  get openCarts() {
    return this.carts.filter((c) => !c.paid).length;
  }

  get signsInCarts() {
    return this.carts.reduce((n, c) => n + (Number(c.signs) || 0), 0);
  }

  get viewCard() {
    return (this.args as any).viewCard;
  }

  showOrders = () => this.setTab('orders');

  // ---- Today ----
  get todayLoading() {
    return this.ordersLoading || this.cartsLoading || this.designsLoading;
  }
  // everything waiting on staff in one list, oldest first
  get nextUp(): NextItem[] {
    let items: (NextItem & { since: string })[] = [];
    for (let c of this.toCheck) {
      let lines: any[] = [];
      try {
        lines = JSON.parse(c.card.itemsJson || '[]');
      } catch {
        // unreadable lines: no picture
      }
      items.push({
        key: String(c.card.id),
        kind: 'order',
        card: c.card,
        img: linePicture(lines[0]),
        title: c.who,
        detail: `${c.count} · ${c.total}`,
        state: 'Paid · check payment to make the order',
        tone: late(c.sort) ? 'bad' : 'warn',
        age: ago(c.sort),
        action: 'Check payment',
        since: c.sort,
      });
    }
    for (let w of this.waiting.filter((o) => o.tone === 'warn')) {
      let o = w.card;
      let lines = (o.lines ?? []) as any[];
      let change = asksChange(o)
        ? lines.find((l) => l.verdict === 'change')
        : undefined;
      let answered = lines
        .map((l) => l.approvedAt || '')
        .sort()
        .pop();
      let since = String(
        (o.status || 'paid') === 'paid'
          ? o.createdAt
          : o.approvedAt || answered || o.createdAt || '',
      );
      items.push({
        key: String(o.id),
        kind: 'order',
        card: o,
        img: linePicture(change ?? lines[0]),
        title: `${w.number} · ${w.who}`,
        detail: change?.comment
          ? `“${change.comment}”`
          : plural(w.signs, 'sign'),
        state: change
          ? 'Change asked'
          : (ORDER_STATE[o.status || 'paid'] ?? 'Open'),
        tone: late(since) ? 'bad' : 'warn',
        age: ago(since),
        action: actionOf(o),
        since,
      });
    }
    for (let d of this.designs.filter((x) => x.waiting)) {
      let c = d.card;
      let since = String(c.priceRequestedAt ?? '');
      let unsentDetail = `${sizeText(c)} · ${dollars(Number(c.priceCents) || 0)} saved`;
      let askedDetail = `${sizeText(c)} · formula ${dollars(estimatePrice(c.widthIn || 1, c.heightIn || 1, c.logoSvg ? 3 : 2).priceCents)}`;
      items.push({
        key: String(c.id),
        kind: 'price',
        card: c,
        img: d.img,
        title: d.title || 'Custom sign',
        detail: d.unsent ? unsentDetail : askedDetail,
        state: d.unsent ? 'Priced, not sent to the shop' : 'Price asked',
        tone: late(since) ? 'bad' : 'warn',
        age: ago(since),
        action: d.unsent ? 'Send the price' : 'Set the price',
        since,
      });
    }
    // approvals the owner still has to give: after the shop's own work
    for (let r of this.requests.filter((x) => x.waiting)) {
      items.push({
        key: String(r.card.id),
        kind: 'setup',
        card: r.card,
        img: '',
        title: r.title,
        detail: r.state.replace(/^Waiting · /, ''),
        state: 'Setup',
        tone: 'warn',
        age: ago(String(r.card.createdAt ?? '')),
        action: 'Review',
        since: '~',
      });
    }
    return items.sort((a, b) => (a.since || '9').localeCompare(b.since || '9'));
  }
  // orders whose proof is out with no change asked: the customer answers next
  get customers(): CustomerWait[] {
    return this.withStatus('proof ready')
      .filter((o) => !asksChange(o))
      .map((o) => {
        let lines = (o.lines ?? []) as any[];
        let checked = lines.filter((l) => l.verdict === 'looks right').length;
        let changed = lines.filter((l) => l.staffNote).length;
        // the order keeps no time the proof went out: its last change for the customer, else when it was paid
        let sent = String(
          lines
            .map((l) => l.staffNoteAt || '')
            .sort()
            .pop() ||
            o.createdAt ||
            '',
        );
        return {
          key: String(o.id),
          card: o,
          img: linePicture(lines[0]),
          title: `${o.orderNumber || 'Order'} · ${o.company || o.buyerEmail || 'Guest'}`,
          detail: [
            `${checked} of ${plural(lines.length, 'sign')} checked`,
            changed ? `we changed ${plural(changed, 'sign')}` : '',
          ]
            .filter(Boolean)
            .join(' · '),
          age: ago(sent),
        };
      });
  }
  // carts still shopping, the latest first
  get cartRows(): OpenCart[] {
    return this.carts
      .filter((c) => !c.paid)
      .slice(0, 5)
      .map((c) => ({
        key: String(c.card.id),
        card: c.card,
        who: c.who,
        signs: Number(c.signs) || 0,
        total: c.total,
        saved: c.savedAt || '—',
      }));
  }
  get openCartsTotal() {
    return dollars(
      this.carts
        .filter((c) => !c.paid)
        .reduce((n, c) => n + (Number(c.totalCents) || 0), 0),
    );
  }
  get openCartsCount() {
    return this.carts.filter((c) => !c.paid).length;
  }
  // what the orders paid on each of the last 7 days, oldest first
  get days() {
    let start = new Date();
    start.setHours(0, 0, 0, 0);
    let sums = Array.from({ length: 7 }, (_, i) => {
      let from = start.getTime() - (6 - i) * 86_400_000;
      let cents = this.orders
        .filter((o) => {
          let t = new Date(o.createdAt || 0).getTime();
          return t >= from && t < from + 86_400_000;
        })
        .reduce((n, o) => n + (Number(o.amountPaidCents) || 0), 0);
      return { from, cents };
    });
    let top = Math.max(1, ...sums.map((d) => d.cents));
    return sums.map((d, i) => ({
      key: String(d.from),
      style: htmlSafe(`--bar-h: ${Math.round((d.cents / top) * 100)}%`),
      today: i === 6,
      label: `${new Date(d.from).toLocaleDateString('en-US', { weekday: 'short' })}: ${dollars(d.cents)}`,
    }));
  }
  // what happened today: orders paid, prices set, signs changed for a customer
  get doneToday(): DoneItem[] {
    let midnight = new Date();
    midnight.setHours(0, 0, 0, 0);
    let today = (iso?: string | null) =>
      Boolean(iso) && new Date(iso!).getTime() >= midnight.getTime();
    let done: (DoneItem & { at: string })[] = [];
    for (let o of this.orders) {
      if (today(o.createdAt))
        done.push({
          key: `paid-${o.id}`,
          label: `Order paid · ${o.orderNumber || ''} · ${dollars(Number(o.amountPaidCents) || 0)}`,
          age: ago(o.createdAt),
          at: String(o.createdAt),
        });
      for (let l of (o.lines ?? []) as any[]) {
        if (today(l.staffNoteAt))
          done.push({
            key: `note-${o.id}-${l.lineId}`,
            label: `Sign changed · ${o.orderNumber || ''}`,
            age: ago(l.staffNoteAt),
            at: String(l.staffNoteAt),
          });
      }
    }
    for (let d of this.designs) {
      let c = d.card;
      if (today(c.pricedAt) && c.priceRevision === c.revision)
        done.push({
          key: `price-${c.id}`,
          label: `Priced · ${c.title || 'Custom sign'} · ${dollars(Number(c.priceCents) || 0)}`,
          age: ago(c.pricedAt),
          at: String(c.pricedAt),
        });
    }
    return done.sort((a, b) => b.at.localeCompare(a.at)).slice(0, 6);
  }
  // the shop's orders by step; the steps that wait on staff are tinted while they have any
  get pipeline(): PipeStep[] {
    let proof = this.withStatus('proof ready');
    return [
      { label: 'To start', count: this.withStatus('paid').length, hot: true },
      {
        label: 'Change asked',
        count: proof.filter(asksChange).length,
        hot: true,
      },
      {
        label: 'With customer',
        count: proof.filter((o) => !asksChange(o)).length,
        hot: false,
      },
      {
        label: 'To print',
        count: this.withStatus('approved').length,
        hot: true,
      },
      {
        label: 'Printing',
        count: this.withStatus('printing').length,
        hot: true,
      },
    ].map((s) => ({ ...s, hot: s.hot && s.count > 0 }));
  }
  // what the orders paid (as Stripe recorded it on each order) and what sits in open carts
  get money(): MoneyTile[] {
    let paid = this.orders.map((o) => ({
      cents: Number(o.amountPaidCents) || 0,
      at: new Date(o.createdAt || 0).getTime(),
    }));
    let sum = (list: { cents: number }[]) =>
      list.reduce((n, p) => n + p.cents, 0);
    let midnight = new Date();
    midnight.setHours(0, 0, 0, 0);
    let today = paid.filter((p) => p.at >= midnight.getTime());
    let week = paid.filter((p) => p.at >= Date.now() - 7 * 86_400_000);
    let open = this.carts.filter((c) => !c.paid);
    return [
      {
        label: 'Today',
        value: dollars(sum(today)),
        hint: plural(today.length, 'order'),
      },
      {
        label: 'Last 7 days',
        value: dollars(sum(week)),
        hint: plural(week.length, 'order'),
      },
      {
        label: 'Average',
        value: paid.length ? dollars(Math.round(sum(paid) / paid.length)) : '—',
        hint: 'per order',
      },
      {
        label: 'In carts',
        value: dollars(
          open.reduce((n, c) => n + (Number(c.totalCents) || 0), 0),
        ),
        hint: `${open.length} open`,
      },
    ];
  }
  get setupDone() {
    return this.requests.filter((r) => r.tone === 'ok').length;
  }
  showCarts = () => this.setTab('carts');
  // a price is set on the Pricing page; until the desk loads, in the price queue's drawer
  @tracked pricing = false;
  openNext = (item: { card: any; kind?: string }) => {
    // a price is set on the Pricing page
    if (item.kind === 'price' && this.desk) {
      this.viewCard?.(new URL(this.desk.id), 'isolated');
      return;
    }
    if (item.kind === 'price') {
      this.pricing = true;
      return;
    }
    if (item.card?.id) this.viewCard?.(new URL(item.card.id), 'isolated');
  };
  closePricing = () => {
    this.pricing = false;
    this.pricingOnly = undefined;
  };
  // one design's Set the price, from the Designs table; its row stays put
  @tracked pricingOnly: string | undefined;
  priceRow = (row: any, event: Event) => {
    event.stopPropagation();
    this.pricingOnly = row?.card?.id ? String(row.card.id) : undefined;
    this.pricing = true;
  };
  // a card opened from the drawer shows in the stack, so the drawer gets out of its way
  openFromDrawer = (card: URL, format: string) => {
    this.closePricing();
    this.viewCard?.(card, format);
  };
  get cleanupHref() {
    return `${APP_ROOT}office/OfficeCleanup/main`;
  }

  <template>
    <OfficePage @fill={{true}}>
      <Sidebar
        @label='Back office'
        @persistKey='tactile-office'
        @collapsible='rail'
        @railBreakpoint={{880}}
        @resizable={{true}}
        @bordered={{true}}
        @scroll='content'
      >
        <:header as |bar|>
          {{#unless bar.collapsed}}<Eyebrow>Tactile · Back office</Eyebrow>{{/unless}}
        </:header>
        <:nav as |bar|>
          <SidebarGroup @label='Work' @hideLabel={{true}}>
            {{#each this.tabs key='id' as |t|}}
              <SidebarItem
                @label={{t.label}}
                @icon={{t.icon}}
                @badge={{t.badge}}
                @active={{t.active}}
                @collapsed={{bar.collapsed}}
                @onClick={{fn this.setTab t.id}}
              />
            {{/each}}
          </SidebarGroup>
          <SidebarGroup @label='Desks'>
            {{#each this.tools key='label' as |t|}}
              <SidebarItem
                @label={{t.label}}
                @icon={{t.icon}}
                @badge={{t.badge}}
                @collapsed={{bar.collapsed}}
                @onClick={{fn this.openHref t.href}}
              />
            {{/each}}
          </SidebarGroup>
        </:nav>
        <:default>
          <div class='pane'>
            {{#if (eq this.tab 'today')}}
              {{#if this.ordersError}}
                <Alert
                  @tone='danger'
                  @title='Orders could not be loaded'
                >{{this.ordersError}}</Alert>
              {{/if}}
              <TodayDesk
                @loading={{this.todayLoading}}
                @items={{this.nextUp}}
                @pipeline={{this.pipeline}}
                @money={{this.money}}
                @days={{this.days}}
                @customers={{this.customers}}
                @carts={{this.cartRows}}
                @cartsTotal={{this.openCartsTotal}}
                @cartsCount={{this.openCartsCount}}
                @done={{this.doneToday}}
                @approved={{this.setupDone}}
                @onOpen={{this.openNext}}
                @onOrders={{this.showOrders}}
                @onCarts={{this.showCarts}}
              />
            {{else if (eq this.tab 'orders')}}
              <PageHead @eyebrow='Every order' @title='Orders'>
                Newest first. Press a column to sort by it. Open an order to see
                its step and do the next thing.
              </PageHead>
              <OrdersList
                @realm={{this.realm}}
                @context={{@context}}
                @viewCard={{this.viewCard}}
              />
            {{else if (eq this.tab 'carts')}}
              <PageHead @eyebrow='From the shop' @title='Carts'>
                Open carts, paid carts still to check, and carts that became
                orders. A row opens the cart, or its order once it has one.
              </PageHead>
              {{#if this.cartsError}}
                <Alert
                  @tone='danger'
                  @title='Carts could not be loaded'
                >{{this.cartsError}}</Alert>
              {{else}}
                <DataTable
                  @columns={{this.cartColumns}}
                  @rows={{this.carts}}
                  @key={{this.rowKey}}
                  @label='Carts'
                  @sortable={{true}}
                  @pageSize={{this.pageRows}}
                  @itemNoun='cart'
                  @busy={{this.cartsLoading}}
                  @emptyTitle='No carts yet'
                  @emptyMessage='A cart shows here as soon as a shopper adds a sign.'
                  @onActivate={{this.openRow}}
                >
                  <:cell as |text row col|>
                    {{#if (eq col.key 'totalCents')}}{{row.total}}{{else if
                      (eq col.key 'sort')
                    }}{{row.savedAt}}{{else}}{{text}}{{/if}}
                  </:cell>
                </DataTable>
              {{/if}}
            {{else if (eq this.tab 'products')}}
              <ProductsDesk @context={{@context}} @realm={{this.realm}} />
            {{else}}
              <PageHead @eyebrow='Saved by shoppers' @title='Customer signs'>
                A design a shopper saved or put in a cart. The shop’s own
                ready-made styles live in the shop workspace, not here.
              </PageHead>
              <SegmentedControl
                @label='Show customer signs'
                @options={{this.designFilters}}
                @value={{this.designFilter}}
                @onValueChange={{this.setDesignFilter}}
              />
              {{#if this.designsError}}
                <Alert
                  @tone='danger'
                  @title='Customer signs could not be loaded'
                >{{this.designsError}}</Alert>
              {{else}}
                <DataTable
                  @columns={{this.designColumns}}
                  @rows={{this.shownDesigns}}
                  @key={{this.rowKey}}
                  @label='Customer signs'
                  @sortable={{true}}
                  @pageSize={{this.pageRows}}
                  @itemNoun='sign'
                  @busy={{this.designsLoading}}
                  @emptyTitle='No customer signs here'
                  @emptyMessage='Nothing matches this filter.'
                  @onActivate={{this.openRow}}
                >
                  <:cell as |text row col|>
                    {{#if (eq col.key 'title')}}
                      <span class='design-cell'><span class='thumb'><img
                            src={{row.img}}
                            alt=''
                          /></span><span class='ell'>{{row.title}}</span></span>
                    {{else if (eq col.key 'price')}}
                      {{#if row.waiting}}<Button
                          @appearance='outlined'
                          @size='sm'
                          {{on 'click' (fn this.priceRow row)}}
                        >Set the price</Button>{{else}}{{text}}{{/if}}
                    {{else if
                      (eq col.key 'sort')
                    }}{{row.savedAt}}{{else}}{{text}}{{/if}}
                  </:cell>
                </DataTable>
              {{/if}}
            {{/if}}
            <Drawer
              class='price-drawer'
              @open={{this.pricing}}
              @onClose={{this.closePricing}}
              @label='Designs waiting for a price'
              @placement='end'
            >
              <:title><DrawerHead
                  @title='Price a design'
                  @onClose={{this.closePricing}}
                /></:title>
              <:default><PriceQueue
                  @realm={{this.realm}}
                  @context={{@context}}
                  @desk={{this.desk}}
                  @only={{this.pricingOnly}}
                  @viewCard={{this.openFromDrawer}}
                /></:default>
            </Drawer>
          </div>
        </:default>
      </Sidebar>
    </OfficePage>
    <style scoped>
      .pane {
        display: grid;
        gap: var(--boxel-sp);
        align-content: start;
        min-width: 0;
        padding: var(--boxel-sp-lg) var(--boxel-sp);
      }
      .design-cell {
        display: inline-flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
        min-width: 0;
      }
      .mono {
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-xs);
        font-variant-numeric: tabular-nums;
      }
      .muted {
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-xs);
      }
      .ell {
        min-width: 0;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .thumb {
        display: grid;
        place-items: center;
        flex: none;
        width: 2.75rem;
        height: 2.75rem;
        border-radius: var(--boxel-border-radius-sm);
        background-color: var(--muted);
      }
      .thumb img {
        max-width: 2rem;
        max-height: 2.4rem;
      }
    </style>
  </template>
}

export class TactileOffice extends CardDef {
  static displayName = 'Back office (page)';
  static icon = LayoutDashboardIcon;
  static prefersWideFormat = true;

  @field name = contains(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: TactileOffice) {
      return this.name ?? 'Tactile back office';
    },
  });

  static isolated = OfficeView;
}
