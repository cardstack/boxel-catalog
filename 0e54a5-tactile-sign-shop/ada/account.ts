// A shopper account: a ShopperAccount card in the submissions realm whose
// address is the secret in the sign-in link, plus the account key it holds.
// This browser keeps both; the carts and brand kits saved with the key show
// on any browser that opens the link.
// shortcut: the link is copied by hand, not emailed; emailing it needs a mail endpoint on the realm server.

import { tracked } from '@glimmer/tracking';
import { APP_ROOT, realmRoot } from './realm-root';

const STORAGE_KEY = 'tactile:account';
// guest carts this browser started, kept so they can join an account later
const CARTS_KEY = 'tactile:carts';
// design records this browser saved (written by saveDesignRecord in cart.ts)
const DESIGNS_KEY = 'tactile:design-records';
const SUBMISSIONS_REALM = APP_ROOT;
const OPS_TYPE =
  'application/vnd.api+json;ext="https://boxel.ai/ext/operations"';

function read<T>(key: string, fallback: T): T {
  try {
    return (
      JSON.parse(globalThis.localStorage?.getItem(key) ?? 'null') ?? fallback
    );
  } catch {
    return fallback;
  }
}
function write(key: string, value: unknown) {
  try {
    if (value == null) globalThis.localStorage?.removeItem(key);
    else globalThis.localStorage?.setItem(key, JSON.stringify(value));
  } catch {
    // storage unavailable: the account lasts as long as the page
  }
}

function newKey() {
  let bytes = new Uint8Array(24);
  globalThis.crypto.getRandomValues(bytes);
  return Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');
}

// Remembers a guest cart (its address and token) so a later sign-in can claim it.
export function rememberCart(url: string, token: string) {
  if (!url || !token) return;
  let carts = read<{ url: string; token: string }[]>(CARTS_KEY, []).filter(
    (c) => c.url !== url,
  );
  write(CARTS_KEY, [...carts, { url, token }].slice(-40));
}

// One saved record, as the realm's search returns it.
export interface Row {
  id: string;
  attributes: Record<string, any>;
}

class Account {
  @tracked key = '';
  @tracked id = '';
  private loaded = false;

  load() {
    if (this.loaded) return this;
    this.loaded = true;
    let saved = read<{ key?: string; id?: string }>(STORAGE_KEY, {});
    this.key = String(saved.key ?? '');
    this.id = String(saved.id ?? '');
    return this;
  }

  get signedIn() {
    return Boolean(this.load().key && this.id);
  }

  private get url() {
    return `${SUBMISSIONS_REALM}ShopperAccount/${this.id}`;
  }

  // the link that signs any browser in to this account
  linkFor(page: string) {
    let url = new URL(page);
    url.searchParams.set('account', this.id);
    return url.href;
  }

