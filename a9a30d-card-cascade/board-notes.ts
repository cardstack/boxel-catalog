// Small things the board remembers and says, kept out of card-cascade.gts
// (which is near the size the linter will read).

// the workspaces "Use this board" copied into lately, newest first
const RECENT_COPY = 'card-cascade:recent-copy-realms';
export function recentCopyRealms(): string[] {
  try {
    const v = JSON.parse(window.localStorage.getItem(RECENT_COPY) ?? '[]');
    return Array.isArray(v) ? v.map(String) : [];
  } catch {
    return [];
  }
}
export function rememberCopyRealm(url: string) {
  try {
    window.localStorage.setItem(
      RECENT_COPY,
      JSON.stringify(
        [url, ...recentCopyRealms().filter((u) => u !== url)].slice(0, 5),
      ),
    );
  } catch {
    /* private mode: nothing remembered */
  }
}

// the workspaces to offer, narrowed by what was typed (the chosen one always
// stays), lately used first, then by name
export function realmChoices<T extends { url: string; name: string }>(
  realms: T[],
  typed: string,
  chosen: string,
  recent: string[],
): T[] {
  const words = typed.trim().toLowerCase();
  const rank = (url: string) => {
    const i = recent.indexOf(url);
    return i < 0 ? 999 : i;
  };
  return realms
    .filter(
      (r) =>
        !words ||
        r.url === chosen ||
        `${r.name} ${r.url}`.toLowerCase().includes(words),
    )
    .sort((a, b) => rank(a.url) - rank(b.url) || a.name.localeCompare(b.name));
}

// why a pasted link couldn't go on the board, in plain words
export function cantAdd(why: string) {
  if (/field validation error|is not an instance of/i.test(why))
    return `Couldn’t add that card: it won’t load, because one of its links points at a card of a different type (common after a Remix, when a link still points at the catalog’s original). Open the card on its own to see which link. (${why.slice(0, 160)})`;
  return `Couldn’t add that: ${why.slice(0, 240)}`;
}
