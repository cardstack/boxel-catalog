import { translateGrade2 } from './braille';
import { adaChecks } from './checks';
import { layoutSign } from './layout';
import { ADA, CONTRAST_MIN, signContrast } from './rules';
import {
  MYO_OPTION_SHAPES,
  designPicture,
  myoFit,
  savedValues,
} from './sign-art';

// Staff changing a paid sign after the shopper asked for a change on its proof:
// only what keeps the price (words and colors). The Braille is made again from
// the raised words, the sign is checked again (Make your own with its own fit,
// a shop style with its print layout) and drawn again.

export interface SignChange {
  tactileText: string;
  visualText: string;
  backingColor: string;
  raisedColor: string;
  inlayColor: string;
}

// what Order.reviseLine writes, and nothing else
export interface RevisedFields extends SignChange {
  braille: string;
  // the sign's name, when it was made from its words
  sign: string;
}

const rowsOf = (text: string | null | undefined) =>
  String(text ?? '')
    .split('\n')
    .map((l) => l.trim())
    .filter(Boolean);

// a Make your own line carries its editor state; its sku is MYO-<size>-<shape>
const isMyo = (line: any) =>
  line.sku === 'make-your-own' || String(line.sku ?? '').startsWith('MYO-');

function stateOf(paramValues: string | null | undefined): Record<string, any> {
  try {
    return JSON.parse(paramValues || '{}') ?? {};
  } catch {
    return {};
  }
}

const DRAW_KEYS = [
  'sku',
  'sign',
  'widthIn',
  'heightIn',
  'addOns',
  'layoutValues',
  'backingColor',
  'raisedColor',
  'inlayColor',
  'pictogram',
  'tactileText',
  'visualText',
  'braille',
  'paramValues',
  'logoSvg',
  'logoMode',
  'logoSize',
  'logoColor',
];

export async function reviseSign(line: any, change: SignChange) {
  let raised = rowsOf(change.tactileText);
  // a sign that had no Braille (a printed plate) gets none
  let marks = Boolean(line.braille);
  let b =
    marks && raised.length
      ? await translateGrade2(raised.join(' '))
      : {
          cells: [] as number[][],
          unicode: '',
          engine: 'none',
          warnings: [] as string[],
        };
  let fields: RevisedFields = {
    tactileText: raised.join('\n'),
    visualText: rowsOf(change.visualText).join('\n'),
    backingColor: change.backingColor,
    raisedColor: change.raisedColor,
    inlayColor: change.inlayColor,
    braille: b.unicode,
    // Make your own is named for its words ("Room 101 sign"); a shop style keeps its name
    sign:
      isMyo(line) && raised.length
        ? `${raised.join(' ')} sign`
        : (line.sign ?? ''),
  };
  // a card's line keeps its values behind getters, which a spread drops: copy what drawing reads
  let next = {
    ...Object.fromEntries(DRAW_KEYS.map((k) => [k, line[k]])),
    ...fields,
  };
  let problems: string[] = [];
  if (isMyo(line)) {
    let s = stateOf(line.paramValues);
    let words = raised.length ? raised : rowsOf(fields.visualText);
    let fit =
      words.length &&
      myoFit(
        words,
        line.widthIn || 6,
        line.heightIn || 6,
        marks,
        marks ? ADA.capHeightMin / 25.4 : 0.3,
        line.logoSvg ?? s.logoSvg,
        s.logoPlace,
        MYO_OPTION_SHAPES.includes(s.shape) ? s : {},
      );
    if (!words.length) problems.push('Add the words for the sign.');
    else if (fit && !fit.fits)
      problems.push(
        'The words don’t fit at a readable letter size on this sign. Use fewer or shorter words.',
      );
    if (signContrast(fields.backingColor, fields.raisedColor) < CONTRAST_MIN)
      problems.push('The letters need more contrast with the sign color.');
  } else {
    let v = savedValues(next);
    let gates = adaChecks(v, layoutSign(v, b.cells), b as any);
    problems = gates
      .filter((g) => g.state === 'fail')
      .map((g) => `${g.name}: ${g.caption ?? 'doesn’t pass'}`);
  }
  return { fields, picture: designPicture(next), problems };
}

// "Raised words: Room 101 → Room 102", for the note the shopper sees with the new proof
export function changeSummary(
  line: any,
  f: RevisedFields,
  colorName: (c: string) => string,
) {
  let parts: string[] = [];
  let flat = (t: string | null | undefined) => rowsOf(t).join(' / ');
  if (flat(line.tactileText) !== flat(f.tactileText))
    parts.push(
      `Raised words: ${flat(line.tactileText) || 'none'} → ${flat(f.tactileText) || 'none'}`,
    );
  if (flat(line.visualText) !== flat(f.visualText))
    parts.push(
      `Printed words: ${flat(line.visualText) || 'none'} → ${flat(f.visualText) || 'none'}`,
    );
  let colors = (x: any) =>
    [x.backingColor, x.raisedColor]
      .filter(Boolean)
      .map((c: string) => colorName(c))
      .join(' with ');
  if (colors(line).toLowerCase() !== colors(f).toLowerCase())
    parts.push(`Colors: ${colors(line)} → ${colors(f)}`);
  return parts.length ? `We changed this sign. ${parts.join('. ')}.` : '';
}
