// Scenery: set dressing for a board, like the Stage Light. It has no ports
// and does nothing to the cards around it. Put it in a node with Frame: Bare
// and it sits on the board's background as part of the landscape: a stand of
// trees, a pond, crop rows, a barn, a windmill, a fence, hay bales, flowers,
// rocks, grazing sheep or cows, or cloud shadows drifting over everything.
//
// Drawn from above, to match the supply-chain pieces (Orchard, Depot, Shop).
// The node's size is the size of the patch; `count` says how many things are
// in it (trees, bales, sheep...), `colour` tints what can be tinted (crops,
// barn roof, flowers), and the title shuffles where things stand, so two
// patches of trees with different titles don't look alike.
import { CardDef, Component, field, contains } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import GlimmerComponent from '@glimmer/component';
import { htmlSafe } from '@ember/template';
import { eq } from '@cardstack/boxel-ui/helpers';
import TreesIcon from '@cardstack/boxel-icons/trees';

export const LOOKS = [
  'trees',
  'pond',
  'crops',
  'barn',
  'windmill',
  'fence',
  'hay',
  'flowers',
  'rocks',
  'sheep',
  'cows',
  'clouds',
] as const;
type Look = (typeof LOOKS)[number];

const LABEL: Record<Look, string> = {
  trees: 'Trees',
  pond: 'Pond',
  crops: 'Crop field',
  barn: 'Barn',
  windmill: 'Windmill',
  fence: 'Fence',
  hay: 'Hay bales',
  flowers: 'Flowers',
  rocks: 'Rocks',
  sheep: 'Sheep',
  cows: 'Cows',
  clouds: 'Cloud shadows',
};
// how many things a patch holds when count is left empty
const COUNT: Partial<Record<Look, number>> = {
  trees: 7,
  hay: 5,
  flowers: 9,
  rocks: 6,
  sheep: 6,
  cows: 4,
  clouds: 3,
};
// what colour tints, when colour is left empty
const TINT: Partial<Record<Look, string>> = {
  crops: '#e3c15a',
  barn: '#b8402f',
  flowers: '#f2c94c',
};
const FLOWER_MIX = ['#ffffff', '#f28ab2', '#b48cf2', '#ff8a5c'];

const okColour = (c: string) => {
  try {
    return !!c && CSS.supports('color', c);
  } catch {
    return false;
  }
};
const lookOf = (l: unknown): Look =>
  (LOOKS as readonly string[]).includes(String(l)) ? (l as Look) : 'trees';

// the same title always gives the same layout
const seedOf = (s: string) => {
  let h = 7;
  for (const ch of s) h = (h * 31 + ch.charCodeAt(0)) % 100003;
  return h;
};
const rnd = (seed: number, i: number, k: number) => {
  const v = Math.sin(seed * 0.131 + i * 12.9898 + k * 78.233) * 43758.5453;
  return v - Math.floor(v);
};

