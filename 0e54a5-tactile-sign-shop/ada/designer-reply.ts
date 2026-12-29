import { FILAMENTS, PALETTES, colorName, type Palette } from './templates';
import { ADA, CONTRAST_MIN, signContrast } from './rules';
import { PICTOGRAMS, pictogramById } from './pictograms';

// What the designer's reply says about what didn't happen. The model writes a
// program and a sentence, but the builder enforces ADA, the style's sizes win,
// and colors are the shopper's to pick, so its sentence can claim a change the
// sign never got. These compare what the program asked for with what the
// sign ended up as, and say plainly what didn't happen, why, and what to do.

type Role = 'text' | 'plate' | 'accent';
interface SignColors {
  backingColor: string;
  raisedColor: string;
  inlayColor: string;
}
type Ask =
  | { sold: string; role: Role }
  | { word: string; closest: string[]; role: Role };

// everyday color words, and the color each one means
const WORDS: Record<string, string> = {
  white: '#FFFFFF',
  black: '#000000',
  gray: '#808080',
  red: '#FF0000',
  orange: '#FFA500',
  yellow: '#FFFF00',
  green: '#008000',
  blue: '#0000FF',
  purple: '#800080',
  pink: '#FFC0CB',
  brown: '#8B4513',
  tan: '#D2B48C',
  gold: '#FFD700',
  silver: '#C0C0C0',
  navy: '#000080',
  teal: '#008080',
  beige: '#F5F5DC',
  cream: '#FFFDD0',
  maroon: '#800000',
  violet: '#EE82EE',
  turquoise: '#40E0D0',
  cyan: '#00FFFF',
  magenta: '#FF00FF',
  lavender: '#E6E6FA',
  light: '#FFFFFF',
  dark: '#000000',
};
const NAMES = Object.keys(FILAMENTS).sort((a, b) => b.length - a.length);
const pct = (n: number) => `${Math.round(n * 100)}%`;
const NEEDS = pct(CONTRAST_MIN);

function rgbDistance(a: string, b: string) {
  let rgb = (h: string) =>
    [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16));
  let [x, y] = [rgb(a), rgb(b)];
  return Math.sqrt(x.reduce((s, v, i) => s + (v - y[i]) ** 2, 0));
}
const nameOf = (hex: string) =>
  Object.keys(FILAMENTS).find(
    (n) => FILAMENTS[n].toLowerCase() === hex.toLowerCase(),
  ) ?? colorName(hex);
const closest = (hex: string, from = Object.keys(FILAMENTS)) =>
  [...from].sort(
    (a, b) => rgbDistance(FILAMENTS[a], hex) - rgbDistance(FILAMENTS[b], hex),
  );

// the role a phrase asks a color for
function roleOf(text: string): Role | null {
  if (
    /\b(text|letters?|lettering|words?|raised|font|writing|type|name)\b/.test(
      text,
    )
  )
    return 'text';
  if (/\b(band|stripe|accent|inlay|border|rule|line)\b/.test(text))
    return 'accent';
  if (/\b(plate|sign|background|backing|base|it)\b/.test(text)) return 'plate';
  return null;
}

