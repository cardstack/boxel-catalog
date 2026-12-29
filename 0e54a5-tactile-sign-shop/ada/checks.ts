// One gate per §703 rule, in the shape Pret UI's ReadinessPanel reads.

import { ADA, BUILD, CONTRAST_MIN, signContrast } from './rules';
import {
  LOGO_SIZE_NAMES,
  autoLogoSize,
  fontMetrics,
  layoutSign,
  type LogoPlace,
  type SignLayout,
} from './layout';
import type { SignValues } from './templates';

export type GateState =
  | 'pass'
  | 'fail'
  | 'blocked'
  | 'running'
  | 'pending'
  | 'skipped'
  | 'unknown';

export interface AdaGate {
  id: string;
  name: string;
  state: GateState;
  caption?: string;
  value?: string;
}

export interface BrailleStatus {
  engine: string;
  warnings: string[];
  unicode: string;
}

const inches = (n: number) => `${Math.round((n / 25.4) * 100) / 100} in`;
const size = (w: number, h: number) =>
  `${Math.round((w / 25.4) * 10) / 10} × ${Math.round((h / 25.4) * 10) / 10} in`;
const within = (v: number, min: number, max: number) =>
  v >= min - 1e-6 && v <= max + 1e-6;

export function adaChecks(
  values: SignValues,
  layout: SignLayout,
  braille: BrailleStatus | null,
): AdaGate[] {
  let font = fontMetrics();
  let gates: AdaGate[] = [];
  let push = (gate: AdaGate) => gates.push(gate);
  if (values.kind === 'plate') return plateChecks(values, layout);
  let hasText = layout.tactile.lines.length > 0;

  push({
    id: 'text',
    name: 'Raised letters you can feel',
    state: hasText ? 'pass' : 'fail',
    caption: hasText
      ? 'Clear capital letters, raised from the sign'
      : 'Add the words for your sign',
  });
  push({
    id: 'depth',
    name: 'Raised enough to feel',
    state: values.raisedDepthMm >= ADA.raisedDepthMin - 1e-6 ? 'pass' : 'fail',
    caption: 'At least 1/32 inch',
  });
  let cap = layout.tactile.capHeight;
  push({
    id: 'height',
    name: 'Letter size',
    state: within(cap, ADA.capHeightMin, ADA.capHeightMax) ? 'pass' : 'fail',
    caption: 'Between 5/8 and 2 inches tall',
    value: inches(cap),
  });
  push({
    id: 'stroke',
    name: 'Letter weight',
    state: font.strokeRatio <= ADA.strokeRatioMax + 1e-6 ? 'pass' : 'fail',
    caption: 'Easy to read by touch',
  });
  push({
    id: 'proportion',
    name: 'Letter shape',
    state: within(font.oWidthRatio, ADA.oWidthRatioMin, ADA.oWidthRatioMax)
      ? 'pass'
      : 'fail',
    caption: 'Letters that are easy to tell apart',
  });
  let maxGap = ADA.charGapMaxStrokes * font.strokeRatio * cap;
  push({
    id: 'spacing',
    name: 'Letter spacing',
    state: within(layout.tactile.gap, ADA.charGapMin, maxGap) ? 'pass' : 'fail',
    caption: 'Room between letters for fingertips',
  });
  push({
    id: 'leading',
    name: 'Line spacing',
    state:
      layout.tactile.lines.length < 2
        ? 'skipped'
        : within(
              layout.tactile.lineSpacing,
              ADA.lineSpacingMin,
              ADA.lineSpacingMax,
            )
          ? 'pass'
          : 'fail',
    caption:
      layout.tactile.lines.length < 2
        ? 'One line'
        : 'Lines spaced so each can be read on its own',
  });

  if (!braille) {
    push({
      id: 'braille',
      name: 'Braille',
      state: 'running',
      caption: 'Adding Braille…',
    });
  } else {
    push({
      id: 'braille',
      name: 'Braille',
      state: !hasText ? 'blocked' : braille.warnings.length ? 'fail' : 'pass',
      caption: braille.warnings.length
        ? 'We’ll check the Braille for some of these words by hand before printing'
        : 'Grade 2, the standard for signs',
      value: braille.unicode,
    });
  }
  let dotsOk =
    within(BUILD.dotBase, ADA.dotBaseMin, ADA.dotBaseMax) &&
    within(BUILD.dotHeight, ADA.dotHeightMin, ADA.dotHeightMax) &&
    within(BUILD.dotSpacing, ADA.dotSpacingMin, ADA.dotSpacingMax) &&
    within(BUILD.cellSpacing, ADA.cellSpacingMin, ADA.cellSpacingMax) &&
    within(BUILD.brailleLine, ADA.brailleLineMin, ADA.brailleLineMax);
  push({
    id: 'dots',
    name: 'Braille dots',
    state: dotsOk ? 'pass' : 'fail',
    caption: 'Rounded dots at the standard size and spacing',
  });
  let separation = layout.braille.top - layout.tactile.bottom;
  push({
    id: 'separation',
    name: 'Braille placement',
    state: !hasText
      ? 'blocked'
      : separation >= ADA.brailleSeparationMin - 1e-6
        ? 'pass'
        : 'fail',
    caption: 'Below the words, with room to find it',
  });
  if (layout.border) {
    let edge = layout.border.inset + layout.border.width;
    let clearance = Math.min(
      layout.braille.left - edge,
      layout.width - edge - layout.braille.right,
      layout.height - edge - layout.braille.bottom,
    );
    push({
      id: 'border',
      name: 'Clear of the border',
      state: clearance >= ADA.brailleSeparationMin - 1e-6 ? 'pass' : 'fail',
      caption: 'Braille clear of the raised frame',
    });
  }
  if (layout.pictogram) {
    push({
      id: 'pictogram',
      name: 'Symbol size',
      state:
        layout.pictogram.field >= ADA.pictogramFieldMin - 1e-6 &&
        !layout.issues.some((i) => i.includes('symbol'))
          ? 'pass'
          : 'fail',
      caption: 'A 6-inch symbol area, words and Braille below it',
    });
  }
  if (layout.logo) push(logoGate(values, layout));
  push({
    id: 'fit',
    name: 'Everything fits',
    state: layout.issues.length ? 'fail' : 'pass',
    caption: layout.issues[0] ?? size(layout.width, layout.height),
  });
  let contrast = signContrast(values.backingColor, values.raisedColor);
  push({
    id: 'contrast',
    name: 'Easy to read',
    state: contrast >= CONTRAST_MIN ? 'pass' : 'fail',
    caption:
      contrast >= CONTRAST_MIN
        ? 'Strong contrast between the sign and its letters'
        : 'Pick colors with more contrast, light on dark or dark on light',
  });
  push({
    id: 'finish',
    name: 'Glare-free finish',
    state: 'pass',
    caption: 'Matte, so it reads under office lights',
  });
  push({
    id: 'mounting',
    name: 'Where to hang it',
    state: 'skipped',
    caption: '48–60 inches from the floor, on the door handle side',
  });
  return gates;
}

