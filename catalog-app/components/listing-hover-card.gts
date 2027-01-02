import GlimmerComponent from '@glimmer/component';
import { on } from '@ember/modifier';
import { Button } from '@cardstack/pretui/components/button';
import PlayIcon from '@cardstack/boxel-icons/play';
import RotateCcwIcon from '@cardstack/boxel-icons/rotate-ccw';
import { type CardContext } from '@cardstack/base/card-api';

import { type Listing } from '../listing/listing';
import { listingActions, isReady } from '../resources/listing-actions';
import { requestRemixFocus } from '../resources/remix-intent';

interface Signature {
  Args: {
    listing: Listing;
    context?: CardContext;
    // The listing's URL. With it, View details is a link, so it works in the
    // stored HTML a page shows until the app has started, which has no
    // handlers.
    detailsHref?: string;
  };
  Blocks: {
    default: [];
  };
  Element: HTMLElement;
}

// Shared hover overlay (Remix / Preview / View details) for anything that
// spotlights a Listing — the gallery's fitted tile and the hero carousel
// both wrap their background content in this so the actions stay identical.
// A prerendered tile keeps this markup but none of its handlers, so the
// `data-listing-*` attributes tell the grid which action was clicked, and for
// which listing.
export default class ListingHoverCard extends GlimmerComponent<Signature> {
  actionsResource = listingActions(this, () => ({
    listing: this.args.listing,
  }));

  get actions() {
    return isReady(this.actionsResource)
      ? this.actionsResource.actions
      : undefined;
  }

  preview = (event: Event) => {
    event.stopPropagation();
    this.actions?.preview?.();
  };

  viewDetails = (event: Event) => {
    event.stopPropagation();
    let { metaKey, ctrlKey, shiftKey, altKey } = event as MouseEvent;
    let opensElsewhere = metaKey || ctrlKey || shiftKey || altKey;
    if (!this.actions || (this.args.detailsHref && opensElsewhere)) {
      // The browser follows the link.
      return;
    }
    event.preventDefault();
    this.actions.view();
  };

  openRemix = (event: Event) => {
    event.stopPropagation();
    if (!this.actions?.view) {
      // Actions aren't ready yet — bail out without setting the pending
      // intent, or it could wrongly fire on a later, unrelated visit.
      return;
    }
    // Open the detail view and ask it to focus its remix panel on arrival.
    requestRemixFocus(this.args.listing.id);
    this.actions.view();
  };

  <template>
    <div class='hover-card' data-listing-id={{@listing.id}} ...attributes>
      {{yield}}

      <div class='hover-layer'>
        <div class='hover-actions'>
          <Button
            @tone='primary'
            @appearance='accent'
            @shape='pill'
            @icon={{RotateCcwIcon}}
            class='hover-btn'
            data-listing-action='remix'
            {{on 'click' this.openRemix}}
            data-test-listing-fitted-remix
          >Remix</Button>
          {{#if this.actions.preview}}
            <Button
              @tone='neutral'
              @appearance='accent'
              @shape='pill'
              @icon={{PlayIcon}}
              class='hover-btn hover-btn-preview'
              data-listing-action='preview'
              {{on 'click' this.preview}}
              data-test-listing-fitted-preview
            >Preview</Button>
          {{/if}}
        </div>
        <Button
          @tone='neutral'
          @appearance='link'
          @href={{@detailsHref}}
          class='hover-details'
          {{on 'click' this.viewDetails}}
          data-test-listing-fitted-details
        >View details&nbsp;<span aria-hidden='true'>→</span></Button>
      </div>
    </div>

    <style scoped>
      .hover-card {
        position: relative;
        width: 100%;
        height: 100%;
        overflow: hidden;
      }
      .hover-layer {
        position: absolute;
        inset: 0;
        z-index: 4;
        background: rgba(13, 13, 18, 0.62);
        backdrop-filter: blur(0.125rem);
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        gap: var(--boxel-sp-xs);
        padding: var(--boxel-sp-xs);
        opacity: 0;
        /* The hero sets this to keep a fading slide's buttons out of reach. */
        visibility: var(--hover-controls-visibility, inherit);
        transition: opacity 160ms ease;
        pointer-events: none;
      }
      .hover-card:focus-within .hover-layer {
        opacity: 1;
        pointer-events: auto;
      }
      /* A touch screen keeps :hover on the tapped card; leave it to hover devices. */
      @media (hover: hover) {
        .hover-card:hover .hover-layer {
          opacity: 1;
          pointer-events: auto;
        }
      }
      .hover-actions {
        display: flex;
        flex-wrap: wrap;
        justify-content: center;
        max-width: 100%;
        gap: var(--boxel-sp-xs);
      }
      .hover-btn {
        max-width: 100%;
      }
      .hover-btn-preview {
        --pretui-button-bg: var(--card);
        --pretui-button-fg: var(--card-foreground);
        /* Button's neutral hover mixes in --background, which can be the same
           color as --card and leave no visible change. */
        --pretui-button-bg-hover: color-mix(
          in oklch,
          var(--card-foreground) 10%,
          var(--card)
        );
      }
      .hover-details {
        /* The scrim is dark in every theme, so its text is fixed too. */
        --pretui-button-fg: var(--boxel-light);
      }
      /* Too narrow for two roomy pills side by side: tighten them. Below
         that they wrap onto two rows via .hover-actions. */
      @container fitted-card (width <= 300px) {
        .hover-actions {
          gap: var(--boxel-sp-2xs);
        }
        .hover-btn {
          --pretui-button-px: var(--boxel-sp-xs);
        }
      }
      @container fitted-card (height <= 105px) {
        .hover-details {
          display: none;
        }
      }
      @container fitted-card (height <= 65px) {
        .hover-layer {
          display: none;
        }
      }
      @media (prefers-reduced-motion: reduce) {
        .hover-layer {
          transition: none;
        }
      }
    </style>
  </template>
}
