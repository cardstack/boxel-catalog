/**
 * Grade 2 (contracted) Unified English Braille for ADA signs.
 *
 * Two engines behind one API:
 *  - 'liblouis': the real liblouis 3.2 C library (emscripten/asm.js build from the
 *    npm package `liblouis-build`), fetched from jsDelivr together with the
 *    `en-ueb-g2.ctb` table and its includes. Tables are written into the
 *    emscripten in-memory FS, so no filesystem, sync XHR or Node API is needed.
 *    Works on the main thread and in module Web Workers.
 *  - 'builtin': a compact TypeScript UEB Grade 2 translator for sign text
 *    (wordsigns, strong/lower contractions and groupsigns, initial- and
 *    final-letter contractions, shortforms, numeric and grade 1 indicators,
 *    capital letter/word/passage indicators). Words in its verified lexicon
 *    match liblouis exactly; any other word is translated by rule and reported
 *    in `warnings`.
 *
 * `translateGrade2` tries liblouis first and falls back to builtin when the
 * library cannot be loaded (offline, blocked CDN, CSP without 'unsafe-eval').
 *
 * Capitalisation follows the input text; nothing is re-cased.
 */

export interface BrailleResult {
  cells: number[][];
  unicode: string;
  warnings: string[];
  engine: 'liblouis' | 'builtin';
}

export interface TranslateOptions {
  /** 'auto' (default): liblouis, falling back to builtin. */
  engine?: 'auto' | 'liblouis' | 'builtin';
  /** Base URL of a liblouis-build package copy (must end with '/'). */
  liblouisBaseUrl?: string;
}

// ---------------------------------------------------------------------------
// Cell helpers
// ---------------------------------------------------------------------------

const BLANK = '⠀';

export function cellsToUnicode(cells: number[][]): string {
  let out = '';
  for (const cell of cells) {
    let bits = 0;
    for (const d of cell) if (d >= 1 && d <= 8) bits |= 1 << (d - 1);
    out += String.fromCharCode(0x2800 + bits);
  }
  return out;
}

export function unicodeToCells(s: string): number[][] {
  const cells: number[][] = [];
  for (const ch of s) {
    const code = ch.codePointAt(0)!;
    if (ch === ' ') {
      cells.push([]);
      continue;
    }
    if (code < 0x2800 || code > 0x28ff) continue;
    const bits = code - 0x2800;
    const cell: number[] = [];
    for (let d = 1; d <= 8; d++) if (bits & (1 << (d - 1))) cell.push(d);
    cells.push(cell);
  }
  return cells;
}

function result(
  unicode: string,
  warnings: string[],
  engine: 'liblouis' | 'builtin',
): BrailleResult {
  const cells = unicodeToCells(unicode);
  return { cells, unicode: cellsToUnicode(cells), warnings, engine };
}

function normalizeInput(text: string, warnings: string[]): string {
  if (/[\r\n]/.test(text))
    warnings.push('line breaks collapsed to single spaces');
  return text.replace(/\s+/g, ' ').trim();
}

// ---------------------------------------------------------------------------
// Public entry point
// ---------------------------------------------------------------------------

export async function translateGrade2(
  text: string,
  options: TranslateOptions = {},
): Promise<BrailleResult> {
  const mode = options.engine ?? 'auto';
  if (mode === 'builtin') return translateGrade2Builtin(text);
  try {
    return await translateGrade2Liblouis(text, options.liblouisBaseUrl);
  } catch (e) {
    if (mode === 'liblouis') throw e;
    const r = translateGrade2Builtin(text);
    r.warnings.unshift(
      `liblouis unavailable (${e instanceof Error ? e.message : String(e)}); used builtin engine`,
    );
    return r;
  }
}

// ---------------------------------------------------------------------------
// liblouis engine
// ---------------------------------------------------------------------------

export const LIBLOUIS_BASE_URL =
  'https://cdn.jsdelivr.net/npm/liblouis-build@3.2.0-rc/';
const LIBLOUIS_SCRIPT = 'build-no-tables-utf16.js';
const LIBLOUIS_TABLES = [
  'unicode.dis',
  'en-ueb-g2.ctb',
  'en-ueb-g1.ctb',
  'en-ueb-chardefs.uti',
  'en-ueb-math.ctb',
  'latinLetterDef8Dots.uti',
  'braille-patterns.cti',
];
const TABLE_LIST = '/tables/unicode.dis,/tables/en-ueb-g2.ctb';

interface LouisHandle {
  translate(text: string): string | null;
  log: string[];
}

const louisCache = new Map<string, Promise<LouisHandle>>();

async function fetchText(url: string): Promise<string> {
  const res = await fetch(url);
  if (!res.ok) throw new Error(`HTTP ${res.status} for ${url}`);
  return res.text();
}

