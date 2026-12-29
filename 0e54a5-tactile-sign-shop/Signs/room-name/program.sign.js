// A sign design. It returns the sign as data: the builder adds contracted
// (Grade 2) braille, keeps every ADA rule and makes the printable model, so
// any choice here gives a sign that passes or says why it doesn't.
// Shoppers see the labels below, so they stay in plain shop language.

export const meta = {
  name: 'Room name',
  description: 'A named room on one or two lines.',
};

export const params = {
  text: 'Conference Room',
  twoLines: true,
  letterSize: 'Standard',
  spacing: 'Standard',
  corners: 'Soft',
  touch: 'none',
  frame: false,
  align: 'center',
  size: '8 × 4 in',
};

// The sizes we sell this style in. Each is its own SKU.
const SIZES = { '8 × 4 in': [8, 4], '10 × 4 in': [10, 4], '8 × 8 in': [8, 8] };

export function controls(gui) {
  gui.add(params, 'text').name('Room name');
  gui.add(params, 'twoLines').name('Split onto two lines');
  gui
    .add(params, 'align', { Centered: 'center', Left: 'left' })
    .name('Alignment');
  gui.add(params, 'size', Object.keys(SIZES)).name('Size');
  gui.add(params, 'letterSize', Object.keys(LETTER_SIZES)).name('Letter size');
  gui.add(params, 'spacing', Object.keys(SPACING)).name('Letter spacing');
  gui.add(params, 'corners', Object.keys(CORNERS)).name('Corners');
  gui.add(params, 'touch', TOUCHES).name('Finishing touch');
  gui.add(params, 'frame').name('Raised frame');
}

const IN = 25.4;

// Letter sizes, all within ADA's 5/8 to 2 inches.
const LETTER_SIZES = {
  Small: 16,
  Standard: 19,
  Large: 25.4,
  'Extra large': 38,
};
const SPACING = { Snug: 3.2, Standard: 3.6, Airy: 5 };
const CORNERS = { Square: 1, Soft: 5, Round: 14 };

// Flush finishing touches in the third color. Never raised, so they can't
// be mistaken for something to read by touch.
const TOUCHES = {
  None: 'none',
  Underline: 'rule',
  'Color band, top': 'top band',
  'Color band, bottom': 'bottom band',
  'Color band, side': 'side band',
};

function touches(kind) {
  if (kind === 'top band') return [{ kind: 'band', edge: 'top', size: 12 }];
  if (kind === 'bottom band')
    return [{ kind: 'band', edge: 'bottom', size: 12 }];
  if (kind === 'side band') return [{ kind: 'band', edge: 'left', size: 14 }];
  if (kind === 'rule') return [{ kind: 'rule', thickness: 1.4, length: 0.45 }];
  return [];
}

function splitLines(text, twoLines) {
  const words = String(text).trim().split(' ').filter(Boolean);
  if (!twoLines || words.length < 2) return [words.join(' ')];
  const half = Math.ceil(words.length / 2);
  return [words.slice(0, half).join(' '), words.slice(half).join(' ')];
}

export default function sign(p) {
  return {
    width: (SIZES[p.size] ?? SIZES['8 × 4 in'])[0] * IN,
    minHeight: (SIZES[p.size] ?? SIZES['8 × 4 in'])[1] * IN,
    cornerRadius: CORNERS[p.corners] ?? 5,
    capHeight: LETTER_SIZES[p.letterSize] ?? 19,
    letterGap: SPACING[p.spacing] ?? 3.6,
    border: p.frame,
    accents: touches(p.touch),
    tactile: splitLines(p.text, p.twoLines),
    align: p.align,
  };
}
