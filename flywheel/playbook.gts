// Flywheel playbook: the techniques we post by, each with a verdict that the evidence can change.
import {
  CardDef,
  Component,
  field,
  contains,
  linksToMany,
  getComponent,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import TextAreaField from '@cardstack/base/text-area';
import MarkdownField from '@cardstack/base/markdown';
import {
  operation,
  operations,
  params,
  card,
  linkTo,
  bxl,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { eq } from '@cardstack/boxel-ui/helpers';
import { Callout } from '@cardstack/pretui/components/callout';
import { PostSample } from './research';
import {
  PillarField,
  VerdictField,
  MetricField,
  VERDICTS,
  VERDICT_MARK,
} from './shared';
import { SignalChip } from './kit/signal-chip';
import { play as playSignal } from './kit/signal';

class PlayBase extends Component<typeof Play> {
  cmp = (c: CardDef) => getComponent(c);
  get verdict() {
    return this.args.model.verdict ?? 'Untested';
  }
  get mark() {
    return VERDICT_MARK[this.verdict] ?? '?';
  }
  get num() {
    return String(this.args.model.code ?? '').replace(/^T0?/, '') || '·';
  }
  get evidence(): PostSample[] {
    return ((this.args.model.evidence ?? []) as PostSample[]).filter(Boolean);
  }
  get evidenceCount() {
    return this.evidence.length || this.args.model.evidenceCount || 0;
  }
  get sig() {
    return playSignal({
      verdict: this.verdict,
      evidenceCount: this.evidenceCount,
    });
  }
  get challenged() {
    return this.verdict === 'Challenged';
  }
}

const PILLAR_SHORT: Record<string, string> = {
  'Hook & copy': 'Hook',
  Amplification: 'Amplify',
  Cadence: 'Cadence',
  Algorithm: 'Algorithm',
  'Proof & narrative': 'Proof',
  Listening: 'Listening',
  'Paid creative': 'Paid ads',
};
const VERDICT_KEY: Record<string, string> = {
  'Holds up': 'ok',
  Challenged: 'bad',
  Untested: 'untested',
  Parked: 'parked',
  'Always on': 'rule',
};

// The technique as a tab: a dark spine with its code, then the claim and what the evidence says.
class PlayEmbedded extends PlayBase {
  get pillarShort() {
    return (
      PILLAR_SHORT[this.args.model.pillar ?? ''] ?? this.args.model.pillar ?? ''
    );
  }
  get vkey() {
    return VERDICT_KEY[this.verdict] ?? 'untested';
  }
  <template>
    <article class='play'>
      <div class='tab'><span class='code'>{{@model.code}}</span><span
          class='pillar'
        >{{this.pillarShort}}</span></div>
      <div class='body'>
        <div class='head'><h3>{{@model.name}}</h3><SignalChip
            @signal={{this.sig}}
          /></div>
        <div class='verdict'>
          <span
            class='mark v-{{this.vkey}}'
            aria-hidden='true'
          >{{this.mark}}</span>
          <span class='vname'>{{this.verdict}}</span>
          {{#if @model.verdictNote}}<span
              class='note'
            >{{@model.verdictNote}}</span>{{/if}}
        </div>
      </div>
    </article>
    <style scoped>
      .play {
        display: flex;
        min-height: 100%;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .tab {
        flex: none;
        width: 64px;
        padding: 14px 0;
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 6px;
        background: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
      }
      .code {
        font: 500 18px/1 var(--fw-display, sans-serif);
        letter-spacing: -0.03em;
      }
      .pillar {
        font: 600 8px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        opacity: 0.75;
        text-align: center;
      }
      .body {
        flex: 1;
        min-width: 0;
        padding: 14px 16px;
        display: flex;
        flex-direction: column;
        gap: 8px;
      }
      .head {
        display: flex;
        justify-content: space-between;
        align-items: flex-start;
        gap: 8px;
      }
      h3 {
        margin: 0;
        font-size: 15px;
        font-weight: 600;
        line-height: 1.3;
      }
      .verdict {
        display: flex;
        align-items: flex-start;
        gap: 8px;
      }
      .mark {
        flex: none;
        width: 18px;
        height: 18px;
        border-radius: 50%;
        box-sizing: border-box;
        display: inline-flex;
        align-items: center;
        justify-content: center;
        font: 700 11px var(--fw-sans, sans-serif);
      }
      .v-ok {
        background: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
      }
      .v-bad {
        border: 2px solid var(--fw-ink, #131416);
      }
      .v-untested {
        border: 1.5px dashed var(--fw-line-strong, #c9c8c1);
        color: var(--fw-muted, #5f5d57);
      }
      .v-parked {
        background: var(--fw-track, #e6e5e0);
        color: var(--fw-muted, #5f5d57);
      }
      .v-rule {
        border: 2px solid var(--fw-ink, #131416);
        border-radius: 4px;
      }
      .vname {
        flex: none;
        padding-top: 3px;
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        white-space: nowrap;
      }
      .note {
        font-size: 12px;
        line-height: 1.45;
        color: var(--fw-muted, #5f5d57);
      }
    </style>
  </template>
}

class PlayFitted extends PlayBase {
  <template>
    <div class='fit'>
      <div class='tab'><span>T</span>{{this.num}}</div>
      <div class='main'>
        <span class='verdict'><SignalChip @signal={{this.sig}} @size='dot' />
          {{this.mark}}
          {{this.verdict}}</span>
        <b class='name'>{{@model.name}}</b>
      </div>
    </div>
    <style scoped>
      .fit {
        width: 100%;
        height: 100%;
        display: grid;
        grid-template-columns: 40px minmax(0, 1fr);
        overflow: hidden;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .tab {
        display: flex;
        flex-direction: column;
        align-items: center;
        padding-top: 10px;
        background: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
        font: 500 18px/1 var(--fw-display, sans-serif);
      }
      .tab span {
        font: 600 8px var(--fw-mono, monospace);
        opacity: 0.7;
      }
      .main {
        display: flex;
        flex-direction: column;
        gap: 4px;
        padding: 10px 12px;
        min-width: 0;
        overflow: hidden;
      }
      .verdict {
        font: 10px var(--fw-mono, monospace);
        text-transform: uppercase;
        letter-spacing: 0.06em;
        color: var(--fw-muted, #5f5d57);
        white-space: nowrap;
      }
      .name {
        font-size: 13px;
        line-height: 1.3;
        display: -webkit-box;
        -webkit-line-clamp: 3;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      @container fitted-card (height < 70px) {
        .tab {
          padding-top: 0;
          justify-content: center;
        }
        .tab span,
        .verdict {
          display: none;
        }
        .name {
          -webkit-line-clamp: 1;
          align-self: center;
        }
        .main {
          justify-content: center;
        }
      }
    </style>
  </template>
}

class PlayIsolated extends PlayBase {
  @tracked busy = false;
  @tracked error = '';
  get verdicts() {
    return VERDICTS.map((v) => ({ v, mark: VERDICT_MARK[v] }));
  }
  setVerdict = async (verdict: string) => {
    this.busy = true;
    this.error = '';
    try {
      await (operations(this.args.model) as any).setVerdict({
        verdict,
        note: '',
      });
    } catch (e: any) {
      this.error = e?.message ?? String(e);
    } finally {
      this.busy = false;
    }
  };
  <template>
    <article class='sheet'>
      <div class='tab'><span>TECHNIQUE</span>{{@model.code}}</div>
      <div class='page'>
        <span class='eyebrow'>{{@model.pillar}}
          · moves
          {{@model.targetMetric}}</span>
        <h1>{{@model.name}}</h1>
        <span class='sigline'><SignalChip
            @signal={{this.sig}}
            @show='why'
          /></span>
        <p class='rule'>{{@model.rule}}</p>
        <div class='verdicts' role='group' aria-label='Verdict'>
          {{#each this.verdicts as |v|}}
            <button
              type='button'
              class='v {{if (eq v.v this.verdict) "on"}}'
              aria-pressed={{if (eq v.v this.verdict) 'true' 'false'}}
              disabled={{this.busy}}
              {{on 'click' (fn this.setVerdict v.v)}}
            ><b>{{v.mark}}</b> {{v.v}}</button>
          {{/each}}
        </div>
        {{#if @model.verdictNote}}<p
            class='vnote'
          >{{@model.verdictNote}}</p>{{/if}}
        {{#if this.error}}<Callout
            @tone='danger'
          >{{this.error}}</Callout>{{/if}}
        <div class='two'>
          {{#if @model.why}}<section><h2>Why it works</h2><p
              >{{@model.why}}</p></section>{{/if}}
          {{#if @model.avoid}}<section><h2>Avoid</h2><p
              >{{@model.avoid}}</p></section>{{/if}}
        </div>
        {{#if @model.howToApply}}<section class='how'><h2>How to apply</h2><@fields.howToApply
            /></section>{{/if}}
        {{#if this.evidence.length}}
          <section>
            <h2>Evidence from X</h2>
            <div class='ev'>
              {{#each this.evidence key='id' as |p|}}
                <div class='cell'>{{#let (this.cmp p) as |C|}}<C
                      @format='embedded'
                      @displayContainer={{false}}
                    />{{/let}}</div>
              {{/each}}
            </div>
          </section>
        {{/if}}
      </div>
    </article>
    <style scoped>
      .sheet {
        container-type: inline-size;
        max-width: 960px;
        margin: 0 auto;
        display: grid;
        grid-template-columns: 76px minmax(0, 1fr);
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
        min-height: 100%;
      }
      .tab {
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 6px;
        padding-top: 26px;
        background: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
        font: 500 26px/1 var(--fw-display, sans-serif);
        letter-spacing: -0.03em;
      }
      .tab span {
        writing-mode: vertical-rl;
        transform: rotate(180deg);
        font: 600 9px var(--fw-mono, monospace);
        letter-spacing: 0.2em;
        opacity: 0.6;
        order: 2;
        margin-top: 10px;
      }
      .page {
        padding: 26px 30px 40px;
        display: flex;
        flex-direction: column;
        gap: 16px;
        min-width: 0;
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
      .sigline {
        display: flex;
        align-items: center;
        gap: 8px;
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .rule {
        margin: 0;
        font-size: 18px;
        line-height: 1.5;
        text-wrap: pretty;
      }
      .verdicts {
        display: flex;
        flex-wrap: wrap;
        gap: 6px;
      }
      .v {
        height: 32px;
        padding: 0 12px;
        border-radius: 999px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font: 500 12px var(--fw-sans, sans-serif);
        cursor: pointer;
      }
      .v b {
        font-family: var(--fw-mono, monospace);
      }
      .v.on {
        background: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
        border-color: var(--fw-ink, #131416);
      }
      .vnote {
        margin: 0;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .two {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(240px, 1fr));
        gap: 20px;
      }
      h2 {
        margin: 0 0 6px;
        font-size: 13px;
        font-weight: 600;
      }
      section p {
        margin: 0;
        font-size: 14px;
        line-height: 1.55;
        color: var(--fw-ink-2, #3e3d39);
      }
      .how {
        font-size: 14px;
        line-height: 1.55;
        padding: 14px 16px;
        border-radius: 12px;
        background: var(--fw-sunk, #fafaf8);
        border: 1px solid var(--fw-line, #deddd7);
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
      @container (max-width: 560px) {
        .sheet {
          grid-template-columns: 44px minmax(0, 1fr);
        }
        .page {
          padding: 18px 16px 28px;
        }
      }
    </style>
  </template>
}

export class Play extends CardDef {
  static displayName = 'Play';

  @field code = contains(StringField);
  @field name = contains(StringField);
  @field pillar = contains(PillarField);
  @field verdict = contains(VerdictField);
  @field verdictNote = contains(StringField);
  @field rule = contains(TextAreaField);
  @field why = contains(TextAreaField);
  @field avoid = contains(TextAreaField);
  @field howToApply = contains(MarkdownField);
  @field targetMetric = contains(MetricField);
  /** How many sources backed it when it was written (bookmarks, threads, docs). */
  @field evidenceCount = contains(NumberField);
  @field evidence = linksToMany(() => PostSample);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: Play) {
      return `${this.code ?? 'T?'} ${this.name ?? ''}`.trim();
    },
  });

  @operation static setVerdict = {
    base: 'transform',
    params: { verdict: StringField, note: StringField },
    transformations: bxl`
      assert(["Holds up", "Challenged", "Untested", "Parked", "Always on"] | any(. == params("verdict")); "Verdict must be Holds up, Challenged, Untested, Parked or Always on.");
      .verdict = params("verdict");
      .verdictNote = params("note");
    `,
  } satisfies OperationDeclaration;

  @operation static addEvidence = {
    base: 'transform',
    params: { post: linkTo(PostSample) },
    assert: {
      unique: 'evidence',
      by: params('post'),
      snapshot: true,
      message: 'Already evidence for this play.',
    },
    append: { to: 'evidence', value: card(params('post')) },
  } satisfies OperationDeclaration;

  static embedded = PlayEmbedded;
  static fitted = PlayFitted;
  static isolated = PlayIsolated;
}
