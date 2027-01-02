// Reading a company's brand from its website: the one place both the sign
// page and the brand kit page go through, so they count lookups together,
// build the same kit and colour signs the same way.
import { tracked } from '@glimmer/tracking';
import { APP_ROOT, realmRoot } from './realm-root';
import { signContrast, CONTRAST_MIN, logoInk } from './rules';
import { colorName, filament, PALETTES, type Palette } from './templates';

export { colorName };
import { account } from './account';
import { cart, buildHash, type CartLine } from './cart';

const SUBMISSIONS_REALM = APP_ROOT;

const OPS_TYPE =
  'application/vnd.api+json;ext="https://boxel.ai/ext/operations"';

export interface BrandKit {
  name: string;
  website: string;
  logo: string;
  colors: Record<string, any>;
  colorScheme: string;
  fonts: string;
  // the brand colour the shopper picked for the sign plate
  picked?: string;
  // the shopper's uploaded logo, traced to one SVG path
  logoSvg?: string;
  savedAt?: string;
  // the BrandKit record's address (a local id until it is saved)
  id?: string;
  // the account key it was saved with; empty for a guest's kit
  owner?: string;
}

export const NOT_READ =
  'We couldn’t read that website. Check the address, or upload your logo instead.';

// How many website lookups one browser may start in a short time. Each lookup
// spends the shop's Firecrawl credit.
// A quick first check in this browser; the server's per-visitor hourly limit is the real one.
const LOOKUP_LIMIT = 5;
const LOOKUP_WINDOW_MS = 10 * 60_000;
const LOOKUPS_KEY = 'tactile:brand-lookups';
export const LOOKUP_REFUSED =
  'That’s a lot of lookups in a row. Try again in ten minutes, or upload your logo instead.';
// The shop's server limits each visitor's lookups and designs per hour (the site policy's rate limit).
export const LOOKUP_LIMITED =
  'You’ve looked up a lot of websites in the last hour. Try again later, or upload your logo instead.';
export const DESIGN_LIMITED =
  'You’ve used up today’s 5 design requests. Try again tomorrow, or design the sign yourself with the details above.';
// true when this browser may start another lookup now, and counts it
export function takeLookup(): boolean {
  try {
    let now = Date.now();
    let recent = (
      JSON.parse(
        globalThis.localStorage?.getItem(LOOKUPS_KEY) ?? '[]',
      ) as number[]
    ).filter((t) => now - t < LOOKUP_WINDOW_MS);
    if (recent.length >= LOOKUP_LIMIT) return false;
    globalThis.localStorage?.setItem(
      LOOKUPS_KEY,
      JSON.stringify([...recent, now]),
    );
    return true;
  } catch {
    // no storage: nothing to count with
    return true;
  }
}

// "acme.com" as a full address
export const siteUrl = (website: string) =>
  /^https?:\/\//i.test(website.trim())
    ? website.trim()
    : `https://${website.trim()}`;

// The kit a lookup's answer holds, or null when the site gave no branding.
export function kitFrom(data: any, url: string): BrandKit | null {
  let branding = data?.branding;
  if (!branding) return null;
  let meta = data.metadata ?? {};
  let host = (() => {
    try {
      return new URL(url).hostname.replace(/^www\./, '');
    } catch {
      return url;
    }
  })();
  return {
    // a page title is often a slogan ("Shop Affordable Home…" on ikea.com), so
    // without a site name the domain is the name
    name: String(meta.ogSiteName ?? '').trim() || host,
    website: host,
    logo:
      typeof branding.logo === 'string'
        ? branding.logo
        : (branding.images?.logo ?? ''),
    colors: branding.colors ?? {},
    colorScheme: branding.colorScheme ?? '',
    fonts: (branding.fonts ?? [])
      .map((f: any) => f?.family)
      .filter(Boolean)
      .slice(0, 3)
      .join(', '),
  };
}

