import { CardDef, Component, contains, field } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { htmlSafe } from '@ember/template';
import { realmURL } from '@cardstack/runtime-common';
import { LoadFonts } from './ada/fonts';
import { DocumentScroll } from './ada/document-scroll';
import StoreIcon from '@cardstack/boxel-icons/store';
import {
  PALETTES,
  AISLES,
  catalog,
  allStyles,
  catalogFromCards,
  styleQuery,
  type SignTemplate,
} from './ada/templates';
import { signSvg, svgUri, styleArt } from './ada/sign-art';
import { brands, syncBrands, brandPalette } from './ada/brand-lookup';
import { dollars } from './ada/pricing';
import { translateGrade2 } from './ada/braille';
import { ShareHead } from './ada/share-head';
import { ShopHeader } from './ada/shop-header';
import { isShopOwner } from './ada/owner';
import { pageHref, signHref } from './ada/routes';
import { FilterChips } from '@cardstack/pretui/components/filter-chips';
import { Tabs } from '@cardstack/pretui/components/tabs';
import { modifier } from 'ember-modifier';
import type { TemplateOnlyComponent } from '@ember/component/template-only';
import { Button } from '@cardstack/pretui/components/button';
import { Logo } from '@cardstack/pretui/components/logo';

// the same mark file ShopHeader draws
import { Card } from '@cardstack/pretui/components/card';
import { ToggleGroup } from '@cardstack/pretui/components/toggle-group';
import { TACTILE_MARK } from './ada/tactile-mark';
import { APP_ROOT } from './ada/realm-root';

// Tactile's storefront: the shop home from the design canvas. Every sign on
// it is drawn from the real style it links to, in real colors, with real
// Braille, and every price is that size's Stripe Price, set from the back office.

// The colors each aisle shows its signs in, so the shelf reads as a range.
const SHELF: Record<string, string> = {
  Rooms: 'Dark Blue / Ivory White',
  Restrooms: 'Charcoal / Ivory White',
  'Exits & stairs': 'Dark Red / Ivory White',
  Offices: 'Bone White / Charcoal',
  Notices: 'Ivory White / Charcoal',
};

// Fun and desk, logo and lobby: signs from the design. A sign shows once its `id`
// names a style the shop sells, and an aisle with none on sale isn't shown at all.
const FUN: {
  id?: string;
  words: string[];
  name: string;
  type: string;
  size: string;
  round?: boolean;
  w: number;
  h: number;
  colors: string;
}[] = [
  {
    words: ['On a call.'],
    name: 'On a call',
    type: 'Door',
    size: 'round, 6 in',
    round: true,
    w: 6,
    h: 6,
    colors: 'Scarlet Red / Ivory White',
  },
  {
    words: ['This meeting', 'could have been', 'an email.'],
    name: 'Could have been an email',
    type: 'Meeting room',
    size: '10 × 4 in',
    w: 10,
    h: 4,
    colors: 'Lemon Yellow / Charcoal',
  },
  {
    words: ['Coffee first.', 'Questions second.'],
    name: 'Coffee first',
    type: 'Kitchen',
    size: '8 × 4 in',
    w: 8,
    h: 4,
    colors: 'Mandarin Orange / Charcoal',
  },
  {
    words: ['Quiet zone.', 'Loud thoughts only.'],
    name: 'Quiet zone',
    type: 'Door',
    size: '8 × 4 in',
    w: 8,
    h: 4,
    colors: 'Marine Blue / Ivory White',
  },
  {
    words: ['Label it', 'or lose it.'],
    name: 'Fridge rules',
    type: 'Kitchen',
    size: '8 × 4 in',
    w: 8,
    h: 4,
    colors: 'Apple Green / Charcoal',
  },
  {
    words: ['Chief of Snacks'],
    name: 'Desk title, your wording',
    type: 'Desk',
    size: '8 × 2 in · on a stand',
    w: 8,
    h: 2,
    colors: 'Plum / Ivory White',
  },
  {
    words: ['Out of office.', 'In spirit.'],
    name: 'Out of office',
    type: 'Desk',
    size: '8 × 2 in · on a stand',
    w: 8,
    h: 2,
    colors: 'Terracotta / Ivory White',
  },
  {
    words: ['Please knock.', 'Then wait.'],
    name: 'Please knock',
    type: 'Door',
    size: 'round, 6 in',
    round: true,
    w: 6,
    h: 6,
    colors: 'Grass Green / Charcoal',
  },
];
const FUN_FILTERS = ['All', 'Door', 'Desk', 'Kitchen', 'Meeting room'].map(
  (f) => ({ value: f, label: f }),
);

// Drawn in a neutral kit until the shopper has a brand kit of their own.
const LOBBY: {
  id?: string;
  words: string[];
  name: string;
  size: string;
  w: number;
  h: number;
  round?: boolean;
  big?: boolean;
}[] = [
  {
    words: ['Your logo'],
    name: 'Lobby logo sign',
    size: '24, 36 or 48 in wide',
    w: 12,
    h: 5,
    big: true,
  },
  {
    words: ['Your logo', 'Floor 2'],
    name: 'Logo with a line under it',
    size: '“Floor 2” or your tagline',
    w: 12,
    h: 6,
    big: true,
  },
  {
    words: ['Welcome'],
    name: 'Welcome sign',
    size: 'For the front desk',
    w: 12,
    h: 5,
    big: true,
  },
  {
    words: ['Your', 'logo'],
    name: 'Front door logo',
    size: '8 × 8 in',
    w: 8,
    h: 8,
  },
  {
    words: ['Logo'],
    name: 'Round logo mark',
    size: '6 or 8 in across',
    round: true,
    w: 6,
    h: 6,
  },
  {
    words: ['Boardroom'],
    name: 'Room sign with your logo',
    size: '8 × 4 in · meets ADA',
    w: 8,
    h: 4,
  },
];

