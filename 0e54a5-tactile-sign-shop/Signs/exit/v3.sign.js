// A sign design. It returns the sign as data: the builder adds contracted
// (Grade 2) braille, keeps every ADA rule and makes the printable model, so
// any choice here gives a sign that passes or says why it doesn't.
// Shoppers see the labels below, so they stay in plain shop language.

export const meta = {
  name: 'Room number',
  description: 'A number on a square sign.',
};

export const params = {
  text: '204',
  letterSize: 'Large',
  spacing: 'Standard',
  corners: 'Round',
  touch: 'none',
  frame: false,
  widthIn: 6,
  heightIn: 6,
};

const WIDTH_MIN = 4;
const WIDTH_MAX = 10;
const HEIGHT_MIN = 2;
const HEIGHT_MAX = 10;

export function controls(gui) {
  gui.add(params, 'text').name('Sign text');
  gui.add(params, 'letterSize', Object.keys(LETTER_SIZES)).name('Letter size');
  gui.add(params, 'spacing', Object.keys(SPACING)).name('Letter spacing');
  gui.add(params, 'widthIn', WIDTH_MIN, WIDTH_MAX, 0.5).name('Width (in)');
  gui.add(params, 'heightIn', HEIGHT_MIN, HEIGHT_MAX, 0.25).name('Height (in)');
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

// Flush finishing touches in the third colour. Never raised, so they can't
// be mistaken for something to read by touch.
const TOUCHES = {
  None: 'none',
  Underline: 'rule',
  'Colour band, top': 'top band',
  'Colour band, bottom': 'bottom band',
  'Colour band, side': 'side band',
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
    width: p.widthIn * IN,
    minHeight: p.heightIn * IN,
    cornerRadius: CORNERS[p.corners] ?? 5,
    capHeight: LETTER_SIZES[p.letterSize] ?? 19,
    letterGap: SPACING[p.spacing] ?? 3.6,
    border: p.frame,
    accents: touches(p.touch),
    tactile: [p.text],
  };
}
