import GlimmerComponent from '@glimmer/component';
import { action } from '@ember/object';
import { on } from '@ember/modifier';

import {
  BoxelDropdown,
  BoxelButton,
  Menu as BoxelMenu,
} from '@cardstack/boxel-ui/components';
import { MenuItem } from '@cardstack/boxel-ui/helpers';
import { CardContext } from '@cardstack/base/card-api';
import { Alert } from '@cardstack/pretui/components/alert';
import { task } from 'ember-concurrency';

// A failed attempt: the `@name` of the button it ran through, and the
// workspace it failed for.
export interface ChooseRealmActionFailure {
  action: string;
  realmName: string;
}

interface ChooseRealmActionSignature {
  Element: HTMLElement;
  Args: {
    name: string;
    writableRealms: { name: string; url: string; iconURL?: string }[];
    onAction: (realmUrl: string) => Promise<void>;
    // The owner holds the last failure, so that buttons sharing one action
    // share it: an attempt through any of them clears the alert on all.
    failure?: ChooseRealmActionFailure;
    onFailureChange?: (failure: ChooseRealmActionFailure | undefined) => void;
    context?: CardContext;
    size?: 'extra-small';
    hide?: boolean;
  };
}

export default class ChooseRealmAction extends GlimmerComponent<ChooseRealmActionSignature> {
  get realmOptions() {
    return this.args.writableRealms.map((realm) => {
      return new MenuItem({
        label: realm.name,
        action: () => {
          this.runAction.perform(realm.url);
        },
        iconURL: realm.iconURL ?? '/default-realm-icon.png',
      });
    });
  }

  // this is neeeded to prevent click on the remix/build button
  // to affect the catalog image overlay that has a behaviour whereby
  // if you click on the info-section surrounding the remix
  // it will open the details of the card
  @action
  handleStopPropagation(e: Event) {
    e.stopPropagation();
  }

  // Name of the workspace the last attempt through this button failed for.
  get failedRealmName() {
    let failure = this.args.failure;
    return failure?.action === this.args.name ? failure.realmName : undefined;
  }

  runAction = task(async (realm: string) => {
    this.args.onFailureChange?.(undefined);
    try {
      await this.args.onAction(realm);
    } catch (error) {
      console.error(`"${this.args.name}" failed for ${realm}`, error);
      this.args.onFailureChange?.({
        action: this.args.name,
        realmName:
          this.args.writableRealms.find((r) => r.url === realm)?.name ??
          'that workspace',
      });
    }
  });

  <template>
    {{#unless @hide}}
      <BoxelDropdown>
        <:trigger as |bindings|>
          <BoxelButton
            data-test-catalog-listing-action={{@name}}
            class='card-action-button'
            @kind='primary'
            @size={{@size}}
            @loading={{this.runAction.isRunning}}
            {{on 'click' this.handleStopPropagation}}
            {{bindings}}
          >
            {{@name}}
          </BoxelButton>
        </:trigger>
        <:content as |dd|>
          <BoxelMenu
            class='realm-dropdown-menu'
            @closeMenu={{dd.close}}
            @items={{this.realmOptions}}
          />
        </:content>
      </BoxelDropdown>
      {{#if this.failedRealmName}}
        <Alert
          class='action-error'
          @tone='danger'
          data-test-catalog-listing-action-error={{@name}}
        >
          Couldn't remix into
          {{this.failedRealmName}}. Check you can write to that workspace and
          try again.
        </Alert>
      {{/if}}
    {{/unless}}

    <style scoped>
      .realm-dropdown-menu {
        --boxel-menu-item-content-padding: var(--boxel-sp-xs);
        --boxel-menu-item-gap: var(--boxel-sp-xs);
        min-width: 13rem;
        max-height: 13rem;
        overflow-y: scroll;
      }
      .realm-dropdown-menu :deep(.menu-item__icon-url) {
        border-radius: var(--boxel-border-radius-xs);
      }

      .card-action-button {
        --boxel-button-font: 600 var(--boxel-font-sm);
        margin-left: auto;
        flex: 0 0 auto;
        line-height: 1;
        --boxel-button-padding: var(--boxel-sp-xs) var(--boxel-sp);
      }
      /* Takes its own line below the button, in a block or a wrapping row.
         The cap keeps it from widening a parent that shrinks to its content. */
      .action-error {
        flex-basis: 100%;
        max-width: 20rem;
        margin-top: var(--boxel-sp-xs);
      }
    </style>
  </template>
}
