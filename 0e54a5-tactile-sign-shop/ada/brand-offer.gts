import type { TemplateOnlyComponent } from '@ember/component/template-only';
import { DrawerHead } from './drawer-head';
import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { scheduleOnce } from '@ember/runloop';
import { Drawer } from '@cardstack/pretui/components/drawer';
import XIcon from '@cardstack/boxel-icons/x';
import { BrandAdd } from './brand-add';
import { on } from '@ember/modifier';
import { htmlSafe } from '@ember/template';
import { concat, uniqueId, fn } from '@ember/helper';
import { Button } from '@cardstack/pretui/components/button';
import { NativeSelect } from '@cardstack/pretui/components/native-select';
import { Switch } from '@cardstack/pretui/components/switch';
import { SwatchChip } from '@cardstack/pretui/components/swatch-chip';
import { Popover } from '@cardstack/pretui/components/popover';
import { Menu } from '@cardstack/pretui/components/menu';
import { IconButton } from '@cardstack/pretui/components/icon-button';
import InfoCircleIcon from '@cardstack/boxel-icons/info-circle';
import { FileTrigger } from '@cardstack/pretui/components/file-trigger';
import { FILAMENTS, filament } from './templates';
import { brands } from './brand-lookup';

// The brand a design wears, on every page that makes one: "Brand: IKEA ▾"
// with the shopper's brands and "No brand". When the shopper picked their own
// colors on a branded design it says so and offers the brand's colors back.
// With no brands yet it points to the brand page. The block slot takes the
// page's extras (the lettering sample).

interface Signature {
  Args: {
    options: { value: string; label: string; name: string }[];
    value: string;
    onPick: (value: string) => void;
    // the brand's name while the design wears one
    brandName?: string;
    // own colors on a branded design: its logo stays
    custom?: boolean;
    // the brand's logo, if it has one (only its presence is read)
    withLogo?: string;
    onBack?: () => void;
    manageHref: string;
  };
  Blocks: { default: [] };
}

// more than "No brand"
const hasBrands = (options: { value: string }[]) => options.length > 1;
// one brand: an on/off switch says it plainly, a list of two would be noise
const oneBrand = (options: { value: string }[]) => options.length === 2;
const isOn = (value: string) => value !== 'none';
const firstName = (options: { name: string }[]) => options[0]?.name ?? '';
const toggleFor =
  (options: { value: string }[], onPick: (value: string) => void) =>
  (on: boolean) =>
    onPick(on ? options[0].value : 'none');

