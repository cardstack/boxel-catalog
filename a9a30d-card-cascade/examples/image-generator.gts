// Image Generator: a prompt (and, if you like, a reference image) in, a
// picture out, with the finer controls an image tool needs: model, style,
// aspect ratio, size, creativity, seed and things to avoid.
// On a Card Cascade board it runs when the run reaches it (cascadeRun).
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
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import TextAreaField from '@cardstack/base/text-area';
import ImageDef from '@cardstack/base/image-file-def';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { eq } from '@cardstack/boxel-ui/helpers';
import SparklesIcon from '@cardstack/boxel-icons/sparkles';
import SendRequestViaProxyCommand from '@cardstack/boxel-host/tools/send-request-via-proxy';
import WriteBinaryFileCommand from '@cardstack/boxel-host/tools/write-binary-file';
import SaveCardCommand from '@cardstack/boxel-host/tools/save-card';
import {
  toDataUrl,
  cropToAspectRatio,
  compressDataUrl,
  parseDataUrl,
} from '@cardstack/catalog/6a076d-ai-image-generator/helpers/image';

export const MODELS = [
  {
    id: 'google/gemini-2.5-flash-image',
    label: 'Nano Banana',
    note: 'fast and cheap',
    google: true,
    sizes: false,
  },
  {
    id: 'google/gemini-3.1-flash-lite-image',
    label: 'Nano Banana 2 Lite',
    note: 'fast',
    google: true,
    sizes: true,
  },
  {
    id: 'google/gemini-3.1-flash-image',
    label: 'Nano Banana 2',
    note: 'balanced',
    google: true,
    sizes: true,
  },
  {
    id: 'google/gemini-3-pro-image',
    label: 'Nano Banana Pro',
    note: 'most detail, slower',
    google: true,
    sizes: true,
  },
  {
    id: 'google/gemini-nano-banana-3',
    label: 'Nano Banana 3',
    note: 'newest',
    google: true,
    sizes: true,
  },
  {
    id: 'openai/gpt-5.4-image-2',
    label: 'GPT-5.4 Image 2',
    note: 'OpenAI, slow, may need access',
    google: false,
    sizes: false,
  },
];
const DEFAULT_MODEL = MODELS[0].id;

export const STYLES: Record<string, string> = {
  none: '',
  photo: 'a cinematic photograph, natural light, shallow depth of field',
  watercolour: 'a loose watercolour painting on textured paper, soft washes',
  oil: 'a rich oil painting with visible brush strokes',
  anime: 'an anime illustration, clean line art, cel shading',
  comic: 'a bold comic-book panel with ink lines and halftone',
  pencil: 'a pencil sketch with shading on cream paper',
  isometric: 'a clean isometric 3D illustration, soft pastel lighting',
  poster: 'a vintage screen-printed poster with a limited palette',
  neon: 'glowing neon colours on a dark background, synthwave mood',
};
export const ASPECTS = [
  '1:1',
  '4:3',
  '3:4',
  '16:9',
  '9:16',
  '3:2',
  '2:3',
  '21:9',
];
export const SIZES = ['1K', '2K', '4K'];
// how the reference image is used
export const REFERENCE_USES: Record<string, string> = {
  asis: 'Use it as it is',
  edit: 'Edit it',
  style: 'Match its style',
  subject: 'Keep its subject',
};

const slug = (s: string) =>
  s
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '')
    .slice(0, 40) || 'image';

export type GenEnv = { commandContext: any; store: any };

