// Card Cascade: a canvas where cards work together.
// Cards sit on a board in any view. Every field of a card is a port: outputs
// on the right (read this field), inputs on the left (write into this field).
// Wires say where each input comes from. Run sends the values down the wires
// in order, lighting each step up as it goes, like a computer booting.
import {
  CardDef,
  FieldDef,
  Component,
  field,
  contains,
  containsMany,
  linksTo,
  linksToMany,
  getFields,
  getComponent,
  FileDef,
  realmURL,
  getRelationshipMembershipState,
  type Field,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import TextAreaField from '@cardstack/base/text-area';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import DateTimeField from '@cardstack/base/datetime';
import enumField from '@cardstack/base/enum';
import ColorField from '@cardstack/base/color';
import ImageDef from '@cardstack/base/image-file-def';
import RichMarkdownField from '@cardstack/base/rich-markdown';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { htmlSafe } from '@ember/template';
import { modifier } from 'ember-modifier';
import { eq, or } from '@cardstack/boxel-ui/helpers';
import { chooseCard, baseCardRef } from '@cardstack/runtime-common';
import WriteBinaryFileCommand from '@cardstack/boxel-host/tools/write-binary-file';
import SaveCardCommand from '@cardstack/boxel-host/tools/save-card';
import WriteTextFileCommand from '@cardstack/boxel-host/tools/write-text-file';
import { Command, COMMANDS } from './command-node';
import { TextCard } from './text-card';
import { ImageGenerator } from './examples/image-generator';
import { AiAction } from './examples/ai-action';
import { CardAction } from './examples/card-action';
import { Search } from './examples/search';
import { WebRequest } from './examples/web-request';
import { Screenshot } from './examples/screenshot';
import { AiCardGenerator } from './examples/ai-card-generator';
import { CardType } from './examples/card-type';
import { NewCard } from './examples/new-card';
import { ReadDocument } from './examples/documents';
import { SaveFile } from './examples/save-file';
import { TextTemplate } from './examples/text-template';
import { Checkpoint } from './examples/editorial';
import { Critic } from './examples/critic';
import UseAiAssistantTool from '@cardstack/boxel-host/tools/ai-assistant';
import WorkflowIcon from '@cardstack/boxel-icons/workflow';
import SquareIcon from '@cardstack/boxel-icons/square';
import CableIcon from '@cardstack/boxel-icons/cable';

import { roadPath, TRUCK_SVG } from './roads';
import { WireSkin, ROAD_SKIN, skinOf, skinStyle, type Skin } from './wire-skin';
import { SearchCardsByTypeAndTitleCommand } from '@cardstack/boxel-host/commands/search-cards';
import { copyBoard, writableRealms, slug as folderSlug } from './copy-board';
import {
  agentLog,
  agentRun,
  busyMinutes,
  cantAdd,
  keepBusy,
  realmChoices,
  recentCopyRealms,
  rememberCopyRealm,
} from './board-notes';
import {
  CatalogPicker,
  type QuickItem,
  cardFromCatalog,
  type CatalogEntry,
} from './catalog-picker';
import { rewriteInPlace } from './card-rewrite';
import { sourceOf } from './examples/design-review';
import ShowCardCommand from '@cardstack/boxel-host/commands/show-card';
import { cardActions, type ActionCard } from './card-actions';
import { CascadeRun, RunStep } from './run-record';
import {
  frameView,
  stageCard,
  onStageEvent,
  openBoards,
  type OpenBoard,
  type StageHost,
} from './board-stage';

// ---- layout constants (the wire maths and the CSS share these) -----------
const BAR_H = 34; // node title bar
const PORT_PAD = 6; // space above and below the port rows
const PORT_ROW = 22; // one port row
const MIN_W = 200;
const MIN_H = 140;
const PILL_BODY = 76; // a pill's dropdown and status line
const KINDS = {
  in: { tag: 'IN', cls: 'in', title: 'Brings something in: nothing feeds it' },
  out: { tag: 'OUT', cls: 'out', title: 'What comes out at the end' },
  ai: {
    tag: 'AI',
    cls: 'ai',
    title: 'Uses an AI model, so results can differ each run',
  },
  person: {
    tag: 'PERSON',
    cls: 'person',
    title: 'Waits for a person to decide',
  },
  cmd: { tag: 'CMD', cls: 'cmd', title: 'A command: one small step' },
  step: {
    tag: 'STEP',
    cls: 'step',
    title: 'Does work of its own when the run reaches it',
  },
  rule: {
    tag: 'RULE',
    cls: 'rule',
    title:
      'A rule for the whole board: the agent keeps to it, the run passes it by',
  },
  each: {
    tag: 'FOR EACH',
    cls: 'each',
    title: 'The cards inside run once for each thing in its list',
  },
};
const PAN_SLOP = 6;

// picture: an image file shown edge to edge (other things fall back to embedded)
const FORMATS = ['picture', 'isolated', 'embedded', 'fitted', 'edit'] as const;
type Format = (typeof FORMATS)[number];

// ---- ports ----------------------------------------------------------------

// flag = yes/no
// cards = a list of cards (a linksToMany, or links inside a list field)
// files = a list of files (a linksToMany of files: a folder's contents)
export type PortKind =
  | 'text'
  | 'number'
  | 'flag'
  | 'card'
  | 'cards'
  | 'image'
  | 'file'
  | 'files';
// rich: a rich-markdown field, read and written through its text
// self: the file node's own file (reading gives the file; writing re-points the node)
// nested: links inside a list field (nodes.card): readable, and wireable as
// a part, but the board never rewrites them
// label: what the port row says, when it isn't the field name
export type Port = {
  name: string;
  kind: PortKind;
  computed: boolean;
  rich?: boolean;
  self?: boolean;
  nested?: boolean;
  label?: string;
  virtual?: boolean;
};
type Ports = { ins: Port[]; outs: Port[] };

// a field's name in plain words: aiModel → "AI model", windowDays → "window days".
// A card can word its own: static cascadeLabels = { digest: 'posts to include' }
const ACRONYMS = new Set([
  'ai',
  'url',
  'csv',
  'id',
  'json',
  'pdf',
  'html',
  'api',
]);
export function humanize(name: string) {
  return (name ?? '')
    .split('.')[0]
    .replace(/([a-z0-9])([A-Z])/g, '$1 $2')
    .replace(/[_-]+/g, ' ')
    .split(' ')
    .filter(Boolean)
    .map((w) =>
      ACRONYMS.has(w.toLowerCase()) ? w.toUpperCase() : w.toLowerCase(),
    )
    .join(' ');
}
function labelsOf(klass: unknown): Record<string, string> {
  const l = (klass as any)?.cascadeLabels;
  return l && typeof l === 'object' ? l : {};
}
const withLabels = (ports: Ports, klass: unknown): Ports => {
  const labels = labelsOf(klass);
  const name = (p: Port) => p.label ?? labels[p.name] ?? humanize(p.name);
  return {
    ins: ports.ins.map((p) => ({ ...p, label: name(p) })),
    outs: ports.outs.map((p) => ({ ...p, label: name(p) })),
  };
};

const isSub = (c: unknown, base: unknown) =>
  c === base ||
  (typeof c === 'function' && (c as any).prototype instanceof (base as any));

function kindOf(f: Field): PortKind | null {
  if (f.fieldType === 'linksToMany') {
    if (isSub(f.card, FileDef)) return 'files';
    return isSub(f.card, CardDef) ? 'cards' : null;
  }
  if (f.fieldType === 'linksTo') {
    if (isSub(f.card, ImageDef)) return 'image';
    if (isSub(f.card, FileDef)) return 'file';
    return isSub(f.card, CardDef) ? 'card' : null;
  }
  if (f.fieldType !== 'contains') return null;
  if (isSub(f.card, RichMarkdownField)) return 'text';
  if (isSub(f.card, NumberField)) return 'number';
  if (isSub(f.card, BooleanField)) return 'flag';
  if (isSub(f.card, StringField)) return 'text';
  return null;
}

let baseNames: Set<string> | null = null;
const portCache = new WeakMap<object, Ports>();

// file details that aren't worth a port
const FILE_SKIP = new Set(['id', 'sourceUrl', 'contentHash', 'animation']);

// a file on the board: the file itself in and out (in re-points the node, the
// file is never overwritten), and its details (name, url, content…) out
function filePortsOf(file: FileDef): Ports {
  const klass = file.constructor as typeof FileDef;
  const hit = portCache.get(klass);
  if (hit) return hit;
  const kind: PortKind = file instanceof ImageDef ? 'image' : 'file';
  const self: Port = { name: 'file', kind, computed: false, self: true };
  const outs: Port[] = [self];
  for (const [name, f] of Object.entries(
    getFields(klass, { includeComputeds: true }),
  )) {
    if (FILE_SKIP.has(name) || !f || name === 'file') continue;
    const k = kindOf(f);
    if (k && k !== 'card') outs.push({ name, kind: k, computed: true });
  }
  const ports = withLabels({ ins: [self], outs }, klass);
  portCache.set(klass, ports);
  return ports;
}

// the ports of a card type: its own simple fields and links (not the ones every
// card has, like its title and info). Computed fields are outputs only.
export function portsOf(card: CardDef | FileDef | undefined | null): Ports {
  if (!card) return { ins: [], outs: [] };
  if (card instanceof FileDef) return filePortsOf(card);
  const all = classPortsOf(card);
  // a card whose ports depend on its settings (a Command) says which to show,
  // in its own order and words: cascadePorts() → { ins, outs, labels }
  const pick = (card as any).cascadePorts;
  if (typeof pick !== 'function') return all;
  const want = pick.call(card) ?? {};
  const labels: Record<string, string> = want.labels ?? {};
  const choose = (list: Port[], names: string[] = []) =>
    names
      .map((n) => list.find((p) => p.name === n))
      .filter((p): p is Port => !!p)
      .map((p) => (labels[p.name] ? { ...p, label: labels[p.name] } : p));
  return { ins: choose(all.ins, want.ins), outs: choose(all.outs, want.outs) };
}

function classPortsOf(card: CardDef): Ports {
  const klass = card.constructor as typeof CardDef;
  const hit = portCache.get(klass);
  if (hit) return hit;
  baseNames ??= new Set(
    Object.keys(getFields(CardDef, { includeComputeds: true })),
  );
  const ins: Port[] = [];
  const outs: Port[] = [];
  // a card can keep fields it uses for itself off the board (static cascadeHide)
  const hidden = new Set<string>(
    Array.isArray((klass as any).cascadeHide) ? (klass as any).cascadeHide : [],
  );
  for (const [name, f] of Object.entries(
    getFields(klass, { includeComputeds: true }),
  )) {
    if (baseNames.has(name) || hidden.has(name) || !f) continue;
    const kind = kindOf(f);
    if (!kind) {
      // a field made of smaller fields: the cards linked inside it are parts
      if (
        (f.fieldType === 'contains' || f.fieldType === 'containsMany') &&
        isSub(f.card, FieldDef) &&
        !f.computeVia
      ) {
        for (const [sub, sf] of Object.entries(
          getFields(f.card as typeof FieldDef),
        )) {
          if (
            (sf?.fieldType === 'linksTo' || sf?.fieldType === 'linksToMany') &&
            isSub(sf.card, CardDef)
          ) {
            const port: Port = {
              name: `${name}.${sub}`,
              kind: 'cards',
              computed: false,
              nested: true,
            };
            outs.push(port);
            ins.push(port);
          }
        }
      }
      continue;
    }
    const computed = !!f.computeVia;
    const rich = isSub(f.card, RichMarkdownField) || undefined;
    outs.push({ name, kind, computed, rich });
    if (!computed) ins.push({ name, kind, computed, rich });
  }
  // the card itself, to send into another card's link (or to show it's a part)
  outs.push({
    name: 'self',
    label: 'this card',
    kind: 'card',
    computed: true,
    self: true,
  });
  // every card can be rewritten in place: changes wired into ✎ rewrite (with
  // the model and skills that do it) make the board rewrite the card's code
  for (const v of REWRITE_PORTS)
    if (!ins.some((p) => p.name === v.name)) ins.push(v);
  const ports = withLabels({ ins, outs }, klass);
  portCache.set(klass, ports);
  return ports;
}

export const REWRITE_PORTS: Port[] = [
  {
    name: 'rewrite',
    label: '✎ rewrite',
    kind: 'text',
    computed: false,
    virtual: true,
  },
  {
    name: 'rewriteModel',
    label: '✎ model',
    kind: 'text',
    computed: false,
    virtual: true,
  },
  {
    name: 'rewriteSkills',
    label: '✎ skills',
    kind: 'cards',
    computed: false,
    virtual: true,
  },
];

// what an output holds right now
// a server error, cut down to the sentence a person needs (not the JSON and stack)
export function shortError(e: unknown) {
  const raw = String((e as any)?.message ?? e ?? '');
  const inner = raw
    .match(/"message":"((?:[^"\\]|\\.)*)"/)?.[1]
    ?.replace(/\\"/g, '"');
  const text = (inner ?? raw).replace(/\s+/g, ' ').trim();
  return text.length > 160 ? `${text.slice(0, 157)}…` : text;
}

export function readPort(subject: any, port: Port | undefined) {
  if (!subject || !port) return undefined;
  if (port.self) return subject;
  if (port.nested) {
    const [list, sub] = port.name.split('.');
    const v = subject[list];
    const items = Array.isArray(v) ? v : v ? [v] : [];
    return items
      .flatMap((it: any) =>
        Array.isArray(it?.[sub]) ? it[sub] : it?.[sub] ? [it[sub]] : [],
      )
      .filter((c: unknown) => c instanceof CardDef);
  }
  return subject[port.name];
}

// goods ports: fields a card lists in its static cascadeGoods. A wire between
// two goods ports moves stock (trucks, when simulating) instead of copying
export function goodsOf(subject: unknown): Set<string> {
  const list = (subject as any)?.constructor?.cascadeGoods;
  return new Set(Array.isArray(list) ? list : []);
}

// a value read from an output, shaped to fit the input it goes into
export function coerce(value: unknown, kind: PortKind): unknown {
  if (value === undefined || value === null) return null;
  switch (kind) {
    case 'number': {
      const n =
        typeof value === 'number' ? value : Number(String(value).trim());
      if (!Number.isFinite(n))
        throw new Error(`“${String(value)}” isn’t a number`);
      return n;
    }
    case 'flag':
      return typeof value === 'string'
        ? !['', 'false', 'no', '0', 'off'].includes(value.trim().toLowerCase())
        : !!value;
    case 'card':
      if (Array.isArray(value))
        return value.find((c) => c instanceof CardDef) ?? null;
      if (value instanceof CardDef) return value;
      throw new Error('only a card can go into a card input');
    case 'cards':
      if (Array.isArray(value))
        return value.filter((c) => c instanceof CardDef);
      if (value instanceof CardDef) return [value];
      throw new Error('only cards can go into a list of cards');
    case 'image':
      if (value instanceof ImageDef) return value;
      throw new Error('only an image can go into an image input');
    case 'file':
      if (value instanceof FileDef) return value;
      if (Array.isArray(value))
        return value.find((f) => f instanceof FileDef) ?? null;
      throw new Error('only a file can go into a file input');
    case 'files':
      if (Array.isArray(value))
        return value.filter((f) => f instanceof FileDef);
      if (value instanceof FileDef) return [value];
      throw new Error('only files can go into a list of files');
    default:
      if (Array.isArray(value))
        return value
          .map((c: any) => c?.cardTitle ?? c?.name ?? '')
          .filter(Boolean)
          .join(', ');
      // a card can say what it stands for as text (an LLM Model card: its id)
      if (value instanceof CardDef)
        return typeof (value as any).cascadeText === 'function'
          ? String((value as any).cascadeText() ?? '')
          : (value.cardTitle ?? '');
      if (value instanceof RichMarkdownField) return value.content ?? '';
      if (value instanceof FileDef) return (value as any).url ?? '';
      if (typeof value === 'number')
        return value.toLocaleString('en-US', { maximumFractionDigits: 2 });
      return String(value);
  }
}

// where a run is: the loop round (1 in the first pass and at the end) and how
// many rounds there are. quiet: a later thing in a "for each" frame, whose
// cards have already said what they do
export type RunAt = { round: number; rounds: number; quiet?: boolean };

// the cards inside a "for each" frame run in the loop round the frame runs
// in, so a loop's value comes back to them and a Forge refines what it made
// instead of starting over. Which thing they're on is the frame's own
// outputs (this one, which one), not the round
export function frameAt(at: RunAt, n: number): RunAt {
  return { round: at.round, rounds: at.rounds, quiet: !!at.quiet || n > 0 };
}

// whether a wire brings something into this card at this point in the run:
// a loop wire only from round 2 on
export function takesWire(
  w: { to?: unknown; mode?: unknown },
  key: string,
  at: RunAt,
) {
  return (
    w.to === key && w.mode !== 'intent' && (w.mode !== 'loop' || at.round > 1)
  );
}

// what each loop repeats, and how many rounds each step runs in. Worked out on
// the board as it runs, where a card inside a "for each" frame counts as its
// frame (the frame is what runs): a loop aimed at a card inside a frame
// repeats the frame. A loop repeats its target and everything that target
// feeds, except cards "only at the end" and what they feed (they run once,
// after the loops). A step runs in as many rounds as the loops that repeat it
// give it; a step no loop repeats runs in one round, whatever the loops
// beside it do
export function loopPlan(
  order: string[],
  wires: { from: string; to: string }[],
  loops: { to: string; rounds: number }[],
  how: {
    frameOf?: (key: string) => string;
    onlyAtEnd?: (key: string) => boolean;
  } = {},
) {
  const frameOf = how.frameOf ?? ((k: string) => k);
  const onlyAtEnd = how.onlyAtEnd ?? (() => false);
  const reach = (start: string) => {
    const seen = new Set([start]);
    const todo = [start];
    while (todo.length) {
      const k = todo.pop()!;
      for (const w of wires)
        if (w.from === k && w.to && !seen.has(w.to)) {
          seen.add(w.to);
          todo.push(w.to);
        }
    }
    return order.filter((k) => seen.has(k));
  };
  const reached = loops.map((l) => reach(frameOf(l.to)));
  const endOnly = order.filter(
    (k) => onlyAtEnd(k) && reached.some((r) => r.includes(k)),
  );
  const atEnd = new Set(endOnly.flatMap(reach));
  const bodies = reached.map((r) => r.filter((k) => !atEnd.has(k)));
  const rounds: Record<string, number> = {};
  loops.forEach((l, i) => {
    for (const k of bodies[i]) rounds[k] = Math.max(rounds[k] ?? 1, l.rounds);
  });
  return {
    bodies,
    atEnd,
    // the first pass: round 1 of the rounds this step will run in
    first: (key: string): RunAt => ({ round: 1, rounds: rounds[key] ?? 1 }),
  };
}

// the wires that bring a "for each" frame its list at this point in the run.
// A wire from a card inside the frame doesn't feed its list. A loop wire
// counts from round 2 on, and then it brings the list: on a list input it
// feeds, the wires it came back past don't add their first list again
export function frameListWires<
  W extends { from?: unknown; to?: unknown; toPort?: unknown; mode?: unknown },
>(wires: W[], frame: { key: string; members: string[] }, at: RunAt) {
  const into = wires
    .map((w, i) => ({ w, i }))
    .filter(
      ({ w }) =>
        takesWire(w, frame.key, at) &&
        !frame.members.includes(String(w.from ?? '')),
    );
  const looped = new Set(
    into.filter(({ w }) => w.mode === 'loop').map(({ w }) => w.toPort),
  );
  return into.filter(({ w }) => w.mode === 'loop' || !looped.has(w.toPort));
}

// what a card inside a "for each" frame carries from one loop round to the
// next (a Forge's model, New Card's last version): static cascadeCarries.
// The frame keeps it per card and per thing in its list, so round 2 of A goes
// on from round 1 of A, never from B's
export function carriesOf(card: unknown): string[] {
  const list = (card as any)?.constructor?.cascadeCarries;
  return Array.isArray(list) ? list : [];
}
export function keepCarried(
  kept: Record<string, Record<string, unknown>>,
  key: string,
  card: unknown,
) {
  const fields = carriesOf(card);
  if (!fields.length) return;
  const held: Record<string, unknown> = {};
  for (const f of fields) {
    try {
      const v = (card as any)[f];
      held[f] = Array.isArray(v) ? [...v] : v;
    } catch {
      // not loaded: nothing to carry
    }
  }
  kept[key] = held;
}
// before a card's round 2 on: what it carried for this thing, or nothing (it
// starts over rather than go on from another thing's)
export function bringCarried(
  kept: Record<string, Record<string, unknown>>,
  key: string,
  card: unknown,
) {
  const held = kept[key];
  for (const f of carriesOf(card)) {
    let now: unknown;
    try {
      now = (card as any)[f];
    } catch {
      now = null;
    }
    const v = held && f in held ? held[f] : Array.isArray(now) ? [] : null;
    (card as any)[f] = Array.isArray(v) ? [...v] : v;
  }
}

// the file a file node holds after its wire brought what it brought: the new
// file, or none. Never the one from before: the step before it made nothing
// this time, so what it made last time isn't passed on
export function wiredFile(brought: unknown): FileDef | null {
  return brought instanceof FileDef ? brought : null;
}

// the trucks after some roads (wires, by their place in the list) are taken
// away: those on a road that went go back, the rest keep their road, whose
// place moves up past the ones that went
export function trucksAfter<T extends { wire: number }>(
  trucks: T[],
  gone: number[],
) {
  const back = trucks.filter((t) => gone.includes(t.wire));
  const kept = trucks.filter((t) => !gone.includes(t.wire));
  for (const t of kept) t.wire -= gone.filter((g) => g < t.wire).length;
  return { kept, back };
}

// save each card, and say which ones didn't save and why
export async function saveEach<C>(
  cards: C[],
  save: (card: C) => Promise<unknown>,
) {
  const unsaved: { card: C; why: string }[] = [];
  for (const card of cards) {
    try {
      await save(card);
    } catch (e: any) {
      unsaved.push({ card, why: String(e?.message ?? e).split('\n')[0] });
    }
  }
  return unsaved;
}

// what a pause says: saved, or which cards weren't (their stock is only on
// this screen until they are)
export function pauseReport(
  returned: number,
  unsaved: { card: unknown; why: string }[],
) {
  const back = returned
    ? ` ${returned} batch${returned === 1 ? '' : 'es'} on the way went back to where ${returned === 1 ? 'it' : 'they'} came from.`
    : '';
  if (!unsaved.length) return `Paused and saved.${back}`;
  const names = unsaved
    .map(({ card }) => String((card as any)?.cardTitle || 'a card'))
    .join(', ');
  return `Paused, but ${names} ${unsaved.length === 1 ? 'wasn’t' : 'weren’t'} saved (${unsaved[0].why}). Their stock is only on this screen: press ↻ Save again before closing the board.${back}`;
}

// the wire that brings a file node its file. A copy without results leaves
// that node empty; the run fills it from this wire before it would pass it
// over as an empty slot
export function fileWireInto<
  W extends { to?: unknown; toPort?: unknown; mode?: unknown },
>(wires: W[], key: string, at: RunAt): W | undefined {
  return wires.find(
    (w) => takesWire(w, key, at) && w.toPort === 'file' && w.mode !== 'part',
  );
}

function titleOfCard(c: CardDef) {
  return (
    (c as any)?.cardTitle ||
    (c.constructor as typeof CardDef)?.displayName ||
    'card'
  );
}

// the order cards run in: each card after every card that feeds it.
// Cards with no wires sit out. A loop is an error.
export function runOrder(
  keys: string[],
  wires: { from: string; to: string }[],
) {
  const used = keys.filter((k) =>
    wires.some((w) => w.from === k || w.to === k),
  );
  const need = new Map(used.map((k) => [k, new Set<string>()]));
  for (const w of wires)
    if (w.from !== w.to && need.has(w.to) && need.has(w.from))
      need.get(w.to)!.add(w.from);
  const order: string[] = [];
  while (need.size) {
    const ready = [...need.keys()].filter((k) =>
      [...need.get(k)!].every((d) => !need.has(d)),
    );
    if (!ready.length) return { order, loop: [...need.keys()] };
    for (const k of ready) {
      order.push(k);
      need.delete(k);
    }
  }
  return { order, loop: [] as string[] };
}

// ---- fields ---------------------------------------------------------------

// a click inside a card on the board: its own controls work as usual;
// anything else does the node's "on click" (open it beside the board, its
// edit form, or zoom to it). Off when the node has no on-click.
const INTERACTIVE =
  'button, a[href], input, select, textarea, label, summary, [contenteditable=""], [contenteditable="true"], [role="button"], [role="slider"], [role="switch"], [role="tab"], [role="checkbox"]';
const cardClick = modifier(
  (el: HTMLElement, [act, active]: [() => void, boolean]) => {
    if (!active) return;
    const h = (e: MouseEvent) => {
      const t = e.target as HTMLElement | null;
      if (!t || t.closest(INTERACTIVE)) return;
      e.stopPropagation();
      e.preventDefault();
      act();
    };
    el.addEventListener('click', h, true);
    return () => el.removeEventListener('click', h, true);
  },
);

const okColour = (c: string) => {
  try {
    return !!c && CSS.supports('color', c);
  } catch {
    return false;
  }
};

const press = modifier((el: Element, [handler]: [(e: Event) => void]) => {
  el.addEventListener('pointerdown', handler);
  return () => el.removeEventListener('pointerdown', handler);
});

// ---- run stats -------------------------------------------------------------
type Stat = {
  work: number;
  save: number;
  wait: number;
  made?: string[];
  // the same, opened: cards and files the run record links
  madeThings?: (CardDef | FileDef)[];
  calls: number;
  tokensIn: number;
  tokensOut: number;
  cost: number;
  models: Set<string>;
};
type StepTotals = {
  busy: number;
  tokens: number;
  cost: number;
  rounds: number;
};
const newStat = (): Stat => ({
  work: 0,
  save: 0,
  wait: 0,
  calls: 0,
  tokensIn: 0,
  tokensOut: 0,
  cost: 0,
  models: new Set(),
});
// an OpenRouter reply carries usage: tokens in and out, and what it cost
function addUsage(stat: Stat, reply: any) {
  const u = reply?.usage ?? {};
  stat.calls++;
  stat.tokensIn += Number(u.prompt_tokens) || 0;
  stat.tokensOut += Number(u.completion_tokens) || 0;
  stat.cost += Number(u.cost) || 0;
  if (reply?.model) stat.models.add(String(reply.model));
}
const round3 = (n: number) => Math.round(n * 1000) / 1000;
const tokenText = (n: number) =>
  n >= 1000 ? `${(n / 1000).toFixed(n >= 10000 ? 0 : 1)}k` : String(n);

// the values the board understands; blank means the default
export const NODE_FORMATS = [
  '',
  'fitted',
  'embedded',
  'isolated',
  'edit',
  'picture',
];
export const PORT_MODES = ['', 'wired'];
export const WIRE_MODES = ['', 'part', 'loop', 'intent'];

export class CascadeNode extends FieldDef {
  static displayName = 'Cascade Node';
  static icon = SquareIcon;

  // a short id the wires point at (stays the same when nodes move or reorder)
  @field key = contains(StringField);
  // a node holds a card or a file
  @field card = linksTo(CardDef);
  @field file = linksTo(FileDef);
  @field label = contains(StringField);
  @field x = contains(NumberField);
  @field y = contains(NumberField);
  @field w = contains(NumberField);
  @field h = contains(NumberField);
  // isolated, embedded, fitted, edit or picture (blank: fitted)
  @field format = contains(enumField(StringField, { options: NODE_FORMATS }));
  // zoom of the card inside its node
  @field scale = contains(NumberField);
  // the card the show is about: ◱ Show puts it full size over the board
  @field stage = contains(BooleanField);
  // 'wired': only show the ports that have wires (blank: all of them)
  @field ports = contains(enumField(StringField, { options: PORT_MODES }));
  // a node with only a note is a sticky note
  @field note = contains(TextAreaField);
  // a node with a list of cards (and no card) is a group: many parts, stacked
  @field cards = linksToMany(CardDef);
  // said (in the run log and the caption) when the run reaches this card
  @field explain = contains(StringField);
  // ▶ Run passes this card by: it takes no new inputs and does no work, and
  // the cards after it use what it already holds (its last result)
  @field skip = contains(BooleanField);
  // in a loop: wait until the loop has finished, then run once
  @field atEnd = contains(BooleanField);
  // ▶ Run waits for its files: while a file slot wired into it is empty,
  // it and the cards after it wait (the rest of the board still runs)
  @field waitsForFiles = contains(BooleanField);
  // run once, then Skip: after it works, Skip turns on so later runs keep
  // its result (untick Skip to run it again)
  @field once = contains(BooleanField);
  // what a click on the card does: beside (open it beside the board), edit
  // (its edit form there), focus (zoom to it; click again to come back), or
  // nothing (blank): the card's own controls always work
  @field onClick = contains(StringField);
  // card (a frame with a title bar) or bare (a prop: no frame, the bar shows
  // when the pointer is over it)
  // (also 'each': a "for each" frame, whose cards run once per thing in its
  // list, typed in `note` one per line or wired in; and 'rule' on a note: a
  // rule for the whole board, not a step)
  @field frame = contains(StringField);

  static embedded = class Embedded extends Component<typeof CascadeNode> {
    <template>
      <span>{{if @model.label @model.label @model.key}}</span>
    </template>
  };
}

export class Wire extends FieldDef {
  static displayName = 'Wire';
  static icon = CableIcon;

  // node key and field name at each end
  @field from = contains(StringField);
  @field fromPort = contains(StringField);
  @field to = contains(StringField);
  @field toPort = contains(StringField);
  // 'part': the card at the start is a part of the card at the end. Run plays
  // it (and says its explain) but never writes, the parts are already there
  @field mode = contains(enumField(StringField, { options: WIRE_MODES }));
  @field explain = contains(StringField);
  // 'loop': the wire goes back to an earlier card. Run carries it back and
  // repeats everything after that card, up to `rounds` times, stopping early
  // once the from-card's `until` output (a flag) is on
  @field rounds = contains(NumberField);
  @field until = contains(StringField);
  // on an intent wire (an arrow's note): this arrow only means "then", after
  // this; it passes nothing, so it doesn't need wiring
  @field then = contains(BooleanField);

  static embedded = class Embedded extends Component<typeof Wire> {
    <template>
      <span>{{@model.from}}.{{@model.fromPort}}
        →
        {{@model.to}}.{{@model.toPort}}</span>
    </template>
  };
}

// one line of the board's conversation: who said it, what, and which cards
// (node keys) and arrows (from>to) it's about, so they can be lit up
export class CascadeEntry extends FieldDef {
  static displayName = 'Cascade Entry';
  // you, agent or board
  @field who = contains(StringField);
  @field text = contains(TextAreaField);
  // comma separated: node keys and arrows (from>to)
  @field touches = contains(StringField);
  @field at = contains(DateTimeField);

  static embedded = class Embedded extends Component<typeof CascadeEntry> {
    <template>
      <span>{{@model.who}}: {{@model.text}}</span>
    </template>
  };
}

// ---- break down ------------------------------------------------------------
// Lay a card out with the cards linked inside it (and theirs, to a depth),
// each wired into the field it fills as a 'part'. Running the board then plays
// how the card comes together. It only reads; nothing is changed.

const pause = (ms: number) => new Promise((r) => setTimeout(r, ms));

async function linkedParts(card: CardDef) {
  const ports = portsOf(card).ins.filter(
    (p) => p.kind === 'card' || p.kind === 'cards',
  );
  let best: { port: string; card: CardDef }[] = [];
  // links load as they're read, so look a few times
  for (let t = 0; t < 3; t++) {
    const found: { port: string; card: CardDef }[] = [];
    for (const port of ports) {
      let v: unknown;
      try {
        v = readPort(card, port);
      } catch {
        v = undefined;
      }
      const list = Array.isArray(v) ? v : v ? [v] : [];
      for (const c of list)
        if (c instanceof CardDef && c !== card)
          found.push({ port: port.name, card: c });
    }
    if (found.length >= best.length) best = found;
    if (t < 2) await pause(400);
  }
  return best;
}

// a card's side products, as its type declares them (static cascadeMakes)
export const makesOf = (c: unknown): string[] => {
  const m = (c as any)?.constructor?.cascadeMakes;
  return Array.isArray(m) ? m.filter((x) => typeof x === 'string') : [];
};
// what a card does that the board doesn't run (Break down shows these greyed
// out): what its type declares (static cascadeUses: ['…'] or
// [{ label, does, makes }]) plus the Boxel commands and card actions its code uses
type Use = { label: string; does: string; makes?: string };
const HOST_USES: Record<string, Use> = {
  'save-card': { label: 'Save card', does: 'saves cards' },
  'get-card': { label: 'Get card', does: 'opens other cards' },
  'search-cards': { label: 'Find cards', does: 'searches for cards' },
  'show-card': { label: 'Show card', does: 'opens a card beside you' },
  'copy-card': {
    label: 'Copy card',
    does: 'copies cards',
    makes: 'a copy of a card',
  },
  'patch-fields': { label: 'Change card', does: 'changes other cards’ fields' },
  'patch-card-instance': { label: 'Change card', does: 'changes other cards' },
  'read-text-file': { label: 'Read text file', does: 'reads files' },
  'write-text-file': {
    label: 'Write text file',
    does: 'writes text files',
    makes: 'a text file in the workspace',
  },
  'write-binary-file': {
    label: 'Write file',
    does: 'writes pictures or other files',
    makes: 'a picture or other file in the workspace',
  },
  'download-file-to-realm': {
    label: 'Download from web',
    does: 'downloads files',
    makes: 'a downloaded file',
  },
  'send-request-via-proxy': {
    label: 'Ask AI / web',
    does: 'calls an AI model or a web service',
    makes: 'an AI answer or a web reply',
  },
  'one-shot-llm-request': {
    label: 'Ask AI',
    does: 'asks an AI model',
    makes: 'an AI answer',
  },
  'authed-fetch': { label: 'Web request', does: 'fetches from the web' },
  'lint-and-fix': { label: 'Check code', does: 'checks and tidies code' },
  'ai-assistant': {
    label: 'AI assistant',
    does: 'opens the AI assistant',
    makes: 'a chat with the AI assistant',
  },
  'search-google-images': {
    label: 'Find images on the web',
    does: 'searches for pictures',
    makes: 'picture links',
  },
  'generate-thumbnail': {
    label: 'Make thumbnail',
    does: 'draws a thumbnail',
    makes: 'a thumbnail picture',
  },
  'invoke-card-operation': {
    label: 'Run card action',
    does: 'runs other cards’ actions',
  },
  'run-automation': { label: 'Run automation', does: 'starts an automation' },
};
async function usesOf(card: CardDef): Promise<Use[]> {
  const out: Use[] = [];
  const declared = (card.constructor as any)?.cascadeUses;
  if (Array.isArray(declared))
    for (const u of declared)
      out.push(typeof u === 'string' ? { label: u, does: u } : u);
  try {
    const { code } = await sourceOf(card);
    for (const m of code.matchAll(
      /@cardstack\/boxel-host\/(?:tools|commands)\/([a-z-]+)/g,
    )) {
      const u = HOST_USES[m[1]] ?? {
        label: humanize(m[1]).replace(/^./, (c) => c.toUpperCase()),
        does: `runs ${humanize(m[1])}`,
      };
      out.push(u);
    }
    for (const m of code.matchAll(/@operation\s+static\s+(\w+)/g))
      out.push({
        label: `${humanize(m[1]).replace(/^./, (c) => c.toUpperCase())} · action`,
        does: `lets people ${humanize(m[1])} through a card action`,
      });
  } catch {
    // its code isn't somewhere the board can read: only what it declares
  }
  const seen = new Set<string>();
  return out.filter((u) => !seen.has(u.label) && seen.add(u.label)).slice(0, 8);
}

const typeName = (c: CardDef) =>
  (c.constructor as typeof CardDef).displayName ?? 'card';
const titleOf = (c: CardDef) => c.cardTitle || typeName(c);
const fieldLabel = (port: string) => port.split('.')[0];
const an = (word: string) => (/^[aeiou]/i.test(word) ? 'an' : 'a');

// catalog paperwork: describes a card rather than doing its work
const META_TYPES =
  /^(spec|tag|category|sphere|theme|license|publisher|contact|skill|brand ?guide)$/i;
const isMeta = (c: CardDef) => META_TYPES.test(typeName(c));
// more parts than this in one field are stacked in a group
const GROUP_OVER = 4;
// cards in one column before it wraps
const COLUMN_MAX = 6;

// a Spec or a catalog Listing describes a card; the card it describes is
// the one worth breaking down
async function describedCard(card: CardDef): Promise<CardDef | null> {
  const type = typeName(card);
  const field = /^spec$/i.test(type)
    ? 'linkedExamples'
    : /listing/i.test(type) || /listing/i.test(card.constructor.name)
      ? 'examples'
      : null;
  if (!field) return null;
  for (let t = 0; t < 3; t++) {
    try {
      const v = (card as any)[field];
      const first = (Array.isArray(v) ? v : [v]).find(
        (c: unknown) => c instanceof CardDef,
      );
      if (first) return first;
    } catch {
      // not loaded yet
    }
    await pause(400);
  }
  return null;
}