// Names and notices are printed, not raised: ADA leaves occupant names and
// temporary notices out of the tactile rules, so the checks are the ones a
// printed plate can fail.
function plateChecks(values: SignValues, layout: SignLayout): AdaGate[] {
  let contrast = signContrast(values.backingColor, values.inlayColor);
  let hasText = layout.visual.lines.length > 0;
  return [
    {
      id: 'words',
      name: 'Words on the sign',
      state: hasText ? 'pass' : 'fail',
      caption: hasText
        ? 'Printed flush, easy to read'
        : 'Add the words for your sign',
    },
    {
      id: 'tactile',
      name: 'Raised letters and Braille',
      state: 'skipped',
      caption: 'Not needed for names and notices',
    },
    ...(layout.logo ? [logoGate(values, layout)] : []),
    {
      id: 'fit',
      name: 'Everything fits',
      state: layout.issues.length ? 'fail' : 'pass',
      caption: layout.issues[0] ?? size(layout.width, layout.height),
    },
    {
      id: 'contrast',
      name: 'Easy to read',
      state: contrast >= CONTRAST_MIN ? 'pass' : 'fail',
      caption:
        contrast >= CONTRAST_MIN
          ? 'Strong contrast between the sign and its letters'
          : 'Pick colors with more contrast',
    },
    {
      id: 'finish',
      name: 'Glare-free finish',
      state: 'pass',
      caption: 'Matte, so it reads under office lights',
    },
  ];
}