  async create() {
    let key = newKey();
    let now = new Date().toISOString();
    let response = await globalThis.fetch(SUBMISSIONS_REALM, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/vnd.card+json',
        Accept: 'application/vnd.card+json',
      },
      body: JSON.stringify({
        data: {
          type: 'card',
          attributes: { accountKey: key, createdAt: now, savedAt: now },
          meta: {
            adoptsFrom: {
              module: `${SUBMISSIONS_REALM}office/shopper-account`,
              name: 'ShopperAccount',
            },
          },
        },
      }),
    });
    if (!response.ok)
      throw new Error(
        `Your account could not be made (${response.status}). Try again.`,
      );
    let id =
      String((await response.json())?.data?.id ?? '')
        .split('/')
        .pop() ?? '';
    this.keep(id, key);
    await this.claimAll();
  }

  // Signs this browser in from the id in a sign-in link.
  async signIn(id: string) {
    if (!/^[\w-]{8,}$/.test(id))
      throw new Error(
        'This sign-in link is not complete. Copy the whole link and try again.',
      );
    let response = await globalThis.fetch(
      `${SUBMISSIONS_REALM}ShopperAccount/${id}`,
      { headers: { Accept: 'application/vnd.card+json' } },
    );
    if (!response.ok)
      throw new Error(
        'We could not find that account. Check the link and try again.',
      );
    let key = String(
      (await response.json())?.data?.attributes?.accountKey ?? '',
    );
    this.keep(id, key);
    await this.claimAll();
  }

  private keep(id: string, key: string) {
    this.id = id;
    this.key = key;
    write(STORAGE_KEY, { id, key });
  }

  signOut() {
    this.keep('', '');
    write(STORAGE_KEY, null);
  }

  // Attaches every guest cart and design record this browser started to the account; one
  // already gone from the shop (or not this browser's) is skipped. Throws when the shop can't be reached.
  async claimAll() {
    let carts: { url: string; token: string; design?: boolean }[] = read<
      { url: string; token: string }[]
    >(CARTS_KEY, []);
    let saved = read<{ url?: string; token?: string }>('tactile:cart', {});
    if (saved.url && saved.token)
      carts.push({ url: saved.url, token: saved.token });
    // design records this browser saved, so designs made before the account join it too
    let designs = Object.values(
      read<Record<string, { url?: string; token?: string }>>(DESIGNS_KEY, {}),
    )
      .filter((d) => d.url && d.token)
      .map((d) => ({ url: d.url!, token: d.token!, design: true }));
    carts = [...carts, ...designs];
    if (!carts.length) return;
    let response = await globalThis.fetch(`${await realmRoot()}_operations`, {
      method: 'POST',
      headers: { 'Content-Type': OPS_TYPE, Accept: OPS_TYPE },
      body: JSON.stringify({
        'boxel:operations': carts.map((c) => ({
          op: 'invoke',
          'boxel:name': 'claim',
          href: c.url,
          data: c.design
            ? { designToken: c.token, accountKey: this.key }
            : { cartToken: c.token, accountKey: this.key },
        })),
      }),
    });
    // a missing cart fails the batch; claim the rest one by one
    if (response.status >= 500)
      throw new Error(`Your designs could not be saved (${response.status}).`);
    if (!response.ok && carts.length > 1) {
      for (let c of carts) {
        let one = await globalThis.fetch(`${await realmRoot()}_operations`, {
          method: 'POST',
          headers: { 'Content-Type': OPS_TYPE, Accept: OPS_TYPE },
          body: JSON.stringify({
            'boxel:operations': [
              {
                op: 'invoke',
                'boxel:name': 'claim',
                href: c.url,
                data: c.design
                  ? { designToken: c.token, accountKey: this.key }
                  : { cartToken: c.token, accountKey: this.key },
              },
            ],
          }),
        });
        if (one.status >= 500)
          throw new Error(`Your designs could not be saved (${one.status}).`);
      }
    }
  }

  // The account's carts and newest brand kit, found afresh: save the account
  // again (so its queries run now), then read it with what it links to.
  async contents(): Promise<{
    carts: Row[];
    designs: Row[];
    kit: Row | null;
    kits: Row[];
  }> {
    if (!this.signedIn) return { carts: [], designs: [], kit: null, kits: [] };
    let refreshed = await globalThis.fetch(`${await realmRoot()}_operations`, {
      method: 'POST',
      headers: { 'Content-Type': OPS_TYPE, Accept: OPS_TYPE },
      body: JSON.stringify({
        'boxel:operations': [
          {
            op: 'invoke',
            'boxel:name': 'refresh',
            href: this.url,
            data: { accountKey: this.key, savedAt: new Date().toISOString() },
          },
        ],
      }),
    });
    // the account is gone (deleted from the shop): this browser carries on as a guest. A visitor
    // reads an existing account (200), so a missing one answers 401/403 as well as 404/410.
    const gone = (status: number) => [401, 403, 404, 410].includes(status);
    if (gone(refreshed.status)) {
      this.signOut();
      return { carts: [], designs: [], kit: null, kits: [] };
    }
    if (!refreshed.ok)
      throw new Error(
        `Your account could not be loaded (${refreshed.status}).`,
      );
    let response = await globalThis.fetch(this.url, {
      headers: { Accept: 'application/vnd.card+json' },
    });
    if (gone(response.status)) {
      this.signOut();
      return { carts: [], designs: [], kit: null, kits: [] };
    }
    if (!response.ok)
      throw new Error(`Your account could not be loaded (${response.status}).`);
    let body = await response.json();
    let rels = body?.data?.relationships ?? {};
    let included: Row[] = (body?.included ?? []).map((d: any) => ({
      id: d.id,
      attributes: d.attributes ?? {},
    }));
    let byId = new Map(included.map((r) => [r.id, r]));
    let linked = (name: string) =>
      Object.entries(rels)
        .filter(([k]) => k === name || k.startsWith(`${name}.`))
        .map(([, v]: [string, any]) =>
          byId.get(
            v?.links?.self ? new URL(v.links.self, this.url).href : v?.data?.id,
          ),
        )
        .filter((r): r is Row => Boolean(r));
    return {
      carts: linked('carts'),
      designs: linked('designs'),
      kit: linked('brandKit')[0] ?? null,
      kits: linked('brandKits'),
    };
  }
}

export const account = new Account();

// Runs one of a saved design's own operations (remove, restore, deleteForever)
// with the token that proves this shopper holds it.
export async function designOp(
  name: 'remove' | 'restore' | 'deleteForever',
  url: string,
  data: Record<string, string>,
) {
  let response = await globalThis.fetch(`${await realmRoot()}_operations`, {
    method: 'POST',
    headers: { 'Content-Type': OPS_TYPE, Accept: OPS_TYPE },
    body: JSON.stringify({
      'boxel:operations': [
        { op: 'invoke', 'boxel:name': name, href: url, data },
      ],
    }),
  });
  if (!response.ok)
    throw new Error(
      `The shop did not take that change (${response.status}). Try again.`,
    );
}
