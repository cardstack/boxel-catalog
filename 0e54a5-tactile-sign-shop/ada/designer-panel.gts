import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { fn } from '@ember/helper';
import { on } from '@ember/modifier';
import { guidFor } from '@ember/object/internals';
import type { TemplateOnlyComponent } from '@ember/component/template-only';
import SparkleIcon from '@cardstack/boxel-icons/sparkle';
import { Button } from '@cardstack/pretui/components/button';
import { Callout } from '@cardstack/pretui/components/callout';
import { InputGroup } from '@cardstack/pretui/components/input-group';

// "Ask our designer": the one panel every page that lets people ask the AI
// designer to change a sign uses. The page owns the asking (onAsk) and the key
// state; this draws the ideas, the request line, the reply and the errors the
// same way everywhere.

export interface DesignerNotice {
  title: string;
  message: string;
  action?: string;
  mode?: string;
  secondAction?: string;
  secondMode?: string;
}

interface Signature {
  Args: {
    onAsk: (text: string) => void;
    busy?: boolean;
    // the key isn't ready for this caller: ideas and the request line are off
    blocked?: boolean;
    notice?: DesignerNotice | null;
    onKeyWindow?: (mode: string | undefined) => void;
    reply?: string;
    // a page the reply points to, such as Make your own for a size the style doesn't come in
    replyLink?: { label: string; href: string } | null;
    error?: string;
    // the daily limit (or the key's cap) was reached
    limited?: boolean;
    ideas?: string[];
    // staff changing a catalog style: staff wording, and the revision that saving makes
    style?: { revision: number } | null;
  };
}

