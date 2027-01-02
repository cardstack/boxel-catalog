// Sign programs: a small JS module that describes a sign as data, with
// lil-gui style sliders. The builder adds the braille, enforces every ADA
// rule and makes the 3D model, so a program can change the design but never
// take a sign out of spec. Programs run in a module worker with no network.
//
//   export const meta = { name: 'Room name', description: '…' };
//   export const params = { name: 'Conference Room', letterHeight: 16, … };
//   export function controls(gui) {
//     gui.add(params, 'name').name('Room name');
//     gui.add(params, 'letterHeight', 16, 32, 0.5).name('Letter height (mm)');
//     gui.add(params, 'accent', ['none', 'top band']).name('Accent');
//   }
//   export default function sign(p) {
//     return { width: 203.2, minHeight: 101.6, tactile: [p.name], capHeight: p.letterHeight,
//              accents: [{ kind: 'band', edge: 'top', size: 10 }] };
//   }
//
// All lengths in millimeters; see SignProgramOutput.

import {
  SIGN_DEFAULTS,
  catalog,
  templateById,
  type Accent,
  type SignValues,
} from './templates';

export interface SignProgramOutput {
  width?: number;
  minHeight?: number;
  cornerRadius?: number;
  capHeight?: number;
  letterGap?: number;
  lineSpacing?: number;
  raisedDepth?: number;
  plateThickness?: number;
  tactile?: string | string[];
  visual?: string | string[];
  pictogram?: string;
  align?: 'center' | 'left';
  border?: boolean;
  accents?: Accent[];
}

export interface SignControl {
  key: string;
  label: string;
  kind: 'number' | 'boolean' | 'choice' | 'text';
  min?: number;
  max?: number;
  step?: number;
  options?: { label: string; value: unknown }[];
}

export type ProgramRun =
  | {
      ok: true;
      meta: { name?: string; description?: string };
      params: Record<string, unknown>;
      controls: SignControl[];
      output: SignProgramOutput;
    }
  | { ok: false; error: string };

// Kept as a string: it becomes the worker's own module. Every backslash in
// it is doubled (a template literal).
const WORKER_SOURCE = `
function recorderGui(controls) {
  const gui = {
    add(obj, key, a, b, c) {
      const v = obj[key];
      const control = { key, label: key, kind: 'number' };
      if (typeof v === 'boolean') control.kind = 'boolean';
      else if (typeof v === 'string' && a === undefined) control.kind = 'text';
      else if (Array.isArray(a)) { control.kind = 'choice'; control.options = a.map((x) => ({ label: String(x), value: x })); }
      else if (a && typeof a === 'object') { control.kind = 'choice'; control.options = Object.entries(a).map(([label, value]) => ({ label, value })); }
      else { control.min = a; control.max = b; control.step = c; }
      controls.push(control);
      const chain = {
        name(n) { control.label = String(n); return chain; },
        min(n) { control.min = n; return chain; },
        max(n) { control.max = n; return chain; },
        step(n) { control.step = n; return chain; },
        onChange() { return chain; }, onFinishChange() { return chain; }, listen() { return chain; },
      };
      return chain;
    },
    addColor(obj, key) { return gui.add(obj, key); },
    addFolder() { return gui; }, open() { return gui; }, close() { return gui; }, title() { return gui; },
  };
  return gui;
}

const modules = new Map();
self.onmessage = async ({ data: { id, source, values, sizes } }) => {
  try {
    if (/\\bimport\\b|importScripts|\\beval\\s*\\(|new\\s+Function|\\bfetch\\b|XMLHttpRequest|WebSocket/.test(source)) {
      throw new Error('A sign program is plain data and code: no imports, network or eval.');
    }
    let loaded = modules.get(source);
    if (!loaded) {
      const url = URL.createObjectURL(new Blob([source], { type: 'text/javascript' }));
      const mod = await import(url);
      URL.revokeObjectURL(url);
      loaded = { mod, defaults: mod.params && typeof mod.params === 'object' ? { ...mod.params } : {} };
      modules.set(source, loaded);
      while (modules.size > 8) modules.delete(modules.keys().next().value);
    }
    const mod = loaded.mod;
    const build = mod.default || mod.sign;
    if (typeof build !== 'function') throw new Error('The program needs "export default function sign(params)".');
    const params = mod.params && typeof mod.params === 'object' ? mod.params : {};
    for (const k of Object.keys(params)) if (!(k in loaded.defaults)) delete params[k];
    Object.assign(params, loaded.defaults);
    for (const [k, v] of Object.entries(values || {})) if (k in params && typeof v === typeof params[k]) params[k] = v;
    // The shop's sizes for this style (from its AdaSign card) win over the
    // program's own list: the Size choices, and the plate the chosen size makes.
    const shop = sizes && Object.keys(sizes).length ? sizes : null;
    if (shop && typeof params.size === 'string' && !(params.size in shop)) params.size = Object.keys(shop)[0];
    const controls = [];
    if (typeof mod.controls === 'function') mod.controls(recorderGui(controls));
    if (shop) for (const c of controls) if (c.key === 'size' && c.kind === 'choice') c.options = Object.keys(shop).map((l) => ({ label: l, value: l }));
    const output = build({ ...params });
    if (!output || typeof output !== 'object') throw new Error('sign(params) must return an object describing the sign.');
    if (shop && shop[params.size]) {
      output.width = shop[params.size][0] * 25.4;
      output.minHeight = shop[params.size][1] * 25.4;
    }
    self.postMessage({ id, ok: true, meta: mod.meta || {}, params: { ...params }, controls, output: JSON.parse(JSON.stringify(output)) });
  } catch (err) {
    self.postMessage({ id, ok: false, error: String((err && err.message) || err) });
  }
};
self.fetch = undefined;
self.XMLHttpRequest = undefined;
self.WebSocket = undefined;
self.postMessage({ ready: true });
`;