async function loadLiblouis(base: string): Promise<LouisHandle> {
  const [script, ...tableTexts] = await Promise.all([
    fetchText(base + LIBLOUIS_SCRIPT),
    ...LIBLOUIS_TABLES.map((t) => fetchText(base + 'tables/' + t)),
  ]);
  const tables = new Map<string, string>();
  LIBLOUIS_TABLES.forEach((t, i) => tables.set(t, tableTexts[i]));
  // Pull in any include the fixed list missed (keeps working if tables change).
  for (let pass = 0; pass < 5; pass++) {
    const missing = new Set<string>();
    for (const txt of tables.values()) {
      for (const m of txt.matchAll(/^\s*include\s+(\S+)/gm)) {
        if (!tables.has(m[1])) missing.add(m[1]);
      }
    }
    if (!missing.size) break;
    const names = [...missing];
    const texts = await Promise.all(
      names.map((n) => fetchText(base + 'tables/' + n)),
    );
    names.forEach((n, i) => tables.set(n, texts[i]));
  }

  // The build is a classic script: `var liblouisBuild = function(Module){...};
  // liblouisBuild = liblouisBuild();`. Strip the self-invocation and call the
  // factory ourselves with an explicit environment, so no globals are touched.
  const body = script.replace(
    /liblouisBuild\s*=\s*liblouisBuild\(\)\s*;?\s*$/,
    '',
  );
  const factory = new Function(body + '\nreturn liblouisBuild;')() as (
    m: object,
  ) => any;
  const log: string[] = [];
  const M = factory.call(
    {},
    {
      ENVIRONMENT: 'WEB',
      print: () => {},
      printErr: (msg: string) => log.push(String(msg)),
      setWindowTitle: () => {},
      noExitRuntime: true,
    },
  );
  const FS = M.FS;
  try {
    FS.mkdir('/tables');
  } catch {
    /* exists */
  }
  for (const [name, txt] of tables) FS.writeFile('/tables/' + name, txt);

  const translate = (text: string): string | null => {
    const n = text.length;
    const cap = n * 4 + 64;
    const inp = M._malloc(n * 2 + 2);
    const out = M._malloc(cap * 2);
    const inLen = M._malloc(4);
    const outLen = M._malloc(4);
    try {
      for (let i = 0; i < n; i++)
        M.setValue(inp + 2 * i, text.charCodeAt(i), 'i16');
      M.setValue(inLen, n, 'i32');
      M.setValue(outLen, cap, 'i32');
      const ok = M.ccall(
        'lou_translateString',
        'number',
        [
          'string',
          'number',
          'number',
          'number',
          'number',
          'number',
          'number',
          'number',
        ],
        [TABLE_LIST, inp, inLen, out, outLen, 0, 0, 0],
      );
      if (!ok) return null;
      const m = M.getValue(outLen, 'i32');
      let r = '';
      for (let i = 0; i < m; i++)
        r += String.fromCharCode(M.getValue(out + 2 * i, 'i16') & 0xffff);
      return r;
    } finally {
      M._free(inp);
      M._free(out);
      M._free(inLen);
      M._free(outLen);
    }
  };
  if (translate('a') == null) {
    throw new Error(
      'liblouis could not compile en-ueb-g2.ctb: ' + log.slice(-3).join('; '),
    );
  }
  return { translate, log };
}

/** Loads (once) and runs real liblouis. Throws if it cannot be loaded. */
export async function translateGrade2Liblouis(
  text: string,
  baseUrl: string = LIBLOUIS_BASE_URL,
): Promise<BrailleResult> {
  let p = louisCache.get(baseUrl);
  if (!p) {
    p = loadLiblouis(baseUrl);
    louisCache.set(baseUrl, p);
    p.catch(() => louisCache.delete(baseUrl));
  }
  const louis = await p;
  const warnings: string[] = [];
  const input = normalizeInput(text, warnings);
  if (!input) return result('', warnings, 'liblouis');
  const out = louis.translate(input);
  if (out == null) throw new Error('lou_translateString failed');
  let uni = '';
  for (const ch of out) {
    const c = ch.codePointAt(0)!;
    if (ch === ' ' || c === 0x2800) uni += BLANK;
    else if (c > 0x2800 && c <= 0x28ff) {
      if (c - 0x2800 > 0x3f)
        warnings.push(`liblouis produced an 8-dot cell for "${text}"`);
      uni += ch;
    } else warnings.push(`liblouis left character "${ch}" untranslated`);
  }
  return result(uni, warnings, 'liblouis');
}

// ---------------------------------------------------------------------------
// builtin engine: tables
// ---------------------------------------------------------------------------

const LETTERS: Record<string, string> = {
  a: '⠁',
  b: '⠃',
  c: '⠉',
  d: '⠙',
  e: '⠑',
  f: '⠋',
  g: '⠛',
  h: '⠓',
  i: '⠊',
  j: '⠚',
  k: '⠅',
  l: '⠇',
  m: '⠍',
  n: '⠝',
  o: '⠕',
  p: '⠏',
  q: '⠟',
  r: '⠗',
  s: '⠎',
  t: '⠞',
  u: '⠥',
  v: '⠧',
  w: '⠺',
  x: '⠭',
  y: '⠽',
  z: '⠵',
};
const DIGITS = '⠚⠁⠃⠉⠙⠑⠋⠛⠓⠊'; // 0-9
const CAP = '⠠';
const CAP_WORD = '⠠⠠';
const CAP_PASSAGE = '⠠⠠⠠';
const CAP_TERM = '⠠⠄';
const NUM = '⠼';
const G1 = '⠰';

/** letters → cells; braille chars pass through. */
function L(s: string): string {
  let o = '';
  for (const ch of s) o += LETTERS[ch] ?? ch;
  return o;
}