export async function breakDownLayout(
  picked: CardDef,
  opts: {
    x?: number;
    y?: number;
    depth?: number;
    max?: number;
    stage?: boolean;
    unwrap?: boolean;
  } = {},
) {
  const maxDepth = Math.min(3, Math.max(1, opts.depth ?? 2));
  const max = opts.max ?? 30;
  const prefix = `b${Math.random().toString(36).slice(2, 6)}`;
  const inner = opts.unwrap === false ? null : await describedCard(picked);
  const root = inner ?? picked;
  const wrapperNote = inner
    ? `You picked the ${typeName(picked).replace(/([a-z])([A-Z])/g, '$1 $2')} “${titleOf(picked)}”, which describes a card. This breaks down the card it describes: ${titleOf(inner)}.`
    : '';

  type Item = {
    card?: CardDef;
    group?: CardDef[];
    meta?: boolean;
    label: string;
    key: string;
    depth: number;
    parent?: Item;
    port?: string;
    parts: number;
    byField: Map<string, number>;
  };
  const seen = new Map<unknown, Item>();
  const items: Item[] = [];
  const links: { from: Item; to: Item; port: string }[] = [];
  const newItem = (it: Omit<Item, 'key' | 'parts' | 'byField'>) => {
    const full: Item = {
      ...it,
      key: `${prefix}${items.length}`,
      parts: 0,
      byField: new Map(),
    };
    items.push(full);
    return full;
  };
  const add = (card: CardDef, depth: number) => {
    const id = card.id ?? card;
    if (seen.has(id)) return seen.get(id)!;
    if (items.length >= max) return null;
    const it = newItem({ card, label: titleOf(card), depth });
    seen.set(id, it);
    return it;
  };
  const count = (parent: Item, port: string, n: number) => {
    parent.parts += n;
    parent.byField.set(
      fieldLabel(port),
      (parent.byField.get(fieldLabel(port)) ?? 0) + n,
    );
  };
  add(root, 0);
  for (let i = 0; i < items.length; i++) {
    const it = items[i];
    if (!it.card || it.depth >= maxDepth) continue;
    const parts = (await linkedParts(it.card)).filter(
      ({ card }) => card !== it.card && !seen.has(card.id ?? card),
    );
    const byPort = new Map<string, CardDef[]>();
    const meta: CardDef[] = [];
    for (const { port, card } of parts) {
      if (isMeta(card)) meta.push(card);
      else byPort.set(port, [...(byPort.get(port) ?? []), card]);
    }
    for (const [port, cards] of byPort) {
      if (cards.length > GROUP_OVER) {
        // a long list: one stacked group, spread out on request
        const g = newItem({
          group: cards,
          label: `${cards.length} in “${fieldLabel(port)}”`,
          depth: it.depth + 1,
          parent: it,
          port,
        });
        cards.forEach((c) => seen.set(c.id ?? c, g));
        links.push({ from: g, to: it, port });
        count(it, port, cards.length);
        continue;
      }
      for (const card of cards) {
        const child = add(card, it.depth + 1);
        if (!child || child === it) continue;
        if (!child.parent) {
          child.parent = it;
          child.port = port;
        }
        links.push({ from: child, to: it, port });
        count(it, port, 1);
      }
    }
    if (meta.length) {
      // paperwork goes together, to one side
      const kinds = new Map<string, number>();
      meta.forEach((c) =>
        kinds.set(typeName(c), (kinds.get(typeName(c)) ?? 0) + 1),
      );
      const summary = [...kinds]
        .map(([k, n]) => `${n} ${k}${n === 1 ? '' : 's'}`)
        .join(', ');
      const port = parts.find((p) => p.card === meta[0])!.port;
      const g = newItem({
        group: meta,
        meta: true,
        label: `About ${titleOf(it.card)}: ${summary}`,
        depth: it.depth + 1,
        parent: it,
        port,
      });
      meta.forEach((c) => seen.set(c.id ?? c, g));
      links.push({ from: g, to: it, port });
    }
  }

  // two parts with the same name get their type added, so they can be told apart
  const names = new Map<string, number>();
  items.forEach((it) => names.set(it.label, (names.get(it.label) ?? 0) + 1));
  items.forEach((it) => {
    if (it.card && (names.get(it.label) ?? 0) > 1)
      it.label = `${it.label} · ${typeName(it.card)}`;
  });

  // columns by depth, the whole card on the right; a long column wraps into
  // more columns, and paperwork goes at the bottom of its column
  const deepest = Math.max(...items.map((it) => it.depth));
  const byDepth: Item[][] = Array.from({ length: deepest + 1 }, () => []);
  items.forEach((it) => byDepth[it.depth].push(it));
  byDepth.forEach((col) =>
    col.sort((a, b) => Number(!!a.meta) - Number(!!b.meta)),
  );
  const COL_W = 400;
  const colOffset: number[] = [];
  let off = 0;
  byDepth.forEach((col, d) => {
    colOffset[d] = off;
    off += Math.max(1, Math.ceil(col.length / COLUMN_MAX)) * COL_W;
  });
  const x0 = opts.x ?? 0;
  const y0 = opts.y ?? 0;
  const right = x0 + off - COL_W;
  const wiredIns = (it: Item) =>
    new Set(links.filter((l) => l.to === it).map((l) => l.port)).size;
  const sizeOf = (it: Item) => {
    const isRoot = it.depth === 0;
    const rows = it.group ? 1 : Math.max(wiredIns(it), isRoot ? 0 : 1);
    const body = isRoot
      ? 420
      : it.group
        ? 70 + Math.min(it.group.length, 8) * 26
        : 150;
    return {
      w: isRoot ? 520 : 280,
      h: BAR_H + PORT_PAD * 2 + rows * PORT_ROW + body,
    };
  };
  const place = new Map<Item, { x: number; y: number }>();
  byDepth.forEach((col, d) => {
    const ys: number[] = [];
    col.forEach((it, j) => {
      const sub = Math.floor(j / COLUMN_MAX);
      const y = ys[sub] ?? y0 + (wrapperNote && d === 0 ? 190 : 0);
      ys[sub] = y + sizeOf(it).h + 36;
      place.set(it, { x: right - colOffset[d] - sub * COL_W, y });
    });
  });

  const nodes = items.map((it) => {
    const isRoot = it.depth === 0;
    const { w, h } = sizeOf(it);
    const at = place.get(it)!;
    const fields = [...it.byField].map(([f, n]) => `${n} in “${f}”`).join(', ');
    const parentTitle = it.parent?.card ? titleOf(it.parent.card) : '';
    let explain: string;
    if (isRoot) {
      explain = `${titleOf(root)} (${typeName(root)}) comes together from ${it.parts} part${it.parts === 1 ? '' : 's'}${fields ? `: ${fields}` : ''}.`;
    } else if (it.meta) {
      explain = `${it.label}. These describe ${parentTitle} for the catalog; they aren’t working parts.`;
    } else if (it.group) {
      explain = `${it.group.length} cards fill ${parentTitle}’s “${fieldLabel(it.port ?? '')}”, stacked here. Spread them out to see each one.`;
    } else {
      const c = it.card!;
      explain =
        `${titleOf(c)}${titleOf(c) === typeName(c) ? '' : ` (${an(typeName(c))} ${typeName(c)})`} sits in ${parentTitle}’s “${fieldLabel(it.port ?? '')}”.` +
        (it.parts
          ? ` It has ${it.parts} part${it.parts === 1 ? '' : 's'} of its own.`
          : '');
    }
    const makes = it.card ? makesOf(it.card) : [];
    if (makes.length) explain += ` It also leaves behind ${makes.join('; ')}.`;
    const groupMakers = (it.meta ? [] : (it.group ?? [])).filter(
      (c) => makesOf(c).length,
    );
    if (groupMakers.length)
      explain += ` ${groupMakers.map((c) => titleOf(c)).join(' and ')} also leave${groupMakers.length === 1 ? 's' : ''} things behind (see the notes on the right).`;
    return new CascadeNode({
      key: it.key,
      card: it.card,
      cards: it.group,
      label: it.label,
      x: Math.round(at.x),
      y: Math.round(at.y),
      w,
      h,
      format: isRoot ? 'isolated' : 'fitted',
      scale: isRoot ? 0.7 : 0.8,
      ports: 'wired',
      stage: isRoot && opts.stage !== false,
      explain,
    });
  });
  if (wrapperNote) {
    const r = place.get(items[0])!;
    nodes.push(
      new CascadeNode({
        key: `${prefix}note`,
        note: wrapperNote,
        label: 'Note',
        x: Math.round(r.x),
        y: Math.round(r.y - 190),
        w: 520,
        h: 150,
        scale: 1,
      }),
    );
  }
  // side products: what a card leaves behind besides its own fields (files,
  // new cards), in a column of notes right of the whole card
  // (cards stacked in a group count too)
  const makers: { label: string; list: string[] }[] = [];
  for (const it of items) {
    if (it.card && makesOf(it.card).length)
      makers.push({ label: it.label, list: makesOf(it.card) });
    for (const c of it.group ?? [])
      if (!it.meta && makesOf(c).length)
        makers.push({ label: titleOf(c), list: makesOf(c) });
  }
  const r0 = place.get(items[0])!;
  makers.forEach((it, j) => {
    const list = it.list;
    nodes.push(
      new CascadeNode({
        key: `${prefix}makes${j}`,
        note: `Leaves behind · ${it.label}\n${list.map((m) => `• ${m}`).join('\n')}`,
        label: `Makes · ${it.label}`,
        x: Math.round(r0.x + sizeOf(items[0]).w + 120),
        y: Math.round(r0.y + j * 190),
        w: 380,
        h: 150,
        scale: 1,
        explain: `${it.label} also makes ${list.join('; ')}. These aren’t on its ports; they appear in the workspace when it runs.`,
      }),
    );
  });
  const wires = links.map(
    (l) =>
      new Wire({
        from: l.from.key,
        fromPort: 'self',
        to: l.to.key,
        toPort: l.port,
        mode: 'part',
      }),
  );
  // what the card does that this board won't run: greyed, skipped pills
  // (with what each makes, as a greyed note) hanging off the card
  const uses = await usesOf(root);
  const ux = r0.x + sizeOf(items[0]).w + 120;
  const uy = r0.y + makers.length * 190;
  uses.forEach((u, j) => {
    const key = `${prefix}uses${j}`;
    const y = Math.round(uy + j * 185);
    nodes.push(
      new CascadeNode({
        key,
        label: u.label,
        note: `${titleOf(root)} ${u.does}.`,
        frame: 'pill',
        skip: true,
        x: Math.round(ux),
        y,
        w: 240,
        h: 110,
        scale: 1,
        explain: `${titleOf(root)} also ${u.does}. Break down shows it so you know; this board doesn’t run it.`,
      }),
    );
    wires.push(
      new Wire({
        from: items[0].key,
        to: key,
        mode: 'intent',
        explain: 'uses',
      }),
    );
    if (u.makes) {
      nodes.push(
        new CascadeNode({
          key: `${key}m`,
          label: `Makes · ${u.label}`,
          note: `When ${titleOf(root)} does this, it makes ${u.makes}.`,
          skip: true,
          x: Math.round(ux + 240 + 100),
          y,
          w: 300,
          h: 110,
          scale: 1,
        }),
      );
      wires.push(
        new Wire({
          from: key,
          to: `${key}m`,
          mode: 'intent',
          explain: 'makes',
        }),
      );
    }
  });
  return {
    nodes,
    wires,
    root,
    picked,
    parts: items[0].parts,
    // of those, how many sit stacked in a list card (a long list is one card
    // on the board until it's spread out), and in how many lists
    grouped: items
      .filter((i) => i.group && !i.meta && i.parent === items[0])
      .reduce((n, i) => n + (i.group?.length ?? 0), 0),
    lists: items.filter((i) => i.group && !i.meta && i.parent === items[0])
      .length,
    makes: makers.length,
    uses: uses.length,
  };
}

// ---- the board ------------------------------------------------------------

type Box = { x: number; y: number; w: number; h: number };
type Gesture =
  | {
      kind: 'move' | 'resize';
      idx: number;
      startX: number;
      startY: number;
      from: Box;
      // a frame carries the cards inside it
      carry?: { idx: number; from: Box }[];
    }
  | {
      kind: 'pan';
      startX: number;
      startY: number;
      fromX: number;
      fromY: number;
      pending?: { el: HTMLElement; pointerId: number };
    }
  // forward: dragging from an output (from/port set); back: dragging from an
  // input towards an output (to/toPort set)
  | {
      kind: 'wire';
      dir: 'forward';
      from: string;
      port: string;
      portKind: PortKind;
      at: { x: number; y: number };
      unplugged?: Wire;
    }
  | {
      kind: 'wire';
      dir: 'back';
      to: string;
      toPort: string;
      portKind: PortKind;
      at: { x: number; y: number };
    };
type LogLine = {
  id: number;
  tag: 'ok' | 'run' | 'fail' | 'held' | 'info';
  text: string;
};

const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));
const newKey = () =>
  `n${Date.now().toString(36)}${Math.floor(Math.random() * 1296).toString(36)}`;

function curve(a: { x: number; y: number }, b: { x: number; y: number }) {
  const dx = Math.max(60, Math.abs(b.x - a.x) / 2);
  return `M${a.x},${a.y} C${a.x + dx},${a.y} ${b.x - dx},${b.y} ${b.x},${b.y}`;
}

// a loop wire runs back under the cards: out, down, back along the floor, up
function loopPath(
  a: { x: number; y: number },
  b: { x: number; y: number },
  floor: number,
) {
  const r = 22;
  const ox = a.x + 46;
  const ix = b.x - 46;
  return `M${a.x},${a.y} H${ox - r} Q${ox},${a.y} ${ox},${a.y + r} V${floor - r} Q${ox},${floor} ${ox - r},${floor} H${ix + r} Q${ix},${floor} ${ix},${floor - r} V${b.y + r} Q${ix},${b.y} ${ix + r},${b.y} H${b.x}`;
}

class CascadeBoard extends Component<typeof CardCascade> implements StageHost {
  @tracked panX = 40;
  @tracked panY = 40;
  @tracked zoom = 1;
  @tracked live: Record<number, Box> = {};
  @tracked selected: number | null = null;
  @tracked settingsOpen: number | null = null;
  @tracked status = '';
  @tracked draftUrl = '';
  @tracked gesture: Gesture | null = null;
  @tracked pointer = { x: 0, y: 0 };
  // where the mouse last was over the board, for paste (not tracked)
  private lastClient: { x: number; y: number; at: number } | null = null;
  @tracked nodeState: Record<string, string> = {};
  @tracked wireState: Record<number, string> = {};
  @tracked log: LogLine[] = [];
  @tracked running = false;
  @tracked logOpen = false;
  @tracked presenting = false;
  private runs = 0;
  private lineId = 0;
  private viewportEl: HTMLElement | null = null;
  private fitted = false;
  private dragged = false;

  // the board's background colour: the saved one, or one another card set
  // on screen (never saved); and the card in the spotlight, if any
  @tracked liveBackground: string | null = null;
  @tracked spotId = '';
  private spotTimer = 0;
  // camera moves ease; a focused card can be clicked again to come back
  @tracked easing = false;
  @tracked focusedIdx: number | null = null;
  private easeTimer = 0;
  private backTimer = 0;
  private focusBefore: { panX: number; panY: number; zoom: number } | null =
    null;
  // this board in the page-wide card registry, so other cards can direct it
  private stage: ActionCard | null = null;
  private offStage: (() => void) | undefined;
  private offEvents: (() => void) | undefined;
  // this board in the list of open boards the agent can Run
  private openEntry: { id: string; entry: OpenBoard } | null = null;

  keepViewport = modifier((el: HTMLElement) => {
    this.viewportEl = el;
    if (!this.fitted) {
      this.fitted = true;
      setTimeout(() => this.viewportEl && this.fit(), 900);
    }
    if (!this.offStage && this.boardId) {
      const stage = (this.stage = stageCard(this));
      // join after this render: other cards update when the registry changes
      queueMicrotask(() => {
        if (this.stage === stage) this.offStage = cardActions.register(stage);
      });
      this.offStage = () => undefined;
      this.offEvents = cardActions.onEvent((e) => {
        // with the board open twice, only the newest view answers
        if (this.stage && cardActions.isLatest(this.stage))
          onStageEvent(this, e).catch(() => undefined);
      });
      const entry: OpenBoard = {
        title: this.boardTitle,
        run: this.runForAgent,
        log: this.logForAgent,
      };
      this.openEntry = { id: this.boardId, entry };
      openBoards.set(this.boardId, entry);
    }
    return () => {
      this.viewportEl = null;
      clearTimeout(this.spotTimer);
      this.offStage?.();
      this.offEvents?.();
      this.offStage = this.offEvents = undefined;
      this.stage = null;
      if (
        this.openEntry &&
        openBoards.get(this.openEntry.id) === this.openEntry.entry
      )
        openBoards.delete(this.openEntry.id);
      this.openEntry = null;
      clearTimeout(this.backTimer);
      clearTimeout(this.easeTimer);
    };
  });

  // ---- the board as a stage (see board-stage.ts) ------------------------------

  get boardId() {
    return String((this.args.model as any)?.id ?? '');
  }
  get boardTitle() {
    return this.args.model?.cardTitle || 'Card Cascade';
  }
  // the cards' names as other cards see them (numbered when two match)
  names = () => {
    const seen: Record<string, number> = {};
    return this.nodes.map((_n, i) => {
      const t = this.titleFor(i);
      seen[t] = (seen[t] ?? 0) + 1;
      return seen[t] > 1 ? `${t} ${seen[t]}` : t;
    });
  };
  idxOf = (name: string) => this.names().indexOf(name);
  idxOfCard = (id: string) =>
    id
      ? this.nodes.findIndex(
          (n) => (n.card as any)?.id === id || (n.file as any)?.id === id,
        )
      : -1;
  cardIdAt = (idx: number) => String((this.nodes[idx]?.card as any)?.id ?? '');
  layout = () => {
    const names = this.names();
    return this.nodes.map((_n, i) => {
      const b = this.boxFor(i);
      return `${names[i]} at ${Math.round(b.x)},${Math.round(b.y)} size ${Math.round(b.w)}x${Math.round(b.h)}`;
    });
  };
  zoomNote = () =>
    `zoom ${Math.round(this.zoom * 100)}%${this.focusedIdx != null ? `, focused on ${this.titleFor(this.focusedIdx)}` : ''}`;
  private ease(ms = 450) {
    this.easing = true;
    clearTimeout(this.easeTimer);
    this.easeTimer = window.setTimeout(() => (this.easing = false), ms + 60);
  }
  private setView(v: { zoom: number; panX: number; panY: number } | null) {
    if (!v) return;
    this.ease();
    this.zoom = v.zoom;
    this.panX = v.panX;
    this.panY = v.panY;
  }
  // zoom onto one card; with seconds, go back to the view from before
  focusNode = (idx: number, seconds = 0) => {
    if (!this.nodes[idx]) throw new Error('no such card on the board');
    if (this.focusedIdx == null)
      this.focusBefore = { panX: this.panX, panY: this.panY, zoom: this.zoom };
    this.setView(frameView(this.viewportEl, [this.boxFor(idx)], 0.86, 1.6));
    this.focusedIdx = idx;
    clearTimeout(this.backTimer);
    if (seconds > 0) {
      const at = { panX: this.panX, panY: this.panY, zoom: this.zoom };
      this.backTimer = window.setTimeout(() => {
        // only if nobody moved the view meanwhile
        if (
          this.panX === at.panX &&
          this.panY === at.panY &&
          this.zoom === at.zoom
        )
          this.unfocus();
      }, seconds * 1000);
    }
  };
  unfocus = () => {
    clearTimeout(this.backTimer);
    if (this.focusBefore) this.setView(this.focusBefore);
    this.focusBefore = null;
    this.focusedIdx = null;
  };
  overview = () => {
    this.focusedIdx = null;
    this.focusBefore = null;
    this.ease(600);
    this.fit();
  };
  openBeside = (idx: number, format = 'isolated') => {
    this.openNode(idx, format);
  };
  moveNode = (idx: number, x: number, y: number) => {
    const n = this.nodes[idx];
    if (!n) return;
    n.x = Math.round(x);
    n.y = Math.round(y);
  };
  resizeNode = (idx: number, w: number, h: number) => {
    const n = this.nodes[idx];
    if (!n) return;
    n.w = Math.round(w);
    n.h = Math.round(h);
  };
  // next to another card, and on top of the others (later nodes draw on top)
  placeBeside = (idx: number, near: number) => {
    const n = this.nodes[idx];
    if (!n || idx === near) return;
    const b = this.boxFor(near);
    n.x = Math.round(b.x + b.w + 40);
    n.y = Math.round(b.y);
    this.args.model.nodes = [...this.nodes.filter((_m, i) => i !== idx), n];
    this.live = {};
  };
  addCardNear = async (cardId: string, near: number) => {
    const b = this.boxFor(near);
    await this.addCard(cardId, { x: b.x + b.w + 60, y: b.y });
    return this.idxOfCard(cardId);
  };
  // a changed card takes the old one's place: same spot, size and wires
  replaceCard = async (at: number, cardId: string) => {
    const card = await (this.args.context as any)?.store?.get?.(cardId);
    const o: any = this.nodes[at];
    if (!o || !(card instanceof CardDef)) return false;
    const node = new CascadeNode({
      key: o.key,
      card,
      label: o.label,
      x: o.x,
      y: o.y,
      w: o.w,
      h: o.h,
      format: o.format,
      scale: o.scale,
      stage: o.stage,
      ports: o.ports,
      explain: o.explain,
      onClick: o.onClick,
      frame: o.frame,
    });
    this.args.model.nodes = this.nodes.map((n, i) => (i === at ? node : n));
    return true;
  };
  removeCards = (ids: Set<string>) => {
    const gone = new Set(
      this.nodes
        .filter((n) => ids.has(String((n.card as any)?.id)))
        .map((n) => n.key),
    );
    if (!gone.size) return;
    this.args.model.wires = this.wires.filter(
      (w) => !gone.has(w.from) && !gone.has(w.to),
    );
    this.args.model.nodes = this.nodes.filter((n) => !gone.has(n.key));
    this.live = {};
    this.selected = null;
    this.settingsOpen = null;
  };

  // a port's words, as the card puts them (see humanize)
  portLabel = (
    key: string | null | undefined,
    port: string | null | undefined,
    side: 'in' | 'out',
  ) => {
    const ports = this.portsFor(this.indexOf(key ?? ''));
    const p = (side === 'in' ? ports.ins : ports.outs).find(
      (q) => q.name === port,
    );
    return p?.label ?? humanize(port ?? '');
  };
  // a node's frame, its spotlight and its on-click
  isBare = (idx: number) => this.nodes[idx]?.frame === 'bare';
  // a small step (a Command): drawn as a pill, as tall as its ports
  isPill = (idx: number) =>
    this.nodes[idx]?.frame === 'pill' ||
    (this.nodes[idx]?.card?.constructor as any)?.cascadeShape === 'pill';

