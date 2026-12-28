import {
  CardDef,
  Component,
  field,
  contains,
} from 'https://cardstack.com/base/card-api';
import StringField from 'https://cardstack.com/base/string';
import enumField from 'https://cardstack.com/base/enum';
import { FittedCard } from '@cardstack/boxel-ui/components';
import { Chip } from '@cardstack/pretui/components/chip';
import { htmlSafe } from '@ember/template';
import GlimmerComponent from '@glimmer/component';
import LayoutTemplateIcon from '@cardstack/boxel-icons/layout-template';
import AspectRatioField from '@cardstack/catalog/fields/aspect-ratio/aspect-ratio';

const opts = (values: string[]) => values.map((v) => ({ value: v, label: v }));

const ChannelField = enumField(StringField, {
  displayName: 'Channel',
  options: opts([
    'X',
    'YouTube',
    'TikTok',
    'Instagram',
    'LinkedIn',
    'Threads',
    'Bluesky',
    'Pinterest',
  ]),
});

// What gets posted. Video and picture media take an aspect ratio; text posts,
// polls and articles don't.
const MediumField = enumField(StringField, {
  displayName: 'Medium',
  options: opts([
    'Video post',
    'Reel',
    'Short',
    'Story',
    'Image post',
    'Multi-image post',
    'Text post',
    'Poll',
    'Article',
  ]),
});

// Media with no picture to frame. A format keeps whatever `aspect` was saved
// before its medium changed, so every reader goes through `aspectFor`.
const NO_ASPECT_MEDIA = ['Text post', 'Poll', 'Article'];

// The aspect ratio a format is shown and exported at: none for a medium with
// no picture, whatever is stored.
export function aspectFor(
  medium?: string | null,
  aspect?: string | null,
): string | undefined {
  if (medium && NO_ASPECT_MEDIA.includes(medium)) return undefined;
  return aspect?.trim() || undefined;
}

const SHORT_SIDE = 1080;

// The export size for a ratio, with the short side at 1080 px: 16:9 gives
// 1920 × 1080, 4:5 gives 1080 × 1350.
export function exportSizeFor(ratio?: string | null): string | undefined {
  let parsed = parseRatio(ratio);
  if (!parsed) return undefined;
  let [w, h] = parsed;
  let width = w >= h ? Math.round((SHORT_SIDE * w) / h) : SHORT_SIDE;
  let height = h > w ? Math.round((SHORT_SIDE * h) / w) : SHORT_SIDE;
  return `${width} × ${height}`;
}

function parseRatio(ratio?: string | null): [number, number] | undefined {
  let m = ratio?.match(/^\s*(\d+(?:\.\d+)?)\s*:\s*(\d+(?:\.\d+)?)\s*$/);
  if (!m) return undefined;
  let w = Number(m[1]);
  let h = Number(m[2]);
  return w > 0 && h > 0 ? [w, h] : undefined;
}

interface FramePreviewSignature {
  Args: { aspect?: string | null; medium?: string | null };
}

// A frame drawn to the format's proportions, as large as fits the box it sits
// in; dashed and square when the medium has no aspect ratio.
class FramePreview extends GlimmerComponent<FramePreviewSignature> {
  get style() {
    let [w, h] = parseRatio(this.args.aspect) ?? [1, 1];
    return htmlSafe(`--frame-w: ${w}; --frame-h: ${h}`);
  }
  <template>
    <span class='frame-fit' style={{this.style}} aria-hidden='true'>
      <span class='frame {{unless @aspect "no-ratio"}}'>
        <span class='frame-label'>{{if @aspect @aspect @medium}}</span>
      </span>
    </span>
    <style scoped>
      .frame-fit {
        container-type: size;
        display: grid;
        place-items: center;
        width: 100%;
        height: 100%;
      }
      .frame {
        display: grid;
        place-items: center;
        width: min(100cqw, 100cqh * var(--frame-w) / var(--frame-h));
        aspect-ratio: var(--frame-w) / var(--frame-h);
        border: 2px solid var(--foreground);
        border-radius: var(--boxel-border-radius-sm);
        background-color: var(--muted);
        overflow: hidden;
      }
      .frame.no-ratio {
        border-style: dashed;
      }
      .frame-label {
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
        text-align: center;
        padding: var(--boxel-sp-4xs);
      }
      @container (height < 5rem) {
        .frame-label {
          display: none;
        }
      }
    </style>
  </template>
}

export class VisualFormat extends CardDef {
  static displayName = 'Visual Format';
  static icon = LayoutTemplateIcon;

  @field channel = contains(ChannelField);
  @field medium = contains(MediumField);
  @field aspect = contains(AspectRatioField);

  // The ratio every view reads: `aspect`, or nothing when the medium has no picture.
  @field frameAspect = contains(StringField, {
    computeVia: function (this: VisualFormat) {
      return aspectFor(this.medium, this.aspect);
    },
  });