export const BrandPicker: TemplateOnlyComponent<Signature> = <template>
  <div class='picker'>
    {{#if (hasBrands @options)}}
      {{#if (oneBrand @options)}}
        {{#let (uniqueId) as |id|}}
          <div class='switch-row'>
            <Switch
              @controlId={{id}}
              @checked={{isOn @value}}
              @onCheckedChange={{toggleFor @options @onPick}}
            />
            <label for={{id}}>Use {{firstName @options}}</label>
          </div>
        {{/let}}
      {{else}}
        <NativeSelect
          @label='Brand'
          @options={{@options}}
          @value={{@value}}
          @onValueChange={{@onPick}}
          @size='s'
        />
      {{/if}}
      {{#if @custom}}
        <p class='line'>{{@brandName}}{{if @withLogo ' logo'}}
          · custom colors</p>
        <div class='actions'>
          <Button @size='s' @appearance='outlined' {{on 'click' @onBack}}>Back
            to
            {{@brandName}}
            colors</Button>
        </div>
      {{/if}}
      {{yield}}
      <div class='actions'>
        <Button @size='s' @appearance='outlined' @href={{@manageHref}}>My brands</Button>
      </div>
    {{else}}
      <p class='line muted'>Have a brand? Add it once and every sign can use it.</p>
      <div class='actions'>
        <Button @size='s' @appearance='outlined' @href={{@manageHref}}>Add a
          brand</Button>
      </div>
    {{/if}}
  </div>
  <style scoped>
    .picker {
      display: flex;
      flex-direction: column;
      gap: var(--boxel-sp-sm);
      min-width: 0;
    }
    .line {
      overflow-wrap: break-word;
    }
    .muted {
      color: var(--muted-foreground);
    }
    .switch-row {
      display: flex;
      align-items: center;
      gap: var(--boxel-sp-xs);
    }
    .actions {
      display: flex;
      flex-wrap: wrap;
      gap: var(--boxel-sp-xs);
    }
  </style>
</template>;

// What the sign's lettering will be in the brand's colors: the sample "Aa"
// and its filament name, so the shopper sees it before the brand goes on,
// and which of our filaments the brand's own plate color prints in.
export interface ColorMatch {
  brandHex: string;
  filamentHex: string;
  filamentName: string;
}

interface SampleSignature {
  Args: {
    plate: string;
    letters: string;
    name: string;
    passes: boolean;
    brandHex?: string | null;
    plateName?: string;
    matches?: ColorMatch[];
  };
}

// a brand code that is one of our filaments prints as it is: nothing to explain
const offPalette = (hex?: string | null) =>
  Boolean(hex) && filament(hex!).toLowerCase() !== hex!.toLowerCase();
const filamentCount = () => Object.keys(FILAMENTS).length;
// the caller's matches, or the plate's alone from the older brandHex / plateName args
const matchesOf = (
  matches: ColorMatch[] | undefined,
  brandHex?: string | null,
  plate?: string,
  plateName?: string,
): ColorMatch[] =>
  matches ??
  (offPalette(brandHex) && plate
    ? [
        {
          brandHex: brandHex!,
          filamentHex: plate,
          filamentName: plateName ?? '',
        },
      ]
    : []);
const several = (matches: ColorMatch[]) => matches.length > 1;

// Brand colors we don't stock, each beside the filament we print instead.
// Nothing renders when every brand color is one of ours.
export const ColorMatchNote: TemplateOnlyComponent<{
  Args: { matches: ColorMatch[] };
}> = <template>
  {{#if @matches.length}}
    <div class='match'>
      <p class='match-lede'>We don’t stock your exact brand
        {{if (several @matches) 'colors' 'color'}}, so we print the closest of
        our
        {{(filamentCount)}}:</p>
      <ul class='match-list'>
        {{#each @matches as |m|}}
          <li>
            {{! product colors: printed plastic, the same in light and dark }}
            <SwatchChip
              @color={{m.brandHex}}
              @shape='square'
              @size={{16}}
              aria-hidden='true'
            />
            <span>{{m.brandHex}}</span>
            <span aria-hidden='true'>→</span>
            <span class='sr'>printed as</span>
            <SwatchChip
              @color={{m.filamentHex}}
              @shape='square'
              @size={{16}}
              aria-hidden='true'
            />
            <strong>{{m.filamentName}}</strong>
          </li>
        {{/each}}
      </ul>
    </div>
  {{/if}}
  <style scoped>
    .match {
      display: flex;
      flex-direction: column;
      gap: var(--boxel-sp-4xs);
      font-size: var(--boxel-font-size-xs);
      color: var(--muted-foreground);
    }
    .match-lede {
      margin: 0;
    }
    .match-list {
      display: flex;
      flex-wrap: wrap;
      gap: var(--boxel-sp-4xs) var(--boxel-sp);
      margin: 0;
      padding: 0;
      list-style: none;
    }
    .match-list li {
      display: inline-flex;
      align-items: center;
      gap: var(--boxel-sp-2xs);
      color: var(--foreground);
    }
    .sr {
      position: absolute;
      width: 1px;
      height: 1px;
      overflow: hidden;
      clip-path: inset(50%);
    }
  </style>
</template>;

export const LetteringSample: TemplateOnlyComponent<SampleSignature> =
  <template>
    <div class='sample-row' role='status'>
      {{! product colors: the plate and letters are printed plastic, same in light and dark }}
      <span
        class='sample'
        style={{htmlSafe (concat 'background:' @plate ';color:' @letters)}}
        aria-hidden='true'
      >Aa</span>
      <span>
        Letters:
        <strong>{{@name}}</strong>
        {{#unless @passes}}
          <span class='muted'>None of your colors is easy to read on this, so
            the letters are
            {{@name}}.</span>
        {{/unless}}
        <ColorMatchNote
          @matches={{matchesOf @matches @brandHex @plate @plateName}}
        />
      </span>
    </div>
    <style scoped>
      .sample-row {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
        font-size: var(--boxel-font-size-sm);
      }
      .sample {
        flex: none;
        display: inline-grid;
        place-items: center;
        width: 2.5rem;
        height: 2rem;
        border-radius: var(--boxel-border-radius-sm);
        box-shadow: inset 0 0 0 1px var(--border);
        font-weight: 700;
        font-size: var(--boxel-font-size);
      }
      .muted {
        display: block;
        color: var(--muted-foreground);
      }
    </style>
  </template>;

// The brand on a design as one card, like a saved address: its mark (the
// logo in its print color, else "Aa" in the pair's colors), its name with a
// tick while its colors are on, the pair it gives, and Change (a menu of the
// shopper's brands, No brand, Manage brands). The info button explains the
// colors. Under it, for this sign only: the logo on or off, Change logo, and
// a shortcut that stops this brand going on new signs. The sign page and
// Make your own both use it.
interface BrandBoxSignature {
  Args: {
    options: { value: string; label: string }[];
    value: string;
    onPick: (value: string) => void;
    // the brand's colors are on the sign
    on: boolean;
    manageHref: string;
    // the shop's realm: Add a brand reads the website through it, in a drawer
    realm?: string;
    // the brand in use (also while our colors are picked over it)
    brandName?: string;
    // the brand's logo, drawn in its print color, as an image source
    logo?: string;
    // the pair on the sign
    pairLabel: string;
    plate: string;
    letters: string;
    // the sign color of the pair: the card takes it while the brand is on
    tint?: string;
    // the details behind the info button
    lettering?: {
      name: string;
      passes: boolean;
      matches?: ColorMatch[];
    } | null;
    // this sign's logo: whether there is one to switch, whether it is on, and the page's handlers
    hasLogo?: boolean;
    logoOn?: boolean;
    onLogo?: (on: boolean) => void;
    onLogoFile?: (files: File[]) => void;
    logoBusy?: boolean;
  };
}

// product color: the plate color itself, the same in light and dark
const tintStyle = (tint?: string) =>
  tint && /^#[0-9a-f]{6}$/i.test(tint)
    ? htmlSafe(`--_brand-tint: ${tint}`)
    : undefined;
const markStyle = (plate: string, letters: string) =>
  htmlSafe(`background: ${plate}; color: ${letters}`);
const emptyMatches = (): ColorMatch[] => [];
const anyBrand = (options: { value: string }[]) =>
  options.some((o) => o.value !== 'none');
const isNone = (value: string) => !value || value === 'none';
// our pair picked over a brand that is still chosen
const isCustom = (on: boolean, value: string) => !on && !isNone(value);
// the brands, then Add a brand and Manage brands: the menu behind Change
const brandMenu = (
  options: { value: string; label: string }[],
  value: string,
  onPick: (v: string) => void,
  manageHref: string,
  onAdd: () => void,
) => [
  ...options
    .filter((o) => o.value !== 'none')
    .map((o) => ({
      kind: 'radio' as const,
      group: 'brand',
      label: o.label,
      checked: o.value === value,
      onSelect: () => onPick(o.value),
    })),
  '---' as const,
  { label: 'Add a brand', onSelect: onAdd },
  {
    label: 'Manage brands',
    onSelect: () => globalThis.location?.assign(manageHref),
  },
];

const focusEl = (el: HTMLElement) => el.focus();
const LOGO_TYPES = 'image/svg+xml,image/png,image/jpeg,image/webp';

export class BrandBox extends Component<BrandBoxSignature> {
  // the brand on this sign is the one new signs start in
  get usedOnNew() {
    return !isNone(this.args.value) && brands.useId === this.args.value;
  }
  @tracked stopNote = '';
  stopOnNew = (event: Event) => {
    // the button goes away: keyboard focus moves to the brand's Change button
    let change = (event.currentTarget as HTMLElement)
      .closest('[data-brand-opts]')
      ?.previousElementSibling?.querySelector(
        '[data-brand-change]',
      ) as HTMLElement | null;
    // eslint-disable-next-line ember/no-runloop -- focus moves once the re-render lands
    if (change) scheduleOnce('afterRender', null, focusEl, change);
    brands.setUse('');
    this.stopNote = `New signs start with no brand. ${this.args.brandName ?? 'Your brand'} stays on this sign.`;
  };
  // Add a brand opens here, in a drawer, so the design stays where it is
  @tracked adding = false;
  openAdd = () => (this.adding = true);
  closeAdd = () => (this.adding = false);
  added = (id: string) => {
    this.adding = false;
    this.args.onPick(id);
  };
  removeBrand = () => this.args.onPick('none');

  <template>
    {{#if (anyBrand @options)}}
      <div
        class='brand-card'
        data-on={{if @on 'true' 'false'}}
        style={{if @on (tintStyle @tint)}}
      >
        <span
          class='mark'
          style={{markStyle @plate @letters}}
          aria-hidden='true'
        >
          {{#if @logo}}<img src={{@logo}} alt='' />{{else}}Aa{{/if}}
        </span>
        <span class='what'>
          {{#if @on}}
            <span class='name'><span
                class='tick'
                aria-hidden='true'
              >✓</span>Brand:
              {{@brandName}}<span class='sr'>, on this sign</span></span>
            <span class='line'>{{if @logoOn 'Logo on' 'No logo'}}
              ·
              {{@pairLabel}}</span>
          {{else if (isNone @value)}}
            <span class='name'>No brand</span>
            <span class='line'>{{@pairLabel}}</span>
          {{else}}
            <span class='name'>{{@brandName}}{{if @logo ' logo'}}, our colors</span>
            <span class='line'>{{@pairLabel}}</span>
          {{/if}}
        </span>
        <span class='acts'>
          {{#if @lettering}}
            <Popover @label='Why these colors' @placement='bottom-end'>
              <:trigger as |open toggle|>
                <IconButton
                  @label='Why these colors'
                  @icon={{InfoCircleIcon}}
                  @iconWidth={{14}}
                  @iconHeight={{14}}
                  @size='xs'
                  @shape='pill'
                  aria-expanded={{if open 'true' 'false'}}
                  {{on 'click' toggle}}
                />
              </:trigger>
              <:default>
                <div class='why'>
                  <strong>Why these colors</strong>
                  <ColorMatchNote
                    @matches={{if
                      @lettering.matches
                      @lettering.matches
                      (emptyMatches)
                    }}
                  />
                  <span class='why-muted'>Letters:
                    {{@lettering.name}}.{{#unless @lettering.passes}}
                      None of your colors is easy to read on this, so we use
                      {{@lettering.name}}.{{/unless}}</span>
                </div>
              </:default>
            </Popover>
          {{/if}}
          {{#if (isCustom @on @value)}}
            <Button
              @appearance='outlined'
              @size='s'
              {{on 'click' (fn @onPick @value)}}
            >Use {{@brandName}} colors</Button>
          {{else}}
            <Menu
              @items={{brandMenu
                @options
                @value
                @onPick
                @manageHref
                this.openAdd
              }}
              @align='end'
              @label='Brand'
            >
              <:trigger as |open toggle|><Button
                  @appearance='outlined'
                  @size='s'
                  aria-expanded={{if open 'true' 'false'}}
                  data-brand-change
                  {{on 'click' toggle}}
                >{{if
                    (isNone @value)
                    'Use my brand'
                    'Change'
                  }}</Button></:trigger>
            </Menu>
          {{/if}}
          {{#unless (isNone @value)}}
            <IconButton
              @label='Remove the brand from this sign'
              @icon={{XIcon}}
              @iconWidth={{14}}
              @iconHeight={{14}}
              @size='xs'
              @shape='pill'
              {{on 'click' this.removeBrand}}
            />
          {{/unless}}
        </span>
      </div>
      {{#unless (isNone @value)}}
        <div class='opts' data-brand-opts>
          {{#if @hasLogo}}
            <div class='opt-row'>
              {{#if @onLogo}}
                {{#let (uniqueId) as |id|}}
                  <span class='switch-row'>
                    <Switch
                      @controlId={{id}}
                      @checked={{@logoOn}}
                      @onCheckedChange={{@onLogo}}
                    />
                    <label for={{id}}>Logo on this sign</label>
                  </span>
                {{/let}}
              {{/if}}
              {{#if @onLogoFile}}
                <FileTrigger
                  @accept={{LOGO_TYPES}}
                  @label='Change logo'
                  @appearance='outlined'
                  @size='s'
                  @disabled={{@logoBusy}}
                  @onSelect={{@onLogoFile}}
                />
              {{/if}}
            </div>
          {{/if}}
          {{#if @logoOn}}
            <p class='note'>Orders with a logo get a final preview to approve
              before we print.</p>
          {{/if}}
          {{#if this.usedOnNew}}
            <div class='opt-row'>
              <span class='note'>New signs start in {{@brandName}}.</span>
              <Button
                @appearance='outlined'
                @size='s'
                {{on 'click' this.stopOnNew}}
              >Stop using on new signs</Button>
            </div>
          {{/if}}
          <p class='note' role='status'>{{this.stopNote}}</p>
        </div>
      {{/unless}}
    {{else}}
      <div class='brand-card'>
        <span class='mark add' aria-hidden='true'>+</span>
        <span class='what'>
          <span class='name'>Add your brand
            <span class='optional'>(optional)</span></span>
          <span class='line'>Your logo and the pair closest to your colors, on
            every sign.</span>
        </span>
        <span class='acts'><Button
            @appearance='outlined'
            @size='s'
            {{on 'click' this.openAdd}}
          >Add a brand</Button></span>
      </div>
    {{/if}}
    <Drawer
      @open={{this.adding}}
      @onClose={{this.closeAdd}}
      @label='Add a brand'
      @placement='end'
    >
      <:title><DrawerHead
          @title='Add a brand'
          @onClose={{this.closeAdd}}
        /></:title>
      <:default>
        {{#if this.adding}}<BrandAdd
            @realm={{@realm}}
            @onAdded={{this.added}}
          />{{/if}}
      </:default>
    </Drawer>
    <style scoped>
      .brand-card {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-sm);
        min-height: 3.25rem;
        padding: var(--boxel-sp-sm) var(--boxel-sp-sm) var(--boxel-sp-sm)
          var(--boxel-sp);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius-lg);
      }
      .brand-card[data-on='true'] {
        border-color: color-mix(
          in oklab,
          var(--_brand-tint, var(--primary)) 70%,
          var(--foreground)
        );
        background: color-mix(
          in oklab,
          var(--_brand-tint, var(--primary)) 9%,
          var(--background)
        );
      }
      .mark {
        flex: none;
        display: grid;
        place-items: center;
        width: 2rem;
        height: 2rem;
        border-radius: var(--boxel-border-radius-sm);
        box-shadow: inset 0 0 0 1px var(--border);
        font-size: var(--boxel-font-size-xs);
        font-weight: 800;
      }
      .mark img {
        width: 75%;
        height: 75%;
        object-fit: contain;
      }
      .mark.add {
        background: var(--muted);
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size);
        font-weight: 400;
      }
      .what {
        flex: 1;
        min-width: 0;
        display: flex;
        flex-direction: column;
        line-height: 1.25;
      }
      .name {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-4xs);
        font-weight: 700;
        overflow-wrap: break-word;
        min-width: 0;
      }
      .tick {
        display: inline-grid;
        place-items: center;
        width: 0.875rem;
        height: 0.875rem;
        border-radius: var(--boxel-border-radius-pill);
        background: var(--success);
        color: var(--success-foreground);
        font-size: var(--boxel-font-size-2xs);
      }
      .line {
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .optional {
        font-weight: 400;
        color: var(--muted-foreground);
      }
      .acts {
        flex: none;
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-4xs);
      }
      .opts {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-xs);
        padding-inline: var(--boxel-sp-xs);
        margin-block-start: var(--boxel-sp-xs);
      }
      .opts .note:empty {
        display: none;
      }
      .opt-row,
      .switch-row {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .opt-row {
        justify-content: space-between;
      }
      .switch-row label {
        font-size: var(--boxel-font-size-sm);
      }
      .note {
        margin: 0;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .why {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-xs);
        padding: var(--boxel-sp-xs);
        font-size: var(--boxel-font-size-sm);
      }
      .why-muted {
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .sr {
        position: absolute;
        width: 1px;
        height: 1px;
        overflow: hidden;
        clip-path: inset(50%);
      }
    </style>
  </template>
}
