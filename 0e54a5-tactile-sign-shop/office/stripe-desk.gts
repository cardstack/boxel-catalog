import { CardDef, Component, contains, field } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import {
  operation,
  operations,
  params,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import CreditCardIcon from '@cardstack/boxel-icons/credit-card';
import ChevronDownIcon from '@cardstack/boxel-icons/chevron-down';
import EyeIcon from '@cardstack/boxel-icons/eye';
import EyeOffIcon from '@cardstack/boxel-icons/eye-off';
import UploadCloudIcon from '@cardstack/boxel-icons/upload-cloud';
import { Button } from '@cardstack/pretui/components/button';
import { Alert } from '@cardstack/pretui/components/alert';
import { Input as TextInput } from '@cardstack/pretui/components/input';
import {
  DataTable,
  type DataColumn,
} from '@cardstack/pretui/components/data-table';
import { FilterChips } from '@cardstack/pretui/components/filter-chips';
import {
  LayoutControl,
  type LayoutControlChoice,
  type LayoutControlForm,
} from '@cardstack/pretui/components/layout-control';
import { Menu } from '@cardstack/pretui/components/menu';
import { SearchInput } from '@cardstack/pretui/components/search-input';
import { Drawer } from '@cardstack/pretui/components/drawer';
import { Tooltip } from '@cardstack/pretui/components/tooltip';
import { Toaster, ToastStore } from '@cardstack/pretui/components/toaster';
import { Accordion } from '@cardstack/pretui/components/accordion';
import { Chip } from '@cardstack/pretui/components/chip';
import { eq } from '@cardstack/boxel-ui/helpers';
import {
  OfficePage,
  PageHead,
  StatusLine,
  Status,
  Panel,
  openCard,
} from './office-ui';
import { SIGN_DEFAULTS, PRESELECT_KEY, allStyles } from '../ada/templates';
import { signSvg, svgUri, designPicture } from '../ada/sign-art';
import {
  MOUNTINGS,
  MARKUP,
  RUSH_KEY,
  mountingKey,
  estimatePrice,
  dollars,
} from '../ada/pricing';
import { STRIPE_PRICES } from '../ada/stripe-prices';
import { catalogFromCards, setSizeHidden, showBlocked } from '../ada/templates';
import WriteTextFileCommand from '@cardstack/boxel-host/commands/write-text-file';
import GetPublishedRealmsTool from '@cardstack/boxel-host/tools/get-published-realms';
import PublishRealmTool from '@cardstack/boxel-host/tools/publish-realm';
import {
  GetPublishedRealmsInput,
  PublishRealmInput,
} from '@cardstack/base/command';
import { realmURL } from '@cardstack/runtime-common';
import { DrawerHead } from '../ada/drawer-head';
import { PriceQueue, waitsForPrice, formulaFor, sizeText } from './price-queue';
import { APP_ROOT, appPath } from '../ada/realm-root';

// The back office's Stripe desk: one Stripe Price per variant SKU, with the
// SKU as its lookup key, and a look at any checkout. Staff only: no grant in
// the realm's policy reaches these operations, so only the realm's own
// writers invoke them, with the Stripe key shared into this realm.

interface Variant {
  style: string;
  sku: string;
  label: string;
  priceCents: number;
  // the Stripe Product it sells under
  product: string;
  // the sign style card it is sold from; add-ons have none
  href?: string;
  // the same style in the shop's source workspace, where staff edit it
  edit?: string;
  // how the price was worked out, for signs
  detail?: string;
  // the sign art the cart shows, for signs
  img?: string;
  // hidden from the shop, and the style card (by id) whose hide flag that is
  hidden?: boolean;
  styleId?: string;
}

const TACTILE_REALM = APP_ROOT;
const PRICE_LIST_PATH = 'ada/stripe-prices.ts';

// A live-mode answer stops every Price write.
const LIVE_MODE = 'Stripe answered in live mode, so nothing more was written.';

type Prices = Record<string, { id: string; amount: number }>;

// The shop's price list module, written whole each time.
function priceListSource(prices: Prices) {
  let entries = Object.keys(prices)
    .sort()
    .map(
      (k) =>
        `  ${JSON.stringify(k)}: { id: ${JSON.stringify(prices[k].id)}, amount: ${prices[k].amount} },`,
    );
  return `// Written by the back office's Stripe desk each time it creates or checks
// Prices: the shop's Stripe Prices by lookup key (a variant SKU or an add-on
// key from pricing.ts). Don't edit by hand.
export const STRIPE_PRICES: Record<string, { id: string; amount: number }> = {
${entries.join('\n')}
};
`;
}

function samePrices(a: Prices, b: Prices) {
  let keys = Object.keys(a);
  return (
    keys.length === Object.keys(b).length &&
    keys.every((k) => b[k]?.id === a[k].id && b[k]?.amount === a[k].amount)
  );
}

// The All prices list: one row per Stripe Price, catalog sizes and add-ons
// (custom signs join it later). Every row is built here from the full style
// search and paged by the table.
// shortcut: the styles are read whole and paged in the browser; page in the query once rows pass a few hundred
type Kind = 'all' | 'waiting' | 'catalog' | 'custom' | 'addon';
const KINDS: { value: Kind; label: string }[] = [
  { value: 'all', label: 'All' },
  { value: 'waiting', label: 'Waiting' },
  { value: 'catalog', label: 'Catalog' },
  { value: 'custom', label: 'Custom signs' },
  { value: 'addon', label: 'Add-ons' },
];
const WAITING = 'Waiting for a price';
const HIDDEN = 'Hidden from shop';
// the shop offers nothing without a Stripe Price, so a row with none is hidden there too
const NO_PRICE = 'No price · hidden in shop';
const ARCHIVED = 'Archived in Stripe · still in the shop';
// What shoppers see of each style (its catalog entry), by style id.
const shopListing = (cards: any[] | undefined) =>
  new Map(catalogFromCards(cards ?? []).map((t) => [t.id, JSON.stringify(t)]));
// The host runs one publish of a workspace at a time and counts it as running until every page has
// rendered, so a publish asked for before then waits for it. Kept outside the desk so it outlives a re-render.
let lastPublish: Promise<unknown> | undefined;
// A publish still waiting behind lastPublish. Clicks meanwhile join it rather than queue another:
// it copies the whole workspace when it starts, so it already carries their changes.
let queuedPublish: Promise<string> | undefined;
// Whether the published shop lists these styles as wanted: reads the published cards, which
// change as soon as the published shop is indexed again. A card that can't be read doesn't match.
async function publishedShopShows(ids: string[], want: Map<string, string>) {
  try {
    let cards = await Promise.all(
      ids.map(async (id) => {
        let r = await fetch(`${TACTILE_REALM}AdaSign/${id}`, {
          headers: { Accept: 'application/vnd.card+json' },
          cache: 'no-store',
        });
        if (r.status === 404) return null;
        if (!r.ok) throw new Error(String(r.status));
        return { ...(await r.json()).data.attributes, id };
      }),
    );
    let got = shopListing(cards.filter(Boolean));
    return ids.every((id) => got.get(id) === want.get(id));
  } catch {
    return false;
  }
}
// Whether the published shop's price list holds each of these Stripe Price ids yet. A list that can't be read doesn't.
async function publishedPricesShow(ids: string[], gone: string[] = []) {
  try {
    let r = await fetch(`${TACTILE_REALM}${PRICE_LIST_PATH}`, {
      cache: 'no-store',
    });
    if (!r.ok) return false;
    let text = await r.text();
    return (
      ids.every((id) => text.includes(id)) &&
      !gone.some((id) => text.includes(id))
    );
  } catch {
    return false;
  }
}
// The toolbar's forms, richest first, in rem; each folds into the ⋯ menu last.
const F = (...forms: [string, number][]): LayoutControlForm[] =>
  forms.map(([name, minWidth]) => ({ name, minWidth }));
const KIND_FORMS = F(['chips', 34], ['dropdown', 11], ['menu', 0]);
const SEARCH_FORMS = F(['field', 14], ['field-s', 9], ['icon', 2], ['menu', 0]);
const ACTION_FORMS = F(['label', 8]);
// Publish the shop: the full label, then its icon alone on a narrow screen
const PUBLISH_FORMS = F(['label', 10], ['icon', 2.75]);
// "3 hours", "2 days": how long the oldest design has waited, in a sentence
function waited(iso?: string | null) {
  let m = (Date.now() - new Date(iso ?? '').getTime()) / 60_000;
  if (!(m >= 0)) return '';
  let [n, unit] =
    m < 60
      ? [Math.max(1, Math.round(m)), 'minute']
      : m < 60 * 24
        ? [Math.round(m / 60), 'hour']
        : [Math.round(m / 60 / 24), 'day'];
  return `${n} ${unit}${n === 1 ? '' : 's'}`;
}
// waited longer than a working day, the same line the alert turns red at
const late = (iso?: string | null) =>
  Date.now() - new Date(iso ?? '').getTime() > 24 * 3_600_000;
// every column always shows: the table has no toolbar of its own, its filters sit in the panel's toolbar.
// Each width is a floor sized to the column's longest value (SKU fits MYO-8X8-ROUND-XXXXXXXXX, Stripe Price
// a full price_ id); the columns never squeeze to fit, the table's own scroll region scrolls sideways instead.
const PRICE_COLUMNS: DataColumn<any>[] = [
  { key: 'name', label: 'Sign', alwaysVisible: true, width: '16rem' },
  { key: 'sku', label: 'SKU', mono: true, alwaysVisible: true, width: '13rem' },
  { key: 'type', label: 'Type', alwaysVisible: true, width: '6.5rem' },
  {
    key: 'formulaCents',
    label: 'Formula',
    align: 'end',
    mono: true,
    alwaysVisible: true,
    width: '6.5rem',
  },
  {
    key: 'priceCents',
    label: 'Price',
    align: 'end',
    mono: true,
    alwaysVisible: true,
    width: '6rem',
  },
  {
    key: 'stripe',
    label: 'Stripe Price',
    mono: true,
    alwaysVisible: true,
    width: '15.5rem',
  },
  // sorting by status gathers the rows that need action
  {
    key: 'status',
    label: 'Status',
    sortable: true,
    alwaysVisible: true,
    width: '10rem',
  },
  // wide enough for an add-on's amount beside Save
  {
    key: 'actions',
    label: 'Actions',
    sortable: false,
    align: 'end',
    alwaysVisible: true,
    width: '13.5rem',
  },
];
// the table's floor is the sum of those widths: below it the scroll region scrolls instead of the columns shrinking
const PRICE_TABLE_MIN = `calc(${PRICE_COLUMNS.map((c) => c.width).join(' + ')})`;
// the same page length as the back office's other lists
const PAGE_ROWS = 25;
const priceRowKey = (row: any) => String(row.key);
// one row of the All prices table; each kind fills only the fields it has
type PriceRow = {
  key: string;
  kind: string;
  type: string;
  name: string;
  sub: string;
  sku: string;
  formulaCents: number | null;
  formula: string;
  priceCents: number | null;
  price: string;
  stripe: string;
  status: string;
  tone: string;
  img?: string;
  designUrl?: string;
  href?: string;
  edit?: string;
  detail?: any;
  waiting?: boolean;
  order?: any;
  orderLabel?: string;
  hidden?: boolean;
  styleId?: any;
  blocked?: string;
  canPrice?: boolean;
  error?: any;
  variant?: any;
  addOn?: any;
};

// The price list is read at most this many pages deep (100 Prices a page).
const MOST_PAGES = 20;

const PRODUCTS: Record<string, string> = {
  'tct-sign': 'Tactile sign',
  'tct-add-mounting': 'Sign mounting',
  'tct-add-rush': 'Rush production',
};

class DeskView extends Component<typeof StripeDesk> {
  constructor(owner: any, args: any) {
    super(owner, args);
    // Prices live in Stripe: read them as soon as the desk opens, never while the index renders it.
    if (!globalThis.location?.pathname?.startsWith('/render/'))
      void this.refresh();
  }

  @tracked prices: Prices = {};
  @tracked rowErrors: Record<string, string> = {};
  @tracked progress = '';
  @tracked listNote = '';
  @tracked busy = '';
  @tracked error = '';
  @tracked loaded = false;

  // The sign style cards: the products and sizes to price, and the colors each style opens with.
  styleSearch = (this.args.context as any)?.getCards?.(
    this,
    () => ({
      filter: { type: { module: `${APP_ROOT}ada-sign`, name: 'AdaSign' } },
    }),
    () => [this.submissionsRealm],
    // live, so the in-shop toggle writes the style card and every row follows it
    { isLive: true },
  );
  // The same cards as the published shop has them: shoppers see these until the shop is published again.
  publishedStyleSearch = (this.args.context as any)?.getCards?.(
    this,
    () => ({
      filter: { type: { module: `${APP_ROOT}ada-sign`, name: 'AdaSign' } },
    }),
    () => [this.submissionsRealm],
    { isLive: true },
  );

  // How many styles the shop lists differently from the published shop (a hidden or shown size, or a style edit).
  // What the published shop lists: what the last publish from here sent, else its cards; null while they load.
  // A publish pins it, because the published cards reload while the publish reindexes them.
  get baseline(): Map<string, string> | null {
    if (this.publishedListing)
      return new Map(JSON.parse(this.publishedListing));
    let published = this.publishedStyleSearch;
    return !published || published.isLoading || published.errors?.length
      ? null
      : shopListing(published.instances);
  }
  get unpublishedCount(): number {
    let source = this.styleSearch;
    let b = this.baseline;
    if (!source || source.isLoading || !b) return 0;
    let a = shopListing(source.instances);
    return new Set(
      [...a.keys(), ...b.keys()].filter((id) => a.get(id) !== b.get(id)),
    ).size;
  }
  // shown under the button: what is happening now, or why the last publish failed
  get publishText() {
    if (this.publishQueued)
      return 'Waiting for the last publish to finish its pages, then publishing. You can keep working.';
    if (this.publishing)
      return 'Publishing… this takes a few minutes. You can keep working.';
    return this.publishError;
  }
  // Lookup keys whose Stripe Price the published shop's price list doesn't hold yet (a new or replaced Price),
  // once Stripe is checked. Create and Update write the shop's list, but shoppers read the published copy.
  get unpublishedPriceKeys(): string[] {
    let base = this.publishedPriceMap;
    return base
      ? Object.keys(this.prices).filter((k) => base[k] !== this.prices[k].id)
      : [];
  }
  // Lookup keys the published shop still sells with a Price that is no longer active in Stripe (archived in
  // the dashboard): checkout would fail for them. Check Stripe already dropped them from the shop's list.
  get archivedKeys(): string[] {
    let base = this.publishedPriceMap;
    return base ? Object.keys(base).filter((k) => !this.prices[k]) : [];
  }
  // the published shop's price list by lookup key, once Stripe is checked
  get publishedPriceMap(): Record<string, string> | null {
    if (
      !this.loaded ||
      Object.values(this.prices).some((p) => p.id.includes('[REDACTED]'))
    )
      return null;
    return this.publishedPriceIds
      ? JSON.parse(this.publishedPriceIds)
      : Object.fromEntries(
          Object.entries(STRIPE_PRICES).map(([k, p]) => [k, p.id]),
        );
  }
  // the button's tooltip: what publishing would change
  get publishTip() {
    let what = this.changeText;
    return what
      ? `${what}. Shoppers see ${this.pendingTotal === 1 ? 'it' : 'them'} after you publish.`
      : 'Shoppers see your changes after you publish.';
  }
  // what is waiting for a publish, e.g. "1 style changed, 1 new price"
  get changeText() {
    let n = this.unpublishedCount;
    let m = this.unpublishedPriceKeys.length;
    let a = this.archivedKeys.length;
    return [
      n ? `${n} style${n === 1 ? '' : 's'} changed` : '',
      m ? `${m} new price${m === 1 ? '' : 's'}` : '',
      a ? `${a} archived price${a === 1 ? '' : 's'}` : '',
    ]
      .filter(Boolean)
      .join(', ');
  }
  // One toast says where publishing stands: waiting, publishing, queued, published or failed. Each replaces the last.
  sayPublish = (
    title: string,
    message: string,
    tone: 'info' | 'success' | 'danger' = 'info',
    actionLabel?: string,
  ) => {
    this.waitingShown = false;
    // updated in place (same id), so a new state edits the toast on screen rather than popping a new one
    this.toasts.show({
      id: 'publish',
      title,
      message,
      tone,
      duration: 8,
      actionLabel,
      onAction: actionLabel ? this.publishShop : undefined,
    });
  };
  // whether the toast on screen is the waiting one, which later edits update and an undo takes back
  private waitingShown = false;
  sayWaiting = (which: { count: string; text: string }) => {
    this.toasts.show({
      id: 'publish',
      title: `${which.count} not in the shop`,
      message: which.text,
      tone: 'info',
      duration: 8,
      actionLabel: 'Publish',
      onAction: this.publishShop,
      // once it has aged out or been closed, edits stay quiet until something new is waiting
      onDismiss: () => (this.waitingShown = false),
    });
    this.waitingShown = true;
  };
  // What is waiting, short: "4 changes" and "Room name 8×4 hidden · Exit 6×3 shown · +2 more".
  get pendingWhich(): { count: string; text: string } {
    let skus = this.pendingSkus;
    let archived = new Set(this.archivedKeys);
    let fresh = new Set(this.unpublishedPriceKeys);
    // two sizes at most, then "+N more": the rows say the rest
    let lines = this.rows
      .filter((r) => skus.has(r.sku))
      .map(
        (r) =>
          `${r.style} ${r.label.replace(/ in$/, '').replace(/ × /g, '×')} ${archived.has(r.sku) ? 'price archived' : fresh.has(r.sku) ? 'new price' : r.hidden ? 'hidden' : 'shown'}`,
      );
    let n = lines.length || this.pendingTotal;
    let text =
      lines.length > 2
        ? `${lines.slice(0, 2).join(' · ')} · +${lines.length - 2} more`
        : lines.join(' · ');
    return {
      count: `${n} change${n === 1 ? '' : 's'}`,
      text: text || this.changeText,
    };
  }
  // the style and price lists are still loading, so the counts aren't settled
  get listsLoading() {
    return (
      !this.styleSearch ||
      this.styleSearch.isLoading ||
      !this.baseline ||
      this.busy === 'refresh'
    );
  }
  // SKUs whose row shoppers see differently from now: shown or hidden since the last publish, or a new Price
  get pendingSkus(): Set<string> {
    let source = this.styleSearch;
    let baseline = this.baseline;
    let skus = new Set([...this.unpublishedPriceKeys, ...this.archivedKeys]);
    if (!source || source.isLoading || !baseline) return skus;
    let sold = (listing: Map<string, string>) =>
      new Set(
        [...listing.values()].flatMap((t) =>
          (JSON.parse(t).variants ?? []).map((v: any) => v.sku),
        ),
      );
    let now = sold(shopListing(source.instances));
    let before = sold(baseline);
    for (let sku of now) if (!before.has(sku)) skus.add(sku);
    for (let sku of before) if (!now.has(sku)) skus.add(sku);
    return skus;
  }
  // style and price changes shoppers don't see yet
  get pendingTotal() {
    return (
      this.unpublishedCount +
      this.unpublishedPriceKeys.length +
      this.archivedKeys.length
    );
  }
  toasts = new ToastStore();
  private lastPending = 0;
  private lastWhich = '';
  // Called from the template: each time the changes waiting for a publish grow, say so in a toast.
  notePending = (n: number) => {
    // half-loaded lists would show a wrong count for a moment, then correct it: wait for them
    if (this.listsLoading) return '';
    let which = this.pendingWhich;
    let key = `${which.count}|${which.text}`;
    // One toast for a run of changes, updated in place: fewer (an undo) or the same count with other
    // sizes edits the toast on screen, and none left takes it away.
    if (
      n <= this.lastPending &&
      this.waitingShown &&
      !this.publishing &&
      (n < this.lastPending || key !== this.lastWhich)
    ) {
      Promise.resolve().then(() => {
        if (!this.waitingShown) return;
        if (n) this.sayWaiting(which);
        else {
          this.toasts.dismiss('publish');
          this.waitingShown = false;
        }
      });
    } else if (n > this.lastPending) {
      // after this render, so the toast store isn't changed while it is being read
      Promise.resolve().then(() => {
        if (!this.publishing) this.sayWaiting(which);
        // a change made while a publish runs misses it, so it goes out in the next one, queued
        // here (Lucas, 2026-12-07); more changes meanwhile join that queued publish
        else this.publishShop();
      });
    }
    this.lastPending = n;
    this.lastWhich = key;
    return '';
  };
  get showPublish() {
    return (
      this.publishing || Boolean(this.publishError) || this.pendingTotal > 0
    );
  }
  // publishes running or queued from this desk; the button spins while any is
  @tracked inFlight = 0;
  get publishing() {
    return this.inFlight > 0;
  }
  // the sizes the running publish carries; a size changed after it started still waits
  @tracked publishingSkus = new Set<string>();
  @tracked publishQueued = false;
  @tracked publishError = '';
  @tracked publishedListing = '';
  @tracked publishedPriceIds = '';
  // Republishes the whole shop workspace to the sites it is already published at, as the Workspace card's
  // Republish does: every saved change in it goes live, not only styles.
  publishShop = async () => {
    let commandContext = (this.args.context as any)?.commandContext;
    if (!commandContext) {
      this.publishError =
        'Couldn’t publish the shop here. Open the desk in the workspace.';
      return;
    }
    let want = shopListing(this.styleSearch?.instances);
    let listing = JSON.stringify([...want]);
    let before = this.baseline ?? new Map<string, string>();
    if (!this.publishedListing && this.baseline)
      this.publishedListing = JSON.stringify([...before]);
    let changed = [...new Set([...want.keys(), ...before.keys()])].filter(
      (id) => want.get(id) !== before.get(id),
    );
    let priceIds = this.unpublishedPriceKeys.map((k) => this.prices[k].id);
    let goneIds = this.archivedKeys.map((k) => this.publishedPriceMap![k]);
    let priceBaseline = this.loaded
      ? JSON.stringify(
          Object.fromEntries(
            Object.entries(this.prices).map(([k, p]) => [k, p.id]),
          ),
        )
      : '';
    let label = this.pendingWhich.count;
    let earlier = lastPublish;
    let joined = queuedPublish;
    // a queued publish takes its sizes when it starts; until then they read Queued
    if (!joined && !earlier) this.publishingSkus = this.pendingSkus;
    this.inFlight++;
    this.publishError = '';
    let settled = false;
    if (joined) this.publishQueued = true;
    if (joined || earlier)
      this.sayPublish(
        'Queued · publishes next',
        'New changes go out when this publish ends.',
      );
    else
      this.sayPublish(`Publishing ${label}…`, 'About a minute. Keep working.');
    let publish =
      joined ??
      (async () => {
        try {
          if (earlier) {
            this.publishQueued = true;
            await earlier;
            queuedPublish = undefined;
            this.publishQueued = false;
            this.publishingSkus = this.pendingSkus;
            this.sayPublish(
              `Publishing ${this.pendingWhich.count}…`,
              'About a minute. Keep working.',
            );
          }
          let sites = await new GetPublishedRealmsTool(commandContext).execute(
            new GetPublishedRealmsInput({ realmURL: this.submissionsRealm }),
          );
          let publishedRealmURLs = ((sites?.results ?? []) as any[]).map(
            (site) => site.publishedRealmURL,
          );
          if (!publishedRealmURLs.length)
            return 'The shop hasn’t been published yet. Publish it once from the workspace.';
          let result = await new PublishRealmTool(commandContext).execute(
            new PublishRealmInput({
              realmURL: this.submissionsRealm,
              publishedRealmURLs,
            }),
          );
          let failed = ((result?.results ?? []) as any[]).find(
            (r) => r.status === 'error',
          );
          if (!failed) return '';
          // the host gives this when a publish it started earlier is still rendering pages
          if (failed.error === 'Publish request did not complete')
            return 'The last publish is still finishing its pages. Try again in a few minutes.';
          return `Couldn’t publish the shop: ${failed.error}`;
        } catch (e: any) {
          return `Couldn’t publish the shop: ${String(e?.message ?? e)}`;
        } finally {
          this.publishQueued = false;
        }
      })();
    if (!joined) {
      if (earlier) queuedPublish = publish;
      lastPublish = publish;
      publish.then(() => {
        if (lastPublish === publish) lastPublish = undefined;
      });
    }
    publish.then(() => (settled = true));
    // The publish tool also waits for every page of the published shop to finish rendering, which runs
    // for many minutes after shoppers already see the change, so stop waiting once the published cards and prices match.
    let seen = (async () => {
      while (
        (changed.length || priceIds.length || goneIds.length) &&
        !settled
      ) {
        await new Promise((r) => setTimeout(r, 3000));
        if (
          !settled &&
          (await publishedShopShows(changed, want)) &&
          (await publishedPricesShow(priceIds, goneIds))
        )
          return '';
      }
      return publish;
    })();
    let error = await Promise.race([publish, seen]);
    this.inFlight--;
    if (error) this.publishError = error;
    else {
      this.publishedListing = listing;
      if (priceBaseline) this.publishedPriceIds = priceBaseline;
    }
    if (!error)
      this.sayPublish(
        `Published · ${label}`,
        'Shoppers see it now.',
        'success',
      );
    // a publish that fails after the shop already showed the change still says why
    if (!settled) this.publishError = (await publish) || this.publishError;
    if (this.publishError)
      this.sayPublish(
        'Couldn’t publish',
        this.publishError,
        'danger',
        'Try again',
      );
  };

  get styleColors(): Record<string, { bg: string; ink: string }> {
    let out: Record<string, { bg: string; ink: string }> = {};
    for (let c of (this.styleSearch?.instances ?? []) as any[]) {
      let id =
        String(c.id ?? '')
          .split('/')
          .pop() ?? '';
      if (c.backingColor && c.raisedColor)
        out[id] = { bg: c.backingColor, ink: c.raisedColor };
    }
    return out;
  }

  // the products: the shop's AdaSign style cards, live here; the shared catalog until they load
  get catalog() {
    let cards = catalogFromCards(this.styleSearch?.instances ?? [], {
      withHidden: true,
    });
    return cards.length ? cards : allStyles();
  }

  get variants(): Variant[] {
    let signs = this.catalog.flatMap((t: any) =>
      t.variants.map((v: any) => {
        let q = estimatePrice(v.widthIn, v.heightIn);
        let text = (t.values.tactileText ?? t.values.visualText ?? '')
          .split('\n')
          .filter(Boolean);
        let picto = t.values.pictogram || undefined;
        let colors = this.styleColors[t.id] ?? {
          bg: SIGN_DEFAULTS.backingColor,
          ink: SIGN_DEFAULTS.raisedColor,
        };
        return {
          img: svgUri(
            signSvg({
              w: v.widthIn,
              h: v.heightIn,
              bg: colors.bg,
              ink: colors.ink,
              picto,
              field: picto ? Math.min(6, v.heightIn * 0.6) : undefined,
              lines: text,
            }),
          ),
          style: t.label,
          sku: v.sku,
          label: v.label,
          priceCents: q.priceCents,
          product: 'tct-sign',
          href: `${new URL(`AdaSign/${t.id}`, TACTILE_REALM).href}?sku=${v.sku}`,
          edit: new URL(`AdaSign/${t.id}`, APP_ROOT).href,
          hidden: Boolean(v.hidden),
          styleId: t.id,
          detail: `${v.label}, ${t.label} template · a ${q.grams} g plate in ${q.colors} colors · ${dollars(Math.round(q.materialCost * 100))} of filament × ${MARKUP}, rounded up to the next dollar = ${dollars(q.priceCents)}`,
        };
      }),
    );
    return signs;
  }

  // Add-ons have no formula: their price is the amount typed here, sent to
  // Stripe as a new Price. The shop offers an add-on only once it has one.
  @tracked addOnDrafts: Record<string, string> = {};

  get addOns() {
    let list = [
      ...MOUNTINGS.map((m: string) => ({
        style: 'Mounting',
        sku: mountingKey(m),
        label: `${m}, per sign`,
        product: 'tct-add-mounting',
      })),
      {
        style: 'Rush',
        sku: RUSH_KEY,
        label: 'Rush production, per order',
        product: 'tct-add-rush',
      },
    ];
    return list.map((a) => {
      let p = this.loaded ? this.prices[a.sku] : STRIPE_PRICES[a.sku];
      let draft =
        this.addOnDrafts[a.sku] ?? (p ? (p.amount / 100).toFixed(2) : '');
      let cents = Math.round(Number(draft) * 100);
      let valid = draft.trim() !== '' && Number.isFinite(cents) && cents > 0;
      return {
        ...a,
        priceCents: cents,
        current: p ? dollars(p.amount) : 'No price',
        priceId: p?.id ?? '',
        amount: p?.amount,
        tone: p ? 'ok' : 'warn',
        draft,
        canSave: valid && cents !== p?.amount,
        invalid: draft.trim() !== '' && !valid,
        busy: this.busy === a.sku,
        error: this.rowErrors[a.sku] ?? '',
      };
    });
  }

  setAddOn = (sku: string, value: string) => {
    this.addOnDrafts = { ...this.addOnDrafts, [sku]: value };
  };

  saveAddOn = async (a: Variant) => {
    // the replaced Price and the full price list come from Stripe, so check it first
    if (!this.loaded) await this.refresh();
    if (!this.loaded) return;
    this.busy = a.sku;
    this.error = '';
    try {
      if (this.prices[a.sku]?.amount === a.priceCents) {
        let { [a.sku]: _same, ...rest } = this.addOnDrafts;
        this.addOnDrafts = rest;
      } else if (await this.makePrice(a)) {
        let { [a.sku]: _saved, ...rest } = this.addOnDrafts;
        this.addOnDrafts = rest;
        await this.writePriceList();
      }
    } finally {
      this.busy = '';
    }
  };

  // Each SKU against its Stripe Price: current, out of date (the formula
  // moved) or no Price yet.
  get rows() {
    return this.variants.map((v) => {
      // the shop's own list until Stripe is checked, like the add-ons
      let p = (this.loaded ? this.prices : STRIPE_PRICES)[v.sku];
      let state = !p ? 'none' : p.amount === v.priceCents ? 'current' : 'out';
      return {
        ...v,
        priceId: p?.id ?? '',
        amount: p?.amount,
        state,
        tone: state === 'current' ? 'ok' : state === 'out' ? 'warn' : 'off',
        stateLabel:
          state === 'current'
            ? 'Live'
            : state === 'out'
              ? 'Out of date'
              : NO_PRICE,
        // one price; both, named, only when Stripe's differs from the formula
        price: !p
          ? `Formula ${dollars(v.priceCents)}`
          : state === 'out'
            ? `Stripe ${dollars(p.amount)}, formula ${dollars(v.priceCents)}`
            : dollars(p.amount),
        busy: this.busy === v.sku,
        error: this.rowErrors[v.sku] ?? '',
      };
    });
  }

  // Custom designs waiting for a price, oldest first: the same rule as the
  // sidebar count (waitsForPrice). Ones priced in the drawer leave at once,
  // before the search catches up.
  designSearch = (this.args.context as any)?.getCards?.(
    this,
    () => ({
      filter: {
        type: { module: `${APP_ROOT}office/sign-design`, name: 'SignDesign' },
      },
    }),
    () => [this.submissionsRealm],
    { isLive: true },
  );
  copySearch = (this.args.context as any)?.getCards?.(
    this,
    () => ({
      filter: {
        type: { module: `${APP_ROOT}office/design-price`, name: 'DesignPrice' },
      },
    }),
    () => [this.submissionsRealm],
    { isLive: true },
  );
  orderSearch = (this.args.context as any)?.getCards?.(
    this,
    () => ({
      filter: { type: { module: `${APP_ROOT}office/order`, name: 'Order' } },
    }),
    () => [this.submissionsRealm],
    { isLive: true },
  );
  @tracked pricedHere: Record<string, true> = {};

  // One row per custom sign's published price (DesignPrice). Paid: an order
  // holds that design at that revision, a convenience view, the order's
  // payment check is the record. Replaced: the design moved on or was removed.
  // A quote is final: Stripe Prices are never edited, and a custom sign gets a
  // new one only when the shopper saves a new revision and staff price it.
  get customRows() {
    let designs = new Map(
      ((this.designSearch?.instances ?? []) as any[]).map((d) => [
        String(d.designId),
        d,
      ]),
    );
    let orders = new Map<string, any>();
    for (let o of (this.orderSearch?.instances ?? []) as any[]) {
      for (let l of (o.lines ?? []) as any[])
        if (l?.designUrl) orders.set(`${l.designUrl}#${l.designRevision}`, o);
    }
    return ((this.copySearch?.instances ?? []) as any[]).map((p) => {
      let d = designs.get(String(p.designId));
      let order = d ? orders.get(`${d.id}#${p.revision}`) : undefined;
      let replaced =
        !d || d.removedAt || Number(d.revision) !== Number(p.revision);
      let status = order ? 'Paid' : replaced ? 'Replaced' : 'Not paid yet';
      let formula = d ? formulaFor(d).priceCents : null;
      return {
        key: String(p.lookupKey),
        kind: 'custom',
        type: 'Custom sign',
        name: d?.title || 'Custom sign',
        sub: d
          ? `${sizeText(d)} · revision ${p.revision}`
          : `Revision ${p.revision}`,
        img: d ? designPicture(d) : '',
        designUrl: d ? String(d.id) : '',
        sku: d?.designSku ?? String(p.designId ?? ''),
        formulaCents: formula,
        formula: formula === null ? '—' : dollars(formula),
        priceCents: Number(p.amountCents),
        price: dollars(Number(p.amountCents)),
        stripe: String(p.priceId ?? '—'),
        status,
        tone: order ? 'ok' : 'off',
        order,
        orderLabel: order ? `Order ${order.orderNumber || ''}`.trim() : '',
      };
    });
  }

  get waitingDesigns(): any[] {
    let s = this.copySearch;
    let published =
      !s || (s.isLoading && !(s.instances ?? []).length)
        ? null
        : new Set(
            ((s.instances ?? []) as any[]).map((p) => String(p.lookupKey)),
          );
    return ((this.designSearch?.instances ?? []) as any[])
      .filter(
        (d) =>
          waitsForPrice(d, published) &&
          !this.pricedHere[`${d.id}#${d.revision}`],
      )
      .sort((a, b) =>
        String(a.priceRequestedAt ?? '').localeCompare(
          String(b.priceRequestedAt ?? ''),
        ),
      );
  }
  get waitingTitle() {
    let n = this.waitingDesigns.length;
    return `${n} custom sign${n === 1 ? ' is' : 's are'} waiting for a price`;
  }
  get waitingText() {
    let age = waited(this.waitingDesigns[0]?.priceRequestedAt);
    return `${age ? `The oldest has waited ${age}. ` : ''}Shoppers can’t order a sign until it has a price.`;
  }
  // red once the oldest has waited longer than a working day, like the Today page's late dot
  get waitingTone() {
    return late(this.waitingDesigns[0]?.priceRequestedAt)
      ? 'danger'
      : 'warning';
  }

  // The drawer lists every waiting design as an accordion with the oldest open;
  // a priced one leaves the list, the next opens, and the drawer closes when none are left.
  @tracked drawerOpen = false;
  @tracked pricingId = '';
  @tracked pricedNote = '';
  priceDesign = (id: string) => {
    this.pricedNote = '';
    this.pricingId = id;
    this.drawerOpen = true;
  };
  toggleQueued = (id: string) => {
    this.pricingId = this.pricingId === id ? '' : id;
  };
  get drawerDetail() {
    return this.pricingId ? this.leftText : undefined;
  }
  priceNext = () => this.priceDesign(String(this.waitingDesigns[0]?.id ?? ''));
  closePricing = () => {
    this.drawerOpen = false;
    this.pricingId = '';
  };
  onPriced = (id: string, text: string) => {
    let d = this.waitingDesigns.find((w) => String(w.id) === id);
    if (d)
      this.pricedHere = { ...this.pricedHere, [`${d.id}#${d.revision}`]: true };
    let title = d?.title || 'Custom sign';
    let next = this.waitingDesigns[0];
    this.pricedNote = `${title}: ${text}`;
    if (next) {
      this.pricingId = String(next.id);
    } else {
      this.closePricing();
      this.progress = `${title} priced: ${text} No more signs are waiting.`;
    }
  };
  get leftText() {
    let n = this.waitingDesigns.length;
    return n > 1 ? `${n} waiting, oldest first` : 'The last one waiting';
  }
  openDesign = (id: string, event: MouseEvent) =>
    openCard(this.viewCard, id, event);

  // waiting designs, catalog sizes and add-ons in one shape, for the All prices table
  get priceRows(): PriceRow[] {
    let waiting = this.waitingDesigns.map((d) => {
      let formula = formulaFor(d).priceCents;
      return {
        key: String(d.id),
        kind: 'waiting',
        type: 'Custom sign',
        name: d.title || 'Custom sign',
        sub: sizeText(d),
        img: designPicture(d),
        designUrl: String(d.id),
        sku: d.designSku ?? d.designId ?? '',
        formulaCents: formula,
        formula: dollars(formula),
        priceCents: null,
        price: '—',
        stripe: '—',
        status: WAITING,
        tone: 'warn',
        waiting: true,
      };
    });
    let pending = this.pendingSkus;
    let archived = new Set(this.archivedKeys);
    let catalog = this.rows.map((r) => ({
      key: r.sku,
      kind: 'catalog',
      type: 'Catalog',
      name: r.style,
      sub: r.label,
      img: r.img,
      href: r.href,
      edit: r.edit,
      sku: r.sku,
      formulaCents: r.priceCents,
      formula: dollars(r.priceCents),
      detail: r.detail,
      priceCents: r.amount ?? null,
      price: r.amount === undefined ? '—' : dollars(r.amount),
      stripe: r.priceId || '—',
      // a change shoppers don't see yet says so until a publish carries it
      // the shop still sells it with a Price Stripe archived, so its checkout fails until a publish
      status:
        archived.has(r.sku) && !r.hidden && !this.publishing
          ? ARCHIVED
          : pending.has(r.sku)
            ? this.publishing && this.publishingSkus.has(r.sku)
              ? 'Publishing…'
              : this.publishQueued
                ? 'Queued to publish'
                : r.hidden
                  ? 'Hidden · waiting to publish'
                  : 'Waiting to publish'
            : r.hidden
              ? HIDDEN
              : r.stateLabel,
      tone:
        archived.has(r.sku) && !r.hidden && !this.publishing
          ? 'bad'
          : pending.has(r.sku)
            ? (this.publishing && this.publishingSkus.has(r.sku)) ||
              this.publishQueued
              ? 'ok'
              : 'warn'
            : r.hidden
              ? 'off'
              : r.tone,
      hidden: r.hidden,
      styleId: r.styleId,
      // showing a hidden size needs its Stripe Price
      blocked: r.hidden ? showBlocked(r.sku, this.knownPrices) : '',
      canPrice: this.loaded && r.state !== 'current',
      error: r.error,
      variant: r,
    }));
    let addOns = this.addOns.map((a) => ({
      key: a.sku,
      kind: 'addon',
      type: 'Add-on',
      name: a.style,
      sub: a.label,
      sku: a.sku,
      formulaCents: null,
      formula: '—',
      priceCents: a.amount ?? null,
      price: a.amount === undefined ? '—' : dollars(a.amount),
      stripe: a.priceId || '—',
      status: a.priceId ? 'Live' : NO_PRICE,
      tone: a.priceId ? 'ok' : 'off',
      error: a.error,
      addOn: a,
    }));
    return [...waiting, ...this.customRows, ...catalog, ...addOns];
  }

  @tracked kind: Kind = 'all';
  setKind = (kind: string) => {
    this.kind = kind as Kind;
  };
  // each filter with its count
  get kinds() {
    let all = this.priceRows;
    return KINDS.map((k) => ({
      ...k,
      count:
        k.value === 'all'
          ? all.length
          : all.filter((r) => r.kind === k.value).length,
    }));
  }
  @tracked search = '';
  setSearch = (value: string) => {
    this.search = value;
  };
  get kindLabel() {
    return this.kinds.find((k) => k.value === this.kind)?.label ?? 'All';
  }
  get kindChoices(): LayoutControlChoice[] {
    return this.kinds.map((k) => ({
      label: `${k.label} ${k.count}`,
      value: k.value,
      group: 'kind',
      checked: this.kind === k.value,
      onSelect: () => this.setKind(k.value),
    }));
  }
  // the kind, then the search over a sign's name, size and SKU
  get shownRows() {
    let q = this.search.trim().toLowerCase();
    return this.priceRows.filter(
      (r) =>
        (this.kind === 'all' || r.kind === this.kind) &&
        (!q || `${r.name} ${r.sub} ${r.sku}`.toLowerCase().includes(q)),
    );
  }

  // the sizes the shop offers; a hidden one keeps its Price and isn't counted or bulk-updated
  get shopRows() {
    return this.rows.filter((r) => !r.hidden);
  }

  get staleRows() {
    return this.shopRows.filter((r) => r.state !== 'current');
  }

  get outCount() {
    return this.shopRows.filter((r) => r.state === 'out').length;
  }

  get noneCount() {
    return this.shopRows.filter((r) => r.state === 'none').length;
  }

  // Prices from Stripe once checked (a new one isn't in the published price list until a publish), else the published list.
  get knownPrices(): Record<string, unknown> {
    return this.loaded ? { ...STRIPE_PRICES, ...this.prices } : STRIPE_PRICES;
  }
  // the in-shop toggle: the style card's hide flag, written the same way as the style's edit view
  toggleShop = (row: any) => {
    let card = ((this.styleSearch?.instances ?? []) as any[]).find(
      (c) =>
        String(c.id ?? '')
          .replace(/\.json$/, '')
          .split('/')
          .pop() === row.styleId,
    );
    let why = card
      ? setSizeHidden(card, row.sku, !row.hidden, this.knownPrices)
      : 'The style card hasn’t loaded yet.';
    this.rowErrors = { ...this.rowErrors, [row.sku]: why };
  };

  private async call(name: string, payload: Record<string, unknown>) {
    let bucket = operations(this.args.model) as unknown as Record<
      string,
      (p: Record<string, unknown>) => Promise<any>
    >;
    let answer = await bucket[name](payload);
    return answer?.callApi ?? answer;
  }

  refresh = async () => {
    this.busy = 'refresh';
    this.error = '';
    // until every page is read, no Create or Update: a missing Price may be on an unread page
    this.loaded = false;
    try {
      // Stripe answers at most 100 Prices a page: read every page before any row shows.
      let next: Record<string, { id: string; amount: number }> = {};
      let after = '';
      for (let page = 1; ; page++) {
        let response = await (after
          ? this.call('listPricesAfter', { startingAfter: after })
          : this.call('listPrices', {}));
        if (response?.status !== 200)
          throw new Error(`Stripe answered ${response?.status}`);
        let data: any[] = response.body?.data ?? [];
        for (let p of data)
          if (p.lookup_key)
            next[p.lookup_key] = { id: p.id, amount: p.unit_amount };
        if (!response.body?.has_more || !data.length) break;
        if (page === MOST_PAGES)
          throw new Error(
            `Stripe has more than ${MOST_PAGES * 100} active Prices; only the first ${MOST_PAGES * 100} were read.`,
          );
        after = data[data.length - 1].id;
        if (after.includes('[REDACTED]'))
          throw new Error(
            'Stripe’s Price id came back masked, so the next page can’t be asked for.',
          );
      }
      this.prices = next;
      await this.writePriceList();
      this.loaded = true;
    } catch (e: any) {
      this.error = `The price list is incomplete, so Create and Update are off until Stripe is checked again. ${String(e?.message ?? e)}`;
    } finally {
      this.busy = '';
    }
  };

  // A new Price for one SKU; transfer_lookup_key moves the SKU onto it and
  // the old Price stays in Stripe for past orders.
  private async makePrice(v: Variant) {
    this.rowErrors = { ...this.rowErrors, [v.sku]: '' };
    let replaced = this.prices[v.sku]?.id;
    try {
      // The Product first; Stripe answers 400 when it already exists.
      let product = await this.call('createProduct', {
        id: v.product,
        name: PRODUCTS[v.product],
      });
      if (
        product?.status !== 200 &&
        product?.body?.error?.code !== 'resource_already_exists'
      ) {
        throw new Error(
          product?.body?.error?.message ?? `Stripe answered ${product?.status}`,
        );
      }
      let response = await this.call('createPrice', {
        lookupKey: v.sku,
        unitAmount: String(v.priceCents),
        product: v.product,
        nickname: `${v.style}, ${v.label}`,
      });
      if (response?.status !== 200)
        throw new Error(
          response?.body?.error?.message ??
            `Stripe answered ${response?.status}`,
        );
      if (response.body.livemode !== false) throw new Error(LIVE_MODE);
      this.prices = {
        ...this.prices,
        [v.sku]: { id: response.body.id, amount: response.body.unit_amount },
      };
      if (replaced && replaced !== response.body.id) {
        // Stripe can't change a Price's amount; the replaced one is archived, kept for past orders.
        let archived = await this.call('archivePrice', { priceId: replaced });
        if (archived?.status !== 200) {
          this.rowErrors = {
            ...this.rowErrors,
            [v.sku]: `New price saved. The old one is still active in Stripe: ${archived?.body?.error?.message ?? `Stripe answered ${archived?.status}`}`,
          };
        }
      }
      return true;
    } catch (e: any) {
      this.rowErrors = { ...this.rowErrors, [v.sku]: String(e?.message ?? e) };
      return false;
    }
  }

  createPrice = async (v: Variant) => {
    this.busy = v.sku;
    this.error = '';
    try {
      if (await this.makePrice(v)) await this.writePriceList();
    } finally {
      this.busy = '';
    }
  };

  updateAll = async () => {
    let todo = this.staleRows;
    this.busy = 'all';
    this.error = '';
    let done = 0;
    let failed = 0;
    try {
      for (let [i, r] of todo.entries()) {
        this.progress = `Updating ${i + 1} of ${todo.length}: ${r.sku}`;
        if (await this.makePrice(r)) done++;
        else failed++;
        if (this.rowErrors[r.sku] === LIVE_MODE) break;
      }
      if (done) await this.writePriceList();
      this.progress = failed
        ? `${done} updated, ${failed} failed: see the rows marked below.`
        : `${done} updated.`;
    } finally {
      this.busy = '';
    }
  };

  // Writes the shop's price list when it differs from the one the shop has,
  // so shop pages show what Stripe charges.
  private async writePriceList() {
    // Boxel masks part of each id Stripe sends back (it shares a run with the
    // key), so a masked id would break checkout: keep the shop's list instead.
    let masked = Object.keys(this.prices).filter((k) =>
      this.prices[k].id.includes('[REDACTED]'),
    );
    if (masked.length) {
      this.listNote = `Didn’t update the shop’s price list: Stripe’s ids for ${masked.length} SKUs came back masked. Export Prices from the Stripe dashboard and update ada/stripe-prices.ts from it.`;
      return;
    }
    if (samePrices(this.prices, STRIPE_PRICES)) {
      this.listNote = 'The shop’s price list matches Stripe.';
      return;
    }
    let commandContext = (this.args.context as any)?.commandContext;
    if (!commandContext) {
      this.listNote =
        'Couldn’t update the shop’s price list here. Open the desk in the workspace.';
      return;
    }
    try {
      await new WriteTextFileCommand(commandContext).execute({
        realm: this.submissionsRealm,
        path: `${appPath(this.submissionsRealm)}${PRICE_LIST_PATH}`,
        content: priceListSource(this.prices),
        overwrite: true,
      } as any);
      this.listNote = 'The shop’s price list was updated to match Stripe.';
    } catch (e: any) {
      this.listNote = `Couldn’t update the shop’s price list: ${String(e?.message ?? e)}`;
    }
  }

  // Opens the sign style at this row's size in the stack; a modified or
  // middle click stays a plain link, whose ?sku= does the same.
  openStyle = (href: string, event: MouseEvent) => {
    let view = (this.args as any).viewCard;
    if (
      !view ||
      event.metaKey ||
      event.ctrlKey ||
      event.shiftKey ||
      event.button !== 0
    )
      return;
    event.preventDefault();
    let url = new URL(href);
    try {
      globalThis.sessionStorage?.setItem(
        PRESELECT_KEY,
        url.searchParams.get('sku') ?? '',
      );
    } catch {
      // no storage: the style opens at its saved size
    }
    url.search = '';
    view(url, 'isolated');
  };
  // the style's name, sizes and listing, in its edit view in the shop's source workspace
  // opened for one SKU: the edit view shows that size and folds the others away
  editStyle = (href: string, sku: string) => {
    try {
      // shortcut: viewCard takes no query, so the SKU goes over in sessionStorage, as openStyle does
      globalThis.sessionStorage?.setItem(PRESELECT_KEY, sku);
    } catch {
      // no storage: every size shows
    }
    (this.args as any).viewCard?.(new URL(href), 'edit');
  };

  get viewCard() {
    return (this.args as any).viewCard;
  }
  get submissionsRealm(): string {
    return (this.args.model as any)[realmURL]?.href ?? APP_ROOT;
  }

  <template>
    <OfficePage>
      <PageHead @eyebrow='Back office' @title='Pricing'>
        Every price here is a Stripe Price. Checkout sends Price ids, never an
        amount.
      </PageHead>
      <StatusLine @label='Prices in Stripe'>
        <Status @tone={{if this.loaded 'ok' 'off'}}>{{if
            this.loaded
            'Checked'
            'Not checked yet'
          }}</Status>
        {{#if this.loaded}}
          <Status @tone={{if this.outCount 'warn' 'ok'}}>{{this.outCount}}
            out of date</Status>
          <Status @tone={{if this.noneCount 'warn' 'ok'}}>{{this.noneCount}}
            with no price</Status>
          {{#if this.staleRows.length}}
            <Button
              @size='sm'
              @busy={{if (this.isBusy 'all') true false}}
              {{on 'click' this.updateAll}}
            >Update all out of date</Button>
          {{/if}}
        {{/if}}
      </StatusLine>
      <p class='note' role='status'>{{this.progress}}{{#if
          this.progress
        }}{{/if}}{{this.listNote}}</p>
      {{#if this.error}}<Alert
          @tone='danger'
          @title='Stripe call failed'
        >{{this.error}}</Alert>{{/if}}
      {{#if this.waitingDesigns.length}}
        <Alert @tone={{this.waitingTone}} @title={{this.waitingTitle}}>
          <:default>{{this.waitingText}}</:default>
          <:action><Button
              @size='sm'
              @appearance='accent'
              {{on 'click' this.priceNext}}
            >Price next</Button></:action>
        </Alert>
      {{/if}}
      <Panel
        @title='All prices'
        @meta='{{this.priceRows.length}} · custom signs, catalog sizes and add-ons'
      >
        <p class='note panel-note'>Sign prices follow the filament formula, so
          you don't type them: press Create or Update. To add a sign or a size,
          edit its sign card in the Tactile shop, publish the shop, then press
          Check Stripe. Add-ons have no formula: type an amount and save it.
          Saving makes a new Stripe price and archives the old one, which past
          orders keep. A custom sign shows Paid once an order holds it; the
          order’s payment check is the record.</p>
        <div class='toolbar'>
          <LayoutControl @label='Price filters' as |lc|>
            <lc.Slot
              @id='kind'
              @priority={{1}}
              @forms={{KIND_FORMS}}
              @label='Show'
              @menuItems={{this.kindChoices}}
              as |form|
            >
              {{#if (eq form 'chips')}}
                <FilterChips
                  @label='Show prices'
                  @appearance='outlined'
                  @options={{this.kinds}}
                  @value={{this.kind}}
                  @onValueChange={{this.setKind}}
                />
              {{else}}
                <Menu @items={{this.kindChoices}} @label='Show'>
                  <:trigger as |_open toggle|>
                    <Button
                      @tone='neutral'
                      @appearance='outlined'
                      {{on 'click' toggle}}
                    >Show:
                      {{this.kindLabel}}<ChevronDownIcon
                        width='16'
                        height='16'
                        aria-hidden='true'
                      /></Button>
                  </:trigger>
                </Menu>
              {{/if}}
            </lc.Slot>
            <lc.Slot
              @id='search'
              @priority={{2}}
              @forms={{SEARCH_FORMS}}
              @label='Search'
              @align='end'
              as |form|
            >
              {{#if (eq form 'icon')}}
                <SearchInput
                  @display='collapsed'
                  @placeholder='Sign, size or SKU'
                  @value={{this.search}}
                  @onInput={{this.setSearch}}
                  aria-label='Search prices by sign, size or SKU'
                />
              {{else}}
                <span class='search-field' data-form={{form}}>
                  <SearchInput
                    @placeholder='Sign, size or SKU'
                    @value={{this.search}}
                    @onInput={{this.setSearch}}
                    aria-label='Search prices by sign, size or SKU'
                  />
                </span>
              {{/if}}
            </lc.Slot>
            <lc.Slot
              @id='check'
              @priority={{0}}
              @forms={{ACTION_FORMS}}
              @pinned={{true}}
              @align='end'
              as |_form|
            >
              <Button
                @appearance='outlined'
                @busy={{if (this.isBusy 'refresh') true false}}
                {{on 'click' this.refresh}}
              >Check Stripe</Button>
            </lc.Slot>
            {{#if this.showPublish}}
              <lc.Slot
                @id='publish'
                @priority={{0}}
                @forms={{PUBLISH_FORMS}}
                @pinned={{true}}
                @align='end'
                as |form|
              >
                <Tooltip @content={{this.publishTip}}><Button
                    @appearance='accent'
                    @display={{if (eq form 'icon') 'icon' 'label'}}
                    @icon={{UploadCloudIcon}}
                    @label='Publish the shop'
                    @busy={{this.publishing}}
                    {{on 'click' this.publishShop}}
                  >Publish the shop</Button></Tooltip>
              </lc.Slot>
            {{/if}}
          </LayoutControl>
        </div>
        {{#if this.publishText}}<p
            class='note publish-note'
            role='status'
          >{{this.publishText}}</p>{{/if}}
        <div class='table'>
          <DataTable
            @columns={{PRICE_COLUMNS}}
            @rows={{this.shownRows}}
            @key={{priceRowKey}}
            @label='All prices'
            @minWidth={{PRICE_TABLE_MIN}}
            @sortable={{true}}
            @pageSize={{PAGE_ROWS}}
            @itemNoun='price'
            @flush={{true}}
            @emptyTitle='No prices here'
            @emptyMessage='Nothing matches these filters. Custom signs show here once they have a price.'
          >
            <:cell as |text row col|>
              {{#if (eq col.key 'name')}}
                <span class='sign'>
                  {{#if row.img}}<img
                      class='thumb'
                      src={{row.img}}
                      alt=''
                    />{{/if}}
                  <span class='sign-text'>
                    {{#if row.designUrl}}
                      <a
                        class='name style-link'
                        href={{row.designUrl}}
                        {{on 'click' (fn this.openDesign row.designUrl)}}
                      >{{row.name}}</a>
                    {{else if row.href}}
                      <a
                        class='name style-link'
                        href={{row.href}}
                        {{on 'click' (fn this.openStyle row.href)}}
                      >{{row.name}}</a>
                    {{else}}
                      <span class='name'>{{row.name}}</span>
                    {{/if}}
                    <span class='ell muted'>{{row.sub}}</span>
                  </span>
                </span>
              {{else if (eq col.key 'formulaCents')}}
                {{#if row.detail}}
                  <Tooltip @content={{row.detail}}><span
                      class='formula one-line'
                      tabindex='0'
                    >{{row.formula}}</span></Tooltip>
                {{else}}<span class='one-line'>{{row.formula}}</span>{{/if}}
              {{else if (eq col.key 'priceCents')}}
                <span class='one-line'>{{row.price}}</span>
              {{else if (eq col.key 'status')}}
                <span class='one-line'><Status
                    @tone={{row.tone}}
                    @appearance={{if
                      (eq row.tone 'warn')
                      'soft'
                      (if (eq row.tone 'bad') 'soft')
                    }}
                  >{{row.status}}</Status></span>
              {{else if (eq col.key 'actions')}}
                <span class='actions'>
                  {{#if row.waiting}}
                    <Button
                      @size='sm'
                      @appearance='accent'
                      aria-label='Price {{row.name}}, {{row.sku}}'
                      {{on 'click' (fn this.priceDesign row.key)}}
                    >Price</Button>
                  {{else if row.order}}
                    <a
                      class='style-link'
                      href={{row.order.id}}
                      {{on 'click' (fn this.openDesign row.order.id)}}
                    >{{row.orderLabel}}</a>
                  {{else if row.addOn}}
                    <TextInput
                      class='amount'
                      @value={{row.addOn.draft}}
                      @onInput={{fn this.setAddOn row.sku}}
                      inputmode='decimal'
                      aria-label='New price in dollars for {{row.addOn.label}}'
                      aria-invalid={{if row.addOn.invalid 'true'}}
                    />
                    <span class='keep'><Button
                        @size='sm'
                        @appearance='outlined'
                        @busy={{row.addOn.busy}}
                        @disabled={{if row.addOn.canSave false true}}
                        aria-label='Save price for {{row.sku}}'
                        {{on 'click' (fn this.saveAddOn row.addOn)}}
                      >Save price</Button></span>
                  {{else if row.canPrice}}
                    <span class='keep'><Button
                        @size='sm'
                        @appearance='outlined'
                        @busy={{row.variant.busy}}
                        aria-label='{{if
                          row.variant.priceId
                          "Update"
                          "Create"
                        }} Price for {{row.sku}}'
                        {{on 'click' (fn this.createPrice row.variant)}}
                      >{{if
                          row.variant.priceId
                          'Update'
                          'Create'
                        }}</Button></span>
                  {{/if}}
                  {{#if (eq row.kind 'catalog')}}
                    {{! the in-shop toggle; Status says the same in words. Its tip opens to the left, so it never covers the next row's eye }}
                    {{#if row.blocked}}
                      <Tooltip @content={{row.blocked}} @side='left'>
                        <Button
                          class='eye'
                          @size='sm'
                          @appearance='plain'
                          @tone='neutral'
                          aria-disabled='true'
                          aria-label='Show this sign in the shop, {{row.sku}}: {{row.blocked}}'
                        ><EyeOffIcon
                            width='18'
                            height='18'
                            aria-hidden='true'
                          /></Button>
                      </Tooltip>
                    {{else}}
                      <Tooltip
                        @content={{if
                          row.hidden
                          'Show this sign in the shop'
                          'Hide this sign from the shop'
                        }}
                        @side='left'
                      >
                        <Button
                          class='eye'
                          @size='sm'
                          @appearance='plain'
                          @tone='neutral'
                          aria-label='{{if
                            row.hidden
                            "Show this sign in the shop"
                            "Hide this sign from the shop"
                          }}, {{row.sku}}'
                          {{on 'click' (fn this.toggleShop row)}}
                        >
                          {{#if row.hidden}}<EyeOffIcon
                              width='18'
                              height='18'
                              aria-hidden='true'
                            />{{else}}<EyeIcon
                              width='18'
                              height='18'
                              aria-hidden='true'
                            />{{/if}}
                        </Button>
                      </Tooltip>
                    {{/if}}
                  {{/if}}
                  {{#if row.edit}}
                    <Button
                      @size='sm'
                      @appearance='plain'
                      aria-label='Edit the {{row.name}} style, {{row.sku}}'
                      {{on 'click' (fn this.editStyle row.edit row.sku)}}
                    >Edit</Button>
                  {{/if}}
                </span>
                {{#if row.addOn.invalid}}<span
                    class='row-error'
                    role='alert'
                  >Enter an amount in dollars, like 2.50.</span>{{/if}}
                {{#if row.error}}<span
                    class='row-error'
                    role='alert'
                  >{{row.error}}</span>{{/if}}
              {{else}}
                <span class='one-line'>{{text}}</span>
              {{/if}}
            </:cell>
          </DataTable>
        </div>
      </Panel>
      <div class='price-drawer'>
        <Drawer
          @open={{this.drawerOpen}}
          @onClose={{this.closePricing}}
          @placement='end'
          @label='Price a custom sign'
        >
          <:title><DrawerHead
              @title='Price a custom sign'
              @detail={{this.drawerDetail}}
              @onClose={{this.closePricing}}
            /></:title>
          <:default>
            {{#if this.pricedNote}}<p class='drawer-done' role='status'><Status
                  @tone='ok'
                >Priced</Status>
                {{this.pricedNote}}</p>{{/if}}
            <Accordion as |A|>
              {{#each this.waitingDesigns key='id' as |d|}}
                <A.Item
                  @id='queue-{{d.designId}}'
                  @isOpen={{eq this.pricingId d.id}}
                  @onClick={{fn this.toggleQueued d.id}}
                >
                  <:title>
                    <span class='queue-head'>
                      <img class='queue-thumb' src={{designPicture d}} alt='' />
                      <span class='sign-text'>
                        <span class='ell'>{{if
                            d.title
                            d.title
                            'Custom sign'
                          }}</span>
                        <span class='note'>{{sizeText d}}
                          · waited
                          {{waited d.priceRequestedAt}}</span>
                      </span>
                      {{#if (late d.priceRequestedAt)}}<Chip
                          class='late'
                          @tone='danger'
                          @appearance='soft'
                          @dot={{false}}
                        >Over a day</Chip>{{/if}}
                    </span>
                  </:title>
                  <:content>
                    {{#if (eq this.pricingId d.id)}}
                      <PriceQueue
                        @realm={{this.submissionsRealm}}
                        @context={{@context}}
                        @desk={{@model}}
                        @viewCard={{this.viewCard}}
                        @only={{d.id}}
                        @bare={{true}}
                        @onPriced={{this.onPriced}}
                      />
                    {{/if}}
                  </:content>
                </A.Item>
              {{/each}}
            </Accordion>
          </:default>
        </Drawer>
      </div>
      {{this.notePending this.pendingTotal}}
      <Toaster
        @store={{this.toasts}}
        @label='Pricing notifications'
        @placement='bottom-end'
      />
    </OfficePage>
    <style scoped>
      .publish-note {
        padding: 0 var(--boxel-sp-sm) var(--boxel-sp-xs);
        text-align: end;
      }
      .ell {
        min-width: 0;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .muted {
        color: var(--muted-foreground);
      }
      .sign {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
        min-width: 0;
      }
      .sign-text {
        display: grid;
        min-width: 0;
      }
      .thumb {
        flex: none;
        width: 1.75rem;
        height: 1.25rem;
        object-fit: contain;
      }
      .style-link {
        color: var(--foreground);
        text-decoration: underline;
        text-underline-offset: 0.15em;
      }
      .style-link:focus-visible {
        outline: 2px solid var(--ring);
        outline-offset: 2px;
      }
      .formula {
        text-decoration: underline dotted;
        text-underline-offset: 0.2em;
      }
      .formula:focus-visible {
        outline: 2px solid var(--ring);
        outline-offset: 2px;
      }
      .note {
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .note:empty {
        display: none;
      }
      .panel-note {
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
        text-wrap: pretty;
      }
      .toolbar {
        padding: 0 var(--boxel-sp-sm) var(--boxel-sp-xs);
      }
      .search-field {
        display: block;
        inline-size: 14rem;
      }
      .search-field[data-form='field-s'] {
        inline-size: 9rem;
      }
      .price-drawer {
        --pretui-drawer-size: 30rem;
      }
      .queue-head {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
        inline-size: 100%;
        min-width: 0;
        text-align: start;
      }
      .queue-head .sign-text {
        flex: 1 1 auto;
      }
      /* the pill sits at the header's end, beside the name, and never wraps under it */
      .late {
        flex: none;
        white-space: nowrap;
      }
      .queue-thumb {
        flex: none;
        width: 2.5rem;
        height: 1.75rem;
        object-fit: contain;
      }
      .drawer-done {
        font-size: var(--boxel-font-size-sm);
        text-wrap: pretty;
      }
      /* the flush table insets its edge cells a little; this lines its text up with the note and filters */
      /* min-width 0 keeps the page from widening: the DataTable's region is what scrolls */
      .table {
        min-width: 0;
        padding-inline: var(--boxel-sp-xs);
      }
      .one-line {
        white-space: nowrap;
      }
      /* a long sign name wraps to a second line, never a third */
      .name {
        display: -webkit-box;
        -webkit-box-orient: vertical;
        -webkit-line-clamp: 2;
        line-clamp: 2;
        overflow: hidden;
        overflow-wrap: anywhere;
      }
      /* the buttons keep their label's width; the amount field gives way */
      .actions {
        display: flex;
        white-space: nowrap;
        align-items: center;
        justify-content: flex-end;
        gap: var(--boxel-sp-xs);
      }
      .keep {
        flex: none;
      }
      .amount {
        flex: 1 1 6rem;
        min-inline-size: 4rem;
      }
      .eye {
        min-inline-size: 1.75rem;
        min-block-size: 1.75rem;
      }
      .row-error {
        display: block;
        font-size: var(--boxel-font-size-xs);
        color: var(--destructive);
        white-space: normal;
      }
    </style>
  </template>

  isBusy = (key: string) => this.busy === key;
}

export class StripeDesk extends CardDef {
  static displayName = 'Stripe Desk';
  static icon = CreditCardIcon;
  static prefersWideFormat = true;

  @field currency = contains(StringField);

  // A Price for one variant SKU; the SKU is its lookup key, so checkout
  // finds it by SKU, and a new Price for the same SKU takes the key over.
  // A Product the Prices sell under, with our own id, so Prices name it
  // without looking it up.
  @operation static createProduct = {
    base: 'callApi',
    label: 'Create a Stripe Product for the shop',
    params: { id: StringField, name: StringField },
    method: 'POST',
    url: 'https://api.stripe.com/v1/products',
    headers: { authorization: 'Bearer {{apiKey}}' },
    query: { id: params('id'), name: params('name') },
  } satisfies OperationDeclaration;

  // A Price for one SKU or add-on; the SKU is its lookup key, so checkout
  // finds it by SKU, and a new Price for the same SKU takes the key over.
  @operation static createPrice = {
    base: 'callApi',
    label: 'Create a Stripe Price for one sign SKU or add-on',
    params: {
      lookupKey: StringField,
      unitAmount: StringField,
      product: StringField,
      nickname: StringField,
    },
    method: 'POST',
    url: 'https://api.stripe.com/v1/prices',
    headers: { authorization: 'Bearer {{apiKey}}' },
    query: {
      currency: 'usd',
      unit_amount: params('unitAmount'),
      lookup_key: params('lookupKey'),
      transfer_lookup_key: 'true',
      product: params('product'),
      nickname: params('nickname'),
      'metadata[sku]': params('lookupKey'),
    },
  } satisfies OperationDeclaration;

  // Retires a Price a newer one replaced: Stripe keeps it for past orders,
  // and it leaves the active list.
  @operation static archivePrice = {
    base: 'callApi',
    label: 'Archive a Stripe Price that a newer one replaced',
    params: { priceId: StringField },
    method: 'POST',
    url: 'https://api.stripe.com/v1/prices/{priceId}',
    path: { priceId: params('priceId') },
    headers: { authorization: 'Bearer {{apiKey}}' },
    query: { active: 'false' },
  } satisfies OperationDeclaration;

  @operation static listPrices = {
    base: 'callApi',
    label: 'List the shop’s active Stripe Prices',
    params: {},
    url: 'https://api.stripe.com/v1/prices',
    headers: { authorization: 'Bearer {{apiKey}}' },
    query: { active: 'true', limit: '100' },
  } satisfies OperationDeclaration;

  // The next page of listPrices: Stripe pages by the last Price id it sent.
  @operation static listPricesAfter = {
    base: 'callApi',
    label: 'List the next page of the shop’s active Stripe Prices',
    params: { startingAfter: StringField },
    url: 'https://api.stripe.com/v1/prices',
    headers: { authorization: 'Bearer {{apiKey}}' },
    query: {
      active: 'true',
      limit: '100',
      starting_after: params('startingAfter'),
    },
  } satisfies OperationDeclaration;

  @operation static getSession = {
    base: 'callApi',
    label: 'Look up one Stripe checkout, with its lines',
    params: { sessionId: StringField },
    url: 'https://api.stripe.com/v1/checkout/sessions/{sessionId}',
    path: { sessionId: params('sessionId') },
    headers: { authorization: 'Bearer {{apiKey}}' },
    query: { 'expand[]': 'line_items' },
  } satisfies OperationDeclaration;

  // A suggested price for one custom design (price-queue.gts): the design's
  // size, colors and words go to the LLM, which answers a price and a
  // one-line reason. Needs its own key, approved for this operation.
  @operation static estimateSignPrice = {
    base: 'callApi',
    label: 'Ask an LLM to suggest a price for a custom sign',
    params: { prompt: StringField },
    method: 'POST',
    url: 'https://openrouter.ai/api/v1/chat/completions',
    headers: {
      authorization: 'Bearer {{apiKey}}',
      'x-title': 'Tactile back office pricing',
    },
    json: {
      model: 'anthropic/claude-haiku-5.5',
      max_tokens: 1000,
      temperature: 0.2,
      messages: [{ role: 'user', content: params('prompt') }],
    },
  } satisfies OperationDeclaration;
  @field cardTitle = contains(StringField, {
    computeVia: function () {
      return 'Pricing';
    },
  });

  static isolated = DeskView;
}
// touched for re-index
