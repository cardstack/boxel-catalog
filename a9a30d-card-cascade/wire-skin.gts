// Wire Skin: how a Card Cascade board draws its wires, as plain data. Roads
// and Cables are built in; any other look (a river, a railway, a vine) is a
// Wire Skin card that a person or an AI agent fills in, then picks from the
// board's skin menu (or links as the board's `skin`). Nothing here changes how
// the board works: wires carry the same values, goods wires carry the same
// goods. It's only how they look.
import { CardDef, Component, field, contains } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import { htmlSafe } from '@ember/template';
import type { TemplateOnlyComponent as TOC } from '@ember/component/template-only';
import RouteIcon from '@cardstack/boxel-icons/route';

// what the board needs to draw a skin; every value is checked here so a
// half-filled card still draws something sensible
export type Skin = {
  id: string;
  name: string;
  shape: 'road' | 'cable';
  base: string;
  baseWidth: number;
  line: string;
  lineWidth: number;
  dash: string;
  background: string;
  vehicle: string;
  flipVehicle: boolean;
};

const okColour = (c: unknown) => {
  const s = String(c ?? '').trim();
  try {
    return s && CSS.supports('color', s) ? s : '';
  } catch {
    return '';
  }
};
const num = (v: unknown, lo: number, hi: number, d: number) => {
  const n = Number(v);
  return Number.isFinite(n) && v !== null && v !== ''
    ? Math.min(hi, Math.max(lo, n))
    : d;
};

// the built-in road (what "Roads" always drew)
export const ROAD_SKIN: Skin = {
  id: 'road',
  name: 'Roads',
  shape: 'road',
  base: '#4a4d52',
  baseWidth: 22,
  line: '#f2f0e6',
  lineWidth: 2,
  dash: '12 10',
  background: '#6f9a57',
  vehicle: '',
  flipVehicle: false,
};

export function skinOf(
  card: Partial<WireSkin> | null | undefined,
): Skin | null {
  if (!card) return null;
  const dash = String(card.dash ?? '').trim();
  return {
    id: String((card as any).id ?? ''),
    name: card.cardTitle || 'Wire skin',
    shape: card.shape === 'cable' ? 'cable' : 'road',
    base: okColour(card.baseColor) || 'transparent',
    baseWidth: num(card.baseWidth, 0, 80, 22),
    line: okColour(card.lineColor) || '#f2f0e6',
    lineWidth: num(card.lineWidth, 0.5, 30, 2),
    dash: /^[\d.\s,]*$/.test(dash) ? dash : '',
    background: okColour(card.background),
    vehicle: Array.from(String(card.vehicle ?? '').trim())
      .slice(0, 4)
      .join(''),
    flipVehicle: !!card.flipVehicle,
  };
}

// the CSS variables a board (or this card's preview) draws a skin with
export function skinStyle(s: Skin) {
  return `--skin-base:${s.base};--skin-base-w:${s.baseWidth};--skin-line:${s.line};--skin-line-w:${s.lineWidth};--skin-dash:${s.dash || 'none'};${s.background ? `--skin-bg:${s.background};` : ''}`;
}

