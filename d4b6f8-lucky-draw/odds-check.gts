import {
  CardDef,
  Component,
  contains,
  field,
  linksTo,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { htmlSafe } from '@ember/template';
import type { SafeString } from '@ember/template';
import { isDestroying } from '@ember/destroyable';
import { Button } from '@cardstack/pretui/components/button';
import { Alert } from '@cardstack/pretui/components/alert';
import { FittedCard } from '@cardstack/boxel-ui/components';
import TrophyIcon from '@cardstack/boxel-icons/trophy';
import { LuckyDraw } from './lucky-draw';
import { pickWinner } from './keys';

// Shows that the picker is even. It runs practice draws with the same
// function the real draw uses, and changes nothing.

const RUNS = 10000;
const BATCH = 100;
const BATCH_MS = 30;

interface Row {
  key: string;
  count: number;
  percent: string;
  fill: SafeString;
}

function percent(share: number): string {
  return `${(share * 100).toFixed(1)}%`;
}

class Isolated extends Component<typeof OddsCheck> {
  @tracked counts: number[] = [];
  @tracked done = 0;
  @tracked running = false;

  get draw() {
    return this.args.model.draw;
  }

  // The entries the next spin could land on.
  get pool(): string[] {
    let draw = this.draw;
    if (!draw?.closedAt) {
      return [];
    }
    let taken = new Set([...(draw.winners ?? []), ...(draw.voided ?? [])]);
    return (draw.keys ?? []).filter((key) => !taken.has(key));
  }

  get problem(): string | undefined {
    if (!this.draw) {
      return 'Link this check to a draw.';
    }
    if (!this.draw.closedAt) {
      return 'Close the draw first. The odds are worked out from the entries it gathers.';
    }
    if (!this.pool.length) {
      return 'Every entry has won or been voided. Nobody is left to draw.';
    }
    return undefined;
  }

  get fairShare(): number {
    return this.pool.length ? 1 / this.pool.length : 0;
  }

  get fairPercent(): string {
    return percent(this.fairShare);
  }

  get total(): string {
    return RUNS.toLocaleString();
  }

  get doneLabel(): string {
    return this.done.toLocaleString();
  }

  // A bar is full at twice an equal share, so an even result sits on the line.
  get rows(): Row[] {
    let full = this.fairShare * 2;
    return this.pool.map((key, i) => {
      let count = this.counts[i] ?? 0;
      let share = this.done ? count / this.done : 0;
      return {
        key,
        count,
        percent: this.done ? percent(share) : '',
        fill: htmlSafe(
          `width:${Math.min(100, (share / full) * 100).toFixed(2)}%`,
        ),
      };
    });
  }

  get verdict(): string | undefined {
    if (this.running || !this.done) {
      return undefined;
    }
    let rows = [...this.rows].sort((a, b) => b.count - a.count);
    let top = rows[0];
    let bottom = rows[rows.length - 1];
    return `Most picked: ${top.key} at ${top.percent}. Least picked: ${bottom.key} at ${bottom.percent}. An equal share is ${this.fairPercent}.`;
  }

  run = async () => {
    if (this.running) {
      return;
    }
    let pool = this.pool;
    let indexOf = new Map(pool.map((key, i) => [key, i]));
    let counts = new Array<number>(pool.length).fill(0);
    this.running = true;
    this.done = 0;
    this.counts = counts;
    for (let n = 0; n < RUNS; n += BATCH) {
      for (let i = 0; i < BATCH; i++) {
        counts[indexOf.get(pickWinner(pool, [], []))!]++;
      }
      this.counts = [...counts];
      this.done = n + BATCH;
      await new Promise((resolve) => setTimeout(resolve, BATCH_MS));
      if (isDestroying(this)) {
        return;
      }
    }
    this.running = false;
  };

  <template>
    <article class='odds'>
      <header class='head'>
        <p class='eyebrow'>Odds check</p>
        <h1>{{if this.draw this.draw.cardTitle 'No draw linked'}}</h1>
        {{#unless this.problem}}
          <p class='lede'>
            <strong>{{this.pool.length}}</strong>
            entries are still in the draw. On the next spin each one has a
            <strong>1 in {{this.pool.length}}</strong>
            chance ({{this.fairPercent}}).
          </p>
        {{/unless}}
      </header>

      {{#if this.problem}}
        <Alert @tone='warning'>{{this.problem}}</Alert>
      {{else}}
        <div class='actions'>
          <Button
            @tone='primary'
            @appearance='accent'
            @size='l'
            @busy={{this.running}}
            @busyLabel='Drawing'
            {{on 'click' this.run}}
          >Run {{this.total}} practice draws</Button>
          <p class='progress' aria-live='polite'>
            {{#if this.done}}
              {{this.doneLabel}}
              of
              {{this.total}}
              practice draws
            {{else}}
              Nothing drawn yet
            {{/if}}
          </p>
        </div>

        <ol class='rows' data-odds-rows>
          {{#each this.rows key='key' as |row|}}
            <li class='row'>
              <span class='key'>{{row.key}}</span>
              <span class='track'><span
                  class='fill'
                  style={{row.fill}}
                ></span></span>
              <span class='num'>{{row.percent}}</span>
            </li>
          {{/each}}
        </ol>

        {{#if this.verdict}}
          <p class='verdict'>{{this.verdict}}</p>
        {{/if}}
        <p class='note'>
          The line on each bar marks an equal share. Practice draws use the same
          picker as the real draw and change nothing.
        </p>
      {{/if}}
    </article>

    <style scoped>
      .odds {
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
      .lede,
      .progress,
      .verdict,
      .note {
        margin: 0;
      }
      .lede {
        font-size: var(--boxel-font-size-lg);
      }
      .actions {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp);
      }
      .progress,
      .note {
        color: var(--muted-foreground);
      }
      .progress,
      .num {
        font-variant-numeric: tabular-nums;
      }
      .rows {
        display: grid;
        gap: var(--boxel-sp-xs);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .row {
        display: grid;
        grid-template-columns: minmax(5rem, 10rem) minmax(0, 1fr) 3.5rem;
        align-items: center;
        gap: var(--boxel-sp-sm);
      }
      .key {
        font-weight: 600;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .track {
        position: relative;
        height: 1.25rem;
        border-radius: var(--boxel-border-radius-sm);
        background-color: var(--muted);
        overflow: hidden;
      }
      .track::after {
        content: '';
        position: absolute;
        inset-block: 0;
        left: 50%;
        border-left: 2px solid var(--foreground);
      }
      .fill {
        display: block;
        height: 100%;
        background-color: var(--primary);
        transition: width 0.12s linear;
      }
      .num {
        text-align: right;
        font-size: var(--boxel-font-size-sm);
      }
      .verdict {
        font-weight: 600;
      }
      @media (prefers-reduced-motion: reduce) {
        .fill {
          transition: none;
        }
      }
    </style>
  </template>
}

class Tile extends Component<typeof OddsCheck> {
  <template>
    <FittedCard>
      <:eyebrow>Odds check</:eyebrow>
      <:title>{{@model.cardTitle}}</:title>
    </FittedCard>
  </template>
}

export class OddsCheck extends CardDef {
  static displayName = 'Odds Check';
  static icon = TrophyIcon;

  // The draw whose remaining entries are checked.
  @field draw = linksTo(() => LuckyDraw);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: OddsCheck) {
      return this.cardInfo?.name ?? this.draw?.cardTitle ?? 'Odds check';
    },
  });

  static isolated = Isolated;
  static embedded = Tile;
  static fitted = Tile;
}
