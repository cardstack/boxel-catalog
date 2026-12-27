import GlimmerComponent from '@glimmer/component';
import { action } from '@ember/object';
import { on } from '@ember/modifier';
import { tracked } from '@glimmer/tracking';

import {
  BoxelDropdown,
  BoxelButton,
  Menu as BoxelMenu,
} from '@cardstack/boxel-ui/components';
import { MenuItem } from '@cardstack/boxel-ui/helpers';
import CreateWorkspaceCommand from '@cardstack/boxel-host/commands/create-workspace';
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
    // True until the workspace list has resolved. `writableRealms` is empty
    // until then, which must not read as the user having no workspace.
    isLoadingRealms?: boolean;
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
    if (this.args.writableRealms.length === 0) {
      return this.noWorkspaceOptions;
    }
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

  // With no workspace to write to, the menu says so and offers to create one,
  // so it never opens empty.
  get noWorkspaceOptions() {
    let options = [
      new MenuItem({
        label: 'No workspace to remix into',
        action: () => {},
        header: true,
      }),
    ];
    if (this.args.context?.commandContext) {
      options.push(
        new MenuItem({
          label: 'Create a workspace to remix into',
          action: () => {
            this.createWorkspace.perform();
          },
        }),
      );
    }
    return options;
  }

  @tracked createWorkspaceFailed = false;

  // The host names the new workspace and opens it.
  createWorkspace = task(async () => {
    let commandContext = this.args.context?.commandContext;
    if (!commandContext) {
      return;
    }
    this.createWorkspaceFailed = false;
    try {
      await new CreateWorkspaceCommand(commandContext).execute({});
    } catch (error) {
      console.error('Creating a workspace to remix into failed', error);
      this.createWorkspaceFailed = true;
    }
  });

  get isBusy() {
    return this.runAction.isRunning || this.createWorkspace.isRunning;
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
            @loading={{this.isBusy}}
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
            @loading={{@isLoadingRealms}}
          />
        </:content>
      </BoxelDropdown>
      {{#if this.createWorkspaceFailed}}
        <Alert
          class='action-error'
          @tone='danger'
          data-test-catalog-listing-create-workspace-error={{@name}}
        >
          Couldn't create a workspace. Try again.
        </Alert>
      {{/if}}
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
