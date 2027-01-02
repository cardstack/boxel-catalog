// Use this board: copy a Card Cascade board into a workspace of your own, the
// way ComfyUI imports a workflow, except the "custom nodes" come along too.
//
// It copies a mirror of the board's corner of its workspace into one folder:
//   - the board and the cards on it, and the cards they link to in the same
//     workspace (a saved wire skin, a post's author), followed link by link,
//   - the code they're made from, and everything that code imports from the
//     same workspace (followed import by import), plus files the code points
//     at (new URL('./…', import.meta.url)) and a skill's tool modules,
//   - the files the board shows (a dropped-in photo).
// Because the folder keeps the same layout, every relative import still works,
// and links between copied cards are written relative so they point at the
// copies (a link to the original would hold a card of the original's type,
// which the copy's code rejects). The copy never changes when the original
// does: it has its own code.
//
// Unless asked to keep results, the copy starts clean: a card that runs on the
// board keeps only the fields it lists as its settings (static cascadeInputs,
// an allow-list, so whatever else a run wrote stays behind), inputs a wire
// fills are left out (the next Run fills them), and so are the board's run
// history and files wires brought to file nodes.
import { CardDef, getFields, realmURL } from '@cardstack/base/card-api';
import WriteTextFileCommand from '@cardstack/boxel-host/tools/write-text-file';
import WriteBinaryFileCommand from '@cardstack/boxel-host/tools/write-binary-file';
import GetCardCommand from '@cardstack/boxel-host/tools/get-card';
import GetAllRealmMetasCommand from '@cardstack/boxel-host/tools/get-all-realm-metas';

export type CopyOptions = {
  // the workspace to copy into (its URL)
  realm: string;
  // the folder in it (made unique if it's taken)
  folder?: string;
  // keep what the cards made (pictures, scores, rounds)
  keepResults?: boolean;
  onProgress?: (text: string) => void;
};
export type CopyResult = {
  boardId: string;
  folder: string;
  files: number;
  code: number;
  cards: number;
};

const CODE_EXT = ['.gts', '.ts', '.gjs', '.js'];
const isCode = (p: string) => CODE_EXT.some((e) => p.endsWith(e));
// files code points at that are text (a skill, a shader, data): copied as text
const TEXT_EXT = [
  '.md',
  '.json',
  '.txt',
  '.csv',
  '.svg',
  '.css',
  '.html',
  '.yaml',
  '.yml',
  '.glsl',
  '.xml',
];
export const isText = (p: string) =>
  TEXT_EXT.some((e) => p.toLowerCase().endsWith(e));

