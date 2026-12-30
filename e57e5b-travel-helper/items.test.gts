import { module, test } from 'qunit';

import { setupBaseRealm } from '@cardstack/host/tests/helpers/base-realm';
import { setupRenderingTest } from '@cardstack/host/tests/helpers/setup';

import {
  Bag,
  KINDS,
  PackItem,
  PHOTO_ROLES,
  SNAP_MODES,
  SNAP_STATUSES,
  STATUSES,
  STATUS_NAMES,
  Thing,
  toDoc,
} from './items';
import {
  CATEGORIES,
  dayDate,
  isoDay,
  party,
  planAllowance,
  tripLine,
} from './travel-ai';

export function runTests() {
  module('Unit | Travel Helper | model', function (hooks) {
    setupRenderingTest(hooks);
    setupBaseRealm(hooks);

    test('a Pack Item linked to a Thing shows the Thing’s facts', function (assert) {
      const thing = new Thing({
        name: 'Grey wool beanie',
        category: 'wardrobe',
        litres: 0.3,
        kg: 0.08,
      });
      const line = new PackItem({
        name: 'Warm hat',
        category: 'other',
        litres: 1,
        kg: 0.5,
        thing,
      });
      assert.strictEqual(line.itemName, 'Grey wool beanie');
      assert.strictEqual(line.itemCategory, 'wardrobe');
      assert.strictEqual(line.itemLitres, 0.3);
      assert.strictEqual(line.itemKg, 0.08);
      assert.strictEqual(line.cardTitle, 'Grey wool beanie');
    });

    test('a Pack Item keeps its own facts until it has a Thing', function (assert) {
      const line = new PackItem({
        name: 'Gloves',
        category: 'wardrobe',
        litres: 0.3,
        kg: 0.1,
      });
      assert.strictEqual(line.itemName, 'Gloves');
      assert.strictEqual(line.itemCategory, 'wardrobe');
      assert.strictEqual(line.itemLitres, 0.3);
      assert.strictEqual(line.itemKg, 0.1);
    });

    test('a line from their own checklist keeps its wording', function (assert) {
      const thing = new Thing({ name: 'black beanie', category: 'wardrobe' });
      const line = new PackItem({
        name: 'Hat (the warm one)',
        fromList: 'Winter list',
        thing,
      });
      assert.strictEqual(line.itemName, 'Hat (the warm one)');
      assert.strictEqual(line.itemCategory, 'wardrobe');
    });

    test('the planner reads the bag’s own limit before the trip’s allowance', function (assert) {
      const bag = new Bag({ type: 'cabin roller', litres: 38, limitKg: 7 });
      const trip = { allowanceKg: 20 };
      const seen = {
        type: bag.type!,
        litres: bag.litres!,
        carryOn: true,
        limitKg: bag.limitKg,
      };
      assert.strictEqual(planAllowance(trip, seen), 7);
      assert.strictEqual(
        planAllowance(trip, { ...seen, limitKg: null }),
        20,
        'no limit on the bag: the trip’s allowance stands in',
      );
      assert.strictEqual(planAllowance({}, null), 0);
    });

    test('the prompts assume no home country or party size', function (assert) {
      const base = {
        place: 'Hokkaido, Japan',
        startDate: dayDate('2027-11-20'),
        endDate: dayDate('2027-11-26'),
      };
      const blank = tripLine(base);
      assert.notOk(/Malaysia|solo/.test(blank), blank);
      assert.ok(blank.includes('2027-11-20 to 2027-11-26'), blank);
      assert.ok(
        tripLine({ ...base, home: 'Canada', travellers: 3 }).includes(
          'Home: Canada. 3 people travelling.',
        ),
      );
      assert.strictEqual(party({ travellers: 1 }), 'Travelling solo');
      assert.strictEqual(party({}), '');
    });

    test('the choice fields hold the values the app writes', function (assert) {
      assert.deepEqual([...STATUSES], Object.keys(STATUS_NAMES));
      assert.deepEqual([...KINDS], ['item', 'task']);
      assert.deepEqual([...SNAP_MODES], ['items', 'packing', 'bag', 'away']);
      assert.deepEqual([...SNAP_STATUSES], ['done', 'failed']);
      assert.deepEqual([...PHOTO_ROLES], ['look', 'stored']);
      assert.ok(CATEGORIES.includes('wardrobe'));
      const line = new PackItem({ status: 'packed', kind: 'task' });
      assert.strictEqual(line.status, 'packed');
      assert.strictEqual(line.kind, 'task');
    });

    test('writes put photos, bags and trips in links, not text', function (assert) {
      const at = new Date('2026-12-28T03:20:00.000Z');
      const { attributes, relationships } = toDoc({
        status: 'packed',
        bag: 'https://realm.test/Bag/one',
        seenAt: at,
        photo: 'https://realm.test/Items/hat.jpg',
        photos: [
          {
            url: 'https://realm.test/Items/hat.jpg',
            role: 'look',
            at: at.toISOString(),
            snap: 'https://realm.test/Snaps/1.jpg',
            trip: 'https://realm.test/Trip/a',
          },
        ],
        aiNotes: [{ text: 'ribbed knit', at: at.toISOString() }],
      });
      assert.deepEqual(attributes, {
        status: 'packed',
        seenAt: '2026-12-28T03:20:00.000Z',
        photos: [
          {
            role: 'look',
            at: '2026-12-28T03:20:00.000Z',
            box: null,
            note: null,
          },
        ],
        aiNotes: [{ text: 'ribbed knit', at: '2026-12-28T03:20:00.000Z' }],
      });
      assert.deepEqual(relationships, {
        bag: { links: { self: 'https://realm.test/Bag/one' } },
        photo: { links: { self: 'https://realm.test/Items/hat.jpg' } },
        'photos.0.photo': {
          links: { self: 'https://realm.test/Items/hat.jpg' },
        },
        'photos.0.snap': { links: { self: 'https://realm.test/Snaps/1.jpg' } },
        'photos.0.trip': { links: { self: 'https://realm.test/Trip/a' } },
      });
      assert.deepEqual(toDoc({ bag: null }).relationships, {
        bag: { links: { self: null } },
      });
    });

    test('trip dates go in and out as calendar days', function (assert) {
      const d = dayDate('2027-11-20');
      assert.ok(d instanceof Date);
      assert.strictEqual(isoDay(d), '2027-11-20');
      assert.strictEqual(isoDay('2027-11-26'), '2027-11-26');
      assert.strictEqual(isoDay(undefined), '');
      assert.strictEqual(dayDate('next week'), undefined);
    });
  });
}
