import {
  CardDef,
  Component,
  contains,
  containsMany,
  field,
  getFields,
  realmURL,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import DateTimeField from '@cardstack/base/datetime';
import CodeRefField from '@cardstack/base/code-ref';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import {
  loadCardDef,
  type Query,
  type ResolvedCodeRef,
} from '@cardstack/runtime-common';
import SaveCardCommand from '@cardstack/boxel-host/commands/save-card';
import { Button } from '@cardstack/pretui/components/button';
import { Alert } from '@cardstack/pretui/components/alert';
import { FittedCard } from '@cardstack/boxel-ui/components';
import { eq } from '@cardstack/boxel-ui/helpers';
import TrophyIcon from '@cardstack/boxel-icons/trophy';
import { Wheel } from './wheel';

// Decides the winners. Knows nothing about any event or where winners are shown.

const PAGE_SIZE = 100; // the largest page a card may ask for

// Pure helpers: how entries become keys, and how a key is picked.

// The key that makes an entry unique: trimmed, leading @ stripped, lowercased.
export function normalizeKey(raw: unknown): string {
  return String(raw ?? '')
    .trim()
    .replace(/^@+/, '')
    .trim()
    .toLowerCase();
}

// One label per person: entries whose keys normalize the same count once,
// and the first one's spelling (trimmed, leading @ stripped) is kept.
export function uniqueKeys(raw: unknown[]): string[] {
  let seen = new Map<string, string>();
  for (let value of raw) {
    let key = normalizeKey(value);
    if (key && !seen.has(key)) {
      seen.set(
        key,
        String(value ?? '')
          .trim()
          .replace(/^@+/, '')
          .trim(),
      );
    }
  }
  return [...seen.values()];
}

// Unbiased integer in [0, n) from crypto.getRandomValues (rejection sampling).
export function randomIndex(n: number): number {
  let limit = Math.floor(0x100000000 / n) * n;
  let buf = new Uint32Array(1);
  do {
    crypto.getRandomValues(buf);
  } while (buf[0] >= limit);
  return buf[0] % n;
}

// One key that has neither won nor been voided. Throws when none is left.
export function pickWinner(
  keys: string[],
  winners: string[],
  voided: string[],
): string {
  let taken = new Set([...winners, ...voided]);
  let pool = keys.filter((k) => !taken.has(k));
  if (!pool.length) {
    throw new Error('No eligible entries left to pick from.');
  }
  return pool[randomIndex(pool.length)];
}

// What close, spin and redraw write on a draw.
export interface DrawState {
  keys: string[];
  entriesFound?: number;
  closedAt?: Date;
  winners: string[];
  voided: string[];
  pending?: string;
}

// The winners shown so far: every saved winner except the one the wheel is
// still spinning towards.
export function revealedWinners(draw: {
  winners?: string[] | null;
  pending?: string;
}): string[] {
  return (draw.winners ?? []).filter((winner) => winner !== draw.pending);
}

// Applies a change to a draw and saves it. If the save is rejected, everything
// the change touched goes back to what it was, so nothing unsaved stays on
// screen or in the pool.
export async function commit<T extends object>(
  draw: T,
  change: Partial<T>,
  save: () => Promise<unknown>,
): Promise<void> {
  let before: Partial<T> = {};
  for (let key of Object.keys(change) as (keyof T)[]) {
    let value = draw[key];
    before[key] = (Array.isArray(value) ? [...value] : value) as T[keyof T];
  }
  Object.assign(draw, change);
  try {
    await save();
  } catch (e) {
    Object.assign(draw, before);
    throw e;
  }
}

// Where a draw's entries live: the realm it names, or else its own.
export function entriesRealmOf(draw: {
  entriesRealm?: string | null;
  [realmURL]?: URL;
}): string | undefined {
  return draw.entriesRealm || draw[realmURL]?.href;
}

class Isolated extends Component<typeof LuckyDraw> {
  @tracked configError: string | undefined;
  @tracked error: string | undefined;
  @tracked busy: 'close' | 'spin' | undefined;
  @tracked liveCount: number | undefined;
  // The winner the wheel is revealing, or last revealed.
  @tracked revealing: string | undefined;
  @tracked confirming: string | undefined;

  constructor(owner: any, args: any) {
    super(owner, args);
    this.check();
  }

  get keys(): string[] {
    return this.args.model.keys ?? [];
  }
  get winners(): string[] {
    return this.args.model.winners ?? [];
  }
  get voided(): string[] {
    return this.args.model.voided ?? [];
  }
  get shownWinners(): string[] {
    return revealedWinners(this.args.model);
  }
  get state(): DrawState {
    return this.args.model as unknown as DrawState;
  }
  // Saved, but kept out of the winners list until the wheel has landed on it.
  get hidden(): string | undefined {
    return this.args.model.pending;
  }
  // Closing the card mid-spin must not leave the winner hidden elsewhere.
  willDestroy() {
    super.willDestroy();
    this.args.model.pending = undefined;
  }
  get winnerCount(): number {
    return this.args.model.winnerCount ?? 1;
  }
  get isClosed(): boolean {
    return Boolean(this.args.model.closedAt);
  }
  get isFull(): boolean {
    return this.winners.length >= this.winnerCount;
  }
  get cannotSpin(): boolean {
    return (
      !this.isClosed ||
      this.isFull ||
      Boolean(this.busy) ||
      Boolean(this.hidden)
    );
  }
  get cannotRedraw(): boolean {
    return Boolean(this.busy) || Boolean(this.hidden);
  }
  get canRegather(): boolean {
    return this.isClosed && !this.winners.length && !this.voided.length;
  }

  // Validates the settings and, while the draw is open, counts entries so far.
  // Only for someone who can run the draw: a visitor cannot read the entries.
  async check() {
    if (!this.args.canEdit) {
      return;
    }
    try {
      await this.entryClass();
      this.configError = undefined;
    } catch (e: any) {
      this.configError = e?.message ?? String(e);
      return;
    }
    if (!this.isClosed && this.args.context?.store && this.args.model.id) {
      try {
        this.liveCount = (await this.gather()).found;
      } catch (e: any) {
        this.error = `Could not count entries: ${e?.message ?? e}`;
      }
    }
  }

  get entryRef(): ResolvedCodeRef | undefined {
    let ref = this.args.model.entryType as
      | { module: string; name: string }
      | undefined;
    if (!ref?.module || !ref?.name) {
      return undefined;
    }
    return {
      module: ref.module.startsWith('.')
        ? new URL(ref.module, this.args.model.id).href
        : ref.module,
      name: ref.name,
    } as ResolvedCodeRef;
  }

  async entryClass() {
    let ref = this.entryRef;
    if (!ref) {
      throw new Error('Set the entry card type in this draw’s settings.');
    }
    let entryClass: any;
    try {
      entryClass = await loadCardDef(ref, {
        // @ts-ignore import.meta is valid ESM, but some checkers read .gts as CJS
        loader: (import.meta as any).loader,
      });
    } catch (e: any) {
      throw new Error(
        `Could not load the entry card type ${ref.name}: ${e?.message ?? e}`,
      );
    }
    let key = this.args.model.keyField;
    if (!key || !(key in getFields(entryClass, { includeComputeds: true }))) {
      throw new Error(
        `Key field “${key ?? ''}” is not a field on ${ref.name}. Fix it in this draw’s settings.`,
      );
    }
    return entryClass;
  }

  // Every entry of the configured type in the entries realm, paged to the end.
  async gather(): Promise<{ found: number; keys: string[] }> {
    await this.entryClass();
    let store = this.args.context?.store;
    let realm = entriesRealmOf(this.args.model);
    if (!realm) {
      throw new Error('Set the entries realm in this draw’s settings.');
    }
    if (!store) {
      throw new Error('Open this draw in Boxel, signed in, to gather entries.');
    }
    let keyField = this.args.model.keyField!;
    let raw: unknown[] = [];
    for (let number = 0; ; number++) {
      let query: Query = {
        filter: { type: this.entryRef! },
        sort: [{ by: 'createdAt', direction: 'asc' }],
        page: { number, size: PAGE_SIZE },
      };
      let page = await store.search(query, [realm]);
      for (let entry of page) {
        raw.push((entry as any)[keyField]);
      }
      if (page.length < PAGE_SIZE) {
        break;
      }
    }
    return { found: raw.length, keys: uniqueKeys(raw) };
  }

  async save() {
    let commandContext = this.args.context?.commandContext;
    if (!commandContext) {
      throw new Error('Open this draw in Boxel, signed in, to change it.');
    }
    await new SaveCardCommand(commandContext).execute({
      card: this.args.model as CardDef,
    });
  }

  async run(kind: 'close' | 'spin', work: () => Promise<void>) {
    if (this.busy) {
      return;
    }
    this.busy = kind;
    this.error = undefined;
    this.confirming = undefined;
    try {
      await work();
    } catch (e: any) {
      this.error = e?.message ?? String(e);
    } finally {
      this.busy = undefined;
    }
  }

  close = () =>
    this.run('close', async () => {
      let { found, keys } = await this.gather();
      if (!keys.length) {
        throw new Error('No entries found. The draw was not closed.');
      }
      await commit(
        this.state,
        { keys, entriesFound: found, closedAt: new Date() },
        () => this.save(),
      );
    });

  spin = () =>
    this.run('spin', async () => {
      if (this.isFull) {
        throw new Error('Every winner has been drawn.');
      }
      await this.pickAndSave(this.winners, this.voided);
    });

  redraw = (voidedKey: string) =>
    this.run('spin', async () => {
      await this.pickAndSave(
        this.winners.filter((w) => w !== voidedKey),
        [...this.voided, voidedKey],
      );
    });

  // The pick happens here, before any animation. The wheel only reveals it.
  // Nothing on the draw changes unless the save goes through.
  async pickAndSave(winners: string[], voided: string[]) {
    let winner = pickWinner(this.keys, winners, voided);
    await commit(
      this.state,
      { winners: [...winners, winner], voided, pending: winner },
      () => this.save(),
    );
    this.revealing = winner;
  }

  revealed = () => {
    this.args.model.pending = undefined;
  };

  askRedraw = (key: string) => {
    this.confirming = key;
  };

  cancelRedraw = () => {
    this.confirming = undefined;
  };

  <template>
    <article class='draw'>
      <div class='layout'>
        <header class='head'>
          <h1>{{@model.prize}}</h1>
          <p class='count'>
            {{#if this.isClosed}}
              <strong>{{this.keys.length}}</strong>
              unique entries gathered from
              <strong>{{@model.entriesFound}}</strong>
              found. Closed.
            {{else if this.configError}}
              Not ready
            {{else if @canEdit}}
              <strong>{{if this.liveCount this.liveCount 0}}</strong>
              entries so far. Open.
            {{else}}
              Open for entries.
            {{/if}}
          </p>
        </header>

        {{#if this.configError}}
          <Alert @tone='danger' @title='This draw is not set up correctly'>
            {{this.configError}}
          </Alert>
        {{else}}
          <Wheel
            class='wheel'
            @labels={{this.keys}}
            @hubText={{@model.prize}}
            @winner={{this.revealing}}
            @onDone={{this.revealed}}
            @look={{@model.wheelLook}}
          />
        {{/if}}

        {{#if this.error}}
          <Alert @tone='danger'>{{this.error}}</Alert>
        {{/if}}

        <section class='side'>
          {{! Above the winners, so Spin stays in reach however long the list gets. }}
          {{#if @canEdit}}
            <div class='controls' role='toolbar' aria-label='Draw controls'>
              {{#if this.isClosed}}
                {{#if this.canRegather}}
                  <Button
                    @tone='neutral'
                    @appearance='outlined'
                    @size='l'
                    @busy={{eq this.busy 'close'}}
                    @busyLabel='Gathering'
                    @disabled={{eq this.busy 'spin'}}
                    {{on 'click' this.close}}
                  >Gather again</Button>
                {{/if}}
              {{else}}
                <Button
                  @tone='primary'
                  @appearance='accent'
                  @size='l'
                  @busy={{eq this.busy 'close'}}
                  @busyLabel='Gathering'
                  @disabled={{if this.configError true false}}
                  {{on 'click' this.close}}
                >Close</Button>
              {{/if}}
              <Button
                @tone='primary'
                @appearance='accent'
                @size='l'
                @busy={{eq this.busy 'spin'}}
                @busyLabel='Picking'
                @disabled={{this.cannotSpin}}
                {{on 'click' this.spin}}
              >Spin</Button>
            </div>
          {{else}}
            <p class='none'>Only the owner, signed in to Boxel, can run this
              draw.</p>
          {{/if}}
          <h2>Winners {{this.shownWinners.length}} of {{this.winnerCount}}</h2>
          <ol class='winners'>
            {{#each this.shownWinners as |winner|}}
              <li>
                <span class='winner'>{{winner}}</span>
                {{#if @canEdit}}
                  {{#if (eq this.confirming winner)}}
                    <Button
                      @tone='danger'
                      @appearance='accent'
                      @size='s'
                      @disabled={{this.cannotRedraw}}
                      {{on 'click' (fn this.redraw winner)}}
                    >Void and redraw</Button>
                    <Button
                      @tone='neutral'
                      @appearance='plain'
                      @size='s'
                      {{on 'click' this.cancelRedraw}}
                    >Keep</Button>
                  {{else}}
                    <Button
                      @tone='neutral'
                      @appearance='outlined'
                      @size='s'
                      @disabled={{this.cannotRedraw}}
                      {{on 'click' (fn this.askRedraw winner)}}
                    >Redraw</Button>
                  {{/if}}
                {{/if}}
              </li>
            {{else}}
              <li class='none'>No winners yet</li>
            {{/each}}
          </ol>

        </section>
      </div>
    </article>

    <style scoped>
      .draw {
        container-type: size;
        height: 100%;
        overflow-y: auto;
        box-sizing: border-box;
      }
      .layout {
        display: grid;
        grid-template-columns: minmax(0, 1fr);
        align-content: start;
        gap: var(--boxel-sp-lg);
        padding: var(--boxel-sp-lg);
      }
      .head {
        display: grid;
        gap: var(--boxel-sp-xs);
      }
      .count {
        color: var(--muted-foreground);
      }
      /* Sized from the height too, so the controls and winners stay on
         screen under it without scrolling. */
      .wheel {
        width: max(14rem, min(100%, 34rem, calc(100cqh - 29rem)));
        justify-self: center;
      }
      .side {
        display: grid;
        gap: var(--boxel-sp);
        align-content: start;
      }
      .winners {
        display: grid;
        gap: var(--boxel-sp-xs);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .winners li {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .winner {
        flex: 1 1 8rem;
        min-width: 0;
        font-size: var(--boxel-font-size-xl);
        font-weight: 700;
        overflow-wrap: break-word;
      }
      .none {
        color: var(--muted-foreground);
      }
      .controls {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-sm);
      }
      @container (min-width: 800px) {
        .layout {
          /* Equal side columns keep the wheel on the page's centre line. */
          grid-template-columns: minmax(0, 1fr) auto minmax(0, 1fr);
          align-items: start;
        }
        .head {
          grid-column: 1 / -1;
          justify-items: center;
          text-align: center;
        }
        .wheel {
          grid-column: 2;
          width: max(14rem, min(48cqw, calc(100cqh - 13.5rem)));
        }
        .layout > :not(.head, .wheel, .side) {
          grid-column: 1 / -1;
        }
        .side {
          grid-column: 3;
        }
      }
    </style>
  </template>
}

class Tile extends Component<typeof LuckyDraw> {
  <template>
    <FittedCard>
      <:eyebrow>Lucky draw</:eyebrow>
      <:title>{{@model.prize}}</:title>
      <:subtitle>{{@model.entryCountLabel}}</:subtitle>
    </FittedCard>
  </template>
}

class Edit extends Component<typeof LuckyDraw> {
  <template>
    <div class='settings'>
      <label><span>Prize</span><@fields.prize @format='edit' /></label>
      <label><span>Number of winners</span><@fields.winnerCount
          @format='edit'
        /></label>
      <label><span>Entry card type</span><@fields.entryType
          @format='edit'
        /></label>
      <label><span>Entries realm (the workspace URL entries are saved in; empty
          means this draw’s own workspace)</span><@fields.entriesRealm
          @format='edit'
        /></label>
      <label><span>Key field (a field name on the entry card)</span><@fields.keyField
          @format='edit'
        /></label>
    </div>
    <style scoped>
      .settings {
        display: grid;
        gap: var(--boxel-sp);
        padding: var(--boxel-sp-lg);
      }
      label {
        display: grid;
        gap: var(--boxel-sp-4xs);
      }
      span {
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
      }
    </style>
  </template>
}

export class LuckyDraw extends CardDef {
  static displayName = 'Lucky Draw';
  static icon = TrophyIcon;
  static prefersWideFormat = true;

  // Settings
  @field prize = contains(StringField);
  @field winnerCount = contains(NumberField);
  @field entryType = contains(CodeRefField);
  // The realm close() searches: every instance of the entry type in it counts.
  // Empty: the draw's own realm.
  @field entriesRealm = contains(StringField);
  // The name of one field on the entry type. Its value is the wheel label and
  // the key that makes an entry unique.
  @field keyField = contains(StringField);
  // 'sandworm' draws the wheel as a sandworm's maw. Empty: a prize wheel.
  @field wheelLook = contains(StringField);

  // Written by close()
  @field keys = containsMany(StringField);
  @field entriesFound = contains(NumberField);
  @field closedAt = contains(DateTimeField);

  // Written by spin() and redraw()
  @field winners = containsMany(StringField);
  @field voided = containsMany(StringField);

  // A winner that is saved but not yet shown, while the wheel spins. Not a
  // field: it is never saved.
  @tracked pending: string | undefined;

  @field entryCountLabel = contains(StringField, {
    computeVia: function (this: LuckyDraw) {
      return this.closedAt
        ? `${this.keys?.length ?? 0} entries, closed`
        : 'Open for entries';
    },
  });

  @field cardTitle = contains(StringField, {
    computeVia: function (this: LuckyDraw) {
      return this.cardInfo?.name ?? this.prize ?? 'Untitled Lucky Draw';
    },
  });

  static isolated = Isolated;
  static embedded = Tile;
  static fitted = Tile;
  static edit = Edit;
}