// Turns Firecrawl's branding profile into a sign palette: the plate in the
// brand's strongest color, lettering in whichever brand or neutral color
// clears ADA contrast against it, and the accent for flush inlay.
// `picked` is the brand color the shopper picked; Firecrawl's "primary" is
// often a page color (a sale banner), not the brand's.
export function brandPalette(colors: Record<string, any>, picked?: string) {
  let raw = (v: any) =>
    typeof v === 'string' && /^#([0-9a-f]{6})$/i.test(v.trim())
      ? v.trim()
      : null;
  // we print only our filaments, so every brand color becomes its nearest one
  let hex = (v: any) => (raw(v) ? filament(raw(v)!) : null);
  let candidatesPlate = [
    picked,
    colors.primary,
    colors.secondary,
    colors.textPrimary,
    colors.accent,
  ]
    .map(hex)
    .filter(Boolean) as string[];
  // product colors: plate and letter colours come from the customer's logo, not the interface
  let plate = candidatesPlate[0] ?? filament('#1F2328');
  // the brand's own code for the plate, to tell the shopper what it becomes
  let brandHex =
    [
      picked,
      colors.primary,
      colors.secondary,
      colors.textPrimary,
      colors.accent,
    ]
      .map(raw)
      .find(Boolean) ?? null;
  let letterOptions = [
    colors.background,
    colors.textPrimary,
    colors.secondary,
    '#F4F1EA',
    '#FFFFFF',
    '#141414',
  ]
    .map(hex)
    .filter(Boolean) as string[];
  let raised = letterOptions.find(
    (c) =>
      c.toLowerCase() !== plate.toLowerCase() &&
      signContrast(plate, c) >= CONTRAST_MIN,
  );
  if (!raised)
    raised =
      signContrast(plate, '#FFFFFF') >= signContrast(plate, '#000000')
        ? '#FFFFFF'
        : '#000000';
  // The second brand color carries the logo and the flush details, but only
  // if it actually reads on the plate: red on magenta, say, disappears. The
  // first brand color that stands out wins, else the lettering color.
  let VISIBLE = 0.45;
  let second =
    (
      [colors.secondary, colors.accent, colors.textPrimary, colors.background]
        .map(hex)
        .filter(Boolean) as string[]
    ).find(
      (c) =>
        c.toLowerCase() !== plate.toLowerCase() &&
        signContrast(plate, c) >= VISIBLE,
    ) ?? raised;
  // the brand colors we can't print as they are, each beside the filament that prints it
  let secondHex =
    second === raised
      ? null
      : ([
          colors.secondary,
          colors.accent,
          colors.textPrimary,
          colors.background,
        ]
          .map(raw)
          .find(
            (v) => v && filament(v).toLowerCase() === second.toLowerCase(),
          ) ?? null);
  let matches = [brandHex, secondHex]
    .filter((v): v is string => Boolean(v))
    .map((v) => ({
      brandHex: v,
      filamentHex: filament(v),
      filamentName: colorName(filament(v)),
    }))
    .filter(
      (m, i, all) =>
        m.brandHex.toLowerCase() !== m.filamentHex.toLowerCase() &&
        all.findIndex((x) => x.filamentHex === m.filamentHex) === i,
    );
  // the logo's one color, by the print file's rule (logoInk: 3:1 on the plate, else the letters' color), so every page shows what prints
  let logoColor = logoInk({
    logoColor: second,
    inlayColor: second,
    backingColor: plate,
    raisedColor: raised,
  });
  return {
    backingColor: plate,
    raisedColor: raised,
    inlayColor: second,
    logoColor,
    passes: signContrast(plate, raised) >= CONTRAST_MIN,
    brandHex,
    plateName: colorName(plate),
    matches,
  };
}

// The filament pair we print that is closest to a brand: its sign color, and
// its letters too when they match. Every page that puts a brand on a sign
// shows and sells this pair, so the colors chosen are always ones we print.
export function brandPair(
  colors: Record<string, any>,
  picked?: string,
): Palette | null {
  let s = brandPalette(colors, picked);
  return (
    PALETTES.find(
      (p) =>
        p.backingColor === s.backingColor && p.raisedColor === s.raisedColor,
    ) ??
    PALETTES.find((p) => p.backingColor === s.backingColor) ??
    null
  );
}