// The shop's aisles: ?aisle=<value> picks one and scrolls to its section, so Back and shared links land on it.
const AISLE_BAR = [
  { value: 'all', label: 'All', section: 'shop' },
  { value: 'ada', label: 'ADA & wayfinding', section: 'catalog' },
  { value: 'lobby', label: 'Logo & lobby', section: 'lobby', shelf: LOBBY },
  { value: 'fun', label: 'Fun & desk', section: 'fun', shelf: FUN },
];
const aisleFromUrl = () => {
  let v = new URLSearchParams(window.location.search).get('aisle');
  return AISLE_BAR.some((a) => a.value === v) ? v! : 'all';
};

// ?type= keeps the catalogue's sign-type filter in the address, so a filtered view can be shared
const typeFromUrl = () =>
  new URLSearchParams(window.location.search).get('type');

const palette = (label: string) =>
  PALETTES.find((p) => p.label === label) ?? PALETTES[0];

// One sign tile for the lobby, logo and fun shelves: a Pret UI Card with the sign as its media.
const SignTile = <template>
  <li class='tile'>
    <Card @appearance='plain' @title={{@name}} @description={{@meta}}>
      <:media><span class='tile-art'><img
            src={{@art}}
            alt={{if @alt @alt ''}}
          /></span></:media>
      <:default><Button @appearance='outlined' @size='s' @href={{@href}}>See
          this style</Button></:default>
    </Card>
  </li>
  <style scoped>
    .tile {
      --pretui-card-pad: 0;
      --pretui-card-gap: 0.375rem;
    }
    .tile-art {
      display: grid;
      place-items: center;
      height: 10.625rem;
      margin-bottom: 0.25rem;
      border-radius: 0.875rem;
      background: var(--muted);
    }
    /* product color: the sign's drop shadow is the same in light and dark */
    .tile-art img {
      max-width: 70%;
      max-height: 8.125rem;
      filter: drop-shadow(
        0 12px 16px color-mix(in srgb, black 20%, transparent)
      );
    }
  </style>
</template> satisfies TemplateOnlyComponent<{
  Args: { name: string; meta: string; art: string; href: string; alt?: string };
}>;

const Check = <template>
  <svg
    width='16'
    height='16'
    viewBox='0 0 24 24'
    fill='none'
    stroke='currentColor'
    stroke-width='2.4'
    aria-hidden='true'
  ><path d='M5 12l4 4 10-10' /></svg>
</template>;

class Storefront extends Component<typeof TactileShop> {
  @tracked filter = 'All';
  @tracked aisle = 'all';
  @tracked braille: Record<string, string> = {};
  // bumped once the shopper's brands are read, so the brand-drawn signs redraw
  @tracked brandsSeen = 0;

  constructor(owner: any, args: any) {
    super(owner, args);
    this.loadBraille();
    syncBrands()
      .catch(() => undefined)
      .then(() => {
        if (!this.isDestroying && !this.isDestroyed) this.brandsSeen++;
      });
  }

  // the brand the shopper ticked "Use on new signs", which the lobby and logo signs wear
  get kit() {
    void this.brandsSeen;
    return brands.useOnNew ?? null;
  }
  get kitPalette() {
    let kit = this.kit;
    return kit ? brandPalette(kit.colors ?? {}, kit.picked) : null;
  }
  // a sign in the brand: its colors, and its logo above the words (alone and larger on a logo-only sign)
  private inBrand(o: {
    w: number;
    h: number;
    round?: boolean;
    lines: string[];
  }) {
    let kit = this.kit!;
    let p = this.kitPalette!;
    let logo = kit.logoSvg || undefined;
    let lines = logo
      ? o.lines.filter((w) => !/^(your|logo|your logo)$/i.test(w))
      : o.lines.map((w) => (/^(your logo|logo)$/i.test(w) ? kit.name : w));
    let logoBox = logo
      ? lines.length
        ? { place: 'above' as const, w: o.w * 0.35, h: o.h * 0.25, gap: 0.3 }
        : { place: 'above' as const, w: o.w * 0.6, h: o.h * 0.5, gap: 0 }
      : null;
    return svgUri(
      signSvg({
        w: o.w,
        h: o.h,
        round: o.round,
        bg: p.backingColor,
        ink: p.raisedColor,
        lines,
        logo,
        logoColor: p.logoColor,
        logoBox,
      }),
    );
  }
  // Grade 2 for every style's words, so the pictures carry real dots.
  private async loadBraille() {
    let next: Record<string, string> = {};
    await catalog.load();
    for (let t of catalog.styles) {
      if (t.values.kind === 'plate' || !t.values.tactileText) continue;
      try {
        let rows = t.values.tactileText.split('\n');
        let result = await translateGrade2(rows.join(' '), {
          engine: 'builtin',
        });
        next[t.id] = result.unicode;
      } catch {
        // the picture goes without dots
      }
    }
    this.braille = next;
  }

  // the shop owner (may edit this card) sees the owner view, never a shopper's cart
  get owner() {
    return isShopOwner(this.args.model, this.args.context);
  }
  get realm(): string {
    return (this.args.model as any)[realmURL]?.href ?? APP_ROOT;
  }

