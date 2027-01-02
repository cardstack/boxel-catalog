// A sign design. It returns the sign as data: the builder adds contracted
// (Grade 2) braille, keeps every ADA rule and makes the printable model, so
// any choice here gives a sign that passes or says why it doesn't.
// Shoppers see the labels below, so they stay in plain shop language.

export const meta = {
  name: 'Notice plate',
  description: 'A short notice for a door or wall.',
};

export const params = {
  message: 'Employees Only',
  lettering: 'Standard',
  corners: 'Square',
  touch: 'none',
  size: '10 × 2 in',
};

// The sizes we sell this style in. Each is its own SKU.
const SIZES = { '10 × 2 in': [10, 2], '9 × 2 in': [9, 2] };

export function controls(gui) {
  gui
    .add(params, 'message', [
      'Employees Only',
      'Authorized Personnel Only',
      'Keep Door Closed',
      'Private',
      'Staff Only',
      'Please Knock',
    ])
    .name('Message');
  gui
    .add(params, 'lettering', ['Small', 'Standard', 'Large'])
    .name('Letter size');
  gui.add(params, 'size', Object.keys(SIZES)).name('Size');
  gui.add(params, 'corners', Object.keys(CORNERS)).name('Corners');
  gui.add(params, 'touch', TOUCHES).name('Finishing touch');
}

const IN = 25.4;

// Letter sizes, all within ADA's 5/8 to 2 inches.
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
    kind: 'plate',
    width: (SIZES[p.size] ?? SIZES['10 × 2 in'])[0] * IN,
    minHeight: (SIZES[p.size] ?? SIZES['10 × 2 in'])[1] * IN,
    cornerRadius: CORNERS[p.corners] ?? 5,
    accents: touches(p.touch),
    visual: [String(p.message).toUpperCase()],
    visualSizes: [{ Small: 9, Standard: 12, Large: 15 }[p.lettering] ?? 12],
  };
}
