// The tutorial's scripts: each chapter is one scored scene on a fixed 960x540
// stage. Every part (a tile, the cursor, a line of status) carries keyframes
// for the chapter's whole running time, so a chapter can be played, paused
// and scrubbed like Reverie's own films. Nothing here touches real cards.
import { strictTimes, type Track } from './reverie';

export interface Pic {
  url: string | null;
  title: string;
  colours: string[];
  reason: string;
}

export interface Part {
  id: string;
  kind: string;
  w: number;
  h: number;
  text?: string;
  sub?: string;
  cls?: string;
  pic?: Pic;
  pics?: Pic[];
  colour?: string | null;
  track: Track;
}

export interface Script {
  id: string;
  total: number;
  parts: Part[];
}

export interface TutorialData {
  id: string;
  boardTitle: string;
  pics: Record<string, Pic>;
  groups: Record<string, string | null>;
  instruction: string;
  summary: string;
  storyTitle: string;
  sceneCount: number;
  scenePics: Pic[];
}

export interface Chapter {
  key: string;
  title: string;
  line: string;
}

/**
 * The staged chapters are choreographed around the sample Glasshouse
 * Wedding film (Story/our-day): these images, in its Greens, Golds and
 * Venue groups. A film without them can't stage the tutorial.
 */
export const STAGED_IMAGES = [
  'fern-arch',
  'eucalyptus-runner',
  'gold-cutlery',
  'glasshouse-dusk',
  'candle-tables',
];

/** Whether a film's images include every one the staged chapters use. */
export function fitsTutorial(pics: Record<string, unknown>): boolean {
  return STAGED_IMAGES.every((slug) => Boolean(pics[slug]));
}

export const CHAPTERS: Chapter[] = [
  {
    key: 'attach',
    title: 'Attach an image',
    line: 'Paste a link or upload a file. The new image lands in Just added.',
  },
  {
    key: 'placed',
    title: 'Reverie places it',
    line: 'It reads the colours and your rules, picks a group and says why.',
  },
  {
    key: 'correct',
    title: 'Move it if it is wrong',
    line: 'Drag an image to the group where you think it belongs.',
  },
  {
    key: 'learn',
    title: 'Reverie learns why',
    line: 'Each move becomes a plain rule you can read and edit. Next time, the rule wins.',
  },
  {
    key: 'film',
    title: 'Ask for a film',
    line: 'Tell the agent what the story is about. It writes the scenes from your images.',
  },
  {
    key: 'watch',
    title: 'Watch it',
    line: 'This is the film the agent made from the board. Play it, or jump to a scene.',
  },
];

/* keyframes */

type Prop = 'x' | 'y' | 'o' | 's' | 'r';
const PROPS: Prop[] = ['x', 'y', 'o', 's', 'r'];
type V = Record<Prop, number>;

/** At time t (seconds) the part has these values; a key with only t holds. */
export interface Key {
  t: number;
  x?: number;
  y?: number;
  o?: number;
  s?: number;
  r?: number;
  snap?: boolean;
}

function pick(k: Key): Partial<V> {
  let out: Partial<V> = {};
  for (let p of PROPS) {
    let v = k[p];
    if (typeof v === 'number') out[p] = v;
  }
  return out;
}

const smooth = (p: number) =>
  p < 0.5 ? 4 * p * p * p : 1 - Math.pow(-2 * p + 2, 3) / 2;
const r3 = (n: number) => Math.round(n * 1000) / 1000;

export function track(total: number, keys: Key[]): Track {
  let sorted = [...keys].sort((a, b) => a.t - b.t);
  let t0 = sorted[0]?.t ?? 0;
  let cur: V = { x: 0, y: 0, o: 1, s: 1, r: 0 };
  for (let k of sorted) if (k.t <= t0) cur = { ...cur, ...pick(k) };
  let times: number[] = [];
  let xs: number[] = [];
  let ys: number[] = [];
  let op: number[] = [];
  let sc: number[] = [];
  let rot: number[] = [];
  let push = (t: number, v: V) => {
    times.push(Math.min(1, Math.max(0, t / total)));
    xs.push(r3(v.x));
    ys.push(r3(v.y));
    op.push(r3(v.o));
    sc.push(r3(v.s));
    rot.push(r3(v.r));
  };
  push(0, cur);
  let at = 0;
  for (let k of sorted) {
    let t = Math.min(total, Math.max(k.t, at));
    let next: V = { ...cur, ...pick(k) };
    let same = PROPS.every((p) => next[p] === cur[p]);
    if (same) {
      if (t > at) {
        push(t, cur);
        at = t;
      }
      continue;
    }
    if (k.snap || t - at < 0.02) {
      push(t, cur);
      t = Math.min(total, t + 0.01);
      push(t, next);
    } else {
      for (let i = 1; i <= 8; i++) {
        let p = smooth(i / 8);
        let v = { ...cur };
        for (let q of PROPS) v[q] = cur[q] + (next[q] - cur[q]) * p;
        push(at + ((t - at) * i) / 8, v);
      }
    }
    cur = next;
    at = t;
  }
  push(total, cur);
  return {
    times: strictTimes(times),
    x: xs,
    y: ys,
    opacity: op,
    scale: sc,
    rotate: rot,
  };
}

