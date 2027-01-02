// AI Action: one card for an AI step in the middle of a board.
// Words come in (and, if you like, a picture to look at and skills to follow),
// an answer goes out. Four ways to answer:
//   words   – a plain answer
//   list    – one thing per line (feeds a For each frame, or a Checkpoint)
//   fields  – JSON with the fields you name (one per line: "name: what it is")
//   picture – makes a picture and saves it in the workspace
// It goes through the workspace's AI proxy (OpenRouter), so nobody needs a key,
// and the board counts its tokens and cost. Wave 2 of Card Cascade's commands.
import {
  CardDef,
  Component,
  field,
  contains,
  linksTo,
  linksToMany,
  FileDef,
  realmURL,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import LLMModelField from '@cardstack/base/llm-model';
import TextAreaField from '@cardstack/base/text-area';
import ImageDef from '@cardstack/base/image-file-def';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { tracked } from '@glimmer/tracking';
import { eq } from '@cardstack/boxel-ui/helpers';
import SparklesIcon from '@cardstack/boxel-icons/sparkles';
import SendRequestViaProxyCommand from '@cardstack/boxel-host/tools/send-request-via-proxy';
import WriteBinaryFileCommand from '@cardstack/boxel-host/tools/write-binary-file';
import SaveCardCommand from '@cardstack/boxel-host/tools/save-card';
import {
  toDataUrl,
  compressDataUrl,
  parseDataUrl,
} from '@cardstack/catalog/6a076d-ai-image-generator/helpers/image';
import {
  ask,
  LLM_MODELS,
  modelLabel,
  SkillSection,
  skillsText,
} from './design-review';
import { MODELS as PICTURE_MODELS } from './image-generator';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import { fileText, fileNameOf, isPictureFile } from './documents';
import {
  attributesSchema,
  currentValues,
  refOf,
  titleOf as cardTitleOf,
} from './card-shapes';

type Env = {
  commandContext: any;
  store: any;
  round?: number;
  rounds?: number;
  say?: (t: string) => void;
  usage?: (reply: any) => void;
};

export const ASK_MODES = [
  { id: 'words', label: 'Words', hint: 'A plain answer' },
  { id: 'list', label: 'List', hint: 'One thing per line' },
  { id: 'fields', label: 'Fields', hint: 'JSON with the fields you name' },
  { id: 'picture', label: 'Picture', hint: 'Makes a picture' },
] as const;
type Mode = (typeof ASK_MODES)[number]['id'];

const DEFAULT_TEXT_MODEL = 'google/gemini-4-hydrogen';
const modeOf = (m: string | null | undefined): Mode =>
  (ASK_MODES.find((x) => x.id === m)?.id ?? 'words') as Mode;
const slug = (s: string) =>
  (s ?? '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '')
    .slice(0, 40) || 'picture';
const isPicture = (f: any) =>
  /\.(png|jpe?g|webp|gif)$/i.test(String(f?.name ?? f?.url ?? f?.id ?? ''));

// what the model is told, per mode, after the person's own instructions
function rulesFor(mode: Mode, shape: string, many = 1) {
  if (mode === 'list')
    return 'Answer with a list: one item per line, no numbers, no bullets, no heading, nothing else.';
  if (mode === 'fields') {
    const t = shape.trim();
    const lines = t
      .split('\n')
      .map((l) => l.trim())
      .filter(Boolean);
    // a JSON schema (from a Card Type) or plain "name: what it is" lines
    const want = t.startsWith('{')
      ? `Each object follows this JSON schema (leave out fields you have nothing good for; never invent links or file URLs):\n${t}`
      : lines.length
        ? `Fill these fields:\n${lines.join('\n')}`
        : 'Choose sensible field names.';
    return many > 1
      ? `Answer with JSON only, no other text: {"items": [ ... ]} holding exactly ${many} different objects. ${want}`
      : `Answer with one JSON object only, no other text. ${want}`;
  }
  return 'Answer plainly. No preamble.';
}

class AiActionView extends Component<typeof AiAction> {
  @tracked busy = false;
  @tracked problem = '';
  modes = ASK_MODES;
  textModels = LLM_MODELS;
  pictureModels = PICTURE_MODELS;

  get mode() {
    return modeOf(this.args.model.mode);
  }
  get isPictureMode() {
    return this.mode === 'picture';
  }
  get isFields() {
    return this.mode === 'fields';
  }
  get models() {
    return this.isPictureMode ? this.pictureModels : this.textModels;
  }
  get modelNow() {
    return this.args.model.modelId;
  }
  get skillNames() {
    return ((this.args.model.skills ?? []) as any[])
      .filter(Boolean)
      .map((s) => s.cardTitle)
      .join(', ');
  }
  get pictureIn() {
    const p: any = this.args.model.picture;
    return p && isPicture(p) ? String(p.url ?? p.id) : '';
  }
  get imageOut() {
    const i: any = this.args.model.image;
    return i ? String(i.url ?? i.id) : '';
  }
  setMode = (id: string) => {
    this.args.model.mode = id;
    // a model from the other family doesn't fit the new mode
    if (!this.models.some((m) => m.id === this.args.model.model))
      this.args.model.model = null as any;
  };
  setModel = (ev: Event) => {
    this.args.model.model = (ev.target as HTMLSelectElement).value;
  };
  setHowMany = (ev: Event) => {
    const n = Number((ev.target as HTMLInputElement).value);
    this.args.model.howMany =
      Number.isFinite(n) && n > 0 ? Math.min(20, n) : (null as any);
  };
  get fileCount() {
    return ((this.args.model.files ?? []) as any[]).filter(Boolean).length;
  }
  toggleWeb = () => {
    this.args.model.webSearch = !this.args.model.webSearch;
  };
  get readCount() {
    return ((this.args.model.cards ?? []) as any[]).filter(Boolean).length;
  }
  edit = (name: 'instructions' | 'input' | 'shape', ev: Event) => {
    (this.args.model as any)[name] = (ev.target as HTMLTextAreaElement).value;
  };
  // try it without running the board
  askNow = async () => {
    const ctx = (this.args.context as any)?.commandContext;
    const store = (this.args.context as any)?.store;
    this.busy = true;
    this.problem = '';
    try {
      await this.args.model.cascadeRun!({ commandContext: ctx, store });
      const realm = (this.args.model as any)[realmURL]?.href;
      if (ctx && realm)
        await new SaveCardCommand(ctx).execute({
          card: this.args.model,
          realm,
        } as any);
    } catch (e: any) {
      this.problem = e?.message ?? String(e);
    } finally {
      this.busy = false;
    }
  };

  <template>
    <article class='ask' data-ask-ai>
      <header>
        <span class='mark'>✦</span>
        <strong>AI Action</strong>
        <select
          class='model'
          aria-label='Model'
          data-ask-model
          {{on 'change' this.setModel}}
        >
          {{#each this.models as |m|}}
            <option
              value={{m.id}}
              selected={{eq m.id this.modelNow}}
            >{{m.label}}</option>
          {{/each}}
        </select>
      </header>
      <div class='modes' role='group' aria-label='How to answer'>
        {{#each this.modes as |m|}}
          <button
            type='button'
            class='mode {{if (eq m.id this.mode) "on"}}'
            title={{m.hint}}
            data-ask-mode={{m.id}}
            {{on 'click' (fn this.setMode m.id)}}
          >{{m.label}}</button>
        {{/each}}
      </div>
      <textarea
        class='instructions'
        aria-label='What to do'
        placeholder={{if
          this.isPictureMode
          'Describe the picture…'
          'What should it do? e.g. Turn this goal into 3 to 6 interview questions'
        }}
        value={{@model.instructions}}
        data-ask-instructions
        {{on 'input' (fn this.edit 'instructions')}}
      ></textarea>
      {{#if this.isFields}}
        <textarea
          class='shape'
          aria-label='The fields to fill'
          placeholder='The fields, one per line: name: what it is'
          value={{@model.shape}}
          data-ask-shape
          {{on 'input' (fn this.edit 'shape')}}
        ></textarea>
        <label class='many'>How many
          <input
            type='number'
            min='1'
            max='20'
            placeholder='1'
            value={{@model.howMany}}
            data-ask-many
            {{on 'input' this.setHowMany}}
          />
        </label>
      {{/if}}
      {{#if this.readCount}}
        <p class='in'><b>Reading:</b>
          {{this.readCount}}
          card{{if (eq this.readCount 1) '' 's'}}</p>
      {{/if}}
      {{#if this.fileCount}}
        <p class='in'><b>Files:</b> {{this.fileCount}} to read</p>
      {{/if}}
      {{#unless this.isPictureMode}}
        <label class='many'><input
            type='checkbox'
            checked={{@model.webSearch}}
            data-ask-web
            {{on 'change' this.toggleWeb}}
          />
          Search the web while answering</label>
      {{/unless}}
      {{#if @model.input}}
        <p class='in'><b>In:</b> {{@model.input}}</p>
      {{/if}}
      {{#if this.pictureIn}}
        <img class='thumb' src={{this.pictureIn}} alt='What it looks at' />
      {{/if}}
      {{#if this.skillNames}}
        <p class='in'><b>Skills:</b> {{this.skillNames}}</p>
      {{/if}}
      <section class='out' aria-live='polite'>
        {{#if this.problem}}
          <p class='problem'>{{this.problem}}</p>
        {{else if this.busy}}
          <p class='wait'>Asking…</p>
        {{else if this.imageOut}}
          {{#if this.isPictureMode}}
            <img class='made' src={{this.imageOut}} alt='What it made' />
          {{else}}
            <pre>{{@model.answer}}</pre>
          {{/if}}
        {{else if @model.answer}}
          <pre>{{@model.answer}}</pre>
        {{else}}
          <p class='wait'>The answer appears here after a run.</p>
        {{/if}}
      </section>
      <footer>
        <span class='by'>{{@model.by}}</span>
        <button
          type='button'
          class='go'
          disabled={{this.busy}}
          data-ask-now
          {{on 'click' this.askNow}}
        >{{if this.busy 'Asking…' 'Ask now'}}</button>
      </footer>
    </article>
    <style scoped>
      .ask {
        height: 100%;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 12px;
        background: var(--cc-surface, #16181d);
        color: #ece9f5;
        font:
          13px/1.4 Inter,
          system-ui,
          sans-serif;
        overflow: hidden;
      }
      header {
        display: flex;
        align-items: center;
        gap: 8px;
      }
      .mark {
        color: #c4b5fd;
      }
      header strong {
        font-size: 14px;
        flex: 1;
      }
      .model {
        max-width: 55%;
        background: #221d33;
        color: #ece9f5;
        border: 1px solid #3b3354;
        border-radius: 6px;
        padding: 3px 6px;
        font-size: 12px;
      }
      .modes {
        display: grid;
        grid-template-columns: repeat(4, 1fr);
        gap: 4px;
      }
      .mode {
        background: #221d33;
        color: #b9b2cc;
        border: 1px solid #3b3354;
        border-radius: 6px;
        padding: 4px 0;
        font-size: 12px;
        cursor: pointer;
      }
      .mode.on {
        background: #c4b5fd;
        color: #15121f;
        border-color: #c4b5fd;
        font-weight: 600;
      }
      textarea {
        width: 100%;
        box-sizing: border-box;
        resize: none;
        background: var(--cc-well, #0d0f12);
        color: #ece9f5;
        border: 1px solid #3b3354;
        border-radius: 6px;
        padding: 7px 9px;
        font: inherit;
      }
      .instructions {
        min-height: 58px;
        flex: 0 0 auto;
      }
      .many {
        display: flex;
        gap: 6px;
        align-items: center;
        font-size: 12px;
        opacity: 0.8;
      }
      .many input {
        width: 56px;
        box-sizing: border-box;
        background: transparent;
        color: inherit;
        border: 1px solid currentColor;
        border-radius: 6px;
        padding: 2px 6px;
        font: inherit;
      }
      .shape {
        min-height: 46px;
        font-family: ui-monospace, monospace;
        font-size: 12px;
      }
      textarea:focus-visible,
      button:focus-visible,
      select:focus-visible {
        outline: 2px solid #c4b5fd;
        outline-offset: 1px;
      }
      .in {
        margin: 0;
        color: #b9b2cc;
        font-size: 12px;
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .in b {
        color: #ece9f5;
        font-weight: 600;
      }
      .thumb {
        max-height: 56px;
        width: fit-content;
        border-radius: 4px;
      }
      .out {
        flex: 1;
        min-height: 0;
        overflow: auto;
        background: var(--cc-well, #0d0f12);
        border-radius: 6px;
        padding: 8px 10px;
      }
      pre {
        margin: 0;
        white-space: pre-wrap;
        font: inherit;
      }
      .made {
        max-width: 100%;
        max-height: 100%;
        border-radius: 4px;
      }
      .wait {
        margin: 0;
        color: #8a8299;
      }
      .problem {
        margin: 0;
        color: #fca5a5;
      }
      footer {
        display: flex;
        align-items: center;
        gap: 8px;
      }
      .by {
        flex: 1;
        color: #8a8299;
        font-size: 11px;
      }
      .go {
        background: #c4b5fd;
        color: #15121f;
        border: 0;
        border-radius: 6px;
        padding: 5px 12px;
        font-weight: 600;
        cursor: pointer;
      }
      .go[disabled] {
        opacity: 0.6;
        cursor: default;
      }
    </style>
  </template>
}

export class AiAction extends CardDef {
  static displayName = 'AI Action';
  static icon = SparklesIcon;
  static cascadeKind = 'ai';
  static cascadeHide = ['by'];
  // what a copy without results keeps (its settings); the rest is what a run made
  static cascadeInputs = [
    'mode',
    'instructions',
    'input',
    'picture',
    'shape',
    'howMany',
    'cards',
    'files',
    'webSearch',
    'skills',
    'model',
  ];
  static cascadeLabels = {
    mode: 'how to answer (words, list, fields, picture)',
    instructions: 'what to do',
    input: 'about this',
    picture: 'a picture to look at',
    shape: 'the fields to fill (fields mode; a Card Type’s fields fit here)',
    howMany: 'how many sets of fields (fields mode)',
    cards: 'cards to read',
    files: 'files to read (pictures, .docx, .xlsx, .md…)',
    webSearch: 'search the web',
    skills: 'skills to follow',
    model: 'model',
    answer: 'the answer',
    image: 'the picture it made',
  };
  static cascadeMakes = ['a picture in generated/, in picture mode'];

  @field mode = contains(StringField);
  @field instructions = contains(TextAreaField);
  @field input = contains(TextAreaField);
  @field picture = linksTo(FileDef);
  @field shape = contains(TextAreaField);
  @field howMany = contains(NumberField);
  @field cards = linksToMany(CardDef);
  // files to read: pictures are shown to the model, documents read as text
  @field files = linksToMany(FileDef);
  // let the model search the web while it answers (it lists its sources)
  @field webSearch = contains(BooleanField);
  @field skills = linksToMany(SkillSection);
  // an OpenRouter model id (text models, or picture models in picture mode)
  @field model = contains(LLMModelField);
  // out
  @field answer = contains(TextAreaField);
  @field image = linksTo(ImageDef);
  @field by = contains(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: AiAction) {
      const t = (this.instructions ?? '').trim().split('\n')[0];
      return t ? (t.length > 40 ? `${t.slice(0, 40)}…` : t) : 'AI Action';
    },
  });

  get many() {
    const n = Number(this.howMany);
    return modeOf(this.mode) === 'fields' && Number.isFinite(n) && n > 1
      ? Math.min(20, Math.round(n))
      : 1;
  }
  get modelId() {
    const list: readonly { id: string }[] =
      modeOf(this.mode) === 'picture' ? PICTURE_MODELS : LLM_MODELS;
    if (this.model && list.some((m) => m.id === this.model)) return this.model;
    return modeOf(this.mode) === 'picture'
      ? PICTURE_MODELS[0].id
      : DEFAULT_TEXT_MODEL;
  }

  cascadeSummary() {
    if (modeOf(this.mode) === 'picture')
      return this.image ? 'made a picture' : '';
    const a = (this.answer ?? '').trim();
    if (!a) return '';
    if (modeOf(this.mode) === 'fields') {
      try {
        const j = JSON.parse(a);
        if (Array.isArray(j)) return `${j.length} sets of fields`;
        const n = Object.keys(j).length;
        return `${n} field${n === 1 ? '' : 's'}`;
      } catch {
        return 'fields';
      }
    }
    if (modeOf(this.mode) === 'list') {
      const n = a.split('\n').filter((l) => l.trim()).length;
      return `${n} line${n === 1 ? '' : 's'}`;
    }
    const first = a.split('\n')[0];
    return first.length > 60 ? `${first.slice(0, 60)}…` : first;
  }

  async cascadeRun(env: Env) {
    const mode = modeOf(this.mode);
    const what = (this.instructions ?? '').trim();
    const input = (this.input ?? '').trim();
    const hasMaterial = [this.skills, this.files, this.cards].some((l) =>
      ((l ?? []) as any[]).some(Boolean),
    );
    if (!what && !input && !hasMaterial)
      throw new Error(
        'it has nothing to do: write what to do, or wire words into “about this”',
      );
    if (!env.commandContext)
      throw new Error(
        'this view can’t reach the AI; run it from its workspace',
      );
    if (mode === 'picture') return this.makePicture(env, what, input);

    const skills = await skillsText(this.skills as any);
    const system = [
      what || 'Answer helpfully.',
      skills,
      rulesFor(mode, this.shape ?? '', this.many),
    ]
      .filter(Boolean)
      .join('\n\n');
    const content: any[] = [
      {
        type: 'text',
        text: input || what || 'Follow the skill on the material below.',
      },
    ];
    // cards to read: each one's values, so the AI can compare, combine or improve them
    const readList = ((this.cards ?? []) as any[]).filter((c) => c?.id);
    if (readList.length) {
      const parts: string[] = [];
      for (const [i, c] of readList.entries()) {
        let schema: any;
        try {
          const ref = refOf(c);
          schema = ref
            ? await attributesSchema(env.commandContext, ref)
            : undefined;
        } catch {
          schema = undefined;
        }
        parts.push(
          `Card ${i + 1}: ${cardTitleOf(c)}\n${JSON.stringify(currentValues(c, schema), null, 2)}`,
        );
      }
      content.push({
        type: 'text',
        text: `The cards to read:\n\n${parts.join('\n\n')}`,
      });
    }
    // files to read, in the order they're wired
    for (const f of ((this.files ?? []) as any[]).filter(Boolean)) {
      const name = fileNameOf(f);
      if (isPictureFile(f)) {
        content.push({ type: 'text', text: `Picture: ${name}` });
        content.push({
          type: 'image_url',
          image_url: { url: await toDataUrl(String(f.url ?? f.id)) },
        });
      } else {
        content.push({
          type: 'text',
          text: `File: ${name}\n\n${await fileText(f)}`,
        });
      }
    }
    const pic: any = this.picture;
    if (pic && isPicture(pic))
      content.push({
        type: 'image_url',
        image_url: { url: await toDataUrl(String(pic.url ?? pic.id)) },
      });
    const meta: { model?: string } = {};
    let text = await ask(env as any, this.modelId, system, content, {
      json: mode === 'fields',
      maxTokens: this.webSearch || (this.files ?? []).length ? 12000 : 4000,
      meta,
      ...(this.webSearch ? { web: 8 } : {}),
    });
    if (mode === 'fields') {
      // keep just the object, tidied, so the next card can read it
      try {
        const o = JSON.parse(
          text.slice(text.indexOf('{'), text.lastIndexOf('}') + 1),
        );
        // with "how many", hand on just the list: New Card makes one card per item
        const out = this.many > 1 && Array.isArray(o?.items) ? o.items : o;
        text = JSON.stringify(out, null, 2);
      } catch {
        throw new Error('the AI’s answer wasn’t readable JSON');
      }
    }
    if (mode === 'list')
      text = text
        .split('\n')
        .map((l) => l.replace(/^\s*(?:[-*•]|\d+[.)])\s*/, '').trim())
        .filter(Boolean)
        .join('\n');
    this.answer = text;
    this.by = modelLabel(meta.model ?? this.modelId);
  }

  private async makePicture(env: Env, what: string, input: string) {
    const prompt = [what, input].filter(Boolean).join('\n');
    const model =
      PICTURE_MODELS.find((m) => m.id === this.modelId) ?? PICTURE_MODELS[0];
    const content: any[] = [
      { type: 'text', text: `${prompt}\nNo watermarks.` },
    ];
    const pic: any = this.picture;
    if (pic && isPicture(pic))
      content.push({
        type: 'image_url',
        image_url: { url: await toDataUrl(String(pic.url ?? pic.id)) },
      });
    const result: any = await new SendRequestViaProxyCommand(
      env.commandContext,
    ).execute({
      url: 'https://openrouter.ai/api/v1/chat/completions',
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-Title': 'Card Cascade AI Action',
      },
      requestBody: JSON.stringify({
        model: model.id,
        modalities: ['image', 'text'],
        messages: [{ role: 'user', content }],
      }),
    } as any);
    const res = result?.response ?? result;
    if (!(res?.ok ?? true))
      throw new Error(`the picture service said ${res?.status ?? '?'}`);
    const data =
      typeof res.json === 'function'
        ? await res.json()
        : JSON.parse(result.body);
    env.usage?.(data);
    const msg = data?.choices?.[0]?.message;
    const dataUrl: string =
      (msg?.images ?? [])
        .map((i: any) => i?.image_url?.url)
        .find((u: string) => u?.startsWith('data:image/')) ?? '';
    if (!dataUrl)
      throw new Error(data?.error?.message ?? 'no picture came back');
    const small = (await compressDataUrl(dataUrl, 900 * 1024)) ?? dataUrl;
    const { mimeType, base64Content } = parseDataUrl(small);
    const ext =
      mimeType.split('/')[1] === 'jpeg'
        ? 'jpg'
        : (mimeType.split('/')[1] ?? 'png');
    const realm = (this as any)[realmURL]?.href;
    if (!realm) throw new Error('save the card in a workspace first');
    const file: any = await new WriteBinaryFileCommand(
      env.commandContext,
    ).execute({
      path: `generated/${slug(prompt)}.${ext}`,
      realm,
      base64Content,
      useNonConflictingFilename: true,
    } as any);
    let img: any;
    for (let i = 0; i < 15 && !(img instanceof ImageDef); i++) {
      img = await env.store?.get?.(file?.fileIdentifier ?? '');
      if (!(img instanceof ImageDef))
        await new Promise((r) => setTimeout(r, 800));
    }
    if (!(img instanceof ImageDef))
      throw new Error('the picture was saved but wouldn’t load');
    this.image = img;
    this.answer = prompt;
    this.by = model.label;
  }

  static isolated = AiActionView;
  static embedded = AiActionView;
  static fitted = AiActionView;
}
