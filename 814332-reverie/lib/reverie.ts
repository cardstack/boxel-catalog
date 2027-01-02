// Shared helpers for Reverie: colour reading, the film's frame maths, and the
// AI calls that place images and learn from the user's corrections.
import OneShotLlmRequestCommand from '@cardstack/boxel-host/tools/one-shot-llm-request';
import SaveCardCommand from '@cardstack/boxel-host/tools/save-card';
import type { CardDef } from '@cardstack/base/card-api';

export const SORT_MODEL = 'anthropic/claude-haiku-4.5';

/* ── colour ─────────────────────────────────────────────────────────────── */

export function hexToHsl(hex: string): [number, number, number] {
  let m = hex.replace('#', '');
  if (m.length === 3) {
    m = m
      .split('')
      .map((c) => c + c)
      .join('');
  }
  let r = parseInt(m.slice(0, 2), 16) / 255;
  let g = parseInt(m.slice(2, 4), 16) / 255;
  let b = parseInt(m.slice(4, 6), 16) / 255;
  let max = Math.max(r, g, b);
  let min = Math.min(r, g, b);
  let l = (max + min) / 2;
  let h = 0;
  let s = 0;
  if (max !== min) {
    let d = max - min;
    s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
    if (max === r) h = (g - b) / d + (g < b ? 6 : 0);
    else if (max === g) h = (b - r) / d + 2;
    else h = (r - g) / d + 4;
    h *= 60;
  }
  return [h, s, l];
}

/**
 * A colour safe to put in a style attribute: a hex value (with or without
 * its #) comes back with its #; anything else (a colour field holding
 * `red;background:url(…)`, say) comes back undefined, so card data can
 * never add other CSS.
 */
