// An ADA sign program. Return the sign as data: the builder adds contracted
// (Grade 2) braille, holds every ADA §703 rule and makes the 3D model, so
// any slider value here gives a sign that passes or says why it doesn't.
// Lengths are millimetres unless a slider says inches.

export const meta = {
  name: 'Office with name',
  description:
    'A tactile room number, with the occupant printed flush below the braille.',
};

export const params = {
  room: 'Office 112',
  person: 'Alex Rivera',
  role: '',
  letterHeight: 16,
  widthIn: 8,
  heightIn: 4,
  corners: 4,
  align: 'center',
  accent: 'rule',
  border: false,
};

export function controls(gui) {
  gui.add(params, 'room').name('Room');
  gui.add(params, 'person').name('Name (printed flush)');
  gui.add(params, 'role').name('Title (printed flush)');
  gui.add(params, 'letterHeight', 15.9, 25, 0.5).name('Letter height (mm)');
  gui.add(params, 'widthIn', 6, 12, 0.5).name('Width (in)');
  gui.add(params, 'heightIn', 3, 6, 0.25).name('Height (in)');
  gui.add(params, 'corners', 0, 20, 1).name('Corner radius (mm)');
  gui.add(params, 'align', ['center', 'left']).name('Alignment');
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
    tactile: [p.room],
    visual: [p.person, p.role].filter(Boolean),
    align: p.align,
    border: p.border,
    accents: accents(p.accent),
  };
}
