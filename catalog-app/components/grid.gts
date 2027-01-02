import GlimmerComponent from '@glimmer/component';
import { type CardContext } from '@cardstack/base/card-api';

import {
  type Query,
  type SearchEntryWireQuery,
  searchEntryWireQueryFromQuery,
} from '@cardstack/runtime-common';

import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import {
  previewListing,
  viewListing,
} from '../resources/helpers/listing-action-resolver';
import { requestRemixFocus } from '../resources/remix-intent';

import { BoxelButton, CardContainer } from '@cardstack/boxel-ui/components';
import { motion } from 'glimmer-motion';
import { GridMotion } from './grid-motion';
import ListingFittedSkeleton from './listing-fitted-skeleton';

interface CardsGridSignature {
  Args: {
    query: Query;
    realms: string[];
    selectedView: string;
    context?: CardContext;
    onClear?: () => void;
    // Swaps the tiles without motion.
    still?: boolean;
  };
  Element: HTMLElement;
}

export class CardsGrid extends GlimmerComponent<CardsGridSignature> {
  //default to rendering 10 skeletons
  get renderSkeletons() {
    return Array.from({ length: 10 }, (_, i) => i);
  }

  // The v2 `search-entry`-rooted query, adapted from the incoming v1 `Query`.
  // `fitted` is the default rendering, so no `htmlQuery` binding is needed.
  get searchResultsQuery(): SearchEntryWireQuery {
    return {
      ...searchEntryWireQueryFromQuery(this.args.query),
      realms: this.args.realms,
    };
  }

  // Tiles are prerendered HTML with no handlers, so their buttons run here, and
  // a click anywhere else on a tile opens its listing.
  openListing = async (cardId: string, event: Event) => {
    let target = event.target as Element;
    let listingAction = target
      .closest('[data-listing-action]')
      ?.getAttribute('data-listing-action');
    if (
      listingAction === 'preview' &&
      (await previewListing(this.args.context, cardId))
    ) {
      return;
    }
    if (listingAction === 'remix') {
      // The listing matches the request against its own id, which can be a
      // `@cardstack/catalog/` one where the search result's is a URL.
      requestRemixFocus(
        target.closest('[data-listing-id]')?.getAttribute('data-listing-id') ??
          cardId,
      );
    }
    await viewListing(this.args.context, cardId);
  };

  // Loads the listing a click would open, so it opens at once. The tile itself
  // doesn't change. A listing known to be broken isn't asked for again.
  preloadListing = (cardId: string, isError: boolean) => {
    if (isError) {
      return;
    }
    void this.args.context?.store.get(cardId);
  };

  <template>
    {{! @mode is none because a live tile looks the same and does no more. Going
        live replaces the tile's elements, which restarts its hover styles and
        drops the focus, and can draw the listing before its name has loaded. }}
    <@context.searchResultsComponent
      @query={{this.searchResultsQuery}}
      @mode='none'
      @overlays={{false}}
      as |results|
    >
      {{#if results.entries.length}}
        <GridMotion @still={{@still}}>
          <ul
            class='cards {{@selectedView}}-view'
            data-test-cards-grid-cards
            ...attributes
          >
            {{#each results.entries key='id' as |card|}}
              {{! Enter on a tile's button reaches this as a click, so the buttons are the keyboard path. }}
              {{! template-lint-disable no-invalid-interactive }}
              <li
                class='{{@selectedView}}-view-container'
                {{motion id=card.id role='tile'}}
                {{on
                  'mouseenter'
                  (fn this.preloadListing card.id card.isError)
                }}
                {{on 'click' (fn this.openListing card.id)}}
                data-test-card-url={{card.id}}
              >
                <card.component
                  class='tile {{if card.isError "instance-error"}}'
                  data-test-instance-error={{card.isError}}
                  data-test-cards-grid-item={{card.id}}
                  data-cards-grid-item={{card.id}}
                />
              </li>
            {{/each}}
          </ul>
        </GridMotion>
      {{else if results.isLoading}}
        <ul class='cards {{@selectedView}}-view' ...attributes>
          {{#each this.renderSkeletons}}
            <li class='{{@selectedView}}-view-container'>
              <CardContainer class='card' @displayBoundaries={{true}}>
                <ListingFittedSkeleton />
              </CardContainer>
            </li>
          {{/each}}
        </ul>
      {{else}}
        <div class='no-results' data-test-no-results>
          Nothing matches that.
          {{#if @onClear}}
            <BoxelButton
              @kind='text-only'
              @size='auto'
              class='clear-link'
              {{on 'click' @onClear}}
            >
              Show everything
            </BoxelButton>
          {{/if}}
        </div>
      {{/if}}
    </@context.searchResultsComponent>

    <style scoped>
      .cards {
        --default-grid-view-min-width: 18.75rem;
        --default-grid-view-max-width: 1fr;
        --default-grid-view-height: 22rem;
        --default-strip-view-min-width: 49%;
        --default-strip-view-max-width: 1fr;
        --default-strip-view-height: 180px;

        display: grid;
        gap: 1.375rem;
        list-style-type: none;
        margin: 0;
        padding: var(--boxel-sp-6xs);
      }

      /* Card chrome lives on the grid cell (the fitted template must not own
         radius/background/shadow per delegated-render-control). Height comes
         from a landscape aspect-ratio so cards stay short and responsive. */
      .cards.grid-view .grid-view-container {
        aspect-ratio: 4 / 3;
        border-radius: 1rem;
        overflow: hidden;
        background: var(--card, #fff);
        box-shadow: var(--shadow-sm, 0 14px 30px -22px rgba(0, 0, 0, 0.4));
        /* The hover lift uses translate because motion owns transform here. */
        transition:
          translate 160ms ease,
          box-shadow 160ms ease;
      }
      @media (hover: hover) {
        .cards.grid-view .grid-view-container:hover {
          box-shadow: var(--shadow-lg, 0 26px 44px -22px rgba(0, 0, 0, 0.45));
        }
      }
      @media (hover: hover) and (prefers-reduced-motion: no-preference) {
        .cards.grid-view .grid-view-container:hover {
          translate: 0 -4px;
        }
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

      /* min() keeps a tile inside a screen narrower than one column. */
      .cards.grid-view {
        grid-template-columns: repeat(
          auto-fill,
          minmax(
            min(
              100%,
              var(--grid-view-min-width, var(--default-grid-view-min-width))
            ),
            1fr
          )
        );
      }

      .cards li {
        cursor: pointer;
      }

      .cards :deep(.field-component-card.fitted-format) {
        height: 100%;
      }

      .tile {
        container-name: fitted-card;
        container-type: size;
      }
      .tile:hover {
        outline: 1px solid var(--primary);
      }
      .instance-error {
        position: relative;
      }
      .instance-error::after {
        content: '';
        position: absolute;
        inset: 0;
        z-index: 1;
        background-color: color-mix(
          in srgb,
          var(--destructive) 10%,
          transparent
        );
      }

      .no-results {
        grid-column: 1 / -1;
        border: 1.5px dashed var(--border, #cdc8ba);
        border-radius: 1rem;
        padding: 3.5rem;
        text-align: center;
        font: 500 0.875rem var(--font-sans, 'IBM Plex Sans', sans-serif);
        color: var(--muted-foreground, #8a8578);
      }
      .clear-link {
        border: none;
        background: transparent;
        color: var(--primary, #00b886);
        text-decoration: underline;
        cursor: pointer;
        font: inherit;
      }
    </style>
  </template>
}