const Preview: TOC<{ Args: { skin: Skin | null } }> = <template>
  {{#if @skin}}
    <svg
      class='preview'
      viewBox='0 0 320 120'
      preserveAspectRatio='xMidYMid slice'
      style={{htmlSafe (skinStyle @skin)}}
      role='img'
      aria-label='A sample wire in this skin'
    >
      <rect class='ground' width='320' height='120' />
      <path class='base' d='M -10 95 C 110 95, 210 25, 330 25' />
      <path class='line' d='M -10 95 C 110 95, 210 25, 330 25' />
      {{#if @skin.vehicle}}
        <text
          class='vehicle {{if @skin.flipVehicle "flip"}}'
          x='160'
          y='62'
        >{{@skin.vehicle}}</text>
      {{/if}}
    </svg>
  {{/if}}
  <style scoped>
    .preview {
      display: block;
      width: 100%;
      height: 100%;
    }
    .ground {
      fill: var(--skin-bg, #0d0f12);
    }
    .base {
      fill: none;
      stroke: var(--skin-base);
      stroke-width: var(--skin-base-w);
      stroke-linecap: round;
    }
    .line {
      fill: none;
      stroke: var(--skin-line);
      stroke-width: var(--skin-line-w);
      stroke-dasharray: var(--skin-dash);
      stroke-linecap: round;
    }
    .vehicle {
      font-size: 26px;
      text-anchor: middle;
      dominant-baseline: central;
    }
    .vehicle.flip {
      transform: scaleX(-1);
      transform-box: fill-box;
      transform-origin: center;
    }
  </style>
</template>;

const concatDash = (d: string) => `, dashes ${d}`;

class Isolated extends Component<typeof WireSkin> {
  get skin() {
    return skinOf(this.args.model as WireSkin);
  }
  <template>
    <article class='skin-card'>
      <header>
        <h2>{{@model.cardTitle}}</h2>
        <p>A look for a Card Cascade board’s wires. Pick it from the board’s
          skin menu.</p>
      </header>
      <div class='sample'><Preview @skin={{this.skin}} /></div>
      <dl>
        <dt>Shape</dt><dd>{{if this.skin.shape this.skin.shape}}</dd>
        <dt>Base</dt><dd>{{this.skin.base}}, {{this.skin.baseWidth}} wide</dd>
        <dt>Line</dt><dd>{{this.skin.line}},
          {{this.skin.lineWidth}}
          wide{{if this.skin.dash (concatDash this.skin.dash)}}</dd>
        <dt>Background</dt><dd>{{if
            this.skin.background
            this.skin.background
            'the board’s own'
          }}</dd>
        <dt>Vehicle</dt><dd>{{if
            this.skin.vehicle
            this.skin.vehicle
            'truck (built in)'
          }}</dd>
      </dl>
    </article>
    <style scoped>
      .skin-card {
        display: grid;
        gap: 16px;
        padding: 20px;
        min-height: 100%;
        background: #15171b;
        color: #e6e8ec;
        font-family: system-ui, sans-serif;
      }
      h2 {
        margin: 0 0 4px;
        font-size: 20px;
      }
      p {
        margin: 0;
        color: #8b919c;
        font-size: 13px;
      }
      .sample {
        height: 180px;
        border-radius: 10px;
        overflow: hidden;
        border: 1px solid #2a2e36;
      }
      dl {
        display: grid;
        grid-template-columns: auto 1fr;
        gap: 6px 16px;
        margin: 0;
        font-size: 14px;
      }
      dt {
        color: #8b919c;
      }
      dd {
        margin: 0;
      }
    </style>
  </template>
}

class Small extends Component<typeof WireSkin> {
  get skin() {
    return skinOf(this.args.model as WireSkin);
  }
  <template>
    <div class='small'>
      <div class='sample'><Preview @skin={{this.skin}} /></div>
      <span>{{@model.cardTitle}}</span>
    </div>
    <style scoped>
      .small {
        display: grid;
        grid-template-rows: minmax(0, 1fr) auto;
        height: 100%;
        background: #15171b;
        color: #e6e8ec;
        font:
          600 13px/1.2 system-ui,
          sans-serif;
        overflow: hidden;
      }
      .sample {
        min-height: 0;
      }
      span {
        padding: 6px 10px;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
    </style>
  </template>
}

export class WireSkin extends CardDef {
  static displayName = 'Wire Skin';
  static icon = RouteIcon;

  @field name = contains(StringField);
  // road: the board's road curves; cable: its cable curves
  @field shape = contains(StringField);
  // the wide stroke under the line (asphalt, water, a rail bed); any CSS
  // colour, and a width in board pixels (0 for no base)
  @field baseColor = contains(StringField);
  @field baseWidth = contains(NumberField);
  // the line drawn on top, and its dashes ("12 10", "2 8"; blank is solid)
  @field lineColor = contains(StringField);
  @field lineWidth = contains(NumberField);
  @field dash = contains(StringField);
  // the board's background with this skin (blank keeps the board's own)
  @field background = contains(StringField);
  // an emoji that drives along goods wires instead of the truck
  @field vehicle = contains(StringField);
  // mirror the vehicle: most emoji (🚂 🚗 🛶) face left, and vehicles drive
  // forwards along the wire, so turn this on to face them the right way
  @field flipVehicle = contains(BooleanField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: WireSkin) {
      return this.name?.trim() || 'Wire skin';
    },
  });

  static isolated = Isolated;
  static embedded = Small;
  static fitted = Small;
}
