import {
  CardDef,
  Component,
  FieldDef,
  contains,
  containsMany,
  field,
  linksTo,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import TextAreaField from '@cardstack/base/text-area';
import {
  bxl,
  instance,
  linkTo,
  operation,
  params,
  realmConfig,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import { LIVE_REALM, liveHref, orderHref } from '../ada/routes';
import ReceiptIcon from '@cardstack/boxel-icons/receipt';
import { ShopperAccount } from './shopper-account';
import {
  OfficePage,
  PageHead,
  StatusLine,
  StatGrid,
  Split,
  Panel,
  Status,
  StepStatus,
  Eyebrow,
  Facts,
  type OfficeStat,
} from './office-ui';
import { ProofDesk } from './order-proof';
import { savedBreakdown, breakdownFacts } from '../ada/pay';
import { OrderStatus } from './order-status';
import { proofRule } from '../ada/order-status';
import {
  emailHtml,
  emailText,
  EmailImage,
  type OrderEmail,
} from './order-email';
export { EmailImage };

// A paid order from the public Tactile site. Shop staff (the realm's own
// writers) create it after Stripe says the checkout is paid, and move it
// along: paid → proof ready → approved → printing → shipped. The buyer holds
// the order key, and with it may give a verdict on each sign's proof and
// approve the order, only while the proof is ready. Nobody else reads it.

// One sign as it was paid for: a copy, so a later edit to the design never
// changes the order.
export class OrderLine extends FieldDef {
  static displayName = 'Order Line';

  @field lineId = contains(StringField);
  @field sign = contains(StringField);
  @field sku = contains(StringField);
  @field designUrl = contains(StringField);
  @field designRevision = contains(NumberField);
  @field qty = contains(NumberField);
  // the add-ons as the cart line had them (mounting, location, logo…), as JSON
  @field addOns = contains(TextAreaField);
  @field stripePriceId = contains(StringField);
  // the buyer's answer on the proof: '' (not given), "looks right" or "change"
  @field verdict = contains(StringField);
  @field comment = contains(TextAreaField);
  // staff's note to the customer about this sign, with who wrote it and when (setStaffNote)
  @field staffNote = contains(TextAreaField);
  @field staffNoteBy = contains(StringField);
  @field staffNoteAt = contains(StringField);
  // the email the approver entered, and when they gave the verdict
  @field approvedBy = contains(StringField);
  @field approvedAt = contains(StringField);
  // the sign as it was paid for, so the order still shows it if the design is removed
  @field unitCents = contains(NumberField);
  @field sizeLabel = contains(StringField);
  @field widthIn = contains(NumberField);
  @field heightIn = contains(NumberField);
  @field backingColor = contains(StringField);
  @field raisedColor = contains(StringField);
  @field inlayColor = contains(StringField);
  @field pictogram = contains(StringField);
  @field mounting = contains(StringField);
  @field location = contains(StringField);
  @field tactileText = contains(TextAreaField);
  @field visualText = contains(TextAreaField);
  @field braille = contains(StringField);
  @field paramValues = contains(TextAreaField);
  @field logoSvg = contains(TextAreaField);
  // an SVG data URI of the sign
  @field picture = contains(TextAreaField);
  // the same picture as a base64 PNG, for the order emails (see pngOf)
  @field picturePng = contains(TextAreaField);
}

const money = (
  cents: number | null | undefined,
  currency: string | null | undefined,
) =>
  cents == null
    ? '—'
    : (cents / 100).toLocaleString('en-US', {
        style: 'currency',
        currency: (currency || 'usd').toUpperCase(),
      });
const day = (iso: string | null | undefined) => {
  let d = new Date(iso ?? '');
  return Number.isNaN(d.getTime())
    ? '—'
    : d.toLocaleDateString('en-US', {
        month: 'short',
        day: 'numeric',
        year: 'numeric',
      });
};

// What every format of an order reads, worked out once.
class OrderBase extends Component<typeof Order> {
  get o() {
    return this.args.model;
  }
  get number() {
    return this.o.orderNumber || '—';
  }
  get status() {
    return this.o.status || 'paid';
  }
  get customer() {
    return this.o.company || 'Guest';
  }
  get lines() {
    return (this.o.lines ?? []) as OrderLine[];
  }
  get signs() {
    return this.lines.reduce((n, l) => n + (Number(l.qty) || 1), 0);
  }
  get total() {
    return money(this.o.amountPaidCents, this.o.currency);
  }
  get breakdown() {
    return savedBreakdown(this.o.checkoutJson);
  }
  get rush() {
    return Boolean(this.breakdown?.rush);
  }
  get created() {
    return day(this.o.createdAt);
  }
  get pictures() {
    return this.lines.filter((l) => l.picture).slice(0, 4);
  }
}

// a calendar day kept as yyyy-mm-dd, shown like day(); noon keeps it on that day in every time zone
const onDay = (ymd: string) => day(`${ymd}T12:00:00`);

// how long ago, short: "20 m", "3 h", "2 d"
const ago = (iso: string | null | undefined) => {
  let m = (Date.now() - new Date(iso ?? '').getTime()) / 60_000;
  if (!(m >= 0)) return '—';
  if (m < 60) return `${Math.max(1, Math.round(m))} m`;
  return m < 60 * 24
    ? `${Math.round(m / 60)} h`
    : `${Math.round(m / 60 / 24)} d`;
};
const stamp = (iso: string | null | undefined) => {
  let d = new Date(iso ?? '');
  return Number.isNaN(d.getTime())
    ? ''
    : d.toLocaleString('en-US', {
        month: 'short',
        day: 'numeric',
        hour: 'numeric',
        minute: '2-digit',
      });
};

// One order on one sheet: who and what, four key numbers, the proof desk
// (steps, the next action, the signs) with what happened so far, and the
// customer, checkout and payment beside it. Flat inside, one hairline
// between sections.
class OrderIsolated extends OrderBase {
  get breakdownItems() {
    return this.breakdown ? breakdownFacts(this.breakdown, true) : [];
  }
  get customerItems() {
    let o = this.o;
    return [
      { key: 'Company', value: o.company || '—' },
      { key: 'Email', value: o.buyerEmail || '—' },
      { key: 'Ship to', value: o.address || '—' },
      { key: 'PO', value: o.poNumber || '—' },
      { key: 'Notes', value: o.notes || '—' },
    ];
  }
  get paymentItems() {
    let o = this.o;
    return [
      { key: 'Ordered', value: this.created },
      { key: 'Stripe', value: o.stripeSession || '—', mono: true },
    ];
  }
  get approved() {
    return this.lines.filter((l) => l.verdict === 'looks right').length;
  }
  // the time the order has waited at its step: since the answer that moved it there, else since it was paid
  get waitingSince() {
    let o = this.o;
    let answered = this.lines
      .map((l) => l.approvedAt || '')
      .sort()
      .pop();
    return (
      (this.status === 'approved' && o.approvedAt) ||
      (this.status === 'proof ready' && answered) ||
      o.createdAt ||
      ''
    );
  }
  get stats(): OfficeStat[] {
    let o = this.o;
    // a shipped order waits on nobody, so the tile says when it is due instead
    let step: OfficeStat =
      this.status === 'shipped'
        ? {
            label: 'Out for delivery',
            tone: 'success',
            value: o.deliveryBy ? onDay(o.deliveryBy) : 'Done',
            roll: false,
            hint: o.deliveryBy ? 'expected delivery' : 'left the shop',
          }
        : {
            label: 'Waiting',
            tone: 'warning',
            value: ago(this.waitingSince),
            roll: false,
            hint: 'at this step',
          };
    return [
      {
        label: 'Paid',
        tone: 'success',
        value: this.total,
        roll: false,
        hint: this.rush ? 'rush order' : 'on Stripe',
      },
      {
        label: 'Signs',
        tone: 'info',
        value: String(this.signs),
        roll: false,
        hint: `${this.approved} of ${this.lines.length} approved`,
      },
      step,
      {
        label: 'Needed by',
        tone: 'neutral',
        value: o.neededBy ? onDay(o.neededBy) : '—',
        roll: false,
        hint: o.neededBy ? 'on site' : 'standard delivery',
      },
    ];
  }
  get designCount() {
    return `${this.lines.length} ${this.lines.length === 1 ? 'design' : 'designs'}`;
  }
  get allApproved() {
    return this.lines.length > 0 && this.approved === this.lines.length;
  }
  // what happened, from the times the order keeps, newest first
  get activity() {
    let o = this.o;
    let events: { at: string; text: string; tone: string }[] = [];
    if (o.createdAt)
      events.push({
        at: o.createdAt,
        text: `Paid ${this.total} on Stripe`,
        tone: 'off',
      });
    for (let l of this.lines) {
      let name = l.sign || 'a sign';
      if (l.staffNoteAt)
        events.push({
          at: l.staffNoteAt,
          text: `Staff wrote to the customer about ${name}`,
          tone: 'off',
        });
      if (l.approvedAt && l.verdict === 'change')
        events.push({
          at: l.approvedAt,
          text: `Customer asked for a change on ${name}${l.comment ? `: “${l.comment}”` : ''}`,
          tone: 'warn',
        });
      if (l.approvedAt && l.verdict === 'looks right')
        events.push({
          at: l.approvedAt,
          text: `${name} looks right${String(l.approvedBy ?? '').startsWith('Tactile staff') ? ', recorded by staff' : ''}`,
          tone: 'ok',
        });
    }
    if (o.approvedAt)
      events.push({
        at: o.approvedAt,
        text: 'Order approved for print',
        tone: 'ok',
      });
    return events
      .sort((a, b) => b.at.localeCompare(a.at))
      .map((e) => ({ ...e, when: stamp(e.at) }));
  }
  <template>
    <OfficePage>
      <PageHead
        @eyebrow='Back office · Order'
        @title='{{this.number}} · {{this.customer}}'
      >
        Paid
        {{this.created}}
        ·
        {{this.designCount}}
      </PageHead>

      <StatusLine @label='Order status'>
        <Status @tone='ok'>Paid on Stripe</Status>
        <Status @tone={{if this.allApproved 'ok' 'warn'}}>{{this.approved}}
          of
          {{this.lines.length}}
          signs approved</Status>
        {{#if this.rush}}<Status @tone='warn'>Rush</Status>{{/if}}
        <Status @tone={{if @model.buyerEmail 'ok' 'off'}}>{{if
            @model.buyerEmail
            'Contact email given'
            'No contact email'
          }}</Status>
      </StatusLine>

      <StatGrid @stats={{this.stats}} />

      <Split>
        <div class='stack'>
          <Panel @title='Proof' @meta='steps, what to do now, the signs'>
            <ProofDesk @order={{@model}} @context={{@context}} />
          </Panel>
          <Panel @title='Activity' @meta='{{this.activity.length}} events'>
            <ol class='activity'>
              {{#each this.activity as |e|}}
                <li class='event'><span class='when'>{{e.when}}</span><Status
                    @tone={{e.tone}}
                  ><span class='event-text'>{{e.text}}</span></Status></li>
              {{else}}
                <li class='event muted'>Nothing recorded yet.</li>
              {{/each}}
            </ol>
          </Panel>
        </div>

        <div class='stack'>
          <Panel @title='Customer' @meta='guest checkout'>
            <Facts @items={{this.customerItems}} />
          </Panel>
          <Panel @title='Checkout' @meta='saved at checkout'>
            {{#if this.breakdownItems.length}}
              <Facts @items={{this.breakdownItems}} />
            {{else}}
              <p class='pad muted'>Checkout breakdown not recorded for this
                order.</p>
            {{/if}}
          </Panel>
          <Panel @title='Payment' @meta='Stripe, test mode'>
            <Facts @items={{this.paymentItems}} />
          </Panel>
        </div>
      </Split>
    </OfficePage>
    <style scoped>
      .stack {
        display: grid;
        gap: var(--boxel-sp-xs);
        min-width: 0;
      }
      .muted {
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-xs);
      }
      .activity {
        margin: 0;
        padding: var(--boxel-sp-4xs) 0;
        list-style: none;
      }
      .event {
        display: grid;
        grid-template-columns: 8rem minmax(0, 1fr);
        gap: var(--boxel-sp-xs);
        align-items: baseline;
        padding: var(--boxel-sp-4xs) var(--boxel-sp-sm);
        border-bottom: 1px solid var(--border);
      }
      .event:last-child {
        border-bottom: 0;
      }
      .when {
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-xs);
        font-variant-numeric: tabular-nums;
        color: var(--muted-foreground);
        white-space: nowrap;
      }
      .event-text {
        white-space: normal;
      }
      .pad {
        margin: 0;
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
      }
    </style>
  </template>
}

class OrderEmbedded extends OrderBase {
  <template>
    <article class='emb'>
      <header class='head'>
        <h3 class='num'>Order {{this.number}}</h3>
        <StepStatus @status={{this.status}} />
        {{#if this.rush}}<Status @tone='warn'>Rush</Status>{{/if}}
      </header>
      <p class='facts'><span class='ell'>{{this.customer}}</span><span
        >{{this.signs}} signs</span><span class='mono'>{{this.total}}</span></p>
    </article>
    <style scoped>
      .emb {
        display: grid;
        gap: var(--boxel-sp-4xs);
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
        font-size: var(--boxel-font-size-sm);
      }
      .head,
      .facts {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-4xs) var(--boxel-sp-xs);
        min-width: 0;
        margin: 0;
      }
      .num {
        margin: 0;
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-sm);
        font-weight: 700;
      }
      .facts {
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-xs);
      }
      .mono {
        margin-left: auto;
        font-family: var(--font-mono);
        font-weight: 700;
        font-variant-numeric: tabular-nums;
        color: var(--foreground);
      }
      .ell {
        min-width: 0;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
    </style>
  </template>
}

// Ranked: number → step → total, then customer and signs, Rush and date, then
// the sign pictures. Each step down in size drops the last whole row.
class OrderFitted extends OrderBase {
  <template>
    <article class='fit'>
      <Eyebrow class='kind'>Order · {{this.created}}</Eyebrow>
      <div class='top'><h3 class='num'>{{this.number}}</h3><span
          class='total'
        >{{this.total}}</span></div>
      <StepStatus class='step' @status={{this.status}} />
      <p class='who'><span class='ell'>{{this.customer}}</span><span
          class='signs'
        >{{this.signs}} signs</span></p>
      {{#if this.rush}}<span class='rush'><Status
            @tone='warn'
          >Rush</Status></span>{{/if}}
      {{#if this.pictures.length}}
        <ul class='pics'>
          {{#each this.pictures as |l|}}<li class='pic'><img
                src={{l.picture}}
                alt=''
              /></li>{{/each}}
        </ul>
      {{/if}}
    </article>
    <style scoped>
      .fit {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-4xs);
        height: 100%;
        box-sizing: border-box;
        overflow: hidden;
        padding: var(--boxel-sp-3xs) var(--boxel-sp-xs);
        font-size: var(--boxel-font-size-xs);
        line-height: 1.25;
      }
      .top,
      .who {
        display: flex;
        align-items: baseline;
        gap: var(--boxel-sp-2xs);
        min-width: 0;
        margin: 0;
      }
      .num {
        flex: 1 1 auto;
        min-width: 0;
        margin: 0;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-sm);
        font-weight: 700;
      }
      .total {
        flex: none;
        font-family: var(--font-mono);
        font-weight: 700;
        font-variant-numeric: tabular-nums;
      }
      .step {
        align-self: flex-start;
        max-width: 100%;
      }
      .who {
        color: var(--muted-foreground);
      }
      .ell {
        min-width: 0;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .signs {
        flex: none;
      }
      .pics {
        display: flex;
        gap: var(--boxel-sp-2xs);
        margin: auto 0 0;
        padding: 0;
        list-style: none;
      }
      .pic {
        display: grid;
        place-items: center;
        flex: 0 1 3.5rem;
        min-width: 0;
        aspect-ratio: 1;
        border-radius: var(--boxel-border-radius-sm);
        background-color: var(--muted);
      }
      .pic img {
        max-width: 80%;
        max-height: 80%;
      }
      /* smallest first: only what fits shows */
      .kind,
      .who,
      .rush,
      .pics {
        display: none;
      }
      @container fitted-card (height < 65px) {
        .fit {
          flex-direction: row;
          flex-wrap: wrap;
          align-content: center;
          align-items: center;
          column-gap: var(--boxel-sp-xs);
          padding-block: 0;
        }
        .top {
          flex: 1 1 100%;
        }
      }
      @container fitted-card (height >= 90px) {
        .who {
          display: flex;
        }
      }
      @container fitted-card (height >= 120px) {
        .kind {
          display: block;
          order: -1;
        }
        .fit {
          padding-block: var(--boxel-sp-xs);
          gap: var(--boxel-sp-3xs);
        }
      }
      @container fitted-card (height >= 150px) {
        .rush {
          display: block;
        }
      }
      @container fitted-card (height >= 220px) and (width >= 220px) {
        .pics {
          display: flex;
        }
        .num {
          font-size: var(--boxel-font-size-lg);
        }
      }
    </style>
  </template>
}

class OrderAtom extends OrderBase {
  <template>
    <span class='atom'><span class='num'>{{this.number}}</span><StepStatus
        @status={{this.status}}
      /></span>
    <style scoped>
      .atom {
        display: inline-flex;
        align-items: center;
        gap: var(--boxel-sp-4xs);
        max-width: 100%;
        min-width: 0;
      }
      .num {
        flex: 0 1 auto;
        min-width: 0;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
        font-family: var(--font-mono);
        font-weight: 600;
      }
    </style>
  </template>
}

// One sign the customer asked to change, as it stood when they asked: the
// shop notice reads these, so it still says what was asked after staff change the sign.
export class NoticeLine extends FieldDef {
  static displayName = 'Notice Line';
  @field sign = contains(StringField);
  @field comment = contains(TextAreaField);
}

export class Order extends CardDef {
  static displayName = 'Order';
  static prefersWideFormat = true;
  static icon = ReceiptIcon;

  @field orderNumber = contains(StringField);
  @field createdAt = contains(StringField);
  @field lines = containsMany(OrderLine);
  // as read from Stripe, never from the browser
  @field stripeSession = contains(StringField);
  @field amountPaidCents = contains(NumberField);
  // the cart's checkout breakdown (signs, mounting, rush, total due), copied from SignCart.checkoutJson
  @field checkoutJson = contains(TextAreaField);
  @field currency = contains(StringField);
  @field buyerEmail = contains(StringField);
  @field company = contains(StringField);
  @field address = contains(TextAreaField);
  @field poNumber = contains(StringField);
  @field neededBy = contains(StringField);
  @field notes = contains(TextAreaField);
  // the SignCart this order was made from; one cart makes at most one order
  @field cartId = contains(StringField);
  @field account = linksTo(() => ShopperAccount);
  // paid, proof ready, approved, printing or shipped
  @field status = contains(StringField);
  // the buyer's secret for this order; only a request carrying it may give a verdict
  @field orderKey = contains(StringField);
  // set only by the paid-carts automation: 'pending' when it makes the order, the send time once its next run emails the buyer
  @field receivedEmailAt = contains(StringField);
  @field approvedBy = contains(StringField);
  @field approvedAt = contains(StringField);
  // the day staff expect to deliver, given when they mark it shipped (optional)
  @field deliveryBy = contains(StringField);
  // staff's own choice about the proof: '' (the usual rule), 'ask' or 'skip', and why
  @field proofOverride = contains(StringField);
  @field proofReason = contains(StringField);
  // the public OrderStatus the shopper's links open; kept in step with this order
  @field orderStatus = linksTo(() => OrderStatus);
  // the signs with a change asked, as of the customer's latest verdict (setVerdict)
  @field noticeLines = containsMany(NoticeLine);

  // Staff only (no policy grant): link the OrderStatus made in the same batch.
  @operation static linkStatus = {
    base: 'transform',
    label: 'Link the public order status',
    params: { orderStatus: linkTo(() => OrderStatus) },
    set: { orderStatus: params('orderStatus') },
  } satisfies OperationDeclaration;

  // Shopper: a verdict on one sign, with the order key, while the proof is ready.
  @operation static setVerdict = {
    base: 'transform',
    label: 'Give a verdict on one sign of this proof',
    params: {
      orderKey: StringField,
      lineId: StringField,
      verdict: StringField,
      comment: StringField,
      approvedBy: StringField,
      approvedAt: StringField,
    },
    transformations: bxl`
      assert(AND(.orderKey != null; .orderKey != ""; .orderKey == params("orderKey")); "This is not your order");
      assert(.status == "proof ready"; "This order has no proof to review right now");
      assert(OR(params("verdict") == "looks right"; params("verdict") == "change"); "A verdict is looks right or change");
      assert([.lines[] | select(.lineId == params("lineId"))] | length > 0; "That sign is not on this order");
      (.lines[] | select(.lineId == params("lineId")) | .verdict) = params("verdict");
      (.lines[] | select(.lineId == params("lineId")) | .comment) = params("comment");
      (.lines[] | select(.lineId == params("lineId")) | .approvedBy) = params("approvedBy");
      (.lines[] | select(.lineId == params("lineId")) | .approvedAt) = params("approvedAt");
      .noticeLines = [.lines[] | select(.verdict == "change") | {sign: .sign, comment: .comment}];
    `,
  } satisfies OperationDeclaration;

  // Shopper: approve the order once every sign looks right.
  @operation static approve = {
    base: 'transform',
    label: 'Approve this proof',
    params: {
      orderKey: StringField,
      approvedBy: StringField,
      approvedAt: StringField,
    },
    transformations: bxl`
      assert(AND(.orderKey != null; .orderKey != ""; .orderKey == params("orderKey")); "This is not your order");
      assert(.status == "proof ready"; "This order has no proof to approve right now");
      assert(AND(.lines != null; .lines != []; [.lines[] | select(.verdict != "looks right")] == []); "Every sign has to look right first");
      .status = "approved";
      .approvedBy = params("approvedBy");
      .approvedAt = params("approvedAt");
    `,
  } satisfies OperationDeclaration;

  // Shopper: a confirmation email once the order is approved, sent on the
  // Resend key shared into this realm. A callApi can't check the order key,
  // so the policy grant allows it only on an approved order, and it only ever
  // writes to the order's own buyer; the key's anonymous cap bounds repeats.
  @operation static emailApproval = {
    base: 'callApi',
    label: 'Email the buyer that their order is approved',
    params: {},
    method: 'POST',
    url: 'https://api.resend.com/emails',
    headers: { authorization: 'Bearer {{apiKey}}' },
    json: {
      from: realmConfig('senderEmail'),
      to: instance('buyerEmail'),
      subject: instance('approvalEmailSubject'),
      text: instance('approvalEmailText'),
      html: instance('approvalEmailHtml'),
      attachments: instance('emailImages'),
    },
  } satisfies OperationDeclaration;

  // Shopper: tells the shop, at the realm's staffAlertEmail setting, that the
  // customer approved or asked for a change. The policy grant allows it only
  // on an order that is approved or has a change asked; it only ever writes to
  // the shop, and the key's anonymous cap bounds repeats.
  @operation static emailShop = {
    base: 'callApi',
    label: 'Email the shop that the customer answered the proof',
    params: {},
    method: 'POST',
    url: 'https://api.resend.com/emails',
    headers: { authorization: 'Bearer {{apiKey}}' },
    json: {
      from: realmConfig('senderEmail'),
      to: realmConfig('staffAlertEmail'),
      subject: instance('shopNoticeSubject'),
      text: instance('shopNoticeText'),
      html: instance('shopNoticeHtml'),
      attachments: instance('emailImages'),
    },
  } satisfies OperationDeclaration;

  // Staff only (no policy grant): emails the buyer that their final preview is
  // ready, with their own proof link (it carries the order key), on the
  // Resend key shared into this realm.
  @operation static emailProofReady = {
    base: 'callApi',
    label: 'Email the buyer that their final preview is ready',
    params: {},
    method: 'POST',
    url: 'https://api.resend.com/emails',
    headers: { authorization: 'Bearer {{apiKey}}' },
    json: {
      from: realmConfig('senderEmail'),
      to: instance('buyerEmail'),
      subject: instance('proofEmailSubject'),
      text: instance('proofEmailText'),
      html: instance('proofEmailHtml'),
    },
  } satisfies OperationDeclaration;

  // Staff only (no policy grant): tells the shop, at the realm's
  // staffAlertEmail setting, about a new order (from the paid-carts automation
  // or from staff creating it on the paid cart).
  @operation static emailShopNewOrder = {
    base: 'callApi',
    label: 'Email the shop that a new paid order came in',
    params: {},
    method: 'POST',
    url: 'https://api.resend.com/emails',
    headers: { authorization: 'Bearer {{apiKey}}' },
    json: {
      from: realmConfig('senderEmail'),
      to: realmConfig('staffAlertEmail'),
      subject: instance('newOrderNoticeSubject'),
      text: instance('newOrderNoticeText'),
      html: instance('newOrderNoticeHtml'),
      attachments: instance('emailImages'),
    },
  } satisfies OperationDeclaration;

  // Staff only (no policy grant): tells the buyer the shop has their order,
  // sent when staff create it from the paid cart.
  @operation static emailReceived = {
    base: 'callApi',
    label: 'Email the buyer that we received their order',
    params: {},
    method: 'POST',
    url: 'https://api.resend.com/emails',
    headers: { authorization: 'Bearer {{apiKey}}' },
    json: {
      from: realmConfig('senderEmail'),
      to: instance('buyerEmail'),
      subject: instance('receivedEmailSubject'),
      text: instance('receivedEmailText'),
      html: instance('receivedEmailHtml'),
      attachments: instance('emailImages'),
    },
  } satisfies OperationDeclaration;

  // Staff only (no policy grant): the shop's steps.
  @operation static markProofReady = {
    base: 'transform',
    label: 'Mark the proof ready',
    transformations: bxl`
      assert(.status == "paid" or .status == "proof ready"; "Only a paid order gets a proof");
      .status = "proof ready";
    `,
  } satisfies OperationDeclaration;

  @operation static releaseToPrint = {
    base: 'transform',
    label: 'Release this order to print',
    transformations: bxl`
      assert(.status == "approved"; "The buyer has not approved this order");
      assert(AND(.lines != null; .lines != []; [.lines[] | select(.verdict != "looks right")] == []); "Every sign has to be approved first");
      .status = "printing";
    `,
  } satisfies OperationDeclaration;

  // Staff only: a paid order that needs no proof goes straight to print here;
  // an order whose proof is out has to be approved first.
  @operation static markPrinting = {
    base: 'transform',
    label: 'Mark this order printing',
    transformations: bxl`
      assert(.status == "paid" or .status == "approved" or .status == "printing"; "An order with its proof out is printed only once the customer approves it");
      .status = "printing";
    `,
  } satisfies OperationDeclaration;

  @operation static markShipped = {
    base: 'transform',
    label: 'Mark this order out for delivery',
    params: { deliveryBy: StringField },
    transformations: bxl`
      assert(.status == "printing"; "Only a printing order ships");
      .status = "shipped";
      .deliveryBy = params("deliveryBy");
    `,
  } satisfies OperationDeclaration;

  // Staff only (no policy grant): tells the buyer their signs are on the way.
  // The shop delivers its own orders, so the order number is the reference.
  @operation static emailShipped = {
    base: 'callApi',
    label: 'Email the buyer that their order is out for delivery',
    params: {},
    method: 'POST',
    url: 'https://api.resend.com/emails',
    headers: { authorization: 'Bearer {{apiKey}}' },
    json: {
      from: realmConfig('senderEmail'),
      to: instance('buyerEmail'),
      subject: instance('shippedEmailSubject'),
      text: instance('shippedEmailText'),
      html: instance('shippedEmailHtml'),
      attachments: instance('emailImages'),
    },
  } satisfies OperationDeclaration;

  // Staff only (never grantable): a short note to the customer about one
  // sign, kept with who wrote it and when. An empty note removes it.
  @operation static setStaffNote = {
    base: 'transform',
    label: 'Write a note to the customer about one sign',
    nonGrantable: true,
    params: { lineId: StringField, note: StringField, noteAt: StringField },
    transformations: bxl`
      assert([.lines[] | select(.lineId == params("lineId"))] | length > 0; "That sign is not on this order");
      (.lines[] | select(.lineId == params("lineId")) | .staffNote) = params("note");
      (.lines[] | select(.lineId == params("lineId")) | .staffNoteBy) = actor();
      (.lines[] | select(.lineId == params("lineId")) | .staffNoteAt) = params("noteAt");
    `,
  } satisfies OperationDeclaration;

  // Staff only (never grantable): after the customer asked for a change on a
  // sign, its words, Braille and colors, never what sets its price.
  // The customer's answer is cleared, so they check that sign again.
  @operation static reviseLine = {
    base: 'transform',
    label: 'Change the words or colors of one sign',
    nonGrantable: true,
    params: {
      lineId: StringField,
      sign: StringField,
      tactileText: StringField,
      visualText: StringField,
      braille: StringField,
      backingColor: StringField,
      raisedColor: StringField,
      inlayColor: StringField,
      picturePng: StringField,
    },
    transformations: bxl`
      assert(OR(.status == "paid"; .status == "proof ready"); "This order is past its proof, so its signs stay as they are");
      assert([.lines[] | select(.lineId == params("lineId"))] | length > 0; "That sign is not on this order");
      (.lines[] | select(.lineId == params("lineId")) | .sign) = params("sign");
      (.lines[] | select(.lineId == params("lineId")) | .tactileText) = params("tactileText");
      (.lines[] | select(.lineId == params("lineId")) | .visualText) = params("visualText");
      (.lines[] | select(.lineId == params("lineId")) | .braille) = params("braille");
      (.lines[] | select(.lineId == params("lineId")) | .backingColor) = params("backingColor");
      (.lines[] | select(.lineId == params("lineId")) | .raisedColor) = params("raisedColor");
      (.lines[] | select(.lineId == params("lineId")) | .inlayColor) = params("inlayColor");
      (.lines[] | select(.lineId == params("lineId")) | .picturePng) = params("picturePng");
      (.lines[] | select(.lineId == params("lineId")) | .verdict) = "";
      (.lines[] | select(.lineId == params("lineId")) | .comment) = "";
      (.lines[] | select(.lineId == params("lineId")) | .approvedBy) = "";
      (.lines[] | select(.lineId == params("lineId")) | .approvedAt) = "";
    `,
  } satisfies OperationDeclaration;

  @field approvalEmailSubject = contains(StringField, {
    computeVia: function (this: Order) {
      return `Order ${this.orderNumber ?? ''} approved: your signs go to print`;
    },
  });
  @field approvalEmailText = contains(TextAreaField, {
    computeVia: function (this: Order) {
      return emailText(approvalEmail(this));
    },
  });
  @field approvalEmailHtml = contains(TextAreaField, {
    computeVia: function (this: Order) {
      return emailHtml(approvalEmail(this));
    },
  });

  @field shopNoticeSubject = contains(StringField, {
    computeVia: function (this: Order) {
      let changes = noticeChanges(this).length;
      if (noticeApproved(this))
        return `Order ${this.orderNumber ?? ''} approved: ready to print`;
      return `Order ${this.orderNumber ?? ''}: the customer asked for changes on ${changes} ${changes === 1 ? 'sign' : 'signs'}`;
    },
  });
  @field shopNoticeText = contains(TextAreaField, {
    computeVia: function (this: Order) {
      return emailText(shopNotice(this));
    },
  });
  @field shopNoticeHtml = contains(TextAreaField, {
    computeVia: function (this: Order) {
      return emailHtml(shopNotice(this));
    },
  });
  @field newOrderNoticeSubject = contains(StringField, {
    computeVia: function (this: Order) {
      return `New order ${this.orderNumber ?? ''} from ${this.company || this.buyerEmail || 'a customer'}`;
    },
  });
  @field newOrderNoticeText = contains(TextAreaField, {
    computeVia: function (this: Order) {
      return emailText(newOrderNotice(this));
    },
  });
  @field newOrderNoticeHtml = contains(TextAreaField, {
    computeVia: function (this: Order) {
      return emailHtml(newOrderNotice(this));
    },
  });
  @field receivedEmailSubject = contains(StringField, {
    computeVia: function (this: Order) {
      return `We received order ${this.orderNumber ?? ''}`;
    },
  });
  @field receivedEmailText = contains(TextAreaField, {
    computeVia: function (this: Order) {
      return emailText(receivedEmail(this));
    },
  });
  @field receivedEmailHtml = contains(TextAreaField, {
    computeVia: function (this: Order) {
      return emailHtml(receivedEmail(this));
    },
  });
  @field shippedEmailSubject = contains(StringField, {
    computeVia: function (this: Order) {
      return `Order ${this.orderNumber ?? ''} is out for delivery`;
    },
  });
  @field shippedEmailText = contains(TextAreaField, {
    computeVia: function (this: Order) {
      return emailText(shippedEmail(this));
    },
  });
  @field shippedEmailHtml = contains(TextAreaField, {
    computeVia: function (this: Order) {
      return emailHtml(shippedEmail(this));
    },
  });
  // every sign's picture, for the emails that show the signs (all but the proof email, which links to them)
  @field emailImages = containsMany(EmailImage, {
    computeVia: function (this: Order) {
      return (this.lines ?? [])
        .filter((l) => l.picturePng)
        .map(
          (l) =>
            new EmailImage({
              content: l.picturePng,
              filename: `${imageId(l)}.png`,
              content_id: imageId(l),
            }),
        );
    },
  });
  @field proofEmailSubject = contains(StringField, {
    computeVia: function (this: Order) {
      return `Order ${this.orderNumber ?? ''}: your final preview is ready to check`;
    },
  });
  @field proofEmailText = contains(TextAreaField, {
    computeVia: function (this: Order) {
      return emailText(proofEmail(this));
    },
  });
  @field proofEmailHtml = contains(TextAreaField, {
    computeVia: function (this: Order) {
      return emailHtml(proofEmail(this));
    },
  });

  @field cardTitle = contains(StringField, {
    computeVia: function (this: Order) {
      return `Order ${this.orderNumber ?? ''} · ${this.status ?? 'paid'}`;
    },
  });

  static isolated = OrderIsolated;
  static embedded = OrderEmbedded;
  static fitted = OrderFitted;
  static atom = OrderAtom;
}

// The content of each order email; Order's …EmailText and …EmailHtml fields render it.
const emailItems = (o: Order) =>
  (o.lines ?? []).map((l) => ({
    text: `${l.qty ?? 1} × ${l.sign || 'Sign'}${l.sizeLabel ? ` (${l.sizeLabel})` : ''}`,
    image: l.picturePng ? imageId(l) : undefined,
  }));
const imageId = (l: OrderLine) => `sign-${l.lineId ?? ''}`;
// the receipt: each sign with its price, then what the checkout added, ending in what Stripe charged
const receiptItems = (o: Order) =>
  emailItems(o).map((item, i) => {
    let l = (o.lines ?? [])[i];
    let qty = Number(l?.qty) || 1;
    let unit = Number(l?.unitCents);
    return unit
      ? {
          ...item,
          price: money(unit * qty, o.currency),
          each: qty > 1 ? `${money(unit, o.currency)} each` : undefined,
        }
      : item;
  });
function receiptTotals(o: Order): [string, string][] {
  let b = savedBreakdown(o.checkoutJson);
  let total: [string, string] = [
    'Total paid',
    money(o.amountPaidCents, o.currency),
  ];
  if (!b) return [total];
  let rows: [string, string][] = [['Signs', money(b.signsCents, o.currency)]];
  for (let m of b.mounting ?? [])
    rows.push([`Mounting: ${m.type} × ${m.qty}`, money(m.cents, o.currency)]);
  if (b.rush) rows.push(['Rush', money(b.rushCents, o.currency)]);
  let discount = Number((b as { discountCents?: number }).discountCents) || 0;
  if (discount) rows.push(['Discount', `−${money(discount, o.currency)}`]);
  return [...rows, total];
}
const longDay = (ymd: string | null | undefined) => {
  let d = ymd ? new Date(`${ymd}T12:00:00`) : null;
  return d && !Number.isNaN(d.getTime())
    ? d.toLocaleDateString('en-US', {
        weekday: 'long',
        month: 'long',
        day: 'numeric',
      })
    : '';
};
const statusIdOf = (o: Order) =>
  (o.orderStatus as { id?: string } | undefined)?.id?.split('/').pop();
const reachUs = (o: Order) =>
  `Quote your order number ${o.orderNumber ?? ''} if you need to reach us.`;
const deliveringTo = (o: Order): [string, string] => [
  'Delivering to',
  o.address || 'the address on your order',
];

function newOrderNotice(o: Order): OrderEmail {
  let who = o.company || o.buyerEmail || 'A customer';
  let needed = longDay(o.neededBy);
  let rows: [string, string][] = [deliveringTo(o)];
  if (needed) rows.push(['Needed by', needed]);
  return {
    preview: `${who} paid for order ${o.orderNumber ?? ''}.`,
    headline: `New order ${o.orderNumber ?? ''}`,
    paras: [
      `${who} paid for order ${o.orderNumber ?? ''} and Stripe confirmed the payment. Open it in the back office to start the proof.`,
    ],
    summary: {
      order: o.orderNumber ?? '',
      items: receiptItems(o),
      totals: receiptTotals(o),
      rows,
    },
    button: o.id ? { label: 'Open the order', href: o.id } : undefined,
    footer: 'Sent to the shop by the Tactile site.',
  };
}

function receivedEmail(o: Order): OrderEmail {
  let needed = longDay(o.neededBy);
  let next = proofRule(o.lines ?? [], o.proofOverride, o.proofReason).needed
    ? 'Next, we make a final preview of every sign and email you a link to check it. Nothing prints until you approve.'
    : 'Next, we print your signs as you designed them and email you when they go out for delivery.';
  let rows: [string, string][] = [deliveringTo(o)];
  if (needed) rows.push(['Needed by', needed]);
  let statusId = statusIdOf(o);
  return {
    preview: `Order ${o.orderNumber ?? ''}: thanks, we're on it.`,
    headline: 'We have your order',
    paras: ["Thanks for your order. We have it and we're on it.", next],
    summary: {
      order: o.orderNumber ?? '',
      items: receiptItems(o),
      totals: receiptTotals(o),
      rows,
    },
    button: statusId
      ? {
          label: 'Follow your order',
          href: orderHref(LIVE_REALM, 'order', statusId),
        }
      : undefined,
    footer: reachUs(o),
  };
}

function proofEmail(o: Order): OrderEmail {
  let statusId = statusIdOf(o);
  let href =
    statusId && o.orderKey
      ? orderHref(LIVE_REALM, 'proof', statusId, o.orderKey)
      : '';
  return {
    preview: 'Check each sign, then approve. Nothing prints until you do.',
    headline: 'Your final preview is ready',
    paras: [
      `The final preview for order ${o.orderNumber ?? ''} is ready. Look at each sign and tell us if it looks right. Nothing prints until every sign does and you approve.`,
    ],
    button: href ? { label: 'Check your signs', href } : undefined,
    note: href
      ? "This link is for you only, so please don't forward it."
      : undefined,
    footer: reachUs(o),
  };
}

function approvalEmail(o: Order): OrderEmail {
  let statusId = statusIdOf(o);
  return {
    preview: 'Your signs go to print next.',
    headline: 'Thanks for approving',
    paras: [
      `Thanks for approving order ${o.orderNumber ?? ''}. We print your signs next and email you when they go out for delivery. You don't need to do anything else.`,
    ],
    summary: { order: o.orderNumber ?? '', items: emailItems(o), rows: [] },
    button: statusId
      ? {
          label: 'Follow your order',
          href: `${liveHref('order')}?id=${statusId}`,
        }
      : undefined,
    footer: reachUs(o),
  };
}

function shippedEmail(o: Order): OrderEmail {
  let statusId = statusIdOf(o);
  let when = longDay(o.deliveryBy);
  let rows: [string, string][] = [deliveringTo(o)];
  if (when) rows.push(['Expected delivery', when]);
  return {
    preview: when ? `Expected ${when}.` : 'We deliver them ourselves.',
    headline: 'Your signs are out for delivery',
    paras: [
      `Your signs for order ${o.orderNumber ?? ''} are out for delivery. We deliver them ourselves.`,
    ],
    summary: { order: o.orderNumber ?? '', items: emailItems(o), rows },
    button: statusId
      ? {
          label: 'Follow your order',
          href: orderHref(LIVE_REALM, 'order', statusId),
        }
      : undefined,
    footer: reachUs(o),
  };
}

// to the shop: the customer approved, or asked for changes on some signs
// The shop notice describes the customer's last answer, not where the order is
// now: approval once they approved (the order may since be printing or out for
// delivery), else the changes they asked for, as saved with that verdict.
const noticeApproved = (o: Order) =>
  o.status === 'approved' || Boolean(o.approvedAt);
const noticeChanges = (
  o: Order,
): { sign?: string | null; comment?: string | null }[] =>
  o.noticeLines?.length
    ? o.noticeLines
    : (o.lines ?? []).filter((l) => l.verdict === 'change');

function shopNotice(o: Order): OrderEmail {
  let who = o.company || o.buyerEmail || 'The customer';
  let approved = noticeApproved(o);
  return {
    preview: approved
      ? 'Ready to release to print.'
      : 'The customer asked for changes.',
    headline: approved
      ? `Order ${o.orderNumber ?? ''} approved`
      : `Changes asked on order ${o.orderNumber ?? ''}`,
    paras: [
      approved
        ? `${who} approved the final preview of order ${o.orderNumber ?? ''}. Release it to print from the back office.`
        : `${who} asked for changes on order ${o.orderNumber ?? ''}. Update the signs and send the proof again.`,
    ],
    list: approved
      ? undefined
      : noticeChanges(o).map(
          (l) => `${l.sign ?? 'Sign'}: ${l.comment || 'no note'}`,
        ),
    summary: { order: o.orderNumber ?? '', items: emailItems(o), rows: [] },
    button: o.id ? { label: 'Open the order', href: o.id } : undefined,
    footer: 'Sent to the shop by the Tactile site.',
  };
}
