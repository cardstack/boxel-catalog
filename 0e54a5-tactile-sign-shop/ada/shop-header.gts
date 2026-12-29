import GlimmerComponent from '@glimmer/component';
import type Owner from '@ember/owner';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { guidFor } from '@ember/object/internals';
import { scheduleOnce } from '@ember/runloop';
import { modifier } from 'ember-modifier';
import { eq } from '@cardstack/boxel-ui/helpers';
import { Button } from '@cardstack/pretui/components/button';
import { IconButton } from '@cardstack/pretui/components/icon-button';
import { DrawerHead } from './drawer-head';
import { Badge } from '@cardstack/pretui/components/badge';
import { Drawer } from '@cardstack/pretui/components/drawer';
import { LayoutControl } from '@cardstack/pretui/components/layout-control';
import { CommandPalette } from '@cardstack/pretui/components/command-palette';
import type { MenuEntry } from '@cardstack/pretui/internal/menu';
import SearchIcon from '@cardstack/boxel-icons/search';
import ShoppingBagIcon from '@cardstack/boxel-icons/shopping-bag';
import MenuIcon from '@cardstack/boxel-icons/menu';
import CircleUserRoundIcon from '@cardstack/boxel-icons/circle-user-round';
import { Logo } from '@cardstack/pretui/components/logo';
import { cart, isPrerender } from './cart';
import { account } from './account';
import {
  pageHref,
  signHref,
  LIVE_REALM,
  SITE_SET,
  type ShopPage,
} from './routes';
import { allStyles, AISLES } from './templates';
import { CartDrawer } from './cart-drawer';
import { TACTILE_MARK } from './tactile-mark';

// the shop's mark, one file; Pret UI Logo draws it

// LayoutControl forms, richest first, minWidth in rem (a first guess it replaces with
// measured widths). Phase one steps the least-stepped slot, ties going to the higher
// @priority number, so the nav folds to ☰ first, then the cart shrinks, then search.
const BRAND_FORMS = [
  { name: 'label', minWidth: 16 },
  { name: 'logo', minWidth: 4.5 },
];
const NAV_FORMS = [
  { name: 'inline', minWidth: 17 },
  { name: 'button', minWidth: 2.75 },
];
const SEARCH_FORMS = [
  { name: 'field', minWidth: 18 },
  { name: 'field-s', minWidth: 11 },
  { name: 'icon', minWidth: 2.75 },
];
const ACTIONS_FORMS = [
  { name: 'inline', minWidth: 8 },
  { name: 'menu', minWidth: 0 },
];
// one form: account, the round cart (count on its corner) and the folded ☰
const CART_FORMS = [{ name: 'icon', minWidth: 6 }];

// The storefront's one nav: real pages only, the same on every page. Aisles live on
// the shop page's own aisle bar (?aisle=…), not here.
const LINKS = [
  { id: 'make', label: 'Make your own' },
  { id: 'team', label: 'Team order' },
  { id: 'brand', label: 'Brand kit' },
] as const;
const ACCOUNT = { id: 'account', label: 'My account' } as const;

// The shop's top bar on every Tactile storefront page: [Brand][Nav][Search][actions][Cart].
// Pages pass args and blocks only; spacing, height, divider and tokens live here.
interface Signature {
  Args: {
    realm: string;
    // page name beside the logo, e.g. 'Secure checkout'; hides before the logo does
    label?: string;
    // 'shop' (marks the logo), 'cart' (checkout: no cart, account or nav; a link back to the shop) or a LINKS/ACCOUNT id ('make' | 'team' | 'brand' | 'account'), marked aria-current
    current?: string;
    // false hides the nav (checkout)
    nav?: boolean;
    // the shop owner (isShopOwner): no cart or account, a note linking to the live shop instead
    owner?: boolean;
  };
  // cartNotice: shown at the top of the cart drawer (the sign page's payment status)
  Blocks: { actions: []; cartNotice: [] };
}

// Marks the header compact once it sticks (a 1px sentinel above it scrolls out
// of view), and shares its height with the page as --shop-header-h so the
// page's own sticky panels sit below it.
const stickyHeader = modifier((el: HTMLElement) => {
  let sentinel = el.previousElementSibling as HTMLElement | null;
  let page = el.parentElement;
  let io = sentinel
    ? new IntersectionObserver(([e]) => {
        el.toggleAttribute('data-stuck', !e.isIntersecting);
        page?.toggleAttribute('data-header-stuck', !e.isIntersecting);
      })
    : null;
  if (sentinel) io!.observe(sentinel);
  let ro = new ResizeObserver(() =>
    page?.style.setProperty('--shop-header-h', `${el.offsetHeight}px`),
  );
  ro.observe(el, { box: 'border-box' }); // border-box: padding changes too
  return () => {
    io?.disconnect();
    ro.disconnect();
  };
});

