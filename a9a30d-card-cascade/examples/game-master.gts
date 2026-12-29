// Game Master: runs the world in a game played on a Card Cascade board, the
// way Lapis runs a show. Every so often (in seconds of play, so only while the
// board simulates) it calls an event: a storm slows the orchards, a market day
// brings crowds to one shop, road works shut a road, and it announces each one
// over the board. It also calls the end of each day the Ledger keeps.
//
// It never plays for you: it only uses the world's actions on the pieces
// (orchard weather, shop crowd, depot close), never a player's (hold, favour,
// price, rush). Two ways to pick events:
// - deck: a built-in set, chosen at random, leaning kinder when you're behind
//   the Ledger's goal and harder when you're ahead;
// - ai: a language model reads the pieces and the score and picks (and words)
//   the event. If the AI can't be reached it falls back to the deck.
//
// Put it on the board with Frame: Bare. Everything it does goes through the
// page-wide card registry, so it works on any board with pieces like these.
import { CardDef, Component, field, contains } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import LLMModelField from '@cardstack/base/llm-model';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import TextAreaField from '@cardstack/base/text-area';
import { tracked } from '@glimmer/tracking';
import { htmlSafe } from '@ember/template';
import { modifier } from 'ember-modifier';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { eq } from '@cardstack/boxel-ui/helpers';
import DiceIcon from '@cardstack/boxel-icons/dice-5';
import SendRequestViaProxyCommand from '@cardstack/boxel-host/tools/send-request-via-proxy';
import { cardActions, type ActionCard } from '../card-actions';

const DEFAULT_MODEL = 'anthropic/claude-haiku-5.5';
// the world's actions: the game master may use these and nothing else
const WORLD = ['weather', 'crowd', 'close'];
const pickOne = <T,>(xs: T[]): T | undefined =>
  xs[Math.floor(Math.random() * xs.length)];

// what it's doing now, kept per card instance (not saved)
class Mind {
  @tracked timer = 0;
  @tracked busy = false;
  @tracked last = '';
  @tracked lastKind = '';
  log: string[] = [];
  ctx: any = null;
}
const MINDS = new WeakMap<object, Mind>();
const mindOf = (card: object) => {
  let m = MINDS.get(card);
  if (!m) MINDS.set(card, (m = new Mind()));
  return m;
};

const list = () => cardActions.list();
const ofKind = (re: RegExp) => list().filter((c) => re.test(c.kind));
const board = () => ofKind(/^the canvas/)[0];
const ledger = () => ofKind(/^scoreboard/)[0];
const run = (c: ActionCard | undefined, name: string, args: any = {}) =>
  c ? cardActions.run(c.id, name, args) : Promise.resolve({ ok: false });
const roadsOf = (depot: ActionCard): string[] => {
  try {
    const r = depot.state?.()?.roads;
    return Array.isArray(r) ? r.map(String) : [];
  } catch {
    return [];
  }
};
// how the player is doing against the day's goal: -1 far behind .. 1 far ahead
function standing() {
  try {
    const s: any = ledger()?.state?.();
    if (!s) return 0;
    const goal = Math.max(1, Number(s.goal) || 1);
    const coins = Number(s.coins) || 0;
    // how much of the day has gone: on an even pace, that much of the goal
    const done =
      1 -
      (Number(s.secondsLeft) || 0) / Math.max(1, Number(s.dayLength) || 180);
    return Math.max(-1, Math.min(1, coins / goal - done));
  } catch {
    return 0;
  }
}

