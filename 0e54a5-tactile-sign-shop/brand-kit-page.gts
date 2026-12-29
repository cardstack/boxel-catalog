import { CardDef, Component, contains, field } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { htmlSafe } from '@ember/template';
import { realmURL } from '@cardstack/runtime-common';
import PaletteIcon from '@cardstack/boxel-icons/palette';
import { Button } from '@cardstack/pretui/components/button';
import { FileTrigger } from '@cardstack/pretui/components/file-trigger';
import { ColorMatchNote } from './ada/brand-offer';
import { Field } from '@cardstack/pretui/components/field';
import { Input as TextInput } from '@cardstack/pretui/components/input';
import { Callout } from '@cardstack/pretui/components/callout';
import { Accordion } from '@cardstack/pretui/components/accordion';
import { RadioCard } from '@cardstack/pretui/components/radio-card';
import { Swatch } from '@cardstack/pretui/components/swatch';
import { Dropzone } from '@cardstack/pretui/components/dropzone';
import { Affix } from '@cardstack/pretui/components/affix';
import { SegmentedControl } from '@cardstack/pretui/components/segmented-control';
import { LoadFonts } from './ada/fonts';
import { DocumentScroll } from './ada/document-scroll';
import { signSvg, svgUri } from './ada/sign-art';
import { cart } from './ada/cart';
import { ShopHeader } from './ada/shop-header';
import { isShopOwner } from './ada/owner';
import { pageHref } from './ada/routes';
import { PageIntro } from './ada/page-intro';
import {
  brands,
  brandPalette,
  colorName,
  lookupBrand,
  syncBrands,
  type BrandKit as Kit,
} from './ada/brand-lookup';
import { signContrast, CONTRAST_MIN, logoInk } from './ada/rules';
import { shape, loadEngine, FILAMENT_LIST } from './ada/brand-add';
import { Chip } from '@cardstack/pretui/components/chip';
import { Checkbox } from '@cardstack/pretui/components/checkbox';
import { Item } from '@cardstack/pretui/components/item';
import { SwatchChip } from '@cardstack/pretui/components/swatch-chip';
import { fn } from '@ember/helper';
import { scheduleOnce } from '@ember/runloop';
import { ShareHead } from './ada/share-head';
import { APP_ROOT } from './ada/realm-root';
import type Owner from '@ember/owner';

// Preview plates: Graphite until a brand is read, then the brand's own colors.
// product colors: the preview signs are printed plastic, same in light and dark
const PLATES = [
  { lines: ['Wellness Room'], w: 8, h: 6 },
  { lines: ['204'], w: 6, h: 6 },
  { lines: ['Exit'], w: 8, h: 4 },
];
const GRAPHITE = { bg: '#24272D', ink: '#F3F2EE' };
// the logo, when there is one, sits on every sample sign as the print layout would put it
const plates = (colors: { bg: string; ink: string }, logo?: string) =>
  PLATES.map((p) => ({
    ...p,
    img: svgUri(signSvg({ ...p, ...colors, logo })),
  }));
const focusRow = (id: string) =>
  (
    document.querySelector(
      `[data-brand-remove='${CSS.escape(id)}']`,
    ) as HTMLElement | null
  )?.focus();
const focusUndo = () =>
  (document.querySelector('[data-brand-undo]') as HTMLElement | null)?.focus();
// Edit moves the brand into the steps above: focus goes to its name
const focusName = () => {
  let input = document.querySelector(
    '[data-brand-name] input',
  ) as HTMLElement | null;
  input?.scrollIntoView({ block: 'center' });
  input?.focus();
};

const VIEWS = [
  { value: 'before', label: 'Before' },
  { value: 'brand', label: 'In your brand' },
];

class BrandKitPage extends Component<typeof BrandKit> {
  shop = cart.load();
  @tracked website = '';
  setWebsite = (value: string) => (this.website = value);
  views = VIEWS;
  @tracked view = 'before';
  setView = (value: string) => (this.view = value);
  @tracked finding = false;
  @tracked findError = '';
  @tracked foundNote = '';
  // the brand a lookup found, not on the list until the shopper adds it
  @tracked found: Kit | null = null;
  @tracked picked = '';
  @tracked logoSvg = '';
  @tracked logoBusy = false;
  @tracked logoError = '';
  // the uploaded file's name, shown beside the traced logo
  @tracked logoName = '';
  @tracked adding = false;
  // the brand just added: the action becomes "Use it on a sign"
  @tracked justAdded = false;
  @tracked allFilaments = false;
  // the brand just taken off the list, for Undo
  @tracked lastRemoved: { id: string; name: string; wasUsed: boolean } | null =
    null;
  // the name it is saved under, and whether new signs start in it (off until ticked)
  @tracked saveName = '';
  @tracked useNew = false;
  setSaveName = (value: string) => (this.saveName = value);
  setUseNew = (on: boolean) => (this.useNew = on);
  // the saved brand being edited: Save puts a new record in its place
  @tracked editingId = '';