class Sheet {
  parts: Part[] = [];
  id: string;
  total: number;
  constructor(id: string, total: number) {
    this.id = id;
    this.total = total;
  }
  add(
    name: string,
    kind: string,
    w: number,
    h: number,
    keys: Key[],
    extra: Partial<Part> = {},
  ) {
    this.parts.push({
      ...extra,
      id: this.id + '-' + name,
      kind,
      w,
      h,
      track: track(this.total, keys),
    });
  }
  done(): Script {
    return { id: this.id, total: this.total, parts: this.parts };
  }
}

/* the staged board */

const TILE_W = 190;
const TILE_H = 148;
const TILE_TOP = 212;
const COL_W = 210;
const COL_TOP = 178;
const COL_H = 346;
const COLS4: Record<string, number> = {
  'Just added': 40,
  Greens: 266,
  Golds: 492,
  Venue: 718,
};
const COLS3: Record<string, number> = { Greens: 40, Golds: 266, Venue: 492 };

function at(cols: Record<string, number>, col: string, k: number) {
  return { x: (cols[col] ?? 40) + 10, y: TILE_TOP + k * 160 };
}

function pic(d: TutorialData, slug: string): Pic {
  return (
    d.pics[slug] ?? {
      url: null,
      title: slug.replace(/-/g, ' '),
      colours: [],
      reason: '',
    }
  );
}

function slugOf(s: string) {
  return s.toLowerCase().replace(/[^a-z]+/g, '-');
}

function column(s: Sheet, d: TutorialData, name: string, keys: Key[]) {
  let isNew = name === 'Just added';
  s.add('col-' + slugOf(name), 'column', COL_W, COL_H, keys, {
    text: name,
    colour: isNew ? null : (d.groups[name] ?? null),
    cls: isNew ? 'is-new' : '',
  });
}

function tile(s: Sheet, d: TutorialData, slug: string, keys: Key[]) {
  s.add('tile-' + slug, 'tile', TILE_W, TILE_H, keys, { pic: pic(d, slug) });
}

function status(s: Sheet, name: string, text: string, keys: Key[]) {
  s.add(name, 'text', 880, 26, [{ t: 0, x: 40, y: 148 }, ...keys], {
    text,
    cls: 'status',
  });
}

function ripple(s: Sheet, name: string, cx: number, cy: number, when: number) {
  s.add(name, 'ripple', 44, 44, [
    { t: 0, x: cx - 22, y: cy - 22, o: 0, s: 0.4 },
    { t: when },
    { t: when + 0.01, o: 0.9, s: 0.6, snap: true },
    { t: when + 0.6, o: 0, s: 2 },
  ]);
}

function cursor(s: Sheet, keys: Key[]) {
  s.add('cursor', 'cursor', 28, 28, keys);
}

function boardChrome(s: Sheet, d: TutorialData, filled: Key[] | null) {
  s.add('eyebrow', 'text', 700, 20, [{ t: 0, x: 40, y: 20 }], {
    text: 'Board · ' + d.boardTitle,
    cls: 'eyebrow-t',
  });
  s.add('title', 'text', 700, 48, [{ t: 0, x: 40, y: 40 }], {
    text: d.boardTitle,
    cls: 'h',
  });
  s.add('input', 'input', 600, 44, [{ t: 0, x: 40, y: 96 }], { text: '' });
  if (filled) {
    s.add(
      'input-filled',
      'input',
      600,
      44,
      [{ t: 0, x: 40, y: 96, o: 0 }, ...filled],
      {
        text: pic(d, 'fern-arch').url || 'https://example.com/fern-arch.jpg',
      },
    );
  }
  s.add('attach', 'button', 120, 44, [{ t: 0, x: 652, y: 96 }], {
    text: 'Attach',
    cls: 'primary',
  });
  s.add('upload', 'button', 136, 44, [{ t: 0, x: 784, y: 96 }], {
    text: 'Upload a file',
  });
}