// one generation: builds the request from the card's settings, saves the
// picture into the card's workspace and links it as the card's image
export async function generateImage(card: ImageGenerator, env: GenEnv) {
  const prompt = (card.prompt ?? '').trim();
  if (!prompt) throw new Error('there is no prompt');
  if (!env.commandContext)
    throw new Error('this view can’t reach the AI; open it from its workspace');
  const model = MODELS.find((m) => m.id === card.model) ?? MODELS[0];
  const aspect = ASPECTS.includes(card.aspectRatio ?? '')
    ? card.aspectRatio!
    : '1:1';
  const style = STYLES[card.style ?? 'none'] ?? '';
  const use =
    card.referenceUse && REFERENCE_USES[card.referenceUse]
      ? card.referenceUse
      : 'style';
  const refUrl = (card.reference as any)?.url as string | undefined;

  let text = prompt;
  if (refUrl) {
    text =
      use === 'edit'
        ? `Edit the provided image: ${prompt}. Keep everything else the same.`
        : use === 'subject'
          ? `Keep the main subject of the provided image exactly as it is, and make this: ${prompt}.`
          : `Use the provided image only as a style reference (medium, palette, brushwork, mood); do not copy its subject. Make: ${prompt}.`;
  }
  if (style) text += ` Style: ${style}.`;
  if (card.avoid?.trim()) text += ` Avoid: ${card.avoid.trim()}.`;
  text += ` Aspect ratio ${aspect}. No watermarks.`;

  const content: any[] = [{ type: 'text', text }];
  if (refUrl)
    content.push({
      type: 'image_url',
      image_url: { url: await toDataUrl(refUrl) },
    });

  const body: Record<string, unknown> = {
    model: model.id,
    modalities: ['image', 'text'],
    messages: [{ role: 'user', content }],
  };
  if (Number.isFinite(card.seed as number))
    body.seed = Math.round(card.seed as number);
  if (model.google) {
    if (Number.isFinite(card.creativity as number))
      body.temperature = Math.min(2, Math.max(0, card.creativity as number));
    body.image_config = {
      aspect_ratio: aspect,
      ...(model.sizes && SIZES.includes(card.size ?? '')
        ? { image_size: card.size }
        : {}),
    };
  }

  const started = Date.now();
  const result: any = await new SendRequestViaProxyCommand(
    env.commandContext,
  ).execute({
    url: 'https://openrouter.ai/api/v1/chat/completions',
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'X-Title': 'Card Cascade Image Generator',
    },
    requestBody: JSON.stringify(body),
  } as any);
  const res = result?.response ?? result;
  if (!(res?.ok ?? true)) {
    let detail = '';
    try {
      detail = (await res.text()).slice(0, 200);
    } catch {
      /* no body */
    }
    throw new Error(
      `the image service said ${res.status}${detail ? `: ${detail}` : ''}`,
    );
  }
  const data =
    typeof res.json === 'function' ? await res.json() : JSON.parse(result.body);
  // the board counts this step's tokens and cost from the reply
  (env as any)?.usage?.(data);
  const msg = data?.choices?.[0]?.message;
  const dataUrl: string =
    (msg?.images ?? [])
      .map((i: any) => i?.image_url?.url)
      .find((u: string) => u?.startsWith('data:image/')) ?? '';
  if (!dataUrl)
    throw new Error(
      data?.error?.message ??
        (typeof msg?.content === 'string' && msg.content) ??
        'no picture came back',
    );

  const framed = (await cropToAspectRatio(dataUrl, aspect)) ?? dataUrl;
  const small = (await compressDataUrl(framed, 900 * 1024)) ?? framed;
  const { mimeType, base64Content } = parseDataUrl(small);
  const ext =
    mimeType.split('/')[1] === 'jpeg'
      ? 'jpg'
      : (mimeType.split('/')[1] ?? 'png');
  // @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
  const here = import.meta.url;
  const realm = (card as any)[realmURL]?.href ?? new URL('./', here).href;
  const file: any = await new WriteBinaryFileCommand(
    env.commandContext,
  ).execute({
    path: `generated/${slug(prompt)}.${ext}`,
    realm,
    base64Content,
    useNonConflictingFilename: true,
  } as any);
  const href: string = file?.fileIdentifier ?? '';
  let img: any;
  for (let i = 0; i < 8 && (!img || img.type === 'error'); i++) {
    img = await env.store?.get?.(href);
    if (!img || img.type === 'error')
      await new Promise((r) => setTimeout(r, 1000));
  }
  if (!img || img.type === 'error')
    throw new Error('the picture was saved but wouldn’t load');
  card.image = img;
  card.gallery = [
    img,
    ...((card.gallery ?? []) as any[]).filter((g) => g && g !== img),
  ].slice(0, 8);
  card.lastRun = `${model.label} · ${aspect}${body.seed !== undefined ? ` · seed ${body.seed}` : ''} · ${Math.round((Date.now() - started) / 1000)}s`;
  await saveCard(card, env.commandContext);
}

