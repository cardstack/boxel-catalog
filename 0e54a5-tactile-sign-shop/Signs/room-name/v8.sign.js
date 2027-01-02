// An ADA sign program. Return the sign as data: the builder adds contracted
// (Grade 2) braille, holds every ADA §703 rule and makes the 3D model, so
// any slider value here gives a sign that passes or says why it doesn't.
// Lengths are millimetres unless a slider says inches.

export const meta = {
  name: 'All-gender restroom',
  description:
    'A pictogram in a 6 in field, the tactile word and its braille below it.',
};

export const params = {
  text: 'All Gender Restroom',
  twoLines: true,
  pictogram: 'all-gender',
  letterHeight: 16,
  widthIn: 8,
  heightIn: 10,
  corners: 6,
  accent: 'none',
  border: false,
};

export function controls(gui) {
  gui.add(params, 'text').name('Words');
  gui.add(params, 'twoLines').name('Two lines');
  gui
    .add(params, 'pictogram', [
      'men',
      'women',
      'all-gender',
      'accessible',
      'baby-change',
    ])
    .name('Pictogram');
  gui.add(params, 'letterHeight', 15.9, 25, 0.5).name('Letter height (mm)');
  gui.add(params, 'widthIn', 7, 12, 0.5).name('Width (in)');
  gui.add(params, 'heightIn', 9, 14, 0.25).name('Height (in)');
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

function splitLines(text, twoLines) {
  const words = String(text).trim().split(' ').filter(Boolean);
  if (!twoLines || words.length < 2) return [words.join(' ')];
  const half = Math.ceil(words.length / 2);
  return [words.slice(0, half).join(' '), words.slice(half).join(' ')];
}

export default function sign(p) {
  return {
    width: p.widthIn * IN,
    minHeight: p.heightIn * IN,
    cornerRadius: p.corners,
    capHeight: p.letterHeight,
    pictogram: p.pictogram,
    tactile: splitLines(p.text, p.twoLines),
    border: p.border,
    accents: accents(p.accent),
  };
}