// The colors a request names, in order, and what each is for.
export function colorAsks(request: string): Ask[] {
  let text = ` ${request.toLowerCase().replace(/grey/g, 'gray')} `;
  let found: {
    at: number;
    end: number;
    sold?: string;
    word?: string;
    hex?: string;
  }[] = [];
  let take = (
    re: RegExp,
    make: (m: RegExpExecArray) => {
      sold?: string;
      word?: string;
      hex?: string;
    },
  ) => {
    for (let m of text.matchAll(re)) {
      let at = m.index!;
      if (found.some((f) => at < f.end && at + m[0].length > f.at)) continue;
      found.push({ at, end: at + m[0].length, ...make(m as RegExpExecArray) });
    }
  };
  take(
    new RegExp(`\\b(${NAMES.map((n) => n.toLowerCase()).join('|')})\\b`, 'g'),
    (m) => ({ sold: NAMES.find((n) => n.toLowerCase() === m[1]) }),
  );
  take(/#[0-9a-f]{6}\b/g, (m) => ({ hex: m[0].toUpperCase() }));
  take(new RegExp(`\\b(${Object.keys(WORDS).join('|')})\\b`, 'g'), (m) => ({
    word: m[1],
    hex: WORDS[m[1]],
  }));
  // "light" and "dark" are colors only on their own ("make the text light"), not in "light blue"
  let colours = found
    .filter(
      (f) => !(f.word === 'light' || f.word === 'dark') || found.length === 1,
    )
    .sort((a, b) => a.at - b.at);
  let asks: Ask[] = [];
  colours.forEach((f, i) => {
    // the role named right after the color ("white text"), else right before it ("text in white"), else the whole request's
    let after = text.slice(f.end, colours[i + 1]?.at ?? text.length);
    let before = text.slice(colours[i - 1]?.end ?? 0, f.at);
    let role =
      roleOf(after.split(/\b(on|with|and)\b/)[0]) ??
      roleOf(before) ??
      (i > 0 && /\bon\b/.test(before) ? 'plate' : null) ??
      roleOf(text) ??
      'plate';
    if (f.sold) return asks.push({ sold: f.sold, role });
    let hex = f.hex!;
    // a word whose name some colors we sell carry ("blue"): the nearest of those
    let family = f.word
      ? Object.keys(FILAMENTS).filter((n) =>
          n.toLowerCase().split(' ').includes(f.word!),
        )
      : [];
    let near = closest(hex, family.length ? family : undefined);
    if (family.length || rgbDistance(FILAMENTS[near[0]], hex) <= 30)
      return asks.push({ sold: near[0], role });
    return asks.push({ word: f.word ?? hex, closest: near.slice(0, 2), role });
  });
  return asks;
}

const quote = (p: Palette) => `“${p.label}”`;
const list = (
  items: string[],
  type: 'conjunction' | 'disjunction' = 'disjunction',
) => new Intl.ListFormat('en', { type }).format(items);

// The designer's sentence about the colors a request names, or '' when it names none.
// `printed` is a sign with printed words, whose words are the accent color.
export function colorAnswer(
  request: string,
  now: SignColors,
  printed = false,
): string {
  let asks = colorAsks(request);
  if (!asks.length) return '';
  let unsold = asks.find(
    (a): a is Extract<Ask, { word: string }> => 'word' in a,
  );
  if (unsold)
    return `We don’t print in ${unsold.word}. The closest colors we sell are ${list(unsold.closest, 'conjunction')}; ask for one of those and I’ll check it against your sign.`;
  let wants = (role: Role) =>
    (asks.find((a) => a.role === role) as { sold: string } | undefined)?.sold;
  let textKey: keyof SignColors = printed ? 'inlayColor' : 'raisedColor';
  let plate = wants('plate') ? FILAMENTS[wants('plate')!] : now.backingColor;
  let words = wants('text') ? FILAMENTS[wants('text')!] : now[textKey];
  if (!printed && wants('accent') && !wants('text') && !wants('plate')) {
    let accent = FILAMENTS[wants('accent')!];
    let pairs = PALETTES.filter((p) => p.inlayColor === accent);
    return pairs.length
      ? `The accent color comes with each color pair: for a ${nameOf(accent)} accent, pick ${list(pairs.map(quote))} under Colors.`
      : `The accent color comes with each color pair, and none of them uses ${nameOf(accent)}. Pick a pair under Colors to see its accent.`;
  }
  let [P, W] = [nameOf(plate), nameOf(words)];
  let pairKey = (p: Palette) => p[textKey];
  if (plate === now.backingColor && words === now[textKey])
    return `Your sign already has ${W} letters on ${P}.`;
  let pair = PALETTES.find(
    (p) => p.backingColor === plate && pairKey(p) === words,
  );
  if (pair) return `To make it ${W} on ${P}, pick ${quote(pair)} under Colors.`;
  let score = signContrast(plate, words);
  let why =
    score < CONTRAST_MIN
      ? `${W} letters on ${P} reach only ${pct(score)} contrast, and ADA signs need ${NEEDS}, so I left your colors as they are.`
      : `${W} letters on ${P} would pass (${pct(score)} contrast), but we don’t sell that pair, so I left your colors as they are.`;
  // what works instead: the color they asked for on another sign, or this sign with other letters
  let asked = wants('text') ? 'text' : 'plate';
  // signs nearest the one they have first
  let same =
    asked === 'text'
      ? PALETTES.filter((p) => pairKey(p) === words).sort(
          (a, b) =>
            rgbDistance(a.backingColor, now.backingColor) -
            rgbDistance(b.backingColor, now.backingColor),
        )
      : PALETTES.filter((p) => p.backingColor === plate);
  let keep =
    asked === 'text'
      ? PALETTES.filter((p) => p.backingColor === now.backingColor)
      : PALETTES.filter((p) => pairKey(p) === now[textKey]);
  let tips: string[] = [];
  if (same.length)
    tips.push(
      asked === 'text'
        ? `${W} letters come on ${list([...same.slice(0, 3).map((p) => nameOf(p.backingColor)), ...(same.length > 3 ? [`${same.length - 3} more`] : [])], 'conjunction')} signs: pick ${quote(same[0])} under Colors.`
        : `${P} signs come with ${list(same.map((p) => nameOf(pairKey(p))))} letters: pick ${quote(same[0])} under Colors.`,
    );
  else
    tips.push(
      `We don’t sell ${asked === 'text' ? `${W} letters` : `${P} signs`}; ${asked === 'text' ? 'letters' : 'signs'} we sell nearest to it are ${list(
        closest(asked === 'text' ? words : plate, [
          ...new Set(
            PALETTES.map((p) =>
              nameOf(asked === 'text' ? pairKey(p) : p.backingColor),
            ),
          ),
        ])
          .filter((n) => n !== (asked === 'text' ? W : P))
          .slice(0, 2),
        'conjunction',
      )}.`,
    );
  // the pairs that keep their sign, other than the one it already wears
  let stay = keep.filter(
    (p) =>
      p !== same[0] &&
      !(p.backingColor === now.backingColor && pairKey(p) === now[textKey]),
  );
  if (asked === 'text')
    tips.push(
      stay.length
        ? `To keep your ${nameOf(now.backingColor)} sign, pick ${list(stay.map(quote))}.`
        : `Your ${nameOf(now.backingColor)} sign comes only with the ${nameOf(now[textKey])} letters it has.`,
    );
  return `${why} ${tips.join(' ')}`;
}

// The model's sentence with its own color advice taken out, then ours.
export function withColorAnswer(summary: string, answer: string) {
  if (!answer) return summary;
  let kept = (summary.match(/[^.!?]+[.!?]*/g) ?? [])
    .map((s) => s.trim())
    .filter(
      (s) =>
        s &&
        !/^done\.?$/i.test(s) &&
        !/\b(colou?rs?|palette|swatch)\b/i.test(s) &&
        !colorAsks(s).length,
    );
  return [...kept, answer].join(' ');
}

// A letter height written in the request ("4 inch letters", "text 1/4 in tall") that ADA doesn't allow.
// The model keeps to the range on its own, so the sign never shows that the ask was out of it.
const LENGTH_IN_TEXT =
  /(\d+(?:\.\d+)?(?:\s+\d+\/\d+)?|\d+\/\d+)\s*(?:-\s*)?(?:in(?:ch(?:es)?)?\b|")/gi;
export function letterHeightNote(request: string) {
  if (!/\b(letters?|lettering|text|words?|font|characters?)\b/i.test(request))
    return '';
  for (let m of request.matchAll(LENGTH_IN_TEXT)) {
    // "8 x 4 in" is a sign size, not a letter height
    if (
      /[x×]\s*$/i.test(request.slice(0, m.index)) ||
      /^\s*[x×]/i.test(request.slice(m.index! + m[0].length))
    )
      continue;
    let value =
      m[1]
        .split(/\s+/)
        .reduce(
          (sum, part) =>
            sum +
            (part.includes('/')
              ? Number(part.split('/')[0]) / Number(part.split('/')[1])
              : Number(part)),
          0,
        ) * 25.4;
    if (!(value > 0)) continue;
    let [lo, hi] = [ADA.capHeightMin, ADA.capHeightMax];
    if (value > hi + 0.1 || value < lo - 0.1)
      return `Raised letters must be ${inches(lo)} to ${inches(hi)} in tall (ADA), so ${inches(value)} in letters can’t be made.`;
  }
  return '';
}

// ── what the program asked for against what the sign became ──────────────

interface Built {
  values: Record<string, any>;
  layout: {
    width: number;
    height: number;
    tactile: { capHeight: number; gap: number; lineSpacing: number };
    visual: { capHeight: number };
    pictogram: { id: string } | null;
    accents: unknown[];
    border: unknown;
  };
  gates: { id: string; state: string; caption?: string }[];
  ready: boolean;
}

// inches to the nearest eighth, as the shop writes them: 2, 5/8, 1 1/4
export function inches(mm: number) {
  let eighths = Math.round((mm / 25.4) * 8);
  let whole = Math.floor(eighths / 8);
  let rest = eighths % 8;
  if (!rest) return String(whole);
  let g = rest % 2 ? 1 : rest % 4 ? 2 : 4;
  let frac = `${rest / g}/${8 / g}`;
  return whole ? `${whole} ${frac}` : frac;
}
const halfInch = (mm: number) => Math.round((mm / 25.4) * 2) / 2;

// the size a program drew on its own, before the style's sizes won ("10 × 8 in")
export function askedSize(output: Record<string, unknown> | undefined) {
  let w = Number(output?.width);
  let h = Number(output?.minHeight);
  return w > 0 && h > 0 ? `${halfInch(w)} × ${halfInch(h)} in` : '';
}

// what a shopper can see of a sign; equal means the request changed nothing
export function signLook(d: Built) {
  let { values: v, layout: l } = d;
  let r = (n: number) => Math.round(n * 10) / 10;
  return JSON.stringify([
    r(l.width),
    r(l.height),
    r(l.tactile.capHeight),
    r(l.tactile.gap),
    r(l.tactile.lineSpacing * 100),
    r(l.visual.capHeight),
    l.pictogram?.id ?? '',
    l.accents,
    Boolean(l.border),
    v.tactileText,
    v.visualText,
    v.align,
    r(v.cornerRadiusMm),
    r(v.raisedDepthMm),
    v.kind,
  ]);
}

// The plate a change grows to when its contents need more room than the size the shopper bought
// ("8 × 9.5 in"), or '' when it still fits. A plate already bigger than its size only counts when it grows again.
export function outgrown(
  after: Built,
  before: Built | null,
  sizeLabel: string,
) {
  let m = /([\d.]+)\s*×\s*([\d.]+)/.exec(sizeLabel);
  if (!m) return '';
  let [w, h] = [Number(m[1]) * 25.4, Number(m[2]) * 25.4];
  let { width, height } = after.layout;
  let grew =
    width > Math.max(w, before?.layout.width ?? 0) + 3 ||
    height > Math.max(h, before?.layout.height ?? 0) + 3;
  return grew ? `${halfInch(width)} × ${halfInch(height)} in` : '';
}
// why it grew, when the sign can tell
export function outgrownWhy(after: Built, before: Built | null) {
  if (after.layout.pictogram && !before?.layout.pictogram)
    return `a symbol needs a ${inches(ADA.pictogramFieldMin)} in tall space above the words (ADA)`;
  return 'the words need more room than that';
}

// One plain sentence for each thing the program asked for that the sign didn't get.
// `asked` is the program's own output; `after` the sign drawn from it; `before` the sign as it was.
export function signNotes(
  asked: Record<string, any> | undefined,
  after: Built,
  before: Built | null,
): string[] {
  let notes: string[] = [];
  let { values: v, layout: l } = after;
  let raised = v.kind !== 'plate' && String(v.tactileText ?? '').trim();
  if (raised && Math.abs(v.capHeightMm - l.tactile.capHeight) > 0.5)
    notes.push(
      `Raised letters must be ${inches(ADA.capHeightMin)} to ${inches(ADA.capHeightMax)} in tall (ADA), so yours are ${inches(l.tactile.capHeight)} in, not ${inches(v.capHeightMm)} in.`,
    );
  if (raised && Math.abs(v.letterGapMm - l.tactile.gap) > 0.3)
    notes.push(
      `ADA keeps raised letters at least ${inches(ADA.charGapMin)} in apart and no farther than four letter strokes, so the letter spacing is ${inches(l.tactile.gap)} in.`,
    );
  if (raised && Math.abs(v.lineSpacing - l.tactile.lineSpacing) > 0.01)
    notes.push(
      `ADA keeps lines of raised letters ${Math.round(ADA.lineSpacingMin * 100)}% to ${Math.round(ADA.lineSpacingMax * 100)}% of the letter height apart, so the line spacing is ${Math.round(l.tactile.lineSpacing * 100)}%.`,
    );
  if (v.pictogram && !pictogramById(v.pictogram))
    notes.push(
      `We don’t have a “${v.pictogram}” symbol. The symbols we have: ${new Intl.ListFormat('en').format(PICTOGRAMS.map((p) => p.label))}.`,
    );
  let wantedAccents = Array.isArray(asked?.accents) ? asked!.accents.length : 0;
  if (wantedAccents > (v.accents?.length ?? 0))
    notes.push(
      'Some of the decoration was left off: a sign takes bands, lines and drawn shapes in its accent color.',
    );
  // checks the sign passed before and fails now, in the words the checks show
  let failedBefore = new Set(
    (before?.gates ?? []).filter((g) => g.state === 'fail').map((g) => g.id),
  );
  for (let g of after.gates)
    if (g.state === 'fail' && !failedBefore.has(g.id) && g.caption)
      notes.push(
        `Your sign doesn’t pass yet: ${g.caption.replace(/\.?$/, '.')}`,
      );
  return notes;
}

// self-check
{
  let ivory = {
    backingColor: FILAMENTS['Ivory White'],
    raisedColor: FILAMENTS['Charcoal'],
    inlayColor: FILAMENTS['Nardo Gray'],
  };
  let navy = {
    backingColor: FILAMENTS['Dark Blue'],
    raisedColor: FILAMENTS['Ice Blue'],
    inlayColor: FILAMENTS['Sky Blue'],
  };
  let fail = colorAnswer('make the text white', ivory);
  console.assert(
    /Ivory White letters on Ivory White reach only 0% contrast, and ADA signs need 70%/.test(
      fail,
    ) &&
      /signs: pick “[^”]+ \/ Ivory White” under Colors\. Your Ivory White sign comes only with the Charcoal letters it has\.$/.test(
        fail,
      ),
    'colorAnswer fail',
    fail,
  );
  console.assert(
    colorAnswer('make the text white', {
      ...navy,
      raisedColor: FILAMENTS['Charcoal'],
    }) ===
      'To make it Ivory White on Dark Blue, pick “Dark Blue / Ivory White” under Colors.',
    'colorAnswer pass',
  );
  console.assert(
    /We don’t print in gold\. The closest colors we sell are/.test(
      colorAnswer('make it gold', navy),
    ),
    'colorAnswer unsold',
  );
  console.assert(
    colorAnswer('split onto two lines', navy) === '',
    'colorAnswer none',
  );
  console.assert(
    colorAsks('white letters on a dark blue plate')
      .map((a) => a.role)
      .join() === 'text,plate',
    'colorAsks roles',
  );
  console.assert(
    withColorAnswer('I made it bigger. Pick white from the palette.', 'X.') ===
      'I made it bigger. X.',
    'withColorAnswer',
  );
  console.assert(
    letterHeightNote('make the raised letters 4 inches tall') ===
      'Raised letters must be 5/8 to 2 in tall (ADA), so 4 in letters can’t be made.' &&
      letterHeightNote('text 1/4 in tall') !== '' &&
      letterHeightNote('letters 1 1/2 in') === '' &&
      letterHeightNote('make the letters fit an 8 x 4 in sign') === '',
    'letterHeightNote',
  );
  console.assert(
    inches(15.875) === '5/8' &&
      inches(50.8) === '2' &&
      inches(31.75) === '1 1/4' &&
      askedSize({ width: 254, minHeight: 203.2 }) === '10 × 8 in',
    'inches',
  );
  let l = {
    width: 203.2,
    height: 101.6,
    tactile: { capHeight: 50.8, gap: 3.4, lineSpacing: 1.4 },
    visual: { capHeight: 5 },
    pictogram: null,
    accents: [],
    border: null,
  };
  let built = {
    values: {
      kind: 'ada',
      tactileText: 'ROOM',
      capHeightMm: 76.2,
      letterGapMm: 3.4,
      lineSpacing: 1.4,
      pictogram: '',
      accents: [],
    },
    layout: l,
    gates: [],
    ready: true,
  };
  console.assert(
    signNotes({}, built, null).join() ===
      'Raised letters must be 5/8 to 2 in tall (ADA), so yours are 2 in, not 3 in.',
    'signNotes',
    signNotes({}, built, null),
  );
  console.assert(
    outgrown(
      { ...built, layout: { ...l, height: 241.3 } },
      null,
      '8 × 4 in',
    ) === '8 × 9.5 in' && outgrown(built, null, '8 × 4 in') === '',
    'outgrown',
  );
}
