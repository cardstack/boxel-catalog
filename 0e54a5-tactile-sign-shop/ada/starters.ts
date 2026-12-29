// The starter program behind each catalog style. A design made from a
// style gets its own copy of the program, so changing a design never changes
// the style, and a new style revision never rewrites a design.
//
// Controls speak the shop's language: plain labels, choices before numbers.
// Size is a choice of the style's variants, because size is what sets the
// SKU; everything else is the customer's design.

import { templateById } from './templates';

const HEADER = `// A sign design. It returns the sign as data: the builder adds contracted
// (Grade 2) braille, keeps every ADA rule and makes the printable model, so
// any choice here gives a sign that passes or says why it doesn't.
// Shoppers see the labels below, so they stay in plain shop language.
`;

const HELPERS = `
const IN = 25.4;

// Letter sizes, all within ADA's 5/8 to 2 inches.
const LETTER_SIZES = { 'Small': 16, 'Standard': 19, 'Large': 25.4, 'Extra large': 38 };
const SPACING = { 'Snug': 3.2, 'Standard': 3.6, 'Airy': 5 };
const CORNERS = { 'Square': 1, 'Soft': 5, 'Round': 14 };

// Flush finishing touches in the third color. Never raised, so they can't
// be mistaken for something to read by touch.
const TOUCHES = {
  'None': 'none',
  'Underline': 'rule',
  'Color band, top': 'top band',
  'Color band, bottom': 'bottom band',
  'Color band, side': 'side band',
};

function touches(kind) {
  if (kind === 'top band') return [{ kind: 'band', edge: 'top', size: 12 }];
  if (kind === 'bottom band') return [{ kind: 'band', edge: 'bottom', size: 12 }];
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
`;

function js(value: unknown) {
  return JSON.stringify(value);
}

function sizesOf(id: string) {
  let t = templateById(id);
  let out: Record<string, [number, number]> = {};
  for (let v of t?.variants ?? []) out[v.label] = [v.widthIn, v.heightIn];
  return out;
}

interface ProgramSpec {
  id: string;
  name: string;
  description: string;
  params: Record<string, unknown>;
  controls: string;
  output: string;
  // tactile signs carry letters, spacing and frame; plates carry their own
  plate?: boolean;
}

function program(o: ProgramSpec) {
  let sizes = sizesOf(o.id);
  let first = Object.keys(sizes)[0];
  let params = { ...o.params, size: first };
  let common = o.plate
    ? `
  gui.add(params, 'size', Object.keys(SIZES)).name('Size');
  gui.add(params, 'corners', Object.keys(CORNERS)).name('Corners');
  gui.add(params, 'touch', TOUCHES).name('Finishing touch');`
    : `
  gui.add(params, 'size', Object.keys(SIZES)).name('Size');
  gui.add(params, 'letterSize', Object.keys(LETTER_SIZES)).name('Letter size');
  gui.add(params, 'spacing', Object.keys(SPACING)).name('Letter spacing');
  gui.add(params, 'corners', Object.keys(CORNERS)).name('Corners');
  gui.add(params, 'touch', TOUCHES).name('Finishing touch');
  gui.add(params, 'frame').name('Raised frame');`;
  let commonOut = o.plate
    ? `
    kind: 'plate',
    width: (SIZES[p.size] ?? SIZES[${js(first)}])[0] * IN,
    minHeight: (SIZES[p.size] ?? SIZES[${js(first)}])[1] * IN,
    cornerRadius: CORNERS[p.corners] ?? 5,
    accents: touches(p.touch),`
    : `
    width: (SIZES[p.size] ?? SIZES[${js(first)}])[0] * IN,
    minHeight: (SIZES[p.size] ?? SIZES[${js(first)}])[1] * IN,
    cornerRadius: CORNERS[p.corners] ?? 5,
    capHeight: LETTER_SIZES[p.letterSize] ?? 19,
    letterGap: SPACING[p.spacing] ?? 3.6,
    border: p.frame,
    accents: touches(p.touch),`;
  return `${HEADER}
export const meta = { name: ${js(o.name)}, description: ${js(o.description)} };

export const params = ${JSON.stringify(params, null, 2)};

// The sizes we sell this style in. Each is its own SKU.
const SIZES = ${JSON.stringify(sizes)};

export function controls(gui) {
${o.controls}${common}
}
${HELPERS}
export default function sign(p) {
  return {${commonOut}
${o.output}
  };
}
`;
}

