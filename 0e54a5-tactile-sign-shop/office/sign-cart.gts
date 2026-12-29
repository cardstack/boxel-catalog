import {
  CardDef,
  Component,
  contains,
  field,
  linksToMany,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import TextAreaField from '@cardstack/base/text-area';
import AddressField from '@cardstack/base/address';
import { JsonField } from '@cardstack/base/json-field';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { Button } from '@cardstack/pretui/components/button';
import { Alert } from '@cardstack/pretui/components/alert';
import {
  bxl,
  instance,
  operation,
  operations,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import ShoppingCartIcon from '@cardstack/boxel-icons/shopping-cart';
import { and, not } from '@cardstack/boxel-ui/helpers';
import {
  RowLink,
  openCard,
  OfficePage,
  PageHead,
  StatusLine,
  Status,
  StatGrid,
  Split,
  Panel,
  Eyebrow,
  Facts,
  type Fact,
  type OfficeStat,
} from './office-ui';
import { designPicture } from '../ada/sign-art';
import { logoExtrasFrom } from '../ada/layout';
import { variantFor } from '../ada/templates';
import {
  orderCents,
  cartBreakdown,
  breakdownFacts,
  savedBreakdown,
  stripeCheckout,
} from '../ada/pay';
import { liveHref } from '../ada/routes';
import { StripeDesk } from './stripe-desk';
import { Order, OrderLine } from './order';
import { pngOf } from './order-email';
import { makeStatus } from './order-proof';
import {
  orderLineFrom,
  orderFieldsFrom,
  stripeHasRush,
  shipToText,
} from './order-copy';
import { orderKeyFor } from '../ada/order-status';
import { realmURL } from '@cardstack/runtime-common';
import { checkoutBreakdown } from '../ada/pay';
import { RUSH_KEY } from '../ada/pricing';
import { STRIPE_PRICES } from '../ada/stripe-prices';
import {
  linePrice,
  lineKey,
  isDesignKey,
  savedDesignPrices,
  type Prices,
} from '../ada/design-prices';
import { SignDesign } from './sign-design';
import { APP_ROOT, importModule } from '../ada/realm-root';

const ENGINE_URL = new URL('ada/engine', APP_ROOT).href;

// A shopper's cart from the public Tactile site, the way guest carts work in
// any shop: the browser keeps a random cart token, and the cart itself lives
// here. Visitors create carts and update their own through `saveCart`, which
// only accepts the token the cart was made with. Nobody but the realm's own
// writers reads them.

interface Line {
  id: string;
  designId?: string;
  designUrl?: string;
  designRevision?: number;
  designSku?: string;
  sku?: string;
  variantSku?: string;
  variantLabel?: string;
  priceCents?: number;
  buildHash?: string;
  title?: string;
  templateLabel?: string;
  template?: string;
  tactile?: string[];
  visual?: string[];
  pictogram?: string | null;
  braille?: string;
  widthIn?: number;
  heightIn?: number;
  backingColor?: string;
  raisedColor?: string;
  qty?: number;
  location?: string;
  mounting?: string;
  adaReady?: boolean;
  // what the shop rebuilds the sign from: the program, its slider values, the third color and the logo
  source?: string;
  paramValues?: string;
  inlayColor?: string;
  logoSvg?: string | null;
  logoMode?: string | null;
  logoSize?: string | null;
  logoColor?: string | null;
}

// The cart's price as the shop computes it: each line's program rebuilt here,
// at the Stripe Price of the SKU its real size is, never the SKU or price the
// shopper's browser saved. A custom design is at the price staff saved on it
// (`custom`, read from its SignDesign).
export async function repriceCents(items: Line[], custom: Prices = {}) {
  let engine: any = await importModule(ENGINE_URL);
  let total = 0;
  for (let l of items) {
    let { key, price } = linePrice(l, custom);
    if (isDesignKey(key)) {
      if (!price)
        throw new Error(
          `“${l.title ?? 'A sign'}” has no saved price for its revision.`,
        );
      total += (Number(l.qty) || 0) * price.amount;
      continue;
    }
    if (!l.source)
      throw new Error(`“${l.title ?? 'A sign'}” has no program to price from.`);
    let params: Record<string, unknown> = {};
    try {
      params = JSON.parse(l.paramValues || '{}') ?? {};
    } catch {
      // no slider values: the program's defaults
    }
    let colors = {
      backingColor: l.backingColor,
      raisedColor: l.raisedColor,
      inlayColor: l.inlayColor,
    };
    let result = await engine.designFromProgram(
      l.source,
      { ...params, __style: l.template ?? '' },
      colors,
      logoExtrasFrom(l.logoSvg, l.logoMode, l.logoSize, l.logoColor),
      true,
    );
    if (!result.design)
      throw new Error(`“${l.title ?? 'A sign'}” didn’t rebuild.`);
    total +=
      (Number(l.qty) || 0) *
      variantFor(
        l.sku ?? '',
        result.design.layout.width,
        result.design.layout.height,
      ).priceCents;
  }
  return total;
}

// The least the cart can cost: checkout's total over signs priced here. Only
// for carts paid before checkout saved its breakdown, so rush is unknown and
// counted as not chosen (it only adds).
export async function minimumCents(items: Line[], custom: Prices = {}) {
  return orderCents(await repriceCents(items, custom), items);
}

function lines(json: string | null | undefined): Line[] {
  try {
    let parsed = JSON.parse(json ?? '[]');
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

// What startCheckout sends Stripe for this cart (see stripeLineItems).
function checkoutFor(cart: SignCart) {
  let items = lines(cart.itemsJson);
  let designs = (cart.designs ?? []) as any[];
  return stripeCheckout(
    items,
    savedBreakdown(cart.checkoutJson)?.rush === true,
    savedDesignPrices(items, designs).prices,
  );
}

const money = (cents: number) =>
  `$${(cents / 100).toFixed(cents % 100 ? 2 : 0)}`;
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

// The back office's view of one cart, in Site Studio's dense Pret UI look
// (CS-14601) and the Tactile theme: what the customer is buying, design by
// design, with who they are and where the payment stands.
class CartView extends Component<typeof SignCart> {
  @tracked checking = false;
  @tracked checkError = '';
  @tracked charged: number | null = null;
  @tracked repriced: number | null = null;

  @tracked checkNote = '';
  // a paid checkout whose amount differs from the total due, kept for "Create the order anyway"
  @tracked mismatch: {
    session: any;
    charged: number;
    due: number;
    breakdown: object;
  } | null = null;
  @tracked confirming = false;

  get realm(): string {
    return (this.args.model as any)[realmURL]?.href ?? APP_ROOT;
  }

  // this cart's order, found by the cart id it was copied from
  orderSearch = (this.args.context as any)?.getCards?.(
    this,
    () => ({
      filter: {
        on: { module: `${APP_ROOT}office/order`, name: 'Order' },
        eq: { cartId: this.args.model.id ?? '' },
      },
    }),
    () => [this.realm],
    { isLive: true },
  );
  // the designs this cart's lines were made from, for the prices staff saved on custom ones
  designSearch = (this.args.context as any)?.getCards?.(
    this,
    () => {
      let ids = [
        ...new Set(
          lines(this.args.model.itemsJson)
            .map((l) => l.designId)
            .filter(Boolean),
        ),
      ];
      return {
        filter: {
          on: { module: `${APP_ROOT}office/sign-design`, name: 'SignDesign' },
          any: (ids.length ? ids : ['-']).map((id) => ({
            eq: { designId: id },
          })),
        },
      };
    },
    () => [this.realm],
  );
  get designPrices() {
    return savedDesignPrices(
      lines(this.args.model.itemsJson),
      (this.designSearch?.instances ?? []) as any[],
    );
  }
  private async designsLoaded() {
    for (
      let i = 0;
      i < 40 && (!this.designSearch || this.designSearch.isLoading);
      i++
    )
      await new Promise((r) => setTimeout(r, 250));
    if (!this.designSearch || this.designSearch.isLoading)
      throw new Error('The cart’s designs didn’t load. Try again in a moment.');
  }
  // the shopper account the cart belongs to, so the order links it
  accountSearch = (this.args.context as any)?.getCards?.(
    this,
    () => ({
      filter: {
        on: {
          module: `${APP_ROOT}office/shopper-account`,
          name: 'ShopperAccount',
        },
        eq: { accountKey: this.args.model.accountKey || '-' },
      },
    }),
    () => [this.realm],
  );
  get order(): any {
    return ((this.orderSearch?.instances ?? []) as any[])[0];
  }
  openOrder = (event: MouseEvent) =>
    openCard((this.args as any).viewCard, this.order?.id, event);
  get ordered() {
    return this.args.model.paymentCheck === 'ordered' || Boolean(this.order);
  }

  // A cart the shopper paid for and nobody has checked yet is checked as soon
  // as a staff member opens it, so a payment becomes an order without anyone
  // having to know there is a button to press. Never while the page is being
  // prerendered: that is not a person, and it must not call Stripe or write.
  constructor(owner: any, args: any) {
    super(owner, args);
    if (globalThis.location?.pathname?.startsWith('/render/')) return;
    void this.checkOnOpen();
  }
  private async checkOnOpen() {
    let m = this.args.model;
    if (!m.stripeSession || m.paymentCheck) return;
    let searches = [this.orderSearch, this.accountSearch];
    for (let i = 0; i < 40 && searches.some((s) => !s || s.isLoading); i++)
      await new Promise((r) => setTimeout(r, 250));
    if (searches.some((s) => !s || s.isLoading) || this.ordered) return;
    await this.checkPayment();
  }

  get totals() {
    return cartBreakdown(
      this.args.model.itemsJson,
      this.args.model.checkoutJson,
      this.designPrices.prices,
    );
  }
  // only the breakdown saved at checkout; null on a cart that never saved one
  get breakdown() {
    return this.totals.recorded ? this.totals.breakdown : null;
  }
  // checkout started: a saved breakdown, or a Stripe checkout from before they were saved
  get checkedOut() {
    return Boolean(this.breakdown || this.args.model.stripeSession);
  }
  get breakdownFacts() {
    return breakdownFacts(this.totals.breakdown, this.totals.recorded);
  }
  // the Stripe checkout to ask about: the paid one, or the one checkout started
  get session() {
    return this.args.model.stripeSession || this.breakdown?.session || '';
  }

  // Staff check: what Stripe charged against the total due saved at
  // checkout (or, on an older cart, at least the cart priced afresh). A paid
  // match becomes the cart's one Order. A check that can't run changes nothing.
  checkPayment = async () => {
    let m = this.args.model;
    if (!this.session || this.checking) return;
    this.checking = true;
    this.checkError = '';
    this.checkNote = '';
    this.mismatch = null;
    this.confirming = false;
    try {
      if (this.ordered) {
        this.checkNote = `This cart is already order ${this.order?.orderNumber ?? ''}. No second order was made.`;
        return;
      }
      // a type-level callApi runs in the realm it is sent for: the back office's, where the Stripe key is
      let bucket = operations(StripeDesk) as unknown as Record<
        string,
        (p: Record<string, unknown>, o: { realm: string }) => Promise<any>
      >;
      let answer = await bucket.getSession(
        { sessionId: this.session },
        { realm: this.realm },
      );
      let response = answer?.callApi ?? answer;
      if (response?.status !== 200)
        throw new Error(`Stripe answered ${response?.status ?? 'nothing'}.`);
      let session = response.body ?? {};
      let charged = Number(session.amount_total) || 0;
      this.charged = charged;
      if (session.payment_status !== 'paid') {
        this.checkNote =
          'Not paid: Stripe has no payment for this checkout yet. No order was made.';
        return;
      }
      if (session.client_reference_id !== m.id) {
        this.checkNote =
          'Stripe’s payment is for a different cart. No order was made.';
        return;
      }
      let saved = this.breakdown;
      let due: number;
      let breakdown: object;
      let ok: boolean;
      let items = lines(m.itemsJson);
      // a custom design is checked against the price saved on its design here, never the cart's numbers
      if (items.some((l) => isDesignKey(lineKey(l)))) {
        await this.designsLoaded();
        let { prices, problem } = this.designPrices;
        if (problem) {
          this.checkNote = `${problem} No order was made.`;
          return;
        }
        let rush = saved
          ? saved.rush
          : stripeHasRush(session, STRIPE_PRICES[RUSH_KEY]?.id ?? '', RUSH_KEY);
        let ours = checkoutBreakdown(items, rush, undefined, prices);
        due = ours.totalCents;
        breakdown = { ...ours, session: this.session, savedAt: saved?.savedAt };
        ok = charged === due;
      } else if (saved) {
        due = saved.totalCents;
        breakdown = saved;
        ok = charged === due;
      } else {
        due = await minimumCents(items);
        this.repriced = due;
        ok = charged >= due;
        let rush = stripeHasRush(
          session,
          STRIPE_PRICES[RUSH_KEY]?.id ?? '',
          RUSH_KEY,
        );
        breakdown = {
          ...checkoutBreakdown(items, rush),
          session: this.session,
          rushFrom: 'stripe',
        };
      }
      if (!ok) {
        this.mismatch = { session, charged, due, breakdown };
        this.checkNote = `Differs: Stripe charged ${money(charged)}; ${saved ? 'the total due saved at checkout is' : 'the cart costs at least'} ${money(due)}. No order was made.`;
        return;
      }
      await this.createOrder(session, charged, breakdown);
    } catch (err: any) {
      this.checkError = String(err?.detail ?? err?.message ?? err);
    } finally {
      this.checking = false;
    }
  };

  // The cart's one Order, in one batch with marking the cart: markOrdered
  // refuses a cart that already has one, so a second press, or a second
  // person pressing at once, makes no second order.
  createOrder = async (session: any, charged: number, breakdown: object) => {
    let m = this.args.model;
    let account = ((this.accountSearch?.instances ?? []) as any[]).find(
      (a) => a.accountKey && a.accountKey === m.accountKey,
    );
    let paid = {
      session: String(session.id ?? this.session),
      chargedCents: charged,
      currency: String(session.currency ?? 'usd'),
    };
    let pngs = await Promise.all(this.lines.map((l) => pngOf(l.art)));
    let order = new Order({
      // the order key comes from the cart's own token, so the shopper's account reaches the order without a link
      ...orderFieldsFrom(
        m,
        paid,
        breakdown,
        new Date(),
        m.cartToken ? await orderKeyFor(m.cartToken) : crypto.randomUUID(),
      ),
      lines: this.lines.map((l, i) => {
        let { price } = linePrice(l, this.designPrices.prices);
        return new OrderLine({
          ...orderLineFrom(
            { ...l, priceCents: price?.amount ?? l.priceCents },
            l.art,
            price?.id ?? '',
          ),
          picturePng: pngs[i],
        });
      }),
      account: account ?? null,
    });
    let [created] = (await (operations(m) as any).atomic((b: any) => {
      let minted = b.create(order);
      b.markOrdered({});
      return [minted];
    })) as [{ id: string }];
    this.mismatch = null;
    this.confirming = false;
    // the batch names the order but this unsaved instance never gets that id, so the email runs on the stored order
    let stored = await this.args.context?.store.get(created.id);
    // the customer's status page first, so the received email can link to it
    if (stored instanceof Order) {
      try {
        await makeStatus(stored, this.args.context?.commandContext);
      } catch (e) {
        console.warn(
          'order status page not made; opening the order makes it',
          e,
        );
      }
    }
    let made = stored instanceof Order ? stored : order;
    this.checkNote = `Order ${order.orderNumber} created: Stripe charged ${money(charged)}.${await this.emailReceived(made)}${await this.emailShop(made)}`;
    // the order is the next thing staff work on: open it
    (this.args as any).viewCard?.(new URL(created.id), 'isolated');
  };

  // Tells the customer the shop has their order; a failed email never undoes the order.
  private async emailReceived(order: Order): Promise<string> {
    if (!order.buyerEmail)
      return ' This order has no customer email, so let them know yourself.';
    try {
      let bucket = operations(order) as unknown as Record<
        string,
        (p: Record<string, unknown>) => Promise<any>
      >;
      let answer = await bucket.emailReceived({});
      let status = (answer?.callApi ?? answer)?.status;
      if (status !== 200)
        throw new Error(`Resend answered ${status ?? 'nothing'}`);
      return ` We emailed the customer at ${order.buyerEmail}.`;
    } catch (e) {
      console.warn('order received email not sent', e);
      return ' The email to the customer didn’t go, so let them know yourself.';
    }
  }

  // The shop's own new-order email, as the automation path sends it; a failed email never undoes the order.
  private async emailShop(order: Order): Promise<string> {
    try {
      let bucket = operations(order) as unknown as Record<
        string,
        (p: Record<string, unknown>) => Promise<any>
      >;
      let answer = await bucket.emailShopNewOrder({});
      let status = (answer?.callApi ?? answer)?.status;
      if (status !== 200)
        throw new Error(`Resend answered ${status ?? 'nothing'}`);
      return ' We emailed the shop too.';
    } catch (e) {
      console.warn('shop new-order email not sent', e);
      return ' The shop’s new-order email didn’t go.';
    }
  }

  get mismatchCharged() {
    return this.mismatch ? money(this.mismatch.charged) : '';
  }
  get mismatchDue() {
    return this.mismatch ? money(this.mismatch.due) : '';
  }

  askAnyway = () => {
    this.confirming = true;
  };
  cancelAnyway = () => {
    this.confirming = false;
  };
  createAnyway = async () => {
    let mm = this.mismatch;
    if (!mm || this.checking) return;
    this.checking = true;
    this.checkError = '';
    try {
      await this.createOrder(mm.session, mm.charged, mm.breakdown);
    } catch (err: any) {
      this.checkError = String(err?.detail ?? err?.message ?? err);
    } finally {
      this.checking = false;
    }
  };

  get printGate() {
    if (this.ordered) return { tone: 'ok', label: 'Order created' };
    switch (this.args.model.paymentCheck) {
      case 'matches':
        return { tone: 'ok', label: 'Clear to print · payment matches' };
      case 'confirmed':
        return { tone: 'ok', label: 'Clear to print · staff confirmed' };
      case 'differs':
        return { tone: 'bad', label: 'Held · payment differs' };
      default:
        return { tone: 'warn', label: 'Held · check payment first' };
    }
  }
  get lines() {
    return lines(this.args.model.itemsJson).map((l) => {
      let qty = Number(l.qty) || 0;
      return {
        ...l,
        qty,
        // the shop's one picture of a design, laid out like its print file; the order keeps it
        art: designPicture(l as any),
        size:
          l.variantLabel ||
          (l.widthIn ? `${l.widthIn} × ${l.heightIn} in` : ''),
        price: money(qty * this.unitCents(l)),
        unit: money(this.unitCents(l)),
      };
    });
  }
  // a line's unit price: its Stripe Price (a custom design's as saved on the design), else what the cart saved
  private unitCents(l: Line) {
    return (
      linePrice(l, this.designPrices.prices).price?.amount ??
      (Number(l.priceCents) || 100)
    );
  }
  get designCount() {
    return new Set(this.lines.map((l) => l.designId || l.id)).size;
  }
  get allPass() {
    return (
      this.lines.length > 0 && this.lines.every((l) => l.adaReady !== false)
    );
  }
  get paid() {
    return Boolean(this.args.model.stripeSession);
  }
  get savedAt() {
    return when(this.args.model.savedAt);
  }
  get createdAt() {
    return when(this.args.model.createdAt);
  }
  get customer() {
    let m = this.args.model;
    return m.company || m.contactEmail || 'Guest';
  }
  get stats(): OfficeStat[] {
    let m = this.args.model;
    return [
      {
        label: 'Signs',
        tone: 'info',
        value: m.itemCount ?? 0,
        hint: `${this.lines.length} lines`,
      },
      this.checkedOut
        ? {
            label: 'Total due',
            tone: 'neutral',
            value: money(this.totals.breakdown.totalCents),
            roll: false,
            hint: this.breakdown ? 'saved at checkout' : 'rush not recorded',
          }
        : {
            label: 'Total so far',
            tone: 'neutral',
            value: money(this.totals.breakdown.totalCents),
            roll: false,
            hint: 'signs and mounting',
          },
      {
        label: 'Designs',
        tone: 'neutral',
        value: this.designCount,
        hint: 'each its own SKU',
      },
      {
        label: 'Updated',
        tone: this.paid ? 'success' : 'warning',
        value: this.paid ? 'Paid' : 'Open',
        roll: false,
        hint: this.savedAt,
      },
    ];
  }
  get customerFacts() {
    let m = this.args.model;
    return [
      { key: 'Company', value: m.company || '—' },
      { key: 'Contact email', value: m.contactEmail || '—' },
      { key: 'Ship to', value: shipToText(m) || '—' },
      { key: 'Needed by', value: m.neededBy || '—' },
      { key: 'Notes', value: m.notes || '—' },
    ];
  }
  get paymentFacts(): Fact[] {
    return [
      {
        key: 'Status',
        value: '',
        note: this.paid
          ? 'Shopper came back paid; confirm in Stripe'
          : this.checkedOut
            ? 'Checked out, not paid'
            : 'Not checked out',
        tone: (this.paid
          ? 'ok'
          : this.checkedOut
            ? 'warn'
            : 'off') as Fact['tone'],
      },
      { key: 'Session', value: this.session || '—', mono: true },
      { key: 'Saved', value: this.savedAt },
      {
        key: 'Total due at checkout',
        value: this.breakdown
          ? money(this.breakdown.totalCents)
          : this.checkedOut
            ? 'Not recorded'
            : '—',
      },
      {
        key: 'Stripe charged',
        value: this.charged === null ? '—' : money(this.charged),
      },
      ...(this.repriced === null
        ? []
        : [{ key: 'Cart costs at least', value: money(this.repriced) }]),
    ];
  }

  <template>
    <OfficePage>
      <PageHead @eyebrow='Back office · Cart' @title={{this.customer}}>
        {{if @model.contactEmail @model.contactEmail 'No email yet'}}
        · started
        {{this.createdAt}}
      </PageHead>

      <StatusLine @label='Order status'>
        <Status @tone={{if this.paid 'ok' 'warn'}}>{{if
            this.paid
            'Checked out'
            'Open cart'
          }}</Status>
        <Status @tone={{if this.allPass 'ok' 'bad'}}>{{if
            this.allPass
            'Every sign passes'
            'A sign needs changes'
          }}</Status>
        <Status @tone={{if @model.contactEmail 'ok' 'off'}}>{{if
            @model.contactEmail
            'Contact email given'
            'No contact email'
          }}</Status>
        {{#if @model.neededBy}}<Status @tone='off'>Needed by
            {{@model.neededBy}}</Status>{{/if}}
        {{#if this.breakdown.rush}}<Status
            @tone={{if this.paid 'warn' 'off'}}
          >{{if this.paid 'Rush' 'Rush chosen, not paid'}}</Status>{{/if}}
        {{#if this.paid}}<Status
            @tone={{this.printGate.tone}}
          >{{this.printGate.label}}</Status>{{/if}}
      </StatusLine>

      <StatGrid @stats={{this.stats}} />

      <Panel
        @title='Lines'
        @meta='{{this.lines.length}} designs · {{@model.itemCount}} signs'
      >
        <div class='row thead'>
          <span></span><Eyebrow>Design</Eyebrow><Eyebrow>Where</Eyebrow><Eyebrow
          >Qty</Eyebrow><Eyebrow class='r'>Total</Eyebrow>
        </div>
        {{#each this.lines as |l|}}
          <div class='row item'>
            <span class='thumb'><img src={{l.art}} alt='' /></span>
            <span class='what'>
              <strong class='ell'>{{l.title}}</strong>
              <span class='muted ell'>{{l.templateLabel}}
                ·
                {{l.size}}
                ·
                {{l.mounting}}</span>
              {{#if l.designUrl}}
                <RowLink
                  class='mono ell'
                  @href={{l.designUrl}}
                  @viewCard={{@viewCard}}
                >{{if l.designSku l.designSku l.variantSku}}{{#if
                    l.designRevision
                  }} · rev {{l.designRevision}}{{/if}}</RowLink>
              {{else}}
                <span class='mono ell'>{{if
                    l.designSku
                    l.designSku
                    l.variantSku
                  }}</span>
              {{/if}}
            </span>
            <span class='ell'>{{if l.location l.location '—'}}</span>
            <span class='mono'>{{l.qty}} × {{l.unit}}</span>
            <Status class='r' @tone={{if l.adaReady 'ok' 'bad'}}><span
                class='mono'
              >{{l.price}}</span></Status>
          </div>
        {{else}}
          <div class='row one'><span class='muted'>Nothing in this cart.</span></div>
        {{/each}}
        <div class='row total'><Eyebrow>Signs subtotal</Eyebrow><span
            class='mono'
          >{{@model.subtotal}}</span></div>
        {{#if this.order}}
          <p class='pad muted'>The checkout breakdown is on order
            <a
              class='mono design-link'
              href={{this.order.id}}
              {{on 'click' this.openOrder}}
            >{{this.order.orderNumber}}</a>.</p>
        {{/if}}
      </Panel>

      {{#if (and this.checkedOut (not this.order))}}
        <Panel
          @title='Checkout breakdown'
          @meta={{if
            this.breakdown
            'saved when the shopper went to pay'
            'from the cart’s lines'
          }}
        >
          <Facts @items={{this.breakdownFacts}} />
          {{#unless this.breakdown}}
            <p class='pad muted'>Worked out from the cart’s lines: this cart
              went to Stripe before checkout saved its breakdown, so rush wasn’t
              recorded.</p>
          {{/unless}}
        </Panel>
      {{/if}}

      <Split>
        <Panel @title='Customer' @meta='guest checkout'>
          <Facts @items={{this.customerFacts}} />
        </Panel>
        <Panel @title='Payment' @meta='Stripe, test mode'>
          <Facts @items={{this.paymentFacts}} />
          <div role='status'>{{#if this.checkNote}}<p
                class='pad muted'
              >{{this.checkNote}}</p>{{/if}}</div>
          {{#if this.checkError}}<Alert
              class='pad'
              @tone='danger'
              @title='Payment check failed'
            >{{this.checkError}}
              Check again, or look the session up on the Stripe desk.</Alert>{{/if}}
          {{#if this.order}}
            <p class='pad muted'>Order
              <span class='mono'>{{this.order.orderNumber}}</span>
              was made from this cart. The shopper can no longer change it.</p>
          {{/if}}
          {{#if this.confirming}}
            <Alert
              class='pad'
              @tone='warning'
              @title='Create the order anyway?'
            >
              Stripe charged
              {{this.mismatchCharged}}; the cart’s total due is
              {{this.mismatchDue}}. The order will record the
              {{this.mismatchCharged}}
              Stripe charged.
              <div class='actions'>
                <Button
                  @size='sm'
                  @appearance='filled'
                  @busy={{this.checking}}
                  {{on 'click' this.createAnyway}}
                >Create the order</Button>
                <Button
                  @size='sm'
                  @appearance='outlined'
                  {{on 'click' this.cancelAnyway}}
                >Cancel</Button>
              </div>
            </Alert>
          {{/if}}
          {{#if (and this.session (not this.ordered))}}
            <div class='pad actions'>
              <Button
                @size='sm'
                @appearance='outlined'
                @busy={{this.checking}}
                {{on 'click' this.checkPayment}}
              >Check payment</Button>
              {{#if this.mismatch}}
                <Button
                  @size='sm'
                  @appearance='outlined'
                  {{on 'click' this.askAnyway}}
                >Create the order anyway</Button>
              {{/if}}
            </div>
          {{/if}}
        </Panel>
      </Split>
    </OfficePage>
    <style scoped>
      .mono {
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-xs);
        font-variant-numeric: tabular-nums;
      }
      .design-link {
        color: var(--foreground);
        text-underline-offset: 0.2em;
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
      .pad {
        padding: var(--boxel-sp-4xs) var(--boxel-sp-sm);
      }
      .actions {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .row {
        display: grid;
        align-items: center;
        column-gap: var(--boxel-sp-sm);
        min-height: 1.875rem;
        padding: var(--boxel-sp-4xs) var(--boxel-sp-sm);
        border-top: 1px solid var(--border);
      }
      .row.one {
        grid-template-columns: minmax(0, 1fr);
      }
      .thead,
      .item {
        grid-template-columns:
          3.25rem minmax(0, 2.2fr) minmax(0, 1fr)
          5.5rem 5rem;
      }
      .item {
        position: relative;
        padding-block: var(--boxel-sp-2xs);
      }
      .r {
        justify-self: end;
      }
      .thumb {
        display: grid;
        place-items: center;
        height: 3.5rem;
        border-radius: var(--boxel-border-radius-sm);
        background: var(--muted);
      }
      .thumb img {
        max-width: 2.75rem;
        max-height: 3rem;
        filter: drop-shadow(0 2px 3px rgb(0 0 0 / 0.18));
      }
      .what {
        display: grid;
        gap: 0.0625rem;
        min-width: 0;
      }
      .grand {
        font-size: var(--boxel-font-size-lg);
        font-weight: 700;
        font-variant-numeric: tabular-nums;
      }
      .total {
        grid-template-columns: 1fr auto;
        font-weight: 700;
      }
    </style>
  </template>
}

export class SignCart extends CardDef {
  static displayName = 'Sign Cart';
  static prefersWideFormat = true;
  static icon = ShoppingCartIcon;

  // the browser's secret for this cart; only a request carrying it may save
  @field cartToken = contains(StringField);
  @field itemsJson = contains(TextAreaField);
  @field itemCount = contains(NumberField);
  @field subtotal = contains(StringField);
  @field contactEmail = contains(StringField);
  @field company = contains(StringField);
  @field neededBy = contains(StringField);
  @field notes = contains(TextAreaField);
  // where the signs ship: the recipient and the shared address field (US only for now, so no country)
  @field shipName = contains(StringField);
  @field shipTo = contains(AddressField);
  // set once the shopper comes back from Stripe; staff confirm it in Stripe
  @field stripeSession = contains(StringField);
  // staff's payment check: '' (not checked), matches, differs, confirmed (older carts) or ordered (its Order exists)
  @field paymentCheck = contains(StringField);
  @field createdAt = contains(StringField);
  @field savedAt = contains(StringField);
  // the shopper account this cart belongs to (their secret account key); empty for a guest
  @field accountKey = contains(StringField);
  // what checkout sent to Stripe, saved once as the shopper left to pay (pay.ts checkoutBreakdown); empty on carts paid before it was saved
  @field checkoutJson = contains(TextAreaField);
  // The records of the cart's custom designs (linkDesigns), which hold the
  // price staff saved. Only ever added to; pricing reads the ones the cart's
  // lines name, so a design the cart no longer holds is ignored.
  @field designs = linksToMany(SignDesign);
  // What startCheckout sends Stripe, built here where the cart is indexed:
  // the saved lines at the shop's prices, custom designs at the price staff
  // saved on their linked records (savedDesignPrices), and the rush saved by
  // recordCheckout. Nobody writes these; no lines when one has no price.
  @field stripeLineItems = contains(JsonField, {
    computeVia: function (this: SignCart) {
      return checkoutFor(this).lines;
    },
  });

  @operation static saveCart = {
    base: 'transform',
    params: {
      cartToken: StringField,
      itemsJson: StringField,
      itemCount: NumberField,
      subtotal: StringField,
      contactEmail: StringField,
      company: StringField,
      neededBy: StringField,
      notes: StringField,
      shipName: StringField,
      shipLine1: StringField,
      shipLine2: StringField,
      shipCity: StringField,
      shipState: StringField,
      shipZip: StringField,
      stripeSession: StringField,
      savedAt: StringField,
    },
    transformations: bxl`
      assert(.cartToken == params("cartToken"); "This cart was started in another browser");
      assert(OR(.paymentCheck == null; .paymentCheck != "ordered"); "This cart is now an order. Start a new cart.");
      .itemsJson = params("itemsJson");
      .itemCount = params("itemCount");
      .subtotal = params("subtotal");
      .contactEmail = params("contactEmail");
      .company = params("company");
      .neededBy = params("neededBy");
      .notes = params("notes");
      .shipName = params("shipName");
      .shipTo = { addressLine1: params("shipLine1"), addressLine2: params("shipLine2"), city: params("shipCity"), state: params("shipState"), postalCode: params("shipZip") };
      .stripeSession = params("stripeSession");
      .savedAt = params("savedAt");
    `,
  } satisfies OperationDeclaration;

  // Checkout's breakdown, saved by the browser holding the cart token before it goes to Stripe.
  @operation static recordCheckout = {
    base: 'transform',
    params: { cartToken: StringField, checkoutJson: StringField },
    transformations: bxl`
      assert(.cartToken == params("cartToken"); "This cart was started in another browser");
      assert(OR(.paymentCheck == null; .paymentCheck != "ordered"); "This cart is now an order. Start a new cart.");
      assert(OR(.stripeSession == null; .stripeSession == ""); "This cart is already paid");
      .checkoutJson = params("checkoutJson");
    `,
  } satisfies OperationDeclaration;

  // Links the cart to one of its custom designs' records, before checkout:
  // only the browser holding the cart token can (never an empty token), only
  // a design the cart's own lines name, and each design once.
  @operation static linkDesigns = {
    base: 'transform',
    params: { cartToken: StringField, design: StringField },
    transformations: bxl`
      assert(AND(.cartToken != null; .cartToken != ""; .cartToken == params("cartToken")); "This cart was started in another browser");
      assert(OR(.paymentCheck == null; .paymentCheck != "ordered"); "This cart is now an order. Start a new cart.");
      assert(.itemsJson | fromjson | map(.designUrl == params("design")) | any; "That design is not in this cart.");
      assert(.designs | map(.id == params("design")) | any | not; "That design is already linked.");
      append(.designs, card(params("design")));
    `,
  } satisfies OperationDeclaration;

  // A Stripe checkout for this cart, on the Stripe key shared into this
  // realm. Stripe charges only what the shop built from the cart as it last
  // indexed it, and sends the shopper back only to this shop; the caller
  // sends nothing. A callApi can't compare a token, so the policy grant
  // refuses a cart with no token, or one already paid or ordered; anyone else
  // holding the cart's address could only open a checkout for it at the
  // shop's prices.
  @operation static startCheckout = {
    base: 'callApi',
    label: 'Open a Stripe checkout for this cart, at the shop’s prices',
    params: {},
    method: 'POST',
    url: 'https://api.stripe.com/v1/checkout/sessions',
    headers: { authorization: 'Bearer {{apiKey}}' },
    form: {
      mode: 'payment',
      success_url: `${liveHref('checkout')}?checkout={CHECKOUT_SESSION_ID}`,
      cancel_url: liveHref('checkout'),
      client_reference_id: instance('id'),
      // the email typed at checkout, so Stripe doesn't ask for it again
      customer_email: instance('contactEmail'),
      line_items: instance('stripeLineItems'),
    },
  } satisfies OperationDeclaration;

  // Staff only (no policy grant): marks the cart as made into its order, in
  // the batch that creates the order; refused once it has one.
  @operation static markOrdered = {
    base: 'transform',
    label: 'Mark this cart as made into an order',
    transformations: bxl`
      assert(OR(.paymentCheck == null; .paymentCheck != "ordered"); "This cart already has an order");
      .paymentCheck = "ordered";
    `,
  } satisfies OperationDeclaration;

  // Attaches a guest cart to an account: only the browser holding the cart token can.
  @operation static claim = {
    base: 'transform',
    params: { cartToken: StringField, accountKey: StringField },
    transformations: bxl`
      assert(.cartToken == params("cartToken"); "This cart was started in another browser");
      assert(OR(.paymentCheck == null; .paymentCheck != "ordered"); "This cart is now an order. Start a new cart.");
      .accountKey = params("accountKey");
    `,
  } satisfies OperationDeclaration;

  @field cardTitle = contains(StringField, {
    computeVia: function (this: SignCart) {
      let who = this.company || this.contactEmail || 'Guest';
      return `${who} · ${this.itemCount ?? 0} signs`;
    },
  });

  static isolated = CartView;
}

// touched for re-index
