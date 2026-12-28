import type { TemplateOnlyComponent } from '@ember/component/template-only';
import { tracked } from '@glimmer/tracking';
import { htmlSafe } from '@ember/template';
import { CardDef, Component, contains, field } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import enumField from '@cardstack/base/enum';
import { Slider } from '@cardstack/pretui/components/slider';
import SproutIcon from '@cardstack/boxel-icons/sprout';
import FlaskIcon from '@cardstack/boxel-icons/flask-conical';
import SunIcon from '@cardstack/boxel-icons/sun';
import DropletIcon from '@cardstack/boxel-icons/droplet';
import WindIcon from '@cardstack/boxel-icons/wind';
import CandyIcon from '@cardstack/boxel-icons/candy';
import BubblesIcon from '@cardstack/boxel-icons/bubbles';

// The two cards the example deck puts on its slides: one thing a leaf takes
// in or gives out, and a leaf that runs on whatever it is given.

const KINDS = {
  sunlight: SunIcon,
  water: DropletIcon,
  'carbon dioxide': WindIcon,
  sugar: CandyIcon,
  oxygen: BubblesIcon,
};
type Kind = keyof typeof KINDS;

export class Ingredient extends CardDef {
  static displayName = 'Ingredient';
  static icon = FlaskIcon;

  // picks the colour and the picture
  @field kind = contains(
    enumField(StringField, { options: Object.keys(KINDS) }),
  );
  @field formula = contains(StringField);
  @field role = contains(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Ingredient) {
      return this.cardInfo?.name || this.kind || 'Ingredient';
    },
  });

  static fitted = class Fitted extends Component<typeof Ingredient> {
    get Icon() {
      return KINDS[this.args.model.kind as Kind] ?? FlaskIcon;
    }
    get tone() {
      return (this.args.model.kind ?? '').split(' ')[0];
    }
    <template>
      <div class='ingredient {{this.tone}}'>
        <this.Icon class='picture' aria-hidden='true' />
        <div class='words'>
          <span class='role'>{{@model.role}}</span>
          <strong class='name'>{{@model.cardTitle}}</strong>
          <span class='formula'>{{@model.formula}}</span>
        </div>
      </div>
      <style scoped>
        /* the substance's own colours: the same in every theme */
        .ingredient {
          --_fill: #dfe7e2;
          --_ink: #10231a;
          position: relative;
          display: flex;
          align-items: flex-end;
          height: 100%;
          padding: var(--boxel-sp);
          box-sizing: border-box;
          overflow: hidden;
          background-color: var(--_fill);
          color: var(--_ink);
        }
        .sunlight {
          --_fill: #ffd54a;
        }
        .water {
          --_fill: #6cc8ff;
        }
        .carbon {
          --_fill: #d5dde3;
        }
        .sugar {
          --_fill: #ffa566;
        }
        .oxygen {
          --_fill: #86f0d0;
        }
        .picture {
          position: absolute;
          right: -6%;
          top: 50%;
          height: 110%;
          width: auto;
          aspect-ratio: 1;
          translate: 0 -50%;
          opacity: 0.22;
        }
        .words {
          position: relative;
          display: grid;
          min-width: 0;
        }
        .role {
          font-size: var(--boxel-font-size-xs);
          font-weight: 600;
          letter-spacing: 0.08em;
          text-transform: uppercase;
        }
        .name {
          font-size: var(--boxel-font-size-xl);
          font-weight: 800;
          line-height: 1.15;
          letter-spacing: -0.02em;
        }
        .formula {
          font-size: var(--boxel-font-size);
          font-weight: 600;
        }
        @container fitted-card (height < 100px) {
          .ingredient {
            align-items: center;
            padding: var(--boxel-sp-4xs) var(--boxel-sp-xs);
          }
          .role,
          .formula {
            display: none;
          }
          .name {
            font-size: var(--boxel-font-size);
          }
        }
        @container fitted-card (width >= 280px) and (height >= 200px) {
          .name {
            font-size: var(--boxel-font-size-2xl);
          }
          .formula {
            font-size: var(--boxel-font-size-lg);
          }
        }
      </style>
    </template>
  };
}

