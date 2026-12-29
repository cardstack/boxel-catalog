import Component from '@glimmer/component';
import type { Format } from '@cardstack/base/card-api';
import { DrawerHead } from '../ada/drawer-head';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { array } from '@ember/helper';
import { eq } from '@cardstack/boxel-ui/helpers';
import { Alert } from '@cardstack/pretui/components/alert';
import { Button } from '@cardstack/pretui/components/button';
import {
  DataTable,
  type DataColumn,
} from '@cardstack/pretui/components/data-table';
import { Drawer } from '@cardstack/pretui/components/drawer';
import { dollars } from '../ada/pricing';
import { openCard } from './office-ui';
import { ProofDesk, timeOf } from './order-proof';
import { proofRule } from '../ada/order-status';
import { APP_ROOT } from '../ada/realm-root';

// The one list of orders: the Back office's Orders tab and the Orders page
// both show it. A row opens the order's step panel in a drawer, the same
// panel the order's own page shows.

const STEP_LABEL: Record<string, string> = {
  'proof ready': 'Waiting on the customer',
  approved: 'Release to print',
  printing: 'Mark out for delivery',
  shipped: 'Out for delivery',
};
export const asksChange = (o: any) =>
  ((o.lines ?? []) as any[]).some((l) => l.verdict === 'change');
// the one thing an order waits on, as the order's own page words it
export const needsProof = (o: any) =>
  proofRule((o.lines ?? []) as any[], o.proofOverride).needed;
export const stepOfOrder = (o: any) => {
  let status = o.status || 'paid';
  if (status === 'paid')
    return needsProof(o) ? 'Send the proof' : 'Release to print';
  return status === 'proof ready' && asksChange(o)
    ? 'Change asked: open the sign'
    : (STEP_LABEL[status] ?? status);
};

const COLUMNS: DataColumn<any>[] = [
  { key: 'number', label: 'Order', mono: true },
  { key: 'who', label: 'Customer' },
  { key: 'signs', label: 'Signs', align: 'end' },
  { key: 'paidCents', label: 'Paid', align: 'end' },
  { key: 'step', label: 'Next step' },
  { key: 'sort', label: 'Placed' },
];
const PAGE_ROWS = 25;
const rowKey = (row: any) => String(row.card?.id ?? '');

export class OrdersList extends Component<{
  Args: {
    realm: string;
    context?: any;
    viewCard?: (card: URL, format: Format) => void;
  };
}> {
  columns = COLUMNS;
  pageRows = PAGE_ROWS;
  rowKey = rowKey;
  @tracked openId = '';
  @tracked drawerOpen = false;

  // Order lives in its own module, so this live query stays light.
  search = this.args.context?.getCards?.(
    this,
    () => ({
      filter: { type: { module: `${APP_ROOT}office/order`, name: 'Order' } },
    }),
    () => [this.args.realm],
    { isLive: true },
  );
  get orders(): any[] {
    return (this.search?.instances ?? []) as any[];
  }
  get loading() {
    return !this.search || (this.search.isLoading && !this.orders.length);
  }
  get error() {
    let errors = this.search?.errors ?? [];
    return errors.length ? String(errors[0]?.message ?? errors[0]) : '';
  }
  // newest first
  get rows() {
    return this.orders
      .map((o) => ({
        card: o,
        number: o.orderNumber || 'Order',
        who: o.company || o.buyerEmail || 'Guest',
        signs: ((o.lines ?? []) as any[]).reduce(
          (n, l) => n + (Number(l.qty) || 0),
          0,
        ),
        paidCents: Number(o.amountPaidCents) || 0,
        paid: dollars(Number(o.amountPaidCents) || 0),
        step: stepOfOrder(o),
        placed: timeOf(o.createdAt),
        sort: String(o.createdAt ?? ''),
      }))
      .sort((a, b) => b.sort.localeCompare(a.sort));
  }
  // read from the live list, so the drawer follows the order as it changes
  get opened() {
    return this.orders.find((o) => o.id === this.openId);
  }
  get shown() {
    return this.drawerOpen && this.opened;
  }
  get openedTitle() {
    let o = this.opened;
    return o
      ? `Order ${o.orderNumber || ''} · ${o.company || o.buyerEmail || 'Guest'}`
      : 'Order';
  }

  openRow = (row: any) => {
    this.openId = row?.card?.id ?? '';
    this.drawerOpen = Boolean(this.openId);
  };
  close = () => {
    this.drawerOpen = false;
  };
  // the drawer closes first: a record opened behind an open drawer can't be used
  openRecord = (event: Event) => {
    openCard(this.args.viewCard, this.openId, event);
    if (event.defaultPrevented) this.close();
  };

  <template>
    {{#if this.error}}
      <Alert
        @tone='danger'
        @title='Orders could not be loaded'
      >{{this.error}}</Alert>
    {{else}}
      <DataTable
        @columns={{this.columns}}
        @rows={{this.rows}}
        @key={{this.rowKey}}
        @label='Orders'
        @sortable={{true}}
        @pageSize={{this.pageRows}}
        @itemNoun='order'
        @busy={{this.loading}}
        @emptyTitle='No orders yet'
        @emptyMessage='A paid cart becomes an order once it is checked against Stripe.'
        @onActivate={{this.openRow}}
      >
        <:cell as |text row col|>
          {{#if (eq col.key 'paidCents')}}{{row.paid}}{{else if
            (eq col.key 'sort')
          }}{{row.placed}}{{else}}{{text}}{{/if}}
        </:cell>
      </DataTable>
    {{/if}}

    <Drawer
      class='order-drawer'
      @open={{this.drawerOpen}}
      @onClose={{this.close}}
      @label={{this.openedTitle}}
      @placement='end'
    >
      <:title><DrawerHead
          @title={{this.openedTitle}}
          @onClose={{this.close}}
        /></:title>
      <:default>
        {{! keyed, so each order gets its own result line and open sign }}
        {{! only while open, so an order reopened later starts at its steps }}
        {{#if this.shown}}
          {{#each (array this.opened) key='id' as |order|}}
            <ProofDesk
              @order={{order}}
              @context={{@context}}
              @inDrawer={{true}}
            />
          {{/each}}
        {{/if}}
      </:default>
      <:footer>
        <div class='foot'>
          <Button
            @size='sm'
            @appearance='outlined'
            @href={{this.openId}}
            {{on 'click' this.openRecord}}
          >Open the full order</Button>
          <Button
            @size='sm'
            @appearance='outlined'
            {{on 'click' this.close}}
          >Close</Button>
        </div>
      </:footer>
    </Drawer>
    <style scoped>
      .order-drawer {
        --pretui-drawer-size: 44rem;
      }
      .foot {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-3xs);
      }
    </style>
  </template>
}