/** Whole-word signs (used only when the word stands alone). */
const WORD_SIGNS: Record<string, string> = {
  // alphabetic wordsigns
  but: '⠃',
  can: '⠉',
  do: '⠙',
  every: '⠑',
  from: '⠋',
  go: '⠛',
  have: '⠓',
  just: '⠚',
  knowledge: '⠅',
  like: '⠇',
  more: '⠍',
  not: '⠝',
  people: '⠏',
  quite: '⠟',
  rather: '⠗',
  so: '⠎',
  that: '⠞',
  us: '⠥',
  very: '⠧',
  will: '⠺',
  it: '⠭',
  you: '⠽',
  as: '⠵',
  // strong wordsigns
  child: '⠡',
  shall: '⠩',
  this: '⠹',
  which: '⠱',
  out: '⠳',
  still: '⠌',
  // strong contractions standing alone
  and: '⠯',
  for: '⠿',
  of: '⠷',
  the: '⠮',
  with: '⠾',
  // lower wordsigns
  be: '⠆',
  enough: '⠢',
  were: '⠶',
  his: '⠦',
  in: '⠔',
  was: '⠴',
  // initial-letter contractions standing alone
  day: '⠐⠙',
  ever: '⠐⠑',
  father: '⠐⠋',
  here: '⠐⠓',
  know: '⠐⠅',
  lord: '⠐⠇',
  mother: '⠐⠍',
  name: '⠐⠝',
  one: '⠐⠕',
  part: '⠐⠏',
  question: '⠐⠟',
  right: '⠐⠗',
  some: '⠐⠎',
  time: '⠐⠞',
  under: '⠐⠥',
  work: '⠐⠺',
  young: '⠐⠽',
  there: '⠐⠮',
  character: '⠐⠡',
  through: '⠐⠹',
  where: '⠐⠱',
  ought: '⠐⠳',
  upon: '⠘⠥',
  these: '⠘⠮',
  those: '⠘⠹',
  whose: '⠘⠱',
  word: '⠘⠺',
  cannot: '⠸⠉',
  had: '⠸⠓',
  many: '⠸⠍',
  spirit: '⠸⠎',
  their: '⠸⠮',
  world: '⠸⠺',
  // shortforms
  about: L('ab'),
  above: L('abv'),
  according: L('ac'),
  across: L('acr'),
  after: L('af'),
  afternoon: L('afn'),
  afterward: L('afw'),
  again: L('ag'),
  against: L('ag⠌'),
  almost: L('alm'),
  already: L('alr'),
  also: L('al'),
  although: L('al⠹'),
  altogether: L('alt'),
  always: L('alw'),
  because: L('⠆c'),
  before: L('⠆f'),
  behind: L('⠆h'),
  below: L('⠆l'),
  beneath: L('⠆n'),
  beside: L('⠆s'),
  between: L('⠆t'),
  beyond: L('⠆y'),
  blind: L('bl'),
  braille: L('brl'),
  children: L('⠡n'),
  conceive: L('⠒cv'),
  conceiving: L('⠒cvg'),
  could: L('cd'),
  deceive: L('dcv'),
  deceiving: L('dcvg'),
  declare: L('dcl'),
  declaring: L('dclg'),
  either: L('ei'),
  first: L('f⠌'),
  friend: L('fr'),
  good: L('gd'),
  great: L('grt'),
  herself: L('h⠻f'),
  him: L('hm'),
  himself: L('hmf'),
  immediate: L('imm'),
  its: L('xs'),
  itself: L('xf'),
  letter: L('lr'),
  little: L('ll'),
  much: L('m⠡'),
  must: L('m⠌'),
  myself: L('myf'),
  necessary: L('nec'),
  neither: L('nei'),
  oneself: L('⠐⠕f'),
  ourselves: L('⠳rvs'),
  paid: L('pd'),
  perceive: L('p⠻cv'),
  perceiving: L('p⠻cvg'),
  perhaps: L('p⠻h'),
  quick: L('qk'),
  receive: L('rcv'),
  receiving: L('rcvg'),
  rejoice: L('rjc'),
  rejoicing: L('rjcg'),
  said: L('sd'),
  should: L('⠩d'),
  such: L('s⠡'),
  themselves: L('⠮mvs'),
  thyself: L('⠹yf'),
  today: L('td'),
  together: L('tgr'),
  tomorrow: L('tm'),
  tonight: L('tn'),
  would: L('wd'),
  your: L('yr'),
  yourself: L('yrf'),
  yourselves: L('yrvs'),
};

const SHORTFORM_SET = new Set(
  (
    'about above according across after afternoon afterward again against almost already also ' +
    'although altogether always because before behind below beneath beside between beyond blind ' +
    'braille children conceive conceiving could deceive deceiving declare declaring either first ' +
    'friend good great herself him himself immediate its itself letter little much must myself ' +
    'necessary neither oneself ourselves paid perceive perceiving perhaps quick receive receiving ' +
    'rejoice rejoicing said should such themselves thyself today together tomorrow tonight would ' +
    'your yourself yourselves'
  ).split(' '),
);

/** Lower wordsigns touching punctuation are spelled out (verified with liblouis). */
const LOWER_WORD_PUNCT: Record<string, string> = {
  be: L('be'),
  his: L('his'),
  in: L('in'),
  was: L('was'),
  were: L('w⠻e'),
  enough: L('⠢⠳⠣'),
};

/** Cells that would be read as a whole-word sign; a different word spelling
 * the same cells standing alone needs the grade 1 indicator. */
const WORD_SIGN_CELLS = new Map<string, string>();
for (const [w, c] of Object.entries(WORD_SIGNS)) WORD_SIGN_CELLS.set(c, w);

