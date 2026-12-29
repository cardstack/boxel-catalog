import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { guidFor } from '@ember/object/internals';
import SparkleIcon from '@cardstack/boxel-icons/sparkle';
import { Button } from '@cardstack/pretui/components/button';
import { Callout } from '@cardstack/pretui/components/callout';
import { Input as TextInput } from '@cardstack/pretui/components/input';

// "Start from an idea": the dark bar at the top of a page that makes a whole
// sign from one sentence. The page owns the asking (onDesign) and applies the
// answer; this draws the line, the button and what came back.

interface Signature {
  Args: {
    onDesign: (text: string) => void;
    busy?: boolean;
    // the key isn't ready for this caller
    off?: boolean;
    offNote?: string;
    done?: string;
    error?: string;
    // the daily limit (or the key's cap) was reached
    limited?: boolean;
  };
}

export class IdeaBar extends Component<Signature> {
  @tracked idea = '';
  inputId = `idea-${guidFor(this)}`;

  get sendOff() {
    return Boolean(this.args.off || this.args.busy || !this.idea.trim());
  }
  setIdea = (value: string) => {
    this.idea = value;
  };
  send = () => {
    if (this.sendOff) return;
    this.args.onDesign(this.idea.trim());
  };
  sendOnEnter = (e: Event) => {
    let event = e as KeyboardEvent;
    if (event.key !== 'Enter' || event.isComposing) return;
    event.preventDefault();
    this.send();
  };

  <template>
    <section class='idea' aria-label='Start from an idea'>
      <div class='idea-row'>
        <span class='idea-mark' aria-hidden='true'><SparkleIcon
            width='22'
            height='22'
          /></span>
        <label class='idea-label' for={{this.inputId}}>Start from an idea</label>
        <span class='idea-field'>
          <TextInput
            @controlId={{this.inputId}}
            @value={{this.idea}}
            @onInput={{this.setIdea}}
            @placeholder='“A round sign for the wellness room, calm green”'
            @disabled={{if @off true @busy}}
            {{on 'keydown' this.sendOnEnter}}
          />
        </span>
        <Button
          @appearance='accent'
          @busy={{@busy}}
          @busyLabel='Designing'
          @disabled={{this.sendOff}}
          {{on 'click' this.send}}
        >Design it for me</Button>
      </div>
      {{#if @off}}
        {{#if @offNote}}<p class='idea-note'>{{@offNote}}</p>{{/if}}
      {{/if}}
      <p class='idea-note' role='status'>{{if
          @busy
          'Our designer is making your sign…'
          @done
        }}</p>
      {{#if @error}}
        <Callout
          @tone={{if @limited 'warning' 'danger'}}
          @title={{if
            @limited
            'You’ve used today’s design help'
            'Our designer couldn’t make that sign'
          }}
        >{{@error}}</Callout>
      {{/if}}
    </section>
    <style scoped>
      .idea {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-xs);
        padding: var(--boxel-sp-sm) var(--boxel-sp-sm) var(--boxel-sp-sm)
          var(--boxel-sp-lg);
        border-radius: var(--boxel-border-radius-xl);
        background: var(--foreground);
        color: var(--background);
      }
      .idea-row {
        /* the button inverts with the bar, so it reads on it in either scheme */
        --pretui-button-bg: var(--background);
        --pretui-button-fg: var(--foreground);
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-sm);
      }
      .idea-mark {
        display: inline-flex;
        flex: none;
      }
      .idea-label {
        font-size: var(--boxel-font-size);
        font-weight: 600;
      }
      .idea-field {
        flex: 1 1 20rem;
        min-width: 0;
        color: var(--foreground);
      }
      .idea-note {
        margin: 0;
        font-size: var(--boxel-font-size-sm);
      }
      .idea-note:empty {
        display: none;
      }
    </style>
  </template>
}