export type Lane = 'now' | 'background';
interface LaneState {
  worker?: Worker;
  ready?: Promise<void>;
  queue?: Promise<unknown>;
}
const lanes: Record<Lane, LaneState> = { now: {}, background: {} };
let nextId = 1;
const RUN_TIMEOUT_MS = 4000;

function start(lane: LaneState) {
  let url = URL.createObjectURL(
    new Blob([WORKER_SOURCE], { type: 'text/javascript' }),
  );
  // the host's module loader shadows `Worker`; take the browser's own
  lane.worker = new (globalThis as any).Worker(url, {
    type: 'module',
  }) as Worker;
  lane.ready = new Promise((resolve, reject) => {
    let w = lane.worker!;
    let onReady = (e: MessageEvent) => {
      if (e.data?.ready) {
        w.removeEventListener('message', onReady);
        resolve();
      }
    };
    w.addEventListener('message', onReady);
    w.addEventListener(
      'error',
      (e) => reject(new Error(e.message || 'The sign worker failed to start.')),
      {
        once: true,
      },
    );
  });
}

async function askNow(
  message: Record<string, unknown>,
  lane: LaneState,
): Promise<ProgramRun> {
  if (!lane.worker) start(lane);
  await lane.ready;
  let id = nextId++;
  return new Promise((resolve) => {
    let w = lane.worker!;
    let timer = setTimeout(() => {
      w.removeEventListener('message', onMessage);
      w.terminate();
      lane.worker = undefined;
      resolve({
        ok: false,
        error: 'The program took too long. Is there a loop that never ends?',
      });
    }, RUN_TIMEOUT_MS);
    let onMessage = (e: MessageEvent) => {
      if (e.data?.id !== id) return;
      clearTimeout(timer);
      w.removeEventListener('message', onMessage);
      resolve(e.data);
    };
    w.addEventListener('message', onMessage);
    w.postMessage({ id, ...message });
  });
}

// One job at a time per lane, so a job's timeout counts only its own run.
// a style's sizes from the shop catalog, label → [width, height] in inches
async function sizesFor(
  style: unknown,
): Promise<Record<string, [number, number]> | undefined> {
  if (typeof style !== 'string' || !style) return undefined;
  await catalog.load();
  let t = templateById(style);
  return t
    ? Object.fromEntries(
        t.variants.map((v) => [
          v.label,
          [v.widthIn, v.heightIn] as [number, number],
        ]),
      )
    : undefined;
}

export function runSignProgram(
  source: string,
  values: Record<string, unknown> = {},
  laneName: Lane = 'now',
): Promise<ProgramRun> {
  let lane = lanes[laneName];
  // __style names the shop style the program draws: its card's sizes go to the worker
  let { __style, ...rest } = values;
  let run = async () =>
    askNow({ source, values: rest, sizes: await sizesFor(__style) }, lane);
  let result = (lane.queue ?? Promise.resolve()).then(run, run);
  lane.queue = result.catch(() => undefined);
  return result;
}

const num = (v: unknown) =>
  typeof v === 'number' && Number.isFinite(v) ? v : undefined;
const lines = (v: unknown) =>
  (Array.isArray(v) ? v : typeof v === 'string' ? v.split('\n') : [])
    .map((l) => String(l).trim())
    .filter(Boolean)
    .join('\n');

const ACCENT_KINDS = new Set(['band', 'rule', 'path', 'window']);

