// Flywheel research: what agents bring back from X, and what Claude makes of it.
//
//   ResearchRequest  Claude (or a person) asks; Grok claims, fetches read-only, and delivers.
//   PostSample       One real post with its numbers and its author's usual (median) views.
//   Conversation     A thread of the zeitgeist on one horizon, with the posts that evidence it.
//   Interpretation   Claude's read of a delivery. Grok never interprets.
//
// Every state change is a card operation, so the app's buttons and an agent's CLI call take the
// same path and get the same checks. The data contract agents write to is AGENTS.md.
import {
  CardDef,
  FieldDef,
  Component,
  field,
  contains,
  containsMany,
  linksTo,
  linksToMany,
  getComponent,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import TextAreaField from '@cardstack/base/text-area';
import MarkdownField from '@cardstack/base/markdown';
import DateTimeField from '@cardstack/base/datetime';
import UrlField from '@cardstack/base/url';
import {
  operation,
  operations,
  params,
  actor,
  instance,
  card,
  linkTo,
  bxl,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import { tracked } from '@glimmer/tracking';
import { Input } from '@cardstack/pretui/components/input';
import { NativeSelect } from '@cardstack/pretui/components/native-select';
import { Textarea } from '@cardstack/pretui/components/textarea';
import { on } from '@ember/modifier';
import { fn, get } from '@ember/helper';
import { htmlSafe, type SafeString } from '@ember/template';
import type { TemplateOnlyComponent } from '@ember/component/template-only';
import { eq } from '@cardstack/boxel-ui/helpers';
import { Button } from '@cardstack/pretui/components/button';
import { StatusChip } from '@cardstack/pretui/components/status-chip';
import { Callout } from '@cardstack/pretui/components/callout';
import { motion } from 'glimmer-motion';
import { LanePlot } from './kit/lane-plot';
import { LiftMeter } from './kit/lift-meter';
import { signalsFor, verdictFor } from './kit/engagement';
import { SignalChip } from './kit/signal-chip';
import {
  researchPost,
  conversation as conversationSignal,
  read as readSignal,
  engager as engagerSignal,
  type Signal,
} from './kit/signal';
import {
  RequestKindField,
  RequestStatusField,
  PriorityField,
  ConfidenceField,
  MediaTypeField,
  TriageField,
  AssessmentField,
  HorizonField,
  StageField,
  MomentumField,
  ConversationKindField,
  HORIZON_LABEL,
  STAGES,
  compact,
  liftOf,
  liftText,
  shortDate,
  dayTime,
  ago,
  untilText,
  timeOnly,
  initials,
} from './shared';

function htmlSafeStyle(s: string) {
  return htmlSafe(s);
}

// Views on the lift meter's log axis: 100 views at the left edge, about 3M at the right.
function viewPos(v: number | null | undefined) {
  if (!v || v <= 0) return 0;
  return Math.max(0, Math.min(100, ((Math.log10(v) - 2) / 4.5) * 100));
}
const toTime = (d: unknown) => (d ? new Date(d as any).getTime() : NaN);

// The research mark: a telescope, drawn once and shared by every research card.
const ScopeIcon: TemplateOnlyComponent<{ Args: {} }> = <template>
  <svg
    class='scope'
    width='12'
    height='12'
    viewBox='0 0 24 24'
    fill='none'
    stroke-width='2'
    stroke-linecap='round'
    stroke-linejoin='round'
    aria-hidden='true'
  >
    <path
      d='m10.065 12.493-6.18 1.318a.934.934 0 0 1-1.108-.702l-.537-2.15a1.07 1.07 0 0 1 .691-1.265l13.504-4.44M13.56 11.747l4.332-.924M16 21l-3.105-6.21'
    />
    <path
      d='M16.485 5.94a2 2 0 0 1 1.455-2.425l1.09-.272a1 1 0 0 1 1.212.727l1.515 6.06a1 1 0 0 1-.727 1.213l-1.09.272a2 2 0 0 1-2.425-1.455zM6.158 8.633l1.114 4.456M8 21l3.105-6.21'
    />
    <circle cx='12' cy='13' r='2' />
  </svg>
  <style scoped>
    .scope {
      flex: none;
      stroke: currentColor;
    }
  </style>
</template>;

// ════════════════════════════════════════════════════════════════════════════
// PostSample
// ════════════════════════════════════════════════════════════════════════════

class SampleBase extends Component<typeof PostSample> {
  get m() {
    return this.args.model;
  }
  get lift() {
    return liftOf(this.m.impressions, this.m.authorMedianViews);
  }
  get liftText() {
    return liftText(this.lift);
  }
  get views() {
    return compact(this.m.impressions);
  }
  get when() {
    return shortDate(this.m.postedAt);
  }
  get handle() {
    return this.m.authorHandle ? `@${this.m.authorHandle}` : '@—';
  }
  get initials() {
    return initials(this.m.authorName ?? this.m.authorHandle);
  }
  get stats() {
    let m = this.m;
    return [
      { k: 'views', v: compact(m.impressions) },
      { k: 'likes', v: compact(m.likes) },
      { k: 'replies', v: compact(m.replies) },
      { k: 'reposts', v: compact(m.reposts) },
      { k: 'saves', v: compact(m.bookmarks) },
    ];
  }
  get triage() {
    return this.m.triage || 'New';
  }
  /** Our own posts are rated on Performance against the account's median, not here. */
  get isOurs() {
    return this.m.captureLabel === 'owned';
  }
  get signal(): Signal {
    return researchPost(this.m);
  }
  get isNew() {
    return this.triage === 'New';
  }
  get followers() {
    return compact(this.m.authorFollowers);
  }
  get followersText() {
    return this.m.authorFollowers != null
      ? `${this.m.authorFollowers.toLocaleString('en-US')} followers`
      : 'followers not captured';
  }
  get media() {
    return this.m.mediaType && this.m.mediaType !== 'none'
      ? this.m.mediaType
      : null;
  }
  // The headline number: lift over the author's usual views, or the raw views when no baseline.
  get num() {
    return this.lift ? this.liftText : this.views;
  }
  get cap() {
    return this.lift ? '× their median' : 'views';
  }
  get numCap() {
    return this.lift
      ? 'lift over their median'
      : 'views · no baseline captured';
  }
  get by() {
    let label =
      this.m.captureLabel || (this.m.request ? 'Grok' : 'curated set');
    return `captured by ${label}`;
  }
  get baseK() {
    return this.m.authorMedianViews
      ? `median ${compact(this.m.authorMedianViews)}`
      : '';
  }
  get thisK() {
    return this.m.authorMedianViews ? `this ${this.views}` : this.views;
  }
  get meter() {
    let b = viewPos(this.m.authorMedianViews),
      t = viewPos(this.m.impressions);
    let hasBase = !!this.m.authorMedianViews;
    return {
      hasBase,
      span: htmlSafe(
        hasBase
          ? `left:${Math.min(b, t).toFixed(1)}%;width:${Math.abs(t - b).toFixed(1)}%`
          : 'display:none',
      ),
      base: htmlSafe(hasBase ? `left:${b.toFixed(1)}%` : 'display:none'),
      dot: htmlSafe(`left:${t.toFixed(1)}%`),
      baseLab: htmlSafe(`left:${b.toFixed(1)}%`),
      thisLab: htmlSafe(`left:${t.toFixed(1)}%`),
    };
  }
}

// The post's lift on a log line: hollow ring at their usual, solid dot at this post.
interface MeterSpec {
  hasBase: boolean;
  span: SafeString;
  base: SafeString;
  dot: SafeString;
}
const SampleMeter: TemplateOnlyComponent<{
  Args: { meter: MeterSpec; baseK: string; thisK: string };
}> = <template>
  <div
    class='meter'
    role='img'
    aria-label='{{@thisK}} against {{if @baseK @baseK "no baseline"}}'
  >
    <span class='axis'></span>
    <span class='span' style={{@meter.span}}></span>
    <span class='base' style={{@meter.base}}></span>
    <span class='dot' style={{@meter.dot}}></span>
  </div>
  <style scoped>
    .meter {
      position: relative;
      height: 14px;
      flex: none;
    }
    .axis {
      position: absolute;
      left: 0;
      right: 0;
      top: 50%;
      height: 1px;
      background: var(--fw-line-strong, #c9c8c1);
    }
    .span {
      position: absolute;
      top: 50%;
      height: 2px;
      margin-top: -1px;
      background: var(--fw-ink, #131416);
    }
    .base,
    .dot {
      position: absolute;
      top: 50%;
      border-radius: 50%;
      box-sizing: border-box;
    }
    .base {
      width: 9px;
      height: 9px;
      margin: -4.5px 0 0 -4.5px;
      border: 1.5px solid var(--fw-ink, #131416);
      background: var(--fw-panel, #fff);
    }
    .dot {
      width: 11px;
      height: 11px;
      margin: -5.5px 0 0 -5.5px;
      background: var(--fw-ink, #131416);
    }
  </style>
</template>;

class SampleEmbedded extends SampleBase {
  <template>
    <article class='spec {{if this.isNew "is-new"}}'>
      <div class='said'>
        <blockquote class='text'>{{@model.text}}</blockquote>
        <span class='by'>{{this.handle}}
          ·
          {{this.followersText}}
          ·
          {{this.views}}
          views{{#if this.isNew}} · <b class='new'>new</b>{{/if}}</span>
      </div>
      <div class='lift'>
        <span class='num'>{{this.num}}</span>
        <span class='cap'>{{this.cap}}</span>
        <SampleMeter
          @meter={{this.meter}}
          @baseK={{this.baseK}}
          @thisK={{this.thisK}}
        />
        {{#unless this.isOurs}}<span class='sig'><SignalChip
              @signal={{this.signal}}
            /></span>{{/unless}}
      </div>
    </article>
    <style scoped>
      .sig {
        margin-top: 6px;
      }
      .spec {
        container-type: inline-size;
        display: flex;
        flex-wrap: wrap;
        gap: 12px 18px;
        align-items: flex-start;
        padding: 14px 18px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .said {
        flex: 999 1 220px;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 4px;
      }
      .text {
        margin: 0;
        padding-left: 14px;
        position: relative;
        font-size: 14px;
        line-height: 1.45;
        white-space: pre-line;
        display: -webkit-box;
        -webkit-line-clamp: 5;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .text::before {
        content: '“';
        position: absolute;
        left: -2px;
        top: -6px;
        font: 600 26px var(--fw-display, serif);
        color: var(--fw-line-strong, #c9c8c1);
      }
      .by {
        padding-left: 14px;
        font: 10px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .new {
        font-weight: 600;
        text-transform: uppercase;
        color: var(--fw-ink, #131416);
      }
      .lift {
        flex: 1 0 120px;
        max-width: 160px;
        display: flex;
        flex-direction: column;
        gap: 3px;
      }
      .num {
        font: 500 26px/1 var(--fw-display, sans-serif);
        letter-spacing: -0.04em;
      }
      .cap {
        font: 8px var(--fw-mono, monospace);
        letter-spacing: 0.04em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
    </style>
  </template>
}

// One template for every fitted size: badge (≈150×40), strip (≈300×64), tile (≈180×180) and card
// (≈360×240). Container queries decide which parts show.
class SampleFitted extends SampleBase {
  <template>
    <div class='fit'>
      <span class='kicker'><ScopeIcon />Post sample ·
        {{this.by}}{{#unless this.isOurs}}<span class='kchip'><SignalChip
              @signal={{this.signal}}
            /></span>{{/unless}}</span>
      {{#unless this.isOurs}}<span class='sdot'><SignalChip
            @signal={{this.signal}}
            @size='dot'
          /></span>{{/unless}}
      <div class='num'><b>{{this.num}}</b><span
          class='cap'
        >{{this.cap}}</span><span class='cap long'>{{this.numCap}}</span></div>
      <div class='meter-wrap'>
        <SampleMeter
          @meter={{this.meter}}
          @baseK={{this.baseK}}
          @thisK={{this.thisK}}
        />
        <div class='labs' aria-hidden='true'>
          {{#if this.meter.hasBase}}<span
              class='bl'
              style={{this.meter.baseLab}}
            >{{this.baseK}}</span>{{/if}}
          <span class='tl' style={{this.meter.thisLab}}>{{this.thisK}}</span>
        </div>
      </div>
      <div class='said'>
        <span class='text'>{{@model.text}}</span>
        <span class='handle'>{{this.handle}}<span class='fol'>
            ·
            {{this.followersText}}</span></span>
      </div>
    </div>
    <style scoped>
      .sdot {
        position: absolute;
        top: 10px;
        right: 10px;
        line-height: 0;
      }
      .kchip {
        margin-left: auto;
      }
      .fit {
        position: relative;
        width: 100%;
        height: 100%;
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 14px;
        overflow: hidden;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .kicker {
        display: none;
        align-items: center;
        gap: 6px;
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
        white-space: nowrap;
        overflow: hidden;
      }
      .num {
        display: flex;
        flex-direction: column;
        line-height: 1;
        flex: none;
      }
      .num b {
        font: 500 36px/1 var(--fw-display, sans-serif);
        letter-spacing: -0.05em;
      }
      .cap {
        margin-top: 4px;
        font: 9px var(--fw-mono, monospace);
        letter-spacing: 0.04em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
        white-space: nowrap;
      }
      .cap.long,
      .labs {
        display: none;
      }
      .labs {
        position: relative;
        height: 14px;
        font: 9px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .labs span {
        position: absolute;
        white-space: nowrap;
        transform: translateX(-50%);
      }
      .labs .tl {
        transform: translateX(-70%);
        color: var(--fw-ink, #131416);
        font-weight: 600;
      }
      .said {
        margin-top: auto;
        display: flex;
        flex-direction: column;
        gap: 4px;
        min-width: 0;
      }
      .text {
        position: relative;
        padding-left: 12px;
        font-size: 12px;
        line-height: 1.3;
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .text::before {
        content: '“';
        position: absolute;
        left: -1px;
        top: -4px;
        font: 600 18px var(--fw-display, serif);
        color: var(--fw-line-strong, #c9c8c1);
      }
      .handle {
        font: 9px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .fol {
        display: none;
      }
      /* card */
      @container fitted-card (min-width: 300px) and (min-height: 210px) {
        .sdot {
          display: none;
        }
        .fit {
          padding: 16px 18px;
          gap: 10px;
        }
        .kicker {
          display: flex;
        }
        .num {
          flex-direction: row;
          align-items: flex-end;
          gap: 12px;
        }
        .num b {
          font-size: 44px;
          line-height: 0.9;
        }
        .cap {
          display: none;
        }
        .cap.long {
          display: block;
          padding-bottom: 2px;
        }
        .labs {
          display: block;
        }
        .text {
          font-size: 13px;
          line-height: 1.35;
        }
        .handle {
          font-size: 10px;
        }
        .fol {
          display: inline;
        }
      }
      /* strip */
      @container fitted-card (height < 110px) {
        .fit {
          flex-direction: row;
          align-items: center;
          gap: 12px;
          padding: 0 14px 0 12px;
        }
        .num {
          width: 66px;
        }
        .num b {
          font-size: 20px;
          letter-spacing: -0.04em;
        }
        .cap {
          margin-top: 2px;
          font-size: 8px;
        }
        .meter-wrap {
          display: none;
        }
        .said {
          margin-top: 0;
          flex: 1;
          gap: 2px;
        }
      }
      /* badge */
      @container fitted-card (height < 56px) {
        .fit {
          gap: 8px;
          padding: 0 10px;
        }
        .num {
          width: auto;
        }
        .num b {
          font-size: 14px;
          letter-spacing: -0.03em;
        }
        .num .cap {
          display: none;
        }
        .said {
          flex-direction: column-reverse;
        }
        .text {
          display: none;
        }
        .handle {
          font: 600 11px var(--fw-sans, sans-serif);
          color: var(--fw-ink, #131416);
        }
      }
    </style>
  </template>
}

class SampleIsolated extends SampleBase {
  @tracked busy = false;
  @tracked error = '';
  get parts() {
    return this.m.threadParts ?? [];
  }
  get facts() {
    let m = this.m;
    return [
      ['Posted', dayTime(m.postedAt)],
      [
        'Captured',
        `${dayTime(m.capturedAt)}${m.captureLabel ? ` · ${m.captureLabel}` : ''}`,
      ],
      ['Followers', compact(m.authorFollowers)],
      [
        'Their usual',
        m.authorMedianViews
          ? `${compact(m.authorMedianViews)} views (median of ${m.authorBaselineN ?? '?'})`
          : 'not measured',
      ],
      ['Media', m.mediaType ?? '—'],
      [
        'Shape',
        [m.isThread && 'thread', m.isQuote && 'quote', m.isReply && 'reply']
          .filter(Boolean)
          .join(', ') || 'single post',
      ],
      ['Paid label', m.labeledPaid ? 'yes' : 'no'],
      ['Found by', m.matchedQuery ?? '—'],
      ['Source', m.sourceApi ?? '—'],
    ];
  }
  setTriage = async (name: 'keep' | 'ignore') => {
    this.busy = true;
    this.error = '';
    try {
      await (operations(this.args.model) as any)[name]({ note: '' });
    } catch (e: any) {
      this.error = e?.message ?? String(e);
    } finally {
      this.busy = false;
    }
  };
  <template>
    <article class='post'>
      <header class='who'>
        <span class='av' aria-hidden='true'>{{this.initials}}</span>
        <span class='names'>
          <b>{{if @model.authorName @model.authorName this.handle}}</b>
          <span>{{this.handle}} · {{this.followers}} followers</span>
        </span>
        <StatusChip @value={{this.triage}} />
      </header>

      <blockquote class='text'>{{@model.text}}</blockquote>
      {{#each this.parts as |p|}}<blockquote
          class='text part'
        >{{p}}</blockquote>{{/each}}

      <section class='lift-block' aria-label='Views against their usual'>
        <div class='big'>
          <span class='n'>{{if this.lift this.liftText this.views}}</span>
          <span class='cap'>{{if
              this.lift
              'their usual views'
              'views, no baseline'
            }}</span>
          {{#unless this.isOurs}}<span class='isig'><SignalChip
                @signal={{this.signal}}
                @show='why'
              /></span>{{/unless}}
        </div>
        <LiftMeter
          @value={{@model.impressions}}
          @baseline={{@model.authorMedianViews}}
        />
      </section>

      <div class='nums'>
        {{#each this.stats as |s|}}<div><b>{{s.v}}</b><span
            >{{s.k}}</span></div>{{/each}}
      </div>

      <dl class='facts'>
        {{#each this.facts as |f|}}<div><dt>{{get f 0}}</dt><dd>{{get
                f
                1
              }}</dd></div>{{/each}}
      </dl>

      {{#if @model.note}}<p class='note'><b>Why it’s here.</b>
          {{@model.note}}</p>{{/if}}

      <footer class='actions'>
        {{#if @model.postUrl}}<a
            class='ext'
            href={{@model.postUrl}}
            target='_blank'
            rel='noopener noreferrer'
          >Open on X ↗</a>{{/if}}
        <span class='grow'></span>
        <Button
          @size='s'
          @appearance='outlined'
          @busy={{this.busy}}
          {{on 'click' (fn this.setTriage 'ignore')}}
        >Ignore</Button>
        <Button
          @size='s'
          @appearance='accent'
          @busy={{this.busy}}
          {{on 'click' (fn this.setTriage 'keep')}}
        >Keep as evidence</Button>
      </footer>
      {{#if this.error}}<Callout @tone='danger'>{{this.error}}</Callout>{{/if}}
      {{#if @model.request}}
        <section class='from'>
          <span class='eyebrow'>Delivered for</span>
          <@fields.request @format='embedded' />
        </section>
      {{/if}}
    </article>
    <style scoped>
      .isig {
        margin-top: 8px;
      }
      .post {
        max-width: 720px;
        margin: 0 auto;
        padding: 28px 28px 36px;
        display: flex;
        flex-direction: column;
        gap: 18px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .who {
        display: flex;
        align-items: center;
        gap: 12px;
      }
      .av {
        width: 44px;
        height: 44px;
        border-radius: 50%;
        display: grid;
        place-items: center;
        background: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
        font: 600 14px var(--fw-sans, sans-serif);
      }
      .names {
        display: flex;
        flex-direction: column;
        flex: 1;
        min-width: 0;
      }
      .names b {
        font-size: 16px;
      }
      .names span {
        font: 12px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .text {
        margin: 0;
        padding-left: 22px;
        position: relative;
        font-size: 18px;
        line-height: 1.5;
        white-space: pre-line;
        text-wrap: pretty;
      }
      .text::before {
        content: '“';
        position: absolute;
        left: -4px;
        top: -12px;
        font: 600 44px var(--fw-display, serif);
        color: var(--fw-line-strong, #c9c8c1);
      }
      .text.part {
        font-size: 16px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .text.part::before {
        content: '↳';
        font-size: 18px;
        top: 0;
        left: 0;
      }
      .lift-block {
        display: grid;
        grid-template-columns: auto minmax(0, 1fr);
        gap: 20px;
        align-items: center;
        padding: 16px 18px;
        border-radius: 12px;
        background: var(--fw-sunk, #fafaf8);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .big {
        display: flex;
        flex-direction: column;
      }
      .big .n {
        font: 600 40px/1 var(--fw-display, sans-serif);
        letter-spacing: -0.04em;
      }
      .big .cap {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .nums {
        display: grid;
        grid-template-columns: repeat(5, minmax(0, 1fr));
        border-top: 1px solid var(--fw-ink, #131416);
      }
      .nums div {
        display: flex;
        flex-direction: column;
        padding: 10px 0;
      }
      .nums b {
        font: 500 18px var(--fw-display, sans-serif);
      }
      .nums span {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .facts {
        margin: 0;
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(200px, 1fr));
        gap: 10px 20px;
      }
      .facts div {
        display: flex;
        flex-direction: column;
        gap: 2px;
        min-width: 0;
      }
      dt {
        font: 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      dd {
        margin: 0;
        font-size: 13px;
        overflow-wrap: anywhere;
      }
      .note {
        margin: 0;
        font-size: 14px;
        padding: 12px 14px;
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
        border-radius: 10px;
      }
      .actions {
        display: flex;
        flex-wrap: wrap;
        gap: 8px;
        align-items: center;
      }
      .grow {
        flex: 1;
      }
      .ext {
        color: var(--fw-ink, #131416);
        font-weight: 500;
        font-size: 14px;
      }
      .from {
        display: flex;
        flex-direction: column;
        gap: 8px;
      }
      .eyebrow {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
    </style>
  </template>
}

export class PostSample extends CardDef {
  static displayName = 'Post sample';
  static prefersWideFormat = false;

  // The XPostSample contract, unchanged, so a Grok delivery written for the X planner fits here.
  @field postUrl = contains(UrlField);
  @field postId = contains(StringField);
  @field authorHandle = contains(StringField);
  @field authorName = contains(StringField);
  @field authorFollowers = contains(NumberField);
  /** Median views over the author's last N original posts: the baseline for lift. */
  @field authorMedianViews = contains(NumberField);
  @field authorBaselineN = contains(NumberField);
  @field postedAt = contains(DateTimeField);
  @field capturedAt = contains(DateTimeField);
  @field text = contains(TextAreaField);
  @field threadParts = containsMany(TextAreaField);
  @field mediaType = contains(MediaTypeField);
  @field isThread = contains(BooleanField);
  @field isQuote = contains(BooleanField);
  @field isReply = contains(BooleanField);
  @field quotedPostUrl = contains(UrlField);
  @field labeledPaid = contains(BooleanField);
  @field language = contains(StringField);
  @field impressions = contains(NumberField);
  @field likes = contains(NumberField);
  @field replies = contains(NumberField);
  @field reposts = contains(NumberField);
  @field quotes = contains(NumberField);
  @field bookmarks = contains(NumberField);
  @field outboundLinks = containsMany(UrlField);
  @field matchedQuery = contains(StringField);
  @field captureLabel = contains(StringField);
  @field sourceApi = contains(StringField);

  // Flywheel additions.
  @field request = linksTo(() => ResearchRequest);
  /** New until a person or Claude keeps it as evidence or ignores it. */
  @field triage = contains(TriageField);
  /** One line from Claude: why this post matters. Never written by Grok. */
  @field note = contains(StringField);
  /** Later metric readings of this post (Metric capture requests), oldest first. */
  @field readings = linksToMany(() => PostReading, {
    query: {
      filter: { eq: { 'post.id': '$this.id' } },
      sort: [{ by: 'capturedAt', direction: 'asc' }],
      page: { size: 50 },
    },
  });

  @field lift = contains(NumberField, {
    computeVia: function (this: PostSample) {
      return liftOf(this.impressions, this.authorMedianViews);
    },
  });
  @field cardTitle = contains(StringField, {
    computeVia: function (this: PostSample) {
      let t = String(this.text ?? '')
        .replace(/\s+/g, ' ')
        .trim();
      return `@${this.authorHandle ?? '?'}: ${t.length > 60 ? `${t.slice(0, 57)}…` : t}`;
    },
  });

  @operation static keep = {
    base: 'transform',
    params: { note: StringField },
    transformations: bxl`
      .triage = "Kept";
      .note = params("note");
    `,
  } satisfies OperationDeclaration;

  @operation static ignore = {
    base: 'transform',
    params: { note: StringField },
    transformations: bxl`
      .triage = "Ignored";
      .note = params("note");
    `,
  } satisfies OperationDeclaration;

  static embedded = SampleEmbedded;
  static fitted = SampleFitted;
  static isolated = SampleIsolated;
}

// ════════════════════════════════════════════════════════════════════════════
// Conversation (zeitgeist)
// ════════════════════════════════════════════════════════════════════════════

export class Revision extends FieldDef {
  static displayName = 'Revision';
  @field at = contains(DateTimeField);
  @field rank = contains(NumberField);
  @field stage = contains(StageField);
  @field note = contains(StringField);
}

class ConversationBase extends Component<typeof Conversation> {
  cmp = (c: CardDef) => getComponent(c);
  get m() {
    return this.args.model;
  }
  get posts(): PostSample[] {
    return ((this.m.evidence ?? []) as PostSample[]).filter(Boolean);
  }
  get n() {
    return this.posts.length;
  }
  get horizon() {
    return HORIZON_LABEL[this.m.horizon ?? ''] ?? this.m.horizon ?? '';
  }
  get window() {
    return this.horizon.toLowerCase();
  }
  get stage() {
    return this.m.stage ?? 'Watch';
  }
  get signal(): Signal {
    return conversationSignal({
      stage: this.m.stage,
      rank: this.m.rank,
      evidenceCount: this.n,
    });
  }
  get isFading() {
    return this.stage === 'Fading' || this.stage === 'Gone';
  }
  get due() {
    return this.m.batchDeadline ? untilText(this.m.batchDeadline) : null;
  }
  get batchLine() {
    if (!this.m.batchDeadline)
      return this.m.rank && this.m.rank <= 3
        ? 'In the top 3: gets a batch'
        : 'Watching, no batch';
    return `Batch due ${shortDate(this.m.batchDeadline)} · ${this.due}`;
  }
  get top() {
    return [...this.posts]
      .filter((p) => p.lift)
      .sort((a, b) => (b.lift ?? 0) - (a.lift ?? 0))
      .slice(0, 2);
  }
  get topPost() {
    return this.top[0] ?? null;
  }
  get topLine() {
    let p = this.topPost;
    return p ? `@${p.authorHandle} ${liftText(p.lift)}` : '';
  }
  get peakViews() {
    return compact(Math.max(0, ...this.posts.map((p) => p.impressions ?? 0)));
  }
  // The dot plot every format draws: posts across the conversation's window (first post or first
  // seen, to the batch deadline or today), views on a log axis, size by lift. Today is a rule; the
  // batch deadline a dashed rule.
  get plot() {
    let now = Date.now();
    let ts = this.posts
      .map((p) => toTime(p.postedAt))
      .filter((t) => !Number.isNaN(t));
    let seen = toTime(this.m.firstSeen);
    let due = toTime(this.m.batchDeadline);
    let lo = Math.min(
      ...ts,
      Number.isNaN(seen) ? Infinity : seen,
      now - 7 * 864e5,
    );
    let hi = Math.max(...ts, Number.isNaN(due) ? -Infinity : due, now) + 864e5;
    let x = (t: number) => (((t - lo) / (hi - lo)) * 100).toFixed(1);
    let y = (v: number) =>
      Math.max(
        4,
        Math.min(96, ((Math.log10(Math.max(v, 1000)) - 3) / 3.6) * 100),
      ).toFixed(1);
    let dots = this.posts
      .filter((p) => p.postedAt)
      .map((p) => {
        let k = p.lift ? 0.85 + 0.45 * Math.log10(Math.max(1, p.lift)) : 1;
        let big = (p.lift ?? 0) >= 100;
        return {
          key: p.id,
          style: htmlSafe(
            `left:${x(toTime(p.postedAt))}%;bottom:${y(p.impressions ?? 1000)}%;width:calc(var(--ds) * ${k.toFixed(2)});height:calc(var(--ds) * ${k.toFixed(2)});opacity:${big ? 1 : 0.78}`,
          ),
        };
      });
    return {
      dots,
      today: htmlSafe(`left:${x(now)}%`),
      due: htmlSafe(Number.isNaN(due) ? 'display:none' : `left:${x(due)}%`),
      todayLab: htmlSafe(`left:${x(now)}%`),
      start: shortDate(new Date(lo)),
      end: shortDate(new Date(hi - 864e5)),
    };
  }
}

const ConversationDots: TemplateOnlyComponent<{
  Args: {
    plot: {
      dots: { key: string; style: SafeString }[];
      today: SafeString;
      due: SafeString;
    };
  };
}> = <template>
  <div class='dots' aria-hidden='true'>
    <span class='today' style={{@plot.today}}></span>
    <span class='due' style={{@plot.due}}></span>
    {{#each @plot.dots key='key' as |d|}}<span
        class='d'
        style={{d.style}}
      ></span>{{/each}}
  </div>
  <style scoped>
    .dots {
      position: relative;
      height: 100%;
      min-height: 10px;
    }
    .today {
      position: absolute;
      top: 0;
      bottom: 0;
      border-left: 1px solid var(--fw-line-strong, #c9c8c1);
    }
    .due {
      position: absolute;
      top: 0;
      bottom: 0;
      border-left: 1.5px dashed var(--fw-ink, #131416);
    }
    .d {
      position: absolute;
      transform: translate(-50%, 50%);
      border-radius: 50%;
      background: var(--fw-ink, #131416);
      box-shadow: 0 0 0 1.5px var(--fw-panel, #fff);
    }
  </style>
</template>;

class ConversationEmbedded extends ConversationBase {
  <template>
    <article class='conv {{if this.isFading "is-fading"}}'>
      <div class='mini'>
        <div class='mini-head'><span>{{this.stage}}</span><span>{{this.n}}
            posts</span></div>
        <div class='mini-plot'><ConversationDots @plot={{this.plot}} /></div>
      </div>
      <div class='body'>
        <span class='eyebrow'>Zeitgeist ·
          {{this.window}}{{#if @model.rank}} · #{{@model.rank}}{{/if}}</span>
        <h3>{{@model.name}}</h3>
        {{#if @model.ourAngle}}<p class='angle'>{{@model.ourAngle}}</p>{{/if}}
        <div class='foot'>
          <SignalChip @signal={{this.signal}} />
          <span>{{this.batchLine}}</span>
          {{#if this.topPost}}<span class='atom'>{{this.topLine}}</span>{{/if}}
        </div>
      </div>
    </article>
    <style scoped>
      .conv {
        display: flex;
        flex-wrap: wrap;
        gap: 12px 16px;
        align-items: stretch;
        padding: 14px 18px 14px 14px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .conv.is-fading {
        opacity: 0.72;
      }
      .mini {
        flex: 1 1 150px;
        max-width: 100%;
        box-sizing: border-box;
        padding: 8px 8px 4px;
        border-radius: 12px;
        background: var(--fw-sunk, #fafaf8);
        display: flex;
        flex-direction: column;
        gap: 4px;
      }
      .mini-head {
        display: flex;
        justify-content: space-between;
        font: 600 9px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .mini-plot {
        height: 64px;
        --ds: 5px;
      }
      .body {
        flex: 999 1 200px;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 5px;
      }
      .eyebrow {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      h3 {
        margin: 0;
        font-size: 16px;
        font-weight: 600;
        line-height: 1.25;
      }
      .angle {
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
        flex-wrap: wrap;
        align-items: center;
        gap: 6px 8px;
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .atom {
        padding: 1px 8px;
        border-radius: 4px;
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
        background: var(--fw-sunk, #fafaf8);
        font: 600 11px var(--fw-mono, monospace);
        color: var(--fw-ink, #131416);
        white-space: nowrap;
      }
    </style>
  </template>
}

// Badge (pill), strip (pill), tile (rounded square) and card. A conversation is the one round
// shape in Flywheel: it is a thing people are saying, not a thing we made.
class ConversationFitted extends ConversationBase {
  <template>
    <div class='fit {{if this.isFading "is-fading"}}'>
      <div class='head'><span class='st'><ScopeIcon />{{this.stage}}</span><span
          class='hr'
        ><span class='hdot'><SignalChip
              @signal={{this.signal}}
              @size='dot'
            /></span><span class='hchip'><SignalChip
              @signal={{this.signal}}
            /></span>{{this.n}}
          posts</span></div>
      <div class='plot'><ConversationDots @plot={{this.plot}} /></div>
      <div class='main'>
        <b class='name'>{{@model.name}}</b>
        <span class='meta'><SignalChip @signal={{this.signal}} @size='dot' />
          {{this.stage}}
          ·
          {{this.n}}
          sampled ·
          {{this.window}}</span>
      </div>
      <div class='axis' aria-hidden='true'><span>{{this.plot.start}}</span><span
          class='tl'
          style={{this.plot.todayLab}}
        >Today</span><span>{{this.plot.end}}</span></div>
      <span class='batch'>{{this.batchLine}}</span>
    </div>
    <style scoped>
      .hr {
        display: inline-flex;
        align-items: center;
        gap: 6px;
      }
      .hdot {
        line-height: 0;
      }
      .hchip {
        display: none;
      }
      .fit {
        width: 100%;
        height: 100%;
        display: grid;
        grid-template-areas: 'head' 'main' 'plot';
        grid-template-rows: auto minmax(0, 1fr) 58px;
        gap: 8px;
        padding: 14px;
        overflow: hidden;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
        --ds: 5px;
      }
      .fit.is-fading {
        opacity: 0.78;
      }
      .head {
        grid-area: head;
        display: flex;
        justify-content: space-between;
        align-items: center;
        font: 600 9px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .st {
        display: inline-flex;
        align-items: center;
        gap: 5px;
      }
      .plot {
        grid-area: plot;
        min-width: 0;
      }
      .main {
        grid-area: main;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 2px;
      }
      .name {
        font-size: 14px;
        font-weight: 600;
        line-height: 1.25;
        letter-spacing: -0.01em;
        display: -webkit-box;
        -webkit-line-clamp: 3;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .meta,
      .axis,
      .batch {
        display: none;
      }
      .meta {
        font: 10px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      /* card */
      @container fitted-card (min-width: 300px) and (min-height: 210px) {
        .hdot {
          display: none;
        }
        .hchip {
          display: inline;
        }
        .fit {
          grid-template-areas: 'head' 'main' 'plot' 'axis' 'batch';
          grid-template-rows: auto minmax(0, 1fr) 70px 12px auto;
          gap: 6px;
          padding: 16px 18px 14px;
          --ds: 6px;
        }
        .name {
          font-size: 18px;
          line-height: 1.2;
        }
        .axis {
          grid-area: axis;
          position: relative;
          display: flex;
          justify-content: space-between;
          border-top: 1px solid var(--fw-ink, #131416);
          font: 9px var(--fw-mono, monospace);
          letter-spacing: 0.04em;
          text-transform: uppercase;
          color: var(--fw-muted, #5f5d57);
        }
        .axis .tl {
          position: absolute;
          transform: translateX(-50%);
        }
        .batch {
          grid-area: batch;
          display: block;
          font-size: 12px;
          color: var(--fw-ink-2, #3e3d39);
          white-space: nowrap;
          overflow: hidden;
          text-overflow: ellipsis;
        }
      }
      /* strip */
      @container fitted-card (height < 110px) {
        .fit {
          grid-template-areas: 'plot main';
          grid-template-columns: 70px minmax(0, 1fr);
          grid-template-rows: 30px;
          align-content: center;
          align-items: center;
          gap: 12px;
          padding: 0 16px 0 14px;
          --ds: 4px;
        }
        .head {
          display: none;
        }
        .plot {
          height: 30px;
        }
        .name {
          font-size: 13px;
          -webkit-line-clamp: 1;
        }
        .meta {
          display: block;
        }
      }
      /* badge */
      @container fitted-card (height < 56px) {
        .fit {
          grid-template-columns: 34px minmax(0, 1fr);
          grid-template-rows: 18px;
          gap: 9px;
          padding: 0 12px 0 10px;
          --ds: 3px;
        }
        .plot {
          height: 18px;
        }
        .name {
          font-size: 12px;
        }
        .meta {
          font-size: 9px;
          letter-spacing: 0.06em;
          text-transform: uppercase;
        }
      }
    </style>
  </template>
}

class ConversationIsolated extends ConversationBase {
  @tracked selPost: string | null = null;
  @tracked stageDraft = '';
  @tracked rankDraft = '';
  get rankValue() {
    return this.rankDraft || String(this.m.rank ?? '');
  }
  get stageValue() {
    return this.stageDraft || this.stage;
  }
  @tracked noteDraft = '';
  @tracked busy = false;
  @tracked error = '';

  get lane() {
    return [
      {
        id: 'c',
        label: this.m.name ?? '',
        points: this.posts
          .filter((p) => p.postedAt)
          .map((p) => ({
            id: p.id,
            at: p.postedAt as any,
            value: p.impressions ?? null,
            weight: p.lift,
            detail: {
              title: `@${p.authorHandle} · ${shortDate(p.postedAt)}`,
              body: String(p.text ?? '').slice(0, 160),
              stats: [
                { k: 'views', v: compact(p.impressions) },
                { k: 'lift', v: p.lift ? liftText(p.lift) : '—' },
              ],
              foot: 'Click to find it below',
            },
          })),
        due: this.m.batchDeadline as any,
      },
    ];
  }
  get span() {
    let ts = this.posts
      .map((p) => (p.postedAt ? new Date(p.postedAt as any).getTime() : NaN))
      .filter((t) => !Number.isNaN(t));
    let now = Date.now();
    let lo = ts.length ? Math.min(...ts) : now - 30 * 864e5;
    let due = this.m.batchDeadline
      ? new Date(this.m.batchDeadline as any).getTime()
      : now;
    let hi = Math.max(now, due, ...ts) + 2 * 864e5;
    return {
      start: new Date(lo - 2 * 864e5),
      end: new Date(hi),
      now: new Date(now),
    };
  }
  get stages() {
    return STAGES;
  }
  get revisions() {
    return [...(this.m.revisions ?? [])].reverse();
  }
  get phrases() {
    return this.m.trackPhrases ?? [];
  }
  get sortedPosts() {
    return [...this.posts].sort((a, b) => (b.lift ?? 0) - (a.lift ?? 0));
  }
  pickPost = (_lane: string, id: string) => {
    this.selPost = this.selPost === id ? null : id;
  };
  isSel = (p: PostSample) => p.id === this.selPost;
  setStage = (e: Event) => {
    this.stageDraft = (e.target as HTMLSelectElement).value;
  };
  setRank = (e: Event) => {
    this.rankDraft = (e.target as HTMLInputElement).value;
  };
  setNote = (e: Event) => {
    this.noteDraft = (e.target as HTMLInputElement).value;
  };
  revise = async (e: Event) => {
    e.preventDefault();
    this.busy = true;
    this.error = '';
    let { rankDraft, stageDraft, noteDraft } = this;
    try {
      // Only what was changed here is sent: null leaves the realm's own value, which someone may
      // have moved since this card was opened.
      await (operations(this.args.model) as any).revise({
        rank: rankDraft ? Number(rankDraft) : null,
        stage: stageDraft || null,
        note: noteDraft,
      });
      // Sent, so back to following the card, unless it was edited again during the save.
      if (this.rankDraft === rankDraft) this.rankDraft = '';
      if (this.stageDraft === stageDraft) this.stageDraft = '';
      if (this.noteDraft === noteDraft) this.noteDraft = '';
    } catch (err: any) {
      this.error = err?.message ?? String(err);
    } finally {
      this.busy = false;
    }
  };

  <template>
    <article class='conv-page'>
      <header class='head'>
        <span class='rank'>{{if @model.rank @model.rank '·'}}</span>
        <div class='title'>
          <span class='eyebrow'>{{this.horizon}} · {{@model.kind}}</span>
          <h1>{{@model.name}}</h1>
          <div class='chips'>
            <StatusChip @value={{this.stage}} />
            <SignalChip @signal={{this.signal}} @show='why' />
            {{#if @model.momentum}}<span class='mom'>momentum
                {{@model.momentum}}</span>{{/if}}
            {{#if @model.volume}}<span
                class='mom'
              >{{@model.volume}}</span>{{/if}}
          </div>
        </div>
      </header>

      <section class='chart' aria-label='Posts in this conversation'>
        <LanePlot
          @lanes={{this.lane}}
          @start={{this.span.start}}
          @end={{this.span.end}}
          @now={{this.span.now}}
          @selectedPoint={{this.selPost}}
          @onSelectPoint={{this.pickPost}}
          @rowHeight={{180}}
          @bare={{true}}
          @label='Posts over time'
        />
        <p class='cap'>Every dot is a sampled post: when it went out, its views
          (log scale) and how far it beat its author’s usual (size). The dashed
          rule is our batch deadline.</p>
      </section>

      <div class='cols'>
        <section class='prose'>
          {{#if @model.summary}}<h2>What’s going on</h2><p
            >{{@model.summary}}</p>{{/if}}
          {{#if @model.ourAngle}}<h2>Our angle</h2><p
              class='angle'
            >{{@model.ourAngle}}</p>{{/if}}
          {{#if @model.whatWorks}}<h2>What works here</h2><p
            >{{@model.whatWorks}}</p>{{/if}}
          {{#if this.phrases.length}}
            <h2>Tracked phrases</h2>
            <div class='phrases'>{{#each this.phrases as |ph|}}<code
                >{{ph}}</code>{{/each}}</div>
          {{/if}}
          {{#if @model.batchNotes}}<h2>Batch</h2><p
            >{{@model.batchNotes}}</p>{{/if}}
          <dl class='dates'>
            <div><dt>First seen</dt><dd>{{shortDate
                  @model.firstSeen
                }}</dd></div>
            <div><dt>Review by</dt><dd>{{dayTime @model.reviewBy}}</dd></div>
            <div><dt>Batch due</dt><dd>{{dayTime
                  @model.batchDeadline
                }}</dd></div>
          </dl>
        </section>

        <aside class='side'>
          <form class='revise' {{on 'submit' this.revise}}>
            <span class='eyebrow'>Revise</span>
            <div class='row'>
              <label>Rank
                <Input
                  @type='number'
                  min='0'
                  max='9'
                  @value={{this.rankValue}}
                  data-test-revise-rank
                  {{on 'input' this.setRank}}
                /></label>
              <label>Stage
                <NativeSelect {{on 'change' this.setStage}}>
                  {{#each this.stages as |s|}}<option
                      value={{s}}
                      selected={{eq s this.stageValue}}
                    >{{s}}</option>{{/each}}
                </NativeSelect>
              </label>
            </div>
            <label class='wide'>Why
              <Input
                @type='text'
                @placeholder='Volume halved since the last sweep'
                @value={{this.noteDraft}}
                data-test-revise-note
                {{on 'input' this.setNote}}
              /></label>
            <Button
              @size='s'
              @appearance='accent'
              @busy={{this.busy}}
              type='submit'
              data-test-revise-save
            >Save revision</Button>
            {{#if this.error}}<Callout
                @tone='danger'
              >{{this.error}}</Callout>{{/if}}
          </form>
          <ol class='revs'>
            {{#each this.revisions as |r|}}
              <li><span class='when'>{{shortDate r.at}}
                  · #{{r.rank}}
                  ·
                  {{r.stage}}</span><span>{{r.note}}</span></li>
            {{/each}}
          </ol>
        </aside>
      </div>

      <section class='evidence'>
        <h2>Evidence <span>{{this.n}} posts, biggest breakout first</span></h2>
        <div class='grid'>
          {{#each this.sortedPosts key='id' as |p|}}
            <div
              class='cell {{if (this.isSel p) "is-selected"}}'
              {{motion layout=true}}
            >
              {{#let (this.cmp p) as |C|}}<C
                  @format='embedded'
                  @displayContainer={{false}}
                />{{/let}}
            </div>
          {{/each}}
        </div>
      </section>
    </article>
    <style scoped>
      .conv-page {
        container-type: inline-size;
        max-width: 1100px;
        margin: 0 auto;
        padding: 28px 28px 40px;
        display: flex;
        flex-direction: column;
        gap: 24px;
        background: var(--fw-paper, #f4f4f1);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .head {
        display: grid;
        grid-template-columns: auto minmax(0, 1fr);
        gap: 18px;
        align-items: start;
      }
      .rank {
        font: 500 64px/0.9 var(--fw-display, sans-serif);
        letter-spacing: -0.05em;
      }
      .title {
        display: flex;
        flex-direction: column;
        gap: 8px;
      }
      h1 {
        margin: 0;
        font: 500 30px/1.15 var(--fw-display, sans-serif);
        letter-spacing: -0.025em;
      }
      .chips {
        display: flex;
        flex-wrap: wrap;
        gap: 8px;
        align-items: center;
      }
      .mom {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .eyebrow {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .chart {
        padding: 18px 20px 12px;
        border-radius: 16px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .cap {
        margin: 10px 0 0;
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .cols {
        display: grid;
        grid-template-columns: minmax(0, 1.6fr) minmax(260px, 1fr);
        gap: 28px;
      }
      @container (max-width: 760px) {
        .cols {
          grid-template-columns: minmax(0, 1fr);
        }
      }
      .prose h2,
      .evidence h2 {
        margin: 18px 0 6px;
        font-size: 13px;
        font-weight: 600;
      }
      .prose h2:first-child {
        margin-top: 0;
      }
      .prose p {
        margin: 0;
        font-size: 15px;
        line-height: 1.55;
        color: var(--fw-ink-2, #3e3d39);
        text-wrap: pretty;
      }
      .prose .angle {
        color: var(--fw-ink, #131416);
        font-size: 17px;
      }
      .phrases {
        display: flex;
        flex-wrap: wrap;
        gap: 6px;
      }
      code {
        font: 12px var(--fw-mono, monospace);
        padding: 3px 8px;
        border-radius: 6px;
        background: var(--fw-panel-2, #efeeea);
      }
      .dates {
        margin: 18px 0 0;
        display: flex;
        flex-wrap: wrap;
        gap: 16px 28px;
      }
      dt {
        font: 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      dd {
        margin: 2px 0 0;
        font-size: 13px;
      }
      .side {
        display: flex;
        flex-direction: column;
        gap: 14px;
      }
      .revise {
        display: flex;
        flex-direction: column;
        gap: 10px;
        padding: 16px;
        border-radius: 14px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .revise .row {
        display: grid;
        grid-template-columns: 80px minmax(0, 1fr);
        gap: 10px;
      }
      .revise label {
        display: flex;
        flex-direction: column;
        gap: 4px;
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .revs {
        margin: 0;
        padding: 0;
        list-style: none;
        display: flex;
        flex-direction: column;
        gap: 10px;
      }
      .revs li {
        display: flex;
        flex-direction: column;
        gap: 2px;
        padding-left: 12px;
        border-left: 1px solid var(--fw-ink, #131416);
        font-size: 13px;
      }
      .when {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .evidence h2 span {
        font-weight: 400;
        color: var(--fw-muted, #5f5d57);
        margin-left: 6px;
      }
      .grid {
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(min(320px, 100%), 1fr));
        gap: 12px;
      }
      .cell {
        border-radius: 14px;
        overflow: hidden;
        border: 1px solid var(--fw-line, #deddd7);
      }
      .cell.is-selected {
        box-shadow:
          0 0 0 3px var(--fw-ink, #131416),
          0 0 0 4px var(--fw-ink, #131416);
      }
    </style>
  </template>
}

export class Conversation extends CardDef {
  static displayName = 'Conversation';
  static prefersWideFormat = true;

  @field name = contains(StringField);
  @field horizon = contains(HorizonField);
  @field kind = contains(ConversationKindField);
  /** 1–3 is the top 3 of its horizon: those get a batch of posts. */
  @field rank = contains(NumberField);
  @field stage = contains(StageField);
  @field momentum = contains(MomentumField);
  @field summary = contains(TextAreaField);
  @field ourAngle = contains(TextAreaField);
  @field whatWorks = contains(TextAreaField);
  @field trackPhrases = containsMany(StringField);
  @field volume = contains(StringField);
  @field firstSeen = contains(DateTimeField);
  @field reviewBy = contains(DateTimeField);
  @field batchDeadline = contains(DateTimeField);
  @field batchNotes = contains(TextAreaField);
  @field evidence = linksToMany(() => PostSample);
  @field revisions = containsMany(Revision);

  @field postCount = contains(NumberField, {
    computeVia: function (this: Conversation) {
      return (this.evidence ?? []).filter(Boolean).length;
    },
  });
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Conversation) {
      return this.name ?? 'Untitled conversation';
    },
  });

  @operation static addEvidence = {
    base: 'transform',
    params: { post: linkTo(PostSample) },
    assert: {
      unique: 'evidence',
      by: params('post'),
      snapshot: true,
      message: 'That post is already evidence for this conversation.',
    },
    append: { to: 'evidence', value: card(params('post')) },
  } satisfies OperationDeclaration;

  /** A null rank or stage keeps the stored one, so a note alone never undoes someone's newer rank. */
  @operation static revise = {
    base: 'transform',
    params: {
      rank: NumberField,
      stage: StringField,
      note: StringField,
      at: StringField,
    },
    input: bxl`. + { at: TEXT(NOW(); "yyyy-mm-dd") + "T" + TEXT(NOW(); "hh:mm:ss") + "Z" }`,
    transformations: bxl`
      assert(["Emerging", "Rising", "Peak", "Fading", "Gone", "Watch", null] | any(. == params("stage")); "Stage must be Emerging, Rising, Peak, Fading, Gone or Watch.");
      assert([(params("rank") // 0) >= 0, (params("rank") // 0) <= 9] | all; "Rank is 0 to 9; 1 to 3 is the top 3.");
      .rank = (params("rank") // .rank);
      .stage = (params("stage") // .stage);
      .revisions = .revisions + [{ at: params("at"), rank: .rank, stage: .stage, note: params("note") }];
    `,
  } satisfies OperationDeclaration;

  static embedded = ConversationEmbedded;
  static fitted = ConversationFitted;
  static isolated = ConversationIsolated;
}

// ════════════════════════════════════════════════════════════════════════════
// Interpretation
// ════════════════════════════════════════════════════════════════════════════

class InterpretationBase extends Component<typeof Interpretation> {
  cmp = (c: CardDef) => getComponent(c);
  get conf() {
    let c = this.args.model.confidence ?? 'Low';
    let n = c === 'High' ? 3 : c === 'Medium' ? 2 : 1;
    return [1, 2, 3].map((i) => ({ on: i <= n }));
  }
  get evidence(): PostSample[] {
    return ((this.args.model.evidence ?? []) as PostSample[]).filter(Boolean);
  }
  get date() {
    return shortDate(this.args.model.interpretedAt);
  }
  get signal(): Signal {
    return readSignal(this.args.model);
  }
  get by() {
    return this.args.model.interpretedBy || 'Claude';
  }
  // A headline usually carries a claim and its counterpoint: split at the first semicolon or
  // sentence break so the shorter formats can lead with the claim alone.
  get parts() {
    let h = String(this.args.model.headline ?? '').trim();
    let m = h.match(/^(.+?[.;])\s+(.+)$/);
    if (!m) return { head: h, counter: '' };
    let head = m[1].replace(/;$/, '.');
    let counter = m[2];
    return {
      head,
      counter: counter.charAt(0).toUpperCase() + counter.slice(1),
    };
  }
  get citeLine() {
    let n = this.evidence.length;
    let req = (this.args.model.request as any)?.title;
    return `${n} post${n === 1 ? '' : 's'} cited${req ? ` · from “${req}”` : ''}`;
  }
}

class InterpretationEmbedded extends InterpretationBase {
  <template>
    <article class='read'>
      <div class='mast'>
        <span class='kicker'>The read</span>
        <span class='by'>{{this.date}} · {{this.by}}</span>
      </div>
      <h3>{{this.parts.head}}</h3>
      {{#if this.parts.counter}}<p
          class='counter'
        >{{this.parts.counter}}</p>{{/if}}
      <div class='foot'>
        <span>{{this.citeLine}}</span>
        <SignalChip @signal={{this.signal}} />
      </div>
    </article>
    <style scoped>
      .read {
        display: flex;
        flex-direction: column;
        gap: 10px;
        padding: 12px 18px 14px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .mast {
        display: flex;
        justify-content: space-between;
        align-items: baseline;
        gap: 8px;
        padding: 6px 0 5px;
        border-top: 5px solid var(--fw-ink, #131416);
        border-bottom: 1px solid var(--fw-ink, #131416);
      }
      .kicker {
        font: 600 10px var(--fw-display, sans-serif);
        letter-spacing: 0.06em;
        text-transform: uppercase;
      }
      .by {
        font: 600 8px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      h3 {
        margin: 0;
        font-size: 16px;
        line-height: 1.35;
        font-weight: 600;
      }
      .counter {
        margin: 0;
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .foot {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        align-items: center;
        gap: 6px 10px;
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .conf {
        display: inline-flex;
        align-items: center;
        gap: 6px;
        font: 9px var(--fw-mono, monospace);
        text-transform: uppercase;
      }
    </style>
  </template>
}

// The read is a front page: a heavy rule on top, dashed sides because Claude wrote it.
class InterpretationFitted extends InterpretationBase {
  <template>
    <div class='fit'>
      <div class='mast'><span class='kicker'>The read</span><span
          class='by'
        >{{this.date}} · {{this.by}}</span></div>
      <b class='h'>{{@model.headline}}</b>
      <b class='h1'>{{this.parts.head}}</b>
      <span class='counter'>{{this.parts.counter}}</span>
      <div class='foot'><span>{{@model.confidence}} confidence</span><span
          class='fchip'
        ><SignalChip @signal={{this.signal}} /></span><span
          class='fdot'
        ><SignalChip @signal={{this.signal}} @size='dot' /></span></div>
    </div>
    <style scoped>
      .fdot {
        display: none;
        line-height: 0;
      }
      .fit {
        width: 100%;
        height: 100%;
        display: flex;
        flex-direction: column;
        gap: 10px;
        padding: 10px 14px 14px;
        overflow: hidden;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .mast {
        display: flex;
        align-items: baseline;
        justify-content: space-between;
        gap: 8px;
        padding: 5px 0;
        border-top: 4px solid var(--fw-ink, #131416);
        border-bottom: 1px solid var(--fw-ink, #131416);
        white-space: nowrap;
        overflow: hidden;
      }
      .kicker {
        font: 600 9px var(--fw-display, sans-serif);
        letter-spacing: 0.06em;
        text-transform: uppercase;
      }
      .by {
        font: 600 8px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .h,
      .h1 {
        font-size: 14px;
        font-weight: 600;
        line-height: 1.3;
        display: -webkit-box;
        -webkit-line-clamp: 5;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .h1,
      .counter {
        display: none;
      }
      .foot {
        margin-top: auto;
        display: flex;
        align-items: center;
        justify-content: space-between;
        font: 9px var(--fw-mono, monospace);
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      /* card */
      @container fitted-card (min-width: 300px) and (min-height: 210px) {
        .fit {
          padding: 12px 18px 16px;
          gap: 12px;
        }
        .kicker {
          font-size: 11px;
        }
        .by {
          font-size: 9px;
        }
        .h {
          display: none;
        }
        .h1 {
          display: -webkit-box;
          font-size: 18px;
          letter-spacing: -0.01em;
          -webkit-line-clamp: 3;
        }
        .counter {
          display: -webkit-box;
          font-size: 13px;
          color: var(--fw-ink-2, #3e3d39);
          -webkit-line-clamp: 2;
          -webkit-box-orient: vertical;
          overflow: hidden;
        }
      }
      /* strip */
      @container fitted-card (height < 110px) {
        .fit {
          flex-direction: column-reverse;
          justify-content: center;
          gap: 3px;
          padding: 0 14px;
        }
        .mast {
          border-bottom: 0;
          padding-bottom: 0;
        }
        .h {
          font-size: 13px;
          line-height: 1.25;
          -webkit-line-clamp: 2;
        }
        .foot {
          display: none;
        }
      }
      /* badge */
      @container fitted-card (height < 56px) {
        .foot .fchip {
          display: none;
        }
        .foot .fdot {
          display: inline;
        }
        .fit {
          flex-direction: row;
          align-items: center;
          gap: 8px;
          padding: 0 10px;
        }
        .mast {
          flex-direction: column;
          gap: 0;
          line-height: 1.2;
        }
        .h {
          display: none;
        }
        .foot {
          display: flex;
          margin: 0 0 0 auto;
        }
        .foot span {
          display: none;
        }
      }
    </style>
  </template>
}

class InterpretationIsolated extends InterpretationBase {
  <template>
    <article class='paper'>
      <header class='mast'>
        <span class='kicker'>THE READ</span>
        <span class='by'>{{@model.interpretedBy}}
          ·
          {{dayTime @model.interpretedAt}}</span>
      </header>
      <h1>{{@model.headline}}</h1>
      <div class='conf'>
        <span class='eyebrow'>Confidence: {{@model.confidence}}</span>
        <SignalChip @signal={{this.signal}} @show='why' />
      </div>
      <section class='prose'>
        <h2>What the data says</h2>
        <@fields.findings />
      </section>
      {{#if @model.recommendations}}
        <section class='prose recs'>
          <h2>What to change</h2>
          <@fields.recommendations />
        </section>
      {{/if}}
      {{#if this.evidence.length}}
        <section>
          <h2>Cited posts</h2>
          <div class='ev'>
            {{#each this.evidence key='id' as |p|}}<div class='cell'>{{#let
                  (this.cmp p)
                  as |C|
                }}<C
                    @format='embedded'
                    @displayContainer={{false}}
                  />{{/let}}</div>{{/each}}
          </div>
        </section>
      {{/if}}
      {{#if @model.request}}
        <section><h2>From the request</h2><@fields.request
            @format='embedded'
          /></section>
      {{/if}}
    </article>
    <style scoped>
      .paper {
        max-width: 860px;
        margin: 0 auto;
        padding: 26px 34px 40px;
        display: flex;
        flex-direction: column;
        gap: 18px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
        border-top: 6px double var(--fw-ink, #131416);
        border-left: 1px dashed var(--fw-line-strong, #c9c8c1);
        border-right: 1px dashed var(--fw-line-strong, #c9c8c1);
      }
      .mast {
        display: flex;
        justify-content: space-between;
        align-items: baseline;
        gap: 12px;
      }
      .kicker {
        font: 600 14px var(--fw-display, sans-serif);
        letter-spacing: 0.16em;
      }
      .by,
      .eyebrow {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      h1 {
        margin: 0;
        font: 500 26px/1.2 var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
        text-wrap: balance;
      }
      .conf {
        display: flex;
        align-items: center;
        gap: 4px;
      }
      .conf .eyebrow {
        margin-right: 6px;
      }
      .conf b {
        margin-left: 6px;
        font-size: 13px;
      }
      .pip {
        width: 22px;
        height: 6px;
        border-radius: 3px;
        background: var(--fw-track, #e6e5e0);
      }
      .pip.on {
        background: var(--fw-ink, #131416);
      }
      h2 {
        margin: 0 0 6px;
        font-size: 13px;
        font-weight: 600;
        padding-top: 10px;
        border-top: 1px solid var(--fw-line, #deddd7);
      }
      .prose {
        font-size: 15px;
        line-height: 1.6;
      }
      .ev {
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(min(300px, 100%), 1fr));
        gap: 10px;
      }
      .cell {
        border-radius: 12px;
        overflow: hidden;
        border: 1px solid var(--fw-line, #deddd7);
      }
    </style>
  </template>
}

export class Interpretation extends CardDef {
  static displayName = 'Interpretation';

  @field request = linksTo(() => ResearchRequest);
  @field headline = contains(StringField);
  @field findings = contains(MarkdownField);
  @field recommendations = contains(MarkdownField);
  @field confidence = contains(ConfidenceField);
  @field evidence = linksToMany(() => PostSample);
  @field interpretedBy = contains(StringField);
  @field interpretedAt = contains(DateTimeField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: Interpretation) {
      return this.headline ?? 'Interpretation';
    },
  });

  @operation static cite = {
    base: 'transform',
    params: { post: linkTo(PostSample) },
    assert: {
      unique: 'evidence',
      by: params('post'),
      snapshot: true,
      message: 'Already cited.',
    },
    append: { to: 'evidence', value: card(params('post')) },
  } satisfies OperationDeclaration;

  static embedded = InterpretationEmbedded;
  static fitted = InterpretationFitted;
  static isolated = InterpretationIsolated;
}

// ════════════════════════════════════════════════════════════════════════════
// ResearchRequest
// ════════════════════════════════════════════════════════════════════════════

// ════════════════════════════════════════════════════════════════════════════
// PostReading: one later reading of a post's metrics (Metric capture)
// ════════════════════════════════════════════════════════════════════════════

class ReadingView extends Component<typeof PostReading> {
  get when() {
    return dayTime(this.args.model.capturedAt);
  }
  get line() {
    let m = this.args.model;
    return [
      `${compact(m.impressions)} views`,
      `${compact(m.likes)} likes`,
      `${compact(m.replies)} replies`,
      `${compact(m.reposts)} reposts`,
      `${compact(m.bookmarks)} saves`,
    ].join(' · ');
  }
  <template>
    <div class='reading'>
      <span class='when'>{{this.when}}{{#if @model.captureLabel}}
          ·
          {{@model.captureLabel}}{{/if}}</span>
      <span class='nums'>{{this.line}}</span>
    </div>
    <style scoped>
      .reading {
        display: flex;
        flex-wrap: wrap;
        gap: 4px 12px;
        align-items: baseline;
        padding: 8px 10px;
        font-family: var(--fw-sans, sans-serif);
        color: var(--fw-ink, #131416);
      }
      .when {
        font: 500 11px var(--fw-mono, monospace);
        letter-spacing: 0.04em;
        color: var(--fw-muted, #5f5d57);
      }
      .nums {
        font-size: 13px;
        font-variant-numeric: tabular-nums;
      }
    </style>
  </template>
}

export class PostReading extends CardDef {
  static displayName = 'Post reading';
  @field post = linksTo(() => PostSample);
  @field request = linksTo(() => ResearchRequest);
  @field postId = contains(StringField);
  @field capturedAt = contains(DateTimeField);
  /** +1d, +7d, weekly … */
  @field captureLabel = contains(StringField);
  @field impressions = contains(NumberField);
  @field likes = contains(NumberField);
  @field replies = contains(NumberField);
  @field reposts = contains(NumberField);
  @field quotes = contains(NumberField);
  @field bookmarks = contains(NumberField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: PostReading) {
      return `${this.postId ?? 'Post'} · ${this.captureLabel ?? 'reading'}`;
    },
  });
  static embedded = ReadingView;
  static fitted = ReadingView;
  static isolated = ReadingView;
}

// ════════════════════════════════════════════════════════════════════════════
// Engager: an account that liked, replied to or reposted one of our posts
// ════════════════════════════════════════════════════════════════════════════

class EngagerView extends Component<typeof Engager> {
  get signals() {
    return signalsFor(this.args.model as any);
  }
  get verdict() {
    return verdictFor(this.args.model as any);
  }
  get signal(): Signal {
    return engagerSignal(this.verdict, this.args.model.followers ?? null);
  }
  get verdictCls() {
    return this.verdict === 'Likely bot'
      ? 'v-bot'
      : this.verdict === 'Person'
        ? 'v-person'
        : 'v-unclear';
  }
  get initials() {
    return initials(this.args.model.name ?? this.args.model.handle ?? '?');
  }
  get touches() {
    let m = this.args.model;
    return [
      m.likes ? `liked ${m.likes}` : '',
      m.replies ? `replied ${m.replies}` : '',
      m.reposts ? `reposted ${m.reposts}` : '',
      m.quotes ? `quoted ${m.quotes}` : '',
    ]
      .filter(Boolean)
      .join(' · ');
  }
  get facts() {
    let m = this.args.model;
    let since = m.accountCreatedAt
      ? new Date(m.accountCreatedAt as any).toLocaleDateString('en-US', {
          month: 'short',
          year: 'numeric',
          timeZone: 'UTC',
        })
      : '';
    return [`${compact(m.followers)} followers`, since ? `since ${since}` : '']
      .filter(Boolean)
      .join(' · ');
  }
  <template>
    <article class='eng'>
      <span class='av' aria-hidden='true'>{{this.initials}}</span>
      <div class='body'>
        <div class='top'>
          <b>@{{@model.handle}}</b>
          {{#if @model.name}}<span class='name'>{{@model.name}}</span>{{/if}}
          <span class='verdict {{this.verdictCls}}'>{{this.verdict}}{{#if
              @model.assessment
            }} · Claude{{/if}}</span>
          <SignalChip @signal={{this.signal}} />
        </div>
        <span class='facts'>{{this.facts}}{{#if this.touches}}
            ·
            {{this.touches}}{{/if}}</span>
        {{#if this.signals.length}}
          <span class='sigs'>
            {{#each this.signals as |g|}}<span
                class='sig {{g.kind}}'
              >{{g.label}}</span>{{/each}}
          </span>
        {{/if}}
        {{#if @model.sampleReply}}<p
            class='reply'
          >“{{@model.sampleReply}}”</p>{{/if}}
        {{#if @model.assessmentNote}}<p
            class='note'
          >{{@model.assessmentNote}}</p>{{/if}}
      </div>
    </article>
    <style scoped>
      .eng {
        display: grid;
        grid-template-columns: 32px minmax(0, 1fr);
        gap: 10px;
        padding: 10px 12px;
        font-family: var(--fw-sans, sans-serif);
        color: var(--fw-ink, #131416);
      }
      .av {
        width: 32px;
        height: 32px;
        border-radius: 50%;
        display: grid;
        place-items: center;
        background: var(--fw-sunk, #f2f1ec);
        font: 600 11px var(--fw-mono, monospace);
      }
      .body {
        min-width: 0;
        display: grid;
        gap: 4px;
      }
      .top {
        display: flex;
        flex-wrap: wrap;
        align-items: baseline;
        gap: 4px 8px;
      }
      .name {
        color: var(--fw-muted, #5f5d57);
        font-size: 13px;
      }
      .verdict {
        margin-left: auto;
        padding: 2px 8px;
        border-radius: 999px;
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        border: 1px solid var(--fw-line, #deddd7);
      }
      .v-bot {
        border-color: var(--fw-ink, #131416);
        text-decoration: line-through;
      }
      .v-person {
        background: var(--fw-panel, #fff);
      }
      .v-unclear {
        border-style: dashed;
      }
      .facts {
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
        font-variant-numeric: tabular-nums;
      }
      .sigs {
        display: flex;
        flex-wrap: wrap;
        gap: 4px;
      }
      .sig {
        padding: 1px 7px;
        border-radius: 6px;
        font-size: 11px;
        background: var(--fw-sunk, #f2f1ec);
      }
      .sig.risk {
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-ink, #131416);
      }
      .sig.risk::before {
        content: '⚠ ';
      }
      .reply,
      .note {
        margin: 0;
        font-size: 13px;
        overflow: hidden;
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
      }
      .note {
        color: var(--fw-muted, #5f5d57);
      }
    </style>
  </template>
}

export class Engager extends CardDef {
  static displayName = 'Engager';
  @field request = linksTo(() => ResearchRequest);
  @field handle = contains(StringField);
  @field name = contains(StringField);
  @field userId = contains(StringField);
  @field accountCreatedAt = contains(DateTimeField);
  @field followers = contains(NumberField);
  @field following = contains(NumberField);
  @field postsCount = contains(NumberField);
  @field listedCount = contains(NumberField);
  @field verified = contains(BooleanField);
  @field defaultAvatar = contains(BooleanField);
  @field bio = contains(TextAreaField);
  @field location = contains(StringField);
  /** How many of the sampled posts this account liked / replied to / reposted / quoted. */
  @field likes = contains(NumberField);
  @field replies = contains(NumberField);
  @field reposts = contains(NumberField);
  @field quotes = contains(NumberField);
  /** Space-separated ids of the posts it touched. */
  @field postIds = contains(StringField);
  /** Which of our accounts it engaged with, space-separated handles. */
  @field ownedAccounts = contains(StringField);
  @field firstTouchAt = contains(DateTimeField);
  /** One of its replies, verbatim. */
  @field sampleReply = contains(TextAreaField);
  /** Claude's call; overrides the signal rules. Never written by Grok. */
  @field assessment = contains(AssessmentField);
  @field assessmentNote = contains(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Engager) {
      return `@${this.handle ?? '?'}`;
    },
  });

  @operation static assess = {
    base: 'transform',
    params: { assessment: StringField, note: StringField },
    transformations: bxl`
      assert(["Person", "Unclear", "Likely bot"] | any(. == params("assessment")); "Person, Unclear or Likely bot.");
      .assessment = params("assessment");
      .assessmentNote = params("note");
    `,
  } satisfies OperationDeclaration;

  static embedded = EngagerView;
  static fitted = EngagerView;
  static isolated = EngagerView;
}

export class FunnelStep extends FieldDef {
  static displayName = 'Funnel step';
  @field label = contains(StringField);
  @field count = contains(NumberField);
}

const TRACK = ['Ready', 'Claimed', 'Delivered', 'Interpreted'];

class RequestBase extends Component<typeof ResearchRequest> {
  cmp = (c: CardDef) => getComponent(c);
  get m() {
    return this.args.model;
  }
  get status() {
    return this.m.status ?? 'Draft';
  }
  get needsYou() {
    return this.status === 'Needs clarification' || this.status === 'Delivered';
  }
  get track() {
    let i = TRACK.indexOf(this.status);
    return TRACK.map((s, j) => ({ s, done: i >= 0 && j <= i, now: j === i }));
  }
  get budget() {
    let est = this.m.estimatedCalls ?? 0,
      used = this.m.callsUsed ?? 0;
    let cap = Math.max(est, used, 1);
    return {
      text: est ? `${used} / ${est} calls` : `${used} calls`,
      used: `width:${Math.min(100, (used / cap) * 100).toFixed(1)}%`,
      over: used > est && est > 0,
    };
  }
  get funnel() {
    return (this.m.funnel ?? []).filter((f) => f && f.count != null);
  }
  get queries() {
    return this.m.searchQueries ?? [];
  }
  // What the request has to show for itself, as bars against the first step. A delivery's funnel
  // when it has one; before delivery, the queries it will run.
  get bars() {
    let steps = this.funnel.length
      ? this.funnel.map((f) => ({ k: f.label ?? '', n: f.count ?? 0 }))
      : this.queries.length
        ? [{ k: 'Queries', n: this.queries.length }]
        : [];
    let first = steps[0]?.n || 1;
    return steps.map((s, i) => ({
      k: s.k,
      n: s.n.toLocaleString('en-US'),
      style: htmlSafe(`width:${Math.max(4, Math.round((s.n / first) * 100))}%`),
      last: i === steps.length - 1,
    }));
  }
  get flow() {
    return this.bars.map((b) => b.n).join(' → ');
  }
  get out() {
    let last = this.funnel[this.funnel.length - 1];
    return last
      ? `${last.count} rows`
      : this.queries.length
        ? `${this.queries.length} queries`
        : '';
  }
  // One cell per budgeted call, filled as they're spent.
  get calls() {
    let est = Math.min(80, this.m.estimatedCalls ?? 0),
      used = this.m.callsUsed ?? 0;
    return Array.from(
      { length: Math.max(est, Math.min(80, used)) },
      (_, i) => ({ on: i < used }),
    );
  }
  get budgetLine() {
    let est = this.m.estimatedCalls ?? 0;
    return est
      ? `${this.m.callsUsed ?? 0} of ${est} calls used`
      : 'no call budget';
  }
  get who() {
    let by = this.m.claimedBy || this.m.deliveredBy;
    return by ? String(by).split(/[\s(]/)[0] : 'Grok';
  }
  get statusCap() {
    switch (this.status) {
      case 'Interpreted':
        return 'Read';
      case 'Delivered':
        return 'To read';
      case 'Needs clarification':
        return 'Asks you';
      case 'Ready':
        return this.m.dueBy ? timeOnlyDay(this.m.dueBy) : 'Ready';
      default:
        return this.status;
    }
  }
  get chipKind() {
    return this.needsYou
      ? 'need'
      : this.status === 'Interpreted'
        ? 'ok'
        : 'muted';
  }
  get nextUp() {
    if (this.status === 'Claimed' && this.m.nextAttemptAt)
      return `resumes ${dayTime(this.m.nextAttemptAt)}`;
    if (this.status === 'Claimed')
      return `claimed ${ago(this.m.claimedAt)} by ${this.m.claimedBy ?? 'an agent'}`;
    if (this.status === 'Delivered')
      return `delivered ${ago(this.m.deliveredAt)}: needs a read`;
    if (this.status === 'Needs clarification')
      return 'the agent has a question';
    if (this.status === 'Ready')
      return `waiting for an agent · asked ${ago(this.m.requestedAt)}`;
    return this.status.toLowerCase();
  }
}

// "TUE 9:00": the day and time a scheduled request runs.
function timeOnlyDay(d: unknown) {
  let v = new Date(d as any);
  if (Number.isNaN(v.getTime())) return '';
  let day = v.toLocaleDateString('en-US', {
    timeZone: 'America/New_York',
    weekday: 'short',
  });
  return `${day} ${timeOnly(v).replace(/\s?[AP]M$/, '')}`;
}

interface BarRow {
  k: string;
  n: string;
  style: SafeString;
  last: boolean;
}
const RequestBars: TemplateOnlyComponent<{
  Args: { bars: BarRow[]; labels?: boolean; numbers?: boolean };
}> = <template>
  <ol class='bars {{if @labels "with-labels"}}' aria-label='What came back'>
    {{#each @bars as |s|}}
      <li>
        {{#if @labels}}<span class='k'>{{s.k}}</span>{{/if}}
        <span class='track'><span
            class='bar {{if s.last "last"}}'
            style={{s.style}}
          ></span></span>
        {{#if @numbers}}<b>{{s.n}}</b>{{/if}}
      </li>
    {{/each}}
  </ol>
  <style scoped>
    .bars {
      margin: 0;
      padding: 0;
      list-style: none;
      display: flex;
      flex-direction: column;
      gap: var(--bar-gap, 4px);
    }
    li {
      display: flex;
      align-items: center;
      gap: 8px;
    }
    .k {
      flex: none;
      width: 52px;
      font: 9px var(--fw-mono, monospace);
      letter-spacing: 0.04em;
      text-transform: uppercase;
      color: var(--fw-muted, #5f5d57);
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }
    .track {
      flex: 1;
      min-width: 0;
    }
    .bar {
      display: block;
      height: var(--bar-h, 7px);
      border-radius: 2px;
      background: var(--fw-line-strong, #c9c8c1);
    }
    .bar.last {
      background: var(--fw-ink, #131416);
    }
    b {
      flex: none;
      width: 34px;
      text-align: right;
      font: 600 10px var(--fw-mono, monospace);
    }
  </style>
</template>;

const CallCells: TemplateOnlyComponent<{
  Args: { calls: { on: boolean }[]; label: string };
}> = <template>
  <div class='calls' role='img' aria-label={{@label}}>
    {{#each @calls as |c|}}<span class='{{if c.on "on"}}'></span>{{/each}}
  </div>
  <style scoped>
    .calls {
      display: flex;
      gap: 1.5px;
    }
    .calls span {
      flex: 1;
      height: var(--cell-h, 3px);
      border-radius: 1px;
      background: var(--fw-track, #e6e5e0);
    }
    .calls span.on {
      background: var(--fw-ink, #131416);
    }
  </style>
</template>;

class RequestEmbedded extends RequestBase {
  <template>
    <article class='wo {{if this.needsYou "needs-you"}}'>
      <div class='main'>
        <span class='kind'><ScopeIcon />{{if
            @model.kind
            @model.kind
            'Research'
          }}
          ·
          <span class='chip {{this.chipKind}}'>{{this.statusCap}}</span></span>
        <h3>{{@model.title}}</h3>
        {{#if @model.question}}<p class='q'>{{@model.question}}</p>{{/if}}
        <span class='next'>{{this.nextUp}} · {{this.budget.text}}</span>
      </div>
      {{#if this.bars.length}}
        <div class='side'><RequestBars
            @bars={{this.bars}}
            @numbers={{true}}
          /></div>
      {{/if}}
    </article>
    <style scoped>
      .wo {
        display: flex;
        flex-wrap: wrap;
        gap: 12px 18px;
        align-items: flex-start;
        padding: 14px 18px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .main {
        flex: 999 1 220px;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 6px;
      }
      .kind {
        display: flex;
        align-items: center;
        gap: 6px;
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .chip.need {
        padding: 1px 7px;
        border-radius: 999px;
        background: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
      }
      .chip.ok {
        color: var(--fw-ink, #131416);
      }
      h3 {
        margin: 0;
        font-size: 15px;
        font-weight: 600;
        line-height: 1.3;
      }
      .q {
        margin: 0;
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .next {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .side {
        flex: 1 0 150px;
        max-width: 200px;
      }
    </style>
  </template>
}

// Badge, strip, tile and card. Dashed: an agent fetched this.
class RequestFitted extends RequestBase {
  <template>
    <div
      class='fit
        {{if this.needsYou "needs-you"}}
        {{unless this.bars.length "bare"}}'
    >
      <div class='head'>
        <span class='kind'><ScopeIcon />Research<span class='who'>
            ·
            {{this.who}}</span></span>
        <span class='chip {{this.chipKind}}'>{{this.statusCap}}</span>
      </div>
      <b class='title'>{{@model.title}}</b>
      <span class='meta'>{{if this.flow this.flow this.budget.text}}
        ·
        {{this.statusCap}}</span>
      <div class='bars tile-bars'><RequestBars
          @bars={{this.bars}}
          @numbers={{true}}
        /></div>
      <div class='bars card-bars'><RequestBars
          @bars={{this.bars}}
          @numbers={{true}}
          @labels={{true}}
        /></div>
      <div class='bars strip-bars'><RequestBars @bars={{this.bars}} /></div>
      {{#if this.calls.length}}
        <div class='cells'><CallCells
            @calls={{this.calls}}
            @label={{this.budgetLine}}
          /></div>
      {{/if}}
      <span class='budget'>{{this.budgetLine}}</span>
    </div>
    <style scoped>
      .fit {
        width: 100%;
        height: 100%;
        display: flex;
        flex-direction: column;
        gap: 10px;
        padding: 14px;
        overflow: hidden;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .head {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 6px;
        font: 600 9px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
        white-space: nowrap;
      }
      .kind {
        display: inline-flex;
        align-items: center;
        gap: 5px;
        overflow: hidden;
      }
      .who {
        display: none;
      }
      .chip {
        flex: none;
      }
      .chip.need {
        padding: 2px 8px;
        border-radius: 999px;
        background: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
      }
      .title {
        flex: none;
        font-size: 13px;
        font-weight: 600;
        line-height: 1.25;
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .meta,
      .budget,
      .card-bars,
      .strip-bars {
        display: none;
      }
      .meta,
      .budget {
        font: 9px var(--fw-mono, monospace);
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .bars {
        margin-top: auto;
      }
      /* nothing measured yet (no funnel, no queries): say what the budget is instead */
      .bare .budget {
        display: block;
        margin-top: auto;
      }
      .bare .cells + .budget {
        margin-top: 0;
      }
      /* card */
      @container fitted-card (min-width: 300px) and (min-height: 210px) {
        .fit {
          padding: 16px 18px;
        }
        .head {
          font-size: 10px;
        }
        .who {
          display: inline;
        }
        .chip {
          padding: 2px 8px;
          border-radius: 999px;
          border: 1px solid var(--fw-line, #deddd7);
        }
        .chip.ok {
          border-color: var(--fw-ink, #131416);
          color: var(--fw-ink, #131416);
        }
        .chip.need {
          border-color: var(--fw-ink, #131416);
        }
        .title {
          font-size: 15px;
          -webkit-line-clamp: 3;
        }
        .tile-bars {
          display: none;
        }
        .card-bars {
          display: block;
          margin-top: auto;
          --bar-h: 8px;
        }
        .cells {
          --cell-h: 5px;
        }
        .budget {
          display: block;
          margin-top: -6px;
        }
      }
      /* strip */
      @container fitted-card (height < 110px) {
        .fit {
          display: grid;
          grid-template-columns: 72px minmax(0, 1fr);
          grid-template-rows: auto auto;
          column-gap: 12px;
          row-gap: 2px;
          align-content: center;
          padding: 0 14px;
        }
        .head,
        .cells,
        .tile-bars,
        .card-bars {
          display: none;
        }
        .strip-bars {
          display: block;
          grid-row: 1 / span 2;
          align-self: center;
          margin: 0;
          --bar-h: 5px;
          --bar-gap: 3px;
        }
        .title {
          -webkit-line-clamp: 1;
        }
        .meta {
          display: block;
        }
      }
      /* badge */
      @container fitted-card (height < 56px) {
        .fit {
          grid-template-columns: 30px minmax(0, 1fr);
          column-gap: 9px;
          padding: 0 10px;
        }
        .strip-bars {
          --bar-h: 3px;
          --bar-gap: 2px;
        }
        .title {
          font-size: 12px;
        }
      }
    </style>
  </template>
}

class RequestIsolated extends RequestBase {
  @tracked answer = '';
  @tracked busy = false;
  @tracked error = '';
  get samples(): PostSample[] {
    return ((this.m.samples ?? []) as PostSample[]).filter(Boolean);
  }
  get interpretations(): Interpretation[] {
    return ((this.m.interpretations ?? []) as Interpretation[]).filter(Boolean);
  }
  get spec() {
    let m = this.m;
    return [
      [
        'Window',
        m.windowStart || m.windowEnd
          ? `${shortDate(m.windowStart)} – ${shortDate(m.windowEnd)}`
          : 'any time',
      ],
      [
        'At least',
        m.minImpressions ? `${compact(m.minImpressions)} views` : 'no floor',
      ],
      ['Up to', m.maxResults ? `${m.maxResults} posts` : 'no cap'],
      ['Accounts', (m.accounts ?? []).join(', ') || 'anyone'],
      ['Leave out', (m.exclusions ?? []).join('; ') || 'nothing'],
      ['Due', m.dueBy ? dayTime(m.dueBy) : 'no deadline'],
    ];
  }
  // The delivery contract, checked against what actually arrived.
  get checks() {
    let m = this.m,
      s = this.samples;
    if (!s.length) return [];
    let t0 = m.windowStart
      ? new Date(m.windowStart as any).getTime()
      : -Infinity;
    let t1 = m.windowEnd ? new Date(m.windowEnd as any).getTime() : Infinity;
    let inWin = s.filter((p) => {
      let t = p.postedAt ? new Date(p.postedAt as any).getTime() : NaN;
      return t >= t0 && t <= t1;
    }).length;
    let floor = m.minImpressions ?? 0;
    let overFloor = s.filter((p) => (p.impressions ?? 0) >= floor).length;
    let ids = new Set(s.map((p) => p.postId));
    let paid = s.filter((p) => p.labeledPaid).length;
    let based = s.filter((p) => p.authorMedianViews).length;
    return [
      {
        ok: !m.maxResults || s.length <= m.maxResults,
        text: `${s.length} posts${m.maxResults ? ` of up to ${m.maxResults}` : ''}`,
      },
      {
        ok: inWin === s.length,
        text: `${inWin} of ${s.length} inside the window`,
      },
      {
        ok: overFloor === s.length,
        text: `${overFloor} of ${s.length} at or over ${compact(floor)} views`,
      },
      {
        ok: ids.size === s.length,
        text:
          ids.size === s.length
            ? 'no duplicates'
            : `${s.length - ids.size} duplicates`,
      },
      {
        ok: paid === 0,
        text: paid ? `${paid} labelled paid` : 'no paid posts',
      },
      {
        ok: based === s.length,
        text: `${based} of ${s.length} have the author’s usual views`,
      },
    ];
  }
  setAnswer = (e: Event) => {
    this.answer = (e.target as HTMLTextAreaElement).value;
  };
  run = async (name: string, payload: Record<string, unknown> = {}) => {
    this.busy = true;
    this.error = '';
    try {
      await (operations(this.args.model) as any)[name](payload);
    } catch (err: any) {
      this.error = err?.message ?? String(err);
    } finally {
      this.busy = false;
    }
  };
  submit = () => this.run('submit');
  cancel = () => this.run('cancel', { note: 'Cancelled from the app' });
  sendAnswer = async (e: Event) => {
    e.preventDefault();
    await this.run('answerClarification', { answer: this.answer });
    this.answer = '';
  };
  get isDraft() {
    return this.status === 'Draft';
  }
  // A partial delivery leaves the request Claimed with the next window set.
  get isResting() {
    return this.status === 'Claimed' && !!this.m.nextAttemptAt;
  }
  // The handoff, from the fields each step writes: asked, claimed, delivered, read.
  get hand() {
    let m = this.m,
      out: { who: string; what: string }[] = [];
    let short = (s: unknown) => String(s ?? '').split(/[\s(]/)[0] || 'Agent';
    out.push({ who: short(m.requestedBy || 'You'), what: 'Asked' });
    if (m.claimedBy) out.push({ who: short(m.claimedBy), what: 'Claimed' });
    if (m.deliveredBy)
      out.push({
        who: short(m.deliveredBy),
        what: `Delivered ${this.samples.length || ''}`.trim(),
      });
    let read = this.interpretations[0];
    if (read)
      out.push({ who: short(read.interpretedBy || 'Claude'), what: 'Read it' });
    else if (this.status === 'Delivered')
      out.push({ who: 'Claude', what: 'Reads it next' });
    return out;
  }
  get isAsking() {
    return this.status === 'Needs clarification';
  }
  get canCancel() {
    return ['Draft', 'Ready', 'Claimed', 'Needs clarification'].includes(
      this.status,
    );
  }
  get budgetStyle() {
    return htmlSafeStyle(this.budget.used);
  }

  <template>
    <article class='order'>
      <header class='mast'>
        <span class='eyebrow'>Research request ·
          {{if @model.kind @model.kind 'Research'}}
          ·
          {{if @model.priority @model.priority 'Normal'}}
          priority</span>
        <h1>{{@model.title}}</h1>
        {{#if @model.question}}<p
            class='question'
          >{{@model.question}}</p>{{/if}}
        <ol class='track' aria-label='Progress'>
          {{#each this.track as |t|}}
            <li class='{{if t.done "done"}} {{if t.now "now"}}'><span
                class='dot'
              ></span>{{t.s}}</li>
          {{/each}}
        </ol>
        <p class='next'>{{this.nextUp}}</p>
        {{#if this.hand.length}}
          <ol class='hand' aria-label='Who did what'>
            {{#each this.hand as |h|}}<li><span class='who'>{{h.who}}</span><b
                >{{h.what}}</b></li>{{/each}}
          </ol>
        {{/if}}
      </header>

      {{#if this.isAsking}}
        <form class='clarify' {{on 'submit' this.sendAnswer}}>
          <span class='eyebrow'>The agent asks</span>
          <p class='ask'>{{@model.clarificationQuestion}}</p>
          <label class='sr' for='fw-answer'>Your answer</label>
          <Textarea
            @controlId='fw-answer'
            rows='3'
            @placeholder='Answer, and the request goes back to Ready'
            {{on 'input' this.setAnswer}}
            @value={{this.answer}}
          />
          <Button
            @size='s'
            @appearance='accent'
            @tone='attention'
            @busy={{this.busy}}
            type='submit'
          >Answer and send back</Button>
        </form>
      {{/if}}

      <div class='cols'>
        <section class='spec'>
          {{#if @model.brief}}<div class='brief'><@fields.brief /></div>{{/if}}
          {{#if this.queries.length}}
            <h2>Queries</h2>
            <ol class='queries'>{{#each this.queries as |q|}}<li><code
                  >{{q}}</code></li>{{/each}}</ol>
          {{/if}}
          <dl class='grid'>
            {{#each this.spec as |s|}}<div><dt>{{get s 0}}</dt><dd>{{get
                    s
                    1
                  }}</dd></div>{{/each}}
          </dl>
        </section>
        <aside class='side'>
          {{#if this.bars.length}}
            <div class='box came-back'>
              <span class='eyebrow'>{{if
                  this.funnel.length
                  'What came back'
                  'What it will run'
                }}</span>
              <RequestBars
                @bars={{this.bars}}
                @numbers={{true}}
                @labels={{true}}
              />
            </div>
          {{/if}}
          <div class='box'>
            <span class='eyebrow budget-head'><span>Call budget</span><b
                class='{{if this.budget.over "over"}}'
              >{{this.budget.text}}</b></span>
            {{#if this.calls.length}}
              <div class='cells'><CallCells
                  @calls={{this.calls}}
                  @label={{this.budgetLine}}
                /></div>
            {{else}}
              <span class='txt'>No calls budgeted.</span>
            {{/if}}
            {{#if this.isResting}}<span class='txt'>Partial delivery so far ·
                next window
                {{dayTime @model.nextAttemptAt}}</span>{{/if}}
          </div>
          {{#if @model.botNotes}}<div class='box dashed'><span
                class='eyebrow'
              >Agent notes · facts only</span><p
              >{{@model.botNotes}}</p></div>{{/if}}
          {{#if @model.coverageNotes}}<div class='box dashed'><span
                class='eyebrow'
              >Coverage</span><p>{{@model.coverageNotes}}</p></div>{{/if}}
          <div class='acts'>
            {{#if this.isDraft}}<Button
                @size='s'
                @appearance='accent'
                @busy={{this.busy}}
                {{on 'click' this.submit}}
              >Send to the agents</Button>{{/if}}
            {{#if this.canCancel}}<Button
                @size='s'
                @appearance='outlined'
                @busy={{this.busy}}
                {{on 'click' this.cancel}}
              >Cancel request</Button>{{/if}}
          </div>
          {{#if this.error}}<Callout
              @tone='danger'
            >{{this.error}}</Callout>{{/if}}
        </aside>
      </div>

      {{#if this.checks.length}}
        <section class='delivery'>
          <h2>Delivery <span>{{@model.method}}</span></h2>
          <ul class='checks'>
            {{#each this.checks as |c|}}<li class='{{if c.ok "ok" "bad"}}'><span
                  class='mk'
                >{{if c.ok '✓' '!'}}</span>{{c.text}}</li>{{/each}}
          </ul>
          <div class='samples'>
            {{#each this.samples key='id' as |p|}}
              <div class='cell'>{{#let (this.cmp p) as |C|}}<C
                    @format='embedded'
                    @displayContainer={{false}}
                  />{{/let}}</div>
            {{/each}}
          </div>
        </section>
      {{/if}}

      {{#if this.interpretations.length}}
        <section class='reads'>
          <h2>Claude’s read</h2>
          {{#each this.interpretations key='id' as |i|}}{{#let
              (this.cmp i)
              as |C|
            }}<C @format='embedded' />{{/let}}{{/each}}
        </section>
      {{/if}}
    </article>
    <style scoped>
      .order {
        container-type: inline-size;
        max-width: 1100px;
        margin: 0 auto;
        padding: 28px 28px 40px;
        display: flex;
        flex-direction: column;
        gap: 24px;
        background: var(--fw-paper, #f4f4f1);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .mast {
        display: flex;
        flex-direction: column;
        gap: 10px;
        padding-top: 14px;
        border-top: 4px solid var(--fw-ink, #131416);
      }
      .eyebrow {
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
      .question {
        margin: 0;
        font-size: 17px;
        color: var(--fw-ink-2, #3e3d39);
        max-width: 70ch;
      }
      .track {
        margin: 6px 0 0;
        padding: 0;
        list-style: none;
        display: grid;
        grid-template-columns: repeat(4, minmax(0, 1fr));
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .track li {
        display: flex;
        flex-direction: column;
        gap: 6px;
        position: relative;
      }
      .track li::before {
        content: '';
        position: absolute;
        top: 5px;
        left: 12px;
        right: 0;
        height: 2px;
        background: var(--fw-track, #e6e5e0);
      }
      .track li:last-child::before {
        display: none;
      }
      .track li.done::before {
        background: var(--fw-ink, #131416);
      }
      .track .dot {
        width: 12px;
        height: 12px;
        border-radius: 50%;
        background: var(--fw-panel, #fff);
        box-shadow: inset 0 0 0 2px var(--fw-line-strong, #c9c8c1);
        position: relative;
      }
      .track li.done .dot {
        background: var(--fw-ink, #131416);
        box-shadow: none;
      }
      .track li.done {
        color: var(--fw-ink, #131416);
      }
      .track li.now .dot {
        box-shadow: 0 0 0 3px var(--fw-ink, #131416);
      }
      .next {
        margin: 0;
        font: 12px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .clarify {
        display: flex;
        flex-direction: column;
        gap: 10px;
        padding: 16px 18px;
        border-radius: 14px;
        background: var(--fw-panel-2, #efeeea);
        border: 1px solid var(--fw-ink, #131416);
      }
      .ask {
        margin: 0;
        font-size: 16px;
      }
      .sr {
        position: absolute;
        width: 1px;
        height: 1px;
        overflow: hidden;
        clip: rect(0 0 0 0);
      }
      .cols {
        display: grid;
        grid-template-columns: minmax(0, 1.6fr) minmax(240px, 1fr);
        gap: 28px;
      }
      @container (max-width: 760px) {
        .cols {
          grid-template-columns: minmax(0, 1fr);
        }
      }
      h2 {
        margin: 0 0 8px;
        font-size: 13px;
        font-weight: 600;
      }
      h2 span {
        font-weight: 400;
        color: var(--fw-muted, #5f5d57);
        margin-left: 6px;
      }
      .brief {
        font-size: 15px;
        line-height: 1.55;
        margin-bottom: 16px;
      }
      .queries {
        margin: 0 0 16px;
        padding-left: 20px;
        display: flex;
        flex-direction: column;
        gap: 6px;
      }
      code {
        font: 12px var(--fw-mono, monospace);
        overflow-wrap: anywhere;
      }
      .grid {
        margin: 0;
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(180px, 1fr));
        gap: 12px 20px;
      }
      dt {
        font: 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      dd {
        margin: 2px 0 0;
        font-size: 13px;
      }
      .side {
        display: flex;
        flex-direction: column;
        gap: 12px;
      }
      .box {
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 14px 16px;
        border-radius: 12px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .box.dashed {
        border-style: dashed;
        border-color: var(--fw-line-strong, #c9c8c1);
      }
      .box p {
        margin: 0;
        font-size: 13px;
        white-space: pre-line;
      }
      .bar {
        height: 8px;
        border-radius: 4px;
        background: var(--fw-track, #e6e5e0);
        overflow: hidden;
      }
      .used {
        display: block;
        height: 100%;
        background: var(--fw-ink, #131416);
      }
      .used.over {
        background: var(--fw-ink-2, #3e3d39);
      }
      .txt {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .came-back {
        --bar-h: 12px;
        --bar-gap: 6px;
        border-style: dashed;
        border-color: var(--fw-line-strong, #c9c8c1);
      }
      .budget-head {
        display: flex;
        justify-content: space-between;
        gap: 8px;
      }
      .budget-head b {
        color: var(--fw-ink, #131416);
      }
      .budget-head b.over {
        color: var(--fw-ink, #131416);
      }
      .cells {
        --cell-h: 12px;
      }
      .hand {
        margin: 4px 0 0;
        padding: 0;
        list-style: none;
        display: flex;
        flex-wrap: wrap;
        gap: 6px 0;
      }
      .hand li {
        display: flex;
        flex-direction: column;
        gap: 2px;
        min-width: 0;
      }
      .hand li + li {
        padding-left: 28px;
        position: relative;
      }
      .hand li + li::before {
        content: '→';
        position: absolute;
        left: 8px;
        top: 6px;
        color: var(--fw-muted, #5f5d57);
      }
      .hand .who {
        font: 600 9px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .hand b {
        font-size: 12px;
        font-weight: 600;
      }
      .acts {
        display: flex;
        flex-wrap: wrap;
        gap: 8px;
      }
      .checks {
        margin: 0 0 14px;
        padding: 0;
        list-style: none;
        display: flex;
        flex-wrap: wrap;
        gap: 6px 18px;
        font-size: 13px;
      }
      .checks li {
        display: flex;
        gap: 6px;
        align-items: baseline;
      }
      .mk {
        font: 600 12px var(--fw-mono, monospace);
      }
      .checks .bad {
        color: var(--fw-ink, #131416);
      }
      .samples {
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(min(320px, 100%), 1fr));
        gap: 12px;
      }
      .cell {
        border-radius: 14px;
        overflow: hidden;
        border: 1px solid var(--fw-line, #deddd7);
      }
      .reads {
        display: flex;
        flex-direction: column;
        gap: 12px;
      }
    </style>
  </template>
}

export class ResearchRequest extends CardDef {
  static displayName = 'Research request';

  @field title = contains(StringField);
  /** The one question the request must answer, in a sentence. */
  @field question = contains(StringField);
  @field kind = contains(RequestKindField);
  @field status = contains(RequestStatusField);
  @field priority = contains(PriorityField);
  @field requestedBy = contains(StringField);
  @field requestedAt = contains(DateTimeField);
  @field dueBy = contains(DateTimeField);
  /** Grok doesn't start before this (a scheduled sweep whose window hasn't closed yet). */
  @field notBefore = contains(DateTimeField);
  @field brief = contains(MarkdownField);

  // The spec: what to fetch. Grok follows it exactly.
  @field searchQueries = containsMany(StringField);
  @field accounts = containsMany(StringField);
  @field windowStart = contains(DateTimeField);
  @field windowEnd = contains(DateTimeField);
  @field maxResults = contains(NumberField);
  @field minImpressions = contains(NumberField);
  @field exclusions = containsMany(StringField);
  @field fieldsWanted = containsMany(StringField);

  // The run: written by the agent that claims it.
  @field estimatedCalls = contains(NumberField);
  @field callsUsed = contains(NumberField);
  @field nextAttemptAt = contains(DateTimeField);
  @field claimedBy = contains(StringField);
  @field claimedAt = contains(DateTimeField);
  @field clarificationQuestion = contains(TextAreaField);
  @field clarificationAnswer = contains(TextAreaField);
  @field botNotes = contains(TextAreaField);

  // The delivery: facts about how the rows were fetched. The rows are PostSample cards
  // whose `request` links here.
  @field deliveredBy = contains(StringField);
  @field deliveredAt = contains(DateTimeField);
  @field method = contains(TextAreaField);
  @field queriesRun = containsMany(StringField);
  @field coverageNotes = contains(TextAreaField);
  @field isPartial = contains(BooleanField);
  @field funnel = containsMany(FunnelStep);

  @field samples = linksToMany(() => PostSample, {
    query: {
      filter: { eq: { 'request.id': '$this.id' } },
      page: { size: 100 },
    },
  });
  @field interpretations = linksToMany(() => Interpretation, {
    query: {
      filter: { eq: { 'request.id': '$this.id' } },
      page: { size: 10 },
    },
  });

  @field cardTitle = contains(StringField, {
    computeVia: function (this: ResearchRequest) {
      return this.title ?? 'Untitled request';
    },
  });

  // ── Lifecycle ────────────────────────────────────────────────────────────
  @operation static submit = {
    base: 'transform',
    transformations: bxl`
      assert(.status == "Draft"; "Only a draft can be sent to the agents.");
      .status = "Ready";
    `,
  } satisfies OperationDeclaration;

  @operation static claim = {
    base: 'transform',
    params: { at: StringField },
    input: bxl`. + { at: TEXT(NOW(); "yyyy-mm-dd") + "T" + TEXT(NOW(); "hh:mm:ss") + "Z" }`,
    transformations: bxl`
      assert(.status == "Ready"; "Only a Ready request can be claimed. Someone may have claimed it first.");
      .status = "Claimed";
      .claimedBy = actor();
      .claimedAt = params("at");
    `,
  } satisfies OperationDeclaration;

  @operation static progress = {
    base: 'transform',
    params: {
      callsUsed: NumberField,
      nextAttemptAt: StringField,
      botNotes: StringField,
    },
    transformations: bxl`
      assert(.status == "Claimed"; "Progress is reported only on a claimed request.");
      .callsUsed = params("callsUsed");
      .nextAttemptAt = params("nextAttemptAt");
      .botNotes = params("botNotes");
    `,
  } satisfies OperationDeclaration;

  @operation static askClarification = {
    base: 'transform',
    params: { question: StringField },
    transformations: bxl`
      assert([.status == "Ready", .status == "Claimed"] | any; "Ask while the request is Ready or Claimed.");
      .status = "Needs clarification";
      .clarificationQuestion = params("question");
    `,
  } satisfies OperationDeclaration;

  @operation static answerClarification = {
    base: 'transform',
    params: { answer: StringField },
    transformations: bxl`
      assert(.status == "Needs clarification"; "There is no open question on this request.");
      .status = "Ready";
      .clarificationAnswer = params("answer");
    `,
  } satisfies OperationDeclaration;

  /** One post, delivered as a PostSample linked to this request. The lid names the file. */
  @operation static recordSample = {
    base: 'create',
    of: PostSample,
    params: {
      postUrl: StringField,
      postId: StringField,
      authorHandle: StringField,
      authorName: StringField,
      authorFollowers: NumberField,
      authorMedianViews: NumberField,
      authorBaselineN: NumberField,
      postedAt: StringField,
      capturedAt: StringField,
      text: StringField,
      mediaType: StringField,
      isThread: BooleanField,
      isQuote: BooleanField,
      isReply: BooleanField,
      labeledPaid: BooleanField,
      language: StringField,
      impressions: NumberField,
      likes: NumberField,
      replies: NumberField,
      reposts: NumberField,
      quotes: NumberField,
      bookmarks: NumberField,
      matchedQuery: StringField,
      captureLabel: StringField,
      sourceApi: StringField,
    },
    fill: {
      request: instance('id'),
      triage: 'New',
      postUrl: params('postUrl'),
      postId: params('postId'),
      authorHandle: params('authorHandle'),
      authorName: params('authorName'),
      authorFollowers: params('authorFollowers'),
      authorMedianViews: params('authorMedianViews'),
      authorBaselineN: params('authorBaselineN'),
      postedAt: params('postedAt'),
      capturedAt: params('capturedAt'),
      text: params('text'),
      mediaType: params('mediaType'),
      isThread: params('isThread'),
      isQuote: params('isQuote'),
      isReply: params('isReply'),
      labeledPaid: params('labeledPaid'),
      language: params('language'),
      impressions: params('impressions'),
      likes: params('likes'),
      replies: params('replies'),
      reposts: params('reposts'),
      quotes: params('quotes'),
      bookmarks: params('bookmarks'),
      matchedQuery: params('matchedQuery'),
      captureLabel: params('captureLabel'),
      sourceApi: params('sourceApi'),
    },
  } satisfies OperationDeclaration;

  /** A batch arrived, more to come: the request stays Claimed. */
  @operation static deliverPartial = {
    base: 'transform',
    params: {
      method: StringField,
      coverageNotes: StringField,
      callsUsed: NumberField,
      nextAttemptAt: StringField,
      botNotes: StringField,
    },
    transformations: bxl`
      assert(.status == "Claimed"; "Deliver against a request you have claimed.");
      .method = params("method");
      .coverageNotes = params("coverageNotes");
      .callsUsed = params("callsUsed");
      .nextAttemptAt = params("nextAttemptAt");
      .botNotes = params("botNotes");
    `,
  } satisfies OperationDeclaration;

  @operation static deliver = {
    base: 'transform',
    params: {
      method: StringField,
      coverageNotes: StringField,
      callsUsed: NumberField,
      botNotes: StringField,
      at: StringField,
    },
    input: bxl`. + { at: TEXT(NOW(); "yyyy-mm-dd") + "T" + TEXT(NOW(); "hh:mm:ss") + "Z" }`,
    transformations: bxl`
      assert(.status == "Claimed"; "Deliver against a request you have claimed.");
      .status = "Delivered";
      .deliveredBy = actor();
      .deliveredAt = params("at");
      .method = params("method");
      .coverageNotes = params("coverageNotes");
      .callsUsed = params("callsUsed");
      .botNotes = params("botNotes");
      .nextAttemptAt = null;
    `,
  } satisfies OperationDeclaration;

  /** Metric capture: a later reading of a post already in the realm. lid `<postId>--<yyyymmddThhmm>`. */
  @operation static recordReading = {
    base: 'create',
    of: PostReading,
    params: {
      post: linkTo(PostSample),
      postId: StringField,
      capturedAt: StringField,
      captureLabel: StringField,
      impressions: NumberField,
      likes: NumberField,
      replies: NumberField,
      reposts: NumberField,
      quotes: NumberField,
      bookmarks: NumberField,
    },
    fill: {
      request: instance('id'),
      post: params('post'),
      postId: params('postId'),
      capturedAt: params('capturedAt'),
      captureLabel: params('captureLabel'),
      impressions: params('impressions'),
      likes: params('likes'),
      replies: params('replies'),
      reposts: params('reposts'),
      quotes: params('quotes'),
      bookmarks: params('bookmarks'),
    },
  } satisfies OperationDeclaration;

  /** Engagement check: one account that engaged with the sampled posts, facts only. lid `<request-slug>--<userId>`. */
  @operation static recordEngager = {
    base: 'create',
    of: Engager,
    params: {
      handle: StringField,
      name: StringField,
      userId: StringField,
      accountCreatedAt: StringField,
      followers: NumberField,
      following: NumberField,
      postsCount: NumberField,
      listedCount: NumberField,
      verified: BooleanField,
      defaultAvatar: BooleanField,
      bio: StringField,
      location: StringField,
      likes: NumberField,
      replies: NumberField,
      reposts: NumberField,
      quotes: NumberField,
      postIds: StringField,
      ownedAccounts: StringField,
      firstTouchAt: StringField,
      sampleReply: StringField,
    },
    fill: {
      request: instance('id'),
      handle: params('handle'),
      name: params('name'),
      userId: params('userId'),
      accountCreatedAt: params('accountCreatedAt'),
      followers: params('followers'),
      following: params('following'),
      postsCount: params('postsCount'),
      listedCount: params('listedCount'),
      verified: params('verified'),
      defaultAvatar: params('defaultAvatar'),
      bio: params('bio'),
      location: params('location'),
      likes: params('likes'),
      replies: params('replies'),
      reposts: params('reposts'),
      quotes: params('quotes'),
      postIds: params('postIds'),
      ownedAccounts: params('ownedAccounts'),
      firstTouchAt: params('firstTouchAt'),
      sampleReply: params('sampleReply'),
    },
  } satisfies OperationDeclaration;

  @operation static fail = {
    base: 'transform',
    params: { botNotes: StringField },
    transformations: bxl`
      assert([.status == "Ready", .status == "Claimed"] | any; "Only a Ready or Claimed request can fail.");
      .status = "Failed";
      .botNotes = params("botNotes");
    `,
  } satisfies OperationDeclaration;

  @operation static cancel = {
    base: 'transform',
    params: { note: StringField },
    transformations: bxl`
      assert([.status == "Draft", .status == "Ready", .status == "Claimed", .status == "Needs clarification"] | any; "This request has already finished.");
      .status = "Cancelled";
      .botNotes = params("note");
    `,
  } satisfies OperationDeclaration;

  /** Claude's read, as an Interpretation linked here. Send it with markInterpreted in one batch. */
  @operation static writeInterpretation = {
    base: 'create',
    of: Interpretation,
    params: {
      headline: StringField,
      findings: StringField,
      recommendations: StringField,
      confidence: StringField,
      at: StringField,
    },
    input: bxl`. + { at: TEXT(NOW(); "yyyy-mm-dd") + "T" + TEXT(NOW(); "hh:mm:ss") + "Z" }`,
    fill: {
      request: instance('id'),
      headline: params('headline'),
      findings: params('findings'),
      recommendations: params('recommendations'),
      confidence: params('confidence'),
      interpretedBy: actor(),
      interpretedAt: params('at'),
    },
  } satisfies OperationDeclaration;

  @operation static markInterpreted = {
    base: 'transform',
    transformations: bxl`
      assert(.status == "Delivered"; "Interpret a delivered request.");
      .status = "Interpreted";
    `,
  } satisfies OperationDeclaration;

  static embedded = RequestEmbedded;
  static fitted = RequestFitted;
  static isolated = RequestIsolated;
}

export {
  SampleEmbedded,
  ConversationEmbedded,
  RequestEmbedded,
  InterpretationEmbedded,
};
