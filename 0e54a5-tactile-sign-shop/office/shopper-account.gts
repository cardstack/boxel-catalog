import {
  CardDef,
  Component,
  contains,
  field,
  linksTo,
  linksToMany,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import {
  bxl,
  operation,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import UserIcon from '@cardstack/boxel-icons/user';
import { SignCart } from './sign-cart';
import { BrandKit } from './brand-kit';
import { SignDesign } from './sign-design';
import { OfficePage, PageHead, Panel } from './office-ui';
import { APP_ROOT } from '../ada/realm-root';
import type { CodeRef } from '@cardstack/runtime-common';

// A shopper account from the public Tactile site. Its address is the secret
// in the shopper's sign-in link: a visitor can read an account only by that
// address, never list them. It holds no copies: its carts and brand kit are
// the records saved with its account key, found by query when it is indexed.
// The shop writes it again (`refresh`) before reading it, so they are current.

const CART_REF = {
  module: new URL('office/sign-cart', APP_ROOT).href,
  name: 'SignCart',
} as CodeRef;
const DESIGN_REF = {
  module: new URL('office/sign-design', APP_ROOT).href,
  name: 'SignDesign',
} as CodeRef;
const KIT_REF = {
  module: new URL('office/brand-kit', APP_ROOT).href,
  name: 'BrandKit',
} as CodeRef;
const KEY_SHAPE = /^[0-9a-f]{48}$/;

// The back office's view of one account, in the same office layout as a cart.
class AccountView extends Component<typeof ShopperAccount> {
  get created() {
    let d = new Date(this.args.model.createdAt ?? '');
    return Number.isNaN(d.getTime())
      ? '—'
      : d.toLocaleString('en-US', {
          month: 'short',
          day: 'numeric',
          hour: 'numeric',
          minute: '2-digit',
        });
  }
  get cartCount() {
    return this.args.model.carts?.length ?? 0;
  }
  get designCount() {
    return this.args.model.designs?.length ?? 0;
  }
  <template>
    <OfficePage>
      <PageHead
        @eyebrow='Back office · Shopper account'
        @title='Shopper account'
      >Created {{this.created}}</PageHead>
      <Panel @title='Carts' @meta='{{this.cartCount}}'>
        {{#if this.cartCount}}
          <div class='pad'><@fields.carts @format='embedded' /></div>
        {{else}}
          <p class='pad muted'>No carts saved with this account yet.</p>
        {{/if}}
      </Panel>
      <Panel @title='Designs' @meta='{{this.designCount}}'>
        {{#if this.designCount}}
          <div class='pad'><@fields.designs @format='atom' /></div>
        {{else}}
          <p class='pad muted'>No designs saved with this account yet.</p>
        {{/if}}
      </Panel>
      <Panel @title='Brand kit'>
        {{#if @model.brandKit}}
          <div class='pad'><@fields.brandKit @format='embedded' /></div>
        {{else}}
          <p class='pad muted'>No brand kit saved with this account yet.</p>
        {{/if}}
      </Panel>
    </OfficePage>
    <style scoped>
      .pad {
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
      }
      .muted {
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-xs);
      }
    </style>
  </template>
}

export class ShopperAccount extends CardDef {
  static displayName = 'Shopper Account';
  static prefersWideFormat = true;
  static icon = UserIcon;

  @field accountKey = contains(StringField);
  @field createdAt = contains(StringField);
  @field savedAt = contains(StringField);
  // the key the queries match on; a key of the wrong shape (empty, say) gives
  // none, so the queries are dropped rather than matching every guest record
  @field matchKey = contains(StringField, {
    computeVia: function (this: ShopperAccount) {
      return KEY_SHAPE.test(this.accountKey ?? '')
        ? this.accountKey
        : undefined;
    },
  });
  @field carts = linksToMany(() => SignCart, {
    query: {
      filter: { on: CART_REF, eq: { accountKey: '$this.matchKey' } },
      sort: [{ on: CART_REF, by: 'createdAt', direction: 'desc' }],
      page: { size: 100 },
    },
  });
  @field designs = linksToMany(() => SignDesign, {
    query: {
      filter: { on: DESIGN_REF, eq: { accountKey: '$this.matchKey' } },
      sort: [{ on: DESIGN_REF, by: 'savedAt', direction: 'desc' }],
      page: { size: 100 },
    },
  });
  @field brandKit = linksTo(() => BrandKit, {
    query: {
      filter: { on: KIT_REF, eq: { accountKey: '$this.matchKey' } },
      sort: [{ on: KIT_REF, by: 'fetchedAt', direction: 'desc' }],
    },
  });
  // every brand the shopper saved, newest first: the site's "My brands"
  @field brandKits = linksToMany(() => BrandKit, {
    query: {
      filter: { on: KIT_REF, eq: { accountKey: '$this.matchKey' } },
      sort: [{ on: KIT_REF, by: 'fetchedAt', direction: 'desc' }],
      page: { size: 50 },
    },
  });

  // Saves the account again, so its carts and kit are found afresh. Only the
  // holder of the account key can.
  @operation static refresh = {
    base: 'transform',
    params: { accountKey: StringField, savedAt: StringField },
    transformations: bxl`
      assert(.accountKey == params("accountKey"); "This is not your account");
      .savedAt = params("savedAt");
    `,
  } satisfies OperationDeclaration;

  @field cardTitle = contains(StringField, {
    computeVia: function () {
      return 'Shopper account';
    },
  });

  static isolated = AccountView;
}
// touched for re-index
