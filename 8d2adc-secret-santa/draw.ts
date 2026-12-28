// Secret Santa draw that never pairs two people from the same household.
// A fair draw exists only when no household is more than half the group.

export interface Person {
  name: string;
  household: string;
  wishlist?: string;
}

export interface Pair {
  giver: string;
  receiver: string;
}

// Names and households are compared trimmed and without case: "The Tans" is "the tans".
export const nameKey = (name: string) => (name ?? '').trim().toLowerCase();

// The first name used twice (trimmed, any case). Pairs are kept by name, so a draw needs unique names.
export function duplicateName(people: Person[]): string | null {
  let seen = new Set<string>();
  for (let p of people) {
    if (seen.has(nameKey(p.name))) return p.name.trim();
    seen.add(nameKey(p.name));
  }
  return null;
}

// Someone with no household yet stands alone: they can draw, and be drawn by, anyone else.
function householdKey(p: Person): string {
  return nameKey(p.household) || `\u0000${nameKey(p.name)}`;
}

// `name` is the household as first typed, or the person's name for someone on their own.
export function biggestHousehold(people: Person[]): {
  name: string;
  size: number;
} {
  let found = new Map<string, { name: string; size: number }>();
  for (let p of people) {
    let entry = found.get(householdKey(p)) ?? {
      name: p.household?.trim() || p.name,
      size: 0,
    };
    entry.size++;
    found.set(householdKey(p), entry);
  }
  let best = { name: '', size: 0 };
  for (let entry of found.values()) if (entry.size > best.size) best = entry;
  return best;
}

// How many matches a loose draw has to make inside one household.
export function familyMatchesNeeded(people: Person[]): number {
  if (people.length < 2) return 0;
  let { size } = biggestHousehold(people);
  return size === people.length
    ? people.length
    : Math.max(0, 2 * size - people.length);
}

// How many more people (from other households) the group needs before a fair draw exists.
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

// Everyone sits in a circle and gives to the person on their left.
// This counts the people whose left-hand neighbour shares their household.
function sameNeighbours(circle: Person[]): number {
  return circle.filter(
    (p, i) => householdKey(p) === householdKey(circle[(i + 1) % circle.length]),
  ).length;
}

// A circle with the fewest same-household neighbours there can be: households go in
// biggest first, into every other seat, then into the seats between.
function seat(people: Person[], rand: () => number): Person[] {
  let groups = new Map<string, Person[]>();
  for (let p of people)
    groups.set(householdKey(p), [...(groups.get(householdKey(p)) ?? []), p]);
  let line = shuffle([...groups.values()], rand)
    .sort((a, b) => b.length - a.length)
    .flatMap((g) => shuffle(g, rand));
  let half = Math.ceil(line.length / 2);
  let circle: Person[] = [];
  line.forEach((p, i) => (circle[i < half ? 2 * i : 2 * (i - half) + 1] = p));
  return circle;
}

// One circle of givers, so with three or more people no two ever draw each other.
// Nobody draws themselves.
//
// `loose` draws even when no fair draw exists, with the fewest matches inside the
// biggest household: its members have only the outsiders to give to.
export function draw(
  people: Person[],
  rand: () => number = Math.random,
  { loose = false }: { loose?: boolean } = {},
): Pair[] | null {
  if (people.length < 2 || duplicateName(people)) return null;
  if (!loose && peopleShort(people) > 0) return null;
  let need = familyMatchesNeeded(people);
  // Any shuffled circle that keeps households apart is as good as another, so take the
  // first one found. A tight group rarely shuffles into one: it gets the seated circle.
  let circle = seat(people, rand);
  for (let tries = 0; tries < 200; tries++) {
    let shuffled = shuffle(people, rand);
    if (sameNeighbours(shuffled) === need) {
      circle = shuffled;
      break;
    }
  }
  return circle.map((p, i) => ({
    giver: p.name,
    receiver: circle[(i + 1) % circle.length].name,
  }));
}

// Whether a saved draw still fits the group: everyone gives once and receives once, and,
// unless loose, nobody has someone from their own household. A draw made before the group
// was edited fails this and counts as not drawn.
export function isCurrent(
  people: Person[],
  pairs: Pair[],
  loose = false,
): boolean {
  if (people.length < 2 || duplicateName(people)) return false;
  let names = people.map((p) => nameKey(p.name)).sort();
  let sorted = (side: 'giver' | 'receiver') =>
    pairs.map((p) => nameKey(p[side])).sort();
  if (String(sorted('giver')) !== String(names)) return false;
  if (String(sorted('receiver')) !== String(names)) return false;
  let home = new Map(people.map((p) => [nameKey(p.name), householdKey(p)]));
  return pairs.every(
    (p) =>
      nameKey(p.giver) !== nameKey(p.receiver) &&
      (loose || home.get(nameKey(p.giver)) !== home.get(nameKey(p.receiver))),
  );
}

// The people still to look at their match, in group order. `seen` holds the names of those
// who have looked, so reordering the group skips nobody. Empty when the draw is not current.
export function waiting(
  people: Person[],
  pairs: Pair[],
  seen: string[],
  loose = false,
): string[] {
  if (!isCurrent(people, pairs, loose)) return [];
  let looked = new Set(seen.map(nameKey));
  return people.map((p) => p.name).filter((name) => !looked.has(nameKey(name)));
}

// The person `giver` is buying for, as they are in the group now (a re-capitalised name still finds them).
export function matchFor(
  people: Person[],
  pairs: Pair[],
  giver: string,
): Person | undefined {
  let pair = pairs.find((p) => nameKey(p.giver) === nameKey(giver));
  if (!pair) return undefined;
  let receiver = nameKey(pair.receiver);
  return people.find((p) => nameKey(p.name) === receiver);
}
