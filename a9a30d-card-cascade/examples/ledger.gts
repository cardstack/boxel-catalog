// Ledger: the scoreboard for a game played on a Card Cascade board. It sits
// on the board like a chalkboard sign (Frame: Bare) and keeps the day: how
// many coins the shops on the page have taken today, against a goal, with a
// sun crossing the top as the day runs out.
//
// It reads the shops through the page-wide card registry (anything whose
// kind starts with "shop" and whose state has `earned`), so it isn't tied to
// any one board. Its day only runs while the board simulates: the board ticks
// it like any other card (cascadeTick), and saves it when you pause.
//
// When a day ends it tells the page (a "day-end" event with the coins and
// whether the goal was met), so a Game Master or anyone else can react.
import { CardDef, Component, field, contains } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import { htmlSafe } from '@ember/template';
import { tracked } from '@glimmer/tracking';
import { modifier } from 'ember-modifier';
import { on } from '@ember/modifier';
import NotebookIcon from '@cardstack/boxel-icons/notebook-pen';
import { cardActions, type ActionCard } from '../card-actions';

const n0 = (v: unknown) => Math.max(0, Math.floor(Number(v) || 0));

// what each shop on the page has taken, ever, by card id
export function shopTakings(): Map<string, number> {
  const out = new Map<string, number>();
  for (const c of cardActions.list()) {
    if (!/^shop\b/i.test(c.kind)) continue;
    try {
      out.set(c.id, Number(c.state?.()?.earned) || 0);
    } catch {
      // a shop that can't say sits this one out
    }
  }
  return out;
}

// The coins taken since the ledger last looked. A shop it sees for the first
// time only sets its starting point (its old takings aren't today's), and a
// shop that leaves the page keeps what it was already credited with.
export function newSales(
  seen: Map<string, number>,
  now: Map<string, number>,
): number {
  let sold = 0;
  for (const [id, earned] of now) {
    const before = seen.get(id);
    if (before != null && earned > before) sold += earned - before;
    seen.set(id, earned);
  }
  return sold;
}

// what each ledger last saw, kept off the card (it's only true for this page)
const SEEN = new WeakMap<object, Map<string, number>>();
function seenBy(ledger: object) {
  let seen = SEEN.get(ledger);
  if (!seen) SEEN.set(ledger, (seen = new Map()));
  return seen;
}
const clock = (s: number) => {
  const m = Math.floor(s / 60);
  const r = Math.floor(s % 60);
  return `${m}:${String(r).padStart(2, '0')}`;
};

