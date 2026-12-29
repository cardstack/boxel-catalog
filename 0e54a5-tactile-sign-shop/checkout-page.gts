import { CardDef, Component, contains, field } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import { tracked } from '@glimmer/tracking';
import { modifier } from 'ember-modifier';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { eq } from '@cardstack/boxel-ui/helpers';
import { realmURL } from '@cardstack/runtime-common';
import ShoppingCartIcon from '@cardstack/boxel-icons/shopping-cart';
import ArrowLeftIcon from '@cardstack/boxel-icons/arrow-left';
import { Button } from '@cardstack/pretui/components/button';
import { Field } from '@cardstack/pretui/components/field';
import { Input as TextInput } from '@cardstack/pretui/components/input';
import { scheduleOnce } from '@ember/runloop';
import { checkoutProblems } from './ada/checkout-check';
import { Stepper } from '@cardstack/pretui/components/stepper';
import { DatePicker } from '@cardstack/pretui/components/date-picker';
import { RadioCard } from '@cardstack/pretui/components/radio-card';
import type { ChoiceCardOption } from '@cardstack/pretui/internal/choice-cards';
import { ToggleGroup } from '@cardstack/pretui/components/toggle-group';
import { Toaster, ToastStore } from '@cardstack/pretui/components/toaster';
import { ToneToaster, ToneToastStore } from './ada/tone-toaster';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import { EmptyActions } from './ada/empty-actions';
import { Result } from '@cardstack/pretui/components/result';
import { StepList } from '@cardstack/pretui/components/step-list';
import { LoadFonts } from './ada/fonts';
import { DocumentScroll } from './ada/document-scroll';
import { designPicture } from './ada/sign-art';
import { dollars, MOUNTING_CENTS, RUSH_CENTS, RUSH_DAYS } from './ada/pricing';
import { ShopHeader } from './ada/shop-header';
import { isShopOwner } from './ada/owner';
import { OwnerNotice } from './ada/owner-notice';
import { pageHref, signHref } from './ada/routes';
import {
  cart,
  money,
  MOUNTINGS,
  QTY_MAX,
  type CartLine,
  type ShipTo,
} from './ada/cart';
import { ShareHead } from './ada/share-head';
import { CartGate } from './ada/cart-gate';
import { Alert } from '@cardstack/pretui/components/alert';
import { operations } from '@cardstack/base/operations';
import { designPrices, lineKey } from './ada/design-prices';
import {
  missingPrices,
  missingPriceText,
  checkoutLines,
  STRIPE_LINES_MAX,
  TOO_MANY_FOR_STRIPE,
  startPayment,
  confirmPayment,
  payErrorText,
  returnedSession,
  onTestKeys,
  orderCents,
  type PayState,
} from './ada/pay';
import { APP_ROOT } from './ada/realm-root';
import type Owner from '@ember/owner';

// Standard delivery: a needed-by date sooner than this can't be met.
const STANDARD_DAYS = 10;
const PAYMENTS = [
  {
    value: 'card',
    title: 'Card',
    description: 'You pay on Stripe’s secure page next.',
  },
  {
    value: 'invoice',
    title: 'Invoice my company',
    description: 'We email the invoice. Needs a PO number.',
  },
];
// only the mountings that have a Stripe Price
const MOUNT_OPTIONS = MOUNTINGS.filter((m) => m in MOUNTING_CENTS).map((m) => ({
  value: m,
  label: m,
}));
const SURFACES = [
  {
    value: 'Tape',
    title: 'Painted wall or door',
    description: 'Tape. Comes off clean when you move.',
  },
  {
    value: 'Screws',
    title: 'Brick, tile or rough wall',
    description: 'Screws and wall plugs, in the box.',
  },
  {
    value: 'Glass tape',
    title: 'Glass',
    description: 'Clear glass tape, tidy from both sides.',
  },
]
  .filter((o) => o.value in MOUNTING_CENTS)
  .map((o) => ({ ...o, price: `${dollars(MOUNTING_CENTS[o.value])} a sign` }));
// RadioCard yields plain ChoiceCardOptions; these options also carry a price
const priceOf = (opt: ChoiceCardOption) =>
  (opt as ChoiceCardOption & { price?: string }).price;
const STEPS = [
  { label: 'Paid' },
  { label: 'Being prepared' },
  { label: 'Printing' },
  { label: 'Out for delivery' },
];

const TITLE = 'Checkout · Tactile';

const isoInDays = (days: number) => {
  let d = new Date();
  d.setDate(d.getDate() + days);
  return d.toISOString().slice(0, 10);
};
// a line just changed on its sign page: focus it, then say what changed
const FlashLine = modifier(
  (el: HTMLElement, [just, landed]: [boolean, () => void]) => {
    if (!just) return;
    el.focus();
    let t = setTimeout(landed, 50);
    return () => clearTimeout(t);
  },
);

const readable = (iso: string) =>
  new Date(`${iso}T12:00:00`).toLocaleDateString('en-US', {
    month: 'short',
    day: 'numeric',
  });

