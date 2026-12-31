// The catalog as a node library, the way ComfyUI searches its nodes: type a
// few words, see the card types the Boxel catalog has (its Specs), pick one.
// A catalog card can't be written to, so picking one makes a NEW card of that
// type in this workspace, filled in from the catalog's own example, and that
// card goes on the board, where its fields become ports like any other card.
import GlimmerComponent from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { modifier } from 'ember-modifier';
import { CardDef } from '@cardstack/base/card-api';
import WriteTextFileCommand from '@cardstack/boxel-host/tools/write-text-file';
import { SearchCardsByTypeAndTitleCommand } from '@cardstack/boxel-host/commands/search-cards';

const SOURCE = { Accept: 'application/vnd.card+source' };
const SPEC_REF = { module: '@cardstack/base/spec', name: 'Spec' };

// the catalog lives at /catalog/ on the same server as this workspace
// (staging and production alike)
export const catalogRealmFor = (here: string) =>
  new URL('/catalog/', here).href;

// a link relative to a card, resolved; catalog ids are prefixes
// (@cardstack/catalog/...), not web addresses, so those stay prefixes
function resolveRef(ref: string, base: string) {
  if (/^https?:/.test(ref) || (!ref.startsWith('.') && !ref.startsWith('/')))
    return ref;
  if (/^https?:/.test(base)) return new URL(ref, base).href;
  return new URL(ref, `https://prefix.invalid/${base}`).pathname.slice(1);
}

// how many card types one catalog search shows
const PICKER_PAGE = 40;