type Where = 'any' | 'begin' | 'notbegin' | 'mid';
const GROUPS: Array<[string, string, Where]> = [
  // strong contractions
  ['and', '⠯', 'any'],
  ['for', '⠿', 'any'],
  ['of', '⠷', 'any'],
  ['the', '⠮', 'any'],
  ['with', '⠾', 'any'],
  // strong groupsigns
  ['ch', '⠡', 'any'],
  ['gh', '⠣', 'any'],
  ['sh', '⠩', 'any'],
  ['th', '⠹', 'any'],
  ['wh', '⠱', 'any'],
  ['ed', '⠫', 'any'],
  ['er', '⠻', 'any'],
  ['ou', '⠳', 'any'],
  ['ow', '⠪', 'any'],
  ['st', '⠌', 'any'],
  ['ar', '⠜', 'any'],
  ['ing', '⠬', 'notbegin'],
  // initial-letter contractions
  ['day', '⠐⠙', 'any'],
  ['ever', '⠐⠑', 'any'],
  ['father', '⠐⠋', 'any'],
  ['here', '⠐⠓', 'any'],
  ['know', '⠐⠅', 'any'],
  ['lord', '⠐⠇', 'any'],
  ['mother', '⠐⠍', 'any'],
  ['name', '⠐⠝', 'any'],
  ['one', '⠐⠕', 'any'],
  ['part', '⠐⠏', 'any'],
  ['question', '⠐⠟', 'any'],
  ['right', '⠐⠗', 'any'],
  ['some', '⠐⠎', 'any'],
  ['time', '⠐⠞', 'any'],
  ['under', '⠐⠥', 'any'],
  ['work', '⠐⠺', 'any'],
  ['young', '⠐⠽', 'any'],
  ['there', '⠐⠮', 'any'],
  ['character', '⠐⠡', 'any'],
  ['through', '⠐⠹', 'any'],
  ['where', '⠐⠱', 'any'],
  ['ought', '⠐⠳', 'any'],
  ['upon', '⠘⠥', 'any'],
  ['these', '⠘⠮', 'any'],
  ['those', '⠘⠹', 'any'],
  ['whose', '⠘⠱', 'any'],
  ['word', '⠘⠺', 'any'],
  ['cannot', '⠸⠉', 'any'],
  ['had', '⠸⠓', 'any'],
  ['many', '⠸⠍', 'any'],
  ['spirit', '⠸⠎', 'any'],
  ['their', '⠸⠮', 'any'],
  ['world', '⠸⠺', 'any'],
  // final-letter contractions
  ['ance', '⠨⠑', 'notbegin'],
  ['sion', '⠨⠝', 'notbegin'],
  ['less', '⠨⠎', 'notbegin'],
  ['ound', '⠨⠙', 'notbegin'],
  ['ount', '⠨⠞', 'notbegin'],
  ['ence', '⠰⠑', 'notbegin'],
  ['ong', '⠰⠛', 'notbegin'],
  ['ful', '⠰⠇', 'notbegin'],
  ['tion', '⠰⠝', 'notbegin'],
  ['ness', '⠰⠎', 'notbegin'],
  ['ment', '⠰⠞', 'notbegin'],
  ['ity', '⠰⠽', 'notbegin'],
  // lower groupsigns
  ['be', '⠆', 'begin'],
  ['con', '⠒', 'begin'],
  ['dis', '⠲', 'begin'],
  ['en', '⠢', 'any'],
  ['in', '⠔', 'any'],
  ['ea', '⠂', 'mid'],
  ['bb', '⠆', 'mid'],
  ['cc', '⠒', 'mid'],
  ['ff', '⠖', 'mid'],
  ['gg', '⠶', 'mid'],
];
const GROUPS_BY_FIRST = new Map<string, Array<[string, string, Where]>>();
for (const g of [...GROUPS].sort((a, b) => b[0].length - a[0].length)) {
  const k = g[0][0];
  if (!GROUPS_BY_FIRST.has(k)) GROUPS_BY_FIRST.set(k, []);
  GROUPS_BY_FIRST.get(k)!.push(g);
}

const PUNCT: Record<string, string> = {
  '.': '⠲',
  ',': '⠂',
  ';': '⠆',
  ':': '⠒',
  '!': '⠖',
  '?': '⠦',
  "'": '⠄',
  '’': '⠄',
  '‘': '⠄',
  '-': '⠤',
  '‐': '⠤',
  '‑': '⠤',
  '–': '⠠⠤',
  '—': '⠠⠤',
  '/': '⠸⠌',
  '&': '⠈⠯',
  '#': '⠸⠹',
  '%': '⠨⠴',
  '(': '⠐⠣',
  ')': '⠐⠜',
  '[': '⠨⠣',
  ']': '⠨⠜',
  '@': '⠈⠁',
  '+': '⠐⠖',
  '=': '⠐⠶',
  $: '⠈⠎',
  '*': '⠐⠔',
  '©': '⠘⠉',
  '“': '⠦',
  '”': '⠴',
};

// ---------------------------------------------------------------------------
// builtin engine: verified lexicon (generated against liblouis en-ueb-g2.ctb)
// ---------------------------------------------------------------------------

