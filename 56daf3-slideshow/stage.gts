import GlimmerComponent from '@glimmer/component';
import type { CardDef } from '@cardstack/base/card-api';
import { eq } from '@cardstack/boxel-ui/helpers';
import { ArrangeLayer, type TileEditor } from './arrange';
import { getComponent, scaleToFit, type SlideTile } from './tiles';

export const inc = (i: number) => i + 1;

interface Signature {
  Args: {
    slides: CardDef[];
    index: number;
    // the slide that just left the stage; null until the first move
    prevIndex: number | null;
    forward: boolean;
    look: string;
    deckTitle?: string;
    presenting: boolean;
    // fade, cut or push: the slide's own, else the look's
    transitionOf: (i: number) => string;
    isSkipped: (i: number) => boolean;
    // the cards on the slide on stage, while they are being arranged
    tileEditor?: TileEditor;
  };
}

// The slides themselves. All of them sit in one grid cell; the one on stage
// shows, and the move between two slides plays the incoming slide's
// transition. The look sets the frame's shape and the default motion, never
// colours (those are the theme's).
export class Stage extends GlimmerComponent<Signature> {
  // Only the slide on stage, its neighbours and the one leaving mount: a deck
  // of heavy cards would otherwise render every one of them at once.
  isNear = (i: number) =>
    Math.abs(i - this.args.index) <= 1 || i === this.args.prevIndex;
  isArranging = (i: number) =>
    i === this.args.index &&
    Boolean(this.args.tileEditor?.active && this.args.tileEditor.slide);
  // A slide with cards placed on it is laid out at one size and scaled as a
  // whole, so its words and its tiles keep their places at any frame size.
  isSheet = (i: number) =>
    this.isArranging(i) ||
    Boolean(
      (this.args.slides[i] as { tiles?: SlideTile[] } | undefined)?.tiles
        ?.length,
    );
  get transition() {
    return this.args.transitionOf(this.args.index);
  }
  get moved() {
    return this.args.prevIndex !== null;
  }