// a card shown inside another card (on a board) isn't saved by the host, so save it
export async function saveCard(card: CardDef, commandContext: any) {
  const realm = (card as any)[realmURL]?.href;
  if (!commandContext || !realm) return;
  await new SaveCardCommand(commandContext).execute({ card, realm } as any);
}

class GeneratorView extends Component<typeof ImageGenerator> {
  @tracked busy = false;
  @tracked note = '';
  @tracked started = 0;
  uid = Math.random().toString(36).slice(2, 8);

  get m() {
    return this.args.model as ImageGenerator;
  }
  private saveTimer = 0;
  // settings changed: save soon (the host only saves the card that's open)
  private persist() {
    clearTimeout(this.saveTimer);
    this.saveTimer = window.setTimeout(() => {
      saveCard(this.m, (this.args.context as any)?.commandContext).catch(() => {
        /* the host saves it when it's the open card */
      });
    }, 700);
  }
  get models() {
    return MODELS;
  }
  get styles() {
    return Object.keys(STYLES);
  }
  get aspects() {
    return ASPECTS;
  }
  get sizes() {
    return SIZES;
  }
  get uses() {
    return Object.entries(REFERENCE_USES).map(([id, label]) => ({ id, label }));
  }
  get model() {
    return MODELS.find((x) => x.id === this.m?.model) ?? MODELS[0];
  }
  get imageUrl() {
    return (this.m?.image as any)?.url ?? '';
  }
  get refUrl() {
    return (this.m?.reference as any)?.url ?? '';
  }
  get thumbs() {
    return ((this.m?.gallery ?? []) as any[])
      .filter(Boolean)
      .map((g) => ({ g, url: g.url }));
  }
  get creativityLabel() {
    const c = this.m?.creativity;
    return Number.isFinite(c as number) ? (c as number).toFixed(1) : '1.0';
  }

  setText = (name: 'prompt' | 'avoid', e: Event) => {
    (this.m as any)[name] = (e.target as HTMLTextAreaElement).value;
    this.persist();
  };
  setChoice = (
    name: 'model' | 'style' | 'aspectRatio' | 'size' | 'referenceUse',
    e: Event,
  ) => {
    (this.m as any)[name] = (e.target as HTMLSelectElement).value;
    this.persist();
  };
  setCreativity = (e: Event) => {
    this.m.creativity = Number((e.target as HTMLInputElement).value);
    this.persist();
  };
  setSeed = (e: Event) => {
    const v = (e.target as HTMLInputElement).value.trim();
    this.m.seed = v === '' ? (null as any) : Math.round(Number(v));
    this.persist();
  };
  rollSeed = () => {
    this.m.seed = Math.floor(Math.random() * 2_147_483_647);
    this.persist();
  };
  clearSeed = () => {
    this.m.seed = null as any;
    this.persist();
  };
  pick = (g: any) => {
    this.m.image = g;
    this.persist();
  };
  generate = async () => {
    if (this.busy) return;
    this.busy = true;
    this.note = '';
    this.started = Date.now();
    try {
      await generateImage(this.m, {
        commandContext: (this.args.context as any)?.commandContext,
        store: (this.args.context as any)?.store,
      });
    } catch (e: any) {
      this.note = `Couldn’t make that: ${e?.message ?? e}`;
    } finally {
      this.busy = false;
    }
  };