  styleUrl = (id: string) => signHref(this.realm, id);
  // the products: the shop's AdaSign style cards, live here; the shared catalog until they load
  styleSearch = (this.args.context as any)?.getCards?.(
    this,
    () => styleQuery(this.realm),
    () => [this.realm],
    { isLive: true },
  );
  get catalog(): SignTemplate[] {
    let cards = catalogFromCards(this.styleSearch?.instances ?? []);
    return cards.length ? cards : allStyles();
  }

  private picture(t: SignTemplate, colors = palette(SHELF[t.group])) {
    return svgUri(
      signSvg(styleArt(t, colors, { braille: this.braille[t.id] })),
    );
  }

  get products() {
    return this.catalog
      .filter((t) => {
        if (this.filter === 'ADA' && t.values.kind === 'plate') return false;
        if (this.filter === 'Printed' && t.values.kind !== 'plate')
          return false;
        if (
          this.filter !== 'All' &&
          this.filter !== 'ADA' &&
          this.filter !== 'Printed' &&
          t.group !== this.filter
        )
          return false;
        return true;
      })
      .map((t) => {
        // each size's Stripe Price (the formula only for a size the Stripe desk hasn't priced), as the sign page shows
        let from = Math.min(...t.variants.map((v) => v.priceCents));
        let shelf = palette(SHELF[t.group]);
        return {
          id: t.id,
          name: t.label,
          summary: t.summary,
          href: this.styleUrl(t.id),
          img: this.picture(t, shelf),
          price: `From ${dollars(from)}`,
          sizes: t.variants.map((v) => v.label).join(' · '),
          tag: t.values.kind === 'plate' ? 'Printed' : 'ADA · raised + Braille',
          dots: PALETTES.slice(0, 4).map((p) => ({
            label: p.label,
            style: htmlSafe(`background: ${p.backingColor};`),
          })),
        };
      });
  }

  get filters() {
    return ['All', 'ADA', 'Printed', ...AISLES.map((a) => a.group)].map(
      (f) => ({
        label: f === 'Offices' ? 'Desk & door' : f,
        value: f,
      }),
    );
  }

  setFilter = (value: string) => {
    if (!this.filters.some((f) => f.value === value)) value = 'All';
    this.filter = value;
    let url = new URL(window.location.href);
    if (value === 'All') url.searchParams.delete('type');
    else url.searchParams.set('type', value);
    if (url.href !== window.location.href)
      window.history.pushState(null, '', url);
  };
  // the row is single-select and never empty: clearing it shows every sign
  pickFilter = (value: string | null | undefined) =>
    this.setFilter(value ?? 'All');
  // the design's signs the shop sells, each with its style's link
  private onSale = <T extends { id?: string }>(list: T[]) =>
    list.flatMap((s) =>
      s.id && this.catalog.some((x) => x.id === s.id)
        ? [{ ...s, href: this.styleUrl(s.id) }]
        : [],
    );
  get aisleOptions() {
    return AISLE_BAR.filter(
      (a) => !a.shelf || this.onSale<{ id?: string }>(a.shelf).length,
    );
  }
  showAisle = (value: string, root: ParentNode) => {
    // a link to an aisle with nothing on sale lands on All
    if (!this.aisleOptions.some((a) => a.value === value)) value = 'all';
    this.aisle = value;
    // ADA narrows the catalog to ADA signs; All shows every sign again
    if (value === 'ada') this.filter = 'ADA';
    else if (value === 'all') this.filter = 'All';
    let section = AISLE_BAR.find((a) => a.value === value)!.section;
    root.querySelector(`#${section}`)?.scrollIntoView({ block: 'start' });
  };
  pickAisle = (value: string) => {
    let url = new URL(window.location.href);
    if (value === 'all') url.searchParams.delete('aisle');
    else url.searchParams.set('aisle', value);
    window.history.pushState(null, '', url);
    this.showAisle(value, document);
  };
  // reads ?aisle= and ?type= on load and on Back/Forward
  syncAisle = modifier((el: HTMLElement) => {
    let root = el.closest('.store') ?? document;
    let readType = () => {
      let t = typeFromUrl();
      if (t && this.filters.some((f) => f.value === t)) this.filter = t;
      else if (aisleFromUrl() !== 'ada') this.filter = 'All';
    };
    let sync = () => {
      this.showAisle(aisleFromUrl(), root);
      readType();
    };
    if (aisleFromUrl() !== 'all') sync();
    else if (typeFromUrl()) {
      readType();
      root.querySelector('#catalog')?.scrollIntoView({ block: 'start' });
    }
    window.addEventListener('popstate', sync);
    return () => window.removeEventListener('popstate', sync);
  });
  // keeps the selected tab in view when the row scrolls sideways
  // Tabs passes attributes to its wrapper, so the tablist gets its name here
  revealTab = modifier((el: HTMLElement, [_aisle]: [string]) => {
    el.querySelector('[role="tablist"]')?.setAttribute('aria-label', 'Aisles');
    let tab = el.querySelector<HTMLElement>('[aria-selected="true"]');
    // scroll only the row sideways: scrollIntoView also scrolls the page, which jumped it down on load
    let row = tab?.parentElement;
    while (row && row !== el && row.scrollWidth <= row.clientWidth)
      row = row.parentElement;
    if (!tab || !row) return;
    let t = tab.getBoundingClientRect();
    let r = row.getBoundingClientRect();
    if (t.left < r.left) row.scrollLeft -= r.left - t.left;
    else if (t.right > r.right) row.scrollLeft += t.right - r.right;
  });