  // what kind of step a node is, as a small tag in its bar: the card can say
  // (static cascadeKind: 'in' | 'out' | 'ai' | 'person' | 'cmd' | 'step'),
  // otherwise it's read from what the card does and where its lines go
  kindFor = (idx: number) => {
    const n = this.nodes[idx];
    if (!n || this.isGroup(idx) || this.isBare(idx)) return null;
    if (this.isPill(idx)) return KINDS.cmd;
    if (this.isEach(idx)) return KINDS.each;
    if (this.isRule(idx)) return KINDS.rule;
    if (this.isNote(idx)) return null;
    const card: any = n.card;
    if (!card) return null;
    const said = card.constructor?.cascadeKind;
    if (said && KINDS[said as keyof typeof KINDS])
      return KINDS[said as keyof typeof KINDS];
    if (typeof card.cascadeWaiting === 'function') return KINDS.person;
    if ('aiModel' in card || 'model' in card || 'models' in card)
      return KINDS.ai;
    if (typeof card.cascadeRun === 'function') return KINDS.step;
    const real = (w: Wire) => w.mode !== 'intent' && w.mode !== 'part';
    if (!this.wires.some((w) => w.to === n.key && real(w))) return KINDS.in;
    if (!this.wires.some((w) => w.from === n.key && real(w))) return KINDS.out;
    return null;
  };
  isSkippedKey = (key: string | undefined) =>
    !!key && !!this.nodes.find((n) => n.key === key)?.skip;
  // a card that draws past its own box (a light's glow) says so with
  // static cascadeSpill = true; it spills only when its frame is bare
  spills = (idx: number) => {
    const c = this.nodes[idx]?.card as any;
    return !!c && this.isBare(idx) && c.constructor?.cascadeSpill === true;
  };
  spotClass = (idx: number) => {
    const id = this.spotId;
    if (!id) return '';
    return (this.nodes[idx]?.card as any)?.id === id ? 'spot-lit' : 'spot-dim';
  };
  clickFor = (idx: number) => {
    const c = this.nodes[idx]?.onClick ?? '';
    return c === 'beside' || c === 'edit' || c === 'focus' ? c : '';
  };
  hasClick = (idx: number) => !!this.clickFor(idx);
  clickNode = (idx: number) => {
    const c = this.clickFor(idx);
    if (c === 'beside') this.openBeside(idx);
    else if (c === 'edit') this.openBeside(idx, 'edit');
    else if (c === 'focus') {
      if (this.focusedIdx === idx) this.unfocus();
      else this.focusNode(idx);
    }
  };
  setOnClick = (idx: number, e: Event) => {
    const n = this.nodes[idx];
    if (n) n.onClick = (e.target as HTMLSelectElement).value;
  };
  setFrame = (idx: number, e: Event) => {
    const n = this.nodes[idx];
    if (n) n.frame = (e.target as HTMLSelectElement).value;
  };
  // the background: a colour picker in the toolbar (saved with the board);
  // another card can change it on screen with the board's background action
  get background() {
    const c = String(
      this.liveBackground ?? this.args.model?.background ?? '',
    ).trim();
    return c && okColour(c) ? c : '';
  }
  get viewportStyle() {
    return this.background
      ? htmlSafe(`--board-bg:${this.background};`)
      : htmlSafe('');
  }
  get backgroundHex() {
    const c = this.background;
    if (/^#[0-9a-f]{6}$/i.test(c)) return c;
    const sb = this.skin?.background ?? '';
    return /^#[0-9a-f]{6}$/i.test(sb) ? sb : '#0d0f12';
  }
  // a light board background: lighter shadows and darker hint text
  get isLightBg() {
    const h = this.backgroundHex.slice(1);
    const [r, g, b] = [0, 2, 4].map((i) => parseInt(h.slice(i, i + 2), 16));
    return 0.2126 * r + 0.7152 * g + 0.0722 * b > 150;
  }
  previewBackground = (e: Event) => {
    this.liveBackground = (e.target as HTMLInputElement).value;
  };
  pickBackground = (e: Event) => {
    this.args.model.background = (e.target as HTMLInputElement).value;
    this.liveBackground = null;
  };
  resetBackground = () => {
    this.args.model.background = undefined as any;
    this.liveBackground = null;
  };
  // board actions (see board-stage.ts): on screen only
  setBackground = (color: string) => {
    const c = String(color ?? '').trim();
    if (c && !okColour(c))
      throw new Error(
        `"${c}" isn't a colour (try a CSS colour like seagreen, gold or #3a7bd5)`,
      );
    this.liveBackground = c || null;
  };
  spotlight = (cardId: string, seconds = 0) => {
    clearTimeout(this.spotTimer);
    this.spotId = cardId;
    if (cardId && seconds > 0)
      this.spotTimer = window.setTimeout(
        () => (this.spotId = ''),
        seconds * 1000,
      );
  };
  // ---- hooks other cards use for a show (all on screen only) -------------------
  // a card up full screen, cards hidden from view, and short lines of text
  // floating over the board (a host's greeting, an audience comment)
  @tracked liveShowIdx: number | null = null;
  @tracked hiddenKeys: string[] = [];
  @tracked sayings: { id: number; from: string; text: string; big: boolean }[] =
    [];
  private sayId = 0;
  isHiddenKey = (key: string | undefined) =>
    !!key && this.hiddenKeys.includes(key);
  isHidden = (idx: number) => this.isHiddenKey(this.nodes[idx]?.key);
  frameCards = (idxs: number[]) => {
    const boxes = idxs.filter((i) => this.nodes[i]).map((i) => this.boxFor(i));
    if (!boxes.length) throw new Error('none of those cards are on the board');
    this.focusedIdx = null;
    this.focusBefore = null;
    this.setView(frameView(this.viewportEl, boxes, 0.9, 1.5));
  };
  hideNode = (idx: number, hidden: boolean) => {
    const key = this.nodes[idx]?.key;
    if (!key) return;
    this.hiddenKeys = hidden
      ? [...new Set([...this.hiddenKeys, key])]
      : this.hiddenKeys.filter((k) => k !== key);
  };
  hiddenNames = () => {
    const names = this.names();
    return this.nodes
      .map((n, i) => (this.isHiddenKey(n.key) ? names[i] : ''))
      .filter(Boolean);
  };
  showFullscreen = (idx: number) => {
    if (!this.nodes[idx]) throw new Error('no such card on the board');
    this.liveShowIdx = idx;
    this.presenting = true;
  };
  endFullscreen = () => this.stopPresenting();
  fullscreenName = () => (this.presenting ? this.titleFor(this.stageIdx) : '');
  sayOver = (text: string, from = '', seconds = 8, big = false) => {
    const t = String(text ?? '')
      .trim()
      .slice(0, 280);
    if (!t) return;
    const id = ++this.sayId;
    this.sayings = [
      ...this.sayings.slice(-3),
      { id, from: String(from ?? '').slice(0, 60), text: t, big: !!big },
    ];
    window.setTimeout(
      () => (this.sayings = this.sayings.filter((x) => x.id !== id)),
      Math.min(30, Math.max(3, seconds)) * 1000,
    );
  };
  backgroundNote = () =>
    this.background ? `background ${this.background}` : 'default background';

  get nodes() {
    return this.args.model?.nodes ?? [];
  }
  get wires() {
    return this.args.model?.wires ?? [];
  }
  private indexOf(key: string | undefined) {
    return this.nodes.findIndex((n) => n.key === key);
  }

  // ---- geometry ----------------------------------------------------------

  boxFor = (idx: number): Box => {
    if (this.live[idx]) return this.live[idx];
    const n = this.nodes[idx];
    if (this.isPill(idx)) {
      const rows = this.showsPorts(idx) ? this.rowsFor(idx).length : 0;
      return {
        x: n?.x ?? 0,
        y: n?.y ?? 0,
        w: Math.max(MIN_W, n?.w ?? 260),
        h: BAR_H + (rows ? PORT_PAD * 2 + rows * PORT_ROW + 1 : 0) + PILL_BODY,
      };
    }
    return {
      x: n?.x ?? 0,
      y: n?.y ?? 0,
      w: Math.max(MIN_W, n?.w ?? 360),
      h: Math.max(MIN_H, n?.h ?? 300),
    };
  };

  // what a node shows: its card, or its file
  subjectOf = (idx: number): CardDef | FileDef | undefined => {
    const n = this.nodes[idx];
    return (n?.card as CardDef | undefined) ?? (n?.file as FileDef | undefined);
  };
  isGroup = (idx: number) => {
    const n = this.nodes[idx];
    return !!n && !n.card && !n.file && (n.cards?.length ?? 0) > 0;
  };
  // a group's one output is the list of its cards
  portsFor = (idx: number): Ports =>
    this.isEach(idx)
      ? {
          ins: [
            {
              name: 'list',
              kind: 'text',
              computed: false,
              label: 'the list (one per line)',
            },
            {
              name: 'cards',
              kind: 'cards',
              computed: false,
              label: 'or these cards',
            },
          ],
          outs: [
            { name: 'item', kind: 'text', computed: true, label: 'this one' },
            { name: 'card', kind: 'card', computed: true, label: 'this card' },
            {
              name: 'number',
              kind: 'number',
              computed: true,
              label: 'which one (1, 2…)',
            },
          ],
        }
      : this.isGroup(idx)
        ? {
            ins: [],
            outs: [
              {
                name: 'self',
                label: 'these cards',
                kind: 'cards',
                computed: true,
                self: true,
              },
            ],
          }
        : portsOf(this.subjectOf(idx));
  groupRows = (idx: number) =>
    (this.nodes[idx]?.cards ?? []).filter(Boolean).map((c: any) => ({
      title: c?.cardTitle || 'Card',
      type: c?.constructor?.displayName ?? '',
    }));

  // the ports a node shows: all of them, or only the wired ones
  shownPorts = (idx: number): Ports => {
    if (!this.showsPorts(idx)) return { ins: [], outs: [] };
    const all = this.portsFor(idx);
    // while a cable is being dragged every port shows, so a free input can
    // be found even on a card that only shows its wired ones
    if (this.nodes[idx]?.ports !== 'wired' || this.gesture?.kind === 'wire')
      return all;
    return {
      ins: all.ins.filter((p) => this.isWired(idx, p.name, 'in')),
      outs: all.outs.filter((p) => this.isWired(idx, p.name, 'out')),
    };
  };

  // port rows: input i on the left and output i on the right share row i
  rowsFor = (idx: number) => {
    const { ins, outs } = this.shownPorts(idx);
    const n = Math.max(ins.length, outs.length);
    return Array.from({ length: n }, (_v, i) => ({
      input: ins[i],
      output: outs[i],
    }));
  };

  private portPoint(
    key: string | undefined,
    port: string | undefined,
    side: 'in' | 'out',
  ) {
    const idx = this.indexOf(key);
    if (idx < 0) return null;
    const { ins, outs } = this.shownPorts(idx);
    const j = (side === 'in' ? ins : outs).findIndex((p) => p.name === port);
    if (j < 0) return null;
    const b = this.boxFor(idx);
    return {
      x: side === 'in' ? b.x : b.x + b.w,
      y: b.y + BAR_H + PORT_PAD + j * PORT_ROW + PORT_ROW / 2,
    };
  }

  private kindAt(
    key: string | undefined,
    port: string | undefined,
    side: 'in' | 'out',
  ) {
    const idx = this.indexOf(key);
    if (idx < 0) return undefined;
    const { ins, outs } = this.portsFor(idx);
    return (side === 'in' ? ins : outs).find((p) => p.name === port)?.kind;
  }

  get wirePaths() {
    const out: {
      i: number;
      loop: boolean;
      d: string;
      cls: string;
      mid: ReturnType<typeof htmlSafe>;
      title: string;
    }[] = [];
    this.wires.forEach((w, i) => {
      if (this.isHiddenKey(w.from) || this.isHiddenKey(w.to)) return;
      const a = this.portPoint(w.from, w.fromPort, 'out');
      const b = this.portPoint(w.to, w.toPort, 'in');
      if (!a || !b) return;
      const kind = this.kindAt(w.from, w.fromPort, 'out') ?? 'text';
      const loop = w.mode === 'loop';
      const role =
        w.mode === 'part'
          ? 'part'
          : loop
            ? 'loop'
            : this.isGoods(i)
              ? 'goods'
              : '';
      out.push({
        i,
        loop,
        d: loop
          ? loopPath(a, b, this.loopFloor(w.from, w.to))
          : this.isRoadShape
            ? roadPath(a, b)
            : curve(a, b),
        cls: `k-${kind} ${role} ${this.wireState[i] ?? ''} ${this.isSkippedKey(w.from) || this.isSkippedKey(w.to) ? 'skipped' : ''}`,
        mid: htmlSafe(`left:${(a.x + b.x) / 2}px;top:${(a.y + b.y) / 2}px;`),
        title: `${this.titleOfKey(w.from)} · ${w.fromPort} → ${this.titleOfKey(w.to)} · ${w.toPort}`,
      });
    });
    return out;
  }

  get wiring() {
    return this.gesture?.kind === 'wire';
  }
  // ---- simple view: cards, arrows and notes -------------------------------------
  // An arrow stands for every wire between two cards (a bundle). Its label is
  // the note written on it (an 'intent' wire) or a summary of its wires. Click
  // an arrow to open it: those two cards show their ports until it's closed.

  @tracked openBundle: string | null = null;
  @tracked editingArrow: string | null = null;
  @tracked chatOpen = true;
  @tracked draftChat = '';
  @tracked lit: string[] = [];

  // ---- reading a busy board ---------------------------------------------------
  // Arrow labels show for the card under the pointer (or the selected one),
  // or all of them with Labels on. During a run the camera follows the card
  // that's working; move the view yourself and it stops, and a small monitor
  // keeps showing that card while you look elsewhere.
  @tracked hoverKey: string | null = null;
  @tracked showLabels = false;
  @tracked follow = true;
  @tracked followPaused = false;
  @tracked pipKey: string | null = null;
  @tracked pipClosed = false;
  hoverNode = (key: string) => {
    this.hoverKey = key;
  };
  unhoverNode = (key: string) => {
    if (this.hoverKey === key) this.hoverKey = null;
  };
  get selectedKey() {
    return this.selected != null
      ? (this.nodes[this.selected]?.key ?? null)
      : null;
  }
  chipShown = (b: {
    from?: string;
    to?: string;
    status?: string;
    open?: boolean;
    editing?: boolean;
  }) => {
    if (this.showLabels || b.open || b.editing) return true;
    if (b.status === 'intent' || b.status === 'broken') return true;
    const k = [this.hoverKey, this.selectedKey];
    return k.some((x) => x != null && (b.from === x || b.to === x));
  };
  toggleLabels = () => {
    this.showLabels = !this.showLabels;
  };
  toggleFollow = () => {
    this.follow = !this.follow;
    this.followPaused = false;
    if (!this.follow) this.pipClosed = false;
    if (this.follow && this.running && this.pipKey)
      this.followNode(this.pipKey);
  };
  private pauseFollow() {
    if (this.running && this.follow) this.followPaused = true;
  }
  private followNode(key: string) {
    const idx = this.indexOf(key);
    const el = this.viewportEl;
    if (idx < 0 || !el) return;
    const b = this.boxFor(idx);
    // keep the zoom, unless the card wouldn't fit in view
    const fitZ = Math.min(
      el.clientWidth / (b.w + 80),
      el.clientHeight / (b.h + 80),
    );
    const z = Math.max(0.25, Math.min(this.zoom, fitZ));
    this.ease(600);
    this.zoom = z;
    this.panX = Math.round(el.clientWidth / 2 - (b.x + b.w / 2) * z);
    this.panY = Math.round(el.clientHeight / 2 - (b.y + b.h / 2) * z);
  }
  // the monitor, closed: a small tab in its place brings it back
  get pipTabShown() {
    return (
      this.pipKey != null &&
      this.pipClosed &&
      (!this.follow || this.followPaused) &&
      this.indexOf(this.pipKey) >= 0
    );
  }
  openPip = () => {
    this.pipClosed = false;
  };
  get pipShown() {
    return (
      this.pipKey != null &&
      !this.pipClosed &&
      (!this.follow || this.followPaused) &&
      this.indexOf(this.pipKey) >= 0
    );
  }
  get pipIdx() {
    return this.indexOf(this.pipKey ?? undefined);
  }
  get pipState() {
    return this.pipKey ? (this.nodeState[this.pipKey] ?? '') : '';
  }
  get pipStyle() {
    const b = this.boxFor(this.pipIdx);
    const k = Math.min(1, 320 / Math.max(1, b.w));
    return htmlSafe(
      `width:${b.w}px;height:${b.h}px;transform:scale(${k});--pip-h:${Math.round(b.h * k)}px;`,
    );
  }
  get pipBoxStyle() {
    const b = this.boxFor(this.pipIdx);
    const k = Math.min(1, 320 / Math.max(1, b.w));
    return htmlSafe(`height:${Math.min(300, Math.round(b.h * k))}px;`);
  }
  goToPip = () => {
    if (!this.pipKey) return;
    this.followPaused = false;
    this.follow = true;
    this.followNode(this.pipKey);
  };
  closePip = () => {
    this.pipClosed = true;
  };

  // ---- print: the whole board on one page, every arrow label showing ---------
  printBoard = () => {
    const board = this.viewportEl?.querySelector(
      '.board',
    ) as HTMLElement | null;
    const bs = this.nodes.map((_n, i) => this.boxFor(i));
    if (!board || !bs.length) return;
    const pad = 60;
    const x0 = Math.min(...bs.map((b) => b.x)) - pad;
    const y0 = Math.min(...bs.map((b) => b.y)) - pad;
    const W = Math.max(...bs.map((b) => b.x + b.w)) + pad - x0;
    const H = Math.max(...bs.map((b) => b.y + b.h)) + pad - y0;
    const win = window.open('', '_blank');
    if (!win) {
      this.status =
        'The browser blocked the print window: allow pop-ups for this page, then press Print again.';
      return;
    }
    // the board, inside bare copies of the elements around it, so the
    // board's styles still match
    let inner = board.cloneNode(true) as HTMLElement;
    inner.style.transform = `translate(${-x0}px, ${-y0}px)`;
    inner
      .querySelectorAll('.arrow-chip')
      .forEach((c) => c.classList.add('shown'));
    // canvases don't copy: put a picture of each in its place
    const from = board.querySelectorAll('canvas');
    inner.querySelectorAll('canvas').forEach((c, i) => {
      try {
        const img = document.createElement('img');
        img.src = (from[i] as HTMLCanvasElement).toDataURL();
        img.style.cssText = c.style.cssText;
        img.width = c.width;
        img.height = c.height;
        c.replaceWith(img);
      } catch {
        /* a canvas that can't be read stays blank */
      }
    });
    let at: HTMLElement | null = board.parentElement;
    while (at) {
      const shell = at.cloneNode(false) as HTMLElement;
      if (at.classList.contains('viewport')) {
        shell.style.cssText += `;position:relative;width:${W}px;height:${H}px;overflow:hidden;flex:none;`;
      }
      shell.appendChild(inner);
      inner = shell;
      if (at.classList.contains('cascade')) break;
      at = at.parentElement;
    }
    inner.style.cssText += ';height:auto;width:auto;display:block;';
    const portrait = H > W;
    const pw = portrait ? 718 : 1047;
    const ph = portrait ? 1047 : 718;
    const k = Math.min(1, pw / W, ph / H);
    const styles = [
      ...document.querySelectorAll('style, link[rel="stylesheet"]'),
    ]
      .map((n) => n.outerHTML)
      .join('\n');
    const title = String(this.args.model?.name || 'Board').replace(/[<&]/g, '');
    win.document.write(
      `<!doctype html><html><head><meta charset="utf-8"><base href="${location.href.replace(/"/g, '')}"><title>${title}</title>${styles}` +
        `<style>@page{size:${portrait ? 'portrait' : 'landscape'};margin:10mm}html,body{margin:0;background:#fff;height:auto;overflow:visible}` +
        `.print-fit{width:${W}px;height:${H}px;transform:scale(${k});transform-origin:0 0;-webkit-print-color-adjust:exact;print-color-adjust:exact}` +
        `.print-head{font:600 14px system-ui,sans-serif;margin:0 0 8px}</style></head>` +
        `<body><p class="print-head">${title}</p><div class="print-fit"></div></body></html>`,
    );
    win.document.close();
    win.document
      .querySelector('.print-fit')
      ?.appendChild(win.document.importNode(inner, true));
    const go = () => {
      win.focus();
      win.print();
    };
    // give pictures and styles a moment to arrive
    win.setTimeout(go, 900);
  };

  get isSimple() {
    return this.args.model?.view !== 'advanced';
  }
  get isSketch() {
    return Boolean(this.args.model?.sketch);
  }
  toggleSketch = () => {
    this.args.model.sketch = !this.args.model.sketch;
  };
  toggleView = () => {
    this.args.model.view = this.isSimple ? 'advanced' : 'simple';
    this.openBundle = null;
  };
  showsPorts = (idx: number) => {
    if (!this.isSimple) return true;
    const key = this.nodes[idx]?.key ?? '';
    return !!this.openBundle && this.openBundle.split('>').includes(key);
  };
  // the arrow handle: simple view, on a card whose ports aren't showing
  handleFor = (idx: number) =>
    this.isSimple && !this.showsPorts(idx) && !this.isNote(idx);
  isLit = (id: string | undefined) => !!id && this.lit.includes(id);

  private nodeEdge(key: string | undefined, side: 'in' | 'out') {
    const idx = this.indexOf(key);
    if (idx < 0) return null;
    const b = this.boxFor(idx);
    // a frame hands things to the cards inside it: its arrows start inside,
    // beside its list
    if (this.isEach(idx) && side === 'out')
      return { x: b.x + 240, y: b.y + BAR_H + 40 };
    return {
      x: side === 'out' ? b.x + b.w : b.x,
      y: b.y + Math.min(b.h / 2, 120),
    };
  }

  get bundles() {
    const map = new Map<
      string,
      {
        id: string;
        from: string;
        to: string;
        wires: number[];
        intent: number | null;
      }
    >();
    this.wires.forEach((w, i) => {
      if (this.isHiddenKey(w.from) || this.isHiddenKey(w.to)) return;
      const id = `${w.from}>${w.to}`;
      const b = map.get(id) ?? {
        id,
        from: w.from ?? '',
        to: w.to ?? '',
        wires: [],
        intent: null,
      };
      if (w.mode === 'intent') b.intent = i;
      else b.wires.push(i);
      map.set(id, b);
    });
    const out = [];
    for (const b of map.values()) {
      const a = this.nodeEdge(b.from, 'out');
      const z = this.nodeEdge(b.to, 'in');
      if (!a || !z) continue;
      const ws = b.wires.map((i) => this.wires[i]);
      const broken = b.wires.some((i) => {
        const w = this.wires[i];
        return (
          !this.kindAt(w.from, w.fromPort, 'out') ||
          !this.portsFor(this.indexOf(w.to)).ins.some(
            (p) => p.name === w.toPort,
          )
        );
      });
      // an arrow to a skipped card (Break down's greyed branches) is there to
      // show, not to be wired
      const shownOnly = this.isSkippedKey(b.from) || this.isSkippedKey(b.to);
      const isThen = b.intent !== null && Boolean(this.wires[b.intent]?.then);
      const status = !b.wires.length
        ? shownOnly
          ? 'shown'
          : isThen
            ? 'then'
            : 'intent'
        : broken
          ? 'broken'
          : 'wired';
      const note =
        b.intent !== null ? (this.wires[b.intent]?.explain ?? '').trim() : '';
      const summary = ws.some((w) => w.mode === 'part')
        ? `part of “${[...new Set(ws.map((w) => fieldLabel(w.toPort ?? '')))].join('”, “')}”`
        : b.wires.some((i) => this.isGoods(i))
          ? 'goods'
          : ws
              .map((w) => {
                const a = this.portLabel(w.from, w.fromPort, 'out');
                const z = this.portLabel(w.to, w.toPort, 'in');
                return a === z ? a : `${a} into ${z}`;
              })
              .join(', ');
      const states = b.wires.map((i) => this.wireState[i] ?? '');
      const run = states.includes('flow')
        ? 'flow'
        : states.includes('pulse')
          ? 'pulse'
          : states.includes('failed')
            ? 'failed'
            : states.length && states.every((x) => x === 'done')
              ? 'done'
              : '';
      const goods = b.wires.some((i) => this.isGoods(i));
      const isPart = ws.length > 0 && ws.every((w) => w.mode === 'part');
      const isLoop = ws.length > 0 && ws.every((w) => w.mode === 'loop');
      out.push({
        ...b,
        // a part arrow says nothing new on every arrow, so it has no chip
        // unless it has a note; a loop has its own chip
        chip:
          status !== 'shown' &&
          !isLoop &&
          (!isPart || !!note || this.openBundle === b.id),
        d: isLoop
          ? loopPath(a, z, this.loopFloor(b.from, b.to))
          : this.isRoadShape
            ? roadPath(a, z)
            : curve(a, z),
        status,
        label:
          note ||
          (status === 'intent'
            ? 'needs wiring'
            : status === 'then'
              ? 'then'
              : summary),
        isThen,
        hasNote: !!note,
        cls: `${status} ${run} ${goods ? 'goods' : ''} ${isLoop ? 'loop' : ''} ${this.isLit(b.id) ? 'lit' : ''} ${this.isSkippedKey(b.from) || this.isSkippedKey(b.to) ? 'skipped' : ''}`,
        mid: htmlSafe(`left:${(a.x + z.x) / 2}px;top:${(a.y + z.y) / 2}px;`),
        open: this.openBundle === b.id,
        editing: this.editingArrow === b.id,
      });
    }
    return out;
  }
  get intentCount() {
    return this.bundles.filter((b) => b.status === 'intent').length;
  }

  // ---- loops ------------------------------------------------------------------
  // A wire that goes back to an earlier card is a loop. Run carries its value
  // back and repeats every card after that one, round after round.

  @tracked loopRound: Record<number, number> = {};

  // how far down a loop runs: below every card it passes under
  private loopFloor(from: string | undefined, to: string | undefined) {
    const a = this.boxFor(this.indexOf(from));
    const b = this.boxFor(this.indexOf(to));
    const left = Math.min(a.x, b.x) - 60;
    const right = Math.max(a.x + a.w, b.x + b.w) + 60;
    let bottom = Math.max(a.y + a.h, b.y + b.h);
    this.nodes.forEach((_n, idx) => {
      const c = this.boxFor(idx);
      if (c.x < right && c.x + c.w > left && c.y < bottom + 200)
        bottom = Math.max(bottom, c.y + c.h);
    });
    return bottom + 56;
  }

  // the cards a wire from `to` would eventually feed, along ordinary wires
  private reaches(start: string, target: string) {
    const seen = new Set<string>([start]);
    const todo = [start];
    while (todo.length) {
      const k = todo.pop()!;
      if (k === target) return true;
      for (const w of this.wires) {
        if (w.mode === 'loop' || w.from !== k || !w.to || seen.has(w.to))
          continue;
        seen.add(w.to);
        todo.push(w.to);
      }
    }
    return false;
  }
  private downstream(start: string, order: string[]) {
    return order.filter((k) => k === start || this.reaches(start, k));
  }

  // the flags a loop can stop on: the from-card's yes/no outputs
  private flagsOf(key: string | undefined) {
    return this.portsFor(this.indexOf(key)).outs.filter(
      (p) => p.kind === 'flag',
    );
  }

  get loopChips() {
    const out = [];
    for (const [i, w] of this.wires.entries()) {
      if (w.mode !== 'loop') continue;
      const a =
        this.isSimple && !this.showsPorts(this.indexOf(w.from))
          ? this.nodeEdge(w.from, 'out')
          : this.portPoint(w.from, w.fromPort, 'out');
      const b =
        this.isSimple && !this.showsPorts(this.indexOf(w.to))
          ? this.nodeEdge(w.to, 'in')
          : this.portPoint(w.to, w.toPort, 'in');
      if (!a || !b) continue;
      const rounds = this.roundsOf(w);
      const round = this.loopRound[i];
      const until = w.until ?? '';
      out.push({
        i,
        rounds,
        until,
        flags: this.flagsOf(w.from).map((p) => ({
          name: p.name,
          label: fieldLabel(p.name),
        })),
        active: !!round,
        label: round
          ? `Round ${round} of ${rounds}`
          : `${fieldLabel(w.fromPort ?? '')} goes back to ${this.titleOfKey(w.to)}`,
        mid: htmlSafe(
          `left:${(a.x + 46 + b.x - 46) / 2}px;top:${this.loopFloor(w.from, w.to)}px;`,
        ),
      });
    }
    return out;
  }
  private roundsOf(w: Wire) {
    return Math.max(1, Math.min(12, Math.round(Number(w.rounds) || 3)));
  }
  setLoopRounds = (i: number, ev: Event) => {
    const w = this.wires[i];
    if (!w) return;
    w.rounds = Math.max(
      1,
      Math.min(
        12,
        Math.round(Number((ev.target as HTMLInputElement).value) || 3),
      ),
    );
    // a change inside a wire isn't noticed on its own: hand back a new list so it saves
    this.args.model.wires = [...this.wires];
  };
  setLoopUntil = (i: number, ev: Event) => {
    const w = this.wires[i];
    if (!w) return;
    w.until = (ev.target as HTMLSelectElement).value;
    this.args.model.wires = [...this.wires];
  };
  // what a loop's from-card says about a round (its cascadeSummary, or its
  // stop flag)
  private roundNote(w: Wire) {
    const src = this.subjectOf(this.indexOf(w.from)) as any;
    const said =
      typeof src?.cascadeSummary === 'function' ? src.cascadeSummary() : '';
    if (said) return String(said);
    return w.until
      ? `${fieldLabel(w.until)}: ${src?.[w.until] ? 'yes' : 'no'}`
      : '';
  }

  openArrow = (id: string) => {
    this.openBundle = this.openBundle === id ? null : id;
  };
  editArrow = (id: string) => {
    this.editingArrow = id;
  };
  focusInput = modifier((el: HTMLInputElement) => {
    el.focus();
    el.select();
  });
  // an arrow that only means "then": its intent wire says so
  toggleThen = (id: string) => {
    const [from, to] = id.split('>');
    const intent = this.wires.find(
      (w) => w.from === from && w.to === to && w.mode === 'intent',
    );
    if (intent) intent.then = !intent.then;
    else
      this.wires.push(
        new Wire({ from, to, mode: 'intent', explain: '', then: true }),
      );
    this.args.model.wires = [...this.wires];
  };
  // the note on an arrow lives on its intent wire (made when first needed)
  saveArrowNote = (id: string, ev: Event) => {
    const text = (ev.target as HTMLInputElement).value.trim();
    this.editingArrow = null;
    const [from, to] = id.split('>');
    const intent = this.wires.find(
      (w) => w.from === from && w.to === to && w.mode === 'intent',
    );
    if (intent) {
      intent.explain = text;
      this.args.model.wires = [...this.wires];
    } else if (text)
      this.args.model.wires = [
        ...this.wires,
        new Wire({ from, to, mode: 'intent', explain: text }),
      ];
    if (text)
      this.logActivity(
        'you',
        `On the arrow ${this.titleOfKey(from)} → ${this.titleOfKey(to)}: “${text}”`,
        id,
      );
  };
  arrowKey = (_id: string, ev: Event) => {
    const e = ev as KeyboardEvent;
    if (e.key === 'Enter') (e.target as HTMLInputElement).blur();
    if (e.key === 'Escape') this.editingArrow = null;
  };
  removeArrow = (id: string) => {
    const [from, to] = id.split('>');
    const gone = this.wires.filter((w) => w.from === from && w.to === to);
    this.args.model.wires = this.wires.filter(
      (w) => !(w.from === from && w.to === to),
    );
    this.wireState = {};
    this.clearDelivered(gone);
    if (this.openBundle === id) this.openBundle = null;
  };

  // simple view: drag from a card's handle to another card
  startLink = (idx: number, ev: Event) => {
    const e = ev as PointerEvent;
    if (e.button !== 0) return;
    e.stopPropagation();
    e.preventDefault();
    const key = this.nodes[idx]?.key;
    if (!key) return;
    this.pointer = this.toBoard(e.clientX, e.clientY);
    this.gesture = {
      kind: 'wire',
      dir: 'forward',
      from: key,
      port: '*',
      portKind: 'card',
      at: { x: e.clientX, y: e.clientY },
    };
  };

  // an arrow drawn between two cards: wire what clearly matches (same field
  // name and a kind that fits, goods to goods, or the card into the only card
  // input); if nothing does, it stays an intent arrow for the agent
  private linkCards(from: string, to: string) {
    if (from === to) return;
    const id = `${from}>${to}`;
    const src = this.subjectOf(this.indexOf(from));
    const dst = this.subjectOf(this.indexOf(to));
    const outs = this.portsFor(this.indexOf(from)).outs;
    const ins = this.portsFor(this.indexOf(to)).ins.filter(
      (p) => !p.nested && !p.self && !p.virtual,
    );
    const taken = (p: Port) =>
      this.wires.some((w) => w.to === to && w.toPort === p.name);
    const made: [string, string][] = [];
    for (const inp of ins) {
      if (taken(inp)) continue;
      const out = outs.find(
        (o) => o.name === inp.name && !o.self && this.fits(o.kind, inp.kind),
      );
      if (out) made.push([out.name, inp.name]);
    }
    if (!made.length) {
      const gOut = [...goodsOf(src)].find((n) =>
        outs.some((o) => o.name === n),
      );
      const gIn = [...goodsOf(dst)].find((n) => ins.some((i) => i.name === n));
      if (gOut && gIn) made.push([gOut, gIn]);
    }
    if (!made.length) {
      const cardIns = ins.filter(
        (p) => (p.kind === 'card' || p.kind === 'cards') && !taken(p),
      );
      if (src instanceof CardDef && cardIns.length === 1)
        made.push(['self', cardIns[0].name]);
    }
    if (!made.length) {
      // a picture into the one image input that takes a picture (a reference,
      // a photo, a source…) when a card has more than one
      const pic = outs.find((o) => o.kind === 'image');
      const imgIns = ins.filter((p) => p.kind === 'image' && !taken(p));
      const target =
        imgIns.length === 1
          ? imgIns[0]
          : imgIns.find((p) => /ref|photo|source|input/i.test(p.name));
      if (pic && target) made.push([pic.name, target.name]);
    }
    if (made.length) {
      for (const [a, b] of made) this.connect(from, a, to, b);
      this.logActivity(
        'board',
        `Wired ${this.titleOfKey(from)} → ${this.titleOfKey(to)}: ${made.map(([a, b]) => (a === b ? a : `${a === 'self' ? 'the card' : a} → ${b}`)).join(', ')}.`,
        id,
      );
      this.status = '';
    } else {
      if (
        !this.wires.some(
          (w) => w.from === from && w.to === to && w.mode === 'intent',
        )
      ) {
        this.args.model.wires = [
          ...this.wires,
          new Wire({ from, to, mode: 'intent', explain: '' }),
        ];
      }
      this.editingArrow = id;
      this.logActivity(
        'board',
        `${this.titleOfKey(from)} → ${this.titleOfKey(to)}: nothing matched by name, so this arrow needs wiring. Say what it’s for, then ask the agent.`,
        id,
      );
    }
  }

  // ---- the conversation beside the board ---------------------------------------

  get entries() {
    return (this.args.model?.activity ?? []).map((e, i) => ({
      i,
      who: e.who || 'board',
      text: e.text ?? '',
      touches: (e.touches ?? '')
        .split(',')
        .map((t) => t.trim())
        .filter(Boolean),
    }));
  }
  logActivity(who: string, text: string, touches = '') {
    const entry = new CascadeEntry({
      who,
      text,
      touches,
      at: new Date(),
    });
    this.args.model.activity = [
      ...(this.args.model?.activity ?? []),
      entry,
    ].slice(-60);
  }
  lightUp = (touches: string[]) => {
    this.lit = touches;
  };
  lightOff = () => {
    this.lit = [];
  };
  toggleChat = () => {
    this.chatOpen = !this.chatOpen;
  };
  updateChat = (e: Event) => {
    this.draftChat = (e.target as HTMLTextAreaElement).value;
  };
  chatKey = (ev: Event) => {
    const e = ev as KeyboardEvent;
    if (e.key === 'Enter' && !e.shiftKey) {
      e.preventDefault();
      this.sendChat();
    }
  };
  sendChat = () => {
    const text = this.draftChat.trim();
    if (!text) return;
    this.draftChat = '';
    this.logActivity('you', text);
    this.askAgent(text);
  };
  askToWire = () => {
    const list = this.bundles
      .filter((b) => b.status === 'intent')
      .map(
        (b) =>
          `- ${this.titleOfKey(b.from)} → ${this.titleOfKey(b.to)} (arrow ${b.id})${b.hasNote ? `: “${b.label}”` : ''}`,
      )
      .join('\n');
    this.askAgent(`Please wire the arrows on this board that need wiring:
${list}`);
  };
  // The board's chat with the agent lives in the AI assistant. Each board
  // keeps one chat per person (remembered in this browser, since a chat
  // belongs to whoever started it), so the agent remembers what was said.
  private get roomKey() {
    return `card-cascade:room:${this.args.model?.id ?? ''}`;
  }
  private get savedRoom(): string | null {
    try {
      return window.localStorage.getItem(this.roomKey);
    } catch {
      return null;
    }
  }
  @tracked roomSeen = 0;
  private rememberRoom(roomId: string) {
    this.roomSeen++;
    try {
      window.localStorage.setItem(this.roomKey, roomId);
    } catch {
      // private browsing: the next message starts a new chat
    }
  }
  get hasRoom() {
    return this.roomSeen >= 0 && Boolean(this.savedRoom);
  }
  // opens the board's chat without sending anything
  openConversation = () => this.askAgent('');
  // sends to the board's chat (starting one the first time), with this board
  // attached and the card-cascade skill loaded
  askAgent = async (text: string) => {
    const ctx = (this.args.context as any)?.commandContext;
    const id = this.args.model?.id;
    if (!ctx || !id) {
      this.status =
        'This view can’t reach the assistant. Open the board from its workspace.';
      return;
    }
    try {
      // @ts-expect-error import.meta is supported by the Boxel host
      const skill = new URL('./skills/card-cascade/SKILL.md', import.meta.url)
        .href;
      const realm = (this.args.model as any)?.[realmURL] as URL | undefined;
      const skills = [skill];
      if (realm) {
        const index = new URL('/skills/index.md', realm.origin).href;
        try {
          const r = await fetch(index, { method: 'HEAD' });
          if (r.ok) skills.unshift(index);
        } catch {
          // no skills index on this server
        }
      }
      const prompt = text.trim()
        ? `${text}

(Board: ${id}. When you change the board, add an entry to its “activity” saying what you did, with “touches” listing the node keys and arrows (from>to) you changed.)`
        : '';
      const send = (roomId: string) =>
        new UseAiAssistantTool(ctx).execute({
          roomId,
          roomName: `Card Cascade: ${this.args.model?.name || 'board'}`,
          openRoom: true,
          attachedCardIds: [id],
          skillCardIds: skills,
          prompt,
        } as any);
      const known = this.savedRoom;
      let result: any;
      try {
        result = await send(known ?? 'new');
      } catch (e) {
        // the remembered chat is gone (left or deleted): start a new one
        if (!known) throw e;
        result = await send('new');
      }
      if (result?.roomId) this.rememberRoom(String(result.roomId));
    } catch (e: any) {
      this.status = `Couldn’t open the assistant: ${e?.message ?? e}`;
    }
  };

  // ---- groups: spread a stack of parts out into cards ---------------------------

  spreadGroup = (idx: number) => {
    const g = this.nodes[idx];
    const cards = (g?.cards ?? []).filter(Boolean) as CardDef[];
    if (!g || !cards.length) return;
    const out = this.wires.filter((w) => w.from === g.key);
    const made = cards.map(
      (card, i) =>
        new CascadeNode({
          key: newKey() + i,
          card,
          label: card.cardTitle,
          x: (g.x ?? 0) - Math.floor(i / COLUMN_MAX) * 320,
          y: (g.y ?? 0) + (i % COLUMN_MAX) * 250,
          w: 280,
          h: 218,
          format: 'fitted',
          scale: 0.8,
          ports: 'wired',
        }),
    );
    const wires = made.flatMap((n) =>
      out.map(
        (w) =>
          new Wire({
            from: n.key,
            fromPort: 'self',
            to: w.to,
            toPort: w.toPort,
            mode: w.mode,
            explain: '',
          }),
      ),
    );
    this.args.model.wires = [
      ...this.wires.filter((w) => w.from !== g.key),
      ...wires,
    ];
    this.args.model.nodes = [
      ...this.nodes.filter((_n, i) => i !== idx),
      ...made,
    ];
    this.wireState = {};
    this.live = {};
    this.logActivity(
      'board',
      `Spread out ${g.label}: ${made.length} cards.`,
      made.map((n) => n.key).join(','),
    );
  };

  // ---- wire skins ---------------------------------------------------------------
  // Cables are the board's own look; any other look is a skin: the built-in
  // road, or a Wire Skin card linked as the board's skin
  get skin(): Skin | null {
    const linked = skinOf((this.args.model as any)?.skin);
    if (linked) return linked;
    return this.args.model?.wireStyle === 'road' ? ROAD_SKIN : null;
  }
  // any skin is drawn the road way: a base stroke with a line on top
  get isRoads() {
    return !!this.skin;
  }
  get isRoadShape() {
    return this.skin?.shape === 'road';
  }
  get skinVars() {
    return htmlSafe(this.skin ? skinStyle(this.skin) : '');
  }
  get skinValue() {
    const linked = (this.args.model as any)?.skin?.id;
    if (linked) return linked;
    return this.args.model?.wireStyle === 'road' ? 'road' : 'cable';
  }
  // the Wire Skin cards in this workspace, found when the menu is opened
  @tracked skinCards: WireSkin[] = [];
  private skinsLoaded = false;
  get skinChoices() {
    const linked = (this.args.model as any)?.skin as WireSkin | undefined;
    const list = [...this.skinCards];
    if (linked?.id && !list.some((c) => c.id === linked.id))
      list.unshift(linked);
    return list.map((c) => ({ id: c.id, label: c.cardTitle || 'Wire skin' }));
  }
  loadSkins = async () => {
    if (this.skinsLoaded) return;
    this.skinsLoaded = true;
    try {
      const ctx = (this.args.context as any)?.commandContext;
      if (!ctx) return;
      const type = {
        // @ts-expect-error import.meta is supported by the Boxel host
        module: new URL('./wire-skin', import.meta.url).href,
        name: 'WireSkin',
      };
      const result: any = await new SearchCardsByTypeAndTitleCommand(
        ctx,
      ).execute({ type } as any);
      this.skinCards = ((result?.instances ?? []) as any[]).filter(
        (c) => c instanceof WireSkin,
      );
    } catch {
      this.skinsLoaded = false;
    }
  };
  pickSkin = async (e: Event) => {
    const el = e.target as HTMLSelectElement;
    const v = el.value;
    const model = this.args.model as any;
    if (v === 'cable' || v === 'road') {
      model.skin = null;
      model.wireStyle = v === 'road' ? 'road' : '';
      return;
    }
    if (v === 'new') {
      el.value = this.skinValue;
      await this.newSkin();
      return;
    }
    const card =
      this.skinCards.find((c) => c.id === v) ??
      (model.skin?.id === v ? model.skin : undefined);
    if (card) {
      model.skin = card;
      model.wireStyle = '';
    }
  };
  // a new Wire Skin, starting from the current look, opened to edit
  newSkin = async () => {
    const ctx = (this.args.context as any)?.commandContext;
    const realm = (this.args.model as any)?.[realmURL]?.href;
    if (!ctx || !realm) {
      this.status = 'Open the board in its workspace to make a skin.';
      return;
    }
    const from = this.skin ?? ROAD_SKIN;
    const card = new WireSkin({
      name: `${this.args.model?.name || 'Board'} skin`,
      shape: from.shape,
      baseColor: from.base,
      baseWidth: from.baseWidth,
      lineColor: from.line,
      lineWidth: from.lineWidth,
      dash: from.dash,
      background: from.background,
      vehicle: from.vehicle,
      flipVehicle: from.flipVehicle,
    } as any);
    try {
      await new SaveCardCommand(ctx).execute({ card, realm } as any);
      const model = this.args.model as any;
      model.skin = card;
      model.wireStyle = '';
      this.skinCards = [...this.skinCards, card];
      const viewCard = (this.args.context as any)?.actions?.viewCard;
      if (typeof viewCard === 'function') viewCard(card, 'edit');
    } catch (err: any) {
      this.status = `Couldn’t make a skin: ${err?.message ?? err}`;
    }
  };
  // does this wire move goods (both ends are goods ports)?
  isGoods = (i: number) => {
    const w = this.wires[i];
    if (!w) return false;
    return (
      goodsOf(this.subjectOf(this.indexOf(w.from))).has(w.fromPort ?? '') &&
      goodsOf(this.subjectOf(this.indexOf(w.to))).has(w.toPort ?? '')
    );
  };
  get hasGoods() {
    return this.wires.some((_w, i) => this.isGoods(i));
  }

  get draftPath() {
    const g = this.gesture;
    if (g?.kind !== 'wire') return null;
    if (g.dir === 'back') {
      const b = this.portPoint(g.to, g.toPort, 'in');
      return b ? { d: curve(this.pointer, b), cls: `k-${g.portKind}` } : null;
    }
    const a =
      g.port === '*'
        ? this.nodeEdge(g.from, 'out')
        : this.portPoint(g.from, g.port, 'out');
    return a ? { d: curve(a, this.pointer), cls: `k-${g.portKind}` } : null;
  }

  nodeStyle = (idx: number) => {
    const b = this.boxFor(idx);
    const s = this.nodes[idx]?.scale || 1;
    return htmlSafe(
      `left:${b.x}px;top:${b.y}px;width:${b.w}px;height:${b.h}px;--node-scale:${s};`,
    );
  };

  get boardStyle() {
    return htmlSafe(
      `transform:translate(${this.panX}px,${this.panY}px) scale(${this.zoom});`,
    );
  }
  get gridStyle() {
    const size = 24 * this.zoom;
    return htmlSafe(
      `background-size:${size}px ${size}px;background-position:${this.panX}px ${this.panY}px;`,
    );
  }
  get zoomLabel() {
    return `${Math.round(this.zoom * 100)}%`;
  }

  titleFor = (idx: number) => {
    const n = this.nodes[idx];
    const sub: any = this.subjectOf(idx);
    return (
      n?.label ||
      sub?.cardTitle ||
      sub?.name ||
      sub?.constructor?.displayName ||
      'Card'
    );
  };
  private titleOfKey(key: string | undefined) {
    const i = this.indexOf(key);
    return i < 0 ? 'missing card' : this.titleFor(i);
  }
  typeFor = (idx: number) =>
    this.isGroup(idx)
      ? 'Group'
      : this.isEach(idx)
        ? 'Frame'
        : this.isRule(idx)
          ? 'Rule'
          : this.isNote(idx)
            ? 'Note'
            : ((this.subjectOf(idx)?.constructor as typeof CardDef)
                ?.displayName ?? '');
  formatFor = (idx: number): Format => {
    const f = this.nodes[idx]?.format as Format;
    return FORMATS.includes(f) ? f : 'embedded';
  };
  scaleLabel = (idx: number) =>
    `${Math.round((this.nodes[idx]?.scale || 1) * 100)}%`;
  pictureFor = (idx: number) => {
    const sub = this.subjectOf(idx);
    return this.formatFor(idx) === 'picture' && sub instanceof ImageDef
      ? ((sub as any).url ?? '')
      : '';
  };
  viewFor = (idx: number) => {
    const f = this.formatFor(idx);
    return f === 'picture' ? 'embedded' : f;
  };
  componentFor = (idx: number) => {
    const c = this.subjectOf(idx);
    return c ? getComponent(c) : null;
  };
  // a card edited on the board (its edit view, or its own controls) is saved
  // when focus leaves it: the host only saves the card that's open, the board
  private saveTimers: Record<number, number> = {};
  saveNode = (idx: number) => {
    const card = this.subjectOf(idx);
    if (!(card instanceof CardDef)) return;
    clearTimeout(this.saveTimers[idx]);
    this.saveTimers[idx] = window.setTimeout(() => {
      new SaveCardCommand((this.args.context as any)?.commandContext)
        .execute({ card, realm: (card as any)[realmURL]?.href } as any)
        .catch(
          (e: any) =>
            (this.status = `Couldn’t save ${this.titleFor(idx)}: ${e?.message ?? e}`),
        );
    }, 400);
  };
  // ↗ open a card (or file) in the workspace, beside the board
  openNode = async (idx: number, format: unknown = 'isolated') => {
    // from a button, the second argument is the click event, not a format
    if (format !== 'edit' && format !== 'isolated') format = 'isolated';
    const n = this.nodes[idx];
    const card: any = n?.card;
    const file: any = n?.file;
    if (card?.id) {
      const viewCard = (this.args.context as any)?.actions?.viewCard;
      if (typeof viewCard === 'function') {
        viewCard(card, format);
        return;
      }
      const ctx = (this.args.context as any)?.commandContext;
      if (ctx)
        await new ShowCardCommand(ctx)
          .execute({ cardId: card.id, format } as any)
          .catch(() => undefined);
    } else if (file?.id) {
      // beside the board, as the file's own view
      const view = (this.args as any).viewCard;
      if (typeof view === 'function') {
        view(new URL(file.id), 'isolated', {
          type: 'file',
          openCardInRightMostStack: true,
        });
        return;
      }
      window.open(file.url ?? file.id, '_blank', 'noopener');
    }
  };
  stateFor = (idx: number) => this.nodeState[this.nodes[idx]?.key ?? ''] ?? '';
  // a copied board, before its first run: the cards nothing feeds are where to start
  isStart = (idx: number) => {
    if (!this.args.model?.fresh) return false;
    const n = this.nodes[idx];
    if (!n || (!n.card && !n.file)) return false;
    const feeds = this.wires.some(
      (w) => w.from === n.key && w.mode !== 'intent',
    );
    return (
      feeds &&
      !this.wires.some(
        (w) => w.to === n.key && w.mode !== 'loop' && w.mode !== 'intent',
      )
    );
  };

  // ---- use this board: copy it, code and all, into a workspace of yours ----------
  @tracked copyOpen = false;
  @tracked copyRealms: { url: string; name: string }[] = [];
  @tracked copyRealm = '';
  @tracked copyFolder = '';
  @tracked copyKeep = false;
  @tracked copyBusy = false;
  @tracked copyNote = '';
  @tracked copiedId = '';
  openCopy = async () => {
    this.copyOpen = !this.copyOpen;
    if (!this.copyOpen) return;
    this.copiedId = '';
    this.copyNote = 'Finding your workspaces…';
    this.copyFolder =
      this.copyFolder || folderSlug(this.args.model?.name ?? 'board');
    try {
      this.copyRealms = await writableRealms(
        (this.args.context as any)?.commandContext,
      );
      const here = (this.args.model as any)?.[realmURL]?.href;
      const lastUsed = recentCopyRealms().find((u) =>
        this.copyRealms.some((r) => r.url === u && u !== here),
      );
      this.copyRealm =
        this.copyRealms.find((r) => r.url === this.copyRealm)?.url ??
        lastUsed ??
        this.copyRealms.find((r) => r.url !== here)?.url ??
        this.copyRealms[0]?.url ??
        '';
      this.copyNote = this.copyRealms.length
        ? ''
        : 'You have no workspace you can write to.';
    } catch (e: any) {
      this.copyNote = `Couldn’t list your workspaces: ${e?.message ?? e}`;
    }
  };
  setCopyRealm = (ev: Event) => {
    this.copyRealm = (ev.target as HTMLSelectElement).value;
  };
  // with many workspaces: a box to narrow the list, and the ones you copied
  // into lately at the top (remembered on this computer only)
  @tracked copyFilter = '';
  get copyManyRealms() {
    return this.copyRealms.length > 8;
  }
  get copyChoices() {
    return realmChoices(
      this.copyRealms,
      this.copyFilter,
      this.copyRealm,
      recentCopyRealms(),
    );
  }
  setCopyFilter = (ev: Event) => {
    this.copyFilter = (ev.target as HTMLInputElement).value;
    const words = this.copyFilter.trim().toLowerCase();
    const first = this.copyRealms.find((r) =>
      `${r.name} ${r.url}`.toLowerCase().includes(words),
    );
    if (words && first) this.copyRealm = first.url;
  };
  setCopyFolder = (ev: Event) => {
    this.copyFolder = (ev.target as HTMLInputElement).value;
  };
  toggleCopyKeep = () => {
    this.copyKeep = !this.copyKeep;
  };
  doCopy = async () => {
    const ctx = (this.args.context as any)?.commandContext;
    const id = (this.args.model as any)?.id;
    if (!ctx || !id || !this.copyRealm || this.copyBusy) return;
    this.copyBusy = true;
    this.copiedId = '';
    try {
      const r = await copyBoard(ctx, id, {
        realm: this.copyRealm,
        folder: this.copyFolder,
        keepResults: this.copyKeep,
        onProgress: (t) => (this.copyNote = t),
      });
      rememberCopyRealm(this.copyRealm);
      this.copyNote = `Copied ${r.cards} cards and ${r.code} code files into ${r.folder}/. Opening it…`;
      const store = (this.args.context as any)?.store;
      let card: any;
      for (let i = 0; i < 20 && (!card || card.type === 'error'); i++) {
        await wait(1500);
        card = await store?.get?.(r.boardId);
      }
      this.copiedId = r.boardId;
      if (card && card.type !== 'error') {
        await new ShowCardCommand(ctx)
          .execute({ cardId: r.boardId, format: 'isolated' } as any)
          .catch(() => undefined);
        this.copyNote = `Copied into ${r.folder}/.`;
      } else {
        this.copyNote = `Copied into ${r.folder}/; it’s still loading. Open it from the link.`;
      }
    } catch (e: any) {
      this.copyNote = `Couldn’t copy it: ${e?.message ?? e}`;
    } finally {
      this.copyBusy = false;
    }
  };
  isWired = (idx: number, port: string, side: 'in' | 'out') => {
    const key = this.nodes[idx]?.key;
    return this.wires.some((w) =>
      side === 'in'
        ? w.to === key && w.toPort === port
        : w.from === key && w.fromPort === port,
    );
  };

  // ---- view ----------------------------------------------------------------

  fit = () => {
    const el = this.viewportEl;
    const bs = this.nodes.map((_n, i) => this.boxFor(i));
    if (!el || !bs.length) return;
    const x0 = Math.min(...bs.map((b) => b.x));
    const y0 = Math.min(...bs.map((b) => b.y));
    const x1 = Math.max(...bs.map((b) => b.x + b.w));
    const y1 = Math.max(...bs.map((b) => b.y + b.h));
    const z = Math.min(
      1.2,
      Math.max(
        0.25,
        0.92 *
          Math.min(el.clientWidth / (x1 - x0), el.clientHeight / (y1 - y0)),
      ),
    );
    this.zoom = z;
    this.panX = Math.round(el.clientWidth / 2 - ((x0 + x1) / 2) * z);
    this.panY = Math.round(el.clientHeight / 2 - ((y0 + y1) / 2) * z);
  };
  zoomBy = (factor: number) => {
    this.zoom = Math.min(2, Math.max(0.25, this.zoom * factor));
  };

  private toBoard(clientX: number, clientY: number) {
    const r = this.viewportEl?.getBoundingClientRect();
    return {
      x: (clientX - (r?.left ?? 0) - this.panX) / this.zoom,
      y: (clientY - (r?.top ?? 0) - this.panY) / this.zoom,
    };
  }

  // ---- gestures --------------------------------------------------------------

  startMove = (idx: number, ev: Event) => {
    const e = ev as PointerEvent;
    if ((e.target as HTMLElement).closest('button, select, input')) return;
    this.selected = idx;
    (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId);
    this.gesture = {
      kind: 'move',
      idx,
      startX: e.clientX,
      startY: e.clientY,
      from: this.boxFor(idx),
      carry: this.isEach(idx)
        ? this.membersOf(idx).map((k) => {
            const i = this.indexOf(k);
            return { idx: i, from: this.boxFor(i) };
          })
        : undefined,
    };
  };

  startResize = (idx: number, ev: Event) => {
    const e = ev as PointerEvent;
    e.stopPropagation();
    this.selected = idx;
    (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId);
    this.gesture = {
      kind: 'resize',
      idx,
      startX: e.clientX,
      startY: e.clientY,
      from: this.boxFor(idx),
    };
  };

  // drag from an output dot to an input dot to wire them
  startWire = (idx: number, port: string, ev: Event) => {
    const e = ev as PointerEvent;
    if (e.button !== 0) return;
    e.stopPropagation();
    e.preventDefault();
    const key = this.nodes[idx]?.key;
    const kind = this.kindAt(key, port, 'out');
    if (!key || !kind) return;
    this.pointer = this.toBoard(e.clientX, e.clientY);
    this.gesture = {
      kind: 'wire',
      dir: 'forward',
      from: key,
      port,
      portKind: kind,
      at: { x: e.clientX, y: e.clientY },
    };
  };

  // dragging an input: a wired input unplugs its wire so it can be dropped
  // somewhere else (or nowhere, to remove it); a free input draws a wire back
  // towards an output
  startFromInput = (idx: number, port: string, ev: Event) => {
    const e = ev as PointerEvent;
    if (e.button !== 0) return;
    e.stopPropagation();
    e.preventDefault();
    const key = this.nodes[idx]?.key;
    const kind = this.kindAt(key, port, 'in');
    if (!key || !kind) return;
    this.pointer = this.toBoard(e.clientX, e.clientY);
    const w = this.wires.find((x) => x.to === key && x.toPort === port);
    if (w?.from && w.fromPort) {
      this.args.model.wires = this.wires.filter((x) => x !== w);
      this.wireState = {};
      this.gesture = {
        kind: 'wire',
        dir: 'forward',
        from: w.from,
        port: w.fromPort,
        portKind: this.kindAt(w.from, w.fromPort, 'out') ?? kind,
        at: { x: e.clientX, y: e.clientY },
        unplugged: w,
      };
      return;
    }
    this.gesture = {
      kind: 'wire',
      dir: 'back',
      to: key,
      toPort: port,
      portKind: kind,
      at: { x: e.clientX, y: e.clientY },
    };
  };

  startPan = (ev: Event) => {
    const e = ev as PointerEvent;
    if (e.button !== 0) return;
    const t = e.target as HTMLElement;
    if (this.pickedWire && !t.closest?.('[data-wire-pick], [data-wire-hit]'))
      this.pickedWire = null;
    const onBoard =
      e.target === e.currentTarget ||
      t.classList.contains('board') ||
      t.classList.contains('dots');
    const inBody =
      !onBoard &&
      !!t.closest('.node .body') &&
      !t.closest(
        'button, a[href], input, select, textarea, label, [contenteditable], [role="button"], .bar, .resize, .settings',
      );
    if (!onBoard && !inBody) return;
    this.pauseFollow();
    const g = {
      kind: 'pan' as const,
      startX: e.clientX,
      startY: e.clientY,
      fromX: this.panX,
      fromY: this.panY,
    };
    if (inBody) {
      this.gesture = {
        ...g,
        pending: { el: e.currentTarget as HTMLElement, pointerId: e.pointerId },
      };
      return;
    }
    this.selected = null;
    this.settingsOpen = null;
    (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId);
    this.gesture = g;
  };

  onPointerMove = (ev: Event) => {
    const e = ev as PointerEvent;
    this.lastClient = { x: e.clientX, y: e.clientY, at: Date.now() };
    const g = this.gesture;
    if (!g) return;
    if (g.kind === 'wire') {
      this.pointer = this.toBoard(e.clientX, e.clientY);
      return;
    }
    const dx = e.clientX - g.startX;
    const dy = e.clientY - g.startY;
    if (g.kind === 'pan') {
      if (g.pending) {
        if (Math.hypot(dx, dy) < PAN_SLOP) return;
        try {
          g.pending.el.setPointerCapture(g.pending.pointerId);
        } catch {
          /* the pointer is gone */
        }
        g.pending = undefined;
        this.dragged = true;
      }
      this.panX = g.fromX + dx;
      this.panY = g.fromY + dy;
      return;
    }
    const z = this.zoom;
    const b = g.from;
    const next =
      g.kind === 'move'
        ? { ...b, x: Math.round(b.x + dx / z), y: Math.round(b.y + dy / z) }
        : {
            ...b,
            w: Math.max(MIN_W, Math.round(b.w + dx / z)),
            h: Math.max(MIN_H, Math.round(b.h + dy / z)),
          };
    const moved: Record<number, Box> = { [g.idx]: next };
    if (g.kind === 'move')
      for (const c of g.carry ?? [])
        moved[c.idx] = {
          ...c.from,
          x: Math.round(c.from.x + dx / z),
          y: Math.round(c.from.y + dy / z),
        };
    this.live = { ...this.live, ...moved };
  };

  onPointerUp = (ev: Event) => {
    const g = this.gesture;
    this.gesture = null;
    if (g?.kind === 'wire') {
      const e = ev as PointerEvent;
      // a click, not a drag: put back anything it unplugged and do nothing
      if (Math.hypot(e.clientX - g.at.x, e.clientY - g.at.y) < PAN_SLOP) {
        if (g.dir === 'forward' && g.unplugged)
          this.args.model.wires = [...this.wires, g.unplugged];
        return;
      }
      this.dropWire(
        g,
        document.elementFromPoint(e.clientX, e.clientY) as HTMLElement | null,
      );
      if (g.dir === 'forward' && g.unplugged)
        this.clearDelivered([g.unplugged]);
      return;
    }
    if (g?.kind === 'pan' && this.dragged) {
      this.dragged = false;
      const stop = (x: Event) => {
        x.stopPropagation();
        x.preventDefault();
      };
      window.addEventListener('click', stop, { capture: true, once: true });
      setTimeout(
        () => window.removeEventListener('click', stop, { capture: true }),
        300,
      );
    }
    if (!g || g.kind === 'pan') return;
    const done = [
      g.idx,
      ...(g.kind === 'move' ? (g.carry ?? []).map((c) => c.idx) : []),
    ];
    const rest = { ...this.live };
    for (const i of done) {
      const b = this.live[i];
      const n = this.nodes[i];
      if (b && n) {
        n.x = b.x;
        n.y = b.y;
        n.w = b.w;
        n.h = b.h;
      }
      delete rest[i];
    }
    this.live = rest;
  };

  onWheel = (ev: Event) => {
    const e = ev as WheelEvent;
    if (!e.ctrlKey && !e.metaKey) return;
    e.preventDefault();
    this.pauseFollow();
    const rect = (e.currentTarget as HTMLElement).getBoundingClientRect();
    const px = e.clientX - rect.left;
    const py = e.clientY - rect.top;
    const next = Math.min(
      2,
      Math.max(0.25, this.zoom * Math.exp(-e.deltaY * 0.002)),
    );
    const k = next / this.zoom;
    this.panX = px - (px - this.panX) * k;
    this.panY = py - (py - this.panY) * k;
    this.zoom = next;
  };

  // ---- wires ---------------------------------------------------------------

  // can a value of this kind go into that input? Anything can become text.
  private fits(out: PortKind, into: PortKind) {
    return (
      out === into ||
      (into === 'text' &&
        out !== 'image' &&
        out !== 'file' &&
        out !== 'files') ||
      (out === 'card' && into === 'cards') ||
      (out === 'cards' && into === 'card') ||
      (out === 'image' && into === 'file') ||
      ((out === 'file' || out === 'image') && into === 'files') ||
      (out === 'files' && into === 'file') ||
      (out === 'text' && (into === 'number' || into === 'flag')) ||
      (out === 'number' && into === 'flag')
    );
  }

  // the best input on a card for an output: same name, then a free input of
  // the same kind, then any free input it fits, then any input it fits
  private pickInput(key: string, name: string, kind: PortKind) {
    const all = this.portsFor(this.indexOf(key)).ins;
    const named = all.find((p) => p.name === name && this.fits(kind, p.kind));
    if (named) return named.name;
    const ins = all.filter((p) => !p.virtual);
    const free = (p: Port) =>
      !this.wires.some((w) => w.to === key && w.toPort === p.name);
    return (
      ins.find((p) => p.name === name && this.fits(kind, p.kind)) ??
      ins.find((p) => free(p) && p.kind === kind) ??
      ins.find((p) => free(p) && this.fits(kind, p.kind)) ??
      ins.find((p) => this.fits(kind, p.kind))
    )?.name;
  }
  private pickOutput(key: string, name: string, kind: PortKind) {
    const outs = this.portsFor(this.indexOf(key)).outs;
    return (
      outs.find((p) => p.name === name && this.fits(p.kind, kind)) ??
      outs.find((p) => p.kind === kind) ??
      outs.find((p) => this.fits(p.kind, kind))
    )?.name;
  }

  private dropWire(
    g: Extract<Gesture, { kind: 'wire' }>,
    el: HTMLElement | null,
  ) {
    const portEl = el?.closest(
      g.dir === 'forward' ? '[data-port-in]' : '[data-port-out]',
    ) as HTMLElement | null;
    const nodeKey = (
      portEl ?? (el?.closest('[data-cascade-node]') as HTMLElement | null)
    )?.dataset[portEl ? 'node' : 'cascadeNode'];
    if (!nodeKey) return; // dropped on the board: no wire
    if (!portEl && nodeKey === (g.dir === 'forward' ? g.from : g.to)) return; // back onto its own card
    if (g.dir === 'forward' && g.port === '*') {
      this.linkCards(g.from, nodeKey);
      return;
    }
    if (g.dir === 'forward') {
      const port =
        portEl?.dataset.port ?? this.pickInput(nodeKey, g.port, g.portKind);
      if (!port) {
        this.status = `${this.titleOfKey(nodeKey)} has no input that takes ${g.portKind}.`;
        return;
      }
      this.connect(g.from, g.port, nodeKey, port);
    } else {
      const port =
        portEl?.dataset.port ?? this.pickOutput(nodeKey, g.toPort, g.portKind);
      if (!port) {
        this.status = `${this.titleOfKey(nodeKey)} has no output that fits ${g.toPort}.`;
        return;
      }
      this.connect(nodeKey, port, g.to, g.toPort);
    }
  }

  private connect(from: string, fromPort: string, to: string, toPort: string) {
    if (!from || !fromPort || !to || !toPort) return;
    if (to === from) {
      this.status = 'A card can’t feed itself.';
      return;
    }
    // an input takes one wire: a new wire replaces the old one, but never a
    // loop (that's too easy to lose by accident)
    const loop = this.wires.find(
      (w) => w.to === to && w.toPort === toPort && w.mode === 'loop',
    );
    if (loop) {
      this.status = `${this.titleOfKey(to)}’s “${toPort}” is fed by the ↻ loop. To replace it, remove the loop first (× on its chip).`;
      return;
    }
    const kept = this.wires.filter(
      (w) => !(w.to === to && w.toPort === toPort),
    );
    // a wire back to a card that already feeds this one closes a loop
    if (this.reaches(to, from)) {
      const until = this.flagsOf(from)[0]?.name ?? '';
      this.args.model.wires = [
        ...kept,
        new Wire({
          from,
          fromPort,
          to,
          toPort,
          mode: 'loop',
          rounds: 3,
          until,
        }),
      ];
      this.wireState = {};
      this.status = `That wire goes back to ${this.titleOfKey(to)}, so it’s a loop: Run repeats up to 3 rounds${until ? `, stopping once “${fieldLabel(until)}” is on` : ''}.`;
      this.logActivity(
        'board',
        `${this.titleOfKey(from)} → ${this.titleOfKey(to)} closes a loop: ${fieldLabel(fromPort)} goes back each round, up to 3 rounds${until ? ` or until “${fieldLabel(until)}”` : ''}.`,
        `${from}>${to}`,
      );
      return;
    }
    this.args.model.wires = [...kept, new Wire({ from, fromPort, to, toPort })];
    this.wireState = {};
    this.status = '';
  }

  removeWire = (i: number) => {
    const gone = this.wires[i];
    this.dropWires([i]);
    this.pickedWire = null;
    if (gone) this.clearDelivered([gone]);
  };
  // take wires off the board (by their place in the list). Trucks know their
  // road by its place too: those on a road that goes take their goods back,
  // and the rest move up with their roads
  private dropWires(gone: number[]) {
    const { kept, back } = trucksAfter(this.trucks, gone);
    for (const t of back) this.sendBack(t);
    this.trucks = kept;
    this.onRoad = this.trucks.length;
    this.lastDispatch = {};
    this.args.model.wires = this.wires.filter((_w, j) => !gone.includes(j));
    this.wireState = {};
  }

  // A removed wire takes its value with it, like an unlinked input in Comfy:
  // the input empties, but only if it still holds exactly what that wire
  // brought (anything typed in by hand stays) and nothing else still feeds it.
  private clearDelivered(gone: Wire[]) {
    const cleared: string[] = [];
    const touched = new Set<any>();
    for (const w of gone) {
      if (
        !w?.to ||
        !w.toPort ||
        !w.from ||
        w.mode === 'intent' ||
        w.mode === 'part'
      )
        continue;
      if (
        this.wires.some(
          (x) => x.to === w.to && x.toPort === w.toPort && x.mode !== 'intent',
        )
      )
        continue;
      const idx = this.indexOf(w.to);
      const card = this.subjectOf(idx) as any;
      const port = this.portsFor(idx).ins.find((p) => p.name === w.toPort);
      if (
        !card ||
        !port ||
        port.self ||
        port.nested ||
        port.virtual ||
        this.indexOf(w.from) < 0
      )
        continue;
      let value: unknown;
      try {
        value = this.valueFor(w, port);
      } catch {
        continue;
      }
      const now = card[w.toPort];
      if (
        now === null ||
        now === undefined ||
        now === '' ||
        !this.same(now, value)
      )
        continue;
      card[w.toPort] = Array.isArray(now)
        ? []
        : port.rich
          ? new RichMarkdownField({ content: '' })
          : typeof now === 'string'
            ? ''
            : null;
      touched.add(card);
      cleared.push(`${this.titleOfKey(w.to)} · ${fieldLabel(w.toPort)}`);
    }
    if (cleared.length)
      this.status = `Emptied what the removed wire${cleared.length > 1 ? 's' : ''} had brought in: ${cleared.join(', ')}.`;
    // the board only saves itself, so the cards it emptied are saved here
    const ctx = (this.args.context as any)?.commandContext;
    for (const card of touched) {
      if (ctx && card instanceof CardDef)
        new SaveCardCommand(ctx)
          .execute({ card, realm: (card as any)[realmURL]?.href } as any)
          .catch(() => undefined);
    }
  }

  // click a wire to pick it: it lights up and a Remove chip appears where you
  // clicked, the same size at any zoom
  // wires often overlap (several leave one output), so the click picks every
  // wire under the pointer and the chip lists them, each with its own Remove
  @tracked pickedWire: {
    i: number;
    rows: { i: number; title: string }[];
    style: ReturnType<typeof htmlSafe>;
  } | null = null;
  private wireTitle(i: number) {
    const w = this.wires[i];
    if (!w) return '';
    return w.mode === 'loop'
      ? `↻ loop: ${this.titleOfKey(w.from)} → ${this.titleOfKey(w.to)}`
      : `${this.titleOfKey(w.from)} · ${w.fromPort} → ${this.titleOfKey(w.to)} · ${w.toPort}`;
  }
  pickWire = (i: number, ev: Event) => {
    const e = ev as PointerEvent;
    if (e.button !== 0) return;
    e.stopPropagation();
    const at = this.toBoard(e.clientX, e.clientY);
    const under = document
      .elementsFromPoint(e.clientX, e.clientY)
      .map((el) =>
        Number(
          (el as HTMLElement).dataset?.wireHit ??
            el.getAttribute?.('data-wire-hit') ??
            NaN,
        ),
      )
      .filter((n) => Number.isInteger(n) && this.wires[n]);
    const list = [...new Set([i, ...under])];
    this.pickedWire = {
      i,
      rows: list.map((n) => ({ i: n, title: this.wireTitle(n) })),
      style: htmlSafe(
        `left:${at.x}px;top:${at.y}px;transform:translate(-50%, calc(-100% - 10px)) scale(${1 / this.zoom});transform-origin:50% 100%;`,
      ),
    };
  };
  isPicked = (i: number) => !!this.pickedWire?.rows.some((r) => r.i === i);
  unpickWire = () => {
    this.pickedWire = null;
  };

  // ---- node settings -------------------------------------------------------

  toggleSettings = (idx: number) => {
    this.settingsOpen = this.settingsOpen === idx ? null : idx;
  };
  toggleSkip = (idx: number) => {
    const n = this.nodes[idx];
    if (n) n.skip = !n.skip;
  };
  isSkipped = (idx: number) => Boolean(this.nodes[idx]?.skip);
  toggleWaitsForFiles = (idx: number) => {
    const n = this.nodes[idx];
    if (n) n.waitsForFiles = !n.waitsForFiles;
  };
  isWaitsForFiles = (idx: number) => Boolean(this.nodes[idx]?.waitsForFiles);
  toggleOnce = (idx: number) => {
    const n = this.nodes[idx];
    if (n) n.once = !n.once;
  };
  isOnce = (idx: number) => Boolean(this.nodes[idx]?.once);
  // this run: cards waiting for files, and what each waits for
  private runOrder: string[] = [];
  private heldFor: Record<string, string> = {};
  // what cards inside a "for each" frame carry between loop rounds, per card
  // and per thing in the list (see keepCarried)
  private carried: Record<string, Record<string, unknown>> = {};
  setFormat = (idx: number, e: Event) => {
    const n = this.nodes[idx];
    if (n) n.format = (e.target as HTMLSelectElement).value;
  };
  scaleBy = (idx: number, factor: number) => {
    const n = this.nodes[idx];
    if (n)
      n.scale = Math.min(
        1.5,
        Math.max(0.3, Math.round((n.scale || 1) * factor * 100) / 100),
      );
  };
  removeNode = (idx: number) => {
    const key = this.nodes[idx]?.key;
    const gone = this.wires.filter((w) => w.from === key && w.to !== key);
    // its wires go the way a removed wire goes, trucks on them included
    this.dropWires(
      this.wires
        .map((w, j) => (w.from === key || w.to === key ? j : -1))
        .filter((j) => j >= 0),
    );
    this.clearDelivered(gone);
    this.args.model.nodes = this.nodes.filter((_n, i) => i !== idx);
    this.selected = null;
    this.settingsOpen = null;
    this.live = {};
    this.wireState = {};
  };

  // ---- adding cards ----------------------------------------------------------

  // the add menu: double-click empty board for Quick add (everyday cards and
  // commands); "+ Catalog" opens it on the Catalog tab
  @tracked catalogOpen = false;
  @tracked catalogBusy = '';
  private catalogAt: { x: number; y: number } | undefined;
  get hereRealm(): string {
    return (this.args.model as any)?.[realmURL]?.href ?? '';
  }
  // the folder the board sits in ('' at the top, 'mortgage-blog-post/' for a
  // copy): cards made for the board are written there, beside it
  get boardFolder(): string {
    const here = this.hereRealm;
    const id = this.boardId;
    if (!here || !id.startsWith(here)) return '';
    const parts = id.slice(here.length).split('/');
    return parts.length > 2 ? `${parts.slice(0, -2).join('/')}/` : '';
  }
  @tracked catalogTab: 'quick' | 'catalog' = 'quick';
  openCatalog = () => {
    this.catalogTab = 'catalog';
    this.catalogOpen = !this.catalogOpen;
    this.catalogAt = undefined;
    this.catalogBusy = '';
  };
  closeCatalog = () => {
    this.catalogOpen = false;
    this.catalogBusy = '';
  };
  // double-click on empty board opens the catalog where you clicked
  listenDblClick = modifier((el: HTMLElement) => {
    const fn = (e: Event) => this.onBoardDblClick(e);
    const kept = (e: Event) => this.onKept(e);
    el.addEventListener('dblclick', fn);
    el.addEventListener('cascade-kept', kept);
    return () => {
      el.removeEventListener('dblclick', fn);
      el.removeEventListener('cascade-kept', kept);
    };
  });
  // A card kept something as a new card (Rounds: "Keep the best"). It takes
  // the place of the card feeding that input, or of an earlier kept card of
  // its kind, or lands beside the keeper, then is wired in.
  // Event detail: { id, port, into, kind? }.
  onKept = (ev: Event) => {
    const d = (ev as CustomEvent).detail as {
      id: string;
      port: string;
      into: string;
      kind?: string;
      handled?: boolean;
    };
    if (!d?.id) return;
    d.handled = true;
    const from = (ev.target as HTMLElement | null)
      ?.closest?.('[data-cascade-node]')
      ?.getAttribute('data-cascade-node');
    const near = this.nodes.findIndex((n) => n.key === from);
    void (async () => {
      const feeding = this.wires.find(
        (w) => w.toPort === d.into && w.fromPort === d.port,
      );
      const at = feeding
        ? this.nodes.findIndex((n) => n.key === feeding.from)
        : -1;
      if (at >= 0 && (await this.replaceCard(at, d.id))) return;
      const wire = (key: string) => {
        const target = this.nodes.find(
          (n) => n.card && d.into in (n.card as any),
        );
        if (
          !target ||
          this.wires.some((w) => w.from === key && w.toPort === d.into)
        )
          return;
        this.args.model.wires = [
          ...this.wires,
          new Wire({
            from: key,
            fromPort: d.port,
            to: target.key,
            toPort: d.into,
            explain: 'Carry on from the kept model.',
          }),
        ];
      };
      const same = d.kind
        ? this.nodes.findIndex(
            (n) =>
              (n.card?.constructor as { displayName?: string } | undefined)
                ?.displayName === d.kind,
          )
        : -1;
      if (same >= 0 && (await this.replaceCard(same, d.id))) {
        wire(this.nodes[same].key);
        return;
      }
      const idx = await this.addCardNear(d.id, near >= 0 ? near : 0);
      const added = this.nodes[idx];
      if (added) wire(added.key);
    })();
  };
  onBoardDblClick = (ev: Event) => {
    const e = ev as MouseEvent;
    const t = e.target as HTMLElement | null;
    if (
      !t ||
      t.closest(
        '[data-cascade-node], button, input, textarea, select, a, label, .chip, .loop-chip, .stage-overlay',
      )
    )
      return;
    this.catalogAt = this.toBoard(e.clientX, e.clientY);
    this.catalogBusy = '';
    this.catalogTab = 'quick';
    this.catalogOpen = true;
  };
  // the Quick add tab: everyday cards and every Command, one click each
  get quickItems(): QuickItem[] {
    return [
      {
        id: 'text',
        label: 'Text',
        about: 'Words that go down an arrow into the next card',
        group: 'Basics',
        tag: 'IN',
      },
      {
        id: 'file',
        label: 'Image or file',
        about: 'Upload from your computer',
        group: 'Basics',
        tag: 'IN',
      },
      {
        id: 'note',
        label: 'Note',
        about: 'A sticky note for people: nothing reads it',
        group: 'Basics',
        tag: 'NOTE',
      },
      {
        id: 'existing',
        label: 'A card you have',
        about: 'Pick any card in your workspaces',
        group: 'Basics',
        tag: 'CARD',
      },
      {
        id: 'ai-action',
        label: 'AI Action',
        about: 'An AI step: an answer, a list, fields, or a picture',
        group: 'Make',
        tag: 'AI',
      },
      {
        id: 'card-action',
        label: 'Card Action',
        about:
          'Writes into other cards: set fields, or run one of their actions',
        group: 'Make',
        tag: 'STEP',
      },
      {
        id: 'search',
        label: 'Search',
        about:
          'Finds cards by type and conditions, and hands them on as a list',
        group: 'Make',
        tag: 'STEP',
      },
      {
        id: 'web-request',
        label: 'Web Request',
        about: 'Calls a web address (open APIs) and hands on what came back',
        group: 'Make',
        tag: 'STEP',
      },
      {
        id: 'screenshot',
        label: 'Screenshot',
        about:
          'Takes a picture of a card and saves it as a PNG for the next step',
        group: 'Make',
        tag: 'STEP',
      },
      {
        id: 'ai-card-generator',
        label: 'AI Card Generator',
        about:
          'Pre-packaged: the AI makes new cards of a type, or edits the fields of cards wired in',
        group: 'Make',
        tag: 'AI',
      },
      {
        id: 'card-type',
        label: 'Card Type',
        about:
          'Names a kind of card and hands out its fields (for an AI Action’s shape)',
        group: 'Make',
        tag: 'IN',
      },
      {
        id: 'new-card',
        label: 'New Card',
        about:
          'Makes cards from values, or has an AI write a new kind of card (its code)',
        group: 'Make',
        tag: 'OUT',
      },
      {
        id: 'read-document',
        label: 'Read Document',
        about: 'Opens a .docx, .xlsx or text file and hands on its text',
        group: 'Make',
        tag: 'STEP',
      },
      {
        id: 'save-file',
        label: 'Save File',
        about:
          'Saves words as a file (.md, .txt, .csv, .json); a new file each run',
        group: 'Make',
        tag: 'OUT',
      },
      {
        id: 'image-generator',
        label: 'Image Generator',
        about: 'Makes a picture from a prompt',
        group: 'Make',
        tag: 'AI',
      },
      {
        id: 'text-template',
        label: 'Text Template',
        about: 'Fills words into a sentence: {a}, {b}…',
        group: 'Make',
        tag: 'STEP',
      },
      {
        id: 'forge',
        label: 'Forge',
        about:
          'An AI writes a 3D model (parts, three.js or Babylon code) from words or a picture',
        group: 'Make',
        tag: 'AI',
      },
      {
        id: 'render',
        label: 'Render',
        about: 'Shows a 3D model, turning, and takes a picture of it',
        group: 'Make',
        tag: 'STEP',
      },
      {
        id: 'critic',
        label: 'Critic',
        about:
          'An AI scores work against what it should be and says what to fix; ends a loop when it passes',
        group: 'Loops',
        tag: 'AI',
      },
      {
        id: 'rounds',
        label: 'Rounds',
        about:
          'Keeps each round of a loop: score, picture, version; shows the best',
        group: 'Loops',
        tag: 'OUT',
      },
      {
        id: 'checkpoint',
        label: 'Checkpoint',
        about:
          'Waits for a person: approve, yes or no, choose one, or type an answer',
        group: 'People',
        tag: 'PERSON',
      },
      ...COMMANDS.map((c) => ({
        id: `cmd:${c.id}`,
        label: c.label,
        about: c.hint,
        group: `Commands · ${c.group}`,
        tag: 'CMD',
      })),
    ];
  }
  @tracked private filePickerEl: HTMLInputElement | null = null;
  keepFilePicker = modifier((el: HTMLInputElement) => {
    this.filePickerEl = el;
    return () => (this.filePickerEl = null);
  });
  onFilesPicked = async (ev: Event) => {
    const input = ev.target as HTMLInputElement;
    const files = [...(input.files ?? [])];
    input.value = '';
    if (files.length) await this.uploadFiles(files, this.catalogAt);
  };
  pickQuick = async (id: string) => {
    const at = this.catalogAt;
    this.catalogOpen = false;
    if (id === 'note') return this.addNoteAt(at);
    if (id === 'file') return this.filePickerEl?.click();
    if (id === 'existing') return this.pickCard(at);
    const make: Record<string, () => CardDef> = {
      text: () => new TextCard({ text: '' }),
      'ai-action': () => new AiAction({ mode: 'words' }),
      'card-action': () => new CardAction({ mode: 'set' }),
      search: () => new Search(),
      'web-request': () => new WebRequest({ method: 'GET' }),
      screenshot: () => new Screenshot({ view: 'isolated' }),
      'ai-card-generator': () =>
        new AiCardGenerator({ mode: 'make', howMany: 3 }),
      'card-type': () => new CardType(),
      'new-card': () => new NewCard(),
      'read-document': () => new ReadDocument(),
      'save-file': () => new SaveFile({ fileName: 'notes.md' }),
      'image-generator': () => new ImageGenerator(),
      'text-template': () => new TextTemplate({ template: '{a}' }),
      critic: () => new Critic({ passMark: 0.8 }),
      checkpoint: () =>
        new Checkpoint({
          question: 'Is this ready to go ahead?',
          role: 'Approver',
        }),
    };
    // cards whose code pulls in the 3D library are made from their module's
    // address, so opening a board never loads it
    const byModule: Record<
      string,
      { module: string; name: string; attributes: any }
    > = {
      forge: {
        module: './examples/img-to-3d',
        name: 'Forge',
        attributes: { method: 'parts' },
      },
      render: {
        module: './examples/img-to-3d',
        name: 'ModelRender',
        attributes: {},
      },
      rounds: { module: './examples/rounds', name: 'Rounds', attributes: {} },
    };
    if (byModule[id]) return this.makeAndPlace(byModule[id], at);
    const card = id.startsWith('cmd:')
      ? new Command({ command: id.slice(4) })
      : make[id]?.();
    if (card) await this.saveAndPlace(card, at);
  };
  // a new card from a module address: write its file, wait for it, place it
  private async makeAndPlace(
    spec: { module: string; name: string; attributes: any },
    at?: { x: number; y: number },
  ) {
    const ctx = (this.args.context as any)?.commandContext;
    const realm = this.hereRealm;
    if (!ctx || !realm) {
      this.status = 'Open the board in its workspace to add cards.';
      return;
    }
    const label = spec.name === 'ModelRender' ? 'Render' : spec.name;
    this.status = `Adding ${an(label)} ${label}…`;
    try {
      // @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
      const module = new URL(spec.module, import.meta.url).href;
      const path = `${this.boardFolder}${spec.name}/${spec.name.toLowerCase()}-${Date.now().toString(36).slice(-5)}.json`;
      const doc = {
        data: {
          type: 'card',
          attributes: spec.attributes,
          meta: { adoptsFrom: { module, name: spec.name } },
        },
      };
      await new WriteTextFileCommand(ctx).execute({
        realm,
        path,
        content: JSON.stringify(doc, null, 2),
      } as any);
      const id = new URL(path.replace(/\.json$/, ''), realm).href;
      const store = (this.args.context as any)?.store;
      let card: CardDef | undefined;
      for (let i = 0; i < 20 && !card; i++) {
        try {
          const got = await store?.get?.(id);
          if (got instanceof CardDef) card = got;
        } catch {
          // not indexed yet
        }
        if (!card) await new Promise((r) => setTimeout(r, 700));
      }
      if (!card) throw new Error('it didn’t load');
      this.place({ card }, at);
      this.status = '';
    } catch (err: any) {
      this.status = `Couldn’t add ${an(label)} ${label}: ${err?.message ?? err}`;
    }
  }
  // a new card, saved in this workspace (Boxel files it under its type) and placed
  private async saveAndPlace(card: CardDef, at?: { x: number; y: number }) {
    const ctx = (this.args.context as any)?.commandContext;
    const realm = this.hereRealm;
    if (!ctx || !realm) {
      this.status = 'Open the board in its workspace to add cards.';
      return;
    }
    const name = (card.constructor as typeof CardDef).displayName;
    this.status = `Adding ${an(name)} ${name}…`;
    try {
      await new SaveCardCommand(ctx).execute({ card, realm } as any);
      this.place({ card }, at);
      this.status = '';
    } catch (err: any) {
      this.status = `Couldn’t add ${an(name)} ${name}: ${err?.message ?? err}`;
    }
  }

  pickFromCatalog = async (entry: CatalogEntry) => {
    const here = this.hereRealm;
    if (!here) {
      this.status = 'Open the board in its workspace to add catalog cards.';
      return;
    }
    if (this.catalogBusy) return;
    this.catalogBusy = `Making ${an(entry.title)} ${entry.title} card in this workspace…`;
    try {
      const id = await cardFromCatalog(
        entry,
        (this.args.context as any)?.commandContext,
        here,
        this.boardFolder,
      );
      const store = (this.args.context as any)?.store;
      let card: CardDef | undefined;
      // the new file takes a moment to index
      for (let i = 0; i < 15 && !card; i++) {
        try {
          const got = await store?.get?.(id);
          if (got instanceof CardDef) card = got;
        } catch {
          // not ready yet
        }
        if (!card) await pause(800);
      }
      if (!card)
        throw new Error(
          'the new card was saved but wouldn’t load yet; paste its link to add it',
        );
      this.place({ card }, this.catalogAt);
      this.catalogOpen = false;
      this.catalogBusy = '';
      this.status = `Added ${entry.title} from the catalog.`;
    } catch (err: any) {
      this.catalogBusy = '';
      this.status = `Couldn’t add ${entry.title}: ${err?.message ?? err}`;
    }
  };

  updateDraft = (e: Event) => {
    this.draftUrl = (e.target as HTMLInputElement).value;
  };
  addFromUrl = () => this.addCard(this.draftUrl.trim());
  pickCard = async (where?: unknown) => {
    // from a button the argument is the click event, not a place
    const at =
      where && typeof (where as any).x === 'number' && !(where instanceof Event)
        ? (where as { x: number; y: number })
        : undefined;
    this.status = 'Choose a card…';
    try {
      const picked: any = await (chooseCard as any)({
        filter: { type: baseCardRef },
      });
      if (!picked) {
        this.status = '';
        return;
      }
      await this.addCard(typeof picked === 'string' ? picked : picked.id, at);
    } catch (err: any) {
      this.status = `Couldn’t open the card chooser: ${err?.message ?? err}`;
    }
  };
  // a new Command pill, saved in this workspace (Boxel files it under Command/)
  addCommand = () => this.saveAndPlace(new Command({ command: 'get-card' }));

  addCard = async (id: string, at?: { x: number; y: number }) => {
    if (!id) return;
    this.status = 'Loading…';
    try {
      const store = (this.args.context as any)?.store;
      const isFile = /\.[a-z0-9]{2,5}$/i.test(id) && !/\.json$/i.test(id);
      // a broken card can leave the load hanging: give up and say so
      let timer = 0;
      const thing: any = await Promise.race([
        store?.get?.(isFile ? id : id.replace(/\.json$/, '')),
        new Promise((_, fail) => {
          timer = window.setTimeout(
            () => fail(new Error('it didn’t load within 20 seconds')),
            20000,
          );
        }),
      ]).finally(() => clearTimeout(timer));
      const card = thing instanceof CardDef ? thing : undefined;
      const file = thing instanceof FileDef ? thing : undefined;
      if (!card && !file) {
        // the store hands back an error instead of throwing for some cards
        const why =
          thing?.error?.message ??
          thing?.errors?.[0]?.message ??
          thing?.message ??
          thing?.detail ??
          (thing?.type === 'error' ? 'the card has an error' : '');
        this.status = why
          ? cantAdd(why)
          : 'That link isn’t a card or file this workspace can open.';
        return;
      }
      this.place({ card, file }, at);
      this.draftUrl = '';
      this.status = '';
    } catch (err: any) {
      this.status = cantAdd(err?.message ?? String(err));
    }
  };

  private place(
    what: { card?: CardDef; file?: FileDef },
    at?: { x: number; y: number },
  ) {
    const right = this.nodes.reduce(
      (m, n) => Math.max(m, (n.x ?? 0) + (n.w ?? 360)),
      -80,
    );
    const top = this.nodes.reduce((m, n) => Math.min(m, n.y ?? 0), Infinity);
    const isImage = what.file instanceof ImageDef;
    const isPill = (what.card?.constructor as any)?.cascadeShape === 'pill';
    const node = new CascadeNode({
      key: newKey(),
      card: what.card,
      file: what.file,
      x: Math.round(at?.x ?? right + 80),
      y: Math.round(at?.y ?? (Number.isFinite(top) ? top : 0)),
      w: what.file ? 300 : isPill ? 260 : 340,
      h: what.file ? (isImage ? 300 : 280) : 300,
      format: isImage ? 'picture' : 'embedded',
      scale: what.file || isPill ? 1 : 0.85,
    });
    this.args.model.nodes = [...this.nodes, node];
    // placed past the edge of the view (no drop point): bring it into view
    if (!at) setTimeout(() => this.showIfHidden(node.key ?? ''), 60);
  }
  // move the view to a card only if it isn't already in sight
  private showIfHidden(key: string) {
    const idx = this.indexOf(key);
    const el = this.viewportEl;
    if (idx < 0 || !el) return;
    const b = this.boxFor(idx);
    const left = b.x * this.zoom + this.panX;
    const top = b.y * this.zoom + this.panY;
    const inView =
      left >= 0 &&
      top >= 0 &&
      left + b.w * this.zoom <= el.clientWidth &&
      top + b.h * this.zoom <= el.clientHeight;
    if (!inView) this.followNode(key);
  }

  // files dragged in from the computer are uploaded into this workspace
  // (uploads/) and placed where they were dropped; a link dragged in is added
  onDragOver = (ev: Event) => {
    const e = ev as DragEvent;
    const types = [...(e.dataTransfer?.types ?? [])];
    if (types.includes('Files') || types.includes('text/uri-list')) {
      e.preventDefault();
      if (e.dataTransfer) e.dataTransfer.dropEffect = 'copy';
    }
  };
  onDrop = async (ev: Event) => {
    const e = ev as DragEvent;
    const files = [...(e.dataTransfer?.files ?? [])];
    const link =
      e.dataTransfer?.getData('text/uri-list') ||
      e.dataTransfer?.getData('text/plain') ||
      '';
    if (!files.length && !/^https?:\/\//.test(link)) return;
    e.preventDefault();
    const at = this.toBoard(e.clientX, e.clientY);
    const into = this.emptyAt(e.target, { x: e.clientX, y: e.clientY });
    if (!files.length) {
      if (into !== undefined)
        return this.pasteAt([], link.trim().split('\n')[0], undefined, into);
      return this.addCard(link.trim().split('\n')[0], at);
    }
    await this.uploadFiles(
      into !== undefined ? files.slice(0, 1) : files,
      at,
      into,
    );
  };

  // ⌘V / Ctrl+V on the board: a screenshot or copied files are uploaded, a
  // card or file link from a workspace adds that card, and any other text
  // becomes a Text card. Lands under the mouse, or at the right of the board.
  // Pasting into a field (a card's text box, the chat) is left alone.
  onPaste = (e: ClipboardEvent) => {
    const el = this.viewportEl;
    if (!el?.isConnected || this.catalogOpen || this.presenting) return;
    const t = e.target as HTMLElement | null;
    if (
      t?.closest?.(
        'input, textarea, select, [contenteditable=""], [contenteditable="true"]',
      )
    )
      return;
    // only when this board is what's on screen: the mouse was over it lately,
    // or focus is inside it
    const box = el.getBoundingClientRect();
    const m = this.lastClient;
    const mouseHere =
      m &&
      m.x >= box.left &&
      m.x <= box.right &&
      m.y >= box.top &&
      m.y <= box.bottom;
    if (!mouseHere && !el.contains(document.activeElement)) return;
    const data = e.clipboardData;
    if (!data) return;
    const files = [...(data.files ?? [])];
    const text = (data.getData('text/plain') ?? '').trim();
    if (!files.length && !text) return;
    e.preventDefault();
    const at = mouseHere && m ? this.toBoard(m.x, m.y) : undefined;
    const into = mouseHere && m ? this.emptyAt(null, m) : undefined;
    void this.pasteAt(files, text, at, into);
  };
  private async pasteAt(
    files: File[],
    text: string,
    at: { x: number; y: number } | undefined,
    into?: number,
  ) {
    if (files.length) {
      // a screenshot arrives as "image.png": give it a name worth keeping
      const stamp = new Date().toISOString().slice(0, 19).replace(/[T:]/g, '-');
      const named = files.map((f, i) =>
        /^image\.(png|jpe?g|gif|webp)$/i.test(f.name)
          ? new File(
              [f],
              `pasted-${stamp}${i ? `-${i}` : ''}.${f.name.split('.').pop()}`,
              { type: f.type },
            )
          : f,
      );
      return this.uploadFiles(
        into !== undefined ? named.slice(0, 1) : named,
        at,
        into,
      );
    }
    const first = text.split('\n')[0].trim();
    if (/^https?:\/\/\S+$/.test(first) && !text.includes('\n')) {
      try {
        const store = (this.args.context as any)?.store;
        const isFile =
          /\.[a-z0-9]{2,5}$/i.test(first) && !/\.json$/i.test(first);
        const thing = await store?.get?.(
          isFile ? first : first.replace(/\.json$/, ''),
        );
        if (thing instanceof CardDef)
          return into !== undefined
            ? this.fill(into, { card: thing })
            : this.place({ card: thing }, at);
        if (thing instanceof FileDef)
          return into !== undefined
            ? this.fill(into, { file: thing })
            : this.place({ file: thing }, at);
      } catch {
        // not a card: it becomes text below
      }
    }
    await this.saveAndPlace(new TextCard({ text }), at);
  }

  // files from the computer are saved in this workspace (uploads/) and placed
  private async uploadFiles(
    files: File[],
    at: { x: number; y: number } | undefined,
    into?: number,
  ) {
    const ctx = (this.args.context as any)?.commandContext;
    const store = (this.args.context as any)?.store;
    const realm = (this.args.model as any)?.[realmURL]?.href;
    if (!ctx || !realm) {
      this.status =
        'This view can’t save files. Open the board from its workspace.';
      return;
    }
    for (const [i, f] of files.slice(0, 8).entries()) {
      if (f.size > 15 * 1024 * 1024) {
        this.status = `${f.name} is over 15 MB, so it was skipped.`;
        continue;
      }
      this.status = `Uploading ${f.name}…`;
      try {
        const base64Content = await new Promise<string>((res, rej) => {
          const r = new FileReader();
          r.onload = () => res(String(r.result).split(',')[1] ?? '');
          r.onerror = () => rej(r.error);
          r.readAsDataURL(f);
        });
        const name = f.name.replace(/[^\w.-]+/g, '-');
        const saved: any = await new WriteBinaryFileCommand(ctx).execute({
          path: `uploads/${name}`,
          realm,
          base64Content,
          useNonConflictingFilename: true,
        } as any);
        let file: any;
        // a new file can take a while to index the first time
        for (let t = 0; t < 20 && !(file instanceof FileDef); t++) {
          file = await store?.get?.(saved?.fileIdentifier ?? '');
          if (!(file instanceof FileDef)) await wait(800);
        }
        if (!(file instanceof FileDef))
          throw new Error('it was saved but won’t open');
        if (into !== undefined && i === 0) this.fill(into, { file });
        else
          this.place(
            { file },
            at ? { x: at.x + i * 40, y: at.y + i * 40 } : undefined,
          );
        this.status = '';
      } catch (err: any) {
        this.status = `Couldn’t upload ${f.name}: ${err?.message ?? err}`;
      }
    }
  }

  // ---- run -------------------------------------------------------------------

  private say(tag: LogLine['tag'], text: string) {
    const line = { id: ++this.lineId, tag, text };
    this.log = [...this.log, line].slice(-40);
    return line.id;
  }
  private amend(id: number, tag: LogLine['tag'], text: string) {
    this.log = this.log.map((l) => (l.id === id ? { id, tag, text } : l));
  }
  private setNode(key: string, state: string) {
    this.nodeState = { ...this.nodeState, [key]: state };
    if (state === 'running') {
      this.pipKey = key;
      if (this.follow && !this.followPaused) this.followNode(key);
    }
  }
  private setWire(i: number, state: string) {
    this.wireState = { ...this.wireState, [i]: state };
  }

  // a run started somewhere else (another tab, another person) in the last
  // 15 minutes: the board's runningAt says so. Press Run again to run anyway
  private runAnyway = 0;
  // the agent's run hears when a Checkpoint starts waiting for a person
  private onWait?: (why: string) => void;

  // the agent's ▶ Run (commands/run-board): the same run as the button, then
  // what the run log said, so the agent can read the result back
  runForAgent = (anyway: boolean) =>
    agentRun({
      anyway,
      here: this.running,
      elsewhere: this.runningElsewhere,
      start: () => {
        this.status = '';
        return this.startRun();
      },
      began: (id) => {
        this.agentFrom = id;
        // the run about to start is the next one; a later run clears the log
        this.agentRunNo = this.runs + 1;
      },
      onWait: (cb) => (this.onWait = cb),
      lineId: () => this.lineId,
      lines: (after) =>
        this.log.filter((l) => l.id > after).map((l) => `${l.tag}: ${l.text}`),
      status: () => this.status,
    });
  // the agent's Run board with readLog: that run's lines, nothing started
  private agentFrom?: number;
  private agentRunNo = 0;
  logForAgent = () =>
    agentLog({
      from: this.agentFrom,
      replaced: this.runs !== this.agentRunNo,
      running: this.running,
      lines: (after) =>
        this.log.filter((l) => l.id > after).map((l) => `${l.tag}: ${l.text}`),
    });
  get runningElsewhere() {
    return this.running ? 0 : busyMinutes(this.args.model?.runningAt);
  }
  // the ▶ Run button: a second press within 8 seconds runs anyway
  run = async () => {
    if (this.running) return;
    const busy = this.runningElsewhere;
    if (busy && Date.now() - this.runAnyway > 8000) {
      this.runAnyway = Date.now();
      this.status = `This board is already running somewhere else (started ${busy} min ago). Two runs at once overwrite each other's cards; press Run again within a few seconds to run anyway.`;
      return;
    }
    this.runAnyway = 0;
    await this.startRun();
  };
  // when this screen last marked the board busy (runningAt), so a run only
  // clears its own mark, and a long run marks it again before it goes stale
  private busyMark = 0;
  private markBusy = () => {
    const now = new Date();
    this.args.model.runningAt = now;
    this.busyMark = now.getTime();
  };
  private stillBusy() {
    keepBusy(this.busyMark, Date.now(), this.markBusy);
  }
  private startRun = async () => {
    if (this.running) return;
    this.markBusy();
    this.runSteps = [];
    this.stepStats = {};
    this.ranHere = true;
    this.haltedAt = '';
    const startedAt = new Date();
    const keys = this.nodes.map((n) => n.key ?? '').filter(Boolean);
    // loop wires go back up the board, so they don't decide the order; nor
    // does the note on a loop's arrow (an intent wire between the same two
    // cards), which would otherwise close the loop into a cycle
    const loopWires = this.wires.filter((w) => w.mode === 'loop');
    const wires = this.wires
      .filter(
        (w) =>
          w.mode !== 'loop' &&
          !(
            w.mode === 'intent' &&
            loopWires.some((l) => l.from === w.from && l.to === w.to)
          ),
      )
      .map((w) => ({ from: w.from ?? '', to: w.to ?? '' }));
    // a "for each" frame runs as one step: the cards inside it, once per
    // thing in its list. Lines into or out of the cards inside count as the
    // frame's for the order
    const frames = this.nodes
      .map((n, i) => ({ key: n.key ?? '', i }))
      .filter(({ i }) => this.isEach(i))
      .map(({ key, i }) => ({ key, members: this.membersOf(i) }));
    const inFrame = new Map<string, string>();
    for (const f of frames) for (const m of f.members) inFrame.set(m, f.key);
    for (const w of wires) {
      w.from = inFrame.get(w.from) ?? w.from;
      w.to = inFrame.get(w.to) ?? w.to;
    }
    const { order, loop } = runOrder(keys, wires);
    for (const f of frames)
      if (!order.includes(f.key) && f.members.length) order.push(f.key);
    // a card that does work but isn't on any line still runs, on its own
    // (cards with no work of their own, like props and notes, are skipped)
    const alone = keys.filter(
      (k) =>
        !order.includes(k) &&
        !loop.includes(k) &&
        !inFrame.has(k) &&
        !this.nodes[this.indexOf(k)]?.skip &&
        typeof (this.subjectOf(this.indexOf(k)) as any)?.cascadeRun ===
          'function',
    );
    order.push(...alone);
    this.runOrder = order;
    this.heldFor = {};
    this.running = true;
    this.followPaused = false;
    this.pipClosed = false;
    this.logOpen = true;
    this.log = [];
    this.wireState = {};
    this.loopRound = {};
    this.stopAsked = false;
    if (this.args.model.fresh) this.args.model.fresh = false;
    this.nodeState = Object.fromEntries(
      order.concat(loop).map((k) => [k, 'queued']),
    );
    const started = performance.now();
    this.say(
      'info',
      `CARD CASCADE · run ${++this.runs} · ${order.length} cards, ${this.wires.length} wires`,
    );
    if (alone.length)
      this.say(
        'info',
        `${alone.map((k) => this.titleOfKey(k)).join(', ')} ${alone.length === 1 ? 'isn’t' : 'aren’t'} on any line, so ${alone.length === 1 ? 'it runs' : 'they run'} on ${alone.length === 1 ? 'its' : 'their'} own.`,
      );
    else if (!order.length && !loop.length)
      this.say(
        'info',
        this.nodes.some((n) => n.skip)
          ? 'Nothing to run: the cards that do work are set to Skip (turn it off in their ⚙).'
          : 'Nothing to run: no card here does work of its own, and there are no lines. Draw a line from one card to another to pass values along.',
      );
    await wait(350);
    let failed = false;
    if (loop.length) {
      this.say(
        'fail',
        `These cards feed each other in a loop: ${loop.map((k) => this.titleOfKey(k)).join(', ')}. Remove the wire that goes back and draw it again: a wire drawn back to an earlier card becomes a ↻ loop.`,
      );
      loop.forEach((k) => this.setNode(k, 'failed'));
      failed = true;
    }
    const loops = this.wires
      .map((w, i) => ({ w, i }))
      .filter(({ w }) => w.mode === 'loop');
    // what each loop repeats, on the board as it runs (a loop aimed at a card
    // inside a frame repeats the frame), and the rounds each step runs in.
    // "only at the end": a card after a loop's start that waits for the loop
    // to finish, then runs once. What it feeds waits with it, so nothing
    // reads its result before it's made
    const plan = loopPlan(
      order,
      wires,
      loops.map(({ w }) => ({ to: w.to ?? '', rounds: this.roundsOf(w) })),
      {
        frameOf: (k) => inFrame.get(k) ?? k,
        onlyAtEnd: (k) => !!this.nodes[this.indexOf(k)]?.atEnd,
      },
    );
    const atEnd = plan.atEnd;
    this.carried = {};
    // one step: a "for each" frame runs its cards once per thing in its list,
    // in every pass (the first, a loop's rounds and the end), in that pass's
    // round
    const step = (key: string, at: RunAt) => {
      const frame = frames.find((f) => f.key === key);
      return frame ? this.runEach(frame, at) : this.runStep(key, at);
    };
    for (const key of failed ? [] : order) {
      if (this.stopAsked) {
        failed = true;
        break;
      }
      if (atEnd.has(key)) continue;
      if (!(await step(key, plan.first(key)))) {
        failed = true;
        break;
      }
    }
    // each loop: carry its value back and repeat what follows, until its
    // from-card says stop or it runs out of rounds
    for (const [li, { w, i }] of (failed ? [] : loops).entries()) {
      const max = this.roundsOf(w);
      const body = plan.bodies[li];
      const notes = [this.roundNote(w)].filter(Boolean);
      let round = 1;
      let why = '';
      this.loopRound = { ...this.loopRound, [i]: 1 };
      for (;;) {
        const src = this.subjectOf(this.indexOf(w.from)) as any;
        if (this.stopAsked) {
          failed = true;
          break;
        }
        if (w.until && src?.[w.until]) {
          why = `${this.titleOfKey(w.from)} says “${fieldLabel(w.until)}”`;
          break;
        }
        if (round >= max) {
          why = `it reached ${max} round${max === 1 ? '' : 's'}`;
          break;
        }
        round++;
        this.loopRound = { ...this.loopRound, [i]: round };
        this.say(
          'info',
          `↻ Round ${round} of ${max}: ${fieldLabel(w.fromPort ?? '')} goes back to ${this.titleOfKey(w.to)}`,
        );
        body.forEach((k) => this.setNode(k, 'queued'));
        this.wires.forEach((v, j) => {
          if (body.includes(v.to ?? '')) this.setWire(j, '');
        });
        for (const k of body) {
          if (this.stopAsked || !(await step(k, { round, rounds: max }))) {
            failed = true;
            break;
          }
        }
        if (failed) break;
        const note = this.roundNote(w);
        if (note) notes.push(note);
      }
      if (failed) break;
      this.setWire(i, 'done');
      this.say(
        'info',
        `↻ Stopped after ${round} round${round === 1 ? '' : 's'}: ${why}`,
      );
      this.logActivity(
        'board',
        `The loop ${this.titleOfKey(w.from)} → ${this.titleOfKey(w.to)} ran ${round} round${round === 1 ? '' : 's'}${notes.length ? ` (${notes.join(' → ')})` : ''} and stopped because ${why}.`,
        `${w.from}>${w.to}`,
      );
    }
    for (const key of failed ? [] : order.filter((k) => atEnd.has(k))) {
      if (this.stopAsked || !(await step(key, { round: 1, rounds: 1 }))) {
        failed = true;
        break;
      }
    }
    this.eachNow = {};
    const secs = ((performance.now() - started) / 1000).toFixed(1);
    this.say(
      this.haltedAt && !this.stopAsked ? 'held' : failed ? 'fail' : 'info',
      this.stopAsked
        ? `Stopped by you after ${secs}s`
        : this.haltedAt
          ? `Held at ${this.haltedAt} after ${secs}s`
          : failed
            ? `Stopped after ${secs}s`
            : `Finished in ${secs}s`,
    );
    if (this.hasGoods && !failed)
      this.say('info', 'Goods wires move stock when you Simulate');
    if (this.stopAsked) this.status = '';
    this.sayRunCost();
    this.running = false;
    // clear the busy mark only if it's still this run's: a run started
    // elsewhere meanwhile (Run anyway) keeps its own
    const mark = this.args.model.runningAt as unknown;
    if (
      !mark ||
      (mark instanceof Date ? mark.getTime() : Date.parse(String(mark))) ===
        this.busyMark
    )
      this.args.model.runningAt = undefined;
    // the green "done" outlines fade a moment after the run ends, so a
    // finished board doesn't look like it's still going (red and amber stay)
    const thisRun = this.runs;
    setTimeout(() => {
      if (this.running || this.runs !== thisRun) return;
      this.nodeState = Object.fromEntries(
        Object.entries(this.nodeState).filter(
          ([, v]) => v !== 'done' && v !== 'queued',
        ),
      );
    }, 3000);
    void this.saveRunRecord(
      startedAt,
      (performance.now() - started) / 1000,
      this.stopAsked
        ? 'stopped'
        : this.haltedAt
          ? 'held'
          : failed
            ? 'failed'
            : 'finished',
    );
    window.setTimeout(() => {
      if (!this.running) {
        this.caption = '';
        this.loopRound = {};
      }
    }, 4000);
  };

  // ---- run stats: how long each step took and what its AI calls cost --------

  // totals per node for this run (a looped card's rounds add up): the badges
  @tracked stepStats: Record<string, StepTotals> = {};
  // every step of this run, in order: becomes the run record
  private runSteps: RunStep[] = [];

  // what a card's work gets: the run's context, plus `usage(reply)`, which an
  // AI call hands its OpenRouter reply to so its tokens and cost are counted
  private envFor(at: { round: number; rounds: number }, stat: Stat) {
    return {
      commandContext: (this.args.context as any)?.commandContext,
      store: (this.args.context as any)?.store,
      // opens a card or file in a stack beside the board (Show card / Show
      // file use it so the board stays on screen mid-run)
      viewCard:
        (this.args as any).viewCard ??
        (this.args.context as any)?.actions?.viewCard,
      round: at.round,
      rounds: at.rounds,
      say: (text: string) => this.say('info', `  ${text}`),
      usage: (reply: any) => addUsage(stat, reply),
    };
  }
  private recordStep(
    key: string,
    title: string,
    round: number,
    began: number,
    stat: Stat,
    skipped = false,
  ) {
    const total = (performance.now() - began) / 1000;
    const show = Math.max(0, total - stat.work - stat.save - stat.wait);
    this.runSteps.push(
      new RunStep({
        key,
        title,
        round,
        work: round3(stat.work),
        save: round3(stat.save),
        show: round3(show),
        wait: round3(stat.wait),
        madeCards: (stat.madeThings ?? []).filter(
          (t): t is CardDef => t instanceof CardDef,
        ),
        madeFiles: (stat.madeThings ?? []).filter(
          (t): t is FileDef => t instanceof FileDef,
        ),
        // only what couldn't be opened stays as a path
        made:
          (stat.made ?? [])
            .filter((f) => !this.opened(f, stat.madeThings))
            .map((f) => this.shortPath(f))
            .join('\n') || null,
        calls: stat.calls,
        tokensIn: stat.tokensIn,
        tokensOut: stat.tokensOut,
        cost: stat.cost,
        models: [...stat.models].join(', '),
        skipped,
      }),
    );
    if (skipped) return;
    const was = this.stepStats[key];
    this.stepStats = {
      ...this.stepStats,
      [key]: {
        busy: (was?.busy ?? 0) + stat.work + stat.save,
        tokens: (was?.tokens ?? 0) + stat.tokensIn + stat.tokensOut,
        cost: (was?.cost ?? 0) + stat.cost,
        rounds: (was?.rounds ?? 0) + 1,
      },
    };
  }
  // every file in the workspace (its _mtimes list), or null if it can't be read
  private async workspaceFiles(): Promise<Set<string> | null> {
    const realm = (this.args.model as any)?.[realmURL]?.href;
    if (!realm) return null;
    try {
      const res = await fetch(`${realm}_mtimes`, {
        headers: { Accept: 'application/vnd.api+json' },
      });
      if (!res.ok) return null;
      const j = await res.json();
      return new Set(Object.keys(j?.data?.attributes?.mtimes ?? {}));
    } catch {
      return null;
    }
  }
  // files this step added: the workspace's list against the one from before
  // it ran, plus any card it links (a card it just made can still be on its
  // way to the list). When something new turned up, more may be landing, so
  // look once more a moment later.
  private async newFiles(
    before: Set<string>,
    card: unknown,
  ): Promise<string[]> {
    const found = new Set<string>();
    const look = async () => {
      const after = await this.workspaceFiles();
      for (const f of after ?? []) if (!before.has(f)) found.add(f);
    };
    await look();
    for (const id of linkedIds(card)) {
      const file = id.endsWith('.json') ? id : `${id}.json`;
      if (!before.has(file) && this.inThisWorkspace(file)) found.add(file);
    }
    if (found.size) {
      await wait(800);
      await look();
    }
    return [...found];
  }
  private inThisWorkspace(url: string) {
    const realm = (this.args.model as any)?.[realmURL]?.href ?? '';
    return !!realm && url.startsWith(realm);
  }
  // the cards and files at these addresses, for the run record's links
  private async openAll(urls: string[]) {
    const store = (this.args.context as any)?.store;
    const out: (CardDef | FileDef)[] = [];
    for (const url of urls) {
      try {
        const isCard = /\.json$/i.test(url);
        const thing = await store?.get?.(
          isCard ? url.replace(/\.json$/i, '') : url,
        );
        if (thing instanceof CardDef || thing instanceof FileDef)
          out.push(thing);
      } catch {
        // stays a path in the record
      }
    }
    return out;
  }
  private opened(url: string, things: (CardDef | FileDef)[] | undefined) {
    const bare = url.replace(/\.json$/i, '');
    return (things ?? []).some(
      (t) => (t as any).id === url || (t as any).id === bare,
    );
  }
  private shortPath(url: string) {
    const realm = (this.args.model as any)?.[realmURL]?.href ?? '';
    return realm && url.startsWith(realm) ? url.slice(realm.length) : url;
  }
  // a person said no at this card (a Checkpoint): the run was held, not broken
  private haltedAt = '';
  // set once this board runs here; until then the badges come from the saved last run
  @tracked ranHere = false;
  // the last run's steps, added up per card the way a live run adds them
  get savedStats(): Record<string, StepTotals> {
    const steps: any[] = (this.args.model?.lastRun as any)?.steps ?? [];
    const out: Record<string, StepTotals> = {};
    for (const st of steps) {
      if (!st?.key || st.skipped) continue;
      const was = out[st.key];
      out[st.key] = {
        busy: (was?.busy ?? 0) + (st.work ?? 0) + (st.save ?? 0),
        tokens: (was?.tokens ?? 0) + (st.tokensIn ?? 0) + (st.tokensOut ?? 0),
        cost: (was?.cost ?? 0) + (st.cost ?? 0),
        rounds: (was?.rounds ?? 0) + 1,
      };
    }
    return out;
  }
  // the badges show this run's numbers, or, on a board just opened, the last run's
  get shownStats(): Record<string, StepTotals> {
    return this.ranHere ? this.stepStats : this.savedStats;
  }
  get showingSaved() {
    return !this.ranHere && Object.keys(this.savedStats).length > 0;
  }
  get statTitle() {
    if (!this.showingSaved)
      return 'This run: time the card spent working and saving, and the AI tokens it used';
    const at = (this.args.model?.lastRun as any)?.startedAt;
    const when = at ? new Date(at).toLocaleString() : 'the last run';
    return `Last run (${when}): time the card spent working and saving, and the AI tokens it used`;
  }
  // the whole last run in one line, on the ⏱ button: "3m 10s · 953k tokens · $0.74"
  get lastRunSummary() {
    const rec: any = this.args.model?.lastRun;
    const steps: any[] = rec?.steps ?? [];
    if (!rec || !steps.length) return '';
    const secs = Number(rec.seconds) || 0;
    const time =
      secs >= 60
        ? `${Math.floor(secs / 60)}m ${Math.round(secs % 60)}s`
        : `${secs.toFixed(1)}s`;
    const tokens = steps.reduce(
      (t, st) => t + (st?.tokensIn ?? 0) + (st?.tokensOut ?? 0),
      0,
    );
    const cost = steps.reduce((t, st) => t + (st?.cost ?? 0), 0);
    return [
      time,
      tokens ? `${tokenText(tokens)} tokens` : '',
      cost > 0 ? `$${cost < 0.01 ? cost.toFixed(4) : cost.toFixed(2)}` : '',
    ]
      .filter(Boolean)
      .join(' · ');
  }
  // the badge under a card after a run: "12.4s · 3.1k tokens"
  statFor = (key: string | undefined) => {
    const t = this.shownStats[key ?? ''];
    if (!t) return '';
    return [
      `${t.busy.toFixed(1)}s`,
      t.tokens ? `${tokenText(t.tokens)} tokens` : '',
      t.rounds > 1 ? `${t.rounds} rounds` : '',
    ]
      .filter(Boolean)
      .join(' · ');
  };
  // the step that took longest in this run gets a warmer badge
  isSlowest = (key: string | undefined) => {
    const all = Object.entries(this.shownStats);
    if (all.length < 2 || !key) return false;
    const top = all.reduce((a, b) => (b[1].busy > a[1].busy ? b : a));
    return top[0] === key && top[1].busy >= 1;
  };
  private sayRunCost() {
    const all = Object.entries(this.stepStats);
    if (!all.length) return;
    const busy = all.reduce((t, [, v]) => t + v.busy, 0);
    const tokens = all.reduce((t, [, v]) => t + v.tokens, 0);
    const cost = all.reduce((t, [, v]) => t + v.cost, 0);
    const [topKey, top] = all.reduce((a, b) => (b[1].busy > a[1].busy ? b : a));
    this.say(
      'info',
      `⏱ Work ${busy.toFixed(1)}s` +
        (tokens ? ` · ${tokenText(tokens)} tokens` : '') +
        (cost > 0
          ? ` · $${cost < 0.01 ? cost.toFixed(4) : cost.toFixed(2)}`
          : '') +
        ` · slowest: ${this.titleOfKey(topKey)} ${top.busy.toFixed(1)}s (${Math.round((top.busy / Math.max(busy, 0.001)) * 100)}%)`,
    );
  }
  // one record card per run, linked from the board's lastRun
  // run records save one after another, so each links to the one before it
  // even when a second run ends before the first record is saved
  private recordQueue: Promise<void> = Promise.resolve();
  private saveRunRecord(startedAt: Date, seconds: number, outcome: string) {
    const ctx = (this.args.context as any)?.commandContext;
    const realm = (this.args.model as any)?.[realmURL]?.href;
    if (!ctx || !realm || !this.runSteps.length) return this.recordQueue;
    // this run's steps, taken now: the next run starts a new list
    const steps = this.runSteps;
    this.recordQueue = this.recordQueue.then(async () => {
      const record = new CascadeRun({
        board: this.args.model,
        previous: this.args.model?.lastRun ?? null,
        startedAt,
        seconds: round3(seconds),
        outcome,
        steps,
      } as any);
      try {
        await new SaveCardCommand(ctx).execute({ card: record, realm } as any);
        this.args.model.lastRun = record;
      } catch (e: any) {
        this.say('info', `The run record wasn’t saved: ${shortError(e)}`);
      }
    });
    return this.recordQueue;
  }
  // the link may still be loading, so open the record by its address
  openLastRun = async () => {
    const rec: any = this.args.model?.lastRun;
    const id: string | undefined = rec?.id;
    if (!id) return;
    const viewCard = (this.args.context as any)?.actions?.viewCard;
    try {
      if (rec && typeof viewCard === 'function') {
        await viewCard(rec, 'isolated');
        return;
      }
    } catch (e) {
      console.log('[cascade] viewCard failed', e);
    }
    const ctx = (this.args.context as any)?.commandContext;
    if (ctx)
      await new ShowCardCommand(ctx)
        .execute({ cardId: id, format: 'isolated' } as any)
        .catch((e: any) => console.log('[cascade] show failed', e));
  };

  // ■ Stop: the card that's working finishes, then the run stops
  @tracked stopAsked = false;
  stopRun = () => {
    this.stopAsked = true;
    this.status = 'Stopping after the card that’s working now…';
  };

  // run one card: bring in what its wires carry, let it do its work, save it.
  // A loop wire only carries from round 2 on.
  // a "for each" frame: its list (typed in it, or wired in), then the cards
  // inside it in their own order, once for each thing in the list
  private async runEach(frame: { key: string; members: string[] }, at: RunAt) {
    const fi = this.indexOf(frame.key);
    const title = this.titleFor(fi);
    const line = this.say('run', `↻ ${title}`);
    this.setNode(frame.key, 'running');
    if (at.round === 1 && this.nodes[fi]?.explain)
      await this.narrate(this.nodes[fi]?.explain);
    const items: { item: string; card?: CardDef }[] = [];
    const ins = this.portsFor(fi).ins;
    for (const { w, i } of frameListWires(this.wires, frame, at)) {
      const port = ins.find((p) => p.name === w.toPort);
      if (!port) continue;
      this.setWire(i, 'flow');
      await wait(420);
      const v = this.valueFor(w, port);
      if (port.kind === 'cards')
        for (const c of (v as unknown[]) ?? [])
          if (c instanceof CardDef)
            items.push({ item: titleOfCard(c), card: c });
      if (port.kind === 'text')
        for (const t of String(v ?? '').split('\n'))
          if (t.trim()) items.push({ item: t.trim() });
      this.setWire(i, 'done');
    }
    if (!items.length)
      for (const t of String(this.nodes[fi]?.note ?? '').split('\n'))
        if (t.trim()) items.push({ item: t.trim() });
    if (!items.length) {
      this.amend(
        line,
        'fail',
        `${title}: its list is empty (type one thing per line in it, or wire a list in)`,
      );
      this.setNode(frame.key, 'failed');
      return false;
    }
    // the cards inside, in the order their own lines give
    const inner = new Set(frame.members);
    const { order: innerOrder, loop: innerLoop } = runOrder(
      frame.members,
      this.wires
        .filter(
          (w) =>
            w.mode !== 'loop' &&
            inner.has(w.from ?? '') &&
            inner.has(w.to ?? ''),
        )
        .map((w) => ({ from: w.from ?? '', to: w.to ?? '' })),
    );
    // cards inside that feed each other in a circle have no order to run
    // in: the frame stops, as the board does for a circle outside a frame
    if (innerLoop.length) {
      this.amend(
        line,
        'fail',
        `${title}: these cards feed each other in a loop: ${innerLoop.map((k) => this.titleOfKey(k)).join(', ')}. Remove the wire that goes back.`,
      );
      innerLoop.forEach((k) => this.setNode(k, 'failed'));
      this.setNode(frame.key, 'failed');
      return false;
    }
    const rest = frame.members
      .filter((k) => !innerOrder.includes(k) && !innerLoop.includes(k))
      .sort(
        (a, b) =>
          (this.nodes[this.indexOf(a)]?.x ?? 0) -
          (this.nodes[this.indexOf(b)]?.x ?? 0),
      );
    const members = [...innerOrder, ...rest].filter((k) => {
      const i = this.indexOf(k);
      return !this.isNote(i);
    });
    this.amend(
      line,
      'run',
      `↻ ${title}: ${items.length} thing${items.length === 1 ? '' : 's'}`,
    );
    for (const [n, it] of items.entries()) {
      if (this.stopAsked) return false;
      this.eachNow = {
        ...this.eachNow,
        [frame.key]: { ...it, number: n + 1, of: items.length },
      };
      this.say('info', `↻ ${n + 1} of ${items.length}: ${it.item}`);
      members.forEach((k) => this.setNode(k, 'queued'));
      this.wires.forEach((v, j) => {
        if (inner.has(v.to ?? '')) this.setWire(j, '');
      });
      // which thing this is, for what its cards carry between rounds
      const thing = `${frame.key}|${it.card?.id ?? it.item}`;
      for (const k of members) {
        const card = this.subjectOf(this.indexOf(k));
        if (at.round > 1) bringCarried(this.carried, `${k}|${thing}`, card);
        if (this.stopAsked || !(await this.runStep(k, frameAt(at, n))))
          return false;
        keepCarried(this.carried, `${k}|${thing}`, card);
      }
    }
    this.amend(
      line,
      'ok',
      `↻ ${title}: went through ${items.length} thing${items.length === 1 ? '' : 's'}`,
    );
    this.setNode(frame.key, 'done');
    this.logActivity(
      'board',
      `${title} ran the cards inside it ${items.length} time${items.length === 1 ? '' : 's'}: ${items
        .map((x) => x.item)
        .slice(0, 6)
        .join(', ')}${items.length > 6 ? '…' : ''}.`,
      frame.key,
    );
    return true;
  }

  private async runStep(key: string, at: RunAt) {
    // a long run marks the board busy again as it goes, not only while a
    // Checkpoint waits
    this.stillBusy();
    const idx = this.indexOf(key);
    let card = this.subjectOf(idx);
    const title = this.titleFor(idx);
    const began = performance.now();
    const stat = newStat();
    if (this.nodes[idx]?.skip) {
      // skipped: nothing changes in it, so what it holds goes on down the lines
      this.say(
        'info',
        `${title}  ⤼ skipped: the cards after it use what it already has`,
      );
      this.recordStep(key, title, at.round, began, stat, true);
      this.setNode(key, 'skipped');
      return true;
    }
    // a note does no work: arrows through it (a "then", or a step that isn't
    // built yet) only set the order, so the run passes over it
    if (this.isNote(idx)) return true;
    // after a card that waits for its files: this one waits too
    if (this.heldFor[key]) {
      this.say('info', `${title}  ⏳ waits for ${this.heldFor[key]}`);
      this.recordStep(key, title, at.round, began, stat, true);
      this.setNode(key, 'waits');
      return true;
    }
    if (this.nodes[idx]?.waitsForFiles) {
      const missing = this.wires
        .filter((w) => w.to === key && w.mode !== 'intent')
        .map((w) => this.indexOf(w.from))
        // a slot named "(optional)" can stay empty
        .filter(
          (i) =>
            i >= 0 &&
            this.isEmpty(i) &&
            !/\boptional\b/i.test(this.titleFor(i)),
        )
        .map((i) => this.titleFor(i));
      if (missing.length) {
        const what = [...new Set(missing)].join(', ');
        for (const k of this.downstream(key, this.runOrder))
          if (k !== key && !this.heldFor[k]) this.heldFor[k] = `${title}`;
        this.say(
          'info',
          `${title}  ⏳ waiting for files: ${what}. It and the cards after it run once they’re dropped in.`,
        );
        this.recordStep(key, title, at.round, began, stat, true);
        this.setNode(key, 'waits');
        return true;
      }
    }
    // a file node with a wire into it holds what that wire brings this run,
    // before it passes anything on (a copy without results left it empty; a
    // run before left last time's file in it)
    const fileNode = this.nodes[idx];
    const fileWire =
      fileNode && !fileNode.card && (fileNode.file || this.isEmpty(idx))
        ? fileWireInto(this.wires, key, at)
        : undefined;
    if (fileNode && fileWire) {
      let brought: unknown;
      try {
        brought = this.valueFor(fileWire, {
          name: 'file',
          kind: 'file',
          computed: false,
          self: true,
        });
      } catch {
        // what the wire carries isn't a file
        brought = null;
      }
      const file = wiredFile(brought);
      if (!file || !this.same(fileNode.file, file)) fileNode.file = file as any;
      // the step now runs on the file it was just given
      card = this.subjectOf(idx);
      const fromIdx = this.indexOf(fileWire.from);
      if (!file && !this.isEmpty(fromIdx)) {
        // the step before made no file this time: the one it made last
        // time isn't passed on in its place
        this.say(
          'fail',
          `${title}: ${this.titleOfKey(fileWire.from)} gave no file this time, so nothing goes on from here`,
        );
        this.setNode(key, 'failed');
        return false;
      }
    }
    // an empty slot (nothing dropped in yet) passes nothing on; the steps
    // after it decide whether they can do without it
    if (this.isEmpty(idx)) {
      this.say('info', `${title}  · empty: nothing to pass on`);
      this.setNode(key, 'skipped');
      return true;
    }
    this.setNode(key, 'running');
    const line = this.say('run', title);
    if (at.round === 1 && !at.quiet)
      await this.narrate(this.nodes[idx]?.explain);
    if (!card && !this.isGroup(idx)) {
      this.amend(line, 'fail', `${title}: it isn’t loaded`);
      this.setNode(key, 'failed');
      return false;
    }
    // goods only move when simulating
    const incoming = this.wires
      .map((w, i) => ({ w, i }))
      .filter(({ w, i }) => takesWire(w, key, at) && !this.isGoods(i));
    let changed = false;
    const held: Record<string, unknown> = {};
    try {
      for (const { w, i } of incoming) {
        this.setWire(i, 'flow');
        await wait(w.mode === 'loop' ? 700 : 420);
        if (w.mode === 'part') {
          // a part: it's already in the card, so just show it arriving
          await this.narrate(w.explain);
          this.setWire(i, 'done');
          continue;
        }
        const srcIdx = this.indexOf(w.from);
        const src = this.subjectOf(srcIdx) as any;
        const port = this.portsFor(idx).ins.find((p) => p.name === w.toPort);
        if (!src && !this.isEach(srcIdx) && this.isEmpty(srcIdx)) {
          this.setWire(i, 'done');
          continue;
        }
        if (!src && !this.isEach(srcIdx))
          throw new Error(`${this.titleOfKey(w.from)} isn’t loaded`);
        if (!port || !w.toPort)
          throw new Error(`${title} has no input “${w.toPort}”`);
        const value = this.valueFor(w, port);
        if (port.virtual) {
          held[port.name] = value;
          if (at.round === 1 && !at.quiet) await this.narrate(w.explain);
          this.setWire(i, 'done');
          continue;
        }
        if (port.self) {
          // a file node shows the file that arrives; files are never overwritten
          const n = this.nodes[idx];
          if (n && value instanceof FileDef && !this.same(n.file, value))
            n.file = value;
        } else if (!this.same((card as any)[w.toPort], value)) {
          if (port.nested)
            throw new Error(
              `${title} keeps its “${w.toPort}” itself; mark this wire as a part`,
            );
          (card as any)[w.toPort] = port.rich
            ? new RichMarkdownField({ content: (value as string) ?? '' })
            : value;
          changed = true;
        }
        if (at.round === 1 && !at.quiet) await this.narrate(w.explain);
        this.setWire(i, 'done');
      }
      await wait(incoming.length ? 260 : 380);
      // changes arrived on ✎ rewrite: the board rewrites the card's own code
      let rewrote = '';
      if (
        typeof held.rewrite === 'string' &&
        held.rewrite.trim() &&
        card instanceof CardDef
      ) {
        const t0 = performance.now();
        this.amend(line, 'run', `${title}  ✎ rewriting its code…`);
        const r = await rewriteInPlace(
          this.envFor(at, stat),
          card,
          held.rewrite,
          held.rewriteModel as any,
          (held.rewriteSkills as any[]) ?? [],
        );
        stat.work += (performance.now() - t0) / 1000;
        rewrote = `  · ✎ ${r.ok ? `rewritten by ${r.by}` : 'kept its code'} in ${((performance.now() - t0) / 1000).toFixed(1)}s`;
        if (r.notes) this.say('info', `  ${r.notes}`);
      }
      // a card that does work (an image generator…) does it now
      const work = (card as any)?.cascadeRun;
      let took = '';
      // what's in the workspace before it works, to see what it leaves behind
      const before =
        typeof work === 'function' ? await this.workspaceFiles() : null;
      if (typeof work === 'function') {
        const t0 = performance.now();
        this.amend(line, 'run', `${title}  working…`);
        try {
          await work.call(card, this.envFor(at, stat));
        } catch (e) {
          // a card that failed has usually cleared what it held (a request
          // that failed shows no answer): save that too, so reopening it
          // doesn't bring back the last good run's results
          if (card instanceof CardDef)
            await new SaveCardCommand(
              (this.args.context as any)?.commandContext,
            )
              .execute({ card, realm: (card as any)[realmURL]?.href } as any)
              .catch(() => undefined);
          throw e;
        }
        stat.work += (performance.now() - t0) / 1000;
        took = `  · ${((performance.now() - t0) / 1000).toFixed(1)}s${stat.calls ? ` · ${tokenText(stat.tokensIn + stat.tokensOut)} tokens` : ''}`;
      }
      // the board only saves itself, so a card that changed is saved here
      let saved = '';
      if ((changed || typeof work === 'function') && card instanceof CardDef) {
        const t0 = performance.now();
        try {
          await new SaveCardCommand(
            (this.args.context as any)?.commandContext,
          ).execute({ card, realm: (card as any)[realmURL]?.href } as any);
        } catch (e: any) {
          saved = `  (not saved: ${shortError(e)})`;
        }
        stat.save += (performance.now() - t0) / 1000;
      }
      // a card that needs a person (a Checkpoint) holds the run here until
      // they decide, from this screen or anyone else's
      let waited = '';
      const waiting = (card as any)?.cascadeWaiting;
      if (typeof waiting === 'function') {
        let why = String(waiting.call(card) ?? '');
        if (why) {
          const t0 = performance.now();
          this.setNode(key, 'waiting');
          const waitLine = this.say('info', `  ⏸ ${why}`);
          this.caption = `⏸ ${why}`;
          this.onWait?.(`${title}: ${why}`);
          this.amend(line, 'run', `${title}  ⏸ waiting for a person…`);
          let looks = 0;
          while (why && !this.stopAsked) {
            await wait(1000);
            // still busy: another tab mustn't start the same steps meanwhile
            this.stillBusy();
            // a decision made on someone else's screen: the card reads it
            if (
              ++looks % 3 === 0 &&
              typeof (card as any)?.cascadeRefresh === 'function'
            )
              await (card as any).cascadeRefresh().catch(() => undefined);
            why = String(waiting.call(card) ?? '');
          }
          this.caption = '';
          // decided: the card's own line says who and how long, so the
          // "waiting for…" line goes
          this.log = this.log.filter((l) => l.id !== waitLine);
          const secs = (performance.now() - t0) / 1000;
          stat.wait += secs;
          if (this.stopAsked)
            throw new Error('stopped while it waited for a person');
          waited = `  · waited ${secs < 90 ? `${Math.round(secs)}s` : `${Math.round(secs / 60)} min`}`;
          this.setNode(key, 'running');
        }
      }
      // ...and a person can say no: the run stops here, on purpose
      const halt =
        typeof (card as any)?.cascadeHalt === 'function'
          ? String((card as any).cascadeHalt() ?? '')
          : '';
      if (halt) {
        this.amend(line, 'held', `${title}  ⏸ ${halt}${waited}`);
        this.say(
          'info',
          `  The cards after ${title} don’t run until this is sorted and the board runs again.`,
        );
        this.recordStep(key, title, at.round, began, stat);
        this.setNode(key, 'halted');
        this.haltedAt = title;
        return false;
      }
      // side products: files that weren't in the workspace before this step
      if (before) {
        const made = await this.newFiles(before, card);
        if (made.length) {
          stat.made = made;
          stat.madeThings = await this.openAll(made.slice(0, 40));
          const shown = made.slice(0, 4).map((f) => this.shortPath(f));
          this.say(
            'info',
            `  ✚ left behind ${made.length} new file${made.length === 1 ? '' : 's'}: ${shown.join(', ')}${made.length > 4 ? ` and ${made.length - 4} more` : ''}`,
          );
        }
      }
      const said =
        typeof (card as any)?.cascadeSummary === 'function'
          ? (card as any).cascadeSummary()
          : '';
      this.amend(
        line,
        'ok',
        (incoming.length
          ? `${title}  ← ${incoming.map(({ w }) => this.portLabel(key, w.toPort, 'in')).join(', ')}`
          : `${title}  (start)`) +
          rewrote +
          took +
          saved +
          waited +
          (said ? `  · ${said}` : ''),
      );
      this.recordStep(key, title, at.round, began, stat);
      this.setNode(key, 'done');
      // run once: from now on Run keeps this result
      const node = this.nodes[idx];
      if (node?.once && !node.skip) {
        node.skip = true;
        this.say(
          'info',
          `  ⤼ ${title} runs once: Skip is on now (untick it in ⚙ to run it again)`,
        );
      }
      return true;
    } catch (err: any) {
      this.amend(line, 'fail', `${title}: ${err?.message ?? err}`);
      this.recordStep(key, title, at.round, began, stat);
      this.setNode(key, 'failed');
      for (const { i } of incoming) {
        if (this.wireState[i] === 'flow') this.setWire(i, 'failed');
      }
      return false;
    }
  }

  // a step with something to say: shown as a caption and logged, held long
  // enough to read
  @tracked caption = '';
  private async narrate(text: string | undefined | null) {
    const t = (text ?? '').trim();
    if (!t) return;
    this.caption = t;
    this.say('info', `  ${t}`);
    await wait(Math.min(4200, 1100 + t.length * 32));
  }

  closeLog = () => {
    this.logOpen = false;
  };
  openLog = () => {
    this.logOpen = true;
  };

  // ---- live wires --------------------------------------------------------------
  // A few times a second, an output that differs from its input flows across
  // (the wire flashes) and the card is saved; changes ripple one step per
  // check. Slow work (cascadeRun) waits for ▶ Run.

  private pulseTimers: Record<number, number> = {};
  private liveSaveTimers = new Map<CardDef, number>();

  get isLive() {
    return !!this.args.model?.liveWires;
  }
  toggleLive = () => {
    this.args.model.liveWires = !this.isLive;
    this.status = this.isLive
      ? 'Live wires on: changes flow down the wires as you make them.'
      : '';
  };

  private same(a: unknown, b: unknown) {
    if (a === b) return true;
    if (
      (a === null || a === undefined || a === '') &&
      (b === null || b === undefined || b === '')
    )
      return true;
    if (a instanceof RichMarkdownField || b instanceof RichMarkdownField) {
      const text = (v: unknown) =>
        v instanceof RichMarkdownField ? (v.content ?? '') : String(v ?? '');
      return text(a) === text(b);
    }
    const id = (v: any) =>
      v && typeof v === 'object' ? (v.id ?? v.url ?? null) : undefined;
    if (Array.isArray(a) || Array.isArray(b)) {
      const ids = (v: unknown) =>
        (Array.isArray(v) ? v : v ? [v] : []).map((x) => id(x) ?? x).join('|');
      return ids(a) === ids(b);
    }
    return id(a) !== undefined && id(a) !== null && id(a) === id(b);
  }

  private pulse(i: number) {
    this.setWire(i, 'pulse');
    clearTimeout(this.pulseTimers[i]);
    this.pulseTimers[i] = window.setTimeout(() => {
      if (this.wireState[i] === 'pulse') this.setWire(i, '');
    }, 700);
  }

  private saveLater(card: CardDef) {
    clearTimeout(this.liveSaveTimers.get(card));
    this.liveSaveTimers.set(
      card,
      window.setTimeout(() => {
        this.liveSaveTimers.delete(card);
        new SaveCardCommand((this.args.context as any)?.commandContext)
          .execute({ card, realm: (card as any)[realmURL]?.href } as any)
          .catch(() => undefined);
      }, 1200),
    );
  }

  // the value an input should get from wire w: a list input gathers the cards
  // from every (copying) wire into it, in wire order
  private valueFor(w: Wire, inPort: Port) {
    if (inPort.kind === 'cards' || inPort.kind === 'files') {
      const all: unknown[] = [];
      for (const v of this.wires) {
        if (v.to !== w.to || v.toPort !== w.toPort || v.mode === 'part')
          continue;
        const si = this.indexOf(v.from);
        const op = this.portsFor(si).outs.find((p) => p.name === v.fromPort);
        all.push(
          ...(((coerce(
            readPort(this.subjectOf(si), op),
            inPort.kind,
          ) as unknown[]) ?? []) as unknown[]),
        );
      }
      return all;
    }
    const si = this.indexOf(w.from);
    if (this.isEach(si)) {
      const now = this.eachNow[w.from ?? ''];
      const v =
        w.fromPort === 'card'
          ? now?.card
          : w.fromPort === 'number'
            ? now?.number
            : now?.item;
      return coerce(v ?? null, inPort.kind);
    }
    const op = this.portsFor(si).outs.find((p) => p.name === w.fromPort);
    return coerce(readPort(this.subjectOf(si), op), inPort.kind);
  }

  private liveTick = () => {
    if (!this.isLive || this.running || this.gesture) return;
    this.wires.forEach((w, i) => {
      try {
        if (w.mode === 'part' || w.mode === 'loop' || this.isGoods(i)) return;
        const srcIdx = this.indexOf(w.from);
        const dstIdx = this.indexOf(w.to);
        const src = this.subjectOf(srcIdx) as any;
        const dst = this.subjectOf(dstIdx) as any;
        if (!src || !dst) return;
        const outPort = this.portsFor(srcIdx).outs.find(
          (p) => p.name === w.fromPort,
        );
        const inPort = this.portsFor(dstIdx).ins.find(
          (p) => p.name === w.toPort,
        );
        if (!outPort || !inPort || inPort.nested || inPort.virtual) return;
        const value = this.valueFor(w, inPort);
        if (inPort.self) {
          const n = this.nodes[dstIdx];
          if (n && value instanceof FileDef && !this.same(n.file, value)) {
            n.file = value;
            this.pulse(i);
          }
          return;
        }
        const current = dst[w.toPort ?? ''];
        if (this.same(current, value)) return;
        dst[w.toPort ?? ''] = inPort.rich
          ? new RichMarkdownField({ content: (value as string) ?? '' })
          : value;
        this.pulse(i);
        if (dst instanceof CardDef) this.saveLater(dst);
      } catch {
        // a value that doesn't fit waits for ▶ Run to report it
      }
    });
  };

  liveLoop = modifier(() => {
    const timer = window.setInterval(this.liveTick, 250);
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && this.openBundle && !this.presenting)
        this.openBundle = null;
    };
    window.addEventListener('keydown', onKey);
    window.addEventListener('paste', this.onPaste);
    return () => {
      window.clearInterval(timer);
      window.removeEventListener('keydown', onKey);
      window.removeEventListener('paste', this.onPaste);
    };
  });

