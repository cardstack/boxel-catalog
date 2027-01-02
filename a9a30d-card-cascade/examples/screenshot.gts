// Screenshot: takes a picture of a card in the middle of a board and saves it
// into the workspace as a PNG, so the next step can look at it (an AI
// Action's picture, a Checkpoint, a For each over many cards).
// Wire in the card, choose the whole card, its small (embedded) view, its
// tile (fitted) view, or every view at once, and optionally a size. Each of
// these is an input too, so a card upstream (an AI Action, a Checkpoint) can
// decide them. Boxel renders it on its own server, so the picture
// matches what anyone opening the card sees.
// Web pages outside Boxel can't be captured yet.
// Wave 2 of Card Cascade's commands (capture-card).
import {
  CardDef,
  Component,
  field,
  contains,
  linksTo,
  realmURL,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import ImageDef from '@cardstack/base/image-file-def';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { tracked } from '@glimmer/tracking';
import { eq } from '@cardstack/boxel-ui/helpers';
import CameraIcon from '@cardstack/boxel-icons/camera';
import CaptureCardTool from '@cardstack/boxel-host/tools/capture-card';
import WriteBinaryFileCommand from '@cardstack/boxel-host/tools/write-binary-file';
import SaveCardCommand from '@cardstack/boxel-host/tools/save-card';

type Env = {
  commandContext: any;
  store: any;
  round?: number;
  say?: (t: string) => void;
};

const pause = (ms: number) => new Promise((r) => setTimeout(r, ms));

// the three views, at the sizes a review looks at them
export const SHOTS = [
  {
    name: 'isolated',
    label: 'Isolated',
    spec: { viewport: { width: 1280, height: 900 }, fullPage: true },
  },
  {
    name: 'embedded',
    label: 'Embedded',
    spec: { viewport: { width: 720, height: 520 } },
  },
  {
    name: 'fitted',
    label: 'Fitted 400×300',
    spec: { envelope: { width: 400, height: 300 } },
  },
] as const;
export const SHOT_VIEWS = ['isolated', 'embedded', 'fitted', 'all'];

// the realm server draws the card and returns a PNG (what `boxel screenshot`
// uses). Boxel's capture tool only does the isolated and embedded views; this
// also does a tile (fitted) at a given size.
//
// The request carries the signed-in session, so it only ever goes to the
// Boxel server that issued that session, and only when `home` (the workspace
// the Screenshot card is saved in) is on it: never to the server of the card
// being captured, nor to the server of a Screenshot step saved elsewhere.
export async function screenshotOf(
  cardId: string,
  realm: string,
  format: string,
  captureSpec: any,
  home: string,
) {
  const token =
    (typeof localStorage !== 'undefined' &&
      localStorage.getItem('boxel-realm-server-session')) ||
    '';
  if (!token) throw new Error('sign in to Boxel to take screenshots');
  const body = JSON.stringify({
    data: {
      type: 'screenshot-card',
      attributes: {
        realmURL: realm,
        cardId,
        format,
        includeBase64: true,
        captureSpec,
      },
    },
  });
  const endpoint = screenshotEndpoint(home);
  for (let attempt = 0; attempt < 6; attempt++) {
    const res = await (screenshotFetch.with ?? fetch)(endpoint, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/vnd.api+json',
        Accept: 'application/vnd.api+json',
        Authorization: token.startsWith('Bearer ') ? token : `Bearer ${token}`,
      },
      body,
    });
    if (res.status === 503) {
      await pause(4000);
      continue;
    }
    const text = await res.text();
    if (!res.ok)
      throw new Error(
        `the screenshot failed (${res.status}): ${text.slice(0, 160)}`,
      );
    const a = JSON.parse(text)?.data?.attributes ?? {};
    if (a.status !== 'ready')
      throw new Error(`the screenshot failed: ${a.error ?? a.status}`);
    const b64 = a.captures?.[0]?.base64 ?? a.base64;
    if (!b64) throw new Error('the screenshot came back empty');
    return String(b64);
  }
  throw new Error('the screenshot server stayed busy');
}

