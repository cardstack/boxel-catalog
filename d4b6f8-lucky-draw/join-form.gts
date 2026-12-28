import GlimmerComponent from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { schedule } from '@ember/runloop';
import {
  getComponent,
  type CardContext,
  type CardDef,
} from '@cardstack/base/card-api';
import SaveCardCommand from '@cardstack/boxel-host/commands/save-card';
import { Button } from '@cardstack/pretui/components/button';
import { Alert } from '@cardstack/pretui/components/alert';

// Takes one entry and saves it.

interface FailedSave {
  entry: CardDef;
  label: string;
  message: string;
}

interface JoinFormSignature {
  Args: {
    // The entry card class to collect. Its own edit format is the form.
    entryType: typeof CardDef;
    // The draw being entered. Its `keyField` names the required field, and a
    // closed draw refuses entries.
    draw: CardDef | null | undefined;
    // The realm each entry is saved into.
    realm: string | undefined;
    context: CardContext | undefined;
  };
  Element: HTMLFormElement;
}

export class JoinForm extends GlimmerComponent<JoinFormSignature> {
  @tracked entry: CardDef = this.fresh();
  @tracked joined: string | undefined;
  @tracked invalid: string | undefined;
  @tracked failed: FailedSave[] = [];

  fresh(): CardDef {
    return new this.args.entryType();
  }

  get keyField(): string | undefined {
    return (this.args.draw as any)?.keyField;
  }

  get refusal(): string | undefined {
    if (!this.args.draw) {
      return 'This form is not linked to a draw.';
    }
    if ((this.args.draw as any).closedAt) {
      return 'This draw is closed. No more entries.';
    }
    if (!this.args.realm) {
      return 'This form has nowhere to save entries.';
    }
    if (!this.args.context?.commandContext) {
      return 'Open this in Boxel, signed in, to add entries.';
    }
    return undefined;
  }

  get EntryForm() {
    return getComponent(this.entry);
  }

  submit = (event: Event) => {
    event.preventDefault();
    let entry = this.entry;
    let label = this.keyField
      ? String((entry as any)[this.keyField] ?? '').trim()
      : 'entry';
    if (!label) {
      this.invalid = 'Fill in the first field to join.';
      return;
    }
    // Draw locally, let the write catch up.
    this.invalid = undefined;
    this.joined = label;
    this.entry = this.fresh();
    this.save(entry, label);
    let form = event.currentTarget as HTMLFormElement;
    schedule('afterRender', () => form.querySelector('input')?.focus());
  };

  async save(entry: CardDef, label: string) {
    try {
      await new SaveCardCommand(this.args.context!.commandContext!).execute({
        card: entry,
        realm: this.args.realm,
      });
    } catch (e: any) {
      this.failed = [
        ...this.failed,
        { entry, label, message: e?.message ?? String(e) },
      ];
    }
  }

  retry = (failure: FailedSave) => {
    this.failed = this.failed.filter((f) => f !== failure);
    this.save(failure.entry, failure.label);
  };

  <template>
    <form class='join-form' {{on 'submit' this.submit}} ...attributes>
      {{#if this.refusal}}
        <Alert @tone='warning'>{{this.refusal}}</Alert>
      {{else}}
        <this.EntryForm @format='edit' @displayContainer={{false}} />
        {{#if this.invalid}}
          <Alert @tone='danger'>{{this.invalid}}</Alert>
        {{/if}}
        <Button
          class='join-submit'
          @tone='primary'
          @appearance='accent'
          @size='xl'
          type='submit'
        >Join</Button>
        {{#if this.joined}}
          <output class='joined' aria-live='polite'>You're in,
            {{this.joined}}</output>
        {{/if}}
      {{/if}}
      {{#each this.failed as |failure|}}
        <Alert @tone='danger' @title='Not saved: {{failure.label}}'>
          <:default>{{failure.message}}</:default>
          <:action>
            <Button
              @tone='danger'
              @appearance='outlined'
              @size='s'
              {{on 'click' (fn this.retry failure)}}
            >Try again</Button>
          </:action>
        </Alert>
      {{/each}}
    </form>

    <style scoped>
      .join-form {
        display: grid;
        gap: var(--boxel-sp);
      }
      .join-submit {
        --pretui-button-min-w: 100%;
      }
      .joined {
        padding: var(--boxel-sp-sm) var(--boxel-sp);
        border-radius: var(--boxel-border-radius);
        background-color: var(--success);
        color: var(--success-foreground);
        font-size: var(--boxel-font-size-lg);
        font-weight: 700;
        text-align: center;
        overflow-wrap: break-word;
        min-width: 0;
      }
    </style>
  </template>
}
