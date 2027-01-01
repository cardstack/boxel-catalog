import { module, test } from 'qunit';

import { setupBaseRealm } from '@cardstack/host/tests/helpers/base-realm';
import { setupRenderingTest } from '@cardstack/host/tests/helpers/setup';

import {
  Bag,
  KINDS,
  mergedThing,
  PackItem,
  PHOTO_ROLES,
  SNAP_MODES,
  SNAP_STATUSES,
  STATUSES,
  STATUS_NAMES,
  statusRank,
  Thing,
  toDoc,
} from './items';
import {
  armTap,
  asCategory,
  bagAllowance,
  bagWords,
  CATEGORIES,
  dayDate,
  fillable,
  isoDay,
  JustMade,
  linesOnThing,
  LOOKUP_PAGE,
  mergeLines,
  modelsFor,
  parseOne,
  party,
  photoChoices,
  photoLocked,
  planAllowance,
  replanPatch,
  RESEARCHER,
  sameBag,
  savedPatch,
  savePhotoLine,
  SCAN,
  tripLine,
  VISION,
  WRITER,
  type CardWrites,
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
        first: true,
      };
      assert.strictEqual(planAllowance(trip, seen), 7);
      assert.strictEqual(
        planAllowance(trip, { ...seen, limitKg: null }),
        20,
        'no limit on the first bag: the trip’s allowance stands in',
      );
      assert.strictEqual(planAllowance({}, null), 0);
    });

    test('a second bag with no limit has none, for the planner and the dial alike', function (assert) {
      const trip = { allowanceKg: 20 };
      const second = {
        type: 'duffel',
        litres: 40,
        carryOn: false,
        limitKg: null,
        first: false,
      };
      // the dial's allowance for the bag tab, and the planner's for the same bag
      assert.strictEqual(bagAllowance(trip, null, false), 0);
      assert.strictEqual(planAllowance(trip, second), 0);
      assert.strictEqual(
        planAllowance(trip, { ...second, first: true }),
        bagAllowance(trip, null, true),
      );
      assert.strictEqual(bagAllowance(trip, null, true), 20);
      assert.strictEqual(planAllowance(trip, { ...second, limitKg: 15 }), 15);
      assert.strictEqual(planAllowance(trip, null), 20, 'no bag yet');
    });

    test('redoing one trip’s list leaves a shared Thing’s category alone', function (assert) {
      const thing = new Thing({ name: 'Antihistamines', category: 'medicine' });
      const hokkaido = new PackItem({ status: 'have', thing });
      const lisbon = new PackItem({ status: 'packed', thing });
      // the planner matched the line but gave no category: it reads as "other"
      const need = { qty: 1, why: 'pollen', category: asCategory(undefined) };
      assert.strictEqual(need.category, 'other');
      const patch = replanPatch(need, hokkaido, Boolean(hokkaido.thing));
      assert.deepEqual(patch, { need: 1, why: 'pollen' });
      Object.assign(hokkaido, patch);
      assert.strictEqual(thing.category, 'medicine');
      assert.strictEqual(hokkaido.itemCategory, 'medicine');
      assert.strictEqual(lisbon.itemCategory, 'medicine');
      // a line with no Thing is this trip's own: it takes the plan's category
      assert.strictEqual(
        replanPatch(need, { status: 'skip' }, false).category,
        'other',
      );
    });

    // the scan's write path in trip.gts, with the index held back: `owned`
    // is what the index lists as theirs, `lines` what it lists on this trip
    function scanner(made: JustMade) {
      const things: { id: string; name: string }[] = [];
      const lines: { id: string; thing: string }[] = [];
      const fail = { upload: false, line: false };
      const indexed = () => false;
      // `match`: the Thing id the AI matched, if any
      const scan = async (match: string | null = null) => {
        const th = match ? things.find((t) => t.id === match) : null;
        const recent = th
          ? made.findThing(th.id, indexed)
          : made.find('Grey beanie', 'wardrobe', indexed);
        if (recent?.item) return 'seen';
        if (recent?.busy) return 'dup';
        const claim = th
          ? made.claimThing(th)
          : made.claim('Grey beanie', 'wardrobe');
        try {
          await Promise.resolve(); // the cutout upload
          if (fail.upload) throw new Error('upload rejected');
          let thing = claim.thing;
          if (!thing) {
            thing = { id: `Thing/${things.length + 1}`, name: 'Grey beanie' };
            things.push(thing);
            made.saved(claim, thing);
          }
          if (fail.line) throw new Error('line rejected');
          const item = { id: `PackItem/${lines.length + 1}`, thing: thing.id };
          lines.push(item);
          made.done(claim, item);
          return th ? 'joins' : 'new';
        } finally {
          made.release(claim);
        }
      };
      return { scan, things, lines, fail };
    }

    test('a scan whose cutout upload failed is made again by the next photo', async function (assert) {
      const { scan, things, lines, fail } = scanner(new JustMade());
      fail.upload = true;
      await assert.rejects(scan(), /upload rejected/);
      fail.upload = false;
      assert.strictEqual(await scan(), 'new', 'the retry saves it');
      assert.strictEqual(await scan(), 'seen', 'a third frame is the same one');
      assert.strictEqual(things.length, 1);
      assert.strictEqual(lines.length, 1);
    });

    test('a line that failed to save is retried without a second Thing', async function (assert) {
      const { scan, things, lines, fail } = scanner(new JustMade());
      fail.line = true;
      await assert.rejects(scan(), /line rejected/);
      assert.strictEqual(things.length, 1, 'the Thing saved');
      fail.line = false;
      assert.strictEqual(await scan(), 'new', 'the retry writes the line');
      assert.strictEqual(things.length, 1, 'still one Thing');
      assert.strictEqual(lines.length, 1);
      assert.strictEqual(lines[0].thing, things[0].id, 'linked to that Thing');
      // the AI may match the new Thing by id before its line is indexed
      assert.strictEqual(await scan(things[0].id), 'seen');
      assert.strictEqual(lines.length, 1);
    });

    test('an owned Thing seen in two frames joins the trip once', async function (assert) {
      const made = new JustMade();
      const { scan, things, lines } = scanner(made);
      things.push({ id: 'Thing/owned', name: 'Grey beanie' });
      assert.strictEqual(await scan('Thing/owned'), 'joins');
      // the index still lists it as "owned, not on this list"
      assert.strictEqual(await scan('Thing/owned'), 'seen');
      assert.strictEqual(lines.length, 1, 'one trip entry');
      // two frames read at once: the second waits for the first
      const made2 = new JustMade();
      const two = scanner(made2);
      two.things.push({ id: 'Thing/owned', name: 'Grey beanie' });
      const [a, b] = await Promise.all([
        two.scan('Thing/owned'),
        two.scan('Thing/owned'),
      ]);
      assert.deepEqual([a, b].sort(), ['dup', 'joins']);
      assert.strictEqual(two.lines.length, 1);
    });

    test('the prompts assume no home country or party size', function (assert) {
      const base = {
        place: 'Hokkaido, Japan',
        startDate: dayDate('2027-11-20'),
        endDate: dayDate('2027-11-26'),
      };
      const blank = tripLine(base);
      assert.ok(blank.includes('Home country: not given.'), blank);
      assert.notOk(/Home: |solo/.test(blank), blank);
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

    test('every AI call names backup models, and none is retired', function (assert) {
      for (const m of [VISION, SCAN, WRITER, RESEARCHER]) {
        const list = modelsFor(m);
        assert.strictEqual(list[0], m, `${m} is tried first`);
        assert.ok(list.length >= 2 && list.length <= 3, `${m} has a backup`);
        assert.strictEqual(new Set(list).size, list.length, 'no repeats');
        assert.notOk(
          list.some((x) => /gemini-2\.5-flash(?!-lite)/.test(x)),
          'no retired 2.5 flash',
        );
      }
      assert.ok(
        modelsFor(RESEARCHER).every((m) => m.endsWith(':online')),
        'the researcher keeps web search on every backup',
      );
      assert.notOk(
        modelsFor(WRITER).some((m) => m.endsWith(':online')),
        'the writer does not search the web',
      );
    });

    test('removing a bag takes a second tap on the same bag', function (assert) {
      const host = { armed: '', armTimer: null as any };
      assert.false(armTap(host, 'Bag/a'), 'the first tap only arms it');
      assert.strictEqual(host.armed, 'Bag/a');
      assert.false(armTap(host, 'Bag/b'), 'a tap on another bag arms that one');
      assert.strictEqual(host.armed, 'Bag/b');
      assert.true(armTap(host, 'Bag/b'), 'the second tap removes it');
      assert.strictEqual(host.armed, '');
      assert.strictEqual(host.armTimer, null);
    });

    test('an armed removal lapses on its own', async function (assert) {
      const host = { armed: '', armTimer: null as any };
      armTap(host, 'Bag/a', 10);
      await new Promise((r) => setTimeout(r, 30));
      assert.strictEqual(host.armed, '', 'disarmed');
      assert.false(armTap(host, 'Bag/a'), 'a late tap arms it again');
      clearTimeout(host.armTimer);
    });

    test('renaming a Thing renames its line on every trip', function (assert) {
      const thing = new Thing({ name: 'Black beanie', category: 'wardrobe' });
      const here = new PackItem({ name: 'Warm hat', thing });
      const otherTrip = new PackItem({ name: 'Hat', thing });
      thing.name = 'Black ribbed beanie';
      assert.strictEqual(here.itemName, 'Black ribbed beanie');
      assert.strictEqual(otherTrip.itemName, 'Black ribbed beanie');
      const loose = new PackItem({ name: 'Sunhat' });
      loose.name = 'Straw sunhat';
      assert.strictEqual(
        loose.itemName,
        'Straw sunhat',
        'a line with no Thing',
      );
    });

    test('two bags of one kind and size are two bags when their colours differ', function (assert) {
      const black = {
        id: 'Bag/1',
        type: 'cabin roller',
        litres: 38,
        colour: 'black',
      };
      const seen = (colour: string, type = 'hard-shell cabin suitcase') => ({
        type,
        colour,
        litres: 40,
        kg: 2.5,
        carryOn: true,
        note: '',
      });
      assert.strictEqual(sameBag(seen('black'), [black]), black, 'same bag');
      assert.strictEqual(
        sameBag(seen('red'), [black]),
        null,
        'a red one is new',
      );
      assert.strictEqual(
        sameBag(seen(''), [black]),
        black,
        'a photo where the colour could not be told',
      );
      const older = { id: 'Bag/0', type: 'cabin roller', litres: 38 };
      assert.strictEqual(
        sameBag(seen('red'), [older]),
        older,
        'a bag with no colour yet takes the new one',
      );
      assert.strictEqual(sameBag(seen('black', 'day backpack'), [black]), null);
      assert.strictEqual(
        bagWords(seen('dark blue', 'cabin roller')),
        'dark blue cabin roller',
      );
      assert.strictEqual(bagWords({ type: 'duffel' }), 'duffel');
      assert.strictEqual(new Bag({ colour: 'teal' }).colour, 'teal');
    });

    test('a photographed thing only fills a needed line the AI named by key', function (assert) {
      const needed = [
        {
          id: 'PackItem/hat',
          name: 'warm hat',
          category: 'wardrobe',
          status: 'needed',
        },
        {
          id: 'PackItem/charger',
          name: 'phone charger',
          category: 'electronics',
          status: 'needed',
        },
      ];
      const one = parseOne(
        {
          name: ' Black ribbed beanie ',
          line: 'small leather tag',
          category: 'wardrobe',
          box_2d: [100, 200, 600, 700],
          litres: 0.4,
          kg: '0.1',
          fills: 'i1',
        },
        needed,
      );
      assert.strictEqual(one.name, 'Black ribbed beanie');
      assert.strictEqual(one.fills, 'PackItem/hat');
      assert.deepEqual(one.box, [100, 200, 600, 700]);
      assert.strictEqual(one.kg, 0.1);
      // a name that looks like a needed line is for them to pick, not assumed
      assert.strictEqual(
        parseOne({ name: 'warm hat', fills: 'warm hat' }, needed).fills,
        null,
      );
      assert.strictEqual(parseOne({ fills: 'i9' }, needed).fills, null);
      const odd = parseOne(
        { category: 'snacks', box_2d: [1, 2], litres: -3 },
        needed,
      );
      assert.strictEqual(odd.category, 'other');
      assert.strictEqual(odd.box, null);
      assert.strictEqual(odd.litres, 0);
    });

    test('a bag named from a photo keeps its name and colour', function (assert) {
      const bag = new Bag({
        name: 'Mum’s red roller',
        type: 'cabin roller',
        colour: 'red',
      });
      assert.strictEqual(bag.cardTitle, 'Mum’s red roller');
      assert.strictEqual(new Bag({ type: 'duffel' }).cardTitle, 'duffel');
    });

    test('merging two Things keeps every photo and note on the kept one', function (assert) {
      const at = '2026-12-28T03:20:00.000Z';
      const photo = (url: string) => ({ photo: url, role: 'look', at });
      const keep = {
        name: 'Black beanie',
        photo: 'https://realm.test/Items/a.jpg',
        photos: [photo('https://realm.test/Items/a.jpg')],
        aiNotes: [{ text: 'ribbed knit', at }],
        myNotes: 'the warm one',
        kg: 0.1,
      };
      const gone = {
        name: 'Dark hat',
        photo: 'https://realm.test/Items/b.jpg',
        photos: [
          photo('https://realm.test/Items/a.jpg'),
          photo('https://realm.test/Items/b.jpg'),
        ],
        aiNotes: [{ text: 'small leather tag', at }],
        myNotes: 'from the market',
        litres: 0.5,
        kg: 0.3,
        storedAt: 'top drawer',
      };
      const m = mergedThing(keep, gone);
      assert.deepEqual(
        m.photos.map((p: any) => p.url),
        ['https://realm.test/Items/a.jpg', 'https://realm.test/Items/b.jpg'],
        'every photo, none twice',
      );
      assert.deepEqual(
        m.aiNotes.map((n: any) => n.text),
        ['ribbed knit', 'small leather tag'],
      );
      assert.strictEqual(m.myNotes, 'the warm one\nfrom the market');
      assert.strictEqual(m.litres, 0.5, 'a missing fact comes over');
      assert.strictEqual(m.storedAt, 'top drawer');
      assert.notOk('kg' in m, 'a fact it has stays');
      assert.notOk('photo' in m, 'its main photo stays');
      assert.notOk('name' in m, 'its name stays');
      assert.strictEqual(
        mergedThing({ photos: [] }, gone).photo,
        'https://realm.test/Items/b.jpg',
        'a kept Thing with no photo takes the other one',
      );
    });

    test('a merged line ends up as far along as either line was', function (assert) {
      assert.ok(statusRank('packed') > statusRank('have'));
      assert.ok(statusRank('have') > statusRank('needed'));
      assert.strictEqual(statusRank('needed'), statusRank('leave'));
      assert.strictEqual(statusRank('skip'), 0);
      assert.strictEqual(statusRank(undefined), 0);
    });

    // a workspace held in memory, for the jobs of several writes in trip.gts:
    // `failOn` makes the next matching write throw, as a rejected save would
    function workspace(cards: Record<string, Record<string, any>>) {
      const failOn: ((op: string, id: string, v?: any) => boolean)[] = [];
      let n = 0;
      const check = (op: string, id: string, v?: any) => {
        const i = failOn.findIndex((f) => f(op, id, v));
        if (i >= 0) {
          failOn.splice(i, 1);
          throw new Error(`${op} ${id} rejected`);
        }
      };
      const w: CardWrites = {
        async patch(id, values) {
          check('patch', id, values);
          if (!cards[id]) throw new Error(`${id} is gone`);
          Object.assign(cards[id], values);
        },
        async add(type, values, links) {
          const id = `${type}/new-${++n}`;
          check('add', id, values);
          cards[id] = { ...values, ...links };
          return { id };
        },
        async remove(id) {
          check('remove', id);
          delete cards[id];
        },
      };
      // what a reload sees: every line's Thing is a card that exists
      const dangling = () =>
        Object.entries(cards)
          .filter(([id, c]) => id.startsWith('PackItem/') && c.thing)
          .filter(([, c]) => !cards[c.thing])
          .map(([id]) => id);
      const of = (type: string) =>
        Object.keys(cards).filter((id) => id.startsWith(`${type}/`));
      return { cards, w, failOn, dangling, of };
    }
    // a packed line a merged into a needed line b, on two Things, with a
    // line on another trip on a's Thing
    const mergeCase = () => {
      const ws = workspace({
        'Thing/a': { name: 'Dark hat' },
        'Thing/b': { name: 'Black beanie' },
        'PackItem/a': { status: 'packed', bag: 'Bag/1', thing: 'Thing/a' },
        'PackItem/b': { status: 'needed', thing: 'Thing/b' },
        'PackItem/lisbon': { status: 'have', thing: 'Thing/a' },
      });
      const plan = {
        a: 'PackItem/a',
        b: 'PackItem/b',
        lineB: { qty: 1, status: 'packed', bag: 'Bag/1' },
        things: {
          keep: 'Thing/b',
          gone: 'Thing/a',
          keepValues: { myNotes: 'from the market' },
          others: ['PackItem/lisbon'],
        },
      };
      return { ...ws, plan };
    };

    test('a merge that fails at b’s write deletes nothing still linked', async function (assert) {
      const { cards, w, failOn, dangling, plan } = mergeCase();
      failOn.push((op, id) => op === 'patch' && id === 'PackItem/b');
      await assert.rejects(mergeLines(w, plan), /PackItem\/b rejected/);
      assert.ok(cards['Thing/a'], 'a’s Thing is kept');
      assert.ok(cards['PackItem/a'], 'a’s line is kept');
      assert.strictEqual(cards['PackItem/lisbon'].thing, 'Thing/b');
      assert.deepEqual(dangling(), [], 'every line resolves after a reload');
      // merging again finishes it
      assert.deepEqual(await mergeLines(w, plan), {
        thingLeft: null,
        thingKept: false,
      });
      assert.notOk(cards['PackItem/a']);
      assert.notOk(cards['Thing/a']);
      assert.strictEqual(cards['PackItem/b'].status, 'packed');
      assert.strictEqual(cards['PackItem/b'].bag, 'Bag/1');
      assert.deepEqual(dangling(), []);
    });

    test('a merge whose line delete fails keeps the Thing it points at', async function (assert) {
      const { cards, w, failOn, dangling, plan } = mergeCase();
      failOn.push((op, id) => op === 'remove' && id === 'PackItem/a');
      await assert.rejects(mergeLines(w, plan), /PackItem\/a rejected/);
      assert.ok(cards['PackItem/a'], 'a’s line is still there');
      assert.ok(cards['Thing/a'], 'so is the Thing it points at');
      assert.deepEqual(dangling(), [], 'every line resolves after a reload');
      await mergeLines(w, plan);
      assert.notOk(cards['Thing/a']);
      assert.deepEqual(dangling(), []);
    });

    test('a merge that fails on another trip’s line stops before b and a', async function (assert) {
      const { cards, w, failOn, dangling, plan } = mergeCase();
      failOn.push((op, id) => op === 'patch' && id === 'PackItem/lisbon');
      await assert.rejects(mergeLines(w, plan));
      assert.strictEqual(cards['PackItem/b'].status, 'needed');
      assert.ok(cards['PackItem/a']);
      assert.ok(cards['Thing/a']);
      assert.deepEqual(dangling(), []);
    });

    test('a merge whose last delete fails leaves nothing pointing at it', async function (assert) {
      const { cards, w, failOn, dangling, plan } = mergeCase();
      failOn.push((op, id) => op === 'remove' && id === 'Thing/a');
      const { thingLeft } = await mergeLines(w, plan);
      assert.ok(thingLeft, 'the leftover is said');
      assert.notOk(cards['PackItem/a']);
      assert.deepEqual(dangling(), []);
      // a planned line takes a's Thing in its own write: nothing is deleted
      const two = workspace({
        'Thing/a': { name: 'Dark hat' },
        'PackItem/a': { status: 'have', thing: 'Thing/a' },
        'PackItem/b': { status: 'needed' },
      });
      await mergeLines(two.w, {
        a: 'PackItem/a',
        b: 'PackItem/b',
        lineB: { qty: 1, status: 'have', bag: null, thing: 'Thing/a' },
      });
      assert.strictEqual(two.cards['PackItem/b'].thing, 'Thing/a');
      assert.ok(two.cards['Thing/a']);
      assert.deepEqual(two.dangling(), []);
    });

    // the trip's real patch, on a store whose save answers late with an error
    // (the store's patch waits for the save and answers with the error)
    function lateStore(
      cards: Record<string, Record<string, any>>,
      failOn: string,
      how: 'error' | 'reject' = 'error',
    ) {
      const removed: string[] = [];
      const store = {
        async patch(id: string, data: any) {
          await new Promise((r) => setTimeout(r, 20));
          if (id === failOn) {
            if (how === 'reject') throw new Error(`${id} rejected late`);
            return { id, status: 500, title: 'Save failed', message: 'late' };
          }
          const rel = data.relationships ?? {};
          Object.assign(cards[id], data.attributes ?? {});
          for (const [k, v] of Object.entries<any>(rel))
            cards[id][k] = v?.links?.self ?? null;
          return { id, status: cards[id].status };
        },
        async delete(id: string) {
          removed.push(id);
          delete cards[id];
        },
      };
      const w: CardWrites = {
        patch: (id, values) => {
          const { attributes, relationships } = toDoc(values);
          return savedPatch(store, id, { attributes, relationships });
        },
        add: async () => {
          throw new Error('not used');
        },
        remove: (id) => store.delete(id),
      };
      return { w, removed };
    }

    test('a merge waits for each relink to save before any delete', async function (assert) {
      for (const how of ['error', 'reject'] as const) {
        const { cards, dangling, plan } = mergeCase();
        const { w, removed } = lateStore(cards, 'PackItem/lisbon', how);
        await assert.rejects(mergeLines(w, plan), /late/);
        assert.deepEqual(removed, [], `${how}: neither delete ran`);
        assert.ok(cards['Thing/a'], `${how}: a’s Thing is kept`);
        assert.ok(cards['PackItem/a'], `${how}: a’s line is kept`);
        assert.strictEqual(cards['PackItem/lisbon'].thing, 'Thing/a');
        assert.deepEqual(dangling(), []);
      }
      // a patch the store can't make (no card, or no store) is a failure too
      await assert.rejects(
        savedPatch({ patch: async () => undefined }, 'x', {}),
      );
      await assert.rejects(savedPatch(undefined, 'x', {}));
    });

    test('a failed lookup for other trips’ lines keeps the old Thing', async function (assert) {
      const { cards, w, dangling, plan } = mergeCase();
      // Lisbon's line is on a's Thing, but the search for it fails
      const looked = await linesOnThing(async () => {
        throw new Error('search failed');
      }, []);
      assert.false(looked.complete, 'a failed search is not “none”');
      const r = await mergeLines(w, {
        ...plan,
        things: {
          ...plan.things,
          others: looked.ids,
          othersUnknown: !looked.complete,
        },
      });
      assert.deepEqual(r, { thingLeft: null, thingKept: true });
      assert.ok(cards['Thing/a'], 'a’s Thing is kept');
      assert.strictEqual(cards['PackItem/lisbon'].thing, 'Thing/a');
      assert.notOk(cards['PackItem/a'], 'the merge itself finished');
      assert.deepEqual(dangling(), [], 'Lisbon’s line still resolves');
      // a lookup that fills every page it may read is not complete either
      const full = Array.from({ length: LOOKUP_PAGE }, (_, i) => `P/${i}`);
      assert.false((await linesOnThing(async () => full)).complete);
      // one that ends on a short page is, and keeps the lines on screen
      const some = await linesOnThing(
        async (page) => (page === 0 ? full : ['P/last']),
        ['PackItem/here'],
      );
      assert.true(some.complete);
      assert.strictEqual(some.ids.length, LOOKUP_PAGE + 2);
    });

    test('merging the same two Things again adds nothing twice', function (assert) {
      const at = '2026-12-28T03:20:00.000Z';
      const keep: any = {
        photos: [{ photo: 'https://realm.test/Items/a.jpg', role: 'look', at }],
        aiNotes: [{ text: 'ribbed knit', at }],
        myNotes: 'the warm one',
      };
      const gone = {
        photos: [{ photo: 'https://realm.test/Items/b.jpg', role: 'look', at }],
        aiNotes: [{ text: 'small leather tag', at }],
        myNotes: 'from the market\nsecond line',
      };
      const once = mergedThing(keep, gone);
      const again = mergedThing(
        {
          photos: once.photos.map((p: any) => ({ ...p, photo: p.url })),
          aiNotes: once.aiNotes,
          myNotes: once.myNotes,
        },
        gone,
      );
      assert.strictEqual(again.photos.length, 2);
      assert.strictEqual(again.aiNotes.length, 2);
      assert.strictEqual(again.myNotes, once.myNotes);
    });

    // a photographed thing, its Thing saved, on a needed line or a new one
    const photoCase = (fills: string | null) => ({
      thing: 'Thing/new',
      trip: 'Trip/hokkaido',
      fills,
      where: { status: 'packed', bag: 'Bag/1', seenAt: 'now' },
      newLine: { name: 'Grey beanie', category: 'wardrobe', qty: 1 },
      snap: (filled: boolean) => ({
        status: 'done',
        found: `${filled ? '✓' : '+'} Grey beanie (photo)`,
      }),
    });

    test('a photo retried after its Snap failed adds one line and one Snap', async function (assert) {
      const { w, failOn, of, cards } = workspace({ 'Thing/new': {} });
      const saved = {};
      failOn.push((op, id) => op === 'add' && id.startsWith('Snap/'));
      await assert.rejects(savePhotoLine(w, saved, photoCase(null)));
      assert.strictEqual(of('PackItem').length, 1, 'the line saved');
      assert.strictEqual(of('Snap').length, 0);
      await savePhotoLine(w, saved, photoCase(null));
      assert.strictEqual(of('Thing').length, 1, 'one Thing');
      assert.strictEqual(of('PackItem').length, 1, 'still one line');
      assert.strictEqual(of('Snap').length, 1, 'one Snap');
      assert.strictEqual(cards[of('PackItem')[0]].thing, 'Thing/new');
    });

    test('a photo retried after a failure keeps the choices that saved', async function (assert) {
      const { w, failOn, of, cards } = workspace({
        'Thing/new': {},
        'PackItem/hat': { status: 'needed' },
        'PackItem/gloves': { status: 'needed' },
      });
      const saved: any = {};
      const first = photoChoices(saved, {
        name: 'Grey beanie',
        line: 'ribbed',
        category: 'wardrobe',
        fills: 'PackItem/hat',
      });
      assert.false(photoLocked(saved), 'nothing saved: nothing locked');
      saved.thing = { id: 'Thing/new' }; // the Thing saved
      failOn.push((op, id) => op === 'add' && id.startsWith('Snap/'));
      const run = (c: typeof first) =>
        savePhotoLine(w, saved, {
          ...photoCase(c.fills || null),
          snap: () => ({ status: 'done', found: `✓ ${c.name} (photo)` }),
        });
      await assert.rejects(run(first));
      assert.true(photoLocked(saved), 'the form locks what saved');
      // they change the name and pick another needed line, then try again
      const again = photoChoices(saved, {
        name: 'Black beanie',
        line: 'plain',
        category: 'other',
        fills: 'PackItem/gloves',
      });
      assert.deepEqual(again, first, 'the retry uses what saved');
      await run(again);
      assert.strictEqual(cards['PackItem/hat'].thing, 'Thing/new');
      assert.strictEqual(cards['PackItem/gloves'].status, 'needed');
      assert.strictEqual(cards[of('Snap')[0]].found, '✓ Grey beanie (photo)');
      // before anything that used them saved, edits still count
      const fresh: any = {};
      photoChoices(fresh, first);
      assert.strictEqual(
        photoChoices(fresh, { ...first, name: 'Black beanie' }).name,
        'Black beanie',
      );
    });

    test('a needed line that won’t take the photo leaves no Snap behind', async function (assert) {
      const { w, failOn, of, cards } = workspace({
        'Thing/new': {},
        'PackItem/hat': { status: 'needed' },
      });
      const saved = {};
      failOn.push((op, id) => op === 'patch' && id === 'PackItem/hat');
      await assert.rejects(savePhotoLine(w, saved, photoCase('PackItem/hat')));
      assert.strictEqual(cards['PackItem/hat'].status, 'needed');
      assert.notOk(cards['PackItem/hat'].thing, 'no Thing linked on its own');
      assert.strictEqual(of('Snap').length, 0, 'no photo recorded as done');
      // the retry: status, bag and Thing go in one write, then the Snap
      const r = await savePhotoLine(w, saved, photoCase('PackItem/hat'));
      assert.deepEqual(r, { line: 'PackItem/hat', filled: true });
      assert.strictEqual(cards['PackItem/hat'].status, 'packed');
      assert.strictEqual(cards['PackItem/hat'].bag, 'Bag/1');
      assert.strictEqual(cards['PackItem/hat'].thing, 'Thing/new');
      assert.strictEqual(of('PackItem').length, 1, 'no new line made');
      assert.strictEqual(cards[of('Snap')[0]].found, '✓ Grey beanie (photo)');
    });

    test('a photo can only fill a needed thing, never a task', function (assert) {
      // PackItem/hokkaido-09.json, a task from the sample checklist
      const task = new PackItem({
        name: 'Check charger compatibility',
        category: 'electronics',
        status: 'needed',
        kind: 'task',
      });
      const charger = new PackItem({
        name: 'phone charger',
        category: 'electronics',
        status: 'needed',
      });
      const packed = new PackItem({ name: 'beanie', status: 'packed' });
      assert.deepEqual(fillable([task, charger, packed]), [charger]);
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