  // ---- the show ------------------------------------------------------------------

  get stageIdx() {
    // another card put one up full screen (the fullscreen action)
    if (this.liveShowIdx != null && this.nodes[this.liveShowIdx])
      return this.liveShowIdx;
    return this.nodes.findIndex((n) => n.stage);
  }
  get hasStage() {
    return this.stageIdx >= 0;
  }
  get stageView() {
    const c = this.subjectOf(this.stageIdx);
    return c ? getComponent(c) : null;
  }
  get stageTitle() {
    return this.hasStage ? this.titleFor(this.stageIdx) : '';
  }
  isStage = (idx: number) => !!this.nodes[idx]?.stage;
  toggleWiredPorts = (idx: number) => {
    const n = this.nodes[idx];
    if (n) n.ports = n.ports === 'wired' ? '' : 'wired';
  };
  toggleStage = (idx: number) => {
    const on = !this.nodes[idx]?.stage;
    this.nodes.forEach((n, i) => (n.stage = on && i === idx));
  };
  // ---- notes -------------------------------------------------------------------

  isNote = (idx: number) => {
    const n = this.nodes[idx];
    return (
      !!n &&
      !n.card &&
      !n.file &&
      typeof n.note === 'string' &&
      n.frame !== 'each'
    );
  };
  // a "for each" frame: the cards inside it run once per thing in its list
  isEach = (idx: number) => {
    const n = this.nodes[idx];
    return !!n && !n.card && !n.file && n.frame === 'each';
  };
  // a card slot with nothing in it (an agent drew a box for a screenshot it
  // didn't have): not a note, not a frame, and no card or file linked, as
  // opposed to a card that's still loading
  isEmpty = (idx: number) => {
    const n: any = this.nodes[idx];
    if (
      !n ||
      n.card ||
      n.file ||
      typeof n.note === 'string' ||
      n.frame === 'each'
    )
      return false;
    if ((n.cards?.length ?? 0) > 0) return false;
    const unset = (f: string) => {
      try {
        const st: any = getRelationshipMembershipState(n, f);
        return (st?.membership?.[0]?.kind ?? 'not-set') === 'not-set';
      } catch {
        return false;
      }
    };
    return unset('card') && unset('file');
  };
  // the empty slot under the mouse (or a drop target), so a file dropped or
  // pasted there fills it and keeps its arrows
  private emptyAt(el: EventTarget | null, client?: { x: number; y: number }) {
    let node = (el as HTMLElement | null)?.closest?.(
      '[data-cascade-node]',
    ) as HTMLElement | null;
    if (!node && client)
      node = (
        document.elementFromPoint(client.x, client.y) as HTMLElement | null
      )?.closest?.('[data-cascade-node]') as HTMLElement | null;
    const key = node?.getAttribute('data-cascade-node');
    const idx = key ? this.nodes.findIndex((n) => n.key === key) : -1;
    return idx >= 0 && this.isEmpty(idx) ? idx : undefined;
  }
  // put a card or file into a slot: same spot, size, label and arrows
  private fill(idx: number, what: { card?: CardDef; file?: FileDef }) {
    const n: any = this.nodes[idx];
    if (!n) return;
    if (what.file) n.file = what.file;
    if (what.card) n.card = what.card;
    this.args.model.nodes = [...this.nodes];
    this.live = {};
  }
  pickInto = (idx: number, ev: Event) => {
    const input = ev.target as HTMLInputElement;
    const files = [...(input.files ?? [])];
    input.value = '';
    if (files.length) void this.uploadFiles(files.slice(0, 1), undefined, idx);
  };
  // a note that's a rule for the whole board (not a step)
  isRule = (idx: number) =>
    this.isNote(idx) && this.nodes[idx]?.frame === 'rule';
  // the cards inside a frame: their middle is inside its box
  membersOf = (idx: number): string[] => {
    const f = this.boxFor(idx);
    return this.nodes
      .map((n, i) => ({ n, i }))
      .filter(({ i }) => {
        if (i === idx || this.isEach(i)) return false;
        const b = this.boxFor(i);
        const cx = b.x + b.w / 2;
        const cy = b.y + b.h / 2;
        return cx > f.x && cx < f.x + f.w && cy > f.y && cy < f.y + f.h;
      })
      .map(({ n }) => n.key ?? '')
      .filter(Boolean);
  };
  // what a frame hands the cards inside, this time round
  @tracked eachNow: Record<
    string,
    { item: string; card?: CardDef; number: number; of: number }
  > = {};
  eachLabel = (idx: number) => {
    const now = this.eachNow[this.nodes[idx]?.key ?? ''];
    return now ? `${now.number} of ${now.of}: ${now.item}` : '';
  };
  toggleRule = (idx: number) => {
    const n = this.nodes[idx];
    if (!n) return;
    n.frame = (n.frame === 'rule' ? null : 'rule') as string;
    this.args.model.nodes = [...this.nodes];
  };
  toggleAtEnd = (idx: number) => {
    const n = this.nodes[idx];
    if (n) n.atEnd = !n.atEnd;
  };
  isAtEnd = (idx: number) => Boolean(this.nodes[idx]?.atEnd);
  // a note becomes a Text card (same place, same arrows): words that go down
  // an arrow, where a note is only for people
  noteToText = async (idx: number) => {
    const n = this.nodes[idx];
    const ctx = (this.args.context as any)?.commandContext;
    const realm = this.hereRealm;
    if (!n || !ctx || !realm) return;
    try {
      const card = new TextCard({ text: n.note ?? '' });
      await new SaveCardCommand(ctx).execute({ card, realm } as any);
      n.card = card;
      n.note = null as unknown as string;
      n.frame = null as unknown as string;
      this.settingsOpen = null;
      this.args.model.nodes = [...this.nodes];
    } catch (err: any) {
      this.status = `Couldn’t turn it into Text: ${err?.message ?? err}`;
    }
  };
  addEach = () => {
    const right = this.nodes.reduce(
      (m, n) => Math.max(m, (n.x ?? 0) + (n.w ?? 360)),
      -80,
    );
    const top = this.nodes.reduce((m, n) => Math.min(m, n.y ?? 0), Infinity);
    const node = new CascadeNode({
      key: newKey(),
      label: 'For each',
      frame: 'each',
      note: '',
      x: Math.round(right + 80),
      y: Math.round(Number.isFinite(top) ? top : 0),
      w: 820,
      h: 520,
      scale: 1,
    });
    this.args.model.nodes = [...this.nodes, node];
    this.status =
      'Drag cards into the frame. Type the list in it (one per line), or wire a list into it.';
  };
  addNote = () => this.addNoteAt(undefined);
  addNoteAt = (at: { x: number; y: number } | undefined) => {
    const right = this.nodes.reduce(
      (m, n) => Math.max(m, (n.x ?? 0) + (n.w ?? 360)),
      -80,
    );
    const top = this.nodes.reduce((m, n) => Math.min(m, n.y ?? 0), Infinity);
    const node = new CascadeNode({
      key: newKey(),
      note: '',
      label: 'Note',
      x: Math.round(at?.x ?? right + 80),
      y: Math.round(at?.y ?? (Number.isFinite(top) ? top : 0)),
      w: 260,
      h: 200,
      scale: 1,
    });
    this.args.model.nodes = [...this.nodes, node];
  };
  editNote = (idx: number, e: Event) => {
    const n = this.nodes[idx];
    if (n) n.note = (e.target as HTMLTextAreaElement).value;
  };

