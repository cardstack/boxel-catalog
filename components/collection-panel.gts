import GlimmerComponent from '@glimmer/component';
import PlusIcon from '@cardstack/boxel-icons/plus';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { guidFor } from '@ember/object/internals';
import { consume } from 'ember-provide-consume-context';
import { debounce } from 'lodash-es';
import { eq, not } from '@cardstack/boxel-ui/helpers';
import type { CardCrudFunctions } from '@cardstack/base/card-api';
import {
  identifyCard,
  searchEntryWireQueryFromQuery,
  CardCrudFunctionsContextName,
  type Query,
  type Filter,
  type CodeRef,
  type SearchEntryWireQuery,
  type getCards,
} from '@cardstack/runtime-common';
import type { CardContext, CardDef } from '@cardstack/base/card-api';

import { Table, type TableColumn } from '@cardstack/catalog/components/table';
import { Alert } from '@cardstack/pretui/components/alert';
import { Button } from '@cardstack/pretui/components/button';
import { Input } from '@cardstack/pretui/components/input';
import { SegmentedControl } from '@cardstack/pretui/components/segmented-control';

type View = 'grid' | 'strip' | 'table';

interface Signature {
  Args: {
    /** The card type this panel lists. A class, not a display name — see below. */
    cardClass: typeof CardDef;
    context?: CardContext;
    realms: string[];
    /** Table columns. Keys are read straight off the resolved instance. */
    columns: TableColumn[];
    /** What the panel is called, for the table caption and the empty state. */
    label: string;
    searchPlaceholder?: string;
    newLabel?: string;
    /**
     * Field to sort by. Defaults to `title`.
     *
     * It has to be an argument rather than a constant because a sort naming a
     * field the card does not have returns an EMPTY result, not an unsorted
     * one — so a card whose human label lives under another name (Clause.name,
     * Signatory.signingTitle) silently renders as "none yet" instead of its
     * rows. The default keeps every existing consumer unchanged.
     */
    sortBy?: string;
    /** Which view the panel opens in. Defaults to `grid`. */
    defaultView?: 'grid' | 'strip' | 'table';
    /**
     * Whether this collection may be added to. Defaults to true.
     *
     * Exists for collections where creating a row by hand is not merely
     * unnecessary but wrong — an audit trail whose entries can be typed in is
     * not an audit trail, and a derived view (contracts inside a notice window)
     * has nothing to create because membership is computed.
     */
    allowCreate?: boolean;
    /**
     * Optional scope applied to the resolved rows.
     *
     * The panel runs its own query, so a consumer holding a scope (a saved
     * view) otherwise has no way to narrow this list and the two disagree on
     * screen. Omitting it keeps every row.
     */
    rowFilter?: (card: CardDef) => boolean;
    /**
     * Optional filter composed into the panel's ONE query — so unlike
     * `rowFilter` (client-side, table rows only) it narrows the grid, the
     * strip AND the table identically, by construction. Use it for a scope on
     * a field value (`{ eq: { listingStatus: 'active' } }`); it joins the type
     * filter under one `every`.
     */
    extraFilter?: Filter;
  };
  /**
   * Optional custom cell renderer, forwarded to `Table`.
   *
   * Without it a column marked `custom: true` renders the raw field object —
   * an AmountWithCurrency prints as "[object Object]" and a boolean as "true".
   * Callers that pass no block keep the `{{get row column.key}}` fallback.
   */
  Blocks: {
    cell: [CardDef, TableColumn];
  };
  Element: HTMLElement;
}

