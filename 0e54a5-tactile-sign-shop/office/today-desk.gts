import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import type { htmlSafe } from '@ember/template';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { Button } from '@cardstack/pretui/components/button';
import { LayoutControl } from '@cardstack/pretui/components/layout-control';
import { SegmentedControl } from '@cardstack/pretui/components/segmented-control';
import { Skeleton } from '@cardstack/pretui/components/skeleton';
import { Stat } from '@cardstack/pretui/components/stat';
import { Eyebrow, Status, type StatusTone } from './office-ui';

// The back office's first page, seller first: what waits on staff (orders,
// prices, setup) in the order to do it, the shop's orders by step, the
// orders waiting on their customers, the carts still open, the money and
// what was done today. Dense and flat: one hairline between rows, status as
// a dot and a word, mono for ids, counts and money.

export interface NextItem {
  key: string;
  // 'order' (an order or a paid cart to check), 'price' (a design asking for a price) or 'setup' (an approval)
  kind: 'order' | 'price' | 'setup';
  card: any;
  img: string;
  title: string;
  detail: string;
  state: string;
  tone: StatusTone;
  age: string;
  action: string;
}
export interface PipeStep {
  label: string;
  count: number;
  // a step that waits on staff and has any: tinted
  hot: boolean;
}
export interface MoneyTile {
  label: string;
  value: string;
  hint: string;
}
export interface CustomerWait {
  key: string;
  card: any;
  img: string;
  title: string;
  detail: string;
  age: string;
}
export interface OpenCart {
  key: string;
  card: any;
  who: string;
  signs: number;
  total: string;
  saved: string;
}
export interface DoneItem {
  key: string;
  label: string;
  age: string;
}

type Filter = 'all' | 'order' | 'price';
const FILTER_FORMS = [
  { name: 'text', minWidth: 15 },
  { name: 'menu', minWidth: 2 },
];
const plural = (n: number, word: string) => `${n} ${word}${n === 1 ? '' : 's'}`;
const eq1 = (n: number) => n === 1;

interface Signature {
  Args: {
    loading: boolean;
    items: NextItem[];
    pipeline: PipeStep[];
    money: MoneyTile[];
    // the last 7 days' takings, oldest first, each bar's height as a percentage
    days: {
      key: string;
      style: ReturnType<typeof htmlSafe>;
      today: boolean;
      label: string;
    }[];
    customers: CustomerWait[];
    carts: OpenCart[];
    cartsTotal: string;
    cartsCount: number;
    done: DoneItem[];
    approved: number;
    onOpen: (item: { card: any; kind?: string }) => void;
    onOrders: () => void;
    onCarts: () => void;
  };
}

export class TodayDesk extends Component<Signature> {
  @tracked filter: Filter = 'all';
  filterForms = FILTER_FORMS;
  skeletonRows = [1, 2, 3];

  get count() {
    return this.args.items.length;
  }
  // orders and prices: what the shop ships; setup items wait on the owner, not on a customer
  get workCount() {
    return this.args.items.filter((i) => i.kind !== 'setup').length;
  }
  get title() {
    if (this.args.loading) return 'Today';
    if (this.workCount)
      return `${this.workCount} ${this.workCount === 1 ? 'thing needs' : 'things need'} you`;
    return this.count ? 'Nothing to deliver' : 'All caught up';
  }
  get line() {
    if (this.args.loading) return 'Reading orders, carts and prices.';
    let parts = [
      this.workCount
        ? 'Oldest first. Each row opens where its next step is.'
        : 'No order waits on you.',
    ];
    let waiting = this.args.customers.length;
    if (waiting)
      parts.push(
        `${plural(waiting, 'order')} with ${waiting === 1 ? 'its customer' : 'their customers'}.`,
      );
    let setup = this.count - this.workCount;
    if (setup)
      parts.push(
        `${plural(setup, 'setup item')} ${setup === 1 ? 'needs' : 'need'} the owner.`,
      );
    return parts.join(' ');
  }
  get filters() {
    let n = (k: Filter) =>
      this.args.items.filter((i) => k === 'all' || i.kind === k).length;
    return [
      { value: 'all', label: `All ${n('all')}` },
      { value: 'order', label: `Orders ${n('order')}` },
      { value: 'price', label: `Prices ${n('price')}` },
    ];
  }
  get filterChoices() {
    return this.filters.map((f) => ({
      label: f.label,
      value: f.value,
      group: 'filter',
      checked: f.value === this.filter,
      onSelect: () => this.setFilter(f.value),
    }));
  }
  get shown() {
    return this.args.items.filter(
      (i) => this.filter === 'all' || i.kind === this.filter,
    );
  }
  setFilter = (value: string) => {
    this.filter = value as Filter;
  };