class CheckoutPage extends Component<typeof Checkout> {
  shop = cart.load();
  @tracked payState: PayState = 'idle';
  @tracked payError = '';
  // a failure before Stripe (nothing charged) or while checking a payment Stripe may have taken
  @tracked failedBefore = true;
  testKeys = onTestKeys();

  constructor(owner: Owner, args: any) {
    super(owner, args);
    // Back from Stripe Checkout with a session to check.
    let sessionId = returnedSession();
    if (sessionId) this.confirmReturn(sessionId);
    // custom designs' prices live in the back office: read them before pay is offered
    designPrices.ensure(this.shop.lines);
    // back from a sign opened with a line's Edit: ?updated= or ?added= names that line
    let q = new URLSearchParams(globalThis.location?.search ?? '');
    let id = q.get('updated') || q.get('added');
    if (id) {
      if (this.shop.line(id)) {
        this.justId = id;
        this.justVerb = q.has('updated') ? 'Updated' : 'Added';
      }
      // a reload shows the cart, not the edit again
      let url = new URL(globalThis.location.href);
      url.searchParams.delete('updated');
      url.searchParams.delete('added');
      globalThis.history?.replaceState(globalThis.history.state, '', url.href);
    }
  }

  @tracked justId = '';
  justVerb = '';
  @tracked justStatus = '';
  landed = () => {
    this.justStatus = `${this.justVerb} · ${this.shop.line(this.justId)?.title ?? 'sign'}`;
    setTimeout(() => (this.justId = ''), 4000);
  };

  // The checkout operations live on AdaSign, and the realm's policy opens them
  // to visitors on a stored sign, not on the type: so they run on the shop's own
  // room-name sign, the one "Make one from scratch" opens.
  get signUrl() {
    return new URL('AdaSign/room-name', APP_ROOT).href;
  }
  signResource = this.args.context?.getCard(this, () => this.signUrl);

  private async sign() {
    for (let i = 0; i < 40 && !this.signResource?.card; i++)
      await new Promise((r) => setTimeout(r, 250));
    let card = this.signResource?.card;
    if (!card)
      throw new Error('Checkout isn’t ready yet. Try again in a moment.');
    return card;
  }

  callOperation = async (name: string, payload: Record<string, unknown>) => {
    let bucket = operations(await this.sign()) as unknown as Record<
      string,
      (p: Record<string, unknown>) => Promise<any>
    >;
    let answer = await bucket[name](payload);
    return answer?.callApi ?? answer;
  };

  get busy() {
    return this.payState === 'starting' || this.payState === 'confirming';
  }
  // Card payment needs only signs in the cart; a failed start shows its error
  // with Try again. An invoice isn't paid here.
  // Lookup keys with no Stripe Price: checked before the shopper presses pay.
  get missing() {
    return missingPrices(this.shop.lines, this.rushOn);
  }

  get payBlocked(): string {
    if (checkoutLines(this.shop.lines, this.rushOn).length > STRIPE_LINES_MAX)
      return TOO_MANY_FOR_STRIPE;
    let missing = this.missing;
    if (missing.length) return missingPriceText(missing);
    if (this.payment === 'invoice')
      return 'Invoices aren’t sent from here yet. Pay by card, or email us your PO.';
    return '';
  }

  // Fields are checked once the shopper leaves them, and all at once on pay.
  @tracked tried = false;
  @tracked touched: string[] = [];
  get problems() {
    return checkoutProblems(this.neededBy ?? '', this.email, this.ship);
  }
  err = (key: string) =>
    this.tried || this.touched.includes(key)
      ? this.problems.find((p) => p.key === key)?.message
      : undefined;
  touch = (event: Event) => {
    let key = (event.target as HTMLElement | null)?.closest<HTMLElement>(
      '[data-check]',
    )?.dataset.check;
    if (key && !this.touched.includes(key))
      this.touched = [...this.touched, key];
  };
  focusFirstProblem = () => {
    let key = this.problems[0]?.key;
    let el = document.querySelector<HTMLElement>(`[data-check='${key}']`);
    // a picker carries the mark on its wrapper: focus the control inside it
    (el?.matches('input, select, button, textarea')
      ? el
      : el?.querySelector<HTMLElement>('input, button, select')
    )?.focus();
  };
  pay = async () => {
    if (this.payBlocked || this.busy || this.shop.paid || !this.lines.length)
      return;
    if (this.problems.length) {
      this.tried = true;
      // eslint-disable-next-line ember/no-runloop -- focus moves once the re-render lands
      scheduleOnce('afterRender', this, this.focusFirstProblem);
      // one id, as the add-to-cart toast: pressing pay again replaces it
      this.fixToasts.show({
        id: 'fix',
        title: this.issueTitle,
        message: this.problems[0].message,
        tone: 'danger',
        duration: 8,
        actionLabel: 'Show me',
        onAction: this.focusFirstProblem,
      });
      return;
    }
    this.payState = 'starting';
    this.payError = '';
    try {
      await startPayment(this.shop, this.rushOn);
    } catch (err: any) {
      this.payState = 'failed';
      this.failedBefore = true;
      this.payError = payErrorText(err);
    }
  };