export class ShopHeader extends GlimmerComponent<Signature> {
  shop = cart.load();
  constructor(owner: Owner, args: Signature['Args']) {
    super(owner, args);
    // every page fetches a signed-in account's cart, so the count follows the shopper; pages that list the cart show its error
    if (!isPrerender() && !args.owner)
      cart
        .ready()
        .catch(() => undefined)
        .finally(() => (this.cartReady = true));
  }
  // no count until the cart is final, so the header never flashes "0" (the prerendered page has no shopper at all)
  @tracked cartReady = false;
  href = (page: ShopPage) => pageHref(this.args.realm, page);
  // unset until the owner publishes the site and sets SITE_URL (README setup)
  liveShop = SITE_SET ? LIVE_REALM : undefined;

  get showNav() {
    return this.args.nav !== false;
  }
  link = (l: (typeof LINKS)[number] | typeof ACCOUNT) => ({
    ...l,
    href: this.href(l.id),
    current: l.id === this.args.current ? 'page' : undefined,
  });
  // the logo is the link to the shop home
  get homeCurrent() {
    return this.args.current === 'shop' ? 'page' : undefined;
  }
  get account() {
    return this.link(ACCOUNT);
  }
  // the prerendered page has no shopper, so it always shows the signed-out button
  get signedIn() {
    return !isPrerender() && account.signedIn;
  }
  // the first letter or digit of the cart's contact email, shown in the signed-in disc
  get initial() {
    return (this.shop.email.trim().match(/[a-z0-9]/i)?.[0] ?? '').toUpperCase();
  }
  get links() {
    return LINKS.map(this.link);
  }
  @tracked menuOpen = false;
  drawerId = guidFor(this) + '-menu';
  menuTrigger?: HTMLElement;
  openMenu = (e: Event) => {
    this.menuTrigger = e.currentTarget as HTMLElement;
    this.menuOpen = true;
  };
  // the dialog's own focus return lands on body here, so hand focus back to the ☰
  closeMenu = () => {
    this.menuOpen = false;
    // eslint-disable-next-line ember/no-runloop -- focus moves once the re-render lands
    scheduleOnce('afterRender', this, this.refocusMenu);
  };
  refocusMenu() {
    this.menuTrigger?.focus();
  }
  // the drawer closes on Escape by itself; this keeps the key from also closing the card around the page in the workspace
  stopEscape = (e: Event) => {
    if ((e as KeyboardEvent).key === 'Escape') e.stopPropagation();
  };
  // checkout is the cart itself: no cart button, no drawer
  get onCheckout() {
    return this.args.current === 'cart';
  }
  get cartExpanded() {
    return this.shop.drawerOpen ? 'true' : 'false';
  }
  openCart = () => (this.shop.drawerOpen = true);
  // the prerender has no real width, so LayoutControl would fold everything; give it the
  // desktop forms only, so the static page already matches the live header on a wide screen
  richest = <T,>(forms: T[]): T[] =>
    isPrerender() ? forms.slice(0, 1) : forms;
  // a page without the nav (checkout) keeps the empty inline form: folding it to ☰ would hide My account
  get navForms() {
    return this.showNav ? this.richest(NAV_FORMS) : NAV_FORMS.slice(0, 1);
  }
  // the sign search: every style, by aisle, matched on its name, aisle and summary; choosing one opens its page
  @tracked searchOpen = false;
  openSearch = () => (this.searchOpen = true);
  closeSearch = () => (this.searchOpen = false);
  get searchItems(): MenuEntry[] {
    return AISLES.map(({ group, name }) => ({
      kind: 'section' as const,
      label: name,
      items: allStyles()
        .filter((t) => t.group === group)
        .map((t) => ({
          label: t.label,
          description: t.summary,
          keywords: `${name} ${t.values.kind === 'plate' ? 'printed' : 'ADA Braille tactile'}`,
          onSelect: () =>
            window.location.assign(signHref(this.args.realm, t.id)),
        })),
    }));
  }
  // no count until the cart is final; Badge hides a zero
  get badgeCount() {
    return this.cartReady ? this.shop.openCount : 0;
  }

