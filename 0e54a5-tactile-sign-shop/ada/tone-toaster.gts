import Component from '@glimmer/component';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { eq } from '@cardstack/boxel-ui/helpers';
import { Button } from '@cardstack/pretui/components/button';
import {
  Toaster,
  ToastStore,
  type ToastInput,
} from '@cardstack/pretui/components/toaster';

// The shop's glass toast: a frosted, see-through white face; the tone shows
// only on a small mark (a tick for done, ! for can't go on), with an outlined
// action button. Add to cart and checkout's "fix before you pay" both use it.
//
// shortcut: Pret UI Toaster has no glass face, so the toaster's own face,
// edge bar and countdown are turned transparent through the theme tokens it
// reads, and the <:toast> block draws the glass layer behind the body;
// switch to a Pret UI glass variant once it has one.

// A ToastStore that keeps each toast's action to itself, so the Toaster
// doesn't draw its own action next to the outlined button below.
export class ToneToastStore extends ToastStore {
  actions = new Map<string, { label: string; run: () => void }>();
  constructor() {
    super();
    let show = this.show;
    this.show = (input: ToastInput) => {
      let { actionLabel, onAction, ...rest } = input;
      let id = show(rest);
      if (actionLabel && onAction)
        this.actions.set(id, { label: actionLabel, run: onAction });
      else this.actions.delete(id);
      return id;
    };
  }
}

interface Signature {
  Args: {
    store: ToneToastStore;
    tone: 'success' | 'danger';
    // the notification region's name, so it differs from the page's other toaster
    label: string;
    // checkout's phone layout: clear its sticky payment bar
    lift?: boolean;
  };
}

export class ToneToaster extends Component<Signature> {
  actionOf = (id: string) => this.args.store.actions.get(id);
  act = (id: string) => {
    this.actionOf(id)?.run();
    this.args.store.dismiss(id);
  };

  <template>
    <div class='tone-wrap' data-tone={{@tone}}>
      <Toaster
        @store={{@store}}
        @label={{@label}}
        @placement='bottom-end'
        class='tone-toaster {{if @lift "lift"}}'
      >
        <:toast as |item|>
          <span class='tone-glass' aria-hidden='true'></span>
          <span class='tone-mark' aria-hidden='true'>
            {{#if (eq @tone 'success')}}
              <svg
                width='12'
                height='12'
                viewBox='0 0 24 24'
                fill='none'
                stroke='currentColor'
                stroke-width='3'
                stroke-linecap='round'
                stroke-linejoin='round'
              ><path d='M5 12l5 5L20 7' /></svg>
            {{else}}
              !
            {{/if}}
          </span>
          <div class='tone-toast'>
            <p class='tone-title'>{{item.title}}</p>
            {{#if item.message}}<p class='tone-msg'>{{item.message}}</p>{{/if}}
            {{#let (this.actionOf item.id) as |toastAction|}}
              {{#if toastAction}}
                <Button
                  @appearance='outlined'
                  @size='sm'
                  {{on 'click' (fn this.act item.id)}}
                >{{toastAction.label}}</Button>
              {{/if}}
            {{/let}}
          </div>
        </:toast>
      </Toaster>
    </div>
    <style scoped>
      .tone-wrap[data-tone='danger'] {
        --tone-mark: var(--destructive);
        --tone-mark-ink: var(--destructive-foreground);
      }
      .tone-wrap[data-tone='success'] {
        --tone-mark: var(--success);
        --tone-mark-ink: var(--success-foreground);
      }
      /* the toaster's own face, edge bar and countdown go clear: the glass layer below is the face */
      .tone-toaster {
        --popover: transparent;
        --popover-foreground: var(--foreground);
        --success: transparent;
        --destructive: transparent;
        --pretui-shadow-raised:
          0 0 0 1px color-mix(in oklab, var(--foreground) 8%, transparent),
          0 12px 32px color-mix(in oklab, var(--foreground) 18%, transparent);
      }
      .tone-glass {
        position: absolute;
        inset: 0;
        z-index: -1;
        border: 1px solid
          color-mix(in oklab, var(--background) 70%, transparent);
        border-radius: inherit;
        background: color-mix(in oklab, var(--background) 62%, transparent);
        backdrop-filter: blur(18px) saturate(1.6);
      }
      .tone-mark {
        flex: none;
        display: grid;
        place-items: center;
        width: 1.5rem;
        height: 1.5rem;
        border-radius: 50%;
        background: var(--tone-mark);
        color: var(--tone-mark-ink);
        font-size: var(--boxel-font-size-sm);
        font-weight: 700;
      }
      .tone-toast {
        display: grid;
        flex: 1;
        gap: var(--boxel-sp-4xs);
        justify-items: start;
        min-width: 0;
      }
      .tone-toast p {
        margin: 0;
      }
      .tone-title {
        font-weight: 600;
      }
      .tone-msg {
        color: var(--muted-foreground);
      }
      .tone-toast > :last-child {
        margin-block-start: var(--boxel-sp-4xs);
      }
      @container (max-width: 47.5rem) {
        .lift {
          bottom: 3.5rem;
        }
      }
    </style>
  </template>
}