  @field exportSize = contains(StringField, {
    computeVia: function (this: VisualFormat) {
      return exportSizeFor(aspectFor(this.medium, this.aspect));
    },
  });

  @field cardTitle = contains(StringField, {
    computeVia: function (this: VisualFormat) {
      let name = this.cardInfo?.name?.trim();
      if (name) return name;
      let parts = [
        this.channel,
        this.medium,
        aspectFor(this.medium, this.aspect),
      ].filter(Boolean);
      return parts.length
        ? parts.join(' · ')
        : `Untitled ${VisualFormat.displayName}`;
    },
  });

  static isolated = class Isolated extends Component<typeof this> {
    <template>
      <article class='format'>
        <header class='head'>
          <p class='eyebrow'>Visual format</p>
          <h1><@fields.cardTitle /></h1>
        </header>
        <div class='body'>
          <figure class='stage'>
            <div class='stage-box'><FramePreview
                @aspect={{@model.frameAspect}}
                @medium={{@model.medium}}
              /></div>
          </figure>
          <dl class='facts'>
            <dt>Channel</dt>
            <dd>{{if @model.channel @model.channel '—'}}</dd>
            <dt>Medium</dt>
            <dd>{{if @model.medium @model.medium '—'}}</dd>
            <dt>Aspect ratio</dt>
            <dd data-test-format-aspect>{{if
                @model.frameAspect
                @model.frameAspect
                'None (not a picture)'
              }}</dd>
            <dt>Export size</dt>
            <dd data-test-format-export-size>{{if
                @model.exportSize
                @model.exportSize
                '—'
              }}</dd>
          </dl>
        </div>
      </article>
      <style scoped>
        .format {
          height: 100%;
          overflow-y: auto;
          container-type: inline-size;
          display: flex;
          flex-direction: column;
          gap: var(--boxel-sp-lg);
          padding: var(--boxel-sp-xl);
        }
        .head {
          display: flex;
          flex-direction: column;
          gap: var(--boxel-sp-xs);
        }
        .eyebrow {
          font-size: var(--boxel-font-size-2xs);
          font-weight: 600;
          letter-spacing: var(--boxel-lsp-lg);
          text-transform: uppercase;
          color: var(--muted-foreground);
        }
        .body {
          display: grid;
          grid-template-columns: minmax(0, 16rem) minmax(0, 1fr);
          gap: var(--boxel-sp-xl);
          align-items: start;
        }
        @container (width < 640px) {
          .body {
            grid-template-columns: minmax(0, 1fr);
          }
        }
        .stage {
          margin: 0;
          display: flex;
          flex-direction: column;
          align-items: center;
          gap: var(--boxel-sp-xs);
        }
        .stage-box {
          display: grid;
          place-items: center;
          width: 100%;
          height: 20rem;
        }
        .facts {
          display: grid;
          grid-template-columns: max-content minmax(0, 1fr);
          gap: var(--boxel-sp-xs) var(--boxel-sp-lg);
          margin: 0;
          font-size: var(--boxel-font-size-sm);
        }
        .facts dt {
          color: var(--muted-foreground);
        }
        .facts dd {
          margin: 0;
          font-weight: 600;
        }
      </style>
    </template>
  };

  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <div class='row'>
        <span class='glyph'><FramePreview
            @aspect={{@model.frameAspect}}
            @medium={{@model.medium}}
          /></span>
        <div class='text'>
          <h3 class='title'><@fields.cardTitle /></h3>
          {{#if @model.exportSize}}
            <Chip @label={{@model.exportSize}} @appearance='plain' />
          {{/if}}
        </div>
      </div>
      <style scoped>
        .row {
          display: flex;
          gap: var(--boxel-sp);
          padding: var(--boxel-sp);
          align-items: center;
        }
        .glyph {
          flex: none;
          display: grid;
          place-items: center;
          width: 3.5rem;
          height: 3.5rem;
        }
        .text {
          display: flex;
          flex-direction: column;
          align-items: flex-start;
          gap: var(--boxel-sp-2xs);
          min-width: 0;
        }
        .title {
          overflow-wrap: break-word;
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof this> {
    <template>
      <FittedCard class='vf-fitted' @titleTag='h3'>
        <:placeholder>
          <span class='frame-box'><FramePreview
              @aspect={{@model.frameAspect}}
              @medium={{@model.medium}}
            /></span>
        </:placeholder>
        <:eyebrow>{{@model.channel}}</:eyebrow>
        <:title>{{@model.medium}}</:title>
        <:subtitle>{{@model.frameAspect}}</:subtitle>
        <:footer>
          {{#if @model.exportSize}}<span>{{@model.exportSize}}</span>{{/if}}
        </:footer>
      </FittedCard>
      <style scoped>
        .frame-box {
          display: grid;
          place-items: center;
          width: 100%;
          height: 100%;
          padding: var(--boxel-sp-xs);
        }
        @container fitted-card (height < 50px) {
          .vf-fitted {
            --fc-image-display: none;
          }
        }
      </style>
    </template>
  };
}