function attach(d: TutorialData): Script {
  let s = new Sheet(d.id + '-tut-attach', 7);
  boardChrome(s, d, [
    { t: 1.8 },
    { t: 2.5, o: 1 },
    { t: 4.2 },
    { t: 4.4, o: 0 },
  ]);
  for (let name of Object.keys(COLS4))
    column(s, d, name, [{ t: 0, x: COLS4[name], y: COL_TOP }]);
  tile(s, d, 'eucalyptus-runner', [{ t: 0, ...at(COLS4, 'Greens', 0) }]);
  tile(s, d, 'gold-cutlery', [{ t: 0, ...at(COLS4, 'Golds', 0) }]);
  tile(s, d, 'glasshouse-dusk', [{ t: 0, ...at(COLS4, 'Golds', 1) }]);
  tile(s, d, 'candle-tables', [{ t: 0, ...at(COLS4, 'Venue', 0) }]);
  tile(s, d, 'fern-arch', [
    { t: 0, ...at(COLS4, 'Just added', 0), o: 0, s: 0.9 },
    { t: 4.3 },
    { t: 4.9, o: 1, s: 1 },
  ]);
  status(s, 'status-1', 'Attached. Reverie is placing it…', [
    { t: 0, o: 0 },
    { t: 4.5 },
    { t: 4.9, o: 1 },
  ]);
  ripple(s, 'ripple-input', 300, 118, 1.5);
  ripple(s, 'ripple-attach', 712, 118, 3.9);
  cursor(s, [
    { t: 0, x: 900, y: 520, o: 0 },
    { t: 0.3, o: 1 },
    { t: 1.4, x: 300, y: 118 },
    { t: 1.5, s: 0.82 },
    { t: 1.65, s: 1 },
    { t: 3.0 },
    { t: 3.8, x: 712, y: 118 },
    { t: 3.9, s: 0.82 },
    { t: 4.05, s: 1 },
    { t: 5.2 },
    { t: 6.2, x: 880, y: 470 },
  ]);
  return s.done();
}

function placed(d: TutorialData): Script {
  let s = new Sheet(d.id + '-tut-placed', 7.2);
  boardChrome(s, d, null);
  column(s, d, 'Just added', [
    { t: 0, x: COLS4['Just added'], y: COL_TOP },
    { t: 4.3 },
    { t: 4.9, o: 0 },
  ]);
  for (let name of Object.keys(COLS3)) {
    column(s, d, name, [
      { t: 0, x: COLS4[name], y: COL_TOP },
      { t: 4.9 },
      { t: 5.8, x: COLS3[name] },
    ]);
  }
  let shift = (col: string, k: number): Key[] => [
    { t: 0, ...at(COLS4, col, k) },
    { t: 4.9 },
    { t: 5.8, ...at(COLS3, col, k) },
  ];
  tile(s, d, 'eucalyptus-runner', shift('Greens', 0));
  tile(s, d, 'gold-cutlery', shift('Golds', 0));
  tile(s, d, 'glasshouse-dusk', shift('Golds', 1));
  tile(s, d, 'candle-tables', shift('Venue', 0));
  tile(s, d, 'fern-arch', [
    { t: 0, ...at(COLS4, 'Just added', 0) },
    { t: 0.6, s: 1.04 },
    { t: 1.4, s: 1 },
    { t: 2.1, s: 1.04 },
    { t: 2.8, s: 1 },
    { t: 3.9, ...at(COLS4, 'Greens', 1) },
    { t: 4.9 },
    { t: 5.8, ...at(COLS3, 'Greens', 1) },
  ]);
  let fern = pic(d, 'fern-arch');
  status(s, 'status-1', 'Reverie is placing 1 new image…', [
    { t: 2.7 },
    { t: 3.0, o: 0 },
  ]);
  status(
    s,
    'status-2',
    'Reverie put “' +
      fern.title +
      '” in Greens — ' +
      (fern.reason || 'its greens') +
      '.',
    [{ t: 0, o: 0 }, { t: 3.9 }, { t: 4.3, o: 1 }],
  );
  s.add(
    'hint',
    'text',
    190,
    160,
    [{ t: 0, x: 734, y: 200, o: 0 }, { t: 5.8 }, { t: 6.4, o: 1 }],
    {
      text: 'Not where you would put it? Drag it to another group.',
      cls: 'hint',
    },
  );
  return s.done();
}