type Deal = {
  kind: string;
  kindly: boolean;
  play: () => Promise<string | null>;
};
// the built-in events
function deck(): Deal[] {
  const orchards = ofKind(/^orchard/);
  const shops = ofKind(/^shop/);
  const depots = ofKind(/^depot/).filter((d) => roadsOf(d).length);
  const mood = (colour: string, seconds: number) => {
    run(board(), 'background', { color: colour });
    setTimeout(() => run(board(), 'background', { color: '' }), seconds * 1000);
  };
  const deals: Deal[] = [];
  if (orchards.length) {
    deals.push({
      kind: 'storm',
      kindly: false,
      play: async () => {
        for (const o of orchards)
          await run(o, 'weather', { factor: 0.4, seconds: 25 });
        mood('#4a6342', 25);
        return '⛈ A storm rolls over the hills: the orchards grow slowly for a while.';
      },
    });
    deals.push({
      kind: 'bumper',
      kindly: true,
      play: async () => {
        const o = pickOne(orchards)!;
        await run(o, 'weather', { factor: 2.5, seconds: 20 });
        return `☀ Bumper crop at ${o.title}! Get those crates moving.`;
      },
    });
  }
  if (shops.length) {
    deals.push({
      kind: 'market',
      kindly: true,
      play: async () => {
        const s = pickOne(shops)!;
        await run(s, 'crowd', { factor: 2.5, seconds: 25 });
        return `🎪 Market day at ${s.title}: there's a queue out the door.`;
      },
    });
    deals.push({
      kind: 'rain',
      kindly: false,
      play: async () => {
        const s = pickOne(shops)!;
        await run(s, 'crowd', { factor: 0.4, seconds: 20 });
        return `☔ Rain keeps the shoppers away from ${s.title}.`;
      },
    });
    deals.push({
      kind: 'heatwave',
      kindly: true,
      play: async () => {
        for (const s of shops)
          await run(s, 'crowd', { factor: 1.6, seconds: 20 });
        mood('#7f9a45', 20);
        return '🔥 Heatwave! Everyone in town wants fruit.';
      },
    });
  }
  if (depots.length) {
    deals.push({
      kind: 'roadworks',
      kindly: false,
      play: async () => {
        const d = pickOne(depots)!;
        const road = pickOne(roadsOf(d))!;
        const r = await run(d, 'close', { road, seconds: 20 });
        return r.ok
          ? `🚧 Road works: the road from ${d.title} to ${road} is shut.`
          : null;
      },
    });
  }
  return deals;
}

// ask the model to pick and word an event
async function askModel(gm: GameMaster, mind: Mind): Promise<string | null> {
  const ctx = mind.ctx;
  if (!ctx) throw new Error('no AI here');
  const cards = list()
    .filter((c) => c.actions.some((a) => WORLD.includes(a.name)))
    .map((c) => ({
      ...c,
      actions: c.actions.filter((a) => WORLD.includes(a.name)),
    }));
  if (!cards.length) return null;
  const score = ledger()?.status?.() ?? 'no ledger on the board';
  const system = `You are the Game Master of a small farm-delivery game played on a board: orchards grow crates, trucks carry them through depots to shops, and the player earns coins when shops sell. ${gm.voice?.trim() ? `Your voice: ${gm.voice.trim()}.` : 'Your voice: a warm, wry village announcer.'}
Call ONE event for the next stretch of play using the actions below. Keep it fair: help a player who is behind, challenge one who is ahead, and don't repeat the last event. Effects last 10 to 30 seconds.
Answer with JSON only: {"say": "one short line for everyone, under 90 characters, starting with an emoji", "actions": [{"card": "c1", "action": "weather", "args": {"factor": 0.5, "seconds": 20}}], "mood": "an optional CSS colour to tint the board during the event, or \\"\\""} with at most 3 actions.`;
  const user = `Pieces and what you can do to them:\n${cardActions.describe(cards)}\n\nScore: ${score}\nRecent events: ${mind.log.slice(-5).join(' | ') || 'none yet'}`;
  const result: any = await new SendRequestViaProxyCommand(ctx).execute({
    url: 'https://openrouter.ai/api/v1/chat/completions',
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'X-Title': 'Card Cascade Game Master',
    },
    requestBody: JSON.stringify({
      model: gm.model?.trim() || DEFAULT_MODEL,
      models: [gm.model?.trim() || DEFAULT_MODEL, DEFAULT_MODEL],
      response_format: { type: 'json_object' },
      max_tokens: 800,
      temperature: 0.9,
      messages: [
        { role: 'system', content: system },
        { role: 'user', content: user },
      ],
    }),
  } as any);
  const res = result?.response ?? result;
  if (!(res?.ok ?? true)) throw new Error(`the AI said ${res?.status ?? '?'}`);
  const data =
    typeof res.json === 'function' ? await res.json() : JSON.parse(result.body);
  const text = String(data?.choices?.[0]?.message?.content ?? '');
  const plan = JSON.parse(
    text.slice(text.indexOf('{'), text.lastIndexOf('}') + 1),
  );
  let did = 0;
  for (const a of (Array.isArray(plan.actions) ? plan.actions : []).slice(
    0,
    3,
  )) {
    const i = Number(String(a?.card ?? '').replace(/\D/g, '')) - 1;
    const c = cards[i];
    if (!c || !WORLD.includes(a?.action)) continue;
    const r = await cardActions.run(c.id, a.action, a.args ?? {});
    if (r.ok) did++;
  }
  if (!did) return null;
  const mood = String(plan.mood ?? '').trim();
  if (mood) {
    run(board(), 'background', { color: mood });
    setTimeout(() => run(board(), 'background', { color: '' }), 25000);
  }
  return (
    String(plan.say ?? '').slice(0, 140) || '🎲 Something stirs on the farm.'
  );
}

