import {
  CardDef,
  Component,
  field,
  contains,
  linksTo,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import TextAreaField from '@cardstack/base/text-area';
import MarkdownField from '@cardstack/base/markdown';
import enumField from '@cardstack/base/enum';
import ImageDef from '@cardstack/base/image-file-def';
import FrameIcon from '@cardstack/boxel-icons/frame';
import { modifier } from 'ember-modifier';

// The three formats this realm experiments with, at their real export size.
export const STYLES: Record<string, { label: string; w: number; h: number }> = {
  youtube: { label: 'YouTube 16:9', w: 1280, h: 720 },
  poster: { label: 'Poster 2:3', w: 1000, h: 1500 },
  keyart: { label: 'Key art 16:9', w: 1920, h: 1080 },
};
const styleOf = (s?: string) => STYLES[s ?? ''] ?? STYLES.youtube;

const StyleField = enumField(StringField, {
  options: Object.entries(STYLES).map(([value, s]) => ({
    value,
    label: s.label,
  })),
});

// The HTML is laid out at its real pixel size inside an iframe; this scales
// the iframe down to whatever width the column gives it.
const fitToWidth = modifier((el: HTMLElement, [w]: [number]) => {
  let frame = el.querySelector('iframe');
  let fit = () => {
    if (frame) frame.style.transform = `scale(${el.clientWidth / w})`;
  };
  fit();
  let ro = new ResizeObserver(fit);
  ro.observe(el);
  return () => ro.disconnect();
});

class Isolated extends Component<typeof ThumbnailExperiment> {
  get size() {
    return styleOf(this.args.model.style);
  }
  get ratio() {
    return `aspect-ratio: ${this.size.w} / ${this.size.h}`;
  }
  <template>
    <article class='experiment'>
      <header class='head'>
        <span class='kicker'>{{this.size.label}}
          ·
          {{this.size.w}}×{{this.size.h}}</span>
        <h1>{{@model.title}}</h1>
        {{#if @model.subject}}<p class='subject'>{{@model.subject}}</p>{{/if}}
      </header>

      <section class='block'>
        <h2>HTML render</h2>
        <div
          class='render {{@model.style}}'
          style={{this.ratio}}
          {{fitToWidth this.size.w}}
        >
          <iframe
            title='{{@model.title}} HTML render'
            srcdoc={{@model.html}}
            width={{this.size.w}}
            height={{this.size.h}}
            loading='lazy'
          ></iframe>
        </div>
      </section>

      <section class='block'>
        <h2>Rendered PNG</h2>
        {{#if @model.png.url}}
          <div class='pngs {{@model.style}}'>
            <figure class='big'>
              <img src={{@model.png.url}} alt='{{@model.title}} rendered' />
              <figcaption>Full size, scaled to the column</figcaption>
            </figure>
            <figure class='small'>
              <img src={{@model.png.url}} alt='{{@model.title}} at 160px' />
              <figcaption>At 160px wide</figcaption>
            </figure>
          </div>
        {{else}}
          <p class='empty'>Not rendered yet.</p>
        {{/if}}
      </section>

      <div class='notes'>
        <section class='block'>
          <h2>Pattern notes</h2>
          <@fields.patternNotes />
        </section>
        <section class='block'>
          <h2>Inspiration</h2>
          <@fields.inspiration />
        </section>
      </div>

      <details class='source'>
        <summary>HTML source</summary>
        <pre>{{@model.html}}</pre>
      </details>
    </article>
    <style scoped>
      .experiment {
        display: grid;
        gap: var(--boxel-sp-lg);
        max-width: 72rem;
        margin: 0 auto;
        padding: var(--boxel-sp-xl);
        color: var(--foreground);
      }
      .kicker {
        font-family: var(--font-mono, var(--boxel-monospace-font-family));
        font-size: var(--boxel-font-size-xs);
        letter-spacing: var(--boxel-lsp-lg);
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      h1 {
        margin: var(--boxel-sp-4xs) 0 0;
        font-size: var(--boxel-font-size-2xl);
        line-height: var(--boxel-line-height-xs, 1.1);
      }
      .subject {
        margin: var(--boxel-sp-4xs) 0 0;
        color: var(--muted-foreground);
      }
      h2 {
        margin: 0 0 var(--boxel-sp-xs);
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
        letter-spacing: var(--boxel-lsp-sm);
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      .render {
        position: relative;
        width: 100%;
        overflow: hidden;
        border-radius: var(--boxel-border-radius);
        background-color: var(--muted);
      }
      .render.poster {
        max-width: 28rem;
      }
      .render iframe {
        position: absolute;
        top: 0;
        left: 0;
        border: 0;
        transform-origin: 0 0;
      }
      .pngs {
        display: flex;
        align-items: flex-start;
        gap: var(--boxel-sp-lg);
      }
      figure {
        margin: 0;
        display: grid;
        gap: var(--boxel-sp-4xs);
      }
      figcaption {
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .big {
        flex: 1 1 auto;
        min-width: 0;
      }
      .pngs.poster .big {
        flex: 0 1 28rem;
      }
      .big img {
        display: block;
        width: 100%;
        border-radius: var(--boxel-border-radius);
      }
      .small {
        flex: none;
        width: 160px;
      }
      .small img {
        display: block;
        width: 160px;
        border-radius: var(--boxel-border-radius-xs, 4px);
      }
      .notes {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(18rem, 1fr));
        gap: var(--boxel-sp-lg);
      }
      .empty {
        color: var(--muted-foreground);
      }
      .source summary {
        cursor: pointer;
        font-size: var(--boxel-font-size-sm);
        color: var(--muted-foreground);
      }
      .source pre {
        max-height: 24rem;
        overflow: auto;
        padding: var(--boxel-sp);
        border-radius: var(--boxel-border-radius);
        background-color: var(--muted);
        font-size: var(--boxel-font-size-xs);
        white-space: pre-wrap;
        word-break: break-all;
      }
    </style>
  </template>
}

// The PNG, whole, over a blurred copy of itself, so any tile shape is filled
// without cropping a poster's title or a key art's subject.
class Fitted extends Component<typeof ThumbnailExperiment> {
  get bg() {
    let url = this.args.model.png?.url;
    return url ? `background-image: url("${url}")` : '';
  }
  <template>
    <div class='tile'>
      {{#if @model.png.url}}
        <div class='wash' style={{this.bg}}></div>
        <img src={{@model.png.url}} alt={{@model.title}} />
      {{else}}
        <span class='title'>{{@model.title}}</span>
      {{/if}}
    </div>
    <style scoped>
      .tile {
        position: relative;
        width: 100%;
        height: 100%;
        overflow: hidden;
        display: grid;
        place-items: center;
        background-color: var(--muted);
        color: var(--foreground);
      }
      .wash {
        position: absolute;
        inset: -10%;
        background-size: cover;
        background-position: center;
        filter: blur(14px) brightness(0.55);
      }
      img {
        position: absolute;
        inset: 0;
        width: 100%;
        height: 100%;
        object-fit: contain;
      }
      .title {
        padding: var(--boxel-sp-xs);
        font-weight: 600;
        font-size: var(--boxel-font-size-sm);
        text-align: center;
      }
    </style>
  </template>
}

class Embedded extends Component<typeof ThumbnailExperiment> {
  <template>
    <figure class='embed'>
      {{#if @model.png.url}}
        <img
          src={{@model.png.url}}
          alt={{@model.title}}
          class={{@model.style}}
        />
      {{/if}}
      <figcaption>{{@model.title}}</figcaption>
    </figure>
    <style scoped>
      .embed {
        display: grid;
        justify-items: center;
        gap: var(--boxel-sp-xs);
        margin: 0;
        padding: var(--boxel-sp);
      }
      img {
        display: block;
        width: 100%;
        max-width: 32rem;
        border-radius: var(--boxel-border-radius);
      }
      img.poster {
        max-width: 16rem;
      }
      figcaption {
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
      }
    </style>
  </template>
}

export class ThumbnailExperiment extends CardDef {
  static displayName = 'Thumbnail Experiment';
  static icon = FrameIcon;

  @field title = contains(StringField);
  @field style = contains(StyleField); // youtube | poster | keyart
  @field subject = contains(StringField); // the Boxel topic it sells
  // Notes plus links to references. Never anyone's artwork or branding.
  @field inspiration = contains(MarkdownField);
  // A whole HTML document laid out at the style's real pixel size
  @field html = contains(TextAreaField);
  @field patternNotes = contains(MarkdownField);
  @field png = linksTo(ImageDef);
  // The ThumbnailGenerator this is a variant of (thumbnails realm); its contact sheet queries this.
  @field brief = linksTo(CardDef);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: ThumbnailExperiment) {
      return this.title || 'Untitled experiment';
    },
  });

  static isolated = Isolated;
  static fitted = Fitted;
  static embedded = Embedded;
}
