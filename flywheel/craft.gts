// Flywheel craft: what a post is made from.
//
//   Format      A measured post shape (lift over the author's median, how far it repeats) with
//               slots and proven phrases for each slot. The Compose board builds from these.
//   Series      A run of posts around one conversation: the moves on the Board.
//   MediaAsset  The visual: a capture of a real card, a Choreo film, or a morning-show clip.
import {
  CardDef,
  FieldDef,
  Component,
  field,
  contains,
  containsMany,
  linksTo,
  linksToMany,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import TextAreaField from '@cardstack/base/text-area';
import MarkdownField from '@cardstack/base/markdown';
import DateTimeField from '@cardstack/base/datetime';
import UrlField from '@cardstack/base/url';
import enumField from '@cardstack/base/enum';
import {
  operation,
  bxl,
  type OperationDeclaration,
} from '@cardstack/base/operations';

const NOW_ISO = bxl`. + { at: TEXT(NOW(); "yyyy-mm-dd") + "T" + TEXT(NOW(); "hh:mm:ss") + "Z" }`;
import { htmlSafe } from '@ember/template';
import { Conversation } from './research';
import { Play } from './playbook';
import { liftText } from './shared';
import { SignalChip } from './kit/signal-chip';
import { format as formatSignal } from './kit/signal';

export const FORMAT_FAMILIES = [
  'Founder',
  'Launch',
  'Demo',
  'Story',
  'Customer proof',
  'Data',
  'How-to',
  'Product update',
  'Stunt',
];
export const MEDIA_KINDS = ['Capture', 'Film', 'Clip', 'Still'];
export const MEDIA_STATUSES = ['Planned', 'Rendering', 'Ready', 'Retired'];
const FamilyField = enumField(StringField, { options: FORMAT_FAMILIES });
const MediaKindField = enumField(StringField, { options: MEDIA_KINDS });
const MediaStatusField = enumField(StringField, { options: MEDIA_STATUSES });

// ════════════════════════════════════════════════════════════════════════════
// Format
// ════════════════════════════════════════════════════════════════════════════

export class Phrase extends FieldDef {
  static displayName = 'Phrase';
  @field text = contains(StringField);
  /** 1–4: how well this wording did in the measured posts. */
  @field strength = contains(NumberField);
}

export class FormatSlot extends FieldDef {
  static displayName = 'Slot';
  @field name = contains(StringField);
  @field hint = contains(StringField);
  @field phrases = containsMany(Phrase);
}

class FormatBase extends Component<typeof Format> {
  get lift() {
    return this.args.model.liftMedian
      ? liftText(this.args.model.liftMedian)
      : '—';
  }
  get range() {
    let m = this.args.model;
    return m.liftLow && m.liftHigh
      ? `${liftText(m.liftLow)}–${liftText(m.liftHigh)}`
      : '';
  }
  get slots() {
    return (this.args.model.slots ?? []).filter(Boolean);
  }
  get sig() {
    return formatSignal(this.args.model);
  }
  /** "Founder · rank 25/25", or just the family when the research never scored it. */
  get kicker() {
    let m = this.args.model;
    return (
      [m.family, m.rank != null ? `rank ${m.rank}/25` : null]
        .filter(Boolean)
        .join(' · ') || 'Format'
    );
  }
  get postsLine() {
    let n = this.args.model.postsN;
    return n != null ? `${n} post${n === 1 ? '' : 's'}` : '';
  }
  // A slot drawn as the post's wireframe: a line per slot, media as a dashed box.
  get wire() {
    let s = this.slots.length
      ? this.slots.map((x) => x.name ?? '')
      : String(this.args.model.skeleton ?? '')
          .split('|')
          .map((x) => x.split(':')[0]);
    return s.filter(Boolean).map((name) => ({
      name,
      media: /media|clip|image|video|screenshot|recording/i.test(name),
    }));
  }
}

class FormatEmbedded extends FormatBase {
  <template>
    <article class='fmt'>
      <div class='wire' aria-hidden='true'>
        {{#each this.wire as |w|}}<span
            class='{{if w.media "m" "l"}}'
          ></span>{{/each}}
      </div>
      <div class='body'>
        <span class='top'><span
            class='eyebrow'
          >{{this.kicker}}</span><SignalChip @signal={{this.sig}} /></span>
        <h3>{{@model.name}}</h3>
        {{#if @model.hookPattern}}<p
            class='hook'
          >{{@model.hookPattern}}</p>{{/if}}
        <div class='foot'><b>{{this.lift}}</b><span>median lift{{#if
              this.range
            }} · {{this.range}}{{/if}}{{#if this.postsLine}}
              ·
              {{this.postsLine}}{{/if}}</span></div>
      </div>
    </article>
    <style scoped>
      .fmt {
        display: grid;
        grid-template-columns: 54px minmax(0, 1fr);
        gap: 14px;
        padding: 16px 18px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .wire {
        display: flex;
        flex-direction: column;
        gap: 5px;
        padding: 8px;
        border-radius: 8px;
        border: 1px solid var(--fw-line, #deddd7);
        align-self: start;
      }
      .wire .l {
        height: 4px;
        border-radius: 2px;
        background: var(--fw-ink, #131416);
      }
      .wire .l:nth-child(even) {
        width: 70%;
      }
      .wire .m {
        height: 20px;
        border-radius: 4px;
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
      }
      .body {
        display: flex;
        flex-direction: column;
        gap: 6px;
        min-width: 0;
      }
      .eyebrow {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .top {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        align-items: center;
        gap: 4px 8px;
      }
      h3 {
        margin: 0;
        font-size: 15px;
        font-weight: 600;
        line-height: 1.3;
      }
      .hook {
        margin: 0;
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .foot {
        display: flex;
        align-items: baseline;
        gap: 8px;
      }
      .foot b {
        font: 600 18px var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
      }
      .foot span {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
    </style>
  </template>
}

class FormatFitted extends FormatBase {
  <template>
    <div class='fit'>
      <span class='lrow'><b class='lift'>{{this.lift}}</b><SignalChip
          @signal={{this.sig}}
          @size='dot'
        /></span>
      <span class='name'>{{@model.name}}</span>
      <span class='meta'>{{this.postsLine}}{{#if @model.rank}}
          · rank
          {{@model.rank}}{{/if}}</span>
    </div>
    <style scoped>
      .fit {
        width: 100%;
        height: 100%;
        display: grid;
        grid-template-rows: auto minmax(0, 1fr) auto;
        gap: 4px;
        padding: 12px 14px;
        overflow: hidden;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .lrow {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 6px;
      }
      .lift {
        font: 600 22px var(--fw-display, sans-serif);
        letter-spacing: -0.03em;
      }
      .name {
        font-size: 13px;
        font-weight: 600;
        line-height: 1.3;
        overflow: hidden;
        display: -webkit-box;
        -webkit-line-clamp: 3;
        -webkit-box-orient: vertical;
      }
      .meta {
        font: 10px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
    </style>
  </template>
}

class FormatIsolated extends FormatBase {
  <template>
    <article class='page'>
      <span class='eyebrow'>Format · {{this.kicker}}</span>
      <h1>{{@model.name}}</h1>
      <span class='sig'><SignalChip @signal={{this.sig}} @show='why' /></span>
      <div class='stats'>
        <div><b>{{this.lift}}</b><span>median lift</span></div>
        {{#if this.range}}<div><b>{{this.range}}</b><span
            >range</span></div>{{/if}}
        <div><b>{{@model.postsN}}</b><span>posts measured</span></div>
        {{#if @model.repeatability}}<div><b>{{@model.repeatability}}/5</b><span
            >repeats across niches</span></div>{{/if}}
        {{#if @model.inLaunchPlan}}<div><b>In plan</b><span>the launch uses it</span></div>{{/if}}
      </div>
      {{#if @model.hookPattern}}<blockquote
          class='hook'
        >{{@model.hookPattern}}</blockquote>{{/if}}
      {{#if this.slots.length}}
        <section>
          <h2>Slots and proven wording</h2>
          {{#each this.slots as |s|}}
            <div class='slot'>
              <b>{{s.name}}</b>{{#if s.hint}}<span
                  class='hint'
                >{{s.hint}}</span>{{/if}}
              <ul>{{#each s.phrases as |ph|}}<li>{{if
                      ph.text
                      ph.text
                      '(leave it out)'
                    }}
                    <span
                      class='str'
                      title='Fit to the measured Chris today voice, 1–4'
                    >{{ph.strength}}/4</span></li>{{/each}}</ul>
            </div>
          {{/each}}
        </section>
      {{/if}}
      <dl class='facts'>
        {{#if @model.bodyBeats}}<div><dt>Beats</dt><dd
            >{{@model.bodyBeats}}</dd></div>{{/if}}
        {{#if @model.lengthGuide}}<div><dt>Length</dt><dd
            >{{@model.lengthGuide}}</dd></div>{{/if}}
        {{#if @model.cta}}<div><dt>Call to action</dt><dd
            >{{@model.cta}}</dd></div>{{/if}}
        {{#if @model.keepFixed}}<div><dt>Keep</dt><dd
            >{{@model.keepFixed}}</dd></div>{{/if}}
        {{#if @model.swapOut}}<div><dt>Swap</dt><dd
            >{{@model.swapOut}}</dd></div>{{/if}}
      </dl>
      {{#if @model.fillInTemplate}}<section><h2>Template</h2><pre
          >{{@model.fillInTemplate}}</pre></section>{{/if}}
      {{#if @model.evidence}}<section class='ev'><h2
          >Evidence</h2><@fields.evidence /></section>{{/if}}
    </article>
    <style scoped>
      .page {
        max-width: 860px;
        margin: 0 auto;
        padding: 28px;
        display: flex;
        flex-direction: column;
        gap: 18px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .eyebrow,
      dt {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      h1 {
        margin: 0;
        font: 500 28px/1.15 var(--fw-display, sans-serif);
        letter-spacing: -0.025em;
      }
      .sig {
        display: flex;
        align-items: center;
        gap: 8px;
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .stats {
        display: flex;
        flex-wrap: wrap;
        gap: 28px;
        padding-top: 12px;
        border-top: 1px solid var(--fw-ink, #131416);
      }
      .stats div {
        display: flex;
        flex-direction: column;
      }
      .stats b {
        font: 500 26px var(--fw-display, sans-serif);
        letter-spacing: -0.03em;
      }
      .stats span {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .hook {
        margin: 0;
        font-size: 18px;
        padding: 12px 16px;
        border-radius: 12px;
        background: var(--fw-sunk, #fafaf8);
        border: 1px solid var(--fw-line, #deddd7);
      }
      h2 {
        margin: 0 0 8px;
        font-size: 13px;
        font-weight: 600;
      }
      .slot {
        padding: 10px 0;
        border-bottom: 1px solid var(--fw-line-soft, #eae9e4);
      }
      .slot .hint {
        margin-left: 8px;
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .slot .str {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .slot ul {
        margin: 6px 0 0;
        padding-left: 18px;
        font-size: 14px;
      }
      .facts {
        margin: 0;
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(220px, 1fr));
        gap: 12px 20px;
      }
      dd {
        margin: 2px 0 0;
        font-size: 13px;
        white-space: pre-line;
      }
      pre {
        margin: 0;
        padding: 12px 14px;
        border-radius: 10px;
        background: var(--fw-sunk, #fafaf8);
        border: 1px solid var(--fw-line, #deddd7);
        font: 13px var(--fw-mono, monospace);
        white-space: pre-wrap;
      }
      .ev {
        font-size: 13px;
        overflow-x: auto;
      }
    </style>
  </template>
}

export class Format extends CardDef {
  static displayName = 'Format';
  @field name = contains(StringField);
  @field family = contains(FamilyField);
  /** Out-of-distribution score × repeatability, each 1–5 (max 25). */
  @field rank = contains(NumberField);
  @field oodScore = contains(NumberField);
  @field repeatability = contains(NumberField);
  @field liftMedian = contains(NumberField);
  @field liftLow = contains(NumberField);
  @field liftHigh = contains(NumberField);
  @field postsN = contains(NumberField);
  /** True when the launch plan uses this format. */
  @field inLaunchPlan = contains(BooleanField);
  @field skeleton = contains(StringField);
  @field hookPattern = contains(TextAreaField);
  @field bodyBeats = contains(TextAreaField);
  @field lengthGuide = contains(StringField);
  @field cta = contains(StringField);
  @field threadVsSingle = contains(StringField);
  @field keepFixed = contains(TextAreaField);
  @field swapOut = contains(TextAreaField);
  @field fillInTemplate = contains(TextAreaField);
  @field slots = containsMany(FormatSlot);
  @field evidence = contains(MarkdownField);
  @field plays = linksToMany(() => Play);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: Format) {
      return this.name ?? 'Format';
    },
  });

  static embedded = FormatEmbedded;
  static fitted = FormatFitted;
  static isolated = FormatIsolated;
}

// ════════════════════════════════════════════════════════════════════════════
// Series
// ════════════════════════════════════════════════════════════════════════════

class SeriesEmbedded extends Component<typeof Series> {
  <template>
    <article class='series'>
      <span class='core' aria-hidden='true'></span>
      <div>
        <span class='eyebrow'>Series · {{@model.status}}</span>
        <h3>{{@model.name}}</h3>
        {{#if @model.thesis}}<p>{{@model.thesis}}</p>{{/if}}
      </div>
    </article>
    <style scoped>
      .series {
        display: grid;
        grid-template-columns: 44px minmax(0, 1fr);
        gap: 12px;
        padding: 16px 18px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
        border-radius: 999px 18px 18px 999px;
      }
      .core {
        width: 44px;
        height: 44px;
        border-radius: 50%;
        background: var(--fw-ink, #131416);
        box-shadow:
          0 0 0 6px var(--fw-panel, #fff),
          0 0 0 7px var(--fw-line-strong, #c9c8c1);
      }
      .eyebrow {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      h3 {
        margin: 2px 0 4px;
        font-size: 15px;
      }
      p {
        margin: 0;
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
    </style>
  </template>
}

export class Series extends CardDef {
  static displayName = 'Series';
  @field name = contains(StringField);
  @field conversation = linksTo(() => Conversation);
  /** The one line the whole series argues. */
  @field thesis = contains(TextAreaField);
  @field status = contains(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Series) {
      return this.name ?? 'Series';
    },
  });
  static embedded = SeriesEmbedded;
  static fitted = SeriesEmbedded;
  static isolated = SeriesEmbedded;
}

// ════════════════════════════════════════════════════════════════════════════
// MediaAsset
// ════════════════════════════════════════════════════════════════════════════

export class Shot extends FieldDef {
  static displayName = 'Shot';
  @field at = contains(StringField);
  @field caption = contains(StringField);
  @field note = contains(StringField);
}

class MediaBase extends Component<typeof MediaAsset> {
  get kind() {
    return this.args.model.kind ?? 'Capture';
  }
  get isFilm() {
    return this.kind === 'Film';
  }
  get isClip() {
    return this.kind === 'Clip';
  }
  get shots() {
    return (this.args.model.shots ?? []).filter(Boolean);
  }
  get ticks() {
    let n = Math.max(1, this.shots.length);
    return this.shots.map((_s, i) =>
      htmlSafe(`left:${((i / n) * 100).toFixed(1)}%`),
    );
  }
}

class MediaEmbedded extends MediaBase {
  <template>
    <article class='media'>
      <div class='frame k-{{this.kind}}' aria-hidden='true'>
        {{#if this.isFilm}}
          <span class='play'></span>
          <span class='bar'>{{#each this.ticks as |t|}}<i
                style={{t}}
              ></i>{{/each}}</span>
        {{else if this.isClip}}
          <span class='screen'></span><span class='person'></span><span
            class='cap'
          >{{@model.caption}}</span>
        {{else}}
          <span class='sheet'><b></b><i></i><i></i><i></i></span>
        {{/if}}
      </div>
      <div class='meta'>
        <span class='eyebrow'>{{this.kind}}
          ·
          {{@model.status}}{{#if @model.spec}} · {{@model.spec}}{{/if}}</span>
        <b>{{@model.title}}</b>
        {{#if @model.bestFor}}<span
            class='best'
          >{{@model.bestFor}}</span>{{/if}}
      </div>
    </article>
    <style scoped>
      .media {
        display: flex;
        flex-direction: column;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .frame {
        position: relative;
        aspect-ratio: 4 / 3;
        background: var(--fw-panel-2, #efeeea);
        overflow: hidden;
        container-type: size;
      }
      .sheet {
        position: absolute;
        inset: 14% 16% 0;
        background: var(--fw-panel, #fff);
        border-radius: 6px 6px 0 0;
        box-shadow: 0 6px 18px rgb(19 20 22 / 0.12);
        padding: 8cqw 7cqw;
        display: flex;
        flex-direction: column;
        gap: 4cqw;
      }
      .sheet b {
        height: 5cqw;
        width: 40%;
        background: var(--fw-ink, #131416);
        border-radius: 2px;
      }
      .sheet i {
        height: 3cqw;
        background: var(--fw-track, #e6e5e0);
        border-radius: 2px;
      }
      .k-Film {
        background: var(--fw-ink, #131416);
      }
      .play {
        position: absolute;
        left: 50%;
        top: 46%;
        width: 16cqw;
        height: 16cqw;
        transform: translate(-50%, -50%);
        border-radius: 50%;
        background: var(--fw-panel, #fff);
        clip-path: polygon(38% 28%, 38% 72%, 74% 50%);
      }
      .bar {
        position: absolute;
        left: 6%;
        right: 6%;
        bottom: 8%;
        height: 3px;
        background: rgb(255 255 255 / 0.3);
      }
      .bar i {
        position: absolute;
        top: -3px;
        width: 2px;
        height: 9px;
        background: var(--fw-accent, #131416);
      }
      .screen {
        position: absolute;
        inset: 10% 34% 22% 6%;
        background: var(--fw-panel, #fff);
        border-radius: 4px;
      }
      .person {
        position: absolute;
        right: 8%;
        bottom: 0;
        width: 24%;
        height: 58%;
        background: var(--fw-ink, #131416);
        border-radius: 50% 50% 0 0;
      }
      .cap {
        position: absolute;
        left: 6%;
        right: 6%;
        bottom: 6%;
        padding: 2px 6px;
        background: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
        font: 600 10px var(--fw-sans, sans-serif);
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .meta {
        display: flex;
        flex-direction: column;
        gap: 3px;
        padding: 12px 14px 14px;
      }
      .eyebrow {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .best {
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
    </style>
  </template>
}

export class MediaAsset extends CardDef {
  static displayName = 'Media';
  @field title = contains(StringField);
  @field kind = contains(MediaKindField);
  @field status = contains(MediaStatusField);
  /** Pixel size or the render spec, e.g. 1080×1350 PNG. */
  @field spec = contains(StringField);
  /** How it is made, e.g. the capture URL pattern or film-render command. */
  @field recipe = contains(StringField);
  @field bestFor = contains(StringField);
  @field caption = contains(StringField);
  @field sourceStart = contains(StringField);
  @field sourceEnd = contains(StringField);
  @field shots = containsMany(Shot);
  /** Where a rendered file lives, when it is outside the realm. */
  @field externalUrl = contains(UrlField);
  @field renderedAt = contains(DateTimeField);
  /** Who asked for the render, and when: the render queue an agent works from. */
  @field renderRequestedBy = contains(StringField);
  @field renderRequestedAt = contains(DateTimeField);
  @field notes = contains(TextAreaField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: MediaAsset) {
      return this.title ?? 'Media';
    },
  });

  /** A person asks for a render (Render the film / Capture now). An agent renders it, then markReady. */
  @operation static queueRender = {
    base: 'transform',
    params: { at: StringField },
    input: NOW_ISO,
    transformations: bxl`
      assert(.status != "Retired"; "This asset is retired.");
      assert(.status != "Rendering"; "Already queued for render.");
      .status = "Rendering";
      .renderRequestedBy = actor();
      .renderRequestedAt = params("at");
    `,
  } satisfies OperationDeclaration;

  /** `url` is where the rendered file lives, when it is outside the realm; null keeps what is there. */
  @operation static markReady = {
    base: 'transform',
    params: { url: StringField, at: StringField },
    input: NOW_ISO,
    transformations: bxl`
      .status = "Ready";
      .externalUrl = (params("url") // .externalUrl);
      .renderedAt = params("at");
    `,
  } satisfies OperationDeclaration;

  static embedded = MediaEmbedded;
  static fitted = MediaEmbedded;
  static isolated = MediaEmbedded;
}

export { FormatEmbedded, MediaEmbedded };
