// How to read the color: Flywheel is black and white except for one thing, the signal. This page is
// the key and the rubric behind every chip and every colored dot.
import type { TemplateOnlyComponent } from '@ember/component/template-only';
import { SignalKey } from '../kit/signal-key';
import type { SectionSignature } from './context';

export const RubricSection: TemplateOnlyComponent<SectionSignature> = <template>
  <section class='head'>
    <span class='eyebrow'>How to read the color</span>
    <h1>Color means signal. Nothing else.</h1>
    <p class='lede'>Everything in Flywheel is soft black and white except how
      much a thing deserves your attention. Posts, conversations, formats,
      plays, reads, ideas, engagers and campaign numbers are all scored on the
      same five levels, from Noise to Strong. The color runs gold, green, blue,
      violet: the deeper it is, the stronger the evidence. Hover any chip for
      the numbers behind it.</p>
  </section>
  <section class='panel'>
    <SignalKey @full={{true}} />
  </section>
  <style scoped>
    .head {
      display: grid;
      gap: 8px;
      margin-bottom: 18px;
    }
    .eyebrow {
      font: 600 10px var(--fw-mono, monospace);
      letter-spacing: 0.08em;
      text-transform: uppercase;
      color: var(--fw-muted, #5f5d57);
    }
    h1 {
      margin: 0;
      font: 500 36px/1.1 var(--fw-display, sans-serif);
      letter-spacing: -0.025em;
    }
    .lede {
      margin: 0;
      max-width: 76ch;
      font-size: 16px;
      color: var(--fw-ink-2, #3e3d39);
    }
    .panel {
      padding: 20px 22px;
      border: 1px solid var(--fw-line, #deddd7);
      border-radius: 16px;
      background: var(--fw-panel, #fff);
    }
    @container (max-width: 620px) {
      h1 {
        font-size: 28px;
      }
    }
  </style>
</template>;
