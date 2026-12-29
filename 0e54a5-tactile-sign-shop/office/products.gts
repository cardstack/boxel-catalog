import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { getComponent } from '@cardstack/base/card-api';
import { List } from '@cardstack/pretui/components/list';
import { Item } from '@cardstack/pretui/components/item';
import { Chip } from '@cardstack/pretui/components/chip';
import { Alert } from '@cardstack/pretui/components/alert';
import { PageHead } from './office-ui';
import { APP_ROOT } from '../ada/realm-root';

// The shop's source workspace: staff edit a style there, and publishing copies it to the shop.
export const SHOP_SOURCE_REALM = APP_ROOT;

interface StyleRow {
  key: string;
  card: any;
  name: string;
  group: string;
  sizes: string;
  retired: boolean;
}

// The Products page: the shop's sign styles, and the picked style's own edit view.
export class ProductsDesk extends Component<{
  Args: { context: any; realm: string };
}> {
  styleSearch = this.args.context?.getCards?.(
    this,
    () => ({
      filter: {
        type: { module: `${SHOP_SOURCE_REALM}ada-sign`, name: 'AdaSign' },
      },
    }),
    // the workspace, not APP_ROOT: an installed copy sits in a folder of it
    () => [this.args.realm],
    { isLive: true },
  );

  @tracked picked: string | undefined;

  get rows(): StyleRow[] {
    return ((this.styleSearch?.instances ?? []) as any[])
      .filter((c) => c?.role === 'style')
      .sort(
        (a, b) =>
          String(a.productGroup ?? '').localeCompare(
            String(b.productGroup ?? ''),
          ) || (Number(a.listOrder) || 999) - (Number(b.listOrder) || 999),
      )
      .map((c) => {
        let sizes = ((c.sizes ?? []) as any[]).filter(
          (z) => z && !z.retired,
        ).length;
        return {
          key: String(c.id),
          card: c,
          name: c.productName || String(c.id).split('/').pop(),
          group: c.productGroup || 'Rooms',
          sizes: `${c.productGroup || 'Rooms'} · ${sizes} ${sizes === 1 ? 'size' : 'sizes'}`,
          retired: Boolean(c.retired),
        };
      });
  }

  get current(): StyleRow | undefined {
    return this.rows.find((r) => r.key === this.picked) ?? this.rows[0];
  }
  get selected() {
    return this.current ? [this.current.key] : [];
  }
  get editor() {
    return this.current ? getComponent(this.current.card) : undefined;
  }
  get loading() {
    return Boolean(this.styleSearch?.isLoading) && !this.rows.length;
  }
  get error() {
    let e = this.styleSearch?.errors?.[0];
    return e ? String(e.message ?? e) : '';
  }

  rowKey = (row: StyleRow) => row.key;
  rowLabel = (row: StyleRow) => row.name;
  pick = (row: StyleRow) => (this.picked = row.key);
  pickKeys = (keys: unknown[]) =>
    (this.picked = (keys[0] as string | undefined) ?? this.picked);

  <template>
    <PageHead @eyebrow='The shop' @title='Products'>
      The sign styles the shop sells. Pick one to change its name, sizes or
      listing. A size that already has a Stripe Price keeps its width and
      height; retire it instead.
    </PageHead>
    {{#if this.error}}
      <Alert
        @tone='danger'
        @title='Styles could not be loaded'
      >{{this.error}}</Alert>
    {{else}}
      <div class='products-wrap'><div class='products'>
          <List
            class='style-list'
            @items={{this.rows}}
            @key={{this.rowKey}}
            @rowLabel={{this.rowLabel}}
            @label='Sign styles'
            @selectionMode='single'
            @selected={{this.selected}}
            @onSelectionChange={{this.pickKeys}}
            @onActivate={{this.pick}}
            @busy={{this.loading}}
            @itemNoun='style'
            @emptyTitle='No styles yet'
            @size='s'
          >
            <:item as |row|>
              <Item @title={{row.name}} @description={{row.sizes}}>
                <:trailing>{{#if row.retired}}<Chip>Hidden from shop</Chip>{{/if}}</:trailing>
              </Item>
            </:item>
          </List>
          <section class='editor' aria-label='Style editor'>
            {{#if this.editor}}
              <this.editor @format='edit' />
            {{/if}}
          </section>
        </div></div>
    {{/if}}
    <style scoped>
      .products {
        display: grid;
        grid-template-columns: minmax(14rem, 18rem) minmax(0, 1fr);
        gap: var(--boxel-sp);
        align-items: start;
      }
      .products-wrap {
        container-type: inline-size;
      }
      .editor {
        min-width: 0;
      }
      @container (width < 48rem) {
        .products {
          grid-template-columns: minmax(0, 1fr);
        }
      }
    </style>
  </template>
}