// tests swap in their own fetch here (the page's fetch is wrapped by the
// host, so replacing the global doesn't reach this module)
export const screenshotFetch: { with?: typeof fetch } = {};

// where screenshot requests go: the Boxel server this page signed in to (the
// one that issued the session the request carries), and only when the
// Screenshot card is saved in a workspace on it. A Screenshot step saved on
// another server (a shared or hosted board) gets no session: it fails instead
export function screenshotEndpoint(
  home: string,
  signedInTo: string = globalThis.location?.origin ?? '',
) {
  const origin = new URL(home).origin;
  if (!signedInTo || origin !== new URL(signedInTo).origin)
    throw new Error(
      'the tile and every view can only be taken by a Screenshot card saved in a workspace on this Boxel server (copy it into one of yours)',
    );
  return new URL('/_screenshot-card', origin).href;
}

// saves a PNG into the workspace and hands back the image, once it loads
async function savePicture(
  env: Env,
  realm: string,
  path: string,
  base64Content: string,
) {
  const file: any = await new WriteBinaryFileCommand(
    env.commandContext,
  ).execute({
    path,
    realm,
    base64Content,
    useNonConflictingFilename: true,
  } as any);
  let img: any;
  for (let i = 0; i < 15 && !(img instanceof ImageDef); i++) {
    img = await env.store?.get?.(
      file?.fileIdentifier ?? new URL(path, realm).href,
    );
    if (!(img instanceof ImageDef)) await pause(800);
  }
  if (!(img instanceof ImageDef))
    throw new Error('the picture was saved but wouldn’t load');
  return img as ImageDef;
}

// what a run took before goes before it takes anything, so a run that fails
// partway never leaves views of two cards (or a view it didn't ask for)
export function clearShots(shot: any) {
  for (const f of ['image', 'isolated', 'embedded', 'fitted']) shot[f] = null;
  shot.shotWidth = null;
  shot.shotHeight = null;
}

// each view, taken one by one, handed back together only once every one
// worked (one failing leaves none of them)
export async function takeAll<S extends { name: string }, T>(
  shots: readonly S[],
  take: (shot: S) => Promise<T>,
) {
  const took: Record<string, T> = {};
  for (const shot of shots) took[shot.name] = await take(shot);
  return took;
}

// '' and anything unknown mean the whole card
const viewOf = (v: string | null | undefined) =>
  SHOT_VIEWS.includes(String(v)) ? String(v) : 'isolated';
const titleOf = (c: any) =>
  String(c?.cardTitle ?? c?.title ?? c?.id?.split('/').pop() ?? 'card');
const slug = (s: string) =>
  s
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '')
    .slice(0, 40) || 'card';

async function toBase64(blob: Blob) {
  const buf = new Uint8Array(await blob.arrayBuffer());
  let bin = '';
  for (let i = 0; i < buf.length; i += 0x8000)
    bin += String.fromCharCode(...buf.subarray(i, i + 0x8000));
  return btoa(bin);
}

class ShotView extends Component<typeof Screenshot> {
  @tracked busy = false;
  @tracked problem = '';

  get view() {
    return viewOf(this.args.model.view);
  }
  get every() {
    return this.view === 'all';
  }
  get targetTitle() {
    const c = this.args.model.card;
    return c ? titleOf(c) : '';
  }
  get sizeText() {
    const m = this.args.model;
    return m.shotWidth && m.shotHeight
      ? `${m.shotWidth} × ${m.shotHeight}`
      : '';
  }
  setView = (v: string) => {
    this.args.model.view = v;
  };
  setNum = (name: 'width' | 'height' | 'scale', ev: Event) => {
    const n = Number((ev.target as HTMLInputElement).value);
    (this.args.model as any)[name] = Number.isFinite(n) && n > 0 ? n : null;
  };
  toggleFull = () => {
    this.args.model.fullPage = !this.args.model.fullPage;
  };
  shootNow = async () => {
    this.busy = true;
    this.problem = '';
    try {
      const ctx = (this.args.context as any)?.commandContext;
      await this.args.model.cascadeRun!({
        commandContext: ctx,
        store: (this.args.context as any)?.store,
      });
      if (ctx)
        await new SaveCardCommand(ctx).execute({
          card: this.args.model,
        } as any);
    } catch (e: any) {
      this.problem = e?.message ?? String(e);
    } finally {
      this.busy = false;
    }
  };

