import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { modifier } from 'ember-modifier';
import { htmlSafe } from '@ember/template';
import { Button } from '@cardstack/pretui/components/button';
import { Field } from '@cardstack/pretui/components/field';
import { Input as TextInput } from '@cardstack/pretui/components/input';
import { Callout } from '@cardstack/pretui/components/callout';
import { RadioCard } from '@cardstack/pretui/components/radio-card';
import { Swatch } from '@cardstack/pretui/components/swatch';
import { Dropzone } from '@cardstack/pretui/components/dropzone';
import { FileTrigger } from '@cardstack/pretui/components/file-trigger';
import {
  brands,
  brandPalette,
  colorName,
  lookupBrand,
  type BrandKit as Kit,
} from './brand-lookup';
import { logoInk } from './rules';
import { FILAMENTS } from './templates';
import { APP_ROOT, importModule } from './realm-root';

// Add a brand in three steps (website, sign color, logo). The brand kit page
// lays the same steps out with sample signs; a sign page opens this in a
// drawer, so the shopper adds a brand without leaving the design.

const HEX = /^#[0-9a-f]{6}$/i;
const KIT_COLORS = [
  ['primary', 'Main'],
  ['secondary', 'Second'],
  ['accent', 'Accent'],
  ['background', 'Background'],
  ['textPrimary', 'Text'],
];
export const FILAMENT_LIST = Object.entries(FILAMENTS).map(([name, hex]) => ({
  name,
  hex,
}));

// the letter color a brand color would get as the sign color, in words
function lettersFor(colors: Record<string, any>, hex: string) {
  let p = brandPalette(colors, hex);
  return `${colorName(p.raisedColor).toLowerCase()} letters`;
}

// A brand as the pages show it: its colors, each a sign-color choice.
export function shape(kit: Kit, picked?: string) {
  let c = kit.colors ?? {};
  let seen = new Set<string>();
  let palette = brandPalette(c, picked ?? kit.picked);
  return {
    ...kit,
    logo:
      typeof kit.logo === 'string' && /^https:\/\//.test(kit.logo)
        ? kit.logo
        : '',
    palette,
    lettering: {
      plate: palette.backingColor,
      letters: palette.raisedColor,
      name: colorName(palette.raisedColor),
      passes: palette.passes,
      brandHex: palette.brandHex,
      plateName: palette.plateName,
    },
    colors: KIT_COLORS.filter(
      ([role]) =>
        HEX.test(c[role]) &&
        !seen.has(c[role].toLowerCase()) &&
        seen.add(c[role].toLowerCase()),
    ).map(([role, label]) => ({
      label,
      hex: c[role] as string,
      // the filament it prints in; the brand's code stays beside it, as two codes can share one
      name: colorName(c[role]),
      letters: lettersFor(c, c[role]),
    })),
  };
}

// FileTrigger labels its hidden file input with the button's words, so a screen
// reader lists two controls; the button is the one to reach.
// shortcut: hides the input from outside Pret UI, drop it once FileTrigger marks its input aria-hidden itself
export const quietFileInput = modifier((el: HTMLElement) => {
  el.querySelectorAll('input[type="file"]').forEach((input) =>
    input.setAttribute('aria-hidden', 'true'),
  );
});

// The heavy sign engine, only for tracing an uploaded logo.
let enginePromise: Promise<any> | undefined;
export function loadEngine() {
  enginePromise ??= importModule(new URL('ada/engine', APP_ROOT).href);
  return enginePromise!;
}

interface Signature {
  Args: {
    realm?: string;
    // the saved brand's id, once it is on the shopper's list
    onAdded: (id: string) => void;
  };
}

export class BrandAdd extends Component<Signature> {
  @tracked website = '';
  @tracked finding = false;
  @tracked findError = '';
  @tracked found: Kit | null = null;
  @tracked picked = '';
  @tracked allFilaments = false;
  @tracked logoSvg = '';
  @tracked logoName = '';
  @tracked logoBusy = false;
  @tracked logoError = '';
  @tracked adding = false;

  setWebsite = (value: string) => (this.website = value);
  prevent = (event: Event) => {
    event.preventDefault();
    this.find();
  };
  find = async () => {
    let website = this.website.trim();
    if (this.finding) return;
    this.findError = '';
    if (!website) {
      this.findError = 'Type your website address first, for example acme.com.';
      return;
    }
    this.finding = true;
    try {
      this.found = await lookupBrand(website);
      this.picked = '';
      this.logoSvg = '';
      this.logoError = '';
      this.allFilaments = false;
    } catch (e: any) {
      this.findError = String(e?.message ?? e);
    } finally {
      this.finding = false;
    }
  };
  pick = (hex: string) => (this.picked = hex);
  toggleAllFilaments = () => (this.allFilaments = !this.allFilaments);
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

