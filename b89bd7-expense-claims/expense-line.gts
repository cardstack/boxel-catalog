import {
  Component,
  FieldDef,
  contains,
  containsMany,
  field,
  linksTo,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import DateField from '@cardstack/base/date';
import type { TemplateOnlyComponent } from '@ember/component/template-only';
import WalletIcon from '@cardstack/boxel-icons/wallet';
import ImageSourceField from '@cardstack/catalog/fields/image-source/image-source';
import { toMinor } from '@cardstack/catalog/cards/accounting/ledger-bridge';
import { ExpenseCategory } from './expense-category';
import { aiStillFilled } from './scan-logic';

// Beside a field the receipt reader filled and nobody has changed since.
const AiMark: TemplateOnlyComponent = <template>
  <span
    class='ai-mark'
    title='Read from the receipt by AI. Check it; changing the value removes this mark.'
    data-test-ai-mark
  >AI<span class='sr'> filled, please check</span></span>
  <style scoped>
    .ai-mark {
      margin-left: var(--boxel-sp-5xs);
      padding: 0 var(--boxel-sp-5xs);
      border-radius: var(--boxel-border-radius-sm);
      background-color: var(--accent);
      color: var(--accent-foreground);
      font-size: var(--boxel-font-size-xs);
      font-weight: 600;
      letter-spacing: 0.02em;
    }
    .sr {
      position: absolute;
      width: 1px;
      height: 1px;
      overflow: hidden;
      clip: rect(0 0 0 0);
      white-space: nowrap;
    }
  </style>
</template>;

// One receipt on a claim. A field, not a card, on purpose: the claim is the document
// an approver signs, so a line can only change by changing the claim (a linked line
// card could be edited after approval without the claim noticing). Same shape as the
// books' BillLine, which is also a containsMany field on its Bill.
export class ExpenseLine extends FieldDef {
  static displayName = 'Expense Line';
  static icon = WalletIcon;

  @field date = contains(DateField);
  @field merchant = contains(StringField);
  @field category = linksTo(() => ExpenseCategory);
  /** As typed, in the books' currency (45.50). */
  @field amount = contains(NumberField);
  @field receipt = contains(ImageSourceField);
  @field note = contains(StringField);
  /**
   * What the receipt reader wrote, as `field=value` (merchant, date, amount, category).
   * A field counts as AI-filled only while it still holds that value, so a person's
   * correction clears its mark by itself (see aiChecked).
   */
  @field aiFilled = containsMany(StringField);

  /** Whole cents, converted with the books' own toMinor. */
  @field amountMinor = contains(NumberField, {
    computeVia: function (this: ExpenseLine) {
      return toMinor(this.amount);
    },
  });
  // Copied from the linked category so formats that do not load links can show them.
  @field categoryLabel = contains(StringField, {
    computeVia: function (this: ExpenseLine) {
      return this.category?.labelEn ?? '';
    },
  });
  @field account = contains(StringField, {
    computeVia: function (this: ExpenseLine) {
      return this.category?.account ?? '';
    },
  });
  @field hasReceipt = contains(BooleanField, {
    computeVia: function (this: ExpenseLine) {
      return Boolean(this.receipt?.resolvedUrl);
    },
  });
  /** The fields still holding what AI read from the receipt, e.g. "merchant, amount" ('' = none). */
  @field aiChecked = contains(StringField, {
    computeVia: function (this: ExpenseLine) {
      return aiStillFilled(this.aiFilled, {
        merchant: this.merchant,
        date: this.date,
        amount: this.amount,
        category: this.categoryLabel,
      }).join(', ');
    },
  });

  // Compact editor: the default one renders every field (and aiFilled) per line,
  // which made typing in a 3-line claim ~6× slower than in a small card (H2c).
  static edit = class Edit extends Component<typeof ExpenseLine> {
    get ai() {
      let still = (this.args.model.aiChecked ?? '').split(', ');
      return {
        merchant: still.includes('merchant'),
        date: still.includes('date'),
        amount: still.includes('amount'),
        category: still.includes('category'),
      };
    }
    <template>
      <div class='line-wrap'><div class='line-edit' data-test-line-edit>
          <label class='f f-date'><span class='l'>Date{{#if
                this.ai.date
              }}<AiMark />{{/if}}</span><@fields.date /></label>
          <label class='f f-merchant'><span class='l'>Merchant{{#if
                this.ai.merchant
              }}<AiMark />{{/if}}</span><@fields.merchant /></label>
          <label class='f f-amount'><span class='l'>Amount{{#if
                this.ai.amount
              }}<AiMark />{{/if}}</span><@fields.amount /></label>
          <div class='f f-category'><span class='l'>Category{{#if
                this.ai.category
              }}<AiMark />{{/if}}</span><@fields.category /></div>
          <div class='f f-receipt'><span
              class='l'
            >Receipt</span><@fields.receipt /></div>
          <label class='f f-note'><span class='l'>Note</span><@fields.note
            /></label>
        </div></div>
      <style scoped>
        .line-wrap {
          container-type: inline-size;
        }
        .line-edit {
          display: grid;
          grid-template-columns: minmax(0, 9rem) minmax(0, 1fr) minmax(0, 8rem);
          grid-template-areas:
            'date merchant amount'
            'category category receipt'
            'note note note';
          gap: var(--boxel-sp-xs) var(--boxel-sp-sm);
        }
        .f {
          display: grid;
          gap: var(--boxel-sp-4xs);
          min-width: 0;
        }
        .l {
          font-size: var(--boxel-font-size-xs);
          color: var(--muted-foreground);
        }
        .f-date {
          grid-area: date;
        }
        .f-merchant {
          grid-area: merchant;
        }
        .f-amount {
          grid-area: amount;
        }
        .f-category {
          grid-area: category;
        }
        .f-receipt {
          grid-area: receipt;
        }
        .f-note {
          grid-area: note;
        }
        @container (max-width: 30rem) {
          .line-edit {
            grid-template-columns: minmax(0, 1fr) minmax(0, 1fr);
            grid-template-areas:
              'merchant merchant'
              'date amount'
              'category category'
              'receipt receipt'
              'note note';
          }
        }
      </style>
    </template>
  };

  static embedded = class Embedded extends Component<typeof ExpenseLine> {
    <template>
      <div class='line' data-test-expense-line>
        <span class='date'><@fields.date /></span>
        <span class='merchant' data-test-merchant>{{if
            @model.merchant
            @model.merchant
            'Merchant'
          }}</span>
        <span class='category'>{{@model.categoryLabel}}</span>
        {{#if @model.aiChecked}}
          <span class='ai' data-test-ai-checked>AI: {{@model.aiChecked}}</span>
        {{/if}}
        <span class='amount' data-test-amount>{{@model.amount}}</span>
        {{#unless @model.hasReceipt}}
          <span class='no-receipt'>No receipt</span>
        {{/unless}}
      </div>
      <style scoped>
        .line {
          display: flex;
          flex-wrap: wrap;
          align-items: baseline;
          gap: var(--boxel-sp-xs);
          padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
        }
        .date,
        .category,
        .ai,
        .no-receipt {
          color: var(--muted-foreground);
        }
        .ai {
          font-size: var(--boxel-font-size-xs);
        }
        .merchant {
          font-weight: 600;
        }
        .amount {
          margin-left: auto;
          font-variant-numeric: tabular-nums;
        }
      </style>
    </template>
  };
}