const base = {
  letterSize: 'Standard',
  spacing: 'Standard',
  corners: 'Soft',
  touch: 'none',
  frame: false,
};
const plateBase = { corners: 'Square', touch: 'none' };

function roomProgram(
  id: string,
  name: string,
  description: string,
  text: string,
  twoLines: boolean,
) {
  return program({
    id,
    name,
    description,
    params: { text, twoLines, ...base, align: 'center' },
    controls: `  gui.add(params, 'text').name('Room name');
  gui.add(params, 'twoLines').name('Split onto two lines');
  gui.add(params, 'align', { 'Centered': 'center', 'Left': 'left' }).name('Alignment');`,
    output: `    tactile: splitLines(p.text, p.twoLines),
    align: p.align,`,
  });
}

function numberProgram(
  id: string,
  name: string,
  description: string,
  text: string,
) {
  return program({
    id,
    name,
    description,
    params: { text, ...base, letterSize: 'Large', corners: 'Round' },
    controls: `  gui.add(params, 'text').name('Sign text');`,
    output: `    tactile: [p.text],`,
  });
}

function stripProgram() {
  return program({
    id: 'room-strip',
    name: 'Room with name strip',
    description:
      'A room number you can feel, with a name strip that is easy to change.',
    params: {
      room: '204',
      person: 'Dr. Maya Patel',
      ...base,
      letterSize: 'Large',
    },
    controls: `  gui.add(params, 'room').name('Room');
  gui.add(params, 'person').name('Name on the strip');`,
    output: `    tactile: [p.room],
    visual: [p.person],
    visualSizes: [7],
    accents: [...touches(p.touch), { kind: 'window', height: 34 }],`,
  });
}

function officeProgram() {
  return program({
    id: 'office-name',
    name: 'Office with name',
    description:
      'A room number you can feel, with the person’s name printed underneath.',
    params: {
      room: 'Office 112',
      person: 'Alex Rivera',
      role: '',
      ...base,
      touch: 'rule',
      align: 'center',
    },
    controls: `  gui.add(params, 'room').name('Room');
  gui.add(params, 'person').name('Name (printed, not raised)');
  gui.add(params, 'role').name('Job title (printed, not raised)');
  gui.add(params, 'align', { 'Centered': 'center', 'Left': 'left' }).name('Alignment');`,
    output: `    tactile: [p.room],
    visual: [p.person, p.role].filter(Boolean),
    align: p.align,`,
  });
}

function restroomProgram(
  id: string,
  name: string,
  text: string,
  pictogram: string,
  letterSize = 'Standard',
) {
  return program({
    id,
    name,
    description: 'A symbol at the top, with the word and Braille below it.',
    params: { text, symbol: pictogram, ...base, letterSize },
    controls: `  gui.add(params, 'text').name('Word');
  gui.add(params, 'symbol', { 'Men': 'men', 'Women': 'women', 'All gender': 'all-gender', 'Accessible': 'accessible', 'Baby changing': 'baby-change' }).name('Symbol');`,
    output: `    pictogram: p.symbol,
    tactile: [p.text],`,
  });
}

function twoLineProgram(
  id: string,
  name: string,
  description: string,
  first: string,
  second: string,
) {
  return program({
    id,
    name,
    description,
    params: { first, second, ...base },
    controls: `  gui.add(params, 'first').name('First line');
  gui.add(params, 'second').name('Second line');`,
    output: `    tactile: [p.first, p.second].filter(Boolean),`,
  });
}

function stairProgram() {
  return program({
    id: 'stairs',
    name: 'Stair',
    description: 'Stair name, with the fire instruction printed underneath.',
    params: {
      stair: 'Stair A',
      note: 'In case of fire, use stairs',
      ...base,
      touch: 'bottom band',
    },
    controls: `  gui.add(params, 'stair').name('Stair');
  gui.add(params, 'note').name('Note (printed, not raised)');`,
    output: `    tactile: [p.stair],
    visual: [p.note],`,
  });
}

function fireProgram() {
  return program({
    id: 'fire-stairs',
    name: 'Use stairs in a fire',
    description:
      'Required at every elevator: raised words and Braille, with a printed reminder.',
    params: {
      note: 'Do not use elevator',
      ...base,
      letterSize: 'Small',
      touch: 'bottom band',
    },
    controls: `  gui.add(params, 'note').name('Reminder (printed, not raised)');`,
    output: `    tactile: ['In case', 'of fire', 'use stairs'],
    visual: [p.note].filter(Boolean),`,
  });
}

