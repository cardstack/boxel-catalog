// Search: finds cards in the middle of a board and hands them on as a list.
// Pick a card type (the dropdown lists the types in this workspace, or wire
// in an example card: "cards like this one"), then write conditions, one per
// line:
//   decision is waiting        title contains Mei       price > 100
//   status is not done         score >= 7               (also <, <=, >)
// Sort by a field, keep the first N. Out come the cards (for a For each
// frame's cards, or Card Action's cards), how many, and their titles one per
// line (for an AI Action, or a For each frame's list).
// Wave 2 of Card Cascade's commands (search-cards by query).
import {
  CardDef,
  Component,
  field,
  contains,
  linksTo,
  linksToMany,
  realmURL,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import TextAreaField from '@cardstack/base/text-area';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import { identifyCard } from '@cardstack/runtime-common';
import { parseType, typeText } from './card-shapes';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { tracked } from '@glimmer/tracking';
import { eq } from '@cardstack/boxel-ui/helpers';
import SearchIcon from '@cardstack/boxel-icons/search';
import { SearchCardsByQueryCommand } from '@cardstack/boxel-host/commands/search-cards';

type Env = {
  commandContext: any;
  store: any;
  say?: (t: string) => void;
};
type Ref = { module: string; name: string };
export type TypeOption = Ref & { label: string; count: number };

const concatCount = (n: number) => `${n} found`;
const titleOf = (c: any) =>
  String(c?.cardTitle ?? c?.title ?? c?.id?.split('/').pop() ?? 'a card');

function valueOf(raw: string) {
  const t = raw.trim().replace(/^["']|["']$/g, '');
  if (/^-?\d+(\.\d+)?$/.test(t)) return Number(t);
  if (t === 'true' || t === 'false') return t === 'true';
  return t;
}

// one condition line → a filter on the type, or a reason it can't be read
const OPS: [RegExp, (f: string, v: any, on: Ref) => any][] = [
  [/^(.+?)\s+is not\s+(.+)$/i, (f, v, on) => ({ not: { on, eq: { [f]: v } } })],
  [/^(.+?)\s+contains\s+(.+)$/i, (f, v, on) => ({ on, contains: { [f]: v } })],
  [/^(.+?)\s*>=\s*(.+)$/, (f, v, on) => ({ on, range: { [f]: { gte: v } } })],
  [/^(.+?)\s*<=\s*(.+)$/, (f, v, on) => ({ on, range: { [f]: { lte: v } } })],
  [/^(.+?)\s*>\s*(.+)$/, (f, v, on) => ({ on, range: { [f]: { gt: v } } })],
  [/^(.+?)\s*<\s*(.+)$/, (f, v, on) => ({ on, range: { [f]: { lt: v } } })],
  [/^(.+?)\s+(?:is|=|==)\s+(.+)$/i, (f, v, on) => ({ on, eq: { [f]: v } })],
  [/^(.+?)\s*=\s*(.+)$/, (f, v, on) => ({ on, eq: { [f]: v } })],
];
export function conditionsToFilters(text: string | null | undefined, on: Ref) {
  const filters: any[] = [];
  for (const raw of String(text ?? '').split('\n')) {
    const line = raw.trim();
    if (!line) continue;
    const hit = OPS.find(([re]) => re.test(line));
    if (!hit)
      throw new Error(
        `can’t read the condition “${line}” (try “field is value”, “field contains words”, “field > 3”)`,
      );
    const m = line.match(hit[0])!;
    filters.push(hit[1](m[1].trim(), valueOf(m[2]), on));
  }
  return filters;
}

export async function listTypes(here: string): Promise<TypeOption[]> {
  const res = await fetch(`${here}_types`, {
    headers: { Accept: 'application/json' },
  });
  if (!res.ok) throw new Error(`the workspace said ${res.status}`);
  const doc: any = await res.json();
  const types: TypeOption[] = [];
  for (const e of (doc?.data ?? []) as any[]) {
    if (e?.attributes?.kind && e.attributes.kind !== 'instance') continue;
    const id = String(e?.id ?? '');
    const cut = id.lastIndexOf('/');
    if (cut <= 0) continue;
    const name = id.slice(cut + 1);
    if (!name || name === 'CardDef') continue;
    types.push({
      module: id.slice(0, cut),
      name,
      label: String(e.attributes?.displayName ?? name),
      count: Number(e.attributes?.total ?? 0),
    });
  }
  // the same name from two places (a copied board's own code): say where
  const named = new Map<string, number>();
  for (const t of types) named.set(t.label, (named.get(t.label) ?? 0) + 1);
  for (const t of types)
    if ((named.get(t.label) ?? 0) > 1) {
      const path = t.module.startsWith(here)
        ? t.module.slice(here.length)
        : t.module;
      const dir = path.includes('/')
        ? path.slice(0, path.lastIndexOf('/'))
        : '';
      t.label = `${t.label} · ${dir || 'top level'}`;
    }
  return types.sort((a, b) => a.label.localeCompare(b.label));
}

class SearchView extends Component<typeof Search> {
  @tracked busy = '';
  @tracked problem = '';
  @tracked types: TypeOption[] = [];

  get typeLabel() {
    const r = this.args.model.typeRef;
    return r ? r.name : '';
  }
  get count() {
    return ((this.args.model.results ?? []) as any[]).filter(Boolean).length;
  }
  get shown() {
    return ((this.args.model.results ?? []) as any[])
      .filter(Boolean)
      .slice(0, 12)
      .map(titleOf);
  }
  get more() {
    return Math.max(0, this.count - 12);
  }
  get here() {
    return (this.args.model as any)[realmURL]?.href ?? '';
  }
  // the card types in this workspace, counted, for the dropdown: the
  // workspace's own type list (_types), the same one its card grid filters by
  loadTypes = async () => {
    if (this.busy) return;
    const here = this.here;
    if (!here) {
      this.problem = 'Open the card in its workspace to choose a type.';
      return;
    }
    this.busy = 'Looking at this workspace…';
    this.problem = '';
    try {
      const types = await listTypes(here);
      this.types = types;
      if (!this.types.length)
        this.problem = 'No cards found in this workspace.';
    } catch (e: any) {
      this.problem = `Couldn’t list the card types: ${e?.message ?? e}`;
    } finally {
      this.busy = '';
    }
  };
  pickType = (ev: Event) => {
    const v = (ev.target as HTMLSelectElement).value;
    const t = this.types.find((o) => `${o.module}#${o.name}` === v);
    if (!t) return;
    this.args.model.type = typeText(t);
  };
  edit = (name: 'conditions' | 'sortBy', ev: Event) => {
    (this.args.model as any)[name] = (ev.target as HTMLInputElement).value;
  };
  setLimit = (ev: Event) => {
    const n = Number((ev.target as HTMLInputElement).value);
    this.args.model.limit = Number.isFinite(n) && n > 0 ? n : (null as any);
  };
  toggle = (name: 'newestFirst' | 'everywhere') => {
    (this.args.model as any)[name] = !(this.args.model as any)[name];
  };
  key = (t: TypeOption) => `${t.module}#${t.name}`;
  isPicked = (t: TypeOption) => this.key(t) === this.args.model.type;
  searchNow = async () => {
    this.busy = 'Searching…';
    this.problem = '';
    try {
      await this.args.model.cascadeRun!({
        commandContext: (this.args.context as any)?.commandContext,
        store: (this.args.context as any)?.store,
      });
    } catch (e: any) {
      this.problem = e?.message ?? String(e);
    } finally {
      this.busy = '';
    }
  };

  <template>
    <article class='search' data-search-card>
      <header>
        <span class='mark'>⌕</span>
        <strong>Search</strong>
        <span class='what'>{{if
            this.typeLabel
            this.typeLabel
            'pick a card type'
          }}</span>
      </header>
      <div class='row'>
        {{#if this.types.length}}
          <select
            aria-label='Card type'
            data-search-type
            {{on 'change' this.pickType}}
          >
            <option value=''>Card type…</option>
            {{#each this.types as |t|}}
              <option
                value={{this.key t}}
                selected={{this.isPicked t}}
              >{{t.label}} ({{t.count}})</option>
            {{/each}}
          </select>
        {{else}}
          <button
            type='button'
            class='plain'
            data-search-load-types
            {{on 'click' this.loadTypes}}
          >{{if
              this.typeLabel
              'Change card type…'
              'Choose a card type…'
            }}</button>
        {{/if}}
      </div>
      <textarea
        aria-label='Conditions'
        placeholder='Conditions, one per line: decision is waiting · title contains Mei · price > 100'
        value={{@model.conditions}}
        data-search-conditions
        {{on 'input' (fn this.edit 'conditions')}}
      ></textarea>
      <div class='row small'>
        <input
          aria-label='Sort by field'
          placeholder='sort by (field)'
          value={{@model.sortBy}}
          data-search-sort
          {{on 'input' (fn this.edit 'sortBy')}}
        />
        <label><input
            type='checkbox'
            checked={{@model.newestFirst}}
            {{on 'change' (fn this.toggle 'newestFirst')}}
          />
          biggest first</label>
        <input
          class='limit'
          type='number'
          min='1'
          aria-label='How many at most'
          placeholder='max'
          value={{@model.limit}}
          data-search-limit
          {{on 'input' this.setLimit}}
        />
      </div>
      <label class='small everywhere'><input
          type='checkbox'
          checked={{@model.everywhere}}
          {{on 'change' (fn this.toggle 'everywhere')}}
        />
        search every workspace I can open, not just this one</label>
      <section class='out' aria-live='polite'>
        {{#if this.problem}}
          <p class='problem'>{{this.problem}}</p>
        {{else if this.busy}}
          <p class='wait'>{{this.busy}}</p>
        {{else if this.count}}
          <ul>
            {{#each this.shown as |t|}}<li>{{t}}</li>{{/each}}
          </ul>
          {{#if this.more}}<p class='wait'>and {{this.more}} more</p>{{/if}}
        {{else if (eq @model.count 0)}}
          <p class='wait'>Nothing matched.</p>
        {{else}}
          <p class='wait'>What it finds appears here after a run.</p>
        {{/if}}
      </section>
      <footer>
        <span class='by'>{{if this.count (concatCount this.count) ''}}</span>
        <button
          type='button'
          class='go'
          disabled={{if this.busy true false}}
          data-search-now
          {{on 'click' this.searchNow}}
        >Search now</button>
      </footer>
    </article>
    <style scoped>
      .search {
        height: 100%;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 12px;
        background: var(--cc-surface, #16181d);
        color: #e3f1ec;
        font:
          13px/1.4 Inter,
          system-ui,
          sans-serif;
        overflow: hidden;
      }
      header {
        display: flex;
        align-items: baseline;
        gap: 8px;
      }
      .mark {
        color: #5eead4;
      }
      header strong {
        font-size: 14px;
      }
      .what {
        color: #9fbdb4;
        font-size: 12px;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .row {
        display: flex;
        gap: 6px;
        align-items: center;
      }
      .row > select,
      .row > .plain {
        flex: 1;
      }
      .small {
        font-size: 12px;
        color: #9fbdb4;
      }
      .row.small input:not([type='checkbox']) {
        flex: 1;
        min-width: 0;
      }
      .row.small .limit {
        flex: 0 0 56px;
      }
      .everywhere {
        display: flex;
        gap: 6px;
        align-items: center;
      }
      select,
      textarea,
      input:not([type='checkbox']),
      .plain {
        box-sizing: border-box;
        background: var(--cc-well, #0d0f12);
        color: #e3f1ec;
        border: 1px solid #24423b;
        border-radius: 6px;
        padding: 5px 8px;
        font: inherit;
      }
      .plain {
        text-align: left;
        cursor: pointer;
        color: #9fbdb4;
      }
      textarea {
        width: 100%;
        resize: none;
        min-height: 56px;
        font-family: ui-monospace, monospace;
        font-size: 12px;
      }
      select:focus-visible,
      textarea:focus-visible,
      input:focus-visible,
      button:focus-visible {
        outline: 2px solid #5eead4;
        outline-offset: 1px;
      }
      .out {
        flex: 1;
        min-height: 0;
        overflow: auto;
        background: var(--cc-well, #0d0f12);
        border-radius: 6px;
        padding: 8px 10px;
      }
      ul {
        margin: 0;
        padding-left: 16px;
      }
      li {
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .wait {
        margin: 0;
        color: #7a948c;
      }
      .problem {
        margin: 0;
        color: #fca5a5;
      }
      footer {
        display: flex;
        align-items: center;
        gap: 8px;
      }
      .by {
        flex: 1;
        color: #7a948c;
        font-size: 11px;
      }
      .go {
        background: #5eead4;
        color: #0e1a17;
        border: 0;
        border-radius: 6px;
        padding: 5px 12px;
        font-weight: 600;
        cursor: pointer;
      }
      .go[disabled] {
        opacity: 0.6;
        cursor: default;
      }
    </style>
  </template>
}

export class Search extends CardDef {
  static displayName = 'Search';
  static icon = SearchIcon;
  static cascadeKind = 'step';
  // what a copy without results keeps (its settings); the rest is what a run made
  static cascadeInputs = [
    'type',
    'example',
    'conditions',
    'sortBy',
    'newestFirst',
    'limit',
    'everywhere',
  ];
  static cascadeLabels = {
    type: 'the type (from a Card Type)',
    example: 'cards like this one',
    conditions: 'conditions (one per line)',
    sortBy: 'sort by',
    newestFirst: 'biggest first',
    limit: 'how many at most',
    everywhere: 'every workspace',
    results: 'the cards it found',
    count: 'how many',
    titles: 'their titles, one per line',
  };

  // what kind of card: chosen from the dropdown, or taken from an example card
  // as "<module>#<Name>", the same line a Card Type sends down a wire
  @field type = contains(StringField);
  @field example = linksTo(CardDef);
  @field conditions = contains(TextAreaField);
  @field sortBy = contains(StringField);
  @field newestFirst = contains(BooleanField);
  @field limit = contains(NumberField);
  @field everywhere = contains(BooleanField);
  // out
  @field results = linksToMany(CardDef);
  @field count = contains(NumberField);
  @field titles = contains(TextAreaField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Search) {
      const t = parseType(this.type)?.name;
      return t ? `Find ${t} cards` : 'Search';
    },
  });

  get typeRef(): Ref | undefined {
    if (this.example) {
      const r: any = identifyCard((this.example as any).constructor);
      if (r?.module && r?.name) return { module: r.module, name: r.name };
    }
    return parseType(this.type);
  }

  cascadeSummary() {
    return typeof this.count === 'number' ? `${this.count} found` : '';
  }

  async cascadeRun(env: Env) {
    const ctx = env.commandContext;
    if (!ctx)
      throw new Error('this view can’t search; run it from its workspace');
    const on = this.typeRef;
    if (!on)
      throw new Error(
        'pick a card type to look for (or wire in an example card)',
      );
    const filter = {
      every: [{ type: on }, ...conditionsToFilters(this.conditions, on)],
    };
    const sortBy = (this.sortBy ?? '').trim();
    const query: any = { filter, page: { size: 1000 } };
    if (sortBy)
      query.sort = [
        {
          by: sortBy,
          ...(['lastModified', 'createdAt', 'cardURL'].includes(sortBy)
            ? {}
            : { on }),
          direction: this.newestFirst ? 'desc' : 'asc',
        },
      ];
    const r: any = await new SearchCardsByQueryCommand(ctx).execute({
      query,
    } as any);
    let found: CardDef[] = ((r?.instances ?? []) as CardDef[]).filter(Boolean);
    const here = (this as any)[realmURL]?.href ?? '';
    if (!this.everywhere && here)
      found = found.filter((c) => String(c.id ?? '').startsWith(here));
    const max = Number(this.limit);
    if (Number.isFinite(max) && max > 0) found = found.slice(0, max);
    this.results = found as any;
    this.count = found.length;
    this.titles = found.map(titleOf).join('\n');
    env.say?.(
      `Found ${found.length} ${on.name} card${found.length === 1 ? '' : 's'}`,
    );
  }

  static isolated = SearchView;
  static embedded = SearchView;
  static fitted = SearchView;
}
