import { CardDef, Component, contains, field } from '@cardstack/base/card-api';
import {
  operation,
  operations,
  params,
  OperationsError,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import StringField from '@cardstack/base/string';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { htmlSafe } from '@ember/template';
import { registerDestructor } from '@ember/destroyable';
import { realmURL } from '@cardstack/runtime-common';
import PencilRulerIcon from '@cardstack/boxel-icons/pencil-ruler';
import { Button } from '@cardstack/pretui/components/button';
import { ToggleGroup } from '@cardstack/pretui/components/toggle-group';
import { RadioCard } from '@cardstack/pretui/components/radio-card';
import { Switch } from '@cardstack/pretui/components/switch';
import { Checkbox } from '@cardstack/pretui/components/checkbox';
import { Field } from '@cardstack/pretui/components/field';
import { Input as TextInput } from '@cardstack/pretui/components/input';
import { NumberInput } from '@cardstack/pretui/components/number-input';
import { Accordion } from '@cardstack/pretui/components/accordion';
import { SegmentedControl } from '@cardstack/pretui/components/segmented-control';
import { PaletteGrid } from './ada/palette-grid';
import { MAX_LINES, WordLines } from './ada/word-lines';
import { buyAction } from './ada/buy-action';
import { PALETTES } from './ada/templates';
import { Slider } from '@cardstack/pretui/components/slider';
import { Select } from '@cardstack/pretui/components/select';
import { Callout } from '@cardstack/pretui/components/callout';
import { StepList } from '@cardstack/pretui/components/step-list';
import { IconButton } from '@cardstack/pretui/components/icon-button';
import BookmarkIcon from '@cardstack/boxel-icons/bookmark';
import { Affix } from '@cardstack/pretui/components/affix';
import { Alert } from '@cardstack/pretui/components/alert';
import { FileTrigger } from '@cardstack/pretui/components/file-trigger';
import { Chip } from '@cardstack/pretui/components/chip';
import { LoadFonts } from './ada/fonts';
import { DocumentScroll } from './ada/document-scroll';
import {
  signSvg,
  svgUri,
  logoInColor,
  myoArt,
  myoFit,
  largestCap,
  SHAPES,
  COLOURWAYS,
  LIGHT_INK,
  DARK_INK,
  LETTER_SIZES,
  SPACINGS,
  TOUCHES,
  MYO_OPTION_SHAPES,
} from './ada/sign-art';
import { estimatePrice, dollars } from './ada/pricing';
import { translateGrade2 } from './ada/braille';
import { signContrast, CONTRAST_MIN, logoInk } from './ada/rules';
import { LOGO_PLACES } from './ada/layout';
import { ShopHeader } from './ada/shop-header';
import { IdeaBar } from './ada/idea-bar';
import { isShopOwner } from './ada/owner';
import { ShareHead } from './ada/share-head';
import { pageHref, signHref, liveHref } from './ada/routes';
import { PageIntro } from './ada/page-intro';
import {
  NO_BRAND,
  brandPair,
  brandOptions,
  brands,
  brandPalette,
  colorName,
  syncBrands,
  type BrandKit,
} from './ada/brand-lookup';
import { BrandBox } from './ada/brand-offer';
import {
  cart,
  newLineId,
  buildHash,
  isPrerender,
  MOUNTINGS,
  saveDesignRecord,
  recordedRevision,
  openDesignByKey,
  type CartLine,
} from './ada/cart';
import {
  DesignSave,
  DesignSaveRow,
  DesignLeaveDialog,
} from './ada/design-save';
import { DesignQuote, PriceQuote } from './ada/price-quote';
import { APP_ROOT, importModule } from './ada/realm-root';

// the tracer pulls in three.js, so it loads only when a logo is chosen
let enginePromise: Promise<any> | undefined;
function loadEngine() {
  enginePromise ??= importModule(new URL('ada/engine', APP_ROOT).href);
  return enginePromise!;
}

// enough to catch a typo before asking; Resend refuses what this lets through
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
// Where it hangs sets a safe starting size.
const SAVED_KEYS = [
  'place',
  'shape',
  'size',
  'ownW',
  'ownH',
  'lines',
  'colour',
  'lastCalm',
  'ink',
  'marksRoom',
  'logoSvg',
  'logoPlace',
  'brandBg',
  'brandInk',
  'brandUse',
  'brandCustom',
  'brandLogo',
  'brandKit',
  'diameter',
  'pair',
  'sliderLeft',
  'sliderRight',
  'sliderName',
  'side',
  'sideBSame',
  'sideB',
  'arrow',
  'letterSize',
  'spacing',
  'touch',
  'frame',
  'align',
  'letterHeight',
];
const PLACES = [
  { value: 'door', label: 'Door', size: '8x4' },
  { value: 'wall', label: 'Wall', size: '10x4' },
  { value: 'desk', label: 'Desk', size: '8x4' },
  { value: 'hallway', label: 'Hallway', size: '10x4' },
  { value: 'lobby', label: 'Lobby', size: '8x8' },
];

const SIZES: Record<string, [number, number]> = {
  '8x4': [8, 4],
  '10x4': [10, 4],
  '8x8': [8, 8],
};
const sizeLabel = (w: number, h: number) => `${w} × ${h} in`;

// Round signs are sized by one number, the diameter.
const DIAMETERS = [
  { value: '6', label: '6 in' },
  { value: '8', label: '8 in' },
  { value: '10', label: '10 in' },
  { value: 'own', label: 'My own' },
];
const WORD_PAIRS: Record<string, [string, string]> = {
  inout: ['In', 'Out'],
  free: ['Free', 'In use'],
  open: ['Open', 'Closed'],
};
const PAIR_OPTIONS = [
  { value: 'inout', label: 'In / Out' },
  { value: 'free', label: 'Free / In use' },
  { value: 'open', label: 'Open / Closed' },
  { value: 'own', label: 'My own' },
];
const SIDES = [
  { value: 'a', label: 'Side A' },
  { value: 'b', label: 'Side B' },
];
const ARROWS = [
  { value: 'left', label: '← Left' },
  { value: 'right', label: 'Right →' },
  { value: 'none', label: 'None' },
];
// shortcut: slider and flag sizes are fixed until their geometry lands (CS-15249).
const SLIDER_SIZE: [number, number] = [9, 5];
const FLAG_SIZE: [number, number] = [10, 4];

// The sign pages' letter and finish choices (ada/sign-art.ts); each default keeps the guided result.
// Corners are the Shape step's square edge, rounded and pill.
const MORE_DEFAULTS = {
  letterSize: 'Auto',
  spacing: 'Standard',
  touch: 'none',
  frame: false,
  align: 'center',
  letterHeight: 0,
};
const ALIGN_OPTIONS = [
  { value: 'center', label: 'Centered' },
  { value: 'left', label: 'Left' },
];
// the plate shapes the Shape step offers; the slider and the flag are their own products, reached by link
const PLATE_SHAPES = ['square', 'rounded', 'pill', 'round'];
// Custom is the height dragged on the slider
const LETTER_OPTIONS = [
  { value: 'Auto', label: 'As big as fits' },
  ...Object.keys(LETTER_SIZES).map((k) => ({ value: k, label: k })),
  { value: 'Custom', label: 'Custom' },
];
const SPACING_OPTIONS = Object.keys(SPACINGS).map((k) => ({
  value: k,
  label: k,
}));

// the pair a new design starts in; older designs saved a colourway name (Forest…), which still opens
const FIRST_PAIR = 'dark-blue-ivory-white';

const ADA_MIN_CAP = 0.625;

// the steps sit under the bar on this page
const IDEA_LIMITED =
  'You’ve used up today’s 5 design requests. Try again tomorrow, or make the sign with the steps below.';

// What the designer may pick for "Design it for me". The page sends the
// allowed values with every ask and checks each answer against them again.
const IDEA_PROMPT = `You design one tactile office sign for a sign shop, from one sentence the customer writes. The next message lists the only values you may use for each choice, as JSON. Reply with ONE JSON object and nothing else, with these keys:
- "place": where it goes (one of place).
- "shape": the plate shape (one of shape). Use "round" only when the customer asks for a round or circle sign.
- "size": the plate size (one of size), for every shape but round.
- "diameter": for a round sign only (one of diameter).
- "lines": the words on the sign, an array of 1 or 2 short strings, at most 20 characters each. Use the customer's words for a room or space name; never add punctuation or emoji.
- "colour": the id of one color pair (one of colour). Match the colors the customer names; otherwise pick a calm, high-contrast pair.
- "touch": a finishing touch (one of touch). Use a band only when the customer asks for a band or stripe.
- "marksRoom": true when the sign names a room, door or space (it then gets raised letters and Braille), false for a decorative sign.
- "summary": one short friendly sentence to the customer saying what you made.
Never use a value that is not in the lists.`;

class MakeYourOwnPage extends Component<typeof MakeYourOwn> {
  shop = cart.load();
  @tracked place = 'door';
  @tracked shape = 'rounded';
  @tracked size = '8x4';
  @tracked ownW = 8;
  @tracked ownH = 4;
  @tracked lines: string[] = ['Wellness Room', ''];
  // a filament pair's id (PALETTES), or an older design's colourway name
  @tracked colour = FIRST_PAIR;
  // the last pair picked, for "Use … instead" when a brand's colors are hard to read
  @tracked lastCalm = FIRST_PAIR;
  @tracked ink: 'light' | 'dark' = 'light';
  @tracked marksRoom = true;
  @tracked logoSvg: string | null = null;
  @tracked logoName = '';
  @tracked logoBusy = false;
  @tracked logoError = '';
  // auto, above or beside the words
  @tracked logoPlace = 'auto';
  // the shopper's brand on this design: plate and letter colours, and whether its logo came from the kit
  @tracked brandBg: string | null = null;
  @tracked brandInk: string | null = null;
  // the brand's id, NO_BRAND, or '' before the shopper or the default chose
  @tracked brandUse = '';
  // own colors picked on a branded design: the logo stays
  @tracked brandCustom = false;
  @tracked brandLogo = false;
  // the kit as it was when the brand went on: editing the kit later never changes this design
  @tracked brandKit: string | null = null;
  @tracked addedTitle: string | null = null;
  @tracked braille = '';
  @tracked diameter = '8';
  @tracked pair = 'inout';
  @tracked sliderLeft = 'In';
  @tracked sliderRight = 'Out';
  @tracked sliderName = '';
  @tracked slidOut = false;
  @tracked side = 'a';
  @tracked sideBSame = true;
  @tracked sideB = '';
  @tracked arrow = 'right';
  @tracked letterSize = MORE_DEFAULTS.letterSize;
  @tracked spacing = MORE_DEFAULTS.spacing;
  @tracked touch = MORE_DEFAULTS.touch;
  @tracked frame = MORE_DEFAULTS.frame;
  @tracked align = MORE_DEFAULTS.align;
  // inches, used when letterSize is Custom
  @tracked letterHeight = MORE_DEFAULTS.letterHeight;
  // the steps a shopper closed; every step starts open
  @tracked closedSteps: string[] = [];

  // ---- "Design it for me": the designer picks this page's own choices ----
  @tracked ideaBusy = false;
  @tracked ideaDone = '';
  @tracked ideaError = '';
  @tracked ideaLimited = false;

  get ideaNeed() {
    let context = this.args.context as any;
    if (context?.canInvoke?.('designFromIdea', this.args.model) === false)
      return 'not-allowed';
    return context?.keyReadiness?.('designFromIdea', this.args.model);
  }
  get ideaOff() {
    let need = this.ideaNeed;
    return need !== undefined && need !== 'ready';
  }
  get ideaChoices() {
    return JSON.stringify({
      place: PLACES.map((p) => p.value),
      shape: PLATE_SHAPES,
      size: Object.keys(SIZES),
      diameter: DIAMETERS.filter((d) => d.value !== 'own').map((d) => d.value),
      colour: PALETTES.map((p) => ({ id: p.id, name: p.label })),
      touch: TOUCHES.map((t) => t.value),
    });
  }
  designFromIdea = async (text: string) => {
    let request = String(text ?? '').trim();
    if (!request || this.ideaBusy) return;
    this.ideaBusy = true;
    this.ideaDone = '';
    this.ideaError = '';
    this.ideaLimited = false;
    try {
      let bucket = operations(this.args.model) as unknown as Record<
        string,
        (p: Record<string, unknown>) => Promise<any>
      >;
      let answer = await bucket.designFromIdea({
        request,
        choices: this.ideaChoices,
      });
      let response = answer?.callApi ?? answer;
      if (!response || response.status < 200 || response.status >= 300) {
        throw new Error(
          response?.status === 429 || response?.status === 503
            ? 'Our designer is busy right now. Try again in a minute.'
            : 'Our designer couldn’t reach the studio. Try again in a moment.',
        );
      }
      let content = String(response.body?.choices?.[0]?.message?.content ?? '');
      let picked = readIdea(content);
      if (!picked)
        throw new Error(
          'Our designer didn’t come back with a sign. Try saying it a different way.',
        );
      this.applyIdea(picked);
      this.ideaDone = `${picked.summary || 'Here’s your sign.'} Change anything below.`;
    } catch (err: any) {
      // the per-person daily limit (policy) or the key's own cap
      this.ideaLimited =
        err instanceof OperationsError &&
        (err.code === 'rate-limited' || err.status === 429);
      this.ideaError = !(err instanceof OperationsError)
        ? String(err?.message ?? err)
        : this.ideaLimited
          ? IDEA_LIMITED
          : (err.detail ?? err.message);
    } finally {
      this.ideaBusy = false;
    }
  };
  // every value is checked against this page's own choices before it is used
  applyIdea(p: Record<string, any>) {
    if (PLACES.some((x) => x.value === p.place)) this.setPlace(p.place);
    // a priced design keeps its shape and size; the idea changes the rest
    if (!this.sizeLocked) {
      if (PLATE_SHAPES.includes(p.shape)) this.setShape(p.shape);
      if (this.shape === 'round') {
        if (
          DIAMETERS.some(
            (d) => d.value === String(p.diameter) && d.value !== 'own',
          )
        )
          this.setDiameter(String(p.diameter));
      } else if (SIZES[p.size]) {
        this.setSize(p.size);
      }
    }
    if (Array.isArray(p.lines)) {
      let lines = p.lines
        .map((l: unknown) =>
          String(l ?? '')
            .trim()
            .slice(0, 40),
        )
        .filter(Boolean)
        .slice(0, MAX_LINES);
      if (lines.length)
        this.setLines(lines.length < 2 ? [...lines, ''] : lines);
    }
    if (PALETTES.some((x) => x.id === p.colour)) this.pickPalette(p.colour);
    if (TOUCHES.some((t) => t.value === p.touch)) this.touch = p.touch;
    if (typeof p.marksRoom === 'boolean') this.setMarksRoom(p.marksRoom);
  }
  private brailleFor = '';

  // A saved design is the page's own choices, kept in this browser beside the
  // style editor's designs (same index), and reopened from ?design=.
  designId = '';
  save = new DesignSave(
    () => this.fingerprint,
    (asNew) => this.writeDesign(asNew),
  );
  // every size here is made to order: staff price each design before it can go in the cart
  quote = new DesignQuote(
    // before the first request the design has no id yet: the line still carries its size for the estimate
    () => (this.empty ? null : this.buildLine()),
    () => {
      if (this.blocked || this.owner) return null;
      this.designId ||= `d-${Date.now().toString(36)}`;
      this.stayOnDesign();
      return this.buildLine();
    },
    () => [
      { rev: 'v1', note: 'Price requested', at: new Date().toISOString() },
    ],
    () => this.save.save(),
    () => this.priceEmail,
  );
  // where we email the shopper about the price: prefilled from their cart (the
  // signed-in account's cart when there is one), required to ask
  @tracked priceEmail = '';
  @tracked priceEmailError = '';
  setPriceEmail = (value: string) => {
    this.priceEmail = value;
    if (this.priceEmailError && EMAIL_RE.test(value.trim()))
      this.priceEmailError = '';
  };
  // the ask, from the buy box or the phone bar: refused, with the field focused, until the email looks right
  askPrice = () => {
    if (!EMAIL_RE.test(this.priceEmail.trim())) {
      this.priceEmailError = this.priceEmail.trim()
        ? 'Enter an email like name@example.com.'
        : 'Enter your email so we can tell you the price.';
      let input =
        globalThis.document?.querySelector<HTMLInputElement>(
          '[data-price-email]',
        );
      input?.scrollIntoView({ block: 'center' });
      input?.focus({ preventScroll: true });
      return;
    }
    this.priceEmailError = '';
    return this.quote.ask();
  };
  constructor(owner: any, args: any) {
    super(owner, args);
    try {
      let params = new URL(globalThis.location.href).searchParams;
      let id = params.get('design');
      let draft =
        !id && !isPrerender()
          ? JSON.parse(
              globalThis.localStorage?.getItem(this.draftKey) ?? 'null',
            )
          : null;
      // back on the page with no design in the address and no newer draft: the design a price was asked for
      let asked =
        !id && !draft && !isPrerender()
          ? globalThis.localStorage?.getItem(this.askedKey)
          : null;
      if (asked) id = asked;
      let saved =
        id &&
        JSON.parse(
          globalThis.localStorage?.getItem(`tactile:design:${id}`) ?? 'null',
        );
      // a cart line's Edit also carries ?line=: the line keeps the design's state, so it reopens on any browser
      let line = cart.load().lines.find((l) => l.id === params.get('line'));
      // the cart's Edit opens the line as it is in the cart; otherwise this browser's copy of the design
      let fromLine = line?.sku === 'make-your-own' && line.designId === id;
      let state = fromLine
        ? JSON.parse(line!.paramValues || '{}')
        : saved?.sku === 'make-your-own'
          ? saved.state
          : null;
      if (id && state) {
        this.designId = id;
        for (let k of SAVED_KEYS) if (k in state) (this as any)[k] = state[k];
        if (saved?.sku === 'make-your-own' || fromLine)
          this.save.savedHash = this.fingerprint;
        // a draft kept before its drawing was: add the drawing now
        if (saved?.sku === 'make-your-own' && !saved.picture)
          Promise.resolve().then(() => this.addPicture(id));
        if (asked) this.nameInAddress();
      } else if (draft) {
        // no design in the address: the unsaved one from before a reload
        for (let k of SAVED_KEYS) if (k in draft) (this as any)[k] = draft[k];
      }
      if (line?.sku === 'make-your-own') this.cartLineId = line.id;
      // the link in a price email carries the design's key: on a device with no copy of it, the shop's record opens it
      let key = params.get('key') ?? '';
      let rec = params.get('rec') ?? '';
      if (id && !state && key && !isPrerender())
        this.openFromEmail(id, rec, key);
    } catch {
      // nothing saved here: start fresh
    }
    this.save.watch(this);
    globalThis.addEventListener?.('pagehide', this.keepDraft);
    registerDestructor(this, () => {
      globalThis.removeEventListener?.('pagehide', this.keepDraft);
      // an in-app move away keeps it too, so coming back to this page finds it
      this.keepDraft();
    });
    // a design priced before, asked about on another device: read its price now, not only while waiting
    if (!isPrerender()) Promise.resolve().then(() => this.quote.check());
    if (!this.owner && !isPrerender()) {
      cart
        .ready()
        .then(() => {
          if (!this.priceEmail) this.priceEmail = cart.email;
        })
        .catch(() => {
          // no account cart: the shopper types the email
        });
    }
    if (!this.owner) {
      // after this render: the page has already read the colours it would change
      Promise.resolve().then(this.autoBrand);
      syncBrands().then(this.autoBrand);
    }
  }

  // A design opened from its price email: the shop's record at the address the link carries,
  // shown as it was saved and kept in this browser from then on. A key that
  // finds nothing shows nothing of any design.
  @tracked opening = false;
  @tracked linkRefused = false;
  private async openFromEmail(id: string, rec: string, key: string) {
    this.opening = true;
    try {
      let found = await openDesignByKey(id, rec, key);
      let state = found ? JSON.parse(found.paramValues || 'null') : null;
      if (this.isDestroying || this.isDestroyed) return;
      if (!state || typeof state !== 'object') {
        this.linkRefused = true;
        return;
      }
      this.designId = id;
      for (let k of SAVED_KEYS) if (k in state) (this as any)[k] = state[k];
      this.save.savedHash = this.fingerprint;
      if (!this.priceEmail && found!.contactEmail)
        this.priceEmail = found!.contactEmail;
      this.stayOnDesign();
      void this.quote.check();
    } catch {
      if (!this.isDestroying && !this.isDestroyed) this.linkRefused = true;
    } finally {
      if (!this.isDestroying && !this.isDestroyed) this.opening = false;
    }
  }

  // ---- the shopper's brand ----
  // the brand this design wears, as it was when it went on
  get brand(): BrandKit | null {
    try {
      return this.brandKit ? JSON.parse(this.brandKit) : null;
    } catch {
      return null;
    }
  }
  get branded() {
    return Boolean(this.brandUse && this.brandUse !== NO_BRAND && this.brand);
  }
  get brandChoices() {
    return brandOptions(this.brand);
  }
  get brandChoice() {
    return this.branded ? this.brand!.id! : NO_BRAND;
  }
  get lettering() {
    if (!this.branded || this.brandCustom || !this.brandBg || !this.brandInk)
      return null;
    let s = brandPalette(this.brand!.colors ?? {}, this.brand!.picked);
    return {
      plate: this.brandBg,
      letters: this.brandInk,
      name: colorName(this.brandInk),
      passes: s.passes,
      brandHex: s.brandHex,
      plateName: colorName(this.brandBg),
      matches: s.matches,
    };
  }
  get brandKitHref() {
    return pageHref(this.realm, 'brand');
  }
  // the BrandBox's logo switch: this sign only
  get brandHasLogo() {
    return Boolean(this.logoSvg || (this.branded && this.brand!.logoSvg));
  }
  get logoOn() {
    return Boolean(this.logoSvg);
  }
  // off takes the logo off; on puts the brand's logo back
  setBrandLogo = (on: boolean) => {
    if (!on) return this.clearLogo();
    if (!this.logoSvg && this.branded && this.brand!.logoSvg) {
      this.logoSvg = this.brand!.logoSvg;
      this.brandLogo = true;
    }
  };
  // Puts a brand on this design: its colors, and its logo when the design has
  // none of its own. Never writes anything back into the brand.
  private applyBrand(kit: BrandKit) {
    let s = brandPalette(kit.colors ?? {}, kit.picked);
    // the pair we print that is closest to the brand
    let pair = brandPair(kit.colors ?? {}, kit.picked);
    this.brandBg = pair?.backingColor ?? s.backingColor;
    this.brandInk = pair?.raisedColor ?? s.raisedColor;
    if (kit.logoSvg && (!this.logoSvg || this.brandLogo)) {
      this.logoSvg = kit.logoSvg;
      this.brandLogo = true;
    } else if (!kit.logoSvg && this.brandLogo) {
      this.logoSvg = null;
      this.brandLogo = false;
    }
    this.brandKit = JSON.stringify(kit);
    this.brandUse = kit.id ?? '';
    this.brandCustom = false;
  }
  pickBrand = (value: string) => {
    if (value !== NO_BRAND) {
      let kit =
        brands.byId(value) ?? (this.brand?.id === value ? this.brand : null);
      if (kit) this.applyBrand(kit);
      return;
    }
    // the page's own colors, and no logo if the brand brought it
    this.brandBg = null;
    this.brandInk = null;
    if (this.brandLogo) this.logoSvg = null;
    this.brandLogo = false;
    this.brandKit = null;
    this.brandCustom = false;
    this.brandUse = NO_BRAND;
  };
  // a new design starts in the brand ticked "Use on new signs", if any
  autoBrand = () => {
    if (this.isDestroying || this.isDestroyed || this.owner) return;
    let kit = brands.useOnNew;
    if (kit && !this.brandUse && !this.designId) this.applyBrand(kit);
  };
  @tracked adding = false;
  @tracked updating = false;
  // the cart line this design was last added as
  @tracked cartLineId = '';
  get hash() {
    let [w, h] = this.dims;
    // the letter and finish choices join the hash only when changed, so earlier designs and cart lines keep theirs
    return buildHash([
      this.words,
      w,
      h,
      this.shape,
      this.colourway.bg,
      this.inkColour,
      this.marksRoom,
      this.logoSvg,
      this.logoPlace,
      ...(this.moreKey ? [this.moreKey] : []),
    ]);
  }
  // Where it hangs changes nothing production makes, so it stays out of the
  // build hash (cart lines and design records key on it) and is compared beside it.
  get fingerprint() {
    return `${this.hash}|${this.place}`;
  }
  get cartLine() {
    return this.cartLineId
      ? this.shop.lines.find((l) => l.id === this.cartLineId)
      : undefined;
  }
  // a cart line is a frozen copy: it changes only when the shopper presses "Update the cart line"
  get cartChanged() {
    let line = this.cartLine;
    if (!line) return false;
    let place: unknown;
    try {
      place = JSON.parse(line.paramValues || '{}').place;
    } catch {
      // unreadable: compare the build only
    }
    return (
      line.buildHash !== this.hash ||
      (place !== undefined && place !== this.place)
    );
  }
  get showAdded() {
    return !!this.addedTitle && !this.cartChanged;
  }
  // what Save writes: this browser's copy, and a back-office record for a shopper
  private async writeDesign(asNew: boolean) {
    let previousId = this.designId;
    // a new design id leaves the earlier design and its record untouched
    if (asNew) this.designId = '';
    this.designId ||= `d-${Date.now().toString(36)}`;
    let at = new Date().toISOString();
    try {
      this.keepHere(at);
      globalThis.localStorage?.removeItem(this.draftKey);
      // the owner previews: a back-office record is only written for shoppers
      if (!this.owner)
        await saveDesignRecord(this.buildLine(), [
          { rev: 'v1', note: 'Saved', at },
        ]);
    } catch (e) {
      if (asNew) this.designId = previousId;
      throw e;
    }
  }
  // A design in the cart is saved: this browser's copy follows it, so the
  // cart's Edit and Your designs open the same sign, and leaving asks nothing.
  private keptWithCart() {
    this.keepHere(new Date().toISOString());
    this.save.savedHash = this.fingerprint;
    // saved now: this drops the draft
    this.keepDraft();
  }
  private addPicture(id: string) {
    try {
      let key = `tactile:design:${id}`;
      let doc = JSON.parse(globalThis.localStorage?.getItem(key) ?? 'null');
      if (doc)
        globalThis.localStorage?.setItem(
          key,
          JSON.stringify({ ...doc, picture: this.preview }),
        );
    } catch {
      // storage full or unavailable: My account shows no picture for it
    }
  }
  // An unsaved design outlives a reload: one draft per shop in this browser,
  // dropped once the design is saved, goes in the cart, or is named in the address.
  get draftKey() {
    return `tactile:make-draft:${this.realm}`;
  }
  keepDraft = () => {
    try {
      let named = new URL(globalThis.location.href).searchParams.has('design');
      if (this.empty || this.save.isSaved || named)
        globalThis.localStorage?.removeItem(this.draftKey);
      else
        globalThis.localStorage?.setItem(
          this.draftKey,
          JSON.stringify(
            Object.fromEntries(SAVED_KEYS.map((k) => [k, (this as any)[k]])),
          ),
        );
    } catch {
      // storage full or blocked: the design isn't kept past a reload
    }
  };
  // this browser's copy of the design, which ?design= reopens
  private keepHere(at: string) {
    let state = Object.fromEntries(
      SAVED_KEYS.map((k) => [k, (this as any)[k]]),
    );
    // the drawing goes with it, so My account shows the draft without redrawing it
    globalThis.localStorage?.setItem(
      `tactile:design:${this.designId}`,
      JSON.stringify({
        sku: 'make-your-own',
        designId: this.designId,
        title: this.title,
        state,
        picture: this.preview,
      }),
    );
    let index = JSON.parse(
      globalThis.localStorage?.getItem('tactile:designs') ?? '[]',
    ).filter((d: any) => d?.id !== this.designId);
    index.unshift({
      id: this.designId,
      sku: 'make-your-own',
      title: `${this.title} sign`,
      at,
    });
    globalThis.localStorage?.setItem(
      'tactile:designs',
      JSON.stringify(index.slice(0, 40)),
    );
  }
  // Once a price is asked for, the address names the design, so a reload or
  // coming back to this tab shows the same design and its price, not a new one.
  private stayOnDesign() {
    try {
      this.keepHere(new Date().toISOString());
      // coming back to this page without the address reopens it too, until the shopper starts another
      globalThis.localStorage?.setItem(this.askedKey, this.designId);
      this.nameInAddress();
    } catch {
      // storage or history unavailable: the request is still sent
    }
  }
  private nameInAddress() {
    let url = new URL(globalThis.location.href);
    url.searchParams.set('design', this.designId);
    globalThis.history?.replaceState(globalThis.history.state, '', url.href);
  }
  get askedKey() {
    return `tactile:make-asked:${this.realm}`;
  }
  get teamHref() {
    return pageHref(this.realm, 'team');
  }

  // the shop owner (may edit this card) sees the owner view, never a shopper's cart
  get owner() {
    return isShopOwner(this.args.model, this.args.context);
  }
  get realm(): string {
    return (this.args.model as any)[realmURL]?.href ?? APP_ROOT;
  }

  places = PLACES.map(({ value, label }) => ({ value, label }));
  shapes = SHAPES.filter((x) => PLATE_SHAPES.includes(x.value)).map(
    ({ value, title }) => ({ value, title }),
  );
  sizeOptions = [
    ...Object.keys(SIZES).map((k) => ({
      value: k,
      label: sizeLabel(...SIZES[k]),
    })),
    { value: 'own', label: 'Custom' },
  ];

  diameters = DIAMETERS;
  pairOptions = PAIR_OPTIONS;
  sides = SIDES;
  arrows = ARROWS;

  get isRound() {
    return this.shape === 'round';
  }
  get isSlider() {
    return this.shape === 'slider';
  }
  get isFlag() {
    return this.shape === 'flag';
  }
  get hasSizePicker() {
    return !this.isRound && !this.isSlider && !this.isFlag;
  }
  get dims(): [number, number] {
    if (this.isRound) {
      let d = this.diameter === 'own' ? this.ownW || 1 : Number(this.diameter);
      return [d, d];
    }
    if (this.isSlider) return SLIDER_SIZE;
    if (this.isFlag) return FLAG_SIZE;
    return this.size === 'own'
      ? [this.ownW || 1, this.ownH || 1]
      : SIZES[this.size];
  }
  get words() {
    return this.lines.map((l) => l.trim()).filter(Boolean);
  }
  get empty() {
    return this.words.length === 0;
  }
  // the pair on the sign: the brand's closest pair, the pair picked, or an older design's colourway
  get signPair() {
    if (this.brandBg && !this.brandCustom)
      return (
        PALETTES.find(
          (p) =>
            p.backingColor === this.brandBg && p.raisedColor === this.brandInk,
        ) ?? null
      );
    return PALETTES.find((p) => p.id === this.colour) ?? null;
  }
  get colourway() {
    if (this.brandBg && !this.brandCustom)
      return {
        name:
          this.signPair?.label ?? `${this.brand?.name ?? 'Your brand'} colors`,
        bg: this.brandBg,
        ink: this.ink,
      };
    let pair = this.signPair;
    if (pair) return { name: pair.label, bg: pair.backingColor, ink: this.ink };
    let way = COLOURWAYS.find((c) => c.name === this.colour) ?? COLOURWAYS[3];
    return { name: way.name, bg: way.bg, ink: way.ink };
  }
  get inkColour() {
    if (this.brandInk && !this.brandCustom) return this.brandInk;
    if (this.signPair) return this.signPair.raisedColor;
    return this.ink === 'light' ? LIGHT_INK : DARK_INK;
  }
  get title() {
    return this.words.join(' ');
  }

  // ---- checks, in plain words ----
  // the letter size the words fit at, with room kept for the logo
  fitAt(w: number, h: number): ReturnType<typeof myoFit> {
    return myoFit(
      this.words,
      w,
      h,
      this.marksRoom,
      this.marksRoom ? ADA_MIN_CAP : 0.3,
      this.logoSvg,
      this.logoPlace,
      this.hasMore ? this : {},
    );
  }
  // ---- letters and finish (flat plates only) ----
  get hasMore() {
    return MYO_OPTION_SHAPES.includes(this.shape);
  }
  // the changed letter and finish choices, as one hash part ('' while all are the defaults)
  get moreKey() {
    if (!this.hasMore) return '';
    let now = {
      letterSize: this.letterSize,
      spacing: this.spacing,
      touch: this.touch,
      frame: this.frame,
      align: this.align,
      letterHeight: this.letterSize === 'Custom' ? this.letterHeight : 0,
    };
    return Object.entries(now).some(([k, v]) => v !== (MORE_DEFAULTS as any)[k])
      ? JSON.stringify(now)
      : '';
  }
  letterOptions = LETTER_OPTIONS;
  spacingOptions = SPACING_OPTIONS;
  touchOptions = TOUCHES;
  setLetterSize = (v: string | undefined) => {
    if (!v) return;
    // Custom starts from the height on screen
    if (v === 'Custom' && !this.letterHeight)
      this.letterHeight = Math.max(
        this.heightMin,
        Math.round(this.cap * 8) / 8,
      );
    this.letterSize = v;
  };
  setSpacing = (v: string | undefined) => v && (this.spacing = v);
  setTouch = (v: string | undefined) => v && (this.touch = v);
  setFrame = (v: boolean) => (this.frame = v);
  alignOptions = ALIGN_OPTIONS;
  setAlign = (v: string) => (this.align = v);
  letLettersFit = () => (this.letterSize = 'Auto');
  // dragging the height makes it Custom; the checks run on every step
  setLetterHeight = (v: number) => {
    this.letterHeight = Math.round(v * 1000) / 1000;
    this.letterSize = 'Custom';
  };
  // eighths of an inch, from ADA's 5/8 (3/8 on a decorative sign)
  get heightMin() {
    return this.marksRoom ? ADA_MIN_CAP : 0.375;
  }
  // a chosen letter size the words don't fit at, on this size with these options
  get letterTooBig() {
    let [w, h] = this.dims;
    return (
      this.hasMore &&
      !this.empty &&
      (this.letterSize in LETTER_SIZES || this.letterSize === 'Custom') &&
      !this.fitAt(w, h).fits
    );
  }
  get letterTitle() {
    let [w, h] = this.dims;
    return `${this.letterSize === 'Custom' ? `${this.letterHeight} in` : this.letterSize} letters don’t fit on ${sizeLabel(w, h)}`;
  }
  get fitsAll() {
    return this.fits && !this.letterTooBig;
  }
  // what the options add to the picture, for its description
  get moreDescription() {
    if (!this.hasMore) return '';
    let touch = TOUCHES.find(
      (t) => t.value === this.touch && t.value !== 'none',
    );
    return [
      this.frame ? ', with a raised frame' : '',
      touch ? `, ${touch.label.toLowerCase()}` : '',
    ].join('');
  }
  get cap() {
    let [w, h] = this.dims;
    return this.fitAt(w, h).cap;
  }
  // the words would fit without the logo; it is the logo that leaves no room
  get logoCrowds() {
    let [w, h] = this.dims;
    return (
      !this.fits &&
      largestCap(this.words, w, h, this.marksRoom) >=
        (this.marksRoom ? ADA_MIN_CAP : 0.3)
    );
  }
  logoPlaces = LOGO_PLACES;
  setLogoPlace = (place: string | undefined) =>
    place && (this.logoPlace = place);
  get fits() {
    return this.cap >= (this.marksRoom ? ADA_MIN_CAP : 0.3);
  }
  get contrastOk() {
    return signContrast(this.colourway.bg, this.inkColour) >= CONTRAST_MIN;
  }
  get biggerSize() {
    if (this.sizeLocked) return undefined;
    return Object.keys(SIZES).find((k) => {
      let [w, h] = SIZES[k];
      let fit = this.fitAt(w, h);
      return fit.fits && fit.cap >= ADA_MIN_CAP;
    });
  }
  // what splitting does now: one line becomes two, two lines become three
  get splitLabel() {
    return this.words.length < 2
      ? 'Split into two lines'
      : `Split into ${this.words.length + 1} lines`;
  }
  get fitAdvice() {
    return `The letters would drop below 5/8 inch. Shorten the longest line${this.biggerSize ? ', or use a bigger size' : ''}.`;
  }
  get canSplit() {
    return (
      this.lines.length < MAX_LINES && this.words.some((l) => l.includes(' '))
    );
  }
  // The price row exists only once there is something to say in it: a price
  // being confirmed, or a confirmed one to buy at. Before that the page shows
  // the ask button alone. The owner always sees their preview link.
  // ---- the buy box ----
  get buySteps() {
    return [
      { label: 'Ask for the price' },
      { label: 'We confirm it' },
      { label: 'Add to cart' },
    ];
  }
  get buyStep() {
    return this.quote.price ? 2 : this.waiting ? 1 : 0;
  }
  get showSteps() {
    return !this.owner && !this.empty && !this.blocked;
  }
  // the one main action, by step
  get mainCta(): {
    label: string;
    action: () => unknown;
    href?: string;
    disabled?: boolean;
    busy?: boolean;
  } {
    let noop = () => undefined;
    switch (this.nextBuy) {
      case 'preview':
        return {
          label: 'Preview · add to cart on the live shop',
          action: noop,
          href: this.liveMake,
        };
      case 'type':
        return { label: 'Type your words first', action: noop, disabled: true };
      case 'fix':
        return { label: this.fixLabel, action: noop, disabled: true };
      case 'update':
        return {
          label: this.updating ? 'Updating…' : 'Update the cart line',
          action: this.updateCartLine,
          disabled: this.adding,
          busy: this.updating,
        };
      case 'view':
        return { label: 'In your cart · View cart', action: this.openCart };
      case 'add':
        return {
          label: this.adding ? 'Adding…' : `Add to cart · ${this.price}`,
          action: this.addToCart,
          disabled: this.adding,
          busy: this.adding,
        };
      case 'wait':
        return { label: 'Waiting for our price', action: noop, disabled: true };
      default:
        // asking mid-design would price the old revision
        if (this.ideaBusy)
          return {
            label: 'Designing… then ask for the price',
            action: noop,
            disabled: true,
          };
        return { label: 'Ask us to confirm the price', action: this.askPrice };
    }
  }
  // what the buy box offers now (ada/buy-action.ts)
  get nextBuy() {
    return buyAction({
      owner: this.owner,
      empty: this.empty,
      blocked: this.blocked,
      priced: Boolean(this.quote.price),
      waiting: this.waiting,
      inCart: Boolean(this.cartLine),
      changed: this.cartChanged,
    });
  }
  // a changed design already in the cart can also go in as a new line
  get secondCta() {
    return (
      !this.owner &&
      !this.blocked &&
      Boolean(this.quote.price) &&
      this.cartChanged
    );
  }
  // what a changed or failed price request needs
  get quoteNote() {
    if (this.owner || this.blocked) return '';
    if (this.quote.state === 'failed')
      return `We couldn’t ask for the price. ${this.quote.error} Try again.`;
    if (this.quote.state === 'changed')
      return 'You changed this design after asking. Ask again to price this version.';
    return '';
  }
  // Save sits beside the main button as a bookmark: its name says what it does now
  get saveLabel() {
    if (this.save.saving) return 'Saving…';
    if (this.save.isSaved) return 'Saved to my designs';
    if (this.save.unsaved) return 'Save changes';
    return 'Save to my designs';
  }
  saveDesign = () => {
    if (!this.save.isSaved) this.save.save();
  };
  get dockNote() {
    if (this.empty) return '';
    if (this.blocked) return this.phoneStatus;
    return this.quote.price
      ? 'Our price · step 3 of 3'
      : this.waiting
        ? 'Step 2 of 3 · within a day'
        : 'Estimate · step 1 of 3';
  }

  // the ask is the main action now: the email field shows above it
  get askingPrice() {
    return this.nextBuy === 'ask';
  }
  // nothing asked yet: asking is the main action
  get quoteNone() {
    return !this.owner && !this.blocked && this.quote.state === 'none';
  }
  get fixLabel() {
    let n = this.issues.length;
    return this.empty
      ? 'Type your words first'
      : n > 1
        ? `Fix ${n} things first`
        : 'Fix 1 thing first';
  }
  // a price was asked for and isn't set yet: the buy button says so
  get waiting() {
    return this.quote.state === 'requested';
  }
  get blocked() {
    return (
      this.empty ||
      this.letterTooBig ||
      (this.marksRoom && (!this.fits || !this.contrastOk))
    );
  }

  // ---- the picture ----
  get preview() {
    let [w, h] = this.dims;
    if (this.marksRoom && this.title !== this.brailleFor)
      this.loadBraille(this.title);
    let art = myoArt(this as any, {
      w,
      h,
      // product color: placeholder sign drawn into the SVG preview, same in light and dark
      bg: this.empty ? '#E9EAEE' : this.colourway.bg,
      ink: this.empty ? '#8A8F99' : this.inkColour,
      lines: this.empty ? ['Your words go here'] : this.words,
      braille: this.empty ? undefined : this.braille,
      logo: this.logoSvg,
      logoColor: this.logoColor,
    });
    return svgUri(signSvg(art));
  }
  get previewLabel() {
    let [w, h] = this.dims;
    if (this.empty) return `Preview: a blank ${sizeLabel(w, h)} sign`;
    return `Preview: a ${this.shape} ${this.colourway.name.toLowerCase()} sign reading ${this.title}${this.marksRoom ? ' with Braille below' : ''}${this.moreDescription}, ${w} by ${h} inches`;
  }
  // ---- slider and flag pictures (drawn in HTML until their print files exist) ----
  get plateStyle() {
    return htmlSafe(
      `--plate-bg: ${this.colourway.bg}; --plate-ink: ${this.inkColour}`,
    );
  }
  get sliderLabel() {
    let shown = this.slidOut ? this.sliderRight : this.sliderLeft;
    let hidden = this.slidOut ? this.sliderLeft : this.sliderRight;
    let name = this.sliderName.trim();
    return `Preview: a ${this.colourway.name.toLowerCase()} sign${name ? ` reading ${name}` : ''}, with a slider showing ${shown || 'nothing'} and covering ${hidden || 'nothing'}`;
  }
  get flagWords() {
    let words =
      this.side === 'b' && !this.sideBSame ? this.sideB.trim() : this.title;
    return words || 'Your words go here';
  }
  get flagArrow() {
    let a =
      this.side === 'b' && this.sideBSame
        ? (
            { left: 'right', right: 'left', none: 'none' } as Record<
              string,
              string
            >
          )[this.arrow]
        : this.arrow;
    return a === 'left' ? '←' : a === 'right' ? '→' : '';
  }
  get flagArrowFirst() {
    return this.flagArrow === '←';
  }
  get flagLabel() {
    let dir =
      this.flagArrow === '←'
        ? ' with an arrow pointing left'
        : this.flagArrow === '→'
          ? ' with an arrow pointing right'
          : '';
    return `Preview: side ${this.side.toUpperCase()} of a flag sign sticking out from the wall, reading ${this.flagWords}${dir}`;
  }
  get sideBEditable() {
    return this.side === 'b' && !this.sideBSame;
  }

  get caption() {
    let [w, h] = this.dims;
    if (this.isRound) return `${w} in across`;
    if (this.isSlider) return `${sizeLabel(w, h)} · the tab slides by hand`;
    if (this.isFlag) return `${sizeLabel(w, h)} · sticks out from the wall`;
    let place = PLACES.find((p) => p.value === this.place)!.label.toLowerCase();
    return `${sizeLabel(w, h)} · shown at ${place} height`;
  }
  // the formula estimate, the same number staff see as "Formula $N"
  get estimateCents() {
    let [w, h] = this.dims;
    return estimatePrice(w, h, this.logoSvg ? 3 : 2).priceCents;
  }
  get price() {
    let priced = this.quote.price;
    return priced
      ? dollars(priced.amount)
      : `About ${dollars(this.estimateCents)}`;
  }
  get accountHref() {
    return pageHref(this.realm, 'account');
  }

  private async loadBraille(text: string) {
    this.brailleFor = text;
    try {
      let result = await translateGrade2(text, { engine: 'builtin' });
      if (this.brailleFor === text) this.braille = result.unicode;
    } catch {
      // the picture goes without dots
    }
  }

  // ---- colors: the filament pairs we print (the same grid as the sign pages) ----
  // the brands to pick from, and No brand
  get brandSelectOptions() {
    return this.brandChoices.map((o) => ({ value: o.value, label: o.label }));
  }
  // the brand's colors are on the sign (not our own colors picked over them)
  get brandOn() {
    return this.branded && !this.brandCustom;
  }
  // what the brand does to this sign, in one line
  // the brand box takes the sign color of the pair on the sign
  get brandTint() {
    return this.colourway.bg;
  }
  // what the brand card shows
  get brandName() {
    return this.brand?.name ?? '';
  }
  get brandPairLabel() {
    return this.colourway.name;
  }
  get brandPlate() {
    return this.colourway.bg;
  }
  get brandLetters() {
    return this.inkColour;
  }
  // the brand's logo as it prints: in its one color, on the card's mark
  get brandMark() {
    let svg = this.brand?.logoSvg;
    return svg ? svgUri(logoInColor(svg, this.logoColor)) : '';
  }
  get brandNote() {
    if (!this.branded) return 'No brand: pick any pair below.';
    let name = this.brand!.name;
    let logo = Boolean(this.brand!.logoSvg);
    if (this.brandCustom)
      return `Our colors${logo ? `, with the ${name} logo` : ''}.`;
    return `The pair closest to ${name}${logo ? ', with its logo' : ''}.`;
  }
  // the pair on the sign is marked; with a brand on, it is the brand's closest pair
  get palettes() {
    let pair = this.signPair;
    return PALETTES.map((p) => ({ ...p, active: p.id === pair?.id }));
  }
  pickPalette = (id: string) => {
    this.colour = id;
    this.lastCalm = id;
    // our colors on a branded design: the logo stays, the brand's colors can come back
    if (this.branded) this.brandCustom = true;
  };
  get lastCalmLabel() {
    return PALETTES.find((p) => p.id === this.lastCalm)?.label ?? this.lastCalm;
  }

  // ---- the checks, as form issues (each step's count) and as ADA gates ----
  get wordsProblem() {
    return !this.empty && (this.letterTooBig || (this.marksRoom && !this.fits));
  }
  get colorsProblem() {
    return !this.empty && this.marksRoom && !this.contrastOk;
  }
  get issues() {
    let out: { targetPath: string; severity: string; message: string }[] = [];
    if (this.wordsProblem)
      out.push({
        targetPath: 'Words',
        severity: 'error',
        message: this.letterTooBig ? this.letterTitle : this.fitTitle,
      });
    if (this.colorsProblem)
      out.push({
        targetPath: 'Colors',
        severity: 'error',
        message: this.contrastTitle,
      });
    return out;
  }
  stepOpen = (step: string) => !this.closedSteps.includes(step);
  toggleStep = (step: string) => {
    this.closedSteps = this.stepOpen(step)
      ? [...this.closedSteps, step]
      : this.closedSteps.filter((x) => x !== step);
  };
  get contrastScore() {
    return signContrast(this.colourway.bg, this.inkColour);
  }
  get gates() {
    return [
      {
        id: 'letters',
        name: 'Raised letters 5/8 to 2 inches tall',
        ok: this.fitsAll,
        value: `${this.cap.toFixed(2)} in`,
      },
      { id: 'braille', name: 'Grade 2 Braille below the words', ok: true },
      {
        id: 'contrast',
        name: 'Contrast between the sign and its letters',
        ok: this.contrastOk,
        value: `${Math.round(this.contrastScore * 100)}%, needs ${Math.round(CONTRAST_MIN * 100)}%`,
      },
      { id: 'matte', name: 'Matte, so it reads under office lights', ok: true },
    ];
  }
  get adaVerdict() {
    let passed = this.gates.filter((g) => g.ok).length;
    return passed === this.gates.length
      ? `Meets ADA · ${passed} of ${passed} checks`
      : `Can’t be ordered yet · ${passed} of ${this.gates.length} checks pass`;
  }
  // the letter height against ADA's 2 in ceiling, for the meter in Words, in the
  // slider's eighths: the label and the slider read the same number
  get letterHeightValue() {
    return Math.round(Math.min(Math.max(this.cap, this.heightMin), 2) * 8) / 8;
  }
  formatHeight = (v: number) => `${+v.toFixed(3)} in`;
  get letterHeightText() {
    return this.formatHeight(this.letterHeightValue);
  }
  get showMeter() {
    return this.hasMore && !this.empty;
  }

  // ---- what was chosen, one chip per step ----
  get summary() {
    let [w, h] = this.dims;
    let place = PLACES.find((p) => p.value === this.place)!.label;
    let shape = SHAPES.find((x) => x.value === this.shape)?.title ?? '';
    let out = [
      `${place}${this.marksRoom ? ' · marks a room' : ' · decorative'}`,
      `${shape} · ${this.isRound ? `${w} in across` : sizeLabel(w, h)}`,
    ];
    if (this.hasMore)
      out.push(
        this.letterSize === 'Auto'
          ? 'Letters as big as fit'
          : this.letterSize === 'Custom'
            ? `${this.letterHeight} in letters`
            : `${this.letterSize} letters`,
      );
    out.push(
      this.branded && !this.brandCustom
        ? `${this.brand!.name} · ${this.colourway.name}`
        : this.colourway.name,
    );
    let touch = TOUCHES.find(
      (t) => t.value === this.touch && t.value !== 'none',
    );
    let finish = this.hasMore
      ? [touch?.label, this.frame ? 'Raised frame' : '']
          .filter(Boolean)
          .join(' · ')
      : '';
    if (finish) out.push(finish);
    return out;
  }
  // each step's value, beside its title
  get whereValue() {
    return this.summary[0];
  }
  get shapeValue() {
    return this.summary[1];
  }
  get wordsValue() {
    return this.isSlider
      ? `${this.sliderLeft} / ${this.sliderRight}`
      : this.title || 'No words yet';
  }
  get lookValue() {
    return this.summary.slice(this.hasMore ? 3 : 2).join(' · ');
  }

  // ---- the slider and the flag: their own products, reached from Shape ----
  get isSpecial() {
    return this.isSlider || this.isFlag;
  }
  get specialName() {
    return this.isSlider ? 'an in / out slider' : 'a hallway flag';
  }
  backToPlate = () => (this.shape = 'rounded');

  // ---- phone: the bar at the bottom says where things stand and goes to the order ----
  get phoneStatus() {
    if (this.empty) return 'Type your words';
    let n = this.issues.length;
    if (this.blocked) return n > 1 ? `${n} things to fix` : '1 thing to fix';
    return this.marksRoom ? 'Meets ADA' : 'Ready';
  }
  // the bottom bar's button is the page's main action, or the way to what blocks it
  get dockCta(): {
    label: string;
    action: () => unknown;
    href?: string;
    disabled?: boolean;
    busy?: boolean;
  } {
    let noop = () => undefined;
    if (this.isSlider)
      return { label: 'Tell me when it’s ready', action: noop, disabled: true };
    if (this.showAdded)
      return {
        label: 'View cart',
        action: () => (this.shop.drawerOpen = true),
      };
    switch (this.nextBuy) {
      case 'preview':
        return {
          label: 'Preview on the live shop',
          action: noop,
          href: this.liveMake,
        };
      case 'type':
        return { label: 'Type your words', action: this.goToWords };
      case 'fix':
        return { label: 'Show what to fix', action: this.goToProblem };
      case 'update':
        return {
          label: this.updating ? 'Updating…' : 'Update the cart line',
          action: this.updateCartLine,
          busy: this.updating,
        };
      case 'view':
        return { label: 'View cart', action: this.openCart };
      case 'add':
        return {
          label: this.adding ? 'Adding…' : 'Add to cart',
          action: this.addToCart,
          busy: this.adding,
        };
      case 'wait':
        return { label: 'Waiting for price', action: noop, disabled: true };
      default:
        return { label: 'Ask for the price', action: this.askPrice };
    }
  }
  private scrollTo(el: Element | null | undefined) {
    el?.scrollIntoView({ block: 'center' });
    (
      el
        ?.closest('.step-card')
        ?.querySelector('input, button') as HTMLElement | null
    )?.focus({ preventScroll: true });
  }
  goToProblem = () =>
    this.scrollTo(globalThis.document?.querySelector('[data-step-problem]'));
  goToWords = () =>
    this.scrollTo(globalThis.document?.querySelector('[data-step="words"]'));

  // ---- actions ----
  setPlace = (v: string | undefined) => {
    if (!v) return;
    this.place = v;
    if (!this.sizeLocked) this.size = PLACES.find((p) => p.value === v)!.size;
  };
  // Once our price is set, the shape and size are the price's: the plate is
  // nearly all of it. Words, colors and the logo stay free (cart.ts PRICE_RULE).
  // The shopper can still change them, knowing it needs a new price.
  @tracked sizeUnlocked = false;
  get sizeLocked() {
    return !this.sizeUnlocked && Boolean(this.quote.price);
  }
  unlockSize = () => (this.sizeUnlocked = true);
  setShape = (v: string) => (this.shape = v);
  setSize = (v: string | undefined) => v && (this.size = v);
  setDiameter = (v: string | undefined) => v && (this.diameter = v);
  setPair = (v: string | undefined) => {
    if (!v) return;
    this.pair = v;
    if (WORD_PAIRS[v]) [this.sliderLeft, this.sliderRight] = WORD_PAIRS[v];
  };
  setSliderLeft = (v: string) => (this.sliderLeft = v);
  setSliderRight = (v: string) => (this.sliderRight = v);
  setSliderName = (v: string) => (this.sliderName = v);
  setSlidOut = (v: boolean) => (this.slidOut = v);
  setSide = (v: string | undefined) => v && (this.side = v);
  setSideBSame = (v: boolean) => (this.sideBSame = v);
  setSideB = (v: string) => (this.sideB = v);
  setArrow = (v: string | undefined) => v && (this.arrow = v);
  setOwnW = (v: number | null) => (this.ownW = v ?? 0);
  setOwnH = (v: number | null) => (this.ownH = v ?? 0);
  setLine = (i: number, v: string) => {
    this.lines = this.lines.map((l, j) => (j === i ? v : l));
  };
  setLines = (lines: string[]) => (this.lines = lines);
  setMarksRoom = (v: boolean) => (this.marksRoom = v);
  useBigger = () => this.biggerSize && (this.size = this.biggerSize);
  split = () => {
    let i = this.lines.findIndex((l) => l.trim().includes(' '));
    let words = this.lines[i].trim().split(/\s+/);
    let half = Math.ceil(words.length / 2);
    let next = [...this.lines];
    next.splice(
      i,
      1,
      words.slice(0, half).join(' '),
      words.slice(half).join(' '),
    );
    this.lines = next.filter((l, j) => l || j < 2).slice(0, MAX_LINES);
  };
  // a brand's colors that are hard to read: use our last pair instead (the logo stays)
  backToCalm = () => {
    if (this.branded) this.brandCustom = true;
    this.colour = this.lastCalm;
  };
  // the logo is traced to one flat shape, as it prints (the Brand kit does the same)
  pickLogo = async (files: File[]) => {
    let file = files[0];
    if (!file) return;
    this.logoBusy = true;
    this.logoError = '';
    try {
      this.logoSvg = (await (await loadEngine()).traceLogo(file)).svg;
      this.logoName = file.name;
      // an uploaded logo is the shopper's own, not the brand's
      this.brandLogo = false;
    } catch (e: any) {
      this.logoError = String(e?.message ?? e);
    } finally {
      this.logoBusy = false;
    }
  };
  clearLogo = () => {
    this.logoSvg = null;
    this.logoName = '';
    this.brandLogo = false;
  };
  // the one color the logo prints in, by the print file's rule: the brand's
  // logo color when it reads on the plate (3:1), else the letters' color
  get logoColor() {
    let brandColor =
      this.branded && !this.brandCustom
        ? brandPalette(this.brand!.colors ?? {}, this.brand!.picked).logoColor
        : undefined;
    return logoInk({
      logoColor: brandColor,
      inlayColor: this.inkColour,
      backingColor: this.colourway.bg,
      raisedColor: this.inkColour,
    });
  }
  get logoThumb() {
    return this.logoSvg
      ? svgUri(logoInColor(this.logoSvg, this.logoColor))
      : '';
  }
  get logoThumbStyle() {
    // product color: the plate the logo sits on
    return htmlSafe(`background: ${this.colourway.bg}`);
  }
  get logoTitle() {
    return this.brandLogo
      ? `${this.brand?.name ?? 'Brand'} logo`
      : this.logoName || 'Your logo';
  }
  makeAnother = () => {
    this.lines = ['', ''];
    this.addedTitle = null;
    // a new design: saving it must not overwrite the one just added
    this.designId = '';
    try {
      globalThis.localStorage?.removeItem(this.askedKey);
    } catch {
      // storage blocked: nothing was kept
    }
    this.save.reset();
    this.cartLineId = '';
  };

  liveMake = liveHref('make');
  openCart = () => (this.shop.drawerOpen = true);
  addToCart = async () => {
    let priced = this.quote.price;
    if (this.blocked || this.owner || this.adding || !priced) return;
    let line = { ...this.buildLine(), priceCents: priced.amount };
    // the revision the price is for, at once: leaving before the record saves must not lose it
    line = { ...line, designRevision: recordedRevision(line) };
    this.adding = true;
    this.shop.add(line);
    this.cartLineId = line.id;
    this.keptWithCart();
    try {
      let saved = await saveDesignRecord(line, [
        { rev: 'v1', note: 'Added to cart', at: line.addedAt },
      ]);
      this.shop.update(line.id, {
        designUrl: saved.url,
        designRevision: saved.revision,
      });
    } catch (e) {
      // the cart line keeps the full design; it is recorded again when added again
      console.error(e);
    } finally {
      this.adding = false;
    }
    this.addedTitle = this.title;
    this.shop.drawerOpen = true;
  };

  // replaces the line's design with what is on screen; its quantity, mounting and place stay
  updateCartLine = async () => {
    let old = this.cartLine;
    let priced = this.quote.price;
    if (!old || this.blocked || this.owner || this.adding || !priced) return;
    let fresh: Partial<CartLine> = {
      ...this.buildLine(),
      priceCents: priced.amount,
    };
    for (let k of ['id', 'qty', 'mounting', 'location', 'addedAt'] as const)
      delete fresh[k];
    this.adding = true;
    this.updating = true;
    // the revision the price is for, at once: leaving before the record saves must not lose it
    this.shop.update(old.id, {
      ...fresh,
      designRevision:
        recordedRevision({ ...old, ...fresh } as CartLine) ??
        old.designRevision,
    });
    this.keptWithCart();
    try {
      let saved = await saveDesignRecord({ ...old, ...fresh } as CartLine, [
        { rev: 'v1', note: 'Cart line updated', at: new Date().toISOString() },
      ]);
      this.shop.update(old.id, {
        designUrl: saved.url,
        designRevision: saved.revision,
      });
    } catch (e) {
      // the cart line already holds the new design; the record follows on the next save
      console.error(e);
    } finally {
      this.adding = false;
      this.updating = false;
    }
    this.addedTitle = this.title;
  };

  private buildLine(): CartLine {
    let [w, h] = this.dims;
    let designId = this.designId;
    let variantSku = `MYO-${w}X${h}-${this.shape.toUpperCase()}`;
    let bg = this.colourway.bg;
    let ink = this.inkColour;
    return {
      id: newLineId(),
      designId,
      sku: 'make-your-own',
      skuRevision: 1,
      variantSku,
      variantLabel: sizeLabel(w, h),
      priceCents: this.estimateCents,
      buildHash: this.hash,
      title: `${this.title} sign`,
      templateLabel: 'Made your own',
      template: null,
      tactile: this.marksRoom ? this.words : [],
      visual: this.marksRoom ? [] : this.words,
      pictogram: null,
      widthIn: w,
      heightIn: this.shape === 'round' ? w : h,
      backingColor: bg,
      raisedColor: ink,
      inlayColor: ink,
      braille: this.marksRoom ? this.braille : '',
      adaReady: this.marksRoom && !this.blocked,
      source: '',
      // the whole editor state, so the design opens in the editor again from any device
      paramValues: JSON.stringify(
        Object.fromEntries(SAVED_KEYS.map((k) => [k, (this as any)[k]])),
      ),
      logoSvg: this.logoSvg,
      logoMode: this.logoSvg ? 'upload' : null,
      logoSize: null,
      logoColor: this.logoSvg ? this.logoColor : null,
      ...(this.branded
        ? { brand: this.brand!.name, brandId: this.brand!.id }
        : {}),
      qty: 1,
      location: '',
      mounting: MOUNTINGS[0],
      addedAt: new Date().toISOString(),
    };
  }

  get setMates() {
    return [
      { label: 'Restroom', href: signHref(this.realm, 'restroom-all-gender') },
      { label: '204', href: signHref(this.realm, 'room-number') },
      { label: 'Exit', href: signHref(this.realm, 'exit') },
    ];
  }

  <template>
    <div class='myo' {{LoadFonts}} {{DocumentScroll}}>
      <ShopHeader @realm={{this.realm}} @current='make' @owner={{this.owner}} />

      <main class='body'>
        <PageIntro
          @title='Make your own sign'
          @lede='Four steps. We keep it readable, and legal where it has to be.'
        />
        <IdeaBar
          @onDesign={{this.designFromIdea}}
          @busy={{this.ideaBusy}}
          @off={{this.ideaOff}}
          @offNote='Design help isn’t available right now. Make the sign with the steps below.'
          @done={{this.ideaDone}}
          @error={{this.ideaError}}
          @limited={{this.ideaLimited}}
        />

        <div class='cols'>
          <section class='result' aria-label='Preview and order'>
            <div class='stage'>
              <div class='plate-wrap'>
                {{#if this.isSlider}}
                  <div
                    class='plate slider-plate'
                    role='img'
                    aria-label={{this.sliderLabel}}
                    style={{this.plateStyle}}
                  >
                    {{#if this.sliderName}}<span
                      >{{this.sliderName}}</span>{{/if}}
                    <span
                      class='track'
                      data-out={{if this.slidOut 'true' 'false'}}
                      aria-hidden='true'
                    >
                      <span>{{this.sliderLeft}}</span><span
                      >{{this.sliderRight}}</span><span class='tab'>· · ·</span>
                    </span>
                  </div>
                {{else if this.isFlag}}
                  <div class='flag' role='img' aria-label={{this.flagLabel}}>
                    <span class='bracket' aria-hidden='true'></span>
                    <span
                      class='plate flag-plate'
                      style={{this.plateStyle}}
                      aria-hidden='true'
                    >
                      {{#if this.flagArrowFirst}}{{this.flagArrow}}
                        {{this.flagWords}}{{else}}{{this.flagWords}}
                        {{this.flagArrow}}{{/if}}
                    </span>
                  </div>
                {{else}}
                  <img src={{this.preview}} alt={{this.previewLabel}} />
                {{/if}}
              </div>
              <span class='cap'>{{this.caption}}</span>
            </div>

            <ul class='summary' aria-label='Your choices'>
              {{#each this.summary as |s|}}<li><Chip
                    @label={{s}}
                  /></li>{{/each}}
            </ul>

            <div class='order' id='myo-order' tabindex='-1'>
              {{#if this.linkRefused}}
                <Alert @tone='danger' @title='This link doesn’t open a design'>
                  <:default>Open the link from the email again, using all of it.
                    You can also start a new design here.</:default>
                </Alert>
              {{/if}}
              {{#if this.opening}}
                <p class='hint' role='status'>Opening your design…</p>
              {{else if this.isSlider}}
                <div class='buy'>
                  <Switch
                    @controlId='myo-slide'
                    @checked={{this.slidOut}}
                    @onCheckedChange={{this.setSlidOut}}
                  />
                  <label for='myo-slide' class='slide-label'>Slide it to “{{this.sliderRight}}”</label>
                  <span class='hint'>$ price after print test</span>
                  <Button
                    @appearance='accent'
                    @size='l'
                    @disabled={{true}}
                    aria-describedby='myo-slider-soon'
                  >Tell me when it's ready</Button>
                </div>
                <p id='myo-slider-soon' class='hint'>The slider needs a print
                  test before we can sell it.</p>
              {{else if this.showAdded}}
                <Alert
                  @tone='success'
                  @title='{{this.addedTitle}} is in your cart'
                >
                  <:default>It stays here until you say otherwise.</:default>
                  <:action>
                    <div class='row'>
                      <Button
                        @appearance='outlined'
                        {{on 'click' this.makeAnother}}
                      >Make another like it</Button>
                    </div>
                  </:action>
                </Alert>
                {{! the leave question names unsaved changes, so they stay on the page beside the cart note }}
                {{#if this.save.unsaved}}<DesignSaveRow
                    @save={{this.save}}
                  />{{/if}}
                <div class='set'>
                  <h2>Finish the set</h2>
                  <p class='hint'>Same look, the other doors on a floor usually
                    need.</p>
                  <div class='row'>
                    {{#each this.setMates as |m|}}<Button
                        @appearance='outlined'
                        @href={{m.href}}
                      >{{m.label}}</Button>{{/each}}
                  </div>
                  <div class='row'>
                    <Button @appearance='outlined' @href={{this.teamHref}}>Or
                      paste your whole room list</Button>
                  </div>
                </div>
              {{else}}
                {{#if this.empty}}
                  <p class='hint'>Type your words to see the sign and its price.</p>
                {{else if this.marksRoom}}
                  <Callout
                    @tone={{if this.blocked 'danger' 'success'}}
                    @title={{this.adaVerdict}}
                  />
                  <ul class='ada-list' aria-label='ADA checks'>
                    {{#each this.gates as |g|}}
                      <li data-ok={{if g.ok 'true' 'false'}}><span
                          class='ada-mark'
                          aria-hidden='true'
                        >{{if g.ok '✓' '✕'}}</span><span class='sr'>{{if
                            g.ok
                            'Passed:'
                            'Failed:'
                          }}</span>
                        {{g.name}}{{#if g.value}}<span
                            class='ada-value'
                          >{{g.value}}</span>{{/if}}</li>
                    {{/each}}
                  </ul>
                  <p class='hint'>Hang it 48 to 60 inches from the floor, on the
                    door handle side.</p>
                {{else}}
                  <p class='hint'>Decorative sign · no ADA checks needed.</p>
                {{/if}}

                {{#if this.cartChanged}}
                  <Alert
                    @tone='info'
                    @title='You changed this design after adding it to your cart'
                  >
                    <:default>Your cart still has the earlier version.</:default>
                  </Alert>
                {{/if}}
                {{! the buy bar: the price on the left, the one main action on the right }}
                {{! the buy box: the price, the three made-to-order steps, one main button with Save beside it }}
                <div class='buy-box'>
                  {{#unless this.empty}}
                    <span class='buy-price'>
                      <span
                        class={{if this.quote.price 'price' 'price estimate'}}
                      >{{this.price}}</span>
                      <Chip
                        @tone={{if this.quote.price 'success' 'neutral'}}
                        @label={{if this.quote.price 'Our price' 'Estimate'}}
                      />
                    </span>
                  {{/unless}}
                  {{#if this.showSteps}}
                    <StepList
                      @variant='track'
                      @label='Ordering a made-to-order sign'
                      @steps={{this.buySteps}}
                      @current={{this.buyStep}}
                      @announce={{false}}
                    />
                  {{/if}}
                  {{#if this.askingPrice}}
                    <Field
                      @label='Your email'
                      @hint='We email you when the price is ready.'
                      @error={{if this.priceEmailError this.priceEmailError}}
                      @required={{true}}
                      as |id describedBy|
                    >
                      <TextInput
                        @controlId={{id}}
                        @describedBy={{describedBy}}
                        @type='email'
                        @value={{this.priceEmail}}
                        @onInput={{this.setPriceEmail}}
                        @invalid={{if this.priceEmailError true false}}
                        @required={{true}}
                        @placeholder='name@example.com'
                        autocomplete='email'
                        aria-describedby={{describedBy}}
                        data-price-email
                      />
                    </Field>
                  {{/if}}
                  <span class='cta-row'>
                    {{#if this.mainCta.href}}
                      <Button
                        class='main-cta'
                        @appearance='accent'
                        @size='l'
                        @href={{this.mainCta.href}}
                        target='_blank'
                        rel='noopener'
                      >{{this.mainCta.label}}</Button>
                    {{else}}
                      <Button
                        class='main-cta'
                        @appearance='accent'
                        @size='l'
                        @disabled={{this.mainCta.disabled}}
                        aria-busy={{if this.mainCta.busy 'true'}}
                        {{on 'click' this.mainCta.action}}
                      >{{this.mainCta.label}}</Button>
                    {{/if}}
                    {{#unless this.owner}}
                      <IconButton
                        @label={{this.saveLabel}}
                        @tooltip={{this.saveLabel}}
                        @icon={{BookmarkIcon}}
                        @size='l'
                        @shape='pill'
                        @pressed={{this.save.isSaved}}
                        @disabled={{this.save.saving}}
                        {{on 'click' this.saveDesign}}
                      />
                    {{/unless}}
                  </span>
                  {{#if this.secondCta}}
                    <Button
                      @appearance='outlined'
                      @size='s'
                      @disabled={{this.adding}}
                      aria-busy={{if
                        this.adding
                        (if this.updating 'false' 'true')
                      }}
                      {{on 'click' this.addToCart}}
                    >{{if
                        this.adding
                        (if this.updating 'Add as a new line' 'Adding…')
                        'Add as a new line'
                      }}</Button>
                  {{/if}}
                  {{! what the price request says while it waits (how long, where it shows) }}
                  {{#if this.waiting}}<PriceQuote
                      @quote={{this.quote}}
                      @estimateCents={{this.estimateCents}}
                      @accountHref={{this.accountHref}}
                      @bare={{true}}
                    />{{/if}}
                  {{#if this.quoteNote}}<p
                      class='hint'
                    >{{this.quoteNote}}</p>{{/if}}
                  {{#if this.blocked}}
                    {{#unless this.empty}}<p class='hint'>Fix the step marked in
                        red{{if
                          this.marksRoom
                          ', or turn off “marks a room” if this is a decorative sign'
                        }}.</p>{{/unless}}
                  {{else}}
                    <p class='assure'><span
                        class='assure-mark'
                        aria-hidden='true'
                      >✓</span>{{if this.quoteNone 'Free to ask. '}}You see a
                      proof before anything prints.</p>
                  {{/if}}
                  {{#if this.save.unsaved}}
                    <p class='hint row'>Unsaved changes.
                      <Button
                        @appearance='outlined'
                        @size='s'
                        @disabled={{this.save.saving}}
                        {{on 'click' this.save.saveAsNew}}
                      >Save as a new design</Button></p>
                  {{/if}}
                  <span class='sr' role='status'>{{this.save.status}}</span>
                  {{#if this.save.error}}<Alert
                      @tone='danger'
                      @title={{this.save.error}}
                    />{{/if}}
                </div>
              {{/if}}
            </div>
          </section>

          {{! phone: the sign stays in view while the steps scroll }}
          <Affix
            class='mini'
            @position='top'
            @offset='var(--shop-header-h, 0px)'
          >
            <div class='mini-bar'>
              {{#unless this.isSpecial}}<img
                  class='mini-thumb'
                  src={{this.preview}}
                  alt=''
                />{{/unless}}
              <span class='mini-text'><span class='strong'>{{if
                    this.title
                    this.title
                    'Your sign'
                  }}</span><span class='hint'>{{this.shapeValue}}</span></span>
            </div>
          </Affix>

          <form
            class='controls'
            aria-label='Your sign'
            {{on 'submit' this.prevent}}
          >
            <Accordion @displayContainer={{true}} class='step-card' as |A|>
              <A.Item
                @id='myo-step-where'
                @isOpen={{this.stepOpen 'where'}}
                @onClick={{fn this.toggleStep 'where'}}
              >
                <:title><span class='step-head'><span
                      class='step-n'
                      aria-hidden='true'
                    >1</span><span class='step-name'>Where it goes</span><span
                      class='step-value'
                    >{{this.whereValue}}</span></span></:title>
                <:content>
                  <div class='step'>
                    <fieldset>
                      <legend class='sub'>Where will it hang?</legend>
                      <ToggleGroup
                        @label='Where will it hang?'
                        @options={{this.places}}
                        @value={{this.place}}
                        @onValueChange={{this.setPlace}}
                        @wrap={{true}}
                      />
                    </fieldset>
                    <div class='switch-row'>
                      <Switch
                        @controlId='myo-room'
                        @checked={{this.marksRoom}}
                        @onCheckedChange={{this.setMarksRoom}}
                        aria-describedby='myo-room-hint'
                      />
                      <span class='stack'><label
                          for='myo-room'
                          class='strong'
                        >This sign marks a room</label><span
                          id='myo-room-hint'
                          class='hint'
                        >We add raised letters and Braille and check it against
                          ADA. Turn it off for a decorative sign.</span></span>
                    </div>
                  </div>
                </:content>
              </A.Item>
            </Accordion>

            <Accordion @displayContainer={{true}} class='step-card' as |A|>
              <A.Item
                @id='myo-step-shape'
                @isOpen={{this.stepOpen 'shape'}}
                @onClick={{fn this.toggleStep 'shape'}}
              >
                <:title><span class='step-head'><span
                      class='step-n'
                      aria-hidden='true'
                    >2</span><span class='step-name'>Shape and size</span><span
                      class='step-value'
                    >{{this.shapeValue}}</span></span></:title>
                <:content>
                  <div class='step'>
                    {{#if this.sizeLocked}}
                      <Callout
                        @tone='info'
                        @title='Shape and size are set by your price'
                      >
                        <:default>Your price of
                          {{this.price}}
                          is for this shape and size. You can still change the
                          words, colors and logo.</:default>
                        <:action>
                          <Button
                            @appearance='outlined'
                            @size='s'
                            {{on 'click' this.unlockSize}}
                          >Change shape or size (needs a new price)</Button>
                        </:action>
                      </Callout>
                    {{else}}
                      {{#if this.isSpecial}}
                        <div class='row'>
                          <p class='strong special-now'>You’re making
                            {{this.specialName}}.</p>
                          <Button
                            @appearance='outlined'
                            @size='s'
                            {{on 'click' this.backToPlate}}
                          >Back to a plate sign</Button>
                        </div>
                      {{else}}
                        <RadioCard
                          @label='Shape'
                          @options={{this.shapes}}
                          @value={{this.shape}}
                          @onValueChange={{this.setShape}}
                          @orientation='horizontal'
                          @columns={{2}}
                        >
                          <:media as |option|><span
                              class='shape-icon'
                              data-shape={{option.value}}
                              aria-hidden='true'
                            ></span></:media>
                        </RadioCard>
                      {{/if}}

                      {{#if this.isRound}}
                        <fieldset>
                          <legend class='sub'>How big across?</legend>
                          <ToggleGroup
                            @label='How big across?'
                            @options={{this.diameters}}
                            @value={{this.diameter}}
                            @onValueChange={{this.setDiameter}}
                            @wrap={{true}}
                          />
                          {{#if (this.isOwnDiameter)}}
                            <Field
                              @label='Diameter'
                              @description='In inches.'
                              as |id|
                            >
                              <NumberInput
                                @controlId={{id}}
                                @value={{this.ownW}}
                                @min={{4}}
                                @max={{24}}
                                @step={{0.5}}
                                @onInput={{this.setOwnW}}
                              />
                            </Field>
                          {{/if}}
                        </fieldset>
                      {{/if}}

                      {{#if this.hasSizePicker}}
                        <fieldset>
                          <legend class='sub'>Size</legend>
                          <ToggleGroup
                            @label='Size'
                            @options={{this.sizeOptions}}
                            @value={{this.size}}
                            @onValueChange={{this.setSize}}
                            @wrap={{true}}
                          />
                          {{#if (this.isOwn)}}
                            <div class='own'>
                              <Field
                                @label='Width'
                                @reserveMessage={{false}}
                                as |id|
                              >
                                <NumberInput
                                  @controlId={{id}}
                                  @value={{this.ownW}}
                                  @min={{2}}
                                  @max={{36}}
                                  @step={{0.5}}
                                  @onInput={{this.setOwnW}}
                                />
                              </Field>
                              <Field
                                @label='Height'
                                @reserveMessage={{false}}
                                as |id|
                              >
                                <NumberInput
                                  @controlId={{id}}
                                  @value={{this.ownH}}
                                  @min={{2}}
                                  @max={{24}}
                                  @step={{0.5}}
                                  @onInput={{this.setOwnH}}
                                />
                              </Field>
                              <p class='hint'>In inches.</p>
                            </div>
                          {{/if}}
                        </fieldset>
                      {{/if}}

                      <div class='row hint'>
                        <span>Need something else?</span>
                        {{#unless this.isSlider}}<Button
                            @appearance='link'
                            @size='s'
                            {{on 'click' (fn this.setShape 'slider')}}
                          >In / out slider</Button>{{/unless}}
                        {{#unless this.isFlag}}<Button
                            @appearance='link'
                            @size='s'
                            {{on 'click' (fn this.setShape 'flag')}}
                          >Hallway flag</Button>{{/unless}}
                      </div>
                    {{/if}}
                  </div>
                </:content>
              </A.Item>
            </Accordion>

            <Accordion @displayContainer={{true}} class='step-card' as |A|>
              <A.Item
                @id='myo-step-words'
                @isOpen={{this.stepOpen 'words'}}
                @onClick={{fn this.toggleStep 'words'}}
              >
                <:title><span
                    class='step-head'
                    data-step='words'
                    data-step-problem={{if this.wordsProblem 'true'}}
                  ><span class='step-n' aria-hidden='true'>3</span><span
                      class='step-name'
                    >Words</span>{{#if this.wordsProblem}}<Chip
                        @tone='danger'
                        @label='1 to fix'
                      />{{/if}}<span
                      class='step-value'
                    >{{this.wordsValue}}</span></span></:title>
                <:content>
                  <div class='step'>
                    {{#if this.isSlider}}
                      <fieldset>
                        <legend class='sub'>The two words</legend>
                        <ToggleGroup
                          @label='The two words'
                          @options={{this.pairOptions}}
                          @value={{this.pair}}
                          @onValueChange={{this.setPair}}
                          @wrap={{true}}
                        />
                        <div class='own'>
                          <Field
                            @label='Left'
                            @reserveMessage={{false}}
                            as |id|
                          >
                            <TextInput
                              @controlId={{id}}
                              @value={{this.sliderLeft}}
                              @onInput={{this.setSliderLeft}}
                            />
                          </Field>
                          <Field
                            @label='Right'
                            @reserveMessage={{false}}
                            as |id|
                          >
                            <TextInput
                              @controlId={{id}}
                              @value={{this.sliderRight}}
                              @onInput={{this.setSliderRight}}
                            />
                          </Field>
                        </div>
                      </fieldset>
                      <Field
                        @label='Name above the slider'
                        @description='Optional'
                        as |id|
                      >
                        <TextInput
                          @controlId={{id}}
                          @value={{this.sliderName}}
                          @onInput={{this.setSliderName}}
                        />
                      </Field>
                      <p class='hint'>A slider sign tells people if someone is
                        in. It hangs beside the room sign and does not replace
                        it.</p>
                    {{else if this.isFlag}}
                      <SegmentedControl
                        @label='Which side'
                        @options={{this.sides}}
                        @value={{this.side}}
                        @onValueChange={{this.setSide}}
                      />
                      {{#if this.sideBEditable}}
                        <Field
                          @label='Words on side B'
                          @reserveMessage={{false}}
                          as |id|
                        >
                          <TextInput
                            @controlId={{id}}
                            @value={{this.sideB}}
                            @onInput={{this.setSideB}}
                          />
                        </Field>
                      {{else}}
                        <Field
                          @label='Words on side A'
                          @reserveMessage={{false}}
                          as |id|
                        >
                          <TextInput
                            @controlId={{id}}
                            @value={{this.firstLine}}
                            @onInput={{fn this.setLine 0}}
                          />
                        </Field>
                      {{/if}}
                      <Checkbox
                        @label='Same words on side B, arrow flipped'
                        @checked={{this.sideBSame}}
                        @onCheckedChange={{this.setSideBSame}}
                      />
                      <fieldset>
                        <legend class='sub'>Arrow on side A</legend>
                        <SegmentedControl
                          @label='Arrow on side A'
                          @options={{this.arrows}}
                          @value={{this.arrow}}
                          @onValueChange={{this.setArrow}}
                        />
                      </fieldset>
                      <p class='hint'>Read from both directions down a corridor.
                        The wall bracket is in the box.</p>
                    {{else}}
                      {{#if this.isRound}}<p class='hint'>One or two short
                          lines. They stay level, not curved.</p>{{/if}}
                      <WordLines
                        @lines={{this.lines}}
                        @onChange={{this.setLines}}
                        @max={{MAX_LINES}}
                      >
                        {{#unless this.empty}}
                          {{#if this.fitsAll}}
                            <Chip
                              @tone='success'
                              @appearance='plain'
                              @label='Fits on {{this.lineCount}}'
                            />
                          {{else}}
                            <Chip
                              @tone='danger'
                              @appearance='plain'
                              @label='Too long for this size'
                            />
                          {{/if}}
                        {{/unless}}
                      </WordLines>
                      {{#if this.empty}}
                        <div class='draft'>
                          <p><strong>Or describe it.</strong>
                            We draft it, you adjust it.</p>
                          <Button
                            @appearance='outlined'
                            @disabled={{true}}
                          >Draft it for me</Button>
                          <p class='hint'>Drafting needs an AI key this copy of
                            the shop doesn't have yet.</p>
                        </div>
                      {{/if}}

                      {{#if this.showMeter}}
                        <div class='height'>
                          <div class='row between'><span
                              class='sub strong'
                              id='myo-height-label'
                            >Letter height</span><span
                              class='height-value'
                            >{{this.letterHeightText}}</span></div>
                          <Slider
                            @label='Letter height'
                            @min={{this.heightMin}}
                            @max={{2}}
                            @step={{0.125}}
                            @value={{this.letterHeightValue}}
                            @onValueChange={{this.setLetterHeight}}
                            @formatValue={{this.formatHeight}}
                          />
                        </div>
                        {{#if this.marksRoom}}<p class='hint'>ADA asks for
                            raised letters 5/8 to 2 inches tall.</p>{{/if}}
                      {{/if}}

                      {{#if this.wordsProblem}}
                        {{#if this.letterTooBig}}
                          <Callout @tone='danger' @title={{this.letterTitle}}>
                            <:default>Pick a smaller letter size, or a bigger
                              sign.</:default>
                            <:action>
                              <div class='row'>
                                <Button
                                  @appearance='outlined'
                                  @size='s'
                                  {{on 'click' this.letLettersFit}}
                                >Make them as big as fits</Button>
                                {{#if this.biggerSize}}<Button
                                    @appearance='outlined'
                                    @size='s'
                                    {{on 'click' this.useBigger}}
                                  >Use {{this.biggerLabel}}</Button>{{/if}}
                              </div>
                            </:action>
                          </Callout>
                        {{else}}
                          <Callout
                            @tone='danger'
                            @title={{if
                              this.logoCrowds
                              'The logo doesn’t fit'
                              this.fitTitle
                            }}
                          >
                            <:default>{{if
                                this.logoCrowds
                                'With the logo, the letters would drop below 5/8 inch.'
                                this.fitAdvice
                              }}</:default>
                            <:action>
                              <div class='row'>
                                {{#if this.biggerSize}}<Button
                                    @appearance='outlined'
                                    @size='s'
                                    {{on 'click' this.useBigger}}
                                  >Use {{this.biggerLabel}}</Button>{{/if}}
                                {{#if this.canSplit}}<Button
                                    @appearance='outlined'
                                    @size='s'
                                    {{on 'click' this.split}}
                                  >{{this.splitLabel}}</Button>{{/if}}
                              </div>
                            </:action>
                          </Callout>
                        {{/if}}
                      {{/if}}

                      {{#if this.hasMore}}
                        <fieldset>
                          <legend class='sub'>Letter size</legend>
                          <Select
                            @label='Letter size'
                            @options={{this.letterOptions}}
                            @value={{this.letterSize}}
                            @onValueChange={{this.setLetterSize}}
                          />
                        </fieldset>
                        <div class='pair'>
                          <fieldset>
                            <legend class='sub'>Letter spacing</legend>
                            <SegmentedControl
                              @label='Letter spacing'
                              @options={{this.spacingOptions}}
                              @value={{this.spacing}}
                              @onValueChange={{this.setSpacing}}
                            />
                          </fieldset>
                          <fieldset>
                            <legend class='sub'>Alignment</legend>
                            <SegmentedControl
                              @label='Alignment'
                              @options={{this.alignOptions}}
                              @value={{this.align}}
                              @onValueChange={{this.setAlign}}
                            />
                          </fieldset>
                        </div>
                      {{/if}}
                    {{/if}}
                  </div>
                </:content>
              </A.Item>
            </Accordion>

            <Accordion @displayContainer={{true}} class='step-card' as |A|>
              <A.Item
                @id='myo-step-look'
                @isOpen={{this.stepOpen 'look'}}
                @onClick={{fn this.toggleStep 'look'}}
              >
                <:title><span
                    class='step-head'
                    data-step='look'
                    data-step-problem={{if this.colorsProblem 'true'}}
                  ><span class='step-n' aria-hidden='true'>4</span><span
                      class='step-name'
                    >Look</span>{{#if this.colorsProblem}}<Chip
                        @tone='danger'
                        @label='1 to fix'
                      />{{/if}}<span
                      class='step-value'
                    >{{this.lookValue}}</span></span></:title>
                <:content>
                  <div class='step'>
                    <fieldset>
                      <legend class='sub'>Colors</legend>
                      {{#unless this.owner}}
                        <BrandBox
                          @realm={{this.realm}}
                          @options={{this.brandSelectOptions}}
                          @value={{this.brandChoice}}
                          @onPick={{this.pickBrand}}
                          @on={{this.brandOn}}
                          @manageHref={{this.brandKitHref}}
                          @brandName={{this.brandName}}
                          @logo={{this.brandMark}}
                          @pairLabel={{this.brandPairLabel}}
                          @plate={{this.brandPlate}}
                          @letters={{this.brandLetters}}
                          @tint={{this.brandTint}}
                          @lettering={{this.lettering}}
                          @hasLogo={{this.brandHasLogo}}
                          @logoOn={{this.logoOn}}
                          @onLogo={{this.setBrandLogo}}
                          @onLogoFile={{this.pickLogo}}
                          @logoBusy={{this.logoBusy}}
                        />
                      {{/unless}}
                      <p class='hint'>Matte filament pairs we print with. Every
                        one is easy to read.</p>
                      <PaletteGrid
                        @palettes={{this.palettes}}
                        @onPick={{this.pickPalette}}
                        @label='Sign colors'
                      />
                      {{#if this.colorsProblem}}
                        <Callout @tone='danger' @title={{this.contrastTitle}}>
                          <:default>Pick colors with more contrast, light on
                            dark or dark on light.</:default>
                          <:action>
                            <div class='row'>
                              <Button
                                @appearance='outlined'
                                @size='s'
                                {{on 'click' this.backToCalm}}
                              >Use {{this.lastCalmLabel}}</Button>
                            </div>
                          </:action>
                        </Callout>
                      {{/if}}
                    </fieldset>

                    {{#if this.hasMore}}
                      <fieldset>
                        <legend class='sub'>Finishing touch</legend>
                        <Select
                          @label='Finishing touch'
                          @options={{this.touchOptions}}
                          @value={{this.touch}}
                          @onValueChange={{this.setTouch}}
                        />
                      </fieldset>
                      <div class='switch-row'>
                        <Switch
                          @controlId='myo-frame'
                          @checked={{this.frame}}
                          @onCheckedChange={{this.setFrame}}
                          aria-describedby='myo-finish-hint'
                        />
                        <span class='stack'><label
                            for='myo-frame'
                            class='strong'
                          >Raised frame</label><span
                            id='myo-finish-hint'
                            class='hint'
                          >The underline and bands print flat in the letter
                            color, so no one mistakes them for something to read
                            by touch.</span></span>
                      </div>
                    {{/if}}

                    <div class='stack'>
                      <span class='strong'>Logo</span>
                      {{#if this.logoSvg}}
                        {{! the logo as it prints: one flat shape, in one color, on the sign color }}
                        <div class='logo-row'>
                          <span
                            class='logo-thumb'
                            style={{this.logoThumbStyle}}
                          ><img
                              src={{this.logoThumb}}
                              alt='Your logo, as it prints'
                            /></span>
                          <span class='logo-text'><span
                              class='strong'
                            >{{this.logoTitle}}</span><span class='hint'>Printed
                              flat, in one color.</span></span>
                          <span class='row'>
                            <FileTrigger
                              @accept='image/svg+xml,image/png,image/jpeg,image/webp'
                              @appearance='outlined'
                              @size='s'
                              @label='Change'
                              @onSelect={{this.pickLogo}}
                            />
                            <Button
                              @appearance='outlined'
                              @size='s'
                              {{on 'click' this.clearLogo}}
                            >Remove</Button>
                          </span>
                        </div>
                        <fieldset>
                          <legend class='sub'>Where it goes</legend>
                          <ToggleGroup
                            @label='Logo placement'
                            @options={{this.logoPlaces}}
                            @value={{this.logoPlace}}
                            @onValueChange={{this.setLogoPlace}}
                            @wrap={{true}}
                          />
                        </fieldset>
                      {{else}}
                        <span class='hint'>SVG, PNG, JPG or WebP. We trace it
                          and print it flat, in one color.</span>
                        <span class='row'><FileTrigger
                            @accept='image/svg+xml,image/png,image/jpeg,image/webp'
                            @appearance='outlined'
                            @size='s'
                            @label='Choose a logo'
                            @disabled={{this.logoBusy}}
                            @onSelect={{this.pickLogo}}
                          /></span>
                      {{/if}}
                      {{#if this.logoBusy}}<p class='hint' role='status'>Tracing
                          your logo…</p>{{/if}}
                      {{#if this.logoError}}<Callout
                          @tone='warning'
                          @title='We couldn’t use that logo'
                        >{{this.logoError}}</Callout>{{/if}}
                    </div>
                  </div>
                </:content>
              </A.Item>
            </Accordion>
          </form>

          {{! phone: where things stand, and the way to the price and the cart }}
          <Affix class='dock' @position='bottom'>
            <div class='dock-bar'>
              {{#unless this.owner}}
                <IconButton
                  @label={{this.saveLabel}}
                  @icon={{BookmarkIcon}}
                  @shape='pill'
                  @pressed={{this.save.isSaved}}
                  @disabled={{this.save.saving}}
                  {{on 'click' this.saveDesign}}
                />
              {{/unless}}
              <span class='dock-text'><span class='strong'>{{if
                    this.empty
                    this.phoneStatus
                    this.price
                  }}</span><span class='hint'>{{this.dockNote}}</span></span>
              {{#if this.dockCta.href}}
                <Button
                  @appearance='accent'
                  @href={{this.dockCta.href}}
                  target='_blank'
                  rel='noopener'
                >{{this.dockCta.label}}</Button>
              {{else}}
                <Button
                  @appearance='accent'
                  @disabled={{this.dockCta.disabled}}
                  aria-busy={{if this.dockCta.busy 'true'}}
                  {{on 'click' this.dockCta.action}}
                >{{this.dockCta.label}}</Button>
              {{/if}}
            </div>
          </Affix>
        </div>
      </main>

      <DesignLeaveDialog @save={{this.save}} />
    </div>

    <style scoped>
      .myo {
        container-type: inline-size;
        min-height: 100%;
        background: var(--background);
        color: var(--foreground);
        font-family: var(--font-sans);
        font-size: var(--boxel-font-size-sm);
        line-height: 1.55;
      }
      .body {
        max-width: 80rem;
        margin-inline: auto;
        padding: var(--boxel-sp-2xl) var(--boxel-sp-xl);
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-xl);
      }
      .cols {
        display: grid;
        grid-template-columns: minmax(0, 1.15fr) minmax(0, 1fr);
        gap: var(--boxel-sp-2xl);
        align-items: start;
      }
      .controls {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-sm);
        min-width: 0;
      }
      fieldset {
        border: 0;
        padding: 0;
        margin: 0;
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-xs);
        min-width: 0;
      }
      legend {
        font-weight: 600;
        padding: 0;
        margin-bottom: var(--boxel-sp-xs);
      }
      .strong {
        font-weight: 600;
      }
      .hint {
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .row {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xs);
        align-items: center;
      }
      .between {
        justify-content: space-between;
      }
      .own {
        display: grid;
        grid-template-columns: 1fr 1fr;
        gap: var(--boxel-sp-sm);
      }
      .own .hint {
        grid-column: 1 / -1;
      }
      .shape-icon {
        display: block;
        width: 2.25rem;
        height: 1.25rem;
        border: 2px solid currentColor;
        border-radius: 0;
      }
      .shape-icon[data-shape='rounded'] {
        border-radius: 0.375rem;
      }
      .shape-icon[data-shape='pill'] {
        border-radius: var(--boxel-border-radius-pill);
      }
      .shape-icon[data-shape='round'] {
        width: 1.5rem;
        height: 1.5rem;
        border-radius: var(--boxel-border-radius-pill);
      }
      .shape-icon[data-shape='slider'] {
        background: linear-gradient(90deg, currentColor 55%, transparent 55%);
      }
      .shape-icon[data-shape='flag'] {
        box-shadow: -6px 0 0 -1px currentColor;
      }
      /* Temporary: Pret UI Collapsible clips its content (overflow: hidden),
         which cuts the 5px selection and focus ring. Remove once Pret UI
         stops clipping an open Collapsible. */
      .switch-row {
        display: flex;
        gap: var(--boxel-sp-sm);
        align-items: flex-start;
      }
      .sub {
        font-size: var(--boxel-font-size-sm);
      }
      .stack {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-5xs);
      }
      .draft {
        display: flex;
        flex-direction: column;
        align-items: flex-start;
        gap: var(--boxel-sp-xs);
        padding: var(--boxel-sp);
        border-radius: var(--boxel-border-radius);
        background: var(--muted);
      }
      .result {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp);
        min-width: 0;
        position: sticky;
        top: calc(var(--shop-header-h, 0px) + var(--boxel-sp));
        /* a short screen scrolls the column itself, so the order buttons are never cut off (page chrome, so the viewport is the right measure) */
        max-height: calc(
          100dvh - var(--shop-header-h, 0px) - 2 * var(--boxel-sp)
        );
        overflow-y: auto;
      }
      .stage {
        position: relative;
        background: var(--muted);
        border-radius: var(--boxel-border-radius-xl);
        min-height: 18rem;
        display: grid;
        place-items: center;
        gap: var(--boxel-sp-sm);
        padding: var(--boxel-sp-lg);
      }
      .plate-wrap {
        position: relative;
        width: min(100%, 32rem);
      }
      /* product colors: shadows, track and tab below belong to the sign preview, same in light and dark */
      .plate-wrap img {
        display: block;
        width: 100%;
        height: auto;
        max-height: 16rem;
        object-fit: contain;
        filter: drop-shadow(0 1.5rem 1.75rem rgb(0 0 0 / 0.2));
      }
      /* under the plate, in the flow, so a big plate never runs under it */
      .cap {
        justify-self: start;
        font-size: var(--boxel-font-size-xs);
        font-weight: 600;
        padding: var(--boxel-sp-5xs) var(--boxel-sp-xs);
        border-radius: var(--boxel-border-radius-pill);
        background: var(--background);
      }
      .plate {
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        gap: var(--boxel-sp-sm);
        background: var(--plate-bg);
        color: var(--plate-ink);
        font-weight: 700;
        text-transform: uppercase;
        letter-spacing: 0.04em;
        filter: drop-shadow(0 1.5rem 1.75rem rgb(0 0 0 / 0.2));
      }
      .slider-plate {
        aspect-ratio: 9 / 5;
        border-radius: var(--boxel-border-radius-lg);
        font-size: var(--boxel-font-size);
        padding: var(--boxel-sp);
      }
      .track {
        position: relative;
        display: grid;
        grid-template-columns: 1fr 1fr;
        place-items: center;
        width: 75%;
        height: 3.25rem;
        border-radius: var(--boxel-border-radius);
        background: rgb(0 0 0 / 0.35);
        font-size: var(--boxel-font-size-md);
        overflow: hidden;
      }
      .tab {
        position: absolute;
        inset-block: 0;
        left: 50%;
        width: 50%;
        display: grid;
        place-items: center;
        border-radius: var(--boxel-border-radius-sm);
        background: var(--plate-ink);
        color: var(--plate-bg);
        box-shadow: -2px 0 6px rgb(0 0 0 / 0.35);
      }
      @media (prefers-reduced-motion: no-preference) {
        .tab {
          transition: left var(--boxel-transition);
        }
      }
      .track[data-out='true'] .tab {
        left: 0;
      }
      .flag {
        display: flex;
        align-items: center;
      }
      .bracket {
        width: 0.625rem;
        height: 7.5rem;
        border-radius: var(--boxel-border-radius-xs);
        background: var(--muted-foreground);
      }
      .flag-plate {
        flex: 1;
        aspect-ratio: 10 / 4;
        border-radius: 0 var(--boxel-border-radius) var(--boxel-border-radius) 0;
        font-size: var(--boxel-font-size);
        padding-inline: var(--boxel-sp);
        text-align: center;
      }
      .slide-label {
        font-weight: 600;
        margin-right: auto;
      }
      .set,
      .order {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-sm);
      }
      .buy {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        justify-content: flex-end;
        gap: var(--boxel-sp);
      }
      .price {
        font-family: var(--font-serif);
        font-weight: 800;
        font-size: var(--boxel-font-size-lg);
      }
      /* an estimate is a guide, not the price: the confirmed price takes the large style */
      .price.estimate {
        font-family: inherit;
        font-weight: 700;
        font-size: var(--boxel-font-size-lg);
      }
      /* one rhythm inside every step */
      .step {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp);
        padding: var(--boxel-sp-xs) var(--boxel-sp-xs) var(--boxel-sp-xs);
      }
      .step > .hint {
        margin: 0;
      }
      .logo-row {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-sm);
        padding: var(--boxel-sp-xs);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius-lg);
      }
      .logo-thumb {
        display: grid;
        place-items: center;
        width: 4rem;
        height: 2.75rem;
        padding: var(--boxel-sp-2xs);
        border-radius: var(--boxel-border-radius-sm);
      }
      .logo-thumb img {
        max-width: 100%;
        max-height: 100%;
      }
      .logo-text {
        display: flex;
        flex-direction: column;
        flex: 1;
        min-width: 0;
        overflow-wrap: break-word;
      }
      /* only the form and the result are columns; the phone bars' own parts take no cell */
      .cols > :not(.controls, .result, .mini, .dock) {
        display: none;
      }
      .step-head {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
        width: 100%;
        min-width: 0;
      }
      .step-name {
        font-size: var(--boxel-font-size);
        font-weight: 700;
      }
      .height {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-2xs);
      }
      .height-value {
        font-weight: 600;
        font-variant-numeric: tabular-nums;
      }
      .step-n {
        flex: none;
        display: grid;
        place-items: center;
        width: 1.5rem;
        height: 1.5rem;
        border-radius: var(--boxel-border-radius-pill);
        background: var(--foreground);
        color: var(--background);
        font-size: var(--boxel-font-size-xs);
      }
      .step-value {
        margin-inline-start: auto;
        font-weight: 400;
        font-size: var(--boxel-font-size-sm);
        color: var(--muted-foreground);
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
        min-width: 0;
      }
      .special-now {
        margin: 0;
      }
      .pair {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-lg);
      }
      .summary {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xs);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .order {
        padding: var(--boxel-sp);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius-lg);
      }
      .buy-box {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-sm);
        padding-top: var(--boxel-sp);
        border-top: 1px solid var(--border);
      }
      .buy-box .hint {
        margin: 0;
      }
      .cta-row {
        display: flex;
        gap: var(--boxel-sp-xs);
        align-items: center;
      }
      .main-cta {
        flex: 1;
      }
      .assure {
        display: flex;
        gap: var(--boxel-sp-2xs);
        margin: 0;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .assure-mark {
        color: var(--success-ink);
        font-weight: 700;
      }
      .buy-price {
        display: flex;
        flex-wrap: wrap;
        align-items: baseline;
        gap: var(--boxel-sp-xs);
        min-width: 0;
      }
      /* takes the room between the bookmark and the button, so it sits beside the bookmark */
      .dock-text {
        display: flex;
        flex: 1;
        flex-direction: column;
        min-width: 0;
        line-height: 1.3;
      }
      .order:focus {
        outline: none;
      }
      .ada-list {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-4xs);
        margin: 0;
        padding: 0;
        list-style: none;
        font-size: var(--boxel-font-size-sm);
      }
      .ada-list li {
        display: flex;
        gap: var(--boxel-sp-xs);
        align-items: baseline;
      }
      .ada-mark {
        color: var(--success-ink);
      }
      [data-ok='false'] .ada-mark {
        color: var(--destructive-ink);
        font-weight: 700;
      }
      .ada-value {
        margin-inline-start: auto;
        color: var(--muted-foreground);
        font-variant-numeric: tabular-nums;
      }
      .sr {
        position: absolute;
        width: 1px;
        height: 1px;
        overflow: hidden;
        clip-path: inset(50%);
      }
      /* phone only: the mini preview on top and the order bar at the bottom */
      .mini,
      .dock {
        display: none;
      }
      .mini-bar,
      .dock-bar {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-sm);
        padding: var(--boxel-sp-xs) var(--boxel-sp);
        background: var(--background);
      }
      .mini-bar {
        border-bottom: 1px solid var(--border);
      }
      .dock-bar {
        border-top: 1px solid var(--border);
      }
      .mini-thumb {
        width: 4.5rem;
        height: 2.75rem;
        object-fit: contain;
      }
      .mini-text {
        display: flex;
        flex-direction: column;
        min-width: 0;
      }
      @container (max-width: 56rem) {
        .cols {
          grid-template-columns: minmax(0, 1fr);
        }
        .result {
          position: static;
          max-height: none;
          overflow-y: visible;
        }
        .body {
          padding: var(--boxel-sp-lg) var(--boxel-sp);
        }
        .stage {
          min-height: 16rem;
        }
        .mini,
        .dock {
          display: block;
        }
        .mini {
          margin-inline: calc(-1 * var(--boxel-sp));
        }
        .dock {
          margin-inline: calc(-1 * var(--boxel-sp));
        }
      }
    </style>
  </template>

  // ---- small template helpers ----
  prevent = (e: Event) => e.preventDefault();
  isOwn = () => this.size === 'own';
  isOwnDiameter = () => this.diameter === 'own';
  get firstLine() {
    return this.lines[0] ?? '';
  }
  get lineCount() {
    return this.words.length === 1 ? 'one line' : `${this.words.length} lines`;
  }
  get fitTitle() {
    let [w, h] = this.dims;
    return `The words are too long for ${sizeLabel(w, h)}`;
  }
  get biggerLabel() {
    return this.biggerSize ? sizeLabel(...SIZES[this.biggerSize]) : '';
  }
  get contrastTitle() {
    return `${this.ink === 'light' ? 'Pale' : 'Dark'} letters on ${this.branded && !this.brandCustom ? 'your brand color' : this.colourway.name} are hard to read`;
  }
}

export class MakeYourOwn extends CardDef {
  static displayName = 'Make your own sign';
  static icon = PencilRulerIcon;
  static prefersWideFormat = true;

  @field name = contains(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: MakeYourOwn) {
      return this.name ?? 'Make your own sign';
    },
  });

  // "Design it for me": GPT 6 Luna, through OpenRouter with the key shared
  // into this realm, picks the page's choices from one sentence. Only the
  // sentence and the allowed values are sent.
  @operation static designFromIdea = {
    base: 'callApi',
    label: 'Design a sign from one sentence, with GPT 6 Luna',
    params: { request: StringField, choices: StringField },
    method: 'POST',
    url: 'https://openrouter.ai/api/v1/chat/completions',
    headers: {
      authorization: 'Bearer {{apiKey}}',
      'x-title': 'Tactile make your own',
    },
    json: {
      model: 'openai/gpt-6-luna',
      max_tokens: 1200,
      temperature: 0.4,
      response_format: { type: 'json_object' },
      messages: [
        { role: 'system', content: IDEA_PROMPT },
        { role: 'user', content: params('choices') },
        { role: 'user', content: params('request') },
      ],
    },
  } satisfies OperationDeclaration;

  static isolated = MakeYourOwnPage;
  static head = ShareHead;
}

// The designer's JSON answer, or null; a fenced or prefixed answer is read too.
function readIdea(content: string): Record<string, any> | null {
  let start = content.indexOf('{');
  let end = content.lastIndexOf('}');
  if (start < 0 || end <= start) return null;
  try {
    let picked = JSON.parse(content.slice(start, end + 1));
    return picked && typeof picked === 'object' && !Array.isArray(picked)
      ? picked
      : null;
  } catch {
    return null;
  }
}