  <template>
    <div
      class='viewport look-{{@look}}
        {{if @forward "forward" "back"}}
        {{if this.moved "moved"}}
        {{if @presenting "presenting"}}'
      data-transition={{this.transition}}
      data-slideshow-track
      data-slideshow-presenting={{if @presenting 'true'}}
    >
      {{#each @slides as |slide i|}}
        <div
          class='slide
            {{if (eq i @index) "current"}}
            {{if (eq i @prevIndex) "leaving"}}'
          data-slideshow-slide
          data-slideshow-current={{if (eq i @index) 'true'}}
          data-slideshow-skipped={{if (@isSkipped i) 'true'}}
          role='group'
          aria-roledescription='slide'
          aria-hidden={{if (eq i @index) 'false' 'true'}}
          inert={{if (eq i @index) false true}}
        >
          <div class='page'>
            <article
              class='frame
                {{if (this.isArranging i) "arranging"}}
                {{if (this.isSheet i) "fixed"}}'
              data-slideshow-frame
            >
              {{#if (this.isNear i)}}
                {{#if slide}}
                  {{#let (getComponent slide) as |SlideCard|}}
                    <div class='sheet' {{scaleToFit}}>
                      <SlideCard
                        @format='isolated'
                        @displayContainer={{if (this.isSheet i) false true}}
                      />
                    </div>
                  {{/let}}
                {{/if}}
              {{/if}}
              {{#if @tileEditor}}
                {{#if (this.isArranging i)}}
                  <ArrangeLayer @editor={{@tileEditor}} />
                {{/if}}
              {{/if}}
            </article>
            <footer class='folio' aria-hidden='true'>
              <span>{{@deckTitle}}</span>
              <span>{{inc i}}</span>
            </footer>
          </div>
        </div>
      {{/each}}
    </div>

    <style scoped>
      .viewport {
        flex: 1;
        min-width: 0;
        min-height: 0;
        display: grid;
        grid-template: 1fr / 1fr;
        overflow: hidden;
      }
      .forward {
        --dir: 1;
      }
      .back {
        --dir: -1;
      }
      .slide {
        grid-area: 1 / 1;
        /* a slide holding something wide (a video, a nested deck) must still
           be exactly one stage wide */
        min-width: 0;
        min-height: 0;
        display: flex;
        justify-content: center;
        /* the same gap above the frame as between it and the controls */
        padding: var(--boxel-sp-lg);
        box-sizing: border-box;
        overflow: hidden;
        opacity: 0;
      }
      .slide.current {
        opacity: 1;
        z-index: 1;
      }

      /* the move between slides: the incoming slide's transition, run only
         after the first move so opening the deck doesn't animate */
      .moved[data-transition='fade'] .slide.current {
        animation: slideshow-fade-in var(--fade-ms, 400ms) ease both;
      }
      .moved[data-transition='fade'] .slide.leaving {
        animation: slideshow-fade-out var(--fade-ms, 400ms) ease both;
      }
      .moved[data-transition='push'] .slide.current {
        animation: slideshow-push-in 500ms
          var(--slideshow-ease, cubic-bezier(0.22, 1, 0.36, 1)) both;
      }
      .moved[data-transition='push'] .slide.leaving {
        animation: slideshow-push-out 500ms
          var(--slideshow-ease, cubic-bezier(0.22, 1, 0.36, 1)) both;
      }
      @keyframes slideshow-fade-in {
        from {
          opacity: 0;
          filter: blur(var(--fade-blur, 0));
          transform: scale(var(--fade-scale, 1));
        }
        to {
          opacity: 1;
        }
      }
      @keyframes slideshow-fade-out {
        from {
          opacity: 1;
        }
        to {
          opacity: 0;
        }
      }
      @keyframes slideshow-push-in {
        from {
          opacity: 1;
          transform: translateX(calc(var(--dir) * 100%));
        }
        to {
          opacity: 1;
          transform: none;
        }
      }
      @keyframes slideshow-push-out {
        from {
          opacity: 1;
          transform: none;
        }
        to {
          opacity: 1;
          transform: translateX(calc(var(--dir) * -100%));
        }
      }

      /* the frame and, in some looks, a folio under it */
      .page {
        width: min(100%, var(--slideshow-frame-width, 72rem));
        min-width: 0;
        height: 100%;
        display: flex;
        flex-direction: column;
        /* a frame of fixed shape sits in the middle. Not by its own margin,
           which the PDF's picture of the frame would include */
        justify-content: center;
        gap: var(--boxel-sp-xs);
      }
      /* on a full screen the frame keeps the deck's 16:10 shape */
      .presenting .page {
        width: min(100%, calc((100vh - 2 * var(--boxel-sp-lg)) * 1.6));
      }
      /* each card keeps its own look; the frame only gives it a page edge */
      .frame {
        flex: 1;
        min-height: 0;
        min-width: 0;
        overflow-y: auto;
        border: 1px solid
          var(--slideshow-rim, var(--border, var(--boxel-border-color)));
        border-radius: calc(var(--radius, var(--boxel-border-radius)) * 1.5);
        background: var(--card, var(--boxel-light));
        color: var(--card-foreground, inherit);
        backdrop-filter: var(--slideshow-glass-blur, none);
        box-shadow: var(
          --slideshow-glass-shadow,
          var(--shadow-xl, var(--boxel-deep-box-shadow))
        );
      }
      /* the editing layer over the slide draws the tiles while they move */
      .frame.arranging {
        --slide-tiles-visibility: hidden;
      }
      .sheet {
        height: 100%;
      }
      .frame.fixed {
        position: relative;
        flex: 0 1 auto;
        aspect-ratio: 16 / 10;
        overflow: hidden;
        background: var(--background, var(--boxel-light));
      }
      /* slide units: SLIDE_WIDTH and SLIDE_HEIGHT in tiles.gts */
      .fixed > .sheet {
        position: absolute;
        left: 50%;
        top: 50%;
        width: 1280px;
        height: 800px;
        transform: translate(-50%, -50%) scale(var(--_slide-area-scale, 1));
      }
      /* the host wraps the slide card in a full-height box that hides its
         overflow, so a slide taller than the frame scrolls there */
      .sheet > :deep(.boxel-card-container) {
        overflow-y: auto;
      }

      /* folio: the deck's name and the page number under the page */
      .folio {
        display: none;
        justify-content: space-between;
        flex-shrink: 0;
        font-size: var(--boxel-font-size-xs);
        font-weight: 600;
        letter-spacing: 0.14em;
        text-transform: uppercase;
        font-variant-numeric: tabular-nums;
        color: var(--muted-foreground, var(--boxel-450));
      }
      .look-exhibit .folio,
      .look-editorial .folio {
        display: flex;
      }

      /* keynote and editorial: the slide is the whole stage */
      .look-keynote .slide,
      .look-editorial .slide {
        padding: 0;
      }
      .look-keynote .page,
      .look-editorial .page {
        width: 100%;
      }
      .look-keynote .frame,
      .look-editorial .frame {
        border: 0;
        border-radius: 0;
        box-shadow: none;
        backdrop-filter: none;
      }
      .look-keynote,
      .look-editorial {
        --slide-kicker-color: var(--primary);
      }
      .look-editorial .folio {
        padding: 0 var(--boxel-sp-lg) var(--boxel-sp-xs);
      }
      /* keynote's fade dissolves out of a blur; exhibit's is a quick cut */
      .look-keynote {
        --fade-ms: 700ms;
        --fade-blur: 12px;
        --fade-scale: 1.04;
      }
      .look-exhibit {
        --fade-ms: 180ms;
      }

      /* exhibit: a square page with a rule across the top, as in a report */
      .look-exhibit .frame {
        border-radius: 0;
        border-top: 6px solid var(--primary, var(--boxel-dark));
        box-shadow: var(--shadow-sm, none);
      }

      @media (prefers-reduced-motion: reduce) {
        .slide {
          animation: none !important;
        }
      }
    </style>
  </template>
}
