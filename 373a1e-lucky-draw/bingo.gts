import {
  CardDef,
  Component,
  contains,
  containsMany,
  field,
  linksTo,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import SaveCardCommand from '@cardstack/boxel-host/commands/save-card';
import { Button } from '@cardstack/pretui/components/button';
import { Alert } from '@cardstack/pretui/components/alert';
import { FittedCard } from '@cardstack/boxel-ui/components';
import TrophyIcon from '@cardstack/boxel-icons/trophy';
import { Entry } from './entry';
import { LuckyDraw, randomIndex, revealedWinners } from './lucky-draw';

// Bingo on top of a Lucky Draw. The balls are the draw's entries, and the
// draw's winners, in order, are the numbers called so far. The board and the
// player cards only read the draw. Spin the draw to call the next ball.

const LETTERS = ['B', 'I', 'N', 'G', 'O'];
const PER_LETTER = 15;
const SIDE = 5;
const FREE = 12; // the centre square of a player card

// 'G-52' -> 52
export function ballNumber(key: string): number {
  return Number(String(key ?? '').replace(/\D/g, '')) || 0;
}

// 52 -> 'G-52'
export function ballLabel(n: number): string {
  return `${LETTERS[Math.floor((n - 1) / PER_LETTER)] ?? ''}-${n}`;
}

// Every way to win on a player card: five rows, five columns, two diagonals.
const LINES: number[][] = (() => {
  let range = [0, 1, 2, 3, 4];
  return [
    ...range.map((r) => range.map((c) => r * SIDE + c)),
    ...range.map((c) => range.map((r) => r * SIDE + c)),
    range.map((i) => i * SIDE + i),
    range.map((i) => i * SIDE + (SIDE - 1 - i)),
  ];
})();

// The balls called so far, in the order they were called. A ball the draw's
// wheel is still spinning towards is not called yet.
function calledBalls(draw: LuckyDraw | null | undefined): string[] {
  return draw ? revealedWinners(draw) : [];
}

function calledNumbers(draw: LuckyDraw | null | undefined): number[] {
  return calledBalls(draw).map(ballNumber);
}

// ---------- The ball: the draw's entry type ----------

class BallLine extends Component<typeof BingoBall> {
  <template>
    <div class='line'><strong>{{@model.cardTitle}}</strong></div>
    <style scoped>
      .line {
        display: grid;
        align-content: center;
        height: 100%;
        box-sizing: border-box;
        padding: var(--boxel-sp-xs) var(--boxel-sp);
        font-size: var(--boxel-font-size-lg);
        overflow: hidden;
      }
    </style>
  </template>
}

export class BingoBall extends Entry {
  static displayName = 'Bingo Ball';

  // Letter and number, such as 'G-52'. Draw by this field.
  @field call = contains(StringField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: BingoBall) {
      return this.call?.trim() || 'Untitled Bingo Ball';
    },
  });

  static embedded = BallLine;
  static fitted = BallLine;
}

// ---------- The caller's board ----------

class Board extends Component<typeof BingoBoard> {
  get draw() {
    return this.args.model.draw;
  }

  get called(): number[] {
    return calledNumbers(this.draw);
  }

  get total(): number {
    return this.draw?.keys?.length ?? 0;
  }

  get last(): string {
    let balls = calledBalls(this.draw);
    return balls[balls.length - 1] ?? '';
  }

  // The five calls before the last one, newest first.
  get recent(): string[] {
    return calledBalls(this.draw).slice(-6, -1).reverse();
  }

  get problem(): string | undefined {
    if (!this.draw) {
      return 'Link this board to the draw that calls the balls.';
    }
    if (!this.draw.closedAt) {
      return 'Close the draw first. That loads the balls.';
    }
    return undefined;
  }

  get groups() {
    let called = new Set(this.called);
    let last = ballNumber(this.last);
    return LETTERS.map((letter, g) => ({
      letter,
      cells: Array.from({ length: PER_LETTER }, (_, i) => {
        let number = g * PER_LETTER + i + 1;
        return {
          number,
          called: called.has(number),
          last: number === last,
        };
      }),
    }));
  }

