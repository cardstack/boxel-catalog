import { CardDef, Component, contains, field } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { schedule } from '@ember/runloop';
import { realmURL } from '@cardstack/runtime-common';
import BuildingIcon from '@cardstack/boxel-icons/building';
import { Button } from '@cardstack/pretui/components/button';
import { Input as TextInput } from '@cardstack/pretui/components/input';
import { IconButton } from '@cardstack/pretui/components/icon-button';
import XIcon from '@cardstack/boxel-icons/x';
import { Select } from '@cardstack/pretui/components/select';
import { Stepper } from '@cardstack/pretui/components/stepper';
import { Chip } from '@cardstack/pretui/components/chip';
import { Accordion } from '@cardstack/pretui/components/accordion';
import { Callout } from '@cardstack/pretui/components/callout';
import { PaletteGrid } from './ada/palette-grid';
import { Affix } from '@cardstack/pretui/components/affix';
import { Kbd } from '@cardstack/pretui/components/kbd';
import { InputGroup } from '@cardstack/pretui/components/input-group';
import { designPicture, svgUri, logoInColor } from './ada/sign-art';
import { signContrast, CONTRAST_MIN } from './ada/rules';
import { roomStyles, catalog, PALETTES, templateById } from './ada/templates';
import {
  cart,
  newLineId,
  designLine,
  saveDesignRecord,
  logoExtrasFrom,
  MOUNTINGS,
  type CartLine,
} from './ada/cart';
import { autoLogoSize } from './ada/layout';
import { onlyLogoFails } from './ada/checks';
import { LoadFonts } from './ada/fonts';
import { DocumentScroll } from './ada/document-scroll';
import { ShopHeader } from './ada/shop-header';
import { isShopOwner } from './ada/owner';
import { ShareHead } from './ada/share-head';
import { pageHref, liveHref, signHref } from './ada/routes';
import { PageIntro } from './ada/page-intro';
import { linePrice } from './ada/design-prices';
import { dollars } from './ada/pricing';
import {
  NO_BRAND,
  brandOptions,
  brands,
  brandPalette,
  brandPair,
  colorName,
  syncBrands,
  type BrandKit,
} from './ada/brand-lookup';
import { BrandBox } from './ada/brand-offer';
import { APP_ROOT, importModule } from './ada/realm-root';

const SKIP = 'Skip';
// Only styles that take a room name; restroom, exit and logo signs come from the shop.
// the style choices, from the shop's catalog
const signChoices = () => [
  ...roomStyles().map((t) => ({ value: t.id, label: t.label })),
  { value: SKIP, label: 'Skip this line' },
];

// a floor's named rooms; restroom, exit and stair signs come from the shop
const SAMPLE = [
  'Reception',
  '201 Conference Room',
  '202 Focus Room',
  '204 Wellness Room',
  'Kitchen',
  'Storage (2)',
].join('\n');

// The set's look is one of the filament pairs we print (PALETTES), the same grid as Make your own and the sign pages.
const FIRST_PAIR = 'dark-blue-ivory-white';

// each line's status: its chip, and the fix shown on the line
const STATUS: Record<
  string,
  { statusLabel: string; tone: string; fix: string }
> = {
  ok: { statusLabel: 'Passes ADA', tone: 'success', fix: '' },
  logo: {
    statusLabel: 'Logo doesn’t fit',
    tone: 'warning',
    fix: 'No size of this sign leaves the letters 5/8 in tall with your logo. Leave the logo off, or pick another sign.',
  },
  long: {
    statusLabel: 'Too long',
    tone: 'warning',
    fix: 'The name doesn’t fit this sign at any size. Shorten it, or pick another sign.',
  },
  unmatched: {
    statusLabel: 'No letters',
    tone: 'warning',
    fix: 'This room has no letters or numbers to put on a sign. Edit it, or skip it.',
  },
  skipped: { statusLabel: 'Skipped', tone: 'neutral', fix: '' },
  pending: { statusLabel: 'Checking…', tone: 'neutral', fix: '' },
  blank: { statusLabel: 'Empty', tone: 'neutral', fix: '' },
};

interface Match {
  line: string;
  sign: string;
  qty: number;
}

const QTY_RE = /\((\d+)\)\s*$/;

// Every room starts as the first style that takes a room name; the shopper
// changes it per line or skips the line.
// A line with no letter or digit can't be a room name: it starts skipped and shows as unmatched.
const READABLE_RE = /[\p{L}\p{N}]/u;
function match(line: string): Match {
  let sign = READABLE_RE.test(roomName(line))
    ? (roomStyles()[0]?.id ?? SKIP)
    : SKIP;
  return { line, sign, qty: Number(line.match(QTY_RE)?.[1] ?? 1) };
}
// The words that go on the sign: the line without its count.
function roomName(line: string) {
  return line.replace(QTY_RE, '').trim();
}
console.assert(
  roomName('Exit (3)') === 'Exit' &&
    match('Exit (3)').qty === 3 &&
    match('204').sign === (roomStyles()[0]?.id ?? SKIP) &&
    match('#?! (2)').sign === SKIP,
  'team match',
);

// The sign builder (three.js, braille) loads only when signs go in the cart.
let enginePromise: Promise<any> | undefined;
function loadEngine() {
  enginePromise ??= importModule(new URL('ada/engine', APP_ROOT).href);
  return enginePromise!;
}

// one line's sign, from the same check Add to cart uses
interface LineCheck {
  state: 'ok' | 'logo' | 'long';
  picture?: string;
  size?: string;
  cents?: number;
  // what Add to cart needs from a sign that passed
  made?: {
    d: any;
    source: string;
    params: Record<string, unknown>;
    logoSize?: string;
    templateId: string;
  };
}

class TeamOrderPage extends Component<typeof TeamOrder> {
  // the room list: one row each, edited in place; the empty "Add a room…" row is the draft
  @tracked rooms: { id: string; line: string }[] = [];
  @tracked draft = '';
  // several lines pasted into the new row wait there, one room each, until Add
  @tracked draftLines: string[] = [];
  // the sign the new row's text would make, while typing
  @tracked draftPicture = '';
  // rows just added: a short highlight
  @tracked justAdded: string[] = [];
  // what Add just did, for screen readers
  @tracked addedNote = '';
  // signs just added: the order card shows the way to checkout
  @tracked addedSigns = 0;
  @tracked picks: Record<string, string> = {};
  @tracked qtys: Record<string, number> = {};
  // a filament pair's id (PALETTES)
  @tracked look = FIRST_PAIR;
  // lines the shopper took the brand's logo off
  @tracked noLogo: Record<string, boolean> = {};
  @tracked closedSteps: string[] = [];
  // each line's check, keyed by what it was checked with
  @tracked checks: Record<string, LineCheck> = {};
  get signs() {
    return signChoices();
  }

