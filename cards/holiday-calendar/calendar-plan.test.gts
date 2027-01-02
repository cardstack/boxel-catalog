import { module, test } from 'qunit';

import { feedPathOf, hasEveryCard, planCalendar } from './calendar-plan';
import { longDay, type ObservedDay } from './observed-days';

export function runTests() {
  module('Unit | calendar plan', function () {
    test('each company and region has a feed file of its own', function (assert) {
      let realm = 'https://example.com/hr/';
      let path = (company: string, region: string, here = realm) =>
        feedPathOf({ company: { id: company }, region: { id: region } }, here);
      let local = path(`${realm}Company/acme`, `${realm}Region/kl`);
      assert.strictEqual(local, 'feeds/Company~1acme/Region~1kl.ics');
      // A published site is a copy at another address, with the same files.
      let site = 'https://acme.example/';
      assert.strictEqual(
        path(`${site}Company/acme`, `${site}Region/kl`, site),
        local,
      );
      // The same file name in another folder or workspace is another place.
      for (let other of [`${realm}copy/Region/kl`, 'https://gov.example/kl']) {
        assert.notStrictEqual(path(`${realm}Company/acme`, other), local);
      }
      // Where the company's path ends and the place's begins is never in doubt.
      assert.notStrictEqual(
        path(`${realm}Company/acme`, `${realm}west/Region/kl`),
        path(`${realm}Company/acme/west`, `${realm}Region/kl`),
      );
      assert.notStrictEqual(
        path(`${realm}a~1b`, `${realm}kl`),
        path(`${realm}a/b`, `${realm}kl`),
      );
      assert.strictEqual(feedPathOf({ company: { id: 'x' } }), undefined);
    });

    test('a holiday with no date is a problem, not a day given', function (assert) {
      let plan = planCalendar({}, [
        { id: 'a', name: 'Labour Day', date: '2027-05-01' },
        { id: 'b', name: 'State day', movedTo: '2027-06-01' },
        { id: 'c', name: 'Not chosen', standing: 'choice' },
      ]);
      assert.strictEqual(plan.given, 1);
      assert.deepEqual(plan.problems, [
        'State day has no date. Open it and add one.',
      ]);
    });

    test('a company day keeps its key when it moves or another goes', function (assert) {
      let keys = (...ownDays: [string, string][]) =>
        planCalendar(
          { ownDays: ownDays.map(([name, date]) => ({ name, date })) },
          [],
        ).days.map((d) => d.key);
      assert.deepEqual(
        keys(['Picnic', '2027-04-02'], ['Closed', '2027-12-24']),
        ['own-2027-picnic', 'own-2027-closed'],
      );
      assert.deepEqual(keys(['Closed', '2027-12-27']), ['own-2027-closed']);
      assert.deepEqual(keys(['Closed', '2028-12-27']), ['own-2028-closed']);
      assert.deepEqual(
        keys(['Closed', '2027-12-24'], ['Closed', '2027-12-27']),
        ['own-2027-closed', 'own-2027-closed-2'],
      );
      // A name can already look like a numbered one.
      for (let moved of ['2027-12-29', '2027-12-31']) {
        assert.deepEqual(
          keys(
            ['Closed', '2027-12-27'],
            ['Closed', '2027-12-28'],
            ['Closed 2', moved],
          ),
          ['own-2027-closed', 'own-2027-closed-2', 'own-2027-closed-2-2'],
        );
      }
    });

    test('a company day left over from another year stops publishing', function (assert) {
      let plan = (year: number, date: string) =>
        planCalendar({ year, ownDays: [{ name: 'Shutdown', date }] }, [
          { id: 'a', name: 'Labour Day', date: `${year}-05-01` },
        ]);
      let ownKey = (p: ReturnType<typeof plan>) =>
        p.days.find((d) => d.reason === 'own')?.key;
      let first = plan(2027, '2027-12-24');
      assert.deepEqual(first.problems, []);
      assert.deepEqual(plan(2027, '2027-12-31').problems, []);
      assert.deepEqual(plan(2028, '2027-12-31').problems, [
        `Shutdown is on ${longDay('2027-12-31')}, not in 2028. Edit this calendar to correct its date, or move it to the 2027 calendar.`,
      ]);
      let second = plan(2028, '2028-12-29');
      assert.deepEqual(second.problems, []);
      assert.notStrictEqual(ownKey(second), ownKey(first));
    });

    test('a holiday moved into this year waits for the year it left', function (assert) {
      let newYear = { id: 'new-year', name: "New Year's Day" };
      let plan = (year: number, date: string, others: ObservedDay[]) =>
        planCalendar(
          { year },
          [{ ...newYear, date }],
          [{ year: year + 1, days: others }],
        );
      let before = plan(2028, '2028-01-01', []);
      assert.deepEqual(before.problems, []);
      assert.deepEqual(plan(2027, '2027-12-31', before.days).problems, [
        "New Year's Day is still in the published 2028 calendar, so people would get two dates for it. Publish that calendar again first, or replace the holiday here with a new Gazetted Holiday card.",
      ]);
      assert.deepEqual(plan(2027, '2027-12-31', []).problems, []);
    });

    test('a search that failed or was cut short is not every card', function (assert) {
      let page = { total: 2 };
      assert.true(hasEveryCard({ instances: [{}, {}], meta: { page } }));
      assert.true(
        hasEveryCard({ instances: [], meta: { page: { total: 0 } } }),
      );
      assert.false(hasEveryCard({ instances: [{}], meta: { page } }));
      assert.false(
        hasEveryCard({ instances: [{}, undefined], meta: { page } }),
      );
      assert.false(hasEveryCard({ isLoading: true, instances: [] }));
      assert.false(
        hasEveryCard({
          instances: [],
          meta: { page: { total: 0 }, incomplete: true },
        }),
      );
    });
  });
}