  // ---- break down: lay a card's parts out, wired into it -----------------------

  // breaks down the link in the link box, if there is one, or a card you choose
  breakDown = async () => {
    const typed = this.draftUrl.trim().replace(/\.json$/, '');
    this.status = typed ? 'Loading…' : 'Choose a card to break down…';
    try {
      const picked: any =
        typed || (await (chooseCard as any)({ filter: { type: baseCardRef } }));
      if (!picked) {
        this.status = '';
        return;
      }
      const store = (this.args.context as any)?.store;
      const card =
        typeof picked === 'string' ? await store?.get?.(picked) : picked;
      if (!(card instanceof CardDef)) throw new Error('that isn’t a card');
      this.status = `Breaking down ${card.cardTitle ?? 'the card'}…`;
      const right = this.nodes.reduce(
        (m, n) => Math.max(m, (n.x ?? 0) + (n.w ?? 360)),
        -200,
      );
      const { nodes, wires, parts, grouped, lists, uses } =
        await breakDownLayout(card, {
          x: right + 200,
          y: 0,
          stage: !this.hasStage,
        });
      if (nodes.length < 2) {
        this.status = `${card.cardTitle ?? 'That card'} has no linked cards to break it into.`;
        return;
      }
      this.args.model.nodes = [...this.nodes, ...nodes];
      this.args.model.wires = [...this.wires, ...wires];
      if (!this.args.model.name)
        this.args.model.name = `${card.cardTitle ?? 'A card'}, broken down`;
      this.draftUrl = '';
      this.status =
        `${parts ? `${parts} part${parts === 1 ? '' : 's'}${grouped ? ` (${grouped} of them stacked in ${lists === 1 ? 'a list card' : `${lists} list cards`}; spread one out to see each)` : ''}. ▶ Run plays how they come together.` : 'No linked parts.'}` +
        (uses
          ? ` The greyed steps are what it also does; this board shows them but won’t run them.`
          : '');
      setTimeout(() => this.viewportEl && this.fit(), 300);
    } catch (err: any) {
      this.status = `Couldn’t break that down: ${err?.message ?? err}`;
    }
  };

