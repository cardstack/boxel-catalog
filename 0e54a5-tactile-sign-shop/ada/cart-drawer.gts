import GlimmerComponent from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { scheduleOnce } from '@ember/runloop';
import { Drawer } from '@cardstack/pretui/components/drawer';
import { Chip } from '@cardstack/pretui/components/chip';
import { Button } from '@cardstack/pretui/components/button';
import { Stepper } from '@cardstack/pretui/components/stepper';
import { cart, signCount, QTY_MAX } from './cart';
import { CartGate } from './cart-gate';
import { DrawerHead } from './drawer-head';
import { designPicture } from './sign-art';
import { dollars } from './pricing';
import { colorName } from './templates';
import { pageHref, signHref } from './routes';
import { brands, linesWithout, applyBrandToCart } from './brand-lookup';

// The shop's one cart drawer, rendered by ShopHeader on every shop page but
// checkout. Open state lives on the cart (cart.drawerOpen), so Add to cart on
// any page opens it. The `notice` block sits above the lines (the sign page's
// payment status and paid print files).

const focusNote = () =>
  (document.querySelector('[data-apply-note]') as HTMLElement | null)?.focus();

interface Signature {
  Args: { realm: string };
  // notice is optional: without it, a paid cart gets a short note here instead
  Blocks: { notice: [] };
}

export class CartDrawer extends GlimmerComponent<Signature> {
  shop = cart.load();

  close = () => {
    this.shop.drawerOpen = false;
    // eslint-disable-next-line ember/no-runloop -- focus moves once the re-render lands
    scheduleOnce('afterRender', this, this.refocus);
  };
  // the dialog's own focus return can land on body (it may have opened from Add to cart): hand focus to the cart button
  refocus() {
    document.querySelector<HTMLElement>('[data-cart-button]')?.focus();
  }
  // the drawer closes on Escape by itself; this keeps the key from also closing the card around the page in the workspace
  stopEscape = (e: Event) => {
    if ((e as KeyboardEvent).key === 'Escape') e.stopPropagation();
  };
  setQty = (id: string, qty: number) => this.shop.setQty(id, qty);

  // The brand new signs use never changes the cart by itself: the cart offers to put it on the lines that don't wear it.
  get applyKit() {
    return brands.useOnNew;
  }
  get applyCount() {
    // read the lines so the count follows the cart
    this.shop.lines;
    return linesWithout(this.applyKit).length;
  }
  get applyLabel() {
    let n = this.applyCount;
    return `Apply ${this.applyKit?.name ?? ''} to ${n === 1 ? 'the sign' : `the ${n} signs`} in your cart`;
  }
  @tracked applyNote = '';
  applyBrand = () => {
    let kit = this.applyKit;
    if (!kit) return;
    let n = applyBrandToCart(kit);
    // the button goes away: keyboard focus moves to what it did
    // eslint-disable-next-line ember/no-runloop -- focus moves once the re-render lands
    scheduleOnce('afterRender', null, focusNote);
    this.applyNote = `${kit.name} colors are on ${signCount(n)}. Logos stay as each sign had them; Edit a sign to change its logo.`;
  };
  remove = (id: string) => this.shop.remove(id);

  get countLabel() {
    return signCount(this.shop.openCount);
  }
  get checkoutHref() {
    return pageHref(this.args.realm, 'checkout');
  }
  get shopHref() {
    return pageHref(this.args.realm, 'shop');
  }
  get lines() {
    return this.shop.lines.map((l) => ({
      ...l,
      img: designPicture(l),
      hasLogo: Boolean(l.logoSvg && l.logoMode && l.logoMode !== 'off'),
      // named the way the sign page's color choices are: sign / letters
      colors:
        l.backingColor && l.raisedColor
          ? `${colorName(l.backingColor)} / ${colorName(l.raisedColor)}`
          : '',
      price: dollars((Number(l.qty) || 0) * (Number(l.priceCents) || 0)),
      edit:
        l.sku === 'make-your-own'
          ? `${pageHref(this.args.realm, 'make')}?design=${l.designId}&line=${l.id}`
          : `${signHref(this.args.realm, l.sku || l.template || 'room-name')}?design=${l.designId}&line=${l.id}`,
    }));
  }