// What to do when the logo has no room: only choices the layout found that
// fit this sign (a smaller logo, the other placement), then a larger sign.
export function logoTooBig(values: SignValues, layout: SignLayout) {
  let fitting = layout.logo!.fitting;
  let size = values.logo?.size ?? 'm';
  let want = values.logo?.place ?? 'auto';
  let fitsHere = (s: string) =>
    want === 'auto'
      ? fitting[s as 's'].length > 0
      : fitting[s as 's'].includes(want as LogoPlace);
  let smallerSizes = (['l', 'm', 's'] as const).slice(
    (['l', 'm', 's'] as string[]).indexOf(size) + 1,
  );
  let smaller = smallerSizes.find(fitsHere);
  let other = want === 'above' ? 'beside' : want === 'beside' ? 'above' : null;
  let picks: string[] = [];
  if (smaller) picks.push(`a ${LOGO_SIZE_NAMES[smaller]} logo`);
  let placeName = (p: string) =>
    p === 'beside' ? 'Beside the text' : 'Above the text';
  if (other && fitting[size as 's'].includes(other as LogoPlace))
    picks.push(placeName(other));
  // nothing that close fits: the largest smaller logo in the other placement
  let fallback =
    other && !picks.length
      ? smallerSizes.find((s) => fitting[s].includes(other as LogoPlace))
      : undefined;
  if (fallback)
    picks.push(`a ${LOGO_SIZE_NAMES[fallback]} logo ${placeName(other!)}`);
  picks.push('a larger sign');
  let where =
    want === 'above'
      ? 'above the text'
      : want === 'beside'
        ? 'beside the text'
        : 'on this sign';
  let choices =
    picks.length === 1
      ? picks[0]
      : picks.length === 2
        ? `${picks[0]} or ${picks[1]}`
        : `${picks.slice(0, -1).join(', ')}, or ${picks[picks.length - 1]}`;
  return `The logo doesn’t fit ${where}. Choose ${choices}.`;
}

function logoGate(values: SignValues, layout: SignLayout): AdaGate {
  let fits = layout.logo!.fits;
  return {
    id: 'logo',
    name: 'Logo clear of the text',
    state: fits ? 'pass' : 'fail',
    caption: fits
      ? layout.logo!.place === 'beside'
        ? 'Beside the words, with room around it'
        : 'Above the words, with room around it'
      : logoTooBig(values, layout),
  };
}

// The sign would be ready but for its logo: the logo check is the only one failing.
export function onlyLogoFails(gates: AdaGate[]) {
  let failing = gates.filter(
    (g) => g.state !== 'pass' && g.state !== 'skipped',
  );
  return failing.length > 0 && failing.every((g) => g.id === 'logo');
}

export function adaReady(gates: AdaGate[]) {
  return gates.every((g) => g.state === 'pass' || g.state === 'skipped');
}

// self-check: on an 8 × 4 in "Conference Room" sign at 19 mm letters a
// medium logo fits nowhere and Beside never fits, so Auto picks Small (above)
// and the message offers only Small and a larger sign.
{
  let values: SignValues = {
    kind: 'ada',
    tactileText: 'Conference\nRoom',
    visualText: '',
    pictogram: '',
    widthMm: 203.2,
    minHeightMm: 101.6,
    capHeightMm: 19,
    raisedDepthMm: 1,
    plateThicknessMm: 3.2,
    cornerRadiusMm: 5,
    letterGapMm: 3.6,
    lineSpacing: 1.4,
    align: 'center',
    border: false,
    backingColor: '#000000',
    raisedColor: '#ffffff',
    inlayColor: '#cccccc',
    logo: {
      d: 'M0 0H10V10H0Z',
      viewBox: [0, 0, 10, 10],
      mode: 'flush',
      size: 'm',
    },
  };
  let cells = Array.from({ length: 12 }, (_, i) => (i === 7 ? [] : [1, 2, 4]));
  let layout = layoutSign(values, cells);
  let message = logoTooBig(values, layout);
  console.assert(
    !layout.logo!.fits && layout.logo!.fitting.m.length === 0,
    'logo: medium does not fit the 8 × 4 sign',
  );
  console.assert(
    autoLogoSize(layout.logo!.fitting, 'auto') === 's' &&
      layout.logo!.fitting.s.includes('above'),
    'logo: Auto picks Small, above',
  );
  console.assert(
    message.includes('Small') && !message.includes('Beside'),
    'logo: the message offers only choices that fit',
  );
}

// self-check: a sign held back only by its logo is told apart from one that
// fails anything else
{
  let pass: AdaGate = { id: 'text', name: 'Raised letters', state: 'pass' };
  let logo: AdaGate = {
    id: 'logo',
    name: 'Logo clear of the text',
    state: 'fail',
  };
  let fit: AdaGate = { id: 'fit', name: 'Everything fits', state: 'fail' };
  console.assert(
    onlyLogoFails([pass, logo]) &&
      !onlyLogoFails([pass, logo, fit]) &&
      !onlyLogoFails([pass]),
    'onlyLogoFails',
  );
}