// The lookup for a page that holds no sign card of its own: the same
// operation, asked of one of the shop's sign styles. Throws plain words.
export async function lookupBrand(website: string): Promise<BrandKit> {
  let url = siteUrl(website);
  if (!takeLookup()) throw new Error(LOOKUP_REFUSED);
  let response = await globalThis.fetch(`${await realmRoot()}_operations`, {
    method: 'POST',
    headers: { 'Content-Type': OPS_TYPE, Accept: OPS_TYPE },
    body: JSON.stringify({
      'boxel:operations': [
        {
          op: 'invoke',
          'boxel:name': 'fetchBrand',
          href: `${APP_ROOT}AdaSign/room-name`,
          data: { url },
        },
      ],
    }),
  });
  if (response.status === 429) throw new Error(LOOKUP_LIMITED);
  if (!response.ok)
    throw new Error(
      'We can’t read websites right now. This is on our side. Upload your logo instead, or try again later.',
    );
  let answer = (await response.json())?.['atomic:results']?.[0];
  let kit = answer?.status === 200 ? kitFrom(answer?.body?.data, url) : null;
  if (!kit) throw new Error(NOT_READ);
  return kit;
}

// The shopper's brands. Each is its own BrandKit record, never changed once
// made (to change a brand, save it again: Edit saves a new record in its
// place). Which one new signs start in ("Use on new signs", off until the
// shopper ticks one) and which are taken off the list are kept in this
// browser: visitors may only create records.
// shortcut: the tick and removals stay in one browser; another device signed in to the account lists every kit with none ticked. Upgrade with an account operation that stores them, once Lucas approves one.
const BRANDS_KEY = 'tactile:brands';
// the single kit earlier versions kept, moved into the list once
const OLD_KIT_KEY = 'tactile:brand-kit';

interface Saved {
  kits: BrandKit[];
  // the brand new signs start in; earlier versions' `defaultId` is not read, so no brand starts applying until the shopper ticks one
  useId: string;
  removed: string[];
}

class Brands {
  @tracked kits: BrandKit[] = [];
  @tracked useId = '';
  @tracked removed: string[] = [];
  private loaded = false;

  load() {
    if (this.loaded) return this;
    this.loaded = true;
    try {
      let saved: Partial<Saved> =
        JSON.parse(globalThis.localStorage?.getItem(BRANDS_KEY) ?? '{}') ?? {};
      this.kits = Array.isArray(saved.kits) ? saved.kits : [];
      this.useId = String(saved.useId ?? '');
      this.removed = Array.isArray(saved.removed) ? saved.removed : [];
      let old = JSON.parse(
        globalThis.localStorage?.getItem(OLD_KIT_KEY) ?? 'null',
      );
      if (old?.name && !this.kits.length) {
        this.kits = [
          { ...old, id: old.id ?? `local-${Date.now().toString(36)}` },
        ];
        this.write();
      }
      globalThis.localStorage?.removeItem(OLD_KIT_KEY);
    } catch {
      // no storage: the list lasts as long as the page
    }
    return this;
  }

  private write() {
    try {
      globalThis.localStorage?.setItem(
        BRANDS_KEY,
        JSON.stringify({
          kits: this.kits,
          useId: this.useId,
          removed: this.removed,
        }),
      );
    } catch {
      // no storage
    }
  }

  // the brands on the list, newest first
  get list(): BrandKit[] {
    let gone = new Set(this.load().removed);
    return this.kits
      .filter((k) => k.id && !gone.has(k.id))
      .sort((a, b) =>
        String(b.savedAt ?? '').localeCompare(String(a.savedAt ?? '')),
      );
  }

  // the brand ticked "Use on new signs", or null
  get useOnNew(): BrandKit | null {
    return this.list.find((k) => k.id === this.useId) ?? null;
  }

  byId(id: string | null | undefined): BrandKit | null {
    return id ? (this.load().kits.find((k) => k.id === id) ?? null) : null;
  }

  // Saves a brand as its own record and puts it on the list. With `use` it becomes the one new signs start in.
  async add(kit: BrandKit, use = false): Promise<BrandKit> {
    this.load();
    let saved = await saveKit({
      ...kit,
      id: undefined,
      savedAt: new Date().toISOString(),
    });
    this.kits = [...this.kits, saved];
    if (use) this.useId = saved.id!;
    this.write();
    return saved;
  }

  // '' turns "Use on new signs" off; at most one brand has it on
  setUse(id: string) {
    this.load().useId = id;
    this.write();
  }

  remove(id: string) {
    this.load().removed = [...this.removed.filter((r) => r !== id), id];
    if (this.useId === id) this.useId = '';
    this.write();
  }

  restore(id: string, wasUsed: boolean) {
    this.load().removed = this.removed.filter((r) => r !== id);
    if (wasUsed) this.useId = id;
    this.write();
  }

