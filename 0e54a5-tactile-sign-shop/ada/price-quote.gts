// A custom design's price. The page shows the formula estimate at once
// (estimatePrice, the number staff see as "Formula $N"); "Ask us to confirm
// the price" shows the request as made at once and sends the design and the
// request in the background; staff price that revision in the
// back office; this page picks the price up when the shopper comes back to it,
// or every minute while it waits. Nothing here sends an amount: only the
// staff's Stripe Price is ever charged.

import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { Button } from '@cardstack/pretui/components/button';
import { Alert } from '@cardstack/pretui/components/alert';
import {
  designPrices,
  designPriceKey,
  priceComparison,
  type DesignPrice,
} from './design-prices';
import {
  recordedRevision,
  priceRequestOf,
  priceSendingOf,
  requestDesignPrice,
  isPrerender,
  money,
  type CartLine,
} from './cart';
import { account } from './account';
import type Owner from '@ember/owner';

export type QuoteState = 'none' | 'requested' | 'priced' | 'changed' | 'failed';
const CHECK_EVERY_MS = 60_000;

// One design's price state from what is known about it, shared by the sign
// pages and Account: `rev` is the revision on screen (or saved), `asked` the
// revision a price was asked for, `priced` whether that revision has a price.
export function priceStateOf(
  rev: number | undefined,
  asked: number | undefined,
  priced: boolean,
): Exclude<QuoteState, 'failed'> {
  if (priced) return 'priced';
  if (asked && asked === rev) return 'requested';
  if (asked) return 'changed';
  return 'none';
}

// self-check: the five answers the pages and Account rely on
{
  console.assert(
    priceStateOf(undefined, undefined, false) === 'none',
    'priceStateOf: never asked',
  );
  console.assert(
    priceStateOf(2, 2, false) === 'requested',
    'priceStateOf: asked for this revision',
  );
  console.assert(priceStateOf(2, 2, true) === 'priced', 'priceStateOf: priced');
  console.assert(
    priceStateOf(3, 2, false) === 'changed',
    'priceStateOf: changed after asking',
  );
  console.assert(
    priceStateOf(undefined, 2, false) === 'changed',
    'priceStateOf: unsaved change after asking',
  );
}

export class DesignQuote {
  @tracked error = '';
  // bumped after each request or check, so state re-reads this browser's records
  @tracked private seen = 0;

  // `line` is the design as on screen, or null before it has words or an id;
  // `request` gives the line to save when the shopper asks (it may set the design's id first).
  private line: () => CartLine | null;
  private request: () => CartLine | null;
  private history: () => { rev: string; note: string; at?: string }[];
  // saves the design to Your designs once a price is asked, so Account lists it
  private keep: () => Promise<void>;
  // where we email the shopper about this price; '' sends no email
  private email: () => string;

  constructor(
    line: () => CartLine | null,
    request: () => CartLine | null,
    history: () => { rev: string; note: string; at?: string }[],
    keep: () => Promise<void> = async () => {},
    email: () => string = () => '',
  ) {
    this.line = line;
    this.request = request;
    this.history = history;
    this.keep = keep;
    this.email = email;
  }

  // the email the last request here went to, and whether it went
  @tracked emailedTo = '';
  @tracked emailFailed = false;

  private get revision() {
    void this.seen;
    let l = this.line();
    return l?.designId ? recordedRevision(l) : undefined;
  }
  private get asked() {
    void this.seen;
    let l = this.line();
    return l?.designId ? priceRequestOf(l.designId) : undefined;
  }

  get price(): DesignPrice | undefined {
    let l = this.line();
    let rev = this.revision;
    return l && rev
      ? designPrices.prices[designPriceKey(l.designId, rev)]
      : undefined;
  }

  // the price staff set for the revision asked about, once the design changed after it
  get earlierPrice(): DesignPrice | undefined {
    let l = this.line();
    let asked = this.asked;
    return l && asked && asked !== this.revision
      ? designPrices.prices[designPriceKey(l.designId, asked)]
      : undefined;
  }

  // a request for the design on screen that this browser is still sending
  private get sending() {
    void this.seen;
    let l = this.line();
    return !!l?.designId && priceSendingOf(l.designId, l.buildHash);
  }

  get state(): QuoteState {
    if (this.error) return 'failed';
    if (this.sending) return 'requested';
    return priceStateOf(this.revision, this.asked, !!this.price);
  }

  // The page shows the request as made at once; the shop is told in the
  // background, however long it takes to answer.
  ask = async () => {
    let l = this.request();
    if (!l) return;
    this.askedHere = true;
    if (this.error) this.error = '';
    let email = this.email().trim();
    let sent = requestDesignPrice(l, this.history(), email);
    this.seen++;
    try {
      let { emailed } = await sent;
      this.emailedTo = emailed ? email : '';
      this.emailFailed = Boolean(email) && !emailed;
      await this.keep();
    } catch (e: any) {
      this.error = String(e?.message ?? e);
    } finally {
      this.seen++;
      // the price may already be set by the time the shop answers
      void this.check();
    }
  };

  // A request still being sent when the page was closed is sent again; the
  // shop finds the same design record, so nothing is made twice. One this page
  // sent itself is left alone. Runs after the render that called it, as asking
  // changes what that render read.
  private askedHere = false;
  resume = () => {
    if (this.askedHere || !this.sending) return;
    queueMicrotask(() => {
      if (!this.askedHere) void this.ask();
    });
  };

  check = async () => {
    let l = this.line();
    if (!l?.designId) return;
    let keys = [this.revision, this.asked]
      .filter((r): r is number => !!r)
      .map((r) => designPriceKey(l!.designId, r));
    try {
      await Promise.all(keys.map((k) => designPrices.load(k)));
    } catch {
      // offline: the next check asks again
    }
    this.seen++;
  };
}