  // the shop owner (may edit this card) sees the owner view, never a shopper's cart
  get owner() {
    return isShopOwner(this.args.model, this.args.context);
  }
  get realm(): string {
    return (this.args.model as any)[realmURL]?.href ?? APP_ROOT;
  }
  get brandKitHref() {
    return pageHref(this.realm, 'brand');
  }

  // ---- the rows ----
  // a line's check key: what changes its sign
  private checkKey(name: string, sign: string, logo: boolean) {
    return JSON.stringify([
      name,
      sign,
      this.palette.backingColor,
      this.palette.raisedColor,
      logo ? this.brandLogo?.svg?.length : 0,
    ]);
  }
  get rows() {
    return this.rooms.map(({ id: key, line }) => {
      let m = match(line);
      let pick = this.picks[key];
      let sign = pick ?? m.sign;
      let skipped = sign === SKIP;
      let unmatched = m.sign === SKIP && !pick;
      let logo = Boolean(this.brandLogo) && !this.noLogo[key];
      let check = skipped
        ? undefined
        : this.checks[this.checkKey(roomName(line), sign, logo)];
      let blank = !roomName(line);
      let state = blank
        ? 'blank'
        : unmatched
          ? 'unmatched'
          : skipped
            ? 'skipped'
            : (check?.state ?? 'pending');
      let style = templateById(sign)?.label ?? '';
      return {
        ...m,
        key,
        sign,
        skipped,
        unmatched,
        logo,
        check,
        state,
        name: roomName(line),
        qty: this.qtys[key] ?? m.qty,
        ready: state === 'ok',
        needs: state === 'logo' || state === 'long' || state === 'unmatched',
        detail: [style, check?.size, logo ? 'with your logo' : '']
          .filter(Boolean)
          .join(' · '),
        ...STATUS[state],
      };
    });
  }
  // rows with a name: an emptied row being retyped doesn't count
  get filled() {
    return this.rows.filter((r) => r.state !== 'blank');
  }
  get hasRows() {
    return this.filled.length > 0;
  }
  sum = (rows: { qty: number }[]) => rows.reduce((n, r) => n + r.qty, 0);
  get readyRows() {
    return this.rows.filter((r) => r.ready);
  }
  get readySigns() {
    return this.sum(this.readyRows);
  }
  get priceHint() {
    return this.readyCents
      ? `${dollars(this.readyCents)} for the signs · mounting and delivery at checkout`
      : 'Add rooms to see the price';
  }
  // the signs alone, before mounting and delivery, which checkout adds
  get readyCents() {
    return this.readyRows.reduce(
      (n, r) =>
        n + (Number(r.qty) || 0) * (Number((r.check as any)?.cents) || 0),
      0,
    );
  }
  get needCount() {
    return this.rows.filter((r) => r.needs).length;
  }
  get firstNeed() {
    return this.rows.find((r) => r.needs);
  }
  get needLink() {
    return `${this.needCount} ${this.needCount === 1 ? 'needs' : 'need'} a fix`;
  }
  get pendingCount() {
    return this.rows.filter((r) => r.state === 'pending').length;
  }
  get announcement() {
    let rooms = this.filled.length;
    let signs = this.readySigns;
    return this.hasRows
      ? `${rooms} ${rooms === 1 ? 'room' : 'rooms'}, ${signs} ${signs === 1 ? 'sign' : 'signs'} ready${this.needCount ? `, ${this.needCount} need a fix` : ''}`
      : '';
  }

  // ---- the order: the check, a count per style and size, the button ----
  get verdict() {
    if (this.pendingCount)
      return {
        tone: 'info' as const,
        title: `Checking ${this.pendingCount} ${this.pendingCount === 1 ? 'sign' : 'signs'}…`,
      };
    if (this.needCount)
      return {
        tone: 'danger' as const,
        title: `${this.needCount} ${this.needCount === 1 ? 'room needs' : 'rooms need'} a fix`,
      };
    return {
      tone: 'success' as const,
      title: `All ${this.readyRows.length} rooms ready`,
    };
  }
  get gates() {
    let unmatched = this.rows.filter((r) => r.unmatched).length;
    let logo = this.rows.filter((r) => r.state === 'logo').length;
    let long = this.rows.filter((r) => r.state === 'long').length;
    let gates = [
      {
        name: unmatched
          ? `${unmatched} ${unmatched === 1 ? 'room has' : 'rooms have'} no letters to put on a sign`
          : `${this.filled.filter((r) => !r.skipped).length} rooms matched to a sign`,
        ok: !unmatched,
      },
      { name: this.contrastText, ok: this.contrastOk },
    ];
    if (logo)
      gates.push({
        name: `${logo} ${logo === 1 ? 'sign’s' : 'signs’'} logo doesn’t fit`,
        ok: false,
      });
    if (long)
      gates.push({
        name: `${long} ${long === 1 ? 'name is' : 'names are'} too long for its sign`,
        ok: false,
      });
    return gates;
  }
  get contrastOk() {
    return (
      signContrast(this.palette.backingColor, this.palette.raisedColor) >=
      CONTRAST_MIN
    );
  }
  get contrastText() {
    let pct = Math.round(
      signContrast(this.palette.backingColor, this.palette.raisedColor) * 100,
    );
    return `Colors contrast ${pct}%, needs ${Math.round(CONTRAST_MIN * 100)}%`;
  }
  get tally() {
    let groups = new Map<string, number>();
    for (let r of this.readyRows) {
      let k = `${templateById(r.sign)?.label ?? ''}, ${r.check?.size ?? ''}`;
      groups.set(k, (groups.get(k) ?? 0) + r.qty);
    }
    return [...groups].map(([label, qty]) => ({ label, qty }));
  }
  // the button names the signs it adds, or why it can't yet
  get addLabel() {
    if (!this.hasRows) return 'Add a room first';
    if (this.pendingCount) return 'Checking your signs…';
    if (!this.readyRows.length)
      return this.needCount
        ? `Fix ${this.needCount} ${this.needCount === 1 ? 'room' : 'rooms'} first`
        : 'Pick a sign for a room first';
    let signs = `${this.readySigns} ${this.partial ? 'ready ' : ''}${this.readySigns === 1 ? 'sign' : 'signs'}`;
    return `Add ${signs} to cart`;
  }
  // some rooms pass and some need a fix: the button adds the ready ones
  get partial() {
    return this.readyRows.length > 0 && this.needCount > 0;
  }
  get addedTitle() {
    return `${this.addedSigns} ${this.addedSigns === 1 ? 'sign is' : 'signs are'} in your cart`;
  }
  get addDisabled() {
    return !this.readyRows.length || this.pendingCount > 0;
  }
  get countText() {
    return `${this.readySigns} ${this.readySigns === 1 ? 'sign' : 'signs'}`;
  }
  get setMates() {
    return [
      {
        label: 'All-gender restroom',
        href: signHref(this.realm, 'restroom-all-gender'),
      },
      { label: 'Exit', href: signHref(this.realm, 'exit') },
      { label: 'Stairs', href: signHref(this.realm, 'stairs') },
    ];
  }