function correct(d: TutorialData): Script {
  let s = new Sheet(d.id + '-tut-correct', 8.4);
  boardChrome(s, d, null);
  for (let name of Object.keys(COLS3))
    column(s, d, name, [{ t: 0, x: COLS3[name], y: COL_TOP }]);
  s.add('drop', 'drop', TILE_W, TILE_H, [
    { t: 0, ...at(COLS3, 'Venue', 1), o: 0 },
    { t: 2.4 },
    { t: 2.8, o: 1 },
    { t: 3.7 },
    { t: 3.9, o: 0 },
  ]);
  tile(s, d, 'eucalyptus-runner', [{ t: 0, ...at(COLS3, 'Greens', 0) }]);
  tile(s, d, 'fern-arch', [{ t: 0, ...at(COLS3, 'Greens', 1) }]);
  tile(s, d, 'gold-cutlery', [{ t: 0, ...at(COLS3, 'Golds', 0) }]);
  tile(s, d, 'candle-tables', [{ t: 0, ...at(COLS3, 'Venue', 0) }]);
  let from = at(COLS3, 'Golds', 1);
  let to = at(COLS3, 'Venue', 1);
  tile(s, d, 'glasshouse-dusk', [
    { t: 0, ...from },
    { t: 1.8 },
    { t: 2.0, s: 1.06, r: -3 },
    { t: 3.6, ...to },
    { t: 3.8, s: 1, r: 0 },
  ]);
  s.add(
    'hint',
    'text',
    190,
    160,
    [{ t: 0, x: 734, y: 200 }, { t: 3.9 }, { t: 4.3, o: 0 }],
    {
      text: 'Not where you would put it? Drag it to another group.',
      cls: 'hint',
    },
  );
  s.add(
    'thinking',
    'text',
    190,
    160,
    [{ t: 0, x: 734, y: 200, o: 0 }, { t: 4.6 }, { t: 5.1, o: 1 }],
    {
      text: 'Reverie is working out why you moved it…',
      cls: 'hint',
    },
  );
  let dusk = pic(d, 'glasshouse-dusk');
  status(s, 'status-1', 'Moved “' + dusk.title + '” to Venue.', [
    { t: 0, o: 0 },
    { t: 3.9 },
    { t: 4.3, o: 1 },
  ]);
  cursor(s, [
    { t: 0, x: 900, y: 520, o: 0 },
    { t: 0.3, o: 1 },
    { t: 1.6, x: from.x + 95, y: from.y + 60 },
    { t: 1.8, s: 0.85 },
    { t: 2.0 },
    { t: 3.6, x: to.x + 95, y: to.y + 60 },
    { t: 3.8, s: 1 },
    { t: 5.0 },
    { t: 6.0, x: 880, y: 500 },
  ]);
  return s.done();
}

function learn(d: TutorialData): Script {
  let s = new Sheet(d.id + '-tut-learn', 8);
  boardChrome(s, d, null);
  for (let name of Object.keys(COLS3))
    column(s, d, name, [{ t: 0, x: COLS3[name], y: COL_TOP }]);
  tile(s, d, 'eucalyptus-runner', [{ t: 0, ...at(COLS3, 'Greens', 0) }]);
  tile(s, d, 'fern-arch', [{ t: 0, ...at(COLS3, 'Greens', 1) }]);
  tile(s, d, 'gold-cutlery', [{ t: 0, ...at(COLS3, 'Golds', 0) }]);
  tile(s, d, 'candle-tables', [{ t: 0, ...at(COLS3, 'Venue', 0) }]);
  tile(s, d, 'glasshouse-dusk', [{ t: 0, ...at(COLS3, 'Venue', 1) }]);
  s.add(
    'panel',
    'panel',
    210,
    COL_H,
    [{ t: 0, x: 758, y: COL_TOP, o: 0 }, { t: 0.3 }, { t: 1.1, x: 718, o: 1 }],
    { text: 'Learned from you' },
  );
  let dusk = pic(d, 'glasshouse-dusk');
  let tables = pic(d, 'candle-tables');
  let rule = 'Photos of the venue go in Venue, whatever their colour.';
  s.add(
    'rule-old',
    'rule',
    186,
    104,
    [
      { t: 0, x: 730, y: 222, o: 0 },
      { t: 0.7 },
      { t: 1.2, o: 1 },
      { t: 1.4 },
      { t: 2.0, y: 338 },
    ],
    {
      text: 'Pictures of the reception tables go in Venue.',
      sub: 'Taught by moving “' + tables.title + '”',
    },
  );
  s.add(
    'rule-new',
    'rule',
    186,
    104,
    [{ t: 0, x: 730, y: 236, o: 0 }, { t: 1.9 }, { t: 2.6, o: 1, y: 222 }],
    {
      text: rule,
      sub: 'Taught by moving “' + dusk.title + '”',
      cls: 'new',
    },
  );
  status(s, 'status-1', 'New rule: “' + rule + '”', [
    { t: 0, o: 0 },
    { t: 2.6 },
    { t: 3.0, o: 1 },
    { t: 5.0 },
    { t: 5.3, o: 0 },
  ]);
  status(
    s,
    'status-2',
    'Next time, a photo of the venue goes straight to Venue.',
    [{ t: 0, o: 0 }, { t: 5.3 }, { t: 5.7, o: 1 }],
  );
  cursor(s, [
    { t: 0, x: 900, y: 520, o: 0 },
    { t: 2.6 },
    { t: 3.0, o: 1 },
    { t: 4.0, x: 830, y: 270 },
    { t: 5.8 },
    { t: 6.8, x: 900, y: 520, o: 0 },
  ]);
  return s.done();
}

