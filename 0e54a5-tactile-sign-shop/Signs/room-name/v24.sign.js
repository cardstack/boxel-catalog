export const meta = {
  name: 'Office with name',
  description:
    'A tactile room number with an occupant name and optional logo printed flush.',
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
  logoPath: 'M15 15H85V30H60V85H40V30H15Z',
  logoSize: 30,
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
  gui.add(params, 'logoPath').name('Logo SVG path (0–100 viewBox)');
  gui.add(params, 'logoSize', 10, 40, 1).name('Logo size (mm)');
}

const IN = 25.4;

function accents(kind) {
  if (kind === 'top band') return [{ kind: 'band', edge: 'top', size: 12 }];
  if (kind === 'bottom band')
    return [{ kind: 'band', edge: 'bottom', size: 12 }];
  if (kind === 'side band') return [{ kind: 'band', edge: 'left', size: 14 }];
  if (kind === 'rule') return [{ kind: 'rule', thickness: 1.4, length: 0.45 }];
  return [];
}

export default function sign(p) {
  const decoration = accents(p.accent);
  const logoPath = String(p.logoPath || '').trim();

  if (logoPath) {
    decoration.push({
      kind: 'path',
      d: logoPath,
      x: 8,
      y: 8,
      w: p.logoSize,
      h: p.logoSize,
      viewBox: [0, 0, 100, 100],
    });
  }

  return {
    width: p.widthIn * IN,
    minHeight: p.heightIn * IN,
    cornerRadius: p.corners,
    capHeight: p.letterHeight,
    tactile: [p.room],
    visual: [p.person, p.role].filter(Boolean),
    align: p.align,
    border: p.border,
    accents: decoration,
  };
}