class Scene extends GlimmerComponent<{ Args: { model?: Partial<Scenery> } }> {
  get look() {
    return lookOf(this.args.model?.look);
  }
  get tint() {
    const c = String(this.args.model?.colour ?? '').trim();
    return okColour(c) ? c : (TINT[this.look] ?? '#e3c15a');
  }
  get count() {
    const n = Math.floor(Number(this.args.model?.count) || 0);
    return Math.max(1, Math.min(40, n || COUNT[this.look] || 5));
  }
  get rootStyle() {
    return htmlSafe(`--tint:${this.tint};`);
  }
  // scattered things: where each stands, how big, when it moves
  get items() {
    const seed = seedOf(
      `${this.args.model?.title ?? ''}|${this.look}|${this.count}`,
    );
    const n = this.count;
    return Array.from({ length: n }, (_v, i) => {
      // spread out over a grid, then nudged, so things rarely pile up
      const cols = Math.ceil(Math.sqrt(n * 1.4));
      const rows = Math.ceil(n / cols);
      const cx = ((i % cols) + 0.2 + rnd(seed, i, 1) * 0.6) / cols;
      const cy = (Math.floor(i / cols) + 0.2 + rnd(seed, i, 2) * 0.6) / rows;
      const s = 0.75 + rnd(seed, i, 3) * 0.5;
      const dx = Math.round((rnd(seed, i, 4) - 0.5) * 60);
      const dy = Math.round((rnd(seed, i, 5) - 0.5) * 40);
      const flower = FLOWER_MIX[i % FLOWER_MIX.length];
      return htmlSafe(
        `--x:${(6 + cx * 88).toFixed(1)}%;--y:${(6 + cy * 88).toFixed(1)}%;--s:${s.toFixed(2)};--d:${(-rnd(seed, i, 6) * 20).toFixed(1)}s;--dx:${dx}px;--dy:${dy}px;--turn:${Math.round(rnd(seed, i, 7) * 360)}deg;--alt:${i % 3 === 0 ? this.tint : flower};`,
      );
    });
  }
  <template>
    <div
      class='scene {{this.look}}'
      style={{this.rootStyle}}
      data-scenery={{this.look}}
      aria-label={{@model.cardTitle}}
    >
      {{#if (eq this.look 'pond')}}
        <div class='water'>
          <i class='ripple'></i><i class='ripple late'></i>
          <i class='pad one'></i><i class='pad two'></i><i
            class='pad three'
          ></i>
          <i class='duck'></i>
        </div>
        <i class='reeds left'></i><i class='reeds right'></i>
      {{else if (eq this.look 'crops')}}
        <div class='field'><i class='shimmer'></i></div>
      {{else if (eq this.look 'barn')}}
        <div class='yard'>
          <div class='roof'><i class='ridge'></i></div>
          <div class='silo'></div>
          <i class='trough'></i>
        </div>
      {{else if (eq this.look 'windmill')}}
        <div class='mill'>
          <div class='tower'></div>
          <div class='sails'><i></i><i></i><i></i><i></i></div>
          <i class='hub'></i>
        </div>
      {{else if (eq this.look 'fence')}}
        <div class='rails'></div>
      {{else}}
        {{#each this.items as |style|}}
          <i class='thing' style={{style}}></i>
        {{/each}}
      {{/if}}
    </div>
    <style scoped>
      .scene {
        position: relative;
        width: 100%;
        height: 100%;
        min-height: 80px;
        container-type: size;
        pointer-events: none;
      }
      .thing {
        position: absolute;
        left: var(--x);
        top: var(--y);
        transform: translate(-50%, -50%) scale(var(--s));
      }

      /* trees: round canopies with a dark side and a shadow */
      .trees .thing {
        width: 64px;
        height: 64px;
        border-radius: 50%;
        background:
          radial-gradient(
            circle at 62% 64%,
            rgba(0, 0, 0, 0.18) 0 30%,
            transparent 31%
          ),
          radial-gradient(circle at 35% 30%, #6fb35f, #2c6630 72%);
        box-shadow:
          10px 12px 0 rgba(20, 40, 15, 0.28),
          inset -6px -8px 0 rgba(0, 0, 0, 0.12);
        animation: sway 4s ease-in-out var(--d) infinite alternate;
      }
      @keyframes sway {
        to {
          transform: translate(-50%, -50%) scale(calc(var(--s) * 1.04))
            rotate(3deg);
        }
      }

      /* pond: water, lily pads, ripples, a duck, reeds at the edge */
      .water {
        position: absolute;
        inset: 8% 6%;
        border-radius: 46% 54% 50% 50% / 55% 45% 55% 45%;
        background:
          radial-gradient(
            ellipse at 40% 35%,
            rgba(255, 255, 255, 0.28),
            transparent 45%
          ),
          radial-gradient(ellipse at center, #4fa3c7, #2e6f95 80%);
        box-shadow:
          0 0 0 6px #8fbf6a,
          0 0 0 10px rgba(122, 90, 58, 0.55),
          inset 0 6px 14px rgba(0, 0, 0, 0.25);
        overflow: hidden;
      }
      .ripple {
        position: absolute;
        left: 58%;
        top: 46%;
        width: 20px;
        height: 12px;
        border-radius: 50%;
        border: 2px solid rgba(255, 255, 255, 0.5);
        transform: translate(-50%, -50%);
        animation: ripple 4s ease-out infinite;
      }
      .ripple.late {
        left: 30%;
        top: 62%;
        animation-delay: -2s;
      }
      @keyframes ripple {
        from {
          opacity: 0.9;
          transform: translate(-50%, -50%) scale(0.4);
        }
        to {
          opacity: 0;
          transform: translate(-50%, -50%) scale(4);
        }
      }
      .pad {
        position: absolute;
        width: 22px;
        height: 22px;
        border-radius: 50%;
        background: conic-gradient(
          from 20deg,
          transparent 0 30deg,
          #4f9a45 30deg
        );
      }
      .pad.one {
        left: 18%;
        top: 22%;
      }
      .pad.two {
        left: 70%;
        top: 66%;
        transform: scale(0.8) rotate(120deg);
      }
      .pad.three {
        left: 26%;
        top: 70%;
        transform: scale(0.65) rotate(220deg);
      }
      .duck {
        position: absolute;
        left: 40%;
        top: 40%;
        width: 16px;
        height: 11px;
        border-radius: 50% 60% 60% 50%;
        background: #f7f3e3;
        box-shadow: 7px -3px 0 -2px #2f7a4a;
        animation: paddle 18s ease-in-out infinite alternate;
      }
      @keyframes paddle {
        50% {
          transform: translate(40px, 10px);
        }
        to {
          transform: translate(-10px, 26px);
        }
      }
      .reeds {
        position: absolute;
        width: 30px;
        height: 34px;
        background:
          radial-gradient(circle at 20% 30%, #6b4a2b 0 3px, transparent 4px),
          radial-gradient(circle at 60% 15%, #6b4a2b 0 3px, transparent 4px),
          radial-gradient(circle at 80% 50%, #6b4a2b 0 3px, transparent 4px),
          radial-gradient(ellipse, #3f7a35 0 50%, transparent 52%);
      }
      .reeds.left {
        left: 2%;
        top: 12%;
      }
      .reeds.right {
        right: 3%;
        bottom: 6%;
      }

      /* crops: furrowed rows, with a breeze running across them */
      .field {
        position: absolute;
        inset: 4%;
        border-radius: 10px;
        overflow: hidden;
        background:
          repeating-linear-gradient(
            90deg,
            color-mix(in srgb, var(--tint) 55%, #6b4a2b) 0 6px,
            var(--tint) 6px 16px,
            color-mix(in srgb, var(--tint) 80%, #fff) 16px 18px,
            color-mix(in srgb, var(--tint) 55%, #6b4a2b) 18px 22px
          ),
          #6b4a2b;
        box-shadow:
          0 0 0 4px rgba(107, 74, 43, 0.6),
          0 6px 0 rgba(0, 0, 0, 0.15);
      }
      @container (orientation: portrait) {
        .field {
          background:
            repeating-linear-gradient(
              0deg,
              color-mix(in srgb, var(--tint) 55%, #6b4a2b) 0 6px,
              var(--tint) 6px 16px,
              color-mix(in srgb, var(--tint) 80%, #fff) 16px 18px,
              color-mix(in srgb, var(--tint) 55%, #6b4a2b) 18px 22px
            ),
            #6b4a2b;
        }
      }
      .shimmer {
        position: absolute;
        inset: 0;
        background: linear-gradient(
          100deg,
          transparent 30%,
          rgba(255, 255, 255, 0.22) 45%,
          transparent 60%
        );
        background-size: 250% 100%;
        animation: breeze 7s linear infinite;
      }
      @keyframes breeze {
        from {
          background-position: 120% 0;
        }
        to {
          background-position: -120% 0;
        }
      }

      /* barn: a pitched roof seen from above, a silo, a water trough */
      .yard {
        position: absolute;
        inset: 6%;
      }
      .roof {
        position: absolute;
        left: 0;
        top: 8%;
        width: 66%;
        height: 80%;
        border-radius: 4px;
        background:
          linear-gradient(
            180deg,
            color-mix(in srgb, var(--tint) 85%, #fff) 0 49%,
            color-mix(in srgb, var(--tint) 80%, #000) 51%
          ),
          var(--tint);
        box-shadow:
          12px 12px 0 rgba(20, 40, 15, 0.3),
          inset 0 0 0 4px rgba(255, 255, 255, 0.18);
      }
      .roof::after {
        content: '';
        position: absolute;
        inset: 0;
        background: repeating-linear-gradient(
          90deg,
          rgba(0, 0, 0, 0.12) 0 2px,
          transparent 2px 14px
        );
      }
      .ridge {
        position: absolute;
        left: 0;
        right: 0;
        top: calc(50% - 3px);
        height: 6px;
        background: #e9e1cf;
        z-index: 1;
      }
      .silo {
        position: absolute;
        right: 4%;
        top: 6%;
        width: 26%;
        aspect-ratio: 1;
        border-radius: 50%;
        background:
          radial-gradient(circle, #c9ced4 0 18%, transparent 19%),
          repeating-radial-gradient(circle, #9aa3ac 0 4px, #b8c0c7 4px 8px);
        box-shadow: 10px 10px 0 rgba(20, 40, 15, 0.3);
      }
      .trough {
        position: absolute;
        right: 8%;
        bottom: 12%;
        width: 18%;
        height: 10%;
        border-radius: 4px;
        background: #4fa3c7;
        box-shadow: 0 0 0 3px #7a5a3a;
      }

      /* windmill: a round stone tower, the sails turning over it */
      .mill {
        position: absolute;
        left: 50%;
        top: 50%;
        width: min(80cqw, 80cqh);
        aspect-ratio: 1;
        transform: translate(-50%, -50%);
      }
      .tower {
        position: absolute;
        inset: 30%;
        border-radius: 50%;
        background: radial-gradient(circle at 40% 35%, #e7dcc4, #a99a7c);
        box-shadow: 10px 12px 0 rgba(20, 40, 15, 0.3);
      }
      .sails {
        position: absolute;
        inset: 0;
        animation: turn 9s linear infinite;
      }
      .sails i {
        position: absolute;
        left: calc(50% - 7%);
        top: 0;
        width: 14%;
        height: 50%;
        transform-origin: 50% 100%;
        background:
          repeating-linear-gradient(
            0deg,
            rgba(80, 55, 30, 0.7) 0 2px,
            transparent 2px 9px
          ),
          rgba(245, 238, 220, 0.92);
        border: 2px solid #6b4a2b;
        border-radius: 3px 3px 0 0;
        box-shadow: 8px 10px 0 rgba(20, 40, 15, 0.22);
      }
      .sails i:nth-child(2) {
        transform: rotate(90deg);
      }
      .sails i:nth-child(3) {
        transform: rotate(180deg);
      }
      .sails i:nth-child(4) {
        transform: rotate(270deg);
      }
      .hub {
        position: absolute;
        left: 50%;
        top: 50%;
        width: 10%;
        aspect-ratio: 1;
        border-radius: 50%;
        background: #4a3523;
        transform: translate(-50%, -50%);
      }
      @keyframes turn {
        to {
          transform: rotate(360deg);
        }
      }

      /* fence: posts and two rails, along the patch's longer side */
      .rails {
        position: absolute;
        left: 0;
        right: 0;
        top: calc(50% - 9px);
        height: 18px;
        background:
          repeating-linear-gradient(90deg, #5e4127 0 8px, transparent 8px 44px),
          linear-gradient(
            180deg,
            transparent 0 3px,
            #a07a4e 3px 6px,
            transparent 6px 12px,
            #a07a4e 12px 15px,
            transparent 15px
          );
        filter: drop-shadow(6px 6px 0 rgba(20, 40, 15, 0.28));
      }
      @container (orientation: portrait) {
        .rails {
          left: calc(50% - 9px);
          right: auto;
          top: 0;
          bottom: 0;
          width: 18px;
          height: auto;
          background:
            repeating-linear-gradient(
              0deg,
              #5e4127 0 8px,
              transparent 8px 44px
            ),
            linear-gradient(
              90deg,
              transparent 0 3px,
              #a07a4e 3px 6px,
              transparent 6px 12px,
              #a07a4e 12px 15px,
              transparent 15px
            );
        }
      }

      /* hay: round bales, rolled */
      .hay .thing {
        width: 58px;
        height: 58px;
        border-radius: 50%;
        background:
          radial-gradient(circle, #c99a3e 0 12%, transparent 13%),
          repeating-radial-gradient(circle, #e8c56a 0 3px, #d4a94c 3px 6px);
        box-shadow: 8px 9px 0 rgba(20, 40, 15, 0.3);
        rotate: var(--turn);
      }

      /* flowers: little clusters, mostly the tint, some mixed in */
      .flowers .thing {
        width: 44px;
        height: 44px;
        background:
          radial-gradient(circle at 30% 30%, var(--alt) 0 6px, transparent 7px),
          radial-gradient(
            circle at 70% 35%,
            var(--tint) 0 6px,
            transparent 7px
          ),
          radial-gradient(circle at 45% 72%, var(--alt) 0 6px, transparent 7px),
          radial-gradient(circle at 50% 50%, #3f7a35 0 60%, transparent 62%);
        animation: nod 3s ease-in-out var(--d) infinite alternate;
      }
      @keyframes nod {
        to {
          transform: translate(-50%, -50%) scale(var(--s)) rotate(8deg);
        }
      }

      /* rocks: grey stones, lit from the top left */
      .rocks .thing {
        width: 50px;
        height: 36px;
        border-radius: 48% 52% 40% 60% / 55% 50% 50% 45%;
        background: radial-gradient(circle at 35% 30%, #c4c7c9, #7c8184 75%);
        box-shadow: 5px 6px 0 rgba(20, 40, 15, 0.3);
        rotate: var(--turn);
      }

      /* sheep and cows: they wander about, slowly */
      .sheep .thing,
      .cows .thing {
        animation: wander 22s ease-in-out var(--d) infinite;
      }
      .sheep .thing {
        width: 40px;
        height: 30px;
        border-radius: 50%;
        background: radial-gradient(circle at 40% 35%, #fff, #e3e0d6 70%);
        box-shadow:
          19px 0 0 -8px #2d2a26,
          4px 5px 0 rgba(20, 40, 15, 0.3);
      }
      .cows .thing {
        width: 62px;
        height: 38px;
        border-radius: 45%;
        background:
          radial-gradient(circle at 30% 40%, #2d2a26 0 8px, transparent 9px),
          radial-gradient(circle at 62% 62%, #2d2a26 0 9px, transparent 10px),
          radial-gradient(circle at 70% 25%, #2d2a26 0 5px, transparent 6px),
          #f4f1ea;
        box-shadow:
          28px 0 0 -9px #c9a48a,
          5px 6px 0 rgba(20, 40, 15, 0.3);
      }
      @keyframes wander {
        0%,
        18% {
          transform: translate(-50%, -50%) scale(var(--s));
        }
        42%,
        60% {
          transform: translate(calc(-50% + var(--dx)), calc(-50% + var(--dy)))
            scale(var(--s));
        }
        82%,
        100% {
          transform: translate(
              calc(-50% + var(--dy)),
              calc(-50% - var(--dx) / 2)
            )
            scale(var(--s));
        }
      }

      /* clouds: soft shadows, far bigger than the card, drifting across the
         whole board from top left to bottom right (put the node in a corner,
         last on the board, so the shadows pass over the cards too) */
      .clouds .thing {
        width: 420px;
        height: 240px;
        border-radius: 50%;
        background:
          radial-gradient(
            ellipse at 35% 45%,
            rgba(10, 25, 10, 0.22),
            transparent 60%
          ),
          radial-gradient(
            ellipse at 65% 55%,
            rgba(10, 25, 10, 0.18),
            transparent 62%
          );
        filter: blur(6px);
        animation: drift 90s linear infinite;
        animation-delay: calc(var(--d) * 4);
      }
      @keyframes drift {
        from {
          opacity: 0;
          transform: translate(-100%, -100%) scale(var(--s));
        }
        8%,
        88% {
          opacity: 1;
        }
        to {
          opacity: 0;
          transform: translate(560%, 380%) scale(var(--s));
        }
      }

      @media (prefers-reduced-motion: reduce) {
        .scene * {
          animation: none !important;
        }
      }
    </style>
  </template>
}

// on a board: just the patch of landscape
class OnBoard extends Component<typeof Scenery> {
  <template><Scene @model={{@model}} /></template>
}

// the card on its own: the patch on a bit of grass, and what it is
class Isolated extends Component<typeof Scenery> {
  get label() {
    return LABEL[lookOf(this.args.model?.look)];
  }
  <template>
    <article class='panel'>
      <div class='lawn'><Scene @model={{@model}} /></div>
      <h2>{{@model.cardTitle}}</h2>
      <p>{{this.label}}. Scenery: put it on a board with Frame set to Bare and
        it becomes part of the background. Looks: trees, pond, crops, barn,
        windmill, fence, hay, flowers, rocks, sheep, cows, clouds.</p>
    </article>
    <style scoped>
      .panel {
        height: 100%;
        min-height: 420px;
        display: grid;
        grid-template-rows: minmax(280px, 1fr) auto auto;
        gap: 10px;
        padding: 20px;
        background: #0d0f12;
        color: #e6e8ec;
        font-family: system-ui, sans-serif;
        overflow: hidden;
      }
      .lawn {
        position: relative;
        border-radius: 14px;
        background: #5f8d4e;
        overflow: hidden;
        padding: 16px;
      }
      h2 {
        margin: 0;
        font-size: 18px;
      }
      p {
        margin: 0;
        font-size: 13px;
        line-height: 1.5;
        color: #8b919c;
      }
    </style>
  </template>
}

export class Scenery extends CardDef {
  static displayName = 'Scenery';
  static icon = TreesIcon;
  // set dressing: none of its fields are ports on a Card Cascade board, and
  // with Frame set to Bare its shadows (and clouds) may spill past the card
  static cascadeSpill = true;
  static cascadeHide = ['title', 'look', 'colour', 'count'];

  @field title = contains(StringField);
  // trees, pond, crops, barn, windmill, fence, hay, flowers, rocks, sheep,
  // cows or clouds
  @field look = contains(StringField);
  // tints crops, the barn roof and flowers (any CSS colour)
  @field colour = contains(StringField);
  // how many trees, bales, flowers, rocks, sheep, cows or clouds
  @field count = contains(NumberField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: Scenery) {
      return this.title?.trim() || LABEL[lookOf(this.look)];
    },
  });

  static isolated = Isolated;
  static embedded = OnBoard;
  static fitted = OnBoard;
}
