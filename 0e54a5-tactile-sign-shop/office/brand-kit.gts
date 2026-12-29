import { CardDef, Component, contains, field } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import { htmlSafe } from '@ember/template';
import PaletteIcon from '@cardstack/boxel-icons/palette';

// A brand someone fetched from their website on the public Tactile site:
// its name, logo and colours, read by Firecrawl. Visitors create these (the
// realm's policy opens `create` to them); only the realm's writers read them.
// A logo read from the website stays at its source URL; one the shopper
// uploaded is kept as its traced SVG.
class KitView extends Component<typeof BrandKit> {
  get chips() {
    let m = this.args.model;
    // an account with no brand kit still renders this view, with no model
    if (!m) return [];
    return [
      ['Primary', m.primary],
      ['Secondary', m.secondary],
      ['Accent', m.accent],
      ['Background', m.background],
      ['Text', m.textColor],
    ]
      .filter(
        ([, hex]) =>
          typeof hex === 'string' && /^#[0-9a-f]{3,8}$/i.test(hex as string),
      )
      .map(([role, hex]) => ({
        role,
        hex,
        style: htmlSafe(`background:${hex}`),
      }));
  }
  <template>
    <article class='kit'>
      <div class='logo'>
        {{#if @model.logoUrl}}
          <img src={{@model.logoUrl}} alt={{@model.brandName}} />
        {{else}}
          <span>No logo found</span>
        {{/if}}
      </div>
      <div class='meta'>
        <h2>{{if @model.brandName @model.brandName 'Brand kit'}}</h2>
        <p>{{@model.website}}
          ·
          {{@model.colorScheme}}
          · fetched
          {{@model.fetchedAt}}</p>
        <ul class='chips'>
          {{#each this.chips as |c|}}
            <li><span class='dot' style={{c.style}}></span>{{c.role}}
              {{c.hex}}</li>
          {{/each}}
        </ul>
        {{#if @model.fonts}}<p>Fonts: {{@model.fonts}}</p>{{/if}}
      </div>
    </article>
    <style scoped>
      .kit {
        display: grid;
        grid-template-columns: minmax(8rem, 12rem) 1fr;
        gap: 1.25rem;
        padding: 1rem;
        align-items: start;
      }
      .logo {
        aspect-ratio: 3 / 2;
        border-radius: 12px;
        background: #f6f5f2;
        display: grid;
        place-items: center;
        padding: 0.75rem;
      }
      .logo img {
        max-width: 100%;
        max-height: 100%;
        object-fit: contain;
      }
      .logo span {
        font-size: 0.8rem;
        color: #5d6168;
      }
      .meta h2 {
        margin: 0 0 0.25rem;
        font-size: 1.1rem;
      }
      .meta p {
        margin: 0 0 0.5rem;
        font-size: 0.85rem;
        color: #4a4e55;
      }
      .chips {
        list-style: none;
        margin: 0 0 0.5rem;
        padding: 0;
        display: flex;
        flex-wrap: wrap;
        gap: 0.4rem;
      }
      .chips li {
        display: inline-flex;
        align-items: center;
        gap: 0.4rem;
        font-size: 0.8rem;
        padding: 0.2rem 0.6rem 0.2rem 0.25rem;
        border-radius: 999px;
        border: 1px solid #e6e4df;
      }
      .dot {
        width: 1.2rem;
        height: 1.2rem;
        border-radius: 999px;
        box-shadow: inset 0 0 0 1px rgb(0 0 0 / 0.12);
      }
    </style>
  </template>
}

export class BrandKit extends CardDef {
  static displayName = 'Brand Kit';
  static prefersWideFormat = true;
  static icon = PaletteIcon;

  @field brandName = contains(StringField);
  @field website = contains(StringField);
  // where the logo lives on the brand's own site
  @field logoUrl = contains(StringField);
  @field primary = contains(StringField);
  @field secondary = contains(StringField);
  @field accent = contains(StringField);
  @field background = contains(StringField);
  @field textColor = contains(StringField);
  @field colorScheme = contains(StringField);
  @field fonts = contains(StringField);
  // the brand colour the shopper picked for the sign plate
  @field pickedColor = contains(StringField);
  // the shopper's uploaded logo, traced to one SVG path
  @field logoSvg = contains(StringField);
  // when the kit last changed (the newest kit wins)
  @field fetchedAt = contains(StringField);
  // the shopper account that saved this kit (their secret account key); empty for a guest
  @field accountKey = contains(StringField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: BrandKit) {
      return this.brandName ? `${this.brandName} brand kit` : 'Brand kit';
    },
  });

  static isolated = KitView;
  static embedded = KitView;
  static fitted = class Fitted extends Component<typeof BrandKit> {
    <template>
      <div class='fit'>{{if
          @model.brandName
          @model.brandName
          'Brand kit'
        }}</div>
      <style scoped>
        .fit {
          height: 100%;
          display: grid;
          place-items: center;
          padding: 0.5rem;
          font-weight: 600;
          font-size: 0.85rem;
        }
      </style>
    </template>
  };
}
// touched for re-index
