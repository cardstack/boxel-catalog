// Critic: an AI judges a piece of work against what it should be, scores it,
// says what to fix, and says when it's good enough. Loop its feedback back
// into the step that made the work and it ends the loop when it passes.
// The work can be words (a brief, a page, code) or a picture (a render, a
// screenshot); what it's checked against can be words (the rows a brief
// rests on, a spec) or a picture (the photo a 3D model copies). Write what
// it judges on in "judge it on"; it always answers with a score from 0 to 1,
// one focus, a few fixes, and what already works.
import {
  CardDef,
  Component,
  field,
  contains,
  linksTo,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import { JsonField } from '@cardstack/base/json-field';
import LLMModelField from '@cardstack/base/llm-model';
import TextAreaField from '@cardstack/base/text-area';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import ImageDef from '@cardstack/base/image-file-def';
import { on } from '@ember/modifier';
import { htmlSafe } from '@ember/template';
import { eq } from '@cardstack/boxel-ui/helpers';
import ScaleIcon from '@cardstack/boxel-icons/scale';
import {
  toDataUrl,
  compressDataUrl,
} from '@cardstack/catalog/6a076d-ai-image-generator/helpers/image';
import { ask, LLM_MODELS, modelLabel } from './design-review';

type Env = {
  commandContext: any;
  store: any;
  round?: number;
  say?: (t: string) => void;
};

// a cheap model with good eyes first; any of the panel's models can judge
export const CRITIC_MODELS = [
  { id: 'google/gemini-3.8-flash', label: 'Gemini 3.8 Flash' },
  ...LLM_MODELS.map((m) => ({ id: m.id, label: m.label })),
];
const DEFAULT_MODEL = CRITIC_MODELS[0].id;

const GENERIC_RULES = `Judge the work against what it should be. Be strict but fair, and specific: name the part and the change.`;

const ANSWER_RULES = `Score it from 0 to 1 overall (0.9 = clearly right, 0.7 = close with visible mistakes, 0.4 = rough, 0.1 = unrelated). If the rules above name aspects, score each of them too.
Then choose ONE focus for the next round: the most important thing that is wrong.
Give up to 4 fixes in that focus only, each naming what to change, with numbers where you can.
Answer with JSON only: {"score": n, "scores": {"aspect": n}, "focus": "...", "fixes": ["..."], "good": "one short sentence on what already works"}.`;

// a picture the AI can see: the image's file, as a small data URL
const seen = new Map<string, string>();
async function pictureOf(img: any) {
  const url: string = img?.url ?? img?.id ?? '';
  if (!url) return '';
  if (seen.has(url)) return seen.get(url)!;
  const data = await toDataUrl(url);
  const small = (await compressDataUrl(data, 400 * 1024)) ?? data;
  seen.set(url, small);
  return small;
}
function jsonIn(text: string) {
  try {
    return JSON.parse(text.slice(text.indexOf('{'), text.lastIndexOf('}') + 1));
  } catch {
    throw new Error('the AI’s answer wasn’t readable');
  }
}
const clip = (s: unknown, n: number) => String(s ?? '').slice(0, n);

class CriticView extends Component<typeof Critic> {
  get pct() {
    const s = this.args.model.score;
    return typeof s === 'number' ? Math.round(s * 100) : null;
  }
  get mark() {
    return Math.round((this.args.model.passMark ?? 0.8) * 100);
  }
  get rows() {
    let s: Record<string, unknown> = {};
    const raw: unknown = this.args.model.scores;
    if (raw && typeof raw === 'object') s = raw as Record<string, unknown>;
    else if (typeof raw === 'string')
      try {
        // saved before scores were JSON
        s = JSON.parse(raw);
      } catch {
        /* none yet */
      }
    return Object.entries(s).map(([k, v]) => ({
      k,
      bar: htmlSafe(`width:${Math.round((Number(v) || 0) * 100)}%`),
    }));
  }
  get model() {
    return this.args.model.aiModel || DEFAULT_MODEL;
  }
  get models() {
    return CRITIC_MODELS;
  }
  setModel = (e: Event) => {
    this.args.model.aiModel = (e.target as HTMLSelectElement).value;
  };
  <template>
    <article class='critic {{if @model.passed "ok"}}' data-critic>
      <header>
        <span class='mark-ic'>⚖</span>
        <strong>Critic</strong>
        <select aria-label='Which AI judges' {{on 'change' this.setModel}}>
          {{#each this.models as |m|}}
            <option
              value={{m.id}}
              selected={{eq m.id this.model}}
            >{{m.label}}</option>
          {{/each}}
        </select>
      </header>
      <div class='head'>
        <div class='big'>{{if this.pct this.pct '—'}}</div>
        <div>
          <div class='lbl'>{{if @model.passed 'Passed' 'Score'}}
            · pass mark
            {{this.mark}}</div>
          {{#if @model.focus}}<div class='focus'>Next:
              {{@model.focus}}</div>{{/if}}
        </div>
      </div>
      {{#each this.rows as |r|}}
        <div class='row'><span>{{r.k}}</span><span class='track'><span
              class='fill'
              style={{r.bar}}
            ></span></span></div>
      {{/each}}
      {{#if @model.feedback}}
        <pre class='fb'>{{@model.feedback}}</pre>
      {{else if @model.criteria}}
        <p class='dim'>{{@model.criteria}}</p>
      {{else}}
        <p class='dim'>Wire in the work (words or a picture) and what it should
          match, then run.</p>
      {{/if}}
    </article>
    <style scoped>
      .critic {
        height: 100%;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 12px;
        background: var(--cc-surface, #16181d);
        color: #e6e8ec;
        font:
          13px/1.4 Inter,
          system-ui,
          sans-serif;
        overflow: auto;
      }
      header {
        display: flex;
        align-items: center;
        gap: 8px;
      }
      .mark-ic {
        color: #fbbf24;
      }
      select {
        margin-left: auto;
        max-width: 50%;
        background: var(--cc-well, #0d0f12);
        color: #c9ced8;
        border: 1px solid #343a46;
        border-radius: 6px;
        font: inherit;
        font-size: 12px;
        padding: 2px 6px;
      }
      .head {
        display: flex;
        gap: 12px;
        align-items: center;
      }
      .big {
        font-size: 40px;
        font-weight: 700;
        line-height: 1;
        color: #fb923c;
        font-variant-numeric: tabular-nums;
      }
      .ok .big {
        color: #4ade80;
      }
      .lbl {
        font-weight: 600;
      }
      .focus,
      .dim {
        color: #9aa3b2;
      }
      .dim {
        margin: 0;
        white-space: pre-wrap;
        max-height: 8em;
        overflow: hidden;
      }
      .row {
        display: grid;
        grid-template-columns: 90px 1fr;
        gap: 8px;
        align-items: center;
        font-size: 12px;
      }
      .track {
        height: 6px;
        border-radius: 3px;
        background: var(--cc-well, #0d0f12);
        overflow: hidden;
      }
      .fill {
        display: block;
        height: 100%;
        background: #f59e0b;
      }
      .fb {
        margin: 0;
        white-space: pre-wrap;
        font: inherit;
        line-height: 1.45;
        color: #d5d9e0;
      }
    </style>
  </template>
}

export class Critic extends CardDef {
  static displayName = 'Critic';
  static icon = ScaleIcon;
  static cascadeKind = 'ai';
  static cascadeHide = ['scores', 'aiModel', 'by'];
  // what a copy without results keeps (its settings); the rest is what a run made
  static cascadeInputs = [
    'subject',
    'criteria',
    'work',
    'picture',
    'against',
    'reference',
    'passMark',
    'aiModel',
  ];
  static cascadeLabels = {
    subject: 'what it is',
    criteria: 'judge it on',
    work: 'the work (words)',
    picture: 'the work (picture)',
    against: 'check it against (words)',
    reference: 'check it against (picture)',
    passMark: 'pass mark (0–1)',
    feedback: 'what to fix',
    passed: 'passed',
  };

  // what the work is meant to be ("a wooden toy robot", "a weekly brief")
  @field subject = contains(TextAreaField);
  // the rules it's judged by; blank = judge it against what it should be
  @field criteria = contains(TextAreaField);
  // the work: words, a picture, or both
  @field work = contains(TextAreaField);
  @field picture = linksTo(ImageDef);
  // what it should match: words, a picture, or both
  @field against = contains(TextAreaField);
  @field reference = linksTo(ImageDef);
  // the score that counts as a pass (0 to 1)
  @field passMark = contains(NumberField);
  // which AI judges (an OpenRouter model id)
  @field aiModel = contains(LLMModelField);
  // out
  @field score = contains(NumberField);
  @field focus = contains(StringField);
  @field feedback = contains(TextAreaField);
  // one score (0 to 1) per aspect; the aspects depend on the criteria
  @field scores = contains(JsonField);
  @field by = contains(StringField);
  // good enough: ends a loop that waits for it
  @field passed = contains(BooleanField, {
    computeVia: function (this: Critic) {
      return (
        typeof this.score === 'number' && this.score >= (this.passMark ?? 0.8)
      );
    },
  });
  @field cardTitle = contains(StringField, {
    computeVia: function () {
      return 'Critic';
    },
  });

  cascadeSummary() {
    return typeof this.score === 'number'
      ? `score ${this.score.toFixed(2)}${this.passed ? ' ✓' : ''}`
      : '';
  }

  async cascadeRun(env: Env) {
    const work = String(this.work ?? '').trim();
    const against = String(this.against ?? '').trim();
    if (!work && !this.picture)
      throw new Error('wire in the work to judge (words or a picture)');
    const content: any[] = [];
    const say = (t: string) => content.push({ type: 'text', text: t });
    if (this.subject?.trim()) say(`WHAT IT IS: ${this.subject.trim()}`);
    if (this.reference) {
      say('THE REFERENCE PICTURE (what it should match):');
      content.push({
        type: 'image_url',
        image_url: { url: await pictureOf(this.reference) },
      });
    }
    if (against) say(`CHECK IT AGAINST:\n${clip(against, 60000)}`);
    if (this.picture) {
      say('THE WORK (picture):');
      content.push({
        type: 'image_url',
        image_url: { url: await pictureOf(this.picture) },
      });
    }
    if (work) say(`THE WORK:\n${clip(work, 60000)}`);
    const model = this.aiModel || DEFAULT_MODEL;
    const meta: { model?: string } = {};
    const system = `${this.criteria?.trim() || GENERIC_RULES}\n\n${ANSWER_RULES}`;
    const out = jsonIn(
      await ask(env as any, model, system, content, {
        json: true,
        maxTokens: 4000,
        meta,
      }),
    );
    this.score = Math.max(0, Math.min(1, Number(out?.score) || 0));
    this.focus = clip(out?.focus, 40);
    this.scores =
      out?.scores && typeof out.scores === 'object' ? out.scores : {};
    const fixes = (Array.isArray(out?.fixes) ? out.fixes : [])
      .slice(0, 4)
      .map((f: unknown) => `- ${clip(f, 240)}`);
    this.feedback = [
      `Focus: ${this.focus || 'overall'}`,
      ...fixes,
      out?.good ? `Keep: ${clip(out.good, 200)}` : '',
    ]
      .filter(Boolean)
      .join('\n');
    const used = meta.model ?? model;
    this.by =
      CRITIC_MODELS.find((m) => used.startsWith(m.id))?.label ??
      modelLabel(used);
    env.say?.(
      this.passed ? 'passed' : `sent back: ${this.focus || 'see the fixes'}`,
    );
  }

  static isolated = CriticView;
  static embedded = CriticView;
  static fitted = CriticView;
}
