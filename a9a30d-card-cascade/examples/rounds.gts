// Rounds: the history of a loop. Each round it keeps what came in (a score,
// the feedback, a picture or two, the version itself as words, code or a 3D
// shape, and the card it was) as one frame, and shows the best round big:
// a turning 3D model when the version is a 3D shape, else its picture, else
// the card. A new run starts a new strip. Scores can be 0–1 or 0–10.
import {
  CardDef,
  FieldDef,
  Component,
  field,
  contains,
  containsMany,
  linksTo,
  realmURL,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import TextAreaField from '@cardstack/base/text-area';
import NumberField from '@cardstack/base/number';
import ImageDef from '@cardstack/base/image-file-def';
import FilmIcon from '@cardstack/boxel-icons/film';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import SaveCardCommand from '@cardstack/boxel-host/tools/save-card';
import { ModelViewer, ForgedModel, isCode, parseSculpt } from './img-to-3d';

type Env = { round?: number; say?: (t: string) => void };

// a version the 3D view can show: code with its library line, or a parts list
const isShape = (text: string | null | undefined) =>
  !!text && (isCode(text) || parseSculpt(text).parts.length > 0);
// scores out of 10 when any is above 1
const outOf = (scores: (number | null | undefined)[]) =>
  scores.some((s) => (s ?? 0) > 1) ? 10 : 1;
const scoreText = (s: number | null | undefined, max: number) =>
  typeof s === 'number'
    ? max === 1
      ? `${Math.round(s * 100)}`
      : s.toFixed(1)
    : '–';

export class RoundEntry extends FieldDef {
  static displayName = 'Round';
  @field round = contains(NumberField);
  @field score = contains(NumberField);
  @field feedback = contains(TextAreaField);
  @field text = contains(TextAreaField);
  @field picture = linksTo(ImageDef);
  @field picture2 = linksTo(ImageDef);
  @field card = linksTo(CardDef);
  static embedded = class Embedded extends Component<typeof RoundEntry> {
    <template>
      {{#if @model.picture}}<img
          src={{@model.picture.url}}
          alt='Round {{@model.round}}'
        />{{/if}}
    </template>
  };
}

class RoundsView extends Component<typeof Rounds> {
  @tracked kept = '';
  @tracked keeping = false;
  get best() {
    return this.args.model.best;
  }
  get canKeep() {
    return isShape(this.best?.text);
  }
  // the best round, kept as a new Forged Model card. On a board, the board
  // puts it in place of the Forged Model feeding a Forge's "a model to keep
  // working on" (or adds one, wired in), so the next Run carries on from it.
  keepBest = async (ev: Event) => {
    const b = this.best;
    const el = ev.currentTarget as HTMLElement;
    const ctx = (this.args.context as any)?.commandContext;
    const realm = (this.args.model as any)[realmURL]?.href;
    if (!b || !isShape(b.text)) return;
    if (!ctx || !realm) {
      this.kept = 'Open this from its workspace to keep the model.';
      return;
    }
    this.keeping = true;
    this.kept = '';
    try {
      const card = new ForgedModel({
        shape: b.text,
        picture: b.picture,
        score: b.score,
        madeBy: `round ${b.round} of a run, kept ${new Date().toISOString().slice(0, 10)}`,
      });
      await new SaveCardCommand(ctx).execute({ card, realm } as any);
      const detail: any = {
        id: (card as any).id,
        port: 'shape',
        into: 'startFrom',
        kind: ForgedModel.displayName,
      };
      el.dispatchEvent(
        new CustomEvent('cascade-kept', { bubbles: true, detail }),
      );
      this.kept = detail.handled
        ? `Round ${b.round} is now the Forged Model on the board. Press Run to carry on from it.`
        : 'Kept as a Forged Model card. Add it to a board and wire its shape into a Forge’s “a model to keep working on”.';
    } catch (e: any) {
      this.kept = `Couldn’t keep it: ${String(e?.message ?? e).slice(0, 120)}`;
    } finally {
      this.keeping = false;
    }
  };
  get max() {
    return outOf((this.args.model.entries ?? []).map((e) => e.score));
  }
  // the 3D view, when the best round's version is a 3D shape
  get shape() {
    const b = this.best;
    const t = b ? b.text : this.args.model.text;
    return isShape(t) ? t : null;
  }
  get heroPicture() {
    return this.best?.picture ?? this.args.model.picture;
  }
  get heroCard() {
    return this.best?.card ?? this.args.model.card;
  }
  get frames() {
    const best = this.best;
    const max = this.max;
    return (this.args.model.entries ?? []).map((e) => ({
      e,
      best: e === best,
      // a card's second picture (its tile) reads better small than the whole card
      thumb: e.picture2 ?? e.picture,
      score: scoreText(e.score, max),
    }));
  }
  get line() {
    const es = this.args.model.entries ?? [];
    if (es.length < 2) return '';
    const max = this.max;
    return es
      .map(
        (e, i) =>
          `${(i / (es.length - 1)) * 100},${40 - ((e.score ?? 0) / max) * 40}`,
      )
      .join(' ');
  }
  <template>
    <div class='rounds' data-rounds>
      <div class='hero'>
        {{#if this.shape}}
          <ModelViewer @parts={{this.shape}} />
        {{else if this.heroPicture}}
          <img src={{this.heroPicture.url}} alt='The best round' />
        {{else if this.heroCard}}
          <div class='card'><@fields.card @format='fitted' /></div>
        {{else}}
          <p class='empty'>Each round’s score and result appear here as the loop
            runs.</p>
        {{/if}}
        {{#if this.best}}
          <div class='cap'>Best: round {{this.best.round}}</div>
        {{/if}}
        {{#if this.canKeep}}
          <button
            type='button'
            class='keep'
            disabled={{this.keeping}}
            data-rounds-keep
            {{on 'click' this.keepBest}}
          >{{if this.keeping 'Keeping…' 'Keep the best as a model'}}</button>
        {{/if}}
        {{#if this.kept}}<p
            class='kept'
            data-rounds-kept
          >{{this.kept}}</p>{{/if}}
      </div>
      <div class='side'>
        {{#if this.line}}
          <svg
            class='chart'
            viewBox='0 -2 100 44'
            preserveAspectRatio='none'
            aria-label='Score by round'
          >
            <polyline points={{this.line}} />
          </svg>
        {{/if}}
        <div class='strip'>
          {{#each this.frames as |f|}}
            <figure class='frame {{if f.best "best"}}'>
              {{#if f.thumb}}<img
                  src={{f.thumb.url}}
                  alt='Round {{f.e.round}}'
                />{{else}}<span class='blank'></span>{{/if}}
              <figcaption>R{{f.e.round}} · {{f.score}}</figcaption>
            </figure>
          {{/each}}
        </div>
      </div>
    </div>
    <style scoped>
      .rounds {
        height: 100%;
        box-sizing: border-box;
        display: grid;
        grid-template-columns: minmax(0, 1.2fr) minmax(0, 1fr);
        gap: 10px;
        padding: 10px;
        background: var(--cc-surface, #16181d);
        color: #e6e8ec;
        font:
          13px/1.4 Inter,
          system-ui,
          sans-serif;
        overflow: hidden;
      }
      .hero {
        position: relative;
        min-height: 160px;
        border-radius: 8px;
        background: var(--cc-well, #0d0f12);
        overflow: hidden;
      }
      .hero img {
        display: block;
        width: 100%;
        height: 100%;
        max-height: 360px;
        object-fit: contain;
        object-position: top;
      }
      .card {
        height: 100%;
        min-height: 160px;
        container-type: size;
      }
      .card > :deep(*) {
        height: 100%;
      }
      .cap {
        position: absolute;
        left: 8px;
        bottom: 8px;
        padding: 2px 8px;
        border-radius: 999px;
        background: rgba(13, 15, 18, 0.85);
        color: #e6e8ec;
        font-size: 12px;
        font-weight: 600;
      }
      .keep {
        position: absolute;
        right: 8px;
        bottom: 8px;
        padding: 3px 10px;
        border-radius: 999px;
        border: 1px solid #f59e0b;
        background: rgba(13, 15, 18, 0.85);
        color: #fcd34d;
        font:
          600 12px Inter,
          system-ui,
          sans-serif;
        cursor: pointer;
      }
      .keep:disabled {
        opacity: 0.6;
      }
      .kept {
        position: absolute;
        left: 8px;
        right: 8px;
        bottom: 40px;
        margin: 0;
        padding: 6px 10px;
        border-radius: 8px;
        background: rgba(13, 15, 18, 0.9);
        font-size: 12px;
        line-height: 1.4;
        color: #fcd34d;
      }
      .empty {
        margin: 0;
        padding: 12px;
        color: #9aa3b2;
      }
      .side {
        display: grid;
        gap: 8px;
        align-content: start;
        min-height: 0;
        overflow: auto;
      }
      .chart {
        width: 100%;
        height: 48px;
        background: var(--cc-well, #0d0f12);
        border-radius: 6px;
      }
      .chart polyline {
        fill: none;
        stroke: #f59e0b;
        stroke-width: 2;
        vector-effect: non-scaling-stroke;
      }
      .strip {
        display: grid;
        grid-template-columns: repeat(3, 1fr);
        gap: 6px;
      }
      .frame {
        margin: 0;
      }
      .frame img,
      .blank {
        display: block;
        width: 100%;
        aspect-ratio: 1;
        object-fit: cover;
        object-position: top;
        border-radius: 6px;
        background: var(--cc-well, #0d0f12);
        outline: 2px solid transparent;
      }
      .frame.best img {
        outline-color: #4ade80;
      }
      figcaption {
        font-size: 11px;
        text-align: center;
        color: #9aa3b2;
        font-variant-numeric: tabular-nums;
      }
    </style>
  </template>
}

export class Rounds extends CardDef {
  static displayName = 'Rounds';
  static icon = FilmIcon;
  static prefersWideFormat = true;
  static cascadeKind = 'out';
  static cascadeHide = ['entries'];
  static cascadeResults = [
    'entries',
    'picture',
    'picture2',
    'score',
    'feedback',
    'text',
    'card',
  ];
  static cascadeLabels = {
    picture: 'a picture of it',
    picture2: 'a second picture',
    text: 'the version (words, code or 3D shape)',
    card: 'the card it was',
  };

  @field score = contains(NumberField);
  @field feedback = contains(TextAreaField);
  @field picture = linksTo(ImageDef);
  @field picture2 = linksTo(ImageDef);
  @field text = contains(TextAreaField);
  @field card = linksTo(CardDef);
  @field entries = containsMany(RoundEntry);
  @field cardTitle = contains(StringField, {
    computeVia: function () {
      return 'Rounds';
    },
  });

  get best() {
    return (this.entries ?? []).reduce<RoundEntry | undefined>(
      (b, e) => (!b || (e.score ?? 0) > (b.score ?? 0) ? e : b),
      undefined,
    );
  }

  cascadeSummary() {
    const b = this.best;
    if (!b) return '';
    const max = outOf((this.entries ?? []).map((e) => e.score));
    return `best: round ${b.round} (${max === 1 ? (b.score ?? 0).toFixed(2) : (b.score ?? 0).toFixed(1)})`;
  }

  // each run starts a new strip; each round adds a frame
  async cascadeRun(env: Env) {
    const round = env.round ?? 1;
    const keep = round === 1 ? [] : [...(this.entries ?? [])];
    keep.push(
      new RoundEntry({
        round,
        score: this.score,
        feedback: this.feedback,
        text: this.text,
        picture: this.picture,
        picture2: this.picture2,
        card: this.card,
      }),
    );
    this.entries = keep;
  }

  static isolated = RoundsView;
  static embedded = RoundsView;
  static fitted = class Fitted extends Component<typeof Rounds> {
    get shape() {
      const t = this.args.model.best?.text ?? this.args.model.text;
      return isShape(t) ? t : null;
    }
    get pic() {
      return this.args.model.best?.picture ?? this.args.model.picture;
    }
    <template>
      <div class='fit'>
        {{#if this.shape}}
          <ModelViewer @parts={{this.shape}} @still={{true}} />
        {{else if this.pic}}
          <img src={{this.pic.url}} alt='' />
        {{else}}
          Rounds
        {{/if}}
      </div>
      <style scoped>
        .fit {
          height: 100%;
          display: grid;
          place-items: center;
          background: var(--cc-surface, #16181d);
          color: #9aa3b2;
        }
        img {
          width: 100%;
          height: 100%;
          object-fit: cover;
          object-position: top;
        }
      </style>
    </template>
  };
}