const LEVELS = ['light', 'water', 'air'] as const;
type Level = (typeof LEVELS)[number];
type Levels = Record<Level, number>;
const LEVEL_NAMES: Record<Level, string> = {
  light: 'sunlight',
  water: 'water',
  air: 'carbon dioxide',
};

// A leaf goes only as fast as the thing it has least of.
const scarcest = (levels: Levels): Level =>
  LEVELS.reduce((least, l) => (levels[l] < levels[least] ? l : least));

const sceneStyle = (levels: Levels) =>
  htmlSafe(
    [
      `--_light: ${levels.light / 100}`,
      `--_water: ${levels.water / 100}`,
      `--_air: ${levels.air / 100}`,
      `--_rate: ${levels[scarcest(levels)] / 100}`,
    ].join(';'),
  );

const LEAF =
  'M0 0C-96-44-128-190 0-330C128-190 96-44 0 0ZM0 0C-70-60-88-180 0-330';
const VEINS =
  'M0-10V-300M0-60L-62-112M0-60L62-112M0-120L-74-176M0-120L74-176M0-180L-58-228M0-180L58-228M0-236L-32-264M0-236L32-264';

const LeafScene: TemplateOnlyComponent<{ Args: { levels: Levels } }> =
  <template>
    <svg
      class='scene'
      viewBox='0 0 800 500'
      preserveAspectRatio='xMidYMid slice'
      style={{sceneStyle @levels}}
      aria-hidden='true'
    >
      <defs>
        <linearGradient id='leaf-sky' x1='0' y1='0' x2='0' y2='1'>
          <stop offset='0' stop-color='#1f8f86' />
          <stop offset='0.6' stop-color='#8fd6a0' />
          <stop offset='1' stop-color='#f7e79a' />
        </linearGradient>
        <radialGradient id='leaf-glow'>
          <stop offset='0' stop-color='#fff3b0' />
          <stop offset='0.35' stop-color='#ffd54a' stop-opacity='0.55' />
          <stop offset='1' stop-color='#ffd54a' stop-opacity='0' />
        </radialGradient>
        <linearGradient id='leaf-skin' x1='0' y1='0' x2='1' y2='0'>
          <stop offset='0' stop-color='#1f8a45' />
          <stop offset='0.5' stop-color='#4cc35a' />
          <stop offset='1' stop-color='#a5e34f' />
        </linearGradient>
      </defs>

      <rect width='800' height='500' fill='url(#leaf-sky)' />
      <rect class='night' width='800' height='500' fill='#07202b' />
      <g class='sun'>
        <circle cx='595' cy='135' r='260' fill='url(#leaf-glow)' />
        <g
          class='rays'
          stroke='#fff3b0'
          stroke-width='10'
          stroke-linecap='round'
        >
          <path d='M532 172L440 226' />
          <path d='M548 196L478 284' />
          <path d='M522 142L424 162' />
        </g>
        <circle cx='595' cy='135' r='52' fill='#ffe27a' />
      </g>

      <path
        d='M0 430C160 372 300 420 430 400S700 360 800 404V500H0Z'
        fill='#17683f'
      />
      <path
        d='M0 462C180 420 330 462 470 446S700 424 800 452V500H0Z'
        fill='#0f4a2e'
      />

      <g class='sway'>
        <path
          d='M400 500C396 460 398 430 400 392'
          stroke='#2f9a4c'
          stroke-width='14'
          stroke-linecap='round'
          fill='none'
        />
        <g transform='translate(400 432) rotate(-64) scale(.72)'>
          <path d={{LEAF}} fill='url(#leaf-skin)' />
          <path class='vein' d={{VEINS}} />
        </g>
        <g transform='translate(400 440) rotate(66) scale(.66)'>
          <path d={{LEAF}} fill='url(#leaf-skin)' />
          <path class='vein' d={{VEINS}} />
        </g>
        <g transform='translate(400 404) rotate(4)'>
          <path d={{LEAF}} fill='url(#leaf-skin)' />
          <path class='vein' d={{VEINS}} />
          <path class='water' d='M0 90V-296' />
        </g>
      </g>

      <g class='air' fill='#eef4f7'>
        <g class='puff'><circle cx='90' cy='250' r='13' /><circle
            cx='72'
            cy='258'
            r='9'
          /><circle cx='108' cy='258' r='9' /></g>
        <g class='puff late'><circle cx='60' cy='170' r='13' /><circle
            cx='42'
            cy='178'
            r='9'
          /><circle cx='78' cy='178' r='9' /></g>
        <g class='puff later'><circle cx='120' cy='330' r='13' /><circle
            cx='102'
            cy='338'
            r='9'
          /><circle cx='138' cy='338' r='9' /></g>
      </g>

      <g class='oxygen'>
        <circle class='bubble' cx='352' cy='220' r='13' />
        <circle class='bubble late' cx='440' cy='190' r='18' />
        <circle class='bubble later' cx='400' cy='150' r='11' />
        <circle class='bubble late' cx='250' cy='330' r='12' />
        <circle class='bubble' cx='545' cy='330' r='15' />
        <circle class='bubble later' cx='490' cy='270' r='10' />
      </g>
    </svg>
    <style scoped>
      .scene {
        display: block;
        width: 100%;
        height: 100%;
      }
      .night {
        opacity: calc(0.82 * (1 - var(--_light)));
      }
      .sun {
        opacity: calc(0.12 + 0.88 * var(--_light));
      }
      .rays {
        stroke-dasharray: 26 22;
        animation: leaf-flow 1.4s linear infinite;
      }
      .vein {
        fill: none;
        stroke: #d9f7a8;
        stroke-width: 4;
        stroke-linecap: round;
        opacity: 0.7;
      }
      .water {
        fill: none;
        stroke: #6cd0ff;
        stroke-width: 8;
        stroke-linecap: round;
        stroke-dasharray: 2 24;
        opacity: var(--_water);
        animation: leaf-flow 1.6s linear infinite;
      }
      .air {
        opacity: var(--_air);
      }
      .puff {
        animation: leaf-drift 5s ease-in infinite;
      }
      .bubble {
        fill: #ffffff55;
        stroke: #ffffff;
        stroke-width: 3;
        opacity: 0;
        animation: leaf-rise 4s ease-out infinite;
      }
      .oxygen {
        opacity: var(--_rate);
      }
      .late {
        animation-delay: -1.6s;
      }
      .later {
        animation-delay: -2.9s;
      }
      .sway {
        transform-origin: 400px 500px;
        animation: leaf-sway 6s ease-in-out infinite alternate;
      }
      @keyframes leaf-flow {
        to {
          stroke-dashoffset: -96;
        }
      }
      @keyframes leaf-drift {
        from {
          transform: none;
          opacity: 0;
        }
        25% {
          opacity: 1;
        }
        to {
          transform: translate(270px, 30px) scale(0.4);
          opacity: 0;
        }
      }
      @keyframes leaf-rise {
        from {
          transform: none;
          opacity: 0;
        }
        20% {
          opacity: 1;
        }
        to {
          transform: translateY(-170px);
          opacity: 0;
        }
      }
      @keyframes leaf-sway {
        from {
          transform: rotate(-1.5deg);
        }
        to {
          transform: rotate(1.5deg);
        }
      }
      @media (prefers-reduced-motion: reduce) {
        .scene * {
          animation: none;
        }
        .bubble {
          opacity: 1;
        }
      }
    </style>
  </template>;