// @generated-lexicon-start
// 1491 words checked against liblouis 3.39 en-ueb-g2.ctb: 1478 follow the rules,
// 13 are stored as exceptions.
const LEXICON_EXCEPTIONS: Record<string, string> = {
  betty: '⠃⠑⠞⠞⠽',
  bettys: '⠃⠑⠞⠞⠽⠎',
  beverly: '⠃⠐⠑⠇⠽',
  beverlys: '⠃⠐⠑⠇⠽⠎',
  dish: '⠙⠊⠩',
  dishwashing: '⠙⠊⠩⠺⠁⠩⠬',
  dishwashings: '⠙⠊⠩⠺⠁⠩⠬⠎',
  penthouse: '⠏⠢⠞⠓⠳⠎⠑',
  penthouses: '⠏⠢⠞⠓⠳⠎⠑⠎',
  theresa: '⠮⠗⠑⠎⠁',
  theresas: '⠮⠗⠑⠎⠁⠎',
  theses: '⠮⠎⠑⠎',
  thoses: '⠹⠕⠎⠑⠎',
};
const LEXICON_VERIFIED = [
  'a aaron aarons abigail abigails access accessibility accessibilitys accessible accessibles',
  'accounting accountings adam adams administration administrations administrative administratives',
  'administrator administrators admissions aed afternoon afternoons aid alan alans alarm alarms',
  'albert alberts alexander alexanders alexis alice alices all allen allens amanda amandas amber',
  'ambers amy an and anderson andersons andrea andreas andrew andrews angela angelas ann anna annas',
  'annex annexs anthony anthonys aquatic aquatics archives are area areas arena arenas art arthur',
  'arthurs ashley ashleys assembly assemblys assistance assistances assistant assistants assistive',
  'assistives at atrium atriums attendance attendances attic attics auditorium auditoriums austin',
  'austins authorized authorizeds av b baby babys back backs baker bakers balcony balconys band',
  'bands barbara barbaras basement basements bathroom bathrooms be been beens benjamin benjamins',
  'bicycle bicycles bike bikes billing billings billy billys biology biologys board boardroom',
  'boardrooms boards bobby bobbys boiler boilers boy boys bradley bradleys brandon brandons break',
  'breakfast breakfasts breakroom breakrooms breaks brenda brendas brian brians brittany brittanys',
  'brown browns bruce bruces bryan bryans building buildings bursar bursars button buttons by c',
  'cafe cafes cafeteria cafeterias call calls campbell campbells can cannot cannots canteen',
  'canteens carl carls carol carols carolyn carolyns carter carters case cases cashier cashiers',
  'catherine catherines caution cautions cellar cellars center centers central centrals center',
  'centers ceo cfo chair chairs changing changings chapel chapels charles charlotte charlottes',
  'chase chases chemical chemicals chemistry chemistrys chen chens cheryl cheryls chief chiefs',
  'child childs choir choirs christian christians christina christinas christine christines',
  'christopher christophers clark clarks class classroom classrooms client clients clinic clinics',
  'close closed closeds closes closet closets coach coachs coat coats coffee coffees collaboration',
  'collaborations community communitys compost composts computer computers conference conferences',
  'consultation consultations control controls coordinator coordinators copy copys corridor',
  'corridors could coulds counseling counselings counsellor counsellors counselor counselors',
  'counter counters court courts courtyard courtyards custodial custodials custodian custodians',
  'customer customers cynthia cynthias d daily dailys dance dances danger dangers daniel danielle',
  'danielles daniels data datas david davids davis daycare daycares dean deans deborah deborahs',
  'debra debras deck decks defibrillator defibrillators denise denises dennis dental dentals',
  'dentist dentists department departments desk desks diana dianas diane dianes dining dinings',
  'dinner dinners director directors dishs do dock docks doctor doctors doe donald donalds donna',
  'donnas door doors doris dorothy dorothys douglas down downs dr drama dramas dressing dressings',
  'drinking drinkings dylan dylans e east easts education educations edward edwards eight eighth',
  'eighths eights electrical electricals elevator elevators eleven elevens elijah elijahs elizabeth',
  'elizabeths emergency emergencys emily emilys emma emmas employee employees engineering',
  'engineerings english englishs enter enters entrance entrances entry entrys equipment equipments',
  'eric erics escalator escalators ethan ethans eugene eugenes evacuate evacuates evacuation',
  'evacuations evelyn evelyns evening evenings exam examination examinations exams executive',
  'executives exit exits extinguisher extinguishers f facilities faculty facultys family familys',
  'field fields fifth fifths file files finance finances fire fires first firsts fitness five fives',
  'flammable flammables floor floors flores focus food foods for fountain fountains four fours',
  'fourth fourths foyer foyers frances frank franks freight freights friday fridays from froms',
  'front fronts g gabriel gabriels game games garage garages garcia garcias gary garys gate gates',
  'gender genders general generals generator generators gentlemen gentlemens geography geographys',
  'george georges gerald geralds girl girls gloria glorias gonzalez gonzalezs grace graces grade',
  'grades green greens gregory gregorys ground grounds guest guests guidance guidances gym',
  'gymnasium gymnasiums h had hall halls hallway hallways hannah hannahs harold harolds harris has',
  'have haves hazard hazardous hazards health healths hearing hearings heather heathers helen',
  'helens help helps henry henrys her here heres hernandez hernandezs high highs hill hills his',
  'history historys hose hoses hours housekeeping housekeepings hr huddle huddles human humans',
  'hundred hundreds i idf imaging imagings in information informations inner inners instructed',
  'instructeds interview interviews into intos is isabella isabellas it its j jack jacks jackson',
  'jacksons jacob jacobs jacqueline jacquelines james jane janes janet janets janice janices',
  'janitor janitorial janitorials janitors jason jasons jean jeans jeffrey jeffreys jennifer',
  'jennifers jeremy jeremys jerry jerrys jesse jesses jessica jessicas joan joans joe john johns',
  'johnson johnsons jonathan jonathans jones jordan jordans jose joseph josephs joses joshua',
  'joshuas joyce joyces juan juans judith judiths judy judys julia julias julie julies justin',
  'justins k karen karens katherine katherines kathleen kathleens kathryn kathryns kayla kaylas',
  'keep keeps keith keiths kelly kellys kenneth kenneths kevin kevins kim kimberly kimberlys',
  'kindergarten kindergartens king kings kit kitchen kitchenette kitchenettes kitchens kyle kyles l',
  'lab laboratory laboratorys lactation lactations ladies language languages larry larrys laundry',
  'laundrys laura lauras lauren laurens lavatory lavatorys lawrence lawrences lecture lectures lee',
  'left lefts legal legals level levels lewis library librarys lift lifts linda lindas linen linens',
  'lisa lisas listening listenings loading loadings lobby lobbys lock locked lockeds locker lockers',
  'locks logan logans loop loops lopez lopezs lori loris lounge lounges lower lowers lunch lunchs m',
  'madison madisons mail mailroom mailrooms mails main mains maintenance maintenances man manager',
  'managers margaret margarets maria marias marie maries marilyn marilyns mark marketing marketings',
  'marks martha marthas martin martinez martinezs martins mary marys mason masons math mathematics',
  'maths matthew matthews may mdf me mechanical mechanicals media medias medical medicals',
  'meditation meditations meeting meetings megan megans melissa melissas member members men meter',
  'meters mezzanine mezzanines michael michaels michelle michelles miller millers mitchell',
  'mitchells monday mondays moore moores morning mornings mother mothers mr mrs ms multipurpose',
  'multipurposes music musics must musts my n nancy nancys natalie natalies nathan nathans near',
  'nears nelson nelsons network networks neutral neutrals next nexts nguyen nguyens nicholas nicole',
  'nicoles night nights nine nines ninth ninths no noah noahs north norths not notice notices nurse',
  'nursery nurserys nurses o occupational occupationals of off office officer officers offices',
  'olivia olivias on one only onlys onto ontos open opens operations or orchestra orchestras',
  'otherwise otherwises our out outer outers over overs oxygen oxygens p pamela pamelas panel',
  'panels pantry pantrys parking parkings passenger passengers patel patels patient patients patio',
  'patios patricia patricias patrick patricks paul pauls payroll payrolls perez perezs personal',
  'personals personnel personnels peter peters pharmacy pharmacys philip philips phone phones',
  'physical physicals physics please pleases plumbing plumbings point points police polices pool',
  'pools practitioner practitioners prayer prayers preschool preschools president presidents press',
  'principal principals print printing printings prints private privates professor professors',
  'project projects public publics pull pulls pump pumps push pushs q quiet quiets r rachel rachels',
  'radiology radiologys ralph ralphs ramirez ramirezs ramp ramps randy randys ray raymond raymonds',
  'reading readings rebecca rebeccas receiving receivings reception receptionist receptionists',
  'receptions recording recordings records recovery recoverys recreation recreations recycle',
  'recycles recycling recyclings refuge refuges registrar registrars remain remains rescue rescues',
  'resource resources rest restroom restrooms rests richard richards right rights riser risers',
  'rivera riveras rm robert roberts robinson robinsons rodriguez rodriguezs roger rogers ronald',
  'ronalds roof roofs room rooms route routes roy russell russells ruth ruths ryan ryans s safe',
  'safes safety safetys sales samantha samanthas samuel samuels sanchez sanchezs sandra sandras',
  'sara sarah sarahs saras saturday saturdays sauna saunas science sciences scott scotts sean seans',
  'second seconds secretary secretarys security securitys seminar seminars server servers servery',
  'serverys service services serving servings seven sevens seventh sevenths shaft shafts shall',
  'shalls sharon sharons shelter shelters shipping shippings shirley shirleys shop shops should',
  'shoulds shower showers shut shuts side sides six sixth sixths smith smiths smoke smokes snack',
  'snacks social socials sophia sophias south souths spa special specialist specialists specials',
  'speech speechs sprinkler sprinklers stadium stadiums staff staffs stage stages stair stairs',
  'stairway stairways stairwell stairwells station stations stephanie stephanies stephen stephens',
  'steven stevens storage storages street streets student students studies studio studios study',
  'studys suite suites sunday sundays superintendent superintendents supervisor supervisors',
  'supplies supply supplys surgery surgerys susan susans t taylor taylors teacher teachers team',
  'teams technology technologys telecom telecommunications telecoms telephone telephones ten tenth',
  'tenths teresa teresas terrace terraces terry terrys testing testings thank thanks that thats the',
  'theater theaters theatre theatres their theirs them thems therapy therapys there theres these',
  'they theys third thirds this thomas thompson thompsons those thousand thousands three threes',
  'thursday thursdays timothy timothys to today todays toilet toilets tomorrow tomorrows tornado',
  'tornados torres tower towers track tracks training trainings trash trashs treatment treatments',
  'tty tuesday tuesdays twelve twelves two tyler tylers u under unders unisex unisexs unit units',
  'unless unlocked unlockeds up upper uppers us use utilities utility utilitys v valve valves',
  'vending vendings vestibule vestibules vice vices victoria victorias vincent vincents virginia',
  'virginias visitor visitors voltage voltages w wait waiting waitings waits walker walkers walter',
  'walters wang wangs warehouse warehouses warning warnings was washroom washrooms water waters',
  'wayne waynes we wednesday wednesdays weekly weeklys weight weights wellness were weres west',
  'wests what whats wheelchair wheelchairs when whens where wheres which whichs white whites who',
  'whose whoses will william williams willie willies wills wilson wilsons window windows wing wings',
  'with without withouts withs woman womans women womens work workroom workrooms works workshop',
  'workshops would woulds wright wrights writing writings x y you young youngs your yours z zachary',
  'zacharys zone zones',
].join(' ');
// @generated-lexicon-end

