import type { TemplateOnlyComponent } from '@ember/component/template-only';
import { modifier } from 'ember-modifier';

// Root element of every blog card. It declares the blog's typography,
// spacing and shadow tokens for everything inside it, nested blog cards
// included. Colors are not declared: blog templates read the theme contract
// directly, and the host applies the card's linked theme to its container.
export const BlogScope: TemplateOnlyComponent<{
  Element: HTMLElement;
  Args: { article?: boolean };
  Blocks: { default: [] };
}> = <template>
  {{#if @article}}
    <article class='blog-scope' ...attributes>{{yield}}</article>
  {{else}}
    <div class='blog-scope' ...attributes>{{yield}}</div>
  {{/if}}
  <style scoped>
    .blog-scope {
      --blog-font-family: var(--font-sans);
      --blog-font-headline: 800 4rem/1.05 var(--blog-font-family);
      --blog-font-display-l: 800 2.6rem/1.05 var(--blog-font-family);
      --blog-font-display-m: 800 2rem/1.1 var(--blog-font-family);
      --blog-font-name: 800 1.5rem/1.15 var(--blog-font-family);
      --blog-font-h2: 800 1.75rem/1.2 var(--blog-font-family);
      --blog-font-h3: 700 1.2rem/1.3 var(--blog-font-family);
      --blog-font-subtitle: 400 1.25rem/1.45 var(--blog-font-family);
      --blog-font-pullquote: 600 1.5rem/1.35 var(--blog-font-family);
      --blog-font-body: 400 1.0625rem/1.7 var(--blog-font-family);
      --blog-font-body-sm: 400 0.95rem/1.6 var(--blog-font-family);
      --blog-font-meta: 600 0.7rem/1 var(--blog-font-family);
      --blog-font-eyebrow: 700 0.7rem/1 var(--blog-font-family);
      --blog-tracking-meta: 0.05em;
      --blog-tracking-eyebrow: 0.18em;
      --blog-tracking-tight: -0.02em;
      --blog-tracking-tighter: -0.01em;
      --blog-reading-max: 42.5rem;
      --blog-subtitle-max: 45rem;
      --blog-headline-max: 53.75rem;
      --blog-canvas-max: 68.75rem;
      --blog-radius-md: 0.75rem;
      --blog-radius-pill: 62.4375rem;
      --blog-shadow-card: 0 1px 0.1875rem
        color-mix(in oklch, var(--foreground) 6%, transparent);
      --blog-shadow-card-hover: 0 0.375rem 1.125rem
        color-mix(in oklch, var(--foreground) 10%, transparent);
      --blog-shadow-portrait: 0 0.25rem 0.875rem
        color-mix(in oklch, var(--foreground) 8%, transparent);
    }
  </style>
</template>;

export const onClickOutside = modifier(
  (element: HTMLElement, [callback]: [() => void]) => {
    const handler = (event: MouseEvent) => {
      if (!element.contains(event.target as Node)) {
        callback();
      }
    };
    // defer registration so the click that opened the element doesn't
    // immediately close it
    const timer = setTimeout(() => {
      document.addEventListener('mousedown', handler);
    }, 0);
    return () => {
      clearTimeout(timer);
      document.removeEventListener('mousedown', handler);
    };
  },
);

export const formatDatetime = (
  datetime: Date,
  opts: Intl.DateTimeFormatOptions,
) => new Intl.DateTimeFormat('en-US', opts).format(datetime);

export function toISOString(datetime: Date): string {
  return datetime.toISOString();
}