// Folds the panel behind a summary for staff on a catalog style; anyone else gets the panel as is.
export const DesignerFold = <template>
  {{#if @fold}}
    <details class='designer-fold'>
      <summary>{{@label}}</summary>
      {{yield}}
    </details>
  {{else}}
    {{yield}}
  {{/if}}
  <style scoped>
    .designer-fold {
      border-top: 1px solid var(--border);
      padding-top: 0.625rem;
    }
    .designer-fold > summary {
      cursor: pointer;
      font-weight: 600;
      font-size: 0.875rem;
      padding: 0.375rem 0;
    }
  </style>
</template> satisfies TemplateOnlyComponent<{
  Args: { fold?: boolean; label: string };
  Blocks: { default: [] };
}>;

// one-press asks, sent like a typed one
export const SPLIT_IDEA = 'Split onto two lines';
export const DESIGNER_IDEAS = [
  SPLIT_IDEA,
  'Add a band in our color',
  'Make it feel friendlier',
];

export class DesignerPanel extends Component<Signature> {
  @tracked draft = '';
  inputId = `designer-${guidFor(this)}`;

  get ideas() {
    return this.args.ideas ?? DESIGNER_IDEAS;
  }
  get off() {
    return Boolean(this.args.blocked || this.args.busy);
  }
  get sendOff() {
    return this.off || !this.draft.trim();
  }
  setDraft = (value: string) => {
    this.draft = value;
  };
  send = () => {
    let text = this.draft.trim();
    if (!text || this.off) return;
    this.args.onAsk(text);
    this.draft = '';
  };
  sendOnEnter = (e: Event) => {
    let event = e as KeyboardEvent;
    if (event.key !== 'Enter' || event.isComposing) return;
    event.preventDefault();
    this.send();
  };
  keyWindow = (mode: string | undefined) => this.args.onKeyWindow?.(mode);
  get title() {
    return this.args.style ? 'Change this style with AI' : 'Ask our designer';
  }
  get errorTitle() {
    if (this.args.style)
      return this.args.limited
        ? 'Today’s AI requests are used up'
        : 'The AI couldn’t make that change';
    return this.args.limited
      ? 'You’ve used today’s design help'
      : 'Our designer couldn’t make that change';
  }

  <template>
    <section class='designer' aria-label={{this.title}}>
      <div class='designer-head'>
        <span class='designer-mark' aria-hidden='true'><SparkleIcon
            width='20'
            height='20'
          /></span>
        <h2>{{this.title}}</h2>
        <span class='designer-sub'>AI · every change is kept in History</span>
      </div>
      {{#if @notice}}
        <Callout @tone='info' @title={{@notice.title}}>
          <:default>{{@notice.message}}</:default>
          <:action>
            {{#if @notice.action}}
              <Button
                @size='s'
                @appearance='outlined'
                {{on 'click' (fn this.keyWindow @notice.mode)}}
              >{{@notice.action}}</Button>
            {{/if}}
            {{#if @notice.secondAction}}
              <Button
                @size='s'
                @appearance='outlined'
                {{on 'click' (fn this.keyWindow @notice.secondMode)}}
              >{{@notice.secondAction}}</Button>
            {{/if}}
          </:action>
        </Callout>
      {{/if}}
      {{#if @style}}
        <p class='designer-reply'>Saving creates revision
          {{@style.revision}}
          of this style. It applies to every size and every new cart.</p>
      {{/if}}
      <div class='designer-ideas' role='group' aria-label='Ideas to ask for'>
        {{#each this.ideas as |idea|}}
          <Button
            @size='s'
            @appearance='outlined'
            @shape='pill'
            @disabled={{this.off}}
            {{on 'click' (fn @onAsk idea)}}
          >{{idea}}</Button>
        {{/each}}
      </div>
      <label class='designer-label' for={{this.inputId}}>Describe a change</label>
      <InputGroup
        @controlId={{this.inputId}}
        @value={{this.draft}}
        @onInput={{this.setDraft}}
        @placeholder='e.g. “Mothers Room, with a soft green band on top”'
        @disabled={{this.off}}
        {{on 'keydown' this.sendOnEnter}}
      >
        <:after as |Accessories|>
          <Accessories.Button
            @kind='primary'
            @disabled={{this.sendOff}}
            {{on 'click' this.send}}
          >Redesign</Accessories.Button>
        </:after>
      </InputGroup>
      <p class='designer-status' role='status'>{{if
          @busy
          (if
            @style 'The AI is working on it…' 'Our designer is working on it…'
          )
        }}</p>
      {{#if @reply}}
        <p class='designer-reply'><strong>Designer:</strong> {{@reply}}</p>
        {{#if @replyLink}}
          <Button
            class='designer-reply-link'
            @appearance='outlined'
            @size='s'
            @href={{@replyLink.href}}
          >{{@replyLink.label}}</Button>
        {{/if}}
      {{/if}}
      {{#if @error}}
        <Callout
          @tone={{if @limited 'warning' 'danger'}}
          @title={{this.errorTitle}}
        >{{@error}}</Callout>
      {{/if}}
    </section>
    <style scoped>
      .designer {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-sm);
        padding: var(--boxel-sp-lg);
        border-radius: var(--boxel-border-radius-xl);
        background: var(--muted);
        color: var(--foreground);
      }
      .designer-head {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-4xs) var(--boxel-sp-xs);
      }
      .designer-mark {
        display: inline-flex;
        flex: none;
        color: var(--primary);
      }
      .designer-head h2 {
        margin: 0;
        font-size: var(--boxel-font-size-md);
        font-weight: 700;
      }
      .designer-sub {
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .designer-ideas {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xs);
      }
      .designer-label {
        position: absolute;
        width: 1px;
        height: 1px;
        overflow: hidden;
        clip-path: inset(50%);
        white-space: nowrap;
      }
      .designer-status {
        margin: 0;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .designer-status:empty {
        display: none;
      }
      .designer-reply-link {
        align-self: flex-start;
      }
      .designer-reply {
        margin: 0;
        font-size: var(--boxel-font-size-sm);
        line-height: 1.45;
        color: var(--foreground);
        text-wrap: pretty;
      }
    </style>
  </template>
}