  <template>
    <div class='stick-sentinel' aria-hidden='true'></div>
    <header class='top' {{stickyHeader}}>
      <LayoutControl
        class='row'
        @label='Shop'
        @controlHeight='var(--shop-row-h)'
        @overflowLabel='More'
        as |lc|
      >
        <lc.Slot
          @id='brand'
          @priority={{5}}
          @forms={{this.richest BRAND_FORMS}}
          @pinned={{true}}
          as |form|
        >
          <div class='brand'>
            <a
              class='logo'
              href={{this.href 'shop'}}
              aria-label='Tactile, shop home'
              aria-current={{this.homeCurrent}}
            >
              {{! an <img> can't follow the theme's .dark class, so the mark's cobalt reads on both backgrounds (5.1:1 light, 3.8:1 dark) }}
              <Logo
                class='mark'
                @src={{TACTILE_MARK}}
                @name='Tactile'
                @variant='mark'
                @decorative={{true}}
              />
              <span>Tactile</span>
            </a>
            {{#if @label}}{{#if (eq form 'label')}}<span
                  class='label'
                >{{@label}}</span>{{/if}}{{/if}}
          </div>
        </lc.Slot>

        <lc.Slot
          @id='nav'
          @priority={{4}}
          @forms={{this.navForms}}
          @pinned={{true}}
          as |form|
        >
          {{#if (eq form 'inline')}}
            {{#if this.showNav}}
              <nav class='nav' aria-label='Main'>
                {{#each this.links as |l|}}
                  <a href={{l.href}} aria-current={{l.current}}>{{l.label}}</a>
                {{/each}}
              </nav>
            {{/if}}
          {{else}}
            {{! folded: the ☰ renders last in the cart slot, so DOM and tab order match the row }}
            <span class='nav-folded' data-nav-folded></span>
          {{/if}}
        </lc.Slot>

        <lc.Slot
          @id='search'
          @priority={{0}}
          @forms={{this.richest SEARCH_FORMS}}
          @pinned={{true}}
          @align='end'
          as |form|
        >
          <div class='search' data-form={{form}}>
            {{! the palette's own field-look trigger; folded to an icon when the row is tight. The dialog opens in the top layer, so the row's clip never cuts it }}
            {{#if (eq form 'icon')}}
              <Button
                @appearance='outlined'
                @icon={{SearchIcon}}
                @label='Search signs'
                @display='icon'
                aria-haspopup='dialog'
                aria-expanded={{if this.searchOpen 'true' 'false'}}
                {{on 'click' this.openSearch}}
              >Search signs</Button>
            {{/if}}
            <CommandPalette
              @items={{this.searchItems}}
              @open={{this.searchOpen}}
              @onOpen={{this.openSearch}}
              @onClose={{this.closeSearch}}
              @triggerLabel={{if (eq form 'icon') '' 'Search signs…'}}
              @resultNoun='sign'
              @match='words'
              @label='Search signs'
              @placeholder='Search signs, e.g. exit, restroom, room'
              @emptyMessage='No signs match. Try exit, restroom or nameplate.'
              {{on 'keydown' this.stopEscape}}
            />
          </div>
        </lc.Slot>

        {{#if (has-block 'actions')}}
          <lc.Slot
            @id='actions'
            @priority={{2}}
            @forms={{this.richest ACTIONS_FORMS}}
            @label='More'
            @align='end'
          >
            <div class='actions'>{{yield to='actions'}}</div>
          </lc.Slot>
        {{/if}}

        <lc.Slot
          @id='cart'
          @priority={{1}}
          @forms={{CART_FORMS}}
          @pinned={{true}}
          @align='end'
        >
          <div class='end-group'>
            {{#if @owner}}
              <span class='owner-note'>Editing as shop owner{{#if
                  this.liveShop
                }}
                  ·
                  <a
                    class='owner-link'
                    href={{this.liveShop}}
                    target='_blank'
                    rel='noopener noreferrer'
                  >Open the live shop</a>{{/if}}</span>
            {{else if this.onCheckout}}
              {{! checkout puts "Back to the shop" above its heading }}
            {{else}}
              {{#if this.signedIn}}
                <IconButton
                  class='account'
                  @label='My account, signed in'
                  @icon={{unless this.initial CircleUserRoundIcon}}
                  @appearance='outlined'
                  @shape='pill'
                  @href={{this.account.href}}
                  aria-current={{this.account.current}}
                >
                  {{#if this.initial}}<span
                      class='initial'
                      aria-hidden='true'
                    >{{this.initial}}</span>{{/if}}
                </IconButton>
              {{else}}
                <IconButton
                  class='account'
                  @label='My account'
                  @icon={{CircleUserRoundIcon}}
                  @appearance='outlined'
                  @shape='pill'
                  @href={{this.account.href}}
                  aria-current={{this.account.current}}
                />
              {{/if}}
              {{! Badge speaks the count after the name ("Cart, button, 2 in cart"), so the button's own name stays "Cart". The count is in the shop's cobalt (info tone, set below), apart from the black cart }}
              <Badge
                class='cart-badge'
                @tone='info'
                @count={{this.badgeCount}}
                @label='in cart'
              >
                <IconButton
                  @label='Cart'
                  @icon={{ShoppingBagIcon}}
                  @appearance='accent'
                  @shape='pill'
                  data-cart-button
                  aria-haspopup='dialog'
                  aria-expanded={{this.cartExpanded}}
                  {{on 'click' this.openCart}}
                />
              </Badge>
            {{/if}}
            <IconButton
              class='menu'
              @label='Menu'
              @icon={{MenuIcon}}
              @appearance='plain'
              aria-expanded={{if this.menuOpen 'true' 'false'}}
              aria-controls={{this.drawerId}}
              {{on 'click' this.openMenu}}
            />
          </div>
        </lc.Slot>
      </LayoutControl>
      {{! site navigation is links, not menu commands: a drawer from the ☰'s own (end) edge with a plain list }}
      <Drawer
        id={{this.drawerId}}
        @open={{this.menuOpen}}
        @onClose={{this.closeMenu}}
        @label='Menu'
        @placement='end'
        {{on 'keydown' this.stopEscape}}
      >
        {{! a phone has no Escape key: the close button is the visible way out }}
        <:title>
          <DrawerHead
            @title='Menu'
            @closeLabel='Close menu'
            @onClose={{this.closeMenu}}
          />
        </:title>
        <:default>
          <nav aria-label='Main'>
            <ul class='drawer-links'>
              {{#if this.showNav}}
                {{#each this.links as |l|}}
                  <li><a
                      href={{l.href}}
                      aria-current={{l.current}}
                    >{{l.label}}</a></li>
                {{/each}}
              {{/if}}
              {{#if @owner}}
                {{#if this.liveShop}}
                  <li><a
                      href={{this.liveShop}}
                      target='_blank'
                      rel='noopener noreferrer'
                    >Open the live shop</a></li>
                {{/if}}
              {{else}}
                <li><a
                    href={{this.account.href}}
                    aria-current={{this.account.current}}
                  >{{this.account.label}}</a></li>
              {{/if}}
            </ul>
          </nav>
        </:default>
      </Drawer>
      {{#unless @owner}}
        {{#unless this.onCheckout}}
          {{#if (has-block 'cartNotice')}}
            <CartDrawer @realm={{@realm}}>
              <:notice>{{yield to='cartNotice'}}</:notice>
            </CartDrawer>
          {{else}}
            <CartDrawer @realm={{@realm}} />
          {{/if}}
        {{/unless}}
      {{/unless}}
    </header>

    <style scoped>
      /* registered so the stuck header's row and logo heights animate */
      @property --shop-row-h {
        syntax: '<length>';
        inherits: true;
        initial-value: 2.5rem;
      }
      @property --shop-logo-h {
        syntax: '<length>';
        inherits: true;
        initial-value: 1.75rem;
      }
      /* a 1px marker above the header; once it scrolls out of view the header is stuck */
      .stick-sentinel {
        block-size: 1px;
        margin-block-end: -1px;
      }
      /* sticks to the top of the page's scroll area; once stuck it slims down (40px controls, 36px stuck) */
      .top {
        position: sticky;
        top: 0;
        z-index: 3;
        background: var(--background);
        padding: var(--boxel-sp-sm) var(--boxel-sp-xl);
        /* a page with its own sticky row under the header (the shop's aisle bar) sets these to none and draws them once, under that row */
        border-bottom: var(--shop-header-rule, 1px solid var(--border));
        container-type: inline-size;
        --shop-row-h: 2.5rem;
        --shop-logo-h: 1.75rem;
      }
      /* stuck: controls step down to 36px, still over the 24px target minimum */
      .top[data-stuck] {
        --shop-row-h: 2.25rem;
      }
      .top[data-stuck] {
        padding-block: var(--boxel-sp-4xs);
        box-shadow: var(--shop-header-shadow, var(--shadow-sm));
      }
      @media (prefers-reduced-motion: no-preference) {
        .top {
          transition-property: padding-block, box-shadow, --shop-row-h;
          transition-duration: 320ms;
          transition-timing-function: cubic-bezier(0.2, 0, 0, 1);
        }
      }
      /* one tight gap for the end controls (search, account, cart); the brand keeps its wider space by margin */
      .row {
        inline-size: 100%;
        --pretui-lc-gap: var(--boxel-sp-xs);
      }
      .brand {
        margin-inline-end: calc(var(--boxel-sp-lg) - var(--boxel-sp-xs));
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-sm);
        white-space: nowrap;
      }
      .logo {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
        font-family: 'Bricolage Grotesque', var(--font-sans);
        font-weight: 800;
        font-size: var(--boxel-font-size-lg);
        letter-spacing: -0.02em;
        color: var(--foreground);
        text-decoration: none;
      }
      .mark {
        --pretui-logo-h: var(--shop-logo-h);
      }
      .label {
        font-size: var(--boxel-font-size-sm);
        color: var(--muted-foreground);
      }
      .owner-note {
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
        white-space: nowrap;
      }
      .owner-link {
        font-weight: 600;
      }
      .logo:focus-visible,
      .owner-link:focus-visible,
      .nav a:focus-visible,
      .drawer-links a:focus-visible {
        outline: 2px solid var(--ring);
        outline-offset: 2px;
        border-radius: var(--boxel-border-radius-xs);
      }
      .nav {
        display: flex;
        gap: var(--boxel-sp-lg);
        font-size: var(--boxel-font-size-sm);
        white-space: nowrap;
      }
      .nav a {
        color: var(--foreground);
        text-decoration: none;
        padding-block: var(--boxel-sp-xs);
      }
      /* hover previews the current-page bar in a quieter color, so both states share one shape */
      @media (hover: hover) {
        .nav a:not([aria-current]):hover {
          box-shadow: inset 0 -2px 0 var(--border);
        }
      }
      .drawer-links {
        list-style: none;
        margin: 0;
        padding: 0;
        display: flex;
        flex-direction: column;
      }
      .drawer-links a {
        display: block;
        padding: var(--boxel-sp-sm) 0;
        color: var(--foreground);
        text-decoration: none;
      }
      .nav a[aria-current],
      .drawer-links a[aria-current] {
        font-weight: 600;
        box-shadow: inset 0 -2px 0 var(--foreground);
      }
      /* the search trigger's edge token, so the two outlined controls read as one pair */
      .account {
        --pretui-btn-hairline: var(--input);
      }
      /* the cart button's bag icon size (18px), so the two read as a pair */
      .initial {
        display: inline-grid;
        place-items: center;
        inline-size: 1.125rem;
        block-size: 1.125rem;
        border-radius: var(--boxel-border-radius-pill);
        background: var(--primary);
        color: var(--primary-foreground);
        font-weight: 600;
        line-height: 1;
      }
      /* the ☰ shows only once the nav folds; then My account lives in its menu */
      .menu {
        display: none;
        min-inline-size: var(--pretui-row-h, 2.75rem);
        min-block-size: var(--pretui-row-h, 2.75rem);
      }
      .top:has([data-nav-folded]) .menu {
        display: inline-flex;
      }
      .top:has([data-nav-folded]) .account,
      .top:has([data-nav-folded]) .owner-note {
        display: none;
      }
      .search[data-form='field'] {
        inline-size: 16rem;
      }
      .search[data-form='field-s'] {
        inline-size: 11rem;
      }
      /* the palette's trigger fills the slot, as tall as the row's other controls */
      .search {
        --pretui-palette-trigger-width: 100%;
      }
      /* account, cart and menu are one group: a tight gap, not the gap between toolbar slots */
      /* LayoutControl clips 4px past the row; the inset keeps the count on the corner but inside that */
      .cart-badge {
        --pretui-mark-inset: 0.375rem;
        --pretui-info: var(--accent);
      }
      .end-group {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .actions {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      @container (max-width: 56rem) {
        .top {
          padding-inline: var(--boxel-sp);
        }
        .brand {
          margin-inline-end: 0;
        }
      }
      /* phones: the mark steps up a little, since it stands alone without the wordmark room */
      @container (max-width: 40rem) {
        .mark {
          --pretui-logo-h: 2.125rem;
        }
      }
    </style>
  </template>
}