const VERIFIED = new Set(LEXICON_VERIFIED.split(' ').filter(Boolean));

// ---------------------------------------------------------------------------
// builtin engine: word contraction
// ---------------------------------------------------------------------------

/** Greedy longest-match contraction of a lowercase letter string.
 * `breaks` marks indices where a contraction may not span (case changes). */
function contractLetters(w: string, breaks?: Set<number>): string {
  let out = '';
  let i = 0;
  const n = w.length;
  while (i < n) {
    let hit: [string, string, Where] | undefined;
    for (const g of GROUPS_BY_FIRST.get(w[i]) ?? []) {
      const len = g[0].length;
      if (i + len > n || w.substr(i, len) !== g[0]) continue;
      if (g[2] === 'begin' && (i !== 0 || i + len >= n)) continue;
      if (g[2] === 'notbegin' && i === 0) continue;
      if (g[2] === 'mid' && (i === 0 || i + len >= n)) continue;
      // "ear" is e + ar (hearing, clear, near), not ea + r
      if (g[0] === 'ea' && w[i + 2] === 'r') continue;
      // "be" groupsign is not used before a vowel, r or n (been, berth, benjamin)
      if (g[0] === 'be' && /[aeiourn]/.test(w[i + 2])) continue;
      if (breaks) {
        let crosses = false;
        for (let k = i + 1; k < i + len; k++) if (breaks.has(k)) crosses = true;
        if (crosses) continue;
      }
      hit = g;
      break;
    }
    if (hit) {
      out += hit[1];
      i += hit[0].length;
    } else {
      out += LETTERS[w[i]] ?? '';
      i++;
    }
  }
  return out;
}

function spell(w: string): string {
  let o = '';
  for (const ch of w) o += LETTERS[ch] ?? '';
  return o;
}

/** Rule-only translation of a standalone lowercase word (no lexicon). */
function ruleWord(w: string): string {
  const ws = WORD_SIGNS[w];
  if (ws) return ws;
  // shortform + plural/possessive s keeps the shortform (firsts, yours, todays)
  if (w.endsWith('s') && SHORTFORM_SET.has(w.slice(0, -1)))
    return WORD_SIGNS[w.slice(0, -1)] + '⠎';
  let c = contractLetters(w);
  const clash = WORD_SIGN_CELLS.get(c);
  if (clash && clash !== w) {
    c = spell(w);
    const clash2 = WORD_SIGN_CELLS.get(c);
    if (clash2 && clash2 !== w) c = G1 + c;
  }
  return c;
}

/** Standalone lowercase word → cells and confidence. */
function standaloneWord(w: string): { cells: string; sure: boolean } {
  const exc = LEXICON_EXCEPTIONS[w];
  if (exc !== undefined) return { cells: exc, sure: true };
  return { cells: ruleWord(w), sure: VERIFIED.has(w) };
}