  // ---- simulate: goods move along goods wires, in trucks ------------------------
  // Stock lives in number fields. Hooks: cascadeTick(seconds),
  // cascadeWants(port, onTheWay), cascadeReceive(port, amount) (else a
  // delivery adds), cascadeGives(port, to). Saved when you pause.

  @tracked simulating = false;
  @tracked simSpeed = 1;
  @tracked onRoad = 0;
  @tracked delivered = 0;
  private trucks: {
    wire: number;
    amount: number;
    dist: number;
    el: SVGGElement | null;
    colour: string;
  }[] = [];
  private simTime = 0;
  private tickAcc = 0;
  private lastDispatch: Record<number, number> = {};
  private simFrame = 0;
  private lastFrame = 0;
  private truckLayer: SVGGElement | null = null;

  keepTruckLayer = modifier((el: SVGGElement) => {
    this.truckLayer = el;
    return () => {
      this.truckLayer = null;
      cancelAnimationFrame(this.simFrame);
    };
  });

  get speedLabel() {
    return `${this.simSpeed}×`;
  }
  cycleSpeed = () => {
    this.simSpeed = this.simSpeed >= 4 ? 1 : this.simSpeed * 2;
  };
  toggleSim = () => (this.simulating ? this.pauseSim() : this.startSim());
  private startSim() {
    this.simulating = true;
    this.lastFrame = performance.now();
    this.status =
      'Simulating: goods move along the goods wires. Pause saves the stock.';
    this.simFrame = requestAnimationFrame(this.simStep);
  }
  private async pauseSim() {
    this.simulating = false;
    cancelAnimationFrame(this.simFrame);
    // goods on the road live only on this screen: they go back to where they
    // came from, so what's saved adds up (nothing vanishes if the board is
    // closed while paused)
    const returned = this.trucks.length;
    for (const t of this.trucks) this.sendBack(t);
    this.trucks = [];
    this.onRoad = 0;
    const ctx = (this.args.context as any)?.commandContext;
    const cards = this.nodes
      .map((n) => n.card as CardDef | undefined)
      .filter(
        (c): c is CardDef =>
          !!c &&
          (goodsOf(c).size > 0 || typeof (c as any).cascadeTick === 'function'),
      );
    this.status = `Paused. Saving ${cards.length} cards…`;
    const unsaved = await saveEach(cards, (card) =>
      new SaveCardCommand(ctx).execute({
        card,
        realm: (card as any)[realmURL]?.href,
      } as any),
    );
    this.unsaved = unsaved.map((u) => u.card);
    this.status = pauseReport(returned, unsaved);
  }
  // cards a pause couldn't save: their stock is still here on screen, so
  // saving them again keeps it
  @tracked unsaved: CardDef[] = [];
  saveAgain = async () => {
    const ctx = (this.args.context as any)?.commandContext;
    this.status = `Saving ${this.unsaved.length} cards again…`;
    const unsaved = await saveEach(this.unsaved, (card) =>
      new SaveCardCommand(ctx).execute({
        card,
        realm: (card as any)[realmURL]?.href,
      } as any),
    );
    this.unsaved = unsaved.map((u) => u.card);
    this.status = pauseReport(0, unsaved);
  };

  private simStep = (now: number) => {
    if (!this.simulating) return;
    const dt = Math.min(0.1, (now - this.lastFrame) / 1000) * this.simSpeed;
    this.lastFrame = now;
    this.simTime += dt;
    this.tickAcc += dt;
    // cards and dispatching ten times a second; trucks every frame
    if (this.tickAcc >= 0.1) {
      this.simTick(this.tickAcc);
      this.tickAcc = 0;
    }
    this.moveTrucks(dt);
    this.simFrame = requestAnimationFrame(this.simStep);
  };

  private simTick(dt: number) {
    for (const n of this.nodes) {
      const c = n.card as any;
      if (typeof c?.cascadeTick === 'function') {
        try {
          c.cascadeTick(dt);
        } catch {
          // a card that fails its tick just sits this one out
        }
      }
    }
    const size = Math.max(1, this.args.model?.truckSize || 10);
    this.wires.forEach((w, i) => {
      if (!this.isGoods(i)) return;
      if (this.simTime - (this.lastDispatch[i] ?? -99) < 1.6) return;
      const src = this.subjectOf(this.indexOf(w.from)) as any;
      const dst = this.subjectOf(this.indexOf(w.to)) as any;
      if (!src || !dst) return;
      // the sender can hold goods back from a road (a depot routing its
      // stock, say): cascadeGives(port, { key, title }) is the most it will
      // send down this road now. Asked every tick, so it also learns its roads
      let gives = Infinity;
      if (typeof src.cascadeGives === 'function') {
        try {
          gives = Math.floor(
            Number(
              src.cascadeGives(w.fromPort, {
                key: w.to,
                title: dst.cardTitle || w.to,
              }),
            ),
          );
        } catch {
          gives = Infinity;
        }
        if (Number.isNaN(gives)) gives = Infinity;
      }
      if (gives < 1) return;
      const onWay = this.trucks
        .filter((t) => t.wire === i)
        .reduce((m, t) => m + t.amount, 0);
      if (this.trucks.filter((t) => t.wire === i).length >= 4) return;
      const have = Math.floor(Number(src[w.fromPort ?? '']) || 0);
      const wants =
        typeof dst.cascadeWants === 'function'
          ? Math.floor(dst.cascadeWants(w.toPort, onWay))
          : Infinity;
      const load = Math.min(size, have, wants, gives);
      // wait for a full load, unless the other end wants less than that
      // (or the sender will only give less)
      if (load < 1 || load < Math.min(size, wants, gives)) return;
      src[w.fromPort ?? ''] = (Number(src[w.fromPort ?? '']) || 0) - load;
      this.lastDispatch[i] = this.simTime;
      const colour =
        (typeof src.cascadeColour === 'function'
          ? src.cascadeColour()
          : src.colour) || '#e0a458';
      this.trucks.push({
        wire: i,
        amount: load,
        dist: 0,
        el: this.makeTruck(load, colour),
        colour,
      });
    });
    this.onRoad = this.trucks.length;
  }

  private makeTruck(amount: number, colour: string) {
    const layer = this.truckLayer;
    if (!layer) return null;
    const g = document.createElementNS('http://www.w3.org/2000/svg', 'g');
    g.setAttribute('class', 'truck');
    const v = this.skin?.vehicle;
    g.innerHTML = v
      ? `<title>${Math.round(amount)}</title><text font-size="22" text-anchor="middle" dominant-baseline="central"${this.skin?.flipVehicle ? ' transform="scale(-1,1)"' : ''}>${v.replace(/[<>&"]/g, '')}</text>`
      : TRUCK_SVG(colour, amount);
    layer.appendChild(g);
    return g;
  }

  private moveTrucks(dt: number) {
    const speed = Math.max(10, this.args.model?.truckSpeed || 90);
    const root = this.viewportEl;
    const arrived: typeof this.trucks = [];
    for (const t of this.trucks) {
      const w = this.wires[t.wire];
      const path = (root?.querySelector(`path[data-wire="${t.wire}"]`) ??
        root?.querySelector(
          `path[data-bundle="${w?.from}>${w?.to}"]`,
        )) as SVGPathElement | null;
      if (!path) {
        t.el?.remove();
        arrived.push(t);
        continue;
      }
      const len = path.getTotalLength();
      t.dist = Math.min(len, t.dist + speed * dt);
      const p = path.getPointAtLength(t.dist);
      const q = path.getPointAtLength(Math.min(len, t.dist + 2));
      const angle = (Math.atan2(q.y - p.y, q.x - p.x) * 180) / Math.PI;
      t.el?.setAttribute(
        'transform',
        `translate(${p.x.toFixed(1)},${p.y.toFixed(1)}) rotate(${angle.toFixed(1)}) scale(1.35)`,
      );
      if (t.dist >= len) {
        this.deliver(t);
        t.el?.remove();
        arrived.push(t);
      }
    }
    if (arrived.length) {
      this.trucks = this.trucks.filter((t) => !arrived.includes(t));
      this.onRoad = this.trucks.length;
    }
  }

  // a truck that won't arrive: its goods go back into the stock they left
  private sendBack(t: {
    wire: number;
    amount: number;
    el: SVGGElement | null;
  }) {
    t.el?.remove();
    const w = this.wires[t.wire];
    const src = this.subjectOf(this.indexOf(w?.from)) as any;
    if (!w?.fromPort || !src) return;
    src[w.fromPort] = (Number(src[w.fromPort]) || 0) + t.amount;
  }

  private deliver(t: { wire: number; amount: number }) {
    const w = this.wires[t.wire];
    const dst = this.subjectOf(this.indexOf(w?.to)) as any;
    if (!w || !dst) return;
    if (typeof dst.cascadeReceive === 'function')
      dst.cascadeReceive(w.toPort, t.amount);
    else dst[w.toPort ?? ''] = (Number(dst[w.toPort ?? '']) || 0) + t.amount;
    this.delivered += t.amount;
    this.pulse(t.wire);
  }