  <template>
    <section
      class='today'
      aria-labelledby='today-title'
      aria-busy={{if @loading 'true' 'false'}}
    >
      <header class='head'>
        <div class='head-text'>
          <Eyebrow>Tactile · Today</Eyebrow>
          <h1 id='today-title' class='title'>{{this.title}}</h1>
          <p class='line'>{{this.line}}</p>
        </div>
        <Button @size='sm' @appearance='outlined' {{on 'click' @onOrders}}>All
          orders</Button>
      </header>

      <ul class='strip' aria-label='Orders by step'>
        {{#each @pipeline as |s|}}
          <li class='tile' data-hot={{if s.hot 'true'}}>
            <Stat
              @label={{s.label}}
              @value={{s.count}}
              @tone={{if s.hot 'warning'}}
              @roll={{false}}
            />
          </li>
        {{/each}}
      </ul>

      <div class='cols'>
        <div class='main'>
          <section class='block' aria-labelledby='next-title'>
            <div class='block-head'>
              <h2 id='next-title' class='block-title'>Needs you</h2>
              <LayoutControl
                @label='Filter the list'
                @controlHeight='1.625rem'
                as |lc|
              >
                <lc.Slot
                  @id='filter'
                  @label='Show'
                  @forms={{this.filterForms}}
                  @menuItems={{this.filterChoices}}
                  @align='end'
                >
                  <SegmentedControl
                    @label='Show'
                    @options={{this.filters}}
                    @value={{this.filter}}
                    @onValueChange={{this.setFilter}}
                  />
                </lc.Slot>
              </LayoutControl>
            </div>
            {{#if @loading}}
              <ul class='rows' aria-hidden='true'>
                {{#each this.skeletonRows}}
                  <li class='row'>
                    <Skeleton @width='1.75rem' @height='1.75rem' />
                    <span class='what'><Skeleton
                        @width='45%'
                        @height='0.75rem'
                      /><Skeleton @width='65%' @height='0.625rem' /></span>
                    <span></span>
                    <Skeleton @width='6rem' @height='1.625rem' />
                  </li>
                {{/each}}
              </ul>
            {{else}}
              <ul class='rows'>
                {{#each this.shown key='key' as |i|}}
                  <li class='row'>
                    <span class='thumb'>{{#if i.img}}<img
                          src={{i.img}}
                          alt=''
                        />{{/if}}</span>
                    <span class='what'>
                      <span class='name'>{{i.title}}</span>
                      <span class='meta'><Status
                          class='state'
                          @tone={{i.tone}}
                        ><span class='ell'>{{i.state}}</span></Status><span
                          class='ell'
                        >{{i.detail}}</span></span>
                    </span>
                    <span class='age'>{{i.age}}</span>
                    <Button
                      @size='sm'
                      @appearance='accent'
                      aria-label='{{i.action}}: {{i.title}}'
                      {{on 'click' (fn @onOpen i)}}
                    >{{i.action}}</Button>
                  </li>
                {{else}}
                  <li class='empty'>{{if
                      this.count
                      'Nothing of this kind.'
                      'Nothing waits on you. New paid carts, orders and price requests show here, oldest first.'
                    }}</li>
                {{/each}}
              </ul>
            {{/if}}
          </section>

          {{#if @customers.length}}
            <section class='block' aria-labelledby='cust-title'>
              <div class='block-head'>
                <h2 id='cust-title' class='block-title'>Waiting on customers
                  <span class='count'>{{@customers.length}}</span></h2>
                <span class='block-meta'>a reminder after 2 days helps</span>
              </div>
              <ul class='rows'>
                {{#each @customers key='key' as |c|}}
                  <li class='row'>
                    <span class='thumb'>{{#if c.img}}<img
                          src={{c.img}}
                          alt=''
                        />{{/if}}</span>
                    <span class='what'>
                      <span class='name'>{{c.title}}</span>
                      <span class='meta'><Status class='state' @tone='off'><span
                            class='ell'
                          >Proof sent</span></Status><span
                          class='ell'
                        >{{c.detail}}</span></span>
                    </span>
                    <span class='age'>{{c.age}}</span>
                    <Button
                      @size='sm'
                      @appearance='outlined'
                      aria-label='Open {{c.title}}'
                      {{on 'click' (fn @onOpen c)}}
                    >Open</Button>
                  </li>
                {{/each}}
              </ul>
            </section>
          {{/if}}

          {{#if @carts.length}}
            <section class='block' aria-labelledby='carts-title'>
              <div class='block-head'>
                <h2 id='carts-title' class='block-title'>Open carts
                  <span class='count'>{{@cartsCount}}
                    ·
                    {{@cartsTotal}}</span></h2>
                <Button
                  @size='sm'
                  @appearance='outlined'
                  {{on 'click' @onCarts}}
                >All carts</Button>
              </div>
              <div class='table-box'>
                <table class='table'>
                  <thead>
                    <tr><th scope='col'>Customer</th><th
                        scope='col'
                        class='num'
                      >Signs</th><th scope='col' class='num'>Total</th><th
                        scope='col'
                      >Last change</th><th scope='col'><span
                          class='boxel-sr-only'
                        >Open</span></th></tr>
                  </thead>
                  <tbody>
                    {{#each @carts key='key' as |c|}}
                      <tr>
                        <td class='strong ell'>{{c.who}}</td>
                        <td class='num'>{{c.signs}}</td>
                        <td class='num'>{{c.total}}</td>
                        <td class='quiet'>{{c.saved}}</td>
                        <td class='end'><Button
                            @size='sm'
                            @appearance='outlined'
                            aria-label='Open the cart of {{c.who}}'
                            {{on 'click' (fn @onOpen c)}}
                          >Open</Button></td>
                      </tr>
                    {{/each}}
                  </tbody>
                </table>
              </div>
            </section>
          {{/if}}
        </div>

        <aside class='side'>
          <section class='block' aria-labelledby='money-title'>
            <div class='block-head'><h2
                id='money-title'
                class='block-title'
              >Money</h2><span class='block-meta'>paid on Stripe</span></div>
            <ul class='money'>
              {{#each @money as |m|}}
                <li class='money-tile'><Stat
                    @label={{m.label}}
                    @value={{m.value}}
                    @hint={{m.hint}}
                    @roll={{false}}
                  /></li>
              {{/each}}
            </ul>
            <ul class='bars' aria-label='Takings, last 7 days'>
              {{#each @days key='key' as |d|}}
                <li
                  class='bar'
                  data-today={{if d.today 'true'}}
                  style={{d.style}}
                  title={{d.label}}
                ><span class='boxel-sr-only'>{{d.label}}</span></li>
              {{/each}}
            </ul>
          </section>

          {{#if @done.length}}
            <section class='block' aria-labelledby='done-title'>
              <div class='block-head'><h2
                  id='done-title'
                  class='block-title'
                >Done today</h2><span
                  class='count'
                >{{@done.length}}</span></div>
              <ul class='rows'>
                {{#each @done key='key' as |d|}}
                  <li class='row done'><Status @tone='ok'><span
                        class='ell'
                      >{{d.label}}</span></Status><span
                      class='age'
                    >{{d.age}}</span></li>
                {{/each}}
              </ul>
            </section>
          {{/if}}

          {{#if @approved}}
            <p class='approved'><Status @tone='ok'>{{@approved}}
                setup
                {{if (eq1 @approved) 'item' 'items'}}
                approved</Status></p>
          {{/if}}
        </aside>
      </div>
    </section>
    <style scoped>
      .today {
        container-type: inline-size;
        display: grid;
        gap: var(--boxel-sp-sm);
        min-width: 0;
        font-size: var(--boxel-font-size-xs);
      }
      .head {
        display: flex;
        flex-wrap: wrap;
        align-items: flex-end;
        justify-content: space-between;
        gap: var(--boxel-sp-xs) var(--boxel-sp);
      }
      .head-text {
        display: grid;
        gap: var(--boxel-sp-5xs);
        min-width: 0;
      }
      .title {
        margin: 0;
        font-family: var(--boxel-heading-font-family);
        font-size: var(--boxel-font-size-xl);
        font-weight: 400;
        line-height: 1.05;
        text-transform: uppercase;
      }
      .line {
        margin: 0;
        color: var(--muted-foreground);
      }
      /* one joined strip: label left, count right, tiles share their borders */
      .strip {
        display: grid;
        grid-template-columns: repeat(5, minmax(0, 1fr));
        margin: 0;
        padding: 0;
        overflow: hidden;
        list-style: none;
        border: 1px solid var(--border);
        border-radius: var(--radius);
        background-color: var(--card);
        color: var(--card-foreground);
      }
      .tile {
        padding: var(--boxel-sp-2xs) var(--boxel-sp-xs);
        border-inline-end: 1px solid var(--border);
      }
      .tile:last-child {
        border-inline-end: 0;
      }
      .tile[data-hot='true'] {
        background-color: var(--accent);
        color: var(--accent-foreground);
      }

      .cols {
        display: grid;
        grid-template-columns: minmax(0, 1fr) minmax(0, 19rem);
        gap: var(--boxel-sp-sm);
        align-items: start;
      }
      .main,
      .side {
        display: grid;
        gap: var(--boxel-sp-sm);
        min-width: 0;
      }
      .block {
        min-width: 0;
        overflow: hidden;
        border: 1px solid var(--border);
        border-radius: var(--radius);
        background-color: var(--card);
        color: var(--card-foreground);
      }
      .block-head {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: var(--boxel-sp-xs);
        min-height: 2.25rem;
        padding: var(--boxel-sp-4xs) var(--boxel-sp-xs);
        border-bottom: 1px solid var(--border);
      }
      .block-title {
        margin: 0;
        font-size: var(--boxel-font-size-sm);
        font-weight: 700;
        white-space: nowrap;
      }
      /* the filter's toolbar takes the row's free space, so its end-aligned filter has room before folding */
      .block-head > .block-title + :not(span, button) {
        flex: 1;
        min-width: 0;
      }
      .count {
        font-family: var(--font-mono);
        font-weight: 500;
        color: var(--muted-foreground);
      }
      .block-meta {
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-2xs);
      }
      .rows {
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .row {
        display: grid;
        grid-template-columns: 1.75rem minmax(0, 1fr) auto auto;
        gap: var(--boxel-sp-xs);
        align-items: center;
        min-height: 2.5rem;
        padding: var(--boxel-sp-4xs) var(--boxel-sp-xs);
      }
      .row + .row {
        border-top: 1px solid var(--border);
      }
      .row.done {
        grid-template-columns: minmax(0, 1fr) auto;
        min-height: 2rem;
      }
      .thumb {
        display: grid;
        place-items: center;
        width: 1.75rem;
        height: 1.75rem;
        overflow: hidden;
        border-radius: var(--boxel-border-radius-xs);
        background-color: var(--muted);
      }
      .thumb img {
        max-width: 100%;
        max-height: 100%;
      }
      .what {
        display: grid;
        gap: var(--boxel-sp-5xs);
        min-width: 0;
      }
      .name {
        overflow: hidden;
        font-weight: 600;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      /* the status keeps its own width and the detail wraps under it when the row is short;
         a status longer than the row truncates, its full text still read out */
      .meta {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-5xs) var(--boxel-sp-xs);
        min-width: 0;
        color: var(--muted-foreground);
      }
      .state {
        flex-shrink: 0;
        max-width: 100%;
      }
      .ell {
        min-width: 0;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .age,
      .num {
        font-family: var(--font-mono);
        font-variant-numeric: tabular-nums;
        white-space: nowrap;
        color: var(--muted-foreground);
      }
      .empty {
        padding: var(--boxel-sp-sm) var(--boxel-sp-xs);
        color: var(--muted-foreground);
      }
      .table-box {
        overflow-x: auto;
      }
      .table {
        width: 100%;
        border-collapse: collapse;
      }
      .table th {
        padding: var(--boxel-sp-4xs) var(--boxel-sp-xs);
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-2xs);
        font-weight: 600;
        letter-spacing: 0.13em;
        text-align: start;
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      .table td {
        padding: var(--boxel-sp-5xs) var(--boxel-sp-xs);
        border-top: 1px solid var(--border);
      }
      .table .num {
        text-align: end;
        color: inherit;
      }
      .strong {
        max-width: 14rem;
        font-weight: 600;
      }
      .quiet {
        color: var(--muted-foreground);
      }
      .end {
        text-align: end;
      }
      .money {
        display: grid;
        grid-template-columns: 1fr 1fr;
        margin: 0 -1px 0 0;
        padding: 0;
        list-style: none;
      }
      .money-tile {
        padding: var(--boxel-sp-2xs) var(--boxel-sp-xs);
        border-inline-end: 1px solid var(--border);
        border-block-end: 1px solid var(--border);
      }
      .bars {
        display: flex;
        align-items: flex-end;
        gap: var(--boxel-sp-5xs);
        height: 2.25rem;
        margin: 0;
        padding: var(--boxel-sp-2xs) var(--boxel-sp-xs);
        list-style: none;
      }
      .bar {
        flex: 1;
        height: max(var(--bar-h), 0.25rem);
        border-radius: var(--boxel-border-radius-xs)
          var(--boxel-border-radius-xs) 0 0;
        background-color: var(--border);
      }
      .bar[data-today='true'] {
        background-color: var(--foreground);
      }
      .approved {
        margin: 0;
      }
      @container (width < 48rem) {
        .cols {
          grid-template-columns: minmax(0, 1fr);
        }
      }
      /* a phone: the five steps stay one row and scroll sideways; a row's action drops under it */
      @container (width < 40rem) {
        .strip {
          grid-template-columns: none;
          grid-auto-flow: column;
          grid-auto-columns: minmax(max-content, 1fr);
          overflow-x: auto;
          overscroll-behavior-x: contain;
        }
      }
      @container (width < 30rem) {
        .row:not(.done) {
          grid-template-columns: 1.75rem minmax(0, 1fr) auto;
        }
        .row:not(.done) > :last-child {
          grid-column: 2 / -1;
          justify-self: start;
        }
      }
    </style>
  </template>
}
