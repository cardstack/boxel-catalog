// A sign design. It returns the sign as data: the builder adds contracted
// (Grade 2) braille, keeps every ADA rule and makes the printable model, so
// any choice here gives a sign that passes or says why it doesn't.
// Shoppers see the labels below, so they stay in plain shop language.

export const meta = {
  name: 'All-gender restroom',
  description: 'A symbol at the top, with the word and Braille below it.',
};

export const params = {
  text: 'Restroom',
  symbol: 'all-gender',
  letterSize: 'Small',
  spacing: 'Standard',
  corners: 'Soft',
  touch: 'none',
  frame: false,
  size: '6 × 9 in',
};

// The sizes we sell this style in. Each is its own SKU.
const SIZES = { '6 × 9 in': [6, 9], '8 × 10 in': [8, 10] };

export function controls(gui) {
  gui.add(params, 'text').name('Word');
  gui
    .add(params, 'symbol', {
      Men: 'men',
      Women: 'women',
      'All gender': 'all-gender',
      Accessible: 'accessible',
      'Baby changing': 'baby-change',
    })
    .name('Symbol');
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

export default function sign(p) {
  return {
    width: (SIZES[p.size] ?? SIZES['6 × 9 in'])[0] * IN,
    minHeight: (SIZES[p.size] ?? SIZES['6 × 9 in'])[1] * IN,
    cornerRadius: CORNERS[p.corners] ?? 5,
    capHeight: LETTER_SIZES[p.letterSize] ?? 19,
    letterGap: SPACING[p.spacing] ?? 3.6,
    border: p.frame,
    accents: touches(p.touch),
    pictogram: p.symbol,
    tactile: [p.text],
  };
}