  // the board underneath shouldn't pan or zoom while the show is up
  keepToStage = (e: Event) => e.stopPropagation();
  present = () => {
    this.presenting = true;
  };
  stopPresenting = () => {
    this.presenting = false;
    this.liveShowIdx = null;
  };
  presentKeys = modifier(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') this.stopPresenting();
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  });

  <template>
    <div
      class='cascade {{if this.isRoads "roads"}}'
      style={{this.skinVars}}
      data-cascade-skin={{this.skinValue}}
      {{this.liveLoop}}
    >
      <header class='toolbar'>
        <div class='title'>
          <span class='mark' aria-hidden='true'>▤</span>
          <span>{{if @model.name @model.name 'Card Cascade'}}</span>
        </div>
        <button
          type='button'
          class='run-btn {{if this.running "busy"}}'
          disabled={{this.running}}
          data-cascade-run
          {{on 'click' this.run}}
        >
          {{if this.running 'Running…' '▶ Run'}}
        </button>
        {{#if this.running}}
          <button
            type='button'
            class='plain stop-btn'
            disabled={{this.stopAsked}}
            data-cascade-stop
            {{on 'click' this.stopRun}}
          >{{if this.stopAsked 'Stopping…' '■ Stop'}}</button>
        {{/if}}
        <button
          type='button'
          class='plain live-btn {{if this.isLive "on"}}'
          aria-pressed={{if this.isLive 'true' 'false'}}
          title='Live wires: changes flow down the wires as you make them'
          data-cascade-live
          {{on 'click' this.toggleLive}}
        ><span class='live-dot' aria-hidden='true'></span>Live</button>
        {{#if this.hasStage}}
          <button
            type='button'
            class='plain'
            title='Show {{this.stageTitle}} full size'
            data-cascade-show
            {{on 'click' this.present}}
          >◱ Show</button>
        {{/if}}
        {{#if this.hasGoods}}
          <button
            type='button'
            class='plain sim-btn {{if this.simulating "on"}}'
            data-cascade-sim
            {{on 'click' this.toggleSim}}
          >
            {{if this.simulating '⏸ Pause' '▶ Simulate'}}
          </button>
          {{#if this.unsaved.length}}
            {{#unless this.simulating}}
              <button
                type='button'
                class='plain'
                title='Save the cards the pause couldn’t save'
                data-cascade-save-again
                {{on 'click' this.saveAgain}}
              >↻ Save again</button>
            {{/unless}}
          {{/if}}
          <button
            type='button'
            class='plain'
            title='Simulation speed'
            {{on 'click' this.cycleSpeed}}
          >{{this.speedLabel}}</button>
          <span
            class='sim-stats'
            title='While simulating: batches travelling along the lines now, and items handed over so far'
            data-cascade-stats
          >⇢
            {{this.onRoad}}
            on the way ·
            {{this.delivered}}
            items moved</span>
        {{/if}}
        <button
          type='button'
          class='plain'
          data-cascade-add
          {{on 'click' this.pickCard}}
        >+ Add card</button>
        <button
          type='button'
          class='plain'
          title='A small step that runs a Boxel command: get, find, copy or save cards; read, write or download files'
          data-cascade-add-command
          {{on 'click' this.addCommand}}
        >+ Command</button>
        <button
          type='button'
          class='plain {{if this.catalogOpen "on"}}'
          title='Find a card type in the Boxel catalog (double-click the board for quick cards and commands)'
          data-cascade-catalog-btn
          {{on 'click' this.openCatalog}}
        >+ Catalog</button>
        <button
          type='button'
          class='plain'
          title='Lay out a card’s parts, wired into it'
          data-cascade-breakdown
          {{on 'click' this.breakDown}}
        >⊞ Break down</button>
        <button
          type='button'
          class='plain'
          data-cascade-note
          {{on 'click' this.addNote}}
        >+ Note</button>
        <button
          type='button'
          class='plain'
          title='A frame: the cards inside it run once for each thing in its list'
          data-cascade-add-each
          {{on 'click' this.addEach}}
        >+ For each</button>
        <button
          type='button'
          class='plain {{if this.isSketch "on"}}'
          title='Sketch: draw it first, build it later. Arrows show no “needs wiring” badges.'
          data-cascade-sketch
          {{on 'click' this.toggleSketch}}
        >✎ Sketch</button>
        <select
          class='skin-pick'
          aria-label='Wire skin'
          title='How the wires look (a Wire Skin card can be any look)'
          data-cascade-skins
          {{on 'focus' this.loadSkins}}
          {{on 'mouseenter' this.loadSkins}}
          {{on 'change' this.pickSkin}}
        >
          <option value='cable' selected={{eq this.skinValue 'cable'}}>〰 Cables</option>
          <option value='road' selected={{eq this.skinValue 'road'}}>🛣 Roads</option>
          {{#each this.skinChoices as |c|}}
            <option value={{c.id}} selected={{eq this.skinValue c.id}}>🎨
              {{c.label}}</option>
          {{/each}}
          <option value='new'>+ New skin…</option>
        </select>
        <span class='bg-pick' title='Board background'>
          <input
            type='color'
            aria-label='Board background'
            value={{this.backgroundHex}}
            data-cascade-bg
            {{on 'input' this.previewBackground}}
            {{on 'change' this.pickBackground}}
          />
          {{#if @model.background}}
            <button
              type='button'
              class='plain bg-reset'
              aria-label='Default background'
              title='Back to the default background'
              {{on 'click' this.resetBackground}}
            >×</button>
          {{/if}}
        </span>
        {{#if this.intentCount}}
          <button
            type='button'
            class='plain ask'
            data-cascade-ask-wire
            {{on 'click' this.askToWire}}
          >✦ Ask the agent to wire
            {{this.intentCount}}
            {{if (eq this.intentCount 1) 'arrow' 'arrows'}}</button>
        {{/if}}
        <input
          class='url'
          type='url'
          aria-label='Card link'
          placeholder='…or paste a card or file link'
          value={{this.draftUrl}}
          {{on 'input' this.updateDraft}}
        />
        {{#if this.draftUrl}}
          <button
            type='button'
            class='plain'
            {{on 'click' this.addFromUrl}}
          >Add</button>
        {{/if}}
        <span class='spacer'></span>
        <button
          type='button'
          class='plain {{if this.copyOpen "on"}}'
          title='Copy this board, its cards and their code into a workspace of yours'
          data-cascade-use
          {{on 'click' this.openCopy}}
        >⧉ Use this board</button>
        <button
          type='button'
          class='plain view-btn'
          title='Simple: cards and arrows. Advanced: every port.'
          data-cascade-view
          {{on 'click' this.toggleView}}
        >{{if this.isSimple 'Simple' 'Advanced'}}</button>
        <button
          type='button'
          class='plain {{if this.chatOpen "on"}}'
          aria-label='Conversation'
          title='The conversation with the agent'
          data-cascade-chat-toggle
          {{on 'click' this.toggleChat}}
        >💬</button>
        {{#if @model.lastRun}}
          <button
            type='button'
            class='plain'
            aria-label='Last run'
            title='Last run: open its record, with the time and AI cost of every step'
            data-cascade-last-run
            {{on 'click' this.openLastRun}}
          >⏱{{#if this.lastRunSummary}}<span class='last-run-sum'>
                {{this.lastRunSummary}}</span>{{/if}}</button>
        {{/if}}
        <button
          type='button'
          class='plain {{if this.follow "on"}}'
          title='Follow: during a run the view moves to the card that’s working. Move the view yourself to stop it; a small monitor keeps showing that card.'
          aria-pressed={{if this.follow 'true' 'false'}}
          data-cascade-follow
          {{on 'click' this.toggleFollow}}
        >🎥 Follow</button>
        <button
          type='button'
          class='plain {{if this.showLabels "on"}}'
          title='Show every arrow’s label (otherwise they show for the card under the pointer)'
          aria-pressed={{if this.showLabels 'true' 'false'}}
          data-cascade-labels
          {{on 'click' this.toggleLabels}}
        >🏷 Labels</button>
        <button
          type='button'
          class='plain'
          title='Print the whole board on one page, or save it as a PDF'
          data-cascade-print
          {{on 'click' this.printBoard}}
        >⎙ Print</button>
        <span class='zoom'>
          <button
            type='button'
            class='plain'
            aria-label='Zoom out'
            {{on 'click' (fn this.zoomBy 0.85)}}
          >−</button>
          <button
            type='button'
            class='plain z'
            title='Fit everything in view'
            {{on 'click' this.fit}}
          >{{this.zoomLabel}}</button>
          <button
            type='button'
            class='plain'
            aria-label='Zoom in'
            {{on 'click' (fn this.zoomBy 1.18)}}
          >+</button>
        </span>
      </header>
      {{#if this.status}}
        <div class='status'>{{this.status}}</div>
      {{/if}}
      {{#if this.catalogOpen}}
        <CatalogPicker
          @context={{@context}}
          @here={{this.hereRealm}}
          @busy={{this.catalogBusy}}
          @onPick={{this.pickFromCatalog}}
          @onClose={{this.closeCatalog}}
          @quick={{this.quickItems}}
          @startTab={{this.catalogTab}}
          @onQuick={{this.pickQuick}}
        />
      {{/if}}
      <input
        type='file'
        multiple
        hidden
        aria-label='Upload images or files'
        data-cascade-file-picker
        {{this.keepFilePicker}}
        {{on 'change' this.onFilesPicked}}
      />
      {{#if this.copyOpen}}
        <div class='copy-panel' data-cascade-copy-panel>
          <strong>Use this board</strong>
          <span class='copy-what'>Copies the board, its cards and their code
            into a folder of yours. Your copy won’t change when this one does.</span>
          {{#if this.copyManyRealms}}
            <input
              type='search'
              placeholder='Find a workspace…'
              aria-label='Find a workspace'
              value={{this.copyFilter}}
              {{on 'input' this.setCopyFilter}}
            />
          {{/if}}
          <label>Workspace
            <select {{on 'change' this.setCopyRealm}}>
              {{#each this.copyChoices as |r|}}
                <option
                  value={{r.url}}
                  selected={{eq r.url this.copyRealm}}
                >{{r.name}}</option>
              {{/each}}
            </select>
          </label>
          <label>Folder
            <input
              type='text'
              value={{this.copyFolder}}
              {{on 'input' this.setCopyFolder}}
            />
          </label>
          <label class='copy-check'>
            <input
              type='checkbox'
              checked={{this.copyKeep}}
              {{on 'change' this.toggleCopyKeep}}
            />
            Keep its results (pictures, scores)
          </label>
          <button
            type='button'
            class='run-btn'
            disabled={{this.copyBusy}}
            data-cascade-copy-go
            {{on 'click' this.doCopy}}
          >{{if this.copyBusy 'Copying…' 'Copy'}}</button>
          {{#if this.copyNote}}<span
              class='copy-note'
              data-cascade-copy-note
            >{{this.copyNote}}</span>{{/if}}
          {{#if this.copiedId}}<a
              class='copy-link'
              href={{this.copiedId}}
              target='_blank'
              rel='noopener noreferrer'
            >Open the copy</a>{{/if}}
        </div>
      {{/if}}

      <div class='work'>
        <div
          class='viewport
            {{if this.gesture "busy"}}
            {{if this.wiring "wiring"}}
            {{if this.isSimple "simple"}}
            {{if this.isSketch "sketch"}}
            {{if this.isLightBg "light"}}
            {{if this.showLabels "labels"}}
            '
          style={{this.viewportStyle}}
          {{this.keepViewport}}
          {{press this.startPan}}
          {{on 'pointermove' this.onPointerMove}}
          {{on 'pointerup' this.onPointerUp}}
          {{on 'pointercancel' this.onPointerUp}}
          {{on 'wheel' this.onWheel}}
          {{on 'dragover' this.onDragOver}}
          {{on 'drop' this.onDrop}}
          {{this.listenDblClick}}
        >
          <div class='dots' style={{this.gridStyle}}></div>
          <div
            class='board {{if this.easing "easing"}}'
            style={{this.boardStyle}}
          >
            <svg class='wires' aria-hidden='true'>
              {{#each this.wirePaths as |w|}}
                {{#if this.isRoads}}
                  <path class='road-base {{w.cls}}' d={{w.d}} />
                  <path
                    class='wire road-line {{w.cls}}'
                    d={{w.d}}
                    data-wire={{w.i}}
                  />
                {{else}}
                  <path
                    class='wire {{w.cls}} {{if (this.isPicked w.i) "picked"}}'
                    d={{w.d}}
                    data-wire={{w.i}}
                  />
                {{/if}}
              {{/each}}
              {{#each this.wirePaths as |w|}}
                <path
                  class='wire-hit'
                  d={{w.d}}
                  data-wire-hit={{w.i}}
                  {{press (fn this.pickWire w.i)}}
                ><title>{{w.title}}</title></path>
              {{/each}}
              {{#if this.isSimple}}
                {{#each this.bundles as |b|}}
                  {{#unless b.open}}
                    {{#if this.isRoads}}
                      <path class='road-base {{b.cls}}' d={{b.d}} />
                      <path
                        class='arrow road-line {{b.cls}}'
                        d={{b.d}}
                        data-bundle={{b.id}}
                      />
                    {{else}}
                      <path
                        class='arrow {{b.cls}}'
                        d={{b.d}}
                        data-bundle={{b.id}}
                        marker-end='url(#cc-head)'
                      />
                    {{/if}}
                  {{/unless}}
                {{/each}}
              {{/if}}
              <defs>
                <marker
                  id='cc-head'
                  viewBox='0 0 10 10'
                  refX='9'
                  refY='5'
                  markerWidth='7'
                  markerHeight='7'
                  orient='auto-start-reverse'
                >
                  <path d='M0,0 L10,5 L0,10 z' fill='#9aa3b2' />
                </marker>
              </defs>
              {{#if this.draftPath}}
                <path
                  class='wire draft {{this.draftPath.cls}}'
                  d={{this.draftPath.d}}
                />
              {{/if}}
            </svg>
            <svg class='wires trucks' aria-hidden='true'><g
                {{this.keepTruckLayer}}
              ></g></svg>
            {{#if this.isSimple}}
              {{#each this.bundles as |b|}}
                {{#if b.chip}}
                  <div
                    class='arrow-chip
                      {{if (this.chipShown b) "shown"}}
                      {{b.status}}
                      {{if (this.isSkippedKey b.to) "skipped"}}
                      {{if b.open "open"}}
                      {{if b.hasNote "noted"}}'
                    style={{b.mid}}
                    data-arrow={{b.id}}
                  >
                    {{#if b.editing}}
                      <input
                        class='arrow-note'
                        aria-label='What this arrow is for'
                        placeholder='What is this for?'
                        value={{if b.hasNote b.label ''}}
                        {{this.focusInput}}
                        {{on 'blur' (fn this.saveArrowNote b.id)}}
                        {{on 'keydown' (fn this.arrowKey b.id)}}
                      />
                    {{else}}
                      <button
                        type='button'
                        class='chip-text'
                        title={{if b.open 'Close the wiring' 'Open the wiring'}}
                        {{on 'click' (fn this.openArrow b.id)}}
                      >
                        {{#if (eq b.status 'intent')}}<span class='badge'>needs
                            wiring</span>{{else if (eq b.status 'broken')}}<span
                            class='badge'
                          >broken</span>{{/if}}
                        {{#if b.open}}close{{else}}{{if
                            b.hasNote
                            b.label
                            (if
                              (or (eq b.status 'intent') (eq b.status 'then'))
                              ''
                              b.label
                            )
                          }}{{/if}}
                      </button>
                      <button
                        type='button'
                        class='chip-icon'
                        aria-label='Say what this arrow is for'
                        title='Say what it’s for'
                        {{on 'click' (fn this.editArrow b.id)}}
                      >✎</button>
                      {{#if (or (eq b.status 'intent') (eq b.status 'then'))}}
                        <button
                          type='button'
                          class='chip-icon then-toggle {{if b.isThen "on"}}'
                          aria-label='This arrow only means then'
                          title={{if
                            b.isThen
                            'It means “then”: nothing is passed. Click to make it an arrow that needs wiring again.'
                            'Only means “then” (after this): nothing is passed, so it doesn’t need wiring'
                          }}
                          data-cascade-then
                          {{on 'click' (fn this.toggleThen b.id)}}
                        >{{if b.isThen 'then ✓' 'then?'}}</button>
                      {{/if}}
                      <button
                        type='button'
                        class='chip-icon'
                        aria-label='Remove this arrow'
                        title='Remove this arrow and its wires'
                        {{on 'click' (fn this.removeArrow b.id)}}
                      >×</button>
                    {{/if}}
                  </div>
                {{/if}}
              {{/each}}
            {{/if}}
            {{#each this.loopChips as |c|}}
              <div
                class='loop-chip {{if c.active "active"}}'
                style={{c.mid}}
                data-loop={{c.i}}
              >
                <span class='loop-icon' aria-hidden='true'>↻</span>
                <span class='loop-text'>{{c.label}}</span>
                <label class='loop-set'>up to
                  <input
                    type='number'
                    min='1'
                    max='12'
                    value={{c.rounds}}
                    {{on 'change' (fn this.setLoopRounds c.i)}}
                  />
                </label>
                {{#if c.flags.length}}
                  <label class='loop-set'>stop when
                    <select {{on 'change' (fn this.setLoopUntil c.i)}}>
                      <option value='' selected={{eq c.until ''}}>never</option>
                      {{#each c.flags as |f|}}
                        <option
                          value={{f.name}}
                          selected={{eq f.name c.until}}
                        >{{f.label}}</option>
                      {{/each}}
                    </select>
                  </label>
                {{/if}}
                <button
                  type='button'
                  class='chip-icon'
                  aria-label='Remove this loop'
                  title='Remove this loop'
                  {{on 'click' (fn this.removeWire c.i)}}
                >×</button>
              </div>
            {{/each}}
            {{#if this.pickedWire}}
              <div
                class='wire-pick'
                style={{this.pickedWire.style}}
                data-wire-pick
              >
                <ul class='pick-rows'>
                  {{#each this.pickedWire.rows as |r|}}
                    <li>
                      <span class='pick-title'>{{r.title}}</span>
                      <button
                        type='button'
                        class='pick-remove'
                        data-wire-remove={{r.i}}
                        {{on 'click' (fn this.removeWire r.i)}}
                      >Remove</button>
                    </li>
                  {{/each}}
                </ul>
                <button
                  type='button'
                  class='chip-icon'
                  aria-label='Close'
                  {{on 'click' this.unpickWire}}
                >×</button>
              </div>
            {{/if}}

            {{#each this.nodes as |n idx|}}
              <section
                class='node
                  {{if (this.isStart idx) "start"}}
                  {{if (eq this.selected idx) "selected"}}
                  {{if (this.isNote idx) "note"}}
                  {{if (this.isGroup idx) "group"}}
                  {{if (this.isLit n.key) "lit"}}
                  {{if (this.isBare idx) "bare"}}
                  {{if (this.isPill idx) "pill"}}
                  {{if (this.spills idx) "spill"}}
                  {{this.spotClass idx}}
                  {{if (this.isHidden idx) "hidden-node"}}
                  {{if (this.isSkipped idx) "skip"}}
                  {{if (this.isEach idx) "each"}}
                  {{if (this.isRule idx) "rule"}}
                  {{this.stateFor idx}}'
                style={{this.nodeStyle idx}}
                data-cascade-node={{n.key}}
                {{on 'pointerenter' (fn this.hoverNode n.key)}}
                {{on 'pointerleave' (fn this.unhoverNode n.key)}}
              >
                <div class='bar' {{press (fn this.startMove idx)}}>
                  {{#let (this.kindFor idx) as |kind|}}
                    {{#if kind}}
                      <span
                        class='kind-tag k-{{kind.cls}}'
                        title={{kind.title}}
                      >{{kind.tag}}</span>
                    {{/if}}
                  {{/let}}
                  <span class='node-title'>{{this.titleFor idx}}</span>
                  <span class='type'>{{if
                      (this.isStage idx)
                      '◱ the show · '
                    }}{{this.typeFor idx}}</span>
                  {{#if (this.subjectOf idx)}}
                    <button
                      type='button'
                      class='icon'
                      aria-label='Open this card'
                      title='Open this card'
                      data-cascade-open
                      {{on 'click' (fn this.openNode idx)}}
                    >↗</button>
                  {{/if}}
                  <button
                    type='button'
                    class='icon {{if (eq this.settingsOpen idx) "on"}}'
                    aria-label='View and size'
                    title='View and size'
                    {{on 'click' (fn this.toggleSettings idx)}}
                  >⚙</button>
                  <button
                    type='button'
                    class='icon'
                    aria-label='Remove from the board'
                    title='Remove from the board (the card itself is kept)'
                    {{on 'click' (fn this.removeNode idx)}}
                  >×</button>
                </div>
                {{#if (this.isStart idx)}}
                  <span class='start-badge'>Start here: your prompt or picture</span>
                {{/if}}
                {{#if (this.isSkipped idx)}}
                  <span
                    class='skip-tag'
                    title='▶ Run passes this card by; the cards after it use what it already has. Turn it back on in ⚙.'
                  >⤼ Skipped</span>
                {{/if}}
                {{#if (this.statFor n.key)}}
                  <span
                    class='stat-badge {{if (this.isSlowest n.key) "slowest"}}'
                    title={{this.statTitle}}
                    data-cascade-stat
                  >⏱ {{this.statFor n.key}}</span>
                {{/if}}
                {{#if (this.handleFor idx)}}
                  <span
                    class='link-handle'
                    title='Drag onto another card to draw an arrow'
                    aria-hidden='true'
                    data-link-handle={{n.key}}
                    {{press (fn this.startLink idx)}}
                  ></span>
                {{/if}}
                {{#if (this.showsPorts idx)}}
                  <div class='ports'>
                    {{#each (this.rowsFor idx) as |row|}}
                      <div class='port-row'>
                        {{#if row.input}}
                          <span
                            class='port in
                              {{if
                                (this.isWired idx row.input.name "in")
                                "wired"
                              }}'
                            title='{{row.input.name}} ({{row.input.kind}}) · drag to wire or unplug'
                            data-port-in
                            data-node={{n.key}}
                            data-port={{row.input.name}}
                            {{press
                              (fn this.startFromInput idx row.input.name)
                            }}
                          >
                            <span class='dot k-{{row.input.kind}}'></span>
                            <span class='port-label'>{{if
                                row.input.label
                                row.input.label
                                row.input.name
                              }}</span>
                          </span>
                        {{else}}
                          <span></span>
                        {{/if}}
                        {{#if row.output}}
                          <span
                            class='port out
                              {{if
                                (this.isWired idx row.output.name "out")
                                "wired"
                              }}'
                            title='{{row.output.name}} ({{row.output.kind}}{{if
                              row.output.computed
                              ", worked out by the card"
                            }}) · drag to a card to wire'
                            data-port-out
                            data-node={{n.key}}
                            data-port={{row.output.name}}
                            {{press (fn this.startWire idx row.output.name)}}
                          >
                            <span class='port-label'>{{if
                                row.output.label
                                row.output.label
                                row.output.name
                              }}</span>
                            <span class='dot k-{{row.output.kind}}'></span>
                          </span>
                        {{/if}}
                      </div>
                    {{/each}}
                  </div>
                {{/if}}
                {{#if (eq this.settingsOpen idx)}}
                  <div class='settings'>
                    <label>View
                      <select {{on 'change' (fn this.setFormat idx)}}>
                        <option
                          value='picture'
                          selected={{eq (this.formatFor idx) 'picture'}}
                        >Picture</option>
                        <option
                          value='isolated'
                          selected={{eq (this.formatFor idx) 'isolated'}}
                        >Full</option>
                        <option
                          value='embedded'
                          selected={{eq (this.formatFor idx) 'embedded'}}
                        >Embedded</option>
                        <option
                          value='fitted'
                          selected={{eq (this.formatFor idx) 'fitted'}}
                        >Fitted</option>
                        <option
                          value='edit'
                          selected={{eq (this.formatFor idx) 'edit'}}
                        >Edit</option>
                      </select>
                    </label>
                    <span class='size'>
                      <button
                        type='button'
                        aria-label='Shrink contents'
                        {{on 'click' (fn this.scaleBy idx 0.9)}}
                      >−</button>
                      <span>{{this.scaleLabel idx}}</span>
                      <button
                        type='button'
                        aria-label='Enlarge contents'
                        {{on 'click' (fn this.scaleBy idx 1.1)}}
                      >+</button>
                    </span>
                    {{#if (this.isNote idx)}}
                      <label
                        class='skip-toggle'
                        title='A rule for the whole board, like “never for staff or students”. The agent keeps to it; the run passes it by.'
                      >
                        <input
                          type='checkbox'
                          checked={{this.isRule idx}}
                          data-cascade-rule
                          {{on 'change' (fn this.toggleRule idx)}}
                        />
                        A rule for the whole board
                      </label>
                      <button
                        type='button'
                        class='plain'
                        title='Make it a Text card: words that go down an arrow into the next card'
                        data-cascade-note-to-text
                        {{on 'click' (fn this.noteToText idx)}}
                      >Turn into Text</button>
                    {{/if}}
                    {{#if (this.subjectOf idx)}}
                      <label
                        class='skip-toggle'
                        title='In a loop: wait until the loop has finished, then run once (for example, save the results once at the end)'
                      >
                        <input
                          type='checkbox'
                          checked={{this.isAtEnd idx}}
                          data-cascade-at-end
                          {{on 'change' (fn this.toggleAtEnd idx)}}
                        />
                        Only at the end of a loop
                      </label>
                    {{/if}}
                    {{#if (this.subjectOf idx)}}
                      <label
                        class='skip-toggle'
                        title='While a file slot wired into this card is empty, it and the cards after it wait. The rest of the board still runs. Slots named “(optional)” can stay empty.'
                      >
                        <input
                          type='checkbox'
                          checked={{this.isWaitsForFiles idx}}
                          data-cascade-waits
                          {{on 'change' (fn this.toggleWaitsForFiles idx)}}
                        />
                        Wait for its files
                      </label>
                      <label
                        class='skip-toggle'
                        title='After it works once, Skip turns on, so later runs keep its result. Untick Skip to run it again.'
                      >
                        <input
                          type='checkbox'
                          checked={{this.isOnce idx}}
                          data-cascade-once
                          {{on 'change' (fn this.toggleOnce idx)}}
                        />
                        Run once, then Skip
                      </label>
                    {{/if}}
                    <label
                      class='skip-toggle'
                      title='▶ Run passes this card by: no new inputs, no work. The cards after it use what it already has.'
                    >
                      <input
                        type='checkbox'
                        checked={{this.isSkipped idx}}
                        data-cascade-skip
                        {{on 'change' (fn this.toggleSkip idx)}}
                      />
                      Skip on Run
                    </label>
                    <label>On click
                      <select
                        data-cascade-onclick
                        {{on 'change' (fn this.setOnClick idx)}}
                      >
                        <option
                          value=''
                          selected={{eq (this.clickFor idx) ''}}
                        >Nothing</option>
                        <option
                          value='beside'
                          selected={{eq (this.clickFor idx) 'beside'}}
                        >Open beside</option>
                        <option
                          value='edit'
                          selected={{eq (this.clickFor idx) 'edit'}}
                        >Edit beside</option>
                        <option
                          value='focus'
                          selected={{eq (this.clickFor idx) 'focus'}}
                        >Zoom to it</option>
                      </select>
                    </label>
                    <label>Frame
                      <select
                        data-cascade-frame
                        {{on 'change' (fn this.setFrame idx)}}
                      >
                        <option
                          value='card'
                          selected={{if (this.isBare idx) false true}}
                        >Card</option>
                        <option value='bare' selected={{this.isBare idx}}>Bare
                          (a prop)</option>
                      </select>
                    </label>
                    <label class='stage-pick'>
                      <input
                        type='checkbox'
                        checked={{eq n.ports 'wired'}}
                        {{on 'change' (fn this.toggleWiredPorts idx)}}
                      />
                      Only wired ports
                    </label>
                    <label class='stage-pick'>
                      <input
                        type='checkbox'
                        checked={{this.isStage idx}}
                        {{on 'change' (fn this.toggleStage idx)}}
                      />
                      The show
                    </label>
                  </div>
                {{/if}}
                <div
                  class='body {{if (this.hasClick idx) "clickable"}}'
                  {{on 'focusout' (fn this.saveNode idx)}}
                  {{cardClick (fn this.clickNode idx) (this.hasClick idx)}}
                >
                  <div class='scaler'>
                    {{#let (this.componentFor idx) as |CardView|}}
                      {{#if (this.isGroup idx)}}
                        <div class='group-body'>
                          <ul>
                            {{#each (this.groupRows idx) as |g|}}
                              <li><span>{{g.title}}</span><em
                                >{{g.type}}</em></li>
                            {{/each}}
                          </ul>
                          <button
                            type='button'
                            class='plain spread'
                            data-cascade-spread
                            {{on 'click' (fn this.spreadGroup idx)}}
                          >Spread them out</button>
                        </div>
                      {{else if (this.isEach idx)}}
                        <div class='each-head'>
                          <textarea
                            class='each-list'
                            aria-label='The list: one thing per line'
                            placeholder='The list, one per line (or wire a list in)'
                            value={{n.note}}
                            data-cascade-each-list
                            {{on 'input' (fn this.editNote idx)}}
                          ></textarea>
                          {{#if (this.eachLabel idx)}}
                            <span class='each-now'>↻
                              {{this.eachLabel idx}}</span>
                          {{/if}}
                        </div>
                      {{else if (this.isNote idx)}}
                        <textarea
                          class='note-text'
                          aria-label='Note'
                          placeholder='Write a note…'
                          value={{n.note}}
                          {{on 'input' (fn this.editNote idx)}}
                        ></textarea>
                      {{else if (this.isEmpty idx)}}
                        <label class='empty-slot' data-cascade-empty>
                          <strong>Nothing here yet</strong>
                          <span>Drop an image or file here, paste one with the
                            mouse over this box, or</span>
                          <span class='pick'>choose a file…</span>
                          <input
                            type='file'
                            hidden
                            data-cascade-empty-pick
                            {{on 'change' (fn this.pickInto idx)}}
                          />
                        </label>
                      {{else if (this.pictureFor idx)}}
                        <img
                          class='picture'
                          src={{this.pictureFor idx}}
                          alt={{this.titleFor idx}}
                        />
                      {{else if CardView}}
                        <CardView
                          @format={{this.viewFor idx}}
                          @displayContainer={{false}}
                        />
                      {{else}}
                        <div class='missing'>Loading the card…</div>
                      {{/if}}
                    {{/let}}
                  </div>
                </div>
                <div
                  class='resize'
                  aria-hidden='true'
                  {{press (fn this.startResize idx)}}
                ></div>
              </section>
            {{else}}
              <div class='empty'>
                <strong>An empty cascade</strong>
                <span>Add cards, or drop files from your computer here. Then
                  drag from an output on the right of one to a card on its
                  right.</span>
              </div>
            {{/each}}
          </div>

          {{#if this.logOpen}}
            <div class='log' role='log' aria-live='polite' data-cascade-log>
              <div class='log-head'>
                <span>Run log</span>
                <button
                  type='button'
                  class='log-x'
                  aria-label='Hide the run log'
                  {{on 'click' this.closeLog}}
                >Hide ×</button>
              </div>
              {{#each this.log as |l|}}
                <div class='line {{l.tag}}'>
                  {{#if (eq l.tag 'ok')}}<b>[ OK ]</b>{{else if
                    (eq l.tag 'run')
                  }}<b>[ .... ]</b>{{else if (eq l.tag 'fail')}}<b>[ FAIL ]</b>{{else if
                    (eq l.tag 'held')
                  }}<b>[ HELD ]</b>{{/if}}
                  <span>{{l.text}}</span>
                </div>
              {{/each}}
            </div>
          {{else if this.log.length}}
            <button
              type='button'
              class='log-tab'
              data-cascade-log-tab
              {{on 'click' this.openLog}}
            >▤ Run log</button>
          {{/if}}
          {{#if this.sayings.length}}
            <div class='sayings' aria-live='polite' data-cascade-sayings>
              {{#each this.sayings as |line|}}
                <div class='saying {{if line.big "big"}}'>
                  {{#if line.from}}<b>{{line.from}}</b>{{/if}}
                  <span>{{line.text}}</span>
                </div>
              {{/each}}
            </div>
          {{/if}}
          {{#if this.caption}}
            <div
              class='caption'
              aria-live='polite'
              data-cascade-caption
            >{{this.caption}}</div>
          {{/if}}
          {{#if this.presenting}}
            <div
              class='stage-overlay'
              role='dialog'
              aria-label={{this.stageTitle}}
              {{this.presentKeys}}
              {{press this.keepToStage}}
              {{on 'wheel' this.keepToStage}}
              data-cascade-stage
            >
              <div class='stage-bar'>
                <span>{{this.stageTitle}}</span>
                {{#if this.isLive}}<span class='stage-live'><span
                      class='live-dot'
                      aria-hidden='true'
                    ></span>live wires</span>{{/if}}
                <button
                  type='button'
                  class='plain'
                  {{on 'click' this.stopPresenting}}
                >Back to the board</button>
              </div>
              <div class='stage-body'>
                {{#if this.stageView}}
                  {{#let this.stageView as |StageView|}}
                    <StageView @format='isolated' @displayContainer={{false}} />
                  {{/let}}
                {{/if}}
              </div>
            </div>
          {{/if}}
          {{#if this.pipShown}}
            <aside
              class='pip {{this.pipState}}'
              aria-label='The card that’s working'
              data-cascade-pip
            >
              <div class='pip-bar'>
                <span class='pip-dot'></span>
                <button
                  type='button'
                  class='pip-title'
                  title='Go to this card and follow the run again'
                  {{on 'click' this.goToPip}}
                >{{this.titleFor this.pipIdx}}</button>
                <button
                  type='button'
                  class='chip-icon'
                  aria-label='Close the monitor'
                  {{on 'click' this.closePip}}
                >×</button>
              </div>
              <div class='pip-body' style={{this.pipBoxStyle}}>
                <div class='pip-scaler' style={{this.pipStyle}}>
                  {{#let (this.componentFor this.pipIdx) as |PipView|}}
                    {{#if PipView}}
                      <PipView
                        @format={{this.viewFor this.pipIdx}}
                        @displayContainer={{false}}
                      />
                    {{/if}}
                  {{/let}}
                </div>
              </div>
            </aside>
          {{/if}}
          {{#if this.pipTabShown}}
            <button
              type='button'
              class='pip-tab'
              title='Show the monitor again'
              data-cascade-pip-tab
              {{on 'click' this.openPip}}
            >▣ Monitor · {{this.titleFor this.pipIdx}}</button>
          {{/if}}
          <div class='hint'>
            {{#if this.isSimple}}
              Drag a card’s ● handle onto another card to draw an arrow · click
              an arrow to see its wiring · ✎ says what it’s for · ▶ Run sends
              values along the arrows
            {{else}}
              Drop files to add them · drag from an output onto a card or input
              to wire · drag a wired input away to unplug · ▶ Run sends values
              down the wires · ⌘/Ctrl + scroll to zoom
            {{/if}}
          </div>
        </div>
        {{#if this.chatOpen}}
          <aside class='chat' aria-label='Conversation' data-cascade-chat>
            <div class='chat-head'>Conversation
              <button
                type='button'
                class='chat-open'
                title='Open this board’s chat in the AI assistant'
                data-cascade-open-chat
                {{on 'click' this.openConversation}}
              >{{if this.hasRoom 'Open chat ↗' 'Start a chat ↗'}}</button>
            </div>
            {{#if @model.about}}
              <p class='about' data-cascade-about>{{@model.about}}</p>
            {{/if}}
            <ol class='entries'>
              {{#each this.entries as |e|}}
                <li
                  class='entry who-{{e.who}}'
                  {{on 'mouseenter' (fn this.lightUp e.touches)}}
                  {{on 'mouseleave' this.lightOff}}
                  {{on 'focusin' (fn this.lightUp e.touches)}}
                  {{on 'focusout' this.lightOff}}
                >
                  <b>{{e.who}}</b>
                  <p>{{e.text}}</p>
                  {{#if e.touches.length}}<span
                      class='touches'
                    >{{e.touches.length}}
                      {{if (eq e.touches.length 1) 'thing' 'things'}}
                      on the board · hover to see</span>{{/if}}
                </li>
              {{else}}
                <li class='entry entry-empty'>Draw arrows between cards, write
                  what they’re for, then ask the agent to make the board. What
                  you, the board and the agent do shows up here.</li>
              {{/each}}
            </ol>
            <div class='compose'>
              <textarea
                aria-label='Ask the agent'
                placeholder='Ask the agent… (Enter to send; it remembers this board’s chat)'
                value={{this.draftChat}}
                {{on 'input' this.updateChat}}
                {{on 'keydown' this.chatKey}}
              ></textarea>
              <button
                type='button'
                class='run-btn'
                data-cascade-send
                {{on 'click' this.sendChat}}
              >Send</button>
            </div>
          </aside>
        {{/if}}
      </div>
    </div>

    <style scoped>
      .cascade {
        --ink: #e6e8ec;
        --muted: #8b919c;
        --line: #2a2e36;
        --panel: #15171b;
        --node: #1d2027;
        --run: #5be3ff;
        --ok: #59d38c;
        --bad: #ff6b6b;
        --k-text: #8fd16a;
        --k-number: #6aa8ff;
        --k-flag: #ffb057;
        --k-card: #c38bff;
        --k-image: #ff7eb6;
        --k-file: #c9ccd3;
        display: flex;
        flex-direction: column;
        height: 100%;
        min-height: 640px;
        background: #0d0f12;
        color: var(--ink);
        font-family: var(--font-sans, 'Inter', system-ui, sans-serif);
      }
      .toolbar {
        display: flex;
        align-items: center;
        gap: 10px;
        padding: 10px 14px;
        border-bottom: 1px solid var(--line);
        background: var(--panel);
        flex-wrap: wrap;
      }
      .title {
        display: flex;
        align-items: center;
        gap: 8px;
        font-weight: 700;
        font-size: 15px;
        margin-right: 6px;
      }
      .mark {
        color: var(--run);
      }
      .toolbar button,
      .toolbar input {
        font: inherit;
        font-size: 13px;
      }
      .run-btn {
        padding: 7px 16px;
        border: 0;
        border-radius: 8px;
        background: var(--run);
        color: #06232b;
        font-weight: 800;
        cursor: pointer;
      }
      .run-btn.busy {
        opacity: 0.7;
        cursor: progress;
      }
      .plain {
        padding: 6px 10px;
        border: 1px solid var(--line);
        border-radius: 8px;
        background: #1e2128;
        color: var(--ink);
        cursor: pointer;
      }
      .plain:hover {
        border-color: #3a404b;
      }
      .live-btn {
        display: inline-flex;
        align-items: center;
        gap: 6px;
      }
      .live-dot {
        width: 8px;
        height: 8px;
        border-radius: 50%;
        background: #4a505c;
      }
      .live-btn.on {
        border-color: var(--run);
        color: var(--run);
      }
      .live-btn.on .live-dot,
      .stage-live .live-dot {
        background: var(--run);
        box-shadow: 0 0 8px var(--run);
        animation: blink 1.2s steps(2, start) infinite;
      }
      .sim-btn.on,
      .plain.on {
        border-color: #e0a458;
        color: #ffd29a;
      }
      .sim-stats {
        font-size: 12px;
        color: var(--muted);
        font-variant-numeric: tabular-nums;
      }
      .node.note .body {
        background: #fff3a8;
      }
      .note-text {
        width: 100%;
        height: 100%;
        box-sizing: border-box;
        padding: 12px 14px;
        border: 0;
        resize: none;
        background: transparent;
        color: #3b3410;
        font: 14px/1.45 var(--font-sans, 'Inter', system-ui, sans-serif);
      }
      .note-text:focus {
        outline: none;
      }
      .caption {
        position: absolute;
        left: 50%;
        bottom: 46px;
        z-index: 15;
        max-width: min(720px, 80%);
        padding: 10px 16px;
        border-radius: 10px;
        background: rgba(10, 12, 16, 0.88);
        box-shadow: 0 0 0 1px rgba(91, 227, 255, 0.35);
        color: #f0f3f7;
        font-size: 15px;
        line-height: 1.45;
        text-align: center;
        transform: translateX(-50%);
        pointer-events: none;
      }
      .work {
        position: relative;
        display: flex;
        flex: 1;
        min-height: 0;
      }
      .work > .viewport {
        flex: 1;
        min-width: 0;
      }
      .ask {
        border-color: #b48cff;
        color: #d9c4ff;
      }
      .view-btn {
        min-width: 86px;
      }
      .arrow {
        fill: none;
        stroke: #9aa3b2;
        stroke-width: 3;
        opacity: 0.85;
      }
      .arrow.intent {
        stroke: #b48cff;
        stroke-dasharray: 8 7;
      }
      .arrow.broken {
        stroke: var(--bad);
      }
      .arrow.goods {
        stroke: #e0a458;
        stroke-width: 5;
      }
      .arrow.flow,
      .arrow.pulse,
      .arrow.lit {
        stroke: var(--run);
        stroke-width: 4;
        opacity: 1;
        filter: drop-shadow(0 0 6px var(--run));
      }
      .arrow.done {
        stroke: var(--ok);
      }
      .wire.loop,
      .arrow.loop {
        stroke: #ffb547;
        stroke-dasharray: 9 7;
        animation: none;
      }
      .wire.loop.flow,
      .arrow.loop.flow {
        stroke-dasharray: 9 7;
        animation: loop-march 0.6s linear infinite;
      }
      @keyframes loop-march {
        to {
          stroke-dashoffset: -32;
        }
      }
      .loop-chip {
        position: absolute;
        z-index: 4;
        display: flex;
        align-items: center;
        gap: 6px;
        padding: 3px 4px 3px 10px;
        border: 1px solid #ffb547;
        border-radius: 999px;
        background: var(--panel);
        color: var(--ink);
        transform: translate(-50%, -50%);
        font-size: 12px;
        white-space: nowrap;
        box-shadow: 0 4px 14px rgba(0, 0, 0, 0.35);
      }
      .loop-chip.active {
        background: #ffb547;
        color: #1b1405;
      }
      .loop-icon {
        font-size: 15px;
        line-height: 1;
      }
      .loop-chip.active .loop-icon {
        display: inline-block;
        animation: loop-spin 1.2s linear infinite;
      }
      @keyframes loop-spin {
        to {
          transform: rotate(360deg);
        }
      }
      .loop-text {
        font-weight: 600;
      }
      .loop-set {
        display: inline-flex;
        align-items: center;
        gap: 4px;
        opacity: 0.8;
      }
      .loop-set input {
        width: 3.2em;
      }
      .loop-set input,
      .loop-set select {
        font: inherit;
        padding: 1px 4px;
        border: 1px solid var(--line);
        border-radius: 6px;
        background: transparent;
        color: inherit;
      }
      .arrow-chip {
        position: absolute;
        z-index: 4;
        display: flex;
        align-items: center;
        gap: 2px;
        max-width: 260px;
        padding: 2px;
        border: 1px solid var(--line);
        border-radius: 999px;
        background: var(--panel);
        transform: translate(-50%, -50%);
        font-size: 12px;
        box-shadow: 0 4px 14px rgba(0, 0, 0, 0.35);
      }
      .arrow-chip.intent {
        border-color: #b48cff;
      }
      .arrow-chip.broken {
        border-color: var(--bad);
      }
      .arrow-chip.open {
        border-color: var(--run);
      }
      .chip-text {
        display: inline-flex;
        align-items: center;
        gap: 6px;
        min-width: 0;
        padding: 3px 8px;
        border: 0;
        border-radius: 999px;
        background: transparent;
        color: var(--ink);
        font: inherit;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
        cursor: pointer;
      }
      .arrow-chip.noted .chip-text {
        font-weight: 600;
      }
      .badge {
        padding: 1px 6px;
        border-radius: 999px;
        background: #3a2a55;
        color: #d9c4ff;
        font-size: 10.5px;
      }
      .arrow-chip.broken .badge {
        background: #4a1f22;
        color: #ffb1b1;
      }
      .chip-icon {
        width: 22px;
        height: 22px;
        padding: 0;
        border: 0;
        border-radius: 50%;
        background: transparent;
        color: var(--muted);
        font: inherit;
        cursor: pointer;
      }
      .chip-icon:hover,
      .chip-icon:focus-visible {
        background: #262a33;
        color: var(--ink);
      }
      .arrow-note {
        width: 200px;
        padding: 4px 10px;
        border: 0;
        border-radius: 999px;
        background: #0f1115;
        color: var(--ink);
        font: inherit;
      }
      .link-handle {
        position: absolute;
        right: -9px;
        top: min(50%, 120px);
        z-index: 3;
        width: 16px;
        height: 16px;
        margin-top: -8px;
        border: 2px solid #0d0f12;
        border-radius: 50%;
        background: #9aa3b2;
        cursor: crosshair;
        box-shadow: 0 0 0 3px rgba(154, 163, 178, 0.25);
      }
      .link-handle:hover {
        background: var(--run);
        box-shadow: 0 0 0 5px rgba(91, 227, 255, 0.25);
      }
      .node.lit {
        box-shadow:
          0 0 0 2px var(--run),
          0 0 30px rgba(91, 227, 255, 0.5);
      }
      .node.group .body {
        background: #1a1d24;
        color: var(--ink);
      }
      .group-body {
        display: flex;
        flex-direction: column;
        height: 100%;
        box-sizing: border-box;
        padding: 10px 12px;
        gap: 8px;
      }
      .group-body ul {
        flex: 1;
        min-height: 0;
        margin: 0;
        padding: 0;
        overflow: auto;
        list-style: none;
        font-size: 12.5px;
      }
      .group-body li {
        display: flex;
        justify-content: space-between;
        gap: 8px;
        padding: 4px 0;
        border-bottom: 1px solid var(--line);
      }
      .group-body li span {
        overflow: hidden;
        white-space: nowrap;
        text-overflow: ellipsis;
      }
      .group-body em {
        flex: none;
        color: var(--muted);
        font-style: normal;
      }
      .spread {
        align-self: flex-start;
        font: inherit;
        font-size: 12px;
      }
      .chat {
        display: flex;
        flex-direction: column;
        width: 300px;
        flex: none;
        border-left: 1px solid var(--line);
        background: var(--panel);
      }
      .chat-head {
        padding: 10px 14px;
        border-bottom: 1px solid var(--line);
        font-size: 12px;
        font-weight: 600;
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--muted);
      }
      .entries {
        flex: 1;
        min-height: 0;
        margin: 0;
        padding: 8px 10px;
        overflow: auto;
        list-style: none;
        display: flex;
        flex-direction: column;
        gap: 8px;
      }
      .entry {
        padding: 8px 10px;
        border-radius: 8px;
        background: #1c1f26;
        font-size: 13px;
        line-height: 1.45;
      }
      .entry b {
        display: block;
        margin-bottom: 2px;
        font-size: 10.5px;
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--muted);
      }
      .entry.who-agent {
        background: #241d33;
      }
      .entry.who-agent b {
        color: #c9a8ff;
      }
      .entry.who-you {
        background: #16262c;
      }
      .entry.who-you b {
        color: var(--run);
      }
      .entry p {
        margin: 0;
        white-space: pre-wrap;
      }
      .entry.entry-empty {
        color: var(--muted);
      }
      .touches {
        display: block;
        margin-top: 4px;
        font-size: 11px;
        color: var(--muted);
      }
      .compose {
        display: flex;
        gap: 6px;
        padding: 10px;
        border-top: 1px solid var(--line);
      }
      .compose textarea {
        flex: 1;
        height: 54px;
        padding: 6px 8px;
        border: 1px solid var(--line);
        border-radius: 8px;
        background: #0f1115;
        color: var(--ink);
        font: inherit;
        font-size: 13px;
        resize: none;
      }
      .compose .run-btn {
        align-self: flex-end;
      }
      .stage-pick {
        display: inline-flex;
        align-items: center;
        gap: 5px;
      }
      .stage-overlay {
        position: absolute;
        inset: 0;
        z-index: 20;
        display: flex;
        flex-direction: column;
        background: #050608;
      }
      .stage-bar {
        display: flex;
        align-items: center;
        gap: 12px;
        padding: 8px 14px;
        font-size: 13px;
        color: var(--muted);
      }
      .stage-bar > span:first-child {
        color: var(--ink);
        font-weight: 600;
      }
      .stage-bar button {
        margin-left: auto;
        font: inherit;
      }
      .stage-live {
        display: inline-flex;
        align-items: center;
        gap: 6px;
        color: var(--run);
      }
      .stage-body {
        position: relative;
        flex: 1;
        min-height: 0;
        overflow: auto;
      }
      .url {
        width: 220px;
        padding: 6px 10px;
        border: 1px solid var(--line);
        border-radius: 8px;
        background: #0f1115;
        color: var(--ink);
      }
      .spacer {
        flex: 1;
      }
      .zoom {
        display: flex;
        gap: 4px;
      }
      .z {
        min-width: 58px;
      }
      .copy-panel {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 8px 14px;
        padding: 10px 14px;
        font-size: 13px;
        background: #141c24;
        border-bottom: 1px solid var(--line);
      }
      .copy-what {
        color: var(--muted);
        flex-basis: 100%;
      }
      .copy-panel label {
        display: inline-flex;
        align-items: center;
        gap: 6px;
      }
      .copy-panel select,
      .copy-panel input[type='search'],
      .copy-panel input[type='text'] {
        font: inherit;
        padding: 3px 6px;
        border: 1px solid var(--line);
        border-radius: 6px;
        background: var(--panel);
        color: var(--ink);
      }
      .copy-note {
        color: #ffd27a;
      }
      .copy-link {
        color: #7cc8ff;
      }
      .node.start {
        box-shadow:
          0 0 0 3px #7cc8ff,
          var(--node-drop, 0 10px 30px rgba(0, 0, 0, 0.45));
      }
      .stat-badge {
        position: absolute;
        left: 0;
        top: 100%;
        margin-top: 6px;
        padding: 2px 9px;
        border-radius: 999px;
        background: #2a2e36;
        color: #d7dbe2;
        font-size: 11px;
        font-variant-numeric: tabular-nums;
        white-space: nowrap;
        pointer-events: none;
      }
      .last-run-sum {
        margin-left: 6px;
        font-size: 12px;
        font-variant-numeric: tabular-nums;
        white-space: nowrap;
      }
      .stat-badge.slowest {
        background: #f59e0b;
        color: #1b1206;
        font-weight: 700;
      }
      .about {
        margin: 0;
        padding: 10px 14px;
        border-bottom: 1px solid var(--line);
        font-size: 13px;
        line-height: 1.45;
        color: var(--ink);
        white-space: pre-line;
      }
      .chat-open {
        float: right;
        border: 1px solid var(--line);
        background: transparent;
        color: var(--muted);
        border-radius: 6px;
        padding: 1px 8px;
        font-size: 11px;
        cursor: pointer;
      }
      .chat-open:hover {
        color: var(--ink);
      }
      .start-badge {
        position: absolute;
        left: 0;
        bottom: 100%;
        margin-bottom: 6px;
        padding: 3px 10px;
        border-radius: 999px;
        background: #7cc8ff;
        color: #06131f;
        font-size: 12px;
        font-weight: 700;
        white-space: nowrap;
      }
      .status {
        padding: 6px 14px;
        font-size: 13px;
        color: #ffd27a;
        background: #221d10;
        border-bottom: 1px solid var(--line);
      }
      .viewport {
        position: relative;
        flex: 1;
        overflow: hidden;
        cursor: grab;
        touch-action: none;
        background-color: var(--board-bg, #0d0f12);
        transition: background-color 0.6s ease;
      }
      .viewport.busy {
        cursor: grabbing;
      }
      .dots {
        position: absolute;
        inset: 0;
        pointer-events: none;
        background-image: radial-gradient(
          circle,
          color-mix(in srgb, var(--board-bg, #0d0f12) 82%, #9aa3b2) 1.2px,
          transparent 1.3px
        );
      }
      .board {
        position: absolute;
        inset: 0;
        transform-origin: 0 0;
      }
      .board.easing {
        transition: transform 0.45s ease;
      }
      .skin-pick {
        max-width: 160px;
      }
      .bg-pick {
        display: inline-flex;
        align-items: center;
        gap: 2px;
      }
      .bg-pick input[type='color'] {
        width: 30px;
        height: 28px;
        padding: 2px;
        border: 1px solid var(--line);
        border-radius: 6px;
        background: var(--panel);
        cursor: pointer;
      }
      .bg-reset {
        padding: 2px 6px;
      }
      .body.clickable {
        cursor: pointer;
      }
      /* a prop: no frame or background; the bar shows on hover so it can be moved */
      .node.bare {
        background: transparent;
        box-shadow: none;
      }
      .node.bare > .bar {
        position: absolute;
        top: -30px;
        left: 0;
        right: 0;
        opacity: 0;
        border-radius: 6px;
        transition: opacity 0.2s;
        z-index: 4;
      }
      .node.bare:hover > .bar,
      .node.bare.selected > .bar {
        opacity: 1;
      }
      .node.bare > .body,
      .node.bare .scaler {
        overflow: visible;
        background: transparent;
      }
      .node.bare .scaler :deep(.boxel-card-container) {
        background: transparent;
        box-shadow: none;
        border: none;
      }
      .node.spill .scaler :deep(.boxel-card-container) {
        overflow: visible;
      }
      /* a bare card is a prop: its arrow handle only shows on hover */
      .node.bare .link-handle,
      .node.bare .resize {
        opacity: 0;
        transition: opacity 0.15s;
      }
      .node.bare:hover .link-handle,
      .node.bare.selected .link-handle,
      .node.bare:hover .resize,
      .node.bare.selected .resize {
        opacity: 1;
      }
      /* spotlight: the chosen card glows, the rest fall into shadow */
      .node.hidden-node {
        display: none;
      }
      .sayings {
        position: absolute;
        left: 16px;
        bottom: 44px;
        z-index: 20;
        display: flex;
        flex-direction: column;
        align-items: flex-start;
        gap: 6px;
        max-width: min(560px, 70%);
        pointer-events: none;
      }
      .saying {
        padding: 7px 12px;
        border-radius: 8px;
        background: rgba(21, 23, 27, 0.92);
        border: 1px solid var(--line);
        color: var(--ink);
        font-size: 14px;
        line-height: 1.35;
        box-shadow: 0 6px 18px rgba(0, 0, 0, 0.35);
      }
      .saying b {
        margin-right: 6px;
        color: var(--run);
      }
      .saying.big {
        font-size: 22px;
        padding: 10px 16px;
      }
      .node.spot-dim {
        opacity: 0.35;
      }
      .node.spot-lit {
        z-index: 3;
        box-shadow:
          0 0 0 2px var(--run),
          0 0 60px 10px color-mix(in srgb, var(--run) 45%, transparent);
      }
      .wires {
        position: absolute;
        left: 0;
        top: 0;
        width: 1px;
        height: 1px;
        overflow: visible;
        pointer-events: none;
      }
      .wire {
        fill: none;
        stroke: var(--k-text);
        stroke-width: 2.5;
        opacity: 0.75;
        transition:
          opacity 0.3s,
          stroke-width 0.3s;
      }
      .wire.k-number {
        stroke: var(--k-number);
      }
      .wire.k-flag {
        stroke: var(--k-flag);
      }
      .wire.k-card {
        stroke: var(--k-card);
      }
      .wire.k-image {
        stroke: var(--k-image);
      }
      .wire.k-file,
      .wire.k-files {
        stroke: var(--k-file);
      }
      .wire.draft {
        stroke-dasharray: 6 5;
        opacity: 0.9;
      }
      .wire.flow {
        stroke: var(--run);
        stroke-width: 4;
        opacity: 1;
        stroke-dasharray: 10 8;
        animation: flow 0.5s linear infinite;
        filter: drop-shadow(0 0 6px var(--run));
      }
      .wire.done {
        stroke: var(--ok);
        opacity: 1;
        stroke-width: 3;
        filter: drop-shadow(0 0 4px rgba(89, 211, 140, 0.6));
      }
      .wire.part {
        stroke: var(--k-card);
        stroke-dasharray: 2 7;
        stroke-linecap: round;
        stroke-width: 3;
      }
      .wire.goods {
        stroke: #e0a458;
        stroke-width: 4;
        opacity: 0.6;
      }
      .trucks {
        z-index: 3;
      }
      /* roads: asphalt with a dashed centre line; the base never lights up */
      .road-base {
        fill: none;
        stroke: var(--skin-base, #4a4d52);
        stroke-width: var(--skin-base-w, 22);
        stroke-linejoin: round;
        stroke-linecap: round;
      }
      .road-base.goods {
        stroke: color-mix(in srgb, var(--skin-base, #4a4d52) 85%, black);
        stroke-width: calc(var(--skin-base-w, 22) + 4);
      }
      .road-base.part {
        stroke: color-mix(in srgb, var(--skin-base, #4a4d52) 80%, #a08cc0);
        stroke-width: calc(var(--skin-base-w, 22) * 0.45);
      }
      .wire.road-line,
      .arrow.road-line {
        stroke: var(--skin-line, #f2f0e6);
        stroke-width: var(--skin-line-w, 2);
        stroke-dasharray: var(--skin-dash, 12 10);
        opacity: 0.9;
        filter: none;
      }
      .wire.road-line.flow,
      .wire.road-line.pulse,
      .arrow.road-line.flow,
      .arrow.road-line.pulse,
      .arrow.road-line.lit {
        stroke: var(--run);
        stroke-width: 3;
        filter: drop-shadow(0 0 6px var(--run));
      }
      .wire.road-line.done,
      .arrow.road-line.done {
        stroke: var(--ok);
      }
      /* road boards are grass unless the board has its own background */
      .cascade.roads .viewport {
        background-color: var(--board-bg, var(--skin-bg, #0d0f12));
      }
      .cascade.roads .dots {
        opacity: 0.35;
      }
      .wire.pulse {
        stroke: var(--run);
        stroke-width: 3.5;
        opacity: 1;
        filter: drop-shadow(0 0 8px var(--run));
        transition: none;
      }
      .wire.failed {
        stroke: var(--bad);
        opacity: 1;
      }
      @keyframes flow {
        to {
          stroke-dashoffset: -18;
        }
      }
      .wire-hit {
        fill: none;
        stroke: transparent;
        stroke-width: 16;
        vector-effect: non-scaling-stroke;
        pointer-events: stroke;
        cursor: pointer;
      }
      .wire.picked {
        stroke: #ff6b6b !important;
        stroke-width: 4;
      }
      .wire-pick {
        position: absolute;
        z-index: 30;
        display: flex;
        align-items: center;
        gap: 6px;
        padding: 4px 4px 4px 10px;
        border: 1px solid #ff6b6b;
        border-radius: 14px;
        background: var(--panel);
        color: var(--ink);
        font-size: 12px;
        white-space: nowrap;
        box-shadow: 0 6px 18px rgba(0, 0, 0, 0.45);
      }
      .pick-rows {
        display: grid;
        gap: 4px;
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .pick-rows li {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 10px;
      }
      .pick-remove {
        padding: 2px 10px;
        border: 0;
        border-radius: 999px;
        background: #ff6b6b;
        color: #1b0b0b;
        font: inherit;
        font-weight: 700;
        cursor: pointer;
      }
      .node {
        position: absolute;
        display: flex;
        flex-direction: column;
        background: var(--node);
        border-radius: 10px;
        box-shadow:
          var(--node-drop, 0 10px 30px rgba(0, 0, 0, 0.45)),
          0 0 0 1px var(--node-ring, #4a5160);
        transition:
          box-shadow 0.3s,
          opacity 0.3s;
        z-index: 2;
      }
      .node.pill {
        border-radius: 22px;
        background: #1c2230;
      }
      .node.pill .bar {
        border-radius: 22px 22px 0 0;
        background: #1c2230;
        padding-left: 10px;
      }
      .node.pill .body {
        border-radius: 0 0 22px 22px;
        background: #1c2230;
      }
      .node.pill .resize {
        display: none;
      }
      .node.pill .type {
        display: none;
      }
      .kind-tag {
        flex: none;
        padding: 2px 6px;
        border-radius: 4px;
        background: #94a3b8;
        color: #0c0f14;
        font:
          700 10px/1.3 ui-monospace,
          'JetBrains Mono',
          monospace;
        letter-spacing: 0.04em;
      }
      .kind-tag.k-in {
        background: #2dd4bf;
      }
      .kind-tag.k-out {
        background: #60a5fa;
      }
      .kind-tag.k-ai {
        background: #a78bfa;
      }
      .kind-tag.k-person {
        background: #ffc94d;
      }
      .kind-tag.k-step {
        background: #f9a8d4;
      }
      .kind-tag.k-rule {
        background: #fb923c;
      }
      .kind-tag.k-each {
        background: #34d399;
      }
      .node.each {
        z-index: -1;
        background: rgba(52, 211, 153, 0.04);
        border: 2px dashed rgba(52, 211, 153, 0.55);
        box-shadow: none;
        pointer-events: none;
      }
      .node.each > .bar {
        background: rgba(20, 60, 48, 0.85);
      }
      .node.each > .bar,
      .node.each .ports,
      .node.each .resize,
      .node.each .settings,
      .node.each .each-head,
      .node.each .handle {
        pointer-events: auto;
      }
      .node.each .body {
        position: relative;
        background: transparent;
        overflow: visible;
      }
      .each-head {
        position: absolute;
        left: 10px;
        top: 8px;
        display: flex;
        flex-direction: column;
        gap: 6px;
        width: 220px;
      }
      .each-list {
        min-height: 56px;
        max-height: 140px;
        resize: vertical;
        background: rgba(10, 30, 24, 0.85);
        color: #d1fae5;
        border: 1px solid rgba(52, 211, 153, 0.4);
        border-radius: 8px;
        padding: 6px 8px;
        font: 13px/1.4 var(--font-sans, system-ui, sans-serif);
      }
      .each-now {
        align-self: flex-start;
        font-size: 12px;
        font-weight: 700;
        color: #052e22;
        background: #34d399;
        border-radius: 999px;
        padding: 2px 10px;
      }
      .node.rule .note-text {
        background: #fff1e0;
        border-left: 6px solid #fb923c;
      }
      .arrow.then {
        stroke: #9aa3b2;
        stroke-dasharray: 2 6;
        stroke-linecap: round;
      }
      .arrow-chip.then {
        border-color: #9aa3b2;
      }
      .badge.then {
        background: #3a4150;
        color: #d7dce5;
      }
      .then-toggle {
        font-size: 11px;
        width: auto !important;
        padding: 0 6px;
      }
      .then-toggle.on {
        color: #ffd166;
      }
      .sketch .arrow.intent {
        stroke: #9aa3b2;
        stroke-dasharray: none;
      }
      .sketch .arrow-chip.intent {
        border-color: #3a4150;
      }
      .sketch .arrow-chip .badge,
      .sketch .stat-badge,
      .sketch .start-badge {
        display: none;
      }
      .node.pill .note-text {
        background: #1c2230;
        color: #c4cad4;
        font-size: 12px;
      }
      .arrow.skipped,
      .wire.skipped {
        stroke: #6b7280;
        stroke-width: 2;
        stroke-dasharray: 1 7;
        stroke-linecap: round;
        opacity: 0.8;
      }
      .arrow-chip.skipped.shown {
        opacity: 0.8;
      }
      .node.selected {
        box-shadow:
          var(--node-drop, 0 10px 30px rgba(0, 0, 0, 0.45)),
          0 0 0 2px #59606d;
      }
      .node.queued {
        opacity: 0.55;
      }
      .node.skip > :not(.bar):not(.skip-tag):not(.settings) {
        opacity: 0.4;
        filter: grayscale(1);
        transition:
          opacity 0.15s,
          filter 0.15s;
      }
      /* skipped cards are greyed; point at one to read it */
      .node.skip:hover > :not(.bar):not(.skip-tag):not(.settings),
      .node.skip.selected > :not(.bar):not(.skip-tag):not(.settings) {
        opacity: 1;
        filter: none;
      }
      .node.skip {
        outline: 2px dashed #8b919c;
        outline-offset: 3px;
      }
      /* waiting for files this run */
      .node.waits {
        outline: 2px dashed #ffc94d;
        outline-offset: 3px;
      }
      .skip-tag {
        position: absolute;
        right: 0;
        bottom: 100%;
        margin-bottom: 6px;
        padding: 2px 9px;
        border-radius: 999px;
        background: #3a3f49;
        color: #e6e8ec;
        font-size: 11px;
        font-weight: 600;
        white-space: nowrap;
        pointer-events: none;
      }
      .skip-toggle {
        display: flex;
        align-items: center;
        gap: 6px;
      }
      .node.running {
        box-shadow:
          0 0 0 2px var(--run),
          0 0 28px rgba(91, 227, 255, 0.55);
        animation: pulse 0.9s ease-in-out infinite;
      }
      .node.done {
        box-shadow:
          var(--node-drop, 0 10px 30px rgba(0, 0, 0, 0.45)),
          0 0 0 2px var(--ok);
      }
      .node.failed {
        box-shadow:
          var(--node-drop, 0 10px 30px rgba(0, 0, 0, 0.45)),
          0 0 0 2px var(--bad);
      }
      .node.waiting {
        box-shadow:
          0 0 0 2px #ffc94d,
          0 0 28px rgba(255, 201, 77, 0.5);
        animation: waitpulse 1.8s ease-in-out infinite;
      }
      .node.halted {
        box-shadow:
          var(--node-drop, 0 10px 30px rgba(0, 0, 0, 0.45)),
          0 0 0 2px #ffc94d;
      }
      @keyframes waitpulse {
        50% {
          box-shadow:
            0 0 0 2px #ffc94d,
            0 0 44px rgba(255, 201, 77, 0.75);
        }
      }
      @keyframes pulse {
        50% {
          box-shadow:
            0 0 0 2px var(--run),
            0 0 44px rgba(91, 227, 255, 0.8);
        }
      }
      .bar {
        display: flex;
        align-items: center;
        gap: 6px;
        box-sizing: border-box;
        height: 34px;
        padding: 0 8px 0 12px;
        border-radius: 10px 10px 0 0;
        background: #262a33;
        cursor: move;
        user-select: none;
        touch-action: none;
        flex: none;
      }
      .node-title {
        flex: 1;
        min-width: 0;
        overflow: hidden;
        white-space: nowrap;
        text-overflow: ellipsis;
        font-size: 13px;
        font-weight: 700;
      }
      .type {
        font-size: 10.5px;
        color: var(--muted);
        white-space: nowrap;
      }
      .icon {
        width: 24px;
        height: 24px;
        padding: 0;
        border: 0;
        border-radius: 6px;
        background: transparent;
        color: var(--muted);
        cursor: pointer;
      }
      .icon:hover,
      .icon.on {
        background: #343945;
        color: var(--ink);
      }
      .ports {
        box-sizing: border-box;
        padding: 6px 0;
        flex: none;
        font-size: 11.5px;
        border-bottom: 1px solid var(--line);
      }
      .port-row {
        display: grid;
        grid-template-columns: minmax(0, 1fr) minmax(0, 1fr);
        column-gap: 8px;
        height: 22px;
        align-items: center;
      }
      .port {
        position: relative;
        display: flex;
        align-items: center;
        gap: 6px;
        color: var(--muted);
        white-space: nowrap;
        overflow: visible;
        min-width: 0;
      }
      .port.in {
        padding-left: 12px;
      }
      /* a long name stops short of the other column (full name on hover) */
      .port-label {
        min-width: 0;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .port.out {
        justify-content: flex-end;
        padding-right: 12px;
        grid-column: 2;
      }
      .port.wired {
        color: var(--ink);
      }
      .port {
        cursor: crosshair;
        touch-action: none;
        user-select: none;
      }
      .port:hover {
        color: var(--ink);
        background: rgba(255, 255, 255, 0.04);
      }
      .dot::before {
        content: '';
        position: absolute;
        inset: -7px;
        border-radius: 50%;
      }
      .wiring .node {
        cursor: copy;
      }
      .wiring .port.in .dot,
      .wiring .port.out .dot {
        transform: scale(1.3);
        box-shadow: 0 0 0 4px rgba(91, 227, 255, 0.18);
      }
      .wiring .port.in:hover,
      .wiring .port.out:hover {
        color: var(--run);
        background: rgba(91, 227, 255, 0.1);
      }
      .dot {
        position: absolute;
        top: 50%;
        width: 11px;
        height: 11px;
        margin-top: -5.5px;
        border-radius: 50%;
        background: var(--node);
        border: 2px solid var(--k-text);
        box-sizing: border-box;
      }
      .port.in .dot {
        left: -5.5px;
      }
      .port.out .dot {
        right: -5.5px;
      }
      .port.wired .dot {
        background: var(--k-text);
      }
      .dot.k-number {
        border-color: var(--k-number);
      }
      .dot.k-flag {
        border-color: var(--k-flag);
      }
      .dot.k-card {
        border-color: var(--k-card);
      }
      .dot.k-image {
        border-color: var(--k-image);
      }
      .port.wired .dot.k-image {
        background: var(--k-image);
      }
      .dot.k-file,
      .dot.k-files {
        border-color: var(--k-file);
      }
      .port.wired .dot.k-file,
      .port.wired .dot.k-files {
        background: var(--k-file);
      }
      .port.wired .dot.k-number {
        background: var(--k-number);
      }
      .port.wired .dot.k-flag {
        background: var(--k-flag);
      }
      .port.wired .dot.k-card {
        background: var(--k-card);
      }
      .dot:hover {
        transform: scale(1.35);
      }
      .settings {
        display: flex;
        align-items: center;
        gap: 12px;
        padding: 6px 12px;
        font-size: 12px;
        background: #191c22;
        border-bottom: 1px solid var(--line);
      }
      .settings select,
      .settings button {
        font: inherit;
        background: #262a33;
        color: var(--ink);
        border: 1px solid var(--line);
        border-radius: 6px;
      }
      .size {
        display: flex;
        align-items: center;
        gap: 6px;
      }
      .body {
        position: relative;
        flex: 1;
        min-height: 0;
        overflow: hidden;
        border-radius: 0 0 10px 10px;
        background: #fff;
        color: #111;
      }
      .scaler {
        position: absolute;
        top: 0;
        left: 0;
        width: calc(100% / var(--node-scale, 1));
        height: calc(100% / var(--node-scale, 1));
        transform: scale(var(--node-scale, 1));
        transform-origin: 0 0;
        overflow: auto;
      }
      .picture {
        display: block;
        width: 100%;
        height: 100%;
        object-fit: contain;
        background: #0a0b0d;
      }
      .empty-slot {
        display: grid;
        place-content: center;
        gap: 4px;
        height: 100%;
        padding: 12px;
        text-align: center;
        color: #8a8f98;
        font-size: 12px;
        line-height: 1.4;
        border: 1.5px dashed #3a3f48;
        border-radius: 8px;
        cursor: pointer;
      }
      .empty-slot strong {
        color: #c9ced6;
        font-size: 13px;
      }
      .empty-slot .pick {
        color: #7dd3fc;
        text-decoration: underline;
      }
      .missing {
        display: grid;
        place-items: center;
        height: 100%;
        color: #8a8f98;
        font-size: 13px;
      }
      .resize {
        position: absolute;
        right: 0;
        bottom: 0;
        width: 16px;
        height: 16px;
        cursor: nwse-resize;
        touch-action: none;
        background: linear-gradient(
          135deg,
          transparent 50%,
          rgba(0, 0, 0, 0.3) 50%
        );
        border-radius: 0 0 10px 0;
      }
      .empty {
        position: absolute;
        left: 0;
        top: 0;
        display: grid;
        gap: 6px;
        width: 380px;
        padding: 24px;
        border: 1px dashed #3a404b;
        border-radius: 12px;
        color: var(--muted);
        font-size: 13px;
      }
      .empty strong {
        color: var(--ink);
        font-size: 15px;
      }
      .log {
        position: absolute;
        left: 14px;
        bottom: 40px;
        width: min(520px, calc(100% - 28px));
        max-height: 46%;
        overflow: auto;
        padding: 12px 14px;
        border: 1px solid #1f3b2a;
        border-radius: 10px;
        background: rgba(5, 9, 7, 0.92);
        font-family: 'JetBrains Mono', 'SF Mono', Menlo, monospace;
        font-size: 12px;
        line-height: 1.55;
        color: #b9f5c9;
        z-index: 5;
        box-shadow: 0 10px 40px rgba(0, 0, 0, 0.6);
      }
      /* stays at the top while the log scrolls, so Hide is always reachable */
      .log-head {
        position: sticky;
        top: -12px;
        margin: -12px -14px 8px;
        padding: 6px 10px 6px 14px;
        display: flex;
        align-items: center;
        justify-content: space-between;
        background: rgba(5, 9, 7, 0.98);
        border-bottom: 1px solid #1f3b2a;
        color: #5d7f69;
        z-index: 1;
      }
      .log-x {
        border: 1px solid #1f3b2a;
        border-radius: 6px;
        padding: 2px 8px;
        background: none;
        color: #b9f5c9;
        cursor: pointer;
        font: inherit;
      }
      .log-x:hover {
        background: #10241a;
      }
      .log-tab {
        position: absolute;
        left: 14px;
        bottom: 40px;
        z-index: 5;
        padding: 6px 12px;
        border: 1px solid #1f3b2a;
        border-radius: 8px;
        background: rgba(5, 9, 7, 0.92);
        color: #b9f5c9;
        font:
          12px 'JetBrains Mono',
          'SF Mono',
          Menlo,
          monospace;
        cursor: pointer;
      }
      .line {
        display: flex;
        gap: 10px;
        white-space: pre-wrap;
      }
      .line b {
        font-weight: 700;
        white-space: pre;
      }
      .line.ok b {
        color: #4be08a;
      }
      .line.run b {
        color: #ffd166;
        animation: blink 0.8s steps(2) infinite;
      }
      .line.fail b,
      .line.fail span {
        color: #ff7b7b;
      }
      .line.held b,
      .line.held span {
        color: #ffc94d;
      }
      .line.info {
        color: #7fa58c;
      }
      @keyframes blink {
        50% {
          opacity: 0.25;
        }
      }
      .hint {
        position: absolute;
        right: 14px;
        bottom: 10px;
        font-size: 11.5px;
        color: var(--muted);
        pointer-events: none;
      }
      .viewport.light {
        --node-drop: 0 6px 18px rgba(15, 20, 30, 0.16);
      }
      .viewport.light .hint {
        color: #4b5260;
      }
      /* arrow labels: only for the card under the pointer, unless Labels is on */
      .arrow-chip {
        transition: opacity 0.15s;
      }
      .arrow-chip:not(.shown) {
        opacity: 0;
        pointer-events: none;
      }
      .plain.on {
        border-color: var(--run);
        color: var(--run);
      }
      /* the monitor: the working card, small, while you look elsewhere */
      .pip {
        position: absolute;
        right: 14px;
        bottom: 34px;
        z-index: 25;
        width: 320px;
        border: 1px solid var(--line);
        border-radius: 10px;
        overflow: hidden;
        background: var(--panel);
        box-shadow: 0 12px 30px rgba(0, 0, 0, 0.45);
      }
      .pip.running {
        border-color: var(--run);
      }
      .pip.done {
        border-color: var(--ok);
      }
      .pip.failed {
        border-color: var(--bad);
      }
      .pip-bar {
        display: flex;
        align-items: center;
        gap: 6px;
        padding: 4px 4px 4px 10px;
        background: #262a33;
      }
      .pip-dot {
        width: 8px;
        height: 8px;
        border-radius: 50%;
        background: var(--muted);
      }
      .pip.running .pip-dot {
        background: var(--run);
        animation: pipblink 1s ease-in-out infinite;
      }
      @keyframes pipblink {
        50% {
          opacity: 0.3;
        }
      }
      .pip.done .pip-dot {
        background: var(--ok);
      }
      .pip.failed .pip-dot {
        background: var(--bad);
      }
      .pip-title {
        flex: 1;
        min-width: 0;
        padding: 2px 0;
        border: 0;
        background: transparent;
        color: var(--ink);
        font-family: inherit;
        font-size: 12.5px;
        font-weight: 600;
        text-align: left;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
        cursor: pointer;
      }
      .pip-tab {
        position: absolute;
        right: 14px;
        bottom: 34px;
        z-index: 25;
        max-width: 280px;
        padding: 6px 12px;
        border: 1px solid var(--line);
        border-radius: 999px;
        background: var(--panel);
        color: var(--ink);
        font: inherit;
        font-size: 12.5px;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
        cursor: pointer;
        box-shadow: 0 6px 18px rgba(0, 0, 0, 0.35);
      }
      .pip-body {
        position: relative;
        overflow: hidden;
        background: #fff;
        color: #111;
      }
      .pip-scaler {
        position: absolute;
        top: 0;
        left: 0;
        transform-origin: 0 0;
        pointer-events: none;
        overflow: hidden;
      }
    </style>
  </template>
}

// embedded and fitted: a small drawing of the board (boxes and wires)
class CascadeSummary extends Component<typeof CardCascade> {
  get map() {
    const nodes = this.args.model?.nodes ?? [];
    const wires = this.args.model?.wires ?? [];
    if (!nodes.length) return null;
    const bs = nodes.map((n) => ({
      key: n.key,
      x: n.x ?? 0,
      y: n.y ?? 0,
      w: n.w ?? 360,
      h: n.h ?? 300,
    }));
    const x0 = Math.min(...bs.map((b) => b.x)) - 40;
    const y0 = Math.min(...bs.map((b) => b.y)) - 40;
    const x1 = Math.max(...bs.map((b) => b.x + b.w)) + 40;
    const y1 = Math.max(...bs.map((b) => b.y + b.h)) + 40;
    const at = (k: string | undefined) => bs.find((b) => b.key === k);
    const links = wires
      .map((w) => {
        const a = at(w.from);
        const b = at(w.to);
        return a && b
          ? curve({ x: a.x + a.w, y: a.y + 60 }, { x: b.x, y: b.y + 60 })
          : null;
      })
      .filter((d): d is string => !!d);
    return { viewBox: `${x0} ${y0} ${x1 - x0} ${y1 - y0}`, boxes: bs, links };
  }
  get counts() {
    const n = this.args.model?.nodes?.length ?? 0;
    const w = this.args.model?.wires?.length ?? 0;
    return `${n} card${n === 1 ? '' : 's'} · ${w} wire${w === 1 ? '' : 's'}`;
  }
  <template>
    <article class='summary'>
      {{#if this.map}}
        <svg
          class='map'
          viewBox={{this.map.viewBox}}
          preserveAspectRatio='xMidYMid meet'
          aria-hidden='true'
        >
          {{#each this.map.links as |d|}}
            <path d={{d}} class='link' />
          {{/each}}
          {{#each this.map.boxes as |b|}}
            <rect
              x={{b.x}}
              y={{b.y}}
              width={{b.w}}
              height={{b.h}}
              rx='18'
              class='box'
            />
            <rect
              x={{b.x}}
              y={{b.y}}
              width={{b.w}}
              height='40'
              rx='18'
              class='head'
            />
          {{/each}}
        </svg>
      {{/if}}
      <div class='meta'>
        <strong>{{if @model.name @model.name 'Card Cascade'}}</strong>
        <span>{{this.counts}}</span>
      </div>
    </article>
    <style scoped>
      .summary {
        container-type: size;
        position: relative;
        height: 100%;
        min-height: 120px;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        background: #0d0f12;
        color: #e6e8ec;
        font-family: var(--font-sans, 'Inter', system-ui, sans-serif);
        overflow: hidden;
      }
      .map {
        flex: 1;
        min-height: 0;
        width: 100%;
        padding: 8px;
        box-sizing: border-box;
      }
      .link {
        fill: none;
        stroke: #5be3ff;
        stroke-width: 10;
        opacity: 0.8;
      }
      .box {
        fill: #1d2027;
        stroke: #3a404b;
        stroke-width: 4;
      }
      .head {
        fill: #2b303a;
      }
      .meta {
        display: flex;
        justify-content: space-between;
        align-items: baseline;
        gap: 8px;
        padding: 8px 12px 10px;
        font-size: 13px;
      }
      .meta span {
        color: #8b919c;
        font-size: 12px;
        white-space: nowrap;
      }
      .meta strong {
        overflow: hidden;
        white-space: nowrap;
        text-overflow: ellipsis;
      }
      @container (max-height: 90px) {
        .map {
          display: none;
        }
      }
    </style>
  </template>
}

class CascadeEdit extends Component<typeof CardCascade> {
  get counts() {
    const m = this.args.model;
    const n = (m?.nodes ?? []).length;
    const w = (m?.wires ?? []).length;
    return `${n} card${n === 1 ? '' : 's'} and ${w} line${w === 1 ? '' : 's'}`;
  }
  <template>
    <div class='edit'>
      <label>Name <@fields.name /></label>
      <label>About this board
        <small>A few plain sentences on what the board does. Shown at the top of
          its Conversation panel.</small>
        <@fields.about /></label>
      <label>Background colour
        <small>Leave empty for the default dark board.</small>
        <@fields.background /></label>
      <label>Line style
        <small>How the lines between cards look. Empty: plain cables.</small>
        <@fields.skin /></label>
      <label>Update lines live
        <small>On: values move along the lines as soon as they change, without
          pressing ▶ Run.</small>
        <@fields.liveWires /></label>
      <fieldset>
        <legend>Simulation</legend>
        <small>Used by ▶ Simulate, which shows items flowing from card to card
          along the lines. Boards without it can leave these empty.</small>
        <label>Batch size
          <small>How many items travel along a line together. Empty: 10.</small>
          <@fields.truckSize /></label>
        <label>Flow speed
          <small>How fast a batch moves along a line, in board pixels a second.
            Empty: 90.</small>
          <@fields.truckSpeed /></label>
      </fieldset>
      <label>Last run
        <small>The newest run's record: time and AI cost per step.</small>
        <@fields.lastRun /></label>
      <p class='note'>This board has
        {{this.counts}}. Move, add and wire them on the board itself.</p>
    </div>
    <style scoped>
      .edit {
        display: grid;
        gap: 16px;
        padding: 20px;
        max-width: 640px;
      }
      label {
        display: grid;
        gap: 6px;
        font-weight: 600;
        font-size: 14px;
      }
      small {
        font-weight: 400;
        color: var(--muted-foreground, #6b7280);
      }
      .note {
        margin: 0;
        color: var(--muted-foreground, #6b7280);
        font-size: 13px;
      }
      fieldset {
        display: grid;
        gap: 14px;
        margin: 0;
        padding: 14px 16px 16px;
        border: 1px solid var(--border, #e5e7eb);
        border-radius: 8px;
      }
      legend {
        padding: 0 6px;
        font-weight: 600;
        font-size: 14px;
      }
    </style>
  </template>
}

// the ids of every card a card links to, one level down (its link fields)
function linkedIds(card: any): string[] {
  const ids: string[] = [];
  if (!card || typeof card !== 'object') return ids;
  for (const name of Object.keys(getFields(card))) {
    let v: unknown;
    try {
      v = card[name];
    } catch {
      continue;
    }
    const list = Array.isArray(v) ? v : [v];
    for (const x of list)
      if (x instanceof CardDef && typeof (x as any).id === 'string')
        ids.push((x as any).id);
  }
  return ids;
}

export class CardCascade extends CardDef {
  static displayName = 'Card Cascade';
  static icon = WorkflowIcon;
  static prefersWideFormat = true;

  @field name = contains(StringField);
  @field nodes = containsMany(CascadeNode);
  @field wires = containsMany(Wire);
  // live wires: a change anywhere flows straight down the wires, no Run needed
  @field liveWires = contains(BooleanField);
  // 'road': wires are drawn as roads (goods wires carry trucks either way)
  @field wireStyle = contains(StringField);
  // 'advanced' shows every port; otherwise the board is simple: cards, arrows
  // and notes, with an arrow opened to see its ports
  @field view = contains(StringField);
  // sketch: draw first, build later; arrows show no "needs wiring" badges
  @field sketch = contains(BooleanField);
  // a copied board that hasn't run yet: it highlights where to start
  @field fresh = contains(BooleanField);
  // when a run started (cleared when it ends): another tab or person sees the
  // board is busy before starting a second run over it
  @field runningAt = contains(DateTimeField);
  // what this board is for, in a few plain sentences: pinned at the top of
  // the Conversation panel, so it reads without opening the agent
  @field about = contains(TextAreaField);
  // the board's change log (you, the agent, the board itself); the newest 60
  @field activity = containsMany(CascadeEntry);
  // the newest run's record: time and AI cost per step (it links the one before)
  @field lastRun = linksTo(() => CascadeRun);
  // how much a truck carries, and how fast it drives (board pixels a second)
  @field truckSize = contains(NumberField);
  @field truckSpeed = contains(NumberField);
  // the board's background colour (any CSS colour; blank is the default)
  @field background = contains(ColorField);
  // how the wires look: a Wire Skin card (blank: cables, or roads if
  // wireStyle is 'road')
  @field skin = linksTo(WireSkin);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: CardCascade) {
      return this.name || 'Card Cascade';
    },
  });

  static isolated = CascadeBoard;
  static embedded = CascadeSummary;
  static fitted = CascadeSummary;
  // The board's own settings. Its cards and lines are edited on the board:
  // the default form would draw an editor for every field of every node and
  // wire, which is slow on a big board.
  static edit = CascadeEdit;
}
