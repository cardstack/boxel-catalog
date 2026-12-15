import GlimmerComponent from '@glimmer/component';

import { type CardContext } from '@cardstack/base/card-api';

import {
  type Query,
  type RenderableSearchEntryLike,
  type SearchEntryWireQuery,
  searchEntryWireQueryFromQuery,
} from '@cardstack/runtime-common';

type CardFormat = 'embedded' | 'fitted' | 'atom';

interface CardListSignature {
  Args: {
    query: Query;
    realms: string[];
    context?: CardContext;
    format?: CardFormat;
    displayContainer?: boolean;
    // Frames each card with the theme's shadow, for a list that turns the
    // card's own ring off (defaults to off).
    framed?: boolean;
  };
  Blocks: {
    meta: [card: RenderableSearchEntryLike];
  };
  Element: HTMLElement;
}
export class CardList extends GlimmerComponent<CardListSignature> {
  // The v2 `search-entry`-rooted query, adapted from the incoming v1 `Query`.
  // The prerendered format (`embedded` by default) is bound through the query's
  // `htmlQuery` field — the v2 way to select it.
  get searchResultsQuery(): SearchEntryWireQuery {
    let query = searchEntryWireQueryFromQuery(this.args.query);
    let format = this.args.format ?? 'embedded';
    return {
      ...query,
      realms: this.args.realms,
      filter: {
        ...query.filter,
        eq: { ...query.filter?.eq, htmlQuery: { eq: { format } } },
      },
    };
  }
  <template>
    <ul class='card-list' ...attributes>
      {{#let (component @context.searchResultsComponent) as |SearchResults|}}
        <SearchResults
          @query={{this.searchResultsQuery}}
          @displayContainer={{@displayContainer}}
          as |results|
        >
          {{#each results.entries key='id' as |card|}}
            <li class='card-list-item'>
              <card.component class='card {{if @framed "framed-card"}}' />
              {{#if (has-block 'meta')}}
                {{yield card to='meta'}}
              {{/if}}
            </li>
          {{else}}
            {{#if results.isLoading}}
              Loading...
            {{/if}}
          {{/each}}
        </SearchResults>
      {{/let}}
    </ul>
    <style scoped>
      .card-list {
        /* Read here, so the list's theme draws the frame, not each card's. */
        --_card-list-frame-shadow: var(--shadow-xs);
        display: grid;
        gap: var(--boxel-sp);
        list-style-type: none;
        margin: 0;
        padding: 0;
      }
      .card-list-item {
        display: flex;
        flex-wrap: wrap;
        gap: 0;
        margin: 0;
        padding: 0;
      }
      .card {
        height: auto;
        min-height: var(--embedded-card-min-height, 21.5625rem);
        max-width: var(--embedded-card-max-width, 100%);
        width: 100%;
      }
      .framed-card {
        box-shadow: var(--_card-list-frame-shadow);
      }
    </style>
  </template>
}