  confirmReturn = async (sessionId: string) => {
    this.payState = 'confirming';
    let result = await confirmPayment(
      this.callOperation,
      this.shop,
      sessionId,
      this.totalCents,
    );
    this.payState = result.state;
    this.failedBefore = false;
    this.payError = result.error;
  };
  // the ship-to is saved on the cart (and copied onto the order); payment lives on this page only
  get ship() {
    return this.shop.shipTo;
  }
  setShip = (key: keyof ShipTo, v: string) => this.shop.setShip(key, v);
  @tracked payment = 'card';
  @tracked po = '';
  // quantity, mounting, removal, email, company and needed-by go through the cart, so they survive a reload and follow the account
  get email() {
    return this.shop.email;
  }
  get neededBy() {
    return this.shop.neededBy;
  }
  get shipCompany() {
    return this.shop.company;
  }
  // a needed-by date only standard can't meet is payable only with rush, so rush starts on: the choice survives a reload
  @tracked rush = true;
  toasts = new ToastStore();
  // what still blocks payment, on its own red toaster
  fixToasts = new ToneToastStore();

  get teamHref() {
    return pageHref(this.realm, 'team');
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
  get accountHref() {
    return pageHref(this.realm, 'account');
  }

  get lines() {
    return this.shop.lines.map((l) => this.view(l));
  }

  view = (l: (typeof cart.lines)[number]) => ({
    ...l,
    img: designPicture(l),
    price: dollars((Number(l.qty) || 0) * (Number(l.priceCents) || 0)),
    offSale: this.missing.includes(lineKey(l)),
    just: l.id === this.justId,
    edit:
      l.sku === 'make-your-own'
        ? `${pageHref(this.realm, 'make')}?design=${l.designId}&line=${l.id}`
        : `${signHref(this.realm, l.sku || l.template || 'room-name')}?design=${l.designId}&line=${l.id}&from=checkout`,
  });

  get earliest() {
    return isoInDays(STANDARD_DAYS);
  }
  get earliestLabel() {
    return readable(this.earliest);
  }
  get earliestRush() {
    return isoInDays(RUSH_DAYS);
  }
  get earliestRushLabel() {
    return readable(this.earliestRush);
  }
  get validDate() {
    return /^\d{4}-\d{2}-\d{2}$/.test(this.neededBy) ? this.neededBy : '';
  }
  // rush is only offered when standard is too late but rush is not
  get rushOffered() {
    return (
      RUSH_CENTS !== undefined &&
      Boolean(this.validDate) &&
      this.validDate < this.earliest &&
      this.validDate >= this.earliestRush
    );
  }
  get tooSoon() {
    return Boolean(this.validDate) && this.validDate < this.earliestRush;
  }
  get rushOn() {
    return this.rushOffered && this.rush;
  }
  // rushOn implies RUSH_CENTS is set (rushOffered checks it)
  get rushPrice() {
    return dollars(RUSH_CENTS ?? 0);
  }
  get speed() {
    return this.rushOn ? 'rush' : 'standard';
  }
  get speeds() {
    return [
      {
        value: 'standard',
        title: 'Standard',
        description: `Arrives ${this.earliestLabel}`,
        price: 'Included',
      },
      {
        value: 'rush',
        title: 'Rush',
        description: `Arrives by ${readable(this.validDate)}`,
        price: dollars(RUSH_CENTS ?? 0),
      },
    ];
  }
  // the calendar grays out days before the earliest rush date; a date saved on the cart days ago can still have passed, so it is checked here too
  get datePassed() {
    return Boolean(this.validDate) && this.validDate < isoInDays(0);
  }
  get dateError() {
    if (this.datePassed)
      return `That date has passed. Choose ${this.earliestRushLabel} or later.`;
    if (this.tooSoon)
      return `Even with rush, the earliest we can get ${this.countLabel} to you is ${this.earliestRushLabel}.`;
    if (this.rushOffered && !this.rush)
      return `Standard delivery arrives after ${readable(this.validDate)}. Rush gets it there on time.`;
    return undefined;
  }
  // rush costs the same for one sign or a hundred, so say so beside the choice
  get rushNote() {
    return RUSH_CENTS === undefined
      ? ''
      : `Rush is a flat ${dollars(RUSH_CENTS)} per order, whatever its size.`;
  }
  get dateHint() {
    if (this.rushOn) return 'Rush gets it there on time.';
    return this.validDate
      ? 'Standard arrives in time.'
      : `Standard delivery takes about ${STANDARD_DAYS} days.`;
  }
  get emailError() {
    return this.err('email');
  }
  get poError() {
    return this.payment === 'invoice' && !this.po.trim()
      ? 'Enter the PO number your accounts team gave you, or pay by card.'
      : undefined;
  }
  get issues() {
    return [
      ...(this.tried ? this.problems : []),
      this.dateError && {
        targetPath: '"Needed on site by"',
        severity: 'error',
        message: 'The needed-by date is too soon',
      },
      this.poError && {
        targetPath: '"PO number"',
        severity: 'error',
        message: 'An invoice needs a PO number',
      },
    ].filter(Boolean) as {
      targetPath: string;
      severity: string;
      message: string;
    }[];
  }
  get issueTitle() {
    let n = this.issues.length;
    return n === 1
      ? 'One thing to fix before you can pay'
      : `${n} things to fix before you can pay`;
  }
  get countLabel() {
    return this.count === 1 ? '1 sign' : `${this.count} signs`;
  }
  get count() {
    return this.lines.reduce((n, l) => n + (Number(l.qty) || 0), 0);
  }
  // the cart's own subtotal, so this line always equals the drawer's
  get signsCents() {
    return this.shop.subtotalCents;
  }
  get signsTotal() {
    return money(this.signsCents);
  }
  get mountingCents() {
    return this.lines.reduce(
      (n, l) => n + (Number(l.qty) || 0) * (MOUNTING_CENTS[l.mounting] ?? 0),
      0,
    );
  }
  get mountingLabel() {
    let kinds = [...new Set(this.lines.map((l) => l.mounting))];
    return kinds.length === 1 && kinds[0]
      ? `Mounting, ${kinds[0].toLowerCase()}`
      : 'Mounting';
  }
  get allMounting() {
    let kinds = [...new Set(this.lines.map((l) => l.mounting))];
    return kinds.length === 1 ? kinds[0] : undefined;
  }
  get totalCents() {
    return orderCents(this.signsCents, this.lines, this.rushOn);
  }
  get total() {
    return money(this.totalCents);
  }
  get poHint() {
    return this.payment === 'invoice'
      ? 'Needed for an invoice. Printed on the invoice and the box.'
      : 'Optional with a card. Printed on the receipt and the box.';
  }

  setQty = (id: string, qty: number) => this.shop.setQty(id, qty);
  setMounting = (id: string, mounting: string) =>
    this.shop.setMounting(id, mounting);
  remove = (id: string) => {
    let line = this.shop.line(id);
    if (!line) return;
    let at = this.shop.lines.indexOf(line);
    this.shop.remove(id);
    // save now, not after the usual pause, so leaving the page can't drop the removal
    this.shop.flush();
    let name = line.title
      ? /sign$/i.test(line.title)
        ? line.title
        : `${line.title} sign`
      : 'sign';
    // one id: a second removal replaces the first toast, as the add-to-cart toast does
    this.toasts.show({
      id: 'removed',
      title: `Removed ${name}`,
      duration: 6,
      actionLabel: 'Undo',
      onAction: () => this.undoRemove(line, at),
    });
  };
  // puts the line back where it was, once
  undoRemove = (line: CartLine, at: number) => {
    if (this.shop.line(line.id)) return;
    let lines = [...this.shop.lines];
    lines.splice(at, 0, line);
    this.shop.lines = lines;
    this.shop.changed(0);
  };
  get saveFailed() {
    return this.shop.sync === 'offline';
  }
  retrySave = () => this.shop.flush();
  setEmail = (v: string) => this.shop.setDetail('email', v);
  setNeededBy = (v: string) => this.shop.setDetail('neededBy', v);
  setCompany = (v: string) => this.shop.setDetail('company', v);
  useEarliestRush = () => {
    this.setNeededBy(this.earliestRush);
    this.rush = true;
  };
  setSpeed = (v: string) => (this.rush = v === 'rush');
  setAllMounting = (mounting: string) => this.shop.setAllMountings(mounting);
  setPayment = (v: string) => (this.payment = v);
  set = (key: 'po', v: string) => (this[key] = v);
  prevent = (e: Event) => e.preventDefault();

  <template>
    <div class='co' {{LoadFonts}} {{DocumentScroll}}>
      <ShopHeader
        @realm={{this.realm}}
        @label='Secure checkout'
        @nav={{false}}
        @current='cart'
        @owner={{this.owner}}
      />

      {{#if this.owner}}
        <OwnerNotice @page='checkout' />
      {{else}}
        <CartGate>
          {{#if this.shop.paid}}
            <main class='done'>
              <Result
                @status='success'
                @title='Paid. Thank you.'
                @headingLevel={{1}}
                @description='We check your payment and prepare your order, usually within one business day. Most orders print as designed. If yours needs your approval first, we email you a final preview to check. You can also follow the order in your account.'
              >
                <:default>
                  <StepList
                    @steps={{STEPS}}
                    @current={{1}}
                    @label='Your order'
                  />
                </:default>
                <:extra>
                  <Button @appearance='accent' @href={{this.accountHref}}>See
                    your order</Button>
                  <Button @appearance='outlined' @href={{this.shopHref}}>Back to
                    the shop</Button>
                </:extra>
              </Result>
            </main>
          {{else if this.lines.length}}
            <form
              class='page'
              aria-labelledby='co-title'
              novalidate
              {{on 'submit' this.prevent}}
            >
              <div class='main'>
                <div class='head'>
                  <Button
                    class='back'
                    @appearance='outlined'
                    @size='sm'
                    @icon={{ArrowLeftIcon}}
                    @href={{this.shopHref}}
                  >Back to the shop</Button>
                  <h1 id='co-title'>Checkout</h1>
                </div>

                {{#if this.saveFailed}}
                  <Alert
                    @tone='danger'
                    @title='Your last change isn’t saved yet'
                  >
                    <:default>It is kept in this browser. Check your connection,
                      then try again.</:default>
                    <:action><Button
                        @size='sm'
                        @appearance='outlined'
                        {{on 'click' this.retrySave}}
                      >Try again</Button></:action>
                  </Alert>
                {{/if}}

                <section class='sec' aria-labelledby='s-cart'>
                  <div class='sec-head'>
                    <div>
                      <h2 id='s-cart'>1. Your signs</h2>
                      <p
                        class='muted small'
                        role='status'
                      >{{this.justStatus}}</p>
                    </div>
                    <div class='acts'>
                      <Button
                        @appearance='outlined'
                        @size='sm'
                        @href={{this.teamHref}}
                      >Add a room list</Button>
                      <Button
                        @appearance='outlined'
                        @size='sm'
                        @href={{this.shopHref}}
                      >Continue shopping</Button>
                    </div>
                  </div>
                  <ul class='lines'>
                    {{#each this.lines key='id' as |line|}}
                      <li
                        class='line'
                        data-just={{line.just}}
                        tabindex='-1'
                        {{FlashLine line.just this.landed}}
                      >
                        <img class='thumb' src={{line.img}} alt='' />
                        <div class='what'>
                          <h3>{{line.title}}</h3>
                          <p class='muted'>{{line.variantLabel}}</p>
                          {{#if line.offSale}}<p class='off-sale'>No price yet.
                              Open it and press “Ask us to confirm the price”.</p>{{/if}}
                          <ToggleGroup
                            @label='Mounting for {{line.title}}'
                            @options={{MOUNT_OPTIONS}}
                            @value={{line.mounting}}
                            @onValueChange={{fn this.setMounting line.id}}
                            @wrap={{true}}
                          />
                          <div class='acts'>
                            <Button
                              @appearance='outlined'
                              @href={{line.edit}}
                              @size='sm'
                              aria-label='Edit {{line.title}}'
                            >Edit</Button>
                            <Button
                              @appearance='outlined'
                              @size='sm'
                              aria-label='Remove {{line.title}}'
                              {{on 'click' (fn this.remove line.id)}}
                            >Remove</Button>
                          </div>
                        </div>
                        <div class='qty'>
                          <span class='price'>{{line.price}}</span>
                          <Field
                            @label='Quantity'
                            @reserveMessage={{false}}
                            as |id|
                          >
                            <Stepper
                              role='group'
                              aria-label='Quantity of {{line.title}}'
                              @controlId={{id}}
                              @value={{line.qty}}
                              @min={{1}}
                              @max={{QTY_MAX}}
                              @onValueChange={{fn this.setQty line.id}}
                            />
                          </Field>
                        </div>
                      </li>
                    {{/each}}
                  </ul>
                </section>

                <section class='sec' aria-labelledby='s-proof'>
                  <h2 id='s-proof'>2. Mounting and delivery</h2>
                  <p class='muted'>Two quick choices for all
                    {{this.countLabel}}. You can change a single sign above.</p>
                  <RadioCard
                    @label='What are the signs going on?'
                    @options={{SURFACES}}
                    @value={{this.allMounting}}
                    @onValueChange={{this.setAllMounting}}
                    as |opt|
                  >
                    <span class='opt'><span class='opt-text'><strong
                        >{{opt.title}}</strong><span
                          class='muted'
                        >{{opt.description}}</span></span><span
                        class='opt-price'
                      >{{priceOf opt}}</span></span>
                  </RadioCard>
                  <div class='grid'>
                    {{! the calendar opens in a popup, so leaving the button is not leaving the field: the date is checked on pay only }}
                    <div data-check='neededBy'>
                      <Field
                        @label='Needed on site by'
                        @hint={{this.dateHint}}
                        @error={{if
                          (this.err 'neededBy')
                          (this.err 'neededBy')
                          this.dateError
                        }}
                        @required={{true}}
                        as |id|
                      >
                        <DatePicker
                          id={{id}}
                          @value={{this.neededBy}}
                          @min={{this.earliestRush}}
                          @onValueChange={{this.setNeededBy}}
                        />
                      </Field>
                    </div>
                    <div {{on 'focusout' this.touch}}>
                      <Field
                        @label='Email for this order'
                        @hint='We contact you here if we have a question about your signs.'
                        @error={{this.emailError}}
                        @required={{true}}
                        as |id msg|
                      >
                        <TextInput
                          @controlId={{id}}
                          @type='email'
                          @value={{this.email}}
                          @onInput={{this.setEmail}}
                          @placeholder='facilities@company.com'
                          autocomplete='email'
                          data-check='email'
                          aria-describedby={{msg}}
                          aria-invalid={{if this.emailError 'true'}}
                        />
                      </Field>
                    </div>
                  </div>
                  {{#if this.rushOffered}}
                    <RadioCard
                      @label='Delivery'
                      @options={{this.speeds}}
                      @value={{this.speed}}
                      @onValueChange={{this.setSpeed}}
                      @orientation='horizontal'
                      @columns={{2}}
                      aria-describedby='rush-note'
                      as |opt|
                    >
                      <span class='opt'><span class='opt-text'><strong
                          >{{opt.title}}</strong><span
                            class='muted'
                          >{{opt.description}}</span></span><span
                          class='opt-price'
                        >{{priceOf opt}}</span></span>
                    </RadioCard>
                    <p class='muted small' id='rush-note'>{{this.rushNote}}</p>
                  {{/if}}
                  {{#if this.tooSoon}}
                    <div class='acts'>
                      <Button
                        @appearance='outlined'
                        @size='sm'
                        {{on 'click' this.useEarliestRush}}
                      >Use {{this.earliestRushLabel}} with rush</Button>
                      <Button
                        @appearance='outlined'
                        @size='sm'
                        @disabled={{true}}
                      >Send part of the order first</Button>
                    </div>
                  {{/if}}
                </section>

                <section class='sec' aria-labelledby='s-ship'>
                  <h2 id='s-ship'>3. Ship to</h2>
                  <div class='grid' {{on 'focusout' this.touch}}>
                    <Field
                      @label='Company (optional)'
                      @reserveMessage={{false}}
                      as |id|
                    ><TextInput
                        @controlId={{id}}
                        @value={{this.shipCompany}}
                        @onInput={{this.setCompany}}
                        autocomplete='shipping organization'
                      /></Field>
                    <Field
                      @label='Recipient name'
                      @required={{true}}
                      @error={{this.err 'name'}}
                      @reserveMessage={{false}}
                      as |id msg|
                    >
                      <TextInput
                        @controlId={{id}}
                        @value={{this.ship.name}}
                        @onInput={{fn this.setShip 'name'}}
                        autocomplete='shipping name'
                        data-check='name'
                        aria-describedby={{msg}}
                        aria-invalid={{if (this.err 'name') 'true'}}
                      />
                    </Field>
                    <div class='wide'>
                      <Field
                        @label='Street address'
                        @required={{true}}
                        @error={{this.err 'line1'}}
                        @reserveMessage={{false}}
                        as |id msg|
                      >
                        <TextInput
                          @controlId={{id}}
                          @value={{this.ship.line1}}
                          @onInput={{fn this.setShip 'line1'}}
                          autocomplete='shipping address-line1'
                          data-check='line1'
                          aria-describedby={{msg}}
                          aria-invalid={{if (this.err 'line1') 'true'}}
                        />
                      </Field>
                    </div>
                    <div class='wide'>
                      <Field
                        @label='Apartment, suite or floor (optional)'
                        @reserveMessage={{false}}
                        as |id|
                      >
                        <TextInput
                          @controlId={{id}}
                          @value={{this.ship.line2}}
                          @onInput={{fn this.setShip 'line2'}}
                          autocomplete='shipping address-line2'
                        />
                      </Field>
                    </div>
                    <Field
                      @label='City'
                      @required={{true}}
                      @error={{this.err 'city'}}
                      @reserveMessage={{false}}
                      as |id msg|
                    >
                      <TextInput
                        @controlId={{id}}
                        @value={{this.ship.city}}
                        @onInput={{fn this.setShip 'city'}}
                        autocomplete='shipping address-level2'
                        data-check='city'
                        aria-describedby={{msg}}
                        aria-invalid={{if (this.err 'city') 'true'}}
                      />
                    </Field>
                    <div class='pair'>
                      <Field
                        @label='State / region'
                        @required={{true}}
                        @error={{this.err 'state'}}
                        @reserveMessage={{false}}
                        as |id msg|
                      >
                        <TextInput
                          @controlId={{id}}
                          @value={{this.ship.state}}
                          @onInput={{fn this.setShip 'state'}}
                          autocomplete='shipping address-level1'
                          data-check='state'
                          aria-describedby={{msg}}
                          aria-invalid={{if (this.err 'state') 'true'}}
                        />
                      </Field>
                      <Field
                        @label='ZIP code'
                        @required={{true}}
                        @error={{this.err 'zip'}}
                        @reserveMessage={{false}}
                        as |id msg|
                      >
                        <TextInput
                          @controlId={{id}}
                          @value={{this.ship.zip}}
                          @onInput={{fn this.setShip 'zip'}}
                          autocomplete='shipping postal-code'
                          data-check='zip'
                          aria-describedby={{msg}}
                          aria-invalid={{if (this.err 'zip') 'true'}}
                        />
                      </Field>
                    </div>
                  </div>
                </section>

                <section class='sec' aria-labelledby='s-pay'>
                  <h2 id='s-pay'>4. Payment</h2>
                  <RadioCard
                    @label='Payment'
                    @options={{PAYMENTS}}
                    @value={{this.payment}}
                    @onValueChange={{this.setPayment}}
                    @orientation='horizontal'
                    @columns={{2}}
                  />
                  <Field
                    @label='PO number'
                    @hint={{this.poHint}}
                    @error={{this.poError}}
                    as |id|
                  >
                    <TextInput
                      @controlId={{id}}
                      @value={{this.po}}
                      @onInput={{fn this.set 'po'}}
                    />
                  </Field>
                </section>
              </div>

              <aside class='summary' aria-labelledby='s-sum'>
                <h2 id='s-sum'>Order summary</h2>
                <dl class='totals'>
                  <dt>{{this.countLabel}}</dt><dd>{{this.signsTotal}}</dd>
                  <dt>{{this.mountingLabel}}</dt><dd>{{money
                      this.mountingCents
                    }}</dd>
                  {{#if this.rushOn}}<dt>Rush</dt><dd
                    >{{this.rushPrice}}</dd>{{/if}}
                  {{! the Stripe checkout charges exactly this total, with no shipping added }}
                  <dt>Shipping</dt><dd>Free</dd>
                  <dt>Digital proof</dt><dd>Free</dd>
                  <dt class='total'>Total</dt><dd
                    class='total'
                  >{{this.total}}</dd>
                </dl>
                <p class='muted small'>This total is worked out from the signs
                  above.</p>
                {{#if (eq this.payState 'confirming')}}
                  <Alert @tone='info' @title='Checking your payment…'>One moment
                    while we confirm it.</Alert>
                {{else if (eq this.payState 'unpaid')}}
                  <Alert @tone='warning' @title='Not paid yet'>The checkout
                    wasn’t finished, so nothing was charged. Your cart is still
                    here.</Alert>
                {{else if (eq this.payState 'failed')}}
                  <Alert
                    @tone='danger'
                    @title={{if
                      this.failedBefore
                      'We couldn’t open payment'
                      'We couldn’t check your payment'
                    }}
                  >
                    <:default>{{this.payError}}{{if
                        this.failedBefore
                        ' Nothing was charged.'
                      }}</:default>
                    <:action><Button
                        @size='sm'
                        @appearance='outlined'
                        @busy={{this.busy}}
                        {{on 'click' this.pay}}
                      >Try again</Button></:action>
                  </Alert>
                {{/if}}
                <Button
                  @appearance='accent'
                  class='go'
                  @disabled={{if this.payBlocked true false}}
                  @busy={{this.busy}}
                  aria-describedby={{if this.payBlocked 'pay-why'}}
                  {{on 'click' this.pay}}
                >Continue to payment</Button>
                {{#if this.payBlocked}}
                  <p class='muted small' id='pay-why'>{{this.payBlocked}}</p>
                {{else if this.testKeys}}
                  <p class='muted small'>Test mode: use card 4242 4242 4242
                    4242, any future date, any CVC.</p>
                {{/if}}
                <Button
                  @appearance='outlined'
                  class='go'
                  @disabled={{true}}
                  aria-describedby='link-why'
                >Copy a link to this cart</Button>
                <p class='muted small' id='link-why'>Cart links are coming
                  later. To open this cart on another device now, use your
                  sign-in link from Account.</p>
                <ul class='promises muted small'>
                  <li>Every ADA sign is checked before you can order it</li>
                  <li>Mounting kit and install guide in the box</li>
                </ul>
              </aside>

              <div class='bar'>
                <span><span class='muted small'>Total</span>
                  <strong>{{this.total}}</strong></span>
                <Button
                  @appearance='accent'
                  @disabled={{if this.payBlocked true false}}
                  @busy={{this.busy}}
                  aria-describedby={{if this.payBlocked 'pay-why'}}
                  {{on 'click' this.pay}}
                >Continue to payment</Button>
              </div>
            </form>
          {{else}}
            <main class='done'>
              <EmptyState
                @title='Your cart is empty'
                @message='Signs you add wait here.'
              >
                <:action>
                  <EmptyActions @or={{true}}>
                    <:first><Button
                        @appearance='accent'
                        @href={{this.shopHref}}
                      >Shop ADA and wayfinding</Button></:first>
                    <:second><Button
                        @appearance='outlined'
                        @disabled={{true}}
                      >Reorder this set</Button></:second>
                  </EmptyActions>
                </:action>
              </EmptyState>
            </main>
          {{/if}}
        </CartGate>
      {{/if}}
      {{! outside the cart gate, so the Undo toast survives the switch to the empty state }}
      <Toaster
        @store={{this.toasts}}
        @placement='bottom-end'
        class='co-toaster'
      />
      <ToneToaster
        @store={{this.fixToasts}}
        @tone='danger'
        @label='Before you can pay'
        @lift={{true}}
      />
    </div>

    <style scoped>
      /* the header's cart button jumps here; clear the sticky header */
      #s-cart {
        scroll-margin-block-start: calc(
          var(--shop-header-h, 0rem) + var(--boxel-sp-lg)
        );
      }
      .co {
        container-type: inline-size;
        min-height: 100%;
        background: var(--background);
        color: var(--foreground);
      }
      .page {
        display: grid;
        grid-template-columns: minmax(0, 1fr) 21.25rem;
        gap: var(--boxel-sp-2xl);
        align-items: start;
        max-width: 80rem;
        margin: 0 auto;
        padding: var(--boxel-sp-xl);
      }
      .main {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-xl);
        min-width: 0;
      }
      .head {
        display: flex;
        flex-direction: column;
        align-items: flex-start;
        gap: var(--boxel-sp);
      }
      .main h1 {
        font-family: var(--font-serif);
        font-weight: 800;
        font-size: var(--boxel-font-size-2xl);
        letter-spacing: -0.025em;
        line-height: 1.05;
      }
      .muted {
        color: var(--muted-foreground);
      }
      .small {
        font-size: var(--boxel-font-size-xs);
      }
      .sec {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-sm);
        border-top: 1px solid var(--border);
        padding-top: var(--boxel-sp-lg);
      }
      .sec-head {
        display: flex;
        justify-content: space-between;
        align-items: baseline;
        gap: var(--boxel-sp-sm);
      }
      .lines {
        list-style: none;
        margin: 0;
        padding: 0;
        display: flex;
        flex-direction: column;
      }
      .line {
        display: grid;
        grid-template-columns: 5.25rem minmax(0, 1fr) auto;
        gap: var(--boxel-sp-lg);
        padding-block: var(--boxel-sp-lg);
        border-bottom: 1px solid var(--border);
        border-radius: var(--boxel-border-radius-sm);
        transition: var(--boxel-transition);
      }
      .line:last-child {
        border-bottom: none;
      }
      /* the line just edited: a tint that bleeds into the gutter, so nothing shifts */
      .line[data-just] {
        --_co-just: color-mix(in oklch, var(--selected) 50%, var(--background));
        background: var(--_co-just);
        box-shadow: 0 0 0 var(--boxel-sp-xs) var(--_co-just);
      }
      /* the sign picture draws its own shape: no rounding over it */
      .thumb {
        width: 5.25rem;
        height: auto;
      }
      .what {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-xs);
        min-width: 0;
      }
      .acts {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xs);
      }
      .qty {
        display: flex;
        flex-direction: column;
        align-items: end;
        gap: var(--boxel-sp-xs);
        width: 8rem;
      }
      .off-sale {
        margin: 0;
        color: var(--destructive);
      }
      .price {
        font-family: var(--font-mono);
        font-weight: 600;
      }
      .grid {
        display: grid;
        grid-template-columns: 1fr 1fr;
        gap: var(--boxel-sp-sm) var(--boxel-sp-lg);
      }
      .wide {
        grid-column: 1 / -1;
      }
      .pair {
        display: grid;
        grid-template-columns: 1fr 1fr;
        gap: var(--boxel-sp-sm);
      }
      .summary {
        position: sticky;
        top: calc(var(--shop-header-h, 0rem) + var(--boxel-sp-lg));
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-sm);
        background: var(--muted);
        color: var(--foreground);
        border-radius: var(--radius);
        padding: var(--boxel-sp-lg);
      }
      .totals {
        display: grid;
        grid-template-columns: 1fr auto;
        row-gap: var(--boxel-sp-xs);
        margin: 0;
      }
      .totals dd {
        margin: 0;
        font-family: var(--font-mono);
        text-align: end;
      }
      .totals .total {
        font-weight: 700;
        font-size: var(--boxel-font-size-md);
        border-top: 1px solid var(--border);
        padding-top: var(--boxel-sp-xs);
      }
      .opt {
        display: flex;
        justify-content: space-between;
        align-items: start;
        gap: var(--boxel-sp-sm);
        width: 100%;
      }
      .opt-text {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-5xs);
        min-width: 0;
      }
      .opt-price {
        font-family: var(--font-mono);
        white-space: nowrap;
      }
      .main h3 {
        font-size: var(--boxel-font-size);
        font-weight: 700;
      }
      .go {
        width: 100%;
      }
      .promises {
        margin: 0;
        padding-left: var(--boxel-sp-lg);
      }
      .bar {
        display: none;
      }
      .done {
        max-width: 40rem;
        margin: 0 auto;
        padding: var(--boxel-sp-2xl) var(--boxel-sp-lg);
      }
      @container (max-width: 47.5rem) {
        .page {
          grid-template-columns: minmax(0, 1fr);
          padding: var(--boxel-sp) var(--boxel-sp) 0;
        }
        .main h1 {
          font-size: var(--boxel-font-size-xl);
        }
        .line {
          grid-template-columns: 4rem minmax(0, 1fr);
        }
        .thumb {
          width: 4rem;
        }
        .qty {
          grid-column: 2;
          flex-direction: row-reverse;
          justify-content: space-between;
          align-items: end;
          width: auto;
        }
        .grid {
          grid-template-columns: minmax(0, 1fr);
        }
        .summary {
          position: static;
        }
        .bar {
          position: sticky;
          bottom: 0;
          margin-inline: calc(-1 * var(--boxel-sp));
          display: flex;
          justify-content: space-between;
          align-items: center;
          gap: var(--boxel-sp-sm);
          padding: var(--boxel-sp-sm) var(--boxel-sp);
          background: var(--background);
          border-top: 1px solid var(--border);
        }
        /* clear the sticky payment bar, so the toast never covers Continue to payment */
        /* shortcut: Toaster has no offset knob yet; switch to it once Pret UI adds one */
        .co-toaster {
          bottom: 3.5rem;
        }
      }
    </style>
  </template>
}

class CheckoutHead extends ShareHead {
  get title() {
    return TITLE;
  }
}

export class Checkout extends CardDef {
  static displayName = 'Checkout';
  static icon = ShoppingCartIcon;
  static prefersWideFormat = true;

  @field name = contains(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Checkout) {
      return this.name ?? 'Checkout';
    },
  });

  static isolated = CheckoutPage;
  static head = CheckoutHead;
}