const pause = (ms: number) => new Promise((r) => setTimeout(r, ms));
const slug = (s: string) =>
  (s ?? '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '')
    .slice(0, 32) || 'card';

export type CatalogEntry = {
  spec: CardDef;
  title: string;
  app: string;
  about: string;
  thumb: string;
  ref: { module: string; name: string };
};

// the app a card type belongs to, from its folder: "6a076d-ai-image-generator" → "ai image generator"
function appOf(module: string) {
  const parts = module.replace(/^@cardstack\/catalog\//, '').split('/');
  const folder = parts.length > 1 ? parts[0] : '';
  return folder.replace(/^[0-9a-f]{6}-/, '').replace(/-/g, ' ');
}

export function entryOf(spec: CardDef): CatalogEntry | null {
  const s = spec as any;
  const ref = s.ref;
  if (!ref?.module || !ref?.name) return null;
  const module = ref.module.startsWith('.')
    ? resolveRef(ref.module, spec.id ?? '')
    : ref.module;
  let thumb = '';
  try {
    thumb = s.cardInfo?.cardThumbnail?.url ?? s.cardThumbnail?.url ?? '';
  } catch {
    // the picture isn't loaded yet
  }
  const title = String(s.cardTitle || ref.name);
  const esc = (t: string) => t.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  // readmes often open with "<Title>" and "Summary" headings: skip those
  const about = String(s.cardDescription || s.readMe || '')
    .replace(/[#*_`>]/g, '')
    .replace(/\s+/g, ' ')
    .trim()
    .replace(new RegExp(`^(${esc(title)}|${esc(ref.name)})\\s*`, 'i'), '')
    .replace(/^(summary|overview)\s*:?\s*/i, '')
    .slice(0, 160);
  return {
    spec,
    title,
    app: appOf(module),
    about,
    thumb,
    ref: { module, name: ref.name },
  };
}

async function firstExample(spec: CardDef): Promise<CardDef | null> {
  for (let t = 0; t < 4; t++) {
    try {
      const v = (spec as any).linkedExamples;
      const first = (Array.isArray(v) ? v : [v]).find(
        (c: unknown) => c instanceof CardDef,
      );
      if (first) return first as CardDef;
      if (Array.isArray(v) && v.length === 0) return null;
    } catch {
      // not loaded yet
    }
    await pause(300);
  }
  return null;
}

// no example on the Spec (common): any card of that type will do
async function anyOfType(
  ref: { module: string; name: string },
  commandContext: any,
): Promise<CardDef | null> {
  try {
    const result: any = await new SearchCardsByTypeAndTitleCommand(
      commandContext,
    ).execute({ type: ref } as any);
    const found = ((result?.instances ?? []) as any[]).find(
      (c) => c instanceof CardDef && typeof c.id === 'string',
    );
    return (found as CardDef) ?? null;
  } catch {
    return null;
  }
}

// Make a new card of the entry's type in this workspace, copied from the
// catalog's example when there is one. Returns the new card's id.
// The search ranks by its own relevance, which can put a card from a package
// with a matching name ahead of the card itself ("Post" → Journal Month).
// Titles that match what was typed come first, in the search's order otherwise.
export function rankByTitle<T extends { title: string }>(
  list: T[],
  typed: string,
): T[] {
  const words = typed.trim().toLowerCase();
  if (!words) return list;
  const tier = (t: string) => {
    const title = (t ?? '').toLowerCase();
    if (title === words) return 0;
    if (title.startsWith(words)) return 1;
    if (title.includes(words)) return 2;
    if (words.split(/\s+/).every((w) => title.includes(w))) return 3;
    return 4;
  };
  return list
    .map((e, i) => ({ e, i, t: tier(e.title) }))
    .sort((a, b) => a.t - b.t || a.i - b.i)
    .map((x) => x.e);
}

export async function cardFromCatalog(
  entry: CatalogEntry,
  commandContext: any,
  here: string,
  // the board's folder in the workspace ('' at the top), so its cards sit with it
  folder = '',
): Promise<string> {
  if (!commandContext)
    throw new Error(
      'this view can’t save cards; open the board in its workspace',
    );
  const doc: any = {
    data: {
      type: 'card',
      attributes: {},
      meta: { adoptsFrom: { ...entry.ref } },
    },
  };
  const example =
    (await firstExample(entry.spec)) ??
    (await anyOfType(entry.ref, commandContext));
  if (example?.id) {
    try {
      const res = await fetch(`${example.id}.json`, { headers: SOURCE });
      if (res.ok) {
        const src = (await res.json())?.data ?? {};
        doc.data.attributes = src.attributes ?? {};
        const rels: Record<string, any> = {};
        for (const [k, rel] of Object.entries<any>(src.relationships ?? {})) {
          const self = rel?.links?.self;
          rels[k] =
            typeof self === 'string'
              ? { links: { self: resolveRef(self, example.id) } }
              : rel;
        }
        if (Object.keys(rels).length) doc.data.relationships = rels;
        // an example may be a subtype of the spec's card: keep what it really is
        const from = src.meta?.adoptsFrom;
        if (from?.module && from?.name)
          doc.data.meta.adoptsFrom = {
            module: resolveRef(from.module, example.id),
            name: from.name,
          };
      }
    } catch {
      // no example after all: start from an empty card
    }
  }
  const title = String(
    doc.data.attributes?.cardInfo?.title ||
      doc.data.attributes?.title ||
      doc.data.attributes?.name ||
      entry.title,
  );
  const path = `${folder}${entry.ref.name}/${slug(title)}-${Math.random().toString(36).slice(2, 6)}.json`;
  await new WriteTextFileCommand(commandContext).execute({
    realm: here,
    path,
    content: JSON.stringify(doc, null, 2),
    overwrite: false,
  } as any);
  return new URL(path.replace(/\.json$/, ''), here).href;
}

// the quick tab: everyday cards and commands, ready in one click
export type QuickItem = {
  id: string;
  label: string;
  about: string;
  group: string;
  tag?: string;
};
type QuickGroup = { name: string; items: QuickItem[] };

interface PickerSig {
  Args: {
    context: any;
    here: string;
    busy?: string;
    quick?: QuickItem[];
    onQuick?: (id: string) => void;
    startTab?: 'quick' | 'catalog';
    onPick: (entry: CatalogEntry) => void;
    onClose: () => void;
  };
}

const focusOnInsert = modifier((el: HTMLElement) => {
  setTimeout(() => el.focus(), 0);
});

export class CatalogPicker extends GlimmerComponent<PickerSig> {
  @tracked text = '';
  @tracked tab: 'quick' | 'catalog' = 'quick';
  @tracked quickText = '';
  showQuick = () => (this.tab = 'quick');
  showCatalog = () => (this.tab = 'catalog');
  get isQuick() {
    return this.tab === 'quick' && !!this.args.quick?.length;
  }
  get quickMatches(): QuickItem[] {
    const words = this.quickText
      .trim()
      .toLowerCase()
      .split(/\s+/)
      .filter(Boolean);
    return (this.args.quick ?? []).filter((q) => {
      const hay = `${q.label} ${q.about} ${q.group}`.toLowerCase();
      return words.every((w) => hay.includes(w));
    });
  }
  get quickGroups(): QuickGroup[] {
    const out: QuickGroup[] = [];
    for (const q of this.quickMatches) {
      let g = out.find((x) => x.name === q.group);
      if (!g) out.push((g = { name: q.group, items: [] }));
      g.items.push(q);
    }
    return out;
  }
  pickQuick = (id: string) => this.args.onQuick?.(id);
  private typing = 0;
  private cards: any;

  constructor(owner: unknown, args: PickerSig['Args']) {
    super(owner as never, args as never);
    if (args.startTab) this.tab = args.startTab;
    this.cards = this.args.context?.getCards?.(
      this,
      () => this.query,
      () => [catalogRealmFor(this.args.here), this.args.here],
      { isLive: false },
    );
  }

  get query(): any {
    const words = this.text.trim();
    const every: any[] = [{ eq: { specType: 'card' } }];
    if (words) every.push({ matches: words });
    const q: any = {
      filter: { on: SPEC_REF, every },
      page: { size: PICKER_PAGE },
    };
    if (words) q.sort = [{ by: '_matchRelevance', direction: 'desc' }];
    return q;
  }

  get entries(): CatalogEntry[] {
    const seen = new Set<string>();
    const out: CatalogEntry[] = [];
    for (const c of (this.cards?.instances ?? []) as CardDef[]) {
      if (!c) continue;
      const e = entryOf(c);
      if (!e) continue;
      const k = `${e.ref.module}#${e.ref.name}`;
      const k2 = `${e.app}#${e.title}`.toLowerCase();
      if (seen.has(k) || seen.has(k2)) continue;
      seen.add(k);
      seen.add(k2);
      out.push(e);
    }
    return rankByTitle(out, this.text);
  }
  get loading() {
    return Boolean(this.cards?.isLoading);
  }
  // a full page came back: there may be more matches than are shown
  pageSize = PICKER_PAGE;
  get cutShort() {
    return (this.cards?.instances?.length ?? 0) >= PICKER_PAGE;
  }
  get unavailable() {
    return !this.cards;
  }

  onInput = (e: Event) => {
    const v = (e.target as HTMLInputElement).value;
    if (this.isQuick) {
      this.quickText = v;
      return;
    }
    clearTimeout(this.typing);
    this.typing = window.setTimeout(() => (this.text = v), 300);
  };
  onKey = (ev: Event) => {
    const e = ev as KeyboardEvent;
    if (e.key === 'Escape') this.args.onClose();
    if (this.isQuick) {
      if (e.key === 'Enter' && this.quickMatches[0])
        this.pickQuick(this.quickMatches[0].id);
      return;
    }
    if (e.key === 'Enter' && this.entries[0]) {
      clearTimeout(this.typing);
      this.args.onPick(this.entries[0]);
    }
  };

  <template>
    <div class='cp' data-cascade-catalog>
      <div class='cp-head'>
        {{#if @quick.length}}
          <div class='cp-tabs' role='tablist' aria-label='What to add'>
            <button
              type='button'
              role='tab'
              class='cp-tab {{if this.isQuick "on"}}'
              aria-selected={{if this.isQuick 'true' 'false'}}
              data-cascade-tab-quick
              {{on 'click' this.showQuick}}
            >Quick add</button>
            <button
              type='button'
              role='tab'
              class='cp-tab {{unless this.isQuick "on"}}'
              aria-selected={{if this.isQuick 'false' 'true'}}
              data-cascade-tab-catalog
              {{on 'click' this.showCatalog}}
            >Catalog</button>
          </div>
        {{else}}
          <strong>Add from the catalog</strong>
        {{/if}}
        <input
          class='cp-search'
          type='search'
          placeholder={{if
            this.isQuick
            'Text, note, image, command… (Enter adds the first)'
            'Search card types: image, recipe, invoice, chart…'
          }}
          aria-label={{if
            this.isQuick
            'Search quick cards'
            'Search the catalog'
          }}
          data-cascade-catalog-search
          {{focusOnInsert}}
          {{on 'input' this.onInput}}
          {{on 'keydown' this.onKey}}
        />
        <button
          type='button'
          class='cp-close'
          aria-label='Close'
          {{on 'click' @onClose}}
        >×</button>
      </div>
      {{#if this.isQuick}}
        {{#if @busy}}
          <p class='cp-note'>{{@busy}}</p>
        {{else if this.quickGroups.length}}
          <div class='cp-quick'>
            {{#each this.quickGroups as |g|}}
              <section class='cp-group'>
                <h3>{{g.name}}</h3>
                <ul>
                  {{#each g.items as |q|}}
                    <li>
                      <button
                        type='button'
                        class='cp-q'
                        title={{q.about}}
                        data-cascade-quick={{q.id}}
                        {{on 'click' (fn this.pickQuick q.id)}}
                      >
                        {{#if q.tag}}<span
                            class='cp-tag'
                          >{{q.tag}}</span>{{/if}}
                        <span class='cp-q-label'>{{q.label}}</span>
                        <span class='cp-q-about'>{{q.about}}</span>
                      </button>
                    </li>
                  {{/each}}
                </ul>
              </section>
            {{/each}}
          </div>
        {{else}}
          <p class='cp-note'>Nothing quick matches. Try the Catalog tab.</p>
        {{/if}}
      {{else}}
        <p class='cp-what'>Picks a card type from the Boxel catalog. A new card
          of that type is made in this workspace, filled in from the catalog’s
          example, and put on the board; its fields become ports.</p>
        {{#if @busy}}
          <p class='cp-note'>{{@busy}}</p>
        {{else if this.unavailable}}
          <p class='cp-note'>This view can’t search the catalog; open the board
            in its workspace.</p>
        {{else if this.entries.length}}
          <ul class='cp-list'>
            {{#each this.entries as |e|}}
              <li>
                <button
                  type='button'
                  class='cp-item'
                  data-cascade-catalog-item={{e.ref.name}}
                  {{on 'click' (fn @onPick e)}}
                >
                  {{#if e.thumb}}<img
                      src={{e.thumb}}
                      alt=''
                      loading='lazy'
                    />{{else}}<span class='cp-ph'>▢</span>{{/if}}
                  <span class='cp-text'>
                    <span class='cp-title'>{{e.title}}</span>
                    {{#if e.app}}<span class='cp-app'>{{e.app}}</span>{{/if}}
                    {{#if e.about}}<span
                        class='cp-about'
                      >{{e.about}}</span>{{/if}}
                  </span>
                </button>
              </li>
            {{/each}}
          </ul>
          {{#if this.cutShort}}
            <p class='cp-note'>Showing the first
              {{this.pageSize}}
              matches. Add a word to narrow them down.</p>
          {{/if}}
        {{else if this.loading}}
          <p class='cp-note'>Searching…</p>
        {{else}}
          <p class='cp-note'>No card types match. Try one word, or two joined by
            OR.</p>
        {{/if}}
      {{/if}}
    </div>
    <style scoped>
      .cp {
        display: grid;
        gap: 8px;
        padding: 10px 14px 12px;
        font-size: 13px;
        background: #141c24;
        border-bottom: 1px solid var(--line, #2a3440);
        color: var(--ink, #e8eef5);
      }
      .cp-head {
        display: flex;
        align-items: center;
        gap: 10px;
      }
      .cp-search {
        flex: 1;
        min-width: 0;
        font: inherit;
        padding: 5px 9px;
        border: 1px solid var(--line, #2a3440);
        border-radius: 6px;
        background: var(--panel, #0f151c);
        color: inherit;
      }
      .cp-tabs {
        display: flex;
        gap: 2px;
        padding: 2px;
        border-radius: 8px;
        background: #0f151c;
        flex: none;
      }
      .cp-tab {
        min-height: 30px;
        padding: 0 12px;
        border: 0;
        border-radius: 6px;
        background: transparent;
        color: var(--muted, #9aa7b4);
        font: inherit;
        font-weight: 600;
        cursor: pointer;
      }
      .cp-tab.on {
        background: #26313d;
        color: var(--ink, #e8eef5);
      }
      .cp-quick {
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(230px, 1fr));
        gap: 10px 16px;
        max-height: 340px;
        overflow: auto;
      }
      .cp-group h3 {
        margin: 0 0 4px;
        font-size: 11px;
        font-weight: 700;
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--muted, #9aa7b4);
      }
      .cp-group ul {
        display: grid;
        gap: 3px;
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .cp-q {
        display: grid;
        grid-template-columns: auto minmax(0, 1fr);
        column-gap: 8px;
        align-items: center;
        width: 100%;
        padding: 6px 8px;
        border: 1px solid transparent;
        border-radius: 8px;
        background: #1b2530;
        color: inherit;
        font: inherit;
        text-align: left;
        cursor: pointer;
      }
      .cp-q:hover,
      .cp-q:focus-visible {
        border-color: #7cc8ff;
      }
      .cp-tag {
        grid-row: span 2;
        padding: 2px 6px;
        border-radius: 4px;
        background: #94a3b8;
        color: #0c0f14;
        font:
          700 10px/1.3 ui-monospace,
          monospace;
      }
      .cp-q-label {
        font-weight: 600;
      }
      .cp-q-about {
        grid-column: 2;
        color: var(--muted, #9aa7b4);
        font-size: 11.5px;
        overflow: hidden;
        white-space: nowrap;
        text-overflow: ellipsis;
      }
      .cp-close {
        border: 0;
        background: none;
        color: inherit;
        font-size: 18px;
        cursor: pointer;
      }
      .cp-what,
      .cp-note {
        margin: 0;
        color: var(--muted, #9aa7b4);
      }
      .cp-list {
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(250px, 1fr));
        gap: 6px;
        max-height: 300px;
        overflow: auto;
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .cp-item {
        display: grid;
        grid-template-columns: 44px minmax(0, 1fr);
        gap: 9px;
        align-items: start;
        width: 100%;
        padding: 6px;
        border: 1px solid transparent;
        border-radius: 8px;
        background: #1b2530;
        color: inherit;
        font: inherit;
        text-align: left;
        cursor: pointer;
      }
      .cp-item:hover,
      .cp-item:focus-visible {
        border-color: #7cc8ff;
      }
      .cp-item img,
      .cp-ph {
        width: 44px;
        height: 44px;
        border-radius: 6px;
        object-fit: cover;
        background: #0f151c;
      }
      .cp-ph {
        display: grid;
        place-items: center;
        color: var(--muted, #9aa7b4);
      }
      .cp-text {
        display: grid;
        gap: 1px;
        min-width: 0;
      }
      .cp-title {
        font-weight: 600;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .cp-app {
        color: #7cc8ff;
        font-size: 11px;
      }
      .cp-about {
        color: var(--muted, #9aa7b4);
        font-size: 12px;
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
    </style>
  </template>
}
