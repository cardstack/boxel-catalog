// Supply chain: goods-moving cards for Card Cascade's Simulate mode.
// Orchard grows crates, Depot stores and passes them on, Shop sells them.
// Each lists its goods fields in static cascadeGoods, so a wire between two
// goods fields moves stock in trucks instead of copying a number.
//
// They're drawn as game pieces seen from above: a plot of trees, a warehouse
// roof, a shop front, each with a small nameplate. Put them in nodes with
// Frame: Bare and they sit straight on the board's grass (their shadows may
// spill past the card: static cascadeSpill).
//
// They can be played, too. Hover a piece for its controls: a depot can hold
// its stock or favour one of its roads (the board asks it through
// cascadeGives), a shop sets its price (dearer sells slower but earns more
// coins), an orchard can rush a harvest. Each control is also a card action
// in the page-wide registry, so an AI host, or another player, can make the
// same moves.
import { CardDef, Component, field, contains } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import { tracked } from '@glimmer/tracking';
import { modifier } from 'ember-modifier';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { eq } from '@cardstack/boxel-ui/helpers';
import { cardActions, type ActionCard } from '../card-actions';
import { htmlSafe } from '@ember/template';
import { concat } from '@ember/helper';
import TreePalmIcon from '@cardstack/boxel-icons/tree-palm';
import FactoryIcon from '@cardstack/boxel-icons/factory';
import StoreIcon from '@cardstack/boxel-icons/store';

const HEX = /^#[0-9a-f]{3,8}$/i;
const n0 = (v: unknown) => Math.max(0, Math.floor(Number(v) || 0));
const pct = (v: unknown, cap: unknown) =>
  Math.max(
    0,
    Math.min(100, ((Number(v) || 0) / Math.max(1, Number(cap) || 1)) * 100),
  );

// how many of `slots` are filled, for a stock out of a capacity
const filled = (stock: unknown, cap: unknown, slots: number) =>
  Math.round((pct(stock, cap) / 100) * slots);

// what a piece is doing in play that isn't saved: the roads a depot has
// learnt, an orchard's harvest rush. Kept per card instance.
class Play {
  @tracked routes: { key: string; title: string }[] = [];
  @tracked rushLeft = 0;
  @tracked rushCool = 0;
  // the game master's effects, counted down in play seconds:
  // an orchard's growth or a shop's custom times a factor; a depot's shut roads
  @tracked factor = 1;
  @tracked factorLeft = 0;
  @tracked shut: Record<string, number> = {};
}
const PLAY = new WeakMap<object, Play>();
const playOf = (card: object): Play => {
  let p = PLAY.get(card);
  if (!p) PLAY.set(card, (p = new Play()));
  return p;
};
// run an effect's clock down; back to normal when it runs out
const runDown = (play: Play, seconds: number) => {
  if (play.factorLeft <= 0) return 1;
  play.factorLeft = Math.max(0, play.factorLeft - seconds);
  if (!play.factorLeft) play.factor = 1;
  return play.factor;
};
const setFactor = (card: object, factor: number, seconds: number) => {
  const play = playOf(card);
  play.factor = factor;
  play.factorLeft = seconds;
};
// what a factor looks like on the piece's tag
const effectTag = (play: Play, up: string, down: string) =>
  play.factorLeft > 0 && play.factor !== 1 ? (play.factor > 1 ? up : down) : '';
const RUSH_SECONDS = 10;
const RUSH_COOLDOWN = 30;
const BASE_PRICE = 3;

// join the card registry after this render (joining mid-render makes the
// other cards re-render while this one is still rendering)
function joinActions(entry: ActionCard | null) {
  if (!entry) return () => undefined;
  let off: (() => void) | null = null;
  let gone = false;
  queueMicrotask(() => {
    if (!gone) off = cardActions.register(entry);
  });
  return () => {
    gone = true;
    off?.();
  };
}
const priceOf = (shop: any) =>
  Math.max(1, Math.min(9, Math.round(Number(shop?.price) || BASE_PRICE)));
const idOf = (card: unknown) => String((card as any)?.id ?? '');

const FRUIT: Record<string, string> = {
  apple: '🍎',
  apples: '🍎',
  orange: '🍊',
  oranges: '🍊',
  pear: '🍐',
  pears: '🍐',
  lemon: '🍋',
  lemons: '🍋',
  peach: '🍑',
  peaches: '🍑',
  cherry: '🍒',
  cherries: '🍒',
  banana: '🍌',
  bananas: '🍌',
  grape: '🍇',
  grapes: '🍇',
  mango: '🥭',
  mangoes: '🥭',
  strawberry: '🍓',
  strawberries: '🍓',
  melon: '🍈',
  watermelon: '🍉',
  kiwi: '🥝',
  coconut: '🥥',
};
const fruitOf = (product: unknown) =>
  FRUIT[
    String(product ?? '')
      .trim()
      .toLowerCase()
  ] ?? '🧺';

// ---- Orchard ----------------------------------------------------------------