// A program's output as the builder's values: whatever the program left out
// comes from the defaults, colors from the card.
export function toSignValues(
  output: SignProgramOutput,
  colors: Pick<SignValues, 'backingColor' | 'raisedColor' | 'inlayColor'>,
): SignValues {
  let d = SIGN_DEFAULTS;
  let accents = Array.isArray(output.accents)
    ? output.accents
        .filter((a) => a && ACCENT_KINDS.has((a as any).kind))
        .slice(0, 12)
    : [];
  let plate = (output as any).kind === 'plate';
  let caps = (output as any).visualSizes;
  return {
    kind: plate ? 'plate' : 'ada',
    tactileText: plate ? '' : lines(output.tactile) || d.tactileText,
    visualText: lines(output.visual),
    visualCaps: Array.isArray(caps)
      ? caps
          .map(Number)
          .filter((n: number) => Number.isFinite(n) && n > 0)
          .slice(0, 6)
      : undefined,
    pictogram: typeof output.pictogram === 'string' ? output.pictogram : '',
    widthMm: num(output.width) ?? d.widthMm,
    minHeightMm: num(output.minHeight) ?? d.minHeightMm,
    capHeightMm: num(output.capHeight) ?? d.capHeightMm,
    raisedDepthMm: num(output.raisedDepth) ?? d.raisedDepthMm,
    plateThicknessMm: num(output.plateThickness) ?? d.plateThicknessMm,
    cornerRadiusMm: num(output.cornerRadius) ?? d.cornerRadiusMm,
    letterGapMm: num(output.letterGap) ?? d.letterGapMm,
    lineSpacing: num(output.lineSpacing) ?? d.lineSpacing,
    align: output.align === 'left' ? 'left' : 'center',
    border: Boolean(output.border),
    accents,
    ...colors,
    // a printed plate's words are its letters, so they take the letter color
    ...(plate ? { inlayColor: colors.raisedColor } : {}),
  };
}

export function programHash(source: string) {
  let h = 5381;
  for (let i = 0; i < source.length; i++)
    h = ((h << 5) + h + source.charCodeAt(i)) | 0;
  return (h >>> 0).toString(36) + ':' + source.length;
}

export interface SliderLimits {
  for: string;
  ranges: Record<string, [number, number]>;
  // "key" hides a control; "key=value" hides one choice
  hidden: string[];
}

const BISECT_STEPS = 5;

// Narrows each slider to the values that still give an ADA-ready sign: both
// ends are tried, and a failing end is bisected toward the default.
export async function trimSliderRanges(
  source: string,
  controls: SignControl[],
  defaults: Record<string, unknown>,
  passes: (values: Record<string, unknown>) => Promise<boolean>,
): Promise<SliderLimits> {
  let ranges: Record<string, [number, number]> = {};
  let hidden: string[] = [];
  let snap = (value: number, c: SignControl) => {
    let step = Number(c.step) || 0;
    if (!(step > 0)) return value;
    let decimals = (String(step).split('.')[1] ?? '').length;
    return Number((Math.round(value / step) * step).toFixed(decimals));
  };
  for (let c of controls) {
    if (!(c.key in defaults)) continue;
    let start = defaults[c.key];
    if (
      c.kind === 'number' &&
      Number.isFinite(c.min) &&
      Number.isFinite(c.max)
    ) {
      let d = Number(start);
      if (!Number.isFinite(d)) continue;
      let ends: number[] = [];
      for (let end of [c.min!, c.max!]) {
        if (end === d || (await passes({ [c.key]: end }))) {
          ends.push(end);
          continue;
        }
        let good = d;
        let bad = end;
        for (let i = 0; i < BISECT_STEPS; i++) {
          let mid = snap((good + bad) / 2, c);
          if (mid === good || mid === bad) break;
          if (await passes({ [c.key]: mid })) good = mid;
          else bad = mid;
        }
        ends.push(good);
      }
      let span = Math.abs(c.max! - c.min!);
      if (ends[1] - ends[0] <= span * 0.05) hidden.push(c.key);
      else if (ends[0] !== c.min || ends[1] !== c.max)
        ranges[c.key] = [ends[0], ends[1]];
    } else if (c.kind === 'boolean') {
      if (!(await passes({ [c.key]: !start }))) hidden.push(c.key);
    } else if (c.kind === 'choice') {
      for (let o of c.options ?? []) {
        if (o.value === start) continue;
        if (!(await passes({ [c.key]: o.value })))
          hidden.push(`${c.key}=${String(o.value)}`);
      }
    }
  }
  return { for: programHash(source), ranges, hidden };
}