const PLATE_SIZES = `{ 'Small': [9, 5], 'Standard': [12, 6], 'Large': [15, 7] }`;

function nameplateProgram(
  id: string,
  name: string,
  description: string,
  person: string,
  role: string,
) {
  return program({
    id,
    name,
    description,
    plate: true,
    params: { person, role, lettering: 'Standard', ...plateBase },
    controls: `  gui.add(params, 'person').name('Name');
  gui.add(params, 'role').name('Job title');
  gui.add(params, 'lettering', ['Small', 'Standard', 'Large']).name('Letter size');`,
    output: `    visual: [p.person, p.role].filter(Boolean),
    visualSizes: (${PLATE_SIZES})[p.lettering] ?? [12, 6],`,
  });
}

function noticeProgram() {
  return program({
    id: 'notice-plate',
    name: 'Notice plate',
    description: 'A short notice for a door or wall.',
    plate: true,
    params: { message: 'Employees Only', lettering: 'Standard', ...plateBase },
    controls: `  gui.add(params, 'message', ['Employees Only', 'Authorized Personnel Only', 'Keep Door Closed', 'Private', 'Staff Only', 'Please Knock']).name('Message');
  gui.add(params, 'lettering', ['Small', 'Standard', 'Large']).name('Letter size');`,
    output: `    visual: [String(p.message).toUpperCase()],
    visualSizes: [({ 'Small': 9, 'Standard': 12, 'Large': 15 })[p.lettering] ?? 12],`,
  });
}

function noSmokingProgram() {
  return program({
    id: 'no-smoking',
    name: 'No smoking',
    description: 'The no-smoking symbol with the words below.',
    plate: true,
    params: { message: 'No Smoking', ...plateBase, corners: 'Soft' },
    controls: `  gui.add(params, 'message', ['No Smoking', 'No Smoking or Vaping', 'Smoke-Free Building']).name('Words');`,
    output: `    pictogram: 'no-smoking',
    visual: [String(p.message).toUpperCase()],
    visualSizes: [11],`,
  });
}

export const STARTER_PROGRAMS: Record<string, string> = {
  'room-name': roomProgram(
    'room-name',
    'Room name',
    'A named room on one or two lines.',
    'Conference Room',
    true,
  ),
  'room-number': numberProgram(
    'room-number',
    'Room number',
    'A number on a square sign.',
    '204',
  ),
  'room-strip': stripProgram(),
  'mothers-room': roomProgram(
    'mothers-room',
    'Mothers room',
    'A lactation room sign.',
    'Mothers Room',
    true,
  ),
  'office-name': officeProgram(),
  'restroom-men': restroomProgram(
    'restroom-men',
    "Men's restroom",
    'Men',
    'men',
  ),
  'restroom-women': restroomProgram(
    'restroom-women',
    "Women's restroom",
    'Women',
    'women',
  ),
  'restroom-all-gender': restroomProgram(
    'restroom-all-gender',
    'All-gender restroom',
    'Restroom',
    'all-gender',
    'Small',
  ),
  'restroom-family': restroomProgram(
    'restroom-family',
    'Family restroom',
    'Family',
    'baby-change',
  ),
  exit: numberProgram(
    'exit',
    'Exit',
    'The tactile exit sign for a door out.',
    'Exit',
  ),
  'exit-stair': twoLineProgram(
    'exit-stair',
    'Exit stair down',
    'For the stair door: exit, and which way.',
    'Exit',
    'Stair Down',
  ),
  stairs: stairProgram(),
  'fire-stairs': fireProgram(),
  'door-nameplate': nameplateProgram(
    'door-nameplate',
    'Door nameplate',
    'Name and title for an office door.',
    'Alex Rivera',
    'Head of People',
  ),
  'desk-nameplate': nameplateProgram(
    'desk-nameplate',
    'Desk nameplate',
    'Name and title for a desk stand.',
    'Jordan Lee',
    'Account Director',
  ),
  'notice-plate': noticeProgram(),
  'no-smoking': noSmokingProgram(),
};

export function starterProgram(templateId: string) {
  return STARTER_PROGRAMS[templateId] ?? STARTER_PROGRAMS['room-name'];
}
