import {
  CardDef,
  Component,
  contains,
  containsMany,
  field,
  linksToMany,
} from '@cardstack/base/card-api';
import DateField from '@cardstack/base/date';
import NumberField from '@cardstack/base/number';
import StringField from '@cardstack/base/string';
import ReceiptIcon from '@cardstack/boxel-icons/receipt';
import UsersIcon from '@cardstack/boxel-icons/users';
import { FittedCard } from '@cardstack/boxel-ui/components';
import { gt, lt } from '@cardstack/boxel-ui/helpers';
import { Avatar } from '@cardstack/pretui/components/avatar';
import { EmptyState } from '@cardstack/pretui/components/empty-state';

import {
  computeBalances,
  digitsFor,
  formatCents,
  settleUp,
  toMinor,
} from './settle';

function plural(count: number, one: string, many: string): string {
  return `${count} ${count === 1 ? one : many}`;
}

function abs(n: number): number {
  return Math.abs(n);
}

function amountText(amount: number | null | undefined): string {
  return (Number(amount) || 0).toLocaleString(undefined, {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  });
}

export class Expense extends CardDef {
  static displayName = 'Expense';
  static icon = ReceiptIcon;

  @field description = contains(StringField);
  @field amount = contains(NumberField);
  @field paidBy = contains(StringField);
  // Leave empty to split between everyone in the group.
  @field splitAmong = containsMany(StringField);
  @field date = contains(DateField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: Expense) {
      return (
        this.cardInfo?.name ||
        this.description ||
        `Untitled ${this.constructor.displayName}`
      );
    },
  });

  static embedded = class Embedded extends Component<typeof Expense> {
    get splitLabel() {
      let names = (this.args.model?.splitAmong ?? []).filter(Boolean);
      return names.length
        ? `Split between ${names.join(', ')}`
        : 'Split between everyone';
    }
    <template>
      <div class='expense'>
        <div class='what'>
          <span class='desc'><@fields.cardTitle /></span>
          <span class='meta'>
            {{#if @model.paidBy}}Paid by {{@model.paidBy}} · {{/if}}
            {{this.splitLabel}}
          </span>
        </div>
        <span class='amount'>{{amountText @model.amount}}</span>
      </div>
      <style scoped>
        .expense {
          display: flex;
          align-items: center;
          gap: var(--boxel-sp-sm);
          padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
        }
        .what {
          display: flex;
          flex-direction: column;
          min-width: 0;
          flex: 1;
        }
        .desc {
          font-weight: 600;
          overflow-wrap: break-word;
        }
        .meta {
          font-size: var(--boxel-font-size-xs);
          color: var(--muted-foreground);
          overflow-wrap: break-word;
        }
        .amount {
          font-weight: 600;
          font-variant-numeric: tabular-nums;
          flex-shrink: 0;
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof Expense> {
    <template>
      <FittedCard>
        <:eyebrow>{{#if @model.paidBy}}Paid by
            {{@model.paidBy}}{{else}}Expense{{/if}}</:eyebrow>
        <:title><@fields.cardTitle /></:title>
        <:meta><span class='amount'>{{amountText @model.amount}}</span></:meta>
        <:footer><@fields.date /></:footer>
      </FittedCard>
      <style scoped>
        .amount {
          font-weight: 700;
          font-variant-numeric: tabular-nums;
        }
      </style>
    </template>
  };

  static isolated = class Isolated extends Component<typeof Expense> {
    get splitLabel() {
      let names = (this.args.model?.splitAmong ?? []).filter(Boolean);
      return names.length ? names.join(', ') : 'Everyone';
    }
    <template>
      <article class='page'>
        <header>
          <h1><@fields.cardTitle /></h1>
          <p class='amount'>{{amountText @model.amount}}</p>
        </header>
        <dl class='facts'>
          <dt>Paid by</dt>
          <dd>{{if @model.paidBy @model.paidBy '—'}}</dd>
          <dt>Split between</dt>
          <dd>{{this.splitLabel}}</dd>
          <dt>Date</dt>
          <dd>{{#if @model.date}}<@fields.date />{{else}}—{{/if}}</dd>
        </dl>
      </article>
      <style scoped>
        .page {
          height: 100%;
          overflow-y: auto;
          padding: var(--boxel-sp-xl);
          display: flex;
          flex-direction: column;
          gap: var(--boxel-sp-lg);
        }
        .amount {
          font-size: var(--boxel-font-size-xl);
          font-weight: 700;
          font-variant-numeric: tabular-nums;
        }
        .facts {
          display: grid;
          grid-template-columns: max-content minmax(0, 1fr);
          gap: var(--boxel-sp-xs) var(--boxel-sp-lg);
          margin: 0;
        }
        dt {
          color: var(--muted-foreground);
        }
        dd {
          margin: 0;
          overflow-wrap: break-word;
        }
      </style>
    </template>
  };
}

function summarize(model: Partial<BillSplitter> | undefined) {
  let digits = digitsFor(model?.currency);
  let expenses = (model?.expenses ?? []).filter(Boolean).map((e) => ({
    title: e.cardTitle,
    amount: e.amount ?? 0,
    paidBy: (e.paidBy ?? '').trim(),
    splitAmong: (e.splitAmong ?? []).filter(Boolean),
  }));
  let balances = computeBalances(model?.people ?? [], expenses, digits);
  let transfers = settleUp(balances);
  let total = formatCents(
    balances.reduce((sum, b) => sum + b.paid, 0),
    model?.currency,
  );
  // An expense with an amount but no payer cannot be split, so it is shown
  // and flagged instead of being dropped quietly.
  let leftOut = expenses.filter((e) => e.amount && !e.paidBy).length;
  let leftOutNote = leftOut
    ? `${plural(leftOut, 'expense has', 'expenses have')} no payer and ${
        leftOut === 1 ? 'is' : 'are'
      } left out`
    : '';
  return {
    balances,
    transfers,
    total,
    leftOutNote,
    counted: expenses.filter((e) => e.amount && e.paidBy).length,
    rows: expenses.map((e) => ({
      title: e.title,
      detail: `${e.paidBy ? `Paid by ${e.paidBy}` : 'No payer, left out'} · Split between ${
        e.splitAmong.length ? e.splitAmong.join(', ') : 'everyone'
      }`,
      amount: formatCents(toMinor(e.amount, digits), model?.currency),
    })),
    overview: `${plural(balances.length, 'person', 'people')} · ${plural(
      expenses.length,
      'expense',
      'expenses',
    )}`,
    toSettle: transfers.length
      ? `${plural(transfers.length, 'payment', 'payments')} to settle`
      : leftOutNote || 'All square',
  };
}

export class BillSplitter extends CardDef {
  static displayName = 'Bill Splitter';
  static icon = UsersIcon;

  @field name = contains(StringField);
  // A three-letter currency code such as USD, EUR or MYR.
  @field currency = contains(StringField);
  @field people = containsMany(StringField);
  @field expenses = linksToMany(Expense);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: BillSplitter) {
      return (
        this.cardInfo?.name ||
        this.name ||
        `Untitled ${this.constructor.displayName}`
      );
    },
  });

  static isolated = class Isolated extends Component<typeof BillSplitter> {
    get summary() {
      return summarize(this.args.model);
    }
    <template>
      <article class='page'>
        <header>
          <h1><@fields.cardTitle /></h1>
          <p class='overview' data-test-overview>{{this.summary.overview}}
            ·
            {{this.summary.total}}
            spent</p>
        </header>

        <section data-test-settle>
          <h2>Settle up</h2>
          {{#if this.summary.leftOutNote}}
            <p class='owes' data-test-left-out>{{this.summary.leftOutNote}}.</p>
          {{/if}}
          {{#if this.summary.transfers.length}}
            <ul class='rows'>
              {{#each this.summary.transfers as |t|}}
                <li class='row'>
                  <Avatar @name={{t.from}} aria-hidden='true' />
                  <span class='who'><strong>{{t.from}}</strong>
                    pays
                    <strong>{{t.to}}</strong></span>
                  <span class='money'>{{formatCents
                      t.amount
                      @model.currency
                    }}</span>
                </li>
              {{/each}}
            </ul>
          {{else if this.summary.counted}}
            <EmptyState
              @title='All square'
              @message='Nobody owes anybody anything.'
              @size='s'
            />
          {{else}}
            <EmptyState
              @title='Nothing to settle yet'
              @message='Switch to edit, list who is in, then add the first expense.'
              @size='s'
            />
          {{/if}}
        </section>

        {{#if this.summary.balances.length}}
          <section data-test-balances>
            <h2>Balances</h2>
            <ul class='rows'>
              {{#each this.summary.balances as |b|}}
                <li class='row'>
                  <Avatar @name={{b.name}} aria-hidden='true' />
                  <span class='who'>
                    <strong>{{b.name}}</strong>
                    <span class='detail'>Paid
                      {{formatCents b.paid @model.currency}}
                      · share
                      {{formatCents b.share @model.currency}}</span>
                  </span>
                  {{#if (gt b.net 0)}}
                    <span class='money owed'>gets back
                      {{formatCents b.net @model.currency}}</span>
                  {{else if (lt b.net 0)}}
                    <span class='money owes'>owes
                      {{formatCents (abs b.net) @model.currency}}</span>
                  {{else}}
                    <span class='money'>settled</span>
                  {{/if}}
                </li>
              {{/each}}
            </ul>
          </section>
        {{/if}}

        {{#if this.summary.rows.length}}
          <section data-test-expenses>
            <h2>Expenses</h2>
            <ul class='rows'>
              {{#each this.summary.rows as |r|}}
                <li class='row'>
                  <span class='who'>
                    <strong>{{r.title}}</strong>
                    <span class='detail'>{{r.detail}}</span>
                  </span>
                  <span class='money'>{{r.amount}}</span>
                </li>
              {{/each}}
            </ul>
          </section>
        {{/if}}
      </article>
      <style scoped>
        .page {
          --_split-measure: 44rem;
          height: 100%;
          overflow-y: auto;
          padding: var(--boxel-sp-xl);
          display: flex;
          flex-direction: column;
          gap: var(--boxel-sp-xl);
        }
        .page > * {
          width: 100%;
          max-width: var(--_split-measure);
          margin-inline: auto;
        }
        .overview {
          color: var(--muted-foreground);
        }
        section {
          display: flex;
          flex-direction: column;
          gap: var(--boxel-sp-sm);
        }
        .rows {
          list-style: none;
          margin: 0;
          padding: 0;
          display: flex;
          flex-direction: column;
        }
        .row {
          display: flex;
          align-items: center;
          gap: var(--boxel-sp-sm);
          padding: var(--boxel-sp-xs) 0;
          border-bottom: 1px solid var(--border);
        }
        .row:last-child {
          border-bottom: none;
        }
        .who {
          flex: 1;
          min-width: 0;
          overflow-wrap: break-word;
        }
        .detail {
          display: block;
          font-size: var(--boxel-font-size-xs);
          color: var(--muted-foreground);
        }
        .money {
          flex-shrink: 0;
          font-weight: 600;
          font-variant-numeric: tabular-nums;
        }
        .owed {
          color: var(--success-ink);
        }
        .owes {
          color: var(--destructive-ink);
        }
      </style>
    </template>
  };

  static embedded = class Embedded extends Component<typeof BillSplitter> {
    get summary() {
      return summarize(this.args.model);
    }
    <template>
      <div class='split'>
        <div class='what'>
          <span class='title'><@fields.cardTitle /></span>
          <span class='meta'>{{this.summary.overview}}
            ·
            {{this.summary.toSettle}}</span>
        </div>
        <span class='total'>{{this.summary.total}}</span>
      </div>
      <style scoped>
        .split {
          display: flex;
          align-items: center;
          gap: var(--boxel-sp-sm);
          padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
        }
        .what {
          display: flex;
          flex-direction: column;
          min-width: 0;
          flex: 1;
        }
        .title {
          font-weight: 600;
          overflow-wrap: break-word;
        }
        .meta {
          font-size: var(--boxel-font-size-xs);
          color: var(--muted-foreground);
        }
        .total {
          font-weight: 600;
          font-variant-numeric: tabular-nums;
          flex-shrink: 0;
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof BillSplitter> {
    get summary() {
      return summarize(this.args.model);
    }
    <template>
      <FittedCard>
        <:eyebrow>{{this.summary.overview}}</:eyebrow>
        <:title><@fields.cardTitle /></:title>
        <:meta><span class='total'>{{this.summary.total}}</span></:meta>
        <:footer>{{this.summary.toSettle}}</:footer>
      </FittedCard>
      <style scoped>
        .total {
          font-weight: 700;
          font-variant-numeric: tabular-nums;
        }
      </style>
    </template>
  };
}