  // ---- each step's value beside its title ----
  get roomsValue() {
    let n = this.filled.length;
    return n ? `${n} ${n === 1 ? 'room' : 'rooms'}` : 'No rooms yet';
  }
  get lookValue() {
    return this.brandColors
      ? `${this.brand!.name} · ${this.pair.label}`
      : this.pair.label;
  }
  get needLabel() {
    return `${this.needCount} to fix`;
  }
  stepOpen = (step: string) => !this.closedSteps.includes(step);
  toggleStep = (step: string) => {
    this.closedSteps = this.stepOpen(step)
      ? [...this.closedSteps, step]
      : this.closedSteps.filter((x) => x !== step);
  };

  // the pair on the set: the brand's closest pair, or the pair picked
  get pair() {
    let kit = this.brandColors ? this.brand : null;
    let fromBrand = kit ? brandPair(kit.colors ?? {}, kit.picked) : null;
    return (
      fromBrand ??
      PALETTES.find((p) => p.id === this.look) ??
      PALETTES.find((p) => p.id === FIRST_PAIR)!
    );
  }
  get palette() {
    let p = this.pair;
    return {
      backingColor: p.backingColor,
      raisedColor: p.raisedColor,
      inlayColor: p.inlayColor,
    };
  }
  get palettes() {
    let id = this.pair.id;
    return PALETTES.map((p) => ({ ...p, active: p.id === id }));
  }

  // ---- the shopper's brand: one brand for the whole set ----
  constructor(owner: any, args: any) {
    super(owner, args);
    if (!this.owner) syncBrands().then(() => this.scheduleCheck());
  }
  // the brand's id, NO_BRAND, or '' for the brand ticked "Use on new signs"
  @tracked brandUse = '';
  // a look of the shop's own picked while branded: the logo stays
  @tracked brandCustom = false;
  // the brand the set wears
  get brand(): BrandKit | null {
    if (this.owner || this.brandUse === NO_BRAND) return null;
    return this.brandUse ? brands.byId(this.brandUse) : brands.useOnNew;
  }
  get brandColors() {
    return Boolean(this.brand) && !this.brandCustom;
  }
  get brandChoices() {
    return brandOptions(this.brand);
  }
  get brandChoice() {
    return this.brand?.id ?? NO_BRAND;
  }
  get brandSuggestion() {
    let kit = this.brand;
    return kit ? brandPalette(kit.colors ?? {}, kit.picked) : null;
  }
  get lettering() {
    let s = this.brandColors ? this.brandSuggestion : null;
    let p = this.pair;
    return s
      ? {
          plate: p.backingColor,
          letters: p.raisedColor,
          name: colorName(p.raisedColor),
          passes: s.passes,
          brandHex: s.brandHex,
          plateName: colorName(p.backingColor),
          matches: s.matches,
        }
      : null;
  }
  // the brand's logo on every sign of the set, also with the shop's own colors
  get brandLogo() {
    let svg = this.brand?.logoSvg;
    return svg
      ? {
          svg,
          mode: 'flush',
          size: 'm',
          color: this.brandSuggestion?.logoColor ?? null,
        }
      : null;
  }
  get brandSelectOptions() {
    return this.brandChoices.map((o) => ({ value: o.value, label: o.label }));
  }
  // what the brand does to these signs, in one line (as Make your own)
  // the brand box takes the sign color of the pair on the sign
  get brandTint() {
    return this.pair.backingColor;
  }
  // what the brand card shows
  get brandName() {
    return this.brand?.name ?? '';
  }
  get brandPairLabel() {
    return this.pair.label;
  }
  get brandPlate() {
    return this.palette.backingColor;
  }
  get brandLetters() {
    return this.palette.raisedColor;
  }
  // the brand's logo as it prints: in its one color, on the card's mark
  get brandMark() {
    let svg = this.brand?.logoSvg;
    return svg
      ? svgUri(
          logoInColor(
            svg,
            this.brandSuggestion?.logoColor ?? this.palette.raisedColor,
          ),
        )
      : '';
  }
  get brandNote() {
    if (!this.brand) return 'No brand: pick any pair below.';
    let name = this.brand.name;
    let logo = Boolean(this.brand.logoSvg);
    if (this.brandCustom)
      return `Our colors${logo ? `, with the ${name} logo` : ''}.`;
    return `The pair closest to ${name}${logo ? ', with its logo' : ''}.`;
  }
  pickBrand = (value: string) => {
    this.brandUse = value;
    this.brandCustom = false;
    this.changed();
  };

