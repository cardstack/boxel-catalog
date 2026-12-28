import {
  CardDef,
  FieldDef,
  Component,
  field,
  contains,
  linksTo,
  linksToMany,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import TextAreaField from '@cardstack/base/text-area';
import DateTimeField from '@cardstack/base/datetime';
import enumField from '@cardstack/base/enum';
import SparklesIcon from '@cardstack/boxel-icons/sparkles';
import { FittedCard } from '@cardstack/boxel-ui/components';
import GlimmerComponent from '@glimmer/component';
import { cached } from '@glimmer/tracking';
// @ts-expect-error the host serves this module; the catalog type check has no declarations for it
import { motion, to, tween } from 'glimmer-motion';
import { get } from '@ember/helper';
import { eq } from '@cardstack/boxel-ui/helpers';
import { isLiveRender } from '@cardstack/base/render-context';
import { FilmPlayer, type FilmData } from './components/film-player';
import { formatDay, type MoveSettingsData } from './lib/reverie';
import { Story } from './story';
import { BoardImage } from './board-image';

// A move is how images travel in a film: SETTINGS, plain numbers the film
// player reads, which cannot break anything. A movement the settings can't
// describe gets the closest settings, and the agent says what it couldn't do.

const ORIGINS = ['centre', 'left', 'right', 'top', 'bottom', 'around'];
const EASES = ['gentle', 'snappy', 'slow', 'linear'];
const LEAVES = ['fade', 'reverse', 'rise'];

const ORIGIN_WORDS: Record<string, string> = {
  centre: 'from the middle of the frame',
  left: 'from the left',
  right: 'from the right',
  top: 'from above',
  bottom: 'from below',
  around: 'from all around',
};
const LEAVE_WORDS: Record<string, string> = {
  fade: 'fade where they stand',
  reverse: 'go back the way they came',
  rise: 'drift up as they fade',
};

export class MoveSettings extends FieldDef {
  static displayName = 'Move settings';
  @field origin = contains(enumField(StringField, { options: ORIGINS }));
  @field travel = contains(NumberField);
  @field startScale = contains(NumberField);
  @field endScale = contains(NumberField);
  @field spin = contains(NumberField);
  @field stagger = contains(NumberField);
  @field enter = contains(NumberField);
  @field ease = contains(enumField(StringField, { options: EASES }));
  @field drift = contains(NumberField);
  @field leave = contains(enumField(StringField, { options: LEAVES }));
}

export function settingsOf(move: Move | null | undefined): MoveSettingsData {
  let s = move?.settings;
  return {
    origin: s?.origin ?? 'centre',
    travel: s?.travel ?? 0,
    startScale: s?.startScale ?? 1,
    endScale: s?.endScale ?? 1,
    spin: s?.spin ?? 0,
    stagger: s?.stagger ?? 0.2,
    enter: s?.enter ?? 1,
    ease: s?.ease ?? 'gentle',
    drift: s?.drift ?? 1.02,
    leave: s?.leave ?? 'fade',
  };
}

function previewPhotos(move: Move): string[] {
  return [...(move.previewImages ?? [])]
    .map((im) => im?.imageUrl)
    .filter((u): u is string => Boolean(u))
    .slice(0, 3);
}

function previewFilm(move: Move): FilmData {
  let s = settingsOf(move);
  let photos = previewPhotos(move);
  let length =
    (s.enter ?? 1) + (s.stagger ?? 0.2) * 2 + 2.2 + Math.min(0.7, 1.2);
  return {
    scenes: [
      {
        images:
          photos.length === 3
            ? photos.map((url) => ({ url }))
            : [
                { label: '1', tint: 0 },
                { label: '2', tint: 1 },
                { label: '3', tint: 2 },
              ],
        settings: s,
        duration: Math.max(3.4, length),
      },
    ],
  };
}

class MoveView extends Component<typeof Move> {
  get m() {
    return this.args.model as Move;
  }
  // the preview plays and loops by itself, unless the viewer asked for
  // reduced motion: then it rests on a frame where the images have
  // arrived (see FilmTransport) and waits for Play
  get playsByItself() {
    return !(
      typeof window !== 'undefined' &&
      window.matchMedia?.('(prefers-reduced-motion: reduce)').matches
    );
  }
  @cached
  get film() {
    return previewFilm(this.m);
  }
  get s() {
    return settingsOf(this.m);
  }
  get madeByAgent() {
    return this.m.madeBy === 'agent';
  }
  get rows() {
    let s = this.s;
    return [
      ['Images start', ORIGIN_WORDS[s.origin ?? 'centre'] ?? s.origin],
      ['How far away', `${Math.round((s.travel ?? 0) * 100)}% of the frame`],
      ['Size', `${s.startScale}× to ${s.endScale}×`],
      ['Spin', `${s.spin ?? 0}°, alternating`],
      ['Between images', `${s.stagger ?? 0} s`],
      ['Arrival', `${s.enter ?? 1} s, ${s.ease}`],
      ['While it holds', `push in to ${s.drift ?? 1}×`],
      ['Leaving', LEAVE_WORDS[s.leave ?? 'fade'] ?? s.leave],
    ];
  }
  get initial() {
    return isLiveRender() ? { opacity: 0, y: 14 } : false;
  }
  enter = tween({ duration: 0.55, ease: [0.22, 1, 0.36, 1] });

  <template>
    <div class='cq'>
      <article
        class='move'
        {{motion
          initial=this.initial
          animate=(to opacity=1 y=0)
          transition=this.enter
        }}
      >
        <header class='move__head'>
          <p class='eyebrow'>Move ·
            {{if this.madeByAgent 'made by the agent' 'built in'}}{{#if
              this.m.kind
            }} · {{this.m.kind}}{{/if}}</p>
          <h1 class='move__name'><@fields.name /></h1>
          <p class='move__desc'><@fields.description /></p>
          {{#if this.m.requestedAs}}
            <blockquote class='move__asked'>
              <span class='eyebrow'>Asked for as</span>
              “{{this.m.requestedAs}}”
            </blockquote>
          {{/if}}
        </header>

        <section class='move__preview' aria-label='Preview'>
          <FilmPlayer
            @film={{this.film}}
            @filmId={{if this.m.id this.m.id 'move-preview'}}
            @bare={{true}}
            @loop={{this.playsByItself}}
            @autoplay={{this.playsByItself}}
          />
          <p class='move__tested'>
            {{#if this.m.tested}}
              Played once before it was saved. The preview loops on three of
              your photos.
            {{else}}
              Not played yet: watch the preview loop to check it.
            {{/if}}
          </p>
        </section>

        <section class='move__settings'>
          <h2 class='section-title'>Settings</h2>
          <dl>
            {{#each this.rows as |row|}}
              <div class='row'>
                <dt>{{get row 0}}</dt>
                <dd>{{get row 1}}</dd>
              </div>
            {{/each}}
          </dl>
          {{#if this.m.firstUsedIn}}
            <div class='move__used'>
              <span class='eyebrow'>First used in</span>
              <@fields.firstUsedIn @format='embedded' />
            </div>
          {{/if}}
          <p class='move__meta'>
            {{#if this.m.createdAt}}Saved {{formatDay this.m.createdAt}}{{/if}}
          </p>
        </section>
      </article>
    </div>
    <style scoped>
      .cq {
        container-type: inline-size;
      }
      .move {
        display: grid;
        grid-template-columns: minmax(0, 1fr) minmax(0, 1.4fr);
        grid-template-areas: 'head preview' 'settings preview';
        gap: 28px 40px;
        padding: 40px clamp(16px, 4vw, 48px) 56px;
        align-content: start;
      }
      .move__head {
        grid-area: head;
        display: grid;
        gap: 14px;
        align-content: start;
      }
      .move__preview {
        grid-area: preview;
        display: grid;
        gap: 10px;
        align-content: start;
      }
      .move__settings {
        grid-area: settings;
        display: grid;
        gap: 14px;
        align-content: start;
      }
      .eyebrow {
        margin: 0;
        font-family: var(--font-mono);
        font-size: 12px;
        letter-spacing: 0.16em;
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      .move__name {
        font-size: clamp(3rem, 7vw, 5.5rem);
        font-style: italic;
      }
      .move__desc {
        margin: 0;
        font-size: 1.125rem;
        max-width: 36ch;
      }
      .move__asked {
        margin: 0;
        padding: 12px 0 0;
        border-top: 1px solid var(--border);
        display: grid;
        gap: 6px;
        font-family: var(--font-serif);
        font-size: 1.5rem;
        font-style: italic;
      }
      .move__tested,
      .move__meta {
        margin: 0;
        font-family: var(--font-mono);
        font-size: 12px;
        letter-spacing: 0.06em;
        color: var(--muted-foreground);
      }
      .section-title {
        font-size: 1.75rem;
      }
      dl {
        margin: 0;
        display: grid;
      }
      .row {
        display: grid;
        grid-template-columns: 9.5rem minmax(0, 1fr);
        gap: 12px;
        padding: 9px 0;
        border-top: 1px solid var(--border);
      }
      dt {
        font-family: var(--font-mono);
        font-size: 12px;
        letter-spacing: 0.1em;
        text-transform: uppercase;
        color: var(--muted-foreground);
        padding-top: 2px;
      }
      dd {
        margin: 0;
      }
      .move__used {
        display: grid;
        gap: 8px;
      }
      @container (max-width: 720px) {
        .move {
          grid-template-columns: minmax(0, 1fr);
          grid-template-areas: 'head' 'preview' 'settings';
        }
      }
    </style>
  </template>
}

class MoveDiagram extends GlimmerComponent<{
  Args: { move: Move | undefined };
}> {
  get photos() {
    return this.args.move ? previewPhotos(this.args.move) : [];
  }
  photo = (i: number) => this.photos[i];
  get cls() {
    let s = settingsOf(this.args.move);
    let kind = s.origin ?? 'centre';
    if (kind === 'centre') {
      if ((s.travel ?? 0) > 0.3) kind = 'gather';
      else if ((s.startScale ?? 1) > 1.05) kind = 'zoom';
      else kind = 'fade';
    }
    return `dia dia--${kind}`;
  }
  <template>
    <span class={{this.cls}} aria-hidden='true'>
      <span class='d d1'>{{#if (this.photo 0)}}<img
            src={{this.photo 0}}
            alt=''
          />{{/if}}</span>
      <span class='d d2'>{{#if (this.photo 1)}}<img
            src={{this.photo 1}}
            alt=''
          />{{/if}}</span>
      <span class='d d3'>{{#if (this.photo 2)}}<img
            src={{this.photo 2}}
            alt=''
          />{{/if}}</span>
    </span>
    <style scoped>
      .dia {
        position: relative;
        display: block;
        width: 100%;
        height: 100%;
        background: var(--canvas);
        overflow: hidden;
      }
      .d {
        position: absolute;
        width: 30%;
        height: 38%;
        top: 31%;
        overflow: hidden;
      }
      .d img {
        width: 100%;
        height: 100%;
        object-fit: cover;
        display: block;
      }
      .d1 {
        left: 4%;
        background: var(--chart-1);
      }
      .d2 {
        left: 35%;
        background: var(--chart-2);
      }
      .d3 {
        left: 66%;
        background: var(--chart-3);
      }
      .dia--gather .d1 {
        transform: translate(70%, 0) scale(0.45) rotate(-14deg);
      }
      .dia--gather .d2 {
        transform: scale(0.6);
      }
      .dia--gather .d3 {
        transform: translate(-70%, 0) scale(0.45) rotate(14deg);
      }
      .dia--zoom .d1,
      .dia--zoom .d3 {
        opacity: 0;
      }
      .dia--zoom .d2 {
        transform: scale(2.1);
      }
      .dia--fade .d1 {
        opacity: 0.35;
      }
      .dia--fade .d3 {
        opacity: 0.6;
      }
      .dia--around .d1 {
        transform: translate(-30%, -40%) rotate(-8deg);
      }
      .dia--around .d3 {
        transform: translate(30%, 40%) rotate(8deg);
      }
      .dia--left .d {
        transform: translateX(-18%);
      }
      .dia--right .d {
        transform: translateX(18%);
      }
      .dia--top .d {
        transform: translateY(-30%);
      }
      .dia--bottom .d {
        transform: translateY(30%);
      }
    </style>
  </template>
}

class MoveEmbedded extends Component<typeof Move> {
  get m() {
    return this.args.model as Move;
  }
  <template>
    <div class='mv'>
      <span class='mv__dia'><MoveDiagram @move={{this.m}} /></span>
      <span class='mv__body'>
        <span class='mv__name'>{{this.m.name}}</span>
        <span class='mv__desc'>{{this.m.description}}</span>
        <span class='mv__meta'>
          {{if (eq this.m.madeBy 'agent') 'Made by the agent' 'Built in'}}
          {{#if this.m.requestedAs}}
            · asked for as “{{this.m.requestedAs}}”{{/if}}
        </span>
      </span>
    </div>
    <style scoped>
      .mv {
        display: grid;
        grid-template-columns: 96px minmax(0, 1fr);
        gap: 14px;
        padding: 10px;
        align-items: center;
      }
      .mv__dia {
        display: block;
        aspect-ratio: 4 / 3;
      }
      .mv__body {
        display: grid;
        gap: 3px;
        min-width: 0;
      }
      .mv__name {
        font-family: var(--font-serif);
        font-size: 1.5rem;
        font-style: italic;
        line-height: 1.1;
      }
      .mv__desc {
        font-size: 0.875rem;
      }
      .mv__meta {
        font-family: var(--font-mono);
        font-size: 12px;
        letter-spacing: 0.06em;
        color: var(--muted-foreground);
      }
    </style>
  </template>
}

class MoveFitted extends Component<typeof Move> {
  get m() {
    return this.args.model as Move;
  }
  <template>
    <FittedCard class='mvf'>
      <:placeholder><MoveDiagram @move={{this.m}} /></:placeholder>
      <:eyebrow>{{if
          (eq this.m.madeBy 'agent')
          'Agent move'
          'Built-in move'
        }}</:eyebrow>
      <:title><span class='mvf__name'>{{this.m.name}}</span></:title>
      <:subtitle>{{this.m.description}}</:subtitle>
      <:meta><span>{{this.m.settings.enter}} s arrival</span></:meta>
    </FittedCard>
    <style scoped>
      .mvf {
        --fc-image-background: var(--canvas);
      }
      .mvf__name {
        font-family: var(--font-serif);
        font-style: italic;
        font-size: 1.5rem;
        line-height: 1.05;
      }
    </style>
  </template>
}

export class Move extends CardDef {
  static displayName = 'Move';
  static icon = SparklesIcon;
  static prefersWideFormat = true;

  @field name = contains(StringField);
  @field description = contains(TextAreaField);
  @field kind = contains(enumField(StringField, { options: ['settings'] }));
  @field settings = contains(MoveSettings);
  @field madeBy = contains(
    enumField(StringField, { options: ['built-in', 'agent'] }),
  );
  @field requestedAs = contains(StringField);
  @field tested = contains(BooleanField);
  @field createdAt = contains(DateTimeField);
  @field firstUsedIn = linksTo(() => Story);
  // three of the workspace's own photos, so a preview shows what the move does to pictures
  @field previewImages = linksToMany(() => BoardImage, {
    query: { page: { size: 3 } },
  });

  @field cardTitle = contains(StringField, {
    computeVia: function (this: Move) {
      return this.cardInfo?.name || this.name || 'Untitled Move';
    },
  });

  static isolated = MoveView;
  static embedded = MoveEmbedded;
  static fitted = MoveFitted;
}