  // The same lookup the sign page runs. What it finds is shown here first; Add puts it on the list.
  find = async () => {
    let website = this.website.trim();
    if (this.finding) return;
    this.findError = '';
    this.foundNote = '';
    if (!website) {
      this.findError = 'Type your website address first, for example acme.com.';
      return;
    }
    this.finding = true;
    try {
      this.found = await lookupBrand(website);
      this.saveName = this.found.name;
      this.useNew = false;
      this.editingId = '';
      this.picked = '';
      this.logoSvg = '';
      this.logoError = '';
      this.justAdded = false;
      this.allFilaments = false;
      this.view = 'brand';
    } catch (e: any) {
      this.findError = String(e?.message ?? e);
    } finally {
      this.finding = false;
    }
  };
  prevent = (event: Event) => {
    event.preventDefault();
    this.find();
  };
  pick = (hex: string) => (this.picked = hex);
  uploadLogo = async (files: File[]) => {
    let file = files[0];
    if (!file) return;
    this.logoBusy = true;
    this.logoError = '';
    try {
      this.logoSvg = (await (await loadEngine()).traceLogo(file)).svg;
      this.logoName = file.name;
    } catch (e: any) {
      this.logoError = String(e?.message ?? e);
    } finally {
      this.logoBusy = false;
    }
  };
  removeLogo = () => {
    this.logoSvg = '';
    this.logoName = '';
    this.logoError = '';
  };
  rejectLogo = (rejected: { reason?: string }[]) =>
    (this.logoError =
      rejected[0]?.reason ?? 'That file can’t be used as a logo.');
  // the traced logo in the brand's logo color, as the sample signs and the preview show it
  get logoInBrand() {
    let p = this.draft?.palette;
    // the print file's rule: the brand's logo color when it reads on the plate (3:1), else the letters' color
    let ink = p
      ? logoInk({
          logoColor: p.logoColor,
          inlayColor: p.inlayColor,
          backingColor: p.backingColor,
          raisedColor: p.raisedColor,
        })
      : '#121417';
    return this.logoSvg
      ? this.logoSvg.replace('<path ', `<path fill="${ink}" `)
      : '';
  }
  get logoPreview() {
    return this.logoInBrand ? htmlSafe(this.logoInBrand) : null;
  }
  toggleAllFilaments = () => (this.allFilaments = !this.allFilaments);

  // ---- step 2: the sign color ----
  get colorCards() {
    return (this.draft?.colors ?? []).map((c) => ({
      value: c.hex,
      title: c.name,
      description: `${c.label} · ${c.letters}`,
    }));
  }
  get pickedHex() {
    return this.draft?.palette.brandHex ?? undefined;
  }
  get noColors() {
    return Boolean(this.draft && !this.draft.colors.length);
  }
  get filaments() {
    let at = (this.picked || '').toLowerCase();
    return FILAMENT_LIST.map((f) => ({
      ...f,
      selected: f.hex.toLowerCase() === at,
    }));
  }
  get showFilaments() {
    return this.noColors || this.allFilaments;
  }
  get colorIssue() {
    return this.noColors && !this.picked;
  }
  get readyToAdd() {
    return Boolean(this.draft && !(this.noColors && !this.picked));
  }