/**
 * One catalogue panel: the same set of cards as a tile grid or as a table,
 * with one search box over both.
 *
 * Three decisions worth stating:
 *
 *  1. **The type filter is a CodeRef, not `_cardType`.** Matching on the
 *     display name is an exact string match, so it silently drops subclasses.
 *     `identifyCard` derives the ref from the class, so a subclass is
 *     included by construction.
 *
 *  2. **Grid tiles come from `@context.searchResultsComponent`.** That gets
 *     prerendered fitted HTML and the operator-mode overlay — hover highlight
 *     and click-to-open — with no per-tile wiring. The cost is that a
 *     prerendered tile cannot resolve `linksTo`, which is why every card in
 *     this app carries denormalized name fields.
 *
 *  3. **Both views read ONE query object.** `query` is built once; the grid
 *     passes it through `searchEntryWireQueryFromQuery` and the table hands
 *     the same thing to `getCards`. Toggling grid ↔ table changes how rows are
 *     drawn and never which rows are present.
 */
// A row cell as display text: rows carry arbitrary values, and only text,
// numbers and booleans render as themselves.
function cellText(row: unknown, key: string): string {
  let value = (row as Record<string, unknown> | null)?.[key];
  if (value == null) return '';
  return typeof value === 'object' ? '' : String(value);
}

// A cell's sortable value: numbers and dates by value, money by its amount,
// everything else as text.
function sortValue(value: unknown): number | string {
  if (typeof value === 'number') return value;
  if (value instanceof Date) return value.getTime();
  let amount = (value as { amount?: unknown } | null)?.amount;
  if (typeof amount === 'number') return amount;
  if (value == null || typeof value === 'object') return '';
  return String(value);
}

export function compareCells(a: unknown, b: unknown): number {
  let left = sortValue(a);
  let right = sortValue(b);
  if (typeof left === 'number' && typeof right === 'number') {
    return left - right;
  }
  return String(left).localeCompare(String(right), undefined, {
    numeric: true,
  });
}

export class CollectionPanel extends GlimmerComponent<Signature> {
  // Prefixes the ids that name each tile's button after its own card.
  uid = guidFor(this);
  get canAdd(): boolean {
    return Boolean(this.canCreate && this.cardCrudFunctions?.createCard);
  }

  @consume(CardCrudFunctionsContextName)
  declare cardCrudFunctions: CardCrudFunctions | undefined;

  // A register reads better as a table; such consumers pass
  // `@defaultView='table'`.
  @tracked view: View = this.args.defaultView ?? 'grid';
  @tracked search = '';
  @tracked sortKey: string | undefined;
  @tracked sortDescending = false;

  private tableQuery: ReturnType<getCards> | undefined;

  constructor(owner: unknown, args: Signature['Args']) {
    super(owner as never, args as never);
    // Live: a card created in another tab appears here without a reload, and
    // nothing has to be appended to a list to make that happen.
    this.tableQuery = this.args.context?.getCards(
      this,
      () => this.query,
      () => this.args.realms,
      { isLive: true },
    );
  }

  private setSearchNow = debounce((value: string) => {
    this.search = value;
  }, 250);

  // Debounce the tracked assignment, not the input's value — the box must feel
  // immediate; it is the query that waits.
  setSearch = (value: string) => {
    this.setSearchNow(value);
  };

  viewOptions = [
    { value: 'grid', label: 'Grid' },
    { value: 'strip', label: 'Strip' },
    { value: 'table', label: 'Table' },
  ];

  setView = (view: string) => {
    this.view = view as View;
  };

  clear = (_event?: Event) => {
    // Cancel first: a Clear pressed inside the 250ms window would otherwise
    // let the trailing invocation put the term straight back.
    this.setSearchNow.cancel();
    this.search = '';
  };

  willDestroy() {
    super.willDestroy();
    this.setSearchNow.cancel();
  }

  get ref(): CodeRef | undefined {
    return identifyCard(this.args.cardClass);
  }