class LedgerView extends Component<typeof Ledger> {
  // read again every second: the shops come and go from the page
  @tracked beat = 0;
  get m() {
    return this.args.model as Ledger | undefined;
  }
  get goal() {
    return this.m?.goalCoins ?? 1000;
  }
  get today() {
    void this.beat;
    return this.m?.coinsToday ?? 0;
  }
  get left() {
    return clock(
      Math.max(0, (this.m?.dayLength ?? 180) - (Number(this.m?.elapsed) || 0)),
    );
  }
  get met() {
    return this.today >= this.goal;
  }
  get progress() {
    return htmlSafe(
      `--done:${Math.min(100, (this.today / Math.max(1, this.goal)) * 100).toFixed(1)}%;--sun:${Math.min(1, (Number(this.m?.elapsed) || 0) / (this.m?.dayLength ?? 180)).toFixed(3)};`,
    );
  }
  newDay = () => this.m?.startDay();
  register = modifier(() => {
    // eslint-disable-next-line @typescript-eslint/no-this-alias
    const me = this;
    const model = this.m;
    const id = String((model as any)?.id ?? '');
    if (!id || !model) return () => undefined;
    const entry: ActionCard = {
      id,
      get title() {
        return model.cardTitle || 'Ledger';
      },
      kind: 'scoreboard: keeps the day in a game on the board (coins the shops take, against a goal)',
      status: () => model.note,
      state: () => ({
        day: n0(model.day) || 1,
        coins: me.today,
        goal: me.goal,
        secondsLeft: Math.max(
          0,
          model.dayLength - (Number(model.elapsed) || 0),
        ),
        best: n0(model.best),
        dayLength: model.dayLength,
      }),
      actions: [
        {
          name: 'goal',
          description: "set today's goal in coins",
          params: { coins: { type: 'number', min: 10, max: 100000 } },
          run: (a: any) => (model.goal = Math.round(Number(a.coins))),
        },
        {
          name: 'new-day',
          description: 'start a fresh day now (the coins so far stop counting)',
          run: () => model.startDay(),
        },
      ],
    };
    let off: (() => void) | null = null;
    let gone = false;
    queueMicrotask(() => {
      if (!gone) off = cardActions.register(entry);
    });
    const timer = window.setInterval(() => this.beat++, 1000);
    return () => {
      gone = true;
      off?.();
      clearInterval(timer);
    };
  });
  <template>
    <article
      class='sign {{if this.met "met"}}'
      style={{this.progress}}
      aria-label={{this.m.note}}
      {{this.register}}
    >
      <div class='board'>
        <div class='sky' aria-hidden='true'><i class='sun'></i></div>
        <header>
          <span class='day'>Day {{if @model.day @model.day 1}}</span>
          <span class='time'>{{this.left}} left</span>
        </header>
        <div class='coins'>🪙
          {{this.today}}<small> / {{this.goal}}</small></div>
        <div class='bar'><i></i></div>
        <footer>
          {{#if this.met}}
            <span class='stamp'>Goal met!</span>
          {{else}}
            <span>{{@model.cardTitle}}</span>
          {{/if}}
          <span>best {{if @model.best @model.best 0}}</span>
        </footer>
      </div>
      <button type='button' class='new' {{on 'click' this.newDay}}>New day</button>
    </article>
    <style scoped>
      .sign {
        position: relative;
        height: 100%;
        box-sizing: border-box;
        padding: 8px;
        font-family: var(--font-sans, 'Inter', system-ui, sans-serif);
        color: #f3f0e6;
      }
      .board {
        position: relative;
        height: 100%;
        box-sizing: border-box;
        display: grid;
        grid-template-rows: auto auto 1fr auto auto;
        gap: 6px;
        padding: 30px 18px 14px;
        border-radius: 12px;
        background:
          radial-gradient(
            ellipse at 30% 20%,
            rgba(255, 255, 255, 0.07),
            transparent 60%
          ),
          #23392b;
        border: 9px solid #8a6a45;
        box-shadow:
          inset 0 0 0 2px rgba(0, 0, 0, 0.3),
          0 10px 0 rgba(0, 0, 0, 0.22);
        overflow: hidden;
      }
      /* the day: a sun crossing an arc along the top */
      .sky {
        position: absolute;
        left: 14px;
        right: 14px;
        top: 4px;
        height: 28px;
        border-top: 2px dashed rgba(243, 240, 230, 0.25);
        border-radius: 50% 50% 0 0 / 100% 100% 0 0;
      }
      .sun {
        position: absolute;
        left: calc(var(--sun) * 100%);
        top: calc((1 - 4 * var(--sun) * (1 - var(--sun))) * 20px - 7px);
        width: 14px;
        height: 14px;
        margin-left: -7px;
        border-radius: 50%;
        background: #ffd34d;
        box-shadow: 0 0 10px #ffd34d;
        transition:
          left 1s linear,
          top 1s linear;
      }
      header {
        display: flex;
        justify-content: space-between;
        align-items: baseline;
        font-weight: 800;
      }
      .day {
        font-size: 22px;
        letter-spacing: 0.02em;
      }
      .time {
        font-size: 16px;
        color: #c9d8c0;
        font-variant-numeric: tabular-nums;
      }
      .coins {
        font-size: 40px;
        font-weight: 900;
        line-height: 1;
        font-variant-numeric: tabular-nums;
      }
      .coins small {
        font-size: 20px;
        color: #c9d8c0;
      }
      .bar {
        align-self: end;
        height: 14px;
        border-radius: 999px;
        background: rgba(0, 0, 0, 0.35);
        overflow: hidden;
      }
      .bar i {
        display: block;
        width: var(--done);
        height: 100%;
        border-radius: inherit;
        background: linear-gradient(90deg, #e0a458, #ffd34d);
        transition: width 0.6s ease;
      }
      .met .bar i {
        background: linear-gradient(90deg, #6fcf6a, #b6f26b);
      }
      footer {
        display: flex;
        justify-content: space-between;
        gap: 8px;
        font-size: 15px;
        color: #c9d8c0;
        white-space: nowrap;
        overflow: hidden;
      }
      .stamp {
        color: #b6f26b;
        font-weight: 900;
        letter-spacing: 0.04em;
        animation: pop 0.6s ease-out;
      }
      @keyframes pop {
        from {
          transform: scale(1.6);
          opacity: 0;
        }
      }
      .new {
        position: absolute;
        right: 16px;
        bottom: -6px;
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
        opacity: 0;
        transition: opacity 0.15s;
      }
      .sign:hover .new,
      .sign:focus-within .new {
        opacity: 1;
      }
      @media (prefers-reduced-motion: reduce) {
        * {
          animation: none !important;
          transition: none !important;
        }
      }
    </style>
  </template>
}

export class Ledger extends CardDef {
  static displayName = 'Ledger';
  static icon = NotebookIcon;
  // a scoreboard, not a step: no ports
  static cascadeSpill = true;
  static cascadeHide = [
    'title',
    'goal',
    'daySeconds',
    'day',
    'elapsed',
    'takings',
    'best',
    'daysMet',
    'metToday',
  ];

  @field title = contains(StringField);
  // coins to take in a day
  @field goal = contains(NumberField);
  // how long a day lasts, in seconds of play
  @field daySeconds = contains(NumberField);
  // where the day is (saved when the board pauses)
  @field day = contains(NumberField);
  @field elapsed = contains(NumberField);
  // the coins the shops have taken so far today
  @field takings = contains(NumberField);
  @field best = contains(NumberField);
  @field daysMet = contains(NumberField);
  @field metToday = contains(BooleanField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: Ledger) {
      return this.title?.trim() || 'Ledger';
    },
  });

  get goalCoins() {
    return Math.max(10, n0(this.goal) || 1000);
  }
  get dayLength() {
    return Math.max(20, Number(this.daySeconds) || 180);
  }
  get coinsToday() {
    return n0(this.takings);
  }
  get note() {
    const left = Math.max(0, this.dayLength - (Number(this.elapsed) || 0));
    return `day ${n0(this.day) || 1}, ${clock(left)} left, ${this.coinsToday} of ${this.goalCoins} coins${this.metToday ? ' (goal met)' : ''}; best day ${n0(this.best)}`;
  }

  startDay() {
    this.elapsed = 0;
    this.takings = 0;
    this.metToday = false;
    if (!n0(this.day)) this.day = 1;
  }

  // the board ticks it while simulating
  cascadeTick(seconds: number) {
    // a new card starts its first day; a day saved before takings were kept
    // (it has elapsed time) carries on from 0 coins instead of starting over
    if (this.takings == null && !(Number(this.elapsed) > 0)) this.startDay();
    this.takings = n0(this.takings) + newSales(seenBy(this), shopTakings());
    this.elapsed = (Number(this.elapsed) || 0) + seconds;
    const id = String((this as any).id ?? '');
    const coins = this.coinsToday;
    if (!this.metToday && coins >= this.goalCoins) {
      this.metToday = true;
      cardActions.emit({
        from: id,
        type: 'goal-met',
        detail: { day: n0(this.day) || 1, coins, goal: this.goalCoins },
      });
    }
    if (this.elapsed < this.dayLength) return;
    const day = n0(this.day) || 1;
    const met = coins >= this.goalCoins;
    this.best = Math.max(n0(this.best), coins);
    if (met) this.daysMet = n0(this.daysMet) + 1;
    cardActions.emit({
      from: id,
      type: 'day-end',
      detail: { day, coins, goal: this.goalCoins, met },
    });
    this.day = day + 1;
    this.startDay();
  }

  static isolated = LedgerView;
  static embedded = LedgerView;
  static fitted = LedgerView;
}