export function safeColour(value: unknown): string | undefined {
  if (typeof value !== 'string') return undefined;
  let v = value.trim();
  if (!/^#?([0-9a-f]{3,4}|[0-9a-f]{6}|[0-9a-f]{8})$/i.test(v)) return undefined;
  return v.startsWith('#') ? v : `#${v}`;
}

/** A colour in the words a person would use, e.g. "warm gold". */
export function colourName(hex: string): string {
  if (!/^#?[0-9a-f]{3,6}$/i.test(hex ?? '')) return 'unknown';
  let [h, s, l] = hexToHsl(hex);
  if (l > 0.88) return 'white';
  if (l < 0.12) return 'black';
  if (s < 0.14) return l > 0.6 ? 'pale grey' : l > 0.35 ? 'grey' : 'charcoal';
  if (h < 15 || h >= 345) return l < 0.35 ? 'deep red' : 'red';
  if (h < 40) return l < 0.4 ? 'brown' : s < 0.45 ? 'tan' : 'amber';
  if (h < 55) return l < 0.4 ? 'olive brown' : 'gold';
  if (h < 75) return 'yellow';
  if (h < 160) return l < 0.3 ? 'deep green' : 'green';
  if (h < 200) return 'teal';
  if (h < 255) return l < 0.3 ? 'navy' : 'blue';
  if (h < 290) return 'violet';
  return 'pink';
}

/** Hue for ordering a spectrum strip; greys and neutrals sort to the end. */
export function hueOrder(hex: string): number {
  if (!/^#?[0-9a-f]{3,6}$/i.test(hex ?? '')) return 999;
  let [h, s, l] = hexToHsl(hex);
  if (s < 0.14 || l > 0.9 || l < 0.1) return 400 + (1 - l) * 100;
  return h;
}

/**
 * The image's main colours, read from its pixels: the three most common
 * colour buckets, skipping near-identical repeats. Returns [] when the
 * browser cannot read the pixels (an outside image without CORS).
 */
export async function readMainColours(url: string): Promise<string[]> {
  if (!url || typeof document === 'undefined') return [];
  let img = new Image();
  img.crossOrigin = 'anonymous';
  img.src = url;
  try {
    await img.decode();
  } catch {
    // a just-written file can 404 for a moment; try once more
    await new Promise((r) => setTimeout(r, 1500));
    img = new Image();
    img.crossOrigin = 'anonymous';
    img.src = url;
    try {
      await img.decode();
    } catch {
      return [];
    }
  }
  let canvas = document.createElement('canvas');
  let w = 48;
  let h = Math.max(1, Math.round((img.naturalHeight / img.naturalWidth) * 48));
  canvas.width = w;
  canvas.height = h;
  let ctx = canvas.getContext('2d');
  if (!ctx) return [];
  ctx.drawImage(img, 0, 0, w, h);
  let data: Uint8ClampedArray;
  try {
    data = ctx.getImageData(0, 0, w, h).data;
  } catch {
    return [];
  }
  let buckets = new Map<
    string,
    { n: number; r: number; g: number; b: number }
  >();
  for (let i = 0; i < data.length; i += 4) {
    let r = data[i]!;
    let g = data[i + 1]!;
    let b = data[i + 2]!;
    let key = `${r >> 5}-${g >> 5}-${b >> 5}`;
    let e = buckets.get(key) ?? { n: 0, r: 0, g: 0, b: 0 };
    e.n++;
    e.r += r;
    e.g += g;
    e.b += b;
    buckets.set(key, e);
  }
  // A colour that reads, not the shadows: each bucket is weighted by how much
  // of the image it covers and by its saturation, so a green arch outweighs
  // the dark corners around it. Near-black and near-white count for little.
  let total = data.length / 4;
  let scored = [...buckets.values()].map((e) => {
    let hex =
      '#' +
      [e.r / e.n, e.g / e.n, e.b / e.n]
        .map((v) => Math.round(v).toString(16).padStart(2, '0'))
        .join('');
    let [, s, l] = hexToHsl(hex);
    let tonal = l < 0.1 || l > 0.93 ? 0.25 : 1;
    return { hex, score: (e.n / total) * (0.35 + s) * tonal };
  });
  scored.sort((a, b) => b.score - a.score);
  let out: string[] = [];
  for (let e of scored) {
    if (out.every((o) => colourDistance(o, e.hex) > 60)) out.push(e.hex);
    if (out.length === 3) break;
  }
  return out;
}

function colourDistance(a: string, b: string) {
  let pa = [1, 3, 5].map((i) => parseInt(a.slice(i, i + 2), 16));
  let pb = [1, 3, 5].map((i) => parseInt(b.slice(i, i + 2), 16));
  return Math.hypot(pa[0]! - pb[0]!, pa[1]! - pb[1]!, pa[2]! - pb[2]!);
}

/* ── time ───────────────────────────────────────────────────────────────── */

export function timecode(seconds: number): string {
  let s = Math.max(0, seconds || 0);
  let m = Math.floor(s / 60);
  let rest = s - m * 60;
  return `${String(m).padStart(2, '0')}:${rest.toFixed(1).padStart(4, '0')}`;
}

export function formatDay(d: Date | string | null | undefined): string {
  if (!d) return '';
  let date = typeof d === 'string' ? new Date(d) : d;
  if (isNaN(date.getTime())) return '';
  return date.toLocaleDateString('en-GB', {
    day: 'numeric',
    month: 'short',
    year: 'numeric',
  });
}

/* ── the film's frame maths ─────────────────────────────────────────────── */

/** How many of a board's images one load reads (the images query's page). */
export const BOARD_IMAGE_PAGE = 200;

interface GroupLike {
  name?: string | null;
  key?: string | null;
}
interface PlacedLike {
  group?: string | null;
  groupKey?: string | null;
}

/** A fresh group key: short, random, never shown. */
export function newGroupKey(): string {
  return 'g' + Math.random().toString(36).slice(2, 10);
}

/**
 * The group an image is in. An image with a key is in the group with that
 * key, or in none when that group is gone: a later group that reuses the
 * old name doesn't claim it. Only images placed before keys go by name.
 */
export function groupOf<G extends GroupLike>(
  image: PlacedLike | null | undefined,
  groups: readonly (G | null | undefined)[] | null | undefined,
): G | undefined {
  if (!image) return undefined;
  let list = (groups ?? []).filter((g): g is G => Boolean(g));
  let key = image.groupKey;
  if (key) return list.find((g) => g.key === key);
  let name = image.group;
  return name ? list.find((g) => g.name === name) : undefined;
}

/**
 * The name of the group an image is in now, or '' when it is in none.
 * Without the board's groups (not loaded) it trusts the saved name.
 */
export function groupNameOf(
  image: PlacedLike | null | undefined,
  groups: readonly (GroupLike | null | undefined)[] | null | undefined,
): string {
  if (!groups) return image?.group ?? '';
  return groupOf(image, groups)?.name ?? '';
}

export const STAGE_W = 960;
export const STAGE_H = 540;

export interface MoveSettingsData {
  origin?: string | null; // centre | left | right | top | bottom | around
  travel?: number | null; // how far images start from their place, 0–1.5
  startScale?: number | null;
  endScale?: number | null;
  spin?: number | null; // degrees; alternates direction image to image
  stagger?: number | null; // seconds between images
  enter?: number | null; // seconds each image takes to arrive
  ease?: string | null; // gentle | snappy | slow | linear
  drift?: number | null; // slow push-in while the scene holds, e.g. 1.04
  leave?: string | null; // fade | reverse | rise
}

export interface Slot {
  left: number;
  top: number;
  width: number;
  height: number;
}

/**
 * Where each image of a scene sits in the 960×540 frame. Images fill the
 * screen, edge to edge, as a film cut would: one image is full-bleed, more
 * share the frame with hairline gutters. Captions sit on a scrim over them.
 */
export function slotsFor(count: number): Slot[] {
  let gap = 6;
  let W = STAGE_W;
  let H = STAGE_H;
  if (count <= 1) {
    return [{ left: 0, top: 0, width: W, height: H }];
  }
  if (count === 2) {
    let w = (W - gap) / 2;
    return [0, 1].map((i) => ({
      left: i * (w + gap),
      top: 0,
      width: w,
      height: H,
    }));
  }
  if (count === 3) {
    let big = W * 0.6;
    let small = W - big - gap;
    let hh = (H - gap) / 2;
    return [
      { left: 0, top: 0, width: big, height: H },
      { left: big + gap, top: 0, width: small, height: hh },
      { left: big + gap, top: hh + gap, width: small, height: hh },
    ];
  }
  let w = (W - gap) / 2;
  let hh = (H - gap) / 2;
  return Array.from({ length: Math.min(count, 4) }, (_, i) => ({
    left: (i % 2) * (w + gap),
    top: Math.floor(i / 2) * (hh + gap),
    width: w,
    height: hh,
  }));
}

const EASES: Record<string, (t: number) => number> = {
  gentle: (t) => 1 - Math.pow(1 - t, 3),
  snappy: (t) => {
    let c1 = 1.70158;
    let c3 = c1 + 1;
    return 1 + c3 * Math.pow(t - 1, 3) + c1 * Math.pow(t - 1, 2);
  },
  slow: (t) => -(Math.cos(Math.PI * t) - 1) / 2,
  linear: (t) => t,
};

export interface Track {
  times: number[];
  opacity: number[];
  x: number[];
  y: number[];
  scale: number[];
  rotate: number[];
}

/**
 * One image's whole-film keyframes. The film is a single score: every image
 * carries values for the full running time, so the clock can be scrubbed to
 * any point and every frame is computed, never accumulated.
 */
export function imageTrack(opts: {
  settings: MoveSettingsData;
  slot: Slot;
  index: number;
  count: number;
  sceneStart: number;
  sceneEnd: number;
  total: number;
}): Track {
  let s = opts.settings;
  let travel = num(s.travel, 0.6);
  let s0 = num(s.startScale, 1);
  let s1 = num(s.endScale, 1);
  let spin = num(s.spin, 0) * (opts.index % 2 ? -1 : 1);
  let stagger = num(s.stagger, 0.15);
  let enter = Math.max(0.2, num(s.enter, 1));
  let drift = num(s.drift, 1);
  let ease = EASES[s.ease ?? 'gentle'] ?? EASES.gentle!;
  let cx = opts.slot.left + opts.slot.width / 2;
  let cy = opts.slot.top + opts.slot.height / 2;

  let x0 = 0;
  let y0 = 0;
  switch (s.origin) {
    case 'left':
      x0 = -travel * STAGE_W;
      break;
    case 'right':
      x0 = travel * STAGE_W;
      break;
    case 'top':
      y0 = -travel * STAGE_H;
      break;
    case 'bottom':
      y0 = travel * STAGE_H;
      break;
    case 'around': {
      let a =
        (opts.index / Math.max(1, opts.count)) * Math.PI * 2 + Math.PI / 4;
      x0 = Math.cos(a) * travel * STAGE_W * 0.7;
      y0 = Math.sin(a) * travel * STAGE_H * 0.7;
      break;
    }
    default:
      // centre: gather at the middle of the frame, by `travel`
      x0 = (STAGE_W / 2 - cx) * travel;
      y0 = (STAGE_H / 2 - cy) * travel;
  }

  let D = Math.max(opts.total, 0.1);
  // A scene starts arriving while the last one leaves: a crossfade, never a cut to black.
  let start = Math.max(0.05, opts.sceneStart - 0.6) + opts.index * stagger;
  let arrive = Math.min(start + enter, opts.sceneEnd - 0.6);
  let leaveFor = Math.min(0.7, (opts.sceneEnd - opts.sceneStart) * 0.2);
  let leaveAt = opts.sceneEnd - leaveFor;
  let end = opts.sceneEnd;

  let times: number[] = [];
  let op: number[] = [];
  let xs: number[] = [];
  let ys: number[] = [];
  let sc: number[] = [];
  let rot: number[] = [];
  let push = (
    t: number,
    o: number,
    x: number,
    y: number,
    k: number,
    r: number,
  ) => {
    let n = clamp01(t / D);
    if (times.length && n < times[times.length - 1]!)
      n = times[times.length - 1]!;
    times.push(n);
    op.push(round(o));
    xs.push(round(x));
    ys.push(round(y));
    sc.push(round(k));
    rot.push(round(r));
  };

  push(0, 0, x0, y0, s0, spin);
  push(start, 0, x0, y0, s0, spin);
  for (let i = 1; i <= 8; i++) {
    let p = ease(i / 8);
    let fade = Math.min(1, (i / 8) * 2.5);
    push(
      start + ((arrive - start) * i) / 8,
      fade,
      x0 * (1 - p),
      y0 * (1 - p),
      s0 + (s1 - s0) * p,
      spin * (1 - p),
    );
  }
  push(leaveAt, 1, 0, 0, s1 * drift, 0);
  let lx = 0;
  let ly = 0;
  let lk = s1 * drift;
  let lr = 0;
  if (s.leave === 'reverse') {
    lx = x0;
    ly = y0;
    lk = s0;
    lr = spin;
  } else if (s.leave === 'rise') {
    ly = -60;
  }
  for (let i = 1; i <= 5; i++) {
    let p = EASES.slow!(i / 5);
    push(
      leaveAt + ((end - leaveAt) * i) / 5,
      1 - p,
      lx * p,
      ly * p,
      s1 * drift + (lk - s1 * drift) * p,
      lr * p,
    );
  }
  push(D, 0, lx, ly, lk, lr);
  return {
    times: strictTimes(times),
    opacity: op,
    x: xs,
    y: ys,
    scale: sc,
    rotate: rot,
  };
}

/**
 * Choreo wants keyframe offsets that rise strictly from 0 to 1. Offsets that
 * tie (a scene starting at the very top, an image arriving as its scene
 * ends) are nudged apart by a hair, then the whole run is pinned to 0…1.
 */
export function strictTimes(times: number[]): number[] {
  let eps = 1e-4;
  let out = times.map((t) => clamp01(t));
  out[0] = 0;
  for (let i = 1; i < out.length; i++) {
    if (out[i]! <= out[i - 1]!) out[i] = out[i - 1]! + eps;
  }
  let last = out[out.length - 1]!;
  if (last !== 1) {
    let k = 1 / last;
    out = out.map((t) => t * k);
    out[out.length - 1] = 1;
  }
  return out.map((t) => Math.round(t * 1e6) / 1e6);
}

/** A caption or end card: rises in, holds, fades out. */
export function textTrack(start: number, end: number, total: number) {
  let D = Math.max(total, 0.1);
  let a = clamp01(start / D);
  let b = clamp01((start + 0.6) / D);
  let c = clamp01(Math.max(start + 0.6, end - 0.5) / D);
  let d = clamp01(end / D);
  return {
    times: strictTimes([0, a, b, c, d, 1]),
    opacity: [0, 0, 1, 1, 0, 0],
    y: [14, 14, 0, 0, -8, -8],
  };
}

/** The end card: rises in and stays, so the film ends on its last line, never on black. */
export function endTrack(start: number, total: number) {
  let D = Math.max(total, 0.1);
  return {
    times: strictTimes([0, start / D, (start + 0.6) / D, 1]),
    opacity: [0, 0, 1, 1],
    y: [14, 14, 0, 0],
  };
}

/** The title card: already up at 0:00, so a paused film opens on its title. */
export function titleTrack(end: number, total: number) {
  let D = Math.max(total, 0.1);
  return {
    times: strictTimes([0, Math.max(0, end - 0.6) / D, end / D, 1]),
    opacity: [1, 1, 0, 0],
    y: [0, 0, -8, -8],
  };
}

function num(v: number | null | undefined, fallback: number) {
  return typeof v === 'number' && !isNaN(v) ? v : fallback;
}
function clamp01(n: number) {
  return Math.min(1, Math.max(0, n));
}
function round(n: number) {
  return Math.round(n * 1000) / 1000;
}

/* ── the AI calls ───────────────────────────────────────────────────────── */

export async function saveCard(toolContext: unknown, card: CardDef) {
  if (!toolContext) return;
  // a stand-in context (the tests) can take the save itself
  let own = (toolContext as any).saveCard;
  if (typeof own === 'function') return own(card);
  await new SaveCardCommand(toolContext as any).execute({ card } as any);
}

async function askJson(
  toolContext: unknown,
  systemPrompt: string,
  userPrompt: string,
): Promise<any> {
  let result = await new OneShotLlmRequestCommand(toolContext as any).execute({
    systemPrompt,
    userPrompt,
    llmModel: SORT_MODEL,
  } as any);
  let text: string =
    (result as any)?.output ?? (result as any)?.attributes?.output ?? '';
  let match = text.match(/\{[\s\S]*\}/);
  if (!match) throw new Error('The AI gave no answer it could use.');
  return JSON.parse(match[0]);
}

export interface PlaceInput {
  sortingSkill: string;
  preferences: string;
  boardPurpose: string;
  groups: { name: string; description?: string | null }[];
  image: {
    title: string;
    notes: string;
    tags: string[];
    place: string;
    people: string[];
    takenOn: string;
    colours: string[];
  };
}

export interface Placement {
  group: string;
  isNewGroup: boolean;
  reason: string;
  title?: string;
}

export async function placeImage(
  toolContext: unknown,
  input: PlaceInput,
): Promise<Placement> {
  let system = [
    'You place one new image on a mood board.',
    "Follow the board's sorting skill. Learned preferences come from the user correcting you, so where a preference and the sorting skill disagree, the preference wins.",
    'Use an existing group whenever one fits; create a new group only when none does, named in one or two plain words.',
    'If the image has no title, also suggest one of two to four plain words drawn only from its notes, tags and colours (for example "Grey and white study"); never guess what the picture shows.',
    'Reply with JSON only: {"group": "<group name>", "isNewGroup": true|false, "reason": "<why, in at most 12 plain words>", "title": "<only when it had none>"}',
  ].join('\n');
  let user = [
    `## Sorting skill\n${input.sortingSkill || 'Sort by main colour.'}`,
    `## Learned preferences\n${input.preferences || 'None yet.'}`,
    `## The board\n${input.boardPurpose || ''}`,
    `## Existing groups\n${input.groups.map((g) => `- ${g.name}${g.description ? `: ${g.description}` : ''}`).join('\n') || 'None yet.'}`,
    `## The new image\nTitle: ${input.image.title || 'untitled'}\nNotes: ${input.image.notes || 'none'}\nTags: ${input.image.tags.join(', ') || 'none'}\nPlace: ${input.image.place || 'unknown'}\nPeople: ${input.image.people.join(', ') || 'none'}\nTaken on: ${input.image.takenOn || 'unknown'}\nMain colours: ${input.image.colours.map((c) => `${c} (${colourName(c)})`).join(', ') || 'could not be read'}`,
  ].join('\n\n');
  let out = await askJson(toolContext, system, user);
  return {
    group: String(out.group ?? '').trim() || 'Unsorted',
    isNewGroup: Boolean(out.isNewGroup),
    reason: String(out.reason ?? '').trim(),
    title: String(out.title ?? '').trim() || undefined,
  };
}

export interface Lesson {
  rule: string;
  replaces: string;
}

export async function learnFromMove(
  toolContext: unknown,
  input: {
    preferences: string;
    image: PlaceInput['image'];
    from: string;
    to: string;
    groupNotes: string;
  },
): Promise<Lesson> {
  let system = [
    'You keep a short list of plain-language preference rules for a mood board.',
    'The user just moved an image away from the group the AI chose. Write ONE general rule that would have put it where the user did.',
    'Base the rule on what the image is (its kind, subject, notes, tags), never on its own title, so it applies to future images too.',
    'Use only the facts given. You cannot see the picture: when it has no notes or tags, write the rule about its colours (for example "Grey and white images go in Whites."), never about a subject you guessed.',
    'At most 16 words, starting with the kind of image ("Photos of the venue go in Venue, whatever their colour.").',
    'If an existing rule says the opposite, name it in "replaces" exactly as written, otherwise leave it empty.',
    'Reply with JSON only: {"rule": "...", "replaces": "..."}',
  ].join('\n');
  let user = [
    `## Existing rules\n${input.preferences || 'None yet.'}`,
    `## The image\nTitle: ${input.image.title}\nNotes: ${input.image.notes || 'none'}\nTags: ${input.image.tags.join(', ') || 'none'}\nMain colours: ${input.image.colours.map(colourName).join(', ') || 'unknown'}`,
    `## The move\nThe AI put it in "${input.from || 'nowhere'}". The user moved it to "${input.to}".`,
    `## What else is in "${input.to}"\n${input.groupNotes || 'nothing yet'}`,
  ].join('\n\n');
  let out = await askJson(toolContext, system, user);
  return {
    rule: String(out.rule ?? '').trim(),
    replaces: String(out.replaces ?? '').trim(),
  };
}

export async function learnFromNote(
  toolContext: unknown,
  input: PlaceInput,
): Promise<Placement & { rule: string }> {
  let system = [
    'The user just wrote or changed the notes on one image of a mood board.',
    'First decide where the image belongs now, using the sorting skill, the learned preferences and the new notes.',
    'Then decide whether the notes say something general about how this kind of image should be grouped. If they do, write ONE rule of at most 16 words; if the notes are only facts about this one image, leave the rule empty.',
    'Reply with JSON only: {"group": "<group name>", "isNewGroup": true|false, "reason": "<at most 12 words>", "rule": "<rule or empty>"}',
  ].join('\n');
  let user = [
    `## Sorting skill\n${input.sortingSkill}`,
    `## Learned preferences\n${input.preferences || 'None yet.'}`,
    `## Existing groups\n${input.groups.map((g) => `- ${g.name}`).join('\n')}`,
    `## The image\nTitle: ${input.image.title}\nNotes: ${input.image.notes || 'none'}\nTags: ${input.image.tags.join(', ') || 'none'}\nPlace: ${input.image.place || 'unknown'}\nMain colours: ${input.image.colours.map(colourName).join(', ') || 'unknown'}`,
  ].join('\n\n');
  let out = await askJson(toolContext, system, user);
  return {
    group: String(out.group ?? '').trim() || 'Unsorted',
    isNewGroup: Boolean(out.isNewGroup),
    reason: String(out.reason ?? '').trim(),
    rule: String(out.rule ?? '').trim(),
  };
}

// a rule's text compared loosely: case, runs of spaces and a closing full
// stop don't count, so "Venue first." names the rule "venue  first"
function sameRule(a: string, b: string) {
  let norm = (t: string) =>
    t.trim().replace(/\s+/g, ' ').replace(/\.$/, '').toLowerCase();
  return norm(a) !== '' && norm(a) === norm(b);
}

/**
 * Adds a dated rule to the preferences markdown. When `replaces` names an
 * existing rule (its text, or its whole line), that one rule line goes; a
 * name that matches no rule line, or more than one, removes nothing, so a
 * vague answer from the model can never delete rules the user wrote.
 */
export function withRule(
  markdown: string,
  rule: string,
  taughtBy: string,
  replaces = '',
): string {
  let date = new Date().toISOString().slice(0, 10);
  let line = `- ${date} · ${rule} _(${taughtBy})_`;
  let lines = (markdown || '').split('\n');
  let target = replaces.replace(/^-\s*/, '');
  if (target.trim()) {
    let hits = lines.flatMap((l, i) => {
      if (!l.startsWith('- ')) return [];
      let parsed = parseRuleLine(l);
      return sameRule(parsed.rule, target) || sameRule(l.slice(2), target)
        ? [i]
        : [];
    });
    if (hits.length === 1) lines.splice(hits[0]!, 1);
  }
  let headerAt = lines.findIndex((l) => l.trim() === '## Learned rules');
  if (headerAt === -1) {
    lines.push('', '## Learned rules', line);
  } else {
    lines.splice(headerAt + 1, 0, line);
  }
  return lines.join('\n').trim() + '\n';
}

function parseRuleLine(l: string) {
  let body = l.slice(2);
  let m = body.match(/^(\d{4}-\d{2}-\d{2}) · (.*?)(?: _\((.*)\)_)?$/);
  return m
    ? { date: m[1]!, rule: m[2]!, taughtBy: m[3] ?? '' }
    : { date: '', rule: body, taughtBy: '' };
}

export function ruleLines(markdown: string | null | undefined) {
  return (markdown || '')
    .split('\n')
    .filter((l) => l.startsWith('- '))
    .map(parseRuleLine);
}
