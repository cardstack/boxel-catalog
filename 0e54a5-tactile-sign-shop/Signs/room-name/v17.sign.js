// An ADA sign program. Return the sign as data: the builder adds contracted
// (Grade 2) braille, holds every ADA §703 rule and makes the 3D model, so
// any slider value here gives a sign that passes or says why it doesn't.
// Lengths are millimetres unless a slider says inches.

export const meta = {
  name: 'Exit',
  description: 'The tactile exit sign for an egress door.',
};

export const params = {
  text: 'Exit',
  letterHeight: 25.4,
  letterGap: 3.6,
  widthIn: 6,
  heightIn: 3,
  corners: 6,
  accent: 'none',
  border: false,
};

export function controls(gui) {
  gui.add(params, 'text').name('Sign text');
  gui.add(params, 'letterHeight', 15.9, 50.8, 0.5).name('Letter height (mm)');
  gui.add(params, 'letterGap', 3.2, 8, 0.1).name('Letter gap (mm)');
  gui.add(params, 'widthIn', 4, 10, 0.5).name('Width (in)');
  gui.add(params, 'heightIn', 2, 10, 0.25).name('Height (in)');
  gui.add(params, 'corners', 0, 30, 1).name('Corner radius (mm)');
  gui
    .add(params, 'accent', [
      'none',
      'top band',
      'bottom band',
      'side band',
      'rule',
    ])
    .name('Accent');
  gui.add(params, 'border').name('Raised border');
}

const IN = 25.4;

// Flush inlay decoration in the third colour. Never raised, so it can't be
// mistaken for a tactile element.
function accents(kind) {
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
    cornerRadius: p.corners,
    capHeight: p.letterHeight,
    letterGap: p.letterGap,
    tactile: [p.text],
    border: p.border,
    accents: accents(p.accent),
  };
}
