// Secret Santa draw that never pairs two people from the same household.
// A fair draw exists only when no household is more than half the group.

export interface Person {
  name: string;
  household: string;
}

export interface Pair {
  giver: string;
  receiver: string;
}

// Someone with no household yet stands alone: they can draw, and be drawn by, anyone else.
function householdKey(p: Person): string {
  return p.household?.trim() || `\u0000${p.name}`;
}

export function biggestHousehold(people: Person[]): {
  name: string;
  size: number;
} {
  let sizes = new Map<string, number>();
  for (let p of people)
    sizes.set(householdKey(p), (sizes.get(householdKey(p)) ?? 0) + 1);
  let best = { name: '', size: 0 };
  for (let [name, size] of sizes) if (size > best.size) best = { name, size };
  return best;
}

// How many more people (from other households) the group needs before a fair draw exists.
// How many matches a loose draw has to make inside one household.
export function familyMatchesNeeded(people: Person[]): number {
  if (people.length < 2) return 0;
  let { size } = biggestHousehold(people);
  return size === people.length
    ? people.length
    : Math.max(0, 2 * size - people.length);
}

export function peopleShort(people: Person[]): number {
  if (people.length < 2) return 2 - people.length;
  let { size } = biggestHousehold(people);
  return Math.max(0, 2 * size - people.length);
}

function shuffle<T>(xs: T[], rand: () => number): T[] {
  let a = [...xs];
  for (let i = a.length - 1; i > 0; i--) {
    let j = Math.floor(rand() * (i + 1));
    [a[i], a[j]] = [a[j], a[i]];
  }
  return a;
}

// Lay households out back to back in a shuffled order, then everyone gives to the person
// `k` places ahead, where k is the biggest household's size. No household is longer than k,
// so the person k places ahead is always in another household (and k <= n/2 stops the wrap).
//
// `loose` draws even when no fair draw exists. The same shift then matches exactly
// 2k - n people inside the biggest household, the fewest possible: its k members only have
// n - k outsiders to give to. Nobody ever draws themselves.
export function draw(
  people: Person[],
  rand: () => number = Math.random,
  { loose = false }: { loose?: boolean } = {},
): Pair[] | null {
  if (people.length < 2) return null;
  if (!loose && peopleShort(people) > 0) return null;
  let groups = new Map<string, Person[]>();
  for (let p of people)
    groups.set(householdKey(p), [...(groups.get(householdKey(p)) ?? []), p]);
  let line = shuffle([...groups.values()], rand).flatMap((g) =>
    shuffle(g, rand),
  );
  let n = line.length;
  let k = biggestHousehold(people).size;
  if (k === n) k = 1; // everyone in one household: any draw that skips yourself
  return line.map((p, i) => ({
    giver: p.name,
    receiver: line[(i + k) % n].name,
  }));
}
