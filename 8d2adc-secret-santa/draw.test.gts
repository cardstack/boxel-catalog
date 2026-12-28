import { module, test } from 'qunit';

import {
  biggestHousehold,
  draw,
  duplicateName,
  familyMatchesNeeded,
  isCurrent,
  matchFor,
  waiting,
  type Pair,
  type Person,
} from './draw';

// A small seeded generator, so a failing draw can be reproduced.
function seeded(seed: number) {
  return () => {
    seed = (seed + 0x6d2b79f5) | 0;
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

// group([4, 2, 2]) is eight people in households of four, two and two; a 0 is someone on their own.
function group(sizes: number[]): Person[] {
  return sizes.flatMap((size, h) =>
    Array.from({ length: size || 1 }, (_, i) => ({
      name: `h${h}p${i}`,
      household: size ? `house ${h}` : '',
    })),
  );
}

function sameHousehold(people: Person[], pairs: Pair[]) {
  let home = new Map(people.map((p) => [p.name, p.household || p.name]));
  return pairs.filter((p) => home.get(p.giver) === home.get(p.receiver)).length;
}

function mutual(pairs: Pair[]) {
  let gives = new Map(pairs.map((p) => [p.giver, p.receiver]));
  return pairs.filter((p) => gives.get(p.receiver) === p.giver).length;
}

const FAIR = [
  [4, 2, 2],
  [2, 2, 2],
  [3, 3],
  [1, 1],
  [2, 0, 0],
  [0, 0, 0],
  [5, 2, 2, 1],
  [3, 2, 2, 0, 0],
  [10, 4, 3, 3],
];
const UNFAIR = [[3, 1], [4, 2], [5, 0, 0], [2], [6], [7, 2, 2]];

export function runTests() {
  module('Unit | secret santa draw', function () {
    test('everyone gives once and receives once, never to themselves', function (assert) {
      for (let sizes of [...FAIR, ...UNFAIR]) {
        let people = group(sizes);
        let names = people.map((p) => p.name).sort();
        for (let seed = 0; seed < 50; seed++) {
          let pairs = draw(people, seeded(seed), { loose: true })!;
          assert.deepEqual(pairs.map((p) => p.giver).sort(), names);
          assert.deepEqual(pairs.map((p) => p.receiver).sort(), names);
          assert.notOk(pairs.some((p) => p.giver === p.receiver));
        }
      }
    });

    test('nobody draws their own household when no household is more than half', function (assert) {
      for (let sizes of FAIR) {
        let people = group(sizes);
        for (let seed = 0; seed < 50; seed++) {
          let pairs = draw(people, seeded(seed))!;
          assert.strictEqual(
            sameHousehold(people, pairs),
            0,
            `${sizes} seed ${seed}`,
          );
          assert.true(isCurrent(people, pairs), 'the draw is current');
        }
      }
    });

    test('a loose draw makes the fewest matches inside a household', function (assert) {
      for (let sizes of UNFAIR) {
        let people = group(sizes);
        for (let seed = 0; seed < 50; seed++) {
          let pairs = draw(people, seeded(seed), { loose: true })!;
          assert.strictEqual(
            sameHousehold(people, pairs),
            familyMatchesNeeded(people),
            `${sizes} seed ${seed}`,
          );
        }
      }
    });

    test('no draw for one person, an impossible group or a repeated name', function (assert) {
      assert.strictEqual(draw(group([0])), null, 'one person');
      assert.strictEqual(draw([]), null, 'nobody');
      for (let sizes of UNFAIR) {
        assert.strictEqual(draw(group(sizes)), null, `${sizes}`);
      }
      let twoAlexes = [
        { name: 'Alex', household: 'A' },
        { name: ' alex ', household: 'B' },
        { name: 'Sam', household: '' },
      ];
      assert.strictEqual(duplicateName(twoAlexes), 'alex');
      assert.strictEqual(draw(twoAlexes), null, 'two people called Alex');
      assert.strictEqual(duplicateName(group([2, 2])), null);
    });

    test('no two people draw each other, even when one household is half the group', function (assert) {
      for (let sizes of FAIR.filter((s) => group(s).length > 2)) {
        let people = group(sizes);
        for (let seed = 0; seed < 50; seed++) {
          assert.strictEqual(
            mutual(draw(people, seeded(seed))!),
            0,
            `${sizes} seed ${seed}`,
          );
        }
      }
    });

    test('households and names match without case or outer spaces', function (assert) {
      let people = [
        { name: 'Wei', household: 'The Tans' },
        { name: 'Lee', household: ' the tans ' },
        { name: 'Mei', household: '' },
      ];
      assert.strictEqual(biggestHousehold(people).size, 2);
      assert.strictEqual(biggestHousehold(people).name, 'The Tans');
      assert.strictEqual(draw(people), null, 'two of three share a household');
      let four = [...people, { name: 'Josh', household: '' }];
      let pairs = draw(four, seeded(3))!;
      let shouted = four.map((p) => ({ ...p, name: p.name.toUpperCase() }));
      assert.true(
        isCurrent(shouted, pairs),
        'a re-capitalised name still fits',
      );
    });

    test('a draw made before the group changed is not current', function (assert) {
      let people = group([2, 2, 0]);
      let pairs = draw(people, seeded(1))!;
      assert.true(isCurrent(people, pairs));
      let joined = [...people, { name: 'New', household: '' }];
      assert.false(isCurrent(joined, pairs), 'someone joined');
      assert.false(isCurrent(people.slice(1), pairs), 'someone left');
      let renamed = people.map((p, i) => (i ? p : { ...p, name: 'Renamed' }));
      assert.false(isCurrent(renamed, pairs), 'someone was renamed');
      let receiver = pairs.find((p) => p.giver === people[0].name)!.receiver;
      let moved = people.map((p) =>
        p.name === receiver ? { ...p, household: people[0].household } : p,
      );
      assert.false(isCurrent(moved, pairs), 'a match is now in one household');
      assert.true(isCurrent(moved, pairs, true), 'unless matches are allowed');
      assert.false(isCurrent(people, []), 'never drawn');
    });

    test('the pass card finds who is waiting and who they buy for', function (assert) {
      let people = group([2, 2, 0]).map((p) => ({ ...p, wishlist: p.name }));
      let pairs = draw(people, seeded(2))!;
      let names = people.map((p) => p.name);
      assert.deepEqual(waiting(people, pairs, []), names, 'nobody has looked');

      let seen = [names[1].toUpperCase()];
      let reordered = [...people].reverse();
      assert.deepEqual(
        waiting(reordered, pairs, seen),
        reordered.map((p) => p.name).filter((n) => n !== names[1]),
        'a reordered group skips only the person who looked',
      );
      assert.deepEqual(waiting(people, pairs, names), [], 'everyone looked');
      assert.deepEqual(
        waiting(people, draw(people, seeded(9))!, []),
        names,
        'a new draw with seen reset starts again',
      );
      assert.deepEqual(waiting(people.slice(1), pairs, []), [], 'stale draw');

      let shouted = people.map((p) => ({ ...p, name: p.name.toUpperCase() }));
      for (let pair of pairs) {
        let match = matchFor(shouted, pairs, ` ${pair.giver} `)!;
        assert.strictEqual(match.name, pair.receiver.toUpperCase());
        assert.strictEqual(match.wishlist, pair.receiver, 'with the wishlist');
      }
      assert.strictEqual(matchFor(people, pairs, 'nobody'), undefined);
    });
  });
}