  // No text → a plain type filter. Text → the type AND (full-document
  // `matches` OR title `contains`). Both halves of the `any` are needed:
  // `matches` finds a term buried in a description but can miss the title the
  // reader obviously meant; `contains` on cardTitle guarantees that case.
  private get filter(): Filter | undefined {
    let ref = this.ref;
    if (!ref) {
      return undefined;
    }
    let text = this.search.trim();
    // `extraFilter` joins the same `every` as the type filter, so every view
    // reads an identically-scoped query — see the arg's own doc note.
    let scope: Filter[] = this.args.extraFilter ? [this.args.extraFilter] : [];
    if (!text) {
      return scope.length
        ? { every: [{ type: ref }, ...scope] }
        : { type: ref };
    }
    return {
      every: [
        { type: ref },
        ...scope,
        { any: [{ matches: text }, { contains: { cardTitle: text } }] },
      ],
    };
  }

  get query(): Query | undefined {
    let filter = this.filter;
    let ref = this.ref;
    // Returning undefined while the ref or the realms are unresolved renders
    // nothing, rather than querying every realm for every type.
    if (!filter || !ref || !this.args.realms.length) {
      return undefined;
    }
    // `sort` without `on` returns an EMPTY result rather than an unsorted one.
    let by = this.args.sortBy ?? 'title';
    return { filter, sort: [{ by, on: ref, direction: 'asc' }] };
  }

  get wireQuery(): SearchEntryWireQuery | undefined {
    let query = this.query;
    if (!query) {
      return undefined;
    }
    return {
      ...searchEntryWireQueryFromQuery(query),
      realms: this.args.realms,
    };
  }

  get canCreate(): boolean {
    return this.args.allowCreate !== false;
  }

  get rows(): CardDef[] {
    // Filter the dead slots: a deleted target leaves its slot in place, so a
    // raw iteration renders an empty row and a raw `.length` counts a card
    // that no longer exists.
    let instances = ((this.tableQuery?.instances ?? []) as CardDef[]).filter(
      Boolean,
    );
    if (this.args.rowFilter) {
      instances = instances.filter(this.args.rowFilter);
    }
    let key = this.sortKey;
    if (!key) {
      return instances;
    }
    let direction = this.sortDescending ? -1 : 1;
    return [...instances].sort(
      (a, b) => compareCells((a as any)[key!], (b as any)[key!]) * direction,
    );
  }

  get isLoading(): boolean {
    return Boolean(this.tableQuery?.isLoading);
  }

  // Same rule as the queue: a live query reports isLoading on every
  // revalidation, and any save in the realm triggers one. Dim the rows,
  // never replace them.
  get isRefreshing(): boolean {
    return this.isLoading && this.rows.length > 0;
  }

  // A failed query or a rejected write is reported as a problem, never as an
  // empty collection.
  @tracked private createProblem: string | undefined;

  get problem(): string | undefined {
    if (this.createProblem) {
      return this.createProblem;
    }
    let errors = (this.tableQuery as any)?.errors as
      | { message?: string }[]
      | undefined;
    if (!errors?.length) {
      return undefined;
    }
    return errors[0]?.message ?? 'The query could not run.';
  }

  get emptyMessage(): string {
    return this.search.trim()
      ? `Nothing in ${this.args.label} matches “${this.search.trim()}”.`
      : `No ${this.args.label.toLowerCase()} yet.`;
  }

  sortBy = (key: string) => {
    if (this.sortKey === key) {
      this.sortDescending = !this.sortDescending;
      return;
    }
    this.sortKey = key;
    this.sortDescending = false;
  };

  openRow = (row: CardDef) => {
    if (row?.id) {
      this.cardCrudFunctions?.viewCard?.(new URL(row.id));
    }
  };

  @tracked creating = false;

  // The panel knows its own type, so it can create one in the first realm.
  create = async (_event?: Event) => {
    let make = this.cardCrudFunctions?.createCard;
    let ref = this.ref;
    let realm = this.args.realms[0];
    if (!make || !ref || !realm) {
      return;
    }
    this.creating = true;
    this.createProblem = undefined;
    try {
      await make(ref, new URL(realm), { realmURL: new URL(realm) });
    } catch (error: any) {
      this.createProblem = error?.message ?? String(error);
    } finally {
      this.creating = false;
    }
  };

