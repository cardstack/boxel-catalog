import {
  CardDef,
  Component,
  FieldDef,
  contains,
  containsMany,
  field,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import TextAreaField from '@cardstack/base/text-area';
import { tracked } from '@glimmer/tracking';
import { TrackedObject } from 'tracked-built-ins';
import { fn } from '@ember/helper';
import { on } from '@ember/modifier';
import { dropTask, restartableTask, timeout } from 'ember-concurrency';
import { htmlSafe } from '@ember/template';
import { registerDestructor } from '@ember/destroyable';
import Modifier, { modifier } from 'ember-modifier';
import { eq } from '@cardstack/boxel-ui/helpers';
import BrailleIcon from '@cardstack/boxel-icons/braille';
import {
  realmURL,
  subscribeToRealm,
  type KeyReadiness,
} from '@cardstack/runtime-common';
import {
  operation,
  operations,
  params,
  OperationsError,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import OpenSecureWindowTool from '@cardstack/boxel-host/tools/open-secure-window';
import WriteTextFileCommand from '@cardstack/boxel-host/tools/write-text-file';
import ReadSourceCommand from '@cardstack/boxel-host/tools/read-source';
import { PageScaffold } from '@cardstack/pretui/components/page-scaffold';
import { LayoutControl } from '@cardstack/pretui/components/layout-control';
import { Breadcrumb } from '@cardstack/pretui/components/breadcrumb';
import { ShopHeader } from './ada/shop-header';
import { pageHref, signHref } from './ada/routes';
import { isBrowserCopy } from './ada/owner';
import { SplitPanes } from '@cardstack/pretui/components/split-panes';
import { Toaster, ToastStore } from '@cardstack/pretui/components/toaster';
import { ToneToaster, ToneToastStore } from './ada/tone-toaster';
import { Toggle } from '@cardstack/pretui/components/toggle';
import { FileTrigger } from '@cardstack/pretui/components/file-trigger';
import { PropertySheet } from '@cardstack/pretui/components/property-sheet';
import { ReadinessPanel } from '@cardstack/pretui/components/readiness-panel';
import { SegmentedControl } from '@cardstack/pretui/components/segmented-control';
import { Button } from '@cardstack/pretui/components/button';
import PlusIcon from '@cardstack/boxel-icons/plus';
import { AlertDialog } from '@cardstack/pretui/components/alert-dialog';
import {
  Timeline,
  type TimelineEvent,
} from '@cardstack/pretui/components/timeline';
import { SwatchChip } from '@cardstack/pretui/components/swatch-chip';
import { Stat } from '@cardstack/pretui/components/stat';
import { Field } from '@cardstack/pretui/components/field';
import { Input as TextInput } from '@cardstack/pretui/components/input';
import { Textarea as TextArea } from '@cardstack/pretui/components/textarea';
import { Callout } from '@cardstack/pretui/components/callout';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import {
  DesignerPanel,
  DesignerFold,
  DESIGNER_IDEAS,
  SPLIT_IDEA,
} from './ada/designer-panel';
import {
  PALETTES,
  SIGN_DEFAULTS,
  allStyles,
  catalogFromCards,
  LOADING_STYLE,
  AISLES,
  templateById,
  variantFor,
  PRESELECT_KEY,
  SET_MATES,
  type SignValues,
} from './ada/templates';
import { ShareHead } from './ada/share-head';
import { svgUri, logoInColor } from './ada/sign-art';
import { logoInk } from './ada/rules';
import { PaletteGrid } from './ada/palette-grid';
import {
  askedSize,
  colorAnswer,
  letterHeightNote,
  outgrown,
  outgrownWhy,
  signLook,
  signNotes,
  withColorAnswer,
} from './ada/designer-reply';
import { pictogramById } from './ada/pictograms';
import { LoadFonts } from './ada/fonts';
import { DocumentScroll } from './ada/document-scroll';
import { StyleEdit } from './ada/style-edit';
import { estimatePrice, dollars, MOUNTING_CENTS } from './ada/pricing';
import {
  LOGO_PLACES,
  LOGO_SIZES,
  LOGO_SIZE_NAMES,
  autoLogoSize,
  logoChoice,
  saveLogoChoice,
  type LogoFitting,
} from './ada/layout';
import {
  cart,
  newLineId,
  money,
  MOUNTINGS,
  UNIT_CENTS,
  designLine,
  saveDesignRecord,
  recordedHash,
  recordedRevision,
  logoExtrasFrom,
  type CartLine,
} from './ada/cart';
import { DesignSave } from './ada/design-save';
import { DesignQuote, PriceQuote } from './ada/price-quote';
import { hasShopPrice } from './ada/design-prices';
import {
  startPayment,
  confirmPayment,
  payErrorText,
  returnedSession,
  orderCents,
} from './ada/pay';
import {
  DESIGN_LIMITED,
  LOOKUP_LIMITED,
  LOOKUP_REFUSED,
  NOT_READ,
  NO_BRAND,
  brandOptions,
  brands,
  brandPalette,
  brandPair,
  colorName,
  kitFrom,
  syncBrands,
  takeLookup,
  type BrandKit,
} from './ada/brand-lookup';
import { LetteringSample, BrandBox } from './ada/brand-offer';
import { quietFileInput } from './ada/brand-add';
import { APP_ROOT, appPath, importModule } from './ada/realm-root';

// What the AI is told. It is part of the designSign request, so changing a
// word here changes the request's fingerprint and the key's owner approves it
// again before the key is sent with it.
const DESIGNER_PROMPT = `You edit ADA sign programs for a 3D-printed sign maker. A program is a small JavaScript module that describes one sign as data. The builder turns it into a printable 3MF: it adds contracted (Grade 2) braille itself and enforces every ADA 2010 §703 rule (raised capitals at least 1/32 in, letter height 5/8 to 2 in, spacing, braille placement, the 6 in pictogram field), so you never draw braille or worry about those numbers beyond the ranges below.

The module exports:
- meta = { name, description } (one short sentence).
- params = { ... }: plain values (numbers, strings, booleans).
- controls(gui): lil-gui style sliders over params: gui.add(params, key, min, max, step).name('Label'), gui.add(params, key, ['a', 'b']) for a choice, gui.add(params, key) for a text field or a toggle.
- default function sign(p) returning { width, minHeight, cornerRadius, capHeight, letterGap, lineSpacing, tactile, visual, pictogram, align, border, accents } in millimeters (1 in = 25.4 mm). Only tactile is required.
  - tactile: array of 1 or 2 lines of raised text, short words; they are printed in capitals.
  - visual: array of lines printed flush (not tactile): names, titles, instructions.
  - pictogram: one of men, women, all-gender, accessible, baby-change, stairs, elevator, exit, no-smoking, water, information, telephone. It gets a 6 in field above the text, so the plate must be at least about 8 in wide and 10 in tall.
  - capHeight 15.9 to 50.8; letterGap 3.2 to 6; lineSpacing 1.35 to 1.7; align 'center' or 'left'; border true draws a raised border.
  - accents: flush inlay decoration in the third color, never raised: { kind: 'band', edge: 'top'|'bottom'|'left'|'right', size } | { kind: 'rule', thickness, length (fraction of the width) } | { kind: 'path', d (SVG path data), x, y, w, h (mm from the plate's top-left), viewBox: [0, 0, 100, 100] }.

Colors are not yours to set: the person picks the plate, raised and inlay colors from the palettes in the toolbar. If they ask for a color, change everything else they asked for and tell them to pick the color from the palette; never claim you changed a color.

Rules: no import statements, no network, no eval, no randomness, no timers. Keep 4 to 8 controls. Shoppers are office managers, not makers, so labels are plain shop language: prefer choices (Small / Standard / Large, Snug / Airy, Square / Soft / Round) over numbers, give sizes in inches as "Width (in)", and never mention millimeters, programs, parameters, braille cells or file formats. Keep the existing controls and their names unless asked. Keep the user's existing text and choices unless they ask to change them. Return the whole program, never a fragment.

Reply with one short sentence saying what you changed, written to the person, then the complete program in a single \`\`\`js code block, and nothing after it.`;

// The heavy half (three.js, the font, braille, CSG) loads only when the
// editor opens. Lists and tiles of signs never import it.
let enginePromise: Promise<any> | undefined;
function loadEngine() {
  enginePromise ??= importModule(new URL('ada/engine', APP_ROOT).href);
  return enginePromise!;
}

interface Gate {
  id: string;
  name: string;
  state:
    | 'pass'
    | 'fail'
    | 'blocked'
    | 'running'
    | 'pending'
    | 'skipped'
    | 'unknown';
  caption?: string;
  value?: string;
}

function signValues(model: any): SignValues {
  let v: any = { ...SIGN_DEFAULTS };
  for (let key of Object.keys(SIGN_DEFAULTS)) {
    let value = model?.[key];
    if (value !== undefined && value !== null && value !== '') v[key] = value;
  }
  v.visualText = model?.visualText ?? '';
  v.pictogram = model?.pictogram ?? '';
  v.border = Boolean(model?.border);
  return v as SignValues;
}

function versionLabel(v: any) {
  return Number(v?.minor) ? `${v.v}.${v.minor}` : String(v?.v ?? '');
}

// Pictogram artwork ships with black fills; recolour it to follow the sign's ink.
// the breadcrumb row: the whole trail, or just the parent link on phones (rem, richest first)
const CRUMB_FORMS = [
  { name: 'trail', minWidth: 24 },
  { name: 'parent', minWidth: 6 },
];
const pictogramMarkup = (svg: string) =>
  htmlSafe(svg.replace(/fill="#000"/g, 'fill="currentColor"'));

// One size a style is sold in, in inches; each size is its own SKU
// (TCT-<skuCode>-<WWHH>) and its own Stripe Price.
export class SignSize extends FieldDef {
  static displayName = 'Sign Size';
  @field widthIn = contains(NumberField);
  @field heightIn = contains(NumberField);
  // hidden from the shop; a size with a Stripe Price is retired, never removed
  @field retired = contains(BooleanField);
}

// One saved state of a sign: its program (a file, for each major version)
// and its slider values.

export class SignVersion extends FieldDef {
  static displayName = 'Sign Version';
  @field v = contains(NumberField);
  @field minor = contains(NumberField);
  @field at = contains(StringField);
  @field note = contains(StringField);
  // slider values as JSON
  @field values = contains(StringField);
  // Signs/<sign>/v<n>.sign.js, the program for this major version
  @field file = contains(StringField);

  static embedded = class Embedded extends Component<typeof SignVersion> {
    <template>
      <span>v{{@model.v}}{{if @model.minor '.'}}{{if @model.minor @model.minor}}
        {{@model.note}}</span>
    </template>
  };
}

interface Control {
  key: string;
  label: string;
  kind: 'number' | 'boolean' | 'choice' | 'text';
  min?: number;
  max?: number;
  step?: number;
  options?: { label: string; value: unknown }[];
}

interface Run {
  ok: boolean;
  error?: string;
  meta?: { name?: string; description?: string };
  params?: Record<string, unknown>;
  controls?: Control[];
}

interface Design {
  values: SignValues;
  gates: Gate[];
  ready: boolean;
  braille: { unicode: string; engine: string; warnings: string[] };
  layout: {
    width: number;
    height: number;
    logo?: { fitting: LogoFitting } | null;
  };
  built: { group: any; parts: any[]; triangles: number };
}

interface Limits {
  for: string;
  ranges: Record<string, [number, number]>;
  hidden: string[];
}

type View = 'front' | 'angle';
type Colors = Pick<SignValues, 'backingColor' | 'raisedColor' | 'inlayColor'>;

function parseJSON<T>(text: string | undefined | null, fallback: T): T {
  if (!text) return fallback;
  try {
    let v = JSON.parse(text);
    return v && typeof v === 'object' ? v : fallback;
  } catch {
    return fallback;
  }
}

interface StageSignature {
  Element: HTMLCanvasElement;
  Args: {
    Positional: [
      string,
      Record<string, unknown>,
      Colors,
      View,
      Record<string, unknown>,
    ];
    Named: {
      onBuilt: (run: Run, design: Design) => void;
      onError: (message: string, run?: Run) => void;
    };
  };
}

// Owns the canvas: loads the engine, re-runs the sign program when its
// source, slider values or colors change (debounced, newest wins), designs
// the sign it describes and swaps it into the stage.
class SignStage extends Modifier<StageSignature> {
  stage: any;
  starting: Promise<void> | undefined;
  lastKey = '';
  shapeKey = '';
  design: (Design & { run: Run }) | null = null;
  timer: ReturnType<typeof setTimeout> | undefined;
  run = 0;
  gone = false;

  constructor(owner: any, args: any) {
    super(owner, args);
    registerDestructor(this, () => {
      this.gone = true;
      clearTimeout(this.timer);
      this.stage?.dispose();
    });
  }

  modify(
    canvas: HTMLCanvasElement,
    [source, params, colors, view, extras]: [
      string,
      Record<string, unknown>,
      Colors,
      View,
      Record<string, unknown>,
    ],
    { onBuilt, onError }: StageSignature['Args']['Named'],
  ) {
    this.starting ??= loadEngine().then((engine) => {
      if (!this.gone) this.stage = engine.createStage(canvas);
    });
    this.starting.then(() => this.stage?.setView(view));
    if (!source) return;
    let shapeKey = JSON.stringify([source, params, extras]);
    let key = shapeKey + JSON.stringify(colors);
    if (key === this.lastKey) return;
    this.lastKey = key;
    clearTimeout(this.timer);
    let run = ++this.run;
    // only the colors changed: recolor the built sign, no geometry rebuild
    let shown = this.design;
    if (shown && shapeKey === this.shapeKey) {
      loadEngine()
        .then((engine) => engine.recolorDesign(shown, colors))
        .then((design: Design) => {
          if (this.gone || run !== this.run) return;
          this.design = design as Design & { run: Run };
          this.stage?.resize();
          onBuilt(shown!.run, design);
        })
        .catch((e: any) => !this.gone && onError(e?.message ?? String(e)));
      return;
    }
    this.design = null;
    this.timer = setTimeout(async () => {
      try {
        let engine = await loadEngine();
        await this.starting;
        let result = await engine.designFromProgram(
          source,
          params,
          colors,
          extras,
          true,
        );
        if (this.gone || run !== this.run) return;
        if (!result.run.ok || !result.design) {
          onError(
            result.run.error ?? 'The program did not describe a sign.',
            result.run,
          );
          return;
        }
        this.stage?.setSign(result.design.built.group, result.design.layout);
        this.shapeKey = shapeKey;
        this.design = { ...result.design, run: result.run };
        onBuilt(result.run, result.design);
      } catch (e: any) {
        if (!this.gone) onError(e?.message ?? String(e));
      }
    }, BUILD_DELAY_MS);
  }
}

// Saves pending edits when focus leaves the controls or Enter is pressed in
// them; listens on the group so every input inside is covered.
const FlushOnLeave = modifier(
  (element: HTMLElement, [flush]: [(event: Event) => void]) => {
    element.addEventListener('focusout', flush);
    element.addEventListener('keydown', flush);
    return () => {
      element.removeEventListener('focusout', flush);
      element.removeEventListener('keydown', flush);
    };
  },
);

// The editor fills the height it is given, and the preview pane takes what is
// left under the masthead and toolbar, so only the inspector and the checks
// scroll. Host mode hands the card no definite height (until the host's
// fill-height fix lands), so there the editor takes the viewport below its top.
// shortcut: measured in JS because host mode gives no height to resolve against; drop the hosted branch once the host passes one.
const FillHeight = modifier((editor: HTMLElement) => {
  let hosted = Boolean(editor.closest('.host-mode-card'));
  let scroller = (el: HTMLElement) => {
    for (let p = el.parentElement; p && p !== editor; p = p.parentElement) {
      if (/(auto|scroll)/.test(getComputedStyle(p).overflowY)) return p;
    }
    return null;
  };
  // ResizeObserver already calls back at most once a frame, after layout
  let measure = () => {
    if (hosted) {
      let top = Math.max(
        0,
        editor.getBoundingClientRect().top + globalThis.scrollY,
      );
      editor.style.setProperty(
        '--editor-h',
        `${Math.max(480, globalThis.innerHeight - top)}px`,
      );
    }
    let work = editor.querySelector<HTMLElement>('[data-editor-work]');
    if (!work) return;
    let offset =
      work.getBoundingClientRect().top -
      editor.getBoundingClientRect().top +
      (scroller(work)?.scrollTop ?? 0);
    // a small floor only, so a short window still fits without a page scroll
    editor.style.setProperty(
      '--work-h',
      `${Math.max(200, editor.clientHeight - offset - 16)}px`,
    );
  };
  let observer = new ResizeObserver(measure);
  observer.observe(editor);
  globalThis.addEventListener('resize', measure);
  return () => {
    observer.disconnect();
    globalThis.removeEventListener('resize', measure);
  };
});

interface WidthSignature {
  Element: HTMLElement;
  Args: { Positional: [(width: number) => void] };
}

// Reports the editor's own width, so the panes can stack in a narrow pane
// whatever the window is doing.
class WidthWatch extends Modifier<WidthSignature> {
  observer: ResizeObserver | undefined;
  report: ((width: number) => void) | undefined;

  constructor(owner: any, args: any) {
    super(owner, args);
    registerDestructor(this, () => this.observer?.disconnect());
  }

  modify(element: HTMLElement, [report]: [(width: number) => void]) {
    this.report = report;
    if (this.observer) return;
    this.observer = new ResizeObserver((entries) => {
      let width = entries[0]?.contentRect.width ?? element.clientWidth;
      this.report?.(width);
    });
    this.observer.observe(element);
  }
}

const F = (...forms: [string, number][]) =>
  forms.map(([name, minWidth]) => ({ name, minWidth }));
const VIEW_FORMS = F(['text', 10], ['menu', 0]);
const CODE_FORMS = F(['label', 7.5], ['menu', 0]);
const DOWNLOAD_FORMS = F(['label', 10.5], ['short', 5]);

const VIEW_OPTIONS = [
  { value: 'angle', label: 'Angled' },
  { value: 'front', label: 'Straight on' },
];

const SAVE_DELAY_MS = 500;
// what an owner edits on a catalog style: compared for Unsaved changes
const EDIT_KEYS = [
  'template',
  'source',
  'paramValues',
  'backingColor',
  'raisedColor',
  'inlayColor',
  'brandKit',
  'logoSvg',
  'logoMode',
  'logoSize',
  'logoColor',
];
// what Save writes: the edits plus what the preview works out from them
const DRAFT_KEYS = [
  ...EDIT_KEYS,
  'sliderLimits',
  'tactileText',
  'visualText',
  'pictogram',
  'widthMm',
  'minHeightMm',
  'brailleUnicode',
  'adaReady',
];
// a rebuild waits for a pause in typing; colors and the view skip it
const BUILD_DELAY_MS = 250;

// Signs visitors send in land here, written as that realm's acting user.
// Stripe (test mode): the one price a sign download costs. Fixed here, in
// the checkout request the key's owner approves, so no caller can change it.
const PAY_USE =
  'Tactile starts a Stripe Checkout for one sign download at a fixed price, and checks afterwards that it was paid. Nothing else is sent.';

const BRAND_USE =
  'Tactile sends the website address you type to Firecrawl, which reads its logo, name and colors. Nothing else is sent.';

// What the secure window shows as the reason a card wants the key (at most
// 200 characters).
const KEY_USE =
  'Tactile sends a sign’s program and the change you ask for to GPT 6 Luna, which writes the new program. Nothing else is sent.';

type Need = KeyReadiness | 'not-allowed';

// A size written in a reply ("10 x 8", "10 × 8 in"), as the shop labels sizes
const SIZE_IN_TEXT =
  /(\d+(?:\.\d+)?)\s*(?:in(?:ches)?|")?\s*[x×]\s*(\d+(?:\.\d+)?)/gi;
// "8 × 4, 10 × 4 or 8 × 8 in": the shop's size labels as one phrase
function sizeList(labels: string[]) {
  let bare = labels.map((l) => l.replace(/ in$/, ''));
  return `${new Intl.ListFormat('en', { type: 'disjunction' }).format(bare)} in`;
}
// the first size the text names that isn't the one the sign is drawn at
function namedSize(text: string, drawn: string) {
  for (let m of text.matchAll(SIZE_IN_TEXT)) {
    let label = `${Number(m[1])} × ${Number(m[2])} in`;
    if (label !== drawn) return label;
  }
  return '';
}

// "a 10 × 8 in", "an 8 × 9.5 in"
const aSize = (label: string) =>
  `${/^(8|11|18)\b/.test(label) ? 'an' : 'a'} ${label}`;

// The model's reply: one sentence, then the whole program in a code block.
function splitReply(content: string) {
  let fence = /```(?:js|javascript)?[ \t]*\n([\s\S]*?)```/.exec(content);
  return {
    summary: (fence ? content.slice(0, fence.index) : content).trim(),
    code: fence ? fence[1].trim() + '\n' : '',
  };
}

const DESIGN_INDEX = 'tactile:designs';

// a style's revision is its latest program version
function slugOf(model: any): string {
  let id = String(model?.id ?? 'new-sign');
  return id
    .replace(/\/+$/, '')
    .split('/')
    .pop()!
    .replace(/\.json$/, '');
}

// Styles live under AdaSign/; designs say so, or live under Designs/.
function isStyleCard(model: any): boolean {
  let role = model?.role;
  if (role) return role !== 'design';
  return !String(model?.id ?? '').includes('/Designs/');
}

// the catalog style a card is, or a design was made from
function skuOf(model: any): string {
  return (
    model?.sku ||
    (isStyleCard(model) ? slugOf(model) : model?.template) ||
    'room-name'
  );
}

export function revisionOf(versions: unknown): number {
  let list = (Array.isArray(versions) ? versions : []).filter(Boolean);
  return (
    list.reduce((m: number, v: any) => Math.max(m, Number(v.v) || 0), 0) || 1
  );
}
// self-check: the latest version wins, and an empty or missing list is revision 1
console.assert(
  revisionOf([{ v: 1 }, { v: 3 }, { v: 2 }]) === 3 &&
    revisionOf(undefined) === 1 &&
    revisionOf([null]) === 1,
  'revisionOf',
);
function newDesignId() {
  return `d-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 7)}`;
}

// Timeline yields plain TimelineEvents; a revision tile also carries these
const asTile = (event: TimelineEvent) =>
  event as TimelineEvent & { current: boolean; version: any; label: string };

class StylePage extends Component<typeof AdaSign> {
  @tracked gates: Gate[] = [];
  @tracked ready = false;
  // the checks have run at least once: until then "not ready" means checking, not failed
  @tracked checked = false;
  @tracked braille: Design['braille'] | null = null;
  @tracked size: { width: number; height: number } | null = null;
  @tracked view: View = 'angle';
  @tracked error = '';
  @tracked narrow = false;
  @tracked run: Run | null = null;
  // slider values shown before they are saved
  @tracked overlay: Record<string, unknown> | null = null;
  @tracked starter = '';
  @tracked showCode = false;
  @tracked codeDraft: string | null = null;
  @tracked trimming = false;
  @tracked aiBusy = false;
  @tracked aiReply = '';
  // where the reply sends the shopper next, when it can't do what they asked here
  @tracked aiReplyLink: { label: string; href: string } | null = null;
  @tracked aiError = '';
  // a refusal by the visitor's hourly limit, shown as a pause rather than a failure
  @tracked aiLimited = false;
  // the shopper's cart, shared by every sign page on the site
  shop = cart.load();
  // a visitor's own design: its id, from ?design= or new for this visit
  @tracked designId = '';
  toasts = new ToastStore();
  // Added to cart, on its own green toaster
  cartToasts = new ToneToastStore();
  @tracked lineBusy = '';
  trimmedFor = '';

  constructor(owner: any, args: any) {
    super(owner, args);
    this.designId =
      new URLSearchParams(globalThis.location?.search ?? '').get('design') ||
      newDesignId();
    // a shopper's design is saved once it has a back-office record; the owner's draft has its own Save
    if (this.isLocal) this.save.savedHash = recordedHash(this.designId);
    this.preselectVariant();
    // a new design starts in the brand the shopper ticked "Use on new signs"
    if (this.isLocal) {
      // after this render: the page has already read the colours it would change
      Promise.resolve().then(this.autoBrand);
      syncBrands().then(this.autoBrand);
    }
    // a sign from before programs: start it on its template's program
    if (!this.doc.source) {
      loadEngine().then((engine) => {
        this.starter = engine.starterProgram(this.doc.template ?? 'room-name');
      });
    }
    // Back from Stripe Checkout with a session to check.
    let sessionId = returnedSession();
    if (sessionId && this.isLocal) this.confirmReturn(sessionId);
    // The program file is the sign's program: an edit to it anywhere (Code
    // Mode, an agent, the CLI) shows up here as soon as the realm indexes it.
    let realm = this.realmHref;
    if (realm) {
      this.unsubscribe = subscribeToRealm(realm, this.onRealmEvent);
      this.syncProgramFile();
    }
    globalThis.addEventListener?.('pagehide', this.flushPending);
    registerDestructor(this, () => {
      this.unsubscribe?.();
      clearTimeout(this.fileTimer);
      globalThis.removeEventListener?.('pagehide', this.flushPending);
      this.flushPending();
    });
  }

  // Where the sign's state lives: the card, for someone who may edit it, or
  // a copy in this browser for someone who may not (a visitor on the
  // published site, which admits no writes). The copy is kept in
  // localStorage so a refresh keeps their work.
  get isLocal() {
    return isBrowserCopy(this.args.model, this.args.context);
  }

  // The visitor's own sign's name, since the stored card's title is the
  // sample they started from.
  @tracked localTitle = '';

  get displayTitle() {
    if (this.isLocal && this.localTitle) return this.localTitle;
    return this.args.model.cardTitle ?? 'ADA sign';
  }

  localDoc: any = null;
  @tracked lastDesign: Design | null = null;

  get doc(): any {
    if (this.drafting) {
      this.draftReset;
      this.ownerDraft ??= new TrackedObject(this.initialDraft());
      return this.ownerDraft;
    }
    if (!this.isLocal) return this.args.model;
    // read so a Start over (which drops the copy) re-renders
    this.localReset;
    this.localDoc ??= new TrackedObject(this.initialLocal());
    return this.localDoc;
  }

  // ── the owner's draft of a catalog style ─────────────────────────────

  // An owner's edits (a style or a design) stay in this browser until Save
  // writes them to the card; only a style's save adds a revision.
  get drafting() {
    return !this.isLocal;
  }

  get saveLabel() {
    return this.isStyle ? `Save as revision ${this.nextRevision}` : 'Save';
  }

  get savedLabel() {
    return this.isStyle ? `revision ${this.styleRevision}` : 'the saved design';
  }

  ownerDraft: any = null;
  @tracked draftReset = 0;
  @tracked leaveTo: (() => void) | null = null;

  // Keyed by style + signed-in user. shortcut: the card context has no user, so this reads the host's stored Matrix user id; if it's missing, the realm (the owner's own workspace) stands in. Upgrade when the context exposes the user.
  get draftUser(): string {
    try {
      let id = JSON.parse(
        globalThis.localStorage?.getItem('auth') ?? 'null',
      )?.user_id;
      if (typeof id === 'string' && id) return id;
    } catch {
      // unreadable: fall back to the realm
    }
    return this.realmHref ?? '';
  }

  get draftStorageKey() {
    return `tactile:${this.isStyle ? 'style' : 'design'}-draft:${this.slug}:${this.draftUser}`;
  }

  private initialDraft() {
    let m = this.args.model as any;
    let base: Record<string, unknown> = { notes: [] };
    for (let k of DRAFT_KEYS) base[k] = m[k] ?? null;
    try {
      let saved = JSON.parse(
        globalThis.localStorage?.getItem(this.draftStorageKey) ?? 'null',
      );
      if (saved && typeof saved === 'object') return { ...base, ...saved };
    } catch {
      // private window or blocked storage: start from the saved revision
    }
    return base;
  }

  get draftDirty(): boolean {
    if (!this.drafting) return false;
    let d = this.doc;
    let m = this.args.model as any;
    return (
      Boolean(this.overlay) ||
      EDIT_KEYS.some((k) => (d[k] ?? null) !== (m[k] ?? null))
    );
  }

  get nextRevision() {
    return this.styleRevision + 1;
  }

  get draftStatus() {
    if (!this.drafting) return '';
    if (this.saveRevisionTask.isRunning)
      return this.isStyle ? `Saving revision ${this.nextRevision}…` : 'Saving…';
    return this.draftDirty ? 'Unsaved changes' : '';
  }

  private writeDraft() {
    try {
      if (this.draftDirty)
        globalThis.localStorage?.setItem(
          this.draftStorageKey,
          JSON.stringify(this.ownerDraft),
        );
      else globalThis.localStorage?.removeItem(this.draftStorageKey);
    } catch {
      // storage unavailable: the draft lasts as long as the page
    }
  }

  private dropDraft() {
    this.cancelSave();
    this.localSaveTask.cancelAll();
    this.localDirty = false;
    try {
      globalThis.localStorage?.removeItem(this.draftStorageKey);
    } catch {
      // nothing stored
    }
    this.ownerDraft = null;
    this.draftReset++;
  }

  @tracked confirmDiscard = false;
  askDiscard = () => (this.confirmDiscard = true);
  setDiscardOpen = (open: boolean) => (this.confirmDiscard = open);
  discardDraft = () => {
    this.confirmDiscard = false;
    this.dropDraft();
  };

  // the card write is asked about first: it changes what every shopper sees
  @tracked confirmSave = false;
  askSave = () => (this.confirmSave = true);
  setSaveOpen = (open: boolean) => (this.confirmSave = open);
  saveRevision = () => {
    this.confirmSave = false;
    this.saveRevisionTask.perform();
  };

  get saveConfirmTitle() {
    return this.isStyle
      ? `Save as revision ${this.nextRevision}?`
      : 'Save your changes?';
  }

  get saveConfirmText() {
    return this.isStyle
      ? `This adds revision ${this.nextRevision} to the catalog style. Shoppers see it right away.`
      : 'This saves your changes to the card.';
  }

  // the one card write: every drafted value, plus one history entry for a style
  saveRevisionTask = dropTask(async () => {
    if (this.overlay) {
      this.saveTask.cancelAll();
      this.flushSave();
    }
    if (!this.draftDirty) return;
    let draft = this.ownerDraft;
    let model = this.args.model as any;
    let v = this.nextRevision;
    let notes: string[] = draft.notes ?? [];
    let note = (
      notes.length ? notes.slice(-3).join('; ') : 'Edited the style'
    ).slice(0, 140);
    let source = draft.source || this.starter;
    let file = `Signs/${this.slug}/v${v}.sign.js`;
    for (let k of DRAFT_KEYS) {
      let value = k === 'source' ? source : (draft[k] ?? null);
      if ((model[k] ?? null) !== value) model[k] = value;
    }
    if (!this.isStyle) {
      this.committing = true;
      try {
        this.writeProgram(source);
      } finally {
        this.committing = false;
      }
      this.dropDraft();
      return;
    }
    model.versions = [
      ...(model.versions ?? []).filter(Boolean),
      new SignVersion({
        v,
        minor: 0,
        note,
        values: model.paramValues ?? '{}',
        file,
        at: new Date().toISOString(),
      }),
    ];
    this.committing = true;
    try {
      this.writeProgram(source);
      await this.writeProgramFile(file, source);
    } finally {
      this.committing = false;
    }
    this.dropDraft();
  });

  committing = false;

  // Leaving with unsaved changes asks first; the draft is kept either way
  // until the owner picks.
  // the shell asks before it switches style
  leaveThen = (go: () => void) => {
    if (this.draftDirty) this.leaveTo = go;
    else go();
  };

  cancelLeave = () => (this.leaveTo = null);

  discardAndLeave = () => {
    let go = this.leaveTo;
    this.leaveTo = null;
    this.dropDraft();
    go?.();
  };

  saveAndLeave = async () => {
    let go = this.leaveTo;
    this.leaveTo = null;
    await this.saveRevisionTask.perform();
    go?.();
  };

  setLeaveOpen = (open: boolean) => {
    if (!open) this.leaveTo = null;
  };

  get leaveOpen() {
    return Boolean(this.leaveTo);
  }

  // ── identity: styles and designs ─────────────────────────────────────

  // a brand and logo belong to a shopper's own design, not to a catalog style's master
  get brandTools() {
    return this.isLocal || !this.isStyle;
  }
  get isStyle() {
    return isStyleCard(this.args.model);
  }
  // staff on a catalog style (they can write it): the AI panel folds away and speaks to staff
  get staffStyle() {
    return !this.isLocal && this.isStyle;
  }
  get aiStyle() {
    return this.staffStyle ? { revision: this.nextRevision } : null;
  }

  get skuId(): string {
    return skuOf(this.args.model);
  }

  get skuLabel() {
    // a style the shop doesn't list still has its own name
    return (
      templateById(this.skuId)?.label ??
      ((this.isStyle && this.args.model.productName) || this.template.label)
    );
  }

  // the style's own revision: its latest program
  get styleRevision() {
    return revisionOf((this.args.model as any).versions);
  }

  // another style's revision, read from its card; 1 only when it can't be read
  private async revisionOfStyle(id: string): Promise<number> {
    let realm = this.realmHref;
    if (!realm) return 1;
    try {
      let response = await globalThis.fetch(
        new URL(`AdaSign/${id}`, APP_ROOT).href,
        {
          headers: { Accept: 'application/vnd.card+json' },
        },
      );
      if (!response.ok) return 1;
      let json = await response.json();
      return revisionOf(json?.data?.attributes?.versions);
    } catch {
      return 1;
    }
  }

  get origin() {
    if (this.isLocal) {
      let rev = this.doc.skuRevision ?? this.styleRevision;
      return `Your design, from ${this.skuLabel} · revision ${rev}`;
    }
    if (this.isStyle) return `Catalog style · revision ${this.styleRevision}`;
    let m = this.args.model as any;
    return `Design from ${this.skuLabel}${m.skuRevision ? ` · revision ${m.skuRevision}` : ''}`;
  }

  get draftKey() {
    return `tactile:design:${this.designId}`;
  }

  // The style's own values: where a visitor's new design starts. History
  // is not copied; a design's history starts at its first change.
  private styleValues() {
    let m = this.args.model as any;
    return {
      template: m.template,
      source: m.source,
      paramValues: m.paramValues,
      sliderLimits: m.sliderLimits,
      backingColor: m.backingColor,
      raisedColor: m.raisedColor,
      inlayColor: m.inlayColor,
      brandKit: m.brandKit,
      logoSvg: m.logoSvg,
      logoMode: m.logoMode,
      logoSize: m.logoSize,
      logoColor: m.logoColor,
    };
  }

  private initialLocal() {
    let fresh = {
      ...this.styleValues(),
      versions: [],
      sku: this.skuId,
      skuRevision: this.styleRevision,
      designId: this.designId,
    };
    try {
      let saved = JSON.parse(
        globalThis.localStorage?.getItem(this.draftKey) ?? 'null',
      );
      if (saved && typeof saved === 'object' && saved.source) {
        // a design belongs to one style's page
        if (saved.sku && saved.sku !== this.skuId) {
          this.openStyle(saved.sku, this.designId);
        }
        return { ...fresh, ...saved };
      }
    } catch {
      // private window or blocked storage: start from the style
    }
    return fresh;
  }

  // Saved only once it differs from the style, so looking at a style
  // never makes a design.
  private get designStarted() {
    let doc = this.localDoc;
    if (!doc) return false;
    if ((doc.versions ?? []).length) return true;
    let style: Record<string, unknown> = this.styleValues();
    return Object.keys(style).some(
      (k) => (doc[k] ?? null) !== (style[k] ?? null),
    );
  }

  // the visitor's draft: one localStorage write per burst of changes
  localDirty = false;

  persistLocal() {
    if (!this.isLocal && !this.drafting) return;
    this.localDirty = true;
    this.localSaveTask.perform();
  }

  localSaveTask = restartableTask(async () => {
    await timeout(SAVE_DELAY_MS);
    this.writeLocal();
  });

  writeLocal() {
    this.localDirty = false;
    if (this.drafting) return this.writeDraft();
    if (!this.localDoc || !this.designStarted) return;
    try {
      globalThis.localStorage?.setItem(
        this.draftKey,
        JSON.stringify({ ...this.localDoc, title: this.localTitle }),
      );
      let index = parseJSON<any[]>(
        globalThis.localStorage?.getItem(DESIGN_INDEX),
        [],
      ).filter((d) => d?.id !== this.designId);
      index.unshift({
        id: this.designId,
        sku: this.skuId,
        title: this.localTitle || this.skuLabel,
        at: new Date().toISOString(),
      });
      globalThis.localStorage?.setItem(
        DESIGN_INDEX,
        JSON.stringify(index.slice(0, 40)),
      );
    } catch {
      // storage unavailable: the design lasts as long as the page
    }
    this.showDesignInAddress();
    // A design with a back-office record keeps it current as the shopper edits; a failed save keeps the browser copy and tries again on the next edit.
    // Once in the cart, the record follows its cart line instead (Update cart writes it), so Add as a new sign leaves the first record as its line.
    if (this.save.unsaved && !this.cartLine) this.save.save();
  }

  private showDesignInAddress() {
    try {
      let url = new URL(globalThis.location.href);
      if (url.searchParams.get('design') === this.designId) return;
      url.searchParams.set('design', this.designId);
      globalThis.history?.replaceState(globalThis.history.state, '', url.href);
    } catch {
      // leave the address as it is
    }
  }

  // Another style is another page: its own card, opened in the stack.
  openStyle = (id: string, designId?: string, lineId?: string) => {
    let realm = this.realmHref;
    if (!realm || !templateById(id)) return;
    // the published site opens a style at its route; the workspace stack opens the card
    let url = new URL(
      this.isLocal
        ? signHref(realm, id)
        : new URL(`AdaSign/${id}`, APP_ROOT).href,
    );
    if (designId) url.searchParams.set('design', designId);
    if (lineId) url.searchParams.set('line', lineId);
    if (this.isLocal) {
      globalThis.location.assign(url.href);
    } else {
      this.leaveThen(() => (this.args as any).viewCard?.(url, 'isolated'));
    }
  };

  // Staff: make a design card from this style, in Designs/, and open it.
  @tracked makingDesign = false;
  makeDesign = async () => {
    let realm = this.realmHref;
    let commandContext = this.commandContext;
    if (
      this.isLocal ||
      !this.isStyle ||
      !realm ||
      !commandContext ||
      this.makingDesign
    )
      return;
    this.makingDesign = true;
    try {
      // what's on screen, unsaved changes included
      let m = this.doc;
      let id = newDesignId();
      let onScreen: Record<string, unknown> = {};
      for (let k of Object.keys(this.styleValues())) onScreen[k] = m[k] ?? null;
      let attributes: Record<string, unknown> = {
        ...onScreen,
        paramValues: JSON.stringify(this.params),
        role: 'design',
        sku: this.skuId,
        skuRevision: this.styleRevision,
        versions: [],
      };
      for (let key of [
        'tactileText',
        'visualText',
        'pictogram',
        'widthMm',
        'minHeightMm',
        'capHeightMm',
        'raisedDepthMm',
        'plateThicknessMm',
        'cornerRadiusMm',
        'letterGapMm',
        'lineSpacing',
        'align',
        'border',
        'brailleUnicode',
        'adaReady',
      ]) {
        attributes[key] = m[key] ?? (this.args.model as any)[key] ?? null;
      }
      let doc = {
        data: {
          type: 'card',
          attributes,
          meta: { adoptsFrom: { module: '../ada-sign', name: 'AdaSign' } },
        },
      };
      await new WriteTextFileCommand(commandContext).execute({
        path: `${appPath(realm)}Designs/${id}.json`,
        content: JSON.stringify(doc, null, 2),
        realm,
        overwrite: false,
      });
      (this.args as any).viewCard?.(
        new URL(`Designs/${id}`, APP_ROOT),
        'isolated',
      );
    } catch (e) {
      this.error = 'We couldn’t make a design from this style.';
      console.error(e);
    } finally {
      this.makingDesign = false;
    }
  };

  @tracked localReset = 0;

  unsubscribe: (() => void) | undefined;
  fileTimer: ReturnType<typeof setTimeout> | undefined;
  // the text this tab last wrote to the program file, so its own write
  // coming back as an index event is not mistaken for an outside edit
  lastWritten = '';

  get programPath() {
    return `${appPath(this.realmHref ?? '')}Signs/${this.slug}/program.sign.js`;
  }

  onRealmEvent = (ev: any) => {
    if (ev?.eventName !== 'index') return;
    let path = this.programPath;
    let touched =
      ev.indexType === 'full' ||
      (ev.invalidations ?? []).some((url: string) =>
        String(url).endsWith(path),
      );
    if (!touched) return;
    clearTimeout(this.fileTimer);
    this.fileTimer = setTimeout(() => this.syncProgramFile(), 250);
  };

  // Adopt the program file if it differs from the card's copy; create it
  // from the card's copy if it isn't there yet.
  syncProgramFile = async () => {
    if (this.isLocal) return;
    let commandContext = this.commandContext;
    let realm = this.realmHref;
    if (!commandContext || !realm) return;
    let content: string | undefined;
    let missing = false;
    try {
      let result: any = await new ReadSourceCommand(commandContext).execute({
        path: this.programPath,
        realm,
      });
      content =
        typeof result?.content === 'string' ? result.content : undefined;
      missing = content === undefined;
    } catch (e: any) {
      // ReadSourceCommand reports a missing file as "Error reading file
      // <url>: " with no status, so that counts as missing too. At worst
      // the file is rewritten with the card's own copy of the program.
      missing = /not found|404|does not exist|Error reading file/i.test(
        String(e?.message ?? e),
      );
      if (!missing) return;
    }
    if (missing) {
      let source =
        this.source ||
        (await loadEngine()).starterProgram(this.doc.template ?? 'room-name');
      this.writeProgram(source);
      return;
    }
    let model = this.doc;
    let saved = this.drafting ? (this.args.model as any) : model;
    if (!content || content === saved.source || content === this.lastWritten)
      return;
    this.cancelSave();
    model.source = content;
    this.recordMajor('Edited the program file', content, this.savedParams);
  };

  private writeProgram(source: string) {
    if (this.isLocal || (this.drafting && !this.committing)) return;
    this.lastWritten = source;
    this.writeProgramFile(this.programPath, source);
  }

  onWidth = (width: number) => {
    let narrow = width < 760;
    if (narrow !== this.narrow) this.narrow = narrow;
  };

  get orientation() {
    return this.narrow ? 'vertical' : 'horizontal';
  }

  get source() {
    return this.doc.source || this.starter;
  }

  get savedParams(): Record<string, unknown> {
    return parseJSON(this.doc.paramValues, {});
  }

  get params() {
    return this.overlay ?? this.savedParams;
  }
  // what the drawing gets: the params, and which style they are for (its sizes come from the style's card)
  get stageParams() {
    return { ...this.params, __style: this.skuId };
  }

  get colors(): Colors {
    let v = signValues(this.doc);
    return {
      backingColor: v.backingColor,
      raisedColor: v.raisedColor,
      inlayColor: v.inlayColor,
    };
  }

  // from the shared catalog; this card itself is a style, so its own page never waits for it
  get template() {
    let id = this.doc.template ?? '';
    return (
      templateById(id) ??
      catalogFromCards([this.args.model]).find((t) => t.id === id) ??
      LOADING_STYLE
    );
  }

  get viewChoices() {
    return VIEW_OPTIONS.map((o) => ({
      label: o.label,
      value: o.value,
      group: 'view',
      checked: o.value === this.view,
      onSelect: () => this.setView(o.value),
    }));
  }

  get codeChoices() {
    return [
      {
        label: 'Show the design file',
        value: 'code',
        checked: this.showCode,
        onSelect: () => this.toggleCode(),
      },
    ];
  }

  get palettes() {
    let c = this.colors;
    return PALETTES.map((p) => ({
      ...p,
      active:
        p.backingColor === c.backingColor && p.raisedColor === c.raisedColor,
    }));
  }

  // "Split onto two lines" only fits one line of two or more words
  get designerIdeas() {
    let d = this.doc;
    let lines = String(
      (d.kind === 'plate' ? d.visualText : d.tactileText) ?? '',
    )
      .split('\n')
      .map((l) => l.trim())
      .filter(Boolean);
    let splits = lines.length === 1 && /\s/.test(lines[0]);
    return DESIGNER_IDEAS.filter((idea) => splits || idea !== SPLIT_IDEA);
  }

  // ── complete the set ─────────────────────────────────────────────────

  // The rest of a set: other styles, in this design's colors, each one tap
  // to add as its own design.
  get setMates() {
    let c = this.colors;
    // its own group first, then the hand-picked mates; three keep the band to signs that belong together
    let sameGroup = allStyles()
      .filter((t) => t.group === this.group)
      .map((t) => t.id);
    let ids = [...new Set([...sameGroup, ...(SET_MATES[this.skuId] ?? [])])]
      .filter((id) => id !== this.skuId)
      .slice(0, 3);
    return ids.flatMap((id) => {
      let t = templateById(id);
      // a mate the catalog doesn't have (yet) isn't offered
      if (!t) return [];
      let v = t.values;
      let picto = v.pictogram ? pictogramById(v.pictogram) : undefined;
      let words =
        v.kind === 'plate'
          ? (v.visualText ?? '').split('\n')[0]
          : (v.tactileText ?? '').replace(/\n/g, ' ');
      let w = t.variants[0].widthIn;
      let h = t.variants[0].heightIn;
      return [
        {
          id,
          label: t.label,
          size: t.variants[0].label,
          price: `From ${dollars(Math.min(...t.variants.map((x) => x.priceCents)))}`,
          words,
          busy: this.addingMate === id,
          plateStyle: htmlSafe(
            `--mini-bg: ${c.backingColor}; --mini-ink: ${c.raisedColor}; --mini-ratio: ${w / h};`,
          ),
          pictogramSvg: picto ? pictogramMarkup(picto.svg) : null,
        },
      ];
    });
  }

  @tracked addingMate = '';

  // Adds a set mate as its own design, in this sign's colors and brand, with
  // this sign's logo when it is on here, sized for the mate. A logo that fits
  // the mate at no size leaves it off (the toast says so); any other failing
  // check is named, with a way to open the mate and fix it there.
  addMate = async (id: string) => {
    if (this.addingMate) return;
    this.addingMate = id;
    let t = templateById(id) ?? this.template;
    try {
      let engine = await loadEngine();
      let source = engine.starterProgram(id);
      let colors = this.colors;
      let doc = this.doc;
      let place = logoChoice(doc.logoSize).place;
      let logo: {
        svg: string | null;
        mode: string | null;
        size: string | null;
        color: string | null;
      } =
        this.logoMode === 'off'
          ? { svg: null, mode: null, size: null, color: null }
          : {
              svg: doc.logoSvg ?? null,
              mode: doc.logoMode ?? 'flush',
              size: saveLogoChoice('m', place, false),
              color: (this.logoExtras as any).logoColor ?? null,
            };
      let draw = async () =>
        (
          await engine.designFromProgram(
            source,
            { __style: id },
            colors,
            logoExtrasFrom(logo.svg, logo.mode, logo.size, logo.color),
            true,
          )
        ).design as Design | undefined;
      let logoFails = (x?: Design) =>
        Boolean(
          x &&
          !x.ready &&
          x.gates.some((g) => g.id === 'logo' && g.state === 'fail'),
        );
      let d = await draw();
      let note = '';
      if (logo.svg && logoFails(d)) {
        let fitting = d!.layout.logo?.fitting;
        let best = fitting ? autoLogoSize(fitting, place) : null;
        if (best && best !== 'm') {
          logo = { ...logo, size: saveLogoChoice(best, place, false) };
          d = await draw();
        }
        if (logoFails(d)) {
          logo = { svg: null, mode: null, size: null, color: null };
          d = await draw();
          note = ' without the logo: it doesn’t fit at this size';
        }
      }
      if (!d)
        throw new Error(
          `We couldn’t draw the ${t.label.toLowerCase()} sign just now. Open it to make it there.`,
        );
      if (!d.ready) {
        let why = d.gates
          .filter((g) => g.state === 'fail')
          .map((g) => (g.caption ?? g.name).replace(/\.?$/, '.'))
          .join(' ');
        throw new Error(
          `At ${t.variants[0]?.label ?? 'its size'} it doesn’t pass: ${why || 'a check fails.'} Open it to fix that there.`,
        );
      }
      let designId = newDesignId();
      let v = d.values;
      let title = `${v.tactileText.split('\n').join(' ') || (v.visualText ?? '').split('\n')[0] || t.label} sign`;
      let skuRevision = await this.revisionOfStyle(id);
      let line: CartLine = {
        ...designLine({
          design: d,
          source,
          params: {},
          designId,
          sku: id,
          skuRevision,
          title,
          templateLabel: t.label,
          template: id,
          logo,
          brand: this.brandNameOnLine,
          brandId: this.brandIdOnLine,
        }),
        id: newLineId(),
        qty: 1,
        location: '',
        mounting: MOUNTINGS[0],
        addedAt: new Date().toISOString(),
      };
      // keep it as a design of its own, so it opens in the editor later, wearing the same brand (or none)
      let branded = this.brandChoice !== NO_BRAND;
      try {
        globalThis.localStorage?.setItem(
          `tactile:design:${designId}`,
          JSON.stringify({
            template: id,
            source,
            paramValues: '{}',
            ...colors,
            logoSvg: line.logoSvg,
            logoMode: line.logoMode,
            logoSize: line.logoSize,
            logoColor: line.logoColor,
            brandKit: branded ? doc.brandKit : null,
            brandUse: branded ? this.brandChoice : NO_BRAND,
            brandCustom: branded ? Boolean(doc.brandCustom) : false,
            brandLogo: Boolean(line.logoSvg && doc.brandLogo),
            versions: [
              {
                v: 1,
                minor: 0,
                at: line.addedAt,
                note: `Added with the set, from ${t.label}`,
                values: '{}',
              },
            ],
            sku: id,
            skuRevision,
            designId,
            title,
          }),
        );
        let index = parseJSON<any[]>(
          globalThis.localStorage?.getItem(DESIGN_INDEX) ?? null,
          [],
        );
        index.unshift({ id: designId, sku: id, title, at: line.addedAt });
        globalThis.localStorage?.setItem(
          DESIGN_INDEX,
          JSON.stringify(index.slice(0, 40)),
        );
        this.localReset++;
      } catch {
        // storage unavailable
      }
      this.shop.add(line);
      this.flash(`Added ${t.label.toLowerCase()} to your cart${note}`);
      this.recordDesign(line.id, [
        {
          rev: '1',
          note: `Added with the set, from ${t.label}${note}`,
          at: line.addedAt,
        },
      ]);
    } catch (err: any) {
      // shown where the shopper clicked, not as a payment failure in the cart
      this.toasts.show({
        title: `Couldn’t add ${t.label.toLowerCase()}`,
        message: String(err?.message ?? err),
        tone: 'danger',
        icon: true,
        actionLabel: `Open ${t.label.toLowerCase()}`,
        onAction: () =>
          globalThis.location?.assign(signHref(this.shopRealm, id)),
      });
    } finally {
      this.addingMate = '';
    }
  };

  get limits(): Limits | null {
    let l = parseJSON<Limits | null>(this.doc.sliderLimits, null);
    return l && l.for === this.sourceHash ? l : null;
  }

  @tracked sourceHash = '';

  // The program's sliders as Pret UI property rows, narrowed to the values
  // that keep the sign ADA-ready.
  get specs() {
    let controls = this.run?.controls ?? [];
    let limits = this.limits;
    let hidden = new Set(limits?.hidden ?? []);
    let saved = this.savedParams;
    return controls
      .filter((c) => !hidden.has(c.key))
      .map((c) => {
        let modified = c.key in saved;
        let unitMatch = /\s*\((in|inches|mm)\)$/.exec(c.label);
        let label = unitMatch ? c.label.slice(0, unitMatch.index) : c.label;
        if (c.kind === 'number') {
          let [min, max] = limits?.ranges[c.key] ?? [c.min, c.max];
          let step = Number(c.step) || 1;
          return {
            key: c.key,
            kind: 'number' as const,
            label,
            unit: unitMatch ? unitMatch[1] : undefined,
            min,
            max,
            step,
            precision: step < 0.1 ? 2 : step < 1 ? 1 : 0,
            modified,
          };
        }
        if (c.kind === 'boolean') {
          return { key: c.key, kind: 'toggle' as const, label, modified };
        }
        if (c.kind === 'choice') {
          return {
            key: c.key,
            kind: 'select' as const,
            label,
            options: (c.options ?? [])
              .filter((o) => !hidden.has(`${c.key}=${String(o.value)}`))
              .map((o) => ({ value: String(o.value), label: o.label })),
            modified,
          };
        }
        return { key: c.key, kind: 'text' as const, label, modified };
      });
  }

  get sheetValues() {
    let out: Record<string, any> = {};
    let current = { ...(this.run?.params ?? {}), ...this.params };
    for (let c of this.run?.controls ?? []) {
      let v = current[c.key];
      out[c.key] = c.kind === 'choice' ? String(v) : v;
    }
    return out;
  }

  get checksPassing() {
    return this.gates.filter((g) => g.state === 'pass').length;
  }

  get sizeLabel() {
    if (!this.size) return '—';
    let r = (n: number) => Math.round((n / 25.4) * 10) / 10;
    return `${r(this.size.width)} × ${r(this.size.height)} in`;
  }

  // ── versions ──────────────────────────────────────────────────────────

  get versionList(): any[] {
    let owner = this.drafting ? (this.args.model as any) : this.doc;
    return (owner.versions ?? []).filter(Boolean);
  }

  get currentMajor() {
    return this.versionList.reduce((m, v) => Math.max(m, Number(v.v) || 0), 0);
  }

  get versionTiles() {
    let list = this.versionList;
    let last = list[list.length - 1];
    return list
      .map((v, index) => ({
        id: `${index}-${versionLabel(v)}`,
        label: versionLabel(v),
        title: `Revision ${versionLabel(v)}${v === last ? ' (current)' : ''}`,
        body: v.note ?? '',
        at: v.at || undefined,
        version: v,
        current: v === last,
      }))
      .reverse();
  }

  // relative "3 days ago" times are measured from when the page drew
  now = new Date().toISOString();

  get historyDensity() {
    return this.versionTiles.length > 6 ? 'compact' : 'expanded';
  }

  get slug() {
    return slugOf(this.args.model);
  }

  // a catalog style the shop doesn't sell: hidden, or every size hidden or without a Stripe Price
  get notForSale() {
    return (
      this.isLocal &&
      isStyleCard(this.args.model) &&
      !catalogFromCards([this.args.model]).length
    );
  }
  get shopHref() {
    return pageHref(this.shopRealm, 'shop');
  }
  get makeHref() {
    return pageHref(this.shopRealm, 'make');
  }
  get shopRealm(): string {
    return this.realmHref ?? APP_ROOT;
  }
  get crumbs() {
    let shop = pageHref(this.shopRealm, 'shop');
    return [
      { label: 'Shop', href: shop },
      // every style sold is in the ADA & wayfinding aisle; ?type= opens the shop on this sign's group
      {
        label: AISLES.find((a) => a.group === this.group)?.name ?? this.group,
        href: `${shop}?aisle=ada&type=${encodeURIComponent(this.group)}`,
      },
      { label: this.skuLabel },
    ];
  }
  // the style card's own group, so the trail is right before the catalog loads
  get group(): string {
    return (
      (this.args.model as any).productGroup ||
      templateById(this.skuId)?.group ||
      this.template.group
    );
  }
  get parentCrumb() {
    return this.crumbs[1];
  }
  get realmHref(): string | undefined {
    return (this.args.model as any)[realmURL]?.href;
  }

  get commandContext() {
    return (this.args.context as any)?.commandContext;
  }

  private addVersion(entry: {
    v: number;
    minor: number;
    note: string;
    values: string;
    file?: string;
  }) {
    let model = this.doc;
    // a draft keeps only the note; Save makes the one history entry
    if (this.drafting) {
      model.notes = [...(model.notes ?? []), entry.note];
      this.persistLocal();
      return;
    }
    let at = new Date().toISOString();
    let next = this.isLocal
      ? { ...entry, at }
      : new SignVersion({ ...entry, at });
    model.versions = [...this.versionList, next];
    this.persistLocal();
  }

  // A new program is a new major version; its text goes to its own file.
  private recordMajor(
    note: string,
    source: string,
    values: Record<string, unknown>,
  ) {
    let v = this.currentMajor + 1;
    let file = `Signs/${this.slug}/v${v}.sign.js`;
    this.addVersion({
      v,
      minor: 0,
      note,
      values: JSON.stringify(values),
      file,
    });
    this.writeProgramFile(file, source);
  }

  // A slider change is a minor version of the current program.
  private recordMinor(note: string, values: Record<string, unknown>) {
    let v = this.currentMajor || 1;
    let minor = this.versionList
      .filter((x) => Number(x.v) === v)
      .reduce((m, x) => Math.max(m, Number(x.minor) || 0), 0);
    let file = this.versionList.find((x) => Number(x.v) === v && x.file)?.file;
    this.addVersion({
      v,
      minor: minor + 1,
      note,
      values: JSON.stringify(values),
      file,
    });
  }

  private async writeProgramFile(path: string, content: string) {
    // a browser copy has nowhere to save files; its versions keep values only
    if (this.isLocal || (this.drafting && !this.committing)) return;
    let commandContext = this.commandContext;
    let realm = this.realmHref;
    if (!commandContext || !realm) return;
    try {
      await new WriteTextFileCommand(commandContext).execute({
        path,
        content,
        realm,
        overwrite: true,
      });
    } catch (e) {
      console.error(`Could not save ${path}`, e);
    }
  }

  goToVersion = async (version: any) => {
    let model = this.doc;
    let values = parseJSON<Record<string, unknown>>(version.values, {});
    let source = model.source;
    if (version.file && Number(version.v) !== this.currentMajor) {
      try {
        let result = await new ReadSourceCommand(this.commandContext).execute({
          path: `${appPath(this.realmHref ?? '')}${version.file}`,
          realm: this.realmHref,
        });
        if (result?.content) source = result.content;
      } catch (e) {
        this.error = 'We couldn’t open that earlier version.';
        return;
      }
    }
    this.cancelSave();
    let note = `Went back to “${version.note ?? 'an earlier version'}”`.slice(
      0,
      140,
    );
    if (source !== model.source) {
      model.source = source;
      model.paramValues = JSON.stringify(values);
      this.writeProgram(source);
      this.recordMajor(note, source, values);
    } else {
      model.paramValues = JSON.stringify(values);
      this.recordMinor(note, values);
    }
  };

  // ── edits ─────────────────────────────────────────────────────────────

  private controlFor(key: string) {
    return this.run?.controls?.find((c) => c.key === key);
  }

  // Opened for one SKU (the back office's Stripe desk links here): show that
  // variant's size. Only the unsaved overlay changes, never the style card.
  private preselectVariant() {
    let sku = new URLSearchParams(globalThis.location?.search ?? '').get('sku');
    try {
      // shortcut: in the workspace stack the desk hands the SKU over in sessionStorage, as viewCard takes no query; replace if the stack gains one.
      sku ||= globalThis.sessionStorage?.getItem(PRESELECT_KEY);
      globalThis.sessionStorage?.removeItem(PRESELECT_KEY);
    } catch {
      // no storage: open at the saved size
    }
    let variant = templateById(this.skuId)?.variants.find((v) => v.sku === sku);
    if (variant) this.overlay = { ...this.savedParams, size: variant.label };
  }

  setParam = (key: string, raw: unknown) => {
    let c = this.controlFor(key);
    if (!c) return;
    let value: unknown = raw;
    if (c.kind === 'number') {
      value = Number(raw);
      if (!Number.isFinite(value as number)) return;
    } else if (c.kind === 'boolean') {
      value = Boolean(raw);
    } else if (c.kind === 'choice') {
      value =
        c.options?.find((o) => String(o.value) === String(raw))?.value ?? raw;
    } else {
      value = String(raw ?? '');
    }
    this.overlay = { ...this.params, [key]: value };
    let shown =
      c.kind === 'choice'
        ? (c.options?.find((o) => o.value === value)?.label ?? String(value))
        : c.kind === 'boolean'
          ? value
            ? 'on'
            : 'off'
          : String(value);
    this.pendingNote = `${c.label.replace(/\s*\((in|inches)\)$/, '')}: ${shown}`;
    this.scheduleSave();
  };

  resetParam = (key: string) => {
    let next = { ...this.params };
    delete next[key];
    this.overlay = next;
    this.pendingNote = `${this.controlFor(key)?.label ?? key}: back to the default`;
    this.scheduleSave();
  };

  pendingNote = '';

  private scheduleSave() {
    this.saveTask.perform();
  }

  // a pending edit saves now: on blur, Enter, page hide and teardown
  flushPending = (event?: Event) => {
    if (event instanceof KeyboardEvent && event.key !== 'Enter') return;
    // the pending edit goes into the doc first, then the draft is written
    if (this.overlay) {
      this.saveTask.cancelAll();
      this.flushSave();
    }
    if (this.localDirty) {
      this.localSaveTask.cancelAll();
      this.writeLocal();
    }
  };

  private cancelSave() {
    this.saveTask.cancelAll();
    this.overlay = null;
  }

  // one save per burst of edits: each edit restarts the wait
  saveTask = restartableTask(async () => {
    await timeout(SAVE_DELAY_MS);
    this.flushSave();
  });

  private flushSave() {
    let values = this.overlay;
    if (!values) return;
    let model = this.doc;
    let text = JSON.stringify(values);
    if (text !== model.paramValues) {
      if (!model.source && this.starter) model.source = this.starter;
      model.paramValues = text;
      this.recordMinor(this.pendingNote || 'Sliders', values);
    }
    this.overlay = null;
  }

  applyPalette = (id: string) => {
    let p = PALETTES.find((x) => x.id === id);
    if (!p) return;
    let model = this.doc;
    model.backingColor = p.backingColor;
    model.raisedColor = p.raisedColor;
    model.inlayColor = p.inlayColor;
    // own colors on a branded design: the logo stays, the brand's colors can come back
    if (model.brandUse && model.brandUse !== NO_BRAND) model.brandCustom = true;
    this.persistLocal();
  };

  setView = (value: string) => (this.view = value as View);

  toggleCode = () => {
    this.showCode = !this.showCode;
    this.codeDraft = null;
  };

  editCode = (value: string) => (this.codeDraft = value);

  get programHint() {
    return `For our design team. Saved as ${this.programPath}; changes made there show up here.`;
  }

  get codeText() {
    return this.codeDraft ?? this.source;
  }

  get codeChanged() {
    return this.codeDraft !== null && this.codeDraft !== this.source;
  }

  applyCode = () => {
    let source = this.codeDraft;
    if (!source || source === this.source) return;
    this.cancelSave();
    let model = this.doc;
    model.source = source;
    this.writeProgram(source);
    this.recordMajor('Edited the program', source, this.savedParams);
    this.codeDraft = null;
  };

  // ── the AI ────────────────────────────────────────────────────────────

  // What the key needs before this caller can ask Terra, from the realm:
  // undefined while it is being asked (and always in a prerender), so the
  // composer stays usable and the call's own refusal speaks.
  get aiNeed(): Need | undefined {
    let context = this.args.context;
    if (
      context?.canInvoke?.(
        'designSign',
        this.args.model as unknown as CardDef,
      ) === false
    )
      return 'not-allowed';
    return context?.keyReadiness?.(
      'designSign',
      this.args.model as unknown as CardDef,
    );
  }

  get aiBlocked() {
    let need = this.aiNeed;
    return need !== undefined && need !== 'ready';
  }

  get aiNotice(): {
    title: string;
    message: string;
    action?: string;
    mode?: string;
    secondAction?: string;
    secondMode?: string;
  } | null {
    // key set-up is the owner's job: a shopper gets no button that can't work for them
    if (
      this.isLocal &&
      (this.aiNeed === 'needs-connect' || this.aiNeed === 'needs-admin')
    ) {
      return {
        title: 'Design help isn’t available right now',
        message:
          'Everything else still works. Change the sign with the details above.',
      };
    }
    switch (this.aiNeed) {
      case 'needs-connect':
        return {
          title: 'No AI key in this workspace yet',
          message:
            'Share an OpenRouter key into the workspace to ask Terra for changes.',
          action: 'Share a key',
          mode: 'share-key',
        };
      case 'needs-approval':
        return {
          title: 'Approve the AI key',
          message: 'Approve the shared OpenRouter key for this sign maker.',
          action: 'Approve',
          mode: 'approve',
        };
      case 'needs-reapproval':
        return {
          title: 'The AI request changed',
          message: 'Review what the sign maker now sends with the key.',
          action: 'Review the changes',
          mode: 'review-changes',
        };
      case 'credential-rejected':
        return {
          title: 'OpenRouter turned the key down',
          message: 'Replace it with a key that works.',
          action: 'Replace the key',
          mode: 'replace-key',
        };
      case 'needs-admin':
        return {
          title: 'The AI key isn’t set up here',
          message:
            'Whoever manages this workspace shares an OpenRouter key into it and approves it for this sign maker. If that’s you, start here.',
          // Readiness can answer needs-admin even to the owner of the share
          // (seen on staging 2026-11-03), so approving is offered as well;
          // the secure window decides what this person may do.
          action: 'Approve',
          mode: 'approve',
          secondAction: 'Share a key',
          secondMode: 'share-key',
        };
      case 'needs-sign-in':
        return {
          title: 'Sign in to ask our designer',
          message: 'Design help needs a free account.',
        };
      case 'rate-limited':
        return {
          title: 'Slow down a little',
          message: 'Lots of requests in a row. Try again in a minute.',
        };
      case 'over-budget':
        if (this.staffStyle)
          return {
            title: 'The AI key’s budget is used up for today',
            message:
              'Change the style with the controls above, or try again tomorrow.',
          };
        return {
          title: 'Our designer is done for today',
          message:
            'Everything else still works. Our designer is back tomorrow.',
        };
      case 'not-allowed':
        if (this.staffStyle)
          return {
            title: 'AI changes are off for this style',
            message:
              'The workspace’s policy doesn’t let this account ask the AI here.',
          };
        return {
          title: 'Design help is off here',
          message: 'This shop doesn’t offer design help on this sign.',
        };
      default:
        return null;
    }
  }

  // A click handler passes the click event after the bound arguments, so
  // anything but a string here means the designer's operation.
  openKeyWindow = async (mode?: string, op?: unknown) => {
    let operation = typeof op === 'string' ? op : 'designSign';
    let toolContext =
      (this.args.context as any)?.toolContext ?? this.commandContext;
    if (!mode || !toolContext) return;
    let reason =
      operation === 'designSign'
        ? KEY_USE
        : operation === 'fetchBrand'
          ? BRAND_USE
          : PAY_USE;
    let input =
      mode === 'share-key'
        ? { mode: 'share-key', reason, realm: this.realmHref }
        : { mode, operation, reason, cardId: this.args.model.id };
    await new OpenSecureWindowTool(toolContext).execute(input as any);
  };

  // Sends the request with the current program and slider values, checks
  // the program Terra sends back actually runs (one retry with the error),
  // and makes it the sign's new program.
  askTerra = async (text: string) => {
    let request = String(text ?? '').trim();
    if (!request || this.aiBusy) return;
    this.aiBusy = true;
    this.aiError = '';
    this.aiLimited = false;
    this.aiReply = '';
    this.aiReplyLink = null;
    try {
      let engine = await loadEngine();
      let current = this.params;
      let program = `${this.source}\n// The details are set to: ${JSON.stringify(current)}\n// Make these the new defaults in params.\n`;
      let ask = request;
      // the shopper's size (and so the price) stays; the new program's other defaults apply
      let kept: Record<string, unknown> =
        typeof current.size === 'string' ? { size: current.size } : {};
      // a sign that passes its checks now must still pass them after the change
      let mustPass = this.ready;
      let failed: Gate[] = [];
      let sold = this.template.variants.map((v) => v.label);
      let drawnSize = String(this.run?.params?.size ?? current.size ?? '');
      let unsold = '';
      let size = kept;
      // the sign as it is now, and the size its program drew on its own, to tell what the change really did
      let was = (
        await engine.designFromProgram(
          this.source,
          this.stageParams,
          this.colors,
          this.logoExtras,
          true,
        )
      ).design;
      let ownBefore = askedSize(
        (await engine.runSignProgram(this.source, this.params)).output,
      );
      let colorNote = colorAnswer(
        request,
        this.colors,
        this.doc.kind === 'plate',
      );
      // why an attempt was turned down: a retry that backs off must still say what the first ask couldn't have
      let refused: string[] = [];
      // a letter height the request names outside ADA's range: the model keeps to the range, so the sign can't show it
      let letterNote = letterHeightNote(request);
      for (let attempt = 0; attempt < 2; attempt++) {
        let bucket = operations(this.args.model) as unknown as Record<
          string,
          (p: Record<string, unknown>) => Promise<any>
        >;
        let answer = await bucket.designSign({ request: ask, program });
        let response = answer?.callApi ?? answer;
        if (!response || response.status < 200 || response.status >= 300) {
          throw new Error(
            response?.status === 429 || response?.status === 503
              ? 'Our designer is busy right now. Try again in a minute.'
              : 'Our designer couldn’t reach the studio. Try again in a moment.',
          );
        }
        let content = String(
          response.body?.choices?.[0]?.message?.content ?? '',
        );
        let { summary, code } = splitReply(content);
        if (!code) {
          // no design back, so nothing changed: say why when the request shows it, else the model's own reason
          let why =
            [letterNote, colorNote].filter(Boolean).join(' ') || summary;
          throw new Error(
            why
              ? `${why.replace(/\.?$/, '.')} Your sign is unchanged.`
              : 'Our designer didn’t come back with a design. Try asking a different way.',
          );
        }
        // The style's own sizes always win (ada/program.ts), so a size the reply
        // makes the new default applies only when the style sells it; any other
        // size is refused here instead of falling back while the reply claims it.
        let own = await engine.runSignProgram(code, {});
        let wanted =
          own.ok &&
          typeof own.params.size === 'string' &&
          own.params.size !== drawnSize
            ? own.params.size
            : '';
        unsold = wanted && !sold.includes(wanted) ? wanted : '';
        size = wanted && !unsold ? { size: wanted } : kept;
        // checked as the page will draw it: this style's sizes, the shopper's size and their logo
        let check = await engine.designFromProgram(
          code,
          { ...size, __style: this.skuId },
          this.colors,
          this.logoExtras,
          true,
        );
        failed =
          check.design && mustPass && !check.design.ready
            ? check.design.gates.filter((g: Gate) => g.state === 'fail')
            : [];
        if (check.run.ok && !failed.length) {
          // the reply never names a size the sign isn't drawn at
          let finalSize = String(size.size ?? drawnSize);
          // a size the program drew itself (not a Size choice) loses to the style's sizes too
          let ownSize = own.ok ? askedSize(own.output) : '';
          let named =
            unsold ||
            namedSize(summary, finalSize) ||
            (ownSize && ownSize !== ownBefore && ownSize !== finalSize
              ? ownSize
              : '');
          let sizeNote = !named
            ? ''
            : sold.includes(named)
              ? `Your sign stays ${finalSize}. To make it ${named}, pick it under Size.`
              : `This style comes in ${sizeList(sold)}, so your sign stays ${finalSize}. For ${named}, make your own sign: any size, priced by our team.`;
          if (named && !sold.includes(named))
            this.aiReplyLink = {
              label: `Make ${aSize(named)} sign`,
              href: pageHref(this.shopRealm, 'make'),
            };
          // what the program asked for that the sign didn't get (ADA limits, symbols, checks)
          let notes = [
            ...new Set([
              letterNote,
              ...(check.design
                ? signNotes(own.ok ? own.output : undefined, check.design, was)
                : []),
            ]),
          ].filter(
            (n) =>
              n &&
              !(
                letterNote &&
                n !== letterNote &&
                n.startsWith('Raised letters must be')
              ),
          );
          // contents that need a bigger plate than the size bought (a symbol's 6 in space, more words): the shop doesn't sell it
          let grownTo = check.design
            ? outgrown(check.design, was, finalSize)
            : '';
          if (grownTo) {
            this.aiReply = [
              `That change needs ${aSize(grownTo)} sign, because ${outgrownWhy(check.design, was)}. This style comes in ${sizeList(sold)}, so your sign is unchanged. For ${aSize(grownTo)} sign, make your own sign: any size, priced by our team.`,
              letterNote,
              colorNote,
            ]
              .filter(Boolean)
              .join(' ');
            this.aiReplyLink = {
              label: `Make ${aSize(grownTo)} sign`,
              href: pageHref(this.shopRealm, 'make'),
            };
            return;
          }
          if (was && check.design && signLook(was) === signLook(check.design)) {
            // nothing the shopper can see changed: keep the sign as it was and say why, never the model's claim
            // here an attempt the checks turned down says why nothing changed
            let why = [
              ...new Set([sizeNote, ...notes, ...refused, colorNote]),
            ].filter(Boolean);
            this.aiReply = why.length
              ? `${sizeNote ? '' : 'Your sign is unchanged. '}${why.join(' ')}`
              : 'I couldn’t make that change on this sign, so it is unchanged. Try asking for it another way.';
            return;
          }
          this.cancelSave();
          let model = this.doc;
          model.source = code;
          model.paramValues = JSON.stringify(size);
          this.writeProgram(code);
          this.recordMajor(`Designer: ${request}`.slice(0, 140), code, size);
          // the designer can't set colors: its own color advice gives way to whether the color works here
          let said = withColorAnswer(sizeNote || summary || 'Done.', colorNote);
          this.aiReply = [said, ...notes].join(' ');
          return;
        }
        if (check.design)
          refused.push(
            ...signNotes(
              own.ok ? own.output : undefined,
              check.design,
              was,
            ).filter((n) => !n.startsWith('Your sign doesn’t pass yet')),
          );
        refused.push(
          ...failed.map(
            (g: Gate) =>
              `That doesn’t pass on your sign: ${(g.caption ?? g.name).replace(/\.?$/, '.')}`,
          ),
        );
        program = code;
        ask = failed.length
          ? `${request}\n\nAt the sign's size (${JSON.stringify(size)}) that program fails these checks: ${failed.map((g: Gate) => `${g.name}: ${g.caption ?? 'fails'}`).join('; ')}. Keep every word on the plate, at the largest letter size that fits. Send the corrected complete program.`
          : `${request}\n\nThat program failed to run: ${check.run.error}\nSend the corrected complete program.`;
      }
      let gaveUp = failed.length
        ? `That change wouldn’t pass on your sign, even on a second try: ${failed.map((g: Gate) => (g.caption ?? g.name).replace(/\.?$/, '.')).join(' ')} Your sign is unchanged.`
        : 'That change didn’t work out, even on a second try. Your sign is unchanged.';
      throw new Error(
        [letterNote, gaveUp, colorNote].filter(Boolean).join(' '),
      );
    } catch (err: any) {
      // the per-person daily limit (policy) or the key's own cap
      this.aiLimited =
        err instanceof OperationsError &&
        (err.code === 'rate-limited' || err.status === 429);
      this.aiError = !(err instanceof OperationsError)
        ? String(err?.message ?? err)
        : this.aiLimited
          ? this.staffStyle
            ? 'Today’s AI requests are used up. Try again tomorrow, or change the style with the controls above.'
            : DESIGN_LIMITED
          : (err.detail ?? err.message);
    } finally {
      this.aiBusy = false;
    }
  };

  // ── brand ─────────────────────────────────────────────────────────────

  @tracked brandUrl = '';
  @tracked brandState: 'idle' | 'fetching' | 'found' | 'failed' = 'idle';
  @tracked brandError = '';

  setBrandUrl = (value: string) => (this.brandUrl = value);

  // The brand this design wears (a frozen copy, so a brand removed or added
  // later never changes it), or the kit the owner looked up.
  get brand(): BrandKit | null {
    let raw = this.doc.brandKit;
    if (!raw) return null;
    try {
      return typeof raw === 'string' ? JSON.parse(raw) : raw;
    } catch {
      return null;
    }
  }

  get brandChips() {
    let colors = this.brand?.colors ?? {};
    let seen = new Set<string>();
    return ['primary', 'secondary', 'accent', 'background', 'textPrimary']
      .map((role) => ({ role, hex: colors[role] }))
      .filter((c) => typeof c.hex === 'string' && /^#[0-9a-f]{6}$/i.test(c.hex))
      .filter(
        (c) => !seen.has(c.hex.toLowerCase()) && seen.add(c.hex.toLowerCase()),
      )
      .map((c) => ({
        ...c,
        name: colorName(c.hex),
        pressed: c.hex.toLowerCase() === this.brandPlatePick.toLowerCase(),
      }));
  }

  // the owner's pick of the plate color among the looked-up kit's colors; '' means Firecrawl's first
  @tracked brandPlate = '';
  pickBrandPlate = (hex: string) => (this.brandPlate = hex);

  // the brand color the plate comes from (several brand colors can share a filament)
  get brandPlatePick() {
    return this.brandSuggestion?.brandHex ?? '';
  }

  get brandSuggestion() {
    return this.brand
      ? brandPalette(
          this.brand.colors ?? {},
          this.brandPlate || this.brand.picked || undefined,
        )
      : null;
  }

  // what the letters are in the brand's colors (the same palette the brand puts on the sign)
  get lettering() {
    if (this.isLocal && (this.brandChoice === NO_BRAND || this.doc.brandCustom))
      return null;
    let s = this.brandSuggestion;
    return s
      ? {
          plate: s.backingColor,
          letters: s.raisedColor,
          name: colorName(s.raisedColor),
          passes: s.passes,
          brandHex: s.brandHex,
          plateName: s.plateName,
          matches: s.matches,
        }
      : null;
  }

  get brandChoices() {
    return brandOptions(this.brand);
  }

  get brandChoice() {
    let use = this.doc.brandUse;
    return use && use !== NO_BRAND && this.brand?.id ? this.brand.id : NO_BRAND;
  }

  // the brand a cart line names: a shopper's design wearing one
  get brandNameOnLine() {
    return this.isLocal && this.brandChoice !== NO_BRAND
      ? this.brand?.name
      : undefined;
  }

  get brandIdOnLine() {
    return this.brandNameOnLine ? this.brandChoice : undefined;
  }

  get brandKitHref() {
    return pageHref(this.shopRealm, 'brand');
  }

  // the BrandBox's logo switch: this sign only
  get brandLogoOn() {
    return this.logoMode !== 'off';
  }
  // a logo to switch: the sign's own, or the brand's
  get brandHasLogo() {
    return Boolean(this.doc.logoSvg || this.brand?.logoSvg);
  }
  setBrandLogo = (on: boolean) => {
    let doc = this.doc;
    if (on && !doc.logoSvg && this.brand?.logoSvg) {
      doc.logoSvg = this.brand.logoSvg;
      doc.logoSize = 'm';
      doc.brandLogo = true;
    }
    if (on)
      doc.logoColor ??=
        this.brandSuggestion?.logoColor ?? this.colors.inlayColor;
    // off keeps the logo, so on brings the same one back
    doc.logoMode = on
      ? doc.logoMode && doc.logoMode !== 'off'
        ? doc.logoMode
        : 'flush'
      : 'off';
    this.persistLocal();
  };

  // ---- the brand card above the colors (the shared BrandBox) ----
  get brandSelectOptions() {
    return this.brandChoices.map((o) => ({ value: o.value, label: o.label }));
  }
  get brandOn() {
    return this.brandChoice !== NO_BRAND && !this.doc.brandCustom;
  }
  get brandName() {
    return this.brand?.name ?? '';
  }
  get brandPairLabel() {
    let c = this.colors;
    return (
      PALETTES.find(
        (p) =>
          p.backingColor === c.backingColor && p.raisedColor === c.raisedColor,
      )?.label ?? `${colorName(c.backingColor)} / ${colorName(c.raisedColor)}`
    );
  }
  get brandPlateColor() {
    return this.colors.backingColor;
  }
  get brandLetterColor() {
    return this.colors.raisedColor;
  }
  // the brand's logo as it prints: in its one color
  get brandMark() {
    let svg = this.brand?.logoSvg;
    return svg
      ? svgUri(logoInColor(svg, this.doc.logoColor || this.colors.raisedColor))
      : '';
  }

  // Puts a brand on this design: its colors, and its logo when the sign has
  // none of its own. The sign's own colors and logo are kept so "No brand"
  // can put them back. Never writes anything back into the brand.
  private applyBrand(kit: BrandKit, persist = true) {
    let s = brandPalette(kit.colors ?? {}, kit.picked);
    let doc = this.doc;
    if (!doc.brandUse || doc.brandUse === NO_BRAND) {
      doc.brandUndo = JSON.stringify({
        backingColor: doc.backingColor,
        raisedColor: doc.raisedColor,
        inlayColor: doc.inlayColor,
        logoColor: doc.logoColor ?? null,
        logoSvg: doc.logoSvg ?? null,
        logoMode: doc.logoMode ?? null,
      });
      doc.brandLogo = false;
    }
    // the pair we print that is closest to the brand (as Make your own and Team order)
    let pair = brandPair(kit.colors ?? {}, kit.picked);
    doc.backingColor = pair?.backingColor ?? s.backingColor;
    doc.raisedColor = pair?.raisedColor ?? s.raisedColor;
    doc.inlayColor = pair?.inlayColor ?? s.inlayColor;
    doc.logoColor = logoInk({
      logoColor: s.logoColor,
      inlayColor: s.logoColor,
      backingColor: doc.backingColor,
      raisedColor: doc.raisedColor,
    });
    if (kit.logoSvg && (!doc.logoSvg || doc.brandLogo)) {
      doc.logoSvg = kit.logoSvg;
      doc.logoMode = 'flush';
      // a new logo starts on Auto, size and placement
      doc.logoSize = 'm';
      doc.brandLogo = true;
    } else if (!kit.logoSvg && doc.brandLogo) {
      // the brand before this one brought the logo
      doc.logoSvg = null;
      doc.logoMode = 'off';
      doc.brandLogo = false;
    }
    doc.brandKit = JSON.stringify(kit);
    doc.brandUse = kit.id;
    doc.brandCustom = false;
    if (persist) this.persistLocal();
  }

  pickBrand = (value: string) => {
    if (value !== NO_BRAND) {
      let kit =
        brands.byId(value) ?? (this.brand?.id === value ? this.brand : null);
      if (kit) this.applyBrand(kit);
      return;
    }
    let doc = this.doc;
    let undo: Record<string, any> = {};
    try {
      undo = JSON.parse(doc.brandUndo ?? '{}') ?? {};
    } catch {
      // no saved colors: the sign keeps what it has
    }
    for (let [k, v] of Object.entries(undo)) doc[k] = v;
    Object.assign(doc, {
      brandUndo: null,
      brandKit: null,
      brandUse: NO_BRAND,
      brandCustom: false,
      brandLogo: false,
    });
    this.persistLocal();
  };

  // own colors were picked on a branded sign: the brand's colors come back, its logo never left
  backToBrandColors = () => {
    if (this.brand) this.applyBrand(this.brand);
  };

  // A new design starts in the brand ticked "Use on new signs", if any. Not
  // saved: looking at a sign never makes a design; the first real change saves it with the brand.
  autoBrand = () => {
    if (this.isDestroying || this.isDestroyed) return;
    let kit = brands.useOnNew;
    if (kit && !this.doc.brandUse && !this.save.savedHash)
      this.applyBrand(kit, false);
  };

  get brandNotice() {
    let need = this.args.context?.keyReadiness?.(
      'fetchBrand',
      this.args.model as unknown as CardDef,
    );
    if (this.isLocal) return null;
    if (need === undefined || need === 'ready') return null;
    return {
      title: 'Brand lookup isn’t set up',
      message:
        'Share the Firecrawl key into this workspace and approve it for the brand lookup.',
    };
  }

  fetchBrand = async () => {
    let url = this.brandUrl.trim();
    if (!url || this.brandState === 'fetching') return;
    if (!/^https?:\/\//i.test(url)) url = `https://${url}`;
    if (!takeLookup()) {
      this.brandState = 'failed';
      this.brandError = LOOKUP_REFUSED;
      return;
    }
    this.brandState = 'fetching';
    this.brandError = '';
    this.brandPlate = '';
    this.logoError = '';
    try {
      let response = await this.callOperation('fetchBrand', { url });
      let kit =
        response?.status === 200 ? kitFrom(response?.body?.data, url) : null;
      if (!kit) throw new Error(NOT_READ);
      this.brandState = 'found';
      this.doc.brandKit = JSON.stringify(kit);
      this.persistLocal();
    } catch (err: any) {
      this.brandState = 'failed';
      // shoppers get plain words; the key or operation detail is for the owner
      this.brandError = !(err instanceof OperationsError)
        ? String(err?.message ?? err)
        : err.code === 'rate-limited'
          ? LOOKUP_LIMITED
          : this.isLocal
            ? 'We can’t read websites right now. Upload your logo instead.'
            : (err.detail ?? err.message);
    }
  };

  useBrandColors = () => {
    let s = this.brandSuggestion;
    if (!s) return;
    let doc = this.doc;
    doc.backingColor = s.backingColor;
    doc.raisedColor = s.raisedColor;
    doc.inlayColor = s.inlayColor;
    doc.logoColor = s.logoColor;
    this.persistLocal();
  };

  // ── logo on the sign ──────────────────────────────────────────────────

  @tracked logoBusy = false;
  @tracked logoError = '';

  get logoMode(): 'off' | 'flush' | 'raised' {
    return this.doc.logoSvg ? (this.doc.logoMode ?? 'flush') : 'off';
  }

  get logoExtras() {
    let extras = logoExtrasFrom(
      this.doc.logoSvg,
      this.doc.logoMode ?? 'flush',
      this.doc.logoSize,
      null,
    ) as any;
    if (!extras.logo) return {};
    return {
      logo: extras.logo,
      logoColor:
        this.doc.logoColor ??
        this.brandSuggestion?.logoColor ??
        this.colors.inlayColor,
    };
  }

  get logoPreview() {
    let svg: string = this.doc.logoSvg ?? '';
    if (!svg) return null;
    let color = this.doc.logoColor ?? '#121417';
    return htmlSafe(svg.replace('<path ', `<path fill="${color}" `));
  }

  get logoModes() {
    return [
      { value: 'off', label: 'Off' },
      { value: 'flush', label: 'Flat' },
      { value: 'raised', label: 'Raised' },
    ];
  }

  logoSizes = LOGO_SIZES.map((value) => ({
    value,
    label: LOGO_SIZE_NAMES[value],
  }));

  get logoColors() {
    let picks = [
      ...this.brandChips.map((c) => ({
        hex: c.hex,
        label:
          (
            {
              primary: 'Primary',
              secondary: 'Secondary',
              accent: 'Accent',
              background: 'Background',
              textPrimary: 'Text',
            } as Record<string, string>
          )[c.role] ?? c.role,
      })),
      { hex: this.colors.raisedColor, label: 'Lettering' },
    ];
    let seen = new Set<string>();
    let current = (this.doc.logoColor ?? '').toLowerCase();
    return picks
      .filter(
        (p) =>
          p.hex &&
          !seen.has(p.hex.toLowerCase()) &&
          seen.add(p.hex.toLowerCase()),
      )
      .map((p) => ({ ...p, pressed: p.hex.toLowerCase() === current }));
  }

  setLogoMode = (mode: string) => {
    this.doc.logoMode = mode;
    this.persistLocal();
  };

  get logoSizeValue() {
    return logoChoice(this.doc.logoSize).size;
  }

  get logoPlace() {
    return logoChoice(this.doc.logoSize).place;
  }

  logoPlaces = LOGO_PLACES;

  // the logo check's own words when the logo has no room on this sign, else ''
  get logoTooBig() {
    let gate = this.gates.find((g) => g.id === 'logo' && g.state === 'fail');
    let fitting = this.lastDesign?.layout.logo?.fitting;
    let { size, place, picked } = logoChoice(this.doc.logoSize);
    // Auto is about to pick a size that fits: no message in between
    let best = fitting && !picked ? autoLogoSize(fitting, place) : null;
    return best && best !== size ? '' : (gate?.caption ?? '');
  }

  private saveLogoSize(
    size: string,
    place: string,
    picked = logoChoice(this.doc.logoSize).picked,
  ) {
    this.doc.logoSize = saveLogoChoice(size, place, picked);
    this.persistLocal();
  }

  // a size the shopper picks is kept, even when it no longer fits
  setLogoSize = (size: string) => {
    this.logoNote = '';
    this.saveLogoSize(size, this.logoPlace, true);
  };

  // Until the shopper picks a size, a new logo takes the largest size that
  // fits (medium, else small) and follows the sign as its size or letters
  // change; the line under the controls says so once.
  @tracked logoNote = '';

  private autoSizeLogo(design: Design) {
    let fitting = design.layout.logo?.fitting;
    let { size, place, picked } = logoChoice(this.doc.logoSize);
    if (!fitting || picked) return;
    let best = autoLogoSize(fitting, place);
    if (!best || best === size) return;
    let where =
      place === 'auto'
        ? fitting[best].includes('above')
          ? 'above'
          : 'beside'
        : place;
    this.saveLogoSize(best, place);
    this.logoNote = `Logo set to ${LOGO_SIZE_NAMES[best]} so it fits ${where} the text.`;
  }
  setLogoPlace = (place: string) => {
    this.logoNote = '';
    this.saveLogoSize(this.logoSizeValue, place);
  };

  setLogoColor = (hex: string) => {
    this.doc.logoColor = hex;
    this.persistLocal();
  };

  private async useLogoFile(file: Blob) {
    this.logoBusy = true;
    this.logoError = '';
    try {
      let engine = await loadEngine();
      let traced = await engine.traceLogo(file);
      this.doc.logoSvg = traced.svg;
      // this sign's own logo: switching brands keeps it
      this.doc.brandLogo = false;
      // a new logo starts on Auto: the largest size that fits
      this.doc.logoSize = 'm';
      this.logoNote = '';
      if (!this.doc.logoMode || this.doc.logoMode === 'off')
        this.doc.logoMode = 'flush';
      this.doc.logoColor ??=
        this.brandSuggestion?.logoColor ?? this.colors.inlayColor;
      this.persistLocal();
    } catch (err: any) {
      this.logoError = String(err?.message ?? err);
    } finally {
      this.logoBusy = false;
    }
  }

  uploadLogo = async (files: File[]) => {
    let file = files[0];
    if (file) await this.useLogoFile(file);
  };

  removeLogo = () => {
    this.logoNote = '';
    this.doc.logoSvg = null;
    this.doc.logoMode = 'off';
    this.persistLocal();
  };

  // ── payment ───────────────────────────────────────────────────────────

  // For the workspace's own people: whether Stripe is set up for visitors.
  get payNotice(): { title: string; message: string } | null {
    if (this.isLocal) return null;
    let need = this.args.context?.keyReadiness?.(
      'confirmCheckout',
      this.args.model as unknown as CardDef,
    );
    if (need === undefined || need === 'ready') return null;
    return {
      title: 'Payments aren’t set up for visitors',
      message: `Visitors pay for their cart through Stripe: each sign is its filament cost times three, rounded up. Share the Stripe key into this workspace and approve it for checkout.`,
    };
  }

  @tracked payState:
    | 'idle'
    | 'starting'
    | 'confirming'
    | 'paid'
    | 'unpaid'
    | 'failed' = 'idle';
  @tracked payError = '';

  // What checkout charges: the Stripe Price of this size's SKU.
  get variant() {
    let d = this.lastDesign;
    return d ? variantFor(this.skuId, d.layout.width, d.layout.height) : null;
  }

  get priceLabel() {
    let priced = this.quote.price;
    if (priced) return dollars(priced.amount);
    if (this.needsQuote) return `About ${dollars(this.estimateCents)}`;
    return this.variant ? dollars(this.variant.priceCents) : '…';
  }
  // the formula estimate for a made-to-order size, the same number staff see as "Formula $N"
  get estimateCents() {
    let v = this.variant;
    return v
      ? estimatePrice(v.widthIn, v.heightIn, this.doc.logoSvg ? 3 : 2)
          .priceCents
      : 0;
  }
  get accountHref() {
    return pageHref(this.shopRealm, 'account');
  }

  // A size with no catalog Price is made to order: the shop's staff price
  // each design (ada/price-quote.gts) before it can go in the cart.
  get needsQuote() {
    return this.isLocal && !!this.variant && !hasShopPrice(this.variant.sku);
  }
  // a made-to-order size before staff price it: the page shows an estimate, not a price
  get estimateOnly() {
    return this.needsQuote && !this.quote.price;
  }
  get addBlocked() {
    return !this.ready || this.estimateOnly;
  }
  private quoteLine(): CartLine | null {
    let snap = this.needsQuote ? this.snapshot() : null;
    return snap
      ? ({
          ...snap,
          id: '',
          qty: 1,
          location: '',
          mounting: MOUNTINGS[0],
          addedAt: new Date().toISOString(),
        } as CartLine)
      : null;
  }
  quote = new DesignQuote(
    () => this.quoteLine(),
    () => (this.ready ? this.quoteLine() : null),
    () => this.recordHistory,
    () => this.save.save(),
  );

  get checking() {
    return !this.checked;
  }

  get checksFailed() {
    return this.checked && !this.ready;
  }

  get downloadBusy() {
    return this.checking || this.downloadTask.isRunning;
  }

  get downloadLabel() {
    if (this.checksFailed) {
      // the same words as Make your own's buy button
      let n = this.gates.filter((g) => g.state === 'fail').length;
      return n > 1 ? `Fix ${n} things first` : 'Fix 1 thing first';
    }
    // a made-to-order size whose price was asked for and isn't set yet
    if (this.isLocal && this.needsQuote && this.quote.state === 'requested')
      return 'Waiting for our price';
    if (this.isLocal)
      return this.inCartAsIs
        ? 'In your cart · View cart'
        : this.cartLine
          ? `Update cart · ${this.priceLabel}`
          : `Add to cart · ${this.priceLabel}`;
    return 'Download print file';
  }

  get downloadShort() {
    return this.isLocal
      ? this.inCartAsIs
        ? 'View cart'
        : this.cartLine
          ? 'Update'
          : 'Add'
      : 'File';
  }

  // the design on screen is exactly its cart line: nothing to update, so the button shows the cart
  // (the same as Make your own, ada/buy-action.ts 'view')
  get inCartAsIs() {
    let line = this.cartLine;
    let snap = line ? this.snapshot() : null;
    return Boolean(line && snap && line.buildHash === snap.buildHash);
  }

  private callOperation = async (
    name: string,
    payload: Record<string, unknown>,
  ) => {
    let bucket = operations(this.args.model) as unknown as Record<
      string,
      (p: Record<string, unknown>) => Promise<any>
    >;
    let answer = await bucket[name](payload);
    return answer?.callApi ?? answer;
  };

  downloadOrBuy = () => (this.isLocal ? this.buy() : this.download());

  // one cart button: a design already in the cart (or opened with the cart's Edit) updates its line
  buy = () =>
    this.returning
      ? undefined
      : this.inCartAsIs
        ? (this.shop.drawerOpen = true)
        : this.cartLine
          ? this.updateCartLine()
          : this.addToCart();

  // ── the cart ─────────────────────────────────────────────────────────

  private snapshot(): Omit<
    CartLine,
    'id' | 'qty' | 'location' | 'mounting' | 'addedAt'
  > | null {
    let design = this.lastDesign;
    if (!design) return null;
    let doc = this.doc;
    return designLine({
      design,
      source: this.source,
      params: this.params,
      designId: this.designId,
      sku: this.skuId,
      skuRevision: Number(doc.skuRevision ?? this.styleRevision) || 1,
      title: this.displayTitle,
      templateLabel: this.skuLabel,
      template: doc.template ?? null,
      logo: {
        svg: doc.logoSvg ?? null,
        mode: doc.logoMode ?? null,
        size: doc.logoSize ?? null,
        color: (this.logoExtras as any).logoColor ?? doc.logoColor ?? null,
      },
      brand: this.brandNameOnLine,
      brandId: this.brandIdOnLine,
    });
  }

  // one toast per add or update, replaced in place; View cart opens the header's drawer
  private flash(title: string) {
    this.cartToasts.show({
      id: 'cart',
      title,
      tone: 'success',
      duration: 8,
      actionLabel: 'View cart',
      onAction: () => (this.shop.drawerOpen = true),
    });
  }

  // The cart line opened with the cart's Edit (?line=…): "Update cart" updates only it.
  @tracked editLineId =
    new URLSearchParams(globalThis.location?.search ?? '').get('line') ?? '';
  // Opened from checkout's Edit (&from=checkout): Update cart and Add as a new sign go back there.
  fromCheckout =
    new URLSearchParams(globalThis.location?.search ?? '').get('from') ===
    'checkout';
  @tracked returning = false;
  // waits for the line's record and the cart to save, so leaving the page can't drop either
  private async backToCheckout(
    lineId: string,
    done: 'updated' | 'added',
    recorded: Promise<void>,
  ) {
    this.returning = true;
    await recorded;
    await this.shop.flush();
    let url = new URL(pageHref(this.shopRealm, 'checkout'));
    url.searchParams.set(done, lineId);
    globalThis.location.assign(url.href);
  }
  get editingLine() {
    if (this.shop.paid) return '';
    return this.shop.line(this.editLineId) ? this.editLineId : '';
  }

  // Add to cart: the same design adds one more of its line; a design changed
  // since it was added becomes a new design and line, and the first line keeps
  // its record and revision. Opened from the cart's Edit, it saves that line.
  // asNew: always a line of its own, even for an unchanged design (another room).
  addToCart = (asNew = false): void | Promise<void> => {
    if (this.addBlocked) return;
    let snap = this.snapshot();
    if (!snap) return;
    let priced = this.quote.price;
    if (priced) snap = this.pricedSnap(snap, priced.amount);
    let editing = this.editingLine;
    let added =
      editing || this.shop.paid
        ? []
        : this.shop.lines.filter((l) => l.designId === this.designId);
    // a priced custom design keeps its id: its price belongs to this design's revision
    if (
      priced &&
      !editing &&
      added.length &&
      !added.some((l) => l.buildHash === snap!.buildHash)
    )
      editing = added[0]!.id;
    if (priced && editing) added = [];
    let same = added.find((l) => l.buildHash === snap!.buildHash);
    if (same && !asNew) {
      let qty = Math.min(99, (Number(same.qty) || 0) + 1);
      this.shop.update(same.id, { qty });
      this.flash(`Added to cart · ${qty} × ${same.title}`);
      return;
    }
    if (added.length) {
      this.restoreDraft(added[0]!);
      this.designId = newDesignId();
      this.save.reset();
      this.savedLine = null;
      if (this.localDoc) this.localDoc.designId = this.designId;
      snap = this.snapshot();
      if (!snap) return;
    }
    // adding makes the design real, even if nothing was changed
    if (this.localDoc) {
      this.localDoc.versions = this.localDoc.versions?.length
        ? this.localDoc.versions
        : [
            {
              v: 1,
              minor: 0,
              at: new Date().toISOString(),
              note: `Started from ${this.skuLabel}`,
              values: this.localDoc.paramValues ?? '{}',
            },
          ];
      this.localSaveTask.cancelAll();
      this.writeLocal();
    }
    let lineId = editing;
    if (lineId) {
      this.shop.update(lineId, snap);
      this.flash(`Cart updated · ${snap.title}`);
    } else {
      lineId = newLineId();
      this.shop.add({
        ...snap,
        id: lineId,
        qty: 1,
        location: '',
        mounting: MOUNTINGS[0],
        addedAt: new Date().toISOString(),
      });
      if (asNew && this.fromCheckout)
        return this.backToCheckout(lineId, 'added', this.recordDesign(lineId));
      this.flash(`Added to cart · ${snap.title}`);
    }
    this.recordDesign(lineId);
  };

  // autosave already wrote the change into this design's draft: put back what the line holds
  private restoreDraft(
    first: Pick<
      CartLine,
      | 'designId'
      | 'source'
      | 'paramValues'
      | 'backingColor'
      | 'raisedColor'
      | 'inlayColor'
      | 'logoSvg'
      | 'logoMode'
      | 'logoSize'
      | 'logoColor'
      | 'title'
    >,
  ) {
    try {
      let old = parseJSON<any>(
        globalThis.localStorage?.getItem(this.draftKey) ?? null,
        {},
      );
      let keep = {
        source: first.source,
        paramValues: first.paramValues,
        backingColor: first.backingColor,
        raisedColor: first.raisedColor,
        inlayColor: first.inlayColor,
        logoSvg: first.logoSvg,
        logoMode: first.logoMode,
        logoSize: first.logoSize,
        logoColor: first.logoColor,
        title: first.title,
      };
      globalThis.localStorage?.setItem(
        this.draftKey,
        JSON.stringify({ ...old, ...keep }),
      );
      // and its name in the account's design list, which autosave also changed
      let index = parseJSON<any[]>(
        globalThis.localStorage?.getItem(DESIGN_INDEX) ?? null,
        [],
      );
      let entry = index.find((d) => d?.id === first.designId);
      if (entry) entry.title = first.title;
      globalThis.localStorage?.setItem(DESIGN_INDEX, JSON.stringify(index));
    } catch {
      // storage unavailable: the saved record still holds its design
    }
  }

  // ── the shopper's saved design ───────────────────────────────────────
  // Saved means the design's back-office record (what Account lists) matches what is on screen.
  save = new DesignSave(
    () => this.snapshot()?.buildHash ?? '',
    (asNew) => this.writeDesign(asNew),
  );
  // shortcut: the saved copy is known only after a save or add in this visit, so "Save as a new design" after a reload leaves the first design's browser draft with the new edits (its record is untouched); keep the saved copy in storage if that matters.
  savedLine: CartLine | null = null;

  private get recordHistory() {
    return this.versionList.map((v: any) => ({
      rev: versionLabel(v),
      note: v.note ?? '',
      at: v.at,
    }));
  }

  private async writeDesign(asNew: boolean) {
    let previousId = this.designId;
    if (asNew) {
      if (this.savedLine) this.restoreDraft(this.savedLine);
      // a new design id leaves the earlier design and its record untouched
      this.designId = newDesignId();
      if (this.localDoc) this.localDoc.designId = this.designId;
    }
    try {
      let snap = this.snapshot();
      if (!snap) throw new Error('The sign is not ready yet.');
      // saving makes the design real, even if nothing was changed
      if (this.localDoc) {
        this.localDoc.versions = this.localDoc.versions?.length
          ? this.localDoc.versions
          : [
              {
                v: 1,
                minor: 0,
                at: new Date().toISOString(),
                note: `Started from ${this.skuLabel}`,
                values: this.localDoc.paramValues ?? '{}',
              },
            ];
        this.localSaveTask.cancelAll();
        this.writeLocal();
      }
      let line = {
        ...snap,
        id: '',
        qty: 1,
        location: '',
        mounting: MOUNTINGS[0],
        addedAt: new Date().toISOString(),
      } as CartLine;
      await saveDesignRecord(line, this.recordHistory);
      this.savedLine = line;
    } catch (e) {
      if (asNew) {
        this.designId = previousId;
        if (this.localDoc) this.localDoc.designId = previousId;
      }
      throw e;
    }
  }

  // A made-to-order size carries the price staff confirmed and the revision
  // it is for, at once: leaving before the record saves must not leave the
  // line on an older revision's price.
  private pricedSnap<T extends Partial<CartLine>>(snap: T, cents: number): T {
    return {
      ...snap,
      priceCents: cents,
      designRevision: recordedRevision({ ...snap } as CartLine),
    };
  }

  // the line this design was last added as (or the one opened with Edit)
  get cartLine() {
    if (this.shop.paid) return undefined;
    let id = this.editingLine;
    return id
      ? this.shop.line(id)
      : [...this.shop.lines]
          .reverse()
          .find((l) => l.designId === this.designId);
  }
  // a cart line is a frozen copy: it changes only when the shopper presses "Update cart"
  updateCartLine = (): void | Promise<void> => {
    let line = this.cartLine;
    let snap = this.snapshot();
    if (!line || !snap || this.addBlocked) return;
    let priced = this.quote.price;
    this.shop.update(
      line.id,
      priced ? this.pricedSnap(snap, priced.amount) : snap,
    );
    if (this.fromCheckout)
      return this.backToCheckout(
        line.id,
        'updated',
        this.recordDesign(line.id),
      );
    this.flash(`Cart updated · ${snap.title}`);
    this.recordDesign(line.id);
  };
  addAsNewLine = () => {
    if (this.returning) return;
    this.editLineId = '';
    // a reload now edits the new line's design, not the line the cart's Edit opened
    try {
      let url = new URL(globalThis.location.href);
      url.searchParams.delete('line');
      globalThis.history?.replaceState(globalThis.history.state, '', url.href);
    } catch {
      // leave the address as it is
    }
    this.addToCart(true);
  };

  // The back office keeps each design as its own record; a new revision
  // only when what production would make has changed.
  private async recordDesign(
    lineId: string,
    history?: { rev: string; note: string; at?: string }[],
  ) {
    let line = this.shop.line(lineId);
    if (!line) return;
    history ??= this.recordHistory;
    try {
      let saved = await saveDesignRecord(line, history);
      this.shop.update(lineId, {
        designUrl: saved.url,
        designRevision: saved.revision,
      });
      // the record is what Account lists, so this design now reads as saved
      if (line.designId === this.designId) {
        this.save.savedHash = line.buildHash ?? '';
        this.savedLine = line;
      }
    } catch (e) {
      // the cart still has the full design; the record is tried again next time
      console.error(e);
    }
  }

  startNewOrder = () => {
    this.shop.startNew();
    this.payState = 'idle';
  };

  get cartLines() {
    let paid = this.shop.paid;
    return this.shop.lines.map((l) => {
      let ratio = Math.max(
        0.35,
        Math.min(2.6, (l.widthIn || 8) / Math.max(l.heightIn || 4, 1)),
      );
      let picto = l.pictogram ? pictogramById(l.pictogram) : undefined;
      return {
        ...l,
        text: (l.tactile ?? []).join(' '),
        size: l.variantLabel || `${l.widthIn} × ${l.heightIn} in`,
        price: money(
          (Number(l.qty) || 0) * (Number(l.priceCents) || UNIT_CENTS),
        ),
        editing: l.id === this.editingLine,
        canDownload: paid,
        busy: this.lineBusy === l.id,
        plateStyle: htmlSafe(
          `--mini-bg: ${l.backingColor}; --mini-ink: ${l.raisedColor}; height: ${Math.round(Math.min(104, 72 / ratio))}px;`,
        ),
        pictogramSvg: picto ? pictogramMarkup(picto.svg) : null,
        mountOptions: MOUNTINGS.filter((m) => m in MOUNTING_CENTS).map((m) => ({
          value: m,
          label:
            m === MOUNTINGS[0]
              ? m
              : `${m} (+${dollars((MOUNTING_CENTS[m] ?? 0) - (MOUNTING_CENTS[MOUNTINGS[0]] ?? 0))})`,
        })),
      };
    });
  }

  // A paid cart's signs download one by one, each rebuilt from what the
  // shopper put in the cart.
  downloadLine = async (id: string) => {
    let line = this.shop.line(id);
    if (!line || !this.shop.paid || this.lineBusy) return;
    this.lineBusy = id;
    try {
      let engine = await loadEngine();
      let result = await engine.designFromProgram(
        line.source,
        { ...parseJSON(line.paramValues, {}), __style: line.template ?? '' },
        {
          backingColor: line.backingColor,
          raisedColor: line.raisedColor,
          inlayColor: line.inlayColor,
        },
        logoExtrasFrom(
          line.logoSvg,
          line.logoMode,
          line.logoSize,
          line.logoColor,
        ) as any,
      );
      if (!result.design)
        throw new Error(
          'We couldn’t prepare that file. Try again in a moment.',
        );
      let title = line.title.replace(/[^\w\- ]+/g, '').trim() || 'Sign';
      let blob: Blob = await engine.sign3MF(result.design.built.parts, title);
      let url = URL.createObjectURL(blob);
      let link = document.createElement('a');
      link.href = url;
      link.download = `${title}${line.qty > 1 ? ` x${line.qty}` : ''}.3mf`;
      document.body.append(link);
      link.click();
      link.remove();
      setTimeout(() => URL.revokeObjectURL(url), 2000);
    } catch (err: any) {
      // payError only shows on a failed payment, so a failed download said nothing
      this.toasts.show({
        title: 'Couldn’t download that file',
        message: String(err?.message ?? err),
        tone: 'danger',
        icon: true,
      });
    } finally {
      this.lineBusy = '';
    }
  };

  // Opens Stripe Checkout for the whole cart (ada/pay.ts), at the same total
  // the checkout page shows.
  checkout = async () => {
    if (!this.shop.count || this.shop.paid || this.payState === 'starting')
      return;
    this.payState = 'starting';
    this.payError = '';
    try {
      await startPayment(this.shop);
    } catch (err: any) {
      this.payState = 'failed';
      this.payError = payErrorText(err);
    }
  };

  // Back from Stripe: ask Stripe whether this checkout, for this cart, was
  // paid in full, and mark the cart paid if it was.
  confirmReturn = async (sessionId: string) => {
    this.payState = 'confirming';
    let result = await confirmPayment(
      this.callOperation,
      this.shop,
      sessionId,
      orderCents(this.shop.subtotalCents, this.shop.lines),
    );
    this.payState = result.state;
    this.payError = result.error;
  };

  // ── results ───────────────────────────────────────────────────────────

  onBuilt = async (run: Run, design: Design) => {
    this.error = '';
    this.run = run;
    this.gates = design.gates;
    this.ready = design.ready;
    this.checked = true;
    this.braille = design.braille;
    this.size = { width: design.layout.width, height: design.layout.height };
    // what the tiles and lists show without loading the engine
    let model = this.doc;
    let v = design.values;
    this.lastDesign = design;
    this.autoSizeLogo(design);
    if (this.isLocal) {
      let first =
        v.tactileText
          .split('\n')
          .map((l) => l.trim())
          .filter(Boolean)
          .join(' ') || (v.visualText ?? '').split('\n')[0]?.trim();
      let title = first ? `${first} sign` : `${this.skuLabel} sign`;
      if (title !== this.localTitle) this.localTitle = title;
      this.persistLocal();
      this.trimSliders(run);
      return;
    }
    let sync: Record<string, unknown> = {
      tactileText: v.tactileText,
      visualText: v.visualText,
      pictogram: v.pictogram,
      widthMm: Math.round(design.layout.width * 10) / 10,
      minHeightMm: Math.round(design.layout.height * 10) / 10,
      brailleUnicode: design.braille.unicode,
      adaReady: design.ready,
    };
    for (let [key, value] of Object.entries(sync)) {
      if (model[key] !== value) model[key] = value;
    }
    this.trimSliders(run);
  };

  // Once per program text, in the background: narrow every slider to what
  // still passes. Only the sign's writers save the result.
  private async trimSliders(run: Run) {
    let engine = await loadEngine();
    let source = this.source;
    let hash = engine.programHash(source);
    if (hash !== this.sourceHash) this.sourceHash = hash;
    if (
      this.limits ||
      this.trimming ||
      this.trimmedFor === hash ||
      !run.controls?.length
    )
      return;
    this.trimming = true;
    this.trimmedFor = hash;
    try {
      let limits = await engine.sliderLimits(
        source,
        run.controls,
        { ...(run.params ?? {}), __style: this.skuId },
        this.colors,
      );
      if (this.source === source)
        this.doc.sliderLimits = JSON.stringify(limits);
    } finally {
      this.trimming = false;
    }
  }

  onError = (message: string) => (this.error = message);

  download = () => this.downloadTask.perform();

  // drop: a second click while the file is being made does nothing
  downloadTask = dropTask(async () => {
    let design = this.lastDesign;
    if (!this.ready || !design) return;
    try {
      let engine = await loadEngine();
      let title =
        this.displayTitle.replace(/[^\w\- ]+/g, '').trim() || 'ADA sign';
      // the preview skips the cavity cuts; the print file has them
      let blob: Blob = await engine.sign3MF(
        engine.printParts(design.values, design.layout),
        title,
      );
      let url = URL.createObjectURL(blob);
      let link = document.createElement('a');
      link.href = url;
      link.download = `${title}.3mf`;
      document.body.append(link);
      link.click();
      link.remove();
      setTimeout(() => URL.revokeObjectURL(url), 2000);
    } catch (err: any) {
      this.toasts.show({
        title: 'Couldn’t make the print file',
        message: String(err?.message ?? err),
        tone: 'danger',
        icon: true,
      });
    }
  });

  <template>
    <Toaster @store={{this.toasts}} @placement='bottom-end' />
    <ToneToaster
      @store={{this.cartToasts}}
      @tone='success'
      @label='Added to cart'
    />
    {{#if this.isLocal}}
      <div
        class='shop-page'
        data-narrow={{if this.narrow 'true' 'false'}}
        {{WidthWatch this.onWidth}}
        {{LoadFonts}}
        {{DocumentScroll}}
      >
        <div class='shop-promo'>Free digital proof on every order · every ADA
          sign checked before it prints</div>
        <ShopHeader @realm={{this.shopRealm}}>
          <:cartNotice>
            {{! payment status and the paid order's print files stay with this page (Stripe return lands here) }}
            {{#if (eq this.payState 'confirming')}}
              <Callout @tone='info' @title='Checking your payment…'>One moment
                while we confirm it.</Callout>
            {{else if this.shop.paid}}
              <Callout @tone='success' @title='Paid. Thank you!'>
                <:default>If your order needs your approval, we email you a
                  final preview first. Your print files are ready below.</:default>
                <:action>
                  <Button
                    @size='s'
                    @appearance='outlined'
                    {{on 'click' this.startNewOrder}}
                  >Start a new order</Button>
                </:action>
              </Callout>
            {{else if (eq this.payState 'unpaid')}}
              <Callout @tone='warning' @title='Not paid yet'>The checkout wasn’t
                finished, so nothing was charged. Your cart is still here.</Callout>
            {{/if}}
            {{#if (eq this.payState 'failed')}}
              <Callout
                @tone='danger'
                @title='Something went wrong'
              >{{this.payError}}</Callout>
            {{/if}}
            {{#if this.shop.paid}}
              <ul class='cart-lines'>
                {{#each this.cartLines key='id' as |line|}}
                  <li class='cart-line'>
                    <div
                      class='mini'
                      style={{line.plateStyle}}
                      aria-hidden='true'
                    >
                      {{#if line.pictogramSvg}}
                        <span class='mini-picto'>{{line.pictogramSvg}}</span>
                      {{/if}}
                      <span class='mini-text'>{{line.text}}</span>
                      {{#if line.braille}}<span
                          class='mini-braille'
                        >{{line.braille}}</span>{{/if}}
                    </div>
                    <div class='line-body'>
                      <div class='line-top'>
                        <strong class='line-title'>{{line.title}}</strong>
                        <span class='line-price'>{{line.price}}</span>
                      </div>
                      <span class='line-meta'>{{line.qty}}
                        × ·
                        {{line.mounting}}{{#if line.location}}
                          ·
                          {{line.location}}{{/if}}</span>
                      <div class='line-actions'>
                        <Button
                          @size='s'
                          @appearance='outlined'
                          @busy={{line.busy}}
                          @busyLabel='Preparing'
                          {{on 'click' (fn this.downloadLine line.id)}}
                        >Download print file</Button>
                      </div>
                    </div>
                  </li>
                {{/each}}
              </ul>
            {{/if}}
          </:cartNotice>
        </ShopHeader>
        <div class='crumb-bar'>
          <LayoutControl @label='Where you are' as |lc|>
            <lc.Slot
              @id='crumbs'
              @priority={{0}}
              @forms={{CRUMB_FORMS}}
              @pinned={{true}}
              as |form|
            >
              {{#if (eq form 'trail')}}
                <Breadcrumb @items={{this.crumbs}} />
              {{else}}
                <nav aria-label='Breadcrumb'><a
                    class='crumb-up'
                    href={{this.parentCrumb.href}}
                  ><span aria-hidden='true'>‹
                    </span>{{this.parentCrumb.label}}</a></nav>
              {{/if}}
            </lc.Slot>
          </LayoutControl>
        </div>
        {{#if this.notForSale}}
          <main class='product product-gone'>
            <EmptyState
              @title='{{if
                @model.productName
                @model.productName
                "This sign"
              }} isn’t for sale right now'
            >
              <:default>We’ve taken this sign out of the shop for now. Browse
                our other signs, or make your own at any size, priced by our
                team.</:default>
              <:action>
                <span class='gone-actions'>
                  <Button @appearance='accent' @href={{this.shopHref}}>Browse
                    signs</Button>
                  <Button @appearance='outlined' @href={{this.makeHref}}>Make
                    your own sign</Button>
                </span>
              </:action>
            </EmptyState>
          </main>
        {{else}}
          <main class='product'>
            <section class='p-stage' aria-label='Preview'>
              <div class='p-wall'>
                <div class='stage'>
                  <canvas
                    class='stage-canvas'
                    aria-label='3D preview of the sign'
                    {{SignStage
                      this.source
                      this.stageParams
                      this.colors
                      this.view
                      this.logoExtras
                      onBuilt=this.onBuilt
                      onError=this.onError
                    }}
                  ></canvas>
                  {{#if this.error}}
                    <Callout
                      @tone='danger'
                      @title='We couldn’t draw that change'
                      class='stage-error'
                    >
                      {{this.error}}
                    </Callout>
                  {{/if}}
                </div>
              </div>
              <div class='p-view'>
                <SegmentedControl
                  @label='View'
                  @options={{VIEW_OPTIONS}}
                  @value={{this.view}}
                  @onValueChange={{this.setView}}
                />
                <span class='p-shown'>Shown at {{this.sizeLabel}}</span>
              </div>
              <ul class='p-trust'>
                <li><span class='p-tick' aria-hidden='true'>✓</span>Raised
                  letters and Grade 2 Braille</li>
                <li><span class='p-tick' aria-hidden='true'>✓</span>Matte,
                  glare-free filament</li>
                <li><span class='p-tick' aria-hidden='true'>{{if
                      this.checksFailed
                      '!'
                      '✓'
                    }}</span>{{this.checksPassing}}
                  accessibility checks passed</li>
              </ul>
              <details class='p-more'>
                <summary>Accessibility check</summary>
                <ReadinessPanel
                  @title='Accessibility check'
                  @summary={{this.sizeLabel}}
                  @gates={{this.gates}}
                  @headingLevel={{2}}
                >
                  <:actions>
                    {{#unless this.isLocal}}
                      <Button
                        @tone='primary'
                        @appearance='accent'
                        @size='s'
                        @disabled={{if this.ready false true}}
                        @busy={{this.downloadBusy}}
                        @busyLabel={{if this.checking 'Checking' 'Preparing'}}
                        {{on 'click' this.downloadOrBuy}}
                      >
                        {{this.downloadLabel}}
                      </Button>
                    {{/unless}}
                  </:actions>
                </ReadinessPanel>
              </details>
            </section>
            <section class='p-buy' aria-label='Customize'>
              <div class='p-head'>
                <p class='p-eyebrow'>{{this.template.group}}</p>
                <h1>{{this.skuLabel}}</h1>
                <p class='p-sum'>{{this.template.summary}}</p>
                <p class='p-price'><strong
                    class={{if this.estimateOnly 'estimate'}}
                  >{{this.priceLabel}}</strong></p>
              </div>
              <section class='group' {{FlushOnLeave this.flushPending}}>
                <div class='group-head'>
                  <h2>Details</h2>
                </div>
                {{#if this.run.meta.description}}
                  <p class='about'>{{this.run.meta.description}}</p>
                {{/if}}
                {{#if this.specs.length}}
                  <PropertySheet
                    @specs={{this.specs}}
                    @values={{this.sheetValues}}
                    @onChange={{this.setParam}}
                    @onReset={{this.resetParam}}
                  />
                {{else}}
                  <p class='hint'>Getting your sign ready…</p>
                {{/if}}
              </section>
              <section class='group'>
                <h2>Colors</h2>
                <p class='hint'>Matte filament pairs we print with. Every one is
                  easy to read.</p>
                {{#if this.isLocal}}<BrandBox
                    @realm={{this.realmHref}}
                    @options={{this.brandSelectOptions}}
                    @value={{this.brandChoice}}
                    @onPick={{this.pickBrand}}
                    @on={{this.brandOn}}
                    @manageHref={{this.brandKitHref}}
                    @brandName={{this.brandName}}
                    @logo={{this.brandMark}}
                    @pairLabel={{this.brandPairLabel}}
                    @plate={{this.brandPlateColor}}
                    @letters={{this.brandLetterColor}}
                    @tint={{this.brandPlateColor}}
                    @lettering={{this.lettering}}
                    @hasLogo={{this.brandHasLogo}}
                    @logoOn={{this.brandLogoOn}}
                    @onLogo={{this.setBrandLogo}}
                    @onLogoFile={{this.uploadLogo}}
                    @logoBusy={{this.logoBusy}}
                  />{{/if}}
                <PaletteGrid
                  @palettes={{this.palettes}}
                  @onPick={{this.applyPalette}}
                />
              </section>
              {{#if this.brandTools}}
                <section class='group'>
                  <h2>{{if this.isLocal 'Logo' 'Your brand'}}</h2>
                  {{#if this.brandNotice}}
                    <Callout @tone='info' @title={{this.brandNotice.title}}>
                      <:default>{{this.brandNotice.message}}</:default>
                      <:action>
                        <Button
                          @size='s'
                          @appearance='outlined'
                          {{on
                            'click'
                            (fn this.openKeyWindow 'approve' 'fetchBrand')
                          }}
                        >Approve</Button>
                        <Button
                          @size='s'
                          @appearance='outlined'
                          {{on
                            'click'
                            (fn this.openKeyWindow 'share-key' 'fetchBrand')
                          }}
                        >Share a key</Button>
                      </:action>
                    </Callout>
                  {{/if}}
                  {{#if this.isLocal}}{{else}}
                    <div class='brand-row'>
                      <Field
                        @label='Your website'
                        @hint='We read your name and colors from it.'
                        as |id msg|
                      >
                        <TextInput
                          @controlId={{id}}
                          @value={{this.brandUrl}}
                          @onInput={{this.setBrandUrl}}
                          @placeholder='yourcompany.com'
                          autocomplete='url'
                          inputmode='url'
                          aria-describedby={{msg}}
                        />
                      </Field>
                      <Button
                        @tone='primary'
                        @appearance='accent'
                        @busy={{eq this.brandState 'fetching'}}
                        @busyLabel='Reading your site'
                        {{on 'click' this.fetchBrand}}
                      >
                        Find my brand
                      </Button>
                    </div>
                    {{#if (eq this.brandState 'failed')}}
                      <Callout
                        @tone='warning'
                        @title='We couldn’t get your brand'
                      >{{this.brandError}}</Callout>
                    {{/if}}
                    {{#if this.brand}}
                      <div class='brand-card'>
                        <div class='brand-logo'>
                          {{#if this.brand.logo}}
                            <img
                              src={{this.brand.logo}}
                              alt={{this.brand.name}}
                            />
                          {{else}}
                            <span>No logo found</span>
                          {{/if}}
                        </div>
                        <div class='brand-meta'>
                          <strong>{{this.brand.name}}</strong>
                          <span class='hint'>{{this.brand.website}}{{#if
                              this.brand.fonts
                            }} · {{this.brand.fonts}}{{/if}}</span>
                          <span class='hint'>Pick the color for the sign.</span>
                          <div
                            class='brand-chips'
                            role='group'
                            aria-label='Sign color'
                          >
                            {{#each this.brandChips as |c|}}
                              <Toggle
                                class='brand-chip'
                                @size='s'
                                @pressed={{c.pressed}}
                                @onPressedChange={{fn
                                  this.pickBrandPlate
                                  c.hex
                                }}
                              ><SwatchChip
                                  @color={{c.hex}}
                                  @size={{18}}
                                />{{c.name}}
                                <span
                                  class='chip-code'
                                >{{c.hex}}</span></Toggle>
                            {{/each}}
                          </div>
                          {{#if this.lettering}}
                            <LetteringSample
                              @plate={{this.lettering.plate}}
                              @letters={{this.lettering.letters}}
                              @name={{this.lettering.name}}
                              @passes={{this.lettering.passes}}
                              @brandHex={{this.lettering.brandHex}}
                              @plateName={{this.lettering.plateName}}
                              @matches={{this.lettering.matches}}
                            />
                          {{/if}}
                          <div>
                            <Button
                              @size='s'
                              @appearance='outlined'
                              {{on 'click' this.useBrandColors}}
                            >Use these colors</Button>
                          </div>
                        </div>
                      </div>
                    {{/if}}
                  {{/if}}

                  <div class='logo-panel'>
                    <div class='group-head'>
                      <strong class='logo-title'>Logo on the sign</strong>
                      {{#if this.logoPreview}}
                        <Button
                          @size='s'
                          @appearance='outlined'
                          {{on 'click' this.removeLogo}}
                        >Remove</Button>
                      {{/if}}
                    </div>
                    {{#if this.logoPreview}}
                      <div class='logo-row'>
                        <div
                          class='logo-thumb'
                          aria-label='Your logo, ready to print'
                          role='img'
                        >{{this.logoPreview}}</div>
                        <div class='logo-controls'>
                          <SegmentedControl
                            @label='Logo style'
                            @options={{this.logoModes}}
                            @value={{this.logoMode}}
                            @onValueChange={{this.setLogoMode}}
                          />
                          <SegmentedControl
                            @label='Logo size'
                            @options={{this.logoSizes}}
                            @value={{this.logoSizeValue}}
                            @onValueChange={{this.setLogoSize}}
                          />
                          <SegmentedControl
                            @label='Logo placement'
                            @options={{this.logoPlaces}}
                            @value={{this.logoPlace}}
                            @onValueChange={{this.setLogoPlace}}
                          />
                        </div>
                      </div>
                      {{#if this.logoTooBig}}
                        <Callout
                          @tone='warning'
                          @title='Logo'
                        >{{this.logoTooBig}}</Callout>
                      {{/if}}
                      <p class='hint' role='status'>{{this.logoNote}}</p>
                      <div
                        class='logo-colors'
                        role='group'
                        aria-label='Logo color'
                      >
                        {{#each this.logoColors as |c|}}
                          <Toggle
                            class='logo-color'
                            @size='s'
                            @pressedAppearance='filled'
                            @pressed={{c.pressed}}
                            @onPressedChange={{fn this.setLogoColor c.hex}}
                            title={{c.hex}}
                          >
                            <SwatchChip @color={{c.hex}} @size={{18}} />
                            <span>{{c.label}}</span>
                          </Toggle>
                        {{/each}}
                      </div>
                    {{else}}
                      <p class='hint'>Optional. A flat logo is printed level
                        with the sign in your second brand color; a raised logo
                        stands up like the letters.</p>
                    {{/if}}
                    <div class='send-row'>
                      <FileTrigger
                        {{quietFileInput}}
                        @accept='image/svg+xml,image/png,image/jpeg,image/webp'
                        @label={{if
                          this.logoPreview
                          'Replace with a file'
                          'Upload a logo'
                        }}
                        @appearance='outlined'
                        @size='s'
                        @onSelect={{this.uploadLogo}}
                      />
                    </div>
                    {{#if this.logoError}}
                      <Callout
                        @tone='warning'
                        @title='Logo'
                      >{{this.logoError}}</Callout>
                    {{/if}}
                  </div>
                </section>
              {{/if}}
              <DesignerFold
                @fold={{this.staffStyle}}
                @label='Change this style with AI'
              >
                <DesignerPanel
                  @onAsk={{this.askTerra}}
                  @busy={{this.aiBusy}}
                  @blocked={{this.aiBlocked}}
                  @notice={{this.aiNotice}}
                  @onKeyWindow={{this.openKeyWindow}}
                  @reply={{this.aiReply}}
                  @replyLink={{this.aiReplyLink}}
                  @error={{this.aiError}}
                  @limited={{this.aiLimited}}
                  @ideas={{this.designerIdeas}}
                  @style={{this.aiStyle}}
                />
              </DesignerFold>
              <div class='p-add'>
                <Button
                  @tone='primary'
                  @appearance='accent'
                  @shape='pill'
                  @size='xl'
                  @disabled={{this.addBlocked}}
                  @busy={{if this.returning true this.checking}}
                  @busyLabel={{if this.returning 'Saving' 'Checking'}}
                  class='p-add-btn'
                  {{on 'click' this.buy}}
                >
                  {{this.downloadLabel}}
                </Button>
                {{#if this.cartLine}}
                  {{#unless this.needsQuote}}
                    <Button
                      @appearance='link'
                      @disabled={{this.addBlocked}}
                      class='p-add-alt'
                      {{on 'click' this.addAsNewLine}}
                    >Add as a new sign</Button>
                  {{/unless}}
                {{/if}}
                {{#if this.needsQuote}}{{#if this.ready}}<PriceQuote
                      @quote={{this.quote}}
                      @estimateCents={{this.estimateCents}}
                      @accountHref={{this.accountHref}}
                    />{{/if}}{{/if}}
                <p class='p-note'>Free digital proof before we print.</p>
                <p class='p-note' role='status'>{{if
                    this.save.error
                    'Your design is kept in this browser. We’ll save it to your account on your next change.'
                  }}</p>
              </div>
              <details class='p-more'>
                <summary>History</summary>
                <section class='group'>
                  <h2>History</h2>
                  <p class='hint'>{{this.origin}}</p>
                  {{#if this.versionTiles.length}}
                    <Timeline
                      class='versions'
                      @label='Revision history'
                      @events={{this.versionTiles}}
                      @now={{this.now}}
                      @density={{this.historyDensity}}
                    >
                      <:default as |item|>
                        {{#let (asTile item) as |event|}}
                          {{event.body}}
                          {{#unless event.current}}
                            <Button
                              @size='s'
                              @appearance='outlined'
                              {{on 'click' (fn this.goToVersion event.version)}}
                            >Go back to revision {{event.label}}</Button>
                          {{/unless}}
                        {{/let}}
                      </:default>
                    </Timeline>
                  {{else}}
                    <p class='hint'>Every change you make is kept here, so you
                      can always go back.</p>
                  {{/if}}
                </section>
              </details>
            </section>
          </main>
          {{#if this.setMates.length}}
            <section class='p-set' aria-labelledby='p-set-h'>
              <div class='p-set-inner'>
                <div class='p-set-head'>
                  <h2 id='p-set-h'>Complete the set</h2>
                  <p class='hint'>Same colors, the words and symbols to match.</p>
                </div>
                <ul class='set-list'>
                  {{#each this.setMates key='id' as |m|}}
                    <li class='set-card'>
                      <div class='set-stage'>
                        <div
                          class='mini set-mini'
                          style={{m.plateStyle}}
                          aria-hidden='true'
                        >
                          {{#if m.pictogramSvg}}<span
                              class='mini-picto'
                            >{{m.pictogramSvg}}</span>{{/if}}
                          <span class='mini-text'>{{m.words}}</span>
                        </div>
                      </div>
                      <div class='set-foot'>
                        <span class='set-label'>{{m.label}}<small>{{m.size}}
                            ·
                            {{m.price}}</small></span>
                        <Button
                          @size='s'
                          @appearance='outlined'
                          @shape='pill'
                          @icon={{PlusIcon}}
                          @busy={{m.busy}}
                          @busyLabel='Adding'
                          aria-label='Add {{m.label}} to the cart'
                          {{on 'click' (fn this.addMate m.id)}}
                        >Add</Button>
                      </div>
                    </li>
                  {{/each}}
                </ul>
              </div>
            </section>
          {{/if}}
        {{/if}}
      </div>
    {{else}}
      <div
        class='ada-editor'
        data-narrow={{if this.narrow 'true' 'false'}}
        {{WidthWatch this.onWidth}}
      >
        <PageScaffold
          @preset='tools'
          @label='Sign editor'
          @asideLabel='ADA checks'
          @asideWidth='21rem'
          @maxWidth='none'
          @stickyMasthead={{true}}
          @skipLink={{false}}
        >
          <:masthead>
            <div class='masthead'>
              <div class='title'>
                <h1>{{this.displayTitle}}</h1>
                <p>
                  {{this.origin}}
                  ·
                  {{this.sizeLabel}}
                </p>
              </div>
              {{#if this.drafting}}
                <div class='draft-bar'>
                  <span
                    class='draft-status'
                    role='status'
                  >{{this.draftStatus}}</span>
                  {{#if this.draftDirty}}
                    <Button
                      @size='s'
                      @appearance='outlined'
                      @disabled={{this.saveRevisionTask.isRunning}}
                      {{on 'click' this.askDiscard}}
                    >Discard changes</Button>
                    <Button
                      @size='s'
                      @busy={{this.saveRevisionTask.isRunning}}
                      @busyLabel='Saving'
                      {{on 'click' this.askSave}}
                    >{{this.saveLabel}}</Button>
                  {{/if}}
                </div>
                <AlertDialog
                  @open={{this.confirmSave}}
                  @onOpenChange={{this.setSaveOpen}}
                  @title={{this.saveConfirmTitle}}
                  @description={{this.saveConfirmText}}
                  @confirmLabel={{this.saveLabel}}
                  @cancelLabel='Keep editing'
                  @onConfirm={{this.saveRevision}}
                />
                <AlertDialog
                  @open={{this.confirmDiscard}}
                  @onOpenChange={{this.setDiscardOpen}}
                  @title='Discard your unsaved changes?'
                  @description='This goes back to {{this.savedLabel}}. Your changes since then are lost.'
                  @confirmLabel='Discard changes'
                  @cancelLabel='Keep editing'
                  @onConfirm={{this.discardDraft}}
                />
                <AlertDialog
                  @open={{this.leaveOpen}}
                  @onOpenChange={{this.setLeaveOpen}}
                  @title='Save your changes first?'
                  @description='There are unsaved changes. Save them, or discard them and go back to {{this.savedLabel}}.'
                  @onCancel={{this.cancelLeave}}
                >
                  <:footer as |_confirm cancel|>
                    <Button @appearance='outlined' {{on 'click' cancel}}>Keep
                      editing</Button>
                    <Button
                      @appearance='outlined'
                      @tone='danger'
                      {{on 'click' this.discardAndLeave}}
                    >Discard and leave</Button>
                    <Button
                      {{on 'click' this.saveAndLeave}}
                    >{{this.saveLabel}}</Button>
                  </:footer>
                </AlertDialog>
              {{/if}}
            </div>
          </:masthead>
          <:subhead>
            <LayoutControl @label='Sign tools' @controlHeight='2rem' as |lc|>
              {{#unless this.isLocal}}
                <lc.Slot
                  @id='code'
                  @priority={{4}}
                  @forms={{CODE_FORMS}}
                  @label='Design file'
                  @menuItems={{this.codeChoices}}
                  as |form|
                >
                  <Button
                    @appearance={{if this.showCode 'filled' 'outlined'}}
                    @size='s'
                    data-form={{form}}
                    aria-pressed={{if this.showCode 'true' 'false'}}
                    {{on 'click' this.toggleCode}}
                  >
                    Design file
                  </Button>
                </lc.Slot>
              {{/unless}}
              <lc.Slot
                @id='view'
                @priority={{1}}
                @forms={{VIEW_FORMS}}
                @label='View'
                @menuItems={{this.viewChoices}}
                as |form|
              >
                <div class='tool' data-form={{form}}>
                  <SegmentedControl
                    @label='View'
                    @options={{VIEW_OPTIONS}}
                    @value={{this.view}}
                    @onValueChange={{this.setView}}
                  />
                </div>
              </lc.Slot>
              <lc.Slot
                @id='download'
                @priority={{0}}
                @pinned={{true}}
                @forms={{DOWNLOAD_FORMS}}
                @label='Download'
                as |form|
              >
                <Button
                  @tone='primary'
                  @appearance='accent'
                  @disabled={{if this.ready false true}}
                  @busy={{this.downloadBusy}}
                  @busyLabel={{if
                    this.checking
                    'Checking'
                    'Preparing your file'
                  }}
                  title={{this.downloadLabel}}
                  {{on 'click' this.downloadOrBuy}}
                >
                  {{if (eq form 'short') this.downloadShort this.downloadLabel}}
                </Button>
              </lc.Slot>
            </LayoutControl>
          </:subhead>
          <:default>
            <SplitPanes
              class='work'
              data-editor-work
              @orientation={{this.orientation}}
              as |Panel Handle|
            >
              <Panel @defaultSize={{if this.narrow 48 62}} @minSize={{30}}>
                <div class='stage'>
                  <canvas
                    class='stage-canvas'
                    aria-label='3D preview of the sign'
                    {{SignStage
                      this.source
                      this.stageParams
                      this.colors
                      this.view
                      this.logoExtras
                      onBuilt=this.onBuilt
                      onError=this.onError
                    }}
                  ></canvas>
                  {{#if this.error}}
                    <Callout
                      @tone='danger'
                      @title='We couldn’t draw that change'
                      class='stage-error'
                    >
                      {{this.error}}
                    </Callout>
                  {{/if}}
                </div>
              </Panel>
              <Handle />
              <Panel @defaultSize={{if this.narrow 52 38}} @minSize={{24}}>
                <div class='inspector'>
                  <section class='group'>
                    <h2>Colors</h2>
                    <p class='hint'>Matte filament pairs we print with. Every
                      one is easy to read.</p>
                    {{#if this.isLocal}}<BrandBox
                        @realm={{this.realmHref}}
                        @options={{this.brandSelectOptions}}
                        @value={{this.brandChoice}}
                        @onPick={{this.pickBrand}}
                        @on={{this.brandOn}}
                        @manageHref={{this.brandKitHref}}
                        @brandName={{this.brandName}}
                        @logo={{this.brandMark}}
                        @pairLabel={{this.brandPairLabel}}
                        @plate={{this.brandPlateColor}}
                        @letters={{this.brandLetterColor}}
                        @tint={{this.brandPlateColor}}
                        @lettering={{this.lettering}}
                        @hasLogo={{this.brandHasLogo}}
                        @logoOn={{this.brandLogoOn}}
                        @onLogo={{this.setBrandLogo}}
                        @onLogoFile={{this.uploadLogo}}
                        @logoBusy={{this.logoBusy}}
                      />{{/if}}
                    <PaletteGrid
                      @palettes={{this.palettes}}
                      @onPick={{this.applyPalette}}
                    />
                  </section>
                  <DesignerFold
                    @fold={{this.staffStyle}}
                    @label='Change this style with AI'
                  >
                    <DesignerPanel
                      @onAsk={{this.askTerra}}
                      @busy={{this.aiBusy}}
                      @blocked={{this.aiBlocked}}
                      @notice={{this.aiNotice}}
                      @onKeyWindow={{this.openKeyWindow}}
                      @reply={{this.aiReply}}
                      @replyLink={{this.aiReplyLink}}
                      @error={{this.aiError}}
                      @limited={{this.aiLimited}}
                      @ideas={{this.designerIdeas}}
                      @style={{this.aiStyle}}
                    />
                  </DesignerFold>
                  {{#if this.brandTools}}
                    <section class='group'>
                      <h2>{{if this.isLocal 'Logo' 'Your brand'}}</h2>
                      {{#if this.brandNotice}}
                        <Callout @tone='info' @title={{this.brandNotice.title}}>
                          <:default>{{this.brandNotice.message}}</:default>
                          <:action>
                            <Button
                              @size='s'
                              @appearance='outlined'
                              {{on
                                'click'
                                (fn this.openKeyWindow 'approve' 'fetchBrand')
                              }}
                            >Approve</Button>
                            <Button
                              @size='s'
                              @appearance='outlined'
                              {{on
                                'click'
                                (fn this.openKeyWindow 'share-key' 'fetchBrand')
                              }}
                            >Share a key</Button>
                          </:action>
                        </Callout>
                      {{/if}}
                      {{#if this.isLocal}}{{else}}
                        <div class='brand-row'>
                          <Field
                            @label='Your website'
                            @hint='We read your name and colors from it.'
                            as |id msg|
                          >
                            <TextInput
                              @controlId={{id}}
                              @value={{this.brandUrl}}
                              @onInput={{this.setBrandUrl}}
                              @placeholder='yourcompany.com'
                              autocomplete='url'
                              inputmode='url'
                              aria-describedby={{msg}}
                            />
                          </Field>
                          <Button
                            @tone='primary'
                            @appearance='accent'
                            @busy={{eq this.brandState 'fetching'}}
                            @busyLabel='Reading your site'
                            {{on 'click' this.fetchBrand}}
                          >
                            Find my brand
                          </Button>
                        </div>
                        {{#if (eq this.brandState 'failed')}}
                          <Callout
                            @tone='warning'
                            @title='We couldn’t get your brand'
                          >{{this.brandError}}</Callout>
                        {{/if}}
                        {{#if this.brand}}
                          <div class='brand-card'>
                            <div class='brand-logo'>
                              {{#if this.brand.logo}}
                                <img
                                  src={{this.brand.logo}}
                                  alt={{this.brand.name}}
                                />
                              {{else}}
                                <span>No logo found</span>
                              {{/if}}
                            </div>
                            <div class='brand-meta'>
                              <strong>{{this.brand.name}}</strong>
                              <span class='hint'>{{this.brand.website}}{{#if
                                  this.brand.fonts
                                }} · {{this.brand.fonts}}{{/if}}</span>
                              <span class='hint'>Pick the color for the sign.</span>
                              <div
                                class='brand-chips'
                                role='group'
                                aria-label='Sign color'
                              >
                                {{#each this.brandChips as |c|}}
                                  <Toggle
                                    class='brand-chip'
                                    @size='s'
                                    @pressed={{c.pressed}}
                                    @onPressedChange={{fn
                                      this.pickBrandPlate
                                      c.hex
                                    }}
                                  ><SwatchChip
                                      @color={{c.hex}}
                                      @size={{18}}
                                    />{{c.name}}
                                    <span
                                      class='chip-code'
                                    >{{c.hex}}</span></Toggle>
                                {{/each}}
                              </div>
                              {{#if this.lettering}}
                                <LetteringSample
                                  @plate={{this.lettering.plate}}
                                  @letters={{this.lettering.letters}}
                                  @name={{this.lettering.name}}
                                  @passes={{this.lettering.passes}}
                                  @brandHex={{this.lettering.brandHex}}
                                  @plateName={{this.lettering.plateName}}
                                  @matches={{this.lettering.matches}}
                                />
                              {{/if}}
                              <div>
                                <Button
                                  @size='s'
                                  @appearance='outlined'
                                  {{on 'click' this.useBrandColors}}
                                >Use these colors</Button>
                              </div>
                            </div>
                          </div>
                        {{/if}}
                      {{/if}}

                      <div class='logo-panel'>
                        <div class='group-head'>
                          <strong class='logo-title'>Logo on the sign</strong>
                          {{#if this.logoPreview}}
                            <Button
                              @size='s'
                              @appearance='outlined'
                              {{on 'click' this.removeLogo}}
                            >Remove</Button>
                          {{/if}}
                        </div>
                        {{#if this.logoPreview}}
                          <div class='logo-row'>
                            <div
                              class='logo-thumb'
                              aria-label='Your logo, ready to print'
                              role='img'
                            >{{this.logoPreview}}</div>
                            <div class='logo-controls'>
                              <SegmentedControl
                                @label='Logo style'
                                @options={{this.logoModes}}
                                @value={{this.logoMode}}
                                @onValueChange={{this.setLogoMode}}
                              />
                              <SegmentedControl
                                @label='Logo size'
                                @options={{this.logoSizes}}
                                @value={{this.logoSizeValue}}
                                @onValueChange={{this.setLogoSize}}
                              />
                              <SegmentedControl
                                @label='Logo placement'
                                @options={{this.logoPlaces}}
                                @value={{this.logoPlace}}
                                @onValueChange={{this.setLogoPlace}}
                              />
                            </div>
                          </div>
                          {{#if this.logoTooBig}}
                            <Callout
                              @tone='warning'
                              @title='Logo'
                            >{{this.logoTooBig}}</Callout>
                          {{/if}}
                          <p class='hint' role='status'>{{this.logoNote}}</p>
                          <div
                            class='logo-colors'
                            role='group'
                            aria-label='Logo color'
                          >
                            {{#each this.logoColors as |c|}}
                              <Toggle
                                class='logo-color'
                                @size='s'
                                @pressedAppearance='filled'
                                @pressed={{c.pressed}}
                                @onPressedChange={{fn this.setLogoColor c.hex}}
                                title={{c.hex}}
                              >
                                <SwatchChip @color={{c.hex}} @size={{18}} />
                                <span>{{c.label}}</span>
                              </Toggle>
                            {{/each}}
                          </div>
                        {{else}}
                          <p class='hint'>Optional. A flat logo is printed level
                            with the sign in your second brand color; a raised
                            logo stands up like the letters.</p>
                        {{/if}}
                        <div class='send-row'>
                          <FileTrigger
                            {{quietFileInput}}
                            @accept='image/svg+xml,image/png,image/jpeg,image/webp'
                            @label={{if
                              this.logoPreview
                              'Replace with a file'
                              'Upload a logo'
                            }}
                            @appearance='outlined'
                            @size='s'
                            @onSelect={{this.uploadLogo}}
                          />
                        </div>
                        {{#if this.logoError}}
                          <Callout
                            @tone='warning'
                            @title='Logo'
                          >{{this.logoError}}</Callout>
                        {{/if}}
                      </div>
                    </section>
                  {{/if}}

                  <section class='group' {{FlushOnLeave this.flushPending}}>
                    <div class='group-head'>
                      <h2>Details</h2>
                    </div>
                    {{#if this.run.meta.description}}
                      <p class='about'>{{this.run.meta.description}}</p>
                    {{/if}}
                    {{#if this.specs.length}}
                      <PropertySheet
                        @specs={{this.specs}}
                        @values={{this.sheetValues}}
                        @onChange={{this.setParam}}
                        @onReset={{this.resetParam}}
                      />
                    {{else}}
                      <p class='hint'>Getting your sign ready…</p>
                    {{/if}}
                  </section>

                  {{#if this.showCode}}
                    <section class='group'>
                      <div class='group-head'>
                        <h2>Design file</h2>
                        <Button
                          @size='s'
                          @appearance='outlined'
                          @disabled={{if this.codeChanged false true}}
                          {{on 'click' this.applyCode}}
                        >
                          Apply
                        </Button>
                      </div>
                      <Field
                        @label='Design file'
                        @hint={{this.programHint}}
                        as |id|
                      >
                        <TextArea
                          @controlId={{id}}
                          @value={{this.codeText}}
                          @onInput={{this.editCode}}
                          class='code'
                          spellcheck='false'
                          wrap='off'
                        />
                      </Field>
                    </section>
                  {{/if}}

                  {{#if this.isStyle}}
                    <section class='group'>
                      <h2>Catalog style</h2>
                      <p class='hint'>This is the master for
                        {{this.skuLabel}}. Changes stay a draft in this browser
                        until you save them as a new revision; designs already
                        made keep theirs. To make a sign for someone, make a
                        design.</p>
                      <div class='send-row'>
                        <Button
                          @size='s'
                          @appearance='outlined'
                          @busy={{this.makingDesign}}
                          @busyLabel='Making'
                          {{on 'click' this.makeDesign}}
                        >Make a design from this style</Button>
                      </div>
                      {{#if this.draftDirty}}
                        <p class='hint'>The design uses what’s on screen,
                          including your unsaved changes.</p>
                      {{/if}}
                    </section>
                  {{/if}}

                  <section class='group'>
                    <h2>History</h2>
                    <p class='hint'>{{this.origin}}</p>
                    {{#if this.versionTiles.length}}
                      <Timeline
                        class='versions'
                        @label='Revision history'
                        @events={{this.versionTiles}}
                        @now={{this.now}}
                        @density={{this.historyDensity}}
                      >
                        <:default as |item|>
                          {{#let (asTile item) as |event|}}
                            {{event.body}}
                            {{#unless event.current}}
                              <Button
                                @size='s'
                                @appearance='outlined'
                                {{on
                                  'click'
                                  (fn this.goToVersion event.version)
                                }}
                              >Go back to revision {{event.label}}</Button>
                            {{/unless}}
                          {{/let}}
                        </:default>
                      </Timeline>
                    {{else}}
                      <p class='hint'>Every change you make is kept here, so you
                        can always go back.</p>
                    {{/if}}
                  </section>
                </div>
              </Panel>
            </SplitPanes>
          </:default>
          <:aside>
            {{! its own scroll only beside the main column; tabindex so keyboard users can scroll it }}
            <div class='checks' role='region' aria-label='Checks' tabindex='0'>
              <div class='stats'>
                <Stat
                  @label='Checks passed'
                  @value={{this.checksPassing}}
                  @tone={{if this.checksFailed 'warning' 'success'}}
                />
              </div>
              {{#if this.payNotice}}
                <Callout @tone='info' @title={{this.payNotice.title}}>
                  <:default>{{this.payNotice.message}}</:default>
                  <:action>
                    <Button
                      @size='s'
                      @appearance='outlined'
                      {{on
                        'click'
                        (fn this.openKeyWindow 'approve' 'confirmCheckout')
                      }}
                    >Approve</Button>
                    <Button
                      @size='s'
                      @appearance='outlined'
                      {{on
                        'click'
                        (fn this.openKeyWindow 'share-key' 'confirmCheckout')
                      }}
                    >Share a key</Button>
                  </:action>
                </Callout>
              {{/if}}
              <ReadinessPanel
                @title='Accessibility check'
                @summary={{this.sizeLabel}}
                @gates={{this.gates}}
                @headingLevel={{2}}
              >
                <:actions>
                  {{#unless this.isLocal}}
                    <Button
                      @tone='primary'
                      @appearance='accent'
                      @size='s'
                      @disabled={{if this.ready false true}}
                      @busy={{this.downloadBusy}}
                      @busyLabel={{if this.checking 'Checking' 'Preparing'}}
                      {{on 'click' this.downloadOrBuy}}
                    >
                      {{this.downloadLabel}}
                    </Button>
                  {{/unless}}
                </:actions>
              </ReadinessPanel>
            </div>
          </:aside>
        </PageScaffold>
      </div>
    {{/if}}

    <style scoped>
      .ada-editor {
        height: var(--editor-h, 100%);
        background: var(--background);
        color: var(--foreground);
        container-type: inline-size;
      }
      .cart {
        display: grid;
        gap: 0.75rem;
        padding: 1rem;
        border-radius: 0.75rem;
        background: var(--card);
        box-shadow: 0 0 0 1px var(--border);
      }
      .line-meta {
        color: var(--muted-foreground);
        font-size: 0.8rem;
      }
      .cart-lines {
        margin: 0;
        padding: 0;
        list-style: none;
        display: grid;
        gap: 0.75rem;
      }
      .cart-line {
        display: grid;
        grid-template-columns: 4.5rem 1fr;
        gap: 0.75rem;
        padding-top: 0.75rem;
        border-top: 1px solid var(--border);
      }
      .cart-line[data-editing='true'] .mini {
        box-shadow:
          0 0 0 2px var(--background),
          0 0 0 4px var(--primary);
      }
      .mini {
        width: 4.5rem;
        box-sizing: border-box;
        align-self: start;
        border-radius: var(--boxel-border-radius-sm);
        background: var(--mini-bg);
        color: var(--mini-ink);
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        gap: var(--boxel-sp-6xs);
        padding: var(--boxel-sp-5xs);
        overflow: hidden;
        box-shadow: var(--shadow-md);
      }
      .mini-picto {
        display: flex;
        width: 2.125rem;
        min-height: 0;
      }
      .mini-picto :where(svg) {
        width: 100%;
        height: auto;
        display: block;
      }
      .mini-text {
        font-weight: 600;
        font-size: 0.5rem;
        letter-spacing: 0.06em;
        text-transform: uppercase;
        text-align: center;
        line-height: 1.15;
        overflow-wrap: break-word;
      }
      .mini-braille {
        font-size: 0.4375rem;
        line-height: 1;
        opacity: 0.85;
      }
      .line-body {
        display: grid;
        gap: 0.4rem;
        min-width: 0;
      }
      .line-top {
        display: flex;
        justify-content: space-between;
        gap: 0.5rem;
      }
      .line-title {
        font-size: 0.9rem;
        overflow-wrap: break-word;
      }
      .line-price {
        font-weight: 600;
        font-variant-numeric: tabular-nums;
      }
      .line-actions {
        display: flex;
        flex-wrap: wrap;
        gap: 0.25rem;
      }
      .p-set {
        background: var(--muted);
      }
      .p-set-inner {
        max-width: 80rem;
        margin: 0 auto;
        padding: 3rem 1.5rem 4rem;
        box-sizing: border-box;
        display: grid;
        gap: 1.5rem;
      }
      .p-set-head {
        display: grid;
        gap: 0.375rem;
      }
      .p-set-head h2 {
        margin: 0;
        font-family: var(--display);
        font-size: var(--boxel-font-size-xl);
        font-weight: 800;
      }
      .set-list {
        margin: 0;
        padding: 0;
        list-style: none;
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(15rem, 1fr));
        gap: 1.25rem;
      }
      .set-card {
        display: grid;
        gap: 1rem;
        padding: 1.25rem;
        border-radius: 1.25rem;
        background: var(--background);
      }
      .set-stage {
        display: flex;
        align-items: center;
        justify-content: center;
        height: 8rem;
      }
      .set-mini {
        /* the sign's own proportions, at most 6rem tall and never wider than the card */
        aspect-ratio: var(--mini-ratio);
        width: min(100%, calc(6rem * var(--mini-ratio)));
        height: auto;
        min-width: 4rem;
        align-self: center;
        padding: 0.5rem 0.75rem;
        border-radius: var(--boxel-border-radius);
      }
      .set-mini .mini-text {
        font-size: var(--boxel-font-size-sm);
        letter-spacing: 0.12em;
      }
      .set-mini .mini-picto {
        width: 2.75rem;
      }
      .set-foot {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 0.75rem;
      }
      .set-label {
        display: grid;
        font-weight: 600;
        min-width: 0;
      }
      .set-label small {
        font-weight: 400;
        color: var(--muted-foreground);
      }
      /* The shopper's product page: the Product board of the shop design. */
      .shop-page {
        --display: 'Bricolage Grotesque', 'Inter', system-ui, sans-serif;
        container-type: inline-size;
        min-height: 100%;
        background: var(--background);
        color: var(--foreground);
        font-family: 'Inter', var(--font-sans, system-ui), sans-serif;
      }
      .shop-promo {
        background: var(--foreground);
        color: var(--background);
        font-size: 0.8125rem;
        padding: 0.5625rem 1.5rem;
        text-align: center;
      }
      /* the product page's second row, starting at the header's logo edge */
      .crumb-bar {
        padding: var(--boxel-sp-xs) var(--boxel-sp-xl);
        border-bottom: 1px solid var(--border);
        font-size: var(--boxel-font-size-sm);
      }
      .crumb-up {
        color: var(--foreground);
      }
      @container (max-width: 56rem) {
        .crumb-bar {
          padding-inline: var(--boxel-sp);
        }
      }
      .product {
        max-width: 80rem;
        margin: 0 auto;
        padding: 1.75rem 1.5rem 4rem;
        display: grid;
        grid-template-columns: minmax(0, 1.15fr) minmax(0, 0.85fr);
        gap: 2.5rem;
        align-items: start;
        box-sizing: border-box;
      }
      .shop-page[data-narrow='true'] .product {
        grid-template-columns: minmax(0, 1fr);
      }
      .product-gone {
        grid-template-columns: minmax(0, 1fr);
        max-width: 48rem;
      }
      .gone-actions {
        display: flex;
        flex-wrap: wrap;
        justify-content: center;
        gap: var(--boxel-sp-xs);
      }
      .p-stage {
        position: sticky;
        top: 1rem;
        display: grid;
        gap: 0.875rem;
      }
      .p-wall {
        /* fits the viewport, so the sign stays in view while the options scroll */
        height: clamp(18rem, calc(100dvh - 12rem), 38.75rem);
        border-radius: 1.75rem;
        background: var(--muted);
        overflow: hidden;
      }
      .shop-page[data-narrow='true'] .p-stage {
        position: static;
      }
      .shop-page[data-narrow='true'] .p-wall {
        height: auto;
        aspect-ratio: 4 / 3;
      }
      .p-view {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        justify-content: space-between;
        gap: 0.625rem;
      }
      .p-shown {
        font-size: 0.875rem;
        color: var(--muted-foreground);
      }
      .p-trust {
        display: flex;
        flex-wrap: wrap;
        gap: 0.5rem;
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .p-trust li {
        display: inline-flex;
        align-items: center;
        gap: 0.5rem;
        padding: 0.5rem 0.875rem;
        border-radius: var(--boxel-border-radius-pill);
        background: var(--muted);
        font-size: 0.8125rem;
        font-weight: 600;
      }
      .p-tick {
        color: var(--info);
      }
      .p-more {
        border-top: 1px solid var(--border);
        padding-top: 0.625rem;
      }
      .p-more > summary {
        cursor: pointer;
        font-weight: 600;
        font-size: 0.875rem;
        padding: 0.375rem 0;
      }
      .p-buy {
        display: flex;
        flex-direction: column;
        gap: 1.375rem;
        min-width: 0;
      }
      .p-head {
        display: grid;
        gap: 0.625rem;
      }
      .p-eyebrow {
        font-size: 0.8125rem;
        font-weight: 600;
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--info);
      }
      .p-head h1 {
        font-family: var(--display);
        font-weight: 800;
        font-size: clamp(2.125rem, 4.4cqi, 3.25rem);
        line-height: 1;
        letter-spacing: -0.03em;
      }
      .p-sum {
        font-size: 1.0625rem;
        line-height: 1.5;
        color: var(--muted-foreground);
      }
      .p-price {
        display: flex;
        flex-wrap: wrap;
        align-items: baseline;
        gap: 0.625rem;
      }
      .p-price strong {
        font-family: var(--display);
        font-size: 1.875rem;
      }
      /* an estimate is a guide, not the price: the confirmed price takes the large style */
      .p-price strong.estimate {
        font-family: inherit;
        font-weight: 400;
        font-size: var(--boxel-font-size-sm);
        color: var(--muted-foreground);
      }
      /* one rhythm down a shopper's section: heading, controls, samples, links */
      .p-buy .group {
        gap: var(--boxel-sp-sm);
        padding: 0;
        border: 0;
      }
      .p-buy .logo-panel {
        padding-top: 0;
      }
      .p-buy .group h2 {
        font-family: var(--display);
        font-size: 1.125rem;
        letter-spacing: -0.01em;
        text-transform: none;
        color: var(--foreground);
      }
      .p-add {
        display: grid;
        gap: 0.625rem;
        padding: 1.125rem;
        border-radius: 1.25rem;
        background: var(--muted);
      }
      /* on a phone the buy box stays on screen while the options scroll past */
      .shop-page[data-narrow='true'] .p-add {
        position: sticky;
        bottom: env(safe-area-inset-bottom, 0px);
        z-index: 2;
        box-shadow: var(--shadow-md);
      }
      .p-add :where(.p-add-btn) {
        --pretui-button-h: 3.5rem;
      }
      /* the quiet second choice under the cart button: underlined at rest, so it reads as an action without a second big button */
      .p-add-alt {
        justify-self: center;
        text-decoration-line: underline;
      }
      .p-note {
        font-size: 0.8125rem;
        color: var(--muted-foreground);
      }
      /* the empty save message takes no row, and stays a live region */
      .p-note:empty {
        display: contents;
      }
      .draft-bar {
        margin-inline-start: auto;
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .draft-status {
        color: var(--destructive);
        /* same size as the Pret UI Button @size='s' label beside it */
        font-size: var(--boxel-font-size-xs);
      }
      .masthead {
        display: flex;
        align-items: center;
        flex-wrap: wrap;
        gap: 0.75rem;
        padding: 0.75rem 1rem 0.25rem;
      }
      .title h1 {
        font-size: 1.15rem;
        font-weight: 600;
        line-height: 1.2;
      }
      .title p {
        margin: 0.15rem 0 0;
        color: var(--muted-foreground);
        font-size: 0.8rem;
      }
      .tool {
        display: flex;
        align-items: center;
        gap: 0.4rem;
        white-space: nowrap;
      }
      /* the panes fill the viewport under the host bar, masthead and toolbar; the inspector scrolls, the preview stays */
      .work {
        height: var(--work-h, max(24rem, calc(100dvh - 16.5rem)));
      }
      /* stacked panes keep a viewport height too: the options scroll in their pane, so the preview stays in view */
      .ada-editor[data-narrow='true'] .work {
        /* not --work-h: here the editor grows with this pane, so measuring it runs away */
        height: max(30rem, calc(100dvh - 12rem));
      }
      .ada-editor[data-narrow='true'] .stage {
        min-height: 18rem;
      }
      /* its pane or wall sets the height; a min-height here overflowed it and cropped the sign */
      .stage {
        position: relative;
        height: 100%;
        min-height: 0;
        background:
          radial-gradient(
            120% 90% at 30% 20%,
            color-mix(in srgb, var(--background) 65%, transparent),
            transparent 60%
          ),
          var(--muted);
      }
      .stage-canvas {
        position: absolute;
        inset: 0;
        width: 100%;
        height: 100%;
        display: block;
      }
      .stage-error {
        position: absolute;
        top: 1rem;
        left: 1rem;
        right: 1rem;
      }
      /* relative: contains the visually hidden inputs inside, which otherwise escape the scroll and stretch the pane */
      .inspector {
        position: relative;
        height: 100%;
        overflow: auto;
        padding: 1rem;
        display: grid;
        gap: 1.25rem;
        align-content: start;
      }
      .group {
        display: grid;
        gap: 0.5rem;
      }
      .group h2 {
        font-size: 0.72rem;
        font-weight: 600;
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      .checks {
        position: relative;
        display: grid;
        gap: 1rem;
        padding: 1rem;
        align-content: start;
      }
      /* beside the main column (the scaffold stacks the aside at 48rem): bounded to the pane, with its own scroll and an edge fade as the cue */
      @container (min-width: 48.0625rem) {
        .checks {
          max-height: var(--work-h, max(24rem, calc(100dvh - 16.5rem)));
          overflow-y: auto;
          overscroll-behavior: contain;
          mask-image: linear-gradient(
            transparent,
            var(--foreground) 1rem,
            var(--foreground) calc(100% - 1rem),
            transparent
          );
        }
      }
      .checks:focus-visible {
        outline: 2px solid var(--ring);
        outline-offset: -2px;
      }
      .stats {
        display: grid;
        grid-template-columns: 1fr;
        gap: 0.75rem;
      }
      .group-head {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 0.5rem;
      }
      .hint,
      .about {
        font-size: 0.78rem;
        color: var(--muted-foreground);
      }
      .about {
        color: var(--foreground);
      }
      .code {
        min-height: 18rem;
        white-space: pre;
        overflow-x: auto;
        font-family: ui-monospace, 'SF Mono', Menlo, monospace;
        font-size: 0.75rem;
        line-height: 1.45;
      }
      .logo-panel {
        display: grid;
        gap: 0.6rem;
        padding-top: 0.25rem;
      }
      .logo-title {
        font-size: 0.85rem;
      }
      .logo-row {
        display: flex;
        flex-wrap: wrap;
        gap: 0.75rem;
        align-items: center;
      }
      .logo-row .logo-thumb {
        width: 5.5rem;
        flex: none;
      }
      .logo-thumb {
        aspect-ratio: 1;
        border-radius: 0.5rem;
        background: var(--muted);
        display: grid;
        place-items: center;
        padding: 0.5rem;
      }
      .logo-thumb :where(svg) {
        width: 100%;
        height: 100%;
      }
      .logo-controls {
        display: grid;
        gap: 0.4rem;
        /* the placement choice is the widest row: below the thumb when the panel is narrow */
        flex: 1 1 19rem;
        min-width: 0;
      }
      .logo-colors {
        display: flex;
        flex-wrap: wrap;
        gap: 0.35rem;
      }
      .brand-row {
        display: flex;
        align-items: flex-end;
        gap: 0.5rem;
        flex-wrap: wrap;
      }
      .brand-row > :first-child {
        flex: 1 1 12rem;
      }
      .brand-card {
        display: grid;
        grid-template-columns: minmax(4.5rem, 6.5rem) minmax(0, 1fr);
        gap: 0.75rem;
        padding: 0.75rem;
        border-radius: 0.6rem;
        background: var(--muted);
      }
      .brand-logo {
        aspect-ratio: 3 / 2;
        border-radius: 0.5rem;
        background: var(--card);
        display: grid;
        place-items: center;
        padding: 0.4rem;
        font-size: 0.72rem;
        color: var(--muted-foreground);
      }
      .brand-logo img {
        /* product color: customer logos are drawn for white, so the logo's backdrop stays white in dark mode */
        background: #ffffff;
        max-width: 100%;
        max-height: 100%;
        object-fit: contain;
      }
      .brand-meta {
        display: grid;
        gap: 0.35rem;
        align-content: start;
      }
      .brand-chips {
        display: flex;
        flex-wrap: wrap;
        gap: 0.3rem;
      }
      .brand-chip {
        font-variant-numeric: tabular-nums;
      }
      /* the brand's own code beside the filament it prints in; two codes can share a filament */
      /* dimmed from the chip's own ink, so it reads on the pressed (dark) chip too */
      .chip-code {
        opacity: 0.8;
      }
      /* wraps rather than widening the panel past a 320px viewport */
      .send-row {
        display: flex;
        flex-wrap: wrap;
        min-width: 0;
        align-items: center;
        gap: 0.5rem;
      }
      .versions {
        max-height: 16rem;
        overflow: auto;
      }
    </style>
  </template>
}

// A light rendition for lists and tiles: CSS and the cached braille only.
class SignFace extends Component<typeof AdaSign> {
  get values() {
    return signValues(this.args.model);
  }
  get lines() {
    return this.values.tactileText
      .split('\n')
      .map((l) => l.trim())
      .filter(Boolean);
  }
  get style() {
    let v = this.values;
    let ratio = Math.max(
      0.3,
      Math.min(3, v.widthMm / Math.max(v.minHeightMm, 1)),
    );
    return htmlSafe(
      `--face-bg: ${v.backingColor}; --face-ink: ${v.raisedColor}; --face-soft: ${v.inlayColor}; --face-ratio: ${ratio};`,
    );
  }
  get pictogram() {
    let p = this.values.pictogram
      ? pictogramById(this.values.pictogram)
      : undefined;
    return p ? pictogramMarkup(p.svg) : null;
  }
  <template>
    <div class='face' style={{this.style}}>
      {{#if this.pictogram}}
        <div class='face-picto' aria-hidden='true'>{{this.pictogram}}</div>
      {{/if}}
      <div class='face-text'>
        {{#each this.lines as |line|}}
          <span>{{line}}</span>
        {{/each}}
      </div>
      {{#if @model.brailleUnicode}}
        <div
          class='face-braille'
          aria-label='Braille'
        >{{@model.brailleUnicode}}</div>
      {{/if}}
      {{#if @model.visualText}}
        <div class='face-visual'>{{@model.visualText}}</div>
      {{/if}}
    </div>
    <style scoped>
      .face {
        container-type: inline-size;
        aspect-ratio: var(--face-ratio);
        max-width: 100%;
        max-height: 100%;
        margin: auto;
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        gap: 4cqw;
        padding: 6cqw;
        border-radius: 3cqw;
        background: var(--face-bg);
        color: var(--face-ink);
        /* product color: the sign face bevel is part of the sign preview, same in light and dark */
        box-shadow:
          inset 0 1px 0 color-mix(in srgb, white 12%, transparent),
          0 1px 2px color-mix(in srgb, black 18%, transparent);
        overflow: hidden;
      }
      .face-picto {
        width: 60%;
        flex: 0 1 auto;
        min-height: 0;
      }
      .face-picto :where(svg) {
        width: 100%;
        height: auto;
        display: block;
      }
      .face-text {
        display: grid;
        justify-items: center;
        font-family: Inter, 'Helvetica Neue', Arial, sans-serif;
        font-weight: 500;
        font-size: 9cqw;
        line-height: 1.4;
        letter-spacing: 0.12em;
        text-transform: uppercase;
        text-align: center;
      }
      .face-braille {
        font-size: 7cqw;
        letter-spacing: 0.1em;
        opacity: 0.9;
      }
      .face-visual {
        font-family: Inter, 'Helvetica Neue', Arial, sans-serif;
        font-size: 4.5cqw;
        color: var(--face-soft);
      }
    </style>
  </template>
}

class Embedded extends Component<typeof AdaSign> {
  <template>
    <article class='row'>
      <div class='thumb'><SignFace
          @model={{@model}}
          @fields={{@fields}}
          @set={{@set}}
          @fieldName={{@fieldName}}
        /></div>
      <div class='meta'>
        <h3>{{if @model.cardTitle @model.cardTitle 'ADA sign'}}</h3>
        <p>{{@model.widthMm}} mm wide{{if @model.pictogram ' · pictogram'}}</p>
        <span class='badge' data-ready={{if @model.adaReady 'true' 'false'}}>
          {{if @model.adaReady 'ADA checks pass' 'Not checked yet'}}
        </span>
      </div>
    </article>
    <style scoped>
      .row {
        display: grid;
        grid-template-columns: minmax(6rem, 9rem) 1fr;
        gap: 1rem;
        align-items: center;
        padding: 0.75rem;
      }
      .thumb {
        display: grid;
        aspect-ratio: 4 / 3;
      }
      .meta h3 {
        font-size: 1rem;
      }
      .meta p {
        margin: 0.2rem 0 0.5rem;
        color: var(--muted-foreground);
        font-size: 0.85rem;
      }
      .badge {
        display: inline-block;
        padding: 0.1rem 0.5rem;
        border-radius: var(--boxel-border-radius-pill);
        font-size: 0.75rem;
        background: var(--muted);
      }
      .badge[data-ready='true'] {
        background: color-mix(in oklab, var(--success) 18%, transparent);
        color: var(--success);
      }
    </style>
  </template>
}

class Fitted extends Component<typeof AdaSign> {
  <template>
    <div class='fit'>
      <div class='art'><SignFace
          @model={{@model}}
          @fields={{@fields}}
          @set={{@set}}
          @fieldName={{@fieldName}}
        /></div>
      <div class='label'>{{if
          @model.cardTitle
          @model.cardTitle
          'ADA sign'
        }}</div>
    </div>
    <style scoped>
      .fit {
        height: 100%;
        display: grid;
        grid-template-rows: minmax(0, 1fr) auto;
        gap: 0.4rem;
        padding: 0.5rem;
        background: var(--muted);
      }
      .art {
        min-height: 0;
        display: grid;
      }
      .label {
        font-size: 0.8rem;
        font-weight: 600;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      @container fitted-card (max-height: 80px) {
        .label {
          display: none;
        }
      }
      @container fitted-card (max-width: 120px) {
        .label {
          display: none;
        }
      }
    </style>
  </template>
}

// A product page's link preview: the style's name and what it's for.
class SignHead extends ShareHead {
  get style() {
    let m = this.args.model as any;
    return templateById(m?.sku || m?.template);
  }
  // the style card's own product name, so the tab title is right before the catalog loads
  get title() {
    let name = (this.args.model as any)?.productName || this.style?.label;
    return name ? `${name} · Tactile` : super.title;
  }
  get description() {
    let t = this.style;
    return t
      ? `${t.summary} Made to order, 3D-printed in your colors. Make it yours in a minute.`
      : super.description;
  }
}

// The product page: the sign and its designer. Staff list and edit styles on
// the back office's Products page, which shows each style's edit view.
class Isolated extends Component<typeof AdaSign> {
  // in the workspace the editor fills the stack item; the published shop scrolls as a document
  get owner() {
    return !isBrowserCopy(this.args.model, this.args.context);
  }
  get viewCard() {
    return (this.args as any).viewCard;
  }

  <template>
    {{#if this.owner}}
      <div class='ada-shell' {{FillHeight}}>
        <StylePage
          @model={{@model}}
          @fields={{@fields}}
          @set={{@set}}
          @fieldName={{@fieldName}}
          @context={{@context}}
          @viewCard={{this.viewCard}}
        />
      </div>
    {{else}}
      <StylePage
        @model={{@model}}
        @fields={{@fields}}
        @set={{@set}}
        @fieldName={{@fieldName}}
        @context={{@context}}
        @viewCard={{this.viewCard}}
      />
    {{/if}}
    <style scoped>
      .ada-shell {
        height: var(--editor-h, 100%);
      }
    </style>
  </template>
}

export class AdaSign extends CardDef {
  static displayName = 'ADA Sign';
  static icon = BrailleIcon;
  static prefersWideFormat = true;

  // Identity. A style is a catalog sign (a SKU): AdaSign/<sku>, edited
  // only as the master. A design is someone's own sign made from a style at
  // one revision; it has its own history and never changes the style.
  @field role = contains(StringField);
  // The product, for a style: what the shop lists and the Stripe desk prices
  // (ada/catalog.ts reads it). Sizes make the SKUs; changing them needs no code.
  @field productName = contains(StringField);
  @field productGroup = contains(StringField);
  @field summary = contains(TextAreaField);
  @field skuCode = contains(StringField);
  @field sizes = containsMany(SignSize);
  // a team order fills this starter-program setting with each pasted room name
  @field roomParam = contains(StringField);
  @field listOrder = contains(NumberField);
  // hidden from the shop, with every size; its Stripe Prices stay for past orders
  @field retired = contains(BooleanField);
  // 'plate' for a printed name or notice plate (no raised letters); empty for an ADA sign
  @field kind = contains(StringField);
  @field sku = contains(StringField);
  @field skuRevision = contains(NumberField);
  @field template = contains(StringField);
  @field tactileText = contains(TextAreaField);
  @field visualText = contains(StringField);
  @field pictogram = contains(StringField);
  @field widthMm = contains(NumberField);
  @field minHeightMm = contains(NumberField);
  @field capHeightMm = contains(NumberField);
  @field raisedDepthMm = contains(NumberField);
  @field plateThicknessMm = contains(NumberField);
  @field cornerRadiusMm = contains(NumberField);
  @field letterGapMm = contains(NumberField);
  @field lineSpacing = contains(NumberField);
  @field align = contains(StringField);
  @field border = contains(BooleanField);
  @field backingColor = contains(StringField);
  @field raisedColor = contains(StringField);
  @field inlayColor = contains(StringField);
  // The sign program (see ada/program.ts) and its slider values as JSON.
  // When set, the program decides the layout; the fields above are what it
  // last produced, kept for the light views.
  @field source = contains(TextAreaField);
  @field paramValues = contains(TextAreaField);
  // SliderLimits as JSON: slider ranges checked to stay ADA-ready, for one
  // program text
  @field sliderLimits = contains(TextAreaField);
  @field versions = containsMany(SignVersion);
  // The brand fetched from the customer's website (Firecrawl branding), as
  // JSON: name, website, logo URL, colors, fonts.
  @field brandKit = contains(TextAreaField);
  // The customer's logo, traced to one SVG path, and how it sits on the sign:
  // off, flush (inlaid) or raised; small, medium or large; in its own color
  // (the brand's secondary color by default).
  @field logoSvg = contains(TextAreaField);
  @field logoMode = contains(StringField);
  @field logoSize = contains(StringField);
  @field logoColor = contains(StringField);
  // written by the editor, read by the light views
  @field brailleUnicode = contains(StringField);
  @field adaReady = contains(BooleanField);

  // GPT 6 Luna, through OpenRouter with the key shared into this realm,
  // rewrites the sign's program from a plain request. The model, the prompt
  // and the token cap are fixed here; a caller supplies only the request and
  // the current program.
  @operation static designSign = {
    base: 'callApi',
    label: 'Redesign an ADA sign from a request, with GPT 6 Luna',
    params: { request: StringField, program: StringField },
    method: 'POST',
    url: 'https://openrouter.ai/api/v1/chat/completions',
    headers: {
      authorization: 'Bearer {{apiKey}}',
      'x-title': 'Tactile ADA sign maker',
    },
    json: {
      model: 'openai/gpt-6-luna',
      max_tokens: 8000,
      temperature: 0.3,
      messages: [
        { role: 'system', content: DESIGNER_PROMPT },
        { role: 'user', content: params('program') },
        { role: 'user', content: params('request') },
      ],
    },
  } satisfies OperationDeclaration;

  // Stripe Checkout for a visitor's download, on the Stripe key shared into
  // this realm. Stripe takes v1 parameters in the query string as well as a
  // form body; callApi sends JSON or nothing, so they go in the query.
  // Firecrawl reads a company's logo, name and colors from its website, on
  // the key shared into this realm. Only the address is the caller's; the
  // format and options are fixed here.
  @operation static fetchBrand = {
    base: 'callApi',
    label: 'Read a company’s logo, name and colors from its website',
    params: { url: StringField },
    method: 'POST',
    url: 'https://api.firecrawl.dev/v2/scrape',
    headers: { authorization: 'Bearer {{apiKey}}' },
    json: {
      url: params('url'),
      formats: ['branding'],
      onlyMainContent: false,
    },
  } satisfies OperationDeclaration;

  @operation static confirmCheckout = {
    base: 'callApi',
    label: 'Check whether a Stripe checkout for a cart of signs was paid',
    params: { sessionId: StringField },
    url: 'https://api.stripe.com/v1/checkout/sessions/{sessionId}',
    path: { sessionId: params('sessionId') },
    query: { 'expand[]': 'line_items' },
    headers: { authorization: 'Bearer {{apiKey}}' },
  } satisfies OperationDeclaration;

  @field cardTitle = contains(StringField, {
    computeVia: function (this: AdaSign) {
      let first = (this.tactileText ?? '')
        .split('\n')
        .map((l: string) => l.trim())
        .filter(Boolean)
        .join(' ');
      return first ? `${first} sign` : 'ADA sign';
    },
  });

  static isolated = Isolated;
  static edit = StyleEdit;
  static head = SignHead;
  static embedded = Embedded;
  static fitted = Fitted;
}
