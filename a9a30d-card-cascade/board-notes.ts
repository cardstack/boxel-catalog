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

// the agent's Run board: checks before anything starts (the button's
// press-again window is the button's alone), and reports a Checkpoint's
// pause instead of waiting it out, since a person can take hours
export async function agentRun(b: {
  anyway: boolean;
  here: boolean; // already running on this page
  elsewhere: number; // minutes since a run started elsewhere, 0 if none
  start: () => Promise<void>;
  onWait: (cb: ((why: string) => void) | undefined) => void;
  lineId: () => number;
  lines: (after: number) => string[];
  status: () => string;
}): Promise<string> {
  if (b.here)
    return 'This board is already running on this page; wait for it to finish, then ask again.';
  if (b.elsewhere && !b.anyway)
    return `This board was started somewhere else ${b.elsewhere} min ago (another tab or person), and two runs at once overwrite each other's cards. Ask the user, then run again with anyway: true.`;
  const before = b.lineId();
  const paused = await Promise.race([
    b.start().then(() => ''),
    new Promise<string>((ok) => b.onWait(ok)),
  ]);
  b.onWait(undefined);
  const lines = b.lines(before);
  if (paused)
    return [
      ...lines,
      `waiting: ${paused}. The run is paused on the board and carries on by itself once they decide.`,
    ].join('\n');
  if (!lines.length)
    return b.status() || 'Nothing ran: the board has no cards with work to do.';
  return lines.join('\n');
}