  <template>
    <Drawer
      class='cart-drawer'
      @open={{this.shop.drawerOpen}}
      @onClose={{this.close}}
      @label='Your cart'
      @placement='end'
      {{on 'keydown' this.stopEscape}}
    >
      <:title>
        <DrawerHead
          @title='Your cart'
          @detail={{this.countLabel}}
          @emphasis={{this.shop.openSubtotal}}
          @closeLabel='Close cart'
          @onClose={{this.close}}
        />
      </:title>
      <:default>
        {{yield to='notice'}}
        <CartGate @lines={{2}}>
          {{#if this.shop.paid}}
            {{#unless (has-block 'notice')}}
              <p class='empty'>Your cart is empty. Your last order is paid:
                follow it in your account.</p>
            {{/unless}}
          {{else}}
            {{#if this.lines.length}}
              {{#if this.applyCount}}
                <div class='apply'>
                  <Button
                    @size='s'
                    @appearance='outlined'
                    {{on 'click' this.applyBrand}}
                  >{{this.applyLabel}}</Button>
                </div>
              {{/if}}
              <p
                class='meta'
                role='status'
                tabindex='-1'
                data-apply-note
              >{{this.applyNote}}</p>
              <ul class='lines'>
                {{#each this.lines key='id' as |line|}}
                  <li class='line'>
                    <span class='thumb'><img src={{line.img}} alt='' /></span>
                    <div class='what'>
                      <div class='top'>
                        <strong>{{line.title}}</strong>
                        <span class='price'>{{line.price}}</span>
                      </div>
                      <span class='meta'>{{line.variantLabel}}{{#if
                          line.colors
                        }} · {{line.colors}}{{/if}}</span>
                      <span class='brand-line'><Chip>{{#if line.brand}}Brand:
                            {{line.brand}}{{if
                              line.hasLogo
                              ' · logo'
                            }}{{else}}No brand{{/if}}</Chip>{{#if
                          line.brand
                        }}<span class='meta'>Printed in our closest colors</span>{{/if}}</span>
                      <div class='controls'>
                        <Stepper
                          role='group'
                          aria-label='Quantity of {{line.title}}'
                          @value={{line.qty}}
                          @min={{1}}
                          @max={{QTY_MAX}}
                          @onValueChange={{fn this.setQty line.id}}
                        />
                        <Button
                          @size='s'
                          @appearance='outlined'
                          @href={{line.edit}}
                          aria-label='Edit {{line.title}}'
                        >Edit</Button>
                        <Button
                          @size='s'
                          @appearance='outlined'
                          aria-label='Remove {{line.title}}'
                          {{on 'click' (fn this.remove line.id)}}
                        >Remove</Button>
                      </div>
                    </div>
                  </li>
                {{/each}}
              </ul>
              <dl class='sum'>
                <dt>Subtotal</dt><dd>{{this.shop.subtotal}}</dd>
              </dl>
            {{else}}
              <p class='empty'>Your cart is empty. Pick a sign to make it yours.</p>
            {{/if}}
          {{/if}}
        </CartGate>
      </:default>
      <:footer>
        <div class='actions'>
          {{#if this.shop.paid}}
            <Button @appearance='accent' @href={{this.shopHref}}>Shop signs</Button>
          {{else if this.lines.length}}
            <Button
              @appearance='outlined'
              @size='l'
              {{on 'click' this.close}}
            >Keep shopping</Button>
            <Button
              class='main'
              @appearance='accent'
              @size='l'
              @href={{this.checkoutHref}}
            >Check out · {{this.shop.subtotal}}</Button>
          {{else}}
            <Button @appearance='accent' @href={{this.shopHref}}>Shop signs</Button>
          {{/if}}
        </div>
      </:footer>
    </Drawer>
    <style scoped>
      .apply {
        padding-block-end: var(--boxel-sp-xs);
      }
      p.meta {
        margin: 0;
        font-size: var(--boxel-font-size-sm);
      }
      p.meta:empty {
        display: none;
      }
      .brand-line {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .lines {
        list-style: none;
        margin: 0;
        padding: 0;
        display: flex;
        flex-direction: column;
      }
      .line {
        display: grid;
        grid-template-columns: 3rem 1fr;
        gap: var(--boxel-sp-xs);
        align-items: start;
        padding-block: var(--boxel-sp-xs);
        border-top: 1px solid var(--border);
      }
      .thumb {
        display: grid;
        place-items: center;
        block-size: 3.25rem;
        border-radius: var(--boxel-border-radius-sm);
        background: var(--muted);
      }
      .thumb img {
        max-inline-size: 2.375rem;
        max-block-size: 2.75rem;
      }
      .what {
        display: grid;
        gap: var(--boxel-sp-4xs);
        min-inline-size: 0;
        font-size: var(--boxel-font-size-sm);
      }
      .top {
        display: flex;
        justify-content: space-between;
        gap: var(--boxel-sp-xs);
      }
      .price,
      .sum dd {
        font-variant-numeric: tabular-nums;
      }
      .meta,
      .empty {
        color: var(--muted-foreground);
      }
      .controls {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .sum {
        display: flex;
        justify-content: space-between;
        margin: 0;
        padding-block-start: var(--boxel-sp-xs);
        border-top: 1px solid var(--border);
        font-weight: 600;
      }
      .sum dd {
        margin: 0;
      }
      /* one row: Keep shopping at the start, the main action at the end; when both don't fit,
         wrap-reverse puts the main action's row on top */
      .actions {
        display: flex;
        flex-wrap: wrap-reverse;
        justify-content: space-between;
        gap: var(--boxel-sp-xs);
      }
      .actions > * {
        flex: 1 1 auto;
      }
      .main {
        flex-grow: 2;
      }
    </style>
  </template>
}