class OrchardView extends Component<typeof Orchard> {
  get colour() {
    const c = this.args.model?.colour;
    return c && HEX.test(c) ? c : '#d94f3d';
  }
  get stock() {
    return n0(this.args.model?.stock);
  }
  get grown() {
    return n0(this.args.model?.grown);
  }
  get fruit() {
    return fruitOf(this.args.model?.product);
  }
  get full() {
    return this.stock >= n0(this.args.model?.capacity || 60);
  }
  get play() {
    return playOf(this.args.model as object);
  }
  get rushing() {
    return this.play.rushLeft > 0;
  }
  get weather() {
    return effectTag(this.play, '☀ BUMPER', '⛈ STORM');
  }
  get rushLabel() {
    if (this.rushing) return `Rushing · ${Math.ceil(this.play.rushLeft)}s`;
    if (this.play.rushCool > 0)
      return `Rush ready in ${Math.ceil(this.play.rushCool)}s`;
    return '🧺 Harvest rush';
  }
  rush = () => (this.args.model as any)?.rush?.();
  register = modifier(() => {
    // eslint-disable-next-line @typescript-eslint/no-this-alias
    const me = this;
    const model = this.args.model as any;
    const id = idOf(model);
    return joinActions(
      id
        ? {
            id,
            get title() {
              return me.args.model?.cardTitle || 'Orchard';
            },
            kind: 'orchard: grows crates of fruit for the trucks (a game piece in a supply-chain simulation)',
            status: () =>
              `${me.stock} crates ready${me.rushing ? ', rushing a harvest' : me.play.rushCool > 0 ? `, rush ready in ${Math.ceil(me.play.rushCool)}s` : ', rush ready'}`,
            state: () => ({
              stock: me.stock,
              rushing: me.rushing,
              rushCool: Math.ceil(me.play.rushCool),
            }),
            actions: [
              {
                name: 'rush',
                description: `grow three times as fast for ${RUSH_SECONDS} seconds of play; then it needs ${RUSH_COOLDOWN} seconds to be ready again`,
                run: () => {
                  if (!model.rush()) throw new Error('not ready yet');
                },
              },
              {
                name: 'weather',
                description:
                  "the game master's: weather over this orchard. factor 0.2 to 3 times its growth (a storm 0.4, a bumper crop 2.5) for some seconds of play",
                params: {
                  factor: { type: 'number', min: 0.2, max: 3 },
                  seconds: { type: 'number', min: 5, max: 60 },
                },
                run: (a: any) =>
                  setFactor(
                    model,
                    Number(a.factor) || 1,
                    Number(a.seconds) || 20,
                  ),
              },
            ],
          }
        : null,
    );
  });
  // 12 trees; the more crates are waiting, the more trees are picked bare
  get trees() {
    const picked =
      12 - filled(this.args.model?.stock, this.args.model?.capacity || 60, 12);
    return Array.from({ length: 12 }, (_v, i) => ({
      ripe: i % 5 !== 3 || i < 12 - picked,
      style: htmlSafe(`--fruit:${this.colour};--sway:${(i % 4) * 0.35}s;`),
    }));
  }
  // the crate stack by the gate: one crate for every few waiting
  get crates() {
    return Array.from(
      {
        length: filled(
          this.args.model?.stock,
          this.args.model?.capacity || 60,
          9,
        ),
      },
      () => htmlSafe(`--crate:${this.colour}`),
    );
  }
  <template>
    <article
      class='piece orchard {{if this.rushing "rushing"}}'
      aria-label='{{@model.cardTitle}}: {{this.stock}} crates ready'
      {{this.register}}
    >
      <div class='controls'>
        <button
          type='button'
          class={{if this.rushing 'on'}}
          disabled={{if this.rushing true (if this.play.rushCool true false)}}
          {{on 'click' this.rush}}
        >{{this.rushLabel}}</button>
      </div>
      <div class='plot' aria-hidden='true'>
        {{#each this.trees as |t|}}
          <i class='tree {{if t.ripe "ripe"}}' style={{t.style}}></i>
        {{/each}}
        <span class='stack'>
          {{#each this.crates as |c|}}<i class='crate' style={{c}}></i>{{/each}}
        </span>
      </div>
      {{#if this.weather}}<span class='tag fx'>{{this.weather}}</span>{{else if
        this.rushing
      }}<span class='tag rush'>RUSH</span>{{else if this.full}}<span
          class='tag full'
        >FULL</span>{{/if}}
      <div class='plate'>
        <strong class='name'>{{this.fruit}}
          {{if @model.name @model.name 'An orchard'}}</strong>
        <span>{{this.stock}} ready · {{this.grown}} grown</span>
      </div>
    </article>
    <style scoped>
      .controls {
        position: absolute;
        left: 50%;
        top: 34px;
        transform: translateX(-50%);
        z-index: 2;
        display: flex;
        flex-wrap: wrap;
        justify-content: center;
        gap: 4px;
        width: max-content;
        max-width: 100%;
        opacity: 0;
        pointer-events: none;
        transition: opacity 0.15s;
      }
      .piece:hover .controls,
      .piece:focus-within .controls {
        opacity: 1;
        pointer-events: auto;
      }
      .controls button {
        padding: 7px 13px;
        border: 0;
        border-radius: 999px;
        background: rgba(24, 28, 22, 0.92);
        color: #fff;
        font:
          700 18px/1.2 system-ui,
          sans-serif;
        box-shadow: 0 3px 0 rgba(0, 0, 0, 0.3);
        cursor: pointer;
        white-space: nowrap;
      }
      .controls button:hover {
        background: #2f3a28;
      }
      .controls button.on {
        background: #ffd34d;
        color: #3a2a00;
      }
      .controls button:disabled {
        opacity: 0.55;
        cursor: default;
      }
      .controls .what {
        padding: 7px 13px;
        border-radius: 999px;
        background: rgba(255, 255, 255, 0.92);
        color: #24301c;
        font:
          800 18px/1.2 system-ui,
          sans-serif;
        font-variant-numeric: tabular-nums;
      }
      .plot {
        position: relative;
        height: 100%;
        display: grid;
        grid-template-columns: repeat(4, 1fr);
        grid-template-rows: repeat(3, 1fr);
        gap: 6px;
        padding: 12px 54px 12px 12px;
        box-sizing: border-box;
        border-radius: 18px;
        background:
          repeating-linear-gradient(
            90deg,
            rgba(0, 0, 0, 0.06) 0 2px,
            transparent 2px 22px
          ),
          #7a5a3a;
        border: 5px solid #8a6a45;
        box-shadow:
          inset 0 0 0 3px rgba(0, 0, 0, 0.12),
          0 8px 0 rgba(0, 0, 0, 0.18);
      }
      .tree {
        place-self: center;
        width: 100%;
        max-width: 54px;
        aspect-ratio: 1;
        border-radius: 50%;
        background: radial-gradient(circle at 35% 30%, #5fa557, #2f6b34 70%);
        box-shadow: 0 6px 0 rgba(0, 0, 0, 0.25);
        animation: sway 3.2s ease-in-out var(--sway) infinite alternate;
      }
      .tree.ripe {
        background:
          radial-gradient(
            circle at 28% 34%,
            var(--fruit) 0 5px,
            transparent 6px
          ),
          radial-gradient(
            circle at 66% 26%,
            var(--fruit) 0 5px,
            transparent 6px
          ),
          radial-gradient(
            circle at 58% 66%,
            var(--fruit) 0 5px,
            transparent 6px
          ),
          radial-gradient(
            circle at 30% 72%,
            var(--fruit) 0 4px,
            transparent 5px
          ),
          radial-gradient(circle at 35% 30%, #5fa557, #2f6b34 70%);
      }
      @keyframes sway {
        to {
          transform: rotate(4deg) scale(1.03);
        }
      }
      .stack {
        position: absolute;
        right: 8px;
        top: 12px;
        bottom: 12px;
        width: 36px;
        display: flex;
        flex-direction: column-reverse;
        gap: 3px;
      }
      .stack .crate {
        height: 13px;
        border-radius: 2px;
        background: linear-gradient(#c79a5e, #a87a43);
        box-shadow:
          inset 0 -4px 0 var(--crate),
          0 2px 0 rgba(0, 0, 0, 0.25);
      }
      .full {
        background: #ffd34d;
        color: #3a2a00;
      }
      .rush {
        background: #ff8a3d;
        color: #2a1200;
      }
      .fx {
        background: #fff;
        color: #24301c;
      }
      .rushing .tree {
        animation-duration: 0.5s;
      }

      .piece {
        position: relative;
        height: 100%;
        box-sizing: border-box;
        padding: 6px 6px 64px;
        font-family: var(--font-sans, 'Inter', system-ui, sans-serif);
        color: #fff;
      }
      .plate {
        position: absolute;
        left: 50%;
        bottom: 4px;
        transform: translateX(-50%);
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 1px;
        max-width: calc(100% - 8px);
        padding: 6px 14px 6px 12px;
        border-radius: 12px;
        background: rgba(24, 28, 22, 0.82);
        box-shadow: 0 3px 0 rgba(0, 0, 0, 0.25);
        white-space: nowrap;
      }
      .plate .name {
        font-size: 19px;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .plate span {
        font-size: 15px;
        color: #d9e4c8;
        font-variant-numeric: tabular-nums;
      }
      .tag {
        position: absolute;
        top: -4px;
        right: 2px;
        padding: 3px 9px;
        border-radius: 999px;
        font:
          800 12px/1.2 system-ui,
          sans-serif;
        letter-spacing: 0.04em;
        box-shadow: 0 2px 0 rgba(0, 0, 0, 0.25);
      }
      @media (prefers-reduced-motion: reduce) {
        * {
          animation: none !important;
        }
      }
    </style>
  </template>
}

export class Orchard extends CardDef {
  static displayName = 'Orchard';
  static icon = TreePalmIcon;
  // a game piece: on a bare node its shadow may spill past the card
  static cascadeSpill = true;
  static cascadeGoods = ['stock'];

  @field name = contains(StringField);
  @field product = contains(StringField);
  // the crate colour, carried by its trucks
  @field colour = contains(StringField);
  // crates grown a second
  @field rate = contains(NumberField);
  @field capacity = contains(NumberField);
  @field stock = contains(NumberField);
  @field grown = contains(NumberField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: Orchard) {
      return this.name || 'Orchard';
    },
  });

  cascadeTick(seconds: number) {
    const play = playOf(this);
    let boost = 1;
    if (play.rushLeft > 0) {
      boost = 3;
      play.rushLeft = Math.max(0, play.rushLeft - seconds);
      if (!play.rushLeft) play.rushCool = RUSH_COOLDOWN;
    } else if (play.rushCool > 0)
      play.rushCool = Math.max(0, play.rushCool - seconds);
    boost *= runDown(play, seconds);
    const cap = this.capacity || 60;
    const stock = Number(this.stock) || 0;
    if (stock >= cap) return;
    const add = Math.min(cap - stock, (this.rate || 1) * boost * seconds);
    this.stock = stock + add;
    this.grown = (Number(this.grown) || 0) + add;
  }
  cascadeColour() {
    return this.colour;
  }
  // a harvest rush (only while simulating does it grow anything); false if
  // one is running or it isn't ready again yet
  rush() {
    const play = playOf(this);
    if (play.rushLeft > 0 || play.rushCool > 0) return false;
    play.rushLeft = RUSH_SECONDS;
    return true;
  }

  static isolated = OrchardView;
  static embedded = OrchardView;
  static fitted = OrchardView;
}

// ---- Depot ------------------------------------------------------------------

class DepotView extends Component<typeof Depot> {
  get stock() {
    return n0(this.args.model?.stock);
  }
  get handled() {
    return n0(this.args.model?.handled);
  }
  // pallets on the loading apron, one per few in store
  get pallets() {
    return Array.from(
      { length: 8 },
      (_v, i) =>
        i < filled(this.args.model?.stock, this.args.model?.capacity || 200, 8),
    );
  }
  get play() {
    return playOf(this.args.model as object);
  }
  get hold() {
    return !!this.args.model?.hold;
  }
  get favour() {
    return String(this.args.model?.favour ?? '');
  }
  get favourTitle() {
    return this.play.routes.find((r) => r.key === this.favour)?.title ?? '';
  }
  // roads the game master has shut, as a tag
  get shutNote() {
    const keys = Object.keys(this.play.shut);
    if (!keys.length) return '';
    const names = keys.map((k) =>
      this.short(this.play.routes.find((r) => r.key === k)?.title ?? k),
    );
    return `✖ ${names.join(', ')} shut`;
  }
  get sending() {
    if (this.hold) return 'holding everything';
    return this.favourTitle
      ? `favouring ${this.favourTitle}`
      : 'sending to every road';
  }
  toggleHold = () => {
    const m = this.args.model as any;
    if (m) m.hold = !m.hold;
  };
  pick = (key: string) => {
    const m = this.args.model as any;
    if (m) m.favour = m.favour === key ? null : key;
  };
  short = (t: string) => t.split(/\s+/)[0];
  register = modifier(() => {
    // eslint-disable-next-line @typescript-eslint/no-this-alias
    const me = this;
    const model = this.args.model as any;
    const id = idOf(model);
    return joinActions(
      id
        ? {
            id,
            get title() {
              return me.args.model?.cardTitle || 'Depot';
            },
            kind: "depot: stores crates and sends them on down its roads; it decides which road gets them (a game piece in a supply-chain simulation, a player's seat)",
            status: () =>
              `${me.stock} in store, ${me.sending}${me.shutNote ? ` (${me.shutNote})` : ''}; roads to ${me.play.routes.map((r) => r.title).join(', ') || 'nowhere yet (start the simulation)'}`,
            state: () => ({
              stock: me.stock,
              hold: me.hold,
              favour: me.favourTitle || null,
              roads: me.play.routes.map((r) => r.title),
            }),
            actions: [
              {
                name: 'close',
                description:
                  "the game master's: shut the road to a place for some seconds of play (road works, a flood); nothing goes down it",
                params: {
                  road: {
                    type: 'string',
                    description: 'where the road goes, e.g. Harbour Market',
                  },
                  seconds: { type: 'number', min: 5, max: 60 },
                },
                run: (a: any) => {
                  const q = String(a.road ?? '')
                    .trim()
                    .toLowerCase();
                  const r = me.play.routes.find(
                    (x) =>
                      x.key.toLowerCase() === q ||
                      x.title.toLowerCase().includes(q),
                  );
                  if (!r)
                    throw new Error(
                      `no road to ${a.road}; roads go to ${me.play.routes.map((x) => x.title).join(', ') || 'nowhere yet'}`,
                    );
                  me.play.shut = {
                    ...me.play.shut,
                    [r.key]: Number(a.seconds) || 20,
                  };
                },
              },
              {
                name: 'hold',
                description: 'stop sending anything out (stock builds up)',
                run: () => (model.hold = true),
              },
              {
                name: 'release',
                description: 'start sending again',
                run: () => (model.hold = false),
              },
              {
                name: 'favour',
                description:
                  "send first down the road to this place; the other roads only get what's left over the reserve (40% of the store). Leave road out to send to every road alike",
                params: {
                  road: {
                    type: 'string',
                    description: 'where the road goes, e.g. Harbour Market',
                  },
                },
                run: (a: any) => {
                  const q = String(a.road ?? '')
                    .trim()
                    .toLowerCase();
                  if (!q) return (model.favour = null);
                  const r = me.play.routes.find(
                    (x) =>
                      x.key.toLowerCase() === q ||
                      x.title.toLowerCase().includes(q),
                  );
                  if (!r)
                    throw new Error(
                      `no road to ${a.road}; roads go to ${me.play.routes.map((x) => x.title).join(', ') || 'nowhere yet'}`,
                    );
                  model.favour = r.key;
                  return undefined;
                },
              },
            ],
          }
        : null,
    );
  });
  <template>
    <article
      class='piece depot'
      aria-label='{{@model.cardTitle}}: {{this.stock}} in store, {{this.sending}}'
      {{this.register}}
    >
      <div class='controls'>
        <button
          type='button'
          class={{if this.hold 'on'}}
          {{on 'click' this.toggleHold}}
        >{{if this.hold '▶ Release' '⏸ Hold'}}</button>
        {{#each this.play.routes as |r|}}
          <button
            type='button'
            class={{if (eq r.key this.favour) 'on'}}
            title='Send first to {{r.title}}'
            {{on 'click' (fn this.pick r.key)}}
          >→ {{this.short r.title}}</button>
        {{/each}}
      </div>
      {{#if this.shutNote}}<span
          class='tag held'
        >{{this.shutNote}}</span>{{else if this.hold}}<span
          class='tag held'
        >HOLD</span>{{else if this.favourTitle}}<span class='tag fav'>→
          {{this.short this.favourTitle}}</span>{{/if}}
      <div class='yard' aria-hidden='true'>
        <div class='roof'><span>{{if
              @model.name
              @model.name
              'Depot'
            }}</span></div>
        <div class='apron'>
          {{#each this.pallets as |on|}}<i
              class='pallet {{if on "on"}}'
            ></i>{{/each}}
        </div>
      </div>
      <div class='plate'>
        <strong class='name'>🏭
          {{if @model.name @model.name 'A depot'}}</strong>
        <span>{{this.stock}} in store · {{this.handled}} handled</span>
      </div>
    </article>
    <style scoped>
      .controls {
        position: absolute;
        left: 50%;
        top: 34px;
        transform: translateX(-50%);
        z-index: 2;
        display: flex;
        flex-wrap: wrap;
        justify-content: center;
        gap: 4px;
        width: max-content;
        max-width: 100%;
        opacity: 0;
        pointer-events: none;
        transition: opacity 0.15s;
      }
      .piece:hover .controls,
      .piece:focus-within .controls {
        opacity: 1;
        pointer-events: auto;
      }
      .controls button {
        padding: 7px 13px;
        border: 0;
        border-radius: 999px;
        background: rgba(24, 28, 22, 0.92);
        color: #fff;
        font:
          700 18px/1.2 system-ui,
          sans-serif;
        box-shadow: 0 3px 0 rgba(0, 0, 0, 0.3);
        cursor: pointer;
        white-space: nowrap;
      }
      .controls button:hover {
        background: #2f3a28;
      }
      .controls button.on {
        background: #ffd34d;
        color: #3a2a00;
      }
      .controls button:disabled {
        opacity: 0.55;
        cursor: default;
      }
      .controls .what {
        padding: 7px 13px;
        border-radius: 999px;
        background: rgba(255, 255, 255, 0.92);
        color: #24301c;
        font:
          800 18px/1.2 system-ui,
          sans-serif;
        font-variant-numeric: tabular-nums;
      }
      .yard {
        height: 100%;
        display: grid;
        grid-template-rows: 1fr auto;
        border-radius: 10px;
        background: #b9b4a6;
        border: 4px solid #a49e8e;
        box-shadow: 0 8px 0 rgba(0, 0, 0, 0.18);
        overflow: hidden;
      }
      .roof {
        position: relative;
        margin: 10px 10px 0;
        display: grid;
        place-items: center;
        border-radius: 6px 6px 0 0;
        background:
          linear-gradient(
            90deg,
            transparent calc(50% - 2px),
            rgba(0, 0, 0, 0.18) calc(50% - 2px) calc(50% + 2px),
            transparent calc(50% + 2px)
          ),
          repeating-linear-gradient(0deg, #8d98a3 0 9px, #7f8a95 9px 18px);
        box-shadow: 0 6px 0 rgba(0, 0, 0, 0.22);
      }
      .roof span {
        padding: 2px 8px;
        font:
          900 15px/1.2 system-ui,
          sans-serif;
        letter-spacing: 0.12em;
        text-transform: uppercase;
        color: rgba(255, 255, 255, 0.75);
        background: rgba(60, 66, 74, 0.55);
        border-radius: 3px;
      }
      .held {
        background: #ff6b5a;
        color: #2a0600;
      }
      .fav {
        background: #ffd34d;
        color: #3a2a00;
      }
      .apron {
        display: grid;
        grid-template-columns: repeat(8, 1fr);
        gap: 5px;
        padding: 10px 12px;
        background: repeating-linear-gradient(
          90deg,
          #c9c3b3 0 34px,
          #f0d46a 34px 37px
        );
      }
      .pallet {
        aspect-ratio: 1;
        border-radius: 2px;
        background: repeating-linear-gradient(#b08a5a 0 3px, #8d6a40 3px 5px);
        opacity: 0.25;
      }
      .pallet.on {
        opacity: 1;
        background: linear-gradient(#d9a05b, #b27a3c);
        box-shadow: 0 2px 0 rgba(0, 0, 0, 0.3);
      }

      .piece {
        position: relative;
        height: 100%;
        box-sizing: border-box;
        padding: 6px 6px 64px;
        font-family: var(--font-sans, 'Inter', system-ui, sans-serif);
        color: #fff;
      }
      .plate {
        position: absolute;
        left: 50%;
        bottom: 4px;
        transform: translateX(-50%);
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 1px;
        max-width: calc(100% - 8px);
        padding: 6px 14px 6px 12px;
        border-radius: 12px;
        background: rgba(24, 28, 22, 0.82);
        box-shadow: 0 3px 0 rgba(0, 0, 0, 0.25);
        white-space: nowrap;
      }
      .plate .name {
        font-size: 19px;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .plate span {
        font-size: 15px;
        color: #d9e4c8;
        font-variant-numeric: tabular-nums;
      }
      .tag {
        position: absolute;
        top: -4px;
        right: 2px;
        padding: 3px 9px;
        border-radius: 999px;
        font:
          800 12px/1.2 system-ui,
          sans-serif;
        letter-spacing: 0.04em;
        box-shadow: 0 2px 0 rgba(0, 0, 0, 0.25);
      }
      @media (prefers-reduced-motion: reduce) {
        * {
          animation: none !important;
        }
      }
    </style>
  </template>
}

export class Depot extends CardDef {
  static displayName = 'Depot';
  static icon = FactoryIcon;
  // a game piece: on a bare node its shadow may spill past the card
  static cascadeSpill = true;
  static cascadeGoods = ['stock'];
  // play settings, not ports
  static cascadeHide = ['hold', 'favour'];

  @field name = contains(StringField);
  @field capacity = contains(NumberField);
  @field stock = contains(NumberField);
  @field handled = contains(NumberField);
  // send nothing out
  @field hold = contains(BooleanField);
  // the board key of the place it sends to first (its other roads only get
  // what's over the reserve)
  @field favour = contains(StringField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: Depot) {
      return this.name || 'Depot';
    },
  });

  // room left, counting what's already on the way
  cascadeWants(_port: string, onTheWay: number) {
    return (this.capacity || 200) - (Number(this.stock) || 0) - onTheWay;
  }
  cascadeReceive(_port: string, amount: number) {
    this.stock = (Number(this.stock) || 0) + amount;
    this.handled = (Number(this.handled) || 0) + amount;
  }
  // how much it will send down the road to `to` now; it learns its roads
  // from being asked
  cascadeGives(_port: string, to: { key: string; title: string }) {
    const play = playOf(this);
    if (!play.routes.some((r) => r.key === to.key))
      play.routes = [...play.routes, { key: to.key, title: to.title }];
    if (this.hold || play.shut[to.key]) return 0;
    const stock = Number(this.stock) || 0;
    const fav = this.favour;
    if (!fav || fav === to.key || !play.routes.some((r) => r.key === fav))
      return stock;
    return Math.max(0, stock - (this.capacity || 200) * 0.4);
  }
  // shut roads open again when their time is up
  cascadeTick(seconds: number) {
    const play = playOf(this);
    const keys = Object.keys(play.shut);
    if (!keys.length) return;
    const next: Record<string, number> = {};
    for (const k of keys) {
      const left = play.shut[k] - seconds;
      if (left > 0) next[k] = left;
    }
    play.shut = next;
  }

  static isolated = DepotView;
  static embedded = DepotView;
  static fitted = DepotView;
}

// ---- Shop -------------------------------------------------------------------

class ShopView extends Component<typeof Shop> {
  get awning() {
    const c = this.args.model?.awning;
    return htmlSafe(`--awning:${c && HEX.test(c) ? c : '#2f7fc1'}`);
  }
  get shelf() {
    return n0(this.args.model?.shelf);
  }
  get sold() {
    return n0(this.args.model?.sold);
  }
  get empty() {
    return this.shelf < 1;
  }
  get price() {
    return priceOf(this.args.model);
  }
  get earned() {
    return n0(this.args.model?.earned);
  }
  get crowd() {
    return effectTag(playOf(this.args.model as object), '🎪 BUSY', '☔ QUIET');
  }
  setPrice = (step: number) => {
    const m = this.args.model as any;
    if (m) m.price = Math.max(1, Math.min(9, this.price + step));
  };
  cheaper = () => this.setPrice(-1);
  dearer = () => this.setPrice(1);
  register = modifier(() => {
    // eslint-disable-next-line @typescript-eslint/no-this-alias
    const me = this;
    const model = this.args.model as any;
    const id = idOf(model);
    return joinActions(
      id
        ? {
            id,
            get title() {
              return me.args.model?.cardTitle || 'Shop';
            },
            kind: 'shop: sells crates off its shelf and earns coins (a game piece in a supply-chain simulation)',
            status: () =>
              `${me.shelf} on the shelf, ${me.sold} sold, ${me.earned} coins earned, price ${me.price} coins a crate`,
            state: () => ({
              shelf: me.shelf,
              sold: me.sold,
              earned: me.earned,
              price: me.price,
            }),
            actions: [
              {
                name: 'crowd',
                description:
                  "the game master's: more or fewer shoppers at this shop. factor 0.3 to 3 times its custom (a market day 2.5, a rainy day 0.5) for some seconds of play",
                params: {
                  factor: { type: 'number', min: 0.3, max: 3 },
                  seconds: { type: 'number', min: 5, max: 60 },
                },
                run: (a: any) =>
                  setFactor(
                    model,
                    Number(a.factor) || 1,
                    Number(a.seconds) || 20,
                  ),
              },
              {
                name: 'price',
                description: `set the price of a crate in coins (${BASE_PRICE} is normal): dearer sells slower but earns more on each`,
                params: { coins: { type: 'number', min: 1, max: 9 } },
                run: (a: any) => (model.price = Math.round(Number(a.coins))),
              },
            ],
          }
        : null,
    );
  });
  // produce boxes in the window, one per few on the shelf
  get boxes() {
    return Array.from(
      { length: 6 },
      (_v, i) =>
        i < filled(this.args.model?.shelf, this.args.model?.shelfSize || 30, 6),
    );
  }
  <template>
    <article
      class='piece shop {{if this.empty "empty"}}'
      style={{this.awning}}
      {{this.register}}
      aria-label='{{@model.cardTitle}}: {{if
        this.empty
        "shelves empty"
        (concat this.shelf " on the shelf")
      }}'
    >
      <div class='controls'>
        <button
          type='button'
          aria-label='Lower the price'
          disabled={{eq this.price 1}}
          {{on 'click' this.cheaper}}
        >−</button>
        <span class='what'>🪙 {{this.price}} a crate</span>
        <button
          type='button'
          aria-label='Raise the price'
          disabled={{eq this.price 9}}
          {{on 'click' this.dearer}}
        >+</button>
      </div>
      <div class='lot' aria-hidden='true'>
        <div class='roof'></div>
        <div class='awning'></div>
        <div class='window'>
          {{#each this.boxes as |on|}}<i
              class='box {{if on "on"}}'
            ></i>{{/each}}
        </div>
        <i class='sign'></i>
      </div>
      {{#if this.crowd}}<span class='tag fx'>{{this.crowd}}</span>{{else if
        this.empty
      }}<span class='tag out'>SOLD OUT</span>{{/if}}
      <div class='plate'>
        <strong class='name'>🏪 {{if @model.name @model.name 'A shop'}}</strong>
        <span>{{this.shelf}} on shelf · 🪙 {{this.earned}}</span>
      </div>
    </article>
    <style scoped>
      .controls {
        position: absolute;
        left: 50%;
        top: 34px;
        transform: translateX(-50%);
        z-index: 2;
        display: flex;
        flex-wrap: wrap;
        justify-content: center;
        gap: 4px;
        width: max-content;
        max-width: 100%;
        opacity: 0;
        pointer-events: none;
        transition: opacity 0.15s;
      }
      .piece:hover .controls,
      .piece:focus-within .controls {
        opacity: 1;
        pointer-events: auto;
      }
      .controls button {
        padding: 7px 13px;
        border: 0;
        border-radius: 999px;
        background: rgba(24, 28, 22, 0.92);
        color: #fff;
        font:
          700 18px/1.2 system-ui,
          sans-serif;
        box-shadow: 0 3px 0 rgba(0, 0, 0, 0.3);
        cursor: pointer;
        white-space: nowrap;
      }
      .controls button:hover {
        background: #2f3a28;
      }
      .controls button.on {
        background: #ffd34d;
        color: #3a2a00;
      }
      .controls button:disabled {
        opacity: 0.55;
        cursor: default;
      }
      .controls .what {
        padding: 7px 13px;
        border-radius: 999px;
        background: rgba(255, 255, 255, 0.92);
        color: #24301c;
        font:
          800 18px/1.2 system-ui,
          sans-serif;
        font-variant-numeric: tabular-nums;
      }
      .lot {
        position: relative;
        height: 100%;
        display: grid;
        grid-template-rows: 1fr 22px auto;
        border-radius: 10px;
        background: #d8cdb6;
        border: 4px solid #c4b89d;
        box-shadow: 0 8px 0 rgba(0, 0, 0, 0.18);
        overflow: hidden;
      }
      .roof {
        margin: 10px 10px 0;
        border-radius: 6px 6px 0 0;
        background:
          linear-gradient(
            90deg,
            transparent calc(50% - 3px),
            rgba(255, 255, 255, 0.18) calc(50% - 3px) calc(50% + 3px),
            transparent calc(50% + 3px)
          ),
          repeating-linear-gradient(0deg, #b8573f 0 8px, #a24a35 8px 16px);
        box-shadow: inset 0 -6px 0 rgba(0, 0, 0, 0.15);
      }
      .awning {
        margin: 0 4px;
        background: repeating-linear-gradient(
          90deg,
          var(--awning) 0 16px,
          #fff 16px 32px
        );
        border-radius: 0 0 10px 10px;
        box-shadow: 0 5px 0 rgba(0, 0, 0, 0.2);
      }
      .window {
        display: grid;
        grid-template-columns: repeat(6, 1fr);
        gap: 5px;
        margin: 10px 14px 12px;
        padding: 6px;
        border-radius: 4px;
        background: #3c4b57;
      }
      .box {
        aspect-ratio: 1.3;
        border-radius: 2px;
        background: rgba(255, 255, 255, 0.08);
      }
      .box.on {
        background:
          radial-gradient(circle at 35% 40%, #f2b45a 0 4px, transparent 5px),
          radial-gradient(circle at 68% 60%, #e2733f 0 4px, transparent 5px),
          #9b6b3a;
      }
      .sign {
        position: absolute;
        left: 8px;
        bottom: 8px;
        width: 14px;
        height: 18px;
        border-radius: 2px;
        background: #f6f1e4;
        box-shadow: 0 2px 0 rgba(0, 0, 0, 0.3);
      }
      .fx {
        background: #fff;
        color: #24301c;
      }
      .out {
        background: #e0503a;
        color: #fff;
        animation: blink 1.2s ease-in-out infinite alternate;
      }
      @keyframes blink {
        to {
          transform: scale(1.08);
        }
      }

      .piece {
        position: relative;
        height: 100%;
        box-sizing: border-box;
        padding: 6px 6px 64px;
        font-family: var(--font-sans, 'Inter', system-ui, sans-serif);
        color: #fff;
      }
      .plate {
        position: absolute;
        left: 50%;
        bottom: 4px;
        transform: translateX(-50%);
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 1px;
        max-width: calc(100% - 8px);
        padding: 6px 14px 6px 12px;
        border-radius: 12px;
        background: rgba(24, 28, 22, 0.82);
        box-shadow: 0 3px 0 rgba(0, 0, 0, 0.25);
        white-space: nowrap;
      }
      .plate .name {
        font-size: 19px;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .plate span {
        font-size: 15px;
        color: #d9e4c8;
        font-variant-numeric: tabular-nums;
      }
      .tag {
        position: absolute;
        top: -4px;
        right: 2px;
        padding: 3px 9px;
        border-radius: 999px;
        font:
          800 12px/1.2 system-ui,
          sans-serif;
        letter-spacing: 0.04em;
        box-shadow: 0 2px 0 rgba(0, 0, 0, 0.25);
      }
      @media (prefers-reduced-motion: reduce) {
        * {
          animation: none !important;
        }
      }
    </style>
  </template>
}

export class Shop extends CardDef {
  static displayName = 'Shop';
  static icon = StoreIcon;
  // a game piece: on a bare node its shadow may spill past the card
  static cascadeSpill = true;
  static cascadeGoods = ['shelf'];
  // play settings and takings, not ports
  static cascadeHide = ['price', 'earned'];

  @field name = contains(StringField);
  @field awning = contains(StringField);
  @field shelfSize = contains(NumberField);
  // crates sold a second
  @field demand = contains(NumberField);
  @field shelf = contains(NumberField);
  @field sold = contains(NumberField);
  // coins a crate (3 is normal: dearer sells slower)
  @field price = contains(NumberField);
  @field earned = contains(NumberField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: Shop) {
      return this.name || 'Shop';
    },
  });

  cascadeTick(seconds: number) {
    const shelf = Number(this.shelf) || 0;
    // dearer sells slower: twice the price, about a third of the sales
    const price = priceOf(this);
    const pull =
      Math.pow(BASE_PRICE / price, 1.5) * runDown(playOf(this), seconds);
    const sell = Math.min(shelf, (this.demand || 0.8) * pull * seconds);
    if (sell <= 0) return;
    this.shelf = shelf - sell;
    this.sold = (Number(this.sold) || 0) + sell;
    this.earned = (Number(this.earned) || 0) + sell * price;
  }
  cascadeWants(_port: string, onTheWay: number) {
    return (this.shelfSize || 30) - (Number(this.shelf) || 0) - onTheWay;
  }

  static isolated = ShopView;
  static embedded = ShopView;
  static fitted = ShopView;
}