  // Signed in: the account's brands join this list, and brands made signed
  // out are saved again under the account (a new record each: records are
  // never changed). Ids that change keep their tick and removed marks.
  async merge(remote: BrandKit[], key: string) {
    this.load();
    let known = new Set(this.kits.map((k) => k.id));
    let kits = [...this.kits, ...remote.filter((r) => !known.has(r.id))];
    for (let [i, k] of kits.entries()) {
      if (k.owner === key) continue;
      let moved = await saveKit(k);
      if (moved.owner !== key) continue;
      if (this.useId === k.id) this.useId = moved.id!;
      if (this.removed.includes(k.id!))
        this.removed = [...this.removed, moved.id!];
      kits[i] = moved;
    }
    this.kits = kits;
    this.write();
  }
}
export const brands = new Brands();

// Saves the kit as a new BrandKit record, with the account key when signed
// in. Answers the kit with the record's address as its id (a local id when
// the shop can't be reached, so the brand still works in this browser).
export async function saveKit(kit: BrandKit): Promise<BrandKit> {
  let c = kit.colors ?? {};
  let owner = account.load().key || '';
  try {
    let response = await globalThis.fetch(SUBMISSIONS_REALM, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/vnd.card+json',
        Accept: 'application/vnd.card+json',
      },
      body: JSON.stringify({
        data: {
          type: 'card',
          attributes: {
            brandName: kit.name,
            website: kit.website,
            logoUrl: kit.logo || null,
            primary: c.primary ?? null,
            secondary: c.secondary ?? null,
            accent: c.accent ?? null,
            background: c.background ?? null,
            textColor: c.textPrimary ?? null,
            colorScheme: kit.colorScheme || null,
            fonts: kit.fonts || null,
            pickedColor: kit.picked || null,
            logoSvg: kit.logoSvg || null,
            fetchedAt: kit.savedAt ?? new Date().toISOString(),
            accountKey: owner || null,
          },
          meta: {
            adoptsFrom: {
              module: `${SUBMISSIONS_REALM}office/brand-kit`,
              name: 'BrandKit',
            },
          },
        },
      }),
    });
    if (!response.ok) throw new Error(String(response.status));
    let id = String((await response.json())?.data?.id ?? '');
    return { ...kit, id: id || kit.id, owner };
  } catch {
    return {
      ...kit,
      id: kit.id ?? `local-${Date.now().toString(36)}`,
      owner: kit.owner ?? '',
    };
  }
}

function kitFromRecord(id: string, a: Record<string, any>): BrandKit {
  return {
    id,
    owner: a.accountKey ?? '',
    name: a.brandName ?? '',
    website: a.website ?? '',
    logo: a.logoUrl ?? '',
    colors: {
      primary: a.primary,
      secondary: a.secondary,
      accent: a.accent,
      background: a.background,
      textPrimary: a.textColor,
    },
    colorScheme: a.colorScheme ?? '',
    fonts: a.fonts ?? '',
    picked: a.pickedColor || undefined,
    logoSvg: a.logoSvg || undefined,
    savedAt: a.fetchedAt ?? '',
  };
}

// Signed in: the account's brands and this browser's meet (see Brands.merge).
let syncing: Promise<void> | null = null;
export function syncBrands(): Promise<void> {
  if (!account.signedIn) return Promise.resolve();
  return (syncing ??= (async () => {
    try {
      let rows = (await account.contents()).kits;
      await brands.merge(
        rows.map((r) => kitFromRecord(r.id, r.attributes)),
        account.key,
      );
    } catch {
      // the account can't be reached: this browser's list stands
    } finally {
      syncing = null;
    }
  })());
}

// The "Brand" picker's choices: the shopper's brands, the design's own brand
// if it has since left the list, and "No brand".
export const NO_BRAND = 'none';
export function brandOptions(current?: BrandKit | null) {
  let list = brands.list;
  if (current?.id && !list.some((k) => k.id === current.id))
    list = [current, ...list];
  return [
    ...list.map((k) => ({
      value: k.id!,
      name: k.name,
      label: k.id === brands.useId ? `${k.name} (new signs)` : k.name,
    })),
    { value: NO_BRAND, name: '', label: 'No brand' },
  ];
}

