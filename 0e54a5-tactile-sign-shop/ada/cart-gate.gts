import Component from '@glimmer/component';
import type Owner from '@ember/owner';
import { on } from '@ember/modifier';
import { task } from 'ember-concurrency';
import { Button } from '@cardstack/pretui/components/button';
import { Alert } from '@cardstack/pretui/components/alert';
import { Skeleton } from '@cardstack/pretui/components/skeleton';
import { cart, isPrerender } from './cart';

// Shows its block only once the shopper's cart is loaded (the account's cart
// can come from the server). Until then: skeleton lines and a total; on an
// error: a message and "Try again". Never an empty cart before it is known.

interface Signature {
  Args: { lines?: number };
  Blocks: { default: [] };
}

export class CartGate extends Component<Signature> {
  constructor(owner: Owner, args: Signature['Args']) {
    super(owner, args);
    // the prerendered page has no shopper: it keeps the loading state
    if (!isPrerender()) this.load.perform();
  }

  load = task(async () => {
    await cart.ready();
  });

  // after an error, loads the account's cart again
  retry = () => {
    cart.refresh().catch(() => undefined);
    this.load.perform();
  };

  get accountError() {
    return cart.accountError;
  }

  get rows() {
    return Array.from({ length: this.args.lines ?? 3 });
  }

  <template>
    {{#if this.load.last.isError}}
      <div class='gate'>
        <Alert @tone='danger' @title='We could not load your cart'>
          <:default>Your signs are still saved in this browser. Try again in a
            moment.</:default>
          <:action><Button @appearance='outlined' {{on 'click' this.retry}}>Try
              again</Button></:action>
        </Alert>
      </div>
    {{else if this.load.lastSuccessful}}
      {{#if this.accountError}}
        <div class='note' role='status'>
          <span>Showing the signs saved in this browser. Your account's cart
            didn't load.</span>
          <Button @appearance='outlined' @size='s' {{on 'click' this.retry}}>Try
            again</Button>
        </div>
      {{/if}}
      {{yield}}
    {{else}}
      <div class='gate' role='status' aria-busy='true'>
        <span class='sr-only'>Loading your cart</span>
        {{#each this.rows}}
          <div class='row' aria-hidden='true'>
            <Skeleton @width='3.5rem' @height='3.5rem' />
            <div class='text'><Skeleton @width='60%' @height='1rem' /><Skeleton
                @width='40%'
                @height='0.75rem'
              /></div>
          </div>
        {{/each}}
        <div class='total' aria-hidden='true'><Skeleton
            @width='5rem'
            @height='1rem'
          /><Skeleton @width='4rem' @height='1.25rem' /></div>
      </div>
    {{/if}}
    <style scoped>
      .gate {
        display: grid;
        gap: var(--boxel-sp-sm);
        width: 100%;
        max-width: 48rem;
        margin-inline: auto;
        padding: var(--boxel-sp-lg) var(--boxel-sp);
        box-sizing: border-box;
      }
      .row {
        display: grid;
        grid-template-columns: 3.5rem minmax(0, 1fr);
        align-items: center;
        gap: var(--boxel-sp-sm);
        padding-block: var(--boxel-sp-xs);
        border-bottom: 1px solid var(--border);
      }
      .text {
        display: grid;
        gap: var(--boxel-sp-4xs);
      }
      .total {
        display: flex;
        justify-content: space-between;
        align-items: center;
      }
      .note {
        display: flex;
        flex-wrap: wrap;
        align-items: baseline;
        gap: var(--boxel-sp-xs);
        padding: var(--boxel-sp-xs) var(--boxel-sp);
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-sm);
      }
      .sr-only {
        position: absolute;
        width: 1px;
        height: 1px;
        overflow: hidden;
        clip-path: inset(50%);
        white-space: nowrap;
      }
    </style>
  </template>
}
