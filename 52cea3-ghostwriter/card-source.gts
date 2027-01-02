// Ghostwriter: the code a card is made from. Read the card's file to see
// which module it adopts from, then read that module as written (never the
// compiled one). Every view of the same linked card shares one lookup, so a
// grid of tiles reads each card's code once.
import { tracked } from '@glimmer/tracking';

export type CardSource =
  | { status: 'loading' }
  | { status: 'failed'; message: string }
  | {
      status: 'ready';
      code: string;
      fileName: string;
      language: string;
      // where the code lives, and which card in it the linked card is
      url: string;
      cardName: string;
    };

const SOURCE = { headers: { Accept: 'application/vnd.card+source' } };

// how the code is read; the realm's loader gives this module its own fetch,
// so a test swaps this rather than the global one
let read: typeof fetch = (input, init) => fetch(input, init);
/** For tests: read through `fn` until the returned function is called. */
export function readSourceWith(fn: typeof fetch) {
  let before = read;
  read = fn;
  return () => {
    read = before;
  };
}
const EXTS = ['.gts', '.ts', '.gjs', '.js'];

// a reference (module path) resolved against the file it appears in; card
// ids aren't always web addresses (catalog cards are "@cardstack/catalog/…"),
// and fetch understands those prefixes, so keep them in the same form
function resolveRef(ref: string, base: string) {
  if (/^https?:/.test(ref) || (!ref.startsWith('.') && !ref.startsWith('/')))
    return ref;
  if (/^https?:/.test(base)) return new URL(ref, base).href;
  return new URL(ref, `https://prefix.invalid/${base}`).pathname.slice(1);
}
const BUILT_IN = /^(@cardstack\/base\/|https:\/\/cardstack\.com\/base\/)/;

// the code a card is made from: read the card's file to see which module it
// adopts from, then read that module as written (never the compiled one)
export async function sourceOfCard(cardId: string): Promise<CardSource> {
  const res = await read(`${cardId}.json`, SOURCE);
  if (!res.ok)
    return {
      status: 'failed',
      message: `Couldn’t read that card (${res.status}).`,
    };
  const doc: any = await res.json().catch(() => null);
  const mod = doc?.data?.meta?.adoptsFrom?.module;
  if (typeof mod !== 'string')
    return {
      status: 'failed',
      message: 'That card doesn’t say what code it’s made from.',
    };
  const base = resolveRef(mod, cardId);
  if (BUILT_IN.test(base))
    return {
      status: 'failed',
      message:
        'That card is one of Boxel’s own types, so its code isn’t in a workspace to replay.',
    };
  const tries = /\.[a-z]+$/i.test(base) ? [base] : EXTS.map((e) => base + e);
  for (const url of tries) {
    const r = await read(url, SOURCE).catch(() => null);
    if (!r?.ok) continue;
    const code = await r.text();
    const fileName = url.split('/').pop() ?? '';
    return {
      status: 'ready',
      code,
      fileName,
      language: fileName.split('.').pop() || 'gts',
      url,
      cardName: String(doc.data.meta.adoptsFrom.name ?? ''),
    };
  }
  return {
    status: 'failed',
    message: 'Couldn’t find the code that card is made from.',
  };
}

// one lookup per linked card, shared by every view that holds it. A view
// takes one with lookupSource and gives it back with releaseSource. A
// lookup is forgotten as soon as it fails, or once it has finished and no
// view holds it, so the next view to open reads the card's code afresh
// (a card whose code was edited in between replays the new code)
export class SourceLookup {
  @tracked result: CardSource = { status: 'loading' };
  readonly cardId: string;
  holders = 0;
  settled = false;
  constructor(cardId: string) {
    this.cardId = cardId;
    sourceOfCard(cardId).then(
      (r) => this.settle(r),
      (e) =>
        this.settle({ status: 'failed', message: String(e?.message ?? e) }),
    );
  }
  private settle(r: CardSource) {
    this.result = r;
    this.settled = true;
    if (r.status === 'failed' || this.holders === 0) forget(this);
  }
}
const LOOKUPS = new Map<string, SourceLookup>();
function forget(lookup: SourceLookup) {
  if (LOOKUPS.get(lookup.cardId) === lookup) LOOKUPS.delete(lookup.cardId);
}
export function lookupSource(cardId: string): SourceLookup {
  let found = LOOKUPS.get(cardId);
  if (!found) {
    found = new SourceLookup(cardId);
    LOOKUPS.set(cardId, found);
  }
  found.holders++;
  return found;
}
export function releaseSource(lookup: SourceLookup) {
  lookup.holders = Math.max(0, lookup.holders - 1);
  if (lookup.holders === 0 && lookup.settled) forget(lookup);
}
