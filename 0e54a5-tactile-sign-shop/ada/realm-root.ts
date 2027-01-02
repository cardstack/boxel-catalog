// The app's own folder, and the workspace it lives in. Installing the app from
// the catalog puts it in a folder of the workspace, so the two differ: card
// ids, module URLs and page addresses start at APP_ROOT, while the realm's
// endpoints (_operations, _search) and search scopes need the workspace itself.
// @ts-expect-error import.meta is valid ESM but TS detects the catalog as CJS
export const APP_ROOT = new URL('../', import.meta.url).href;

let root: Promise<string> | undefined;

// The workspace URL, read from the header the realm server sends with every
// file it serves.
export function realmRoot(): Promise<string> {
  root ??= globalThis
    // @ts-expect-error import.meta is valid ESM but TS detects the catalog as CJS
    .fetch(import.meta.url, { method: 'HEAD' })
    .then((response) => {
      let url = response.headers.get('x-boxel-realm-url');
      if (!url) throw new Error('no realm header');
      return url;
    })
    .catch(() => {
      root = undefined;
      return APP_ROOT;
    });
  return root;
}

// APP_ROOT as a path in the given realm, for commands that take a realm and a
// realm-relative path: empty when the app sits at the realm's root.
export function appPath(realm: string): string {
  return APP_ROOT.startsWith(realm) ? APP_ROOT.slice(realm.length) : '';
}

// Loads one of the app's modules on demand, through the card loader, so a
// heavy module (the sign engine) stays out of the first page load.
export function importModule<T = any>(url: string): Promise<T> {
  // @ts-expect-error import.meta is valid ESM but TS detects the catalog as CJS
  return import.meta.loader.import(url);
}