  openEntry = (id: string, _event?: Event) => {
    if (id) {
      this.cardCrudFunctions?.viewCard?.(new URL(id));
    }
  };

  <template>
    <section class='cp' aria-label={{@label}} ...attributes>
      <div class='cp-bar'>
        <label class='sr-only' for='cp-search-{{@label}}'>Search
          {{@label}}</label>
        {{! The bar sizes this wrapper; a class on Input lands on the inner <input>. }}
        <div class='cp-search'>
          <Input
            id='cp-search-{{@label}}'
            @type='search'
            @value={{this.search}}
            @onInput={{this.setSearch}}
            @placeholder={{if @searchPlaceholder @searchPlaceholder 'Search…'}}
            autocomplete='off'
          />
        </div>
        {{#if this.search}}
          <Button
            @tone='neutral'
            @appearance='outlined'
            @size='xs'
            {{on 'click' this.clear}}
          >Clear</Button>
        {{/if}}
        <div class='cp-right'>
          {{! View selector first, then the add action, so the action does not
              read as another view option. }}
          <SegmentedControl
            @options={{this.viewOptions}}
            @value={{this.view}}
            @onValueChange={{this.setView}}
          />
          {{#if this.canAdd}}
            <Button
              @tone='primary'
              @appearance='accent'
              @size='xs'
              @busy={{this.creating}}
              {{on 'click' this.create}}
            >
              {{#unless this.creating}}
                <PlusIcon width='14' height='14' aria-hidden='true' />
              {{/unless}}
              New
              {{@newLabel}}
            </Button>
          {{/if}}
        </div>
      </div>

      {{#if this.problem}}
        <Alert @tone='danger' @title='{{@label}} could not load.'>
          {{this.problem}}
        </Alert>

      {{else if (not @context.getCards)}}
        <p class='cp-note'>This view has no card context, so it can't list
          {{@label}}.</p>

      {{else if (eq this.view 'table')}}
        {{! Sort is owned here: passing `onSort` puts the table in controlled
            mode, so it reflects this component's order. }}
        <Table
          class={{if this.isRefreshing 'cp-busy'}}
          @columns={{@columns}}
          @pageSize={{5}}
          @items={{this.rows}}
          @rowKey='id'
          @sortKey={{this.sortKey}}
          @sortDescending={{this.sortDescending}}
          @onSort={{this.sortBy}}
          @onRowClick={{this.openRow}}
          @caption={{@label}}
          @emptyMessage={{this.emptyMessage}}
        >
          <:cell as |row column|>
            {{#if (has-block 'cell')}}
              {{yield row column to='cell'}}
            {{else}}
              {{cellText row column.key}}
            {{/if}}
          </:cell>
        </Table>

      {{else if @context.searchResultsComponent}}
        {{#let (component @context.searchResultsComponent) as |Search|}}
          {{! @mode='none' keeps every tile inert. It is not lazy loading —
              'hover' would fetch one card per hover, which a catalogue people
              scan is exactly the wrong place for. }}
          <Search @query={{this.wireQuery}} @mode='none' as |results|>
            <span id='{{this.uid}}-open' hidden>Open</span>
            <div class='cp-grid {{if (eq this.view "strip") "cp-strip"}}'>
              {{#each results.entries key='id' as |entry i|}}
                <div
                  class='cp-tile {{if (eq this.view "strip") "cp-tile-strip"}}'
                >
                  <entry.component id='{{this.uid}}-card-{{i}}' />
                  {{#if this.cardCrudFunctions.viewCard}}
                    <button
                      type='button'
                      class='tile-hit'
                      aria-labelledby='{{this.uid}}-open {{this.uid}}-card-{{i}}'
                      {{on 'click' (fn this.openEntry entry.id)}}
                    ></button>
                  {{/if}}
                </div>
              {{else}}
                {{#if results.isLoading}}
                  <p class='cp-note' role='status'>Loading…</p>
                {{else}}
                  <p class='cp-note'>{{this.emptyMessage}}</p>
                {{/if}}
              {{/each}}
            </div>
          </Search>
        {{/let}}

      {{else}}
        <p class='cp-note'>This view can't render card tiles, so the grid is
          unavailable. Switch to Table to see these
          {{@label}}.</p>
      {{/if}}
    </section>

    <style scoped>
      .cp {
        /* The shell sits in a card of unknown width, so the toolbar sizes against
           its OWN container rather than the viewport. Named, because this panel
           also renders fitted tiles that query `fitted-card`. */
        container-type: inline-size;
        container-name: cp;
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-xs);
        min-width: 0;
        font-family: var(--font-sans);
        color: var(--foreground);
      }

      .cp-bar {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
        /* Wrapping is the narrow fallback, not the default — see the reflow
           order below. */
        flex-wrap: wrap;
      }
      /* `flex: 0 1 24rem`, NOT `flex: 1` + `max-width: 24rem`. The two look
         equivalent and are not: with flex-grow the search is ALLOCATED the whole
         remaining line and max-width only clamps what it PAINTS, so the
         difference stays allocated as dead space that shoves everything after it
         across. Basis-as-maximum with no grow paints the same width, keeps the
         item shrinkable so the reflow order below still works, and leaves the
         slack at the end of the group where it belongs. */
      .cp-search {
        flex: 0 1 24rem;
        min-width: 8rem;
      }
      /* The right group takes the slack with one margin-left: auto, and wraps
         as a unit in the reflow below. */
      .cp-right {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
        flex: 0 0 auto;
        margin-left: auto;
      }
      /* The reflow, in order, and no step ever introduces a scroller:
         1. the search shrinks toward min-width (it is the only elastic item);
         2. the toolbar wraps BETWEEN the two groups, right group right-aligned. */
      @container cp (width < 34rem) {
        .cp-right {
          margin-left: 0;
          justify-content: flex-end;
          flex: 1 0 100%;
        }
      }
      .cp-busy {
        opacity: 0.72;
      }
      .cp-grid {
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(15rem, 1fr));
        gap: var(--boxel-sp-xs);
      }
      /* The host's fitted container lives inside this box, so the tile sets a
         height and lets the card decide what fits in it. */
      .cp-tile {
        position: relative;
        height: 10.5rem;
        min-width: 0;
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius);
        overflow: hidden;
        background: var(--card);
        transition: border-color 0.1s ease-out;
      }
      /* List view is the same tiles at one per row and half the height. The
         fitted templates already switch to a two-column layout when they are
         wide and short, so nothing here has to tell them how to draw it. */
      .cp-strip {
        grid-template-columns: 1fr;
      }
      .cp-tile-strip {
        height: 4.5rem;
      }
      .cp-tile:hover {
        border-color: var(--primary);
      }
      /* The tile's click target is a real button stretched over the card;
         the tile clips overflow, so the ring goes on the tile. */
      .tile-hit {
        position: absolute;
        inset: 0;
        z-index: 1;
        padding: 0;
        border: 0;
        background: transparent;
      }
      .tile-hit:focus-visible {
        outline: none;
      }
      .cp-tile:has(> .tile-hit:focus-visible) {
        outline: 2px solid var(--ring);
        outline-offset: 2px;
      }
      .cp-note {
        margin: 0;
        padding: var(--boxel-sp-sm) 0;
        font-size: var(--boxel-font-size-sm);
        color: var(--muted-foreground);
      }
      .sr-only {
        position: absolute;
        width: 1px;
        height: 1px;
        overflow: hidden;
        clip: rect(0 0 0 0);
        white-space: nowrap;
      }

      /* Motion here is confirmation, never decoration — a hover tint, a
         pressed nudge. Someone who has asked the OS to stop animating gets
         the same interface with the confirmation delivered instantly. */
      @media (prefers-reduced-motion: reduce) {
        * {
          transition: none !important;
          animation: none !important;
        }
      }
    </style>
  </template>
}

export default CollectionPanel;
