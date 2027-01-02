import type { TemplateOnlyComponent } from '@ember/component/template-only';
import { on } from '@ember/modifier';
import XIcon from '@cardstack/boxel-icons/x';
import { IconButton } from '@cardstack/pretui/components/icon-button';

// The one drawer header for the shop and the back office: the title, an
// optional summary one size smaller under it (its emphasis in bold), and a
// round outlined close button centred on that block. Goes in a Pret UI
// Drawer's <:title>.

interface Signature {
  Args: {
    title: string;
    onClose: () => void;
    closeLabel?: string;
    detail?: string;
    emphasis?: string;
  };
}

export const DrawerHead: TemplateOnlyComponent<Signature> = <template>
  <div class='drawer-bar'>
    <div class='head'>
      <h2 class='title'>{{@title}}</h2>
      {{#if @detail}}
        <p class='sum'>{{@detail}}{{#if @emphasis}}
            ·
            <strong class='strong'>{{@emphasis}}</strong>{{/if}}</p>
      {{/if}}
    </div>
    <IconButton
      class='close'
      @label={{if @closeLabel @closeLabel 'Close'}}
      @icon={{XIcon}}
      @appearance='outlined'
      @shape='pill'
      {{on 'click' @onClose}}
    />
  </div>
  <style scoped>
    .drawer-bar {
      display: flex;
      align-items: center;
      gap: var(--boxel-sp-sm);
      padding-block-end: var(--boxel-sp-xs);
      position: relative;
      --pretui-button-h: 2.5rem;
    }
    /* bottom-only shadow; on a pseudo-element so the clip spares the close button's focus ring */
    .drawer-bar::before {
      content: '';
      position: absolute;
      inset: 0;
      box-shadow: var(--shadow-sm);
      clip-path: inset(0 0 -1rem 0);
      pointer-events: none;
    }
    .head {
      flex: 1;
      min-width: 0;
      display: flex;
      flex-direction: column;
      gap: var(--boxel-sp-4xs);
    }
    .title {
      margin: 0;
      font-size: var(--boxel-font-size-lg);
      overflow-wrap: anywhere;
    }
    .sum {
      margin: 0;
      color: var(--muted-foreground);
      font-size: var(--boxel-font-size-xs);
      font-weight: 400;
    }
    .strong {
      color: var(--foreground);
      font-weight: 600;
      font-variant-numeric: tabular-nums;
    }
    .close {
      flex-shrink: 0;
      position: relative;
    }
    /* 2.5rem button, 2.75rem hit area */
    .close::after {
      content: '';
      position: absolute;
      inset: -0.125rem;
      border-radius: 50%;
    }
  </style>
</template>;