export const slug = (s: string) =>
  (s ?? '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '')
    .slice(0, 40) || 'board';

// the workspaces you can write to
export async function writableRealms(
  commandContext: any,
): Promise<{ url: string; name: string }[]> {
  const res: any = await new GetAllRealmMetasCommand(commandContext).execute(
    undefined as never,
  );
  return (res?.results ?? [])
    .filter((r: any) => r?.canWrite)
    .map((r: any) => ({
      url: String(r.realmIdentifier ?? r.url ?? ''),
      // a workspace with an empty name shows its address, not a blank line
      name: String(r.info?.name || r.realmIdentifier || r.url || ''),
    }))
    .filter((r: { url: string }) => r.url);
}

function base64Of(buf: ArrayBuffer) {
  let s = '';
  const bytes = new Uint8Array(buf);
  for (let i = 0; i < bytes.length; i += 0x8000)
    s += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(s);
}

// the relative imports and file references in a module's source
export function referencesIn(source: string) {
  const out = new Set<string>();
  const patterns = [
    /(?:import|export)\s[^'"]*?from\s*['"](\.{1,2}\/[^'"]+)['"]/g,
    /import\s*['"](\.{1,2}\/[^'"]+)['"]/g,
    /import\(\s*['"](\.{1,2}\/[^'"]+)['"]\s*\)/g,
    /new URL\(\s*['"](\.{1,2}\/[^'"]+)['"]\s*,\s*import\.meta\.url\s*\)/g,
    // a skill's tools: `module: ../../commands/x`
    /^\s*module:\s*['"]?(\.{1,2}\/[^\s'"]+)['"]?\s*$/gm,
  ];
  for (const re of patterns)
    for (const m of source.matchAll(re)) if (!m[1].endsWith('/')) out.add(m[1]);
  return [...out];
}

// a link from one card file to another, both given from the workspace root,
// written relative the way the board's own links are ('../WireSkin/x')
export function relativeLink(fromPath: string, toPath: string) {
  const from = fromPath.split('/').slice(0, -1);
  const to = toPath.split('/');
  let same = 0;
  while (same < from.length && same < to.length - 1 && from[same] === to[same])
    same++;
  const up = from.length - same;
  return (up ? '../'.repeat(up) : './') + to.slice(same).join('/');
}

// a card instance document, as opposed to any other JSON file in the workspace
export function isCardDoc(doc: any) {
  const d = doc?.data;
  return (
    !!d &&
    typeof d === 'object' &&
    d.type === 'card' &&
    typeof d.meta?.adoptsFrom?.module === 'string'
  );
}

// a board rarely links to more cards than this; past it, links go to the originals
const MAX_LINKED = 150;

// the board's run history (lastRun → previous → each step's made cards and
// files) is a result: a copy without results drops it before links are followed
export function dropRunHistory(boardDoc: any) {
  const rels = boardDoc?.data?.relationships ?? {};
  for (const k of Object.keys(rels))
    if (k === 'lastRun' || k.startsWith('lastRun.')) delete rels[k];
}

// a card's path in the workspace from its id. Ids are usually web addresses
// under the workspace's; a card in the catalog has a prefix id instead
// (@cardstack/catalog/samples/…), whose path is what follows the prefix
export function pathIn(id: string, from: string): string | null {
  if (!id) return null;
  if (id.startsWith(from)) return id.slice(from.length);
  const prefixed = id.match(/^@[^/]+\/[^/]+\/(.+)$/);
  return prefixed ? prefixed[1] : null;
}

// the inputs a wire fills on each card of a board document, by the card's
// path. Read from the saved board, so a card that won't load is covered too
export function wiredInputs(
  boardDoc: any,
  boardPath: string,
  from: string,
): Map<string, string[]> {
  const data = boardDoc?.data ?? {};
  const nodes: any[] = data.attributes?.nodes ?? [];
  const rels: Record<string, any> = data.relationships ?? {};
  const ports = new Map<string, string[]>(); // node key → input ports
  for (const w of data.attributes?.wires ?? []) {
    if (!w?.to || !w?.toPort || w.mode === 'intent' || w.mode === 'part')
      continue;
    ports.set(w.to, [...(ports.get(w.to) ?? []), String(w.toPort)]);
  }
  const out = new Map<string, string[]>();
  nodes.forEach((n, i) => {
    const filled = ports.get(n?.key);
    if (!filled) return;
    const self = rels[`nodes.${i}.card`]?.links?.self;
    if (typeof self === 'string' && self) {
      const path = pathIn(new URL(self, from + boardPath).href, from);
      if (path)
        out.set(path, [...new Set([...(out.get(path) ?? []), ...filled])]);
    }
  });
  return out;
}

// clears each file node whose own file a wire brings (Write text file wired
// into a file node shows the file it wrote there): a copy without results
// starts without it, and the next Run brings it again
export function clearWiredFiles(boardDoc: any) {
  const data = boardDoc?.data ?? {};
  const rels: Record<string, any> = data.relationships ?? {};
  const filled = new Set(
    (data.attributes?.wires ?? [])
      .filter(
        (w: any) =>
          w?.toPort === 'file' && w.mode !== 'intent' && w.mode !== 'part',
      )
      .map((w: any) => w.to),
  );
  (data.attributes?.nodes ?? []).forEach((n: any, i: number) => {
    if (filled.has(n?.key) && !rels[`nodes.${i}.card`])
      delete rels[`nodes.${i}.file`];
  });
}

// What a copy without results keeps of a card.
//   keep: the fields that are its settings; everything else it holds is what
//         a run made. null: every field (a card the board doesn't run, like
//         a post or a note, is content, not results)
//   drop: fields to leave out anyway (inputs a wire fills: the next Run fills
//         them again)
export type CopyRule = { keep: string[] | null; drop: string[] };

// the fields a card keeps as its settings. A card that runs on the board
// (it has cascadeRun) lists them: static cascadeInputs, or
// cascadeInputFields() when they depend on how it's set up (a Command keeps
// the inputs of the command it's set to). It's an allow-list, so a field a
// card adds later is left out until it's listed: a runnable card that lists
// none keeps only its title and info. null: a card the board doesn't run
export function inputsOf(card: any): string[] | null {
  if (typeof card?.cascadeInputFields === 'function') {
    try {
      const own = card.cascadeInputFields();
      return Array.isArray(own) ? own : [];
    } catch {
      return [];
    }
  }
  const list = card?.constructor?.cascadeInputs;
  if (Array.isArray(list)) return list;
  return typeof card?.cascadeRun === 'function' ? [] : null;
}

let baseNames: Set<string> | null = null;
// the fields every card has (its title, description, theme): never results
function baseFieldNames() {
  baseNames ??= new Set(
    Object.keys(getFields(CardDef, { includeComputeds: true })),
  );
  return baseNames;
}

// leaves the named fields out of a card's data (attributes and links); a
// name can be a dotted path into a contained field (cardInfo.title)
export function stripFields(data: any, fields: string[]) {
  for (const f of fields) {
    const steps = f.split('.');
    let holder: any = data?.attributes;
    for (const step of steps.slice(0, -1))
      holder = holder && typeof holder === 'object' ? holder[step] : undefined;
    if (holder && typeof holder === 'object')
      delete holder[steps[steps.length - 1]];
    for (const k of Object.keys(data?.relationships ?? {}))
      if (k === f || k.startsWith(`${f}.`)) delete data.relationships[k];
  }
}

// keeps only the named fields (and the ones every card has) in a card's data
export function keepOnly(data: any, fields: string[]) {
  const ok = new Set([...baseFieldNames(), ...fields]);
  for (const k of Object.keys(data?.attributes ?? {}))
    if (!ok.has(k)) delete data.attributes[k];
  for (const k of Object.keys(data?.relationships ?? {}))
    if (!ok.has(k.split('.')[0])) delete data.relationships[k];
}

// applies a rule to a card's data
export function cleanCard(data: any, rule: CopyRule) {
  if (rule.keep) keepOnly(data, rule.keep);
  stripFields(data, rule.drop);
}

export const ruleOf = (card: any): CopyRule => ({
  keep: inputsOf(card),
  drop: [],
});

// the cards a node holds: its card, or each card of a group (a group has a
// list of cards and no card of its own)
export function nodeCards(n: any): any[] {
  const out: any[] = [];
  try {
    if (n?.card) out.push(n.card);
  } catch {
    /* not loaded: Use this board asks its type later */
  }
  try {
    for (const c of (n?.cards ?? []) as any[]) if (c) out.push(c);
  } catch {
    /* the same */
  }
  return out;
}

// the rule for each card on the board that's loaded (a group's cards too), by
// its path in the workspace; a card that isn't loaded is asked later
export function boardRules(nodes: any[], from: string): Map<string, CopyRule> {
  const rules = new Map<string, CopyRule>();
  for (const n of nodes ?? [])
    for (const card of nodeCards(n)) {
      const path = pathIn(String(card?.id ?? ''), from);
      if (path && !rules.has(path)) rules.set(path, ruleOf(card));
    }
  return rules;
}

// leaves results out of every card the copy takes, wherever it sits: on the
// board, stacked in a group, or linked from another card. A card not on the
// board is asked its rule (typeRule); when that can't be told, the card stays
// behind (false). Wired inputs (by path) are left out on top of the rule
export function resultStripper(opts: {
  rules: Map<string, CopyRule>;
  typeRule: (path: string, data: any) => Promise<CopyRule>;
  wired?: Map<string, string[]>;
  keepResults?: boolean;
}) {
  return async (path: string, data: any): Promise<boolean> => {
    if (opts.keepResults) return true;
    let rule: CopyRule;
    try {
      rule = opts.rules.has(path)
        ? opts.rules.get(path)!
        : await opts.typeRule(path, data);
    } catch {
      // its type won't load, so its results can't be told apart: it isn't
      // copied, and links to it stay pointed at the original
      return false;
    }
    cleanCard(data, {
      keep: rule.keep,
      drop: [...rule.drop, ...(opts.wired?.get(path) ?? [])],
    });
    return true;
  };
}

// the rule for a card reached only by a link, from the card itself (load).
// Its type says, asked once per type, unless its cards each say their own
// (cascadeInputFields(), like a Command): then each card is asked
export function typeRuleVia(
  load: (path: string) => Promise<any>,
  from: string,
) {
  const byType = new Map<string, CopyRule | null>(); // null: ask each card
  return async (path: string, data: any): Promise<CopyRule> => {
    const a = data?.meta?.adoptsFrom;
    const key =
      typeof a?.module === 'string'
        ? `${new URL(a.module, from + path).href}#${a.name ?? 'default'}`
        : `=${path}`;
    const known = byType.get(key);
    if (known) return known;
    const card: any = await load(path);
    const rule = ruleOf(card);
    if (!byType.has(key))
      byType.set(
        key,
        typeof card?.cascadeInputFields === 'function' ? null : rule,
      );
    return rule;
  };
}

// follows links from the docs to cards in the same workspace (`from`), adding
// each card read to docs; returns the files to copy. A path is read once,
// failed or not, and a .json file that isn't a card is a file, not a card
export async function followLinks(
  docs: Map<string, any>,
  opts: {
    from: string;
    read: (path: string) => Promise<string>;
    // leaves results out; false: leave the card behind (not copied, links to
    // it stay pointed at the original)
    strip?: (
      path: string,
      data: any,
    ) => void | boolean | Promise<void | boolean>;
    max?: number;
  },
): Promise<Set<string>> {
  const { from, read } = opts;
  const max = opts.max ?? MAX_LINKED;
  const inside = (abs: string) => abs.startsWith(from);
  const rel = (abs: string) => abs.slice(from.length);
  const toFollow = [...docs.keys()];
  const binaries = new Set<string>(); // path in the source workspace
  const tried = new Set<string>(); // each linked path is read at most once
  while (toFollow.length) {
    const path = toFollow.shift()!;
    const data = docs.get(path)?.data ?? {};
    if ((await opts.strip?.(path, data)) === false) {
      docs.delete(path);
      continue;
    }
    for (const v of Object.values<any>(data.relationships ?? {})) {
      const self = v?.links?.self;
      if (typeof self !== 'string' || !self) continue;
      const abs = new URL(self, from + path).href;
      if (!inside(abs)) continue;
      const raw = rel(abs);
      const target = raw.replace(/\.json$/, '');
      if (docs.has(target) || binaries.has(raw) || tried.has(raw)) continue;
      if (/\.[a-z0-9]+$/i.test(target)) {
        binaries.add(raw); // a file: copy it
        continue;
      }
      if (docs.size >= max) continue;
      tried.add(raw);
      try {
        const doc = JSON.parse(await read(`${target}.json`));
        if (raw.endsWith('.json') && !isCardDoc(doc)) {
          binaries.add(raw); // a .json file that isn't a card: copy it as is
          continue;
        }
        docs.set(target, doc);
        toFollow.push(target);
      } catch {
        /* gone or unreadable: the link stays pointed at the original */
      }
    }
  }
  return binaries;
}

class CompiledError extends Error {}

export async function copyBoard(
  commandContext: any,
  boardId: string,
  opts: CopyOptions,
): Promise<CopyResult> {
  const say = opts.onProgress ?? (() => undefined);
  const board: any = await new GetCardCommand(commandContext).execute({
    cardId: boardId,
  } as any);
  if (!(board instanceof CardDef)) throw new Error(`${boardId} isn’t a board`);
  const from = String((board as any)[realmURL]?.href ?? '');
  if (!from) throw new Error('couldn’t tell which workspace the board is in');
  const to = opts.realm.endsWith('/') ? opts.realm : `${opts.realm}/`;
  const inside = (abs: string) => abs.startsWith(from);
  const rel = (abs: string) => abs.slice(from.length);

  // the file exactly as written (the source, never the compiled module: that
  // has the original's identity baked in, and a copy made of it would save
  // its cards as the original's type)
  const read = async (path: string) => {
    const res = await fetch(from + path, {
      headers: { Accept: 'application/vnd.card+source' },
    });
    if (!res.ok) throw new Error(`${path}: ${res.status}`);
    const text = await res.text();
    // compiled modules stamp each class with Symbol.for("cardstack-ident");
    // source never does (written so this file doesn't match itself)
    if (
      isCode(path) &&
      /Symbol\.for\(\s*["']cardstack-ident["']\s*\)\s*\]\s*=/.test(text)
    )
      throw new CompiledError(`${path} came back compiled, not as source`);
    return text;
  };
  const exists = async (path: string) => {
    try {
      const res = await fetch(to + path, {
        headers: { Accept: 'application/vnd.card+source' },
      });
      return res.ok;
    } catch {
      return false;
    }
  };

  // where the board sits in its workspace
  const boardPath = pathIn(String(board.id), from);
  if (!boardPath) throw new Error('couldn’t tell where the board is');

  // a folder that's free
  let folder = slug(opts.folder || (board as any).name || 'board');
  for (let n = 2; (await exists(`${folder}/${boardPath}.json`)) && n < 50; n++)
    folder = `${slug(opts.folder || (board as any).name || 'board')}-${n}`;

  // 1. the instances: the board and the cards on it
  say('Reading the board…');
  const docs = new Map<string, any>(); // path (no .json) → JSON doc
  docs.set(boardPath, JSON.parse(await read(`${boardPath}.json`)));
  const nodes: any[] = (board as any).nodes ?? [];
  // what each card on the board (a group's cards too) keeps as its settings
  const rules = boardRules(nodes, from);
  // the board itself is content: its nodes and wires all come along
  rules.set(boardPath, { keep: null, drop: [] });
  // the inputs a wire fills, by card, from the saved board
  const wired = wiredInputs(docs.get(boardPath), boardPath, from);
  if (!opts.keepResults) {
    // the board's run history (lastRun → previous → each step's made cards
    // and files) is a result too: without results it isn't followed or copied
    dropRunHistory(docs.get(boardPath));
    // and so is a file a wire brought to a file node (the next Run brings it)
    clearWiredFiles(docs.get(boardPath));
  }
  for (const path of rules.keys()) {
    if (docs.has(path)) continue;
    try {
      docs.set(path, JSON.parse(await read(`${path}.json`)));
    } catch {
      /* unreadable: links to it stay pointed at the original */
    }
  }

  // a card only linked (from a card on the board, or deeper), or one on the
  // board that wasn't loaded, is asked for its rule
  const typeRule = typeRuleVia(
    (path) =>
      new GetCardCommand(commandContext).execute({
        cardId: from + path,
      } as any),
    from,
  );
  // results go first, so the links they hold (cards a run made) aren't followed
  const stripResults = resultStripper({
    rules,
    typeRule,
    wired,
    keepResults: opts.keepResults,
  });

  // 1b. the cards those cards link to in the same workspace (the board's saved
  // wire skin, a post's author, a theme), and what those link to. Their types
  // come from code the copy has its own copy of, so a link left pointing at
  // the original would hold a card of the wrong type and the copy wouldn't load
  say('Reading the cards it links to…');
  const binaries = await followLinks(docs, {
    from,
    read: (path) => read(path),
    strip: stripResults,
  });

  // 2. the code they're made from, and everything it imports
  say('Finding its code…');
  const code = new Map<string, string>(); // path → source
  const otherFiles = new Set<string>(); // non-code files the code points at
  const queue: string[] = [];
  const want = (abs: string) => {
    if (!inside(abs)) return;
    queue.push(rel(abs));
  };
  for (const [path, doc] of docs) {
    const mod = doc?.data?.meta?.adoptsFrom?.module;
    if (typeof mod === 'string') want(new URL(mod, from + path).href);
  }
  // every path asked for, with or without its extension, is looked at once
  // (code imports a skill whose tool imports the code again: a circle)
  const asked = new Set<string>();
  while (queue.length) {
    const p = queue.shift()!;
    if (asked.has(p) || code.has(p) || otherFiles.has(p)) continue;
    asked.add(p);
    if (asked.size > 300)
      throw new Error('its code reaches more than 300 files; stopping');
    say(
      `Finding its code… ${code.size} file${code.size === 1 ? '' : 's'} so far`,
    );
    const tries =
      /\.[a-z]+$/i.test(p) && !p.endsWith('.json')
        ? [p]
        : CODE_EXT.map((e) => p + e);
    let found = '';
    let text = '';
    for (const t of tries) {
      try {
        text = await read(t);
        found = t;
        break;
      } catch (e) {
        if (e instanceof CompiledError) throw e; // never skip code quietly
        /* not there: try the next extension */
      }
    }
    if (!found || asked.has(`=${found}`)) continue;
    asked.add(`=${found}`);
    if (!isCode(found) && !isText(found)) {
      // a picture, a sound, a model: copied byte for byte with the files,
      // never as text (that would garble it)
      otherFiles.add(found);
      binaries.add(found);
      continue;
    }
    if (!isCode(found)) otherFiles.add(found);
    code.set(found, text);
    for (const r of referencesIn(text)) want(new URL(r, from + found).href);
  }

  // 3. point each link at the copy when its card or file comes along (written
  // relative, so it works in the copy's folder even if the original was a
  // full URL), and at the original when it doesn't
  for (const [path, doc] of docs) {
    const data = doc?.data ?? {};
    for (const [k, v] of Object.entries<any>(data.relationships ?? {})) {
      const self = v?.links?.self;
      if (typeof self !== 'string' || !self) continue;
      const abs = new URL(self, from + path).href;
      if (!inside(abs)) continue;
      const raw = rel(abs);
      const target = binaries.has(raw) ? raw : raw.replace(/\.json$/, '');
      data.relationships[k] = {
        links: {
          self:
            docs.has(target) || binaries.has(target)
              ? relativeLink(path, target)
              : abs,
        },
      };
    }
  }

  // the copy says where it came from and where to start
  const bdoc = docs.get(boardPath).data;
  const wires: any[] = bdoc.attributes?.wires ?? [];
  const starts = (bdoc.attributes?.nodes ?? [])
    .filter(
      (n: any, i: number) =>
        (bdoc.relationships?.[`nodes.${i}.card`]?.links?.self ||
          bdoc.relationships?.[`nodes.${i}.file`]?.links?.self) &&
        wires.some((w) => w.from === n.key && w.mode !== 'intent') &&
        !wires.some(
          (w) => w.to === n.key && w.mode !== 'loop' && w.mode !== 'intent',
        ),
    )
    .map((n: any) => n.key);
  bdoc.attributes.fresh = true;
  // a copy isn't running, whatever the original was doing
  delete bdoc.attributes.runningAt;
  bdoc.attributes.activity = [
    {
      who: 'board',
      text: `Copied from “${(board as any).name ?? 'a board'}” (${board.id}) on ${new Date().toISOString().slice(0, 10)}, code and all, so it won’t change when the original does.${opts.keepResults ? '' : ' Its results were left out.'} Start with the highlighted card${starts.length === 1 ? '' : 's'}: set your own prompt or picture there, then ▶ Run.`,
      touches: starts.join(','),
      at: new Date().toISOString(),
    },
  ];

  // 4. write: code first (cards need it to load), then files, then cards, board last
  let written = 0;
  for (const [path, text] of code) {
    say(`Copying code ${++written}/${code.size}: ${path}`);
    await new WriteTextFileCommand(commandContext).execute({
      realm: to,
      path: `${folder}/${path}`,
      content: text,
      overwrite: false,
    } as any);
  }
  let files = 0;
  for (const path of binaries) {
    say(`Copying ${path}`);
    try {
      const res = await fetch(from + path);
      if (!res.ok) throw new Error(String(res.status));
      await new WriteBinaryFileCommand(commandContext).execute({
        realm: to,
        path: `${folder}/${path}`,
        base64Content: base64Of(await res.arrayBuffer()),
      } as any);
      files++;
    } catch {
      // can't copy it: point at the original instead
      for (const [docPath, doc] of docs)
        for (const [k, v] of Object.entries<any>(
          doc?.data?.relationships ?? {},
        )) {
          const self = v?.links?.self;
          if (
            typeof self === 'string' &&
            self &&
            new URL(self, from + docPath).href === from + path
          )
            doc.data.relationships[k] = { links: { self: from + path } };
        }
    }
  }
  await new Promise((r) => setTimeout(r, 2500));
  const order = [...docs.keys()]
    .filter((p) => p !== boardPath)
    .concat(boardPath);
  let cards = 0;
  for (const path of order) {
    say(`Copying ${path === boardPath ? 'the board' : path}`);
    await new WriteTextFileCommand(commandContext).execute({
      realm: to,
      path: `${folder}/${path}.json`,
      content: JSON.stringify(docs.get(path), null, 2),
      overwrite: false,
    } as any);
    cards++;
  }
  return {
    boardId: `${to}${folder}/${boardPath}`,
    folder,
    files,
    code: code.size,
    cards,
  };
}
