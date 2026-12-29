// Everything heavy the editor needs (three.js, the font, braille, CSG, the
// program worker), behind one module the card loads only when the editor
// opens, so lists and tiles of signs never pull it in.

import { translateGrade2 } from './braille';
import { layoutSign } from './layout';
import { logoInk } from './rules';
import { adaChecks, adaReady } from './checks';
import { buildSign } from './geometry';
import { createMultiColor3MF } from '../sign-3mf';
import {
  runSignProgram,
  toSignValues,
  trimSliderRanges,
  programHash,
  type SignControl,
} from './program';
import type { SignValues } from './templates';

export { createStage } from './stage';
export { traceLogo, vectorLogo } from '../logo-trace';
export { starterProgram } from './starters';
export { programHash, runSignProgram };

type Colors = Pick<SignValues, 'backingColor' | 'raisedColor' | 'inlayColor'>;

const brailleCache = new Map<
  string,
  Awaited<ReturnType<typeof translateGrade2>>
>();

async function braille(values: SignValues) {
  let text = values.tactileText
    .split('\n')
    .map((l) => l.trim())
    .filter(Boolean)
    .join(' ');
  if (!text)
    return { cells: [], unicode: '', warnings: [], engine: 'builtin' as const };
  let hit = brailleCache.get(text);
  if (hit) return hit;
  let result = await translateGrade2(text);
  brailleCache.set(text, result);
  if (brailleCache.size > 200)
    brailleCache.delete(brailleCache.keys().next().value!);
  return result;
}

export async function designSign(values: SignValues, preview = false) {
  // a printed plate has no raised letters, so no Braille
  let b =
    values.kind === 'plate'
      ? {
          cells: [] as number[][],
          unicode: '',
          engine: 'none',
          warnings: [] as string[],
        }
      : await braille(values);
  let layout = layoutSign(values, b.cells);
  let gates = adaChecks(values, layout, b);
  let built = buildSign(values, layout, preview);
  return {
    values,
    layout,
    gates,
    ready: adaReady(gates),
    braille: { unicode: b.unicode, engine: b.engine, warnings: b.warnings },
    built,
  };
}

// Runs the program with these slider values, then designs the sign it
// describes.
export async function designFromProgram(
  source: string,
  params: Record<string, unknown>,
  colors: Colors,
  extras: Pick<SignValues, 'logo' | 'logoColor'> = {},
  preview = false,
) {
  let run = await runSignProgram(source, params, 'now');
  if (!run.ok) return { run, design: null };
  let values = { ...toSignValues(run.output, colors), ...extras };
  return { run, design: await designSign(values, preview) };
}

// Whether the program gives an ADA-ready sign with these values; no 3D.
async function passes(
  source: string,
  params: Record<string, unknown>,
  colors: Colors,
) {
  let run = await runSignProgram(source, params, 'background');
  if (!run.ok) return false;
  let values = toSignValues(run.output, colors);
  let b = await braille(values);
  let layout = layoutSign(values, b.cells);
  return adaReady(adaChecks(values, layout, b));
}

// Each slider narrowed to the values that keep the sign ADA-ready.
export async function sliderLimits(
  source: string,
  controls: SignControl[],
  params: Record<string, unknown>,
  colors: Colors,
) {
  return trimSliderRanges(source, controls, params, (change) =>
    passes(source, { ...params, ...change }, colors),
  );
}

// the print file's parts: the full build, cavities cut, made on demand
export function printParts(
  values: SignValues,
  layout: Parameters<typeof buildSign>[1],
) {
  return buildSign(values, layout).parts;
}

export async function sign3MF(parts: any[], title: string) {
  // fine layers so the braille domes come out round
  return createMultiColor3MF(parts, title, {
    layer_height: '0.12',
    sparse_infill_density: '15%',
  });
}

// A color change keeps the shape: recolor the built meshes and re-run the
// checks (contrast is one of them) instead of rebuilding the geometry.
export async function recolorDesign(
  design: Awaited<ReturnType<typeof designSign>>,
  colors: Colors,
) {
  let plate = design.values.kind === 'plate';
  let values = {
    ...design.values,
    ...colors,
    ...(plate ? { inlayColor: colors.raisedColor } : {}),
  };
  let byName: Record<string, string> = {
    Plate: values.backingColor,
    Tactile: values.raisedColor,
    Inlay: values.inlayColor,
    Logo: logoInk(values),
  };
  design.built.group.traverse((o: any) => {
    if (o.isMesh && byName[o.name]) o.material.color.set(byName[o.name]);
  });
  let parts = design.built.parts.map((p: any) => ({
    ...p,
    color: byName[p.name] ?? p.color,
  }));
  let b = plate
    ? {
        cells: [] as number[][],
        unicode: '',
        engine: 'none',
        warnings: [] as string[],
      }
    : await braille(values);
  let gates = adaChecks(values, design.layout, b);
  return {
    ...design,
    values,
    gates,
    ready: adaReady(gates),
    built: { ...design.built, parts },
  };
}
