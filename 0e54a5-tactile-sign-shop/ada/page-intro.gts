import type { TemplateOnlyComponent } from '@ember/component/template-only';

// The title and lead line at the top of each shop page. Hand-written because
// Pret UI has no page-header component (title + lead) yet.

interface Signature {
  Args: { title: string; lede: string };
}

export const PageIntro: TemplateOnlyComponent<Signature> = <template>
  <div class='intro'>
    <h1>{{@title}}</h1>
    <p class='lede'>{{@lede}}</p>
  </div>
  <style scoped>
    .intro {
      display: flex;
      flex-direction: column;
      gap: var(--boxel-sp-xs);
    }
    .intro h1 {
      margin: 0;
      font-family: var(--font-serif);
      font-weight: 800;
      font-size: 2.5rem;
      letter-spacing: -0.025em;
      line-height: 1.05;
      text-wrap: balance;
    }
    .lede {
      margin: 0;
      font-size: 1rem;
      max-width: 60ch;
      color: var(--muted-foreground);
    }
    @container (max-width: 56rem) {
      .intro h1 {
        font-size: 2rem;
      }
    }
  </style>
</template>;
