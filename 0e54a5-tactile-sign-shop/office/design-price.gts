import { CardDef, Component, contains, field } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import TagIcon from '@cardstack/boxel-icons/tag';

// The public copy of one custom design's price: the shop's checkout reads it
// to send the Stripe Price id. Staff write it at DesignPrice/<lookup key>
// when they price a design revision (price-queue.gts); the realm's policy
// lets anyone read it and nobody else write it. The back office never trusts
// it: its payment check reads the price saved on the SignDesign.
export class DesignPrice extends CardDef {
  static displayName = 'Design Price';
  static prefersWideFormat = true;
  static icon = TagIcon;

  @field lookupKey = contains(StringField);
  @field designId = contains(StringField);
  @field revision = contains(NumberField);
  @field priceId = contains(StringField);
  @field amountCents = contains(NumberField);
  @field reason = contains(StringField);
  @field pricedAt = contains(StringField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: DesignPrice) {
      return `${this.lookupKey ?? 'Design price'}`;
    },
  });

  static embedded = class Embedded extends Component<typeof DesignPrice> {
    get amount() {
      let c = Number(this.args.model.amountCents) || 0;
      return `$${(c / 100).toFixed(c % 100 ? 2 : 0)}`;
    }
    <template>
      <article class='price'>
        <strong>{{this.amount}}</strong>
        <span class='key'>{{@model.lookupKey}}</span>
      </article>
      <style scoped>
        .price {
          display: flex;
          gap: var(--boxel-sp-xs);
          align-items: baseline;
          padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
          color: var(--foreground);
        }
        .key {
          font-family: var(--font-mono);
          font-size: var(--boxel-font-size-xs);
          color: var(--muted-foreground);
        }
      </style>
    </template>
  };
}