  // ── the check: every line is built as Add to cart builds it, as the list changes ──
  private checkGen = 0;
  private checkTimer: ReturnType<typeof setTimeout> | undefined;
  private checkDone: Promise<void> = Promise.resolve();
  scheduleCheck = () => {
    clearTimeout(this.checkTimer);
    // shortcut: each line builds its sign in the browser, one after another; a very long list checks slowly, batch it if floors grow past ~50 rooms
    this.checkTimer = setTimeout(
      () => (this.checkDone = this.runChecks()),
      350,
    );
  };
  private async runChecks() {
    let gen = ++this.checkGen;
    let todo = this.rows.filter((r) => !r.skipped && !r.check);
    if (!todo.length) return;
    try {
      let engine = await loadEngine();
      for (let r of todo) {
        if (gen !== this.checkGen || this.isDestroying) return;
        let key = this.checkKey(r.name, r.sign, r.logo);
        if (this.checks[key]) continue;
        let result = await this.checkLine(
          engine,
          r.name,
          r.sign,
          r.logo ? this.brandLogo : null,
        );
        if (gen !== this.checkGen || this.isDestroying) return;
        this.checks = { ...this.checks, [key]: result };
      }
    } catch (e) {
      // the engine didn't load: the lines stay "Checking…" and Add stays off
      console.error(e);
    }
  }
  // The style's first size, then its larger sizes, then smaller letters: the first that passes ADA.
  private async checkLine(
    engine: any,
    name: string,
    sign: string,
    logo: {
      svg: string;
      mode: string;
      size: string;
      color: string | null;
    } | null,
  ): Promise<LineCheck> {
    await catalog.load();
    let t = templateById(sign);
    if (!t) throw new Error('That sign style isn’t in the shop.');
    let source = engine.starterProgram(t.id);
    let tries = [
      ...t.variants.map((v) => ({ size: v.label })),
      ...t.variants.map((v) => ({ size: v.label, letterSize: 'Small' })),
    ];
    let colors = this.palette;
    let params: Record<string, unknown> = {};
    let d: any = null;
    let logoSize = logo?.size;
    let heldByLogo = false;
    let build = (size?: string) =>
      engine.designFromProgram(
        source,
        { ...params, __style: t.id },
        colors,
        (logo
          ? logoExtrasFrom(logo.svg, logo.mode, size, logo.color)
          : {}) as any,
        true,
      );
    for (let extra of tries) {
      params = { [t.roomParam!]: name, ...extra };
      logoSize = logo?.size;
      d = (await build(logoSize)).design;
      // the kit's logo takes the largest size that fits this sign, as on a sign page (layout.ts autoLogoSize)
      let best =
        logo && d?.layout.logo
          ? autoLogoSize(d.layout.logo.fitting, 'auto')
          : null;
      if (best && best !== logoSize) {
        logoSize = best;
        d = (await build(logoSize)).design;
      }
      if (d?.ready) break;
      if (d && onlyLogoFails(d.gates)) heldByLogo = true;
    }
    let line = d
      ? designLine({
          design: d,
          source,
          params,
          designId: 'preview',
          sku: t.id,
          skuRevision: 1,
          title: `${name} sign`,
          templateLabel: t.label,
          template: t.id,
          logo: logo ? { ...logo, size: logoSize ?? logo.size } : undefined,
        })
      : null;
    let picture = line ? designPicture(line) : undefined;
    // what one of these costs: its Stripe Price, as the cart charges it
    let cents = line ? (linePrice(line).price?.amount ?? line.priceCents) : 0;
    if (d?.ready)
      return {
        state: 'ok',
        picture,
        size: line!.variantLabel,
        cents,
        made: { d, source, params, logoSize, templateId: t.id },
      };
    return { state: heldByLogo ? 'logo' : 'long', picture };
  }

  // ── into the cart: the lines that passed, built by the check ──
  shop = cart.load();
  @tracked adding = false;
  @tracked addError = '';
  liveTeam = liveHref('team');
  // the owner previews only: no cart or design records
  addAll = async () => {
    if (this.owner || this.adding) return;
    this.adding = true;
    this.addError = '';
    try {
      await this.checkDone;
      let logo = this.brandLogo;
      let revisions: Record<string, number> = {};
      let made: CartLine[] = [];
      for (let r of this.readyRows) {
        let m = r.check!.made!;
        let t = templateById(m.templateId);
        if (!t) throw new Error('That sign style isn’t in the shop.');
        revisions[t.id] ??= await this.revisionOfStyle(t.id);
        let designId = `d-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 7)}`;
        made.push({
          ...designLine({
            design: m.d,
            source: m.source,
            params: m.params,
            designId,
            sku: t.id,
            skuRevision: revisions[t.id],
            title: `${r.name} sign`,
            templateLabel: t.label,
            template: t.id,
            logo:
              r.logo && logo
                ? { ...logo, size: m.logoSize ?? logo.size }
                : undefined,
            brand: this.brand?.name,
          }),
          id: newLineId(),
          qty: r.qty,
          location: r.name,
          mounting: MOUNTINGS[0],
          addedAt: new Date().toISOString(),
        });
      }
      for (let line of made) {
        this.keepDesign(line);
        this.shop.add(line);
        let note = `Added from a team order, ${line.templateLabel}`;
        saveDesignRecord(line, [{ rev: '1', note, at: line.addedAt }])
          .then((saved) =>
            this.shop.update(line.id, {
              designUrl: saved.url,
              designRevision: saved.revision,
            }),
          )
          // the cart keeps the full design; the record is tried again next time
          .catch((e) => console.error(e));
      }
      // the header's cart drawer shows what was added: the one confirmation
      if (made.length) this.shop.drawerOpen = true;
      this.addedSigns = made.reduce((n, l) => n + l.qty, 0);
    } catch (err: any) {
      this.addError = String(err?.message ?? err);
    } finally {
      this.adding = false;
    }
  };

  // Each sign is a design of its own, so it opens in the style editor later
  // and shows under the shopper's designs.
  private keepDesign(line: CartLine) {
    try {
      globalThis.localStorage?.setItem(
        `tactile:design:${line.designId}`,
        JSON.stringify({
          template: line.template,
          source: line.source,
          paramValues: line.paramValues,
          backingColor: line.backingColor,
          raisedColor: line.raisedColor,
          inlayColor: line.inlayColor,
          logoSvg: line.logoSvg,
          logoMode: line.logoMode,
          logoSize: line.logoSize,
          logoColor: line.logoColor,
          // the kit as it was, and that the shopper chose it: the design reopens wearing the brand
          ...(this.brand
            ? {
                brandUse: this.brand.id,
                brandKit: JSON.stringify(this.brand),
                brandCustom: this.brandCustom,
                brandLogo: Boolean(line.logoSvg),
              }
            : {}),
          versions: [
            {
              v: 1,
              minor: 0,
              at: line.addedAt,
              note: 'Added from a team order',
              values: line.paramValues,
            },
          ],
          sku: line.sku,
          skuRevision: line.skuRevision,
          designId: line.designId,
          title: line.title,
        }),
      );
      let index = JSON.parse(
        globalThis.localStorage?.getItem('tactile:designs') ?? '[]',
      );
      index.unshift({
        id: line.designId,
        sku: line.sku,
        title: line.title,
        at: line.addedAt,
      });
      globalThis.localStorage?.setItem(
        'tactile:designs',
        JSON.stringify(index.slice(0, 40)),
      );
    } catch {
      // storage unavailable: the cart line still holds the whole design
    }
  }