function film(d: TutorialData): Script {
  let s = new Sheet(d.id + '-tut-film', 9.4);
  s.add('eyebrow', 'text', 420, 20, [{ t: 0, x: 40, y: 20 }], {
    text: 'Board · ' + d.boardTitle,
    cls: 'eyebrow-t',
  });
  s.add('title', 'text', 420, 48, [{ t: 0, x: 40, y: 40 }], {
    text: 'Films from this board',
    cls: 'h',
  });
  s.add('draft', 'button', 300, 48, [{ t: 0, x: 40, y: 106 }], {
    text: 'Draft a film with the agent',
  });
  s.add(
    'chat',
    'chat',
    450,
    540,
    [{ t: 0, x: 570, y: 0, o: 0 }, { t: 1.7 }, { t: 2.4, x: 510, o: 1 }],
    { text: 'Reverie · a film from ' + d.boardTitle },
  );
  s.add(
    'ask',
    'bubble',
    400,
    128,
    [{ t: 0, x: 534, y: 92, o: 0 }, { t: 2.7 }, { t: 3.2, o: 1, y: 80 }],
    { text: d.instruction, sub: 'You', cls: 'me' },
  );
  s.add(
    'dots',
    'text',
    200,
    26,
    [
      { t: 0, x: 534, y: 230, o: 0 },
      { t: 3.5 },
      { t: 3.8, o: 1 },
      { t: 4.6 },
      { t: 4.9, o: 0 },
    ],
    { text: 'Writing scenes…', cls: 'dots' },
  );
  s.add(
    'reply',
    'bubble',
    400,
    128,
    [{ t: 0, x: 534, y: 240, o: 0 }, { t: 4.8 }, { t: 5.3, o: 1, y: 228 }],
    { text: d.summary, sub: 'Agent', cls: 'agent' },
  );
  s.add(
    'story',
    'story',
    430,
    240,
    [
      { t: 0, x: 40, y: 196, o: 0, s: 0.94 },
      { t: 5.6 },
      { t: 6.3, o: 1, s: 1 },
    ],
    {
      text: d.storyTitle,
      sub: 'Film · ' + d.sceneCount + ' scenes · draft',
      pic: d.scenePics[0],
      pics: d.scenePics.slice(0, 6),
    },
  );
  ripple(s, 'ripple-draft', 190, 130, 1.4);
  ripple(s, 'ripple-story', 250, 300, 8.3);
  cursor(s, [
    { t: 0, x: 620, y: 520, o: 0 },
    { t: 0.3, o: 1 },
    { t: 1.3, x: 190, y: 130 },
    { t: 1.4, s: 0.82 },
    { t: 1.55, s: 1 },
    { t: 2.2 },
    { t: 3.0, x: 300, y: 480 },
    { t: 6.8 },
    { t: 8.2, x: 250, y: 300 },
    { t: 8.3, s: 0.82 },
    { t: 8.45, s: 1 },
  ]);
  return s.done();
}

/** One script per staged chapter; the last chapter plays the real film instead. */
export function buildChapters(d: TutorialData): Script[] {
  return [attach(d), placed(d), correct(d), learn(d), film(d)];
}