class GMView extends Component<typeof GameMaster> {
  get gm() {
    return this.args.model as GameMaster | undefined;
  }
  get mind() {
    return mindOf(this.args.model as object);
  }
  get quiet() {
    return !!this.gm?.quiet;
  }
  get mode() {
    return this.gm?.useAi ? 'ai' : 'deck';
  }
  get ring() {
    const every = this.gm?.everySeconds ?? 40;
    return htmlSafe(
      `--left:${Math.min(1, this.mind.timer / every).toFixed(3)};`,
    );
  }
  get next() {
    if (this.quiet) return 'quiet';
    if (this.mind.busy) return 'thinking…';
    const every = this.gm?.everySeconds ?? 40;
    return `next event in ${Math.max(0, Math.ceil(every - this.mind.timer))}s`;
  }
  callNow = () => this.gm?.callEvent();
  toggleQuiet = () => {
    if (this.gm) this.gm.quiet = !this.quiet;
  };
  setMode = (m: string) => {
    if (this.gm) this.gm.mode = m;
  };
  register = modifier(() => {
    const gm = this.gm;
    const id = String((gm as any)?.id ?? '');
    if (!gm || !id) return () => undefined;
    const mind = this.mind;
    mind.ctx = (this.args.context as any)?.commandContext ?? mind.ctx;
    const entry: ActionCard = {
      id,
      get title() {
        return gm.cardTitle || 'Game Master';
      },
      kind: 'game master: calls events in the game on the board (weather, market days, road works) and announces them',
      status: () =>
        `${gm.quiet ? 'quiet' : `calling an event every ${gm.everySeconds}s of play`} (${gm.useAi ? 'AI picks' : 'from the deck'})${mind.last ? `; last: ${mind.last}` : ''}`,
      actions: [
        {
          name: 'event',
          description: 'call an event now',
          run: () => gm.callEvent(),
        },
        {
          name: 'quiet',
          description: 'stop calling events',
          run: () => (gm.quiet = true),
        },
        {
          name: 'resume',
          description: 'start calling events again',
          run: () => (gm.quiet = false),
        },
      ],
    };
    let off: (() => void) | null = null;
    let offEvents: (() => void) | null = null;
    let gone = false;
    queueMicrotask(() => {
      if (gone) return;
      off = cardActions.register(entry);
      // the Ledger's day: say how it went
      offEvents = cardActions.onEvent((e) => {
        if (!cardActions.isLatest(entry) || gm.quiet) return;
        const d: any = e.detail ?? {};
        if (e.type === 'goal-met')
          gm.announce(`🎉 Goal reached on day ${d.day}: ${d.coins} coins!`);
        else if (e.type === 'day-end')
          gm.announce(
            d.met
              ? `🌙 Day ${d.day} is done: ${d.coins} coins. A fine day's work.`
              : `🌙 Day ${d.day} is done: ${d.coins} of ${d.goal} coins. Tomorrow, then.`,
          );
      });
    });
    return () => {
      gone = true;
      off?.();
      offEvents?.();
    };
  });
  <template>
    <article
      class='gm {{if this.quiet "quiet"}} {{if this.mind.busy "busy"}}'
      style={{this.ring}}
      {{this.register}}
    >
      <div class='controls'>
        <button type='button' {{on 'click' this.callNow}}>🎲 Event now</button>
        <button
          type='button'
          class={{if (eq this.mode 'deck') 'on'}}
          {{on 'click' (fn this.setMode 'deck')}}
        >Deck</button>
        <button
          type='button'
          class={{if (eq this.mode 'ai') 'on'}}
          {{on 'click' (fn this.setMode 'ai')}}
        >AI</button>
        <button type='button' {{on 'click' this.toggleQuiet}}>{{if
            this.quiet
            '▶ Resume'
            '⏸ Quiet'
          }}</button>
      </div>
      <div class='token' aria-hidden='true'>
        <i class='ring'></i>
        <span class='face'>🎲</span>
      </div>
      {{#if this.mind.last}}
        <p class='bubble'>{{this.mind.last}}</p>
      {{/if}}
      <div class='plate'>
        <strong class='name'>{{@model.cardTitle}}</strong>
        <span>{{this.next}} · {{this.mode}}</span>
      </div>
    </article>
    <style scoped>
      .gm {
        position: relative;
        height: 100%;
        box-sizing: border-box;
        padding: 6px 6px 64px;
        display: grid;
        place-items: center;
        font-family: var(--font-sans, 'Inter', system-ui, sans-serif);
        color: #fff;
      }
      .token {
        position: relative;
        width: 110px;
        aspect-ratio: 1;
        display: grid;
        place-items: center;
      }
      .ring {
        position: absolute;
        inset: 0;
        border-radius: 50%;
        background:
          radial-gradient(closest-side, #3b2a5c 78%, transparent 80%),
          conic-gradient(
            #ffd34d calc(var(--left) * 360deg),
            rgba(0, 0, 0, 0.3) 0
          );
        box-shadow: 0 8px 0 rgba(0, 0, 0, 0.22);
      }
      .face {
        position: relative;
        font-size: 52px;
        line-height: 1;
      }
      .busy .face {
        animation: roll 0.8s linear infinite;
      }
      .quiet .ring {
        filter: grayscale(1) brightness(0.8);
      }
      @keyframes roll {
        to {
          transform: rotate(360deg);
        }
      }
      .bubble {
        position: absolute;
        left: 50%;
        top: -14px;
        transform: translate(-50%, -100%);
        width: max-content;
        max-width: 320px;
        margin: 0;
        padding: 10px 14px;
        border-radius: 14px;
        background: #fff;
        color: #24301c;
        font:
          700 17px/1.3 system-ui,
          sans-serif;
        box-shadow: 0 4px 0 rgba(0, 0, 0, 0.2);
      }
      .bubble::after {
        content: '';
        position: absolute;
        left: 50%;
        bottom: -8px;
        margin-left: -8px;
        border: 8px solid transparent;
        border-bottom: 0;
        border-top-color: #fff;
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
      .controls {
        position: absolute;
        left: 50%;
        top: 8px;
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
      .gm:hover .controls,
      .gm:focus-within .controls {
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
          700 16px/1.2 system-ui,
          sans-serif;
        box-shadow: 0 3px 0 rgba(0, 0, 0, 0.3);
        cursor: pointer;
        white-space: nowrap;
      }
      .controls button.on {
        background: #ffd34d;
        color: #3a2a00;
      }
      @media (prefers-reduced-motion: reduce) {
        * {
          animation: none !important;
        }
      }
    </style>
  </template>
}

export class GameMaster extends CardDef {
  static displayName = 'Game Master';
  static icon = DiceIcon;
  // runs the game; no ports. Its speech bubble may rise above the card
  static cascadeSpill = true;
  static cascadeHide = ['title', 'mode', 'model', 'every', 'voice', 'quiet'];

  @field title = contains(StringField);
  // deck (built-in events) or ai (a language model picks and words them)
  @field mode = contains(StringField);
  // the model for ai mode (an OpenRouter id)
  @field model = contains(LLMModelField);
  // seconds of play between events
  @field every = contains(NumberField);
  // how it talks, in ai mode ("a grumpy old farmer", "a sports commentator")
  @field voice = contains(TextAreaField);
  // not calling events for now
  @field quiet = contains(BooleanField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: GameMaster) {
      return this.title?.trim() || 'Game Master';
    },
  });

  get useAi() {
    return this.mode === 'ai';
  }
  get everySeconds() {
    return Math.max(10, Math.min(600, Number(this.every) || 40));
  }

  announce(text: string) {
    const mind = mindOf(this);
    mind.last = text;
    mind.log = [...mind.log, text].slice(-10);
    run(board(), 'say', {
      text,
      from: this.cardTitle,
      seconds: 9,
      big: true,
    });
  }

  // call one event now: the AI's pick in ai mode (the deck if that fails)
  async callEvent() {
    const mind = mindOf(this);
    if (mind.busy) return;
    mind.busy = true;
    mind.timer = 0;
    try {
      let line: string | null = null;
      if (this.useAi) {
        try {
          line = await askModel(this, mind);
        } catch {
          line = null;
        }
      }
      if (!line) {
        const lean = standing();
        let deals = deck().filter((d) => d.kind !== mind.lastKind);
        // behind: mostly kind events; ahead: mostly hard ones
        if (deals.length > 1 && Math.abs(lean) > 0.15 && Math.random() < 0.75) {
          const leaning = deals.filter((d) => d.kindly === lean < 0);
          if (leaning.length) deals = leaning;
        }
        const deal = pickOne(deals.length ? deals : deck());
        if (deal) {
          line = await deal.play();
          mind.lastKind = deal.kind;
        }
      }
      if (line) this.announce(line);
    } finally {
      mind.busy = false;
    }
  }

  // the board ticks it while simulating
  cascadeTick(seconds: number) {
    if (this.quiet) return;
    const mind = mindOf(this);
    if (mind.busy) return;
    mind.timer += seconds;
    if (mind.timer >= this.everySeconds) this.callEvent();
  }

  static isolated = GMView;
  static embedded = GMView;
  static fitted = GMView;
}