  private async revisionOfStyle(id: string): Promise<number> {
    try {
      let response = await globalThis.fetch(
        new URL(`AdaSign/${id}`, APP_ROOT).href,
        { headers: { Accept: 'application/vnd.card+json' } },
      );
      let versions = response.ok
        ? (await response.json())?.data?.attributes?.versions
        : [];
      return (
        (Array.isArray(versions) ? versions : []).reduce(
          (m: number, v: any) => Math.max(m, Number(v?.v) || 0),
          0,
        ) || 1
      );
    } catch {
      return 1;
    }
  }

  // ── editing the list in place ──
  private newId = () =>
    `r-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 6)}`;
  // a pasted block is one room per line; copied spreadsheet columns keep their first column
  private splitLines = (text: string) =>
    text
      .split(/\r?\n/)
      .map((l) => l.split('\t')[0].trim())
      .filter(Boolean);
  private changed() {
    this.addedSigns = 0;
    this.scheduleCheck();
  }
  // focus a row's name (or the "Add a room…" row) once it has rendered
  private focusRoom(id: string) {
    let selector = id === 'draft' ? '#team-add' : `[data-room-input="${id}"]`;
    // eslint-disable-next-line ember/no-runloop -- focus moves once the re-render lands
    schedule('afterRender', () =>
      (
        globalThis.document?.querySelector(selector) as HTMLInputElement | null
      )?.focus(),
    );
  }
  private insertAt(index: number, lines: string[]) {
    let next = [...this.rooms];
    next.splice(index, 0, ...lines.map((line) => ({ id: this.newId(), line })));
    this.rooms = next;
    this.changed();
  }
  setRoom = (id: string, line: string) => {
    this.rooms = this.rooms.map((r) => (r.id === id ? { ...r, line } : r));
    this.changed();
  };
  setDraft = (v: string) => {
    this.draft = v;
    this.draftLines = [];
    this.previewDraft();
  };
  get draftCount() {
    return this.draftLines.length || (this.draft.trim() ? 1 : 0);
  }
  get addLineLabel() {
    return this.draftLines.length > 1
      ? `Add ${this.draftLines.length} rooms`
      : 'Add';
  }
  // the dashed box shows the typed room's sign, built as a row's is
  private previewTimer: ReturnType<typeof setTimeout> | undefined;
  private previewDraft() {
    clearTimeout(this.previewTimer);
    let text = this.draftLines[0] ?? this.draft;
    let m = match(text.trim());
    if (!text.trim() || m.sign === SKIP) {
      this.draftPicture = '';
      return;
    }
    this.previewTimer = setTimeout(async () => {
      try {
        let engine = await loadEngine();
        let result = await this.checkLine(
          engine,
          roomName(text.trim()),
          m.sign,
          this.brandLogo,
        );
        if ((this.draftLines[0] ?? this.draft) === text)
          this.draftPicture = result.picture ?? '';
      } catch {
        // no preview: the row still adds
      }
    }, 350);
  }
  // Add (or Enter): the typed room, or every pasted line, become rows; the field clears and keeps focus
  commitDraft = () => {
    let lines = this.draftLines.length
      ? this.draftLines
      : this.draft.trim()
        ? [this.draft.trim()]
        : [];
    if (!lines.length) return;
    let start = this.rooms.length;
    this.insertAt(start, lines);
    let ids = this.rooms.slice(start).map((r) => r.id);
    this.justAdded = ids;
    setTimeout(() => {
      if (!this.isDestroying) this.justAdded = [];
    }, 1600);
    let total = this.rooms.filter((r) => r.line.trim()).length;
    this.addedNote =
      lines.length > 1
        ? `Added ${lines.length} rooms`
        : `Added ${roomName(lines[0])} · ${total} ${total === 1 ? 'room' : 'rooms'}`;
    this.draft = '';
    this.draftLines = [];
    this.draftPicture = '';
    this.focusRoom('draft');
  };
  isNew = (id: string) => this.justAdded.includes(id);
  removeRoom = (id: string) => {
    let i = this.rooms.findIndex((r) => r.id === id);
    this.rooms = this.rooms.filter((r) => r.id !== id);
    this.changed();
    return i;
  };
  // Enter moves on (or commits the new row), Backspace on an empty row removes it, ↑/↓ move between rows
  roomKey = (id: string, e: KeyboardEvent) => {
    if ((e.target as HTMLElement).tagName !== 'INPUT') return;
    let ids = [...this.rooms.map((r) => r.id), 'draft'];
    let i = ids.indexOf(id);
    let value = (e.target as HTMLInputElement).value;
    if (e.key === 'Enter') {
      e.preventDefault();
      if (id === 'draft') this.commitDraft();
      else this.focusRoom(ids[i + 1]);
    } else if (e.key === 'Backspace' && !value && id !== 'draft') {
      e.preventDefault();
      this.removeRoom(id);
      this.focusRoom(ids[i - 1] ?? 'draft');
    } else if (e.key === 'ArrowUp' && i > 0) {
      e.preventDefault();
      this.focusRoom(ids[i - 1]);
    } else if (e.key === 'ArrowDown' && i < ids.length - 1) {
      e.preventDefault();
      this.focusRoom(ids[i + 1]);
    }
  };
  // several lines pasted into a row become rows of their own, from that point
  roomPaste = (id: string, e: ClipboardEvent) => {
    if ((e.target as HTMLElement).tagName !== 'INPUT') return;
    let text = e.clipboardData?.getData('text') ?? '';
    if (!/[\r\n]/.test(text)) return;
    e.preventDefault();
    let lines = this.splitLines(text);
    if (!lines.length) return;
    if (id === 'draft') {
      this.draft = lines.join(', ');
      this.draftLines = lines;
      this.previewDraft();
      return;
    }
    let i = this.rooms.findIndex((r) => r.id === id);
    if (!this.rooms[i].line.trim()) {
      this.setRoom(id, lines.shift()!);
    }
    this.insertAt(i + 1, lines);
  };
  removeAndFocus = (id: string) => {
    let i = this.removeRoom(id);
    this.focusRoom(this.rooms[i]?.id ?? 'draft');
  };
  useSample = () => {
    this.insertAt(this.rooms.length, this.splitLines(SAMPLE));
  };
  startOver = () => {
    this.rooms = [];
    this.draft = '';
    this.picks = {};
    this.qtys = {};
    this.noLogo = {};
    this.addedSigns = 0;
    this.focusRoom('draft');
  };
  // "N needs a fix": to the first failing row's name
  goToFix = () => {
    let r = this.firstNeed;
    if (!r) return;
    globalThis.document
      ?.querySelector(`[data-room-input="${r.key}"]`)
      ?.scrollIntoView({ block: 'center' });
    this.focusRoom(r.key);
  };
  get checkoutHref() {
    return pageHref(this.realm, 'checkout');
  }
  pick = (key: string, v?: string) => {
    if (!v) return;
    this.picks = { ...this.picks, [key]: v };
    this.changed();
  };
  setQty = (key: string, v: number | null) => {
    this.qtys = { ...this.qtys, [key]: Math.max(1, v ?? 1) };
    this.addedSigns = 0;
  };
  setLook = (id: string) => {
    this.look = id;
    // a look of the shop's own on a branded set: the logo stays
    if (this.brand) this.brandCustom = true;
    this.changed();
  };
  leaveLogoOff = (key: string) => {
    this.noLogo = { ...this.noLogo, [key]: true };
    this.changed();
  };
  prevent = (e: Event) => e.preventDefault();

