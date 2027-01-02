import type { TemplateOnlyComponent } from '@ember/component/template-only';

// Two actions inside EmptyState's <:action> block, with an optional "or" when
// the paths are equal. Hand-written because Pret UI EmptyState no longer lays
// out a second action. Narrow widths stack all of it in one column, never 2+1.

interface Signature {
  Args: { or?: boolean };
  Blocks: { first: []; second: [] };
}

export const EmptyActions: TemplateOnlyComponent<Signature> = <template>
  <div class='empty-actions'>
    {{yield to='first'}}
    {{#if @or}}<span class='or'>or</span>{{/if}}
    {{yield to='second'}}
  </div>
  <style scoped>
    .empty-actions {
      display: flex;
      flex-wrap: nowrap;
      align-items: center;
      justify-content: center;
      gap: var(--boxel-sp-sm);
    }
    .or {
      color: var(--muted-foreground);
      font-size: var(--boxel-font-size-sm);
    }
    @container (max-width: 30rem) {
      .empty-actions {
        flex-direction: column;
        align-items: stretch;
      }
      .or {
        text-align: center;
      }
    }
  </style>
</template>;
