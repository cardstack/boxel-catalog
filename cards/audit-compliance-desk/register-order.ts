// The Evidence register's "newest first" order: each version chain sits
// together, newest version on top, and chains are ordered by their newest
// hash date. Unhashed chains go last, keeping the order they arrived in.
interface Versioned {
  id?: string;
  hashedAt?: Date | string | null;
  supersedes?: Versioned | null;
}

function time(d: Versioned): number {
  let t = d.hashedAt ? new Date(d.hashedAt).getTime() : NaN;
  return Number.isNaN(t) ? -Infinity : t;
}

export function registerOrder<T extends Versioned>(docs: T[]): T[] {
  let byId = new Map(docs.filter((d) => d.id).map((d) => [d.id!, d]));
  let superseded = new Set(
    docs.map((d) => d.supersedes?.id).filter((id): id is string => !!id),
  );
  // Shared across chains: when two documents supersede the same one, only the
  // first chain to reach the shared predecessor takes it.
  let placed = new Set<T>();
  let chains = docs
    .filter((d) => !d.id || !superseded.has(d.id))
    .map((head) => {
      let chain: T[] = [];
      for (
        let d: T | undefined = head;
        d && !placed.has(d);
        d = d.supersedes?.id ? byId.get(d.supersedes.id) : undefined
      ) {
        placed.add(d);
        chain.push(d);
      }
      return { chain, newest: Math.max(...chain.map(time)) };
    });
  // Array.prototype.sort is stable, so ties keep the arrival order.
  chains.sort((a, b) => b.newest - a.newest);
  let out = chains.flatMap((c) => c.chain);
  // A cycle has no head; keep its documents rather than drop them.
  return [...out, ...docs.filter((d) => !placed.has(d))];
}

// The register's headline counts, in one place so the desk's masthead and its
// embedded and fitted views cannot disagree. A document counts as hashed when
// it carries any content hash.
export function registerCounts(
  docs: (Versioned & { contentHash?: string | null })[],
) {
  let total = docs.length;
  let hashed = docs.filter((d) => (d.contentHash ?? '').trim()).length;
  return {
    total,
    hashed,
    unhashed: total - hashed,
    superseding: docs.filter((d) => d.supersedes).length,
    usable: total ? Math.round((hashed / total) * 100) : 0,
  };
}