interface Signature {
  // estimateCents: estimatePrice for the design on screen; accountHref: the Account page
  // bare: before a price is asked for, the block is the ask button alone, at the size of the page's buy button
  Args: {
    quote: DesignQuote;
    estimateCents: number;
    accountHref: string;
    bare?: boolean;
  };
}

// The price block on a sign page: the estimate, what state the price is in,
// and the one thing to do next. Checks for the price when the page takes
// focus, and every minute while a request waits.
export class PriceQuote extends Component<Signature> {
  private timer: ReturnType<typeof setInterval> | undefined;
  private onFocus = () => this.args.quote.check();

  constructor(owner: Owner, args: Signature['Args']) {
    super(owner, args);
    if (isPrerender()) return;
    globalThis.addEventListener?.('focus', this.onFocus);
    this.timer = setInterval(() => {
      if (this.args.quote.state === 'requested') this.args.quote.check();
    }, CHECK_EVERY_MS);
    this.args.quote.check();
    this.args.quote.resume();
  }

  willDestroy() {
    super.willDestroy();
    globalThis.removeEventListener?.('focus', this.onFocus);
    if (this.timer) clearInterval(this.timer);
  }

  get q() {
    return this.args.quote;
  }
  get is() {
    let s = this.q.state;
    return {
      none: s === 'none',
      requested: s === 'requested',
      priced: s === 'priced',
      changed: s === 'changed',
      failed: s === 'failed',
    };
  }
  get amount() {
    return this.q.price ? money(this.q.price.amount) : '';
  }
  // the ask button alone: no line above it, so no gap above it either
  get lone() {
    return !!this.args.bare && this.is.none;
  }
  get differs() {
    let p = this.q.price;
    return (
      !!p && !!this.args.estimateCents && p.amount !== this.args.estimateCents
    );
  }
  // the confirmed price against the estimate, with the staff's reason when it differs
  get comparison() {
    let p = this.q.price;
    return p
      ? priceComparison(p.amount, this.args.estimateCents, p.reason)
      : undefined;
  }
  get earlier() {
    return this.q.earlierPrice ? money(this.q.earlierPrice.amount) : '';
  }
  get signedIn() {
    return account.signedIn;
  }

  <template>
    <section
      class={{if this.lone 'quote lone' 'quote'}}
      aria-label='Price for this design'
    >
      {{! one live region for every state, so a change of state is announced }}
      <div class='state' role='status'>
        {{! the amount itself is printed once, by the page beside Add to cart }}
        {{#if this.is.priced}}
          {{! the price and Add to cart say it; a line is added only when the price isn't the estimate }}
          {{#if this.differs}}
            <p class='line'>{{this.comparison.line}}</p>
            {{#if this.comparison.reason}}<p
                class='hint'
              >{{this.comparison.reason}}</p>{{/if}}
          {{/if}}
        {{else if this.is.requested}}
          {{! the page's button reads "Waiting for our price"; this says how long and how to come back }}
          {{#if this.q.emailedTo}}
            <p class='hint'>We confirm the price, usually within one working
              day, and email you at
              {{this.q.emailedTo}}. It also shows on this page and in Your
              designs on your Account.</p>
          {{else if this.q.emailFailed}}
            <p class='hint'>We have your request, but our email to you didn’t
              go. We confirm the price, usually within one working day: it shows
              on this page and in Your designs on your Account.</p>
          {{else}}
            <p class='hint'>We confirm the price, usually within one working
              day. It shows on this page and in Your designs on your Account.</p>
          {{/if}}
        {{else if this.is.none}}
          {{#unless @bare}}<p class='hint'>The final price depends on your
              design: size, colors and logo. We confirm it before you can order.</p>{{/unless}}
        {{/if}}
      </div>
      {{#if this.is.requested}}
        {{#unless this.signedIn}}
          <Button @appearance='link' @size='s' @href={{@accountHref}}>Make an
            account to see it on any device</Button>
        {{/unless}}
      {{else if this.is.changed}}
        <Alert
          @tone='info'
          @title={{if
            this.earlier
            'You changed this design after we priced it'
            'You changed this design after asking for a price'
          }}
        >
          <:default>{{#if this.earlier}}The confirmed
              {{this.earlier}}
              was for the earlier version.{{else}}Your request was for the
              earlier version.{{/if}}
            Ask again to confirm the price of this one.</:default>
          <:action><Button
              @appearance='accent'
              @size='s'
              {{on 'click' this.q.ask}}
            >Ask us to confirm the price</Button></:action>
        </Alert>
      {{else if this.is.failed}}
        <Alert @tone='danger' @title='We couldn’t ask for the price'>
          <:default>{{this.q.error}}
            Your design is kept in this browser.</:default>
          <:action><Button
              @appearance='accent'
              @size='s'
              {{on 'click' this.q.ask}}
            >Try again</Button></:action>
        </Alert>
      {{else if this.is.none}}
        <Button
          @appearance='accent'
          @size={{if @bare 'l' 's'}}
          {{on 'click' this.q.ask}}
        >Ask us to confirm the price</Button>
      {{/if}}
    </section>
    <style scoped>
      .quote,
      .state {
        display: grid;
        justify-items: start;
        gap: var(--boxel-sp-xs);
      }
      .quote.lone {
        gap: 0;
      }
      .line {
        font-size: var(--boxel-font-size-sm);
      }
      .hint {
        font-size: var(--boxel-font-size-sm);
        color: var(--muted-foreground);
      }
    </style>
  </template>
}
