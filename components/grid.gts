import GlimmerComponent from '@glimmer/component';

import { type CardContext } from '@cardstack/base/card-api';

import {
  type Query,
  searchEntryWireQueryFromQuery,
  type SearchEntryWireQuery,
} from '@cardstack/runtime-common';

interface CardsGridSignature {
  Args: {
    query: Query;
    realms: string[];
    selectedView: string;
    context?: CardContext;
    displayContainer?: boolean;
    // Frames each card with the theme's shadow, for a list that turns the
    // card's own ring off (defaults to off).
    framed?: boolean;
  };
  Element: HTMLElement;
}
export class CardsGrid extends GlimmerComponent<CardsGridSignature> {
  get searchResultsQuery(): SearchEntryWireQuery {
    return {
      ...searchEntryWireQueryFromQuery(this.args.query),
      realms: this.args.realms,
    };
  }
  <template>
    <ul
      class='cards {{@selectedView}}-view'
      data-test-cards-grid-cards
      ...attributes
    >
      {{#let (component @context.searchResultsComponent) as |SearchResults|}}
        <SearchResults
          @query={{this.searchResultsQuery}}
          @displayContainer={{@displayContainer}}
          as |results|
        >
          {{#each results.entries key='id' as |card|}}
            <li class='{{@selectedView}}-view-container'>
              <card.component class='card {{if @framed "framed-card"}}' />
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
      .cards {
        --default-grid-view-min-width: 14rem;
        --default-grid-view-max-width: 1fr;
        --default-grid-view-height: 22.5rem;
        --default-strip-view-min-width: 49%;
        --default-strip-view-max-width: 1fr;
        --default-strip-view-height: 11.25rem;
        /* Read here, so the grid's theme draws the frame, not each card's. */
        --_cards-grid-frame-shadow: var(--shadow-xs);

        display: grid;
        gap: var(--boxel-sp);
        list-style-type: none;
        margin: 0;
        padding: var(--boxel-sp-6xs);
      }

      .cards.strip-view {
        grid-template-columns: repeat(
          auto-fill,
          minmax(
            var(--strip-view-min-width, var(--default-strip-view-min-width)),
            var(--strip-view-max-width, var(--default-strip-view-max-width))
          )
        );
        grid-auto-rows: var(
          --strip-view-height,
          var(--default-strip-view-height)
        );
      }

      .cards.grid-view {
        grid-template-columns: repeat(
          auto-fill,
          minmax(
            var(--grid-view-min-width, var(--default-grid-view-min-width)),
            var(--grid-view-max-width, var(--default-grid-view-max-width))
          )
        );
        grid-auto-rows: var(
          --grid-view-height,
          var(--default-grid-view-height)
        );
      }

      .card {
        container-name: fitted-card;
        container-type: size;
      }
      .framed-card {
        box-shadow: var(--_cards-grid-frame-shadow);
      }
    </style>
  </template>
}