  <template>
    <div class='gen'>
      <aside class='controls'>
        <label class='full'>Prompt
          <textarea
            rows='4'
            placeholder='What should it make?'
            {{on 'change' (fn this.setText 'prompt')}}
          >{{@model.prompt}}</textarea>
        </label>
        <label class='full'>Avoid
          <textarea
            rows='2'
            placeholder='e.g. text, people, blur'
            {{on 'change' (fn this.setText 'avoid')}}
          >{{@model.avoid}}</textarea>
        </label>
        <label>Model
          <select {{on 'change' (fn this.setChoice 'model')}}>
            {{#each this.models as |o|}}
              <option
                value={{o.id}}
                selected={{eq o.id this.model.id}}
              >{{o.label}} · {{o.note}}</option>
            {{/each}}
          </select>
        </label>
        <label>Style
          <select {{on 'change' (fn this.setChoice 'style')}}>
            {{#each this.styles as |s|}}
              <option value={{s}} selected={{eq s @model.style}}>{{s}}</option>
            {{/each}}
          </select>
        </label>
        <label>Aspect
          <select {{on 'change' (fn this.setChoice 'aspectRatio')}}>
            {{#each this.aspects as |a|}}
              <option
                value={{a}}
                selected={{eq a @model.aspectRatio}}
              >{{a}}</option>
            {{/each}}
          </select>
        </label>
        <label>Size
          <select
            disabled={{if this.model.sizes false true}}
            {{on 'change' (fn this.setChoice 'size')}}
          >
            {{#each this.sizes as |s|}}
              <option value={{s}} selected={{eq s @model.size}}>{{s}}</option>
            {{/each}}
          </select>
        </label>
        <label class='full'>Creativity
          {{this.creativityLabel}}{{#unless this.model.google}}
            (Google models only){{/unless}}
          <input
            type='range'
            min='0'
            max='2'
            step='0.1'
            value={{this.creativityLabel}}
            disabled={{if this.model.google false true}}
            {{on 'change' this.setCreativity}}
          />
        </label>
        <div class='field'>
          <label for='seed-{{this.uid}}'>Seed</label>
          <span class='seed'>
            <input
              id='seed-{{this.uid}}'
              type='number'
              placeholder='random'
              value={{@model.seed}}
              {{on 'change' this.setSeed}}
            />
            <button
              type='button'
              title='New random seed'
              aria-label='New random seed'
              {{on 'click' this.rollSeed}}
            >🎲</button>
            <button
              type='button'
              title='Random every time'
              aria-label='Clear the seed'
              {{on 'click' this.clearSeed}}
            >×</button>
          </span>
        </div>
        <label>Reference
          <select
            disabled={{if this.refUrl false true}}
            {{on 'change' (fn this.setChoice 'referenceUse')}}
          >
            {{#each this.uses as |u|}}
              <option
                value={{u.id}}
                selected={{eq u.id @model.referenceUse}}
              >{{u.label}}</option>
            {{/each}}
          </select>
        </label>
        {{#if this.refUrl}}
          <img class='ref' src={{this.refUrl}} alt='The reference' />
        {{else}}
          <p class='hint full'>Link a reference image (edit view, or wire one in
            on a board) to edit it or borrow its style.</p>
        {{/if}}
        <button
          type='button'
          class='go full'
          disabled={{this.busy}}
          data-image-generate
          {{on 'click' this.generate}}
        >
          {{if this.busy 'Generating…' '✦ Generate'}}
        </button>
        {{#if this.note}}<p class='err full'>{{this.note}}</p>{{/if}}
      </aside>
      <section class='stage'>
        {{#if this.imageUrl}}
          <img class='pic' src={{this.imageUrl}} alt={{@model.prompt}} />
        {{else}}
          <div class='blank'>{{if this.busy 'Generating…' 'No image yet'}}</div>
        {{/if}}
        {{#if @model.lastRun}}<p class='meta'>{{@model.lastRun}}</p>{{/if}}
        {{#if this.thumbs.length}}
          <div class='strip'>
            {{#each this.thumbs as |t|}}
              <button
                type='button'
                class='thumb {{if (eq t.url this.imageUrl) "on"}}'
                aria-label='Show this one'
                {{on 'click' (fn this.pick t.g)}}
              >
                <img src={{t.url}} alt='' />
              </button>
            {{/each}}
          </div>
        {{/if}}
      </section>
    </div>
    <style scoped>
      .gen {
        container-type: inline-size;
        display: grid;
        grid-template-columns: minmax(240px, 320px) 1fr;
        height: 100%;
        min-height: 420px;
        background: var(--cc-surface, #16181d);
        color: #e6e8ec;
        font-family: var(--font-sans, 'Inter', system-ui, sans-serif);
        font-size: 12.5px;
      }
      .controls {
        display: grid;
        grid-template-columns: 1fr 1fr;
        align-content: start;
        gap: 10px;
        padding: 14px;
        border-right: 1px solid #262a32;
        overflow: auto;
      }
      .full {
        grid-column: 1 / -1;
      }
      label,
      .field {
        display: grid;
        gap: 4px;
        color: #8b919c;
        font-weight: 600;
      }
      textarea,
      select,
      input[type='number'] {
        width: 100%;
        box-sizing: border-box;
        padding: 6px 8px;
        border: 1px solid #2c313a;
        border-radius: 7px;
        background: var(--cc-well, #0d0f12);
        color: #e6e8ec;
        font: inherit;
        font-weight: 400;
      }
      textarea {
        resize: vertical;
      }
      select:disabled,
      input:disabled {
        opacity: 0.45;
      }
      .seed {
        display: flex;
        gap: 4px;
      }
      .seed button {
        border: 1px solid #2c313a;
        border-radius: 7px;
        background: #1c1f25;
        color: #e6e8ec;
        cursor: pointer;
      }
      .ref {
        grid-column: 1 / -1;
        width: 100%;
        max-height: 120px;
        object-fit: cover;
        border-radius: 8px;
      }
      .hint {
        margin: 0;
        color: #6f7682;
        font-size: 11.5px;
      }
      .go {
        padding: 10px;
        border: 0;
        border-radius: 9px;
        background: linear-gradient(135deg, #c38bff, #5be3ff);
        color: #10131a;
        font-weight: 800;
        font-size: 14px;
        cursor: pointer;
      }
      .go:disabled {
        opacity: 0.6;
        cursor: progress;
      }
      .err {
        margin: 0;
        color: #ff8a8a;
      }
      .stage {
        display: flex;
        flex-direction: column;
        gap: 8px;
        min-width: 0;
        padding: 14px;
      }
      .pic {
        flex: 1;
        min-height: 0;
        width: 100%;
        object-fit: contain;
        border-radius: 10px;
        background: var(--cc-well, #0d0f12);
      }
      .blank {
        flex: 1;
        display: grid;
        place-items: center;
        border: 1px dashed #2c313a;
        border-radius: 10px;
        color: #6f7682;
      }
      .meta {
        margin: 0;
        color: #8b919c;
      }
      .strip {
        display: flex;
        gap: 6px;
        overflow-x: auto;
      }
      .thumb {
        flex: none;
        width: 56px;
        height: 56px;
        padding: 0;
        border: 2px solid transparent;
        border-radius: 8px;
        overflow: hidden;
        background: none;
        cursor: pointer;
      }
      .thumb.on {
        border-color: #5be3ff;
      }
      .thumb img {
        width: 100%;
        height: 100%;
        object-fit: cover;
      }
      @container (max-width: 560px) {
        .gen {
          grid-template-columns: 1fr;
        }
        .controls {
          border-right: 0;
          border-bottom: 1px solid #262a32;
        }
      }
    </style>
  </template>
}

// on a board: the picture, what made it, and a Generate button
class GeneratorCompact extends Component<typeof ImageGenerator> {
  get url() {
    return (this.args.model?.image as any)?.url ?? '';
  }
  get modelLabel() {
    return (MODELS.find((x) => x.id === this.args.model?.model) ?? MODELS[0])
      .label;
  }
  <template>
    <div class='compact'>
      {{#if this.url}}
        <img src={{this.url}} alt={{@model.prompt}} />
      {{else}}
        <div class='blank'>No image yet</div>
      {{/if}}
      <p class='chips'>
        <span>{{this.modelLabel}}</span>
        <span>{{if @model.aspectRatio @model.aspectRatio '1:1'}}</span>
        {{#if @model.style}}<span>{{@model.style}}</span>{{/if}}
        {{#if @model.seed}}<span>seed {{@model.seed}}</span>{{/if}}
      </p>
      {{#if @model.lastRun}}<p class='last'>{{@model.lastRun}}</p>{{/if}}
    </div>
    <style scoped>
      .compact {
        display: flex;
        flex-direction: column;
        gap: 6px;
        height: 100%;
        box-sizing: border-box;
        padding: 10px;
        background: var(--cc-surface, #16181d);
        color: #e6e8ec;
        font-family: var(--font-sans, 'Inter', system-ui, sans-serif);
        font-size: 12px;
      }
      img {
        flex: 1;
        min-height: 0;
        width: 100%;
        object-fit: contain;
        border-radius: 8px;
        background: var(--cc-well, #0d0f12);
      }
      .blank {
        flex: 1;
        display: grid;
        place-items: center;
        border: 1px dashed #2c313a;
        border-radius: 8px;
        color: #6f7682;
      }
      .chips {
        display: flex;
        flex-wrap: wrap;
        gap: 4px;
        margin: 0;
      }
      .chips span {
        padding: 2px 7px;
        border-radius: 99px;
        background: #22262e;
        color: #b9bec8;
      }
      .last {
        margin: 0;
        color: #6f7682;
      }
    </style>
  </template>
}

export class ImageGenerator extends CardDef {
  static displayName = 'Image Generator';
  // what it leaves behind besides its own fields (Break down and the run log show it)
  static cascadeMakes = [
    'a picture file in generated/ (a new one whenever the recipe changes)',
  ];
  static icon = SparklesIcon;
  static prefersWideFormat = true;

  @field prompt = contains(TextAreaField);
  // things to keep out of the picture
  @field avoid = contains(TextAreaField);
  @field model = contains(StringField);
  @field style = contains(StringField);
  @field aspectRatio = contains(StringField);
  // 1K, 2K or 4K (Nano Banana 2, Pro and 3)
  @field size = contains(StringField);
  // 0 = literal, 2 = wild (Google models)
  @field creativity = contains(NumberField);
  // the same seed and settings give a similar picture again; empty = random
  @field seed = contains(NumberField);
  @field reference = linksTo(ImageDef);
  // edit, style or subject
  @field referenceUse = contains(StringField);
  @field image = linksTo(ImageDef);
  @field gallery = linksToMany(ImageDef);
  @field lastRun = contains(StringField);
  // on a board: make a new picture on every Run, or only when the prompt or
  // settings changed (keeps a loop's reference steady and saves credits)
  @field newEachRun = contains(BooleanField);
  // what the current picture was made from (to tell if anything changed)
  @field madeFrom = contains(StringField);
  static cascadeHide = ['madeFrom', 'newEachRun', 'lastRun', 'gallery'];
  // what a copy without results keeps (its settings); the rest is what a run made
  static cascadeInputs = [
    'prompt',
    'avoid',
    'model',
    'style',
    'aspectRatio',
    'size',
    'creativity',
    'seed',
    'reference',
    'referenceUse',
    'newEachRun',
  ];

  @field cardTitle = contains(StringField, {
    computeVia: function (this: ImageGenerator) {
      return 'Image Generator';
    },
  });

  // called by a Card Cascade board when the run reaches this card
  async cascadeRun(env: GenEnv & { say?: (t: string) => void }) {
    const recipe = JSON.stringify([
      this.prompt,
      this.avoid,
      this.model,
      this.style,
      this.aspectRatio,
      this.size,
      this.creativity,
      this.seed,
      (this.reference as any)?.id ?? '',
      this.referenceUse,
    ]);
    // a picture of your own: with no prompt, or set to "use it as it is", the
    // reference goes straight through (the prompt then only describes it)
    // (left blank, a picture is used as it is: making a new one from it is a choice)
    if (
      this.reference &&
      (!this.referenceUse ||
        this.referenceUse === 'asis' ||
        !(this.prompt ?? '').trim())
    ) {
      if (this.image !== this.reference) this.image = this.reference;
      this.madeFrom = recipe;
      env.say?.(
        'Using your picture as it is (no picture made, no credits spent).',
      );
      return;
    }
    if (!this.newEachRun && this.image && this.madeFrom === recipe) {
      env.say?.(
        'Nothing changed since the last picture, so it’s kept (no credits spent).',
      );
      return;
    }
    await generateImage(this, env);
    this.madeFrom = recipe;
  }

  static isolated = GeneratorView;
  static embedded = GeneratorCompact;
  static fitted = GeneratorCompact;
}

export { DEFAULT_MODEL };