const levelsOf = (lab: Partial<LeafLab>): Levels => ({
  light: lab.light ?? 80,
  water: lab.water ?? 80,
  air: lab.air ?? 80,
});

export class LeafLab extends CardDef {
  static displayName = 'Leaf Lab';
  static icon = SproutIcon;
  static prefersWideFormat = true;

  // out of 100; where the sliders start
  @field light = contains(NumberField);
  @field water = contains(NumberField);
  @field air = contains(NumberField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: LeafLab) {
      return this.cardInfo?.name || 'Leaf Lab';
    },
  });

  static isolated = class Isolated extends Component<typeof LeafLab> {
    // an experiment, not an edit: moving a slider leaves the card as it was
    @tracked levels = levelsOf(this.args.model);

    get rate() {
      return this.levels[scarcest(this.levels)];
    }
    get verdict() {
      let { rate, levels } = this;
      if (rate === 0) {
        return `No ${LEVEL_NAMES[scarcest(levels)]}, no sugar. The leaf has stopped.`;
      }
      if (LEVELS.every((l) => levels[l] === rate)) {
        return 'Everything in balance.';
      }
      return `Held back by ${LEVEL_NAMES[scarcest(levels)]}. More of anything else won’t help.`;
    }
    setLight = (light: number) => {
      this.levels = { ...this.levels, light };
    };
    setWater = (water: number) => {
      this.levels = { ...this.levels, water };
    };
    setAir = (air: number) => {
      this.levels = { ...this.levels, air };
    };

    <template>
      <section class='lab'>
        <div class='bench'>
          <div class='leaf'><LeafScene @levels={{this.levels}} /></div>
          <div class='panel'>
            <div class='control'>
              <span class='label'><SunIcon aria-hidden='true' />
                Sunlight
                <b>{{this.levels.light}}%</b></span>
              <Slider
                @label='Sunlight, percent'
                @value={{this.levels.light}}
                @onValueChange={{this.setLight}}
              />
            </div>
            <div class='control'>
              <span class='label'><DropletIcon aria-hidden='true' />
                Water
                <b>{{this.levels.water}}%</b></span>
              <Slider
                @label='Water, percent'
                @value={{this.levels.water}}
                @onValueChange={{this.setWater}}
              />
            </div>
            <div class='control'>
              <span class='label'><WindIcon aria-hidden='true' />
                Carbon dioxide
                <b>{{this.levels.air}}%</b></span>
              <Slider
                @label='Carbon dioxide, percent'
                @value={{this.levels.air}}
                @onValueChange={{this.setAir}}
              />
            </div>
            <output class='result'>
              <span class='label'>Photosynthesis</span>
              <strong class='rate'>{{this.rate}}%</strong>
              <span class='verdict'>{{this.verdict}}</span>
            </output>
          </div>
        </div>
      </section>
      <style scoped>
        .lab {
          container: leaf-lab / inline-size;
          height: 100%;
          min-height: 24rem;
          background-color: var(--card);
          color: var(--card-foreground);
        }
        .bench {
          display: grid;
          grid-template-columns: minmax(0, 1fr) minmax(16rem, 38%);
          height: 100%;
        }
        .leaf {
          min-height: 0;
          overflow: hidden;
        }
        .panel {
          display: grid;
          align-content: safe center;
          gap: var(--boxel-sp);
          min-height: 0;
          padding: var(--boxel-sp-lg);
          overflow-y: auto;
        }
        .control {
          display: grid;
          gap: var(--boxel-sp-4xs);
        }
        .label {
          display: flex;
          align-items: center;
          gap: var(--boxel-sp-xs);
          font-weight: 600;
        }
        .label :deep(svg) {
          width: 1.25rem;
          height: 1.25rem;
          color: var(--primary);
        }
        .label b {
          margin-left: auto;
          font-variant-numeric: tabular-nums;
        }
        .result {
          display: grid;
          padding-top: var(--boxel-sp);
          border-top: 1px solid var(--border);
        }
        .rate {
          font-size: var(--boxel-font-size-2xl);
          font-weight: 800;
          line-height: 1.1;
          font-variant-numeric: tabular-nums;
        }
        .verdict {
          /* two lines, so the panel does not jump as the words change */
          min-height: 3em;
          color: var(--muted-foreground);
        }
        @container leaf-lab (width < 560px) {
          .bench {
            grid-template: minmax(12rem, 1fr) auto / minmax(0, 1fr);
          }
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof LeafLab> {
    get levels() {
      return levelsOf(this.args.model);
    }
    <template>
      <div class='tile'>
        <LeafScene @levels={{this.levels}} />
        <strong class='name'>{{@model.cardTitle}}</strong>
      </div>
      <style scoped>
        .tile {
          position: relative;
          height: 100%;
          overflow: hidden;
        }
        .name {
          position: absolute;
          left: var(--boxel-sp-xs);
          bottom: var(--boxel-sp-xs);
          max-width: calc(100% - 2 * var(--boxel-sp-xs));
          box-sizing: border-box;
          padding: var(--boxel-sp-5xs) var(--boxel-sp-xs);
          overflow: hidden;
          border-radius: 999px;
          background-color: var(--card);
          color: var(--card-foreground);
          font-size: var(--boxel-font-size-sm);
          white-space: nowrap;
          text-overflow: ellipsis;
        }
      </style>
    </template>
  };
}