  // ---- the check beside the action ----
  get checks() {
    let p = this.draft!.palette;
    let score = signContrast(p.backingColor, p.raisedColor);
    return [
      {
        ok: p.passes,
        name: `${colorName(p.raisedColor)} letters on ${colorName(p.backingColor)}: ${Math.round(score * 100)}% contrast, our minimum is ${Math.round(CONTRAST_MIN * 100)}%`,
      },
      {
        ok: true,
        name: 'Both are colors we print with, so the sign matches what you see',
      },
    ];
  }
  get verdict() {
    if (!this.readyToAdd) return 'Pick a sign color first';
    return this.draft!.palette.passes
      ? 'Easy to read on a sign'
      : 'Hard to read on a sign';
  }
  get initial() {
    return (this.draft?.name ?? '?').charAt(0).toUpperCase();
  }
  // a color card's sample: the letter color on the sign color (printed plastic, so the values are product colors)
  chipStyle = (hex: string) => {
    let p = brandPalette(this.draft?.colors ?? {}, hex);
    return htmlSafe(`background: ${p.backingColor}; color: ${p.raisedColor}`);
  };
  // every step starts open; the shopper may fold one away
  @tracked closedSteps: string[] = [];
  stepOpen = (step: string) => !this.closedSteps.includes(step);
  toggleStep = (step: string) => {
    this.closedSteps = this.stepOpen(step)
      ? [...this.closedSteps, step]
      : this.closedSteps.filter((x) => x !== step);
  };
  get summary() {
    let d = this.draft;
    if (!d) return [];
    return [
      d.website,
      `Signs: ${d.palette.plateName}`,
      `Letters: ${colorName(d.palette.raisedColor)}`,
      this.logoSvg ? 'Logo: flat, in the brand color' : 'No logo',
    ];
  }
  // each step's value, beside its title
  get siteValue() {
    return this.draft?.website ?? '';
  }
  get colorValue() {
    return this.readyToAdd ? this.draft!.palette.plateName : '';
  }
  get notReady() {
    return !this.readyToAdd;
  }
  get showMine() {
    return this.myBrands.length > 0 || Boolean(this.lastRemoved);
  }
  get dockShown() {
    return Boolean(this.draft) || this.justAdded;
  }
  one = (n: number) => n === 1;
  get logoValue() {
    return this.logoSvg ? 'Added' : 'Optional';
  }
  // Saves the brand. Nothing changes on any sign until "Use on new signs" is
  // ticked, or the shopper picks it on a sign.
  add = async () => {
    let kit = this.found;
    if (!kit || this.adding) return;
    this.adding = true;
    try {
      let name = this.saveName.trim() || kit.name;
      let replacing = this.editingId;
      let saved = await brands.add(
        {
          ...kit,
          name,
          picked: this.draft?.palette.brandHex ?? undefined,
          logoSvg: this.logoSvg || undefined,
        },
        this.useNew,
      );
      // records never change: the edited brand leaves the list for its new record (signs keep their own copy)
      if (replacing) brands.remove(replacing);
      this.found = null;
      this.editingId = '';
      this.justAdded = true;
      this.website = '';
      this.foundNote = this.useNew
        ? `Saved ${saved.name}. New signs start in it.`
        : `Saved ${saved.name}. It goes on a sign only when you pick it there, or tick Use on new signs.`;
    } finally {
      this.adding = false;
    }
  };
  setUse = (id: string, on: boolean) => {
    brands.setUse(on ? id : '');
    this.lastRemoved = null;
  };
  edit = (kit: Kit) => {
    this.found = { ...kit };
    this.saveName = kit.name;
    this.useNew = brands.useId === kit.id;
    this.editingId = kit.id ?? '';
    this.picked = kit.picked ?? '';
    this.logoSvg = kit.logoSvg ?? '';
    this.logoName = '';
    this.logoError = '';
    this.website = kit.website;
    this.justAdded = false;
    this.foundNote = '';
    this.view = 'brand';
    this.closedSteps = [];
    // eslint-disable-next-line ember/no-runloop -- focus moves once the re-render lands
    scheduleOnce('afterRender', null, focusName);
  };
  cancelEdit = () => {
    this.found = null;
    this.editingId = '';
    this.website = '';
  };
  remove = (kit: Kit) => {
    let wasUsed = brands.useId === kit.id;
    brands.remove(kit.id!);
    if (this.editingId === kit.id) this.cancelEdit();
    this.lastRemoved = { id: kit.id!, name: kit.name, wasUsed };
    // the row's button is gone: keep keyboard focus on Undo instead of the page top
    // eslint-disable-next-line ember/no-runloop -- focus moves once the re-render lands
    scheduleOnce('afterRender', null, focusUndo);
  };
  undoRemove = () => {
    let r = this.lastRemoved;
    if (r) brands.restore(r.id, r.wasUsed);
    this.lastRemoved = null;
    // Undo is gone too: focus lands on the restored row
    // eslint-disable-next-line ember/no-runloop -- focus moves once the re-render lands
    if (r) scheduleOnce('afterRender', null, focusRow, r.id);
  };

  // the shop owner (may edit this card) sees the owner view, never a shopper's cart
  get owner() {
    return isShopOwner(this.args.model, this.args.context);
  }
  // the found brand, with the shopper's sign-color pick
  get draft() {
    return this.found ? shape(this.found, this.picked || undefined) : null;
  }
  // the shopper's brands, newest first (none for the owner)
  get myBrands() {
    if (this.owner) return [];
    // the list first: it loads the store, the tick included
    let list = brands.list;
    let useId = brands.useId;
    return list.map((k) => ({
      ...shape(k),
      kit: k,
      usedOnNew: k.id === useId,
    }));
  }
  // the three sample signs, in Graphite, the found brand or the brand new signs use (else the newest)
  get preview() {
    let mine = brands.useOnNew ?? brands.list[0];
    let kit = this.draft ?? (mine ? shape(mine) : null);
    let p = this.view === 'brand' ? kit?.palette : null;
    return plates(
      p ? { bg: p.backingColor, ink: p.raisedColor } : GRAPHITE,
      p && this.found ? this.logoInBrand || undefined : undefined,
    );
  }
  get hasBrand() {
    return Boolean(this.draft || this.myBrands.length);
  }
  constructor(owner: Owner, args: any) {
    super(owner, args);
    // signed in: the account's brands join this browser's
    if (!this.owner) syncBrands();
  }