const APOS_SUFFIXES = new Set(['s', 't', 'd', 'll', 're', 've', 'm']);

// ---------------------------------------------------------------------------
// builtin engine: tokenizer and renderer
// ---------------------------------------------------------------------------

type Tok =
  | { k: 'word'; s: string }
  | { k: 'num'; s: string }
  | { k: 'punct'; s: string }
  | { k: 'space' };

/** Punctuation that binds a single letter to its neighbours. */
const JOINERS = ".&'/";
const isLetter = (c: string | undefined) => !!c && /[A-Za-z]/.test(c);
const isDigit = (c: string | undefined) => !!c && /[0-9]/.test(c);
const isApos = (c: string | undefined) => c === "'" || c === '’';

function tokenize(s: string): Tok[] {
  const toks: Tok[] = [];
  let i = 0;
  while (i < s.length) {
    const c = s[i];
    if (c === ' ') {
      toks.push({ k: 'space' });
      i++;
    } else if (isLetter(c)) {
      let j = i + 1;
      while (
        j < s.length &&
        (isLetter(s[j]) || (isApos(s[j]) && isLetter(s[j + 1])))
      )
        j++;
      toks.push({ k: 'word', s: s.slice(i, j) });
      i = j;
    } else if (
      isDigit(c) ||
      (c === '.' &&
        isDigit(s[i + 1]) &&
        !isDigit(s[i - 1]) &&
        !isLetter(s[i - 1]))
    ) {
      let j = i + 1;
      while (
        j < s.length &&
        (isDigit(s[j]) || ((s[j] === ',' || s[j] === '.') && isDigit(s[j + 1])))
      )
        j++;
      toks.push({ k: 'num', s: s.slice(i, j) });
      i = j;
    } else {
      toks.push({ k: 'punct', s: c });
      i++;
    }
  }
  return toks;
}

function renderNumber(s: string): string {
  let o = NUM;
  for (const ch of s) o += ch === ',' ? '⠂' : ch === '.' ? '⠲' : DIGITS[+ch];
  return o;
}

type CaseKind = 'lower' | 'initial' | 'upper' | 'mixed';
function caseOf(w: string): CaseKind {
  const letters = w.replace(/[^A-Za-z]/g, '');
  if (letters === letters.toLowerCase()) return 'lower';
  if (letters === letters.toUpperCase())
    return letters.length === 1 ? 'initial' : 'upper';
  if (
    letters[0] === letters[0].toUpperCase() &&
    letters.slice(1) === letters.slice(1).toLowerCase()
  )
    return 'initial';
  return 'mixed';
}

/** Insert capital indicators into an already contracted word. */
function capitalize(cells: string, kind: CaseKind, inPassage: boolean): string {
  if (inPassage || kind === 'lower') return cells;
  const ind = kind === 'upper' ? CAP_WORD : CAP;
  // the grade 1 indicator precedes capital indicators
  if (cells.startsWith(G1)) return G1 + ind + cells.slice(1);
  return ind + cells;
}

/** Mixed-case word (McDonald, PhD): per-letter capitals, contractions kept
 * inside same-case stretches. */
function mixedCaseWord(w: string): string {
  const breaks = new Set<number>();
  for (let k = 1; k < w.length; k++) {
    const a = w[k - 1],
      b = w[k];
    if ((a === a.toUpperCase()) !== (b === b.toUpperCase())) breaks.add(k);
  }
  const lower = w.toLowerCase();
  // contract per segment, then put ⠠ before every capital letter
  let out = '';
  let segStart = 0;
  const cut = [...breaks, w.length];
  for (const end of cut) {
    const seg = w.slice(segStart, end);
    const segLower = lower.slice(segStart, end);
    const isUpper = seg === seg.toUpperCase();
    const c = contractLetters(segLower);
    if (isUpper) out += (seg.length > 1 ? CAP_WORD : CAP) + c;
    else out += c;
    segStart = end;
  }
  return out;
}

/** Synchronous builtin translator. */
export function translateGrade2Builtin(text: string): BrailleResult {
  const warnings: string[] = [];
  const input = normalizeInput(text.replace(/[‘’]/g, "'"), warnings);
  if (!input) return result('', warnings, 'builtin');
  const toks = tokenize(input);

  // --- capital passages: 3+ consecutive all-caps chunks (space-separated)
  const chunks: Array<{
    from: number;
    to: number;
    caps: boolean;
    letters: boolean;
  }> = [];
  {
    let from = 0;
    for (let i = 0; i <= toks.length; i++) {
      if (i === toks.length || toks[i].k === 'space') {
        const part = toks.slice(from, i);
        const txt = part.map((t) => ('s' in t ? t.s : '')).join('');
        const letters = /[A-Za-z]/.test(txt);
        chunks.push({
          from,
          to: i,
          caps: letters && txt === txt.toUpperCase(),
          letters,
        });
        from = i + 1;
      }
    }
  }
  const passageStart = new Set<number>(); // token index where ⠠⠠⠠ goes
  const passageEnd = new Set<number>(); // token index after which ⠠⠄ goes
  const inPassage = new Set<number>();
  for (let a = 0; a < chunks.length; ) {
    if (!chunks[a].caps) {
      a++;
      continue;
    }
    let b = a;
    let last = a;
    let count = 0;
    while (b < chunks.length && (chunks[b].caps || !chunks[b].letters)) {
      if (chunks[b].caps) {
        count++;
        last = b;
      }
      b++;
    }
    if (count >= 3) {
      passageStart.add(chunks[a].from);
      passageEnd.add(chunks[last].to - 1);
      for (let c = a; c <= last; c++)
        for (let t = chunks[c].from; t < chunks[c].to; t++) inPassage.add(t);
      if (
        toks.slice(chunks[a].from, chunks[last].to).some((t) => t.k === 'num')
      )
        warnings.push(
          'capitals passage containing numbers: verify capital indicators',
        );
    }
    a = Math.max(b, a + 1);
  }

  let out = '';
  for (let i = 0; i < toks.length; i++) {
    const t = toks[i];
    const prev = toks[i - 1];
    const next = toks[i + 1];
    if (passageStart.has(i)) out += CAP_PASSAGE;

    if (t.k === 'space') out += BLANK;
    else if (t.k === 'num') out += renderNumber(t.s);
    else if (t.k === 'punct') {
      if (t.s === '"') {
        const opening =
          !prev ||
          prev.k === 'space' ||
          (prev.k === 'punct' && '([{'.includes(prev.s));
        out += opening ? '⠦' : '⠴';
      } else if (PUNCT[t.s]) out += PUNCT[t.s];
      else warnings.push(`unsupported character "${t.s}" omitted`);
    } else {
      const joinedBefore =
        prev?.k === 'punct' &&
        JOINERS.includes(prev.s) &&
        (toks[i - 2]?.k === 'word' || toks[i - 2]?.k === 'num');
      const joinedAfter =
        next?.k === 'punct' &&
        JOINERS.includes(next.s) &&
        (toks[i + 2]?.k === 'word' || toks[i + 2]?.k === 'num');
      out += renderWord(
        t.s,
        prev,
        next,
        inPassage.has(i),
        warnings,
        joinedBefore,
        joinedAfter,
      );
    }
    if (passageEnd.has(i)) out += CAP_TERM;
  }
  return result(out, warnings, 'builtin');
}