  <template>
    <article class='bingo'>
      <header class='head'>
        <p class='eyebrow'>Bingo board</p>
        <h1>{{@model.cardTitle}}</h1>
      </header>

      {{#if this.problem}}
        <Alert @tone='warning'>{{this.problem}}</Alert>
      {{else}}
        <section class='now' aria-live='polite'>
          <div class='ball'>{{if this.last this.last '?'}}</div>
          <div class='tally'>
            <p class='count'>
              <strong>{{this.called.length}}</strong>
              of
              <strong>{{this.total}}</strong>
              called
            </p>
            {{#if this.recent.length}}
              <ol class='recent' aria-label='Earlier calls, newest first'>
                {{#each this.recent as |call|}}
                  <li>{{call}}</li>
                {{/each}}
              </ol>
            {{else if this.last}}
              <p class='hint'>First ball.</p>
            {{else}}
              <p class='hint'>Spin the draw to call the first ball.</p>
            {{/if}}
          </div>
        </section>

        <div class='board'>
          {{#each this.groups as |group|}}
            <div class='group'>
              <span class='letter'>{{group.letter}}</span>
              {{#each group.cells as |cell|}}
                <span
                  class='cell
                    {{if cell.called "called"}}
                    {{if cell.last "last"}}'
                >{{cell.number}}</span>
              {{/each}}
            </div>
          {{/each}}
        </div>
      {{/if}}
    </article>

    <style scoped>
      .bingo {
        container-type: inline-size;
        display: grid;
        align-content: start;
        gap: var(--boxel-sp-lg);
        box-sizing: border-box;
        min-height: 100%;
        padding: var(--boxel-sp-lg);
        background-color: var(--background);
        color: var(--foreground);
      }
      .head {
        display: grid;
        gap: var(--boxel-sp-xs);
      }
      .eyebrow {
        margin: 0;
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
        letter-spacing: var(--boxel-lsp-lg);
        text-transform: uppercase;
      }
      h1 {
        margin: 0;
        font-size: var(--boxel-font-size-xl);
        font-weight: 700;
      }
      .now {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-lg);
      }
      .ball {
        display: grid;
        place-items: center;
        width: 8rem;
        aspect-ratio: 1;
        border-radius: 50%;
        background-color: var(--accent);
        color: var(--accent-foreground);
        box-shadow: var(--boxel-box-shadow);
        font-size: var(--boxel-font-size-xl);
        font-weight: 800;
        font-variant-numeric: tabular-nums;
      }
      .tally {
        display: grid;
        gap: var(--boxel-sp-xs);
      }
      .count,
      .hint {
        margin: 0;
      }
      .count {
        font-size: var(--boxel-font-size-lg);
      }
      .hint {
        color: var(--muted-foreground);
      }
      .recent {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xs);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .recent li {
        padding: var(--boxel-sp-4xs) var(--boxel-sp-xs);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius-sm);
        font-weight: 600;
        font-variant-numeric: tabular-nums;
      }
      /* Narrow: five columns, B to O, read downwards. */
      .board {
        display: grid;
        grid-template-columns: repeat(5, minmax(0, 1fr));
        gap: var(--boxel-sp-xs);
      }
      .group {
        display: grid;
        gap: var(--boxel-sp-4xs);
      }
      .letter,
      .cell {
        display: grid;
        place-items: center;
        min-height: 2rem;
        border-radius: var(--boxel-border-radius-sm);
        font-weight: 700;
        font-variant-numeric: tabular-nums;
      }
      .letter {
        font-size: var(--boxel-font-size-lg);
      }
      .cell {
        background-color: var(--muted);
        color: var(--muted-foreground);
      }
      .cell.called {
        background-color: var(--primary);
        color: var(--primary-foreground);
      }
      .cell.last {
        background-color: var(--accent);
        color: var(--accent-foreground);
        outline: 2px solid var(--foreground);
        outline-offset: 2px;
      }
      /* Wide: five rows, the way a hall board reads. */
      @container (min-width: 44rem) {
        .board {
          grid-template-columns: minmax(0, 1fr);
        }
        .group {
          grid-template-columns: 2.5rem repeat(15, minmax(0, 1fr));
        }
        .letter,
        .cell {
          min-height: 2.75rem;
        }
      }
    </style>
  </template>
}

class BoardTile extends Component<typeof BingoBoard> {
  <template>
    <FittedCard>
      <:eyebrow>Bingo board</:eyebrow>
      <:title>{{@model.cardTitle}}</:title>
      <:subtitle>{{@model.calledLabel}}</:subtitle>
    </FittedCard>
  </template>
}

export class BingoBoard extends CardDef {
  static displayName = 'Bingo Board';
  static icon = TrophyIcon;
  static prefersWideFormat = true;

  // The draw that calls the balls.
  @field draw = linksTo(() => LuckyDraw);

  @field calledLabel = contains(StringField, {
    computeVia: function (this: BingoBoard) {
      return `${this.draw?.winners?.length ?? 0} of ${
        this.draw?.keys?.length ?? 0
      } called`;
    },
  });

  @field cardTitle = contains(StringField, {
    computeVia: function (this: BingoBoard) {
      return this.cardInfo?.name ?? this.draw?.cardTitle ?? 'Bingo board';
    },
  });

  static isolated = Board;
  static embedded = BoardTile;
  static fitted = BoardTile;
}

// ---------- A player's card ----------

// Where a card stands against the calls so far.
function standing(
  numbers: number[],
  called: number[],
): { won?: { call: number; ball: number }; away?: number } {
  if (numbers.length !== SIDE * SIDE) {
    return {};
  }
  let when = new Map(called.map((n, i) => [n, i]));
  let won: number | undefined;
  let away = SIDE;
  for (let line of LINES) {
    let latest = -1;
    let missing = 0;
    for (let index of line) {
      if (index === FREE) {
        continue;
      }
      let at = when.get(numbers[index]);
      if (at === undefined) {
        missing++;
      } else {
        latest = Math.max(latest, at);
      }
    }
    away = Math.min(away, missing);
    if (!missing && (won === undefined || latest < won)) {
      won = latest;
    }
  }
  return won === undefined
    ? { away }
    : { won: { call: won + 1, ball: called[won] } };
}

function statusOf(card: BingoCard): string {
  let numbers = card.numbers ?? [];
  if (numbers.length !== SIDE * SIDE) {
    return 'No numbers yet';
  }
  let { won, away } = standing(numbers, calledNumbers(card.draw));
  if (won) {
    return `Bingo on call ${won.call}, ${ballLabel(won.ball)}`;
  }
  return away === 1 ? 'One away' : `${away} away`;
}

class PlayerCard extends Component<typeof BingoCard> {
  @tracked error: string | undefined;
  @tracked busy = false;

  get numbers(): number[] {
    return this.args.model.numbers ?? [];
  }

  get dealt(): boolean {
    return this.numbers.length === SIDE * SIDE;
  }

  get hasBingo(): boolean {
    return Boolean(
      standing(this.numbers, calledNumbers(this.args.model.draw)).won,
    );
  }

  get cells() {
    let called = new Set(calledNumbers(this.args.model.draw));
    return this.numbers.map((number, index) => ({
      text: index === FREE ? 'Free' : String(number),
      daubed: index === FREE || called.has(number),
    }));
  }

  // Five numbers from each letter's fifteen, picked with the draw's own
  // random source.
  deal = async () => {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.error = undefined;
    try {
      let commandContext = this.args.context?.commandContext;
      if (!commandContext) {
        throw new Error('Open this card in Boxel, signed in, to deal it.');
      }
      let numbers = new Array<number>(SIDE * SIDE).fill(0);
      for (let c = 0; c < SIDE; c++) {
        let column = Array.from(
          { length: PER_LETTER },
          (_, i) => c * PER_LETTER + i + 1,
        );
        for (let r = 0; r < SIDE; r++) {
          numbers[r * SIDE + c] = column.splice(
            randomIndex(column.length),
            1,
          )[0];
        }
      }
      numbers[FREE] = 0;
      this.args.model.numbers = numbers;
      await new SaveCardCommand(commandContext).execute({
        card: this.args.model as CardDef,
      });
    } catch (e: any) {
      this.error = e?.message ?? String(e);
    } finally {
      this.busy = false;
    }
  };

  <template>
    <article class='player'>
      <header class='head'>
        <p class='eyebrow'>Bingo card</p>
        <h1>{{@model.cardTitle}}</h1>
        <p class='status {{if this.hasBingo "won"}}' aria-live='polite'>
          {{@model.status}}
        </p>
      </header>

      {{#if this.error}}
        <Alert @tone='danger'>{{this.error}}</Alert>
      {{/if}}

      {{#if this.dealt}}
        <div class='grid'>
          {{#each LETTERS as |letter|}}
            <span class='letter'>{{letter}}</span>
          {{/each}}
          {{#each this.cells as |cell|}}
            <span class='cell {{if cell.daubed "daubed"}}'>{{cell.text}}</span>
          {{/each}}
        </div>
      {{/if}}

      {{#if @canEdit}}
        <div>
          <Button
            @tone={{if this.dealt 'neutral' 'primary'}}
            @appearance={{if this.dealt 'outlined' 'accent'}}
            @busy={{this.busy}}
            @busyLabel='Dealing'
            {{on 'click' this.deal}}
          >{{if this.dealt 'Deal a new card' 'Deal a card'}}</Button>
        </div>
      {{/if}}
    </article>

    <style scoped>
      .player {
        display: grid;
        align-content: start;
        justify-items: start;
        gap: var(--boxel-sp-lg);
        box-sizing: border-box;
        min-height: 100%;
        padding: var(--boxel-sp-lg);
        background-color: var(--background);
        color: var(--foreground);
      }
      .head {
        display: grid;
        gap: var(--boxel-sp-xs);
      }
      .eyebrow {
        margin: 0;
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
        letter-spacing: var(--boxel-lsp-lg);
        text-transform: uppercase;
      }
      h1,
      .status {
        margin: 0;
      }
      h1 {
        font-size: var(--boxel-font-size-xl);
        font-weight: 700;
      }
      .status {
        font-size: var(--boxel-font-size-lg);
        color: var(--muted-foreground);
      }
      .status.won {
        color: var(--primary);
        font-weight: 700;
      }
      .grid {
        display: grid;
        grid-template-columns: repeat(5, minmax(0, 1fr));
        gap: var(--boxel-sp-xs);
        width: min(100%, 26rem);
      }
      .letter,
      .cell {
        display: grid;
        place-items: center;
        font-weight: 700;
        font-variant-numeric: tabular-nums;
      }
      .letter {
        font-size: var(--boxel-font-size-lg);
      }
      .cell {
        aspect-ratio: 1;
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius);
        background-color: var(--card);
        color: var(--card-foreground);
        font-size: var(--boxel-font-size-lg);
      }
      .cell.daubed {
        border-color: var(--primary);
        background-color: var(--primary);
        color: var(--primary-foreground);
      }
    </style>
  </template>
}

class PlayerTile extends Component<typeof BingoCard> {
  <template>
    <FittedCard>
      <:eyebrow>Bingo card</:eyebrow>
      <:title>{{@model.cardTitle}}</:title>
      <:subtitle>{{@model.status}}</:subtitle>
    </FittedCard>
  </template>
}

export class BingoCard extends CardDef {
  static displayName = 'Bingo Card';
  static icon = TrophyIcon;

  @field player = contains(StringField);
  // The draw that calls the balls.
  @field draw = linksTo(() => LuckyDraw);
  // Twenty-five numbers, row by row. The centre square is free.
  @field numbers = containsMany(NumberField);

  @field status = contains(StringField, {
    computeVia: function (this: BingoCard) {
      return statusOf(this);
    },
  });

  @field cardTitle = contains(StringField, {
    computeVia: function (this: BingoCard) {
      return this.cardInfo?.name ?? this.player ?? 'Untitled Bingo Card';
    },
  });

  static isolated = PlayerCard;
  static embedded = PlayerTile;
  static fitted = PlayerTile;
}