  get aisles() {
    return AISLES.flatMap((a) => {
      let inAisle = this.catalog.filter((x) => x.group === a.group);
      let t = inAisle.find((x) => x.id === a.picture) ?? inAisle[0];
      // an aisle with no product (or none loaded yet) isn't shown
      return t
        ? [
            {
              ...a,
              count: inAisle.length,
              img: this.picture(t),
              first: this.styleUrl(inAisle[0].id),
            },
          ]
        : [];
    });
  }

  @tracked funFilter = 'All';
  get funOnSale() {
    return this.onSale(FUN);
  }
  // only the sign types that have a sign on sale
  get funFilters() {
    return FUN_FILTERS.filter(
      (o) =>
        o.value === 'All' || this.funOnSale.some((f) => f.type === o.value),
    );
  }
  setFunFilter = (value: string) => (this.funFilter = value);

  get funSigns() {
    return this.funOnSale
      .filter((f) => this.funFilter === 'All' || f.type === this.funFilter)
      .map((f) => {
        let c = palette(f.colors);
        return {
          ...f,
          saying: f.words.join(' '),
          meta: `${f.type} · ${f.size} · 4 colors`,
          art: svgUri(
            signSvg({
              w: f.w,
              h: f.h,
              round: f.round,
              bg: c.backingColor,
              ink: c.raisedColor,
              lines: f.words,
            }),
          ),
        };
      });
  }

  get funCover() {
    let f = this.funOnSale[0];
    if (!f) return '';
    let c = palette(f.colors);
    return svgUri(
      signSvg({
        w: f.w,
        h: f.h,
        bg: c.backingColor,
        ink: c.raisedColor,
        lines: f.words,
      }),
    );
  }

  get lobbySigns() {
    let lobby = this.onSale(LOBBY);
    if (this.kit)
      return lobby.map((l) => ({
        ...l,
        art: this.inBrand({ w: l.w, h: l.h, round: l.round, lines: l.words }),
      }));
    let c = palette('Charcoal / Ivory White');
    return lobby.map((l) => ({
      ...l,
      art: svgUri(
        signSvg({
          w: l.w,
          h: l.h,
          round: l.round,
          bg: c.backingColor,
          ink: c.raisedColor,
          lines: l.words,
        }),
      ),
    }));
  }
  get lobbyBig() {
    return this.lobbySigns.filter((l) => l.big);
  }
  get lobbyArt() {
    return this.lobbyBig[0]?.art;
  }
  get logoSigns() {
    return this.lobbySigns.filter((l) => !l.big);
  }

  get hero() {
    let pick = (id: string, label: string) => {
      let t = this.catalog.find((x) => x.id === id);
      return t
        ? [
            {
              id,
              label: t.label,
              img: this.picture(t, palette(label)),
              href: this.styleUrl(id),
            },
          ]
        : [];
    };
    return [
      ...pick('room-name', 'Dark Blue / Ivory White'),
      ...pick('restroom-women', 'Plum / Ivory White'),
      ...pick('desk-nameplate', 'Bone White / Charcoal'),
    ];
  }

  get colorways() {
    return PALETTES.map((p) => ({
      label: p.label,
      chip: htmlSafe(`background: ${p.backingColor};`),
      dot: htmlSafe(`background: ${p.raisedColor};`),
    }));
  }

  get floor() {
    let colors = palette('Dark Blue / Ivory White');
    let ids = [
      'room-number',
      'restroom-men',
      'restroom-women',
      'exit',
      'room-strip',
      'stairs',
      'fire-stairs',
      'notice-plate',
    ];
    return ids.flatMap((id) => {
      let t = this.catalog.find((x) => x.id === id);
      return t ? [{ id, label: t.label, img: this.picture(t, colors) }] : [];
    });
  }

  get brandKitHref() {
    return pageHref(this.realm, 'brand');
  }
  get makeHref() {
    return pageHref(this.realm, 'make');
  }
  get teamOrderHref() {
    return pageHref(this.realm, 'team');
  }

  <template>
    <div class='store' {{LoadFonts}} {{DocumentScroll}}>
      <div class='promo'>Free digital proof on every order · every ADA sign
        checked before it prints ·
        <a href='#teams'>Ordering for a whole office?</a></div>

      <ShopHeader @realm={{this.realm}} @current='shop' @owner={{this.owner}} />
      <div class='aisle-bar' {{this.syncAisle}}>
        <Tabs
          class='aisle-tabs'
          @options={{this.aisleOptions}}
          @value={{this.aisle}}
          @onValueChange={{this.pickAisle}}
          {{this.revealTab this.aisle}}
        />
      </div>

