import GlimmerComponent from '@glimmer/component';
import { action } from '@ember/object';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { tracked } from '@glimmer/tracking';

import {
  type CardContext,
  type BaseDef,
  type BoxComponent,
} from '@cardstack/base/card-api';

import { type RenderableSearchEntryLike } from '@cardstack/runtime-common';

interface CardWithHydrationSignature {
  Args: {
    card: RenderableSearchEntryLike;
    context?: CardContext;
  };
  Element: HTMLElement;
}

export class CardWithHydration extends GlimmerComponent<CardWithHydrationSignature> {
  @tracked hydratedCardId: string | undefined;
  // Going live replaces the tile's elements, which would drop the keyboard
  // focus or lose a click between its press and its release. So a tile stays
  // prerendered while it is pressed or has focus.
  @tracked isInUse = false;
  @action
  async hydrateCard(card: RenderableSearchEntryLike) {
    if (this.hydratedCardId === card.id) {
      return;
    }
    this.hydratedCardId = card.id;
  }
  holdTile = () => {
    this.isInUse = true;
  };
  releaseTile = (event: Event) => {
    let tile = event.currentTarget as HTMLElement;
    // On focusout, the element focus is moving to.
    let focused =
      event instanceof FocusEvent
        ? (event.relatedTarget as Node | null)
        : document.activeElement;
    this.isInUse = tile.contains(focused);
  };
  get isHydrated() {
    return (
      !this.isInUse &&
      Boolean(this.hydratedCardId) &&
      this.cardResource?.isLoaded &&
      !this.cardResource?.cardError //defensive guard
    );
  }
  cardResource = this.args.context?.getCard(this, () => this.hydratedCardId);
  <template>
    {{#if this.isHydrated}}
      {{#if this.cardResource.card}}
        {{#let (getComponent this.cardResource.card) as |Component|}}
          {{#if Component}}
            <Component
              class='card'
              data-test-cards-grid-item={{@card.id}}
              data-cards-grid-item={{@card.id}}
              data-test-hydrated-card
            />
          {{/if}}
        {{/let}}
      {{/if}}
    {{else if @card.isError}}
      <@card.component
        class='card instance-error'
        data-test-instance-error={{@card.isError}}
        data-test-cards-grid-item={{@card.id}}
        data-cards-grid-item={{@card.id}}
      />
    {{else}}
      {{! The press only holds the tile as it is; the click is what acts. }}
      {{! template-lint-disable no-pointer-down-event-binding }}
      <@card.component
        class='card'
        data-test-cards-grid-item={{@card.id}}
        data-cards-grid-item={{@card.id}}
        {{on 'mouseenter' (fn this.hydrateCard @card)}}
        {{on 'pointerdown' this.holdTile}}
        {{on 'focusin' this.holdTile}}
        {{on 'click' this.releaseTile}}
        {{on 'pointercancel' this.releaseTile}}
        {{on 'mouseleave' this.releaseTile}}
        {{on 'focusout' this.releaseTile}}
      />
    {{/if}}

    <style scoped>
      .card {
        container-name: fitted-card;
        container-type: size;
        transition: ease 0.2s;
      }

      .card:hover {
        cursor: pointer;
        outline: 1px solid var(--primary, var(--boxel-purple));
      }

      .instance-error {
        --instance-error-z-index: 1;
        position: relative;
      }
      .instance-error::after {
        content: '';
        position: absolute;
        top: 0;
        left: 0;
        z-index: var(--instance-error-z-index);
        width: 100%;
        height: 100%;
        background-color: rgba(255, 0, 0, 0.1);
      }
      .instance-error.boundaries {
        box-shadow: 0 0 0 1px var(--boxel-error-300);
      }
      .instance-error.boundaries:hover {
        box-shadow: 0 0 0 1px var(--boxel-dark);
      }
    </style>
  </template>
}

export function getComponent(
  cardOrField: BaseDef | undefined | null,
): BoxComponent | undefined {
  if (!cardOrField) {
    return;
  }
  let constructor = cardOrField.constructor as typeof BaseDef | undefined;
  if (typeof constructor?.getComponent !== 'function') {
    return;
  }
  return constructor.getComponent(cardOrField);
}
