import { APP_ROOT } from './realm-root';

// The one place that knows a shop page's address. The site (the realm's
// canonical host URL) serves the routes in realm.json (hostRoutingRules); the
// workspace serves card paths only, so links made there keep the card path.
// On the site every address, the realm's own included, names SITE_URL.
// shortcut: set by hand when the site is set up; read it from the realm's host URLs if it starts to change.
export const SITE_URL = '__SITE_URL__';
// false on a fresh install until the owner sets SITE_URL; links then stay workspace links
export const SITE_SET = /^https?:\/\//.test(SITE_URL);
// where shoppers buy
export const LIVE_REALM = SITE_URL;
// true when a page is being served on the site, not in the workspace
export const onSite = (realm: string | undefined) =>
  SITE_SET && Boolean(realm) && realm === SITE_URL;

// route: the path in realm.json, without its leading slash. Keep the two in step.
// A route must not share its path with a module file (brand-kit.gts under /brand-kit):
// the published site would serve the page where the module should load.
const PAGES = {
  shop: { route: '', card: 'TactileShop/main' },
  make: { route: 'make-your-own-sign', card: 'MakeYourOwn/main' },
  team: { route: 'team-orders', card: 'TeamOrder/main' },
  brand: { route: 'brand-kit', card: 'BrandKit/main' },
  checkout: { route: 'checkout', card: 'Checkout/main' },
  account: { route: 'account', card: 'MyAccount/main' },
  // both open one order from ?id= (and the proof's ?key=)
  order: { route: 'order', card: 'OrderPage/main' },
  proof: { route: 'proof', card: 'ProofApproval/main' },
};
export type ShopPage = keyof typeof PAGES;

const routed = (realm: string) => onSite(realm);

export function pageHref(realm: string, page: ShopPage): string {
  let p = PAGES[page];
  return routed(realm)
    ? new URL(p.route, realm).href
    : new URL(p.card, APP_ROOT).href;
}

// The address a card is shared at: its route on the published site when it has
// one, else its own id.
export function shareHref(realm: string, id: string): string {
  if (!realm || !routed(realm) || !id.startsWith(realm)) return id;
  // the app may sit in a folder of the realm, so match the end of the path
  let path = id.slice(realm.length).replace(/\.json$/, '');
  let page = Object.values(PAGES).find(
    (p) => path === p.card || path.endsWith(`/${p.card}`),
  );
  if (page) return new URL(page.route, realm).href;
  let sign = /(?:^|\/)AdaSign\/([^/]+)$/.exec(path);
  return sign ? signHref(realm, sign[1]) : id;
}

// a sign style's page: /signs/<slug> is the AdaSign card of that id
export function signHref(realm: string, slug: string): string {
  return routed(realm)
    ? new URL(`signs/${slug}`, realm).href
    : new URL(`AdaSign/${slug}`, APP_ROOT).href;
}

// an order's own page: the order or its proof, opened by ?id= (and ?key=)
export function orderHref(
  realm: string,
  page: 'order' | 'proof',
  id: string,
  key = '',
): string {
  let url = new URL(pageHref(realm, page));
  url.searchParams.set('id', id);
  if (key) url.searchParams.set('key', key);
  return url.href;
}

// a page on the live shop, for the owner's "open it on the live shop" links
export function liveHref(page: ShopPage): string {
  return pageHref(LIVE_REALM, page);
}
