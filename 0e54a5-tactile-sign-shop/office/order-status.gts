import {
  CardDef,
  Component,
  FieldDef,
  contains,
  containsMany,
  field,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import TextAreaField from '@cardstack/base/text-area';
import {
  bxl,
  operation,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import TruckIcon from '@cardstack/boxel-icons/truck';
import { Button } from '@cardstack/pretui/components/button';
import { StepList } from '@cardstack/pretui/components/step-list';
import {
  OfficePage,
  PageHead,
  StatusLine,
  StepStatus,
  Panel,
  Eyebrow,
} from './office-ui';
import { ORDER_STEPS, ORDER_NEXT, stepOf } from '../ada/order-status';
import { LIVE_REALM, orderHref } from '../ada/routes';

// The public face of one Order: what the shopper's order and proof pages show.
// Anyone holding its address may read it (it has a long random id, never the
// order number); nobody may search for it. It holds no buyer name, email,
// address, amount, Stripe id or order key. Staff create it beside its Order
// and every step on the Order updates it in the same atomic batch.

// One sign: the saved-design values the shop's picture function draws from,
// and the shopper's answer on the proof.
export class OrderStatusLine extends FieldDef {
  static displayName = 'Order Status Line';

  @field lineId = contains(StringField);
  @field sign = contains(StringField);
  @field qty = contains(NumberField);
  @field sku = contains(StringField);
  @field paramValues = contains(TextAreaField);
  @field widthIn = contains(NumberField);
  @field heightIn = contains(NumberField);
  @field backingColor = contains(StringField);
  @field raisedColor = contains(StringField);
  @field inlayColor = contains(StringField);
  @field pictogram = contains(StringField);
  @field tactileText = contains(TextAreaField);
  @field visualText = contains(TextAreaField);
  @field braille = contains(StringField);
  @field logoSvg = contains(TextAreaField);
  // '' (not given), "looks right" or "change"
  @field verdict = contains(StringField);
  @field comment = contains(TextAreaField);
  // the shop's note about this sign, copied from the Order (mirrorNote)
  @field staffNote = contains(TextAreaField);
}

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

// Every format shows only what the record already makes public: the order
// number, its step, its date and the signs' names and answers.
class StatusBase extends Component<typeof OrderStatus> {
  get number() {
    return this.args.model.orderNumber || '—';
  }
  get status() {
    return this.args.model.status || 'paid';
  }
  get created() {
    return day(this.args.model.createdAt);
  }
  get lines() {
    return (this.args.model.lines ?? []) as OrderStatusLine[];
  }
  get signs() {
    return this.lines.reduce((n, l) => n + (Number(l.qty) || 1), 0);
  }
  // the largest tile has room for four names, so none is cut
  get firstNames() {
    return this.lines.slice(0, 4);
  }
}

class StatusIsolated extends StatusBase {
  get steps() {
    return ORDER_STEPS;
  }
  get current() {
    return stepOf(this.status);
  }
  get next() {
    return ORDER_NEXT[this.status] ?? ORDER_NEXT.paid;
  }
  // the shopper's own pages on the live shop; the proof page finds the order
  // key in the shopper's browser, so no key goes in these links
  get recordId() {
    return (this.args.model.id ?? '').split('/').pop() ?? '';
  }
  get orderPage() {
    return this.recordId
      ? `${orderHref(LIVE_REALM, 'order', this.recordId)}&preview=1`
      : '';
  }
  get proofPage() {
    return this.recordId && this.status === 'proof ready'
      ? `${orderHref(LIVE_REALM, 'proof', this.recordId)}&preview=1`
      : '';
  }
  verdictOf = (l: OrderStatusLine) =>
    l.verdict === 'looks right'
      ? 'Looks right'
      : l.verdict === 'change'
        ? 'Change asked'
        : 'Not reviewed yet';
  <template>
    <OfficePage>
      <PageHead
        @eyebrow='Order status · what the shopper sees'
        @title='Order {{this.number}}'
      >Ordered {{this.created}} · {{this.signs}} signs</PageHead>
      <StatusLine @label='Step'><StepStatus
          @status={{this.status}}
        /></StatusLine>
      <StepList
        @steps={{this.steps}}
        @current={{this.current}}
        @label='Order steps'
      />
      <Panel @title='What happens next'>
        <p class='pad'>{{this.next}}</p>
        {{#if this.orderPage}}
          <div class='pad acts'>
            {{#if this.proofPage}}<Button
                @appearance='accent'
                @size='sm'
                @href={{this.proofPage}}
              >Preview the customer’s final preview</Button>{{/if}}
            <Button
              @appearance='outlined'
              @size='sm'
              @href={{this.orderPage}}
            >Preview the customer’s order page</Button>
          </div>
        {{/if}}
      </Panel>
      <Panel @title='Signs' @meta='{{this.lines.length}}'>
        <ul class='lines'>
          {{#each this.lines as |l|}}
            <li class='line'><strong class='ell'>{{if
                  l.sign
                  l.sign
                  'Sign'
                }}</strong><span class='muted'>qty {{l.qty}}</span><span
                class='muted'
              >{{this.verdictOf l}}</span></li>
          {{else}}
            <li class='line muted'>No signs on this order.</li>
          {{/each}}
        </ul>
      </Panel>
    </OfficePage>
    <style scoped>
      .pad {
        margin: 0;
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
      }
      .acts {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xs);
      }
      .lines {
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .line {
        display: grid;
        grid-template-columns: minmax(0, 1fr) auto auto;
        align-items: center;
        gap: var(--boxel-sp-sm);
        min-height: 1.875rem;
        padding: var(--boxel-sp-4xs) var(--boxel-sp-sm);
        border-top: 1px solid var(--border);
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
    </style>
  </template>
}

class StatusEmbedded extends StatusBase {
  <template>
    <article class='emb'>
      <header class='head'><h3 class='num'>Order {{this.number}}</h3><StepStatus
          @status={{this.status}}
        /></header>
      <p class='facts'>Ordered {{this.created}} · {{this.signs}} signs</p>
    </article>
    <style scoped>
      .emb {
        display: grid;
        gap: var(--boxel-sp-4xs);
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
      }
      .head {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-4xs) var(--boxel-sp-xs);
      }
      .num {
        margin: 0;
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-sm);
        font-weight: 700;
      }
      .facts {
        margin: 0;
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-xs);
      }
    </style>
  </template>
}

class StatusFitted extends StatusBase {
  <template>
    <article class='fit'>
      <Eyebrow class='kind'>Order status</Eyebrow>
      <h3 class='num'>{{this.number}}</h3>
      <StepStatus class='step' @status={{this.status}} />
      <p class='meta'>{{this.created}} · {{this.signs}} signs</p>
      <ul class='names'>
        {{#each this.firstNames as |l|}}<li class='name'>{{if
              l.sign
              l.sign
              'Sign'
            }}</li>{{/each}}
      </ul>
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
      .num,
      .meta,
      .name {
        min-width: 0;
        margin: 0;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .num {
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-sm);
        font-weight: 700;
      }
      .step {
        align-self: flex-start;
        max-width: 100%;
      }
      .meta,
      .names {
        color: var(--muted-foreground);
      }
      .names {
        margin: 0;
        padding: 0;
        list-style: none;
        overflow: hidden;
      }
      .kind,
      .meta,
      .names {
        display: none;
      }
      @container fitted-card (height < 65px) {
        .fit {
          justify-content: center;
          padding-block: 0;
        }
      }
      @container fitted-card (height >= 90px) {
        .meta {
          display: block;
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
      @container fitted-card (height >= 220px) and (width >= 220px) {
        .names {
          display: grid;
          gap: var(--boxel-sp-4xs);
          border-top: 1px solid var(--border);
          padding-top: var(--boxel-sp-3xs);
        }
        .num {
          font-size: var(--boxel-font-size-lg);
        }
      }
    </style>
  </template>
}

class StatusAtom extends StatusBase {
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

export class OrderStatus extends CardDef {
  static displayName = 'Order status (customer copy)';
  static prefersWideFormat = true;
  static icon = TruckIcon;

  @field orderNumber = contains(StringField);
  // paid, proof ready, approved, printing or shipped
  @field status = contains(StringField);
  @field createdAt = contains(StringField);
  // the Order's own address, so the proof page can send the key-checked
  // verdict to it; the Order itself stays staff only
  @field orderId = contains(StringField);
  // staff's choice about the proof, copied from the Order: '', 'ask' or 'skip'
  @field proofOverride = contains(StringField);
  // the day staff expect to deliver, copied from the Order with its status
  @field deliveryBy = contains(StringField);
  @field lines = containsMany(OrderStatusLine);

  // Staff only (never grantable), in the batch with Order.setVerdict when staff
  // record an answer for the customer. A shopper's own answers reach this
  // record when staff open the order (ProofDesk copies them from the Order).
  @operation static mirrorVerdict = {
    base: 'transform',
    label: 'Show a sign verdict on the order status',
    params: { lineId: StringField, verdict: StringField, comment: StringField },
    transformations: bxl`
      assert(.status == "proof ready"; "This order has no proof to review right now");
      assert(OR(params("verdict") == "looks right"; params("verdict") == "change"); "A verdict is looks right or change");
      assert([.lines[] | select(.lineId == params("lineId"))] | length > 0; "That sign is not on this order");
      (.lines[] | select(.lineId == params("lineId")) | .verdict) = params("verdict");
      (.lines[] | select(.lineId == params("lineId")) | .comment) = params("comment");
    `,
    nonGrantable: true,
  } satisfies OperationDeclaration;

  // Staff only (never grantable). A shopper's approval reaches this record
  // when staff open the order (ProofDesk copies the step from the Order).
  @operation static mirrorApprove = {
    base: 'transform',
    label: 'Show the order as approved',
    transformations: bxl`
      assert(.status == "proof ready"; "This order has no proof to approve right now");
      assert(AND(.lines != null; .lines != []; [.lines[] | select(.verdict != "looks right")] == []); "Every sign has to look right first");
      .status = "approved";
    `,
    nonGrantable: true,
  } satisfies OperationDeclaration;

  // Staff only: the Order's new status, in the batch that moved the Order.
  @operation static mirrorStatus = {
    base: 'transform',
    label: 'Copy the order status',
    params: { status: StringField, deliveryBy: StringField },
    transformations: bxl`
      assert(OR(params("status") == "paid"; params("status") == "proof ready"; params("status") == "approved"; params("status") == "printing"; params("status") == "shipped"); "Unknown status");
      .status = params("status");
      .deliveryBy = params("deliveryBy");
    `,
    nonGrantable: true,
  } satisfies OperationDeclaration;

  // Staff only (never grantable), in the batch with Order.setStaffNote: that
  // sign's note and no other field, so the customer sees it.
  @operation static mirrorNote = {
    base: 'transform',
    label: 'Show the shop’s note on one sign',
    params: { lineId: StringField, note: StringField },
    transformations: bxl`
      assert([.lines[] | select(.lineId == params("lineId"))] | length > 0; "That sign is not on this order");
      (.lines[] | select(.lineId == params("lineId")) | .staffNote) = params("note");
    `,
    nonGrantable: true,
  } satisfies OperationDeclaration;

  // Staff only (never grantable), in the batch with Order.reviseLine: the
  // changed sign as the customer sees it, waiting for their answer again.
  @operation static mirrorRevise = {
    base: 'transform',
    label: 'Show a changed sign on the order status',
    params: {
      lineId: StringField,
      sign: StringField,
      tactileText: StringField,
      visualText: StringField,
      braille: StringField,
      backingColor: StringField,
      raisedColor: StringField,
      inlayColor: StringField,
    },
    transformations: bxl`
      assert([.lines[] | select(.lineId == params("lineId"))] | length > 0; "That sign is not on this order");
      (.lines[] | select(.lineId == params("lineId")) | .sign) = params("sign");
      (.lines[] | select(.lineId == params("lineId")) | .tactileText) = params("tactileText");
      (.lines[] | select(.lineId == params("lineId")) | .visualText) = params("visualText");
      (.lines[] | select(.lineId == params("lineId")) | .braille) = params("braille");
      (.lines[] | select(.lineId == params("lineId")) | .backingColor) = params("backingColor");
      (.lines[] | select(.lineId == params("lineId")) | .raisedColor) = params("raisedColor");
      (.lines[] | select(.lineId == params("lineId")) | .inlayColor) = params("inlayColor");
      (.lines[] | select(.lineId == params("lineId")) | .verdict) = "";
      (.lines[] | select(.lineId == params("lineId")) | .comment) = "";
    `,
    nonGrantable: true,
  } satisfies OperationDeclaration;

  @field cardTitle = contains(StringField, {
    computeVia: function (this: OrderStatus) {
      return `Order ${this.orderNumber ?? ''} · ${this.status ?? 'paid'}`;
    },
  });

  static isolated = StatusIsolated;
  static embedded = StatusEmbedded;
  static fitted = StatusFitted;
  static atom = StatusAtom;
}
