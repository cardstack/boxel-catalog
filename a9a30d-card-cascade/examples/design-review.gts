// Design Review: a skill in action, as cards. A card goes in; a panel of
// Personas reviews screenshots of it, each with its own LLM Model and Skills;
// a Synthesizer merges what they said; New Card writes an improved version;
// the loop sends it back to be screenshotted and reviewed again.
//
// LLM Model   a picker on the board: wire its model into a Persona, Synthesizer
//             or New Card (they hold the model id as text)
// Skill section  instructions taken from a skill file (one section of it, or
//             the whole file)
// Screenshot  card → its isolated, embedded and fitted views as pictures
// Persona     one reviewer: a role, what it cares about, a model and skills →
//             a score out of 10 and its fixes
// Synthesizer every Persona's review → one list of fixes, in order, and the
//             average score; "passed" when it reaches the pass mark
// New Card    the card to improve + the fixes → a new version of the card (new
//             code in this workspace; the original is never touched)
// Rounds      every version's screenshots and scores
//
// Nothing here is about mortgages or design in particular: swap the Personas'
// roles and Skills and the same board reviews and rewrites any card.
import {
  CardDef,
  Component,
  field,
  contains,
  linksTo,
  linksToMany,
  realmURL,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import MarkdownDef from '@cardstack/base/markdown-file-def';
import LLMModelField from '@cardstack/base/llm-model';
import TextAreaField from '@cardstack/base/text-area';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import { on } from '@ember/modifier';
import { eq } from '@cardstack/boxel-ui/helpers';
import BrainIcon from '@cardstack/boxel-icons/brain';
import BookIcon from '@cardstack/boxel-icons/book-open-text';
import UserIcon from '@cardstack/boxel-icons/user-round-pen';
import LayersIcon from '@cardstack/boxel-icons/layers';
import SendRequestViaProxyCommand from '@cardstack/boxel-host/tools/send-request-via-proxy';
import SaveCardCommand from '@cardstack/boxel-host/tools/save-card';
import { Screenshot, SHOTS } from './screenshot';

type Env = {
  commandContext: any;
  store: any;
  round?: number;
  rounds?: number;
  say?: (t: string) => void;
};

const pause = (ms: number) => new Promise((r) => setTimeout(r, ms));
export const slug = (s: string) =>
  (s ?? '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '')
    .slice(0, 32) || 'card';

// ---- models -------------------------------------------------------------------

export const LLM_MODELS = [
  {
    id: 'anthropic/claude-opus-5.6',
    label: 'Claude Opus 5.6',
    note: 'strongest Claude · $4 / $20',
  },
  {
    id: 'openai/gpt-6.2-sol',
    label: 'GPT-6.2 Sol',
    note: '#1 on Design Arena · $2 / $10',
  },
  {
    id: 'google/gemini-4-neon',
    label: 'Gemini 4 Neon',
    note: 'newest Gemini, strong eyes · $3 / $15',
  },
  {
    id: 'anthropic/claude-sonnet-5.6',
    label: 'Claude Sonnet 5.6',
    note: 'balanced · $2 / $10',
  },
  {
    id: 'anthropic/claude-haiku-5.5',
    label: 'Claude Haiku 5.5',
    note: 'cheapest Claude · $0.10 / $0.50',
  },
  {
    id: 'google/gemini-4-carbon',
    label: 'Gemini 4 Carbon',
    note: 'Google’s strongest · $4 / $20',
  },
  {
    id: 'google/gemini-4-hydrogen',
    label: 'Gemini 4 Hydrogen',
    note: 'fast Gemini · $1.50 / $7.50',
  },
  {
    id: 'openai/gpt-6.1-terra',
    label: 'GPT-6.1 Terra',
    note: 'cheaper OpenAI · $1 / $5',
  },
  {
    id: 'moonshotai/kimi-k3.1-pro',
    label: 'Kimi K3.1 Pro',
    note: 'open weights · $0.23 / $8.99',
  },
  {
    id: 'qwen/qwen3.8-flash',
    label: 'Qwen 3.8 Flash',
    note: 'very cheap · $0.15 / $0.47',
  },
];
const BACKUP_MODEL = 'anthropic/claude-sonnet-5.6';
export const modelLabel = (id: string | null | undefined) =>
  LLM_MODELS.find((m) => m.id === id)?.label ?? id ?? '';

// one question to one model (and a backup if it doesn't answer). meta gets the
// model that actually answered.
export async function ask(
  env: Env,
  model: string,
  system: string,
  content: any[],
  opts: {
    json?: boolean;
    maxTokens?: number;
    meta?: { model?: string };
    web?: number;
  } = {},
): Promise<string> {
  try {
    return await askOnce(env, [model, BACKUP_MODEL], system, content, opts);
  } catch (e: any) {
    // an empty answer (a thinking model can spend its whole budget thinking):
    // the backup gets one go
    if (!/gave back nothing/.test(String(e?.message)) || model === BACKUP_MODEL)
      throw e;
    env.say?.(
      `${modelLabel(model)} gave back nothing; asking ${modelLabel(BACKUP_MODEL)} instead.`,
    );
    return askOnce(env, [BACKUP_MODEL], system, content, opts);
  }
}
async function askOnce(
  env: Env,
  list: string[],
  system: string,
  content: any[],
  opts: {
    json?: boolean;
    maxTokens?: number;
    meta?: { model?: string };
    web?: number;
  },
) {
  if (!env.commandContext)
    throw new Error('this view can’t reach the AI; run it from its workspace');
  const models = list.filter((m, i, a) => m && a.indexOf(m) === i);
  const result: any = await new SendRequestViaProxyCommand(
    env.commandContext,
  ).execute({
    url: 'https://openrouter.ai/api/v1/chat/completions',
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'X-Title': 'Card Cascade Design Review',
    },
    requestBody: JSON.stringify({
      model: models[0],
      models,
      ...(opts.json ? { response_format: { type: 'json_object' } } : {}),
      // web turns on OpenRouter's web search (that many results)
      ...(opts.web ? { plugins: [{ id: 'web', max_results: opts.web }] } : {}),
      max_tokens: opts.maxTokens ?? 16000,
      temperature: 0.4,
      messages: [
        { role: 'system', content: system },
        { role: 'user', content },
      ],
    }),
  } as any);
  const res = result?.response ?? result;
  if (!(res?.ok ?? true)) throw new Error(`the AI said ${res?.status ?? '?'}`);
  const data =
    typeof res.json === 'function' ? await res.json() : JSON.parse(result.body);
  // the board counts this step's tokens and cost from the reply
  (env as any)?.usage?.(data);
  if (opts.meta) opts.meta.model = String(data?.model ?? models[0]);
  let text = String(data?.choices?.[0]?.message?.content ?? '');
  // with web search on, list the pages it cited (not in JSON answers)
  const cites = (
    Array.isArray(data?.choices?.[0]?.message?.annotations)
      ? data.choices[0].message.annotations
      : []
  )
    .map((a: any) => a?.url_citation)
    .filter((c: any) => c?.url);
  if (
    text &&
    opts.web &&
    !opts.json &&
    cites.length &&
    !text.includes(cites[0].url)
  )
    text += `\n\nSources:\n${cites
      .filter(
        (c: any, i: number, a: any[]) =>
          a.findIndex((d) => d.url === c.url) === i,
      )
      .map((c: any) => `- ${c.title ? `${c.title}: ` : ''}${c.url}`)
      .join('\n')}`;
  if (!text)
    throw new Error(
      data?.error?.message ??
        `the AI gave back nothing${data?.choices?.[0]?.finish_reason ? ` (${data.choices[0].finish_reason})` : ''}`,
    );
  return text;
}
function jsonIn(text: string) {
  try {
    return JSON.parse(text.slice(text.indexOf('{'), text.lastIndexOf('}') + 1));
  } catch {
    throw new Error('the AI’s answer wasn’t readable');
  }
}
// "anthropic/claude-opus-5.6" came back as "anthropic/claude-opus-5.6-20261221"
export const sameModel = (a: string, b: string) =>
  a === b || a.startsWith(b) || b.startsWith(a);

// ---- files ----------------------------------------------------------------------

async function readText(url: string) {
  const res = await fetch(url, {
    headers: { Accept: 'application/vnd.card+source' },
  });
  if (!res.ok)
    throw new Error(`couldn’t read ${url.split('/').pop()} (${res.status})`);
  return res.text();
}
async function dataUrlOf(url: string) {
  const res = await fetch(url);
  if (!res.ok) throw new Error(`couldn’t load a screenshot (${res.status})`);
  const blob = await res.blob();
  return new Promise<string>((resolve, reject) => {
    const r = new FileReader();
    r.onload = () => resolve(String(r.result));
    r.onerror = () => reject(new Error('couldn’t read a screenshot'));
    r.readAsDataURL(blob);
  });
}
export const realmOf = (card: any) => String(card?.[realmURL]?.href ?? '');
// the folder a card's type folder sits in: design-review/Persona/x → design-review/
// the folder a card's type folder sits in (design-review/ for design-review/NewCard/x)
export function homeOf(card: any) {
  const realm = realmOf(card);
  const id = String(card?.id ?? '');
  if (!realm || !id.startsWith(realm)) return '';
  const parts = id.slice(realm.length).split('/');
  return parts
    .slice(0, -2)
    .map((p) => `${p}/`)
    .join('');
}
// load a card by id, waiting for it to be indexed; the error if it won't
export async function loadCard(env: Env, id: string, tries = 14) {
  let last = '';
  for (let i = 0; i < tries; i++) {
    try {
      const got: any = await env.store?.get?.(id);
      if (got instanceof CardDef) return { card: got as CardDef, error: '' };
      if (got)
        last = String(
          got.message ??
            got.errors?.[0]?.detail ??
            got.errors?.[0]?.message ??
            JSON.stringify(got).slice(0, 400),
        );
    } catch (e: any) {
      last = String(e?.message ?? e);
    }
    await pause(1000);
  }
  return { card: undefined, error: last || 'it didn’t load' };
}

// a card's source: its JSON, its module's URL and code, and its class name
export async function sourceOf(card: CardDef) {
  const id = String(card.id ?? '');
  if (!id) throw new Error('the card hasn’t been saved yet');
  const doc = JSON.parse(await readText(`${id}.json`));
  const ref = doc?.data?.meta?.adoptsFrom ?? {};
  if (!ref.module || String(ref.module).startsWith('@'))
    throw new Error('its code isn’t in a workspace this board can read');
  const moduleUrl = new URL(String(ref.module), id).href.replace(/\.gts$/, '');
  const code = await readText(`${moduleUrl}.gts`);
  return { id, doc, moduleUrl, code, className: String(ref.name ?? '') };
}

async function saveCard(card: CardDef, commandContext: any) {
  const realm = realmOf(card);
  if (commandContext && realm)
    await new SaveCardCommand(commandContext).execute({ card, realm } as any);
}

// ---- LLM Model ---------------------------------------------------------------------

export class LlmModel extends CardDef {
  static displayName = 'LLM Model';
  static icon = BrainIcon;
  // an OpenRouter model id
  @field model = contains(LLMModelField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: LlmModel) {
      return modelLabel(this.model || LLM_MODELS[0].id);
    },
  });
  get modelId() {
    return this.model || LLM_MODELS[0].id;
  }
  // wired into a text input (a Persona's model), it hands over its id
  cascadeText() {
    return this.modelId;
  }
  get info() {
    return LLM_MODELS.find((m) => m.id === this.modelId);
  }

  static embedded = class Embedded extends Component<typeof LlmModel> {
    models = LLM_MODELS;
    private timer = 0;
    pick = (e: Event) => {
      this.args.model.model = (e.target as HTMLSelectElement).value;
      clearTimeout(this.timer);
      // on a board, the host only saves the board itself
      this.timer = window.setTimeout(
        () =>
          saveCard(
            this.args.model as LlmModel,
            (this.args.context as any)?.commandContext,
          ).catch(() => undefined),
        700,
      );
    };
    <template>
      <div class='llm'>
        <select data-llm-model {{on 'change' this.pick}} aria-label='Model'>
          {{#each this.models as |o|}}
            <option
              value={{o.id}}
              selected={{eq o.id @model.modelId}}
            >{{o.label}}</option>
          {{/each}}
        </select>
        <p>{{if @model.info @model.info.note @model.modelId}}</p>
      </div>
      <style scoped>
        .llm {
          display: grid;
          gap: 4px;
          padding: 10px;
        }
        select {
          width: 100%;
          padding: 6px 8px;
          border: 1px solid #c9c2b6;
          border-radius: 8px;
          background: #fff;
          color: #1f1b16;
          font: inherit;
          font-size: 14px;
          font-weight: 600;
        }
        p {
          margin: 0;
          color: #6b6257;
          font-size: 12px;
        }
      </style>
    </template>
  };
  static isolated = this.embedded;
  static fitted = class Fitted extends Component<typeof LlmModel> {
    <template>
      <div class='fit'><strong>{{@model.cardTitle}}</strong><span>{{if
            @model.info
            @model.info.note
            ''
          }}</span></div>
      <style scoped>
        .fit {
          height: 100%;
          display: grid;
          align-content: center;
          gap: 2px;
          padding: 10px;
          font-size: 13px;
        }
        span {
          color: #6b6257;
          font-size: 11px;
        }
      </style>
    </template>
  };
}

// ---- Skill section ------------------------------------------------------------------------

// the part of a markdown file under one heading (to the next heading as big or bigger)
export function sectionOf(md: string, heading: string | null | undefined) {
  const want = (heading ?? '').trim().toLowerCase();
  const body = md.replace(/^---\n[\s\S]*?\n---\n/, '');
  if (!want) return body.trim();
  const lines = body.split('\n');
  const start = lines.findIndex(
    (l) =>
      /^#{1,6}\s/.test(l) &&
      l
        .replace(/^#+\s*/, '')
        .trim()
        .toLowerCase()
        .startsWith(want),
  );
  if (start < 0) throw new Error(`there’s no “${heading}” section`);
  const level = lines[start].match(/^#+/)![0].length;
  let end = lines.length;
  for (let i = start + 1; i < lines.length; i++) {
    const m = lines[i].match(/^(#{1,6})\s/);
    if (m && m[1].length <= level) {
      end = i;
      break;
    }
  }
  return lines.slice(start, end).join('\n').trim();
}

// One section of a skill file, for a prompt. Not Boxel's own Skill card (which
// the AI assistant loads): this cuts a heading out of any markdown file.
export class SkillSection extends CardDef {
  static displayName = 'Skill section';
  static icon = BookIcon;
  // a skill file (markdown) in any workspace you can read
  @field file = linksTo(MarkdownDef);
  // which section to use (its heading); blank uses the whole file
  @field section = contains(StringField);
  // who wrote it, or where it came from
  @field source = contains(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: SkillSection) {
      const s = (this.section ?? '').replace(/[⭐].*$/, '').trim();
      return (
        s || String((this.file as any)?.name ?? 'Skill').replace(/\.md$/, '')
      );
    },
  });
  get fileName() {
    return String(
      (this.file as any)?.name ??
        (this.file as any)?.id?.split('/').pop() ??
        '',
    );
  }
  // the instructions, cut down to fit a prompt
  async text() {
    const url = (this.file as any)?.url ?? (this.file as any)?.id;
    if (!url) throw new Error(`the Skill “${this.cardTitle}” has no file`);
    const t = sectionOf(await readText(url), this.section);
    return t.length > 16000 ? `${t.slice(0, 16000)}\n…(cut short)` : t;
  }

  static embedded = class Embedded extends Component<typeof SkillSection> {
    <template>
      <div class='skill'>
        <strong>{{@model.cardTitle}}</strong>
        <span>{{@model.fileName}}{{#if @model.source}}
            ·
            {{@model.source}}{{/if}}</span>
      </div>
      <style scoped>
        .skill {
          display: grid;
          gap: 2px;
          padding: 10px;
          font-size: 13px;
          line-height: 1.3;
        }
        span {
          color: #6b6257;
          font-size: 12px;
        }
      </style>
    </template>
  };
  static isolated = this.embedded;
  static fitted = this.embedded;
}

export async function skillsText(skills: SkillSection[] | null | undefined) {
  const out: string[] = [];
  for (const s of (skills ?? []).filter(Boolean))
    out.push(`### Skill: ${s.cardTitle}\n\n${await s.text()}`);
  return out.join('\n\n');
}
// a model id, or (from a board wired the old way) an LLM Model card
export const llmOf = (
  l: string | LlmModel | null | undefined,
  fallback: string,
) => (typeof l === 'string' ? l : l?.modelId) || fallback;

// ---- Persona -------------------------------------------------------------------------

const PERSONA_RULES = `Review what you SEE in the screenshots: the card's isolated view (full page), its embedded view, and its fitted tile at 400×300. The code is there so you can name exact changes; never praise or fault code you can't see the effect of.
Be strict: 9 or more is award-level work, 7 is competent, 5 is plain.
Answer with JSON only: {"score": number 0-10 with one decimal, "verdict": "one sentence", "keep": ["what works, max 3"], "fixes": [{"what": "the problem", "how": "the concrete change", "why": "why it matters to you"}]}. At most 5 fixes, most important first.`;

export class Persona extends CardDef {
  static displayName = 'Persona';
  static icon = UserIcon;
  // who this reviewer is
  @field role = contains(StringField);
  // what they care about, in their own words
  @field focus = contains(TextAreaField);
  // a Screenshot of the card with every view (isolated, embedded, fitted)
  @field screenshot = linksTo(Screenshot);
  @field llm = contains(LLMModelField);
  @field skills = linksToMany(SkillSection);
  // out: their score out of 10, and the review
  @field score = contains(NumberField);
  @field review = contains(TextAreaField);
  @field verdict = contains(StringField);
  @field by = contains(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Persona) {
      return this.role || 'Persona';
    },
  });
  static cascadeHide = ['by', 'verdict'];
  // what a copy without results keeps (its settings); the rest is what a run made
  static cascadeInputs = ['role', 'focus', 'screenshot', 'llm', 'skills'];

  get scoreText() {
    return typeof this.score === 'number' ? this.score.toFixed(1) : '–';
  }
  get modelName() {
    return modelLabel(llmOf(this.llm, LLM_MODELS[0].id));
  }
  get skillNames() {
    return (this.skills ?? []).filter(Boolean).map((s) => s.cardTitle);
  }

  cascadeSummary() {
    return typeof this.score === 'number'
      ? `${this.scoreText}/10 (${this.by || this.modelName})`
      : '';
  }

  async cascadeRun(env: Env) {
    const shot = this.screenshot as Screenshot | undefined;
    if (!shot?.isolated) throw new Error('there are no screenshots to review');
    const model = llmOf(this.llm, LLM_MODELS[0].id);
    const system = `You are the ${this.role || 'reviewer'} on a design review panel.\n${this.focus ?? ''}\n\n${await skillsText(this.skills)}\n\n${PERSONA_RULES}`;
    const content: any[] = [
      {
        type: 'text',
        text: `The card: ${(shot.card as any)?.cardTitle ?? ''}. Images in order: isolated, embedded, fitted.`,
      },
    ];
    for (const s of SHOTS) {
      const img: any = (shot as any)[s.name];
      if (img?.url)
        content.push({
          type: 'image_url',
          image_url: { url: await dataUrlOf(img.url) },
        });
    }
    // its code, so reviewers can name exact fixes
    let code = '';
    try {
      code = shot.card ? (await sourceOf(shot.card as CardDef)).code : '';
    } catch {
      /* code in a workspace this board can't read: the pictures will do */
    }
    if (code)
      content.push({ type: 'text', text: `CODE:\n${code.slice(0, 40000)}` });
    const meta: { model?: string } = {};
    const out = jsonIn(
      await ask(env, model, system, content, { json: true, meta }),
    );
    const score = Math.max(0, Math.min(10, Number(out?.score)));
    if (!Number.isFinite(score)) throw new Error('the review had no score');
    this.score = Math.round(score * 10) / 10;
    this.verdict = String(out?.verdict ?? '').slice(0, 300);
    const keep = (Array.isArray(out?.keep) ? out.keep : []).map(
      (k: any) => `+ ${k}`,
    );
    const fixes = (Array.isArray(out?.fixes) ? out.fixes : [])
      .slice(0, 5)
      .map(
        (f: any, i: number) =>
          `${i + 1}. ${f?.what ?? ''} → ${f?.how ?? ''}${f?.why ? ` (${f.why})` : ''}`,
      );
    this.review = [
      `${this.scoreText}/10 · ${this.verdict}`,
      ...keep,
      ...fixes,
    ].join('\n');
    this.by = modelLabel(meta.model ?? model);
    if (meta.model && !sameModel(meta.model, model))
      env.say?.(
        `${modelLabel(model)} didn’t answer, so ${modelLabel(meta.model)} stood in.`,
      );
  }

  static embedded = class Embedded extends Component<typeof Persona> {
    <template>
      <div class='persona'>
        <header>
          <div>
            <strong>{{@model.role}}</strong>
            <span class='who'>{{@model.modelName}}{{#if @model.by}}{{#unless
                  (eq @model.by @model.modelName)
                }} (answered by {{@model.by}}){{/unless}}{{/if}}</span>
          </div>
          <span
            class='score {{if @model.score "on"}}'
          >{{@model.scoreText}}</span>
        </header>
        {{#if @model.focus}}<p class='focus'>{{@model.focus}}</p>{{/if}}
        <div class='pills'>
          {{#each @model.skillNames as |n|}}<span
              class='pill'
            >{{n}}</span>{{/each}}
        </div>
        {{#if @model.verdict}}<p class='verdict'>{{@model.verdict}}</p>{{/if}}
        {{#if @model.review}}
          <details>
            <summary>The whole review</summary>
            <pre>{{@model.review}}</pre>
          </details>
        {{/if}}
      </div>
      <style scoped>
        .persona {
          display: grid;
          gap: 8px;
          padding: 10px;
          font-size: 13px;
        }
        header {
          display: flex;
          justify-content: space-between;
          align-items: start;
          gap: 8px;
        }
        header div {
          display: grid;
        }
        strong {
          font-size: 15px;
        }
        .who {
          color: #6b6257;
          font-size: 12px;
        }
        .score {
          min-width: 44px;
          padding: 4px 8px;
          border-radius: 8px;
          background: #ece9e3;
          color: #6b6257;
          font-size: 18px;
          font-weight: 700;
          text-align: center;
          font-variant-numeric: tabular-nums;
        }
        .score.on {
          background: #1f1b16;
          color: #fff;
        }
        .focus {
          margin: 0;
          color: #4b443b;
          line-height: 1.4;
        }
        .pills {
          display: flex;
          flex-wrap: wrap;
          gap: 4px;
        }
        .pill {
          padding: 2px 8px;
          border-radius: 999px;
          background: #e6dcff;
          color: #3a2470;
          font-size: 11px;
        }
        .verdict {
          margin: 0;
          font-weight: 600;
          line-height: 1.4;
        }
        summary {
          cursor: pointer;
          color: #4b443b;
        }
        pre {
          max-height: 220px;
          overflow: auto;
          margin: 6px 0 0;
          white-space: pre-wrap;
          font: inherit;
          font-size: 12px;
          line-height: 1.45;
        }
      </style>
    </template>
  };
  static isolated = this.embedded;
  static fitted = class Fitted extends Component<typeof Persona> {
    <template>
      <div class='fit'><strong>{{@model.role}}</strong><span
        >{{@model.scoreText}}</span></div>
      <style scoped>
        .fit {
          height: 100%;
          display: flex;
          justify-content: space-between;
          align-items: center;
          padding: 10px;
        }
        span {
          font-size: 20px;
          font-weight: 700;
        }
      </style>
    </template>
  };
}

// ---- Synthesizer ------------------------------------------------------------------------

const SYNTH_RULES = `You merge a design review panel's reviews into ONE list of changes for the person who will rewrite the card.
Resolve conflicts between reviewers using your skills. Merge duplicates. Drop anything nobody can see in the screenshots.
Answer with JSON only: {"verdict": "one sentence", "fixes": [{"what": "...", "how": "a concrete change to make in the code", "from": ["which reviewers asked"]}], "keep": ["what must not change"]}. At most 6 fixes, most important first.`;

export class Synthesizer extends CardDef {
  static displayName = 'Synthesizer';
  static icon = LayersIcon;
  @field personas = linksToMany(Persona);
  @field llm = contains(LLMModelField);
  @field skills = linksToMany(SkillSection);
  // the average score (out of 10) that counts as done
  @field passMark = contains(NumberField);
  // out
  @field feedback = contains(TextAreaField);
  @field score = contains(NumberField);
  @field passed = contains(BooleanField);
  @field verdict = contains(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Synthesizer) {
      return 'Synthesizer';
    },
  });
  static cascadeHide = ['verdict'];
  // what a copy without results keeps (its settings); the rest is what a run made
  static cascadeInputs = ['personas', 'llm', 'skills', 'passMark'];

  get mark() {
    return typeof this.passMark === 'number' && this.passMark > 0
      ? this.passMark
      : 8.5;
  }
  get scoreText() {
    return typeof this.score === 'number' ? this.score.toFixed(1) : '–';
  }
  cascadeSummary() {
    return typeof this.score === 'number'
      ? `average ${this.scoreText}/10${this.passed ? ' · passed' : ''}`
      : '';
  }

  async cascadeRun(env: Env) {
    const people = (this.personas ?? []).filter(
      (p) => p && typeof p.score === 'number',
    );
    if (!people.length) throw new Error('no Persona has reviewed yet');
    const avg = people.reduce((s, p) => s + (p.score ?? 0), 0) / people.length;
    this.score = Math.round(avg * 10) / 10;
    this.passed = this.score >= this.mark;
    const model = llmOf(this.llm, 'anthropic/claude-sonnet-5.6');
    const system = `${SYNTH_RULES}\n\n${await skillsText(this.skills)}`;
    const reviews = people
      .map(
        (p) =>
          `## ${p.role} (${p.by || p.modelName}) · ${p.scoreText}/10\n${p.review ?? ''}`,
      )
      .join('\n\n');
    const out = jsonIn(
      await ask(
        env,
        model,
        system,
        [{ type: 'text', text: `REVIEWS:\n\n${reviews}` }],
        { json: true },
      ),
    );
    this.verdict = String(out?.verdict ?? '').slice(0, 300);
    const fixes = (Array.isArray(out?.fixes) ? out.fixes : [])
      .slice(0, 6)
      .map(
        (f: any, i: number) =>
          `${i + 1}. ${f?.what ?? ''} → ${f?.how ?? ''}${Array.isArray(f?.from) && f.from.length ? ` [${f.from.join(', ')}]` : ''}`,
      );
    const keep = (Array.isArray(out?.keep) ? out.keep : []).map(
      (k: any) => `- ${k}`,
    );
    this.feedback = [
      `Panel average ${this.scoreText}/10. ${this.verdict}`,
      'FIX, in this order:',
      ...fixes,
      ...(keep.length ? ['KEEP:', ...keep] : []),
    ].join('\n');
  }

  static embedded = class Embedded extends Component<typeof Synthesizer> {
    <template>
      <div class='synth'>
        <header>
          <span
            class='score {{if @model.passed "pass"}}'
          >{{@model.scoreText}}</span>
          <div>
            <strong>{{if @model.passed 'Passed' 'Panel average'}}</strong>
            <span class='mark'>pass mark {{@model.mark}}</span>
          </div>
        </header>
        {{#if @model.feedback}}<pre>{{@model.feedback}}</pre>{{else}}<p
            class='mark'
          >The panel’s merged fixes appear here.</p>{{/if}}
      </div>
      <style scoped>
        .synth {
          display: grid;
          gap: 8px;
          padding: 10px;
          font-size: 13px;
        }
        header {
          display: flex;
          gap: 10px;
          align-items: center;
        }
        header div {
          display: grid;
        }
        .score {
          padding: 6px 10px;
          border-radius: 8px;
          background: #1f1b16;
          color: #fff;
          font-size: 22px;
          font-weight: 700;
          font-variant-numeric: tabular-nums;
        }
        .score.pass {
          background: #15803d;
        }
        .mark {
          margin: 0;
          color: #6b6257;
          font-size: 12px;
        }
        pre {
          max-height: 300px;
          overflow: auto;
          margin: 0;
          white-space: pre-wrap;
          font: inherit;
          font-size: 12px;
          line-height: 1.45;
        }
      </style>
    </template>
  };
  static isolated = this.embedded;
  static fitted = class Fitted extends Component<typeof Synthesizer> {
    <template>
      <div class='fit'>Synthesizer · {{@model.scoreText}}</div>
      <style scoped>
        .fit {
          height: 100%;
          display: grid;
          place-items: center;
          font-weight: 700;
        }
      </style>
    </template>
  };
}

// ---- New Card -----------------------------------------------------------------------------

export const NEW_CARD_RULES = `You rewrite a Boxel card's .gts file to make the changes a review panel asked for.
Make the requested changes in their order. Leave alone what nobody objected to.
Return the WHOLE new file. Answer in exactly this shape and nothing else:
NOTES: one sentence on what you changed
\`\`\`gts
...the whole file...
\`\`\``;

// why a module won't load: its own compile error, with the lines around it
export async function whyNot(
  moduleUrl: string,
  fallback: string,
  code: string,
) {
  let why = fallback;
  try {
    const res = await fetch(moduleUrl);
    if (!res.ok)
      why = (await res.text()).replace(/\s+/g, ' ').slice(0, 500) || fallback;
  } catch {
    /* keep the card's error */
  }
  const at = why.match(/:(\d+):(\d+)/);
  if (at) {
    const line = Number(at[1]);
    const lines = code.split('\n');
    const near = lines
      .slice(Math.max(0, line - 6), line + 3)
      .map(
        (l, i) =>
          `${Math.max(1, line - 5) + i}${Math.max(1, line - 5) + i === line ? ' >>' : '   '} ${l}`,
      )
      .join('\n');
    why += `\nTHE LINES AROUND IT:\n${near}`;
  }
  return why.slice(0, 1600);
}

export function codeIn(text: string) {
  const blocks = [...text.matchAll(/```[a-z]*\n([\s\S]*?)```/g)].map(
    (m) => m[1],
  );
  // a long answer can stop before its closing fence
  const open = text.match(/```[a-z]*\n([\s\S]*)$/);
  if (!blocks.length && open) blocks.push(open[1]);
  const code =
    blocks.sort((a, b) => b.length - a.length)[0] ??
    (/^\s*import\s/.test(text) ? text : '');
  return code.trim();
}
