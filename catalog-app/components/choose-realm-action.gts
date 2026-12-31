import GlimmerComponent from '@glimmer/component';
import { action } from '@ember/object';
import { on } from '@ember/modifier';

import {
  BoxelDropdown,
  BoxelButton,
  Menu as BoxelMenu,
} from '@cardstack/boxel-ui/components';
import { MenuItem } from '@cardstack/boxel-ui/helpers';
import { IconPlus } from '@cardstack/boxel-ui/icons';
import CreateWorkspaceCommand from '@cardstack/boxel-host/commands/create-workspace';
import GetAvailableRealmIdentifiersCommand from '@cardstack/boxel-host/commands/get-available-realm-identifiers';
import { CardContext } from '@cardstack/base/card-api';
import { Alert } from '@cardstack/pretui/components/alert';
import { task } from 'ember-concurrency';

// A failed attempt: the `@name` of the button it ran through, and the
// workspace it failed for. No workspace means that creating one failed.
export interface ChooseRealmActionFailure {
  action: string;
  realmName?: string;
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
    // The owner holds this too, so that only one of the buttons sharing it
    // creates a workspace at a time.
    isCreatingWorkspace: boolean;
    onCreatingWorkspaceChange: (isCreating: boolean) => void;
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
    let options = this.args.writableRealms.map((realm) => {
      return new MenuItem({
        label: realm.name,
        action: () => {
          this.runAction.perform(realm.url);
        },
        iconURL: realm.iconURL ?? '/default-realm-icon.png',
      });
    });
    if (this.args.context?.commandContext) {
      options.push(
        new MenuItem({
          label: 'New workspace',
          action: () => {
            this.createWorkspace.perform({ thenRunAction: true });
          },
          icon: IconPlus,
        }),
      );
    }
    return options;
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

  // The host names the new workspace and opens it.
  createWorkspace = task(async (opts?: { thenRunAction?: boolean }) => {
    let { name, context, onFailureChange, onCreatingWorkspaceChange } =
      this.args;
    let commandContext = context?.commandContext;
    if (!commandContext || this.args.isCreatingWorkspace) {
      return;
    }
    onCreatingWorkspaceChange(true);
    onFailureChange?.(undefined);
    try {
      if (opts?.thenRunAction) {
        await this.createWorkspaceAndRunAction(commandContext);
      } else {
        await new CreateWorkspaceCommand(commandContext).execute({});
      }
    } catch (error) {
      console.error('Creating a workspace to remix into failed', error);
      onFailureChange?.({ action: name });
    } finally {
      onCreatingWorkspaceChange(false);
    }
  });

  // Opening the new workspace closes the listing, which destroys this
  // component and cancels its tasks. So this is not a task, and it reads its
  // args first. Throws only when the create fails: after that there is no
  // button left to show an error under.
  private async createWorkspaceAndRunAction(
    commandContext: NonNullable<CardContext['commandContext']>,
  ) {
    let { name, onAction } = this.args;
    let listRealms = async () =>
      (await new GetAvailableRealmIdentifiersCommand(commandContext).execute())
        .realmIdentifiers;
    let before = await listRealms();
    await new CreateWorkspaceCommand(commandContext).execute({});
    try {
      // The create returns no URL, so the new workspace is the one added to
      // the user's list.
      let added = (await listRealms()).filter((url) => !before.includes(url));
      if (added.length !== 1) {
        throw new Error(`expected one new workspace, found ${added.length}`);
      }
      await onAction(added[0]);
    } catch (error) {
      console.error(`"${name}" failed for the new workspace`, error);
    }
  }

  get isBusy() {
    return this.runAction.isRunning || this.args.isCreatingWorkspace;
  }

  // this is neeeded to prevent click on the remix/build button
  // to affect the catalog image overlay that has a behaviour whereby
  // if you click on the info-section surrounding the remix
  // it will open the details of the card
  @action
  handleStopPropagation(e: Event) {
    e.stopPropagation();
  }

  // The last attempt, if it failed and was made through this button.
  get failure() {
    let failure = this.args.failure;
    return failure?.action === this.args.name ? failure : undefined;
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
          this.args.writableRealms.find((r) => r.url === realm)?.name ||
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
      {{#if this.failure.realmName}}
        <Alert
          class='action-error'
          @tone='danger'
          data-test-catalog-listing-action-error={{@name}}
        >
          Couldn't remix into
          {{this.failure.realmName}}. Check you can write to that workspace and
          try again.
        </Alert>
      {{else if this.failure}}
        <Alert
          class='action-error'
          @tone='danger'
          data-test-catalog-listing-create-workspace-error={{@name}}
        >
          Couldn't create a workspace. Try again.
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