  <template>
    <div class='team' {{LoadFonts}} {{DocumentScroll}}>
      <ShopHeader @realm={{this.realm}} @current='team' @owner={{this.owner}} />

      <main class='body'>
        <PageIntro
          @title='Sign a whole floor from your room list'
          @lede='Paste the list you already have. Every room gets its own sign, in one look.'
        />
        <p class='sr' role='status'>{{this.announcement}}</p>
        <p class='sr' role='status'>{{this.addedNote}}</p>

        <div class='cols'>
          <form
            class='steps'
            aria-label='Your floor'
            {{on 'submit' this.prevent}}
          >
            <Accordion @displayContainer={{true}} as |A|>
              <A.Item
                @id='team-step-rooms'
                @isOpen={{this.stepOpen 'rooms'}}
                @onClick={{fn this.toggleStep 'rooms'}}
              >
                <:title><span class='step-head'><span
                      class='step-n'
                      aria-hidden='true'
                    >1</span><span class='step-name'>Your rooms</span>{{#if
                      this.needCount
                    }}<Chip
                        @tone='danger'
                        @label={{this.needLabel}}
                      />{{/if}}<span
                      class='step-value'
                    >{{this.roomsValue}}</span></span></:title>
                <:content>
                  <div class='step'>
                    <div class='stack'>
                      <p class='sub' id='team-rooms-label'>Your room list</p>
                      <div class='row between'>
                        <p class='hint' id='team-rooms-hint'>One room per line:
                          type a room and press Enter or Add. Paste a column
                          from a spreadsheet to add many at once. Add (2) for
                          two of the same sign.</p>
                        {{#unless this.hasRows}}<Button
                            @appearance='outlined'
                            @size='s'
                            {{on 'click' this.useSample}}
                          >Try a sample floor</Button>{{/unless}}
                      </div>
                    </div>
                    <ul
                      class='lines'
                      aria-labelledby='team-rooms-label'
                      aria-describedby='team-rooms-hint'
                    >
                      {{#each this.rows key='key' as |r|}}
                        <li
                          class='line'
                          data-needs={{if r.needs 'true'}}
                          data-new={{if (this.isNew r.key) 'true'}}
                        >
                          <span class='thumb'>{{#if r.check.picture}}<img
                                src={{r.check.picture}}
                                alt=''
                              />{{/if}}</span>
                          <span class='name'>
                            <TextInput
                              @value={{r.line}}
                              @onInput={{fn this.setRoom r.key}}
                              aria-label='Room name'
                              data-room-input={{r.key}}
                              {{on 'keydown' (fn this.roomKey r.key)}}
                              {{on 'paste' (fn this.roomPaste r.key)}}
                            />
                            <span class='meta'><Chip
                                @tone={{r.tone}}
                                @label={{r.statusLabel}}
                              />{{#if r.check.size}}<span
                                  class='hint'
                                >{{r.check.size}}{{if
                                    r.logo
                                    ' · with your logo'
                                  }}</span>{{/if}}</span>
                          </span>
                          <span class='style'><Select
                              @label='Sign for {{r.name}}'
                              @options={{this.signs}}
                              @value={{r.sign}}
                              @onValueChange={{fn this.pick r.key}}
                            /></span>
                          <span class='qty'><label
                              class='sr'
                              for='team-qty-{{r.key}}'
                            >How many for {{r.name}}</label><Stepper
                              @controlId='team-qty-{{r.key}}'
                              @value={{r.qty}}
                              @min={{1}}
                              @max={{999}}
                              @onValueChange={{fn this.setQty r.key}}
                              role='group'
                              aria-label='How many for {{r.name}}'
                            /></span>
                          <IconButton
                            class='remove'
                            @label='Remove {{r.name}}'
                            @icon={{XIcon}}
                            @appearance='plain'
                            @size='s'
                            {{on 'click' (fn this.removeAndFocus r.key)}}
                          />
                          {{#if r.needs}}
                            <Callout class='fix' @tone='warning'>
                              <:default>{{r.fix}}</:default>
                              <:action>
                                {{#if (this.isLogo r.state)}}<Button
                                    @appearance='outlined'
                                    @size='s'
                                    {{on 'click' (fn this.leaveLogoOff r.key)}}
                                  >Leave the logo off</Button>{{/if}}
                              </:action>
                            </Callout>
                          {{/if}}
                        </li>
                      {{/each}}
                      <li class='line add'>
                        <span class='thumb' aria-hidden='true'>{{#if
                            this.draftPicture
                          }}<img
                              src={{this.draftPicture}}
                              alt=''
                            />{{else}}<span class='plus'>+</span>{{/if}}</span>
                        <span class='name'>
                          <label class='sr' for='team-add'>Add a room</label>
                          {{! the Enter pill and Add sit inside the field, at its end; the input's keys and paste bubble to the group }}
                          <InputGroup
                            @controlId='team-add'
                            @value={{this.draft}}
                            @onInput={{this.setDraft}}
                            @placeholder='Add a room…'
                            {{on 'keydown' (fn this.roomKey 'draft')}}
                            {{on 'paste' (fn this.roomPaste 'draft')}}
                          >
                            <:after as |Accessories|>
                              <Kbd
                                class='enter'
                                data-ready={{if this.draftCount 'true'}}
                                @value='Enter'
                              />
                              <Accessories.Button
                                @kind={{if
                                  this.draftCount
                                  'primary'
                                  'secondary'
                                }}
                                @disabled={{if this.draftCount false true}}
                                {{on 'click' this.commitDraft}}
                              >{{this.addLineLabel}}</Accessories.Button>
                            </:after>
                          </InputGroup>
                        </span>
                      </li>
                    </ul>
                  </div>
                </:content>
              </A.Item>
            </Accordion>

            <Accordion @displayContainer={{true}} as |A|>
              <A.Item
                @id='team-step-look'
                @isOpen={{this.stepOpen 'look'}}
                @onClick={{fn this.toggleStep 'look'}}
              >
                <:title><span class='step-head'><span
                      class='step-n'
                      aria-hidden='true'
                    >2</span><span class='step-name'>One look for the set</span><span
                      class='step-value'
                    >{{this.lookValue}}</span></span></:title>
                <:content>
                  <div class='step'>
                    <p class='sub' id='team-colors'>Colors</p>
                    {{#unless this.owner}}
                      <BrandBox
                        @options={{this.brandSelectOptions}}
                        @value={{this.brandChoice}}
                        @onPick={{this.pickBrand}}
                        @on={{this.brandColors}}
                        @manageHref={{this.brandKitHref}}
                        @brandName={{this.brandName}}
                        @logo={{this.brandMark}}
                        @pairLabel={{this.brandPairLabel}}
                        @plate={{this.brandPlate}}
                        @letters={{this.brandLetters}}
                        @tint={{this.brandTint}}
                        @lettering={{this.lettering}}
                      />
                    {{/unless}}
                    <p class='hint'>Matte filament pairs we print with. Every
                      one is easy to read.</p>
                    <PaletteGrid
                      @palettes={{this.palettes}}
                      @onPick={{this.setLook}}
                      @label='Sign colors'
                    />
                  </div>
                </:content>
              </A.Item>
            </Accordion>
          </form>

          <aside class='side' aria-label='Your order'>
            <section class='order' aria-labelledby='team-order'>
              <h2 id='team-order'>Your floor</h2>
              {{#if this.addedSigns}}
                <Callout @tone='success' @title={{this.addedTitle}}>The cart is
                  open beside the page. Check out when you’re ready.</Callout>
              {{else if this.hasRows}}
                <Callout
                  @tone={{this.verdict.tone}}
                  @title={{this.verdict.title}}
                />
                <ul class='checks' aria-label='Checks'>
                  {{#each this.gates as |g|}}
                    <li data-ok={{if g.ok 'true' 'false'}}><span
                        class='mark'
                        aria-hidden='true'
                      >{{if g.ok '✓' '✕'}}</span><span class='sr'>{{if
                          g.ok
                          'Passed:'
                          'Failed:'
                        }}</span>
                      {{g.name}}</li>
                  {{/each}}
                </ul>
                {{#if this.tally.length}}
                  <ul class='tally' aria-label='Signs by style and size'>
                    {{#each this.tally as |t|}}<li><span>{{t.label}}</span><span
                          class='num'
                        >{{t.qty}}</span></li>{{/each}}
                  </ul>
                {{/if}}
                {{#if this.addError}}
                  <Callout
                    @tone='danger'
                    @title='We couldn’t add the signs'
                  >{{this.addError}}</Callout>
                {{/if}}
              {{else}}
                <p class='hint'>Add your rooms in step 1. Each one gets its own
                  sign, checked as you type.</p>
              {{/if}}
              {{! the conversion: the count and the button, always the card's last thing }}
              <div class='buy'>
                {{#if this.addedSigns}}
                  <Button
                    class='cta'
                    @appearance='accent'
                    @size='l'
                    @href={{this.checkoutHref}}
                  >Check out</Button>
                  <Button
                    @appearance='outlined'
                    {{on 'click' this.startOver}}
                  >Start another floor</Button>
                {{else}}
                  <span class='count'><span
                      class='total'
                    >{{this.countText}}</span><span
                      class='hint'
                    >{{this.priceHint}}</span></span>
                  {{#if this.owner}}
                    {{! the owner previews: adding here would write cart and design records }}
                    <Button
                      class='cta'
                      @appearance='accent'
                      @size='l'
                      @href={{this.liveTeam}}
                      target='_blank'
                      rel='noopener'
                    >Preview · add on the live shop</Button>
                  {{else}}
                    <Button
                      class='cta'
                      @appearance='accent'
                      @size='l'
                      @disabled={{this.addDisabled}}
                      @busy={{this.adding}}
                      @busyLabel='Adding signs'
                      {{on 'click' this.addAll}}
                    >{{this.addLabel}}</Button>
                    {{#if this.partial}}<Button
                        @appearance='link'
                        @size='s'
                        {{on 'click' this.goToFix}}
                      >{{this.needLink}}</Button>{{/if}}
                  {{/if}}
                {{/if}}
              </div>
            </section>
            <section class='set' aria-labelledby='team-set'>
              <h2 id='team-set'>Restrooms, exits and stairs</h2>
              <p class='hint'>Not on a room list. Add them in the same look:</p>
              <div class='row'>
                {{#each this.setMates as |m|}}<Button
                    @appearance='outlined'
                    @size='s'
                    @href={{m.href}}
                  >{{m.label}}</Button>{{/each}}
              </div>
            </section>
          </aside>

          {{! phone: the count and the button stay in view under a long list }}
          <Affix class='dock' @position='bottom'>
            <div class='dock-bar'>
              {{#if this.addedSigns}}
                <span class='count strong'>{{this.addedTitle}}</span>
                <Button @appearance='accent' @href={{this.checkoutHref}}>Check
                  out</Button>
              {{else}}
                <span class='count'><span
                    class='total'
                  >{{this.countText}}</span>{{#if this.partial}}<Button
                      @appearance='link'
                      @size='s'
                      {{on 'click' this.goToFix}}
                    >{{this.needLink}}</Button>{{/if}}</span>
                {{#unless this.owner}}
                  <Button
                    @appearance='accent'
                    @disabled={{this.addDisabled}}
                    @busy={{this.adding}}
                    @busyLabel='Adding signs'
                    {{on 'click' this.addAll}}
                  >{{this.addLabel}}</Button>
                {{/unless}}
              {{/if}}
            </div>
          </Affix>
        </div>
      </main>
    </div>

    <style scoped>
      .team {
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
      .body h2 {
        font-size: var(--boxel-font-size);
        font-weight: 700;
      }
      .cols {
        display: grid;
        grid-template-columns: minmax(0, 1fr) 22rem;
        gap: var(--boxel-sp-2xl);
        align-items: start;
      }
      /* only the steps and the order are columns; the phone bar's own parts take no cell */
      .cols > :not(.steps, .side, .dock) {
        display: none;
      }
      .steps {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-sm);
        min-width: 0;
      }
      .step-head {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
        width: 100%;
        min-width: 0;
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
      .step-name {
        font-size: var(--boxel-font-size);
        font-weight: 700;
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
      /* one rhythm inside every step */
      .step {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp);
        /* about 16px from the card edge with the Accordion's own inset; also room for focus rings, which the Accordion clips */
        padding: var(--boxel-sp-xs);
      }
      .stack {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-xs);
        min-width: 0;
      }
      .strong {
        font-weight: 600;
      }
      /* in-step labels: "Your room list", "Colors" */
      .sub {
        margin: 0;
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
      }
      /* the sign count, like Make your own's price */
      .total {
        font-size: var(--boxel-font-size-lg);
        font-weight: 700;
      }
      .hint {
        margin: 0;
        font-size: var(--boxel-font-size-xs);
        font-weight: 400;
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
      .lines {
        display: flex;
        flex-direction: column;
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .line {
        display: grid;
        grid-template-columns: 5.5rem minmax(0, 1fr) 11rem 8rem auto;
        grid-template-areas: 'thumb name style qty remove' 'fix fix fix fix fix';
        align-items: center;
        gap: var(--boxel-sp-xs) var(--boxel-sp-sm);
        padding-block: var(--boxel-sp-xs);
        border-top: 1px solid var(--border);
      }
      .thumb {
        grid-area: thumb;
        display: grid;
        place-items: center;
        height: 2.75rem;
        border-radius: var(--boxel-border-radius-sm);
        background: var(--muted);
      }
      .thumb img {
        max-width: 100%;
        max-height: 100%;
      }
      .name {
        grid-area: name;
        display: flex;
        flex-direction: column;
        min-width: 0;
        overflow-wrap: break-word;
      }
      .style {
        grid-area: style;
      }
      .qty {
        grid-area: qty;
      }
      .meta {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
        padding-top: var(--boxel-sp-4xs);
      }
      .remove {
        grid-area: remove;
      }
      .fix {
        grid-area: fix;
      }
      .line:not([data-needs]) {
        grid-template-areas: 'thumb name style qty remove';
      }
      .line.add {
        grid-template-areas: 'thumb name name name name';
      }
      /* the Enter pill: muted while empty, the next step once there's text */
      .enter {
        color: var(--muted-foreground);
        margin-inline-end: var(--boxel-sp-xs);
      }
      .enter[data-ready] {
        color: var(--foreground);
      }
      .plus {
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-lg);
      }
      .line[data-new] {
        background: var(--selected);
      }
      @media (prefers-reduced-motion: no-preference) {
        .line[data-new] {
          animation: just-added 1.6s ease-out forwards;
        }
        @keyframes just-added {
          to {
            background: transparent;
          }
        }
      }
      .line.add .thumb {
        background: transparent;
        border: 1px dashed var(--border);
      }
      .side {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp);
        min-width: 0;
        position: sticky;
        top: calc(var(--shop-header-h, 0px) + var(--boxel-sp));
        /* a short screen scrolls the column itself, so the button is never cut off (page chrome, so the viewport is the right measure) */
        max-height: calc(
          100dvh - var(--shop-header-h, 0px) - 2 * var(--boxel-sp)
        );
        overflow-y: auto;
      }
      .order,
      .set {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-sm);
        padding: var(--boxel-sp);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius-lg);
      }
      .set {
        background: var(--muted);
        border-color: transparent;
      }
      .order h2,
      .set h2,
      .set p {
        margin: 0;
      }
      .checks,
      .tally {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-4xs);
        margin: 0;
        padding: 0;
        list-style: none;
        font-size: var(--boxel-font-size-xs);
      }
      .checks li {
        display: flex;
        gap: var(--boxel-sp-xs);
        align-items: baseline;
      }
      .mark {
        color: var(--success-ink);
      }
      [data-ok='false'] .mark {
        color: var(--destructive-ink);
        font-weight: 700;
      }
      .tally {
        padding-top: var(--boxel-sp-xs);
        border-top: 1px solid var(--border);
      }
      .tally li {
        display: flex;
        justify-content: space-between;
      }
      .num {
        font-variant-numeric: tabular-nums;
      }
      .buy {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-sm);
        padding-top: var(--boxel-sp-sm);
        border-top: 1px solid var(--border);
      }
      .cta {
        width: 100%;
      }
      .dock-bar {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: var(--boxel-sp-sm);
      }
      .count {
        display: flex;
        flex-direction: column;
        font-variant-numeric: tabular-nums;
      }
      .dock {
        display: none;
      }
      .dock-bar {
        padding: var(--boxel-sp-xs) var(--boxel-sp);
        background: var(--background);
        border-top: 1px solid var(--border);
      }
      .sr {
        position: absolute;
        width: 1px;
        height: 1px;
        overflow: hidden;
        clip-path: inset(50%);
      }
      @container (max-width: 56rem) {
        .cols {
          grid-template-columns: minmax(0, 1fr);
        }
        .body {
          padding: var(--boxel-sp-lg) var(--boxel-sp);
        }
        .side {
          position: static;
          max-height: none;
          overflow-y: visible;
        }
        /* a line is a two-row card: the sign, its name and status; then its style and how many */
        /* a room is a two-line card: its sign, name, status and remove; then its style and how many */
        .line {
          grid-template-columns: 3.75rem minmax(0, 1fr) auto auto;
          grid-template-areas: 'thumb name name remove' 'style style qty qty' 'fix fix fix fix';
        }
        .line:not([data-needs]) {
          grid-template-areas: 'thumb name name remove' 'style style qty qty';
        }
        .line.add {
          grid-template-areas: 'thumb name name name';
        }
        /* touch: no keyboard to press Enter on */
        .enter {
          display: none;
        }
        .dock {
          display: block;
          margin-inline: calc(-1 * var(--boxel-sp));
        }
      }
    </style>
  </template>

  isLogo = (state: string) => state === 'logo';
}

export class TeamOrder extends CardDef {
  static displayName = 'Team or floor order';
  static icon = BuildingIcon;
  static prefersWideFormat = true;

  @field name = contains(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: TeamOrder) {
      return this.name ?? 'Team or floor order';
    },
  });

  static isolated = TeamOrderPage;
  static head = ShareHead;
}
