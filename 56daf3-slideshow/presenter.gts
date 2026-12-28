import GlimmerComponent from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { modifier } from 'ember-modifier';
import type { CardDef } from '@cardstack/base/card-api';
import CastIcon from '@cardstack/boxel-icons/cast';
import { getComponent } from './tiles';

const clock = (s: number) =>
  `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`;

interface Signature {
  Args: {
    position: string;
    nextSlide?: CardDef;
    notes: string;
    openAudience?: () => void;
    // in the audience's own window: no timer or buttons, notes only when the
    // presenter turns them on
    audience?: boolean;
    audienceNotes?: boolean;
    toggleAudienceNotes?: () => void;
  };
}

// Beside the slide while presenting: where you are, a timer, the slide that
// comes next, your notes, and a button that opens the audience's window.
export class Presenter extends GlimmerComponent<Signature> {
  @tracked elapsed = 0;
  startedAt = Date.now();

  get notesShown() {
    return !this.args.audience || this.args.audienceNotes;
  }
  get clock() {
    return clock(this.elapsed);
  }
  resetTimer = () => {
    this.startedAt = Date.now();
    this.elapsed = 0;
  };
  tick = modifier(() => {
    let t = setInterval(() => {
      this.elapsed = Math.floor((Date.now() - this.startedAt) / 1000);
    }, 1000);
    return () => clearInterval(t);
  });
  // the next slide renders at stage size and is scaled down to its box
  fitNext = modifier((el: HTMLElement) => {
    let ro = new ResizeObserver(() =>
      el.style.setProperty('--next-scale', String(el.clientWidth / 1280)),
    );
    ro.observe(el);
    return () => ro.disconnect();
  });

  <template>
    <aside
      class='presenter'
      aria-label='Presenter view'
      data-slideshow-presenter
      {{this.tick}}
    >
      {{#unless @audience}}
        <div class='head'>
          <span class='pos'>{{@position}}</span>
          <span class='clock' aria-label='Time elapsed'>{{this.clock}}</span>
          <button
            type='button'
            class='btn'
            {{on 'click' this.resetTimer}}
          >Reset</button>
        </div>
      {{/unless}}
      <p class='label'>Up next</p>
      <div class='next-box' {{this.fitNext}}>
        {{#if @nextSlide}}
          <div class='next-stage' inert>
            {{#let (getComponent @nextSlide) as |NextCard|}}
              <NextCard @format='isolated' />
            {{/let}}
          </div>
        {{else}}
          <p class='next-end'>End of deck</p>
        {{/if}}
      </div>
      {{#if this.notesShown}}
        <p class='label'>Notes</p>
        {{#if @notes}}
          <div class='notes'>{{@notes}}</div>
        {{else}}
          <p class='notes notes-empty'>No notes for this slide.{{#unless
              @audience
            }} Add them in the slide's Notes field.{{/unless}}</p>
        {{/if}}
      {{/if}}
      {{#unless @audience}}
        {{#if @toggleAudienceNotes}}
          <button
            type='button'
            class='btn'
            aria-pressed={{if @audienceNotes 'true' 'false'}}
            {{on 'click' @toggleAudienceNotes}}
          >{{if @audienceNotes 'Hide' 'Show'}} notes in audience window</button>
        {{/if}}
        {{#if @openAudience}}
          <button type='button' class='btn' {{on 'click' @openAudience}}>
            <CastIcon width='14' height='14' aria-hidden='true' />
            Open audience window
          </button>
        {{/if}}
      {{/unless}}
    </aside>

    <style scoped>
      .presenter {
        flex: 0 0 clamp(16rem, 28%, 24rem);
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-xs);
        min-height: 0;
        padding: var(--boxel-sp-sm);
        border-left: 1px solid
          var(--slideshow-rim, var(--border, var(--boxel-border-color)));
        background: var(--card, var(--boxel-light));
        color: var(--card-foreground, inherit);
        box-sizing: border-box;
      }
      .head {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .pos {
        font-size: var(--boxel-font-size-xs);
        font-variant-numeric: tabular-nums;
        color: var(--muted-foreground, var(--boxel-450));
      }
      .clock {
        margin-left: auto;
        font-size: var(--boxel-font-size-lg);
        font-weight: 700;
        font-variant-numeric: tabular-nums;
      }
      .btn {
        display: inline-flex;
        align-items: center;
        justify-content: center;
        gap: var(--boxel-sp-4xs);
        height: 2.25rem;
        padding: 0 var(--boxel-sp-sm);
        border-radius: 999px;
        border: 1px solid
          var(--slideshow-rim, var(--border, var(--boxel-border-color)));
        background: var(--secondary, var(--boxel-light));
        color: var(--secondary-foreground, var(--boxel-dark));
        font: inherit;
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
        cursor: pointer;
      }
      .btn:focus-visible {
        outline: 2px solid var(--ring, var(--boxel-highlight));
        outline-offset: 2px;
      }
      .label {
        margin: var(--boxel-sp-xs) 0 0;
        font-size: var(--boxel-font-size-xs);
        font-weight: 700;
        letter-spacing: 0.12em;
        text-transform: uppercase;
        color: var(--muted-foreground, var(--boxel-450));
      }
      .next-box {
        position: relative;
        flex-shrink: 0;
        aspect-ratio: 16 / 10;
        overflow: hidden;
        border: 1px solid var(--border, var(--boxel-border-color));
        border-radius: var(--radius, var(--boxel-border-radius));
        background: var(--background, var(--boxel-light));
      }
      .next-stage {
        position: absolute;
        top: 0;
        left: 0;
        width: 1280px;
        height: 800px;
        transform: scale(var(--next-scale, 0.2));
        transform-origin: 0 0;
        pointer-events: none;
      }
      .next-end {
        margin: 0;
        height: 100%;
        display: grid;
        place-items: center;
        color: var(--muted-foreground, var(--boxel-450));
      }
      .notes {
        flex: 1;
        min-height: 0;
        overflow-y: auto;
        white-space: pre-wrap;
        font-size: var(--boxel-font-size-md);
        line-height: 1.5;
      }
      .notes-empty {
        margin: 0;
        color: var(--muted-foreground, var(--boxel-450));
        font-size: var(--boxel-font-size-sm);
      }
    </style>
  </template>
}