function renderWord(
  w: string,
  prev: Tok | undefined,
  next: Tok | undefined,
  passage: boolean,
  warnings: string[],
  joinedBefore = false,
  joinedAfter = false,
): string {
  const kind = caseOf(w);
  const lower = w.toLowerCase();

  // letters directly after digits: uncontracted, grade 1 indicator before a-j
  if (prev?.k === 'num') {
    let o = '';
    if (kind === 'lower') {
      if ('abcdefghij'.includes(lower[0])) o += G1;
      o += spell(lower);
    } else if (kind === 'upper' || (kind === 'initial' && w.length === 1)) {
      o += (w.length > 1 ? CAP_WORD : CAP) + spell(lower);
    } else {
      o += mixedCaseWord(w);
      warnings.push(`mixed-case letters after a number in "${w}": verify`);
    }
    if (lower.length > 2 && !/^(st|nd|rd|th)$/.test(lower))
      warnings.push(`uncontracted letters after a number: "${w}"`);
    return o;
  }

  // apostrophe forms: base + ' + suffix
  const ap = w.search(/'/);
  if (ap > 0) {
    const base = w.slice(0, ap);
    const suffix = w.slice(ap + 1);
    const sufLower = suffix.toLowerCase();
    if (!APOS_SUFFIXES.has(sufLower) || base.length === 1) {
      // O'Brien, D'Angelo, B's: treat parts as separate words
      return (
        renderWord(
          base,
          prev,
          { k: 'punct', s: "'" },
          passage,
          warnings,
          joinedBefore,
          !APOS_SUFFIXES.has(sufLower),
        ) +
        '⠄' +
        renderWord(
          suffix,
          { k: 'punct', s: "'" },
          next,
          passage,
          warnings,
          true,
          joinedAfter,
        )
      );
    }
    const bkind = caseOf(base);
    const bl = base.toLowerCase();
    let cells: string;
    if (bkind === 'mixed') {
      cells = mixedCaseWord(base);
      warnings.push(`mixed-case word "${w}": verify contractions`);
    } else {
      const sw = standaloneWord(bl);
      cells = sw.cells.startsWith(G1) ? sw.cells.slice(1) : sw.cells;
      if (!sw.sure) warnings.push(`unverified contraction for word "${base}"`);
      cells = capitalize(cells, bkind, passage);
    }
    const sufCells =
      suffix === sufLower || passage ? spell(sufLower) : CAP + spell(sufLower);
    return cells + '⠄' + sufCells;
  }

  if (kind === 'mixed') {
    if (passage) return contractLetters(lower);
    warnings.push(`mixed-case word "${w}": verify contractions`);
    return mixedCaseWord(w);
  }

  // word joined to a following number (B12, Lab2): no wordsigns, no grade 1 indicator
  if (next?.k === 'num') {
    let cells: string;
    if (lower.length === 1) cells = spell(lower);
    else {
      const exc = LEXICON_EXCEPTIONS[lower];
      if (
        !WORD_SIGNS[lower] &&
        (VERIFIED.has(lower) || (exc && !exc.startsWith(G1)))
      ) {
        cells = exc ?? contractLetters(lower);
      } else {
        cells = contractLetters(lower);
        warnings.push(`unverified contraction for "${w}" joined to a number`);
      }
    }
    return capitalize(cells, kind, passage);
  }

  // abbreviation "St." is spelled out by liblouis
  if (lower === 'st' && next?.k === 'punct' && next.s === '.') {
    return capitalize(spell(lower), kind, passage);
  }

  // lower wordsigns touching punctuation are spelled out
  const touchesPunct =
    (next?.k === 'punct' && '.,;:!?"”'.includes(next.s)) ||
    (prev?.k === 'punct' && '"“'.includes(prev.s));
  if (touchesPunct && LOWER_WORD_PUNCT[lower]) {
    if (!(next?.k === 'punct' && '.,"'.includes(next.s)))
      warnings.push(`lower wordsign "${w}" next to punctuation: verify`);
    return capitalize(LOWER_WORD_PUNCT[lower], kind, passage);
  }

  // a single letter joined to other letters by . & or ' (U.S., e.g., Q&A, I'm)
  // is not standing alone, so it needs no grade 1 indicator
  if (lower.length === 1 && (joinedBefore || joinedAfter)) {
    return capitalize(spell(lower), kind, passage);
  }

  const sw = standaloneWord(lower);
  if (!sw.sure) warnings.push(`unverified contraction for word "${w}"`);
  return capitalize(sw.cells, kind, passage);
}

/** Internal hooks for the test/generation harness. */
export const __builtinInternals = { ruleWord, contractLetters, standaloneWord };
