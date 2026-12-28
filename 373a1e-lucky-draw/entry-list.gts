import {
  CardDef,
  Component,
  contains,
  field,
  linksTo,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import { tracked } from '@glimmer/tracking';
import {
  searchEntryWireQueryFromQuery,
  type Query,
  type ResolvedCodeRef,
  type SearchEntryWireQuery,
} from '@cardstack/runtime-common';
import { Alert } from '@cardstack/pretui/components/alert';
import { Field } from '@cardstack/pretui/components/field';
import { Input } from '@cardstack/pretui/components/input';
import { FittedCard } from '@cardstack/boxel-ui/components';
import ListIcon from '@cardstack/boxel-icons/list';
import { LuckyDraw, entriesRealmOf } from './lucky-draw';

// Lists every entry a draw would gather. It changes nothing.

const PAGE_SIZE = 100; // the largest page a card may ask for

interface Page {
  number: number;
  query: SearchEntryWireQuery;
}

class Isolated extends Component<typeof EntryList> {
  @tracked text = '';
  pageQueries = new Map<string, SearchEntryWireQuery>();

  // Live counts: every entry, and the entries the filter matches.
  total = this.args.context?.getCards(
    this,
    () => this.queryFor(''),
    () => this.realms,
    { isLive: true },
  );
  matching = this.args.context?.getCards(
    this,
    () => this.queryFor(this.needle),
    () => this.realms,
    { isLive: true },
  );

  get draw() {
    return this.args.model.draw;
  }

  get realms(): string[] | undefined {
    let realm = this.draw ? entriesRealmOf(this.draw) : undefined;
    return realm ? [realm] : undefined;
  }

  get entryRef(): ResolvedCodeRef | undefined {
    let ref = this.draw?.entryType as
      | { module: string; name: string }
      | undefined;
    if (!ref?.module || !ref?.name || !this.draw?.id) {
      return undefined;
    }
    return {
      module: new URL(ref.module, this.draw.id).href,
      name: ref.name,
    } as ResolvedCodeRef;
  }

  get problem(): string | undefined {
    if (!this.draw) {
      return 'Link this list to a draw.';
    }
    if (!this.entryRef || !this.realms) {
      return 'The linked draw has no entry type or entries realm set.';
    }
    return undefined;
  }

  get needle(): string {
    return this.text.trim().replace(/^@+/, '');
  }

  // One entry is enough for a count: the total rides on the result's meta.
  queryFor(needle: string, page = { number: 0, size: 1 }): Query | undefined {
    let ref = this.entryRef;
    if (!ref) {
      return undefined;
    }
    let keyField = this.draw?.keyField;
    return {
      filter:
        needle && keyField
          ? { on: ref, contains: { [keyField]: needle } }
          : { type: ref },
      sort: [{ by: 'createdAt', direction: 'desc' }],
      page,
    };
  }

  get totalCount(): number {
    return this.total?.meta?.page?.total ?? 0;
  }

  get matchCount(): number {
    return this.matching?.meta?.page?.total ?? 0;
  }

  get isCounting(): boolean {
    return Boolean(this.total?.isLoading);
  }

  // Every page of the match, so the list is the whole list.
  get pages(): Page[] {
    let realms = this.realms;
    if (!realms || !this.entryRef) {
      return [];
    }
    let count = Math.max(1, Math.ceil(this.matchCount / PAGE_SIZE));
    return Array.from({ length: count }, (_, number) => {
      let key = `${this.needle}|${number}|${realms![0]}|${this.entryRef!.module}`;
      let query = this.pageQueries.get(key);
      if (!query) {
        query = {
          ...searchEntryWireQueryFromQuery(
            this.queryFor(this.needle, { number, size: PAGE_SIZE })!,
          ),
          realms,
        };
        this.pageQueries.set(key, query);
      }
      return { number, query };
    });
  }

  setText = (value: string) => {
    this.text = value;
  };

  <template>
    <article class='entry-list'>
      <header class='head'>
        <h1>Entries</h1>
        <p class='total' data-entry-total>
          {{#if this.isCounting}}
            Counting…
          {{else}}
            <strong>{{this.totalCount}}</strong>
            {{if this.needle 'in total,' 'in total'}}
            {{#if this.needle}}
              <strong>{{this.matchCount}}</strong>
              matching
            {{/if}}
          {{/if}}
        </p>
        <Field @label='Find' @reserveMessage={{false}} as |id|>
          <Input
            @controlId={{id}}
            @type='search'
            @value={{this.text}}
            @onInput={{this.setText}}
            @placeholder='Search entries'
            autocapitalize='none'
            autocorrect='off'
            spellcheck='false'
          />
        </Field>
      </header>

      {{#if this.problem}}
        <Alert @tone='warning'>{{this.problem}}</Alert>
      {{else}}
        <ol class='rows'>
          {{#each this.pages key='number' as |page|}}
            <@context.searchResultsComponent @query={{page.query}} as |results|>
              {{#each results.entries key='id' as |entry|}}
                <li class='row'><entry.component /></li>
              {{/each}}
            </@context.searchResultsComponent>
          {{/each}}
        </ol>
        {{#unless this.isCounting}}
          {{#unless this.matchCount}}
            <p class='empty'>{{if
                this.needle
                'No entry matches that.'
                'No entries yet'
              }}</p>
          {{/unless}}
        {{/unless}}
      {{/if}}
    </article>

    <style scoped>
      .entry-list {
        display: grid;
        align-content: start;
        gap: var(--boxel-sp);
        height: 100%;
        box-sizing: border-box;
        padding: var(--boxel-sp-lg);
        overflow-y: auto;
        --pretui-field-h: 3rem;
        --pretui-field-font-size: var(--boxel-font-size);
      }
      .head {
        display: grid;
        gap: var(--boxel-sp-xs);
      }
      h1 {
        margin: 0;
        font-size: var(--boxel-font-size-xl);
        font-weight: 700;
      }
      .total {
        margin: 0;
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-lg);
      }
      .total strong {
        color: var(--foreground);
      }
      .rows {
        display: grid;
        gap: var(--boxel-sp-xs);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .row {
        height: 4.5rem;
        min-width: 0;
      }
      .empty {
        margin: 0;
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-lg);
      }
    </style>
  </template>
}

class Tile extends Component<typeof EntryList> {
  <template>
    <FittedCard>
      <:eyebrow>Entries</:eyebrow>
      <:title>{{@model.cardTitle}}</:title>
    </FittedCard>
  </template>
}

export class EntryList extends CardDef {
  static displayName = 'Entry List';
  static icon = ListIcon;

  // The draw whose entries these are: its entry type and entries realm say
  // what to list, and its key field is what the filter searches.
  @field draw = linksTo(() => LuckyDraw);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: EntryList) {
      return this.cardInfo?.name ?? 'Entries';
    },
  });

  static isolated = Isolated;
  static embedded = Tile;
  static fitted = Tile;
}