      <section class='wrap hero'>
        <div class='hero-copy'>
          <p class='eyebrow'>Made-to-order signs, 3D-printed</p>
          <h1>Signs your office will actually like.</h1>
          <p class='lede'>Pick a ready-made sign, make it yours in a minute, and
            we print it in your colors with real raised lettering. Braille comes
            standard wherever the law asks for it.</p>
          <div class='actions'>
            <Button
              @appearance='accent'
              @size='xl'
              @shape='pill'
              @href='#catalog'
            >Shop signs</Button>
            <Button
              @appearance='outlined'
              @size='xl'
              @shape='pill'
              @href={{this.makeHref}}
            >Make one from scratch</Button>
          </div>
          <ul class='checks'>
            <li><Check />Proof before we print</li>
            <li><Check />Your logo on any sign</li>
            <li><Check />Priced by the material, never padded</li>
          </ul>
        </div>
        <div class='hero-art'>
          {{#each this.hero as |sign|}}<a
              class='hero-sign hero-{{sign.id}}'
              href={{sign.href}}
            ><img src={{sign.img}} alt={{sign.label}} /></a>{{/each}}
        </div>
      </section>

      <section id='shop' class='wrap block'>
        <h2>Shop by what you need</h2>
        <div class='aisles'>
          {{#each this.aisles as |aisle|}}
            <a
              class='aisle'
              href='#catalog'
              {{on 'click' (fn this.setFilter aisle.group)}}
            >
              <span class='aisle-art'><img src={{aisle.img}} alt='' /></span>
              <span class='aisle-name'>{{aisle.name}}</span>
              <span class='aisle-blurb'>{{aisle.blurb}}</span>
              <span class='aisle-cta'>{{aisle.count}} styles →</span>
            </a>
          {{/each}}
          {{#if this.lobbySigns.length}}
            <a class='aisle' href='#lobby'>
              <span class='aisle-art'><img
                  src={{this.lobbyArt}}
                  alt=''
                /></span>
              <span class='aisle-name'>Logo and lobby</span>
              <span class='aisle-blurb'>Raised logo signs for the lobby, the
                front door and the boardroom.</span>
              <span class='aisle-cta'>See the aisle →</span>
            </a>
          {{/if}}
          {{#if this.funOnSale.length}}
            <a class='aisle' href='#fun'>
              <span class='aisle-art'><img
                  src={{this.funCover}}
                  alt=''
                /></span>
              <span class='aisle-name'>Fun and desk</span>
              <span class='aisle-blurb'>Door, desk and kitchen signs with a
                sense of humor.</span>
              <span class='aisle-cta'>See the aisle →</span>
            </a>
          {{/if}}
        </div>
      </section>

      {{#if this.lobbySigns.length}}
        <section id='lobby' class='wrap block' aria-labelledby='lobby-h'>
          <h2 id='lobby-h'>Your name, on the wall.</h2>
          <p class='aisle-lede'>Raised logo signs for the lobby, the front door
            and the boardroom.</p>
          <p class='aisle-note'>{{#if this.kit}}Shown in your brand,
              {{this.kit.name}}.{{else}}Shown with a stand-in logo until you set
              up your brand, below.{{/if}}</p>
          {{#if this.lobbyBig.length}}
            <h3 class='shelf-h'>Lobby signs</h3>
            <ul class='tiles tiles-lobby'>
              {{#each this.lobbyBig as |t|}}
                <SignTile
                  @name={{t.name}}
                  @meta={{t.size}}
                  @art={{t.art}}
                  @href={{t.href}}
                />
              {{/each}}
            </ul>
          {{/if}}
          {{#if this.logoSigns.length}}
            <h3 class='shelf-h'>Logo signs</h3>
            <ul class='tiles'>
              {{#each this.logoSigns as |t|}}
                <SignTile
                  @name={{t.name}}
                  @meta={{t.size}}
                  @art={{t.art}}
                  @href={{t.href}}
                />
              {{/each}}
            </ul>
          {{/if}}
        </section>
      {{/if}}

      {{#if this.funOnSale.length}}
        <section id='fun' class='wrap block' aria-labelledby='fun-h'>
          <h2 id='fun-h'>The coffee machine deserves a sign too.</h2>
          <p class='aisle-lede'>Door signs, desk signs and kitchen signs for the
            parts of the office with a sense of humor. Change the words if yours
            is funnier.</p>
          <FilterChips
            @options={{this.funFilters}}
            @value={{this.funFilter}}
            @onValueChange={{this.setFunFilter}}
            aria-label='Filter fun signs'
          />
          <ul class='tiles'>
            {{#each this.funSigns key='name' as |t|}}
              <SignTile
                @name={{t.name}}
                @meta={{t.meta}}
                @art={{t.art}}
                @href={{t.href}}
                @alt={{t.saying}}
              />
            {{/each}}
          </ul>
          <p class='aisle-note'>Fun signs are for fun: a room still needs its
            own room sign, and we can make that one match.
            <a href='#catalog' {{on 'click' (fn this.setFilter 'ADA')}}>See ADA
              and wayfinding</a></p>
        </section>
      {{/if}}

      <section class='band'>
        <div class='wrap'>
          <div class='band-head'>
            <div>
              <h2>From boardroom-safe to break-room loud.</h2>
              <p>{{this.colorways.length}}
                matte filament pairs we print with, from Bambu Lab’s PLA Matte
                line. Every pair is high-contrast and glare-free, so even the
                bold ones pass ADA.</p>
            </div>
          </div>
          <ul class='colorways'>
            {{#each this.colorways as |way|}}
              <li><span class='chip' style={{way.chip}}><span
                    class='chip-dot'
                    style={{way.dot}}
                  ></span></span><span
                  class='chip-name'
                >{{way.label}}</span></li>
            {{/each}}
          </ul>
          <div class='scale' aria-hidden='true'><span>Safe</span><span
            >Confident</span><span>Exciting</span></div>
        </div>
      </section>

      <section id='catalog' class='wrap block'>
        <div class='cat-head'>
          <h2>Every sign we make</h2>
          {{! the aisle tabs pick a section of the page; this row narrows the catalogue by sign type }}
          <ToggleGroup
            @label='Sign type'
            @options={{this.filters}}
            @value={{this.filter}}
            @onValueChange={{this.pickFilter}}
            @wrap={{true}}
          />
        </div>
        <div class='grid'>
          {{#each this.products key='id' as |prod|}}
            <article class='product'>
              <a
                class='product-art'
                href={{prod.href}}
                aria-label={{prod.name}}
              ><img src={{prod.img}} alt='' /></a>
              <div class='product-row'><a
                  class='product-name'
                  href={{prod.href}}
                >{{prod.name}}</a><span
                  class='product-price'
                >{{prod.price}}</span></div>
              <p class='product-sum'>{{prod.summary}}</p>
              <div class='product-meta'>
                {{#each prod.dots as |swatch|}}<span
                    class='dot'
                    style={{swatch.style}}
                    title={{swatch.label}}
                  ></span>{{/each}}
                <span class='muted'>{{prod.tag}} · {{prod.sizes}}</span>
              </div>
            </article>
          {{/each}}
        </div>
      </section>

      <section class='wrap block'>
        <h2>Make it yours, three ways.</h2>
        <div class='ways'>
          <div class='way'><h3>Tweak the details</h3><p>Wording, size, colors,
              frame and mounting. Every choice stays inside ADA rules, so you
              can’t order a sign that fails inspection.</p></div>
          <div class='way'><h3>Just describe it</h3><p>“Two lines, our navy, a
              thin band across the top.” Our designer redraws the sign, and you
              approve the proof.</p></div>
          <div class='way'><h3>Add your brand</h3><p>Type your website once. We
              pick up your logo and colors, and every sign in your order can
              wear them.</p><a class='way-link' href={{this.brandKitHref}}>{{if
                this.kit
                'Manage brands'
                'Set up your brand'
              }}</a></div>
        </div>
      </section>

      <section id='teams' class='teams'>
        <div class='wrap teams-row'>
          <div class='teams-copy'>
            <p class='eyebrow light'>For office managers</p>
            <h2>Sign the whole floor in one order.</h2>
            <p>Start with one sign, then complete the set: the matching room
              numbers, restrooms and exits in the same colors, each one tap to
              add. Share the proof with facilities and reorder the set any time.</p>
            <Button
              class='invert'
              @appearance='accent'
              @size='xl'
              @shape='pill'
              @href={{this.styleUrl 'room-number'}}
            >Start a set</Button>
            <a class='way-link' href={{this.teamOrderHref}}>Or paste your room
              list</a>
          </div>
          <div class='suite' aria-hidden='true'>
            {{#each this.floor as |floorSign|}}<span class='suite-sign'><img
                  src={{floorSign.img}}
                  alt=''
                /></span>{{/each}}
          </div>
        </div>
      </section>

      <footer class='foot'>
        <div class='wrap foot-row'>
          <span class='brand-word'><Logo
              class='foot-mark'
              @src={{TACTILE_MARK}}
              @name='Tactile'
              @variant='mark'
              @decorative={{true}}
            />Tactile</span>
          <span class='muted'>Made to order, 3D-printed in matte PLA.</span>
        </div>
      </footer>
    </div>
    <style scoped>
      .store {
        --display: 'Bricolage Grotesque', 'Inter', system-ui, sans-serif;
        container-type: inline-size;
        min-height: 100%;
        background: var(--background);
        color: var(--foreground);
        font-family: var(--font-sans, 'Inter', system-ui, sans-serif);
      }
      .wrap {
        max-width: 80rem;
        margin: 0 auto;
        padding-inline: 1.5rem;
        box-sizing: border-box;
      }
      /* the page's own links; Pret UI Buttons render <a> too, so never a bare a rule */
      .hero-sign,
      .aisle,
      .product-art,
      .product-name {
        color: inherit;
      }
      .muted {
        color: var(--muted-foreground);
        font-size: 0.875rem;
      }
      .promo {
        background: var(--foreground);
        color: var(--background);
        font-size: 0.8125rem;
        padding: 0.625rem 1.5rem;
        text-align: center;
      }
      .promo a {
        color: inherit;
        text-decoration-line: underline;
        text-underline-offset: 0.1875rem;
      }
      /* the page's own links and buttons; Pret UI controls bring their own ring */
      .promo a:focus-visible,
      .hero-sign:focus-visible,
      .aisle:focus-visible,
      .aisle-note a:focus-visible,
      .product-art:focus-visible,
      .product-name:focus-visible,
      .way-link:focus-visible {
        outline: 2px solid var(--ring);
        outline-offset: 2px;
      }
      /* inverted bands: --ring sits under 3:1 on them, so the ring takes the band's text color */
      .promo a:focus-visible,
      .teams .way-link:focus-visible {
        outline-color: var(--background);
      }
      /* the header and the aisle bar read as one bar: no line or shadow between them, one shadow under the pair once stuck */
      .store {
        --shop-header-rule: none;
        --shop-header-shadow: none;
      }
      .store[data-header-stuck] .aisle-bar {
        box-shadow: var(--boxel-box-shadow);
      }
      @media (prefers-reduced-motion: no-preference) {
        .aisle-bar {
          transition: box-shadow 320ms cubic-bezier(0.2, 0, 0, 1);
        }
      }
      .aisle-bar {
        position: sticky;
        top: var(--shop-header-h, 0rem);
        z-index: 2;
        background: var(--muted);
        border-bottom: 1px solid var(--border);
        /* starts where the header's logo does: same inline padding as the header */
        padding: 0 var(--boxel-sp-xl);
      }
      /* one row that scrolls sideways; the fade marks more tabs past the edge */
      .aisle-tabs {
        overflow-x: auto;
        scrollbar-width: none;
        scroll-snap-type: x proximity;
        mask-image: linear-gradient(
          to right,
          var(--foreground) calc(100% - 1.5rem),
          transparent
        );
      }
      .aisle-tabs :deep([role='tablist']) {
        inline-size: max-content;
        min-inline-size: 100%;
        /* the last tab clears the edge fade once scrolled to the end */
        padding-inline-end: 1.5rem;
      }
      .aisle-tabs::-webkit-scrollbar {
        display: none;
      }
      .aisle-tabs :deep([role='tab']) {
        flex: none;
        white-space: nowrap;
        scroll-snap-align: start;
        font-size: var(--boxel-font-size-sm);
      }
      .aisle-tabs :deep([role='tab']:focus-visible) {
        outline: 2px solid var(--ring);
        outline-offset: -2px;
      }
      @container (max-width: 56rem) {
        .aisle-bar {
          padding-inline: var(--boxel-sp);
        }
      }
      /* sections land below the sticky aisle bar */
      .block {
        scroll-margin-top: 4rem;
      }
      /* the dark teams band: a light fill on dark through Button's own knobs */
      .invert {
        --pretui-button-bg: var(--background);
        --pretui-button-fg: var(--foreground);
        /* --ring sits under 3:1 on the dark band; the ring takes the band's text color, as the page's own links do */
        --ring: var(--background);
      }
      .hero {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 3rem;
        padding-block: 3.5rem 2.5rem;
      }
      .hero-copy {
        flex: 1 1 28.75rem;
        display: flex;
        flex-direction: column;
        gap: 1.5rem;
      }
      .eyebrow {
        font-size: 0.875rem;
        font-weight: 600;
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--info);
      }
      .eyebrow.light {
        color: var(--background);
      }
      h1 {
        font-family: var(--display);
        font-weight: 800;
        font-size: clamp(2.75rem, 6.5cqi, 4.75rem);
        line-height: 0.98;
        letter-spacing: -0.035em;
      }
      .lede {
        max-width: 30rem;
        font-size: 1.1875rem;
        line-height: 1.5;
        color: var(--muted-foreground);
      }
      .actions {
        display: flex;
        flex-wrap: wrap;
        gap: 0.75rem;
      }
      .checks {
        display: flex;
        flex-wrap: wrap;
        gap: 0.5rem 1.375rem;
        margin: 0;
        padding: 0;
        list-style: none;
        font-size: 0.875rem;
        font-weight: 500;
      }
      .checks li {
        display: flex;
        align-items: center;
        gap: 0.5rem;
      }
      .checks :where(svg) {
        color: var(--info);
      }
      .hero-art {
        flex: 1 1 26.25rem;
        min-height: 26.25rem;
        position: relative;
        border-radius: 1.75rem;
        background: var(--muted);
      }
      /* product color: drop shadows under sign photos stay the same in light and dark */
      .hero-sign {
        position: absolute;
        filter: drop-shadow(
          0 22px 28px color-mix(in srgb, black 22%, transparent)
        );
      }
      .hero-sign img {
        display: block;
        width: 100%;
      }
      .hero-room-name {
        left: 7%;
        top: 14%;
        width: 44%;
        transform: rotate(-2deg);
      }
      .hero-restroom-women {
        right: 7%;
        top: 8%;
        width: 26%;
      }
      .hero-desk-nameplate {
        left: 10%;
        bottom: 9%;
        width: 50%;
      }
      .block {
        padding-block: 2.5rem;
      }
      .block h2,
      .band h2,
      .teams h2 {
        margin: 0 0 1.25rem;
        font-family: var(--display);
        font-weight: 700;
        font-size: 2.125rem;
        letter-spacing: -0.02em;
      }
      .aisles {
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(13.75rem, 1fr));
        gap: 1rem;
      }
      .aisle {
        display: flex;
        flex-direction: column;
        gap: 0.625rem;
        padding: 1rem;
        border: 1.5px solid var(--border);
        border-radius: 1.25rem;
        text-decoration: none;
      }
      .aisle:hover {
        border-color: var(--foreground);
      }
      .aisle-lede,
      .aisle-note {
        margin: 0 0 1.25rem;
        max-width: 40rem;
        color: var(--muted-foreground);
      }
      .aisle-note {
        margin-top: 1.5rem;
      }
      .aisle-note a {
        color: var(--foreground);
        text-decoration: underline;
      }
      .shelf-h {
        margin: 1.75rem 0 0.75rem;
        font-family: var(--display);
        font-size: 1.25rem;
      }
      .tiles {
        list-style: none;
        margin: 1rem 0 0;
        padding: 0;
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(13.75rem, 1fr));
        gap: 1rem;
      }
      .tiles-lobby {
        grid-template-columns: repeat(auto-fill, minmax(17.5rem, 1fr));
      }
      .aisle-art {
        display: grid;
        place-items: center;
        height: 10.625rem;
        border-radius: 0.875rem;
        background: var(--muted);
      }
      .aisle-art img {
        max-width: 62%;
        max-height: 8.75rem;
        filter: drop-shadow(
          0 12px 16px color-mix(in srgb, black 20%, transparent)
        );
      }
      .aisle-name {
        font-family: var(--display);
        font-weight: 700;
        font-size: 1.25rem;
      }
      .aisle-blurb {
        font-size: 0.875rem;
        line-height: 1.5;
        color: var(--muted-foreground);
      }
      .aisle-cta {
        margin-top: auto;
        font-size: 0.875rem;
        font-weight: 600;
      }
      .band {
        background: var(--muted);
        padding-block: 3rem;
      }
      .band p {
        margin: 0 0 1.5rem;
        max-width: 40rem;
        color: var(--muted-foreground);
        line-height: 1.5;
      }
      .colorways {
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(8.125rem, 1fr));
        gap: 0.75rem;
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .colorways li {
        display: grid;
        gap: 0.375rem;
      }
      .chip {
        height: 4.375rem;
        border-radius: 0.875rem;
        display: flex;
        align-items: flex-end;
        justify-content: flex-end;
        padding: 0.625rem;
        box-sizing: border-box;
        box-shadow: inset 0 0 0 1px var(--border);
      }
      .chip-dot {
        width: 1.25rem;
        height: 1.25rem;
        border-radius: 62.4375rem;
        box-shadow: 0 0 0 1px var(--border);
      }
      .chip-name {
        font-size: 0.8125rem;
        font-weight: 600;
      }
      .scale {
        display: flex;
        justify-content: space-between;
        margin-top: 0.875rem;
        font-size: 0.75rem;
        font-weight: 600;
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      .cat-head {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        align-items: baseline;
        gap: 0.75rem;
      }
      .grid {
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(16.25rem, 1fr));
        gap: 1.75rem 1.25rem;
        margin-top: 0.5rem;
      }
      .product {
        display: flex;
        flex-direction: column;
        gap: 0.625rem;
      }
      .product-art {
        display: grid;
        place-items: center;
        aspect-ratio: 1;
        border-radius: 1.25rem;
        background: var(--muted);
      }
      .product-art img {
        max-width: 72%;
        max-height: 76%;
        filter: drop-shadow(
          0 14px 18px color-mix(in srgb, black 20%, transparent)
        );
        transition: transform 160ms ease;
      }
      .product-art:hover img {
        transform: translateY(-0.25rem);
      }
      .product-row {
        display: flex;
        justify-content: space-between;
        gap: 0.75rem;
        align-items: baseline;
      }
      .product-name {
        font-weight: 600;
        font-size: 1rem;
        text-decoration: none;
      }
      .product-price {
        font-size: 0.875rem;
        color: var(--muted-foreground);
        white-space: nowrap;
      }
      .product-sum {
        font-size: 0.875rem;
        line-height: 1.45;
        color: var(--muted-foreground);
      }
      .product-meta {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 0.375rem;
      }
      .dot {
        width: 1rem;
        height: 1rem;
        border-radius: 62.4375rem;
        box-shadow: inset 0 0 0 1px var(--border);
      }
      .ways {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(15rem, 1fr));
        gap: 1rem;
      }
      .way {
        padding: 1.5rem;
        border-radius: 1.25rem;
        background: var(--muted);
      }
      .way h3 {
        margin: 0 0 0.5rem;
        font-family: var(--display);
        font-size: 1.375rem;
      }
      .way p {
        line-height: 1.5;
        color: var(--muted-foreground);
      }
      .way-link {
        display: inline-block;
        margin-top: var(--boxel-sp-sm);
        font-weight: 600;
        color: inherit;
        text-decoration-line: underline;
        text-underline-offset: 0.1875rem;
      }
      .teams {
        margin-top: 0;
        padding-block: 3.5rem;
        background: var(--foreground);
        color: var(--background);
      }
      .teams-row {
        display: flex;
        flex-wrap: wrap;
        gap: 2.5rem;
        align-items: center;
      }
      .teams-copy {
        flex: 1 1 23.75rem;
        display: flex;
        flex-direction: column;
        gap: 1rem;
        align-items: flex-start;
      }
      .teams h2 {
        font-size: 2.75rem;
        line-height: 1.02;
      }
      .teams p {
        line-height: 1.55;
        opacity: 0.85;
        max-width: 34rem;
      }
      .suite {
        flex: 1 1 23.75rem;
        display: grid;
        grid-template-columns: repeat(4, 1fr);
        gap: 0.875rem;
        align-items: center;
        justify-items: center;
      }
      .suite-sign img {
        max-width: 100%;
        max-height: 6.875rem;
        display: block;
      }
      .foot {
        border-top: 1px solid var(--border);
        padding-block: 1.75rem;
      }
      .foot-row {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        gap: 0.75rem;
        align-items: center;
      }
      .brand-word {
        display: inline-flex;
        align-items: center;
        gap: var(--boxel-sp-2xs);
        font-family: var(--display);
        font-weight: 800;
        font-size: 1.375rem;
      }
      .foot-mark {
        --pretui-logo-h: 1.75rem;
      }
      @container (max-width: 40rem) {
        .hero-art {
          min-height: 18.75rem;
        }
      }
    </style>
  </template>
}

class ShopHead extends ShareHead {
  get title() {
    return 'Tactile · Signs your office will actually like';
  }
  // the shop is the site's front door: share the root, not the card's path
  get url() {
    return this.base;
  }
}

export class TactileShop extends CardDef {
  static displayName = 'Tactile Shop';
  static icon = StoreIcon;
  // a shop is a page, not a document: the host gives it the full width
  static prefersWideFormat = true;

  @field name = contains(StringField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: TactileShop) {
      return this.name ?? 'Tactile';
    },
  });

  static isolated = Storefront;
  static head = ShopHead;
}