// ---- putting a brand on signs already in the cart ----
// Changing which brand new signs use never changes the cart; the cart offers
// this instead. It puts the brand's closest pair on the line (the price stays:
// colors are not in it) and names the brand; each line keeps its own logo,
// since adding or removing one changes the price.
export function brandLinePatch(
  line: CartLine,
  kit: BrandKit,
): Partial<CartLine> {
  let s = brandPalette(kit.colors ?? {}, kit.picked);
  let pair = brandPair(kit.colors ?? {}, kit.picked);
  let myo = line.sku === 'make-your-own';
  let backingColor = pair?.backingColor ?? s.backingColor;
  let raisedColor = pair?.raisedColor ?? s.raisedColor;
  // Make your own prints its details in the letter color
  let inlayColor = myo ? raisedColor : (pair?.inlayColor ?? s.inlayColor);
  let logoColor = line.logoSvg
    ? logoInk({
        logoColor: s.logoColor,
        inlayColor: s.logoColor,
        backingColor,
        raisedColor,
      })
    : line.logoColor;
  let patch: Partial<CartLine> = {
    backingColor,
    raisedColor,
    inlayColor,
    logoColor,
    brand: kit.name,
    brandId: kit.id,
  };
  if (myo) {
    // Make your own reopens from the line's editor state
    let state: Record<string, any> = {};
    try {
      state = JSON.parse(line.paramValues || '{}') ?? {};
    } catch {
      // no state: the line's own fields still carry the colors
    }
    patch.paramValues = JSON.stringify({
      ...state,
      brandBg: backingColor,
      brandInk: raisedColor,
      brandUse: kit.id,
      brandKit: JSON.stringify(kit),
      brandCustom: false,
    });
  }
  // shortcut: a new fingerprint from the old one and the new colors, not the page's own hash, so reopening the sign may offer "Update the cart line"; upgrade by rebuilding the line from its design.
  patch.buildHash = buildHash([
    line.buildHash ?? '',
    backingColor,
    raisedColor,
    inlayColor,
    logoColor,
  ]);
  return patch;
}

// the open lines that don't wear this brand yet
export function linesWithout(kit: BrandKit | null): CartLine[] {
  if (!kit || cart.paid) return [];
  return cart.lines.filter((l) =>
    l.brandId ? l.brandId !== kit.id : l.brand !== kit.name,
  );
}

// Puts the brand on exactly those lines, and on a shop style's draft in this
// browser too, so its Edit opens in the same colors. Answers how many changed.
export function applyBrandToCart(kit: BrandKit): number {
  let lines = linesWithout(kit);
  for (let line of lines) {
    let patch = brandLinePatch(line, kit);
    cart.update(line.id, patch);
    if (line.sku === 'make-your-own') continue;
    try {
      let key = `tactile:design:${line.designId}`;
      let draft = JSON.parse(globalThis.localStorage?.getItem(key) ?? 'null');
      if (draft && typeof draft === 'object') {
        let { backingColor, raisedColor, inlayColor, logoColor } = patch;
        globalThis.localStorage?.setItem(
          key,
          JSON.stringify({
            ...draft,
            backingColor,
            raisedColor,
            inlayColor,
            logoColor,
            brandKit: JSON.stringify(kit),
            brandUse: kit.id,
            brandCustom: false,
          }),
        );
      }
    } catch {
      // no storage: the cart line holds the colors
    }
  }
  return lines.length;
}

// self-check: the patch changes colors and the brand, never what the price is built from
{
  let kit: BrandKit = {
    id: 'k1',
    name: 'Acme',
    website: '',
    logo: '',
    colors: { primary: '#C8102E' },
    colorScheme: '',
    fonts: '',
  };
  let line = {
    id: 'l',
    sku: 'make-your-own',
    variantSku: 'MYO-8X4-RECT',
    widthIn: 8,
    heightIn: 4,
    source: '',
    logoSvg: null,
    logoColor: null,
    paramValues: '{"words":["A"]}',
    buildHash: 'B-1',
  } as unknown as CartLine;
  let p = brandLinePatch(line, kit);
  console.assert(
    p.brand === 'Acme' &&
      p.brandId === 'k1' &&
      !('logoSvg' in p) &&
      !('variantSku' in p) &&
      JSON.parse(p.paramValues!).words[0] === 'A' &&
      JSON.parse(p.paramValues!).brandUse === 'k1' &&
      p.buildHash !== 'B-1',
    'brandLinePatch: colors and brand only',
  );
}