  get realm(): string {
    return (this.args.model as any)[realmURL]?.href ?? APP_ROOT;
  }
  get shopHref() {
    return pageHref(this.realm, 'shop');
  }

  <template>
    <div class='kit' {{LoadFonts}} {{DocumentScroll}}>
      <ShopHeader
        @realm={{this.realm}}
        @current='brand'
        @owner={{this.owner}}
      />

      <main class='body'>
        <PageIntro
          @title='Your brand, on every sign'
          @lede='Three steps. We read your colors, you pick the one for the sign, and every sign can use it.'
        />

        <div class='cols'>
          <section
            class='preview'
            aria-labelledby='kit-preview'
            data-kit-empty={{if this.hasBrand 'false' 'true'}}
          >
            <h2 id='kit-preview' class='visually-hidden'>Your signs, in your
              brand</h2>
            <div class='signs'>
              {{#if this.hasBrand}}
                <SegmentedControl
                  @label='Show signs'
                  @options={{this.views}}
                  @value={{this.view}}
                  @onValueChange={{this.setView}}
                />
              {{/if}}
              <ul class='set'>
                {{#each this.preview as |s|}}
                  <li><img src={{s.img}} alt='{{s.lines}} sign' /></li>
                {{/each}}
              </ul>
            </div>
            {{#if this.draft}}
              <ul class='summary' aria-label='Your brand'>
                {{#each this.summary as |t|}}<li><Chip
                      @label={{t}}
                    /></li>{{/each}}
              </ul>
              <div class='verdict-card'>
                <Callout
                  @tone={{if
                    this.readyToAdd
                    (if this.draft.palette.passes 'success' 'danger')
                    'danger'
                  }}
                  @title={{this.verdict}}
                />
                <ul class='check-list' aria-label='Lettering check'>
                  {{#each this.checks as |c|}}
                    <li data-ok={{if c.ok 'true' 'false'}}><span
                        class='check-mark'
                        aria-hidden='true'
                      >{{if c.ok '✓' '✕'}}</span><span
                        class='visually-hidden'
                      >{{if c.ok 'Passed:' 'Failed:'}}</span>
                      {{c.name}}</li>
                  {{/each}}
                </ul>
                <div class='verdict-foot'>
                  <div data-brand-name>
                    <Field
                      @label='Brand name'
                      @reserveMessage={{false}}
                      as |id|
                    >
                      <TextInput
                        @controlId={{id}}
                        @value={{this.saveName}}
                        @onInput={{this.setSaveName}}
                        autocomplete='organization'
                      />
                    </Field>
                  </div>
                  <Checkbox
                    @label='Use on new signs'
                    @checked={{this.useNew}}
                    @onCheckedChange={{this.setUseNew}}
                  />
                  <p class='muted small'>Off: the brand goes on a sign only when
                    you pick it there. Signs already in your cart don’t change.</p>
                  <div class='row'>
                    <Button
                      @appearance='accent'
                      @disabled={{this.notReady}}
                      @busy={{this.adding}}
                      @busyLabel='Saving'
                      {{on 'click' this.add}}
                    >Save this brand</Button>
                    {{#if this.editingId}}<Button
                        @appearance='outlined'
                        {{on 'click' this.cancelEdit}}
                      >Cancel</Button>{{/if}}
                  </div>
                </div>
              </div>
            {{else}}
              <p class='muted'>{{if
                  this.hasBrand
                  'Example signs. Compare them before and in your brand’s colors.'
                  'Example signs. Enter your website and we’ll show them in your brand’s colors.'
                }}</p>
            {{/if}}
            <p class='muted' role='status'>{{this.foundNote}}</p>
            {{#if this.justAdded}}
              <div class='row'>
                <Button @appearance='accent' @href={{this.shopHref}}>Use it on a
                  sign</Button>
              </div>
            {{/if}}
          </section>

          {{! phone: the signs stay in view while the steps scroll }}
          <Affix
            class='mini'
            @position='top'
            @offset='var(--shop-header-h, 0px)'
          >
            <div class='mini-bar'>
              {{#each this.preview as |s i|}}{{#unless i}}<img
                    class='mini-thumb'
                    src={{s.img}}
                    alt=''
                  />{{/unless}}{{/each}}
              <span class='mini-text'><span class='strong'>{{if
                    this.readyToAdd
                    this.draft.name
                    'Your signs'
                  }}</span><span class='muted'>{{if
                    this.readyToAdd
                    this.colorValue
                    'Example colors until you add your website'
                  }}</span></span>
            </div>
          </Affix>

          <section class='controls' aria-labelledby='kit-steps'>
            <h2 id='kit-steps' class='visually-hidden'>Add a brand</h2>
            <Accordion @displayContainer={{true}} as |A|>
              <A.Item
                @id='kit-step-site'
                @isOpen={{this.stepOpen 'site'}}
                @onClick={{fn this.toggleStep 'site'}}
              >
                <:title><span class='step-head'><span
                      class='step-n'
                      aria-hidden='true'
                    >1</span><span class='step-name'>Your website</span><span
                      class='step-value'
                    >{{this.siteValue}}</span></span></:title>
                <:content>
                  <div class='step'>
                    <form
                      class='find'
                      novalidate
                      aria-label='Find your brand'
                      {{on 'submit' this.prevent}}
                    >
                      <Field
                        @label='Website address'
                        @hint='For example acme.com'
                        @error={{this.findError}}
                        @reserveMessage={{false}}
                        as |id msg|
                      >
                        <div class='find-row'>
                          <TextInput
                            @controlId={{id}}
                            @value={{this.website}}
                            @onInput={{this.setWebsite}}
                            autocomplete='url'
                            inputmode='url'
                            aria-describedby={{msg}}
                            aria-invalid={{if this.findError 'true'}}
                          />
                          <Button
                            @appearance={{if this.draft 'outlined' 'accent'}}
                            @busy={{this.finding}}
                            @busyLabel='Reading your site'
                            {{on 'click' this.find}}
                          >{{if
                              this.draft
                              'Find again'
                              'Find my brand'
                            }}</Button>
                        </div>
                      </Field>
                    </form>
                    {{#let this.draft as |kit|}}
                      {{#if kit}}
                        <div class='found'>
                          {{#if kit.logo}}
                            <img
                              class='found-mark'
                              src={{kit.logo}}
                              alt={{kit.name}}
                            />
                          {{else}}
                            <span
                              class='found-mark'
                              aria-hidden='true'
                            >{{this.initial}}</span>
                          {{/if}}
                          <div class='stack'>
                            <span class='strong'>{{kit.name}}</span>
                            <span class='muted small'>{{#if
                                kit.colors.length
                              }}We read the name and
                                {{kit.colors.length}}
                                {{if
                                  (this.one kit.colors.length)
                                  'color'
                                  'colors'
                                }}
                                from
                                {{kit.website}}.{{else}}We read the name from
                                {{kit.website}}. It gave no colors.{{/if}}</span>
                          </div>
                        </div>
                      {{/if}}
                    {{/let}}
                  </div>
                </:content>
              </A.Item>
            </Accordion>

            <Accordion @displayContainer={{true}} as |A|>
              <A.Item
                @id='kit-step-color'
                @isOpen={{this.stepOpen 'color'}}
                @onClick={{fn this.toggleStep 'color'}}
              >
                <:title><span class='step-head'><span
                      class='step-n'
                      aria-hidden='true'
                    >2</span><span class='step-name'>Sign color</span>{{#if
                      this.colorIssue
                    }}<Chip @tone='danger' @label='1 to fix' />{{/if}}<span
                      class='step-value'
                    >{{this.colorValue}}</span></span></:title>
                <:content>
                  <div class='step'>
                    {{#if this.draft}}
                      {{#if this.noColors}}
                        <Callout
                          @tone='danger'
                          @title='No colors came back from {{this.draft.website}}'
                        >
                          <:default>Pick the sign color from the colors we print
                            with.</:default>
                        </Callout>
                      {{else}}
                        <p class='muted small'>We print in matte filament, so
                          each color is the nearest one we stock. We pick the
                          letter color for you.</p>
                        <RadioCard
                          @label='Sign color'
                          @options={{this.colorCards}}
                          @value={{this.pickedHex}}
                          @onValueChange={{this.pick}}
                          @orientation='horizontal'
                        >
                          <:media as |option|><span
                              class='letter-chip'
                              style={{this.chipStyle option.value}}
                              aria-hidden='true'
                            >A</span></:media>
                        </RadioCard>
                        <ColorMatchNote
                          @matches={{this.draft.palette.matches}}
                        />
                        <p class='muted small row'>Not your color?
                          <Button
                            @appearance='outlined'
                            @size='s'
                            aria-expanded={{if
                              this.allFilaments
                              'true'
                              'false'
                            }}
                            {{on 'click' this.toggleAllFilaments}}
                          >{{if
                              this.allFilaments
                              'Hide the other colors'
                              'Pick from all 25 colors we print'
                            }}</Button>
                        </p>
                      {{/if}}
                      {{#if this.showFilaments}}
                        <div
                          class='filaments'
                          role='group'
                          aria-label='Colors we print with'
                        >
                          {{#each this.filaments as |f|}}<Swatch
                              @color={{f.hex}}
                              @label={{f.name}}
                              @selected={{f.selected}}
                              @onSelect={{this.pick}}
                            />{{/each}}
                        </div>
                      {{/if}}
                    {{else}}
                      <p class='muted small'>Find your website first. We show
                        its colors here.</p>
                    {{/if}}
                  </div>
                </:content>
              </A.Item>
            </Accordion>

            <Accordion @displayContainer={{true}} as |A|>
              <A.Item
                @id='kit-step-logo'
                @isOpen={{this.stepOpen 'logo'}}
                @onClick={{fn this.toggleStep 'logo'}}
              >
                <:title><span class='step-head'><span
                      class='step-n'
                      aria-hidden='true'
                    >3</span><span class='step-name'>Logo</span><span
                      class='step-value'
                    >{{this.logoValue}}</span></span></:title>
                <:content>
                  <div class='step'>
                    {{#if this.draft}}
                      {{#if this.logoPreview}}
                        {{! a logo is in: one row with it, its file and what to do with it }}
                        <div class='logo-row'>
                          <span
                            class='found-mark logo-traced'
                            role='img'
                            aria-label='Your logo, ready to print'
                          >{{this.logoPreview}}</span>
                          <span class='logo-text'><span class='strong'>{{if
                                this.logoName
                                this.logoName
                                'Your logo'
                              }}</span><span class='muted small'>On the sample
                              signs, printed flat in your brand color.</span></span>
                          <span class='logo-actions'>
                            <FileTrigger
                              @accept='image/svg+xml,image/png,image/jpeg,image/webp'
                              @appearance='outlined'
                              @size='s'
                              @label='Replace'
                              @onSelect={{this.uploadLogo}}
                            />
                            <Button
                              @appearance='outlined'
                              @size='s'
                              {{on 'click' this.removeLogo}}
                            >Remove</Button>
                          </span>
                        </div>
                      {{else}}
                        <Dropzone
                          @accept='image/svg+xml,image/png,image/jpeg,image/webp'
                          @label='Drop your logo here'
                          @hint='SVG, PNG, JPG or WebP. We trace it and print it flat in your brand color.'
                          @browseLabel='Choose a file'
                          @disabled={{this.logoBusy}}
                          @onSelect={{this.uploadLogo}}
                          @onReject={{this.rejectLogo}}
                        />
                      {{/if}}
                      {{#if this.logoBusy}}<p
                          class='muted small'
                          role='status'
                        >Tracing your logo…</p>{{/if}}
                      {{#if this.logoError}}
                        <Callout
                          @tone='warning'
                          @title='We couldn’t use that logo'
                        >{{this.logoError}}</Callout>
                      {{/if}}
                    {{else}}
                      <p class='muted small'>Optional. Find your website first.</p>
                    {{/if}}
                  </div>
                </:content>
              </A.Item>
            </Accordion>

            {{#unless this.owner}}
              {{#if this.showMine}}
                <Accordion @displayContainer={{true}} as |A|>
                  <A.Item
                    @id='kit-mine'
                    @isOpen={{this.stepOpen 'mine'}}
                    @onClick={{fn this.toggleStep 'mine'}}
                  >
                    <:title><span class='step-head'><span class='step-name'>My
                          brands</span><span
                          class='step-value'
                        >{{this.myBrands.length}}</span></span></:title>
                    <:content>
                      <div class='step'>
                        <ul class='brands' aria-label='My brands'>
                          {{#each this.myBrands key='id' as |b|}}
                            <li class='brand-item'>
                              <Item @wrap={{true}}>
                                <:leading><SwatchChip
                                    @color={{b.palette.backingColor}}
                                    @size={{28}}
                                  /></:leading>
                                <:title><span
                                    class='strong'
                                  >{{b.name}}</span></:title>
                                <:description>{{b.palette.plateName}}{{if
                                    b.logoSvg
                                    ' · logo'
                                  }}</:description>
                                <:actions>
                                  <Checkbox
                                    @checked={{b.usedOnNew}}
                                    @onCheckedChange={{fn this.setUse b.id}}
                                  >Use on new signs<span
                                      class='visually-hidden'
                                    > for {{b.name}}</span></Checkbox>
                                  <Button
                                    @size='s'
                                    @appearance='outlined'
                                    aria-label='Edit {{b.name}}'
                                    {{on 'click' (fn this.edit b.kit)}}
                                  >Edit</Button>
                                  <Button
                                    @size='s'
                                    @appearance='outlined'
                                    aria-label='Remove {{b.name}}'
                                    data-brand-remove={{b.id}}
                                    {{on 'click' (fn this.remove b)}}
                                  >Remove</Button>
                                </:actions>
                              </Item>
                            </li>
                          {{/each}}
                        </ul>
                        <p class='muted small'>New signs start in the brand
                          ticked Use on new signs, or in no brand. Each sign can
                          still pick any brand, or No brand. Changing a brand
                          here never changes signs you already made or put in
                          your cart.</p>
                        <div class='row' role='status'>
                          {{#if this.lastRemoved}}
                            <span class='muted'>Removed
                              {{this.lastRemoved.name}}.</span>
                            <Button
                              @size='s'
                              @appearance='outlined'
                              data-brand-undo
                              {{on 'click' this.undoRemove}}
                            >Undo</Button>
                          {{/if}}
                        </div>
                      </div>
                    </:content>
                  </A.Item>
                </Accordion>
              {{/if}}
            {{/unless}}
          </section>

          {{! phone: the action stays at hand }}
          {{#if this.dockShown}}
            <Affix class='dock' @position='bottom'>
              <div class='dock-bar'>
                {{#if this.draft}}
                  <span class='muted small'>{{if
                      this.readyToAdd
                      this.draft.palette.plateName
                      'Pick a sign color first'
                    }}</span>
                  <Button
                    @appearance='accent'
                    @disabled={{this.notReady}}
                    @busy={{this.adding}}
                    @busyLabel='Saving'
                    {{on 'click' this.add}}
                  >Save this brand</Button>
                {{else}}
                  <span class='strong'>Saved</span>
                  <Button @appearance='accent' @href={{this.shopHref}}>Use it on
                    a sign</Button>
                {{/if}}
              </div>
            </Affix>
          {{/if}}
        </div>
      </main>
    </div>

    <style scoped>
      .logo-row {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-sm);
        padding: var(--boxel-sp-sm);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius-lg);
      }
      .logo-text {
        display: flex;
        flex-direction: column;
        flex: 1;
        min-width: 0;
        overflow-wrap: break-word;
      }
      .logo-actions {
        display: flex;
        gap: var(--boxel-sp-xs);
      }
      .kit {
        container-type: inline-size;
        min-height: 100%;
        background: var(--background);
        color: var(--foreground);
        font-family: var(--font-sans);
        font-size: 0.9375rem;
        line-height: 1.55;
      }
      .body {
        max-width: 80rem;
        margin-inline: auto;
        padding: var(--boxel-sp-2xl) var(--boxel-sp-xl);
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-xl);
      }
      .muted {
        color: var(--muted-foreground);
      }
      .small {
        font-size: var(--boxel-font-size-sm);
      }
      .strong {
        font-weight: 600;
      }
      .row {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .stack {
        display: flex;
        flex-direction: column;
        min-width: 0;
        overflow-wrap: break-word;
      }
      .visually-hidden {
        position: absolute;
        width: 1px;
        height: 1px;
        overflow: hidden;
        clip-path: inset(50%);
        white-space: nowrap;
      }
      /* the design: the signs on the left and in view, the steps on the right */
      .cols {
        display: grid;
        grid-template-columns: minmax(0, 1.15fr) minmax(0, 1fr);
        gap: var(--boxel-sp-2xl);
        align-items: start;
      }
      /* only the preview and the steps are columns; the phone bars' own parts take no cell */
      .cols > :not(.controls, .preview, .mini, .dock) {
        display: none;
      }
      .preview {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp);
        min-width: 0;
        position: sticky;
        top: calc(var(--shop-header-h, 0px) + var(--boxel-sp));
        /* a short screen scrolls the column itself, so Add is never cut off (page chrome, so the viewport is the right measure) */
        max-height: calc(
          100dvh - var(--shop-header-h, 0px) - 2 * var(--boxel-sp)
        );
        overflow-y: auto;
      }
      .preview p {
        margin: 0;
      }
      .signs {
        display: flex;
        flex-direction: column;
        align-items: flex-start;
        gap: var(--boxel-sp);
        padding: var(--boxel-sp-lg);
        border-radius: var(--boxel-border-radius-xl);
        background: var(--muted);
      }
      .set {
        list-style: none;
        margin: 0;
        padding: 0;
        display: flex;
        flex-wrap: wrap;
        align-items: flex-end;
        gap: var(--boxel-sp);
      }
      .set img {
        display: block;
        height: 7rem;
        width: auto;
      }
      .summary {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-4xs);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .verdict-card {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-sm);
        padding: var(--boxel-sp);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius-lg);
      }
      .check-list {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-4xs);
        margin: 0;
        padding: 0;
        list-style: none;
        font-size: var(--boxel-font-size-sm);
      }
      .check-list li {
        display: flex;
        gap: var(--boxel-sp-xs);
        align-items: baseline;
      }
      .check-mark {
        color: var(--success-ink);
      }
      [data-ok='false'] .check-mark {
        color: var(--destructive-ink);
        font-weight: 700;
      }
      .verdict-foot {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-sm);
        padding-top: var(--boxel-sp-sm);
        border-top: 1px solid var(--border);
        font-size: var(--boxel-font-size-sm);
      }
      .controls {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-sm);
        min-width: 0;
      }
      .step-head {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
        width: 100%;
        min-width: 0;
      }
      .step-n {
        flex: none;
        display: grid;
        place-items: center;
        width: 1.5rem;
        height: 1.5rem;
        border-radius: var(--boxel-border-radius-pill);
        background: var(--foreground);
        color: var(--background);
        font-size: var(--boxel-font-size-xs);
      }
      .step-value {
        margin-inline-start: auto;
        font-weight: 400;
        font-size: var(--boxel-font-size-sm);
        color: var(--muted-foreground);
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
        min-width: 0;
      }
      /* one rhythm inside every step; the padding keeps the cards' selection rings clear of the clipped panel */
      .step {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp);
        padding: var(--boxel-sp-xs) var(--boxel-sp-5xs) var(--boxel-sp-5xs);
      }
      .step p {
        margin: 0;
      }
      .find-row {
        display: flex;
        width: 100%;
        gap: var(--boxel-sp-xs);
      }
      .find-row > :first-child {
        flex: 1;
        min-width: 0;
      }
      .found {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-sm);
      }
      .found-mark {
        flex: none;
        display: grid;
        place-items: center;
        width: 2.5rem;
        height: 2.5rem;
        object-fit: contain;
        border-radius: var(--boxel-border-radius);
        background: var(--muted);
        font-weight: 700;
      }
      .logo-traced {
        padding: var(--boxel-sp-5xs);
        background: var(--card);
        border: 1px solid var(--border);
      }
      .letter-chip {
        display: grid;
        place-items: center;
        width: 1.75rem;
        height: 1.75rem;
        border-radius: var(--boxel-border-radius-sm);
        font-weight: 700;
        font-size: var(--boxel-font-size-sm);
      }
      .filaments {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xs) var(--boxel-sp);
      }
      .brands {
        list-style: none;
        margin: 0;
        padding: 0;
      }
      /* each row is the container Item wraps its actions under at narrow widths */
      .brand-item {
        container-type: inline-size;
        padding-block: var(--boxel-sp-xs);
      }
      .brand-item + .brand-item {
        border-top: 1px solid var(--border);
      }
      /* phone only: the mini preview on top and the action bar at the bottom */
      .mini,
      .dock {
        display: none;
      }
      .mini-bar,
      .dock-bar {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-sm);
        padding: var(--boxel-sp-xs) var(--boxel-sp);
        background: var(--background);
      }
      .mini-bar {
        border-bottom: 1px solid var(--border);
      }
      .dock-bar {
        justify-content: space-between;
        border-top: 1px solid var(--border);
      }
      .mini-thumb {
        height: 2.75rem;
        width: auto;
      }
      .mini-text {
        display: flex;
        flex-direction: column;
        min-width: 0;
      }
      @container (max-width: 56rem) {
        .cols {
          grid-template-columns: minmax(0, 1fr);
          gap: var(--boxel-sp-lg);
        }
        .body {
          padding: var(--boxel-sp-lg) var(--boxel-sp);
        }
        .preview {
          position: static;
          max-height: none;
          overflow: visible;
        }
        /* no brand yet: the bar above already shows a sample sign, so the phone goes straight to step 1 */
        .preview[data-kit-empty='true'] {
          display: none;
        }
        .set img {
          height: 4.5rem;
        }
        .mini,
        .dock {
          display: block;
          margin-inline: calc(-1 * var(--boxel-sp));
        }
      }
    </style>
  </template>
}

class BrandKitHead extends ShareHead {
  get title() {
    return 'Your brand · Tactile';
  }
}

export class BrandKit extends CardDef {
  static displayName = 'Brand kit';
  static icon = PaletteIcon;
  static prefersWideFormat = true;

  @field name = contains(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: BrandKit) {
      return this.name ?? 'Brand kit';
    },
  });

  static isolated = BrandKitPage;
  static head = BrandKitHead;
}
