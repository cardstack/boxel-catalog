import { CardDef, Component, contains, field } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import { on } from '@ember/modifier';
import { realmURL } from '@cardstack/runtime-common';
import ClipboardListIcon from '@cardstack/boxel-icons/clipboard-list';
import { Button } from '@cardstack/pretui/components/button';
import { OfficePage, PageHead, openCard } from './office-ui';
import { OrdersList } from './orders-list';
import { APP_ROOT } from '../ada/realm-root';

// The orders list as a page of its own. It shows the same list component as
// the Back office's Orders tab, and each order is acted on in the same step
// panel as the order's own page, so nothing here can drift from them.
class OrdersView extends Component<typeof TactileOrders> {
  get realm(): string {
    return (this.args.model as any)[realmURL]?.href ?? APP_ROOT;
  }
  get officeHref() {
    return `${APP_ROOT}office/TactileOffice/main`;
  }
  openOffice = (event: MouseEvent) =>
    openCard((this.args as any).viewCard, this.officeHref, event);

  <template>
    <OfficePage>
      <PageHead @eyebrow='Tactile · Back office' @title='Orders'>
        Newest first. Press a column to sort by it. Open an order to see its
        step and do the next thing.
      </PageHead>
      <OrdersList
        @realm={{this.realm}}
        @context={{@context}}
        @viewCard={{@viewCard}}
      />
      <div><Button
          @appearance='outlined'
          @size='sm'
          @href={{this.officeHref}}
          {{on 'click' this.openOffice}}
        >Back office</Button></div>
    </OfficePage>
  </template>
}

export class TactileOrders extends CardDef {
  static displayName = 'Orders (page)';
  static icon = ClipboardListIcon;
  static prefersWideFormat = true;

  @field name = contains(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: TactileOrders) {
      return this.name ?? 'Orders';
    },
  });

  static isolated = OrdersView;
}