  get draft() {
    return this.found ? shape(this.found, this.picked || undefined) : null;
  }
  get noColors() {
    return Boolean(this.draft && !this.draft.colors.length);
  }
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
  get notReady() {
    return !this.draft || (this.noColors && !this.picked);
  }
  get initial() {
    return (this.draft?.name ?? '?').charAt(0).toUpperCase();
  }
  // the traced logo in the brand's logo color, as the print file draws it
  get logoPreview() {
    let p = this.draft?.palette;
    if (!this.logoSvg) return null;
    let ink = p
      ? logoInk({
          logoColor: p.logoColor,
          inlayColor: p.inlayColor,
          backingColor: p.backingColor,
          raisedColor: p.raisedColor,
        })
      : '#121417';
    return htmlSafe(this.logoSvg.replace('<path ', `<path fill="${ink}" `));
  }
  // a color card's sample: the letter color on the sign color (printed plastic, so product colors)
  chipStyle = (hex: string) => {
    let p = brandPalette(this.draft?.colors ?? {}, hex);
    return htmlSafe(`background: ${p.backingColor}; color: ${p.raisedColor}`);
  };
  add = async () => {
    let kit = this.found;
    if (!kit || this.adding || this.notReady) return;
    this.adding = true;
    try {
      let saved = await brands.add({
        ...kit,
        picked: this.draft?.palette.brandHex ?? undefined,
        logoSvg: this.logoSvg || undefined,
      });
      this.args.onAdded(saved.id!);
    } finally {
      this.adding = false;
    }
  };

  <template>
    <div class='brand-add'>
      <section class='step' aria-labelledby='brand-add-site'>
        <h3 id='brand-add-site'>1 · Your website</h3>
        <form
          novalidate
          aria-label='Find your brand'
          {{on 'submit' this.prevent}}
        >
          <Field
            @label='Website address'
            @hint='We read your name, colors and logo from it. For example acme.com'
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
              >{{if this.draft 'Find again' 'Find'}}</Button>
            </div>
          </Field>
        </form>
        {{#if this.draft}}
          <div class='found'>
            {{#if this.draft.logo}}<img
                class='mark'
                src={{this.draft.logo}}
                alt=''
              />{{else}}<span
                class='mark'
                aria-hidden='true'
              >{{this.initial}}</span>{{/if}}
            <span class='strong'>{{this.draft.name}}</span>
          </div>
        {{/if}}
      </section>

      {{#if this.draft}}
        <section class='step' aria-labelledby='brand-add-color'>
          <h3 id='brand-add-color'>2 · Sign color</h3>
          {{#if this.noColors}}
            <Callout
              @tone='danger'
              @title='No colors came back from {{this.draft.website}}'
            >
              <:default>Pick the sign color from the colors we print with.</:default>
            </Callout>
          {{else}}
            <RadioCard
              @label='Sign color'
              @options={{this.colorCards}}
              @value={{this.pickedHex}}
              @onValueChange={{this.pick}}
            >
              <:media as |option|><span
                  class='letter-chip'
                  style={{this.chipStyle option.value}}
                  aria-hidden='true'
                >A</span></:media>
            </RadioCard>
            <Button
              @appearance='outlined'
              @size='s'
              aria-expanded={{if this.allFilaments 'true' 'false'}}
              {{on 'click' this.toggleAllFilaments}}
            >{{if
                this.allFilaments
                'Hide the other colors'
                'Pick from all 25 colors we print'
              }}</Button>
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
        </section>

        <section class='step' aria-labelledby='brand-add-logo'>
          <h3 id='brand-add-logo'>3 · Logo
            <span class='muted'>(optional)</span></h3>
          {{#if this.logoPreview}}
            <div class='found'>
              <span
                class='mark traced'
                role='img'
                aria-label='Your logo, ready to print'
              >{{this.logoPreview}}</span>
              <span class='strong grow'>{{if
                  this.logoName
                  this.logoName
                  'Your logo'
                }}</span>
              <FileTrigger
                {{quietFileInput}}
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
            </div>
          {{else}}
            <Dropzone
              {{quietFileInput}}
              @accept='image/svg+xml,image/png,image/jpeg,image/webp'
              @label='Drop your logo here'
              @hint='SVG, PNG, JPG or WebP. We print it flat in your brand color.'
              @browseLabel='Choose a file'
              @disabled={{this.logoBusy}}
              @onSelect={{this.uploadLogo}}
              @onReject={{this.rejectLogo}}
            />
          {{/if}}
          {{#if this.logoBusy}}<p class='muted' role='status'>Tracing your logo…</p>{{/if}}
          {{#if this.logoError}}<Callout
              @tone='warning'
              @title='We couldn’t use that logo'
            >{{this.logoError}}</Callout>{{/if}}
        </section>
      {{/if}}

      <div class='foot'>
        <Button
          @appearance='accent'
          @disabled={{this.notReady}}
          @busy={{this.adding}}
          @busyLabel='Adding'
          {{on 'click' this.add}}
        >Add and use on this sign</Button>
      </div>
    </div>
    <style scoped>
      .brand-add {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-lg);
      }
      .step {
        display: flex;
        flex-direction: column;
        align-items: flex-start;
        gap: var(--boxel-sp-xs);
      }
      .step > * {
        align-self: stretch;
      }
      .step > :is(button, a) {
        align-self: flex-start;
      }
      h3 {
        margin: 0;
        font-size: var(--boxel-font-size);
        font-weight: 700;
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
        gap: var(--boxel-sp-xs);
      }
      .mark {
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
      .traced {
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
        gap: var(--boxel-sp-xs);
      }
      .strong {
        font-weight: 700;
      }
      .grow {
        flex: 1;
        min-width: 0;
        overflow-wrap: anywhere;
      }
      .muted {
        margin: 0;
        font-weight: 400;
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-sm);
      }
      .foot {
        position: sticky;
        bottom: 0;
        padding-block: var(--boxel-sp-sm);
        background: var(--background);
        border-top: 1px solid var(--border);
      }
    </style>
  </template>
}