  <template>
    <article class='shot' data-screenshot>
      <header>
        <span class='mark'>◰</span>
        <strong>Screenshot</strong>
        <span class='what'>{{if
            this.targetTitle
            this.targetTitle
            'wire in a card'
          }}</span>
      </header>
      <div class='seg' role='group' aria-label='Which view'>
        <button
          type='button'
          aria-pressed={{if (eq this.view 'isolated') 'true' 'false'}}
          {{on 'click' (fn this.setView 'isolated')}}
        >Whole card</button>
        <button
          type='button'
          aria-pressed={{if (eq this.view 'embedded') 'true' 'false'}}
          {{on 'click' (fn this.setView 'embedded')}}
        >Small view</button>
        <button
          type='button'
          aria-pressed={{if (eq this.view 'fitted') 'true' 'false'}}
          {{on 'click' (fn this.setView 'fitted')}}
        >Tile</button>
        <button
          type='button'
          aria-pressed={{if (eq this.view 'all') 'true' 'false'}}
          data-shot-every
          {{on 'click' (fn this.setView 'all')}}
        >Every view</button>
      </div>
      <div class='row small'>
        <input
          type='number'
          min='100'
          aria-label='Width in pixels'
          placeholder='width'
          value={{@model.width}}
          data-shot-width
          {{on 'input' (fn this.setNum 'width')}}
        />
        <span>×</span>
        <input
          type='number'
          min='100'
          aria-label='Height in pixels'
          placeholder='height'
          value={{@model.height}}
          data-shot-height
          {{on 'input' (fn this.setNum 'height')}}
        />
        <input
          class='scale'
          type='number'
          min='1'
          max='3'
          aria-label='Sharpness (1 to 3)'
          placeholder='1×'
          value={{@model.scale}}
          {{on 'input' (fn this.setNum 'scale')}}
        />
        <label><input
            type='checkbox'
            checked={{@model.fullPage}}
            {{on 'change' this.toggleFull}}
          />
          full length</label>
      </div>
      <section class='out' aria-live='polite'>
        {{#if this.problem}}
          <p class='problem'>{{this.problem}}</p>
        {{else if this.busy}}
          <p class='wait'>Taking the picture…</p>
        {{else if this.every}}
          {{#if @model.isolated}}
            <div class='views'>
              <figure class='big'><img
                  src={{@model.isolated.url}}
                  alt='Whole card'
                /><figcaption>Whole card</figcaption></figure>
              {{#if @model.embedded}}<figure><img
                    src={{@model.embedded.url}}
                    alt='Small view'
                  /><figcaption>Small view</figcaption></figure>{{/if}}
              {{#if @model.fitted}}<figure><img
                    src={{@model.fitted.url}}
                    alt='Tile'
                  /><figcaption>Tile</figcaption></figure>{{/if}}
            </div>
          {{else}}
            <p class='wait'>All three views appear here after a run.</p>
          {{/if}}
        {{else if @model.image}}
          <img
            src={{@model.image.url}}
            alt='Screenshot of {{this.targetTitle}}'
          />
        {{else}}
          <p class='wait'>The picture appears here after a run.</p>
        {{/if}}
      </section>
      <footer>
        <span class='by'>{{this.sizeText}}</span>
        <button
          type='button'
          class='go'
          disabled={{this.busy}}
          data-shot-now
          {{on 'click' this.shootNow}}
        >{{if this.busy 'Taking…' 'Take now'}}</button>
      </footer>
    </article>
    <style scoped>
      .shot {
        height: 100%;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 12px;
        background: var(--cc-surface, #16181d);
        color: #ece6f7;
        font:
          13px/1.4 Inter,
          system-ui,
          sans-serif;
        overflow: hidden;
      }
      header {
        display: flex;
        align-items: baseline;
        gap: 8px;
      }
      .mark {
        color: #c4b5fd;
      }
      .what {
        color: #a99cc4;
        font-size: 12px;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .seg {
        display: flex;
        flex-wrap: wrap;
        gap: 4px;
      }
      .views {
        display: grid;
        grid-template-columns: 1fr 1fr;
        gap: 6px;
        width: 100%;
      }
      .views .big {
        grid-column: 1 / -1;
      }
      .views figure {
        margin: 0;
        min-width: 0;
      }
      .views img {
        display: block;
        width: 100%;
        max-height: 220px;
        object-fit: contain;
        object-position: top;
        border-radius: 4px;
      }
      .views figcaption {
        font-size: 11px;
        color: #a99cc4;
        text-align: center;
      }
      .seg button {
        flex: 1;
        background: var(--cc-well, #0d0f12);
        color: #a99cc4;
        border: 1px solid #352c48;
        border-radius: 6px;
        padding: 4px 8px;
        font: inherit;
        cursor: pointer;
      }
      .seg button[aria-pressed='true'] {
        background: #2a2340;
        color: #ece6f7;
        border-color: #c4b5fd;
      }
      .row {
        display: flex;
        gap: 6px;
        align-items: center;
      }
      .small {
        font-size: 12px;
        color: #a99cc4;
      }
      input[type='number'] {
        width: 0;
        flex: 1;
        box-sizing: border-box;
        background: var(--cc-well, #0d0f12);
        color: #ece6f7;
        border: 1px solid #352c48;
        border-radius: 6px;
        padding: 4px 6px;
        font: inherit;
      }
      .scale {
        flex: 0 0 48px;
      }
      label {
        display: flex;
        gap: 4px;
        align-items: center;
        white-space: nowrap;
      }
      button:focus-visible,
      input:focus-visible {
        outline: 2px solid #c4b5fd;
        outline-offset: 1px;
      }
      .out {
        flex: 1;
        min-height: 0;
        overflow: auto;
        background: var(--cc-well, #0d0f12);
        border-radius: 6px;
        padding: 6px;
        display: grid;
        place-items: center;
      }
      .out img {
        max-width: 100%;
        max-height: 100%;
        object-fit: contain;
      }
      .wait {
        margin: 0;
        color: #857aa0;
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
        color: #857aa0;
        font-size: 11px;
      }
      .go {
        background: #c4b5fd;
        color: #17131f;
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

export class Screenshot extends CardDef {
  static displayName = 'Screenshot';
  static icon = CameraIcon;
  static cascadeKind = 'step';
  static cascadeHide = ['shotWidth', 'shotHeight'];
  // what a copy without results keeps (its settings); the rest is what a run made
  static cascadeInputs = [
    'card',
    'view',
    'width',
    'height',
    'scale',
    'fullPage',
  ];
  static cascadeMakes = ['the pictures it takes, in captures/'];
  static cascadeLabels = {
    card: 'the card to capture',
    view: 'view (isolated, embedded, fitted or all)',
    isolated: 'the whole card',
    embedded: 'the small view',
    fitted: 'the tile',
    width: 'width (px)',
    height: 'height (px)',
    scale: 'sharpness (1–3)',
    fullPage: 'full length',
    image: 'the picture',
  };

  @field card = linksTo(CardDef);
  @field view = contains(StringField);
  @field width = contains(NumberField);
  @field height = contains(NumberField);
  @field scale = contains(NumberField);
  @field fullPage = contains(BooleanField);
  // out
  @field image = linksTo(ImageDef);
  // each view's picture (with "every view", all three)
  @field isolated = linksTo(ImageDef);
  @field embedded = linksTo(ImageDef);
  @field fitted = linksTo(ImageDef);
  @field shotWidth = contains(NumberField);
  @field shotHeight = contains(NumberField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Screenshot) {
      return this.card ? `Screenshot of ${titleOf(this.card)}` : 'Screenshot';
    },
  });

  cascadeSummary() {
    if (viewOf(this.view) === 'all')
      return this.isolated ? `every view of ${titleOf(this.card)}` : '';
    return this.shotWidth && this.shotHeight
      ? `${this.shotWidth} × ${this.shotHeight}`
      : '';
  }

  async cascadeRun(env: Env) {
    const ctx = env.commandContext;
    if (!ctx)
      throw new Error(
        'this view can’t take pictures; run it from its workspace',
      );
    const target: any = this.card;
    if (!target?.id)
      throw new Error('wire in a card to capture (it has to be saved)');
    const realm = (this as any)[realmURL]?.href;
    if (!realm)
      throw new Error('save the Screenshot card in a workspace first');
    const w = Number(this.width),
      h = Number(this.height),
      s = Number(this.scale);
    const view = viewOf(this.view);
    const name = slug(titleOf(target));
    const targetRealm = target[realmURL]?.href ?? realm;
    // what an earlier run took goes first, so a run that fails partway never
    // leaves views of two cards (or a view this run didn't ask for) behind
    clearShots(this);
    // the tile and "every view" come from the realm server's renderer
    if (view === 'all' || view === 'fitted') {
      const shots =
        view === 'all' ? SHOTS : SHOTS.filter((x) => x.name === 'fitted');
      // taken one by one, put on the card together once every one worked
      const took = await takeAll(shots, async (shot) => {
        env.say?.(`${shot.label}…`);
        const spec: any =
          shot.name === 'fitted' && w > 0 && h > 0
            ? { envelope: { width: Math.round(w), height: Math.round(h) } }
            : shot.spec;
        const b64 = await screenshotOf(
          String(target.id),
          targetRealm,
          shot.name,
          spec,
          realm,
        );
        return savePicture(
          env,
          realm,
          `captures/${name}-${shot.name}${env.round && env.round > 1 ? `-r${env.round}` : ''}.png`,
          b64,
        );
      });
      for (const [k, img] of Object.entries(took)) (this as any)[k] = img;
      this.image = view === 'all' ? this.isolated : this.fitted;
      env.say?.(
        `Captured ${view === 'all' ? 'every view of ' : 'the tile of '}${titleOf(target)}`,
      );
      return;
    }
    const input: any = {
      card: target,
      format: view,
    };
    if (w > 0 && h > 0) {
      input.viewportWidth = Math.round(w);
      input.viewportHeight = Math.round(h);
    }
    if (s >= 1) input.deviceScaleFactor = Math.min(3, s);
    if (this.fullPage) input.fullPage = true;
    let out: any;
    for (let i = 0; i < 4; i++) {
      try {
        out = await new CaptureCardTool(ctx).execute(input);
        break;
      } catch (e: any) {
        if (!/still rendering|retry/i.test(String(e?.message)) || i === 3)
          throw e;
        await new Promise((r) => setTimeout(r, 3000));
      }
    }
    const cap = out?.captures?.[0];
    if (!cap?.url) throw new Error('the capture came back empty');
    const res = await fetch(cap.url);
    if (!res.ok)
      throw new Error(
        `the picture was taken but couldn’t be fetched (${res.status})`,
      );
    const base64Content = await toBase64(await res.blob());
    const img = await savePicture(
      env,
      realm,
      `captures/${name}.png`,
      base64Content,
    );
    this.image = img;
    (this as any)[view] = img;
    this.shotWidth = cap.width ?? null;
    this.shotHeight = cap.height ?? null;
    env.say?.(
      `Captured ${titleOf(target)}${cap.width ? ` (${cap.width} × ${cap.height})` : ''}`,
    );
  }

  static isolated = ShotView;
  static embedded = ShotView;
  static fitted = ShotView;
}
