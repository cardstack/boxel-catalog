import type { TemplateOnlyComponent } from '@ember/component/template-only';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import { Button } from '@cardstack/pretui/components/button';
import { liveHref, type ShopPage } from './routes';

// What the shop owner sees on a page that only a shopper uses (checkout, account):
// the page itself would make a cart or account record, so it opens on the live shop.
interface Signature {
  Args: { page: ShopPage };
}

export const OwnerNotice: TemplateOnlyComponent<Signature> = <template>
  <main class='owner-notice'>
    <EmptyState
      @title='This is a shopper page'
      @message='Shoppers check out and keep their designs here. Open it on the live shop to see it as they do.'
    >
      <:action><Button
          @appearance='outlined'
          @href={{liveHref @page}}
          target='_blank'
          rel='noopener'
        >Open on the live shop</Button></:action>
    </EmptyState>
  </main>
  <style scoped>
    .owner-notice {
      padding: var(--boxel-sp-2xl) var(--boxel-sp-xl);
    }
  </style>
</template>;
